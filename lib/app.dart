import 'dart:async';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/l10n/app_localizations.dart';
import 'core/notifications/notification_service.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'features/accounts/data/accounts_repository.dart';
import 'features/auth/data/auth_repository.dart';
import 'features/categories/data/categories_repository.dart';
import 'features/debts/data/debts_repository.dart';
import 'features/projects/data/projects_repository.dart';
import 'features/recurring/data/recurring_repository.dart';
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final sync = ref.read(syncControllerProvider);
      if (sync.isOnline) {
        ref.read(syncControllerProvider.notifier).syncNow();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(appRouterProvider);
    final prefs = ref.watch(preferencesProvider);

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

    // Keep scheduled background reminders synced whenever debts or recurring rules update
    ref.listen<AsyncValue<List<DebtRecord>>>(debtsListProvider, (_, next) {
      if (next.hasValue) {
        refreshUserNotifications(ref).catchError((_) {});
      }
    });
    ref.listen<AsyncValue<List<RecurringRule>>>(recurringRulesProvider, (_, next) {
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
      builder: (context, child) => MizanAmbientBackground(
        child: child ?? const SizedBox.shrink(),
      ),
      routerConfig: router,
    );
  }
}
