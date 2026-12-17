import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../transactions/data/transactions_repository.dart';
import '../../transactions/domain/transaction_model.dart';
import '../../transactions/presentation/add_transaction_sheet.dart';
import '../../transactions/presentation/transaction_detail_sheet.dart';
import '../data/accounts_repository.dart';
import '../domain/account_model.dart';
import 'account_form_sheet.dart';

final _accountDetailProvider = FutureProvider.family<FinancialAccount?, String>((ref, id) async {
  return ref.watch(accountsRepositoryProvider).fetchAccountById(id);
});

final _accountTransactionsProvider =
    FutureProvider.family<List<TransactionRecord>, String>((ref, accountId) async {
  return ref.watch(transactionsRepositoryProvider).fetchTransactions(
        filter: TransactionFilter(accountId: accountId),
        page: 0,
        pageSize: 50,
      );
});

class AccountDetailScreen extends ConsumerWidget {
  const AccountDetailScreen({super.key, required this.accountId});
  final String accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final accAsync = ref.watch(_accountDetailProvider(accountId));
    final txnsAsync = ref.watch(_accountTransactionsProvider(accountId));

    return accAsync.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(
        appBar: AppBar(),
        body: ErrorStateView(
          message: e.toString(),
          onRetry: () => ref.invalidate(_accountDetailProvider(accountId)),
        ),
      ),
      data: (account) {
        if (account == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: Text('Account not found')),
          );
        }

        final accent = AppColors.parseHex(account.colorHex);
        return Scaffold(
          appBar: AppBar(
            title: Text(account.name),
            actions: [
              IconButton(
                tooltip: l10n.t('edit_account'),
                onPressed: () async {
                  final updated = await showModalBottomSheet<bool>(
                    context: context,
                    useRootNavigator: true,
                    isScrollControlled: true,
                    useSafeArea: true,
                    builder: (_) => AccountFormSheet(existing: account),
                  );
                  if (updated == true) {
                    ref.invalidate(_accountDetailProvider(accountId));
                  }
                },
                icon: const Icon(Icons.edit_outlined),
              ),
              IconButton(
                tooltip: account.isArchived
                    ? l10n.t('unarchive_account')
                    : l10n.t('archive_account'),
                onPressed: () async {
                  final ok = await showMizanConfirmDialog(
                    context,
                    title: account.isArchived
                        ? l10n.t('unarchive_account')
                        : l10n.t('archive_account'),
                    message: account.isArchived
                        ? 'Restore "${account.name}" to your active accounts?'
                        : 'Archive "${account.name}"? Historical ledger entries will remain intact.',
                  );
                  if (!ok) return;
                  await ref.read(accountsRepositoryProvider).setArchived(
                        accountId: account.id,
                        archived: !account.isArchived,
                      );
                  invalidateFinancialProviders(ref);
                  ref.invalidate(_accountDetailProvider(accountId));
                },
                icon: Icon(account.isArchived ? Icons.unarchive_outlined : Icons.archive_outlined),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () async {
              await showModalBottomSheet<void>(
                context: context,
                useRootNavigator: true,
                isScrollControlled: true,
                useSafeArea: true,
                builder: (_) => AddTransactionSheet(preselectedAccountId: account.id),
              );
              ref.invalidate(_accountDetailProvider(accountId));
              ref.invalidate(_accountTransactionsProvider(accountId));
            },
            icon: const Icon(Icons.add),
            label: Text(l10n.t('add_transaction')),
          ),
          body: RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(_accountDetailProvider(accountId));
              ref.invalidate(_accountTransactionsProvider(accountId));
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [accent, accent.withValues(alpha: 0.78)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(accountTypeIcon(account.type), color: Colors.white),
                          const SizedBox(width: 8),
                          Text(
                            '${accountTypeLabel(l10n, account.type)} • ${account.currencyCode}',
                            style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        l10n.t('current_balance'),
                        style: const TextStyle(color: Colors.white70, fontSize: 13),
                      ),
                      const SizedBox(height: 4),
                      AmountText(
                        money: account.balance,
                        color: Colors.white,
                        style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                      if (account.isLiability && account.creditLimit != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          '${l10n.t('credit_limit')}: ${account.creditLimit!.format()}  •  '
                          '${l10n.t('available_credit')}: ${account.availableCredit?.format() ?? '-'}',
                          style: const TextStyle(color: Colors.white, fontSize: 13),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  l10n.t('transactions_title'),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                txnsAsync.when(
                  loading: () => const Center(child: Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(),
                  )),
                  error: (e, _) => ErrorStateView(
                    message: e.toString(),
                    onRetry: () => ref.invalidate(_accountTransactionsProvider(accountId)),
                  ),
                  data: (txns) {
                    if (txns.isEmpty) {
                      return EmptyStateView(
                        icon: Icons.receipt_long_outlined,
                        title: l10n.t('no_transactions_title'),
                        description: l10n.t('no_transactions_desc'),
                      );
                    }
                    return Column(
                      children: txns.map((t) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: MizanCard(
                            onTap: () async {
                              await showModalBottomSheet<void>(
                                context: context,
                                useRootNavigator: true,
                                isScrollControlled: true,
                                useSafeArea: true,
                                builder: (_) => TransactionDetailSheet(transaction: t),
                              );
                              ref.invalidate(_accountDetailProvider(accountId));
                              ref.invalidate(_accountTransactionsProvider(accountId));
                            },
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        t.description.isEmpty ? t.entryType.dbValue : t.description,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleSmall
                                            ?.copyWith(fontWeight: FontWeight.w700),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        DateFormat.yMMMd(l10n.locale.languageCode)
                                            .format(t.entryDate.toLocal()),
                                        style: Theme.of(context).textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                AmountText(money: t.amount),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
