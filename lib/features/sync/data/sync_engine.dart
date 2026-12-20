import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/config/supabase_client.dart';
import '../../auth/data/auth_repository.dart';
import '../domain/sync_operation.dart';
import 'local_database.dart';

class SyncSummaryState {
  const SyncSummaryState({
    this.isOnline = true,
    this.isSyncing = false,
    this.pendingOps = const [],
    this.conflictOps = const [],
    this.completedSyncRevision = 0,
  });

  final bool isOnline;
  final bool isSyncing;
  final List<SyncOperation> pendingOps;
  final List<SyncOperation> conflictOps;
  final int completedSyncRevision;

  int get pendingCount => pendingOps.length;
  int get conflictCount => conflictOps.length;
  bool get hasConflicts => conflictOps.isNotEmpty;

  SyncSummaryState copyWith({
    bool? isOnline,
    bool? isSyncing,
    List<SyncOperation>? pendingOps,
    List<SyncOperation>? conflictOps,
    int? completedSyncRevision,
  }) {
    return SyncSummaryState(
      isOnline: isOnline ?? this.isOnline,
      isSyncing: isSyncing ?? this.isSyncing,
      pendingOps: pendingOps ?? this.pendingOps,
      conflictOps: conflictOps ?? this.conflictOps,
      completedSyncRevision: completedSyncRevision ?? this.completedSyncRevision,
    );
  }
}

typedef RemoteRpcExecutor = Future<void> Function(String rpcName, Map<String, dynamic> params);

/// Offline-first synchronization engine with UUID idempotency keys, retry tracking,
/// and conflict detection (never silently overwrites server financial records).
class SyncEngine {
  SyncEngine({
    required this.localDb,
    required this.executeRpc,
    this.isOnlineCheck,
    Uuid? uuid,
  }) : _uuid = uuid ?? const Uuid();

  final LocalDatabase localDb;
  final RemoteRpcExecutor executeRpc;
  final bool Function()? isOnlineCheck;
  final Uuid _uuid;

  bool get isOnline => isOnlineCheck?.call() ?? true;

  static const int maxRetries = 5;

  /// Enqueues an operation locally FIRST with a unique idempotency key.
  /// When offline, saves locally in <5ms without waiting on a dead network socket.
  /// When online and [attemptImmediateSync] is true, immediately tries to sync it to Supabase.
  Future<SyncOperation> enqueueAndTrySync({
    required String userId,
    required SyncOpType type,
    required Map<String, dynamic> rpcParams,
    bool attemptImmediateSync = true,
  }) async {
    final now = DateTime.now().toUtc();
    final idempotencyKey = (rpcParams['p_idempotency_key'] as String?) ?? _uuid.v4();
    final payload = Map<String, dynamic>.from(rpcParams)
      ..['p_idempotency_key'] = idempotencyKey;

    final op = SyncOperation(
      id: _uuid.v4(),
      userId: userId,
      idempotencyKey: idempotencyKey,
      type: type,
      payload: payload,
      status: SyncOpStatus.pending,
      retryCount: 0,
      createdAt: now,
      updatedAt: now,
    );

    await localDb.upsertOperation(op);

    if (attemptImmediateSync && isOnline) {
      return await _syncSingle(op);
    }
    return op;
  }

  /// Processes all pending & retryable failed operations for [userId] in FIFO order.
  Future<int> syncPendingQueue(String userId) async {
    final ops = await localDb.getOperations(
      userId,
      statuses: [SyncOpStatus.pending, SyncOpStatus.failed],
    );

    var syncedCount = 0;
    for (final op in ops) {
      if (op.retryCount >= maxRetries) continue;
      final result = await _syncSingle(op);
      if (result.status == SyncOpStatus.synced) {
        syncedCount++;
      }
    }
    return syncedCount;
  }

  Future<SyncOperation> _syncSingle(SyncOperation op) async {
    final syncing = op.copyWith(
      status: SyncOpStatus.syncing,
      updatedAt: DateTime.now().toUtc(),
    );
    await localDb.upsertOperation(syncing);

    try {
      final rpcName = _mapRpcName(op.type);
      final rpcPayload = Map<String, dynamic>.from(op.payload)
        ..removeWhere((k, _) => k.startsWith('_'));
      if (op.type == SyncOpType.editJournalEntry ||
          op.type == SyncOpType.reverseJournalEntry ||
          op.type == SyncOpType.createSavingsCircle ||
          op.type == SyncOpType.updateSavingsCircle ||
          op.type == SyncOpType.tableInsert ||
          op.type == SyncOpType.tableUpdate ||
          op.type == SyncOpType.tableDelete) {
        rpcPayload.remove('p_idempotency_key');
      }
      await executeRpc(rpcName, rpcPayload).timeout(const Duration(seconds: 8));
      final done = syncing.copyWith(
        status: SyncOpStatus.synced,
        lastError: null,
        updatedAt: DateTime.now().toUtc(),
      );
      await localDb.upsertOperation(done);
      return done;
    } on PostgrestException catch (e) {
      // Business / accounting integrity error -> mark as CONFLICT so user can review safely
      final isBusinessConflict = _isConflictError(e.message, e.code);
      final updated = syncing.copyWith(
        status: isBusinessConflict ? SyncOpStatus.conflict : SyncOpStatus.failed,
        retryCount: syncing.retryCount + 1,
        lastError: e.message,
        updatedAt: DateTime.now().toUtc(),
      );
      await localDb.upsertOperation(updated);
      return updated;
    } catch (e) {
      // Network or transient error -> keep queued for automatic retry when online
      final updated = syncing.copyWith(
        status: SyncOpStatus.failed,
        retryCount: syncing.retryCount + 1,
        lastError: e.toString(),
        updatedAt: DateTime.now().toUtc(),
      );
      await localDb.upsertOperation(updated);
      return updated;
    }
  }

  String _mapRpcName(SyncOpType type) {
    switch (type) {
      case SyncOpType.postIncome:
        return 'post_income';
      case SyncOpType.postExpense:
        return 'post_expense';
      case SyncOpType.postTransfer:
        return 'post_transfer';
      case SyncOpType.postAdjustment:
        return 'post_adjustment';
      case SyncOpType.editJournalEntry:
        return 'edit_journal_entry';
      case SyncOpType.reverseJournalEntry:
        return 'reverse_journal_entry';
      case SyncOpType.createDebt:
        return 'create_debt_entry';
      case SyncOpType.createMultiAccountLoan:
        return 'create_multi_account_loan';
      case SyncOpType.addToDebt:
        return 'add_to_debt';
      case SyncOpType.recordDebtPayment:
        return 'record_debt_payment';
      case SyncOpType.recordSplitDebtPayment:
        return 'record_split_debt_payment';
      case SyncOpType.payCircleContribution:
        return 'pay_circle_contribution';
      case SyncOpType.receiveCirclePayout:
        return 'receive_circle_payout';
      case SyncOpType.createFinancialAccount:
        return 'create_financial_account';
      case SyncOpType.createSavingsCircle:
        return 'create_savings_circle';
      case SyncOpType.updateSavingsCircle:
        return 'update_savings_circle';
      case SyncOpType.tableInsert:
        return '__table_insert';
      case SyncOpType.tableUpdate:
        return '__table_update';
      case SyncOpType.tableDelete:
        return '__table_delete';
    }
  }

  bool _isConflictError(String message, String? code) {
    final lower = message.toLowerCase();
    return lower.contains('exceeds remaining') ||
        lower.contains('does not match loan total') ||
        lower.contains('currency mismatch') ||
        lower.contains('not found') ||
        lower.contains('archived account') ||
        lower.contains('archived project') ||
        lower.contains('immutable') ||
        lower.contains('already been reversed') ||
        lower.contains('cannot record payment') ||
        lower.contains('cannot add amount') ||
        lower.contains('already received') ||
        lower.contains('circle not found') ||
        lower.contains('payout turn') ||
        lower.contains('double-entry violation') ||
        code == '23503' || // FK violation
        code == '23514'; // Check constraint violation
  }

  Future<void> discardConflict(String operationId) => localDb.deleteOperation(operationId);
}

final localDatabaseProvider = Provider<LocalDatabase>((ref) {
  final db = LocalDatabase();
  ref.onDispose(db.close);
  return db;
});

final syncEngineProvider = Provider<SyncEngine>((ref) {
  final client = ref.watch(supabaseClientProvider);
  final db = ref.watch(localDatabaseProvider);
  return SyncEngine(
    localDb: db,
    isOnlineCheck: () => ref.read(syncControllerProvider).isOnline,
    executeRpc: (rpcName, params) async {
      if (rpcName == '__table_insert') {
        final table = params['table'] as String;
        final values = Map<String, dynamic>.from(params['values'] as Map);
        await client.from(table).upsert(values, onConflict: 'id');
      } else if (rpcName == '__table_update') {
        final table = params['table'] as String;
        final id = params['id'] as String;
        final values = Map<String, dynamic>.from(params['values'] as Map);
        await client.from(table).update(values).eq('id', id);
      } else if (rpcName == '__table_delete') {
        final table = params['table'] as String;
        final id = params['id'] as String;
        await client.from(table).delete().eq('id', id);
      } else {
        await client.rpc(rpcName, params: params);
      }
    },
  );
});

class SyncController extends Notifier<SyncSummaryState> {
  StreamSubscription<List<ConnectivityResult>>? _connSub;
  Timer? _retryTimer;

  @override
  SyncSummaryState build() {
    _initConnectivity();
    _retryTimer = Timer.periodic(const Duration(seconds: 45), (_) {
      if (state.isOnline && state.pendingCount > 0 && !state.isSyncing) {
        syncNow();
      }
    });
    ref.onDispose(() {
      _connSub?.cancel();
      _retryTimer?.cancel();
    });
    Future.microtask(refreshQueue);
    return const SyncSummaryState();
  }

  void _initConnectivity() {
    final connectivity = Connectivity();
    connectivity.checkConnectivity().then((results) {
      final online = !results.contains(ConnectivityResult.none);
      state = state.copyWith(isOnline: online);
      if (online) syncNow();
    });

    _connSub = connectivity.onConnectivityChanged.listen((results) {
      final online = !results.contains(ConnectivityResult.none);
      final wasOffline = !state.isOnline;
      state = state.copyWith(isOnline: online);
      if (online && wasOffline) {
        syncNow(notifyOnReconnect: true);
      }
    });
  }

  Future<void> refreshQueue() async {
    final user = ref.read(currentUserProvider);
    if (user == null) {
      state = state.copyWith(pendingOps: const [], conflictOps: const []);
      return;
    }
    final db = ref.read(localDatabaseProvider);
    final pending = await db.getOperations(
      user.id,
      statuses: [SyncOpStatus.pending, SyncOpStatus.failed, SyncOpStatus.syncing],
    );
    final conflicts = await db.getOperations(
      user.id,
      statuses: [SyncOpStatus.conflict],
    );
    state = state.copyWith(pendingOps: pending, conflictOps: conflicts);
  }

  Future<int> syncNow({bool notifyOnReconnect = false}) async {
    final user = ref.read(currentUserProvider);
    if (user == null || state.isSyncing) return 0;
    state = state.copyWith(isSyncing: true);
    var count = 0;
    try {
      count = await ref.read(syncEngineProvider).syncPendingQueue(user.id);
      await refreshQueue();
      return count;
    } finally {
      state = state.copyWith(
        isSyncing: false,
        completedSyncRevision: (count > 0 || notifyOnReconnect)
            ? state.completedSyncRevision + 1
            : state.completedSyncRevision,
      );
    }
  }

  Future<void> discardConflict(String operationId) async {
    await ref.read(syncEngineProvider).discardConflict(operationId);
    await refreshQueue();
  }
}

final syncControllerProvider = NotifierProvider<SyncController, SyncSummaryState>(
  SyncController.new,
);
