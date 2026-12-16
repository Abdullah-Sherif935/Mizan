import 'package:flutter_test/flutter_test.dart';
import 'package:mizan/domain/financial_engine/financial_engine.dart';
import 'package:mizan/domain/financial_engine/ledger_models.dart';
import 'package:mizan/domain/financial_engine/money.dart';
import 'package:mizan/features/sync/data/local_database.dart';
import 'package:mizan/features/sync/data/sync_engine.dart';
import 'package:mizan/features/sync/domain/sync_operation.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  const engine = FinancialEngine();
  const egpLedgers = SystemLedgerIds(
    openingBalanceEquity: 'sys-open-egp',
    adjustmentEquity: 'sys-adj-egp',
    incomeGeneral: 'sys-inc-egp',
    expenseGeneral: 'sys-exp-egp',
    transferFeeExpense: 'sys-fee-egp',
    receivablesPersonal: 'sys-recv-egp',
    payablesPersonal: 'sys-pay-egp',
  );

  group('Multi-Account Loan Receiving (Double-Entry Engine)', () {
    test('1. Loan received into ONE account creates 2 balanced lines & preserves net worth', () {
      final entry = engine.buildMultiAccountLoanEntry(
        entryId: 'e-loan-1',
        debtId: 'd-1',
        lenderName: 'Uncle',
        totalAmount: Money.parse('5000', currencyCode: 'EGP'),
        allocations: [
          AccountAllocationSpec(
            accountId: 'acc-bank',
            ledgerAccountId: 'led-bank',
            currencyCode: 'EGP',
            amount: Money.parse('5000', currencyCode: 'EGP'),
          ),
        ],
        systemLedgers: egpLedgers,
      );

      expect(entry.isBalanced, isTrue);
      expect(entry.lines.length, 2);
      expect(entry.totalDebits.toStringAsFixed(4), '5000.0000');
      expect(entry.totalCredits.toStringAsFixed(4), '5000.0000');

      final bankBal = engine.calculateAccountBalance(
        ledgerAccountId: 'led-bank',
        currencyCode: 'EGP',
        entries: [entry],
      );
      expect(bankBal.toDbString(), '5000.0000');
    });

    test('2. Loan received into TWO accounts (Mother 13,500 = 8,000 Bank + 5,500 Cash)', () {
      final now = DateTime.utc(2026, 12, 16);
      final entry = engine.buildMultiAccountLoanEntry(
        entryId: 'e-loan-mother',
        debtId: 'd-mother',
        lenderName: 'Mother',
        totalAmount: Money.parse('13500', currencyCode: 'EGP'),
        allocations: [
          AccountAllocationSpec(
            accountId: 'acc-bank',
            ledgerAccountId: 'led-bank',
            currencyCode: 'EGP',
            amount: Money.parse('8000', currencyCode: 'EGP'),
            referenceNote: 'Bank transfer',
          ),
          AccountAllocationSpec(
            accountId: 'acc-cash',
            ledgerAccountId: 'led-cash',
            currencyCode: 'EGP',
            amount: Money.parse('5500', currencyCode: 'EGP'),
            referenceNote: 'Cash handed over',
          ),
        ],
        systemLedgers: egpLedgers,
        loanDate: now,
      );

      expect(entry.isBalanced, isTrue);
      expect(entry.lines.length, 3); // 2 DR + 1 CR Payables
      expect(entry.totalDebits.toStringAsFixed(4), '13500.0000');
      expect(entry.totalCredits.toStringAsFixed(4), '13500.0000');

      final bankBal = engine.calculateAccountBalance(
        ledgerAccountId: 'led-bank',
        currencyCode: 'EGP',
        entries: [entry],
      );
      final cashBal = engine.calculateAccountBalance(
        ledgerAccountId: 'led-cash',
        currencyCode: 'EGP',
        entries: [entry],
      );
      expect(bankBal.toDbString(), '8000.0000');
      expect(cashBal.toDbString(), '5500.0000');

      // Net Worth MUST remain 0.0000 and Period Income MUST remain 0.0000!
      final pos = engine.calculateFinancialPosition(
        currencyCode: 'EGP',
        accounts: [
          AccountSnapshot(
            id: 'acc-bank',
            ledgerAccountId: 'led-bank',
            currencyCode: 'EGP',
            isLiability: false,
            balance: bankBal,
          ),
          AccountSnapshot(
            id: 'acc-cash',
            ledgerAccountId: 'led-cash',
            currencyCode: 'EGP',
            isLiability: false,
            balance: cashBal,
          ),
        ],
        debts: [
          DebtSnapshot(
            id: 'd-mother',
            direction: DebtDirection.iOwe,
            originalAmount: Money.parse('13500', currencyCode: 'EGP'),
            remainingAmount: Money.parse('13500', currencyCode: 'EGP'),
            currencyCode: 'EGP',
            isSettledOrCancelled: false,
          ),
        ],
        entries: [entry],
        periodStart: DateTime.utc(2026, 12, 1),
        periodEnd: DateTime.utc(2027, 1, 1),
      );

      expect(pos.totalAssets.toDbString(), '13500.0000');
      expect(pos.totalLiabilities.toDbString(), '13500.0000');
      expect(pos.netWorth.toDbString(), '0.0000');
      expect(pos.periodIncome.toDbString(), '0.0000');
      expect(pos.periodExpenses.toDbString(), '0.0000');
    });

    test('3. Loan received into THREE accounts balances exactly across all 4 ledger lines', () {
      final entry = engine.buildMultiAccountLoanEntry(
        entryId: 'e-loan-3',
        debtId: 'd-3',
        lenderName: 'Brother',
        totalAmount: Money.parse('10000.50', currencyCode: 'EGP'),
        allocations: [
          AccountAllocationSpec(
            accountId: 'acc-bank',
            ledgerAccountId: 'led-bank',
            currencyCode: 'EGP',
            amount: Money.parse('5000.25', currencyCode: 'EGP'),
          ),
          AccountAllocationSpec(
            accountId: 'acc-cash',
            ledgerAccountId: 'led-cash',
            currencyCode: 'EGP',
            amount: Money.parse('3000.15', currencyCode: 'EGP'),
          ),
          AccountAllocationSpec(
            accountId: 'acc-wallet',
            ledgerAccountId: 'led-wallet',
            currencyCode: 'EGP',
            amount: Money.parse('2000.10', currencyCode: 'EGP'),
          ),
        ],
        systemLedgers: egpLedgers,
      );

      expect(entry.isBalanced, isTrue);
      expect(entry.lines.length, 4); // 3 DR + 1 CR Payables
      expect(entry.totalDebits.toStringAsFixed(4), '10000.5000');
      expect(entry.totalCredits.toStringAsFixed(4), '10000.5000');
    });

    test('4. Rejects allocation total LOWER than loan amount', () {
      expect(
        () => engine.buildMultiAccountLoanEntry(
          entryId: 'e-low',
          debtId: 'd-low',
          lenderName: 'Mother',
          totalAmount: Money.parse('13500', currencyCode: 'EGP'),
          allocations: [
            AccountAllocationSpec(
              accountId: 'acc-bank',
              ledgerAccountId: 'led-bank',
              currencyCode: 'EGP',
              amount: Money.parse('8000', currencyCode: 'EGP'),
            ),
            AccountAllocationSpec(
              accountId: 'acc-cash',
              ledgerAccountId: 'led-cash',
              currencyCode: 'EGP',
              amount: Money.parse('5000', currencyCode: 'EGP'),
            ),
          ],
          systemLedgers: egpLedgers,
        ),
        throwsA(isA<AccountingException>()),
      );
    });

    test('5. Rejects allocation total GREATER than loan amount', () {
      expect(
        () => engine.buildMultiAccountLoanEntry(
          entryId: 'e-high',
          debtId: 'd-high',
          lenderName: 'Mother',
          totalAmount: Money.parse('13500', currencyCode: 'EGP'),
          allocations: [
            AccountAllocationSpec(
              accountId: 'acc-bank',
              ledgerAccountId: 'led-bank',
              currencyCode: 'EGP',
              amount: Money.parse('8000', currencyCode: 'EGP'),
            ),
            AccountAllocationSpec(
              accountId: 'acc-cash',
              ledgerAccountId: 'led-cash',
              currencyCode: 'EGP',
              amount: Money.parse('6000', currencyCode: 'EGP'),
            ),
          ],
          systemLedgers: egpLedgers,
        ),
        throwsA(isA<AccountingException>()),
      );
    });

    test('6. Duplicate submission / idempotency preserved by SyncEngine queue', () async {
      final db = LocalDatabase(databaseFactoryOverride: databaseFactoryFfi, inMemory: true);
      final rpcCalls = <Map<String, dynamic>>[];
      final sync = SyncEngine(
        localDb: db,
        executeRpc: (rpc, params) async {
          rpcCalls.add({'rpc': rpc, 'params': Map<String, dynamic>.from(params)});
        },
      );

      final op = await sync.enqueueAndTrySync(
        userId: 'u1',
        type: SyncOpType.createMultiAccountLoan,
        rpcParams: {
          'p_lender_name': 'Mother',
          'p_total_amount': '13500.0000',
          'p_idempotency_key': 'loan-idem-001',
        },
      );
      expect(op.status, SyncOpStatus.synced);
      expect(rpcCalls.length, 1);
      expect(rpcCalls.first['rpc'], 'create_multi_account_loan');
      expect(rpcCalls.first['params']['p_idempotency_key'], 'loan-idem-001');

      // Re-syncing queue does NOT re-execute synced operation
      final replayed = await sync.syncPendingQueue('u1');
      expect(replayed, 0);
      expect(rpcCalls.length, 1);
      await db.close();
    });

    test('7. Rejects currency mismatch in loan allocation', () {
      expect(
        () => engine.buildMultiAccountLoanEntry(
          entryId: 'e-cur',
          debtId: 'd-cur',
          lenderName: 'Friend',
          totalAmount: Money.parse('1000', currencyCode: 'EGP'),
          allocations: [
            AccountAllocationSpec(
              accountId: 'acc-usd',
              ledgerAccountId: 'led-usd',
              currencyCode: 'USD',
              amount: Money.parse('1000', currencyCode: 'USD'),
            ),
          ],
          systemLedgers: egpLedgers,
        ),
        throwsA(isA<CurrencyMismatchException>()),
      );
    });

    test('8-11. Partial repayment (bank & cash), full repayment, split repayment, & overpayment rejection', () {
      final loanEntry = engine.buildMultiAccountLoanEntry(
        entryId: 'e-loan',
        debtId: 'd-mother',
        lenderName: 'Mother',
        totalAmount: Money.parse('13500', currencyCode: 'EGP'),
        allocations: [
          AccountAllocationSpec(
            accountId: 'acc-bank',
            ledgerAccountId: 'led-bank',
            currencyCode: 'EGP',
            amount: Money.parse('8000', currencyCode: 'EGP'),
          ),
          AccountAllocationSpec(
            accountId: 'acc-cash',
            ledgerAccountId: 'led-cash',
            currencyCode: 'EGP',
            amount: Money.parse('5500', currencyCode: 'EGP'),
          ),
        ],
        systemLedgers: egpLedgers,
      );

      // 8. Partial repayment from Bank (5,000) -> remaining 8,500
      final debtStep1 = DebtSnapshot(
        id: 'd-mother',
        direction: DebtDirection.iOwe,
        originalAmount: Money.parse('13500', currencyCode: 'EGP'),
        remainingAmount: Money.parse('13500', currencyCode: 'EGP'),
        currencyCode: 'EGP',
        isSettledOrCancelled: false,
      );
      final payBank = engine.buildSplitDebtPaymentEntry(
        entryId: 'e-pay-1',
        debt: debtStep1,
        allocations: [
          AccountAllocationSpec(
            accountId: 'acc-bank',
            ledgerAccountId: 'led-bank',
            currencyCode: 'EGP',
            amount: Money.parse('5000', currencyCode: 'EGP'),
          ),
        ],
        systemLedgers: egpLedgers,
        counterpartyName: 'Mother',
      );
      expect(payBank.isBalanced, isTrue);

      // 9. Partial repayment from Cash (3,500) -> remaining 5,000
      final debtStep2 = DebtSnapshot(
        id: 'd-mother',
        direction: DebtDirection.iOwe,
        originalAmount: Money.parse('13500', currencyCode: 'EGP'),
        remainingAmount: Money.parse('8500', currencyCode: 'EGP'),
        currencyCode: 'EGP',
        isSettledOrCancelled: false,
      );
      final payCash = engine.buildSplitDebtPaymentEntry(
        entryId: 'e-pay-2',
        debt: debtStep2,
        allocations: [
          AccountAllocationSpec(
            accountId: 'acc-cash',
            ledgerAccountId: 'led-cash',
            currencyCode: 'EGP',
            amount: Money.parse('3500', currencyCode: 'EGP'),
          ),
        ],
        systemLedgers: egpLedgers,
        counterpartyName: 'Mother',
      );
      expect(payCash.isBalanced, isTrue);

      // 11. Overpayment rejection (attempting 5,500 when remaining is 5,000)
      final debtStep3 = DebtSnapshot(
        id: 'd-mother',
        direction: DebtDirection.iOwe,
        originalAmount: Money.parse('13500', currencyCode: 'EGP'),
        remainingAmount: Money.parse('5000', currencyCode: 'EGP'),
        currencyCode: 'EGP',
        isSettledOrCancelled: false,
      );
      expect(
        () => engine.buildSplitDebtPaymentEntry(
          entryId: 'e-over',
          debt: debtStep3,
          allocations: [
            AccountAllocationSpec(
              accountId: 'acc-bank',
              ledgerAccountId: 'led-bank',
              currencyCode: 'EGP',
              amount: Money.parse('3000', currencyCode: 'EGP'),
            ),
            AccountAllocationSpec(
              accountId: 'acc-cash',
              ledgerAccountId: 'led-cash',
              currencyCode: 'EGP',
              amount: Money.parse('2500', currencyCode: 'EGP'),
            ),
          ],
          systemLedgers: egpLedgers,
        ),
        throwsA(isA<AccountingException>()),
      );

      // 10. Full final split repayment (3,000 Bank + 2,000 Cash = 5,000 -> settled!)
      final payFinalSplit = engine.buildSplitDebtPaymentEntry(
        entryId: 'e-pay-final',
        debt: debtStep3,
        allocations: [
          AccountAllocationSpec(
            accountId: 'acc-bank',
            ledgerAccountId: 'led-bank',
            currencyCode: 'EGP',
            amount: Money.parse('3000', currencyCode: 'EGP'),
          ),
          AccountAllocationSpec(
            accountId: 'acc-cash',
            ledgerAccountId: 'led-cash',
            currencyCode: 'EGP',
            amount: Money.parse('2000', currencyCode: 'EGP'),
          ),
        ],
        systemLedgers: egpLedgers,
        counterpartyName: 'Mother',
      );
      expect(payFinalSplit.isBalanced, isTrue);
      expect(payFinalSplit.lines.length, 3); // 1 DR Payables + 2 CR Accounts

      final allEntries = [loanEntry, payBank, payCash, payFinalSplit];
      expect(
        engine
            .calculateAccountBalance(
              ledgerAccountId: 'led-bank',
              currencyCode: 'EGP',
              entries: allEntries,
            )
            .toDbString(),
        '0.0000',
      );
      expect(
        engine
            .calculateAccountBalance(
              ledgerAccountId: 'led-cash',
              currencyCode: 'EGP',
              entries: allEntries,
            )
            .toDbString(),
        '0.0000',
      );
      expect(
        engine
            .calculateAccountBalance(
              ledgerAccountId: 'sys-pay-egp',
              currencyCode: 'EGP',
              entries: allEntries,
            )
            .toDbString(),
        '0.0000',
      );
    });
  });
}
