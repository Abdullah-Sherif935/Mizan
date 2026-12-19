import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/notifications/notification_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/financial_engine/money.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../../shared/widgets/mizan_brand.dart';
import '../../auth/data/auth_repository.dart';
import '../../sync/data/sync_engine.dart';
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
                Row(
                  children: [
                    const MizanLogoBadge(size: 30),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(l10n.t('app_logo'),
                              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                          Text(
                            l10n.t('choose_app_logo'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: MizanLogoCatalog.presets.map((preset) {
                    final selected = prefs.logoKey == preset.key;
                    return InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => ref.read(preferencesProvider.notifier).setLogoKey(preset.key),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        width: 104,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                        decoration: BoxDecoration(
                          color: selected
                              ? theme.colorScheme.primary.withValues(alpha: 0.12)
                              : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: selected
                                ? theme.colorScheme.primary
                                : theme.dividerColor.withValues(alpha: 0.45),
                            width: selected ? 2 : 1,
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                MizanLogoBadge(size: 40, presetOverride: preset),
                                if (selected)
                                  Positioned(
                                    top: -4,
                                    right: -4,
                                    child: Container(
                                      width: 18,
                                      height: 18,
                                      decoration: BoxDecoration(
                                        color: theme.colorScheme.primary,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: theme.colorScheme.surface,
                                          width: 1.5,
                                        ),
                                      ),
                                      child: const Icon(
                                        Icons.check_rounded,
                                        size: 12,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              preset.localizedName(l10n.isArabic),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                                color: selected
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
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
                  onSelectionChanged: (s) =>
                      ref.read(preferencesProvider.notifier).setLocale(s.first),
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
                  secondary: const Icon(Icons.fingerprint),
                  value: prefs.biometricLockEnabled,
                  onChanged: (v) async {
                    if (v) {
                      final supported = await ref.read(biometricServiceProvider).isSupported();
                      if (!supported && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Biometric hardware is not available on this device.')),
                        );
                        return;
                      }
                    }
                    await ref.read(preferencesProvider.notifier).setBiometricLock(v);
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
                    if (v) {
                      await NotificationService.instance.requestPermissions();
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
                        await svc.sendTestNotification(isArabic: l10n.isArabic);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                svc.isMobileNative
                                    ? l10n.t('test_notification_sent')
                                    : l10n.t('test_notification_web_hint'),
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
                              await ref.read(syncControllerProvider.notifier).syncNow();
                              invalidateFinancialProviders(ref);
                            },
                      icon: const Icon(Icons.sync),
                      label: Text(l10n.t('sync_now')),
                    ),
                  ],
                ),
                Text(
                  'Status: ${syncState.isOnline ? 'Online' : 'Offline'} • '
                  'Pending: ${syncState.pendingCount} • Conflicts: ${syncState.conflictCount}',
                  style: theme.textTheme.bodySmall,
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
