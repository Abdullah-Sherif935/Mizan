import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/financial_engine/ledger_models.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../transactions/data/transactions_repository.dart';
import '../../transactions/domain/transaction_model.dart';
import '../../transactions/presentation/add_transaction_sheet.dart';
import '../../transactions/presentation/transaction_detail_sheet.dart';
import '../data/projects_repository.dart';
import '../domain/project_icons.dart';

final _projectTransactionsProvider =
    FutureProvider.family<List<TransactionRecord>, String>((ref, projectId) async {
  ref.watch(transactionsRevisionProvider);
  return ref.watch(transactionsRepositoryProvider).fetchTransactions(
        filter: TransactionFilter(projectId: projectId),
        page: 0,
        pageSize: 100,
      );
});

class ProjectDetailScreen extends ConsumerWidget {
  const ProjectDetailScreen({super.key, required this.projectId});
  final String projectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final reportAsync = ref.watch(projectCostReportProvider(projectId));
    final txnsAsync = ref.watch(_projectTransactionsProvider(projectId));
    final theme = Theme.of(context);

    return reportAsync.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(
        appBar: AppBar(),
        body: ErrorStateView(
          message: e.toString(),
          onRetry: () => ref.invalidate(projectCostReportProvider(projectId)),
        ),
      ),
      data: (report) {
        final accent = AppColors.parseHex(report.colorHex);
        final accentDark = Color.lerp(accent, Colors.black, 0.28) ?? accent;
        return Scaffold(
          appBar: AppBar(
            title: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(projectIconData(report.icon), color: accent, size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    report.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            actions: [
              PopupMenuButton<ProjectStatus>(
                icon: const Icon(Icons.flag_outlined),
                tooltip: 'Change Project Status',
                onSelected: (newStatus) async {
                  await ref.read(projectsRepositoryProvider).updateProject(
                        projectId: report.projectId,
                        name: report.name,
                        description: report.description,
                        budgetAmount: report.budgetAmount,
                        status: newStatus,
                      );
                  invalidateFinancialProviders(ref);
                  ref.invalidate(projectCostReportProvider(projectId));
                },
                itemBuilder: (_) => ProjectStatus.values
                    .map((s) => PopupMenuItem(
                          value: s,
                          child: Text(l10n.t('project_status_${s.dbValue}')),
                        ))
                    .toList(),
              ),
            ],
          ),
          floatingActionButton: report.status == ProjectStatus.archived
              ? null
              : FloatingActionButton.extended(
                  onPressed: () async {
                    await showModalBottomSheet<void>(
                      context: context,
                      useRootNavigator: true,
                      isScrollControlled: true,
                      useSafeArea: true,
                      builder: (_) => AddTransactionSheet(preselectedProjectId: report.projectId),
                    );
                    ref.invalidate(projectCostReportProvider(projectId));
                    ref.invalidate(_projectTransactionsProvider(projectId));
                  },
                  icon: const Icon(Icons.add),
                  label: Text(
                    report.trackingMode.supportsIncome
                        ? l10n.t('add_transaction')
                        : l10n.t('expense'),
                  ),
                ),
          body: RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(projectCostReportProvider(projectId));
              ref.invalidate(_projectTransactionsProvider(projectId));
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
              children: [
                // Project Summary Card
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [accent, accentDark],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            report.trackingMode.supportsIncome
                                ? l10n.t('project_net_profit')
                                : l10n.t('total_project_expenses'),
                            style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w600),
                          ),
                          Wrap(
                            spacing: 6,
                            children: [
                              if (report.trackingMode.supportsIncome)
                                Chip(
                                  label: Text(
                                    l10n.t('project_mode_income_and_expense'),
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                                  ),
                                  visualDensity: VisualDensity.compact,
                                ),
                              Chip(
                                label: Text(
                                  l10n.t('project_status_${report.status.dbValue}'),
                                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      AmountText(
                        money: report.trackingMode.supportsIncome
                            ? report.netProfit
                            : report.totalExpenses,
                        signed: report.trackingMode.supportsIncome,
                        color: Colors.white,
                        style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      if (report.trackingMode.supportsIncome) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      l10n.t('project_income'),
                                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                                    ),
                                    const SizedBox(height: 2),
                                    AmountText(
                                      money: report.totalIncome,
                                      color: const Color(0xFF86EFAC),
                                      style: theme.textTheme.titleMedium
                                          ?.copyWith(fontWeight: FontWeight.w800),
                                    ),
                                    Text(
                                      l10n.isArabic
                                          ? '${report.incomeCount} عملية دخل'
                                          : '${report.incomeCount} income(s)',
                                      style: const TextStyle(color: Colors.white70, fontSize: 11),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                width: 1,
                                height: 38,
                                color: Colors.white24,
                                margin: const EdgeInsets.symmetric(horizontal: 12),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      l10n.t('total_project_expenses'),
                                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                                    ),
                                    const SizedBox(height: 2),
                                    AmountText(
                                      money: report.totalExpenses,
                                      color: const Color(0xFFFCA5A5),
                                      style: theme.textTheme.titleMedium
                                          ?.copyWith(fontWeight: FontWeight.w800),
                                    ),
                                    Text(
                                      l10n.isArabic
                                          ? '${report.expenseCount} مصروف'
                                          : '${report.expenseCount} expense(s)',
                                      style: const TextStyle(color: Colors.white70, fontSize: 11),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ] else ...[
                        const SizedBox(height: 10),
                        Text(
                          l10n.isArabic
                              ? '${report.expenseCount} مصروف • ${report.currencyCode}'
                              : '${report.expenseCount} expense(s) • ${report.currencyCode}',
                          style: const TextStyle(color: Colors.white70, fontSize: 13),
                        ),
                      ],
                      if (report.budgetAmount != null && report.remainingBudget != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          '${l10n.t('budgets')}: ${report.budgetAmount!.format()}  •  '
                          '${l10n.t('budget_remaining')}: ${report.remainingBudget!.format()}',
                          style: const TextStyle(color: Colors.white, fontSize: 13),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                // Breakdown by Category
                Text(
                  l10n.t('breakdown_by_category'),
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                MizanCard(
                  child: report.byCategory.isEmpty
                      ? Text(l10n.isArabic
                          ? 'لم يتم تسجيل مصروفات لهذا المشروع بعد.'
                          : 'No project expenses recorded yet.')
                      : Column(
                          children: report.byCategory.map((c) {
                            final color = AppColors.parseHex(c.colorHex);
                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: CircleAvatar(
                                radius: 12,
                                backgroundColor: color.withValues(alpha: 0.16),
                                child: Icon(Icons.circle, size: 8, color: color),
                              ),
                              title: Text(c.localizedLabel(l10n.isArabic),
                                  style: const TextStyle(fontWeight: FontWeight.w600)),
                              subtitle: Text(l10n.isArabic
                                  ? '${c.txCount} مصروف'
                                  : '${c.txCount} expense(s)'),
                              trailing: AmountText(money: c.totalAmount, style: theme.textTheme.titleSmall),
                            );
                          }).toList(),
                        ),
                ),
                const SizedBox(height: 16),

                // Breakdown by Financial Account (shows actual funding accounts!)
                Text(
                  l10n.t('breakdown_by_account'),
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                MizanCard(
                  child: report.byAccount.isEmpty
                      ? Text(l10n.isArabic
                          ? 'لم يتم الصرف من أي حساب بعد.'
                          : 'No accounts charged yet.')
                      : Column(
                          children: report.byAccount.map((a) {
                            final color = AppColors.parseHex(a.colorHex);
                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(Icons.account_balance_wallet_outlined, color: color),
                              title: Text(a.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                              subtitle: Text(l10n.isArabic
                                  ? '${a.txCount} عملية دفع'
                                  : '${a.txCount} payment(s)'),
                              trailing: AmountText(money: a.totalAmount, style: theme.textTheme.titleSmall),
                            );
                          }).toList(),
                        ),
                ),
                const SizedBox(height: 16),

                // Breakdown by Date
                if (report.byDate.isNotEmpty) ...[
                  Text(
                    l10n.t('breakdown_by_date'),
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  MizanCard(
                    child: Column(
                      children: report.byDate.map((d) {
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.calendar_today_outlined, size: 18),
                          title: Text(DateFormat.yMMMd(l10n.locale.languageCode).format(d.date)),
                          subtitle: Text(l10n.isArabic
                              ? '${d.txCount} مصروف'
                              : '${d.txCount} expense(s)'),
                          trailing: AmountText(money: d.totalAmount, style: theme.textTheme.titleSmall),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // Full Project Expense History
                Text(
                  l10n.t('transactions_title'),
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                txnsAsync.when(
                  loading: () => const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Text(e.toString()),
                  data: (txns) {
                    if (txns.isEmpty) {
                      return MizanCard(child: Text(l10n.t('no_transactions_desc')));
                    }
                    return Column(
                      children: txns.map((t) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: MizanCard(
                            onTap: () async {
                              final changed = await showModalBottomSheet<bool>(
                                context: context,
                                useRootNavigator: true,
                                isScrollControlled: true,
                                useSafeArea: true,
                                builder: (_) => TransactionDetailSheet(transaction: t),
                              );
                              if (changed == true) {
                                ref.invalidate(projectCostReportProvider(projectId));
                                ref.invalidate(_projectTransactionsProvider(projectId));
                              }
                            },
                            child: Row(
                              children: [
                                Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: (t.entryType == JournalEntryType.income
                                            ? AppColors.income
                                            : AppColors.expense)
                                        .withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Icon(
                                    t.entryType == JournalEntryType.income
                                        ? Icons.south_west_rounded
                                        : Icons.north_east_rounded,
                                    size: 18,
                                    color: t.entryType == JournalEntryType.income
                                        ? AppColors.income
                                        : AppColors.expense,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        t.description.isEmpty
                                            ? (t.entryType == JournalEntryType.income
                                                ? l10n.t('income')
                                                : l10n.t('expense'))
                                            : t.description,
                                        style: theme.textTheme.titleSmall
                                            ?.copyWith(fontWeight: FontWeight.w700),
                                      ),
                                      Text(
                                        '${t.accountName ?? ''} • ${t.categoryName ?? ''} • '
                                        '${DateFormat.MMMd(l10n.locale.languageCode).format(t.entryDate.toLocal())}',
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                AmountText(
                                  money: t.amount,
                                  color: t.entryType == JournalEntryType.income
                                      ? AppColors.income
                                      : AppColors.expense,
                                ),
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
      },
    );
  }
}
