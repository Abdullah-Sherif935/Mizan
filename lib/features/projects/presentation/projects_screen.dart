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

class ProjectsScreen extends ConsumerWidget {
  const ProjectsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final projectsAsync = ref.watch(projectsListProvider);
    final defaultCur = ref.watch(preferencesProvider).defaultCurrency;

    Future<void> openProjectForm({ProjectSummary? existing}) async {
      final nameCtrl = TextEditingController(text: existing?.name ?? '');
      final descCtrl = TextEditingController(text: existing?.description ?? '');
      final budgetCtrl = TextEditingController(
        text: existing?.budgetAmount != null ? existing!.budgetAmount!.amount.toStringAsFixed(2) : '',
      );
      String currency = existing?.currencyCode ?? defaultCur;
      ProjectStatus status = existing?.status ?? ProjectStatus.active;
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
                      decoration: const InputDecoration(labelText: 'Status'),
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
                          colorHex: colorHex,
                        );
                      } else {
                        await repo.updateProject(
                          projectId: existing.id,
                          name: nameCtrl.text,
                          description: descCtrl.text,
                          budgetAmount: budget,
                          status: status,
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

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.t('projects_title')),
        actions: [
          IconButton(
            tooltip: l10n.t('add_project'),
            onPressed: () => openProjectForm(),
            icon: const Icon(Icons.add_circle_outline),
          ),
          const SizedBox(width: 8),
        ],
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
                                Text(
                                  p.name,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                ),
                                Text(
                                  '$statusLabel • ${p.expenseCount} expense(s) • ${p.currencyCode}',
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
