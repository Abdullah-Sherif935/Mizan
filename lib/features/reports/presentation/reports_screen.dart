import 'package:decimal/decimal.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/financial_engine/ledger_models.dart';
import '../../../domain/financial_engine/money.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../../shared/widgets/mizan_brand.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../auth/data/auth_repository.dart';
import '../../budgets/data/budgets_repository.dart';
import '../../dashboard/data/dashboard_repository.dart';
import '../../projects/data/projects_repository.dart';
import '../../recurring/data/recurring_repository.dart';
import '../../savings_goals/data/savings_goals_repository.dart';
import '../../transactions/data/transactions_repository.dart';
import '../../transactions/domain/transaction_model.dart';
import '../../transactions/presentation/transaction_detail_sheet.dart';
import '../../transactions/presentation/transactions_screen.dart';
import '../data/export_service.dart';

enum _ReportPeriodMode { monthly, yearly, all }

enum _BreakdownMode { category, project }

const _kChartPalette = <Color>[
  Color(0xFF0284C7), // Ocean Blue
  Color(0xFFF59E0B), // Amber Gold
  Color(0xFF7C3AED), // Vivid Purple
  Color(0xFFE11D48), // Crimson Rose
  Color(0xFF0D9488), // Teal
  Color(0xFFEA580C), // Burnt Orange
  Color(0xFF4F46E5), // Indigo
  Color(0xFF16A34A), // Emerald
  Color(0xFFDB2777), // Magenta
  Color(0xFF0891B2), // Cyan
  Color(0xFF65A30D), // Lime
  Color(0xFF64748B), // Slate
];

final _reportTopExpensesProvider = FutureProvider<List<TransactionRecord>>((ref) async {
  final user = ref.watch(currentUserProvider);
  ref.watch(transactionsRevisionProvider);
  if (user == null) return [];
  final period = ref.watch(dashboardPeriodProvider);
  final filter = period.isAllTime
      ? const TransactionFilter(
          entryType: JournalEntryType.expense,
          sortOrder: TransactionSortOrder.amountDesc,
        )
      : (period.mode == DashboardPeriodMode.monthly
          ? TransactionFilter(
              year: period.year,
              month: period.month,
              entryType: JournalEntryType.expense,
              sortOrder: TransactionSortOrder.amountDesc,
            )
          : TransactionFilter(
              year: period.year,
              entryType: JournalEntryType.expense,
              sortOrder: TransactionSortOrder.amountDesc,
            ));
  return ref.watch(transactionsRepositoryProvider).fetchTransactions(
        filter: filter,
        page: 0,
        pageSize: 5,
      );
});

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  _BreakdownMode _breakdownMode = _BreakdownMode.category;
  bool _exporting = false;

  _ReportPeriodMode _currentMode(DashboardPeriod p) {
    if (p.isAllTime) return _ReportPeriodMode.all;
    return p.mode == DashboardPeriodMode.yearly
        ? _ReportPeriodMode.yearly
        : _ReportPeriodMode.monthly;
  }

  TransactionFilter _periodTxnFilter(DashboardPeriod p) {
    if (p.isAllTime) return const TransactionFilter();
    if (p.mode == DashboardPeriodMode.monthly) {
      return TransactionFilter(year: p.year, month: p.month);
    }
    return TransactionFilter(year: p.year);
  }

  String _periodLabel(DashboardPeriod p, AppLocalizations l10n) {
    if (p.isAllTime) return l10n.isArabic ? 'كل الأوقات' : 'All-Time';
    if (p.mode == DashboardPeriodMode.monthly) {
      return DateFormat.yMMMM(l10n.locale.languageCode).format(DateTime(p.year, p.month));
    }
    return '${p.year}';
  }

  String _prevPeriodName(DashboardPeriod p, AppLocalizations l10n) {
    final prev = p.previousPeriod;
    if (prev == null) return '';
    if (prev.mode == DashboardPeriodMode.monthly) {
      return DateFormat.MMMM(l10n.locale.languageCode).format(DateTime(prev.year, prev.month));
    }
    return '${prev.year}';
  }

  void _notifyExportDone(ExportResult result, AppLocalizations l10n) {
    if (!mounted || !result.savedToDeviceDownloads) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 5),
        content: Text(
          l10n.isArabic
              ? 'تم تنزيل الملف في التنزيلات (Downloads/Mizan): ${result.fileName}'
              : 'Downloaded to Downloads/Mizan: ${result.fileName}',
        ),
        action: result.savedUri != null
            ? SnackBarAction(
                label: l10n.isArabic ? 'فتح' : 'Open',
                onPressed: () => const ExportService().openSavedFile(result),
              )
            : null,
      ),
    );
  }

  Future<void> _exportPdf(DashboardSummary? summary, DashboardPeriod period, AppLocalizations l10n) async {
    if (summary == null || _exporting) return;
    setState(() => _exporting = true);
    try {
      final accounts = ref.read(activeAccountsProvider).asData?.value ?? [];
      final txns = await ref.read(transactionsRepositoryProvider).fetchTransactions(
            filter: _periodTxnFilter(period),
            page: 0,
            pageSize: 200,
          );
      final res = await const ExportService().sharePdfReport(
        summary: summary,
        accounts: accounts,
        transactions: txns,
        periodLabel: _periodLabel(period, l10n),
        isArabic: l10n.isArabic,
      );
      _notifyExportDone(res, l10n);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportCsv(DashboardPeriod period, AppLocalizations l10n) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final txns = await ref.read(transactionsRepositoryProvider).fetchTransactions(
            filter: _periodTxnFilter(period),
            page: 0,
            pageSize: 500,
          );
      final res = await const ExportService().shareCsv(txns);
      _notifyExportDone(res, l10n);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _jumpToFilteredTransactions({
    required DashboardPeriod period,
    String? categoryId,
    String? projectId,
    bool withoutProjectOnly = false,
  }) {
    final base = _periodTxnFilter(period);
    ref.read(pendingTransactionFilterProvider.notifier).setFilter(
          base.copyWith(
            entryType: JournalEntryType.expense,
            categoryId: categoryId,
            projectId: projectId,
            withoutProjectOnly: withoutProjectOnly,
          ),
        );
    context.go('/transactions');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final period = ref.watch(dashboardPeriodProvider);
    final mode = _currentMode(period);
    final periodLabel = _periodLabel(period, l10n);

    final summaryAsync = ref.watch(dashboardSummaryProvider);
    final prevSummaryAsync = ref.watch(previousPeriodSummaryProvider);
    final catSpendingAsync = ref.watch(spendingByCategoryProvider);
    final projSpendingAsync = ref.watch(spendingByProjectProvider);
    final seriesAsync = ref.watch(monthlyCashflowSeriesProvider);
    final topExpensesAsync = ref.watch(_reportTopExpensesProvider);
    final budgetsAsync = ref.watch(budgetProgressProvider);
    final goalsAsync = ref.watch(savingsGoalsProvider);
    final projectsAsync = ref.watch(projectsListProvider);
    final recurringAsync = ref.watch(recurringRulesProvider);

    final summary = summaryAsync.asData?.value;
    final prevSummary = prevSummaryAsync.asData?.value;
    final catSlices = catSpendingAsync.asData?.value ?? const <CategorySpendingSlice>[];
    final projSlices = projSpendingAsync.asData?.value ?? const <ProjectSpendingSlice>[];
    final topExpenses = topExpensesAsync.asData?.value ?? const <TransactionRecord>[];
    final budgets = budgetsAsync.asData?.value ?? const <BudgetProgressItem>[];

    // Compute exact real insights
    final insights = <_InsightItem>[];
    if (summary != null) {
      final curExp = double.tryParse(summary.periodExpenses.toDbString()) ?? 0.0;
      final curInc = double.tryParse(summary.periodIncome.toDbString()) ?? 0.0;

      // 1. Period-over-period comparison
      if (!period.isAllTime && prevSummary != null) {
        final prevExp = double.tryParse(prevSummary.periodExpenses.toDbString()) ?? 0.0;
        final prevName = _prevPeriodName(period, l10n);
        if (prevExp > 0 && curExp > 0) {
          final diff = summary.periodExpenses - prevSummary.periodExpenses;
          final pct = ((curExp - prevExp).abs() / prevExp * 100).round();
          if (curExp < prevExp) {
            insights.add(_InsightItem(
              icon: Icons.trending_down_rounded,
              color: AppColors.income,
              title: l10n.isArabic
                  ? 'انخفاض الإنفاق بنسبة $pct% عن $prevName'
                  : 'Spending down $pct% vs $prevName',
              subtitle: l10n.isArabic
                  ? 'وفّرت ${diff.abs().format(locale: 'ar')} مقارنةً بالفترة السابقة.'
                  : 'You saved ${diff.abs().format()} compared to $prevName.',
            ));
          } else if (curExp > prevExp) {
            insights.add(_InsightItem(
              icon: Icons.trending_up_rounded,
              color: AppColors.expense,
              title: l10n.isArabic
                  ? 'ارتفاع الإنفاق بنسبة $pct% عن $prevName'
                  : 'Spending up $pct% vs $prevName',
              subtitle: l10n.isArabic
                  ? 'زيادة قدرها ${diff.format(locale: 'ar')} مقارنةً بالفترة السابقة.'
                  : 'Increased by ${diff.format()} compared to $prevName.',
            ));
          }
        }
      }

      // 2. Savings Rate health insight
      if (curInc > 0) {
        final savingsRate = ((curInc - curExp) / curInc) * 100;
        if (savingsRate >= 20) {
          insights.add(_InsightItem(
            icon: Icons.savings_rounded,
            color: AppColors.income,
            title: l10n.isArabic
                ? 'معدل ادخار ممتاز (${savingsRate.toStringAsFixed(1)}%)'
                : 'Strong Savings Rate (${savingsRate.toStringAsFixed(1)}%)',
            subtitle: l10n.isArabic
                ? 'احتفظت بفائض ${(summary.periodIncome - summary.periodExpenses).format(locale: 'ar')} خلال هذه الفترة.'
                : 'Net surplus of ${(summary.periodIncome - summary.periodExpenses).format()} in this period.',
          ));
        } else if (savingsRate < 0) {
          insights.add(_InsightItem(
            icon: Icons.warning_amber_rounded,
            color: AppColors.expense,
            title: l10n.isArabic
                ? 'المصروفات تجاوزت الدخل في هذه الفترة'
                : 'Expenses Exceeded Income',
            subtitle: l10n.isArabic
                ? 'العجز ${(summary.periodExpenses - summary.periodIncome).format(locale: 'ar')} — راجع أعلى التصنيفات والمشاريع أدناه.'
                : 'Deficit of ${(summary.periodExpenses - summary.periodIncome).format()} — review top categories below.',
          ));
        }
      }

      // 3. Top Spending Category concentration
      if (catSlices.isNotEmpty && curExp > 0) {
        final top = catSlices.first;
        final topVal = double.tryParse(top.totalAmount.toDbString()) ?? 0.0;
        final pct = (topVal / curExp * 100).clamp(0, 100);
        insights.add(_InsightItem(
          icon: Icons.pie_chart_rounded,
          color: const Color(0xFF0284C7),
          title: l10n.isArabic
              ? 'أعلى تصنيف: «${top.localizedName(true)}» (${pct.toStringAsFixed(0)}%)'
              : 'Top Category: ${top.localizedName(false)} (${pct.toStringAsFixed(0)}%)',
          subtitle: l10n.isArabic
              ? 'إجمالي ${top.totalAmount.format(locale: 'ar')} عبر ${top.transactionCount} معاملة.'
              : 'Total ${top.totalAmount.format()} across ${top.transactionCount} transaction(s).',
          onTap: () => _jumpToFilteredTransactions(period: period, categoryId: top.categoryId),
        ));
      }

      // 4. Top Project concentration
      if (projSlices.isNotEmpty && curExp > 0) {
        final assigned = projSlices.where((p) => !p.isUnassigned).toList();
        if (assigned.isNotEmpty) {
          final topP = assigned.first;
          final val = double.tryParse(topP.totalAmount.toDbString()) ?? 0.0;
          final pct = (val / curExp * 100).clamp(0, 100);
          insights.add(_InsightItem(
            icon: Icons.architecture_rounded,
            color: const Color(0xFF7C3AED),
            title: l10n.isArabic
                ? 'أكثر مشروع استهلاكاً: «${topP.localizedName(true)}» (${pct.toStringAsFixed(0)}%)'
                : 'Top Project: ${topP.localizedName(false)} (${pct.toStringAsFixed(0)}%)',
            subtitle: l10n.isArabic
                ? 'صرف ${topP.totalAmount.format(locale: 'ar')} (${topP.transactionCount} معاملة).'
                : 'Spent ${topP.totalAmount.format()} (${topP.transactionCount} txns).',
            onTap: () => context.push('/projects/${topP.projectId}'),
          ));
        }
      }

      // 5. Budget warning insight
      final riskyBudgets = budgets.where((b) => b.isOverBudget || b.isNearLimit).toList();
      if (riskyBudgets.isNotEmpty) {
        final b = riskyBudgets.first;
        insights.add(_InsightItem(
          icon: Icons.notifications_active_rounded,
          color: b.isOverBudget ? AppColors.expense : AppColors.warning,
          title: b.isOverBudget
              ? (l10n.isArabic ? 'تجاوز ميزانية «${b.name}»' : 'Budget Exceeded: ${b.name}')
              : (l10n.isArabic ? 'اقتربت من حد ميزانية «${b.name}»' : 'Near Limit: ${b.name}'),
          subtitle: l10n.isArabic
              ? 'وصل الصرف إلى ${b.usagePct.toStringAsFixed(0)}% (${b.spentAmount.format(locale: 'ar')} من ${b.budgetAmount.format(locale: 'ar')}).'
              : 'Reached ${b.usagePct.toStringAsFixed(0)}% (${b.spentAmount.format()} of ${b.budgetAmount.format()}).',
          onTap: () => context.push('/budgets'),
        ));
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.t('reports_title')),
        actions: [
          IconButton(
            tooltip: l10n.t('export_csv'),
            onPressed: _exporting ? null : () => _exportCsv(period, l10n),
            icon: const Icon(Icons.table_chart_outlined),
          ),
          IconButton(
            tooltip: l10n.t('export_pdf'),
            onPressed: (_exporting || summary == null)
                ? null
                : () => _exportPdf(summary, period, l10n),
            icon: const Icon(Icons.picture_as_pdf_outlined),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          invalidateFinancialProviders(ref);
          ref.invalidate(_reportTopExpensesProvider);
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 110),
          children: [
            // 1. Period Filter Bar (Monthly | Yearly | All-Time) — identical UX to Transactions!
            Row(
              children: [
                SegmentedButton<_ReportPeriodMode>(
                  style: ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const WidgetStatePropertyAll(
                      EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    ),
                    textStyle: WidgetStatePropertyAll(
                      theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  segments: [
                    ButtonSegment(
                      value: _ReportPeriodMode.monthly,
                      label: Text(l10n.t('monthly')),
                    ),
                    ButtonSegment(
                      value: _ReportPeriodMode.yearly,
                      label: Text(l10n.t('yearly')),
                    ),
                    ButtonSegment(
                      value: _ReportPeriodMode.all,
                      label: Text(l10n.isArabic ? 'الكل' : 'All'),
                    ),
                  ],
                  selected: {mode},
                  onSelectionChanged: (s) {
                    final next = s.first;
                    final notifier = ref.read(dashboardPeriodProvider.notifier);
                    if (next == _ReportPeriodMode.all) {
                      notifier.setAllTime();
                    } else if (next == _ReportPeriodMode.yearly) {
                      notifier.setMode(DashboardPeriodMode.yearly);
                    } else {
                      notifier.setMode(DashboardPeriodMode.monthly);
                    }
                  },
                ),
                const Spacer(),
                if (mode == _ReportPeriodMode.all)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: isDark ? 0.22 : 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      l10n.isArabic ? 'كل الأوقات' : 'All-Time',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  )
                else
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => ref.read(dashboardPeriodProvider.notifier).previous(),
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                      Text(
                        periodLabel,
                        style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => ref.read(dashboardPeriodProvider.notifier).next(),
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 12),

            // 2. Executive Financial Health & Period Summary Card
            summaryAsync.when(
              loading: () => const MizanCard(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => ErrorStateView(
                message: e.toString(),
                onRetry: () => ref.invalidate(dashboardSummaryProvider),
              ),
              data: (s) {
                final curInc = double.tryParse(s.periodIncome.toDbString()) ?? 0.0;
                final curExp = double.tryParse(s.periodExpenses.toDbString()) ?? 0.0;
                final net = s.periodIncome - s.periodExpenses;
                final savingsPct = curInc > 0 ? ((curInc - curExp) / curInc * 100) : null;
                final totalExpCount =
                    catSlices.fold<int>(0, (acc, c) => acc + c.transactionCount);

                final avgPerTxn = totalExpCount > 0
                    ? Money.fromDecimal(
                        (s.periodExpenses.amount / Decimal.fromInt(totalExpCount))
                            .toDecimal(scaleOnInfinitePrecision: 2),
                        currencyCode: s.currencyCode,
                      )
                    : Money.zero(currencyCode: s.currencyCode);

                final dailyAvg = !period.isAllTime && period.elapsedDays > 0
                    ? Money.fromDecimal(
                        (s.periodExpenses.amount / Decimal.fromInt(period.elapsedDays))
                            .toDecimal(scaleOnInfinitePrecision: 2),
                        currencyCode: s.currencyCode,
                      )
                    : null;

                final Color healthColor;
                final String healthLabel;
                if (savingsPct == null) {
                  healthColor = AppColors.transfer;
                  healthLabel = l10n.isArabic ? 'بدون دخل مسجّل' : 'No income logged';
                } else if (savingsPct >= 20) {
                  healthColor = AppColors.income;
                  healthLabel = l10n.isArabic
                      ? 'ادخار ممتاز (${savingsPct.toStringAsFixed(0)}%)'
                      : 'Excellent (${savingsPct.toStringAsFixed(0)}%)';
                } else if (savingsPct > 0) {
                  healthColor = const Color(0xFF0284C7);
                  healthLabel = l10n.isArabic
                      ? 'ادخار جيد (${savingsPct.toStringAsFixed(0)}%)'
                      : 'Good (${savingsPct.toStringAsFixed(0)}%)';
                } else {
                  healthColor = AppColors.expense;
                  healthLabel = l10n.isArabic ? 'عجز في الفترة' : 'Period Deficit';
                }

                final surfaceBase = isDark ? AppColors.darkSurface : Colors.white;
                final tintedBg = Color.alphaBlend(
                  AppColors.primary.withValues(alpha: isDark ? 0.14 : 0.045),
                  surfaceBase,
                );

                return MizanFadeSlide(
                  offsetY: 10,
                  child: Container(
                    decoration: BoxDecoration(
                      color: tintedBg,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: isDark ? 0.28 : 0.18),
                      ),
                    ),
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              l10n.isArabic ? 'ملخص $periodLabel' : '$periodLabel Summary',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: healthColor.withValues(alpha: isDark ? 0.22 : 0.12),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Text(
                                healthLabel,
                                style: TextStyle(
                                  color: healthColor,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 11.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: _ReportMetricBox(
                                label: l10n.t('monthly_income'),
                                icon: Icons.south_west_rounded,
                                color: AppColors.income,
                                money: s.periodIncome,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _ReportMetricBox(
                                label: l10n.t('monthly_expenses'),
                                icon: Icons.north_east_rounded,
                                color: AppColors.expense,
                                money: s.periodExpenses,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.04)
                                : Colors.black.withValues(alpha: 0.025),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: _CompactStat(
                                  label: l10n.isArabic ? 'الفائض / العجز' : 'Net Surplus',
                                  child: AmountText(
                                    money: net,
                                    signed: true,
                                    colorize: true,
                                    style: theme.textTheme.bodyMedium
                                        ?.copyWith(fontWeight: FontWeight.w800),
                                  ),
                                ),
                              ),
                              if (dailyAvg != null)
                                Expanded(
                                  child: _CompactStat(
                                    label: l10n.isArabic ? 'متوسط الصرف/يوم' : 'Daily Avg',
                                    child: AmountText(
                                      money: dailyAvg,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                ),
                              Expanded(
                                child: _CompactStat(
                                  label: l10n.isArabic ? 'متوسط العملية' : 'Avg / Txn',
                                  child: AmountText(
                                    money: avgPerTxn,
                                    style: theme.textTheme.bodyMedium
                                        ?.copyWith(fontWeight: FontWeight.w800),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (savingsPct != null) ...[
                          const SizedBox(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                l10n.isArabic ? 'نسبة الادخار من الدخل' : 'Income Savings Ratio',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '${savingsPct.clamp(-999, 100).toStringAsFixed(1)}%',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: healthColor,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: LinearProgressIndicator(
                              value: (savingsPct / 100).clamp(0.0, 1.0),
                              minHeight: 7,
                              color: healthColor,
                              backgroundColor: healthColor.withValues(alpha: 0.14),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),

            // 3. Smart Financial Insights Card
            if (insights.isNotEmpty) ...[
              const SizedBox(height: 14),
              MizanFadeSlide(
                delayMs: 60,
                offsetY: 10,
                child: MizanCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.auto_awesome_rounded,
                              size: 19, color: theme.colorScheme.primary),
                          const SizedBox(width: 8),
                          Text(
                            l10n.isArabic ? 'رؤى وتحليلات ذكية' : 'Smart Financial Insights',
                            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      for (int i = 0; i < insights.length; i++) ...[
                        if (i > 0) const SizedBox(height: 8),
                        _InsightTile(item: insights[i]),
                      ],
                    ],
                  ),
                ),
              ),
            ],

            // 4. Interactive Spending Breakdown Card (Category | Project Toggle + Donut Chart)
            const SizedBox(height: 14),
            MizanFadeSlide(
              delayMs: 110,
              offsetY: 10,
              child: MizanCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            l10n.isArabic ? 'تحليل الإنفاق' : 'Spending Analysis',
                            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ),
                        SegmentedButton<_BreakdownMode>(
                          style: const ButtonStyle(
                            visualDensity: VisualDensity.compact,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: WidgetStatePropertyAll(
                              EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            ),
                          ),
                          segments: [
                            ButtonSegment(
                              value: _BreakdownMode.category,
                              label: Text(
                                l10n.isArabic ? 'التصنيفات' : 'Categories',
                                style: const TextStyle(fontSize: 11.5),
                              ),
                            ),
                            ButtonSegment(
                              value: _BreakdownMode.project,
                              label: Text(
                                l10n.isArabic ? 'المشاريع' : 'Projects',
                                style: const TextStyle(fontSize: 11.5),
                              ),
                            ),
                          ],
                          selected: {_breakdownMode},
                          onSelectionChanged: (s) => setState(() => _breakdownMode = s.first),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (_breakdownMode == _BreakdownMode.category)
                      catSpendingAsync.when(
                        loading: () => const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(child: CircularProgressIndicator()),
                        ),
                        error: (e, _) => Text(e.toString()),
                        data: (slices) => _BreakdownVisual(
                          items: slices
                              .asMap()
                              .entries
                              .map((entry) => _BreakdownRowData(
                                    label: entry.value.localizedName(l10n.isArabic),
                                    amount: entry.value.totalAmount,
                                    txCount: entry.value.transactionCount,
                                    color: _kChartPalette[entry.key % _kChartPalette.length],
                                    onTap: () => _jumpToFilteredTransactions(
                                      period: period,
                                      categoryId: entry.value.categoryId,
                                    ),
                                  ))
                              .toList(),
                          l10n: l10n,
                        ),
                      )
                    else
                      projSpendingAsync.when(
                        loading: () => const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(child: CircularProgressIndicator()),
                        ),
                        error: (e, _) => Text(e.toString()),
                        data: (slices) => _BreakdownVisual(
                          items: slices
                              .asMap()
                              .entries
                              .map((entry) => _BreakdownRowData(
                                    label: entry.value.localizedName(l10n.isArabic),
                                    amount: entry.value.totalAmount,
                                    txCount: entry.value.transactionCount,
                                    color: entry.value.isUnassigned
                                        ? const Color(0xFF64748B)
                                        : AppColors.parseHex(entry.value.colorHex),
                                    onTap: () {
                                      if (entry.value.isUnassigned) {
                                        _jumpToFilteredTransactions(
                                          period: period,
                                          withoutProjectOnly: true,
                                        );
                                      } else {
                                        context.push('/projects/${entry.value.projectId}');
                                      }
                                    },
                                  ))
                              .toList(),
                          l10n: l10n,
                        ),
                      ),
                  ],
                ),
              ),
            ),

            // 5. Monthly Cashflow Trend Bar Chart
            const SizedBox(height: 14),
            MizanFadeSlide(
              delayMs: 150,
              offsetY: 10,
              child: MizanCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          l10n.isArabic
                              ? 'الدخل مقابل المصروفات (${period.isAllTime ? DateTime.now().year : period.year})'
                              : 'Income vs Expenses (${period.isAllTime ? DateTime.now().year : period.year})',
                          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _LegendDot(color: AppColors.income, label: l10n.t('income')),
                            const SizedBox(width: 10),
                            _LegendDot(color: AppColors.expense, label: l10n.t('expense')),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    seriesAsync.when(
                      loading: () => const SizedBox(
                        height: 170,
                        child: Center(child: CircularProgressIndicator()),
                      ),
                      error: (e, _) => Text(e.toString()),
                      data: (points) {
                        var maxVal = 0.0;
                        for (final p in points) {
                          final inc = double.tryParse(p.incomeTotal.toDbString()) ?? 0;
                          final exp = double.tryParse(p.expenseTotal.toDbString()) ?? 0;
                          if (inc > maxVal) maxVal = inc;
                          if (exp > maxVal) maxVal = exp;
                        }
                        if (maxVal <= 0) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 20),
                            child: Center(
                              child: Text(
                                l10n.isArabic
                                    ? 'لا توجد حركات مالية في هذه السنة بعد.'
                                    : 'No cashflow data recorded for this year yet.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          );
                        }
                        return SizedBox(
                          height: 185,
                          child: BarChart(
                            BarChartData(
                              maxY: maxVal * 1.18,
                              borderData: FlBorderData(show: false),
                              gridData: FlGridData(
                                show: true,
                                drawVerticalLine: false,
                                horizontalInterval: maxVal / 3,
                                getDrawingHorizontalLine: (_) => FlLine(
                                  color: theme.dividerColor.withValues(alpha: 0.2),
                                  strokeWidth: 1,
                                  dashArray: [4, 4],
                                ),
                              ),
                              titlesData: FlTitlesData(
                                topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                                rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                                leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                                bottomTitles: AxisTitles(
                                  sideTitles: SideTitles(
                                    showTitles: true,
                                    getTitlesWidget: (val, _) => Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: Text(
                                        '${val.toInt()}',
                                        style: theme.textTheme.labelSmall?.copyWith(fontSize: 10),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              barGroups: points.map((p) {
                                final inc = double.tryParse(p.incomeTotal.toDbString()) ?? 0;
                                final exp = double.tryParse(p.expenseTotal.toDbString()) ?? 0;
                                return BarChartGroupData(
                                  x: p.monthNum,
                                  barsSpace: 3,
                                  barRods: [
                                    BarChartRodData(
                                      toY: inc,
                                      width: 6,
                                      color: AppColors.income,
                                      borderRadius:
                                          const BorderRadius.vertical(top: Radius.circular(4)),
                                    ),
                                    BarChartRodData(
                                      toY: exp,
                                      width: 6,
                                      color: AppColors.expense,
                                      borderRadius:
                                          const BorderRadius.vertical(top: Radius.circular(4)),
                                    ),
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
              ),
            ),

            // 6. Top 5 Largest Expenses in Period
            if (topExpenses.isNotEmpty) ...[
              const SizedBox(height: 14),
              MizanFadeSlide(
                delayMs: 180,
                offsetY: 10,
                child: MizanCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            l10n.isArabic
                                ? 'أكبر ${topExpenses.length} مصروفات في الفترة'
                                : 'Top ${topExpenses.length} Expenses',
                            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          TextButton(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                            ),
                            onPressed: () => _jumpToFilteredTransactions(period: period),
                            child: Text(l10n.t('see_all')),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      for (int i = 0; i < topExpenses.length; i++) ...[
                        if (i > 0) const Divider(height: 12),
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => showModalBottomSheet<void>(
                            context: context,
                            useRootNavigator: true,
                            isScrollControlled: true,
                            useSafeArea: true,
                            builder: (_) => TransactionDetailSheet(transaction: topExpenses[i]),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                Container(
                                  width: 26,
                                  height: 26,
                                  decoration: BoxDecoration(
                                    color: AppColors.expense.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Center(
                                    child: Text(
                                      '#${i + 1}',
                                      style: const TextStyle(
                                        color: AppColors.expense,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        topExpenses[i].description.isEmpty
                                            ? (l10n.isArabic ? 'مصروف' : 'Expense')
                                            : topExpenses[i].description,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(fontWeight: FontWeight.w700),
                                      ),
                                      Text(
                                        [
                                          if (topExpenses[i].projectName != null)
                                            topExpenses[i].projectName!,
                                          if (topExpenses[i].categoryName != null)
                                            (l10n.isArabic && topExpenses[i].categoryNameAr != null)
                                                ? topExpenses[i].categoryNameAr!
                                                : topExpenses[i].categoryName!,
                                          DateFormat.MMMd(l10n.locale.languageCode)
                                              .format(topExpenses[i].entryDate.toLocal()),
                                        ].join(' • '),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodySmall?.copyWith(
                                          color: theme.colorScheme.onSurfaceVariant,
                                          fontSize: 11.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                AmountText(
                                  money: topExpenses[i].amount,
                                  color: AppColors.expense,
                                  style: theme.textTheme.titleSmall,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],

            // 7. Export PDF / CSV Action Card
            const SizedBox(height: 14),
            MizanCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.isArabic ? 'تصدير التقرير ($periodLabel)' : 'Export Report ($periodLabel)',
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: (_exporting || summary == null)
                              ? null
                              : () => _exportPdf(summary, period, l10n),
                          icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                          label: Text(l10n.t('export_pdf')),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _exporting ? null : () => _exportCsv(period, l10n),
                          icon: const Icon(Icons.download_outlined, size: 18),
                          label: Text(l10n.t('export_csv')),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // 8. Compact Planning Tools Strip (clean, localized, zero wasted vertical space!)
            const SizedBox(height: 14),
            Text(
              l10n.isArabic ? 'أدوات التخطيط المالي' : 'Financial Planning Tools',
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _PlanningChip(
                  icon: Icons.pie_chart_outline_rounded,
                  color: AppColors.primary,
                  label: l10n.t('budgets'),
                  badge: '${budgets.length}',
                  onTap: () => context.push('/budgets'),
                ),
                _PlanningChip(
                  icon: Icons.repeat_rounded,
                  color: AppColors.transfer,
                  label: l10n.t('recurring_transactions'),
                  badge: '${(recurringAsync.asData?.value ?? const []).length}',
                  onTap: () => context.push('/recurring'),
                ),
                _PlanningChip(
                  icon: Icons.savings_outlined,
                  color: AppColors.secondary,
                  label: l10n.t('savings_goals'),
                  badge: '${(goalsAsync.asData?.value ?? const []).length}',
                  onTap: () => context.push('/goals'),
                ),
                _PlanningChip(
                  icon: Icons.architecture_outlined,
                  color: const Color(0xFF0369A1),
                  label: l10n.t('projects'),
                  badge: '${(projectsAsync.asData?.value ?? const []).length}',
                  onTap: () => context.go('/projects'),
                ),
                _PlanningChip(
                  icon: Icons.category_outlined,
                  color: const Color(0xFF7C3AED),
                  label: l10n.t('categories'),
                  onTap: () => context.push('/categories'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ReportMetricBox extends StatelessWidget {
  const _ReportMetricBox({
    required this.label,
    required this.icon,
    required this.color,
    required this.money,
  });

  final String label;
  final IconData icon;
  final Color color;
  final Money money;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.16 : 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          AmountText(
            money: money,
            color: color,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

class _CompactStat extends StatelessWidget {
  const _CompactStat({required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontSize: 10.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: child,
        ),
      ],
    );
  }
}

class _InsightItem {
  const _InsightItem({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
}

class _InsightTile extends StatelessWidget {
  const _InsightTile({required this.item});
  final _InsightItem item;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: item.color.withValues(alpha: isDark ? 0.14 : 0.07),
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: item.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: item.color.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(item.icon, size: 18, color: item.color),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.subtitle,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                            fontSize: 11.5,
                          ),
                    ),
                  ],
                ),
              ),
              if (item.onTap != null)
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BreakdownRowData {
  const _BreakdownRowData({
    required this.label,
    required this.amount,
    required this.txCount,
    required this.color,
    required this.onTap,
  });

  final String label;
  final Money amount;
  final int txCount;
  final Color color;
  final VoidCallback onTap;
}

class _BreakdownVisual extends StatelessWidget {
  const _BreakdownVisual({required this.items, required this.l10n});
  final List<_BreakdownRowData> items;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: Text(
            l10n.isArabic ? 'لا توجد مصروفات في هذه الفترة.' : 'No expenses recorded in this period.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    final totalDouble = items.fold<double>(
      0,
      (acc, i) => acc + (double.tryParse(i.amount.toDbString()) ?? 0),
    );

    return Column(
      children: [
        SizedBox(
          height: 175,
          child: PieChart(
            PieChartData(
              sectionsSpace: 2.5,
              centerSpaceRadius: 42,
              sections: items.map((item) {
                final val = double.tryParse(item.amount.toDbString()) ?? 0;
                final pct = totalDouble > 0 ? (val / totalDouble * 100) : 0;
                return PieChartSectionData(
                  value: val,
                  color: item.color,
                  radius: 44,
                  title: pct >= 7 ? '${pct.round()}%' : '',
                  titleStyle: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                );
              }).toList(),
            ),
          ),
        ),
        const SizedBox(height: 14),
        for (int i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          Builder(builder: (context) {
            final item = items[i];
            final val = double.tryParse(item.amount.toDbString()) ?? 0;
            final ratio = totalDouble > 0 ? (val / totalDouble).clamp(0.0, 1.0) : 0.0;
            final pctText = '${(ratio * 100).toStringAsFixed(1)}%';
            return InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: item.onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 11,
                          height: 11,
                          decoration: BoxDecoration(
                            color: item.color,
                            borderRadius: BorderRadius.circular(3.5),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            item.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        Text(
                          l10n.isArabic
                              ? '${item.txCount} معاملة'
                              : '${item.txCount} txns',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontSize: 10.5,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: item.color.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            pctText,
                            style: TextStyle(
                              color: item.color,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        AmountText(
                          money: item.amount,
                          style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: ratio,
                        minHeight: 5,
                        color: item.color,
                        backgroundColor: item.color.withValues(alpha: 0.12),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(label, style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }
}

class _PlanningChip extends StatelessWidget {
  const _PlanningChip({
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
    this.badge,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String? badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: color.withValues(alpha: isDark ? 0.16 : 0.09),
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: color.withValues(alpha: 0.25)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: color),
              const SizedBox(width: 6),
              Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              if (badge != null) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    badge!,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: color,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
