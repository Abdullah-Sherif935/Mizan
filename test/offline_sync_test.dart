import 'package:flutter_test/flutter_test.dart';
import 'package:mizan/features/sync/data/local_database.dart';
import 'package:mizan/features/sync/data/sync_engine.dart';
import 'package:mizan/features/sync/domain/sync_operation.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  sqfliteFfiInit();

  group('Offline-first SQLite SyncEngine', () {
    late LocalDatabase localDb;

    setUp(() {
      localDb = LocalDatabase(
        databaseFactoryOverride: databaseFactoryFfi,
        inMemory: true,
      );
    });

    tearDown(() async {
      await localDb.close();
    });

    test('queues offline operations locally and syncs in FIFO order with idempotency key when online', () async {
      var online = false;
      final executedCalls = <Map<String, dynamic>>[];

      final engine = SyncEngine(
        localDb: localDb,
        executeRpc: (rpcName, params) async {
          if (!online) {
            throw Exception('SocketException: No internet');
          }
          executedCalls.add({'rpc': rpcName, 'params': Map<String, dynamic>.from(params)});
        },
      );

      final op1 = await engine.enqueueAndTrySync(
        userId: 'user-1',
        type: SyncOpType.postExpense,
        rpcParams: {'p_account_id': 'acc-1', 'p_amount': '125.5000'},
      );
      expect(op1.status, SyncOpStatus.failed);
      expect(op1.retryCount, 1);
      expect(op1.idempotencyKey, isNotEmpty);

      final op2 = await engine.enqueueAndTrySync(
        userId: 'user-1',
        type: SyncOpType.postIncome,
        rpcParams: {'p_account_id': 'acc-1', 'p_amount': '500.0000'},
      );
      expect(op2.status, SyncOpStatus.failed);

      // Reconnect and sync queue
      online = true;
      final synced = await engine.syncPendingQueue('user-1');
      expect(synced, 2);
      expect(executedCalls.length, 2);
      expect(executedCalls[0]['rpc'], 'post_expense');
      expect(executedCalls[0]['params']['p_idempotency_key'], op1.idempotencyKey);
      expect(executedCalls[1]['rpc'], 'post_income');
      expect(executedCalls[1]['params']['p_idempotency_key'], op2.idempotencyKey);

      // Re-running sync must not duplicate already-synced operations
      final secondSync = await engine.syncPendingQueue('user-1');
      expect(secondSync, 0);
      expect(executedCalls.length, 2);
    });

    test('detects business/accounting conflict and never silently overwrites', () async {
      final engine = SyncEngine(
        localDb: localDb,
        executeRpc: (rpcName, params) async {
          throw const PostgrestException(
            message: 'Payment amount (500) exceeds remaining debt balance (200)',
            code: 'P0001',
          );
        },
      );

      final result = await engine.enqueueAndTrySync(
        userId: 'user-1',
        type: SyncOpType.recordDebtPayment,
        rpcParams: {'p_debt_id': 'debt-1', 'p_amount': '500.0000'},
      );

      expect(result.status, SyncOpStatus.conflict);
      final conflicts = await localDb.getOperations('user-1', statuses: [SyncOpStatus.conflict]);
      expect(conflicts.length, 1);
      expect(conflicts.first.lastError, contains('exceeds remaining'));
    });

    test('local SQLite kv_cache persists and retrieves account snapshots offline', () async {
      await localDb.saveCache('accounts_user-1_false', [
        {'id': 'acc-1', 'name': 'Cash Wallet', 'balance': '1200.0000'},
      ]);
      final restored = await localDb.readCache('accounts_user-1_false');
      expect(restored, isA<List<dynamic>>());
      expect((restored as List).first['name'], 'Cash Wallet');
    });
  });
}
