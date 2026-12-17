import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/financial_engine/ledger_models.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../../shared/widgets/mizan_brand.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../auth/data/auth_repository.dart';
import '../../settings/presentation/preferences_controller.dart';
import '../../transactions/data/transactions_repository.dart';
import '../../transactions/domain/transaction_model.dart';
import '../../transactions/presentation/transaction_detail_sheet.dart';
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
    final period = ref.watch(dashboardPeriodProvider);
    final summaryAsync = ref.watch(dashboardSummaryProvider);
    final accountsAsync = ref.watch(activeAccountsProvider);
    final spendingAsync = ref.watch(spendingByCategoryProvider);
    final seriesAsync = ref.watch(monthlyCashflowSeriesProvider);
    final recentAsync = ref.watch(_recentTransactionsProvider);
    final theme = Theme.of(context);

    final periodLabel = period.mode == DashboardPeriodMode.monthly
        ? DateFormat.yMMMM(l10n.locale.languageCode).format(DateTime(period.year, period.month))
        : '${period.year}';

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
            icon: const Icon(Icons.settings_outlined),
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
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 108),
          children: [
            // Period Selector Bar (Monthly / Yearly + arrows)
            MizanPeriodSwitcherBar(
              mode: period.mode,
              periodLabel: periodLabel,
              onModeChanged: (m) => ref.read(dashboardPeriodProvider.notifier).setMode(m),
              onPrevious: () => ref.read(dashboardPeriodProvider.notifier).previous(),
              onNext: () => ref.read(dashboardPeriodProvider.notifier).next(),
            ),
            const SizedBox(height: 12),

            // Net Worth Hero Card + Position Metrics
            summaryAsync.when(
              loading: () => const MizanCard(
                padding: EdgeInsets.all(28),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => ErrorStateView(
                message: e.toString(),
                onRetry: () => ref.invalidate(dashboardSummaryProvider),
              ),
              data: (summary) => Column(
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
                            padding: const EdgeInsets.all(22),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      l10n.t('net_worth'),
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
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
                                const SizedBox(height: 8),
                                AmountText(
                                  money: summary.netWorth,
                                  color: Colors.white,
                                  style: theme.textTheme.headlineLarge?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 18),
                                Row(
                                  children: [
                                    Expanded(
                                      child: _HeroStat(
                                        label: l10n.t('total_assets'),
                                        child: AmountText(
                                          money: summary.totalAssets,
                                          color: Colors.white,
                                          style: theme.textTheme.titleSmall,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: _HeroStat(
                                        label: l10n.t('total_liabilities'),
                                        child: AmountText(
                                          money: summary.totalLiabilities,
                                          color: const Color(0xFFFECACA),
                                          style: theme.textTheme.titleSmall,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Cash Flow + Debts KPI Grid
                  MizanFadeSlide(
                    delayMs: 80,
                    offsetY: 12,
                    child: LayoutBuilder(
                    builder: (context, constraints) {
                      final cols = constraints.maxWidth >= 700 ? 5 : 2;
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
                          label: l10n.t('net_cash_flow'),
                          icon: Icons.trending_up_rounded,
                          color: summary.netCashFlow.isNegative
                              ? AppColors.expense
                              : AppColors.primary,
                          child: AmountText(
                            money: summary.netCashFlow,
                            signed: true,
                            colorize: true,
                          ),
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
                          childAspectRatio: cols == 5 ? 1.55 : 1.95,
                        ),
                        itemBuilder: (_, i) => cards[i],
                      );
                    },
                  ),
                  ),
                ],
              ),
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
                  final spendingCard = _SpendingChartCard(
                    title: l10n.t('spending_by_category'),
                    asyncSlices: spendingAsync,
                    isArabic: l10n.isArabic,
                  );
                  final cashflowCard = _CashflowBarChartCard(
                    title: '${l10n.t('income_vs_expenses')} (${period.year})',
                    asyncSeries: seriesAsync,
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
                    final isIncome = t.entryType == JournalEntryType.income ||
                        t.entryType == JournalEntryType.debtCollection ||
                        t.entryType == JournalEntryType.debtBorrowed;
                    final isTransfer = t.entryType == JournalEntryType.transfer;
                    final isNeutral = t.entryType == JournalEntryType.openingBalance ||
                        t.entryType == JournalEntryType.adjustment ||
                        t.entryType == JournalEntryType.reversal;
                    final color = isNeutral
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

class _SpendingChartCard extends StatelessWidget {
  const _SpendingChartCard({
    required this.title,
    required this.asyncSlices,
    required this.isArabic,
  });

  final String title;
  final AsyncValue<List<CategorySpendingSlice>> asyncSlices;
  final bool isArabic;

  @override
  Widget build(BuildContext context) {
    return MizanCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          asyncSlices.when(
            loading: () => const SizedBox(height: 180, child: Center(child: CircularProgressIndicator())),
            error: (e, _) => Text(e.toString()),
            data: (slices) {
              if (slices.isEmpty) {
                return const SizedBox(
                  height: 140,
                  child: Center(child: Text('No expenses recorded in this period.')),
                );
              }
              return Column(
                children: [
                  SizedBox(
                    height: 180,
                    child: PieChart(
                      PieChartData(
                        centerSpaceRadius: 44,
                        sectionsSpace: 2,
                        sections: slices.take(6).map((s) {
                          final val = double.tryParse(s.totalAmount.toDbString()) ?? 0;
                          return PieChartSectionData(
                            value: val,
                            color: AppColors.parseHex(s.colorHex),
                            radius: 42,
                            showTitle: false,
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  ...slices.take(5).map((s) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: AppColors.parseHex(s.colorHex),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(child: Text(s.localizedName(isArabic))),
                            AmountText(
                              money: s.totalAmount,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ],
                        ),
                      )),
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
  });

  final String title;
  final AsyncValue<List<MonthlyCashflowPoint>> asyncSeries;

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
                return const SizedBox(height: 140, child: Center(child: Text('No data yet.')));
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
