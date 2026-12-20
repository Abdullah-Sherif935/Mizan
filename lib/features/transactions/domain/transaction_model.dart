import '../../../domain/financial_engine/ledger_models.dart';
import '../../../domain/financial_engine/money.dart';

class JournalLineRecord {
  const JournalLineRecord({
    required this.id,
    required this.ledgerAccountId,
    required this.ledgerAccountName,
    required this.debit,
    required this.credit,
    required this.currencyCode,
    this.lineMemo,
  });

  final String id;
  final String ledgerAccountId;
  final String ledgerAccountName;
  final Money debit;
  final Money credit;
  final String currencyCode;
  final String? lineMemo;

  factory JournalLineRecord.fromMap(Map<String, dynamic> map) {
    final cur = (map['currency_code'] as String?) ?? 'EGP';
    final ledgerObj = map['ledger_accounts'] as Map<String, dynamic>?;
    return JournalLineRecord(
      id: map['id'] as String,
      ledgerAccountId: map['ledger_account_id'] as String,
      ledgerAccountName: (ledgerObj?['name'] as String?) ?? 'Ledger Account',
      debit: Money.fromDynamic(map['debit'], currencyCode: cur),
      credit: Money.fromDynamic(map['credit'], currencyCode: cur),
      currencyCode: cur,
      lineMemo: map['line_memo'] as String?,
    );
  }
}

class AttachmentRecord {
  const AttachmentRecord({
    required this.id,
    required this.journalEntryId,
    required this.storagePath,
    required this.fileName,
    required this.mimeType,
    required this.fileSizeBytes,
  });

  final String id;
  final String journalEntryId;
  final String storagePath;
  final String fileName;
  final String mimeType;
  final int fileSizeBytes;

  factory AttachmentRecord.fromMap(Map<String, dynamic> map) {
    return AttachmentRecord(
      id: map['id'] as String,
      journalEntryId: map['journal_entry_id'] as String,
      storagePath: map['storage_path'] as String,
      fileName: map['file_name'] as String,
      mimeType: map['mime_type'] as String,
      fileSizeBytes: (map['file_size_bytes'] as num).toInt(),
    );
  }
}

class TransactionRecord {
  const TransactionRecord({
    required this.id,
    required this.userId,
    required this.entryType,
    required this.status,
    required this.entryDate,
    required this.currencyCode,
    required this.amount,
    required this.feeAmount,
    required this.description,
    this.notes,
    this.accountId,
    this.accountName,
    this.counterpartyAccountId,
    this.counterpartyAccountName,
    this.categoryId,
    this.categoryName,
    this.categoryNameAr,
    this.categoryColorHex,
    this.debtId,
    this.projectId,
    this.projectName,
    this.projectColorHex,
    this.projectIcon,
    this.reversedEntryId,
    this.isPendingLocal = false,
  });

  final String id;
  final String userId;
  final JournalEntryType entryType;
  final JournalEntryStatus status;
  final DateTime entryDate;
  final String currencyCode;
  final Money amount;
  final Money feeAmount;
  final String description;
  final String? notes;
  final String? accountId;
  final String? accountName;
  final String? counterpartyAccountId;
  final String? counterpartyAccountName;
  final String? categoryId;
  final String? categoryName;
  final String? categoryNameAr;
  final String? categoryColorHex;
  final String? debtId;
  final String? projectId;
  final String? projectName;
  final String? projectColorHex;
  final String? projectIcon;
  final String? reversedEntryId;
  final bool isPendingLocal;

  bool get isReversed => status == JournalEntryStatus.reversed;

  factory TransactionRecord.fromMap(Map<String, dynamic> map) {
    final cur = (map['currency_code'] as String?) ?? 'EGP';
    final acc = map['primary_account'] as Map<String, dynamic>?;
    final counterAcc = map['counterparty_account'] as Map<String, dynamic>?;
    final cat = map['categories'] as Map<String, dynamic>?;
    final proj = map['projects'] as Map<String, dynamic>?;
    return TransactionRecord(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      entryType: JournalEntryType.fromDb(map['entry_type'] as String),
      status: JournalEntryStatus.fromDb(map['status'] as String),
      entryDate: DateTime.parse(map['entry_date'] as String),
      currencyCode: cur,
      amount: Money.fromDynamic(map['amount'], currencyCode: cur),
      feeAmount: Money.fromDynamic(map['fee_amount'], currencyCode: cur),
      description: (map['description'] as String?) ?? '',
      notes: map['notes'] as String?,
      accountId: map['account_id'] as String?,
      accountName: acc?['name'] as String?,
      counterpartyAccountId: map['counterparty_account_id'] as String?,
      counterpartyAccountName: counterAcc?['name'] as String?,
      categoryId: map['category_id'] as String?,
      categoryName: cat?['name'] as String?,
      categoryNameAr: cat?['name_ar'] as String?,
      categoryColorHex: cat?['color_hex'] as String?,
      debtId: map['debt_id'] as String?,
      projectId: map['project_id'] as String?,
      projectName: proj?['name'] as String?,
      projectColorHex: proj?['color_hex'] as String?,
      projectIcon: proj?['icon'] as String?,
      reversedEntryId: map['reversed_entry_id'] as String?,
    );
  }
}

enum TransactionSortOrder {
  dateDesc,
  dateAsc,
  amountDesc,
  amountAsc,
}

class TransactionFilter {
  const TransactionFilter({
    this.year,
    this.month,
    this.startDate,
    this.endDate,
    this.accountId,
    this.entryType,
    this.categoryId,
    this.projectId,
    this.withoutProjectOnly = false,
    this.minAmount,
    this.maxAmount,
    this.searchQuery = '',
    this.sortOrder = TransactionSortOrder.dateDesc,
    this.includeReversed = false,
  });

  final int? year;
  final int? month;
  final DateTime? startDate;
  final DateTime? endDate;
  final String? accountId;
  final JournalEntryType? entryType;
  final String? categoryId;
  final String? projectId;
  final bool withoutProjectOnly;
  final String? minAmount;
  final String? maxAmount;
  final String searchQuery;
  final TransactionSortOrder sortOrder;
  final bool includeReversed;

  DateTime? get effectiveStart {
    if (startDate != null) return DateTime.utc(startDate!.year, startDate!.month, startDate!.day);
    if (year != null && month != null) return DateTime.utc(year!, month!, 1);
    if (year != null) return DateTime.utc(year!, 1, 1);
    return null;
  }

  DateTime? get effectiveEndExclusive {
    if (endDate != null) {
      return DateTime.utc(endDate!.year, endDate!.month, endDate!.day + 1);
    }
    if (year != null && month != null) return DateTime.utc(year!, month! + 1, 1);
    if (year != null) return DateTime.utc(year! + 1, 1, 1);
    return null;
  }

  TransactionFilter copyWith({
    int? year,
    int? month,
    DateTime? startDate,
    DateTime? endDate,
    String? accountId,
    JournalEntryType? entryType,
    String? categoryId,
    String? projectId,
    bool? withoutProjectOnly,
    String? minAmount,
    String? maxAmount,
    String? searchQuery,
    TransactionSortOrder? sortOrder,
    bool? includeReversed,
    bool clearYear = false,
    bool clearMonth = false,
    bool clearRange = false,
    bool clearAccount = false,
    bool clearType = false,
    bool clearCategory = false,
    bool clearProject = false,
    bool clearAmounts = false,
  }) {
    return TransactionFilter(
      year: clearYear ? null : (year ?? this.year),
      month: clearMonth ? null : (month ?? this.month),
      startDate: clearRange ? null : (startDate ?? this.startDate),
      endDate: clearRange ? null : (endDate ?? this.endDate),
      accountId: clearAccount ? null : (accountId ?? this.accountId),
      entryType: clearType ? null : (entryType ?? this.entryType),
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
      projectId: (clearProject || (withoutProjectOnly == true)) ? null : (projectId ?? this.projectId),
      withoutProjectOnly: clearProject
          ? false
          : (projectId != null ? false : (withoutProjectOnly ?? this.withoutProjectOnly)),
      minAmount: clearAmounts ? null : (minAmount ?? this.minAmount),
      maxAmount: clearAmounts ? null : (maxAmount ?? this.maxAmount),
      searchQuery: searchQuery ?? this.searchQuery,
      sortOrder: sortOrder ?? this.sortOrder,
      includeReversed: includeReversed ?? this.includeReversed,
    );
  }
}

/// Exact database-backed income & expense totals for the currently active transaction filter.
class FilteredTransactionTotals {
  const FilteredTransactionTotals({
    required this.totalIncome,
    required this.totalExpenses,
    required this.matchingCount,
  });

  final Money totalIncome;
  final Money totalExpenses;
  final int matchingCount;

  factory FilteredTransactionTotals.zero({String currencyCode = 'EGP'}) =>
      FilteredTransactionTotals(
        totalIncome: Money.zero(currencyCode: currencyCode),
        totalExpenses: Money.zero(currencyCode: currencyCode),
        matchingCount: 0,
      );
}
