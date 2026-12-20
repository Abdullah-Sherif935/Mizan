import 'package:flutter_test/flutter_test.dart';
import 'package:mizan/domain/financial_engine/money.dart';
import 'package:mizan/features/accounts/domain/account_model.dart';
import 'package:mizan/features/circles/data/circles_repository.dart';
import 'package:mizan/features/dashboard/data/dashboard_repository.dart';
import 'package:mizan/features/sync/data/local_database.dart';
import 'package:mizan/features/sync/data/offline_overlay.dart';
import 'package:mizan/features/sync/data/sync_engine.dart';
import 'package:mizan/features/sync/domain/sync_operation.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

FinancialAccount _acc(String id, String name, String bal) {
  final m = Money.parse(bal, currencyCode: 'EGP');
  return FinancialAccount(
    id: id,
    userId: 'u1',
    ledgerAccountId: 'l_$id',
    name: name,
    type: FinancialAccountType.bank,
    currencyCode: 'EGP',
    isLiability: false,
    openingBalance: m,
    balance: m,
    amountOwed: Money.zero(currencyCode: 'EGP'),
    isArchived: false,
    includeInNetWorth: true,
    icon: 'account_balance',
    colorHex: '#0F766E',
    sortOrder: 0,
    createdAt: DateTime.utc(2026, 1, 1),
  );
}

SavingsCircleSummary _circle({
  required String id,
  required String name,
  String monthly = '2000',
  int totalMonths = 10,
  int paymentDay = 5,
  DateTime? startDate,
  List<CirclePayoutTurn>? payouts,
  String totalPaid = '0',
  int paidCount = 0,
  String totalReceived = '0',
}) {
  final paid = Money.parse(totalPaid, currencyCode: 'EGP');
  final rec = Money.parse(totalReceived, currencyCode: 'EGP');
  return SavingsCircleSummary(
    id: id,
    name: name,
    currencyCode: 'EGP',
    monthlyAmount: Money.parse(monthly, currencyCode: 'EGP'),
    totalMonths: totalMonths,
    startDate: startDate ?? DateTime(2026, 1, 1),
    paymentDay: paymentDay,
    reminderDaysBefore: 2,
    status: SavingsCircleStatus.active,
    colorHex: '#0F766E',
    totalPaid: paid,
    paidCount: paidCount,
    totalReceived: rec,
    totalExpectedPayout: Money.parse('20000', currencyCode: 'EGP'),
    netPosition: paid - rec,
    payouts: payouts ??
        [
          CirclePayoutTurn(
            id: '${id}_p3',
            monthNumber: 3,
            expectedAmount: Money.parse('10000', currencyCode: 'EGP'),
            receivedAmount: Money.zero(currencyCode: 'EGP'),
            isReceived: false,
          ),
          CirclePayoutTurn(
            id: '${id}_p5',
            monthNumber: 5,
            expectedAmount: Money.parse('10000', currencyCode: 'EGP'),
            receivedAmount: Money.zero(currencyCode: 'EGP'),
            isReceived: false,
          ),
        ],
    contributions: const [],
    createdAt: DateTime.utc(2026, 1, 1),
  );
}

SyncOperation _payOp(String id, String circleId, String accId, int month, String amount) {
  final now = DateTime.utc(2026, month, 5);
  return SyncOperation(
    id: id,
    userId: 'u1',
    idempotencyKey: 'k_$id',
    type: SyncOpType.payCircleContribution,
    payload: {
      'p_circle_id': circleId,
      'p_account_id': accId,
      'p_amount': amount,
      'p_month_number': month,
      'p_entry_date': now.toIso8601String(),
      '_circle_name': 'جمعية البيت',
      '_currency_code': 'EGP',
    },
    status: SyncOpStatus.pending,
    retryCount: 0,
    createdAt: now,
    updatedAt: now,
  );
}

SyncOperation _payoutOp(
  String id,
  String circleId,
  String payoutId,
  int month,
  List<Map<String, dynamic>> allocs,
  String total,
) {
  final now = DateTime.utc(2026, month, 10);
  return SyncOperation(
    id: id,
    userId: 'u1',
    idempotencyKey: 'k_$id',
    type: SyncOpType.receiveCirclePayout,
    payload: {
      'p_circle_id': circleId,
      'p_payout_id': payoutId,
      'p_allocations': allocs,
      'p_entry_date': now.toIso8601String(),
      '_circle_name': 'جمعية البيت',
      '_currency_code': 'EGP',
      '_month_number': month,
      '_total_amount': total,
    },
    status: SyncOpStatus.pending,
    retryCount: 0,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  sqfliteFfiInit();

  group('Savings Circles (Gam’eya) Accounting & Offline Overlay', () {
    test('Full 10-month scenario (2,000/mo, payouts 10,000 M3 & 10,000 M5) preserves Net Worth & zero P&L', () {
      final accounts = [_acc('bank', 'Bank', '20000'), _acc('cash', 'Cash', '5000')];
      final circle = _circle(id: 'c1', name: 'جمعية 10 شهور');
      final baseDash = DashboardSummary(
        currencyCode: 'EGP',
        accountAssets: Money.parse('25000', currencyCode: 'EGP'),
        accountLiabilities: Money.zero(currencyCode: 'EGP'),
        moneyOwedToMe: Money.zero(currencyCode: 'EGP'),
        moneyIOwe: Money.zero(currencyCode: 'EGP'),
        totalAssets: Money.parse('25000', currencyCode: 'EGP'),
        totalLiabilities: Money.zero(currencyCode: 'EGP'),
        netWorth: Money.parse('25000', currencyCode: 'EGP'),
        periodIncome: Money.zero(currencyCode: 'EGP'),
        periodExpenses: Money.zero(currencyCode: 'EGP'),
        netCashFlow: Money.zero(currencyCode: 'EGP'),
      );

      // Months 1..3 paid -> +6,000 owed to me, Bank=14,000, Net Worth stays 25,000!
      final ops = <SyncOperation>[
        _payOp('op1', 'c1', 'bank', 1, '2000'),
        _payOp('op2', 'c1', 'bank', 2, '2000'),
        _payOp('op3', 'c1', 'bank', 3, '2000'),
      ];
      var d = OfflineOverlay.applyToDashboardSummary(
        base: baseDash,
        period: DashboardPeriod.allTime,
        pendingOps: ops,
        baseAccounts: accounts,
        baseDebts: const [],
        baseCircles: [circle],
      );
      expect(d.accountAssets.toDbString(), '19000.0000');
      expect(d.moneyOwedToMe.toDbString(), '6000.0000');
      expect(d.moneyIOwe.toDbString(), '0.0000');
      expect(d.netWorth.toDbString(), '25000.0000');
      expect(d.periodIncome.isZero, isTrue);
      expect(d.periodExpenses.isZero, isTrue);

      // Month 3 Payout: 10,000 split (6,000 Bank + 4,000 Cash) -> I owe 4,000!
      ops.add(_payoutOp(
        'op_p3',
        'c1',
        'c1_p3',
        3,
        [
          {'account_id': 'bank', 'amount': '6000'},
          {'account_id': 'cash', 'amount': '4000'},
        ],
        '10000',
      ));
      d = OfflineOverlay.applyToDashboardSummary(
        base: baseDash,
        period: DashboardPeriod.allTime,
        pendingOps: ops,
        baseAccounts: accounts,
        baseDebts: const [],
        baseCircles: [circle],
      );
      expect(d.accountAssets.toDbString(), '29000.0000');
      expect(d.moneyOwedToMe.toDbString(), '0.0000');
      expect(d.moneyIOwe.toDbString(), '4000.0000');
      expect(d.netWorth.toDbString(), '25000.0000');
      expect(d.periodIncome.isZero, isTrue);

      // Months 4 & 5 paid -> Balanced (0)
      ops.add(_payOp('op4', 'c1', 'bank', 4, '2000'));
      ops.add(_payOp('op5', 'c1', 'bank', 5, '2000'));
      d = OfflineOverlay.applyToDashboardSummary(
        base: baseDash,
        period: DashboardPeriod.allTime,
        pendingOps: ops,
        baseAccounts: accounts,
        baseDebts: const [],
        baseCircles: [circle],
      );
      expect(d.moneyOwedToMe.toDbString(), '0.0000');
      expect(d.moneyIOwe.toDbString(), '0.0000');
      expect(d.netWorth.toDbString(), '25000.0000');

      // Month 5 Payout: 10,000 -> I owe 10,000
      ops.add(_payoutOp(
        'op_p5',
        'c1',
        'c1_p5',
        5,
        [
          {'account_id': 'bank', 'amount': '10000'},
        ],
        '10000',
      ));
      d = OfflineOverlay.applyToDashboardSummary(
        base: baseDash,
        period: DashboardPeriod.allTime,
        pendingOps: ops,
        baseAccounts: accounts,
        baseDebts: const [],
        baseCircles: [circle],
      );
      expect(d.moneyIOwe.toDbString(), '10000.0000');
      expect(d.netWorth.toDbString(), '25000.0000');

      // Months 6..10 paid -> Settled (0) & auto-completed!
      for (int m = 6; m <= 10; m++) {
        ops.add(_payOp('op$m', 'c1', 'bank', m, '2000'));
      }
      d = OfflineOverlay.applyToDashboardSummary(
        base: baseDash,
        period: DashboardPeriod.allTime,
        pendingOps: ops,
        baseAccounts: accounts,
        baseDebts: const [],
        baseCircles: [circle],
      );
      final updatedCircles = OfflineOverlay.applyToCircles([circle], ops, accounts: accounts);
      expect(d.accountAssets.toDbString(), '25000.0000');
      expect(d.moneyOwedToMe.toDbString(), '0.0000');
      expect(d.moneyIOwe.toDbString(), '0.0000');
      expect(d.netWorth.toDbString(), '25000.0000');
      expect(d.periodIncome.isZero, isTrue);
      expect(d.periodExpenses.isZero, isTrue);
      expect(updatedCircles.first.status, SavingsCircleStatus.completed);
      expect(updatedCircles.first.paidCount, 10);
      expect(updatedCircles.first.remainingMonths, 0);
    });

    test('Multiple simultaneous Gam’eyas keep owedToMe and iOwe strictly separated', () {
      final accounts = [_acc('bank', 'Bank', '30000')];
      final c1 = _circle(id: 'c1', name: 'جمعية أ', totalPaid: '4000', paidCount: 2, totalReceived: '0');
      final c2 = _circle(id: 'c2', name: 'جمعية ب', totalPaid: '4000', paidCount: 2, totalReceived: '10000');
      final baseDash = DashboardSummary.empty('EGP');

      final d = OfflineOverlay.applyToDashboardSummary(
        base: baseDash,
        period: DashboardPeriod.allTime,
        pendingOps: [_payOp('op1', 'c1', 'bank', 3, '2000')],
        baseAccounts: accounts,
        baseDebts: const [],
        baseCircles: [c1, c2],
      );
      // c1: +6,000 owed to me; c2: -6,000 I owe (must NOT net to 0 across different circles!)
      expect(d.moneyOwedToMe.toDbString(), '6000.0000');
      expect(d.moneyIOwe.toDbString(), '6000.0000');
    });

    test('dueDateForMonth clamps payment_day=31 cleanly for February & 30-day months', () {
      final c = _circle(
        id: 'c_clamp',
        name: 'جمعية آخر الشهر',
        paymentDay: 31,
        startDate: DateTime(2026, 1, 1),
      );
      expect(c.dueDateForMonth(1), DateTime(2026, 1, 31));
      expect(c.dueDateForMonth(2), DateTime(2026, 2, 28));
      expect(c.dueDateForMonth(4), DateTime(2026, 4, 30));
    });

    test('SyncEngine strips internal _ metadata before calling pay_circle_contribution RPC', () async {
      final db = LocalDatabase(
        databaseFactoryOverride: databaseFactoryFfi,
        inMemory: true,
      );
      String? calledRpc;
      Map<String, dynamic>? sentParams;
      final engine = SyncEngine(
        localDb: db,
        isOnlineCheck: () => true,
        executeRpc: (rpc, params) async {
          calledRpc = rpc;
          sentParams = params;
        },
      );

      final op = await engine.enqueueAndTrySync(
        userId: 'u1',
        type: SyncOpType.payCircleContribution,
        rpcParams: {
          'p_circle_id': 'c1',
          'p_account_id': 'bank',
          'p_amount': '2000.0000',
          'p_month_number': 1,
          '_circle_name': 'جمعية البيت',
          '_currency_code': 'EGP',
        },
      );

      expect(op.status, SyncOpStatus.synced);
      expect(calledRpc, 'pay_circle_contribution');
      expect(sentParams!.containsKey('_circle_name'), isFalse);
      expect(sentParams!.containsKey('_currency_code'), isFalse);
      expect(sentParams!.containsKey('p_idempotency_key'), isTrue);
      await db.close();
    });
  });
}
