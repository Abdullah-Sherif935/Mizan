import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/financial_engine/ledger_models.dart';
import '../../../domain/financial_engine/money.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../circles/data/circles_repository.dart';
import '../../circles/presentation/circle_detail_sheet.dart';
import '../../circles/presentation/circle_form_sheet.dart';
import '../../settings/presentation/preferences_controller.dart';
import '../data/debts_repository.dart';
import 'debt_form_sheet.dart';
import 'debt_payment_sheet.dart';

class DebtsScreen extends ConsumerStatefulWidget {
  const DebtsScreen({super.key});

  @override
  ConsumerState<DebtsScreen> createState() => _DebtsScreenState();
}

class _DebtsScreenState extends ConsumerState<DebtsScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final debtsAsync = ref.watch(debtsListProvider);
    final circlesAsync = ref.watch(circlesListProvider);
    final circles = circlesAsync.asData?.value ?? const <SavingsCircleSummary>[];
    final currency = ref.watch(preferencesProvider).defaultCurrency;

    void openCreate() {
      if (_tabCtrl.index == 2) {
        showModalBottomSheet<void>(
          context: context,
          useRootNavigator: true,
          isScrollControlled: true,
          useSafeArea: true,
          builder: (_) => const CircleFormSheet(),
        );
        return;
      }
      showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => DebtFormSheet(
          initialDirection: _tabCtrl.index == 0 ? DebtDirection.iOwe : DebtDirection.owedToMe,
        ),
      );
    }

    void openCreateCircle() {
      showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => const CircleFormSheet(),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.t('debts_title')),
        bottom: TabBar(
          controller: _tabCtrl,
          tabs: [
            Tab(text: l10n.t('money_i_owe')),
            Tab(text: l10n.t('money_owed_to_me')),
            Tab(text: l10n.t('savings_circles')),
          ],
        ),
      ),
      body: debtsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorStateView(
          message: e.toString(),
          onRetry: () => ref.invalidate(debtsListProvider),
        ),
        data: (debts) {
          final iOweList = debts.where((d) => d.direction == DebtDirection.iOwe).toList();
          final owedToMeList = debts.where((d) => d.direction == DebtDirection.owedToMe).toList();

          var totalIOwe = Money.zero(currencyCode: currency);
          var totalOwedToMe = Money.zero(currencyCode: currency);
          for (final d in debts) {
            if (d.currencyCode != currency ||
                d.status == DebtStatus.settled ||
                d.status == DebtStatus.cancelled) {
              continue;
            }
            if (d.direction == DebtDirection.iOwe) {
              totalIOwe = totalIOwe + d.remainingAmount;
            } else {
              totalOwedToMe = totalOwedToMe + d.remainingAmount;
            }
          }
          // Include active Savings Circles net positions (exact match with Home Dashboard)
          for (final c in circles) {
            if (c.currencyCode != currency || c.status == SavingsCircleStatus.cancelled) continue;
            if (c.netPosition.isPositive) {
              totalOwedToMe = totalOwedToMe + c.netPosition;
            } else if (c.netPosition.isNegative) {
              totalIOwe = totalIOwe + c.netPosition.abs();
            }
          }

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: MizanCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.t('money_i_owe'),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            const SizedBox(height: 4),
                            AmountText(money: totalIOwe, color: AppColors.debtIOwe),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: MizanCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.t('money_owed_to_me'),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            const SizedBox(height: 4),
                            AmountText(money: totalOwedToMe, color: AppColors.debtOwedToMe),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: TabBarView(
                  controller: _tabCtrl,
                  children: [
                    _DebtList(items: iOweList, onAdd: openCreate),
                    _DebtList(items: owedToMeList, onAdd: openCreate),
                    _SavingsCirclesTab(
                      circlesAsync: circlesAsync,
                      onCreate: openCreateCircle,
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _DebtList extends ConsumerWidget {
  const _DebtList({required this.items, required this.onAdd});
  final List<DebtRecord> items;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final allReminders = ref.watch(allDebtRemindersProvider).asData?.value ?? const [];
    if (items.isEmpty) {
      return EmptyStateView(
        icon: Icons.handshake_outlined,
        title: l10n.t('no_debts_title'),
        description: l10n.t('no_debts_desc'),
        actionLabel: l10n.t('add_debt'),
        onAction: onAdd,
      );
    }

    return RefreshIndicator(
      onRefresh: () async => invalidateFinancialProviders(ref),
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
        itemCount: items.length,
        itemBuilder: (context, index) {
          final d = items[index];
          final accent = d.direction == DebtDirection.iOwe
              ? AppColors.debtIOwe
              : AppColors.debtOwedToMe;
          final statusLabel = l10n.t('status_${d.status.dbValue}');
          final activeRemCount = allReminders
              .where((r) => r.debtId == d.id && !r.isCompleted)
              .length;

          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: MizanCard(
              onTap: () {
                showModalBottomSheet<void>(
                  context: context,
                  useRootNavigator: true,
                  isScrollControlled: true,
                  useSafeArea: true,
                  builder: (_) => DebtPaymentSheet(debt: d),
                );
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          d.counterpartyName,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      Chip(
                        label: Text(statusLabel, style: const TextStyle(fontSize: 11)),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(l10n.t('remaining_balance'),
                              style: Theme.of(context).textTheme.bodySmall),
                          AmountText(money: d.remainingAmount, color: accent),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(l10n.t('original_amount'),
                              style: Theme.of(context).textTheme.bodySmall),
                          AmountText(
                            money: d.originalAmount,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: d.progressRatio,
                      minHeight: 7,
                      color: accent,
                      backgroundColor: accent.withValues(alpha: 0.14),
                    ),
                  ),
                  if (d.dueDate != null || activeRemCount > 0) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (d.dueDate != null)
                          Text(
                            '${l10n.t('due_date')}: ${DateFormat.yMMMd(l10n.locale.languageCode).format(d.dueDate!)}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        if (activeRemCount > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.alarm_rounded, size: 13, color: AppColors.primary),
                                const SizedBox(width: 4),
                                Text(
                                  l10n.isArabic
                                      ? '$activeRemCount موعد سداد مجدول'
                                      : '$activeRemCount reminder(s)',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                  if (d.status != DebtStatus.cancelled) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        if (d.status != DebtStatus.settled) ...[
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 38),
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              ),
                              onPressed: () {
                                showModalBottomSheet<void>(
                                  context: context,
                                  useRootNavigator: true,
                                  isScrollControlled: true,
                                  useSafeArea: true,
                                  builder: (_) => DebtPaymentSheet(
                                    debt: d,
                                    initialMode: DebtSheetMode.payment,
                                  ),
                                );
                              },
                              icon: const Icon(Icons.payments_outlined, size: 16),
                              label: Text(
                                l10n.t('record_payment'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: FilledButton.tonalIcon(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 38),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            ),
                            onPressed: () {
                              showModalBottomSheet<void>(
                                context: context,
                                useRootNavigator: true,
                                isScrollControlled: true,
                                useSafeArea: true,
                                builder: (_) => DebtPaymentSheet(
                                  debt: d,
                                  initialMode: DebtSheetMode.addMore,
                                ),
                              );
                            },
                            icon: const Icon(Icons.add_rounded, size: 17),
                            label: Text(
                              l10n.t('add_to_debt_short'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton.filledTonal(
                          tooltip: l10n.isArabic ? 'جدولة مواعيد السداد والتذكير' : 'Repayment Schedule & Reminders',
                          onPressed: () {
                            showModalBottomSheet<void>(
                              context: context,
                              useRootNavigator: true,
                              isScrollControlled: true,
                              useSafeArea: true,
                              builder: (_) => DebtPaymentSheet(
                                debt: d,
                                initialMode: DebtSheetMode.schedule,
                              ),
                            );
                          },
                          icon: const Icon(Icons.alarm_add_rounded, size: 19),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SavingsCirclesTab extends ConsumerWidget {
  const _SavingsCirclesTab({
    required this.circlesAsync,
    required this.onCreate,
  });

  final AsyncValue<List<SavingsCircleSummary>> circlesAsync;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return circlesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => ErrorStateView(
        message: e.toString(),
        onRetry: () => ref.invalidate(circlesListProvider),
      ),
      data: (circles) {
        if (circles.isEmpty) {
          return EmptyStateView(
            icon: Icons.groups_outlined,
            title: l10n.t('no_circles_title'),
            description: l10n.t('no_circles_desc'),
            actionLabel: l10n.t('create_circle'),
            onAction: onCreate,
          );
        }

        return RefreshIndicator(
          onRefresh: () async => invalidateFinancialProviders(ref),
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
            itemCount: circles.length,
            itemBuilder: (context, index) {
              final c = circles[index];
              final accent = AppColors.parseHex(c.colorHex);
              final net = c.netPosition;
              final Color posColor;
              final String posLabel;
              if (net.isPositive) {
                posColor = AppColors.debtOwedToMe;
                posLabel = l10n.isArabic ? 'لك عند الجمعية' : 'Owed to You';
              } else if (net.isNegative) {
                posColor = AppColors.debtIOwe;
                posLabel = l10n.isArabic ? 'عليك للجمعية' : 'You Owe Circle';
              } else {
                posColor = AppColors.income;
                posLabel = l10n.isArabic ? 'متوازن' : 'Balanced';
              }

              final surfaceBase = isDark ? AppColors.darkSurface : Colors.white;
              final cardBg = Color.alphaBlend(
                accent.withValues(alpha: isDark ? 0.13 : 0.045),
                surfaceBase,
              );
              final nextPayout = c.pendingPayouts.isNotEmpty ? c.pendingPayouts.first : null;
              final isCompleted = c.status == SavingsCircleStatus.completed;

              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Material(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(20),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () {
                      showModalBottomSheet<void>(
                        context: context,
                        useRootNavigator: true,
                        isScrollControlled: true,
                        useSafeArea: true,
                        builder: (_) => CircleDetailSheet(
                          circle: c,
                          initialMode: CircleSheetMode.history,
                        ),
                      );
                    },
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: accent.withValues(alpha: isDark ? 0.28 : 0.20),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(height: 4, color: accent),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 38,
                                      height: 38,
                                      decoration: BoxDecoration(
                                        color: accent.withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(11),
                                      ),
                                      child: Icon(Icons.groups_rounded, color: accent, size: 21),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  c.name,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: theme.textTheme.titleMedium?.copyWith(
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ),
                                              if (isCompleted) ...[
                                                const SizedBox(width: 6),
                                                Container(
                                                  padding: const EdgeInsets.symmetric(
                                                      horizontal: 7, vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color: AppColors.income.withValues(alpha: 0.14),
                                                    borderRadius: BorderRadius.circular(8),
                                                  ),
                                                  child: Text(
                                                    l10n.isArabic ? 'مكتملة' : 'Completed',
                                                    style: const TextStyle(
                                                      fontSize: 10.5,
                                                      fontWeight: FontWeight.w700,
                                                      color: AppColors.income,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                          Text(
                                            [
                                              if (c.organizerName != null &&
                                                  c.organizerName!.isNotEmpty)
                                                c.organizerName!,
                                              l10n.isArabic
                                                  ? 'يوم ${c.paymentDay} شهرياً'
                                                  : 'Day ${c.paymentDay} monthly',
                                              if (c.reminderDaysBefore > 0)
                                                l10n.isArabic
                                                    ? 'تذكير قبل ${c.reminderDaysBefore} يوم'
                                                    : '${c.reminderDaysBefore}d reminder',
                                            ].join(' • '),
                                            style: theme.textTheme.bodySmall?.copyWith(
                                              color: theme.colorScheme.onSurfaceVariant,
                                              fontSize: 11.5,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: l10n.t('edit'),
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () {
                                        showModalBottomSheet<void>(
                                          context: context,
                                          useRootNavigator: true,
                                          isScrollControlled: true,
                                          useSafeArea: true,
                                          builder: (_) => CircleFormSheet(existing: c),
                                        );
                                      },
                                      icon: const Icon(Icons.edit_outlined, size: 19),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                  decoration: BoxDecoration(
                                    color: posColor.withValues(alpha: isDark ? 0.16 : 0.08),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: posColor.withValues(alpha: 0.28)),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        posLabel,
                                        style: theme.textTheme.labelMedium?.copyWith(
                                          color: posColor,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      AmountText(
                                        money: net.abs(),
                                        color: posColor,
                                        style: theme.textTheme.titleMedium?.copyWith(
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.04)
                                        : Colors.black.withValues(alpha: 0.025),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: _CircleMetric(
                                          label: l10n.t('monthly_installment'),
                                          child: AmountText(
                                            money: c.monthlyAmount,
                                            style: theme.textTheme.bodySmall?.copyWith(
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        child: _CircleMetric(
                                          label: l10n.t('circle_total_paid'),
                                          child: AmountText(
                                            money: c.totalPaid,
                                            style: theme.textTheme.bodySmall?.copyWith(
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        child: _CircleMetric(
                                          label: l10n.t('circle_total_received'),
                                          child: AmountText(
                                            money: c.totalReceived,
                                            style: theme.textTheme.bodySmall?.copyWith(
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          l10n.isArabic
                                              ? 'الأقساط: ${c.paidMonths.length} من ${c.totalMonths}'
                                              : 'Paid: ${c.paidMonths.length} / ${c.totalMonths}',
                                          style: theme.textTheme.labelSmall?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 7, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: (c.remainingMonths == 0
                                                    ? AppColors.income
                                                    : accent)
                                                .withValues(alpha: isDark ? 0.22 : 0.12),
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            c.remainingMonths == 0
                                                ? (l10n.isArabic ? 'اكتملت ✓' : 'Done ✓')
                                                : (l10n.isArabic
                                                    ? (c.remainingMonths == 1
                                                        ? 'متبقي شهر'
                                                        : c.remainingMonths == 2
                                                            ? 'متبقي شهران'
                                                            : 'متبقي ${c.remainingMonths} شهور')
                                                    : '${c.remainingMonths} mo left'),
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w800,
                                              color: c.remainingMonths == 0
                                                  ? AppColors.income
                                                  : accent,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (nextPayout != null)
                                      Flexible(
                                        child: Text(
                                          l10n.isArabic
                                              ? 'القبض القادم: ش${nextPayout.monthNumber} (${nextPayout.expectedAmount.format(locale: 'ar')})'
                                              : 'Next: M${nextPayout.monthNumber} (${nextPayout.expectedAmount.format()})',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.labelSmall?.copyWith(
                                            color: AppColors.warning,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: LinearProgressIndicator(
                                    value: c.progressRatio,
                                    minHeight: 7,
                                    color: accent,
                                    backgroundColor: accent.withValues(alpha: 0.14),
                                  ),
                                ),
                                if (!isCompleted) ...[
                                  const SizedBox(height: 12),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: FilledButton.tonalIcon(
                                          style: FilledButton.styleFrom(
                                            minimumSize: const Size(0, 38),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 10, vertical: 6),
                                          ),
                                          onPressed: () {
                                            showModalBottomSheet<void>(
                                              context: context,
                                              useRootNavigator: true,
                                              isScrollControlled: true,
                                              useSafeArea: true,
                                              builder: (_) => CircleDetailSheet(
                                                circle: c,
                                                initialMode: CircleSheetMode.pay,
                                              ),
                                            );
                                          },
                                          icon: const Icon(Icons.payments_outlined, size: 17),
                                          label: Text(
                                            l10n.t('pay_installment'),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ),
                                      if (nextPayout != null) ...[
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: OutlinedButton.icon(
                                            style: OutlinedButton.styleFrom(
                                              minimumSize: const Size(0, 38),
                                              padding: const EdgeInsets.symmetric(
                                                  horizontal: 10, vertical: 6),
                                            ),
                                            onPressed: () {
                                              showModalBottomSheet<void>(
                                                context: context,
                                                useRootNavigator: true,
                                                isScrollControlled: true,
                                                useSafeArea: true,
                                                builder: (_) => CircleDetailSheet(
                                                  circle: c,
                                                  initialMode: CircleSheetMode.payout,
                                                ),
                                              );
                                            },
                                            icon: const Icon(
                                              Icons.account_balance_wallet_outlined,
                                              size: 17,
                                            ),
                                            label: Text(
                                              l10n.t('receive_payout'),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _CircleMetric extends StatelessWidget {
  const _CircleMetric({required this.label, required this.child});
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
        child,
      ],
    );
  }
}
