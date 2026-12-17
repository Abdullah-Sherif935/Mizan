import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/financial_engine/money.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../auth/data/auth_repository.dart';
import '../../settings/presentation/preferences_controller.dart';
import '../data/savings_goals_repository.dart';

class SavingsGoalsScreen extends ConsumerWidget {
  const SavingsGoalsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final goalsAsync = ref.watch(savingsGoalsProvider);
    final currency = ref.watch(preferencesProvider).defaultCurrency;

    Future<void> openCreateGoal() async {
      final nameCtrl = TextEditingController();
      final targetCtrl = TextEditingController();
      final currentCtrl = TextEditingController(text: '0');
      DateTime? targetDate;
      String? accountId;
      final accounts = ref.read(activeAccountsProvider).asData?.value ?? [];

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
                Text(l10n.t('add_goal'),
                    style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Goal Name')),
                const SizedBox(height: 12),
                TextField(
                  controller: targetCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: '${l10n.t('target_amount')} ($currency)'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: currentCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: l10n.t('current_progress')),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  initialValue: accountId,
                  decoration: InputDecoration(labelText: l10n.t('link_account_optional')),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('None')),
                    ...accounts.map((a) => DropdownMenuItem(value: a.id, child: Text(a.name))),
                  ],
                  onChanged: (v) => setS(() => accountId = v),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(l10n.t('target_date')),
                  subtitle: Text(targetDate == null ? '-' : DateFormat.yMMMd().format(targetDate!)),
                  trailing: TextButton(
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: ctx,
                        initialDate: DateTime.now().add(const Duration(days: 180)),
                        firstDate: DateTime.now(),
                        lastDate: DateTime(2100),
                      );
                      if (d != null) setS(() => targetDate = d);
                    },
                    child: Text(l10n.t('edit')),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () async {
                    final user = ref.read(currentUserProvider);
                    if (user == null || nameCtrl.text.trim().isEmpty || targetCtrl.text.trim().isEmpty) {
                      return;
                    }
                    await ref.read(savingsGoalsRepositoryProvider).createGoal(
                          userId: user.id,
                          name: nameCtrl.text,
                          targetAmount: Money.parse(targetCtrl.text, currencyCode: currency),
                          currentAmount: currentCtrl.text.trim().isEmpty
                              ? Money.zero(currencyCode: currency)
                              : Money.parse(currentCtrl.text, currencyCode: currency),
                          targetDate: targetDate,
                          accountId: accountId,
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
        title: Text(l10n.t('savings_goals')),
        actions: [
          IconButton(onPressed: openCreateGoal, icon: const Icon(Icons.add_circle_outline)),
        ],
      ),
      body: goalsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorStateView(
          message: e.toString(),
          onRetry: () => ref.invalidate(savingsGoalsProvider),
        ),
        data: (goals) {
          if (goals.isEmpty) {
            return EmptyStateView(
              icon: Icons.savings_outlined,
              title: l10n.t('savings_goals'),
              description: 'Track emergency funds, travel, home down payments, and financial milestones.',
              actionLabel: l10n.t('add_goal'),
              onAction: openCreateGoal,
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: goals.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final g = goals[index];
              final color = AppColors.parseHex(g.colorHex);
              return MizanCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            g.name,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            final ctrl = TextEditingController(
                              text: g.currentAmount.amount.toStringAsFixed(2),
                            );
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: Text(l10n.t('contribute')),
                                content: TextField(
                                  controller: ctrl,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  decoration: InputDecoration(labelText: l10n.t('current_progress')),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.of(ctx).pop(false),
                                    child: Text(l10n.t('cancel')),
                                  ),
                                  FilledButton(
                                    onPressed: () => Navigator.of(ctx).pop(true),
                                    child: Text(l10n.t('save')),
                                  ),
                                ],
                              ),
                            );
                            if (ok == true) {
                              await ref.read(savingsGoalsRepositoryProvider).updateProgress(
                                    goalId: g.id,
                                    newCurrentAmount: Money.parse(ctrl.text, currencyCode: g.currencyCode),
                                    targetAmount: g.targetAmount,
                                  );
                              ref.invalidate(savingsGoalsProvider);
                            }
                          },
                          child: Text(l10n.t('contribute')),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('${g.currentAmount.format()} / ${g.targetAmount.format()}'),
                        Text('${(g.progressRatio * 100).toStringAsFixed(0)}%',
                            style: TextStyle(fontWeight: FontWeight.w700, color: color)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: g.progressRatio,
                        minHeight: 8,
                        color: color,
                        backgroundColor: color.withValues(alpha: 0.16),
                      ),
                    ),
                    if (g.targetDate != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        '${l10n.t('target_date')}: ${DateFormat.yMMMd(l10n.locale.languageCode).format(g.targetDate!)}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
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
