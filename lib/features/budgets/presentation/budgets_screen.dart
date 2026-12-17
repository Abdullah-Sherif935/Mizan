import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/financial_engine/money.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../auth/data/auth_repository.dart';
import '../../categories/data/categories_repository.dart';
import '../../dashboard/data/dashboard_repository.dart';
import '../../settings/presentation/preferences_controller.dart';
import '../data/budgets_repository.dart';

class BudgetsScreen extends ConsumerWidget {
  const BudgetsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final budgetsAsync = ref.watch(budgetProgressProvider);
    final period = ref.watch(dashboardPeriodProvider);
    final currency = ref.watch(preferencesProvider).defaultCurrency;

    Future<void> openAddBudget() async {
      final nameCtrl = TextEditingController();
      final amountCtrl = TextEditingController();
      String? selectedCatId;
      final categories = (ref.read(categoriesProvider).asData?.value ?? [])
          .where((c) => c.type == CategoryType.expense)
          .toList();

      await showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setS) => Padding(
            padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.viewInsetsOf(ctx).bottom + 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(l10n.t('add_budget'),
                    style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 14),
                DropdownButtonFormField<String?>(
                  initialValue: selectedCatId,
                  decoration: InputDecoration(labelText: l10n.t('category')),
                  items: [
                    DropdownMenuItem<String?>(
                      value: null,
                      child: Text(l10n.t('overall_monthly_budget')),
                    ),
                    ...categories.map(
                      (c) => DropdownMenuItem(
                        value: c.id,
                        child: Text(c.localizedName(l10n.isArabic)),
                      ),
                    ),
                  ],
                  onChanged: (v) {
                    setS(() {
                      selectedCatId = v;
                      if (v == null) {
                        nameCtrl.text = l10n.t('overall_monthly_budget');
                      } else {
                        final cat = categories.firstWhere((c) => c.id == v);
                        nameCtrl.text = cat.localizedName(l10n.isArabic);
                      }
                    });
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameCtrl,
                  decoration: InputDecoration(labelText: l10n.t('description')),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: '${l10n.t('amount')} ($currency)'),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () async {
                    final user = ref.read(currentUserProvider);
                    if (user == null || amountCtrl.text.trim().isEmpty) return;
                    final money = Money.parse(amountCtrl.text, currencyCode: currency);
                    await ref.read(budgetsRepositoryProvider).upsertBudget(
                          userId: user.id,
                          name: nameCtrl.text.trim().isEmpty
                              ? l10n.t('overall_monthly_budget')
                              : nameCtrl.text,
                          amount: money,
                          year: period.year,
                          month: period.month,
                          categoryId: selectedCatId,
                        );
                    invalidateFinancialProviders(ref);
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  },
                  child: Text(l10n.t('save')),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text('${l10n.t('budgets')} (${period.month}/${period.year})'),
        actions: [
          IconButton(onPressed: openAddBudget, icon: const Icon(Icons.add_circle_outline)),
        ],
      ),
      body: budgetsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorStateView(
          message: e.toString(),
          onRetry: () => ref.invalidate(budgetProgressProvider),
        ),
        data: (budgets) {
          if (budgets.isEmpty) {
            return EmptyStateView(
              icon: Icons.pie_chart_outline_rounded,
              title: l10n.t('budgets'),
              description: 'Set an overall monthly budget or category spending limits with alerts.',
              actionLabel: l10n.t('add_budget'),
              onAction: openAddBudget,
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: budgets.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final b = budgets[index];
              final color = b.isOverBudget
                  ? AppColors.expense
                  : (b.isNearLimit ? AppColors.warning : AppColors.income);

              return MizanCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            b.name,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (b.isOverBudget)
                          Chip(
                            backgroundColor: AppColors.expenseSoft,
                            label: Text(l10n.t('budget_exceeded'),
                                style: const TextStyle(color: AppColors.expense, fontSize: 11)),
                            visualDensity: VisualDensity.compact,
                          )
                        else if (b.isNearLimit)
                          Chip(
                            backgroundColor: AppColors.warningSoft,
                            label: Text(l10n.t('budget_near_limit'),
                                style: const TextStyle(color: AppColors.warning, fontSize: 11)),
                            visualDensity: VisualDensity.compact,
                          ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, size: 20),
                          onPressed: () async {
                            await ref.read(budgetsRepositoryProvider).deleteBudget(b.budgetId);
                            invalidateFinancialProviders(ref);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('${b.spentAmount.format()} / ${b.budgetAmount.format()}'),
                        Text(
                          '${b.usagePct.toStringAsFixed(0)}%',
                          style: TextStyle(fontWeight: FontWeight.w700, color: color),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: (b.usagePct / 100).clamp(0.0, 1.0),
                        minHeight: 8,
                        color: color,
                        backgroundColor: color.withValues(alpha: 0.15),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${l10n.t('budget_remaining')}: ${b.remainingAmount.format()}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
