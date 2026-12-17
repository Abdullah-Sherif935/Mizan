import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/theme/app_colors.dart';
import '../../features/transactions/presentation/add_transaction_sheet.dart';
import 'common_widgets.dart';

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

    void openAddTransaction() {
      showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => const AddTransactionSheet(),
      );
    }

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
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [AppColors.primary, AppColors.primaryLight],
                              ),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(Icons.balance, color: Colors.white),
                          ),
                          const SizedBox(height: 16),
                          FloatingActionButton.extended(
                            heroTag: 'rail_add_txn',
                            onPressed: openAddTransaction,
                            icon: const Icon(Icons.add),
                            label: Text(l10n.t('add_transaction')),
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
        heroTag: 'mobile_add_txn',
        onPressed: openAddTransaction,
        icon: const Icon(Icons.add),
        label: Text(l10n.t('add_transaction')),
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
