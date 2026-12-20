import 'package:decimal/decimal.dart';
import 'money.dart';

enum LedgerAccountClass {
  asset,
  liability,
  equity,
  income,
  expense;

  NormalBalance get normalBalance {
    switch (this) {
      case LedgerAccountClass.asset:
      case LedgerAccountClass.expense:
        return NormalBalance.debit;
      case LedgerAccountClass.liability:
      case LedgerAccountClass.equity:
      case LedgerAccountClass.income:
        return NormalBalance.credit;
    }
  }
}

enum NormalBalance { debit, credit }

enum JournalEntryType {
  openingBalance('opening_balance'),
  income('income'),
  expense('expense'),
  transfer('transfer'),
  adjustment('adjustment'),
  debtLent('debt_lent'),
  debtBorrowed('debt_borrowed'),
  debtRepayment('debt_repayment'),
  debtCollection('debt_collection'),
  circleContribution('circle_contribution'),
  circlePayout('circle_payout'),
  reversal('reversal');

  const JournalEntryType(this.dbValue);
  final String dbValue;

  static JournalEntryType fromDb(String value) {
    return JournalEntryType.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => JournalEntryType.adjustment,
    );
  }
}

enum JournalEntryStatus {
  posted('posted'),
  reversed('reversed');

  const JournalEntryStatus(this.dbValue);
  final String dbValue;

  static JournalEntryStatus fromDb(String value) {
    return value == 'reversed' ? JournalEntryStatus.reversed : JournalEntryStatus.posted;
  }
}

enum AdjustmentDirection { increase, decrease }

enum DebtDirection {
  iOwe('i_owe'),
  owedToMe('owed_to_me');

  const DebtDirection(this.dbValue);
  final String dbValue;

  static DebtDirection fromDb(String value) =>
      value == 'owed_to_me' ? DebtDirection.owedToMe : DebtDirection.iOwe;
}

class AccountingException implements Exception {
  AccountingException(this.message);
  final String message;

  @override
  String toString() => 'AccountingException: $message';
}

/// Immutable single debit OR credit leg of a double-entry journal entry.
class LedgerLine {
  LedgerLine({
    required this.ledgerAccountId,
    required this.debit,
    required this.credit,
    required this.currencyCode,
    this.memo = '',
  }) {
    if (debit < Decimal.zero || credit < Decimal.zero) {
      throw AccountingException('Debit and credit must be non-negative.');
    }
    final isDebitLeg = debit > Decimal.zero && credit == Decimal.zero;
    final isCreditLeg = credit > Decimal.zero && debit == Decimal.zero;
    if (!isDebitLeg && !isCreditLeg) {
      throw AccountingException('Each journal line must have strictly positive debit OR credit, not both or zero.');
    }
  }

  factory LedgerLine.debit({
    required String ledgerAccountId,
    required Money amount,
    String memo = '',
  }) {
    if (!amount.isPositive) {
      throw AccountingException('Debit line amount must be strictly positive.');
    }
    return LedgerLine(
      ledgerAccountId: ledgerAccountId,
      debit: amount.amount,
      credit: Decimal.zero,
      currencyCode: amount.currencyCode,
      memo: memo,
    );
  }

  factory LedgerLine.credit({
    required String ledgerAccountId,
    required Money amount,
    String memo = '',
  }) {
    if (!amount.isPositive) {
      throw AccountingException('Credit line amount must be strictly positive.');
    }
    return LedgerLine(
      ledgerAccountId: ledgerAccountId,
      debit: Decimal.zero,
      credit: amount.amount,
      currencyCode: amount.currencyCode,
      memo: memo,
    );
  }

  final String ledgerAccountId;
  final Decimal debit;
  final Decimal credit;
  final String currencyCode;
  final String memo;

  /// Creates the exact mirror line (debit <-> credit) for controlled reversals.
  LedgerLine reversed({String? memoPrefix}) {
    return LedgerLine(
      ledgerAccountId: ledgerAccountId,
      debit: credit,
      credit: debit,
      currencyCode: currencyCode,
      memo: '${memoPrefix ?? 'Reversal: '}$memo',
    );
  }
}

/// A validated, balanced double-entry journal entry.
class BalancedJournalEntry {
  BalancedJournalEntry({
    required this.id,
    required this.entryType,
    required this.entryDate,
    required this.currencyCode,
    required this.amount,
    required this.lines,
    this.feeAmount,
    this.status = JournalEntryStatus.posted,
    this.description = '',
    this.accountId,
    this.counterpartyAccountId,
    this.categoryId,
    this.debtId,
    this.reversedEntryId,
    this.idempotencyKey,
  }) {
    validate();
  }

  final String id;
  final JournalEntryType entryType;
  final JournalEntryStatus status;
  final DateTime entryDate;
  final String currencyCode;
  final Money amount;
  final Money? feeAmount;
  final List<LedgerLine> lines;
  final String description;
  final String? accountId;
  final String? counterpartyAccountId;
  final String? categoryId;
  final String? debtId;
  final String? reversedEntryId;
  final String? idempotencyKey;

  Decimal get totalDebits =>
      lines.fold(Decimal.zero, (acc, line) => (acc + line.debit).round(scale: 4));

  Decimal get totalCredits =>
      lines.fold(Decimal.zero, (acc, line) => (acc + line.credit).round(scale: 4));

  bool get isBalanced => lines.length >= 2 && totalDebits == totalCredits && totalDebits > Decimal.zero;

  void validate() {
    if (lines.length < 2) {
      throw AccountingException('A journal entry must contain at least 2 lines.');
    }
    for (final line in lines) {
      if (line.currencyCode != currencyCode) {
        throw CurrencyMismatchException(currencyCode, line.currencyCode);
      }
    }
    if (totalDebits != totalCredits) {
      throw AccountingException(
        'Double-entry imbalance: totalDebits=$totalDebits != totalCredits=$totalCredits',
      );
    }
    if (totalDebits <= Decimal.zero) {
      throw AccountingException('Journal entry total must be strictly positive.');
    }
  }
}

class AccountSnapshot {
  const AccountSnapshot({
    required this.id,
    required this.ledgerAccountId,
    required this.currencyCode,
    required this.isLiability,
    required this.balance,
    this.includeInNetWorth = true,
    this.isArchived = false,
  });

  final String id;
  final String ledgerAccountId;
  final String currencyCode;
  final bool isLiability;
  final Money balance;
  final bool includeInNetWorth;
  final bool isArchived;
}

class DebtSnapshot {
  const DebtSnapshot({
    required this.id,
    required this.direction,
    required this.originalAmount,
    required this.remainingAmount,
    required this.currencyCode,
    required this.isSettledOrCancelled,
  });

  final String id;
  final DebtDirection direction;
  final Money originalAmount;
  final Money remainingAmount;
  final String currencyCode;
  final bool isSettledOrCancelled;
}

class FinancialPositionSummary {
  const FinancialPositionSummary({
    required this.currencyCode,
    required this.accountAssets,
    required this.accountLiabilities,
    required this.moneyOwedToMe,
    required this.moneyIOwe,
    required this.totalAssets,
    required this.totalLiabilities,
    required this.netWorth,
    required this.periodIncome,
    required this.periodExpenses,
    required this.netCashFlow,
  });

  final String currencyCode;
  final Money accountAssets;
  final Money accountLiabilities;
  final Money moneyOwedToMe;
  final Money moneyIOwe;
  final Money totalAssets;
  final Money totalLiabilities;
  final Money netWorth;
  final Money periodIncome;
  final Money periodExpenses;
  final Money netCashFlow;
}
