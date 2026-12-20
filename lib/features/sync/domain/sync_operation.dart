import 'dart:convert';

enum SyncOpStatus {
  pending('pending'),
  syncing('syncing'),
  synced('synced'),
  failed('failed'),
  conflict('conflict');

  const SyncOpStatus(this.value);
  final String value;

  static SyncOpStatus fromValue(String v) {
    return SyncOpStatus.values.firstWhere(
      (s) => s.value == v,
      orElse: () => SyncOpStatus.pending,
    );
  }
}

enum SyncOpType {
  postIncome('post_income'),
  postExpense('post_expense'),
  postTransfer('post_transfer'),
  postAdjustment('post_adjustment'),
  editJournalEntry('edit_journal_entry'),
  reverseJournalEntry('reverse_journal_entry'),
  createDebt('create_debt'),
  createMultiAccountLoan('create_multi_account_loan'),
  addToDebt('add_to_debt'),
  recordDebtPayment('record_debt_payment'),
  recordSplitDebtPayment('record_split_debt_payment'),
  payCircleContribution('pay_circle_contribution'),
  receiveCirclePayout('receive_circle_payout'),
  createFinancialAccount('create_financial_account'),
  createSavingsCircle('create_savings_circle'),
  updateSavingsCircle('update_savings_circle'),
  tableInsert('__table_insert'),
  tableUpdate('__table_update'),
  tableDelete('__table_delete');

  const SyncOpType(this.rpcName);
  final String rpcName;

  static SyncOpType fromValue(String v) {
    return SyncOpType.values.firstWhere(
      (t) => t.rpcName == v,
      orElse: () => SyncOpType.postExpense,
    );
  }
}

class SyncOperation {
  const SyncOperation({
    required this.id,
    required this.userId,
    required this.idempotencyKey,
    required this.type,
    required this.payload,
    required this.status,
    required this.retryCount,
    required this.createdAt,
    required this.updatedAt,
    this.lastError,
  });

  final String id;
  final String userId;
  final String idempotencyKey;
  final SyncOpType type;
  final Map<String, dynamic> payload;
  final SyncOpStatus status;
  final int retryCount;
  final String? lastError;
  final DateTime createdAt;
  final DateTime updatedAt;

  SyncOperation copyWith({
    SyncOpStatus? status,
    int? retryCount,
    String? lastError,
    DateTime? updatedAt,
  }) {
    return SyncOperation(
      id: id,
      userId: userId,
      idempotencyKey: idempotencyKey,
      type: type,
      payload: payload,
      status: status ?? this.status,
      retryCount: retryCount ?? this.retryCount,
      lastError: lastError ?? this.lastError,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toDbMap() {
    return {
      'id': id,
      'user_id': userId,
      'idempotency_key': idempotencyKey,
      'op_type': type.rpcName,
      'payload_json': jsonEncode(payload),
      'status': status.value,
      'retry_count': retryCount,
      'last_error': lastError,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory SyncOperation.fromDbMap(Map<String, dynamic> map) {
    return SyncOperation(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      idempotencyKey: map['idempotency_key'] as String,
      type: SyncOpType.fromValue(map['op_type'] as String),
      payload: jsonDecode(map['payload_json'] as String) as Map<String, dynamic>,
      status: SyncOpStatus.fromValue(map['status'] as String),
      retryCount: (map['retry_count'] as num?)?.toInt() ?? 0,
      lastError: map['last_error'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }
}
