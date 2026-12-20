import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/financial_engine/ledger_models.dart';
import '../../../domain/financial_engine/money.dart';
import '../../../shared/widgets/common_widgets.dart';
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
    _tabCtrl = TabController(length: 2, vsync: this);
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
    final currency = ref.watch(preferencesProvider).defaultCurrency;

    void openCreate() {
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

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.t('debts_title')),
        bottom: TabBar(
          controller: _tabCtrl,
          tabs: [
            Tab(text: l10n.t('money_i_owe')),
            Tab(text: l10n.t('money_owed_to_me')),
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
