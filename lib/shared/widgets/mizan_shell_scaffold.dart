import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/l10n/app_localizations.dart';
import '../../features/accounts/presentation/account_form_sheet.dart';
import '../../features/debts/presentation/debt_form_sheet.dart';
import '../../features/projects/presentation/projects_screen.dart';
import '../../features/transactions/presentation/add_transaction_sheet.dart';
import 'common_widgets.dart';
import 'mizan_brand.dart';

class MizanShellScaffold extends ConsumerWidget {
  const MizanShellScaffold({
    super.key,
    required this.navigationShell,
  });

  final StatefulNavigationShell navigationShell;

  void _onSelect(int index) {
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final isWide = MediaQuery.sizeOf(context).width >= 840;

    final destinations = [
      (icon: Icons.home_outlined, selected: Icons.home_rounded, label: l10n.t('nav_home')),
      (
        icon: Icons.account_balance_wallet_outlined,
        selected: Icons.account_balance_wallet_rounded,
        label: l10n.t('nav_accounts')
      ),
      (
        icon: Icons.receipt_long_outlined,
        selected: Icons.receipt_long_rounded,
        label: l10n.t('nav_transactions')
      ),
      (
        icon: Icons.handshake_outlined,
        selected: Icons.handshake_rounded,
        label: l10n.t('nav_debts')
      ),
      (
        icon: Icons.architecture_outlined,
        selected: Icons.architecture_rounded,
        label: l10n.t('projects')
      ),
      (
        icon: Icons.bar_chart_outlined,
        selected: Icons.bar_chart_rounded,
        label: l10n.t('nav_reports')
      ),
    ];

    // Context-aware primary FAB matching the active navigation tab
    final (String fabLabel, VoidCallback fabAction) = switch (navigationShell.currentIndex) {
      1 => (
          l10n.t('add_account'),
          () => showModalBottomSheet<void>(
                context: context,
                useRootNavigator: true,
                isScrollControlled: true,
                useSafeArea: true,
                builder: (_) => const AccountFormSheet(),
              ),
        ),
      3 => (
          l10n.t('add_debt'),
          () => showModalBottomSheet<void>(
                context: context,
                useRootNavigator: true,
                isScrollControlled: true,
                useSafeArea: true,
                builder: (_) => const DebtFormSheet(),
              ),
        ),
      4 => (
          l10n.t('add_project'),
          () => showProjectFormSheet(context, ref),
        ),
      _ => (
          l10n.t('add_transaction'),
          () => showModalBottomSheet<void>(
                context: context,
                useRootNavigator: true,
                isScrollControlled: true,
                useSafeArea: true,
                builder: (_) => const AddTransactionSheet(),
              ),
        ),
    };

    if (isWide) {
      return Scaffold(
        body: Column(
          children: [
            const SyncStatusBanner(),
            Expanded(
              child: Row(
                children: [
                  NavigationRail(
                    selectedIndex: navigationShell.currentIndex,
                    onDestinationSelected: _onSelect,
                    extended: MediaQuery.sizeOf(context).width >= 1150,
                    leading: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
                      child: Column(
                        children: [
                          const MizanLogoBadge(size: 42),
                          const SizedBox(height: 16),
                          FloatingActionButton.extended(
                            heroTag: 'rail_add_action',
                            onPressed: fabAction,
                            icon: const Icon(Icons.add),
                            label: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 180),
                              child: Text(fabLabel, key: ValueKey(fabLabel)),
                            ),
                          ),
                        ],
                      ),
                    ),
                    trailing: Expanded(
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: IconButton(
                            tooltip: l10n.t('nav_settings'),
                            onPressed: () => context.push('/settings'),
                            icon: const Icon(Icons.settings_outlined),
                          ),
                        ),
                      ),
                    ),
                    destinations: destinations
                        .map(
                          (d) => NavigationRailDestination(
                            icon: Icon(d.icon),
                            selectedIcon: Icon(d.selected),
                            label: Text(d.label),
                          ),
                        )
                        .toList(),
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(child: navigationShell),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      body: Column(
        children: [
          const SafeArea(bottom: false, child: SyncStatusBanner()),
          Expanded(child: navigationShell),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'mobile_add_action',
        onPressed: fabAction,
        icon: const Icon(Icons.add),
        label: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: Text(fabLabel, key: ValueKey(fabLabel)),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: _onSelect,
        destinations: destinations
            .map(
              (d) => NavigationDestination(
                icon: Icon(d.icon),
                selectedIcon: Icon(d.selected),
                label: d.label,
              ),
            )
            .toList(),
      ),
    );
  }
}
