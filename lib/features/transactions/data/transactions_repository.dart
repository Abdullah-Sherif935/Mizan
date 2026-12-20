import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/config/supabase_client.dart';
import '../../../domain/financial_engine/ledger_models.dart';
import '../../../domain/financial_engine/money.dart';
import '../../accounts/domain/account_model.dart';
import '../../categories/data/categories_repository.dart';
import '../../projects/data/projects_repository.dart';
import '../../sync/data/offline_cache_helper.dart';
import '../../sync/data/offline_overlay.dart';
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
    if (filter.withoutProjectOnly) {
      q = q.isFilter('project_id', null);
    } else if (filter.projectId != null) {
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

  Future<List<TransactionRecord>> _loadPendingTransactions(
    String? uid,
    TransactionFilter filter,
  ) async {
    if (uid == null) return const [];
    final pending = await _syncEngine.localDb.getOperations(
      uid,
      statuses: OfflineOverlay.activePendingStatuses,
    );
    if (pending.isEmpty) return const [];

    final rawAcc = await _syncEngine.localDb.readCache('accounts_${uid}_false');
    final accounts = rawAcc is List
        ? rawAcc.cast<Map<String, dynamic>>().map(FinancialAccount.fromMap).toList()
        : const <FinancialAccount>[];
    final rawCats = await _syncEngine.localDb.readCache('categories_${uid}_false');
    final categories = rawCats is List
        ? rawCats.cast<Map<String, dynamic>>().map(CategoryModel.fromMap).toList()
        : const <CategoryModel>[];
    final rawProjs = await _syncEngine.localDb.readCache('projects_$uid');
    final projects = rawProjs is List
        ? rawProjs.cast<Map<String, dynamic>>().map(ProjectSummary.fromMap).toList()
        : const <ProjectSummary>[];

    final asTxns = OfflineOverlay.pendingAsTransactions(
      pendingOps: pending,
      accounts: accounts,
      categories: categories,
      projects: projects,
    );
    return OfflineOverlay.filterAndSortTransactions(asTxns, filter);
  }

  Future<void> _mergeIntoLocalSnapshot(String uid, List<Map<String, dynamic>> freshRows) async {
    if (freshRows.isEmpty) return;
    final key = 'txns_snapshot_$uid';
    final existingRaw = await _syncEngine.localDb.readCache(key);
    final byId = <String, Map<String, dynamic>>{};
    if (existingRaw is List) {
      for (final item in existingRaw.cast<Map<String, dynamic>>()) {
        final id = item['id'] as String?;
        if (id != null) byId[id] = item;
      }
    }
    for (final row in freshRows) {
      final id = row['id'] as String?;
      if (id != null) byId[id] = row;
    }
    final merged = byId.values.toList()
      ..sort((a, b) {
        final da = (a['entry_date'] as String?) ?? '';
        final db = (b['entry_date'] as String?) ?? '';
        return db.compareTo(da);
      });
    // Keep the most recent 300 transactions locally for instant offline browsing & filtering
    final capped = merged.length > 300 ? merged.sublist(0, 300) : merged;
    await _syncEngine.localDb.saveCache(key, capped);
  }

  Future<Set<String>> _loadSupersededIds(String? uid) async {
    if (uid == null) return const {};
    final pending = await _syncEngine.localDb.getOperations(
      uid,
      statuses: OfflineOverlay.activePendingStatuses,
    );
    return OfflineOverlay.supersededEntryIds(pending);
  }

  Future<List<TransactionRecord>> _loadOfflineFilteredSnapshot(
    String? uid,
    TransactionFilter filter,
  ) async {
    if (uid == null) return const [];
    final raw = await _syncEngine.localDb.readCache('txns_snapshot_$uid');
    final superseded = await _loadSupersededIds(uid);
    final cached = raw is List
        ? raw
            .cast<Map<String, dynamic>>()
            .map(TransactionRecord.fromMap)
            .where((t) => !superseded.contains(t.id))
            .toList()
        : const <TransactionRecord>[];
    final pending = await _loadPendingTransactions(uid, filter);
    return OfflineOverlay.filterAndSortTransactions([...pending, ...cached], filter);
  }

  /// Paginated, database-filtered transaction query with instant offline snapshot fallback
  /// and optimistic merging of locally queued offline transactions.
  Future<List<TransactionRecord>> fetchTransactions({
    required TransactionFilter filter,
    int page = 0,
    int pageSize = 25,
  }) async {
    final uid = _client.auth.currentUser?.id;

    if (!_syncEngine.isOnline) {
      final all = await _loadOfflineFilteredSnapshot(uid, filter);
      final start = page * pageSize;
      if (start >= all.length) return const [];
      final end = (start + pageSize).clamp(0, all.length);
      return all.sublist(start, end);
    }

    try {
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

      final rows = await query
          .order(orderCol, ascending: ascending)
          .range(from, to)
          .timeout(OfflineCacheHelper.defaultTimeout);
      final maps = (rows as List).cast<Map<String, dynamic>>();
      if (uid != null && maps.isNotEmpty) {
        await _mergeIntoLocalSnapshot(uid, maps);
      }

      final superseded = await _loadSupersededIds(uid);
      final remote = maps
          .map(TransactionRecord.fromMap)
          .where((t) => !superseded.contains(t.id))
          .toList();
      if (page == 0) {
        final pending = await _loadPendingTransactions(uid, filter);
        if (pending.isNotEmpty) {
          return OfflineOverlay.filterAndSortTransactions([...pending, ...remote], filter);
        }
      }
      return remote;
    } catch (_) {
      final all = await _loadOfflineFilteredSnapshot(uid, filter);
      final start = page * pageSize;
      if (start >= all.length) return const [];
      final end = (start + pageSize).clamp(0, all.length);
      return all.sublist(start, end);
    }
  }

  /// Computes exact Decimal total income & expenses across ALL rows matching [filter]
  /// (never truncates at page size; transfers & debts never inflate income/expenses).
  Future<FilteredTransactionTotals> fetchFilteredTotals({
    required TransactionFilter filter,
    required String currencyCode,
  }) async {
    final uid = _client.auth.currentUser?.id;

    FilteredTransactionTotals computeFromRecords(List<TransactionRecord> records) {
      var income = Money.zero(currencyCode: currencyCode);
      var expenses = Money.zero(currencyCode: currencyCode);
      for (final t in records) {
        if (t.currencyCode != currencyCode) continue;
        if (t.entryType == JournalEntryType.income) {
          income = income + t.amount;
        } else if (t.entryType == JournalEntryType.expense) {
          expenses = expenses + t.amount;
        } else if (t.entryType == JournalEntryType.transfer && t.feeAmount.isPositive) {
          expenses = expenses + t.feeAmount;
        }
      }
      return FilteredTransactionTotals(
        totalIncome: income,
        totalExpenses: expenses,
        matchingCount: records.length,
      );
    }

    if (!_syncEngine.isOnline) {
      final all = await _loadOfflineFilteredSnapshot(uid, filter);
      return computeFromRecords(all);
    }

    try {
      final query = _applyFilter(
        _client
            .from('journal_entries')
            .select('id, entry_type, currency_code, amount, fee_amount'),
        filter,
        forcePostedOnly: true,
      );

      final rows = (await query.timeout(OfflineCacheHelper.defaultTimeout)) as List;
      final superseded = await _loadSupersededIds(uid);
      var income = Money.zero(currencyCode: currencyCode);
      var expenses = Money.zero(currencyCode: currencyCode);
      var remoteCount = 0;

      for (final raw in rows.cast<Map<String, dynamic>>()) {
        final rowId = raw['id'] as String?;
        if (rowId != null && superseded.contains(rowId)) continue;
        remoteCount++;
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

      final pending = await _loadPendingTransactions(uid, filter);
      final pendingTotals = computeFromRecords(pending);
      return FilteredTransactionTotals(
        totalIncome: income + pendingTotals.totalIncome,
        totalExpenses: expenses + pendingTotals.totalExpenses,
        matchingCount: remoteCount + pendingTotals.matchingCount,
      );
    } catch (_) {
      final all = await _loadOfflineFilteredSnapshot(uid, filter);
      return computeFromRecords(all);
    }
  }

  Future<List<JournalLineRecord>> fetchJournalLines(String entryId) async {
    if (entryId.startsWith('pending_')) return const [];
    return OfflineCacheHelper.fetchWithCache<List<JournalLineRecord>>(
      localDb: _syncEngine.localDb,
      cacheKey: 'je_lines_$entryId',
      isOnline: _syncEngine.isOnline,
      fetchRemote: () async {
        final rows = await _client
            .from('journal_lines')
            .select('id, ledger_account_id, debit, credit, currency_code, line_memo, ledger_accounts(name)')
            .eq('journal_entry_id', entryId)
            .order('debit', ascending: false);
        return (rows as List).cast<Map<String, dynamic>>();
      },
      parse: (raw) => (raw as List)
          .cast<Map<String, dynamic>>()
          .map(JournalLineRecord.fromMap)
          .toList(),
      emptyFallback: () => const [],
    );
  }

  Future<List<AttachmentRecord>> fetchAttachments(String entryId) async {
    if (entryId.startsWith('pending_')) return const [];
    return OfflineCacheHelper.fetchWithCache<List<AttachmentRecord>>(
      localDb: _syncEngine.localDb,
      cacheKey: 'je_atts_$entryId',
      isOnline: _syncEngine.isOnline,
      fetchRemote: () async {
        final rows = await _client
            .from('attachments')
            .select()
            .eq('journal_entry_id', entryId);
        return (rows as List).cast<Map<String, dynamic>>();
      },
      parse: (raw) => (raw as List)
          .cast<Map<String, dynamic>>()
          .map(AttachmentRecord.fromMap)
          .toList(),
      emptyFallback: () => const [],
    );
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

  /// Offline-first atomic double-entry transaction edit (reverses original + posts corrected entry).
  /// When offline or on network failure, queues locally with optimistic overlay and syncs automatically.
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
    TransactionRecord? original,
  }) async {
    final rpcParams = <String, dynamic>{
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
    };

    if (_syncEngine.isOnline) {
      try {
        final res = await _client
            .rpc('edit_journal_entry', params: rpcParams)
            .timeout(OfflineCacheHelper.defaultTimeout);
        return res.toString();
      } on PostgrestException {
        rethrow;
      } catch (_) {
        // Network error -> fall through cleanly to offline queue below
      }
    }

    final uid = original?.userId ?? _client.auth.currentUser?.id;
    if (uid == null) throw Exception('Authentication required');

    final queuePayload = Map<String, dynamic>.from(rpcParams);
    if (original != null) {
      queuePayload['_orig_entry_type'] = original.entryType.dbValue;
      queuePayload['_orig_account_id'] = original.accountId;
      queuePayload['_orig_counterparty_account_id'] = original.counterpartyAccountId;
      queuePayload['_orig_amount'] = original.amount.toDbString();
      queuePayload['_orig_fee_amount'] = original.feeAmount.toDbString();
      queuePayload['_orig_currency_code'] = original.currencyCode;
      queuePayload['_orig_project_id'] = original.projectId;
      queuePayload['_orig_category_id'] = original.categoryId;
      queuePayload['_orig_entry_date'] = original.entryDate.toUtc().toIso8601String();
    }

    final op = await _syncEngine.enqueueAndTrySync(
      userId: uid,
      type: SyncOpType.editJournalEntry,
      rpcParams: queuePayload,
      attemptImmediateSync: false,
    );
    return 'pending_${op.id}';
  }

  /// Offline-first auditable controlled reversal / cancellation.
  /// When offline or on network failure, queues locally with immediate balance restore & auto-syncs.
  Future<String> reverseEntry({
    required String entryId,
    required String reason,
    TransactionRecord? original,
  }) async {
    final rpcParams = <String, dynamic>{
      'p_entry_id': entryId,
      'p_reason': reason.trim().isEmpty ? 'Deleted by user' : reason.trim(),
    };

    if (_syncEngine.isOnline) {
      try {
        final res = await _client
            .rpc('reverse_journal_entry', params: rpcParams)
            .timeout(OfflineCacheHelper.defaultTimeout);
        return res.toString();
      } on PostgrestException {
        rethrow;
      } catch (_) {
        // Network error -> fall through cleanly to offline queue below
      }
    }

    final uid = original?.userId ?? _client.auth.currentUser?.id;
    if (uid == null) throw Exception('Authentication required');

    final queuePayload = Map<String, dynamic>.from(rpcParams);
    if (original != null) {
      queuePayload['_orig_entry_type'] = original.entryType.dbValue;
      queuePayload['_orig_account_id'] = original.accountId;
      queuePayload['_orig_counterparty_account_id'] = original.counterpartyAccountId;
      queuePayload['_orig_amount'] = original.amount.toDbString();
      queuePayload['_orig_fee_amount'] = original.feeAmount.toDbString();
      queuePayload['_orig_currency_code'] = original.currencyCode;
      queuePayload['_orig_project_id'] = original.projectId;
      queuePayload['_orig_category_id'] = original.categoryId;
      queuePayload['_orig_entry_date'] = original.entryDate.toUtc().toIso8601String();
    }

    final op = await _syncEngine.enqueueAndTrySync(
      userId: uid,
      type: SyncOpType.reverseJournalEntry,
      rpcParams: queuePayload,
      attemptImmediateSync: false,
    );
    return 'pending_${op.id}';
  }
}

final transactionsRepositoryProvider = Provider<TransactionsRepository>((ref) {
  return TransactionsRepository(
    ref.watch(supabaseClientProvider),
    ref.watch(syncEngineProvider),
  );
});
