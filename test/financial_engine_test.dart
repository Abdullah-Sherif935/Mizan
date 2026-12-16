import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mizan/domain/financial_engine/financial_engine.dart';
import 'package:mizan/domain/financial_engine/ledger_models.dart';
import 'package:mizan/domain/financial_engine/money.dart';

void main() {
  const engine = FinancialEngine();
  const egpLedgers = SystemLedgerIds(
    openingBalanceEquity: 'sys-opening-egp',
    adjustmentEquity: 'sys-adj-egp',
    incomeGeneral: 'sys-income-egp',
    expenseGeneral: 'sys-expense-egp',
    transferFeeExpense: 'sys-fee-egp',
    receivablesPersonal: 'sys-recv-egp',
    payablesPersonal: 'sys-pay-egp',
  );

  group('Money decimal precision & currency isolation', () {
    test('avoids binary floating-point rounding bugs (0.1 + 0.2 == 0.3000)', () {
      final a = Money.parse('0.10', currencyCode: 'EGP');
      final b = Money.parse('0.20', currencyCode: 'EGP');
      final sum = a + b;
      expect(sum.toDbString(), '0.3000');
      expect(sum, Money.parse('0.3', currencyCode: 'EGP'));
    });

    test('rounds high-precision monetary multiplication cleanly to 4 decimals', () {
      final price = Money.parse('33.3333', currencyCode: 'EGP');
      final result = price.multiplyBy(Decimal.parse('3'));
      expect(result.toDbString(), '99.9999');
      expect(result.roundToCurrencyPrecision().toDbString(), '100.0000');
    });

    test('forbids combining different currencies without an explicit exchange rate', () {
      final egp = Money.parse('1000', currencyCode: 'EGP');
      final usd = Money.parse('20', currencyCode: 'USD');
      expect(() => egp + usd, throwsA(isA<CurrencyMismatchException>()));
      expect(() => egp - usd, throwsA(isA<CurrencyMismatchException>()));
    });

    test('converts currencies only when an explicit positive exchange rate is provided', () {
      final usd = Money.parse('100', currencyCode: 'USD');
      final egp = usd.convertTo('EGP', Decimal.parse('50.25'));
      expect(egp.currencyCode, 'EGP');
      expect(egp.toDbString(), '5025.0000');
    });
  });

  group('Double-entry FinancialEngine core operations', () {
    test('opening balances support positive, negative overdraft, and credit card debt', () {
      final cashOpen = engine.buildOpeningBalanceEntry(
        entryId: 'e-open-cash',
        accountId: 'acc-cash',
        accountLedgerId: 'led-cash',
        openingBalance: Money.parse('5000', currencyCode: 'EGP'),
        systemLedgers: egpLedgers,
      )!;
      final ccOpen = engine.buildOpeningBalanceEntry(
        entryId: 'e-open-cc',
        accountId: 'acc-cc',
        accountLedgerId: 'led-cc',
        openingBalance: Money.parse('-2500.50', currencyCode: 'EGP'),
        systemLedgers: egpLedgers,
      )!;

      expect(cashOpen.isBalanced, isTrue);
      expect(ccOpen.isBalanced, isTrue);

      final cashBal = engine.calculateAccountBalance(
        ledgerAccountId: 'led-cash',
        currencyCode: 'EGP',
        entries: [cashOpen, ccOpen],
      );
      final ccBal = engine.calculateAccountBalance(
        ledgerAccountId: 'led-cc',
        currencyCode: 'EGP',
        entries: [cashOpen, ccOpen],
      );
      expect(cashBal.toDbString(), '5000.0000');
      expect(ccBal.toDbString(), '-2500.5000');
    });

    test('income and expense update account balances and allow negative balances', () {
      final entries = <BalancedJournalEntry>[
        engine.buildIncomeEntry(
          entryId: 'e-inc',
          accountId: 'acc-bank',
          accountLedgerId: 'led-bank',
          amount: Money.parse('10000', currencyCode: 'EGP'),
          systemLedgers: egpLedgers,
          description: 'Salary',
        ),
        engine.buildExpenseEntry(
          entryId: 'e-exp',
          accountId: 'acc-bank',
          accountLedgerId: 'led-bank',
          amount: Money.parse('11250.75', currencyCode: 'EGP'),
          systemLedgers: egpLedgers,
          description: 'Emergency repair (overdraft)',
        ),
      ];

      for (final e in entries) {
        expect(e.isBalanced, isTrue);
      }

      final bal = engine.calculateAccountBalance(
        ledgerAccountId: 'led-bank',
        currencyCode: 'EGP',
        entries: entries,
      );
      expect(bal.toDbString(), '-1250.7500');
    });

    test('transfers move money without inflating income or expenses (only fee counts as expense)', () {
      final now = DateTime.utc(2026, 12, 10);
      final entries = <BalancedJournalEntry>[
        engine.buildOpeningBalanceEntry(
          entryId: 'e1',
          accountId: 'acc-bank',
          accountLedgerId: 'led-bank',
          openingBalance: Money.parse('10000', currencyCode: 'EGP'),
          systemLedgers: egpLedgers,
          entryDate: now,
        )!,
        engine.buildTransferEntry(
          entryId: 'e2',
          sourceAccountId: 'acc-bank',
          sourceLedgerId: 'led-bank',
          sourceCurrency: 'EGP',
          destinationAccountId: 'acc-wallet',
          destinationLedgerId: 'led-wallet',
          destinationCurrency: 'EGP',
          amount: Money.parse('3000', currencyCode: 'EGP'),
          feeAmount: Money.parse('15', currencyCode: 'EGP'),
          systemLedgers: egpLedgers,
          entryDate: now,
        ),
      ];

      expect(entries[1].lines.length, 4);
      expect(entries[1].isBalanced, isTrue);

      final bankBal = engine.calculateAccountBalance(
        ledgerAccountId: 'led-bank',
        currencyCode: 'EGP',
        entries: entries,
      );
      final walletBal = engine.calculateAccountBalance(
        ledgerAccountId: 'led-wallet',
        currencyCode: 'EGP',
        entries: entries,
      );
      expect(bankBal.toDbString(), '6985.0000'); // 10000 - 3000 - 15 fee
      expect(walletBal.toDbString(), '3000.0000');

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
            id: 'acc-wallet',
            ledgerAccountId: 'led-wallet',
            currencyCode: 'EGP',
            isLiability: false,
            balance: walletBal,
          ),
        ],
        debts: const [],
        entries: entries,
        periodStart: DateTime.utc(2026, 12, 1),
        periodEnd: DateTime.utc(2027, 1, 1),
      );

      expect(pos.periodIncome.toDbString(), '0.0000');
      expect(pos.periodExpenses.toDbString(), '15.0000'); // Only transfer fee!
      expect(pos.netCashFlow.toDbString(), '-15.0000');
      expect(pos.netWorth.toDbString(), '9985.0000');
    });

    test('debts creation, partial repayment, and collection preserve net worth and never double-count cash flow', () {
      final now = DateTime.utc(2026, 12, 5);
      final entries = <BalancedJournalEntry>[
        // Start with 20,000 EGP in bank
        engine.buildOpeningBalanceEntry(
          entryId: 'e-open',
          accountId: 'acc-bank',
          accountLedgerId: 'led-bank',
          openingBalance: Money.parse('20000', currencyCode: 'EGP'),
          systemLedgers: egpLedgers,
          entryDate: now,
        )!,
        // Lend 4,000 EGP to Ahmed (Owed to Me)
        engine.buildDebtCreationEntry(
          entryId: 'e-lend',
          debtId: 'd-ahmed',
          direction: DebtDirection.owedToMe,
          amount: Money.parse('4000', currencyCode: 'EGP'),
          systemLedgers: egpLedgers,
          accountId: 'acc-bank',
          accountLedgerId: 'led-bank',
          entryDate: now,
          counterpartyName: 'Ahmed',
        ),
        // Borrow 6,000 EGP from Omar (I Owe)
        engine.buildDebtCreationEntry(
          entryId: 'e-borrow',
          debtId: 'd-omar',
          direction: DebtDirection.iOwe,
          amount: Money.parse('6000', currencyCode: 'EGP'),
          systemLedgers: egpLedgers,
          accountId: 'acc-bank',
          accountLedgerId: 'led-bank',
          entryDate: now,
          counterpartyName: 'Omar',
        ),
      ];

      // Partial debt collection of 1,500 from Ahmed
      final ahmedDebt = DebtSnapshot(
        id: 'd-ahmed',
        direction: DebtDirection.owedToMe,
        originalAmount: Money.parse('4000', currencyCode: 'EGP'),
        remainingAmount: Money.parse('4000', currencyCode: 'EGP'),
        currencyCode: 'EGP',
        isSettledOrCancelled: false,
      );
      entries.add(
        engine.buildDebtPaymentEntry(
          entryId: 'e-collect',
          debt: ahmedDebt,
          accountId: 'acc-bank',
          accountLedgerId: 'led-bank',
          accountCurrency: 'EGP',
          paymentAmount: Money.parse('1500', currencyCode: 'EGP'),
          systemLedgers: egpLedgers,
          paymentDate: now,
          counterpartyName: 'Ahmed',
        ),
      );
      final ahmedRemaining = engine.calculateRemainingDebt(
        currentRemaining: ahmedDebt.remainingAmount,
        payment: Money.parse('1500', currencyCode: 'EGP'),
      );
      expect(ahmedRemaining.toDbString(), '2500.0000');

      // Partial repayment of 2,000 to Omar
      final omarDebt = DebtSnapshot(
        id: 'd-omar',
        direction: DebtDirection.iOwe,
        originalAmount: Money.parse('6000', currencyCode: 'EGP'),
        remainingAmount: Money.parse('6000', currencyCode: 'EGP'),
        currencyCode: 'EGP',
        isSettledOrCancelled: false,
      );
      entries.add(
        engine.buildDebtPaymentEntry(
          entryId: 'e-repay',
          debt: omarDebt,
          accountId: 'acc-bank',
          accountLedgerId: 'led-bank',
          accountCurrency: 'EGP',
          paymentAmount: Money.parse('2000', currencyCode: 'EGP'),
          systemLedgers: egpLedgers,
          paymentDate: now,
          counterpartyName: 'Omar',
        ),
      );
      final omarRemaining = engine.calculateRemainingDebt(
        currentRemaining: omarDebt.remainingAmount,
        payment: Money.parse('2000', currencyCode: 'EGP'),
      );
      expect(omarRemaining.toDbString(), '4000.0000');

      // Bank balance: 20,000 - 4,000 + 6,000 + 1,500 - 2,000 = 21,500
      final bankBal = engine.calculateAccountBalance(
        ledgerAccountId: 'led-bank',
        currencyCode: 'EGP',
        entries: entries,
      );
      expect(bankBal.toDbString(), '21500.0000');

      // Net Worth MUST remain exactly 20,000! (Assets: 21,500 + 2,500 = 24,000; Liabilities: 4,000; Net = 20,000)
      final summary = engine.calculateFinancialPosition(
        currencyCode: 'EGP',
        accounts: [
          AccountSnapshot(
            id: 'acc-bank',
            ledgerAccountId: 'led-bank',
            currencyCode: 'EGP',
            isLiability: false,
            balance: bankBal,
          ),
        ],
        debts: [
          DebtSnapshot(
            id: 'd-ahmed',
            direction: DebtDirection.owedToMe,
            originalAmount: Money.parse('4000', currencyCode: 'EGP'),
            remainingAmount: ahmedRemaining,
            currencyCode: 'EGP',
            isSettledOrCancelled: false,
          ),
          DebtSnapshot(
            id: 'd-omar',
            direction: DebtDirection.iOwe,
            originalAmount: Money.parse('6000', currencyCode: 'EGP'),
            remainingAmount: omarRemaining,
            currencyCode: 'EGP',
            isSettledOrCancelled: false,
          ),
        ],
        entries: entries,
        periodStart: DateTime.utc(2026, 12, 1),
        periodEnd: DateTime.utc(2027, 1, 1),
      );

      expect(summary.totalAssets.toDbString(), '24000.0000');
      expect(summary.totalLiabilities.toDbString(), '4000.0000');
      expect(summary.netWorth.toDbString(), '20000.0000');
      expect(summary.periodIncome.toDbString(), '0.0000');
      expect(summary.periodExpenses.toDbString(), '0.0000');
    });

    test('overpayment on debt is rejected', () {
      final debt = DebtSnapshot(
        id: 'd1',
        direction: DebtDirection.iOwe,
        originalAmount: Money.parse('500', currencyCode: 'EGP'),
        remainingAmount: Money.parse('200', currencyCode: 'EGP'),
        currencyCode: 'EGP',
        isSettledOrCancelled: false,
      );
      expect(
        () => engine.buildDebtPaymentEntry(
          entryId: 'e-over',
          debt: debt,
          accountId: 'acc-1',
          accountLedgerId: 'led-1',
          accountCurrency: 'EGP',
          paymentAmount: Money.parse('250', currencyCode: 'EGP'),
          systemLedgers: egpLedgers,
        ),
        throwsA(isA<AccountingException>()),
      );
    });

    test('controlled reversal restores exact account balance without deleting history', () {
      final expense = engine.buildExpenseEntry(
        entryId: 'e-exp',
        accountId: 'acc-cash',
        accountLedgerId: 'led-cash',
        amount: Money.parse('450.25', currencyCode: 'EGP'),
        systemLedgers: egpLedgers,
        description: 'Duplicate lunch',
      );
      final reversal = engine.buildReversalEntry(
        reversalEntryId: 'e-rev',
        original: expense,
        reason: 'Entered twice',
      );
      expect(reversal.isBalanced, isTrue);

      final netBalance = engine.calculateAccountBalance(
        ledgerAccountId: 'led-cash',
        currencyCode: 'EGP',
        entries: [expense, reversal],
      );
      expect(netBalance.toDbString(), '0.0000');
    });

    test('financial position strictly separates currencies (USD never mixed into EGP)', () {
      final summary = engine.calculateFinancialPosition(
        currencyCode: 'EGP',
        accounts: [
          AccountSnapshot(
            id: 'acc-egp',
            ledgerAccountId: 'led-egp',
            currencyCode: 'EGP',
            isLiability: false,
            balance: Money.parse('15000', currencyCode: 'EGP'),
          ),
          AccountSnapshot(
            id: 'acc-usd',
            ledgerAccountId: 'led-usd',
            currencyCode: 'USD',
            isLiability: false,
            balance: Money.parse('1000', currencyCode: 'USD'),
          ),
          AccountSnapshot(
            id: 'acc-cc',
            ledgerAccountId: 'led-cc',
            currencyCode: 'EGP',
            isLiability: true,
            balance: Money.parse('-3000', currencyCode: 'EGP'),
          ),
        ],
        debts: const [],
        entries: const [],
        periodStart: DateTime.utc(2026, 12, 1),
        periodEnd: DateTime.utc(2027, 1, 1),
      );

      expect(summary.totalAssets.toDbString(), '15000.0000');
      expect(summary.totalLiabilities.toDbString(), '3000.0000');
      expect(summary.netWorth.toDbString(), '12000.0000');
    });

    test('reversing a transfer with fee restores exact balances and zeroes net worth & cashflow impact', () {
      final now = DateTime.utc(2026, 12, 10);
      final transfer = engine.buildTransferEntry(
        entryId: 'e-trn-rev',
        sourceAccountId: 'acc-bank',
        sourceLedgerId: 'led-bank',
        sourceCurrency: 'EGP',
        destinationAccountId: 'acc-wallet',
        destinationLedgerId: 'led-wallet',
        destinationCurrency: 'EGP',
        amount: Money.parse('1000', currencyCode: 'EGP'),
        feeAmount: Money.parse('12.50', currencyCode: 'EGP'),
        systemLedgers: egpLedgers,
        entryDate: now,
        description: 'ATM transfer',
      );
      final reversal = engine.buildReversalEntry(
        reversalEntryId: 'e-trn-rev-mirror',
        original: transfer,
        reversalDate: now,
        reason: 'Cancelled ATM',
      );

      expect(reversal.lines.length, 4);
      expect(reversal.isBalanced, isTrue);

      final bankBal = engine.calculateAccountBalance(
        ledgerAccountId: 'led-bank',
        currencyCode: 'EGP',
        entries: [transfer, reversal],
      );
      final walletBal = engine.calculateAccountBalance(
        ledgerAccountId: 'led-wallet',
        currencyCode: 'EGP',
        entries: [transfer, reversal],
      );
      final feeBal = engine.calculateAccountBalance(
        ledgerAccountId: 'sys-fee-egp',
        currencyCode: 'EGP',
        entries: [transfer, reversal],
      );

      expect(bankBal.toDbString(), '0.0000');
      expect(walletBal.toDbString(), '0.0000');
      expect(feeBal.toDbString(), '0.0000');
    });

    test('performance benchmark: computes exact decimal balances & position across 10,000 entries cleanly', () {
      final base = DateTime.utc(2026, 1, 1);
      final entries = List<BalancedJournalEntry>.generate(10000, (i) {
        if (i.isEven) {
          return engine.buildIncomeEntry(
            entryId: 'inc-$i',
            accountId: 'acc-main',
            accountLedgerId: 'led-main',
            amount: Money.parse('100.25', currencyCode: 'EGP'),
            systemLedgers: egpLedgers,
            entryDate: base.add(Duration(minutes: i)),
          );
        } else {
          return engine.buildExpenseEntry(
            entryId: 'exp-$i',
            accountId: 'acc-main',
            accountLedgerId: 'led-main',
            amount: Money.parse('40.10', currencyCode: 'EGP'),
            systemLedgers: egpLedgers,
            entryDate: base.add(Duration(minutes: i)),
          );
        }
      });

      final sw = Stopwatch()..start();
      final bal = engine.calculateAccountBalance(
        ledgerAccountId: 'led-main',
        currencyCode: 'EGP',
        entries: entries,
      );
      final summary = engine.calculateFinancialPosition(
        currencyCode: 'EGP',
        accounts: [
          AccountSnapshot(
            id: 'acc-main',
            ledgerAccountId: 'led-main',
            currencyCode: 'EGP',
            isLiability: false,
            balance: bal,
          ),
        ],
        debts: const [],
        entries: entries,
        periodStart: DateTime.utc(2026, 1, 1),
        periodEnd: DateTime.utc(2027, 1, 1),
      );
      sw.stop();

      // 5000 * 100.25 - 5000 * 40.10 = 501250 - 200500 = 300750.0000
      expect(bal.toDbString(), '300750.0000');
      expect(summary.netWorth.toDbString(), '300750.0000');
      expect(summary.netCashFlow.toDbString(), '300750.0000');
      expect(sw.elapsedMilliseconds, lessThan(2000));
    });

    test('rejects unbalanced journal entries at construction time', () {
      expect(
        () => BalancedJournalEntry(
          id: 'bad-1',
          entryType: JournalEntryType.expense,
          entryDate: DateTime.now().toUtc(),
          currencyCode: 'EGP',
          amount: Money.parse('100', currencyCode: 'EGP'),
          lines: [
            LedgerLine.debit(
              ledgerAccountId: 'led-exp',
              amount: Money.parse('100', currencyCode: 'EGP'),
            ),
            LedgerLine.credit(
              ledgerAccountId: 'led-cash',
              amount: Money.parse('90', currencyCode: 'EGP'),
            ),
          ],
        ),
        throwsA(isA<AccountingException>()),
      );
    });
  });
}
