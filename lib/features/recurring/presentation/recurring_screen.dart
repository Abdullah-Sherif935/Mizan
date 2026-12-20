import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/notifications/notification_service.dart';
import '../../../domain/financial_engine/money.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../auth/data/auth_repository.dart';
import '../data/recurring_repository.dart';

class RecurringScreen extends ConsumerWidget {
  const RecurringScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final rulesAsync = ref.watch(recurringRulesProvider);

    Future<void> openAddRule() async {
      final accounts = ref.read(activeAccountsProvider).asData?.value ?? [];
      if (accounts.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Create an account first.')),
        );
        return;
      }

      final titleCtrl = TextEditingController();
      final amountCtrl = TextEditingController();
      String entryType = 'expense';
      String accountId = accounts.first.id;
      RecurringFrequency freq = RecurringFrequency.monthly;
      DateTime startDate = DateTime.now();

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
                  Text(l10n.t('add_recurring'),
                      style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  TextField(
                    controller: titleCtrl,
                    decoration: InputDecoration(
                      labelText: l10n.isArabic
                          ? 'العنوان (مثلاً: إيجار، إنترنت، اشتراك، راتب)'
                          : 'Title (e.g., Monthly Salary, Rent, Internet Bill)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<String>(
                    segments: [
                      ButtonSegment(value: 'expense', label: Text(l10n.t('expense'))),
                      ButtonSegment(value: 'income', label: Text(l10n.t('income'))),
                    ],
                    selected: {entryType},
                    onSelectionChanged: (s) => setS(() => entryType = s.first),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: accountId,
                    decoration: InputDecoration(labelText: l10n.t('account')),
                    items: accounts
                        .map((a) => DropdownMenuItem(value: a.id, child: Text('${a.name} (${a.currencyCode})')))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setS(() => accountId = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: amountCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: l10n.t('amount')),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<RecurringFrequency>(
                    initialValue: freq,
                    decoration: InputDecoration(labelText: l10n.t('frequency')),
                    items: RecurringFrequency.values
                        .map((f) => DropdownMenuItem(value: f, child: Text(l10n.t(f.dbValue))))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setS(() => freq = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.event_outlined, size: 20),
                    title: Text(l10n.isArabic ? 'تاريخ الاستحقاق / البدء' : 'Start / Next Due Date'),
                    subtitle: Text(DateFormat.yMMMd(l10n.locale.languageCode).format(startDate)),
                    trailing: TextButton(
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: startDate,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null) setS(() => startDate = picked);
                      },
                      child: Text(l10n.t('edit')),
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    onPressed: () async {
                      final user = ref.read(currentUserProvider);
                      if (user == null || titleCtrl.text.trim().isEmpty || amountCtrl.text.trim().isEmpty) {
                        return;
                      }
                      final acc = accounts.firstWhere((a) => a.id == accountId);
                      await ref.read(recurringRepositoryProvider).createRule(
                            userId: user.id,
                            title: titleCtrl.text,
                            entryType: entryType,
                            accountId: acc.id,
                            amount: Money.parse(amountCtrl.text, currencyCode: acc.currencyCode),
                            frequency: freq,
                            startDate: startDate,
                          );
                      invalidateFinancialProviders(ref);
                      await refreshUserNotifications(ref);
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
        title: Text(l10n.t('recurring_transactions')),
        actions: [
          TextButton.icon(
            onPressed: () async {
              final count = await ref.read(recurringRepositoryProvider).processDueNow();
              invalidateFinancialProviders(ref);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Processed $count due recurring transaction(s) idempotently.')),
                );
              }
            },
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(l10n.t('process_due_now')),
          ),
          IconButton(onPressed: openAddRule, icon: const Icon(Icons.add_circle_outline)),
        ],
      ),
      body: rulesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorStateView(
          message: e.toString(),
          onRetry: () => ref.invalidate(recurringRulesProvider),
        ),
        data: (rules) {
          if (rules.isEmpty) {
            return EmptyStateView(
              icon: Icons.repeat_rounded,
              title: l10n.t('recurring_transactions'),
              description: l10n.isArabic
                  ? 'سجّل الإيجار والفواتير والاشتراكات والمرتب مرة واحدة ليذكّرك ميزان تلقائياً في موعدها.'
                  : 'Automate salary, rent, bills, subscriptions, and installments with automatic reminders.',
              actionLabel: l10n.t('add_recurring'),
              onAction: openAddRule,
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: rules.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final r = rules[index];
              return MizanCard(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r.title,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${r.entryType == 'income' ? l10n.t('income') : l10n.t('expense')} • ${l10n.t(r.frequency.dbValue)} • '
                            '${l10n.t('next_run')}: ${DateFormat.yMMMd(l10n.locale.languageCode).format(r.nextRunDate)}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    AmountText(money: r.amount),
                    Switch(
                      value: r.isActive,
                      onChanged: (v) async {
                        await ref.read(recurringRepositoryProvider).toggleActive(r.id, v);
                        ref.invalidate(recurringRulesProvider);
                        await refreshUserNotifications(ref);
                      },
                    ),
                    IconButton(
                      tooltip: l10n.t('delete'),
                      icon: const Icon(Icons.delete_outline, size: 18),
                      onPressed: () async {
                        await ref.read(recurringRepositoryProvider).deleteRule(r.id);
                        ref.invalidate(recurringRulesProvider);
                        await refreshUserNotifications(ref);
                      },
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
