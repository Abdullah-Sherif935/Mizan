import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/notifications/notification_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/financial_engine/money.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../auth/data/auth_repository.dart';
import '../../onboarding/presentation/onboarding_screen.dart';
import '../../sync/data/sync_engine.dart';
import 'app_update_widgets.dart';
import 'home_widget_settings_card.dart';
import 'preferences_controller.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final prefs = ref.watch(preferencesProvider);
    final user = ref.watch(currentUserProvider);
    final syncState = ref.watch(syncControllerProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.t('nav_settings'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (user != null) ...[
            MizanCard(
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: AppColors.primary.withValues(alpha: 0.14),
                    child: const Icon(Icons.person, color: AppColors.primary),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (user.userMetadata?['full_name'] as String?) ??
                              user.email ??
                              'Mizan User',
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        if (user.email != null)
                          Text(
                            user.email!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          MizanCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.t('appearance'),
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                SegmentedButton<ThemeMode>(
                  segments: [
                    ButtonSegment(value: ThemeMode.system, label: Text(l10n.t('theme_system'))),
                    ButtonSegment(value: ThemeMode.light, label: Text(l10n.t('theme_light'))),
                    ButtonSegment(value: ThemeMode.dark, label: Text(l10n.t('theme_dark'))),
                  ],
                  selected: {prefs.themeMode},
                  onSelectionChanged: (s) =>
                      ref.read(preferencesProvider.notifier).setThemeMode(s.first),
                ),
                const SizedBox(height: 16),
                Text(l10n.t('language'),
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'en', label: Text('English (LTR)')),
                    ButtonSegment(value: 'ar', label: Text('العربية (RTL)')),
                  ],
                  selected: {prefs.localeCode},
                  onSelectionChanged: (s) async {
                    await ref.read(preferencesProvider.notifier).setLocale(s.first);
                    await refreshUserNotifications(ref);
                  },
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: prefs.defaultCurrency,
                  decoration: InputDecoration(labelText: l10n.t('default_currency')),
                  items: Money.supportedCurrencies
                      .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      ref.read(preferencesProvider.notifier).setCurrency(v);
                      invalidateFinancialProviders(ref);
                    }
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          MizanCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                SwitchListTile(
                  title: Text(l10n.t('hide_balances')),
                  secondary: const Icon(Icons.visibility_off_outlined),
                  value: prefs.hideBalances,
                  onChanged: (v) => ref.read(preferencesProvider.notifier).setHideBalances(v),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  title: Text(l10n.t('biometric_lock')),
                  subtitle: Text(
                    kIsWeb
                        ? (l10n.isArabic
                            ? 'متاح على تطبيق الهاتف فقط (أندرويد و iOS)'
                            : 'Available on mobile app only (Android & iOS)')
                        : (l10n.isArabic
                            ? 'حماية التطبيق بالبصمة أو رمز قفل الهاتف عند الفتح'
                            : 'Lock Mizan with fingerprint, face, or device PIN on open'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  secondary: const Icon(Icons.fingerprint),
                  value: kIsWeb ? false : prefs.biometricLockEnabled,
                  onChanged: kIsWeb
                      ? null
                      : (v) async {
                          final bio = ref.read(biometricServiceProvider);
                          if (v) {
                            final supported = await bio.isSupported();
                            if (!supported) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      l10n.isArabic
                                          ? 'جهازك لا يحتوي على بصمة أو رمز قفل مفعّل حالياً.'
                                          : 'No biometric or device lock screen is configured on this device.',
                                    ),
                                  ),
                                );
                              }
                              return;
                            }
                          }
                          final verified = await bio.authenticate(
                            localizedReason: v
                                ? (l10n.isArabic
                                    ? 'أكّد هويتك لتفعيل قفل التطبيق'
                                    : 'Verify your identity to enable App Lock')
                                : (l10n.isArabic
                                    ? 'أكّد هويتك لإلغاء قفل التطبيق'
                                    : 'Verify your identity to disable App Lock'),
                          );
                          if (!verified) return;
                          await ref.read(preferencesProvider.notifier).setBiometricLock(v);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  v
                                      ? (l10n.isArabic
                                          ? 'تم تفعيل القفل البيومتري بنجاح.'
                                          : 'Biometric App Lock enabled.')
                                      : (l10n.isArabic
                                          ? 'تم إيقاف القفل البيومتري.'
                                          : 'Biometric App Lock disabled.'),
                                ),
                              ),
                            );
                          }
                        },
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Background Notifications & Push Alerts (Local Scheduled + Firebase FCM)
          MizanCard(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SwitchListTile(
                  title: Text(
                    l10n.t('enable_notifications'),
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    l10n.t('notifications_subtitle'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  secondary: const Icon(Icons.notifications_active_outlined, color: AppColors.primary),
                  value: prefs.notificationsEnabled,
                  onChanged: (v) async {
                    if (v && NotificationService.instance.isMobileNative) {
                      final granted = await NotificationService.instance.requestPermissions();
                      if (!granted) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                l10n.isArabic
                                    ? 'يرجى السماح بالإشعارات لتطبيق ميزان من إعدادات الهاتف.'
                                    : 'Please allow notifications for Mizan in your device Settings.',
                              ),
                            ),
                          );
                        }
                        return;
                      }
                    }
                    await ref.read(preferencesProvider.notifier).setNotificationsEnabled(v);
                    await refreshUserNotifications(ref);
                  },
                ),
                if (prefs.notificationsEnabled) ...[
                  const Divider(height: 1),
                  SwitchListTile(
                    dense: true,
                    title: Text(l10n.t('daily_reminder')),
                    secondary: const Icon(Icons.alarm_outlined),
                    value: prefs.dailyReminderEnabled,
                    onChanged: (v) async {
                      await ref.read(preferencesProvider.notifier).setDailyReminder(enabled: v);
                      await refreshUserNotifications(ref);
                    },
                  ),
                  if (prefs.dailyReminderEnabled)
                    ListTile(
                      dense: true,
                      leading: const SizedBox(width: 24),
                      title: Text(l10n.t('daily_reminder_time')),
                      trailing: FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 34),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        ),
                        onPressed: () async {
                          final picked = await showTimePicker(
                            context: context,
                            initialTime: TimeOfDay(
                              hour: prefs.dailyReminderHour,
                              minute: prefs.dailyReminderMinute,
                            ),
                          );
                          if (picked != null) {
                            await ref.read(preferencesProvider.notifier).setDailyReminder(
                                  hour: picked.hour,
                                  minute: picked.minute,
                                );
                            await refreshUserNotifications(ref);
                          }
                        },
                        child: Text(
                          TimeOfDay(
                            hour: prefs.dailyReminderHour,
                            minute: prefs.dailyReminderMinute,
                          ).format(context),
                        ),
                      ),
                    ),
                  const Divider(height: 1),
                  SwitchListTile(
                    dense: true,
                    title: Text(l10n.t('debt_reminders')),
                    subtitle: Row(
                      children: [
                        Expanded(
                          child: Text(
                            l10n.isArabic
                                ? 'يذكّرك بمواعيد الأقساط والاستحقاق المحددة داخل كل دين'
                                : 'Reminds you on due dates & installment schedules set inside each debt',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          onPressed: () => context.go('/debts'),
                          child: Text(l10n.isArabic ? 'جدولة' : 'Schedule'),
                        ),
                      ],
                    ),
                    secondary: const Icon(Icons.handshake_outlined),
                    value: prefs.debtRemindersEnabled,
                    onChanged: (v) async {
                      await ref.read(preferencesProvider.notifier).setDebtRemindersEnabled(v);
                      await refreshUserNotifications(ref);
                    },
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    dense: true,
                    title: Text(l10n.t('recurring_reminders')),
                    subtitle: Row(
                      children: [
                        Expanded(
                          child: Text(
                            l10n.isArabic
                                ? 'يذكّرك بالفواتير والرواتب والاشتراكات في موعد استحقاقها'
                                : 'Reminds you on scheduled bills, rent, salary, and subscriptions',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          onPressed: () => context.push('/recurring'),
                          child: Text(l10n.isArabic ? 'إدارة' : 'Manage'),
                        ),
                      ],
                    ),
                    secondary: const Icon(Icons.repeat_rounded),
                    value: prefs.recurringRemindersEnabled,
                    onChanged: (v) async {
                      await ref.read(preferencesProvider.notifier).setRecurringRemindersEnabled(v);
                      await refreshUserNotifications(ref);
                    },
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    dense: true,
                    title: Text(l10n.t('budget_alerts')),
                    subtitle: Row(
                      children: [
                        Expanded(
                          child: Text(
                            l10n.isArabic
                                ? 'ينبّهك عند الوصول لـ 80% أو 100% من الميزانية الشهرية أو ميزانية أي مشروع'
                                : 'Alerts at 80% & 100% of Monthly Budgets (overall/category) AND Project Budgets',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          onPressed: () => context.push('/budgets'),
                          child: Text(l10n.isArabic ? 'الميزانيات' : 'Budgets'),
                        ),
                      ],
                    ),
                    secondary: const Icon(Icons.pie_chart_outline),
                    value: prefs.budgetAlertsEnabled,
                    onChanged: (v) async {
                      await ref.read(preferencesProvider.notifier).setBudgetAlertsEnabled(v);
                      await refreshUserNotifications(ref);
                    },
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final svc = NotificationService.instance;
                        if (!svc.isMobileNative) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(l10n.t('test_notification_web_hint'))),
                            );
                          }
                          return;
                        }
                        final sent = await svc.sendTestNotification(isArabic: l10n.isArabic);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                sent
                                    ? l10n.t('test_notification_sent')
                                    : (l10n.isArabic
                                        ? 'الإشعارات محظورة — يرجى تفعيلها من إعدادات الهاتف.'
                                        : 'Notifications are blocked — please enable them in Phone Settings.'),
                              ),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.notifications_none_rounded, size: 18),
                      label: Text(l10n.t('test_notification')),
                    ),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Offline Sync Queue & Conflict Review
          MizanCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(l10n.t('offline_queue'),
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    TextButton.icon(
                      onPressed: syncState.isSyncing
                          ? null
                          : () async {
                              final synced = await ref.read(syncControllerProvider.notifier).syncNow();
                              invalidateFinancialProviders(ref);
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      synced > 0
                                          ? (l10n.isArabic
                                              ? 'تمت مزامنة $synced معاملة بنجاح.'
                                              : 'Synced $synced operation(s) successfully.')
                                          : (l10n.isArabic
                                              ? 'جميع بياناتك محدّثة ومزامنة.'
                                              : 'All data is already up to date.'),
                                    ),
                                  ),
                                );
                              }
                            },
                      icon: const Icon(Icons.sync),
                      label: Text(l10n.t('sync_now')),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: syncState.isOnline ? AppColors.income : AppColors.warning,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.isArabic
                            ? 'الحالة: ${syncState.isOnline ? 'متصل' : 'بدون إنترنت'} • قيد الانتظار: ${syncState.pendingCount} • تعارضات: ${syncState.conflictCount}'
                            : 'Status: ${syncState.isOnline ? 'Online' : 'Offline'} • Pending: ${syncState.pendingCount} • Conflicts: ${syncState.conflictCount}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
                if (syncState.conflictOps.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  ...syncState.conflictOps.map((op) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.warning_amber, color: AppColors.expense),
                        title: Text(op.type.rpcName),
                        subtitle: Text(op.lastError ?? 'Conflict detected'),
                        trailing: TextButton(
                          onPressed: () =>
                              ref.read(syncControllerProvider.notifier).discardConflict(op.id),
                          child: Text(l10n.t('delete')),
                        ),
                      )),
                ],
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Automatic In-App GitHub Releases Updater
          const AppUpdateSettingsCard(),

          const SizedBox(height: 14),

          // Android Home Screen Widget Shortcut & Period Default
          const HomeWidgetSettingsCard(),

          const SizedBox(height: 14),

          // Quick management links
          MizanCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.architecture_outlined),
                  title: Text(l10n.t('projects_title')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.go('/projects'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.category_outlined),
                  title: Text(l10n.t('categories')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/categories'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.pie_chart_outline),
                  title: Text(l10n.t('budgets')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/budgets'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.repeat_rounded),
                  title: Text(l10n.t('recurring_transactions')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/recurring'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.savings_outlined),
                  title: Text(l10n.t('savings_goals')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/goals'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.auto_stories_outlined, color: AppColors.primary),
                  title: Text(
                    l10n.isArabic ? 'دليل الاستخدام والجولة التعريفية' : 'App Tour & Feature Guide',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.of(context, rootNavigator: true).push(
                      MaterialPageRoute<void>(
                        builder: (routeCtx) => OnboardingScreen(
                          isUpdateTour: true,
                          onComplete: () => Navigator.of(routeCtx).pop(),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          OutlinedButton.icon(
            onPressed: () async {
              final ok = await showMizanConfirmDialog(
                context,
                title: l10n.t('sign_out'),
                message: l10n.t('sign_out_confirm'),
              );
              if (!ok) return;
              await ref.read(authRepositoryProvider).signOut();
            },
            icon: const Icon(Icons.logout),
            label: Text(l10n.t('sign_out')),
          ),
          const SizedBox(height: 10),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: AppColors.expense),
            onPressed: () async {
              final ok = await showMizanConfirmDialog(
                context,
                title: l10n.t('delete_account'),
                message: l10n.t('delete_account_warning'),
                confirmLabel: l10n.t('delete_account'),
                isDestructive: true,
              );
              if (!ok) return;
              try {
                await ref.read(authRepositoryProvider).deleteAccount();
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
                }
              }
            },
            icon: const Icon(Icons.delete_forever_outlined),
            label: Text(l10n.t('delete_account')),
          ),
        ],
      ),
    );
  }
}
