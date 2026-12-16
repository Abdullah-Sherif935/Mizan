import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/financial_engine/money.dart';
import '../../../shared/widgets/common_widgets.dart';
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
                  onTap: () => context.push('/projects'),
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
