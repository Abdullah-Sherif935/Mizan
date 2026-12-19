import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/config/supabase_client.dart';
import '../../../domain/financial_engine/ledger_models.dart';
import '../../../domain/financial_engine/money.dart';
import '../../sync/data/sync_engine.dart';
import '../../sync/domain/sync_operation.dart';
import '../domain/transaction_model.dart';

class TransactionsRepository {
  TransactionsRepository(this._client, this._syncEngine);

  final SupabaseClient _client;
  final SyncEngine _syncEngine;
  static const _uuid = Uuid();

  static const String _selectCols = '''
    id, user_id, entry_type, status, entry_date, currency_code, amount, fee_amount,
    description, notes, account_id, counterparty_account_id, category_id, debt_id, project_id, reversed_entry_id,
    primary_account:accounts!journal_entries_account_owner_fk(name),
    counterparty_account:accounts!journal_entries_counterparty_owner_fk(name),
    categories!journal_entries_category_owner_fk(name, name_ar, color_hex),
    projects!journal_entries_project_owner_fk(name, color_hex, icon)
  ''';

  PostgrestFilterBuilder<List<Map<String, dynamic>>> _applyFilter(
    PostgrestFilterBuilder<List<Map<String, dynamic>>> query,
    TransactionFilter filter, {
    bool forcePostedOnly = false,
  }) {
    var q = query;
    if (forcePostedOnly || !filter.includeReversed) {
      q = q.eq('status', 'posted').neq('entry_type', 'reversal');
    }

    final start = filter.effectiveStart;
    final end = filter.effectiveEndExclusive;
    if (start != null) {
      q = q.gte('entry_date', start.toIso8601String());
    }
    if (end != null) {
      q = q.lt('entry_date', end.toIso8601String());
    }
    if (filter.accountId != null) {
      q = q.or(
        'account_id.eq.${filter.accountId},counterparty_account_id.eq.${filter.accountId}',
      );
    }
    if (filter.entryType != null) {
      q = q.eq('entry_type', filter.entryType!.dbValue);
    }
    if (filter.categoryId != null) {
      q = q.eq('category_id', filter.categoryId!);
    }
    if (filter.projectId != null) {
      q = q.eq('project_id', filter.projectId!);
    }
    if (filter.minAmount != null && filter.minAmount!.trim().isNotEmpty) {
      q = q.gte('amount', filter.minAmount!.trim());
    }
    if (filter.maxAmount != null && filter.maxAmount!.trim().isNotEmpty) {
      q = q.lte('amount', filter.maxAmount!.trim());
    }
    if (filter.searchQuery.trim().isNotEmpty) {
      final safe = filter.searchQuery.trim().replaceAll(',', '');
      q = q.or('description.ilike.%$safe%,notes.ilike.%$safe%');
    }
    return q;
  }

  /// Paginated, database-filtered transaction query (never loads entire history into memory).
  Future<List<TransactionRecord>> fetchTransactions({
    required TransactionFilter filter,
    int page = 0,
    int pageSize = 25,
  }) async {
    final query = _applyFilter(
      _client.from('journal_entries').select(_selectCols),
      filter,
    );

    final from = page * pageSize;
    final to = from + pageSize - 1;

    final String orderCol;
    final bool ascending;
    switch (filter.sortOrder) {
      case TransactionSortOrder.dateDesc:
        orderCol = 'entry_date';
        ascending = false;
      case TransactionSortOrder.dateAsc:
        orderCol = 'entry_date';
        ascending = true;
      case TransactionSortOrder.amountDesc:
        orderCol = 'amount';
        ascending = false;
      case TransactionSortOrder.amountAsc:
        orderCol = 'amount';
        ascending = true;
    }

    final rows = await query.order(orderCol, ascending: ascending).range(from, to);
    return (rows as List)
        .cast<Map<String, dynamic>>()
        .map(TransactionRecord.fromMap)
        .toList();
  }

  /// Computes exact Decimal total income & expenses across ALL rows matching [filter]
  /// (never truncates at page size; transfers & debts never inflate income/expenses).
  Future<FilteredTransactionTotals> fetchFilteredTotals({
    required TransactionFilter filter,
    required String currencyCode,
  }) async {
    final query = _applyFilter(
      _client
          .from('journal_entries')
          .select('entry_type, currency_code, amount, fee_amount'),
      filter,
      forcePostedOnly: true,
    );

    final rows = (await query) as List;
    var income = Money.zero(currencyCode: currencyCode);
    var expenses = Money.zero(currencyCode: currencyCode);

    for (final raw in rows.cast<Map<String, dynamic>>()) {
      final rowCur = (raw['currency_code'] as String?) ?? currencyCode;
      if (rowCur != currencyCode) continue;
      final type = JournalEntryType.fromDb(raw['entry_type'] as String);
      final amt = Money.fromDynamic(raw['amount'], currencyCode: currencyCode);
      final fee = Money.fromDynamic(raw['fee_amount'], currencyCode: currencyCode);

      if (type == JournalEntryType.income) {
        income = income + amt;
      } else if (type == JournalEntryType.expense) {
        expenses = expenses + amt;
      } else if (type == JournalEntryType.transfer && fee.isPositive) {
        expenses = expenses + fee;
      }
    }

    return FilteredTransactionTotals(
      totalIncome: income,
      totalExpenses: expenses,
      matchingCount: rows.length,
    );
  }

  Future<List<JournalLineRecord>> fetchJournalLines(String entryId) async {
    final rows = await _client
        .from('journal_lines')
        .select('id, ledger_account_id, debit, credit, currency_code, line_memo, ledger_accounts(name)')
        .eq('journal_entry_id', entryId)
        .order('debit', ascending: false);
    return (rows as List)
        .cast<Map<String, dynamic>>()
        .map(JournalLineRecord.fromMap)
        .toList();
  }

  Future<List<AttachmentRecord>> fetchAttachments(String entryId) async {
    final rows = await _client
        .from('attachments')
        .select()
        .eq('journal_entry_id', entryId);
    return (rows as List)
        .cast<Map<String, dynamic>>()
        .map(AttachmentRecord.fromMap)
        .toList();
  }

  Future<String> createSignedAttachmentUrl(String storagePath) async {
    return _client.storage
        .from('mizan-attachments')
        .createSignedUrl(storagePath, 300);
  }

  Future<void> uploadAttachment({
    required String userId,
    required String journalEntryId,
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    final safeName = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final storagePath = '$userId/$journalEntryId/${_uuid.v4()}_$safeName';
    await _client.storage.from('mizan-attachments').uploadBinary(
          storagePath,
          bytes,
          fileOptions: FileOptions(contentType: mimeType, upsert: false),
        );
    await _client.from('attachments').insert({
      'user_id': userId,
      'journal_entry_id': journalEntryId,
      'storage_bucket': 'mizan-attachments',
      'storage_path': storagePath,
      'file_name': fileName,
      'mime_type': mimeType,
      'file_size_bytes': bytes.length,
    });
  }

  /// Offline-first Income posting (saves to local SQLite queue first, then syncs via idempotent RPC).
  Future<SyncOperation> postIncome({
    required String userId,
    required String accountId,
    required Money amount,
    String? categoryId,
    String? projectId,
    required DateTime entryDate,
    String description = '',
    String? notes,
  }) {
    return _syncEngine.enqueueAndTrySync(
      userId: userId,
      type: SyncOpType.postIncome,
      rpcParams: {
        'p_account_id': accountId,
        'p_amount': amount.toDbString(),
        'p_category_id': categoryId,
        'p_entry_date': entryDate.toUtc().toIso8601String(),
        'p_description': description.trim(),
        'p_notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
        'p_project_id': projectId,
      },
    );
  }

  /// Offline-first Expense posting (with optional project cost-tracking tag).
  Future<SyncOperation> postExpense({
    required String userId,
    required String accountId,
    required Money amount,
    String? categoryId,
    String? projectId,
    required DateTime entryDate,
    String description = '',
    String? notes,
  }) {
    return _syncEngine.enqueueAndTrySync(
      userId: userId,
      type: SyncOpType.postExpense,
      rpcParams: {
        'p_account_id': accountId,
        'p_amount': amount.toDbString(),
        'p_category_id': categoryId,
        'p_entry_date': entryDate.toUtc().toIso8601String(),
        'p_description': description.trim(),
        'p_notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
        'p_project_id': projectId,
      },
    );
  }

  /// Offline-first Transfer posting (principal never counted as income/expense).
  Future<SyncOperation> postTransfer({
    required String userId,
    required String sourceAccountId,
    required String destinationAccountId,
    required Money amount,
    Money? feeAmount,
    required DateTime entryDate,
    String description = '',
    String? notes,
  }) {
    return _syncEngine.enqueueAndTrySync(
      userId: userId,
      type: SyncOpType.postTransfer,
      rpcParams: {
        'p_source_account_id': sourceAccountId,
        'p_destination_account_id': destinationAccountId,
        'p_amount': amount.toDbString(),
        'p_fee_amount': (feeAmount ?? Money.zero(currencyCode: amount.currencyCode)).toDbString(),
        'p_entry_date': entryDate.toUtc().toIso8601String(),
        'p_description': description.trim(),
        'p_notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
      },
    );
  }

  /// Offline-first Account Adjustment posting.
  Future<SyncOperation> postAdjustment({
    required String userId,
    required String accountId,
    required Money amount,
    required AdjustmentDirection direction,
    required String reason,
    required DateTime entryDate,
  }) {
    return _syncEngine.enqueueAndTrySync(
      userId: userId,
      type: SyncOpType.postAdjustment,
      rpcParams: {
        'p_account_id': accountId,
        'p_amount': amount.toDbString(),
        'p_direction': direction.name,
        'p_reason': reason.trim(),
        'p_entry_date': entryDate.toUtc().toIso8601String(),
      },
    );
  }

  /// Atomic double-entry transaction edit (reverses original + posts corrected entry + preserves attachments).
  Future<String> editTransaction({
    required String entryId,
    required JournalEntryType entryType,
    required String accountId,
    required Money amount,
    String? counterpartyAccountId,
    Money? feeAmount,
    String? categoryId,
    String? projectId,
    AdjustmentDirection adjustmentDirection = AdjustmentDirection.increase,
    required DateTime entryDate,
    String description = '',
    String? notes,
  }) async {
    final res = await _client.rpc('edit_journal_entry', params: {
      'p_entry_id': entryId,
      'p_entry_type': entryType.dbValue,
      'p_account_id': accountId,
      'p_amount': amount.toDbString(),
      'p_counterparty_account_id': counterpartyAccountId,
      'p_fee_amount': (feeAmount ?? Money.zero(currencyCode: amount.currencyCode)).toDbString(),
      'p_category_id': categoryId,
      'p_adjustment_direction': adjustmentDirection.name,
      'p_entry_date': entryDate.toUtc().toIso8601String(),
      'p_description': description.trim(),
      'p_notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
      'p_project_id': (entryType == JournalEntryType.expense ||
              entryType == JournalEntryType.income)
          ? projectId
          : null,
    });
    return res.toString();
  }

  /// Auditable controlled reversal / cancellation (removes balance & income/expense impact cleanly).
  Future<String> reverseEntry({
    required String entryId,
    required String reason,
  }) async {
    final res = await _client.rpc('reverse_journal_entry', params: {
      'p_entry_id': entryId,
      'p_reason': reason.trim().isEmpty ? 'Deleted by user' : reason.trim(),
    });
    return res.toString();
  }
}

final transactionsRepositoryProvider = Provider<TransactionsRepository>((ref) {
  return TransactionsRepository(
    ref.watch(supabaseClientProvider),
    ref.watch(syncEngineProvider),
  );
});
