import 'dart:math' as math;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widget/home_widget_service.dart';
import '../../features/accounts/presentation/account_form_sheet.dart';
import '../../features/circles/presentation/circle_form_sheet.dart';
import '../../features/debts/presentation/debt_form_sheet.dart';
import '../../features/debts/presentation/receive_loan_sheet.dart';
import '../../features/projects/presentation/projects_screen.dart';
import '../../features/transactions/presentation/add_transaction_sheet.dart';
import 'common_widgets.dart';
import 'mizan_brand.dart';

class _RadialActionItem {
  const _RadialActionItem({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
}

class MizanShellScaffold extends ConsumerStatefulWidget {
  const MizanShellScaffold({
    super.key,
    required this.navigationShell,
  });

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<MizanShellScaffold> createState() => _MizanShellScaffoldState();
}

class _MizanShellScaffoldState extends ConsumerState<MizanShellScaffold>
    with SingleTickerProviderStateMixin {
  late final AnimationController _dialCtrl;
  bool _dialOpen = false;

  @override
  void initState() {
    super.initState();
    _dialCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _consumeWidgetActionIfReady());
  }

  void _consumeWidgetActionIfReady() {
    if (!mounted) return;
    if (ref.read(widgetActionBlockedProvider)) return;
    final action = ref.read(pendingWidgetActionProvider);
    final tabIdx = widgetActionToTransactionTab(action);
    if (tabIdx == null) return;
    ref.read(pendingWidgetActionProvider.notifier).clear();
    _openTransactionSheet(tabIdx);
  }

  @override
  void dispose() {
    _dialCtrl.dispose();
    super.dispose();
  }

  void _closeDial() {
    if (!_dialOpen) return;
    setState(() => _dialOpen = false);
    _dialCtrl.reverse();
  }

  void _toggleDial() {
    setState(() => _dialOpen = !_dialOpen);
    if (_dialOpen) {
      _dialCtrl.forward();
    } else {
      _dialCtrl.reverse();
    }
  }

  void _onSelect(int index) {
    _closeDial();
    widget.navigationShell.goBranch(
      index,
      initialLocation: index == widget.navigationShell.currentIndex,
    );
  }

  void _openTransactionSheet(int initialTabIndex) {
    _closeDial();
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => AddTransactionSheet(initialTabIndex: initialTabIndex),
    );
  }

  void _openAccountSheet() {
    _closeDial();
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const AccountFormSheet(),
    );
  }

  void _openProjectSheet() {
    _closeDial();
    showProjectFormSheet(context, ref);
  }

  void _openDebtSheet() {
    _closeDial();
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const DebtFormSheet(),
    );
  }

  void _openReceiveLoanSheet() {
    _closeDial();
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const ReceiveLoanSheet(),
    );
  }

  void _openCircleSheet() {
    _closeDial();
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const CircleFormSheet(),
    );
  }

  List<_RadialActionItem> _radialActionsForTab(AppLocalizations l10n, int index) {
    if (index == 3) {
      // Debts tab -> 3 circular actions: Add Debt, Multi-Account Loan, & New Savings Circle (Gam'eya)
      return [
        _RadialActionItem(
          label: l10n.t('add_debt'),
          icon: Icons.handshake_rounded,
          color: AppColors.debtIOwe,
          onTap: _openDebtSheet,
        ),
        _RadialActionItem(
          label: l10n.t('receive_loan'),
          icon: Icons.call_split_rounded,
          color: AppColors.transfer,
          onTap: _openReceiveLoanSheet,
        ),
        _RadialActionItem(
          label: l10n.t('create_circle'),
          icon: Icons.groups_rounded,
          color: AppColors.primary,
          onTap: _openCircleSheet,
        ),
      ];
    }
    if (index == 1 || index == 4) {
      // Accounts & Projects open directly on single tap
      return const [];
    }
    // Home (0), Transactions (2), Reports (5) -> 4 circular transaction buttons
    return [
      _RadialActionItem(
        label: l10n.t('expense'),
        icon: Icons.north_east_rounded,
        color: AppColors.expense,
        onTap: () => _openTransactionSheet(0),
      ),
      _RadialActionItem(
        label: l10n.t('income'),
        icon: Icons.south_west_rounded,
        color: AppColors.income,
        onTap: () => _openTransactionSheet(1),
      ),
      _RadialActionItem(
        label: l10n.t('transfer'),
        icon: Icons.swap_horiz_rounded,
        color: AppColors.transfer,
        onTap: () => _openTransactionSheet(2),
      ),
      _RadialActionItem(
        label: l10n.t('adjustment'),
        icon: Icons.tune_rounded,
        color: const Color(0xFF7C3AED),
        onTap: () => _openTransactionSheet(3),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(pendingWidgetActionProvider, (_, next) {
      if (next != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _consumeWidgetActionIfReady());
      }
    });
    ref.listen<bool>(widgetActionBlockedProvider, (prev, blocked) {
      if (prev == true && !blocked) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _consumeWidgetActionIfReady());
      }
    });

    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isWide = MediaQuery.sizeOf(context).width >= 840;
    final currentIndex = widget.navigationShell.currentIndex;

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

    final radialItems = _radialActionsForTab(l10n, currentIndex);

    final (String tooltip, IconData fabIcon, VoidCallback onPrimaryTap) = switch (currentIndex) {
      1 => (l10n.t('add_account'), Icons.add_rounded, _openAccountSheet),
      4 => (l10n.t('add_project'), Icons.add_rounded, _openProjectSheet),
      3 => (l10n.t('add_debt'), Icons.add_rounded, _toggleDial),
      _ => (l10n.t('add_transaction'), Icons.add_rounded, _toggleDial),
    };

    if (isWide) {
      final (String railLabel, VoidCallback railTap) = switch (currentIndex) {
        1 => (l10n.t('add_account'), _openAccountSheet),
        3 => (l10n.t('add_debt'), _openDebtSheet),
        4 => (l10n.t('add_project'), _openProjectSheet),
        _ => (l10n.t('add_transaction'), () => _openTransactionSheet(0)),
      };

      return Scaffold(
        body: Column(
          children: [
            const SyncStatusBanner(),
            Expanded(
              child: Row(
                children: [
                  NavigationRail(
                    selectedIndex: currentIndex,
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
                            onPressed: railTap,
                            icon: const Icon(Icons.add),
                            label: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 180),
                              child: Text(railLabel, key: ValueKey(railLabel)),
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
                  Expanded(child: widget.navigationShell),
                ],
              ),
            ),
          ],
        ),
      );
    }

    // Mobile Layout: Symmetric 3 + Center Circular Docked FAB + 3 Notched BottomAppBar + Radial Arc Menu
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    const barHeight = 66.0;
    const fabSize = 58.0;
    final fabCenterFromBottom = bottomPadding + barHeight;

    final navSurface = isDark
        ? AppColors.darkSurface.withValues(alpha: 0.96)
        : Colors.white.withValues(alpha: 0.97);

    // Order radial items naturally for RTL/LTR reading order
    final orderedRadial = l10n.isArabic ? radialItems.reversed.toList() : radialItems;
    final anglesDeg = orderedRadial.length == 4
        ? const [154.0, 112.0, 68.0, 26.0]
        : (orderedRadial.length == 3
            ? const [144.0, 90.0, 36.0]
            : const [125.0, 55.0]);
    final arcRadius = orderedRadial.length >= 4
        ? 114.0
        : (orderedRadial.length == 3 ? 106.0 : 94.0);

    return Stack(
      children: [
        Scaffold(
          extendBody: true,
          body: Column(
            children: [
              const SafeArea(bottom: false, child: SyncStatusBanner()),
              Expanded(child: widget.navigationShell),
            ],
          ),
          floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
          // Invisible spacer button so BottomAppBar carves a pixel-perfect semicircular cradle
          floatingActionButton: const SizedBox(width: fabSize, height: fabSize),
          bottomNavigationBar: BottomAppBar(
            height: barHeight,
            color: navSurface,
            surfaceTintColor: Colors.transparent,
            elevation: isDark ? 0 : 8,
            shadowColor: Colors.black.withValues(alpha: 0.14),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            shape: const CircularNotchedRectangle(),
            notchMargin: 8,
            child: Row(
              children: [
                for (int i = 0; i < 3; i++)
                  Expanded(
                    child: _NavBarItem(
                      icon: destinations[i].icon,
                      selectedIcon: destinations[i].selected,
                      label: destinations[i].label,
                      selected: currentIndex == i,
                      onTap: () => _onSelect(i),
                    ),
                  ),
                const SizedBox(width: 68), // Cradle space for the centered circular FAB
                for (int i = 3; i < 6; i++)
                  Expanded(
                    child: _NavBarItem(
                      icon: destinations[i].icon,
                      selectedIcon: destinations[i].selected,
                      label: destinations[i].label,
                      selected: currentIndex == i,
                      onTap: () => _onSelect(i),
                    ),
                  ),
              ],
            ),
          ),
        ),

        // Translucent backdrop scrim when radial arc menu is expanded
        AnimatedBuilder(
          animation: _dialCtrl,
          builder: (context, _) {
            if (_dialCtrl.value == 0) return const SizedBox.shrink();
            return Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _closeDial,
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: (isDark ? 0.62 : 0.45) * _dialCtrl.value),
                ),
              ),
            );
          },
        ),

        // Radial Arc Mini-Buttons fanning out in a semicircle ABOVE the centered circular FAB
        if (orderedRadial.isNotEmpty)
          AnimatedBuilder(
            animation: _dialCtrl,
            builder: (context, _) {
              if (_dialCtrl.value == 0) return const SizedBox.shrink();
              final curved = CurvedAnimation(
                parent: _dialCtrl,
                curve: Curves.easeOutBack,
                reverseCurve: Curves.easeInCubic,
              ).value;
              final opacity = _dialCtrl.value.clamp(0.0, 1.0);
              final screenWidth = MediaQuery.sizeOf(context).width;
              const itemBoxWidth = 84.0;
              const itemBoxHeight = 78.0;

              return Directionality(
                textDirection: TextDirection.ltr,
                child: Stack(
                  children: [
                    for (int i = 0; i < orderedRadial.length; i++)
                      Builder(
                        builder: (context) {
                          final item = orderedRadial[i];
                          final rad = anglesDeg[i] * math.pi / 180.0;
                          final dx = math.cos(rad) * arcRadius * curved;
                          final dy = math.sin(rad) * arcRadius * curved;
                          final left = (screenWidth / 2) + dx - (itemBoxWidth / 2);
                          final bottom = fabCenterFromBottom + dy - (itemBoxHeight / 2) + 8;

                          return Positioned(
                            left: left,
                            bottom: bottom,
                            width: itemBoxWidth,
                            height: itemBoxHeight,
                            child: Opacity(
                              opacity: opacity,
                              child: Transform.scale(
                                scale: 0.45 + 0.55 * curved.clamp(0.0, 1.1),
                                child: GestureDetector(
                                  onTap: item.onTap,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 50,
                                        height: 50,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          gradient: LinearGradient(
                                            colors: [
                                              item.color,
                                              item.color.withValues(alpha: 0.82),
                                            ],
                                            begin: Alignment.topLeft,
                                            end: Alignment.bottomRight,
                                          ),
                                          border: Border.all(
                                            color: Colors.white.withValues(alpha: 0.45),
                                            width: 1.5,
                                          ),
                                          boxShadow: [
                                            BoxShadow(
                                              color: item.color.withValues(alpha: 0.45),
                                              blurRadius: 14,
                                              offset: const Offset(0, 6),
                                            ),
                                          ],
                                        ),
                                        child: Icon(item.icon, color: Colors.white, size: 24),
                                      ),
                                      const SizedBox(height: 5),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isDark
                                              ? const Color(0xFF0F172A).withValues(alpha: 0.92)
                                              : Colors.white.withValues(alpha: 0.96),
                                          borderRadius: BorderRadius.circular(10),
                                          boxShadow: [
                                            BoxShadow(
                                              color: Colors.black.withValues(alpha: 0.16),
                                              blurRadius: 6,
                                              offset: const Offset(0, 2),
                                            ),
                                          ],
                                        ),
                                        child: Text(
                                          item.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.labelSmall?.copyWith(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: isDark ? Colors.white : AppColors.lightTextPrimary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              );
            },
          ),

        // Centered Circular Glowing Fintech Action Button docked neatly inside the BottomAppBar notch
        Positioned(
          left: (MediaQuery.sizeOf(context).width - fabSize) / 2,
          bottom: fabCenterFromBottom - (fabSize / 2),
          child: Tooltip(
            message: tooltip,
            child: Material(
              color: Colors.transparent,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onPrimaryTap,
                child: AnimatedBuilder(
                  animation: _dialCtrl,
                  builder: (context, child) {
                    return Container(
                      width: fabSize,
                      height: fabSize,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          colors: _dialOpen
                              ? const [Color(0xFF334155), Color(0xFF0F172A)]
                              : const [Color(0xFF0F766E), Color(0xFF14B8A6), Color(0xFF0284C7)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        border: Border.all(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.22)
                              : Colors.white.withValues(alpha: 0.85),
                          width: 2.2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: (_dialOpen ? Colors.black : AppColors.primary)
                                .withValues(alpha: 0.42),
                            blurRadius: 16,
                            spreadRadius: 1,
                            offset: const Offset(0, 5),
                          ),
                        ],
                      ),
                      child: Transform.rotate(
                        angle: _dialCtrl.value * (math.pi / 4),
                        child: Icon(
                          fabIcon,
                          color: Colors.white,
                          size: 30,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _NavBarItem extends StatelessWidget {
  const _NavBarItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final activeColor = theme.colorScheme.primary;
    final inactiveColor = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: selected ? activeColor.withValues(alpha: 0.14) : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                selected ? selectedIcon : icon,
                size: 21,
                color: selected ? activeColor : inactiveColor,
              ),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 10,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? activeColor : inactiveColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
