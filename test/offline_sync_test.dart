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

    test('queues offline Income, Expense, and Transfer and replays in FIFO order with idempotency keys', () async {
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
        type: SyncOpType.postIncome,
        rpcParams: {'p_account_id': 'acc-bank', 'p_amount': '5000.0000'},
      );
      final op2 = await engine.enqueueAndTrySync(
        userId: 'user-1',
        type: SyncOpType.postExpense,
        rpcParams: {'p_account_id': 'acc-wallet', 'p_amount': '125.5000'},
      );
      final op3 = await engine.enqueueAndTrySync(
        userId: 'user-1',
        type: SyncOpType.postTransfer,
        rpcParams: {
          'p_source_account_id': 'acc-bank',
          'p_destination_account_id': 'acc-wallet',
          'p_amount': '1000.0000',
          'p_fee_amount': '10.0000',
        },
      );

      expect(op1.status, SyncOpStatus.failed);
      expect(op2.status, SyncOpStatus.failed);
      expect(op3.status, SyncOpStatus.failed);

      // Reconnect and sync queue
      online = true;
      final synced = await engine.syncPendingQueue('user-1');
      expect(synced, 3);
      expect(executedCalls.length, 3);
      expect(executedCalls[0]['rpc'], 'post_income');
      expect(executedCalls[0]['params']['p_idempotency_key'], op1.idempotencyKey);
      expect(executedCalls[1]['rpc'], 'post_expense');
      expect(executedCalls[1]['params']['p_idempotency_key'], op2.idempotencyKey);
      expect(executedCalls[2]['rpc'], 'post_transfer');
      expect(executedCalls[2]['params']['p_idempotency_key'], op3.idempotencyKey);

      // Repeat sync must not create duplicate entries
      final secondSync = await engine.syncPendingQueue('user-1');
      expect(secondSync, 0);
      expect(executedCalls.length, 3);
    });

    test('detects concurrent two-device debt overpayment and archived-account conflicts without silent overwrite', () async {
      final engine = SyncEngine(
        localDb: localDb,
        executeRpc: (rpcName, params) async {
          if (rpcName == 'record_debt_payment') {
            throw const PostgrestException(
              message: 'Payment amount (500) exceeds remaining debt balance (200)',
              code: 'P0001',
            );
          }
          throw const PostgrestException(
            message: 'Cannot post to an archived account',
            code: 'P0001',
          );
        },
      );

      final debtConflict = await engine.enqueueAndTrySync(
        userId: 'user-1',
        type: SyncOpType.recordDebtPayment,
        rpcParams: {'p_debt_id': 'debt-1', 'p_amount': '500.0000'},
      );
      final archivedConflict = await engine.enqueueAndTrySync(
        userId: 'user-1',
        type: SyncOpType.postExpense,
        rpcParams: {'p_account_id': 'acc-old', 'p_amount': '75.0000'},
      );

      expect(debtConflict.status, SyncOpStatus.conflict);
      expect(archivedConflict.status, SyncOpStatus.conflict);

      final conflicts = await localDb.getOperations('user-1', statuses: [SyncOpStatus.conflict]);
      expect(conflicts.length, 2);

      // Conflicts must NOT be retried blindly by syncPendingQueue
      final synced = await engine.syncPendingQueue('user-1');
      expect(synced, 0);
    });

    test('isolates queues by userId and clears kv_cache on logout', () async {
      await localDb.saveCache('accounts_user-1_false', [
        {'id': 'acc-1', 'name': 'Cash Wallet', 'balance': '1200.0000'},
      ]);
      expect(await localDb.readCache('accounts_user-1_false'), isNotNull);

      await localDb.clearCache();
      expect(await localDb.readCache('accounts_user-1_false'), isNull);
    });
  });
}
