import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/config/supabase_client.dart';
import '../../../domain/financial_engine/ledger_models.dart';
import '../../../domain/financial_engine/money.dart';
import '../../auth/data/auth_repository.dart';
import '../../sync/data/offline_cache_helper.dart';
import '../../sync/data/offline_overlay.dart';
import '../../sync/data/sync_engine.dart';
import '../../sync/domain/sync_operation.dart';

enum DebtStatus {
  open('open'),
  partiallyPaid('partially_paid'),
  settled('settled'),
  cancelled('cancelled');

  const DebtStatus(this.dbValue);
  final String dbValue;

  static DebtStatus fromDb(String v) {
    return DebtStatus.values.firstWhere(
      (s) => s.dbValue == v,
      orElse: () => DebtStatus.open,
    );
  }
}

class DebtRecord {
  const DebtRecord({
    required this.id,
    required this.userId,
    required this.direction,
    required this.counterpartyName,
    required this.originalAmount,
    required this.remainingAmount,
    required this.currencyCode,
    required this.status,
    required this.createdAt,
    this.accountId,
    this.dueDate,
    this.notes,
  });

  final String id;
  final String userId;
  final DebtDirection direction;
  final String counterpartyName;
  final Money originalAmount;
  final Money remainingAmount;
  final String currencyCode;
  final DebtStatus status;
  final String? accountId;
  final DateTime? dueDate;
  final String? notes;
  final DateTime createdAt;

  Money get paidAmount => originalAmount - remainingAmount;

  double get progressRatio {
    if (originalAmount.isZero) return 1.0;
    final paid = double.tryParse(paidAmount.toDbString()) ?? 0;
    final orig = double.tryParse(originalAmount.toDbString()) ?? 1;
    return (paid / orig).clamp(0.0, 1.0);
  }

  factory DebtRecord.fromMap(Map<String, dynamic> map) {
    final cur = (map['currency_code'] as String?) ?? 'EGP';
    return DebtRecord(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      direction: DebtDirection.fromDb(map['direction'] as String),
      counterpartyName: map['counterparty_name'] as String,
      originalAmount: Money.fromDynamic(map['original_amount'], currencyCode: cur),
      remainingAmount: Money.fromDynamic(map['remaining_amount'], currencyCode: cur),
      currencyCode: cur,
      status: DebtStatus.fromDb(map['status'] as String),
      accountId: map['account_id'] as String?,
      dueDate: map['due_date'] != null ? DateTime.parse(map['due_date'] as String) : null,
      notes: map['notes'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}

class DebtAllocationInput {
  const DebtAllocationInput({
    required this.accountId,
    required this.amount,
    this.note,
  });

  final String accountId;
  final Money amount;
  final String? note;

  Map<String, dynamic> toRpcMap() => {
        'account_id': accountId,
        'amount': amount.toDbString(),
        if (note != null && note!.trim().isNotEmpty) 'note': note!.trim(),
      };
}

class DebtAllocationRecord {
  const DebtAllocationRecord({
    required this.id,
    required this.debtId,
    required this.accountId,
    required this.allocationType,
    required this.amount,
    required this.currencyCode,
    required this.createdAt,
    this.accountName,
    this.referenceNote,
  });

  final String id;
  final String debtId;
  final String accountId;
  final String? accountName;
  final String allocationType;
  final Money amount;
  final String currencyCode;
  final String? referenceNote;
  final DateTime createdAt;

  factory DebtAllocationRecord.fromMap(Map<String, dynamic> map) {
    final cur = (map['currency_code'] as String?) ?? 'EGP';
    final acc = map['accounts'] as Map<String, dynamic>?;
    return DebtAllocationRecord(
      id: map['id'] as String,
      debtId: map['debt_id'] as String,
      accountId: map['account_id'] as String,
      accountName: acc?['name'] as String?,
      allocationType: map['allocation_type'] as String,
      amount: Money.fromDynamic(map['amount'], currencyCode: cur),
      currencyCode: cur,
      referenceNote: map['reference_note'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}

class DebtPaymentRecord {
  const DebtPaymentRecord({
    required this.id,
    required this.debtId,
    required this.accountId,
    required this.amount,
    required this.currencyCode,
    required this.paymentDate,
    this.accountName,
    this.notes,
  });

  final String id;
  final String debtId;
  final String accountId;
  final String? accountName;
  final Money amount;
  final String currencyCode;
  final DateTime paymentDate;
  final String? notes;

  factory DebtPaymentRecord.fromMap(Map<String, dynamic> map, String currencyCode) {
    final acc = map['accounts'] as Map<String, dynamic>?;
    return DebtPaymentRecord(
      id: map['id'] as String,
      debtId: map['debt_id'] as String,
      accountId: map['account_id'] as String,
      accountName: acc?['name'] as String?,
      amount: Money.fromDynamic(map['amount'], currencyCode: currencyCode),
      currencyCode: currencyCode,
      paymentDate: DateTime.parse(map['payment_date'] as String),
      notes: map['notes'] as String?,
    );
  }
}

class DebtReminderRecord {
  const DebtReminderRecord({
    required this.id,
    required this.userId,
    required this.debtId,
    required this.plannedAmount,
    required this.currencyCode,
    required this.remindAt,
    required this.isCompleted,
    this.note,
  });

  final String id;
  final String userId;
  final String debtId;
  final Money plannedAmount;
  final String currencyCode;
  final DateTime remindAt;
  final bool isCompleted;
  final String? note;

  factory DebtReminderRecord.fromMap(Map<String, dynamic> map) {
    final cur = (map['currency_code'] as String?) ?? 'EGP';
    return DebtReminderRecord(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      debtId: map['debt_id'] as String,
      plannedAmount: Money.fromDynamic(map['planned_amount'], currencyCode: cur),
      currencyCode: cur,
      remindAt: DateTime.parse(map['remind_at'] as String),
      isCompleted: (map['is_completed'] as bool?) ?? false,
      note: map['note'] as String?,
    );
  }
}

class DebtsRepository {
  DebtsRepository(this._client, this._syncEngine);
  final SupabaseClient _client;
  final SyncEngine _syncEngine;

  Future<List<DebtRecord>> fetchDebts() async {
    final uid = _client.auth.currentUser?.id;
    final base = await OfflineCacheHelper.fetchWithCache<List<DebtRecord>>(
      localDb: _syncEngine.localDb,
      cacheKey: 'debts_${uid ?? 'anon'}',
      isOnline: _syncEngine.isOnline,
      fetchRemote: () async {
        final rows = await _client
            .from('debts')
            .select()
            .order('status', ascending: true)
            .order('due_date', ascending: true, nullsFirst: false)
            .order('created_at', ascending: false);
        return (rows as List).cast<Map<String, dynamic>>();
      },
      parse: (raw) => (raw as List)
          .cast<Map<String, dynamic>>()
          .map(DebtRecord.fromMap)
          .toList(),
      emptyFallback: () => const [],
    );

    if (uid == null) return base;
    final pending = await _syncEngine.localDb.getOperations(
      uid,
      statuses: OfflineOverlay.activePendingStatuses,
    );
    return OfflineOverlay.applyToDebts(base, pending);
  }

  Future<List<DebtPaymentRecord>> fetchPayments(String debtId, String currencyCode) async {
    return OfflineCacheHelper.fetchWithCache<List<DebtPaymentRecord>>(
      localDb: _syncEngine.localDb,
      cacheKey: 'debt_payments_$debtId',
      isOnline: _syncEngine.isOnline,
      fetchRemote: () async {
        final rows = await _client
            .from('debt_payments')
            .select('id, debt_id, account_id, amount, payment_date, notes, accounts(name)')
            .eq('debt_id', debtId)
            .order('payment_date', ascending: false);
        return (rows as List).cast<Map<String, dynamic>>();
      },
      parse: (raw) => (raw as List)
          .cast<Map<String, dynamic>>()
          .map((m) => DebtPaymentRecord.fromMap(m, currencyCode))
          .toList(),
      emptyFallback: () => const [],
    );
  }

  Future<List<DebtAllocationRecord>> fetchAllocations(String debtId) async {
    return OfflineCacheHelper.fetchWithCache<List<DebtAllocationRecord>>(
      localDb: _syncEngine.localDb,
      cacheKey: 'debt_allocs_$debtId',
      isOnline: _syncEngine.isOnline,
      fetchRemote: () async {
        final rows = await _client
            .from('debt_allocations')
            .select('id, debt_id, account_id, allocation_type, amount, currency_code, reference_note, created_at, accounts(name)')
            .eq('debt_id', debtId)
            .order('created_at', ascending: true);
        return (rows as List).cast<Map<String, dynamic>>();
      },
      parse: (raw) => (raw as List)
          .cast<Map<String, dynamic>>()
          .map(DebtAllocationRecord.fromMap)
          .toList(),
      emptyFallback: () => const [],
    );
  }

  /// Updates or clears the overall due date on an existing debt record (offline-first).
  Future<void> updateDebtDueDate({
    required String debtId,
    DateTime? dueDate,
  }) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw StateError('Authentication required');
    final dueStr = dueDate?.toIso8601String().split('T').first;
    final op = await _syncEngine.enqueueAndTrySync(
      userId: uid,
      type: SyncOpType.tableUpdate,
      rpcParams: {
        'table': 'debts',
        'id': debtId,
        'values': {'due_date': dueStr},
      },
    );
    if (op.status == SyncOpStatus.conflict) {
      await _syncEngine.discardConflict(op.id);
      throw Exception(op.lastError ?? 'Failed to update due date');
    }
    await OfflineCacheHelper.mutateCachedList(
      localDb: _syncEngine.localDb,
      cacheKey: 'debts_$uid',
      transform: (curList) =>
          curList.map((r) => r['id'] == debtId ? {...r, 'due_date': dueStr} : r).toList(),
    );
  }

  /// Fetches scheduled repayment/collection installment reminders (all or for a specific debt).
  Future<List<DebtReminderRecord>> fetchDebtReminders({String? debtId}) async {
    final uid = _client.auth.currentUser?.id ?? 'anon';
    final cacheKey = debtId == null ? 'debt_reminders_all_$uid' : 'debt_reminders_$debtId';
    return OfflineCacheHelper.fetchWithCache<List<DebtReminderRecord>>(
      localDb: _syncEngine.localDb,
      cacheKey: cacheKey,
      isOnline: _syncEngine.isOnline,
      fetchRemote: () async {
        var q = _client.from('debt_reminders').select();
        if (debtId != null) {
          q = q.eq('debt_id', debtId);
        }
        final rows = await q
            .order('is_completed', ascending: true)
            .order('remind_at', ascending: true);
        return (rows as List).cast<Map<String, dynamic>>();
      },
      parse: (raw) => (raw as List)
          .cast<Map<String, dynamic>>()
          .map(DebtReminderRecord.fromMap)
          .toList(),
      emptyFallback: () => const [],
    );
  }

  Future<void> createDebtReminder({
    required String userId,
    required String debtId,
    required Money plannedAmount,
    required DateTime remindAt,
    String? note,
  }) async {
    final id = const Uuid().v4();
    final row = <String, dynamic>{
      'id': id,
      'user_id': userId,
      'debt_id': debtId,
      'planned_amount': plannedAmount.toDbString(),
      'currency_code': plannedAmount.currencyCode,
      'remind_at': remindAt.toUtc().toIso8601String(),
      'note': note?.trim().isEmpty == true ? null : note?.trim(),
      'is_completed': false,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    };
    final op = await _syncEngine.enqueueAndTrySync(
      userId: userId,
      type: SyncOpType.tableInsert,
      rpcParams: {'table': 'debt_reminders', 'values': row},
    );
    if (op.status == SyncOpStatus.conflict) {
      await _syncEngine.discardConflict(op.id);
      throw Exception(op.lastError ?? 'Failed to create reminder');
    }
    for (final key in ['debt_reminders_all_$userId', 'debt_reminders_$debtId']) {
      await OfflineCacheHelper.mutateCachedList(
        localDb: _syncEngine.localDb,
        cacheKey: key,
        transform: (curList) => [...curList.where((r) => r['id'] != id), row],
      );
    }
  }

  Future<void> toggleDebtReminderCompleted(String reminderId, bool isCompleted) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw StateError('Authentication required');
    final op = await _syncEngine.enqueueAndTrySync(
      userId: uid,
      type: SyncOpType.tableUpdate,
      rpcParams: {
        'table': 'debt_reminders',
        'id': reminderId,
        'values': {'is_completed': isCompleted},
      },
    );
    if (op.status == SyncOpStatus.conflict) {
      await _syncEngine.discardConflict(op.id);
      throw Exception(op.lastError ?? 'Failed to update reminder');
    }
    String? debtId;
    await OfflineCacheHelper.mutateCachedList(
      localDb: _syncEngine.localDb,
      cacheKey: 'debt_reminders_all_$uid',
      transform: (curList) => curList.map((r) {
        if (r['id'] != reminderId) return r;
        debtId = r['debt_id'] as String?;
        return {...r, 'is_completed': isCompleted};
      }).toList(),
    );
    if (debtId != null) {
      await OfflineCacheHelper.mutateCachedList(
        localDb: _syncEngine.localDb,
        cacheKey: 'debt_reminders_$debtId',
        transform: (curList) => curList
            .map((r) => r['id'] == reminderId ? {...r, 'is_completed': isCompleted} : r)
            .toList(),
      );
    }
  }

  Future<void> deleteDebtReminder(String reminderId) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw StateError('Authentication required');
    final op = await _syncEngine.enqueueAndTrySync(
      userId: uid,
      type: SyncOpType.tableDelete,
      rpcParams: {'table': 'debt_reminders', 'id': reminderId},
    );
    if (op.status == SyncOpStatus.conflict) {
      await _syncEngine.discardConflict(op.id);
      throw Exception(op.lastError ?? 'Failed to delete reminder');
    }
    String? debtId;
    await OfflineCacheHelper.mutateCachedList(
      localDb: _syncEngine.localDb,
      cacheKey: 'debt_reminders_all_$uid',
      transform: (curList) {
        for (final r in curList) {
          if (r['id'] == reminderId) debtId = r['debt_id'] as String?;
        }
        return curList.where((r) => r['id'] != reminderId).toList();
      },
    );
    if (debtId != null) {
      await OfflineCacheHelper.mutateCachedList(
        localDb: _syncEngine.localDb,
        cacheKey: 'debt_reminders_$debtId',
        transform: (curList) => curList.where((r) => r['id'] != reminderId).toList(),
      );
    }
  }

  /// Atomic multi-account loan receipt (1 debt, 1 journal entry, N account debit legs + 1 Payables credit leg).
  Future<SyncOperation> createMultiAccountLoan({
    required String userId,
    required String lenderName,
    required Money totalAmount,
    required List<DebtAllocationInput> allocations,
    required DateTime loanDate,
    DateTime? dueDate,
    String? description,
  }) {
    return _syncEngine.enqueueAndTrySync(
      userId: userId,
      type: SyncOpType.createMultiAccountLoan,
      rpcParams: {
        'p_lender_name': lenderName.trim(),
        'p_total_amount': totalAmount.toDbString(),
        'p_currency_code': totalAmount.currencyCode,
        'p_allocations': allocations.map((a) => a.toRpcMap()).toList(),
        'p_loan_date': loanDate.toUtc().toIso8601String(),
        'p_due_date': dueDate?.toIso8601String().split('T').first,
        'p_description': description?.trim().isEmpty == true ? null : description?.trim(),
      },
    );
  }

  /// Atomically adds a new borrowed or lent amount onto an existing debt record
  /// (supports 1 or multiple accounts in a single balanced double-entry journal entry).
  Future<SyncOperation> addToDebt({
    required String userId,
    required String debtId,
    required List<DebtAllocationInput> allocations,
    required DateTime entryDate,
    String? notes,
  }) {
    return _syncEngine.enqueueAndTrySync(
      userId: userId,
      type: SyncOpType.addToDebt,
      rpcParams: {
        'p_debt_id': debtId,
        'p_allocations': allocations.map((a) => a.toRpcMap()).toList(),
        'p_entry_date': entryDate.toUtc().toIso8601String(),
        'p_notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
      },
    );
  }

  /// Atomic multi-account split repayment or collection against an existing debt.
  Future<SyncOperation> recordSplitPayment({
    required String userId,
    required String debtId,
    required List<DebtAllocationInput> allocations,
    required DateTime paymentDate,
    String? notes,
  }) {
    return _syncEngine.enqueueAndTrySync(
      userId: userId,
      type: SyncOpType.recordSplitDebtPayment,
      rpcParams: {
        'p_debt_id': debtId,
        'p_allocations': allocations.map((a) => a.toRpcMap()).toList(),
        'p_payment_date': paymentDate.toUtc().toIso8601String(),
        'p_notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
      },
    );
  }

  Future<SyncOperation> createDebt({
    required String userId,
    required DebtDirection direction,
    required String counterpartyName,
    required Money amount,
    String? accountId,
    DateTime? dueDate,
    String? notes,
  }) {
    return _syncEngine.enqueueAndTrySync(
      userId: userId,
      type: SyncOpType.createDebt,
      rpcParams: {
        'p_direction': direction.dbValue,
        'p_counterparty_name': counterpartyName.trim(),
        'p_amount': amount.toDbString(),
        'p_currency_code': amount.currencyCode,
        'p_account_id': accountId,
        'p_due_date': dueDate?.toIso8601String().split('T').first,
        'p_entry_date': DateTime.now().toUtc().toIso8601String(),
        'p_notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
      },
    );
  }

  Future<SyncOperation> recordPayment({
    required String userId,
    required String debtId,
    required String accountId,
    required Money amount,
    required DateTime paymentDate,
    String? notes,
  }) {
    return _syncEngine.enqueueAndTrySync(
      userId: userId,
      type: SyncOpType.recordDebtPayment,
      rpcParams: {
        'p_debt_id': debtId,
        'p_account_id': accountId,
        'p_amount': amount.toDbString(),
        'p_payment_date': paymentDate.toUtc().toIso8601String(),
        'p_notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
      },
    );
  }
}

final debtsRepositoryProvider = Provider<DebtsRepository>((ref) {
  return DebtsRepository(
    ref.watch(supabaseClientProvider),
    ref.watch(syncEngineProvider),
  );
});

final debtsListProvider = FutureProvider<List<DebtRecord>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return [];
  return ref.watch(debtsRepositoryProvider).fetchDebts();
});

final allDebtRemindersProvider = FutureProvider<List<DebtReminderRecord>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return [];
  return ref.watch(debtsRepositoryProvider).fetchDebtReminders();
});

final debtRemindersByDebtProvider =
    FutureProvider.family<List<DebtReminderRecord>, String>((ref, debtId) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return [];
  return ref.watch(debtsRepositoryProvider).fetchDebtReminders(debtId: debtId);
});
