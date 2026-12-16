import '../../../domain/financial_engine/money.dart';

enum FinancialAccountType {
  cash('cash'),
  bank('bank'),
  wallet('wallet'),
  savings('savings'),
  creditCard('credit_card'),
  custom('custom');

  const FinancialAccountType(this.dbValue);
  final String dbValue;

  static FinancialAccountType fromDb(String value) {
    return FinancialAccountType.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => FinancialAccountType.custom,
    );
  }
}

class FinancialAccount {
  const FinancialAccount({
    required this.id,
    required this.userId,
    required this.ledgerAccountId,
    required this.name,
    required this.type,
    required this.isLiability,
    required this.currencyCode,
    required this.openingBalance,
    required this.balance,
    required this.amountOwed,
    required this.icon,
    required this.colorHex,
    required this.includeInNetWorth,
    required this.isArchived,
    required this.sortOrder,
    required this.createdAt,
    this.creditLimit,
    this.institutionName,
    this.notes,
  });

  final String id;
  final String userId;
  final String ledgerAccountId;
  final String name;
  final FinancialAccountType type;
  final bool isLiability;
  final String currencyCode;
  final Money openingBalance;

  /// Signed economic balance from double-entry ledger: SUM(debit - credit).
  /// Positive = available asset value; Negative = overdraft or credit card amount owed.
  final Money balance;

  /// For credit/liability accounts: SUM(credit - debit).
  final Money amountOwed;
  final Money? creditLimit;
  final String? institutionName;
  final String icon;
  final String colorHex;
  final String? notes;
  final bool includeInNetWorth;
  final bool isArchived;
  final int sortOrder;
  final DateTime createdAt;

  Money? get availableCredit {
    if (!isLiability || creditLimit == null) return null;
    final owed = amountOwed.isPositive ? amountOwed : Money.zero(currencyCode: currencyCode);
    return creditLimit! - owed;
  }

  factory FinancialAccount.fromMap(Map<String, dynamic> map) {
    final cur = (map['currency_code'] as String?) ?? 'EGP';
    return FinancialAccount(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      ledgerAccountId: map['ledger_account_id'] as String,
      name: map['name'] as String,
      type: FinancialAccountType.fromDb(map['account_type'] as String),
      isLiability: (map['is_liability'] as bool?) ?? false,
      currencyCode: cur,
      openingBalance: Money.fromDynamic(map['opening_balance'], currencyCode: cur),
      balance: Money.fromDynamic(map['balance'], currencyCode: cur),
      amountOwed: Money.fromDynamic(map['amount_owed'], currencyCode: cur),
      creditLimit: map['credit_limit'] != null
          ? Money.fromDynamic(map['credit_limit'], currencyCode: cur)
          : null,
      institutionName: map['institution_name'] as String?,
      icon: (map['icon'] as String?) ?? 'account_balance_wallet',
      colorHex: (map['color_hex'] as String?) ?? '#0F766E',
      notes: map['notes'] as String?,
      includeInNetWorth: (map['include_in_net_worth'] as bool?) ?? true,
      isArchived: (map['is_archived'] as bool?) ?? false,
      sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}
