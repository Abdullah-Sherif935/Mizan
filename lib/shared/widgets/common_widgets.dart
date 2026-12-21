import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/theme/app_colors.dart';
import '../../domain/financial_engine/money.dart';
import '../../features/accounts/data/accounts_repository.dart';
import '../../features/accounts/domain/account_model.dart';
import '../../features/budgets/data/budgets_repository.dart';
import '../../features/circles/data/circles_repository.dart';
import '../../features/dashboard/data/dashboard_repository.dart';
import '../../features/debts/data/debts_repository.dart';
import '../../features/projects/data/projects_repository.dart';
import '../../features/recurring/data/recurring_repository.dart';
import '../../features/savings_goals/data/savings_goals_repository.dart';
import '../../features/settings/presentation/preferences_controller.dart';
import '../../features/sync/data/sync_engine.dart';

class TransactionsRevisionNotifier extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state = state + 1;
}

final transactionsRevisionProvider = NotifierProvider<TransactionsRevisionNotifier, int>(
  TransactionsRevisionNotifier.new,
);

/// Refreshes all financial read providers after any ledger mutation.
void invalidateFinancialProviders(WidgetRef ref) {
  ref.invalidate(accountsListProvider);
  ref.invalidate(activeAccountsProvider);
  ref.invalidate(dashboardSummaryProvider);
  ref.invalidate(previousPeriodSummaryProvider);
  ref.invalidate(spendingByCategoryProvider);
  ref.invalidate(spendingByProjectProvider);
  ref.invalidate(monthlyCashflowSeriesProvider);
  ref.invalidate(homeDashboardSummaryProvider);
  ref.invalidate(homeSpendingByCategoryProvider);
  ref.invalidate(homeSpendingByProjectProvider);
  ref.invalidate(homeMonthlyCashflowSeriesProvider);
  ref.invalidate(debtsListProvider);
  ref.invalidate(allDebtRemindersProvider);
  ref.invalidate(circlesListProvider);
  ref.invalidate(projectsListProvider);
  ref.invalidate(activeProjectsProvider);
  ref.invalidate(budgetProgressProvider);
  ref.invalidate(recurringRulesProvider);
  ref.invalidate(savingsGoalsProvider);
  ref.read(transactionsRevisionProvider.notifier).bump();
  ref.read(syncControllerProvider.notifier).refreshQueue();
}

class MizanCard extends StatelessWidget {
  const MizanCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.color,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final card = Card(
      color: color,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
    return card;
  }
}

class AmountText extends ConsumerWidget {
  const AmountText({
    super.key,
    required this.money,
    this.style,
    this.signed = false,
    this.colorize = false,
    this.color,
    this.maxLines = 1,
  });

  final Money money;
  final TextStyle? style;
  final bool signed;
  final bool colorize;
  final Color? color;
  final int maxLines;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(preferencesProvider);
    final resolvedColor = color ??
        (colorize
            ? (money.isPositive
                ? AppColors.income
                : money.isNegative
                    ? AppColors.expense
                    : null)
            : null);

    final text = prefs.hideBalances
        ? '••••••'
        : money.format(locale: prefs.localeCode, signed: signed);

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: Text(
        text,
        key: ValueKey(text),
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: (style ?? Theme.of(context).textTheme.titleMedium)?.copyWith(
          color: resolvedColor,
          fontFeatures: const [FontFeature.tabularFigures()],
          fontWeight: style?.fontWeight ?? FontWeight.w700,
        ),
      ),
    );
  }
}

IconData accountTypeIcon(FinancialAccountType type) {
  switch (type) {
    case FinancialAccountType.cash:
      return Icons.payments_outlined;
    case FinancialAccountType.bank:
      return Icons.account_balance_outlined;
    case FinancialAccountType.wallet:
      return Icons.account_balance_wallet_outlined;
    case FinancialAccountType.savings:
      return Icons.savings_outlined;
    case FinancialAccountType.creditCard:
      return Icons.credit_card_outlined;
    case FinancialAccountType.custom:
      return Icons.folder_special_outlined;
  }
}

String accountTypeLabel(AppLocalizations l10n, FinancialAccountType type) {
  switch (type) {
    case FinancialAccountType.cash:
      return l10n.t('type_cash');
    case FinancialAccountType.bank:
      return l10n.t('type_bank');
    case FinancialAccountType.wallet:
      return l10n.t('type_wallet');
    case FinancialAccountType.savings:
      return l10n.t('type_savings');
    case FinancialAccountType.creditCard:
      return l10n.t('type_credit_card');
    case FinancialAccountType.custom:
      return l10n.t('type_custom');
  }
}

class EmptyStateView extends StatelessWidget {
  const EmptyStateView({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String description;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 40, color: theme.colorScheme.primary),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                description,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: onAction,
                  icon: const Icon(Icons.add),
                  label: Text(actionLabel!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class ErrorStateView extends StatelessWidget {
  const ErrorStateView({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 44, color: AppColors.expense),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: Text(l10n.t('retry')),
            ),
          ],
        ),
      ),
    );
  }
}

Future<bool> showMizanConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String? confirmLabel,
  bool isDestructive = false,
}) async {
  final l10n = AppLocalizations.of(context);
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(l10n.t('cancel')),
        ),
        FilledButton(
          style: isDestructive
              ? FilledButton.styleFrom(backgroundColor: AppColors.expense)
              : null,
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmLabel ?? l10n.t('confirm')),
        ),
      ],
    ),
  );
  return result ?? false;
}

class SyncStatusBanner extends ConsumerWidget {
  const SyncStatusBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final syncState = ref.watch(syncControllerProvider);
    final l10n = AppLocalizations.of(context);

    // Stay invisible during normal offline use & silent background syncing;
    // only surface a banner if a genuine server sync conflict needs user review.
    if (!syncState.hasConflicts) {
      return const SizedBox.shrink();
    }

    final Color bg;
    final Color fg;
    final IconData icon;
    final String text;

    if (syncState.hasConflicts) {
      bg = AppColors.expenseSoft;
      fg = AppColors.expense;
      icon = Icons.warning_amber_rounded;
      text = '${syncState.conflictCount} ${l10n.t('conflict_banner')}';
    } else if (!syncState.isOnline) {
      bg = AppColors.warningSoft;
      fg = const Color(0xFF92400E);
      icon = Icons.cloud_off_outlined;
      text = l10n.t('offline_banner');
    } else {
      bg = AppColors.transferSoft;
      fg = AppColors.transfer;
      icon = Icons.sync;
      text = '${syncState.pendingCount} ${l10n.t('pending_sync_banner')}';
    }

    return Material(
      color: bg,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Icon(icon, color: fg, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: fg,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ),
            if (syncState.isOnline && syncState.pendingCount > 0)
              TextButton(
                onPressed: syncState.isSyncing
                    ? null
                    : () async {
                        await ref.read(syncControllerProvider.notifier).syncNow();
                        invalidateFinancialProviders(ref);
                      },
                child: Text(l10n.t('sync_now')),
              ),
          ],
        ),
      ),
    );
  }
}
