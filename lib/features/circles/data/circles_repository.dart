import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/config/supabase_client.dart';
import '../../../domain/financial_engine/money.dart';
import '../../accounts/domain/account_model.dart';
import '../../auth/data/auth_repository.dart';
import '../../sync/data/local_database.dart';
import '../../sync/data/offline_cache_helper.dart';
import '../../sync/data/offline_overlay.dart';
import '../../sync/data/sync_engine.dart';
import '../../sync/domain/sync_operation.dart';

enum SavingsCircleStatus {
  active('active'),
  completed('completed'),
  cancelled('cancelled');

  const SavingsCircleStatus(this.dbValue);
  final String dbValue;

  static SavingsCircleStatus fromDb(String? v) {
    return SavingsCircleStatus.values.firstWhere(
      (s) => s.dbValue == v,
      orElse: () => SavingsCircleStatus.active,
    );
  }
}

class CirclePayoutTurn {
  const CirclePayoutTurn({
    required this.id,
    required this.monthNumber,
    required this.expectedAmount,
    required this.receivedAmount,
    required this.isReceived,
    this.receivedAt,
    this.journalEntryId,
    this.notes,
  });

  final String id;
  final int monthNumber;
  final Money expectedAmount;
  final Money receivedAmount;
  final bool isReceived;
  final DateTime? receivedAt;
  final String? journalEntryId;
  final String? notes;

  factory CirclePayoutTurn.fromMap(Map<String, dynamic> map, String currency) {
    return CirclePayoutTurn(
      id: map['id'] as String,
      monthNumber: (map['month_number'] as num).toInt(),
      expectedAmount: Money.fromDynamic(map['expected_amount'], currencyCode: currency),
      receivedAmount: Money.fromDynamic(map['received_amount'], currencyCode: currency),
      isReceived: (map['is_received'] as bool?) ?? false,
      receivedAt: map['received_at'] != null
          ? DateTime.tryParse(map['received_at'].toString())
          : null,
      journalEntryId: map['journal_entry_id'] as String?,
      notes: map['notes'] as String?,
    );
  }
}

class CircleContributionRecord {
  const CircleContributionRecord({
    required this.id,
    required this.monthNumber,
    required this.accountId,
    required this.amount,
    required this.paidAt,
    this.accountName,
    this.journalEntryId,
    this.notes,
  });

  final String id;
  final int monthNumber;
  final String accountId;
  final String? accountName;
  final Money amount;
  final DateTime paidAt;
  final String? journalEntryId;
  final String? notes;

  factory CircleContributionRecord.fromMap(Map<String, dynamic> map, String currency) {
    return CircleContributionRecord(
      id: map['id'] as String,
      monthNumber: (map['month_number'] as num).toInt(),
      accountId: map['account_id'] as String,
      accountName: map['account_name'] as String?,
      amount: Money.fromDynamic(map['amount'], currencyCode: currency),
      paidAt: DateTime.tryParse((map['paid_at'] ?? '').toString()) ?? DateTime.now(),
      journalEntryId: map['journal_entry_id'] as String?,
      notes: map['notes'] as String?,
    );
  }
}

class CirclePayoutInput {
  const CirclePayoutInput({
    required this.monthNumber,
    required this.expectedAmount,
    this.notes,
    this.isReceived = false,
  });

  final int monthNumber;
  final Money expectedAmount;
  final String? notes;
  final bool isReceived;

  Map<String, dynamic> toRpcMap() => {
        'month_number': monthNumber,
        'expected_amount': expectedAmount.toDbString(),
        'is_received': isReceived,
        if (notes != null && notes!.trim().isNotEmpty) 'notes': notes!.trim(),
      };
}

class CirclePayoutAllocation {
  const CirclePayoutAllocation({
    required this.accountId,
    required this.amount,
  });

  final String accountId;
  final Money amount;

  Map<String, dynamic> toRpcMap() => {
        'account_id': accountId,
        'amount': amount.toDbString(),
      };
}

class SavingsCircleSummary {
  const SavingsCircleSummary({
    required this.id,
    required this.name,
    required this.currencyCode,
    required this.monthlyAmount,
    required this.totalMonths,
    required this.startDate,
    required this.paymentDay,
    required this.reminderDaysBefore,
    required this.status,
    required this.colorHex,
    required this.totalPaid,
    required this.paidCount,
    required this.totalReceived,
    required this.totalExpectedPayout,
    required this.netPosition,
    required this.payouts,
    required this.contributions,
    required this.createdAt,
    this.organizerName,
    this.notes,
    this.ledgerAccountId,
  });

  final String id;
  final String name;
  final String? organizerName;
  final String currencyCode;
  final Money monthlyAmount;
  final int totalMonths;
  final DateTime startDate;
  final int paymentDay;
  final int reminderDaysBefore;
  final SavingsCircleStatus status;
  final String colorHex;
  final String? notes;
  final String? ledgerAccountId;
  final Money totalPaid;
  final int paidCount;
  final Money totalReceived;
  final Money totalExpectedPayout;

  /// `totalPaid - totalReceived`:
  /// - `> 0`: Money owed TO me by the Gam'eya (asset / receivable).
  /// - `< 0`: Money I OWE back to the Gam'eya (liability / payable).
  /// - `== 0`: Balanced / settled.
  final Money netPosition;

  final List<CirclePayoutTurn> payouts;
  final List<CircleContributionRecord> contributions;
  final DateTime createdAt;

  Money get totalCommitment =>
      Money.fromDecimal(monthlyAmount.amount * Decimal.fromInt(totalMonths), currencyCode: currencyCode);

  Set<int> get paidMonths => contributions.map((c) => c.monthNumber).toSet();

  int get remainingMonths => (totalMonths - paidMonths.length).clamp(0, totalMonths);

  int get nextUnpaidMonth {
    final paid = paidMonths;
    for (int m = 1; m <= totalMonths; m++) {
      if (!paid.contains(m)) return m;
    }
    return totalMonths;
  }

  /// Exact calendar date for installment [monthNumber] (1-based), clamping [paymentDay]
  /// cleanly to the target month's last day (e.g., day 31 in Feb -> Feb 28/29).
  DateTime dueDateForMonth(int monthNumber) {
    final rawMonth = startDate.month + (monthNumber - 1);
    final year = startDate.year + ((rawMonth - 1) ~/ 12);
    final month = ((rawMonth - 1) % 12) + 1;
    final lastDayOfMonth = DateTime(year, month + 1, 0).day;
    final day = paymentDay.clamp(1, lastDayOfMonth);
    return DateTime(year, month, day);
  }

  DateTime? get nextDueDate {
    if (status != SavingsCircleStatus.active) return null;
    if (paidMonths.length >= totalMonths) return null;
    return dueDateForMonth(nextUnpaidMonth);
  }

  List<CirclePayoutTurn> get pendingPayouts =>
      payouts.where((p) => !p.isReceived).toList();

  double get progressRatio =>
      totalMonths <= 0 ? 0 : (paidMonths.length / totalMonths).clamp(0.0, 1.0);

  factory SavingsCircleSummary.fromMap(Map<String, dynamic> map) {
    final cur = (map['currency_code'] as String?) ?? 'EGP';
    final rawPayouts = (map['payouts'] as List?) ?? const [];
    final rawContribs = (map['contributions'] as List?) ?? const [];
    return SavingsCircleSummary(
      id: map['id'] as String,
      name: (map['name'] as String?) ?? '',
      organizerName: map['organizer_name'] as String?,
      currencyCode: cur,
      monthlyAmount: Money.fromDynamic(map['monthly_amount'], currencyCode: cur),
      totalMonths: (map['total_months'] as num?)?.toInt() ?? 10,
      startDate: DateTime.tryParse((map['start_date'] ?? '').toString()) ?? DateTime.now(),
      paymentDay: ((map['payment_day'] as num?)?.toInt() ?? 1).clamp(1, 31),
      reminderDaysBefore: ((map['reminder_days_before'] as num?)?.toInt() ?? 1).clamp(0, 14),
      status: SavingsCircleStatus.fromDb(map['status'] as String?),
      colorHex: (map['color_hex'] as String?) ?? '#0F766E',
      notes: map['notes'] as String?,
      ledgerAccountId: map['ledger_account_id'] as String?,
      totalPaid: Money.fromDynamic(map['total_paid'], currencyCode: cur),
      paidCount: (map['paid_count'] as num?)?.toInt() ?? 0,
      totalReceived: Money.fromDynamic(map['total_received'], currencyCode: cur),
      totalExpectedPayout: Money.fromDynamic(map['total_expected_payout'], currencyCode: cur),
      netPosition: Money.fromDynamic(map['net_position'], currencyCode: cur),
      payouts: rawPayouts
          .whereType<Map>()
          .map((m) => CirclePayoutTurn.fromMap(Map<String, dynamic>.from(m), cur))
          .toList(),
      contributions: rawContribs
          .whereType<Map>()
          .map((m) => CircleContributionRecord.fromMap(Map<String, dynamic>.from(m), cur))
          .toList(),
      createdAt: DateTime.tryParse((map['created_at'] ?? '').toString()) ?? DateTime.now(),
    );
  }
}

class CirclesRepository {
  CirclesRepository(
    this._client,
    this._syncEngine,
    this._localDb, {
    this.isOnlineCheck,
  });

  final SupabaseClient _client;
  final SyncEngine _syncEngine;
  final LocalDatabase _localDb;
  final bool Function()? isOnlineCheck;
  static const _uuid = Uuid();

  bool get _isOnline => isOnlineCheck?.call() ?? true;

  String get _uid {
    final u = _client.auth.currentUser;
    if (u == null) throw StateError('Authentication required');
    return u.id;
  }

  Future<List<SavingsCircleSummary>> fetchCircles() async {
    final uid = _client.auth.currentUser?.id;
    final base = await OfflineCacheHelper.fetchWithCache<List<SavingsCircleSummary>>(
      localDb: _localDb,
      cacheKey: 'circles_${uid ?? 'anon'}',
      isOnline: _isOnline,
      fetchRemote: () async {
        final res = await _client.rpc('get_savings_circles_summary');
        if (res is List) {
          return res.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return <Map<String, dynamic>>[];
      },
      parse: (raw) => (raw as List)
          .whereType<Map>()
          .map((m) => SavingsCircleSummary.fromMap(Map<String, dynamic>.from(m)))
          .toList(),
      emptyFallback: () => const [],
    );

    if (uid == null) return base;
    final pending = await _localDb.getOperations(
      uid,
      statuses: OfflineOverlay.activePendingStatuses,
    );
    if (pending.isEmpty) return base;

    final rawAcc = await _localDb.readCache('accounts_${uid}_false');
    final accounts = rawAcc is List
        ? rawAcc.cast<Map<String, dynamic>>().map(FinancialAccount.fromMap).toList()
        : const <FinancialAccount>[];
    return OfflineOverlay.applyToCircles(base, pending, accounts: accounts);
  }

  Future<String> createCircle({
    required String name,
    required Money monthlyAmount,
    required int totalMonths,
    required DateTime startDate,
    required int paymentDay,
    required int reminderDaysBefore,
    required List<CirclePayoutInput> payouts,
    String? organizerName,
    String colorHex = '#0F766E',
    String? notes,
  }) async {
    final uid = _uid;
    final circleId = _uuid.v4();
    final startStr = startDate.toIso8601String().split('T').first;
    final payoutMaps = payouts.map((p) {
      final pid = _uuid.v4();
      return {
        'id': pid,
        ...p.toRpcMap(),
      };
    }).toList();

    final op = await _syncEngine.enqueueAndTrySync(
      userId: uid,
      type: SyncOpType.createSavingsCircle,
      rpcParams: {
        'p_circle_id': circleId,
        'p_name': name.trim(),
        'p_monthly_amount': monthlyAmount.toDbString(),
        'p_total_months': totalMonths,
        'p_start_date': startStr,
        'p_payment_day': paymentDay.clamp(1, 31),
        'p_reminder_days_before': reminderDaysBefore.clamp(0, 14),
        'p_currency_code': monthlyAmount.currencyCode,
        'p_organizer_name': organizerName?.trim(),
        'p_color_hex': colorHex,
        'p_notes': notes?.trim(),
        'p_payouts': payoutMaps,
      },
    );
    if (op.status == SyncOpStatus.conflict) {
      await _syncEngine.discardConflict(op.id);
      throw Exception(op.lastError ?? 'Failed to create savings circle');
    }

    final totalExpected = payouts.fold(
      Money.zero(currencyCode: monthlyAmount.currencyCode),
      (acc, p) => acc + p.expectedAmount,
    );
    final localCircle = <String, dynamic>{
      'id': circleId,
      'name': name.trim(),
      'organizer_name': organizerName?.trim().isEmpty == true ? null : organizerName?.trim(),
      'currency_code': monthlyAmount.currencyCode,
      'monthly_amount': monthlyAmount.toDbString(),
      'total_months': totalMonths,
      'start_date': startStr,
      'payment_day': paymentDay.clamp(1, 31),
      'reminder_days_before': reminderDaysBefore.clamp(0, 14),
      'status': 'active',
      'color_hex': colorHex,
      'notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
      'ledger_account_id': 'pending_circle_ledger_$circleId',
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'total_paid': '0.0000',
      'paid_count': 0,
      'total_received': '0.0000',
      'total_expected_payout': totalExpected.toDbString(),
      'net_position': '0.0000',
      'payouts': payoutMaps
          .map((m) => {
                'id': m['id'],
                'month_number': m['month_number'],
                'expected_amount': m['expected_amount'],
                'received_amount': '0.0000',
                'received_at': null,
                'journal_entry_id': null,
                'is_received': false,
                'notes': m['notes'],
              })
          .toList(),
      'contributions': const <Map<String, dynamic>>[],
    };

    await OfflineCacheHelper.mutateCachedList(
      localDb: _localDb,
      cacheKey: 'circles_$uid',
      transform: (curList) => [localCircle, ...curList.where((r) => r['id'] != circleId)],
    );
    return circleId;
  }

  Future<void> updateCircle({
    required String circleId,
    required String name,
    required Money monthlyAmount,
    required int totalMonths,
    required DateTime startDate,
    required int paymentDay,
    required int reminderDaysBefore,
    String? organizerName,
    String colorHex = '#0F766E',
    String? notes,
    SavingsCircleStatus? status,
    List<CirclePayoutInput>? payouts,
  }) async {
    final uid = _uid;
    final startStr = startDate.toIso8601String().split('T').first;
    final payoutMaps = payouts?.map((p) => p.toRpcMap()).toList();

    final op = await _syncEngine.enqueueAndTrySync(
      userId: uid,
      type: SyncOpType.updateSavingsCircle,
      rpcParams: {
        'p_circle_id': circleId,
        'p_name': name.trim(),
        'p_monthly_amount': monthlyAmount.toDbString(),
        'p_total_months': totalMonths,
        'p_start_date': startStr,
        'p_payment_day': paymentDay.clamp(1, 31),
        'p_reminder_days_before': reminderDaysBefore.clamp(0, 14),
        'p_organizer_name': organizerName?.trim(),
        'p_color_hex': colorHex,
        'p_notes': notes?.trim(),
        'p_status': status?.dbValue,
        'p_payouts': payoutMaps,
      },
    );
    if (op.status == SyncOpStatus.conflict) {
      await _syncEngine.discardConflict(op.id);
      throw Exception(op.lastError ?? 'Failed to update savings circle');
    }

    await OfflineCacheHelper.mutateCachedList(
      localDb: _localDb,
      cacheKey: 'circles_$uid',
      transform: (curList) => curList.map((r) {
        if (r['id'] != circleId) return r;
        final existingPayouts = (r['payouts'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        List<Map<String, dynamic>> nextPayouts = existingPayouts;
        if (payouts != null) {
          final received = existingPayouts.where((p) => p['is_received'] == true).toList();
          final newUnreceived = payouts
              .where((p) => !p.isReceived)
              .map((p) => {
                    'id': _uuid.v4(),
                    'month_number': p.monthNumber,
                    'expected_amount': p.expectedAmount.toDbString(),
                    'received_amount': '0.0000',
                    'received_at': null,
                    'journal_entry_id': null,
                    'is_received': false,
                    'notes': p.notes,
                  })
              .toList();
          nextPayouts = [...received, ...newUnreceived]
            ..sort((a, b) =>
                ((a['month_number'] as num?) ?? 0).compareTo((b['month_number'] as num?) ?? 0));
        }
        return {
          ...r,
          'name': name.trim(),
          'organizer_name': organizerName?.trim().isEmpty == true ? null : organizerName?.trim(),
          'monthly_amount': monthlyAmount.toDbString(),
          'total_months': totalMonths,
          'start_date': startStr,
          'payment_day': paymentDay.clamp(1, 31),
          'reminder_days_before': reminderDaysBefore.clamp(0, 14),
          'color_hex': colorHex,
          'notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
          if (status != null) 'status': status.dbValue,
          'payouts': nextPayouts,
        };
      }).toList(),
    );
  }

  Future<SyncOperation> payContribution({
    required SavingsCircleSummary circle,
    required String accountId,
    required Money amount,
    required int monthNumber,
    required DateTime entryDate,
    String? notes,
  }) async {
    final op = await _syncEngine.enqueueAndTrySync(
      userId: _uid,
      type: SyncOpType.payCircleContribution,
      rpcParams: {
        'p_circle_id': circle.id,
        'p_account_id': accountId,
        'p_amount': amount.toDbString(),
        'p_month_number': monthNumber,
        'p_entry_date': entryDate.toUtc().toIso8601String(),
        'p_notes': notes?.trim(),
        '_circle_name': circle.name,
        '_currency_code': circle.currencyCode,
      },
    );
    if (op.status == SyncOpStatus.conflict) {
      await _syncEngine.discardConflict(op.id);
      throw Exception(op.lastError ?? 'Failed to record contribution');
    }
    return op;
  }

  Future<SyncOperation> receivePayout({
    required SavingsCircleSummary circle,
    required CirclePayoutTurn payout,
    required List<CirclePayoutAllocation> allocations,
    required DateTime entryDate,
    String? notes,
  }) async {
    final total = allocations.fold(
      Money.zero(currencyCode: circle.currencyCode),
      (acc, a) => acc + a.amount,
    );
    final op = await _syncEngine.enqueueAndTrySync(
      userId: _uid,
      type: SyncOpType.receiveCirclePayout,
      rpcParams: {
        'p_circle_id': circle.id,
        'p_payout_id': payout.id,
        'p_allocations': allocations.map((a) => a.toRpcMap()).toList(),
        'p_entry_date': entryDate.toUtc().toIso8601String(),
        'p_notes': notes?.trim(),
        '_circle_name': circle.name,
        '_currency_code': circle.currencyCode,
        '_month_number': payout.monthNumber,
        '_total_amount': total.toDbString(),
      },
    );
    if (op.status == SyncOpStatus.conflict) {
      await _syncEngine.discardConflict(op.id);
      throw Exception(op.lastError ?? 'Failed to record payout');
    }
    return op;
  }
}

final circlesRepositoryProvider = Provider<CirclesRepository>((ref) {
  return CirclesRepository(
    ref.watch(supabaseClientProvider),
    ref.watch(syncEngineProvider),
    ref.watch(localDatabaseProvider),
    isOnlineCheck: () => ref.read(syncControllerProvider).isOnline,
  );
});

final circlesListProvider = FutureProvider<List<SavingsCircleSummary>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return [];
  return ref.watch(circlesRepositoryProvider).fetchCircles();
});
