import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/update/app_update_service.dart';
import '../../../domain/financial_engine/ledger_models.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../../shared/widgets/mizan_brand.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../auth/data/auth_repository.dart';
import '../../projects/domain/project_icons.dart';
import '../../settings/presentation/app_update_widgets.dart';
import '../../settings/presentation/preferences_controller.dart';
import '../../transactions/data/transactions_repository.dart';
import '../../transactions/domain/transaction_model.dart';
import '../../transactions/presentation/transaction_detail_sheet.dart';
import '../../transactions/presentation/transactions_screen.dart';
import '../data/dashboard_repository.dart';

final _recentTransactionsProvider = FutureProvider<List<TransactionRecord>>((ref) async {
  final user = ref.watch(currentUserProvider);
  ref.watch(transactionsRevisionProvider);
  if (user == null) return [];
  return ref.watch(transactionsRepositoryProvider).fetchTransactions(
        filter: const TransactionFilter(),
        page: 0,
        pageSize: 6,
      );
});

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final prefs = ref.watch(preferencesProvider);
    final hasAppUpdate = ref.watch(appUpdateControllerProvider.select((s) => s.hasUpdate));
    final summaryAsync = ref.watch(homeDashboardSummaryProvider);
    final accountsAsync = ref.watch(activeAccountsProvider);
    final spendingAsync = ref.watch(homeSpendingByProjectProvider);
    final seriesAsync = ref.watch(homeMonthlyCashflowSeriesProvider);
    final recentAsync = ref.watch(_recentTransactionsProvider);
    final theme = Theme.of(context);
    final currentYear = DateTime.now().year;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const MizanLogoBadge(size: 34),
            const SizedBox(width: 10),
            Text(l10n.t('app_name')),
          ],
        ),
        actions: [
          IconButton(
            tooltip: l10n.t('hide_balances'),
            onPressed: () =>
                ref.read(preferencesProvider.notifier).setHideBalances(!prefs.hideBalances),
            icon: Icon(
              prefs.hideBalances ? Icons.visibility_off_outlined : Icons.visibility_outlined,
            ),
          ),
          IconButton(
            tooltip: l10n.t('nav_settings'),
            onPressed: () => context.push('/settings'),
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(Icons.settings_outlined),
                if (hasAppUpdate)
                  Positioned(
                    top: -2,
                    right: -2,
                    child: Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: AppColors.expense,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: theme.colorScheme.surface,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          invalidateFinancialProviders(ref);
          ref.invalidate(_recentTransactionsProvider);
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 108),
          children: [
            const HomeUpdateBanner(),
            // Net Worth Hero Card + All-Time Position & Cash Flow Metrics
            summaryAsync.when(
              loading: () => const MizanCard(
                padding: EdgeInsets.all(28),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => ErrorStateView(
                message: e.toString(),
                onRetry: () => ref.invalidate(homeDashboardSummaryProvider),
              ),
              data: (summary) {
                final totalAccountsBalance = summary.accountAssets - summary.accountLiabilities;
                return Column(
                children: [
                  MizanFadeSlide(
                    offsetY: 14,
                    child: Container(
                      width: double.infinity,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF0F766E), Color(0xFF0D9488), Color(0xFF0284C7)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF0F766E).withValues(alpha: 0.28),
                            blurRadius: 20,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: Stack(
                        children: [
                          Positioned(
                            top: -36,
                            right: -28,
                            child: Container(
                              width: 140,
                              height: 140,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white.withValues(alpha: 0.08),
                              ),
                            ),
                          ),
                          Positioned(
                            bottom: -48,
                            left: -20,
                            child: Container(
                              width: 120,
                              height: 120,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white.withValues(alpha: 0.06),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(6),
                                          decoration: BoxDecoration(
                                            color: Colors.white.withValues(alpha: 0.16),
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          child: const Icon(
                                            Icons.account_balance_wallet_rounded,
                                            color: Colors.white,
                                            size: 16,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          l10n.isArabic
                                              ? 'إجمالي الحسابات المالية'
                                              : 'Total Accounts Balance',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                    Container(
                                      padding:
                                          const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(alpha: 0.18),
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Text(
                                        summary.currencyCode,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                AmountText(
                                  money: totalAccountsBalance,
                                  color: totalAccountsBalance.isNegative
                                      ? const Color(0xFFFECACA)
                                      : Colors.white,
                                  style: theme.textTheme.headlineLarge?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.5,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: Colors.white.withValues(alpha: 0.12),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: _HeroStat(
                                          label: l10n.t('net_worth'),
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            alignment: AlignmentDirectional.centerStart,
                                            child: AmountText(
                                              money: summary.netWorth,
                                              color: summary.netWorth.isNegative
                                                  ? const Color(0xFFFECACA)
                                                  : Colors.white,
                                              style: theme.textTheme.titleSmall,
                                            ),
                                          ),
                                        ),
                                      ),
                                      Container(
                                        width: 1,
                                        height: 28,
                                        margin: const EdgeInsets.symmetric(horizontal: 8),
                                        color: Colors.white.withValues(alpha: 0.18),
                                      ),
                                      Expanded(
                                        child: _HeroStat(
                                          label: l10n.t('total_assets'),
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            alignment: AlignmentDirectional.centerStart,
                                            child: AmountText(
                                              money: summary.totalAssets,
                                              color: Colors.white,
                                              style: theme.textTheme.titleSmall,
                                            ),
                                          ),
                                        ),
                                      ),
                                      Container(
                                        width: 1,
                                        height: 28,
                                        margin: const EdgeInsets.symmetric(horizontal: 8),
                                        color: Colors.white.withValues(alpha: 0.18),
                                      ),
                                      Expanded(
                                        child: _HeroStat(
                                          label: l10n.t('total_liabilities'),
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            alignment: AlignmentDirectional.centerStart,
                                            child: AmountText(
                                              money: summary.totalLiabilities,
                                              color: const Color(0xFFFECACA),
                                              style: theme.textTheme.titleSmall,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Symmetrical 2x2 KPI Grid (Income, Expenses, Owed to Me, I Owe)
                  MizanFadeSlide(
                    delayMs: 80,
                    offsetY: 12,
                    child: LayoutBuilder(
                    builder: (context, constraints) {
                      final cols = constraints.maxWidth >= 700 ? 4 : 2;
                      final cards = [
                        _KpiCard(
                          label: l10n.t('monthly_income'),
                          icon: Icons.south_west_rounded,
                          color: AppColors.income,
                          child: AmountText(money: summary.periodIncome, color: AppColors.income),
                        ),
                        _KpiCard(
                          label: l10n.t('monthly_expenses'),
                          icon: Icons.north_east_rounded,
                          color: AppColors.expense,
                          child: AmountText(money: summary.periodExpenses, color: AppColors.expense),
                        ),
                        _KpiCard(
                          label: l10n.t('money_owed_to_me'),
                          icon: Icons.call_received_rounded,
                          color: AppColors.debtOwedToMe,
                          child: AmountText(
                            money: summary.moneyOwedToMe,
                            color: AppColors.debtOwedToMe,
                          ),
                        ),
                        _KpiCard(
                          label: l10n.t('money_i_owe'),
                          icon: Icons.call_made_rounded,
                          color: AppColors.debtIOwe,
                          child: AmountText(money: summary.moneyIOwe, color: AppColors.debtIOwe),
                        ),
                      ];

                      return GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: cards.length,
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: cols,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                          childAspectRatio: cols == 4 ? 1.65 : 1.95,
                        ),
                        itemBuilder: (_, i) => cards[i],
                      );
                    },
                  ),
                  ),
                ],
              );
              },
            ),

            const SizedBox(height: 22),

            // Accounts Strip
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  l10n.t('your_accounts'),
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                TextButton(
                  onPressed: () => context.go('/accounts'),
                  child: Text(l10n.t('see_all')),
                ),
              ],
            ),
            const SizedBox(height: 6),
            accountsAsync.when(
              loading: () => const SizedBox(height: 110, child: Center(child: CircularProgressIndicator())),
              error: (e, _) => Text(e.toString()),
              data: (accounts) {
                if (accounts.isEmpty) {
                  return MizanCard(
                    onTap: () => context.go('/accounts'),
                    child: ListTile(
                      leading: const Icon(Icons.add_circle_outline, color: AppColors.primary),
                      title: Text(l10n.t('no_accounts_title')),
                      subtitle: Text(l10n.t('no_accounts_desc')),
                    ),
                  );
                }
                return SizedBox(
                  height: 118,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: accounts.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (context, index) {
                      final acc = accounts[index];
                      final accent = AppColors.parseHex(acc.colorHex);
                      return SizedBox(
                        width: 195,
                        child: MizanCard(
                          onTap: () => context.push('/accounts/${acc.id}'),
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  Icon(accountTypeIcon(acc.type), color: accent, size: 20),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      acc.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              AmountText(
                                money: acc.balance,
                                colorize: true,
                                style: theme.textTheme.titleMedium,
                              ),
                              Text(
                                '${accountTypeLabel(l10n, acc.type)} • ${acc.currencyCode}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),

            const SizedBox(height: 22),

            // Charts Section (Responsive side-by-side on wide screens)
            MizanFadeSlide(
              delayMs: 140,
              offsetY: 12,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final spendingCard = _SpendingByProjectChartCard(
                    title: l10n.isArabic ? 'الإنفاق حسب المشاريع' : 'Spending by Project',
                    asyncSlices: spendingAsync,
                    isArabic: l10n.isArabic,
                    onSliceTap: (slice) {
                      if (slice.isUnassigned) {
                        ref.read(pendingTransactionFilterProvider.notifier).setFilter(
                              const TransactionFilter(
                                entryType: JournalEntryType.expense,
                                withoutProjectOnly: true,
                              ),
                            );
                        context.go('/transactions');
                      } else {
                        context.push('/projects/${slice.projectId}');
                      }
                    },
                  );
                  final cashflowCard = _CashflowBarChartCard(
                    title: '${l10n.t('income_vs_expenses')} ($currentYear)',
                    asyncSeries: seriesAsync,
                    isArabic: l10n.isArabic,
                  );
                  if (constraints.maxWidth >= 820) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: spendingCard),
                        const SizedBox(width: 14),
                        Expanded(child: cashflowCard),
                      ],
                    );
                  }
                  return Column(
                    children: [
                      spendingCard,
                      const SizedBox(height: 14),
                      cashflowCard,
                    ],
                  );
                },
              ),
            ),

            const SizedBox(height: 22),

            // Recent Transactions
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  l10n.t('recent_transactions'),
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                TextButton(
                  onPressed: () => context.go('/transactions'),
                  child: Text(l10n.t('see_all')),
                ),
              ],
            ),
            const SizedBox(height: 6),
            recentAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Text(e.toString()),
              data: (txns) {
                if (txns.isEmpty) {
                  return MizanCard(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(l10n.t('no_transactions_desc')),
                    ),
                  );
                }
                return Column(
                  children: txns.map((t) {
                    final isCircle = t.entryType == JournalEntryType.circleContribution ||
                        t.entryType == JournalEntryType.circlePayout;
                    final isIncome = t.entryType == JournalEntryType.income ||
                        t.entryType == JournalEntryType.debtCollection ||
                        t.entryType == JournalEntryType.debtBorrowed;
                    final isTransfer = t.entryType == JournalEntryType.transfer;
                    final isNeutral = t.entryType == JournalEntryType.openingBalance ||
                        t.entryType == JournalEntryType.adjustment ||
                        t.entryType == JournalEntryType.reversal;
                    final color = isCircle
                        ? (t.entryType == JournalEntryType.circlePayout
                            ? const Color(0xFF0284C7)
                            : const Color(0xFF0F766E))
                        : isNeutral
                            ? AppColors.primary
                            : (isTransfer
                                ? AppColors.transfer
                                : (isIncome ? AppColors.income : AppColors.expense));
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: MizanCard(
                        onTap: () => showModalBottomSheet<void>(
                          context: context,
                          useRootNavigator: true,
                          isScrollControlled: true,
                          useSafeArea: true,
                          builder: (_) => TransactionDetailSheet(transaction: t),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    t.description.isEmpty ? t.entryType.dbValue : t.description,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    '${t.accountName ?? ''} • ${DateFormat.MMMd(l10n.locale.languageCode).format(t.entryDate.toLocal())}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            AmountText(money: t.amount, color: color, style: theme.textTheme.titleSmall),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroStat extends StatelessWidget {
  const _HeroStat({required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
        const SizedBox(height: 2),
        child,
      ],
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.label,
    required this.icon,
    required this.color,
    required this.child,
  });

  final String label;
  final IconData icon;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MizanCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
            ],
          ),
          child,
        ],
      ),
    );
  }
}

class _SpendingByProjectChartCard extends StatelessWidget {
  const _SpendingByProjectChartCard({
    required this.title,
    required this.asyncSlices,
    required this.isArabic,
    required this.onSliceTap,
  });

  final String title;
  final AsyncValue<List<ProjectSpendingSlice>> asyncSlices;
  final bool isArabic;
  final void Function(ProjectSpendingSlice slice) onSliceTap;

  /// High-contrast qualitative palette so adjacent donut slices are always immediately distinguishable.
  static const List<Color> _distinctPalette = [
    Color(0xFF0284C7), // Ocean Blue
    Color(0xFFF59E0B), // Warm Amber
    Color(0xFF7C3AED), // Royal Purple
    Color(0xFFE11D48), // Crimson Rose
    Color(0xFF0D9488), // Mizan Teal
    Color(0xFFEA580C), // Vibrant Orange
    Color(0xFF4F46E5), // Indigo
    Color(0xFF10B981), // Emerald Green
    Color(0xFFDB2777), // Magenta Pink
    Color(0xFF0891B2), // Deep Cyan
    Color(0xFF65A30D), // Lime Green
    Color(0xFF64748B), // Slate Gray
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MizanCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          asyncSlices.when(
            loading: () => const SizedBox(height: 180, child: Center(child: CircularProgressIndicator())),
            error: (e, _) => Text(e.toString()),
            data: (slices) {
              if (slices.isEmpty) {
                return SizedBox(
                  height: 140,
                  child: Center(
                    child: Text(
                      isArabic ? 'لا توجد مصروفات مسجلة بعد.' : 'No expenses recorded yet.',
                    ),
                  ),
                );
              }

              final displayed = slices.take(10).toList();
              final values = displayed
                  .map((s) => double.tryParse(s.totalAmount.toDbString()) ?? 0.0)
                  .toList();
              final totalVal = values.fold<double>(0.0, (a, b) => a + b);

              Color sliceColorAt(int i) => displayed[i].isUnassigned
                  ? const Color(0xFF64748B)
                  : _distinctPalette[i % _distinctPalette.length];

              return Column(
                children: [
                  SizedBox(
                    height: 205,
                    child: PieChart(
                      PieChartData(
                        centerSpaceRadius: 46,
                        sectionsSpace: 2.5,
                        pieTouchData: PieTouchData(
                          touchCallback: (event, response) {
                            if (event is FlTapUpEvent && response?.touchedSection != null) {
                              final idx = response!.touchedSection!.touchedSectionIndex;
                              if (idx >= 0 && idx < displayed.length) {
                                onSliceTap(displayed[idx]);
                              }
                            }
                          },
                        ),
                        sections: [
                          for (int i = 0; i < displayed.length; i++)
                            PieChartSectionData(
                              value: values[i],
                              color: sliceColorAt(i),
                              radius: 48,
                              showTitle: totalVal > 0 && (values[i] / totalVal) >= 0.07,
                              title: totalVal > 0
                                  ? '${((values[i] / totalVal) * 100).round()}%'
                                  : '',
                              titleStyle: const TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  for (int i = 0; i < displayed.length; i++)
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => onSliceTap(displayed[i]),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                        child: Row(
                          children: [
                            Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                color: sliceColorAt(i).withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(7),
                              ),
                              child: Icon(
                                displayed[i].isUnassigned
                                    ? Icons.folder_off_outlined
                                    : projectIconData(displayed[i].icon),
                                size: 14,
                                color: sliceColorAt(i),
                              ),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    displayed[i].localizedName(isArabic),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                  if (displayed[i].isUnassigned)
                                    Text(
                                      isArabic
                                          ? 'اضغط لعرض المعاملات غير المضافة لمشاريع (${displayed[i].transactionCount})'
                                          : 'Tap to assign ${displayed[i].transactionCount} unassigned expense(s)',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        color: theme.colorScheme.primary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (totalVal > 0) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: sliceColorAt(i).withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '${((values[i] / totalVal) * 100).toStringAsFixed(1)}%',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: sliceColorAt(i),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            AmountText(
                              money: displayed[i].totalAmount,
                              style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 18,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _CashflowBarChartCard extends StatelessWidget {
  const _CashflowBarChartCard({
    required this.title,
    required this.asyncSeries,
    required this.isArabic,
  });

  final String title;
  final AsyncValue<List<MonthlyCashflowPoint>> asyncSeries;
  final bool isArabic;

  @override
  Widget build(BuildContext context) {
    return MizanCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          asyncSeries.when(
            loading: () => const SizedBox(height: 200, child: Center(child: CircularProgressIndicator())),
            error: (e, _) => Text(e.toString()),
            data: (series) {
              if (series.isEmpty) {
                return SizedBox(
                  height: 140,
                  child: Center(
                    child: Text(isArabic ? 'لا توجد بيانات بعد.' : 'No data yet.'),
                  ),
                );
              }
              return SizedBox(
                height: 210,
                child: BarChart(
                  BarChartData(
                    gridData: const FlGridData(show: true, drawVerticalLine: false),
                    borderData: FlBorderData(show: false),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          getTitlesWidget: (v, _) {
                            final m = v.toInt();
                            if (m < 1 || m > 12) return const SizedBox.shrink();
                            return Text('$m', style: const TextStyle(fontSize: 10));
                          },
                        ),
                      ),
                    ),
                    barGroups: series.map((p) {
                      final inc = double.tryParse(p.incomeTotal.toDbString()) ?? 0;
                      final exp = double.tryParse(p.expenseTotal.toDbString()) ?? 0;
                      return BarChartGroupData(
                        x: p.monthNum,
                        barsSpace: 2,
                        barRods: [
                          BarChartRodData(toY: inc, color: AppColors.income, width: 6),
                          BarChartRodData(toY: exp, color: AppColors.expense, width: 6),
                        ],
                      );
                    }).toList(),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
