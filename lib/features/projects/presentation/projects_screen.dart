import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/financial_engine/money.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../../shared/widgets/mizan_amount_field.dart';
import '../../../shared/widgets/mizan_brand.dart';
import '../../auth/data/auth_repository.dart';
import '../../settings/presentation/preferences_controller.dart';
import '../data/projects_repository.dart';
import '../domain/project_icons.dart';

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
  String colorHex = existing?.colorHex ?? kProjectColors.first;
  String iconKey = existing?.icon ?? kProjectIcons.first.key;

  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) {
        final activeColor = AppColors.parseHex(colorHex);
        final selectedIconOpt = kProjectIcons.firstWhere(
          (o) => o.key == iconKey,
          orElse: () => kProjectIcons.first,
        );
        return Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.viewInsetsOf(ctx).bottom + 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          activeColor,
                          Color.lerp(activeColor, Colors.black, 0.22) ?? activeColor,
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: activeColor.withValues(alpha: 0.34),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Icon(selectedIconOpt.icon, color: Colors.white, size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          existing == null ? l10n.t('add_project') : l10n.t('edit_project'),
                          style: Theme.of(ctx)
                              .textTheme
                              .titleLarge
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          l10n.isArabic ? selectedIconOpt.labelAr : selectedIconOpt.labelEn,
                          style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                                color: activeColor,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ],
                    ),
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
                    child: MizanAmountField(
                      controller: budgetCtrl,
                      labelText: l10n.t('project_budget_optional'),
                      currencyCode: currency,
                      allowZero: true,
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
              const SizedBox(height: 14),
              // 10-Color Palette (syncs project accent + selected icon color live)
              Text(
                l10n.t('project_color'),
                style: Theme.of(ctx).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: kProjectColors.map((hex) {
                  final color = AppColors.parseHex(hex);
                  final sel = colorHex.toUpperCase() == hex.toUpperCase();
                  return InkWell(
                    onTap: () => setS(() => colorHex = hex),
                    borderRadius: BorderRadius.circular(20),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: sel
                            ? Border.all(
                                color: Theme.of(ctx).colorScheme.onSurface,
                                width: 2.5,
                              )
                            : null,
                        boxShadow: sel
                            ? [
                                BoxShadow(
                                  color: color.withValues(alpha: 0.45),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ]
                            : null,
                      ),
                      child: sel ? const Icon(Icons.check, color: Colors.white, size: 17) : null,
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              // 20-Icon Professional Picker (live-tinted with the chosen project color)
              Text(
                l10n.t('project_icon'),
                style: Theme.of(ctx).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: Theme.of(ctx).colorScheme.outlineVariant.withValues(alpha: 0.45),
                  ),
                ),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: kProjectIcons.map((opt) {
                    final sel = iconKey == opt.key;
                    return Tooltip(
                      message: l10n.isArabic ? opt.labelAr : opt.labelEn,
                      child: InkWell(
                        onTap: () => setS(() => iconKey = opt.key),
                        borderRadius: BorderRadius.circular(12),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: sel
                                ? activeColor
                                : activeColor.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: sel
                                  ? activeColor
                                  : activeColor.withValues(alpha: 0.25),
                              width: sel ? 1.8 : 1,
                            ),
                            boxShadow: sel
                                ? [
                                    BoxShadow(
                                      color: activeColor.withValues(alpha: 0.38),
                                      blurRadius: 8,
                                      offset: const Offset(0, 3),
                                    ),
                                  ]
                                : null,
                          ),
                          child: Icon(
                            opt.icon,
                            size: 21,
                            color: sel ? Colors.white : activeColor,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 18),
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
                      icon: iconKey,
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
                      icon: iconKey,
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
      );
      },
    ),
  );
}

class ProjectsScreen extends ConsumerStatefulWidget {
  const ProjectsScreen({super.key});

  @override
  ConsumerState<ProjectsScreen> createState() => _ProjectsScreenState();
}

class _ProjectsScreenState extends ConsumerState<ProjectsScreen> {
  bool _gridMode = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final projectsAsync = ref.watch(projectsListProvider);
    final defaultCur = ref.watch(preferencesProvider).defaultCurrency;
    final theme = Theme.of(context);

    Future<void> openProjectForm({ProjectSummary? existing}) =>
        showProjectFormSheet(context, ref, existing: existing);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.t('projects_title')),
        actions: [
          IconButton(
            tooltip: _gridMode
                ? (l10n.isArabic ? 'عرض بطاقات تفصيلية' : 'Detailed Cards View')
                : (l10n.isArabic ? 'عرض شبكة مدمجة' : 'Compact Grid View'),
            onPressed: () => setState(() => _gridMode = !_gridMode),
            icon: Icon(
              _gridMode ? Icons.view_agenda_outlined : Icons.grid_view_rounded,
            ),
          ),
          const SizedBox(width: 6),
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

            // Compute aggregate totals in default currency for the overview strip & share %
            var grandSpent = Money.zero(currencyCode: defaultCur);
            var grandIncome = Money.zero(currencyCode: defaultCur);
            int activeCount = 0;
            for (final p in projects) {
              if (p.status == ProjectStatus.active) activeCount++;
              if (p.currencyCode == defaultCur) {
                grandSpent = grandSpent + p.totalSpent;
                grandIncome = grandIncome + p.totalIncome;
              }
            }
            final grandSpentDouble = double.tryParse(grandSpent.toDbString()) ?? 0.0;

            return LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final compactCols = width >= 960 ? 4 : (width >= 640 ? 3 : 2);
                final wideCols = width >= 820 ? 2 : 1;

                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 112),
                  children: [
                    // Top Projects Overview Strip
                    MizanFadeSlide(
                      offsetY: 8,
                      child: MizanCard(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    l10n.isArabic ? 'إجمالي مصروفات المشاريع' : 'Total Projects Spend',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  AmountText(
                                    money: grandSpent,
                                    color: AppColors.expense,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w800),
                                  ),
                                ],
                              ),
                            ),
                            if (grandIncome.isPositive) ...[
                              Container(
                                width: 1,
                                height: 34,
                                color: theme.dividerColor.withValues(alpha: 0.4),
                                margin: const EdgeInsets.symmetric(horizontal: 12),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      l10n.isArabic ? 'إجمالي دخل المشاريع' : 'Total Projects Income',
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        color: theme.colorScheme.onSurfaceVariant,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    AmountText(
                                      money: grandIncome,
                                      color: AppColors.income,
                                      style: theme.textTheme.titleMedium
                                          ?.copyWith(fontWeight: FontWeight.w800),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primary.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Text(
                                l10n.isArabic
                                    ? '$activeCount نشط'
                                    : '$activeCount Active',
                                style: TextStyle(
                                  color: theme.colorScheme.primary,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    if (_gridMode)
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: projects.length,
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: compactCols,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                          childAspectRatio: width >= 640 ? 1.15 : 1.04,
                        ),
                        itemBuilder: (context, index) {
                          final p = projects[index];
                          final spentVal = double.tryParse(p.totalSpent.toDbString()) ?? 0.0;
                          final shareRatio = (p.currencyCode == defaultCur && grandSpentDouble > 0)
                              ? (spentVal / grandSpentDouble).clamp(0.0, 1.0)
                              : 0.0;
                          return MizanFadeSlide(
                            delayMs: (index % 8) * 35,
                            offsetY: 10,
                            child: _ProjectVisualTileCard(
                              project: p,
                              shareRatio: shareRatio,
                              l10n: l10n,
                              onTap: () => context.push('/projects/${p.id}'),
                              onEdit: () => openProjectForm(existing: p),
                            ),
                          );
                        },
                      )
                    else if (wideCols == 2)
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          for (int index = 0; index < projects.length; index++)
                            SizedBox(
                              width: (width - 32 - 12) / 2,
                              child: MizanFadeSlide(
                                delayMs: (index % 8) * 35,
                                offsetY: 10,
                                child: _ProjectRichWideCard(
                                  project: projects[index],
                                  shareRatio: (projects[index].currencyCode == defaultCur &&
                                          grandSpentDouble > 0)
                                      ? ((double.tryParse(projects[index].totalSpent.toDbString()) ??
                                                  0.0) /
                                              grandSpentDouble)
                                          .clamp(0.0, 1.0)
                                      : 0.0,
                                  l10n: l10n,
                                  onTap: () => context.push('/projects/${projects[index].id}'),
                                  onEdit: () => openProjectForm(existing: projects[index]),
                                ),
                              ),
                            ),
                        ],
                      )
                    else
                      Column(
                        children: [
                          for (int index = 0; index < projects.length; index++)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: MizanFadeSlide(
                                delayMs: (index % 8) * 35,
                                offsetY: 10,
                                child: _ProjectRichWideCard(
                                  project: projects[index],
                                  shareRatio: (projects[index].currencyCode == defaultCur &&
                                          grandSpentDouble > 0)
                                      ? ((double.tryParse(projects[index].totalSpent.toDbString()) ??
                                                  0.0) /
                                              grandSpentDouble)
                                          .clamp(0.0, 1.0)
                                      : 0.0,
                                  l10n: l10n,
                                  onTap: () => context.push('/projects/${projects[index].id}'),
                                  onEdit: () => openProjectForm(existing: projects[index]),
                                ),
                              ),
                            ),
                        ],
                      ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// Calm, eye-friendly soft-tinted compact card (no harsh neon backgrounds, zero dead space).
class _ProjectVisualTileCard extends StatelessWidget {
  const _ProjectVisualTileCard({
    required this.project,
    required this.shareRatio,
    required this.l10n,
    required this.onTap,
    required this.onEdit,
  });

  final ProjectSummary project;
  final double shareRatio;
  final AppLocalizations l10n;
  final VoidCallback onTap;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final p = project;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accent = AppColors.parseHex(p.colorHex);
    final displayAccent = isDark ? (Color.lerp(accent, Colors.white, 0.30) ?? accent) : accent;
    final surfaceBase = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final cardBg = Color.alphaBlend(
      accent.withValues(alpha: isDark ? 0.14 : 0.055),
      surfaceBase,
    );
    final isDual = p.trackingMode.supportsIncome;
    final progressValue = (p.budgetUsageRatio ?? shareRatio).clamp(0.0, 1.0);
    final sharePct = (shareRatio * 100).round();

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: accent.withValues(alpha: isDark ? 0.34 : 0.24),
          width: 1.1,
        ),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: isDark ? 0.12 : 0.07),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Crisp top color accent strip
              Container(
                height: 4,
                color: accent.withValues(alpha: isDark ? 0.85 : 0.78),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // Header: Tinted Icon Badge + Share % / Mode + Edit
                      Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: isDark ? 0.24 : 0.13),
                              borderRadius: BorderRadius.circular(11),
                            ),
                            child: Icon(
                              projectIconData(p.icon),
                              color: displayAccent,
                              size: 19,
                            ),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: isDark ? 0.22 : 0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              isDual
                                  ? (l10n.isArabic ? 'دخل/صرف' : 'P&L')
                                  : '$sharePct%',
                              style: TextStyle(
                                color: displayAccent,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          InkWell(
                            onTap: onEdit,
                            borderRadius: BorderRadius.circular(14),
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: Icon(
                                Icons.edit_outlined,
                                size: 15,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),

                      // Project Name & Count
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isDual
                                ? (l10n.isArabic
                                    ? '${p.incomeCount} دخل • ${p.expenseCount} مصروف'
                                    : '${p.incomeCount} inc • ${p.expenseCount} exp')
                                : (l10n.isArabic
                                    ? '${p.expenseCount} مصروف • ${p.currencyCode}'
                                    : '${p.expenseCount} exp • ${p.currencyCode}'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),

                      // Bottom Figure + Progress Bar
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (isDual) ...[
                            AmountText(
                              money: p.netProfit,
                              signed: true,
                              colorize: true,
                              style: theme.textTheme.titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w900),
                            ),
                            const SizedBox(height: 3),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  '+${p.totalIncome.amount.toStringAsFixed(0)}',
                                  style: const TextStyle(
                                    color: AppColors.income,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  '-${p.totalSpent.amount.toStringAsFixed(0)}',
                                  style: const TextStyle(
                                    color: AppColors.expense,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ] else ...[
                            AmountText(
                              money: p.totalSpent,
                              color: displayAccent,
                              style: theme.textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w900),
                            ),
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(5),
                              child: LinearProgressIndicator(
                                value: progressValue,
                                minHeight: 5,
                                color: p.isOverBudget ? AppColors.expense : displayAccent,
                                backgroundColor: accent.withValues(alpha: isDark ? 0.22 : 0.14),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Calm, soft-tinted, detail-rich fintech card showing full project breakdown with zero dead space.
class _ProjectRichWideCard extends StatelessWidget {
  const _ProjectRichWideCard({
    required this.project,
    required this.shareRatio,
    required this.l10n,
    required this.onTap,
    required this.onEdit,
  });

  final ProjectSummary project;
  final double shareRatio;
  final AppLocalizations l10n;
  final VoidCallback onTap;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final p = project;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accent = AppColors.parseHex(p.colorHex);
    final displayAccent = isDark ? (Color.lerp(accent, Colors.white, 0.30) ?? accent) : accent;
    final surfaceBase = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final cardBg = Color.alphaBlend(
      accent.withValues(alpha: isDark ? 0.13 : 0.045),
      surfaceBase,
    );
    final panelBg = Color.alphaBlend(
      accent.withValues(alpha: isDark ? 0.16 : 0.065),
      isDark ? const Color(0xFF0F172A) : Colors.white,
    );
    final statusLabel = l10n.t('project_status_${p.status.dbValue}');
    final isDual = p.trackingMode.supportsIncome;
    final sharePct = (shareRatio * 100).toStringAsFixed(1);
    final progressValue = (p.budgetUsageRatio ?? shareRatio).clamp(0.0, 1.0);

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: accent.withValues(alpha: isDark ? 0.34 : 0.24),
          width: 1.1,
        ),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: isDark ? 0.10 : 0.06),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Subtle refined top color ribbon
              Container(
                height: 4,
                color: accent.withValues(alpha: isDark ? 0.85 : 0.78),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 13, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header Row: Soft Icon Badge + Title + Status/Mode Pills + Edit
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: isDark ? 0.24 : 0.13),
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(
                              color: accent.withValues(alpha: isDark ? 0.36 : 0.22),
                            ),
                          ),
                          child: Icon(projectIconData(p.icon), color: displayAccent, size: 22),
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
                                      style: theme.textTheme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: (isDual ? AppColors.income : accent)
                                          .withValues(alpha: isDark ? 0.22 : 0.12),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      isDual
                                          ? l10n.t('project_mode_income_and_expense')
                                          : statusLabel,
                                      style: TextStyle(
                                        color: isDual ? AppColors.income : displayAccent,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                isDual
                                    ? (l10n.isArabic
                                        ? '$statusLabel • ${p.incomeCount} عملية دخل • ${p.expenseCount} مصروف • ${p.currencyCode}'
                                        : '$statusLabel • ${p.incomeCount} income • ${p.expenseCount} expense • ${p.currencyCode}')
                                    : (l10n.isArabic
                                        ? '${p.expenseCount} مصروف • يمثل $sharePct% من إجمالي مصروفات المشاريع'
                                        : '${p.expenseCount} expense(s) • $sharePct% of total projects spend'),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                              if (p.description != null && p.description!.trim().isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(
                                  p.description!.trim(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.85),
                                    fontStyle: FontStyle.italic,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: l10n.t('edit_project'),
                          visualDensity: VisualDensity.compact,
                          onPressed: onEdit,
                          icon: Icon(
                            Icons.edit_outlined,
                            size: 19,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 12),

                    // Structured Details Metrics Panel
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: panelBg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: accent.withValues(alpha: isDark ? 0.22 : 0.14),
                        ),
                      ),
                      child: isDual
                          ? Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        l10n.t('project_income'),
                                        style: theme.textTheme.labelSmall?.copyWith(
                                          color: theme.colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      AmountText(
                                        money: p.totalIncome,
                                        color: AppColors.income,
                                        style: theme.textTheme.titleSmall
                                            ?.copyWith(fontWeight: FontWeight.w800),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  width: 1,
                                  height: 28,
                                  color: theme.dividerColor.withValues(alpha: 0.35),
                                  margin: const EdgeInsets.symmetric(horizontal: 8),
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        l10n.t('monthly_expenses'),
                                        style: theme.textTheme.labelSmall?.copyWith(
                                          color: theme.colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      AmountText(
                                        money: p.totalSpent,
                                        color: AppColors.expense,
                                        style: theme.textTheme.titleSmall
                                            ?.copyWith(fontWeight: FontWeight.w800),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  width: 1,
                                  height: 28,
                                  color: theme.dividerColor.withValues(alpha: 0.35),
                                  margin: const EdgeInsets.symmetric(horizontal: 8),
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        l10n.t('project_net_profit'),
                                        style: theme.textTheme.labelSmall?.copyWith(
                                          color: theme.colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      AmountText(
                                        money: p.netProfit,
                                        signed: true,
                                        colorize: true,
                                        style: theme.textTheme.titleSmall
                                            ?.copyWith(fontWeight: FontWeight.w900),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            )
                          : Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        l10n.t('total_project_expenses'),
                                        style: theme.textTheme.labelSmall?.copyWith(
                                          color: theme.colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      AmountText(
                                        money: p.totalSpent,
                                        color: displayAccent,
                                        style: theme.textTheme.titleMedium
                                            ?.copyWith(fontWeight: FontWeight.w900),
                                      ),
                                    ],
                                  ),
                                ),
                                if (p.budgetAmount != null && p.remainingBudget != null) ...[
                                  Container(
                                    width: 1,
                                    height: 30,
                                    color: theme.dividerColor.withValues(alpha: 0.35),
                                    margin: const EdgeInsets.symmetric(horizontal: 10),
                                  ),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          '${l10n.t('budgets')}: ${p.budgetAmount!.format()}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.labelSmall?.copyWith(
                                            color: theme.colorScheme.onSurfaceVariant,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${l10n.t('budget_remaining')}: ${p.remainingBudget!.format()}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: p.isOverBudget
                                                ? AppColors.expense
                                                : AppColors.income,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ] else
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: accent.withValues(alpha: isDark ? 0.22 : 0.12),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      '$sharePct%',
                                      style: TextStyle(
                                        color: displayAccent,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                    ),

                    const SizedBox(height: 10),

                    // Clean Progress Bar (Budget usage OR Spending share) + "View Details" hint
                    Row(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: progressValue,
                              minHeight: 5,
                              color: p.isOverBudget ? AppColors.expense : displayAccent,
                              backgroundColor: accent.withValues(alpha: isDark ? 0.22 : 0.14),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          l10n.isArabic ? 'التفاصيل' : 'Details',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: displayAccent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 16,
                          color: displayAccent,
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
    );
  }
}
