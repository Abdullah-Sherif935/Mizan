import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/config/supabase_client.dart';
import '../../../domain/financial_engine/money.dart';
import '../../auth/data/auth_repository.dart';
import '../../sync/data/local_database.dart';
import '../../sync/data/offline_cache_helper.dart';
import '../../sync/data/sync_engine.dart';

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
  RecurringRepository(this._client, this._localDb, {this.isOnlineCheck});
  final SupabaseClient _client;
  final LocalDatabase _localDb;
  final bool Function()? isOnlineCheck;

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
    final startStr = startDate.toIso8601String().split('T').first;
    await _client.from('recurring_transactions').insert({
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
    });
  }

  Future<void> toggleActive(String id, bool isActive) async {
    await _client
        .from('recurring_transactions')
        .update({'is_active': isActive})
        .eq('id', id);
  }

  Future<void> deleteRule(String id) async {
    await _client.from('recurring_transactions').delete().eq('id', id);
  }

  /// Idempotently executes all due recurring rules up to today via PostgreSQL RPC.
  Future<int> processDueNow() async {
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
    isOnlineCheck: () => ref.read(syncControllerProvider).isOnline,
  );
});

final recurringRulesProvider = FutureProvider<List<RecurringRule>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return [];
  return ref.watch(recurringRepositoryProvider).fetchRules();
});
