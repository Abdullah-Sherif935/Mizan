import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../data/accounts_repository.dart';
import '../domain/account_model.dart';
import 'account_form_sheet.dart';

class AccountsScreen extends ConsumerWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final accountsAsync = ref.watch(accountsListProvider);
    final showArchived = ref.watch(showArchivedAccountsProvider);

    void openCreate() {
      showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => const AccountFormSheet(),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.t('accounts_title')),
        actions: [
          FilterChip(
            label: Text(l10n.t('show_archived')),
            selected: showArchived,
            onSelected: (v) => ref.read(showArchivedAccountsProvider.notifier).set(v),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: l10n.t('add_account'),
            onPressed: openCreate,
            icon: const Icon(Icons.add_circle_outline),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => invalidateFinancialProviders(ref),
        child: accountsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ErrorStateView(
            message: e.toString(),
            onRetry: () => ref.invalidate(accountsListProvider),
          ),
          data: (accounts) {
            if (accounts.isEmpty) {
              return EmptyStateView(
                icon: Icons.account_balance_wallet_outlined,
                title: l10n.t('no_accounts_title'),
                description: l10n.t('no_accounts_desc'),
                actionLabel: l10n.t('add_account'),
                onAction: openCreate,
              );
            }

            final assets = accounts.where((a) => !a.isLiability).toList();
            final liabilities = accounts.where((a) => a.isLiability).toList();

            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
              children: [
                if (assets.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      l10n.t('asset_accounts'),
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ),
                  ...assets.map((acc) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _AccountTile(account: acc),
                      )),
                ],
                if (liabilities.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      l10n.t('credit_liability_accounts'),
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: AppColors.debtIOwe,
                          ),
                    ),
                  ),
                  ...liabilities.map((acc) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _AccountTile(account: acc),
                      )),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _AccountTile extends StatelessWidget {
  const _AccountTile({required this.account});
  final FinancialAccount account;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final accent = AppColors.parseHex(account.colorHex);
    final theme = Theme.of(context);

    return MizanCard(
      onTap: () => context.push('/accounts/${account.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(accountTypeIcon(account.type), color: accent),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            account.name,
                            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (account.isArchived) ...[
                          const SizedBox(width: 8),
                          Chip(
                            label: const Text('Archived', style: TextStyle(fontSize: 11)),
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        accountTypeLabel(l10n, account.type),
                        if (account.institutionName != null) account.institutionName!,
                        account.currencyCode,
                      ].join(' • '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  AmountText(
                    money: account.balance,
                    colorize: true,
                    style: theme.textTheme.titleMedium,
                  ),
                  if (account.isLiability)
                    Text(
                      l10n.t('amount_owed'),
                      style: theme.textTheme.labelSmall?.copyWith(color: AppColors.debtIOwe),
                    ),
                ],
              ),
            ],
          ),
          if (account.isLiability && account.creditLimit != null) ...[
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${l10n.t('credit_limit')}: ${account.creditLimit!.format()}',
                  style: theme.textTheme.bodySmall,
                ),
                if (account.availableCredit != null)
                  Text(
                    '${l10n.t('available_credit')}: ${account.availableCredit!.format()}',
                    style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
