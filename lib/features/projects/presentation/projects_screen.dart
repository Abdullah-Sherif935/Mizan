import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/financial_engine/money.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../auth/data/auth_repository.dart';
import '../../settings/presentation/preferences_controller.dart';
import '../data/projects_repository.dart';

/// Reusable modal bottom sheet to create or edit a Project (opened on root navigator).
Future<void> showProjectFormSheet(
  BuildContext context,
  WidgetRef ref, {
  ProjectSummary? existing,
}) async {
  final l10n = AppLocalizations.of(context);
  final defaultCur = ref.read(preferencesProvider).defaultCurrency;
  final nameCtrl = TextEditingController(text: existing?.name ?? '');
  final descCtrl = TextEditingController(text: existing?.description ?? '');
  final budgetCtrl = TextEditingController(
    text: existing?.budgetAmount != null ? existing!.budgetAmount!.amount.toStringAsFixed(2) : '',
  );
  String currency = existing?.currencyCode ?? defaultCur;
  ProjectStatus status = existing?.status ?? ProjectStatus.active;
  ProjectTrackingMode trackingMode = existing?.trackingMode ?? ProjectTrackingMode.expenseOnly;
  String colorHex = existing?.colorHex ?? '#0284C7';

  const palette = ['#0284C7', '#0F766E', '#D97706', '#7C3AED', '#DC2626', '#059669'];

  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.viewInsetsOf(ctx).bottom + 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    existing == null ? l10n.t('add_project') : l10n.t('edit_project'),
                    style: Theme.of(ctx)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                l10n.t('project_cost_note'),
                style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                      color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: nameCtrl,
                decoration: InputDecoration(labelText: l10n.t('project_name')),
              ),
              const SizedBox(height: 14),
              Text(
                l10n.t('project_tracking_mode'),
                style: Theme.of(ctx).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              SegmentedButton<ProjectTrackingMode>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment<ProjectTrackingMode>(
                    value: ProjectTrackingMode.expenseOnly,
                    icon: const Icon(Icons.trending_down_rounded, size: 18),
                    label: Text(l10n.t('project_mode_expense_only')),
                  ),
                  ButtonSegment<ProjectTrackingMode>(
                    value: ProjectTrackingMode.incomeAndExpense,
                    icon: const Icon(Icons.swap_vert_rounded, size: 18),
                    label: Text(l10n.t('project_mode_income_and_expense')),
                  ),
                ],
                selected: {trackingMode},
                onSelectionChanged: (sel) => setS(() => trackingMode = sel.first),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: (trackingMode.supportsIncome ? AppColors.income : Theme.of(ctx).colorScheme.primary)
                      .withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      trackingMode.supportsIncome
                          ? Icons.trending_up_rounded
                          : Icons.info_outline_rounded,
                      size: 16,
                      color: trackingMode.supportsIncome
                          ? AppColors.income
                          : Theme.of(ctx).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        trackingMode.supportsIncome
                            ? l10n.t('project_mode_both_hint')
                            : l10n.t('project_mode_expense_hint'),
                        style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                              color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: budgetCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(labelText: l10n.t('project_budget_optional')),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: currency,
                      decoration: InputDecoration(labelText: l10n.t('currency')),
                      items: Money.supportedCurrencies
                          .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                          .toList(),
                      onChanged: existing != null
                          ? null
                          : (v) {
                              if (v != null) setS(() => currency = v);
                            },
                    ),
                  ),
                ],
              ),
              if (existing != null) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<ProjectStatus>(
                  initialValue: status,
                  decoration: InputDecoration(labelText: l10n.isArabic ? 'الحالة' : 'Status'),
                  items: ProjectStatus.values
                      .map((s) => DropdownMenuItem(
                            value: s,
                            child: Text(l10n.t('project_status_${s.dbValue}')),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setS(() => status = v);
                  },
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: descCtrl,
                maxLines: 2,
                decoration: InputDecoration(labelText: l10n.t('description')),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                children: palette.map((hex) {
                  final color = AppColors.parseHex(hex);
                  final sel = colorHex == hex;
                  return InkWell(
                    onTap: () => setS(() => colorHex = hex),
                    borderRadius: BorderRadius.circular(18),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: sel ? Border.all(width: 3) : null,
                      ),
                      child: sel ? const Icon(Icons.check, color: Colors.white, size: 16) : null,
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () async {
                  final user = ref.read(currentUserProvider);
                  if (user == null || nameCtrl.text.trim().isEmpty) return;
                  final budget = budgetCtrl.text.trim().isEmpty
                      ? null
                      : Money.parse(budgetCtrl.text, currencyCode: currency);
                  final repo = ref.read(projectsRepositoryProvider);
                  if (existing == null) {
                    await repo.createProject(
                      userId: user.id,
                      name: nameCtrl.text,
                      currencyCode: currency,
                      description: descCtrl.text,
                      budgetAmount: budget,
                      trackingMode: trackingMode,
                      colorHex: colorHex,
                    );
                  } else {
                    await repo.updateProject(
                      projectId: existing.id,
                      name: nameCtrl.text,
                      description: descCtrl.text,
                      budgetAmount: budget,
                      status: status,
                      trackingMode: trackingMode,
                      colorHex: colorHex,
                    );
                  }
                  invalidateFinancialProviders(ref);
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                child: Text(l10n.t('save')),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class ProjectsScreen extends ConsumerWidget {
  const ProjectsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final projectsAsync = ref.watch(projectsListProvider);

    Future<void> openProjectForm({ProjectSummary? existing}) =>
        showProjectFormSheet(context, ref, existing: existing);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.t('projects_title')),
      ),
      body: RefreshIndicator(
        onRefresh: () async => invalidateFinancialProviders(ref),
        child: projectsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ErrorStateView(
            message: e.toString(),
            onRetry: () => ref.invalidate(projectsListProvider),
          ),
          data: (projects) {
            if (projects.isEmpty) {
              return EmptyStateView(
                icon: Icons.architecture_outlined,
                title: l10n.t('no_projects_title'),
                description: l10n.t('no_projects_desc'),
                actionLabel: l10n.t('add_project'),
                onAction: () => openProjectForm(),
              );
            }

            return ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 104),
              itemCount: projects.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final p = projects[index];
                final accent = AppColors.parseHex(p.colorHex);
                final statusLabel = l10n.t('project_status_${p.status.dbValue}');

                return MizanCard(
                  onTap: () => context.push('/projects/${p.id}'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(Icons.architecture_outlined, color: accent),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        p.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium
                                            ?.copyWith(fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                    if (p.trackingMode.supportsIncome) ...[
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: AppColors.income.withValues(alpha: 0.14),
                                          borderRadius: BorderRadius.circular(20),
                                          border: Border.all(
                                            color: AppColors.income.withValues(alpha: 0.35),
                                          ),
                                        ),
                                        child: Text(
                                          l10n.t('project_mode_income_and_expense'),
                                          style: const TextStyle(
                                            color: AppColors.income,
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                Text(
                                  p.trackingMode.supportsIncome
                                      ? (l10n.isArabic
                                          ? '$statusLabel • ${p.incomeCount} دخل • ${p.expenseCount} مصروف • ${p.currencyCode}'
                                          : '$statusLabel • ${p.incomeCount} income • ${p.expenseCount} expense • ${p.currencyCode}')
                                      : (l10n.isArabic
                                          ? '$statusLabel • ${p.expenseCount} مصروف • ${p.currencyCode}'
                                          : '$statusLabel • ${p.expenseCount} expense(s) • ${p.currencyCode}'),
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: l10n.t('edit_project'),
                            onPressed: () => openProjectForm(existing: p),
                            icon: const Icon(Icons.edit_outlined, size: 20),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (p.trackingMode.supportsIncome) ...[
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(l10n.t('project_income'),
                                      style: Theme.of(context).textTheme.bodySmall),
                                  AmountText(
                                    money: p.totalIncome,
                                    color: AppColors.income,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(l10n.t('expenses'),
                                      style: Theme.of(context).textTheme.bodySmall),
                                  AmountText(
                                    money: p.totalSpent,
                                    color: AppColors.expense,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(l10n.t('project_net_profit'),
                                      style: Theme.of(context).textTheme.bodySmall),
                                  AmountText(
                                    money: p.netProfit,
                                    signed: true,
                                    colorize: true,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall
                                        ?.copyWith(fontWeight: FontWeight.w800),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ] else
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(l10n.t('total_project_expenses'),
                                    style: Theme.of(context).textTheme.bodySmall),
                                AmountText(money: p.totalSpent, color: accent),
                              ],
                            ),
                            if (p.budgetAmount != null)
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(l10n.t('budgets'),
                                      style: Theme.of(context).textTheme.bodySmall),
                                  AmountText(
                                    money: p.budgetAmount!,
                                    style: Theme.of(context).textTheme.bodyMedium,
                                  ),
                                ],
                              ),
                          ],
                        ),
                      if (p.budgetUsageRatio != null) ...[
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: LinearProgressIndicator(
                            value: p.budgetUsageRatio!.clamp(0.0, 1.0),
                            minHeight: 7,
                            color: p.isOverBudget ? AppColors.expense : accent,
                            backgroundColor: accent.withValues(alpha: 0.15),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
