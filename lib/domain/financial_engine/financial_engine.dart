import 'package:decimal/decimal.dart';
import 'ledger_models.dart';
import 'money.dart';

/// Specification of a single receiving or paying financial account leg in a multi-account loan/repayment.
class AccountAllocationSpec {
  const AccountAllocationSpec({
    required this.accountId,
    required this.ledgerAccountId,
    required this.currencyCode,
    required this.amount,
    this.referenceNote,
  });

  final String accountId;
  final String ledgerAccountId;
  final String currencyCode;
  final Money amount;
  final String? referenceNote;
}

/// System ledger account identifiers for a single currency.
class SystemLedgerIds {
  const SystemLedgerIds({
    required this.openingBalanceEquity,
    required this.adjustmentEquity,
    required this.incomeGeneral,
    required this.expenseGeneral,
    required this.transferFeeExpense,
    required this.receivablesPersonal,
    required this.payablesPersonal,
  });

  final String openingBalanceEquity;
  final String adjustmentEquity;
  final String incomeGeneral;
  final String expenseGeneral;
  final String transferFeeExpense;
  final String receivablesPersonal;
  final String payablesPersonal;
}

/// Centralized Double-Entry Personal Finance Accounting Engine.
///
/// Mirrors the PostgreSQL accounting RPCs identically so local/offline calculations,
/// optimistic previews, and unit tests enforce the exact same invariants as the database.
class FinancialEngine {
  const FinancialEngine();

  /// Builds the opening balance journal entry for a new account.
  /// Positive opening balance: DR Account, CR Opening Balance Equity.
  /// Negative opening balance (overdraft or credit card debt): DR Opening Balance Equity, CR Account.
  BalancedJournalEntry? buildOpeningBalanceEntry({
    required String entryId,
    required String accountId,
    required String accountLedgerId,
    required Money openingBalance,
    required SystemLedgerIds systemLedgers,
    DateTime? entryDate,
    String description = 'Opening balance',
    String? idempotencyKey,
  }) {
    if (openingBalance.isZero) return null;

    final absAmount = openingBalance.abs();
    final lines = openingBalance.isPositive
        ? [
            LedgerLine.debit(
              ledgerAccountId: accountLedgerId,
              amount: absAmount,
              memo: 'Opening balance',
            ),
            LedgerLine.credit(
              ledgerAccountId: systemLedgers.openingBalanceEquity,
              amount: absAmount,
              memo: 'Opening balance equity',
            ),
          ]
        : [
            LedgerLine.debit(
              ledgerAccountId: systemLedgers.openingBalanceEquity,
              amount: absAmount,
              memo: 'Negative opening balance equity',
            ),
            LedgerLine.credit(
              ledgerAccountId: accountLedgerId,
              amount: absAmount,
              memo: 'Negative/liability opening balance',
            ),
          ];

    return BalancedJournalEntry(
      id: entryId,
      entryType: JournalEntryType.openingBalance,
      entryDate: entryDate ?? DateTime.now().toUtc(),
      currencyCode: openingBalance.currencyCode,
      amount: absAmount,
      lines: lines,
      description: description,
      accountId: accountId,
      idempotencyKey: idempotencyKey,
    );
  }

  /// Income: DR Destination Account, CR Income Ledger.
  BalancedJournalEntry buildIncomeEntry({
    required String entryId,
    required String accountId,
    required String accountLedgerId,
    required Money amount,
    required SystemLedgerIds systemLedgers,
    String? categoryId,
    DateTime? entryDate,
    String description = '',
    String? idempotencyKey,
  }) {
    if (!amount.isPositive) {
      throw AccountingException('Income amount must be strictly positive.');
    }
    return BalancedJournalEntry(
      id: entryId,
      entryType: JournalEntryType.income,
      entryDate: entryDate ?? DateTime.now().toUtc(),
      currencyCode: amount.currencyCode,
      amount: amount,
      lines: [
        LedgerLine.debit(
          ledgerAccountId: accountLedgerId,
          amount: amount,
          memo: 'Income received',
        ),
        LedgerLine.credit(
          ledgerAccountId: systemLedgers.incomeGeneral,
          amount: amount,
          memo: 'Income revenue',
        ),
      ],
      description: description,
      accountId: accountId,
      categoryId: categoryId,
      idempotencyKey: idempotencyKey,
    );
  }

  /// Expense: DR Expense Ledger, CR Source Account.
  /// Allows account balance to go negative (overdraft or credit card spend).
  BalancedJournalEntry buildExpenseEntry({
    required String entryId,
    required String accountId,
    required String accountLedgerId,
    required Money amount,
    required SystemLedgerIds systemLedgers,
    String? categoryId,
    DateTime? entryDate,
    String description = '',
    String? idempotencyKey,
  }) {
    if (!amount.isPositive) {
      throw AccountingException('Expense amount must be strictly positive.');
    }
    return BalancedJournalEntry(
      id: entryId,
      entryType: JournalEntryType.expense,
      entryDate: entryDate ?? DateTime.now().toUtc(),
      currencyCode: amount.currencyCode,
      amount: amount,
      lines: [
        LedgerLine.debit(
          ledgerAccountId: systemLedgers.expenseGeneral,
          amount: amount,
          memo: 'Expense recorded',
        ),
        LedgerLine.credit(
          ledgerAccountId: accountLedgerId,
          amount: amount,
          memo: 'Paid from account',
        ),
      ],
      description: description,
      accountId: accountId,
      categoryId: categoryId,
      idempotencyKey: idempotencyKey,
    );
  }

  /// Transfer: DR Destination Account (amount), CR Source Account (amount).
  /// Optional Fee: DR Transfer Fee Expense (fee), CR Source Account (fee).
  /// Transfer principal is NEVER counted as income or expense.
  BalancedJournalEntry buildTransferEntry({
    required String entryId,
    required String sourceAccountId,
    required String sourceLedgerId,
    required String sourceCurrency,
    required String destinationAccountId,
    required String destinationLedgerId,
    required String destinationCurrency,
    required Money amount,
    required SystemLedgerIds systemLedgers,
    Money? feeAmount,
    DateTime? entryDate,
    String description = '',
    String? idempotencyKey,
  }) {
    if (sourceAccountId == destinationAccountId) {
      throw AccountingException('Source and destination accounts must be different.');
    }
    if (sourceCurrency != destinationCurrency) {
      throw CurrencyMismatchException(sourceCurrency, destinationCurrency);
    }
    if (amount.currencyCode != sourceCurrency) {
      throw CurrencyMismatchException(sourceCurrency, amount.currencyCode);
    }
    if (!amount.isPositive) {
      throw AccountingException('Transfer amount must be strictly positive.');
    }

    final fee = feeAmount ?? Money.zero(currencyCode: sourceCurrency);
    if (fee.currencyCode != sourceCurrency) {
      throw CurrencyMismatchException(sourceCurrency, fee.currencyCode);
    }
    if (fee.isNegative) {
      throw AccountingException('Transfer fee cannot be negative.');
    }

    final lines = <LedgerLine>[
      LedgerLine.debit(
        ledgerAccountId: destinationLedgerId,
        amount: amount,
        memo: 'Transfer received',
      ),
      LedgerLine.credit(
        ledgerAccountId: sourceLedgerId,
        amount: amount,
        memo: 'Transfer sent',
      ),
    ];

    if (fee.isPositive) {
      lines.addAll([
        LedgerLine.debit(
          ledgerAccountId: systemLedgers.transferFeeExpense,
          amount: fee,
          memo: 'Transfer fee expense',
        ),
        LedgerLine.credit(
          ledgerAccountId: sourceLedgerId,
          amount: fee,
          memo: 'Transfer fee paid',
        ),
      ]);
    }

    return BalancedJournalEntry(
      id: entryId,
      entryType: JournalEntryType.transfer,
      entryDate: entryDate ?? DateTime.now().toUtc(),
      currencyCode: sourceCurrency,
      amount: amount,
      feeAmount: fee,
      lines: lines,
      description: description,
      accountId: sourceAccountId,
      counterpartyAccountId: destinationAccountId,
      idempotencyKey: idempotencyKey,
    );
  }

  /// Adjustment: Increase -> DR Account / CR Adjustment Equity; Decrease -> DR Adjustment Equity / CR Account.
  BalancedJournalEntry buildAdjustmentEntry({
    required String entryId,
    required String accountId,
    required String accountLedgerId,
    required Money amount,
    required AdjustmentDirection direction,
    required SystemLedgerIds systemLedgers,
    DateTime? entryDate,
    String reason = '',
    String? idempotencyKey,
  }) {
    if (!amount.isPositive) {
      throw AccountingException('Adjustment amount must be strictly positive.');
    }

    final lines = direction == AdjustmentDirection.increase
        ? [
            LedgerLine.debit(
              ledgerAccountId: accountLedgerId,
              amount: amount,
              memo: 'Balance increase adjustment',
            ),
            LedgerLine.credit(
              ledgerAccountId: systemLedgers.adjustmentEquity,
              amount: amount,
              memo: 'Adjustment equity',
            ),
          ]
        : [
            LedgerLine.debit(
              ledgerAccountId: systemLedgers.adjustmentEquity,
              amount: amount,
              memo: 'Adjustment equity',
            ),
            LedgerLine.credit(
              ledgerAccountId: accountLedgerId,
              amount: amount,
              memo: 'Balance decrease adjustment',
            ),
          ];

    return BalancedJournalEntry(
      id: entryId,
      entryType: JournalEntryType.adjustment,
      entryDate: entryDate ?? DateTime.now().toUtc(),
      currencyCode: amount.currencyCode,
      amount: amount,
      lines: lines,
      description: reason.isEmpty ? 'Balance adjustment (${direction.name})' : reason,
      accountId: accountId,
      idempotencyKey: idempotencyKey,
    );
  }

  /// Debt Creation:
  /// - owedToMe (Money Lent): DR Receivables, CR Account (or Opening Balance Equity)
  /// - iOwe (Money Borrowed): DR Account (or Opening Balance Equity), CR Payables
  /// Never counted as income or expense!
  BalancedJournalEntry buildDebtCreationEntry({
    required String entryId,
    required String debtId,
    required DebtDirection direction,
    required Money amount,
    required SystemLedgerIds systemLedgers,
    String? accountId,
    String? accountLedgerId,
    DateTime? entryDate,
    String counterpartyName = '',
    String? idempotencyKey,
  }) {
    if (!amount.isPositive) {
      throw AccountingException('Debt amount must be strictly positive.');
    }
    final counterLedger = accountLedgerId ?? systemLedgers.openingBalanceEquity;

    if (direction == DebtDirection.owedToMe) {
      return BalancedJournalEntry(
        id: entryId,
        entryType: JournalEntryType.debtLent,
        entryDate: entryDate ?? DateTime.now().toUtc(),
        currencyCode: amount.currencyCode,
        amount: amount,
        lines: [
          LedgerLine.debit(
            ledgerAccountId: systemLedgers.receivablesPersonal,
            amount: amount,
            memo: 'Receivable created: $counterpartyName',
          ),
          LedgerLine.credit(
            ledgerAccountId: counterLedger,
            amount: amount,
            memo: 'Funds lent',
          ),
        ],
        description: 'Money lent to $counterpartyName',
        accountId: accountId,
        debtId: debtId,
        idempotencyKey: idempotencyKey,
      );
    } else {
      return BalancedJournalEntry(
        id: entryId,
        entryType: JournalEntryType.debtBorrowed,
        entryDate: entryDate ?? DateTime.now().toUtc(),
        currencyCode: amount.currencyCode,
        amount: amount,
        lines: [
          LedgerLine.debit(
            ledgerAccountId: counterLedger,
            amount: amount,
            memo: 'Funds borrowed',
          ),
          LedgerLine.credit(
            ledgerAccountId: systemLedgers.payablesPersonal,
            amount: amount,
            memo: 'Payable created: $counterpartyName',
          ),
        ],
        description: 'Money borrowed from $counterpartyName',
        accountId: accountId,
        debtId: debtId,
        idempotencyKey: idempotencyKey,
      );
    }
  }

  /// Debt Repayment / Collection (supports partial and full settlement):
  /// - iOwe (Repayment): DR Payables, CR Account
  /// - owedToMe (Collection): DR Account, CR Receivables
  /// Never counted as income or expense!
  BalancedJournalEntry buildDebtPaymentEntry({
    required String entryId,
    required DebtSnapshot debt,
    required String accountId,
    required String accountLedgerId,
    required String accountCurrency,
    required Money paymentAmount,
    required SystemLedgerIds systemLedgers,
    DateTime? paymentDate,
    String counterpartyName = '',
    String? idempotencyKey,
  }) {
    if (debt.isSettledOrCancelled) {
      throw AccountingException('Cannot record payment on a settled or cancelled debt.');
    }
    if (accountCurrency != debt.currencyCode) {
      throw CurrencyMismatchException(debt.currencyCode, accountCurrency);
    }
    if (paymentAmount.currencyCode != debt.currencyCode) {
      throw CurrencyMismatchException(debt.currencyCode, paymentAmount.currencyCode);
    }
    if (!paymentAmount.isPositive) {
      throw AccountingException('Debt payment amount must be strictly positive.');
    }
    if (paymentAmount > debt.remainingAmount) {
      throw AccountingException(
        'Payment amount ($paymentAmount) exceeds remaining debt balance (${debt.remainingAmount}).',
      );
    }

    if (debt.direction == DebtDirection.iOwe) {
      return BalancedJournalEntry(
        id: entryId,
        entryType: JournalEntryType.debtRepayment,
        entryDate: paymentDate ?? DateTime.now().toUtc(),
        currencyCode: debt.currencyCode,
        amount: paymentAmount,
        lines: [
          LedgerLine.debit(
            ledgerAccountId: systemLedgers.payablesPersonal,
            amount: paymentAmount,
            memo: 'Debt repaid to $counterpartyName',
          ),
          LedgerLine.credit(
            ledgerAccountId: accountLedgerId,
            amount: paymentAmount,
            memo: 'Paid from account',
          ),
        ],
        description: 'Debt repayment to $counterpartyName',
        accountId: accountId,
        debtId: debt.id,
        idempotencyKey: idempotencyKey,
      );
    } else {
      return BalancedJournalEntry(
        id: entryId,
        entryType: JournalEntryType.debtCollection,
        entryDate: paymentDate ?? DateTime.now().toUtc(),
        currencyCode: debt.currencyCode,
        amount: paymentAmount,
        lines: [
          LedgerLine.debit(
            ledgerAccountId: accountLedgerId,
            amount: paymentAmount,
            memo: 'Debt collected from $counterpartyName',
          ),
          LedgerLine.credit(
            ledgerAccountId: systemLedgers.receivablesPersonal,
            amount: paymentAmount,
            memo: 'Receivable reduced',
          ),
        ],
        description: 'Debt collection from $counterpartyName',
        accountId: accountId,
        debtId: debt.id,
        idempotencyKey: idempotencyKey,
      );
    }
  }

  /// Multi-Account Loan Receiving:
  /// Creates ONE atomic balanced journal entry across 1..N receiving accounts:
  ///   DR Account_1 (alloc_1)
  ///   DR Account_2 (alloc_2)
  ///   ...
  ///   CR Personal Payables (totalAmount)
  ///
  /// Guarantees:
  /// - At least one allocation
  /// - Every allocation > 0 and matches loan currency
  /// - SUM(allocations) == totalAmount exactly (using Decimal)
  /// - Never classified as income; net worth unchanged!
  BalancedJournalEntry buildMultiAccountLoanEntry({
    required String entryId,
    required String debtId,
    required String lenderName,
    required Money totalAmount,
    required List<AccountAllocationSpec> allocations,
    required SystemLedgerIds systemLedgers,
    DateTime? loanDate,
    String? idempotencyKey,
  }) {
    if (!totalAmount.isPositive) {
      throw AccountingException('Total loan amount must be strictly positive.');
    }
    if (allocations.isEmpty) {
      throw AccountingException('At least one receiving account allocation is required.');
    }

    var allocatedSum = Money.zero(currencyCode: totalAmount.currencyCode);
    final lines = <LedgerLine>[];

    for (final alloc in allocations) {
      if (alloc.currencyCode != totalAmount.currencyCode ||
          alloc.amount.currencyCode != totalAmount.currencyCode) {
        throw CurrencyMismatchException(totalAmount.currencyCode, alloc.currencyCode);
      }
      if (!alloc.amount.isPositive) {
        throw AccountingException('Each allocation amount must be strictly positive.');
      }
      allocatedSum = allocatedSum + alloc.amount;
      lines.add(
        LedgerLine.debit(
          ledgerAccountId: alloc.ledgerAccountId,
          amount: alloc.amount,
          memo: alloc.referenceNote?.trim().isNotEmpty == true
              ? alloc.referenceNote!.trim()
              : 'Loan funds received from $lenderName',
        ),
      );
    }

    if (allocatedSum != totalAmount) {
      throw AccountingException(
        'Allocation total ($allocatedSum) must equal total loan amount ($totalAmount) exactly.',
      );
    }

    lines.add(
      LedgerLine.credit(
        ledgerAccountId: systemLedgers.payablesPersonal,
        amount: totalAmount,
        memo: 'Payable created: $lenderName',
      ),
    );

    return BalancedJournalEntry(
      id: entryId,
      entryType: JournalEntryType.debtBorrowed,
      entryDate: loanDate ?? DateTime.now().toUtc(),
      currencyCode: totalAmount.currencyCode,
      amount: totalAmount,
      lines: lines,
      description: 'Loan received from $lenderName',
      accountId: allocations.first.accountId,
      debtId: debtId,
      idempotencyKey: idempotencyKey,
    );
  }

  /// Multi-Account Split Debt Repayment / Collection:
  /// Allows repaying or collecting a debt across 1..N accounts in ONE atomic balanced journal entry.
  /// Rejects overpayment (sum of allocations > debt.remainingAmount) and currency mismatches.
  BalancedJournalEntry buildSplitDebtPaymentEntry({
    required String entryId,
    required DebtSnapshot debt,
    required List<AccountAllocationSpec> allocations,
    required SystemLedgerIds systemLedgers,
    DateTime? paymentDate,
    String counterpartyName = '',
    String? idempotencyKey,
  }) {
    if (debt.isSettledOrCancelled) {
      throw AccountingException('Cannot record payment on a settled or cancelled debt.');
    }
    if (allocations.isEmpty) {
      throw AccountingException('At least one payment account allocation is required.');
    }

    var totalPayment = Money.zero(currencyCode: debt.currencyCode);
    for (final alloc in allocations) {
      if (alloc.currencyCode != debt.currencyCode ||
          alloc.amount.currencyCode != debt.currencyCode) {
        throw CurrencyMismatchException(debt.currencyCode, alloc.currencyCode);
      }
      if (!alloc.amount.isPositive) {
        throw AccountingException('Each payment allocation amount must be strictly positive.');
      }
      totalPayment = totalPayment + alloc.amount;
    }

    if (totalPayment > debt.remainingAmount) {
      throw AccountingException(
        'Payment total ($totalPayment) exceeds remaining debt balance (${debt.remainingAmount}).',
      );
    }

    final lines = <LedgerLine>[];
    if (debt.direction == DebtDirection.iOwe) {
      lines.add(
        LedgerLine.debit(
          ledgerAccountId: systemLedgers.payablesPersonal,
          amount: totalPayment,
          memo: 'Debt repaid to $counterpartyName',
        ),
      );
      for (final alloc in allocations) {
        lines.add(
          LedgerLine.credit(
            ledgerAccountId: alloc.ledgerAccountId,
            amount: alloc.amount,
            memo: alloc.referenceNote?.trim().isNotEmpty == true
                ? alloc.referenceNote!.trim()
                : 'Paid from account',
          ),
        );
      }
    } else {
      for (final alloc in allocations) {
        lines.add(
          LedgerLine.debit(
            ledgerAccountId: alloc.ledgerAccountId,
            amount: alloc.amount,
            memo: alloc.referenceNote?.trim().isNotEmpty == true
                ? alloc.referenceNote!.trim()
                : 'Collected into account',
          ),
        );
      }
      lines.add(
        LedgerLine.credit(
          ledgerAccountId: systemLedgers.receivablesPersonal,
          amount: totalPayment,
          memo: 'Receivable reduced',
        ),
      );
    }

    return BalancedJournalEntry(
      id: entryId,
      entryType: debt.direction == DebtDirection.iOwe
          ? JournalEntryType.debtRepayment
          : JournalEntryType.debtCollection,
      entryDate: paymentDate ?? DateTime.now().toUtc(),
      currencyCode: debt.currencyCode,
      amount: totalPayment,
      lines: lines,
      description: debt.direction == DebtDirection.iOwe
          ? 'Debt repayment to $counterpartyName'
          : 'Debt collection from $counterpartyName',
      accountId: allocations.first.accountId,
      debtId: debt.id,
      idempotencyKey: idempotencyKey,
    );
  }

  /// Controlled Reversal: produces an equal-and-opposite mirror entry without mutating history.
  BalancedJournalEntry buildReversalEntry({
    required String reversalEntryId,
    required BalancedJournalEntry original,
    DateTime? reversalDate,
    String reason = 'User reversal',
  }) {
    if (original.status == JournalEntryStatus.reversed) {
      throw AccountingException('Journal entry has already been reversed.');
    }
    if (original.entryType == JournalEntryType.reversal) {
      throw AccountingException('Cannot reverse a reversal entry.');
    }

    return BalancedJournalEntry(
      id: reversalEntryId,
      entryType: JournalEntryType.reversal,
      entryDate: reversalDate ?? DateTime.now().toUtc(),
      currencyCode: original.currencyCode,
      amount: original.amount,
      feeAmount: original.feeAmount,
      lines: original.lines.map((l) => l.reversed()).toList(),
      description: 'Reversal ($reason): ${original.description}',
      accountId: original.accountId,
      counterpartyAccountId: original.counterpartyAccountId,
      categoryId: original.categoryId,
      debtId: original.debtId,
      reversedEntryId: original.id,
    );
  }

  /// Computes signed account balance directly from double-entry journal lines:
  ///   balance = SUM(debit - credit)
  /// Positive = available asset value; Negative = overdraft or credit card amount owed.
  Money calculateAccountBalance({
    required String ledgerAccountId,
    required String currencyCode,
    required Iterable<BalancedJournalEntry> entries,
  }) {
    Decimal running = Decimal.zero;
    for (final entry in entries) {
      for (final line in entry.lines) {
        if (line.ledgerAccountId == ledgerAccountId) {
          if (line.currencyCode != currencyCode) {
            throw CurrencyMismatchException(currencyCode, line.currencyCode);
          }
          running = (running + line.debit - line.credit).round(scale: 4);
        }
      }
    }
    return Money.fromDecimal(running, currencyCode: currencyCode);
  }

  /// Calculates remaining debt balance after applying a payment.
  Money calculateRemainingDebt({
    required Money currentRemaining,
    required Money payment,
  }) {
    if (payment > currentRemaining) {
      throw AccountingException('Payment exceeds remaining debt balance.');
    }
    return currentRemaining - payment;
  }

  /// Computes complete single-currency financial position:
  /// Total Assets, Total Liabilities, Net Worth, Period Income, Period Expenses, Net Cash Flow.
  /// Strictly isolates [currencyCode] — never combines different currencies without an exchange rate!
  FinancialPositionSummary calculateFinancialPosition({
    required String currencyCode,
    required Iterable<AccountSnapshot> accounts,
    required Iterable<DebtSnapshot> debts,
    required Iterable<BalancedJournalEntry> entries,
    required DateTime periodStart,
    required DateTime periodEnd,
  }) {
    final targetCur = currencyCode.trim().toUpperCase();
    var accountAssets = Money.zero(currencyCode: targetCur);
    var accountLiabilities = Money.zero(currencyCode: targetCur);

    for (final acc in accounts) {
      if (acc.isArchived || !acc.includeInNetWorth) continue;
      if (acc.currencyCode != targetCur) continue; // Strict currency isolation!
      if (acc.balance.isPositive) {
        accountAssets = accountAssets + acc.balance;
      } else if (acc.balance.isNegative) {
        accountLiabilities = accountLiabilities + acc.balance.abs();
      }
    }

    var owedToMe = Money.zero(currencyCode: targetCur);
    var iOwe = Money.zero(currencyCode: targetCur);
    for (final debt in debts) {
      if (debt.isSettledOrCancelled) continue;
      if (debt.currencyCode != targetCur) continue;
      if (debt.direction == DebtDirection.owedToMe) {
        owedToMe = owedToMe + debt.remainingAmount;
      } else {
        iOwe = iOwe + debt.remainingAmount;
      }
    }

    final totalAssets = accountAssets + owedToMe;
    final totalLiabilities = accountLiabilities + iOwe;
    final netWorth = totalAssets - totalLiabilities;

    var periodIncome = Money.zero(currencyCode: targetCur);
    var periodExpenses = Money.zero(currencyCode: targetCur);

    for (final entry in entries) {
      if (entry.status != JournalEntryStatus.posted) continue;
      if (entry.currencyCode != targetCur) continue;
      if (entry.entryDate.isBefore(periodStart) || !entry.entryDate.isBefore(periodEnd)) {
        continue;
      }

      if (entry.entryType == JournalEntryType.income) {
        periodIncome = periodIncome + entry.amount;
      } else if (entry.entryType == JournalEntryType.expense) {
        periodExpenses = periodExpenses + entry.amount;
      } else if (entry.entryType == JournalEntryType.transfer &&
          entry.feeAmount != null &&
          entry.feeAmount!.isPositive) {
        periodExpenses = periodExpenses + entry.feeAmount!;
      }
    }

    final netCashFlow = periodIncome - periodExpenses;

    return FinancialPositionSummary(
      currencyCode: targetCur,
      accountAssets: accountAssets,
      accountLiabilities: accountLiabilities,
      moneyOwedToMe: owedToMe,
      moneyIOwe: iOwe,
      totalAssets: totalAssets,
      totalLiabilities: totalLiabilities,
      netWorth: netWorth,
      periodIncome: periodIncome,
      periodExpenses: periodExpenses,
      netCashFlow: netCashFlow,
    );
  }
}
