import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/l10n/app_localizations.dart';
import 'core/notifications/notification_service.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_theme.dart';
import 'core/update/app_update_service.dart';
import 'core/widget/home_widget_service.dart';
import 'features/accounts/data/accounts_repository.dart';
import 'features/auth/data/auth_repository.dart';
import 'features/budgets/data/budgets_repository.dart';
import 'features/categories/data/categories_repository.dart';
import 'features/circles/data/circles_repository.dart';
import 'features/dashboard/data/dashboard_repository.dart';
import 'features/debts/data/debts_repository.dart';
import 'features/onboarding/presentation/onboarding_screen.dart';
import 'features/projects/data/projects_repository.dart';
import 'features/recurring/data/recurring_repository.dart';
import 'features/savings_goals/data/savings_goals_repository.dart';
import 'features/settings/presentation/preferences_controller.dart';
import 'features/sync/data/sync_engine.dart';
import 'features/transactions/data/transactions_repository.dart';
import 'features/transactions/domain/transaction_model.dart';
import 'shared/widgets/common_widgets.dart';
import 'shared/widgets/mizan_brand.dart';

class MizanApp extends ConsumerStatefulWidget {
  const MizanApp({super.key});

  @override
  ConsumerState<MizanApp> createState() => _MizanAppState();
}

class _MizanAppState extends ConsumerState<MizanApp> with WidgetsBindingObserver {
  String? _bootstrappedUserId;
  bool _isLocked = false;
  bool _privacyShield = false;
  bool _authenticating = false;
  bool _initialLockTriggered = false;
  DateTime? _pausedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HomeWidgetService.instance.registerActionListener((action) {
      if (mounted) {
        ref.read(pendingWidgetActionProvider.notifier).setAction(action);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          ref.read(appUpdateControllerProvider.notifier).checkForUpdates(silent: true),
        );
        unawaited(
          HomeWidgetService.instance.consumePendingAction().then((action) {
            if (mounted && action != null) {
              ref.read(pendingWidgetActionProvider.notifier).setAction(action);
            }
          }),
        );
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _unlockWithBiometrics() async {
    if (_authenticating || !_isLocked) return;
    setState(() => _authenticating = true);
    try {
      final isAr = ref.read(preferencesProvider).localeCode == 'ar';
      final ok = await ref.read(biometricServiceProvider).authenticate(
            localizedReason: isAr
                ? 'تحقق من هويتك لفتح تطبيق ميزان'
                : 'Authenticate to unlock Mizan',
          );
      if (ok && mounted) {
        setState(() {
          _isLocked = false;
          _privacyShield = false;
        });
      }
    } finally {
      if (mounted) setState(() => _authenticating = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final prefs = ref.read(preferencesProvider);
    final user = ref.read(currentUserProvider);

    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      if (state == AppLifecycleState.paused) {
        _pausedAt = DateTime.now();
      }
      // Immediately cover balances with an opaque privacy shield so Android Recents never captures financial data
      if (!kIsWeb && user != null && prefs.biometricLockEnabled && !_privacyShield) {
        setState(() => _privacyShield = true);
      }
    } else if (state == AppLifecycleState.resumed) {
      final sync = ref.read(syncControllerProvider);
      if (sync.isOnline) {
        ref.read(syncControllerProvider.notifier).syncNow();
        unawaited(
          ref.read(appUpdateControllerProvider.notifier).checkForUpdates(silent: true),
        );
      }
      unawaited(
        ref.read(appUpdateControllerProvider.notifier).retryInstallAfterPermissionReturn(),
      );
      // Re-lock on mobile resume if Biometric Lock is enabled and app was backgrounded > 3s
      final away = _pausedAt == null ? Duration.zero : DateTime.now().difference(_pausedAt!);
      if (!kIsWeb &&
          user != null &&
          prefs.biometricLockEnabled &&
          away >= const Duration(seconds: 3) &&
          !_isLocked &&
          !_authenticating) {
        setState(() {
          _isLocked = true;
          _privacyShield = true;
        });
        unawaited(_unlockWithBiometrics());
      } else if (!_isLocked && _privacyShield) {
        setState(() => _privacyShield = false);
      }
      _pausedAt = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(appRouterProvider);
    final prefs = ref.watch(preferencesProvider);
    final currentUser = ref.watch(currentUserProvider);

    // Lock once on cold app launch when biometric lock is enabled on mobile
    if (!kIsWeb &&
        !_initialLockTriggered &&
        prefs.isLoaded &&
        currentUser != null &&
        prefs.biometricLockEnabled) {
      _initialLockTriggered = true;
      _isLocked = true;
      _privacyShield = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _isLocked) {
          unawaited(_unlockWithBiometrics());
        }
      });
    }

    // Reset lock state if user signs out or disables biometric lock
    if ((currentUser == null || !prefs.biometricLockEnabled) && (_isLocked || _privacyShield)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {
            _isLocked = false;
            _privacyShield = false;
          });
        }
      });
    }

    // Silently refresh all financial views whenever background auto-sync finishes or reconnects
    ref.listen<SyncSummaryState>(syncControllerProvider, (prev, next) {
      if (prev != null && prev.completedSyncRevision != next.completedSyncRevision) {
        invalidateFinancialProviders(ref);
      }
    });

    // Ensure profile, preferences, system ledgers, and default categories exist after OAuth / login
    ref.listen<AsyncValue<AuthState>>(authStateStreamProvider, (prev, next) {
      final user = next.asData?.value.session?.user;
      if (user != null && _bootstrappedUserId != user.id) {
        _bootstrappedUserId = user.id;
        ref.read(authRepositoryProvider).bootstrapUserProfile().then((_) async {
          await ref.read(syncControllerProvider.notifier).syncNow();
          // Silently pre-warm local SQLite/Web caches so every tab works instantaneously offline
          if (ref.read(syncControllerProvider).isOnline) {
            unawaited(Future.wait<void>([
              ref.read(activeAccountsProvider.future).then((_) {}).catchError((_) {}),
              ref.read(categoriesProvider.future).then((_) {}).catchError((_) {}),
              ref.read(projectsListProvider.future).then((_) {}).catchError((_) {}),
              ref.read(debtsListProvider.future).then((_) {}).catchError((_) {}),
              ref.read(allDebtRemindersProvider.future).then((_) {}).catchError((_) {}),
              ref.read(circlesListProvider.future).then((_) {}).catchError((_) {}),
              ref.read(recurringRulesProvider.future).then((_) {}).catchError((_) {}),
              ref.read(savingsGoalsProvider.future).then((_) {}).catchError((_) {}),
              ref.read(budgetProgressProvider.future).then((_) {}).catchError((_) {}),
              ref.read(homeDashboardSummaryProvider.future).then((_) {}).catchError((_) {}),
              ref.read(homeSpendingByProjectProvider.future).then((_) {}).catchError((_) {}),
              ref.read(homeMonthlyCashflowSeriesProvider.future).then((_) {}).catchError((_) {}),
              ref
                  .read(transactionsRepositoryProvider)
                  .fetchTransactions(filter: const TransactionFilter(), page: 0, pageSize: 100)
                  .then((_) {})
                  .catchError((_) {}),
            ]));
          }
          await NotificationService.instance.requestPermissions();
          await refreshUserNotifications(ref);
        }).catchError((_) {});
      } else if (user == null) {
        _bootstrappedUserId = null;
      }
    });

    // Keep Android Home Screen Widget live-synced whenever balances, transactions, or prefs change
    ref.listen<AsyncValue<DashboardSummary>>(homeDashboardSummaryProvider, (_, next) {
      if (next.hasValue) {
        unawaited(syncHomeWidgetData(ref));
      }
    });
    ref.listen<UserPreferences>(preferencesProvider, (prev, next) {
      if (prev != null &&
          (prev.localeCode != next.localeCode ||
              prev.hideBalances != next.hideBalances ||
              prev.defaultCurrency != next.defaultCurrency)) {
        unawaited(syncHomeWidgetData(ref));
      }
    });

    // Keep scheduled background reminders synced whenever debts, installment schedules, or recurring rules update
    ref.listen<AsyncValue<List<DebtRecord>>>(debtsListProvider, (_, next) {
      if (next.hasValue) {
        refreshUserNotifications(ref).catchError((_) {});
      }
    });
    ref.listen<AsyncValue<List<DebtReminderRecord>>>(allDebtRemindersProvider, (_, next) {
      if (next.hasValue) {
        refreshUserNotifications(ref).catchError((_) {});
      }
    });
    ref.listen<AsyncValue<List<RecurringRule>>>(recurringRulesProvider, (_, next) {
      if (next.hasValue) {
        refreshUserNotifications(ref).catchError((_) {});
      }
    });
    ref.listen<AsyncValue<List<SavingsCircleSummary>>>(circlesListProvider, (_, next) {
      if (next.hasValue) {
        refreshUserNotifications(ref).catchError((_) {});
      }
    });

    return MaterialApp.router(
      title: 'Mizan',
      debugShowCheckedModeBanner: false,
      themeMode: prefs.themeMode,
      theme: AppTheme.light(languageCode: prefs.localeCode),
      darkTheme: AppTheme.dark(languageCode: prefs.localeCode),
      locale: prefs.locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      builder: (context, child) {
        final isAr = prefs.localeCode == 'ar';
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final waitingColdPrefs = !kIsWeb && currentUser != null && !prefs.isLoaded;
        final hideAppContent = _isLocked || _privacyShield || waitingColdPrefs;
        final showOnboarding = !hideAppContent && prefs.shouldShowOnboarding;
        final blocked = hideAppContent || showOnboarding;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            ref.read(widgetActionBlockedProvider.notifier).setBlocked(blocked);
          }
        });
        final opaqueBg = isDark ? const Color(0xFF070F1C) : const Color(0xFFF3F8F7);

        return MizanAmbientBackground(
          child: SizedBox.expand(
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Completely hide from paint & hit-testing while locked/shielded or touring onboarding
                Offstage(
                  offstage: hideAppContent || showOnboarding,
                  child: child ?? const SizedBox.shrink(),
                ),
                if (showOnboarding)
                  Positioned.fill(
                    child: OnboardingScreen(
                      isUpdateTour: currentUser != null,
                      onComplete: () {
                        ref.read(preferencesProvider.notifier).markOnboardingSeen();
                      },
                    ),
                  ),
                if (hideAppContent)
                  Positioned.fill(
                    child: Material(
                      color: opaqueBg,
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: isDark
                                ? const [Color(0xFF070F1C), Color(0xFF0B192C), Color(0xFF07131E)]
                                : const [Color(0xFFF0F9F8), Color(0xFFF7FAFC), Color(0xFFECFDF5)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                        ),
                        child: SafeArea(
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(28),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const MizanLogoBadge(size: 80),
                                  if (_isLocked) ...[
                                    const SizedBox(height: 22),
                                    Container(
                                      padding: const EdgeInsets.all(16),
                                      decoration: BoxDecoration(
                                        color: AppColors.primary.withValues(alpha: 0.16),
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: AppColors.primary.withValues(alpha: 0.35),
                                          width: 1.5,
                                        ),
                                      ),
                                      child: const Icon(
                                        Icons.fingerprint_rounded,
                                        size: 40,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                    const SizedBox(height: 18),
                                    Text(
                                      isAr ? 'ميزان مقفول' : 'Mizan is Locked',
                                      style: Theme.of(context)
                                          .textTheme
                                          .headlineSmall
                                          ?.copyWith(fontWeight: FontWeight.w800),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      isAr
                                          ? 'استخدم البصمة أو رمز قفل الهاتف للوصول إلى حساباتك المالية.'
                                          : 'Use your fingerprint, face, or device PIN to access your finances.',
                                      textAlign: TextAlign.center,
                                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                                          ),
                                    ),
                                    const SizedBox(height: 26),
                                    FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 28, vertical: 14),
                                      ),
                                      onPressed: _authenticating ? null : _unlockWithBiometrics,
                                      icon: const Icon(Icons.lock_open_rounded),
                                      label: Text(
                                        isAr ? 'فتح التطبيق' : 'Unlock Mizan',
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
      routerConfig: router,
    );
  }
}
