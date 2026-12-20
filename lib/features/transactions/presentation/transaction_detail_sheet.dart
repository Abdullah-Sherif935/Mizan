import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/financial_engine/ledger_models.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../sync/data/sync_engine.dart';
import '../data/transactions_repository.dart';
import '../domain/transaction_model.dart';
import 'add_transaction_sheet.dart';

final _entryLinesProvider = FutureProvider.family<List<JournalLineRecord>, String>((ref, id) async {
  return ref.watch(transactionsRepositoryProvider).fetchJournalLines(id);
});

final _entryAttachmentsProvider =
    FutureProvider.family<List<AttachmentRecord>, String>((ref, id) async {
  return ref.watch(transactionsRepositoryProvider).fetchAttachments(id);
});

class TransactionDetailSheet extends ConsumerStatefulWidget {
  const TransactionDetailSheet({super.key, required this.transaction});
  final TransactionRecord transaction;

  @override
  ConsumerState<TransactionDetailSheet> createState() => _TransactionDetailSheetState();
}

class _TransactionDetailSheetState extends ConsumerState<TransactionDetailSheet> {
  bool _reversing = false;

  Future<void> _handleDelete() async {
    final l10n = AppLocalizations.of(context);
    final ok = await showMizanConfirmDialog(
      context,
      title: l10n.t('delete_transaction'),
      message: l10n.t('delete_transaction_confirm'),
      confirmLabel: l10n.t('delete'),
      isDestructive: true,
    );
    if (!ok) return;

    setState(() => _reversing = true);
    try {
      if (widget.transaction.isPendingLocal && widget.transaction.id.startsWith('pending_')) {
        final opId = widget.transaction.id.substring('pending_'.length);
        await ref.read(syncControllerProvider.notifier).discardConflict(opId);
      } else {
        await ref.read(transactionsRepositoryProvider).reverseEntry(
              entryId: widget.transaction.id,
              reason: 'Deleted/cancelled by user',
              original: widget.transaction,
            );
      }
      invalidateFinancialProviders(ref);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _reversing = false);
    }
  }

  Future<void> _handleEdit() async {
    final edited = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => AddTransactionSheet(existing: widget.transaction),
    );
    if (edited == true && mounted) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final txn = widget.transaction;
    final linesAsync = ref.watch(_entryLinesProvider(txn.id));
    final attachmentsAsync = ref.watch(_entryAttachmentsProvider(txn.id));
    final theme = Theme.of(context);

    final canDelete = !txn.isReversed && txn.entryType != JournalEntryType.reversal;
    final canEdit = canDelete &&
        !txn.isPendingLocal &&
        const [
          JournalEntryType.income,
          JournalEntryType.expense,
          JournalEntryType.transfer,
          JournalEntryType.adjustment,
        ].contains(txn.entryType);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    txn.description.isEmpty ? txn.entryType.dbValue : txn.description,
                    style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Chip(
                  label: Text(
                    switch (txn.entryType) {
                      JournalEntryType.circleContribution =>
                        l10n.isArabic ? 'قسط جمعية' : 'CIRCLE INSTALLMENT',
                      JournalEntryType.circlePayout =>
                        l10n.isArabic ? 'قبض جمعية' : 'CIRCLE PAYOUT',
                      _ => txn.entryType.dbValue.toUpperCase(),
                    },
                  ),
                ),
                if (txn.projectName != null) ...[
                  const SizedBox(width: 8),
                  Chip(
                    avatar: const Icon(Icons.architecture_outlined, size: 16),
                    label: Text(txn.projectName!),
                  ),
                ],
                const SizedBox(width: 8),
                if (txn.isReversed)
                  Chip(
                    backgroundColor: AppColors.expenseSoft,
                    label: Text(
                      l10n.t('reversed_badge'),
                      style: const TextStyle(color: AppColors.expense, fontWeight: FontWeight.w700),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            AmountText(
              money: txn.amount,
              style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(
              DateFormat.yMMMd(l10n.locale.languageCode).add_jm().format(txn.entryDate.toLocal()),
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            if (txn.accountName != null) ...[
              const SizedBox(height: 6),
              Text(
                txn.counterpartyAccountName != null
                    ? '${txn.accountName} → ${txn.counterpartyAccountName}'
                    : '${l10n.t('account')}: ${txn.accountName}',
              ),
            ],
            if (txn.notes != null && txn.notes!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(txn.notes!, style: theme.textTheme.bodyMedium),
            ],
            const SizedBox(height: 18),
            Text(
              l10n.t('ledger_lines'),
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            linesAsync.when(
              loading: () => const LinearProgressIndicator(),
              error: (e, _) => Text(e.toString()),
              data: (lines) => Card(
                child: Column(
                  children: lines.map((l) {
                    final isDebit = l.debit.isPositive;
                    return ListTile(
                      dense: true,
                      title: Text(l.ledgerAccountName, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: l.lineMemo != null ? Text(l.lineMemo!) : null,
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            isDebit ? l10n.t('debit') : l10n.t('credit'),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: isDebit ? AppColors.income : AppColors.expense,
                            ),
                          ),
                          AmountText(
                            money: isDebit ? l.debit : l.credit,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
            attachmentsAsync.when(
              loading: () => const SizedBox.shrink(),
              error: (_, _) => const SizedBox.shrink(),
              data: (files) {
                if (files.isEmpty) return const SizedBox.shrink();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 16),
                    Text(
                      l10n.t('attachment'),
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    ...files.map(
                      (f) => ListTile(
                        dense: true,
                        leading: const Icon(Icons.insert_drive_file_outlined),
                        title: Text(f.fileName),
                        subtitle: Text('${(f.fileSizeBytes / 1024).toStringAsFixed(1)} KB'),
                      ),
                    ),
                  ],
                );
              },
            ),
            if (canDelete) ...[
              const SizedBox(height: 20),
              Row(
                children: [
                  if (canEdit) ...[
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _reversing ? null : _handleEdit,
                        icon: const Icon(Icons.edit_outlined),
                        label: Text(l10n.t('edit')),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.expense,
                        side: const BorderSide(color: AppColors.expense),
                      ),
                      onPressed: _reversing ? null : _handleDelete,
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: Text(l10n.t('delete')),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
