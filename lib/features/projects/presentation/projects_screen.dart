import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/financial_engine/money.dart';
import '../../../shared/widgets/common_widgets.dart';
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
  bool _gridMode = true;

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
                ? (l10n.isArabic ? 'عرض بطاقات عريضة' : 'Wide Cards View')
                : (l10n.isArabic ? 'عرض شبكة بطاقات' : 'Grid Cards View'),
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
                final gridCols = width >= 960 ? 4 : (width >= 640 ? 3 : 2);

                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 112),
                  children: [
                    // Top Projects Overview Strip
                    MizanFadeSlide(
                      offsetY: 10,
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
                          crossAxisCount: gridCols,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          childAspectRatio: width >= 640 ? 0.96 : 0.86,
                        ),
                        itemBuilder: (context, index) {
                          final p = projects[index];
                          final spentVal = double.tryParse(p.totalSpent.toDbString()) ?? 0.0;
                          final shareRatio = (p.currencyCode == defaultCur && grandSpentDouble > 0)
                              ? (spentVal / grandSpentDouble).clamp(0.0, 1.0)
                              : 0.0;
                          return MizanFadeSlide(
                            delayMs: (index % 8) * 45,
                            offsetY: 12,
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
                    else
                      Column(
                        children: [
                          for (int index = 0; index < projects.length; index++)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: MizanFadeSlide(
                                delayMs: (index % 8) * 45,
                                offsetY: 12,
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

/// Rich color-coded vertical fintech card for the 2/3/4-column Projects grid.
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
    final accent = AppColors.parseHex(p.colorHex);
    final accentDark = Color.lerp(accent, const Color(0xFF0B1120), 0.34) ?? accent;
    final accentLight = Color.lerp(accent, Colors.white, 0.14) ?? accent;
    final isDual = p.trackingMode.supportsIncome;
    final progressValue = (p.budgetUsageRatio ?? shareRatio).clamp(0.0, 1.0);
    final sharePct = (shareRatio * 100).round();

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [accentLight, accent, accentDark],
          stops: const [0.0, 0.45, 1.0],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.30),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: [
              // Subtle ambient decorative circles
              Positioned(
                top: -26,
                right: -22,
                child: Container(
                  width: 92,
                  height: 92,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.10),
                  ),
                ),
              ),
              Positioned(
                bottom: -34,
                left: -18,
                child: Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.black.withValues(alpha: 0.10),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Top Row: Frosted Icon Badge + Edit Icon
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.22),
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.32),
                            ),
                          ),
                          child: Icon(
                            projectIconData(p.icon),
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                        InkWell(
                          onTap: onEdit,
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.18),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.edit_outlined,
                              size: 15,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // Project Name (up to 2 lines cleanly)
                    Text(
                      p.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 14.5,
                        height: 1.22,
                      ),
                    ),
                    const SizedBox(height: 4),

                    // Mode / Count subtitle pill
                    Row(
                      children: [
                        if (isDual)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              l10n.t('project_mode_income_and_expense'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          )
                        else
                          Text(
                            l10n.isArabic
                                ? '${p.expenseCount} مصروف • $sharePct%'
                                : '${p.expenseCount} exp • $sharePct%',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.82),
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),

                    const Spacer(),

                    // Primary Financial Figure
                    if (isDual) ...[
                      Text(
                        l10n.t('project_net_profit'),
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.78),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      AmountText(
                        money: p.netProfit,
                        signed: true,
                        color: Colors.white,
                        style: const TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Text(
                                '+${p.totalIncome.amount.toStringAsFixed(0)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFF86EFAC),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Flexible(
                              child: Text(
                                '-${p.totalSpent.amount.toStringAsFixed(0)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFFFCA5A5),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ] else ...[
                      Text(
                        l10n.isArabic ? 'إجمالي الصرف' : 'Total Spent',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.78),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      AmountText(
                        money: p.totalSpent,
                        color: Colors.white,
                        style: const TextStyle(
                          fontSize: 17.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: progressValue,
                          minHeight: 5,
                          color: p.isOverBudget ? const Color(0xFFFCA5A5) : Colors.white,
                          backgroundColor: Colors.white.withValues(alpha: 0.24),
                        ),
                      ),
                    ],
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

/// Rich full-width gradient fintech card for the Wide Cards view mode.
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
    final accent = AppColors.parseHex(p.colorHex);
    final accentDark = Color.lerp(accent, const Color(0xFF0B1120), 0.34) ?? accent;
    final accentLight = Color.lerp(accent, Colors.white, 0.12) ?? accent;
    final statusLabel = l10n.t('project_status_${p.status.dbValue}');
    final isDual = p.trackingMode.supportsIncome;
    final sharePct = (shareRatio * 100).toStringAsFixed(1);

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [accentLight, accent, accentDark],
          stops: const [0.0, 0.48, 1.0],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.30),
            blurRadius: 16,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: [
              Positioned(
                top: -32,
                right: -20,
                child: Container(
                  width: 118,
                  height: 118,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.10),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.22),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.32),
                            ),
                          ),
                          child: Icon(projectIconData(p.icon), color: Colors.white, size: 24),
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
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 16,
                                      ),
                                    ),
                                  ),
                                  if (isDual) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(alpha: 0.22),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Text(
                                        l10n.t('project_mode_income_and_expense'),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                isDual
                                    ? (l10n.isArabic
                                        ? '$statusLabel • ${p.incomeCount} دخل • ${p.expenseCount} مصروف • ${p.currencyCode}'
                                        : '$statusLabel • ${p.incomeCount} income • ${p.expenseCount} expense • ${p.currencyCode}')
                                    : (l10n.isArabic
                                        ? '$statusLabel • ${p.expenseCount} مصروف • $sharePct% من الإنفاق'
                                        : '$statusLabel • ${p.expenseCount} expense(s) • $sharePct% of spend'),
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.82),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        InkWell(
                          onTap: onEdit,
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            padding: const EdgeInsets.all(7),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.18),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.edit_outlined, size: 17, color: Colors.white),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (isDual)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.18),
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
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.78),
                                      fontSize: 11,
                                    ),
                                  ),
                                  AmountText(
                                    money: p.totalIncome,
                                    color: const Color(0xFF86EFAC),
                                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    l10n.t('monthly_expenses'),
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.78),
                                      fontSize: 11,
                                    ),
                                  ),
                                  AmountText(
                                    money: p.totalSpent,
                                    color: const Color(0xFFFCA5A5),
                                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    l10n.t('project_net_profit'),
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.78),
                                      fontSize: 11,
                                    ),
                                  ),
                                  AmountText(
                                    money: p.netProfit,
                                    signed: true,
                                    color: Colors.white,
                                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l10n.t('total_project_expenses'),
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.80),
                                  fontSize: 11.5,
                                ),
                              ),
                              AmountText(
                                money: p.totalSpent,
                                color: Colors.white,
                                style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900),
                              ),
                            ],
                          ),
                          if (p.budgetAmount != null)
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  l10n.t('budgets'),
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.78),
                                    fontSize: 11,
                                  ),
                                ),
                                AmountText(
                                  money: p.budgetAmount!,
                                  color: Colors.white,
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                ),
                              ],
                            ),
                        ],
                      ),
                    if (p.budgetUsageRatio != null) ...[
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: p.budgetUsageRatio!.clamp(0.0, 1.0),
                          minHeight: 6,
                          color: p.isOverBudget ? const Color(0xFFFCA5A5) : Colors.white,
                          backgroundColor: Colors.white.withValues(alpha: 0.24),
                        ),
                      ),
                    ],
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
