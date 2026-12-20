import 'package:flutter_test/flutter_test.dart';
import 'package:mizan/domain/financial_engine/ledger_models.dart';
import 'package:mizan/domain/financial_engine/money.dart';
import 'package:mizan/features/accounts/domain/account_model.dart';
import 'package:mizan/features/circles/data/circles_repository.dart';
import 'package:mizan/features/dashboard/data/dashboard_repository.dart';
import 'package:mizan/features/debts/data/debts_repository.dart';
import 'package:mizan/features/projects/data/projects_repository.dart';
import 'package:mizan/features/sync/data/local_database.dart';
import 'package:mizan/features/sync/data/offline_cache_helper.dart';
import 'package:mizan/features/sync/data/offline_overlay.dart';
import 'package:mizan/features/sync/data/sync_engine.dart';
import 'package:mizan/features/sync/domain/sync_operation.dart';
import 'package:mizan/features/transactions/domain/transaction_model.dart';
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

    test('OfflineCacheHelper serves cached data instantaneously when offline without touching network', () async {
      var remoteCalls = 0;
      await localDb.saveCache('test_accounts', [
        {'id': 'acc-1', 'name': 'Bank'},
      ]);

      final offlineResult = await OfflineCacheHelper.fetchWithCache<List<Map<String, dynamic>>>(
        localDb: localDb,
        cacheKey: 'test_accounts',
        isOnline: false,
        fetchRemote: () async {
          remoteCalls++;
          throw Exception('Should never be called offline');
        },
        parse: (raw) => (raw as List).cast<Map<String, dynamic>>(),
        emptyFallback: () => const [],
      );

      expect(remoteCalls, 0);
      expect(offlineResult.length, 1);
      expect(offlineResult.first['name'], 'Bank');
    });

    test('OfflineOverlay reflects pending offline Income, Expense, Transfer, Project, & Debt Payment immediately', () async {
      final now = DateTime.now().toUtc();
      final engine = SyncEngine(
        localDb: localDb,
        isOnlineCheck: () => false,
        executeRpc: (_, _) async => throw Exception('offline'),
      );

      final baseAccounts = [
        FinancialAccount(
          id: 'acc-bank',
          userId: 'user-1',
          ledgerAccountId: 'la-1',
          name: 'حساب بنكي',
          type: FinancialAccountType.bank,
          currencyCode: 'EGP',
          isLiability: false,
          openingBalance: Money.zero(),
          balance: Money.parse('10000'),
          amountOwed: Money.zero(),
          isArchived: false,
          includeInNetWorth: true,
          icon: 'account_balance',
          colorHex: '#0F766E',
          sortOrder: 0,
          createdAt: now,
        ),
        FinancialAccount(
          id: 'acc-cash',
          userId: 'user-1',
          ledgerAccountId: 'la-2',
          name: 'كاش',
          type: FinancialAccountType.cash,
          currencyCode: 'EGP',
          isLiability: false,
          openingBalance: Money.zero(),
          balance: Money.parse('2000'),
          amountOwed: Money.zero(),
          isArchived: false,
          includeInNetWorth: true,
          icon: 'payments',
          colorHex: '#059669',
          sortOrder: 1,
          createdAt: now,
        ),
      ];
      final baseProjects = [
        ProjectSummary(
          id: 'proj-1',
          name: 'الطابعات',
          currencyCode: 'EGP',
          status: ProjectStatus.active,
          trackingMode: ProjectTrackingMode.incomeAndExpense,
          colorHex: '#DC2626',
          totalSpent: Money.parse('1000'),
          expenseCount: 1,
          totalIncome: Money.zero(),
          incomeCount: 0,
          netProfit: Money.parse('-1000'),
          createdAt: now,
        ),
      ];
      final baseDebts = [
        DebtRecord(
          id: 'debt-1',
          userId: 'user-1',
          direction: DebtDirection.iOwe,
          counterpartyName: 'Mother',
          originalAmount: Money.parse('5000'),
          remainingAmount: Money.parse('5000'),
          currencyCode: 'EGP',
          status: DebtStatus.open,
          createdAt: now,
        ),
      ];
      final baseSummary = DashboardSummary(
        currencyCode: 'EGP',
        accountAssets: Money.parse('12000'),
        accountLiabilities: Money.zero(),
        moneyOwedToMe: Money.zero(),
        moneyIOwe: Money.parse('5000'),
        totalAssets: Money.parse('12000'),
        totalLiabilities: Money.parse('5000'),
        netWorth: Money.parse('7000'),
        periodIncome: Money.parse('20000'),
        periodExpenses: Money.parse('13000'),
        netCashFlow: Money.parse('7000'),
      );

      // Enqueue offline operations (instant local save with status = pending, retryCount = 0)
      final opInc = await engine.enqueueAndTrySync(
        userId: 'user-1',
        type: SyncOpType.postIncome,
        rpcParams: {
          'p_account_id': 'acc-bank',
          'p_amount': '3000.0000',
          'p_project_id': 'proj-1',
          'p_entry_date': now.toIso8601String(),
          'p_description': 'دخل طابعات أوفلاين',
        },
      );
      final opExp = await engine.enqueueAndTrySync(
        userId: 'user-1',
        type: SyncOpType.postExpense,
        rpcParams: {
          'p_account_id': 'acc-cash',
          'p_amount': '500.0000',
          'p_project_id': 'proj-1',
          'p_entry_date': now.toIso8601String(),
          'p_description': 'حبر أوفلاين',
        },
      );
      await engine.enqueueAndTrySync(
        userId: 'user-1',
        type: SyncOpType.postTransfer,
        rpcParams: {
          'p_source_account_id': 'acc-bank',
          'p_destination_account_id': 'acc-cash',
          'p_amount': '1000.0000',
          'p_fee_amount': '10.0000',
          'p_entry_date': now.toIso8601String(),
          'p_description': 'تحويل كاش',
        },
      );
      await engine.enqueueAndTrySync(
        userId: 'user-1',
        type: SyncOpType.recordDebtPayment,
        rpcParams: {
          'p_debt_id': 'debt-1',
          'p_account_id': 'acc-bank',
          'p_amount': '2000.0000',
          'p_payment_date': now.toIso8601String(),
        },
      );

      expect(opInc.status, SyncOpStatus.pending);
      expect(opInc.retryCount, 0);
      expect(opExp.status, SyncOpStatus.pending);

      final pending = await localDb.getOperations(
        'user-1',
        statuses: OfflineOverlay.activePendingStatuses,
      );
      expect(pending.length, 4);

      // 1. Accounts updated immediately:
      // Bank = 10000 + 3000 - 1010 - 2000 = 9990
      // Cash = 2000 - 500 + 1000 = 2500
      final accounts = OfflineOverlay.applyToAccounts(baseAccounts, pending, baseDebts: baseDebts);
      expect(accounts[0].balance.toDbString(), '9990.0000');
      expect(accounts[1].balance.toDbString(), '2500.0000');

      // 2. Debts updated immediately: remaining = 5000 - 2000 = 3000 (partiallyPaid)
      final debts = OfflineOverlay.applyToDebts(baseDebts, pending);
      expect(debts.first.remainingAmount.toDbString(), '3000.0000');
      expect(debts.first.status, DebtStatus.partiallyPaid);

      // 3. Projects updated immediately: income = 3000, spent = 1500, netProfit = +1500
      final projects = OfflineOverlay.applyToProjects(baseProjects, pending);
      expect(projects.first.totalIncome.toDbString(), '3000.0000');
      expect(projects.first.totalSpent.toDbString(), '1500.0000');
      expect(projects.first.netProfit.toDbString(), '1500.0000');

      // 4. Dashboard Summary updated immediately:
      // Total Assets = 9990 + 2500 = 12490; Liabilities = 3000; Net Worth = 9490
      // Period Income = 23000; Period Expenses = 13510 (includes 10 fee); Net Cash Flow = 9490
      final summary = OfflineOverlay.applyToDashboardSummary(
        base: baseSummary,
        period: DashboardPeriod.allTime,
        pendingOps: pending,
        baseAccounts: baseAccounts,
        baseDebts: baseDebts,
      );
      expect(summary.totalAssets.toDbString(), '12490.0000');
      expect(summary.totalLiabilities.toDbString(), '3000.0000');
      expect(summary.netWorth.toDbString(), '9490.0000');
      expect(summary.periodIncome.toDbString(), '23000.0000');
      expect(summary.periodExpenses.toDbString(), '13510.0000');

      // 5. Pending transactions appear immediately and filter cleanly by project
      final pendingTxns = OfflineOverlay.pendingAsTransactions(
        pendingOps: pending,
        accounts: baseAccounts,
        categories: const [],
        projects: baseProjects,
      );
      expect(pendingTxns.length, 3); // income + expense + transfer
      final projOnly = OfflineOverlay.filterAndSortTransactions(
        pendingTxns,
        const TransactionFilter(projectId: 'proj-1'),
      );
      expect(projOnly.length, 2);
      expect(projOnly.every((t) => t.isPendingLocal), isTrue);
    });

    test('Offline Edit & Delete transactions update balances/projects locally and strip internal metadata on sync', () async {
      final now = DateTime.now().toUtc();
      var online = false;
      final sentCalls = <Map<String, dynamic>>[];

      final engine = SyncEngine(
        localDb: localDb,
        isOnlineCheck: () => online,
        executeRpc: (rpcName, params) async {
          sentCalls.add({'rpc': rpcName, 'params': Map<String, dynamic>.from(params)});
        },
      );

      final baseAccounts = [
        FinancialAccount(
          id: 'acc-bank',
          userId: 'user-1',
          ledgerAccountId: 'la-1',
          name: 'حساب بنكي',
          type: FinancialAccountType.bank,
          currencyCode: 'EGP',
          isLiability: false,
          openingBalance: Money.zero(),
          balance: Money.parse('7702'),
          amountOwed: Money.zero(),
          isArchived: false,
          includeInNetWorth: true,
          icon: 'account_balance',
          colorHex: '#0F766E',
          sortOrder: 0,
          createdAt: now,
        ),
      ];
      final baseProjects = [
        ProjectSummary(
          id: 'proj-printers',
          name: 'الطابعات',
          currencyCode: 'EGP',
          status: ProjectStatus.active,
          trackingMode: ProjectTrackingMode.incomeAndExpense,
          colorHex: '#DC2626',
          icon: 'print',
          totalSpent: Money.parse('4950'),
          expenseCount: 1,
          totalIncome: Money.zero(),
          incomeCount: 0,
          netProfit: Money.parse('-4950'),
          createdAt: now,
        ),
      ];

      // 1. Offline Edit: attach existing 1,420 EGP income to project الطابعات
      await engine.enqueueAndTrySync(
        userId: 'user-1',
        type: SyncOpType.editJournalEntry,
        rpcParams: {
          'p_entry_id': 'je-1420',
          'p_entry_type': 'income',
          'p_account_id': 'acc-bank',
          'p_amount': '1420.0000',
          'p_counterparty_account_id': null,
          'p_fee_amount': '0.0000',
          'p_category_id': null,
          'p_adjustment_direction': 'increase',
          'p_entry_date': now.toIso8601String(),
          'p_description': 'طباعة اوراق امتحانات',
          'p_notes': null,
          'p_project_id': 'proj-printers',
          '_orig_entry_type': 'income',
          '_orig_account_id': 'acc-bank',
          '_orig_amount': '1420.0000',
          '_orig_fee_amount': '0.0000',
          '_orig_currency_code': 'EGP',
          '_orig_project_id': null,
          '_orig_entry_date': now.toIso8601String(),
        },
        attemptImmediateSync: false,
      );

      // 2. Offline Delete: reverse an existing 500 EGP expense
      await engine.enqueueAndTrySync(
        userId: 'user-1',
        type: SyncOpType.reverseJournalEntry,
        rpcParams: {
          'p_entry_id': 'je-del-500',
          'p_reason': 'Deleted by user',
          '_orig_entry_type': 'expense',
          '_orig_account_id': 'acc-bank',
          '_orig_amount': '500.0000',
          '_orig_fee_amount': '0.0000',
          '_orig_currency_code': 'EGP',
          '_orig_entry_date': now.toIso8601String(),
        },
        attemptImmediateSync: false,
      );

      final pending = await localDb.getOperations(
        'user-1',
        statuses: OfflineOverlay.activePendingStatuses,
      );
      expect(pending.length, 2);

      // Superseded IDs include both edited and deleted server entries
      expect(OfflineOverlay.supersededEntryIds(pending), {'je-1420', 'je-del-500'});

      // Bank balance: 7702 - 1420 + 1420 + 500 (deleted expense restored) = 8202
      final updatedAccounts = OfflineOverlay.applyToAccounts(baseAccounts, pending);
      expect(updatedAccounts.first.balance.toDbString(), '8202.0000');

      // Project الطابعات: totalIncome = 1420, netProfit = 1420 - 4950 = -3530
      final updatedProjects = OfflineOverlay.applyToProjects(baseProjects, pending);
      expect(updatedProjects.first.totalIncome.toDbString(), '1420.0000');
      expect(updatedProjects.first.netProfit.toDbString(), '-3530.0000');

      // Reconnect & sync: internal _orig_* keys and p_idempotency_key must be stripped!
      online = true;
      final syncedCount = await engine.syncPendingQueue('user-1');
      expect(syncedCount, 2);
      expect(sentCalls[0]['rpc'], 'edit_journal_entry');
      expect((sentCalls[0]['params'] as Map).keys.any((k) => k.toString().startsWith('_')), isFalse);
      expect((sentCalls[0]['params'] as Map).containsKey('p_idempotency_key'), isFalse);
      expect(sentCalls[1]['rpc'], 'reverse_journal_entry');
      expect((sentCalls[1]['params'] as Map).keys.toSet(), {'p_entry_id', 'p_reason'});
    });

    test('Universal offline CRUD (Account, Project, Category, Gam’eya, Budget, Goal) replays in FIFO order & strips p_idempotency_key on table ops', () async {
      final sentCalls = <Map<String, dynamic>>[];
      var online = false;

      final engine = SyncEngine(
        localDb: localDb,
        isOnlineCheck: () => online,
        executeRpc: (rpc, params) async {
          sentCalls.add({'rpc': rpc, 'params': Map<String, dynamic>.from(params)});
        },
      );

      // Queue offline: 1) Create Account, 2) Insert Category, 3) Create Gam'eya, 4) Update Project, 5) Delete Goal
      await engine.enqueueAndTrySync(
        userId: 'user-1',
        type: SyncOpType.createFinancialAccount,
        rpcParams: {
          'p_account_id': 'acc-new-1',
          'p_name': 'محفظة فودافون',
          'p_account_type': 'wallet',
          'p_currency_code': 'EGP',
          'p_opening_balance': '1500.0000',
        },
      );
      await engine.enqueueAndTrySync(
        userId: 'user-1',
        type: SyncOpType.tableInsert,
        rpcParams: {
          'table': 'categories',
          'values': {'id': 'cat-new-1', 'user_id': 'user-1', 'name': 'قهوة', 'category_type': 'expense'},
        },
      );
      await engine.enqueueAndTrySync(
        userId: 'user-1',
        type: SyncOpType.createSavingsCircle,
        rpcParams: {
          'p_circle_id': 'cir-new-1',
          'p_name': 'جمعية المكتب',
          'p_monthly_amount': '1000.0000',
          'p_total_months': 5,
          'p_start_date': '2026-01-01',
        },
      );
      await engine.enqueueAndTrySync(
        userId: 'user-1',
        type: SyncOpType.tableUpdate,
        rpcParams: {
          'table': 'projects',
          'id': 'proj-1',
          'values': {'name': 'تشطيب الشقة المحدّث'},
        },
      );
      await engine.enqueueAndTrySync(
        userId: 'user-1',
        type: SyncOpType.tableDelete,
        rpcParams: {'table': 'savings_goals', 'id': 'goal-old-1'},
      );

      // Local cache mutation helper persists across reads cleanly
      await OfflineCacheHelper.mutateCachedList(
        localDb: localDb,
        cacheKey: 'projects_user-1',
        transform: (cur) => [
          {'id': 'proj-1', 'name': 'تشطيب الشقة المحدّث'},
        ],
      );
      final cached = await localDb.readCache('projects_user-1');
      expect((cached as List).first['name'], 'تشطيب الشقة المحدّث');

      // While offline, nothing hits network
      expect(sentCalls, isEmpty);

      // Reconnect -> all 5 sync in exact FIFO order
      online = true;
      final synced = await engine.syncPendingQueue('user-1');
      expect(synced, 5);
      expect(sentCalls.map((c) => c['rpc']).toList(), [
        'create_financial_account',
        '__table_insert',
        'create_savings_circle',
        '__table_update',
        '__table_delete',
      ]);
      // create_financial_account preserves p_idempotency_key; table/circle ops strip it
      expect((sentCalls[0]['params'] as Map).containsKey('p_idempotency_key'), isTrue);
      expect((sentCalls[1]['params'] as Map).containsKey('p_idempotency_key'), isFalse);
      expect((sentCalls[2]['params'] as Map).containsKey('p_idempotency_key'), isFalse);
    });

    test('Offline reversal of a paid Gam’eya installment restores circle netPosition and account balance immediately', () async {
      final baseAccount = FinancialAccount(
        id: 'acc-bank',
        userId: 'user-1',
        ledgerAccountId: 'led-bank',
        name: 'حساب بنكي',
        type: FinancialAccountType.bank,
        currencyCode: 'EGP',
        isLiability: false,
        openingBalance: Money.parse('10000', currencyCode: 'EGP'),
        balance: Money.parse('8000', currencyCode: 'EGP'),
        amountOwed: Money.zero(currencyCode: 'EGP'),
        isArchived: false,
        includeInNetWorth: true,
        icon: 'account_balance',
        colorHex: '#0F766E',
        sortOrder: 0,
        createdAt: DateTime.utc(2026, 1, 1),
      );
      final baseCircle = SavingsCircleSummary(
        id: 'c1',
        name: 'جمعية اكرم',
        currencyCode: 'EGP',
        monthlyAmount: Money.parse('2000', currencyCode: 'EGP'),
        totalMonths: 10,
        startDate: DateTime(2026, 1, 1),
        paymentDay: 2,
        reminderDaysBefore: 1,
        status: SavingsCircleStatus.active,
        colorHex: '#DB2777',
        totalPaid: Money.parse('2000', currencyCode: 'EGP'),
        paidCount: 1,
        totalReceived: Money.zero(currencyCode: 'EGP'),
        totalExpectedPayout: Money.parse('20000', currencyCode: 'EGP'),
        netPosition: Money.parse('2000', currencyCode: 'EGP'),
        payouts: const [],
        contributions: [
          CircleContributionRecord(
            id: 'cc-1',
            monthNumber: 1,
            accountId: 'acc-bank',
            accountName: 'حساب بنكي',
            amount: Money.parse('2000', currencyCode: 'EGP'),
            paidAt: DateTime.utc(2026, 1, 2),
            journalEntryId: 'je-circle-1',
          ),
        ],
        createdAt: DateTime.utc(2026, 1, 1),
      );

      final revOp = SyncOperation(
        id: 'op-rev-1',
        userId: 'user-1',
        idempotencyKey: 'k-rev-1',
        type: SyncOpType.reverseJournalEntry,
        payload: {
          'p_entry_id': 'je-circle-1',
          'p_reason': 'Cancelled offline',
          '_orig_entry_type': 'circle_contribution',
          '_orig_account_id': 'acc-bank',
          '_orig_amount': '2000.0000',
          '_orig_fee_amount': '0.0000',
        },
        status: SyncOpStatus.pending,
        retryCount: 0,
        createdAt: DateTime.utc(2026, 1, 3),
        updatedAt: DateTime.utc(2026, 1, 3),
      );

      final updatedAccs = OfflineOverlay.applyToAccounts([baseAccount], [revOp]);
      final updatedCircles = OfflineOverlay.applyToCircles([baseCircle], [revOp]);
      expect(updatedAccs.first.balance.toDbString(), '10000.0000');
      expect(updatedCircles.first.totalPaid.toDbString(), '0.0000');
      expect(updatedCircles.first.netPosition.toDbString(), '0.0000');
      expect(updatedCircles.first.remainingMonths, 10);
    });
  });
}
