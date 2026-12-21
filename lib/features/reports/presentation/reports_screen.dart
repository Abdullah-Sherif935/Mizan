import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../budgets/data/budgets_repository.dart';
import '../../dashboard/data/dashboard_repository.dart';
import '../../projects/data/projects_repository.dart';
import '../../savings_goals/data/savings_goals_repository.dart';
import '../../transactions/data/transactions_repository.dart';
import '../../transactions/domain/transaction_model.dart';
import '../data/export_service.dart';

class ReportsScreen extends ConsumerWidget {
  const ReportsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final period = ref.watch(dashboardPeriodProvider);
    final summaryAsync = ref.watch(dashboardSummaryProvider);
    final spendingAsync = ref.watch(spendingByCategoryProvider);
    final budgetsAsync = ref.watch(budgetProgressProvider);
    final goalsAsync = ref.watch(savingsGoalsProvider);
    final projectsAsync = ref.watch(projectsListProvider);
    final theme = Theme.of(context);

    final periodLabel = period.mode == DashboardPeriodMode.monthly
        ? DateFormat.yMMMM(l10n.locale.languageCode).format(DateTime(period.year, period.month))
        : '${period.year}';

    void notifyExportDone(ExportResult result) {
      if (!context.mounted || !result.savedToDeviceDownloads) return;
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

    Future<void> exportPdf() async {
      final summary = summaryAsync.asData?.value;
      final accounts = ref.read(activeAccountsProvider).asData?.value ?? [];
      if (summary == null) return;
      final txns = await ref.read(transactionsRepositoryProvider).fetchTransactions(
            filter: TransactionFilter(year: period.year, month: period.month),
            page: 0,
            pageSize: 100,
          );
      final res = await const ExportService().sharePdfReport(
        summary: summary,
        accounts: accounts,
        transactions: txns,
        periodLabel: periodLabel,
        isArabic: l10n.isArabic,
      );
      notifyExportDone(res);
    }

    Future<void> exportCsv() async {
      final txns = await ref.read(transactionsRepositoryProvider).fetchTransactions(
            filter: TransactionFilter(year: period.year, month: period.month),
            page: 0,
            pageSize: 500,
          );
      final res = await const ExportService().shareCsv(txns);
      notifyExportDone(res);
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.t('reports_title')),
        actions: [
          IconButton(
            tooltip: l10n.t('export_csv'),
            onPressed: exportCsv,
            icon: const Icon(Icons.table_chart_outlined),
          ),
          IconButton(
            tooltip: l10n.t('export_pdf'),
            onPressed: exportPdf,
            icon: const Icon(Icons.picture_as_pdf_outlined),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => invalidateFinancialProviders(ref),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
          children: [
            // Planning Modules Grid
            LayoutBuilder(
              builder: (context, constraints) {
                final cols = constraints.maxWidth >= 680 ? 4 : 2;
                final items = [
                  (
                    icon: Icons.architecture_outlined,
                    color: const Color(0xFF0369A1),
                    title: l10n.t('projects'),
                    subtitle: '${projectsAsync.asData?.value.length ?? 0} project(s)',
                    route: '/projects',
                  ),
                  (
                    icon: Icons.pie_chart_outline_rounded,
                    color: AppColors.primary,
                    title: l10n.t('budgets'),
                    subtitle: '${budgetsAsync.asData?.value.length ?? 0} active',
                    route: '/budgets',
                  ),
                  (
                    icon: Icons.repeat_rounded,
                    color: AppColors.transfer,
                    title: l10n.t('recurring_transactions'),
                    subtitle: 'Auto-rules',
                    route: '/recurring',
                  ),
                  (
                    icon: Icons.savings_outlined,
                    color: AppColors.secondary,
                    title: l10n.t('savings_goals'),
                    subtitle: '${goalsAsync.asData?.value.length ?? 0} goals',
                    route: '/goals',
                  ),
                  (
                    icon: Icons.category_outlined,
                    color: const Color(0xFF7C3AED),
                    title: l10n.t('categories'),
                    subtitle: 'Custom & default',
                    route: '/categories',
                  ),
                ];

                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: items.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 1.55,
                  ),
                  itemBuilder: (_, i) {
                    final item = items[i];
                    return MizanCard(
                      onTap: () => item.route == '/projects'
                          ? context.go(item.route)
                          : context.push(item.route),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: item.color.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(item.icon, color: item.color, size: 22),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              Text(
                                item.subtitle,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
            const SizedBox(height: 18),

            // Export Actions Card
            MizanCard(
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: exportCsv,
                      icon: const Icon(Icons.download_outlined),
                      label: Text(l10n.t('export_csv')),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: exportPdf,
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                      label: Text(l10n.t('export_pdf')),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 18),

            // Spending Breakdown Detail
            Text(
              '${l10n.t('spending_by_category')} • $periodLabel',
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            spendingAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Text(e.toString()),
              data: (slices) {
                if (slices.isEmpty) {
                  return const MizanCard(
                    child: Text('No categorized expenses in the selected period.'),
                  );
                }
                return MizanCard(
                  child: Column(
                    children: slices.map((s) {
                      final color = AppColors.parseHex(s.colorHex);
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          radius: 14,
                          backgroundColor: color.withValues(alpha: 0.16),
                          child: Icon(Icons.circle, color: color, size: 10),
                        ),
                        title: Text(s.localizedName(l10n.isArabic),
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text('${s.transactionCount} transaction(s)'),
                        trailing: AmountText(money: s.totalAmount, style: theme.textTheme.titleSmall),
                      );
                    }).toList(),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
