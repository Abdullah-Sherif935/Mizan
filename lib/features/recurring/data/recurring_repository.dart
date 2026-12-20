import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/config/supabase_client.dart';
import '../../../domain/financial_engine/money.dart';
import '../../auth/data/auth_repository.dart';
import '../../sync/data/local_database.dart';
import '../../sync/data/offline_cache_helper.dart';
import '../../sync/data/sync_engine.dart';
import '../../sync/domain/sync_operation.dart';

enum RecurringFrequency {
  daily('daily'),
  weekly('weekly'),
  monthly('monthly'),
  yearly('yearly');

  const RecurringFrequency(this.dbValue);
  final String dbValue;

  static RecurringFrequency fromDb(String v) {
    return RecurringFrequency.values.firstWhere(
      (f) => f.dbValue == v,
      orElse: () => RecurringFrequency.monthly,
    );
  }
}

class RecurringRule {
  const RecurringRule({
    required this.id,
    required this.title,
    required this.entryType,
    required this.accountId,
    required this.amount,
    required this.currencyCode,
    required this.frequency,
    required this.intervalCount,
    required this.startDate,
    required this.nextRunDate,
    required this.isActive,
    this.counterpartyAccountId,
    this.categoryId,
    this.endDate,
    this.lastRunDate,
    this.notes,
  });

  final String id;
  final String title;
  final String entryType;
  final String accountId;
  final String? counterpartyAccountId;
  final String? categoryId;
  final Money amount;
  final String currencyCode;
  final RecurringFrequency frequency;
  final int intervalCount;
  final DateTime startDate;
  final DateTime? endDate;
  final DateTime nextRunDate;
  final DateTime? lastRunDate;
  final bool isActive;
  final String? notes;

  factory RecurringRule.fromMap(Map<String, dynamic> map) {
    final cur = (map['currency_code'] as String?) ?? 'EGP';
    return RecurringRule(
      id: map['id'] as String,
      title: map['title'] as String,
      entryType: map['entry_type'] as String,
      accountId: map['account_id'] as String,
      counterpartyAccountId: map['counterparty_account_id'] as String?,
      categoryId: map['category_id'] as String?,
      amount: Money.fromDynamic(map['amount'], currencyCode: cur),
      currencyCode: cur,
      frequency: RecurringFrequency.fromDb(map['frequency'] as String),
      intervalCount: (map['interval_count'] as num?)?.toInt() ?? 1,
      startDate: DateTime.parse(map['start_date'] as String),
      endDate: map['end_date'] != null ? DateTime.parse(map['end_date'] as String) : null,
      nextRunDate: DateTime.parse(map['next_run_date'] as String),
      lastRunDate: map['last_run_date'] != null ? DateTime.parse(map['last_run_date'] as String) : null,
      isActive: (map['is_active'] as bool?) ?? true,
      notes: map['notes'] as String?,
    );
  }
}

class RecurringRepository {
  RecurringRepository(this._client, this._localDb, this._syncEngine, {this.isOnlineCheck});
  final SupabaseClient _client;
  final LocalDatabase _localDb;
  final SyncEngine _syncEngine;
  final bool Function()? isOnlineCheck;
  static const _uuid = Uuid();

  bool get _isOnline => isOnlineCheck?.call() ?? true;

  Future<List<RecurringRule>> fetchRules() async {
    final uid = _client.auth.currentUser?.id ?? 'anon';
    return OfflineCacheHelper.fetchWithCache<List<RecurringRule>>(
      localDb: _localDb,
      cacheKey: 'recurring_$uid',
      isOnline: _isOnline,
      fetchRemote: () async {
        final rows = await _client
            .from('recurring_transactions')
            .select()
            .order('is_active', ascending: false)
            .order('next_run_date', ascending: true);
        return (rows as List).cast<Map<String, dynamic>>();
      },
      parse: (raw) => (raw as List)
          .cast<Map<String, dynamic>>()
          .map(RecurringRule.fromMap)
          .toList(),
      emptyFallback: () => const [],
    );
  }

  Future<void> createRule({
    required String userId,
    required String title,
    required String entryType,
    required String accountId,
    String? counterpartyAccountId,
    String? categoryId,
    required Money amount,
    required RecurringFrequency frequency,
    int intervalCount = 1,
    required DateTime startDate,
    DateTime? endDate,
    String? notes,
  }) async {
    final id = _uuid.v4();
    final startStr = startDate.toIso8601String().split('T').first;
    final row = <String, dynamic>{
      'id': id,
      'user_id': userId,
      'title': title.trim(),
      'entry_type': entryType,
      'account_id': accountId,
      'counterparty_account_id': counterpartyAccountId,
      'category_id': categoryId,
      'amount': amount.toDbString(),
      'currency_code': amount.currencyCode,
      'frequency': frequency.dbValue,
      'interval_count': intervalCount,
      'start_date': startStr,
      'end_date': endDate?.toIso8601String().split('T').first,
      'next_run_date': startStr,
      'is_active': true,
      'notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
    };

    final op = await _syncEngine.enqueueAndTrySync(
      userId: userId,
      type: SyncOpType.tableInsert,
      rpcParams: {'table': 'recurring_transactions', 'values': row},
    );
    if (op.status == SyncOpStatus.conflict) {
      await _syncEngine.discardConflict(op.id);
      throw Exception(op.lastError ?? 'Failed to create recurring rule');
    }

    await OfflineCacheHelper.mutateCachedList(
      localDb: _localDb,
      cacheKey: 'recurring_$userId',
      transform: (curList) => [row, ...curList.where((r) => r['id'] != id)],
    );
  }

  Future<void> toggleActive(String id, bool isActive) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw StateError('Authentication required');
    final op = await _syncEngine.enqueueAndTrySync(
      userId: uid,
      type: SyncOpType.tableUpdate,
      rpcParams: {
        'table': 'recurring_transactions',
        'id': id,
        'values': {'is_active': isActive},
      },
    );
    if (op.status == SyncOpStatus.conflict) {
      await _syncEngine.discardConflict(op.id);
      throw Exception(op.lastError ?? 'Failed to update recurring rule');
    }
    await OfflineCacheHelper.mutateCachedList(
      localDb: _localDb,
      cacheKey: 'recurring_$uid',
      transform: (curList) =>
          curList.map((r) => r['id'] == id ? {...r, 'is_active': isActive} : r).toList(),
    );
  }

  Future<void> deleteRule(String id) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw StateError('Authentication required');
    final op = await _syncEngine.enqueueAndTrySync(
      userId: uid,
      type: SyncOpType.tableDelete,
      rpcParams: {'table': 'recurring_transactions', 'id': id},
    );
    if (op.status == SyncOpStatus.conflict) {
      await _syncEngine.discardConflict(op.id);
      throw Exception(op.lastError ?? 'Failed to delete recurring rule');
    }
    await OfflineCacheHelper.mutateCachedList(
      localDb: _localDb,
      cacheKey: 'recurring_$uid',
      transform: (curList) => curList.where((r) => r['id'] != id).toList(),
    );
  }

  /// Idempotently executes all due recurring rules up to today via PostgreSQL RPC.
  /// Returns 0 gracefully when offline.
  Future<int> processDueNow() async {
    if (!_isOnline) return 0;
    final today = DateTime.now().toIso8601String().split('T').first;
    final res = await _client.rpc('process_due_recurring_transactions', params: {
      'p_as_of': today,
    });
    return (res as num?)?.toInt() ?? 0;
  }
}

final recurringRepositoryProvider = Provider<RecurringRepository>((ref) {
  return RecurringRepository(
    ref.watch(supabaseClientProvider),
    ref.watch(localDatabaseProvider),
    ref.watch(syncEngineProvider),
    isOnlineCheck: () => ref.read(syncControllerProvider).isOnline,
  );
});

final recurringRulesProvider = FutureProvider<List<RecurringRule>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return [];
  return ref.watch(recurringRepositoryProvider).fetchRules();
});
