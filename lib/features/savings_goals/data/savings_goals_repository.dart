import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/config/supabase_client.dart';
import '../../../domain/financial_engine/money.dart';
import '../../auth/data/auth_repository.dart';
import '../../sync/data/local_database.dart';
import '../../sync/data/offline_cache_helper.dart';
import '../../sync/data/sync_engine.dart';

class SavingsGoal {
  const SavingsGoal({
    required this.id,
    required this.name,
    required this.targetAmount,
    required this.currentAmount,
    required this.currencyCode,
    required this.status,
    required this.colorHex,
    this.targetDate,
    this.accountId,
    this.notes,
  });

  final String id;
  final String name;
  final Money targetAmount;
  final Money currentAmount;
  final String currencyCode;
  final DateTime? targetDate;
  final String? accountId;
  final String status;
  final String colorHex;
  final String? notes;

  double get progressRatio {
    if (targetAmount.isZero) return 1.0;
    final cur = double.tryParse(currentAmount.toDbString()) ?? 0;
    final tgt = double.tryParse(targetAmount.toDbString()) ?? 1;
    return (cur / tgt).clamp(0.0, 1.0);
  }

  Money get remainingAmount {
    final diff = targetAmount - currentAmount;
    return diff.isNegative ? Money.zero(currencyCode: currencyCode) : diff;
  }

  factory SavingsGoal.fromMap(Map<String, dynamic> map) {
    final cur = (map['currency_code'] as String?) ?? 'EGP';
    return SavingsGoal(
      id: map['id'] as String,
      name: map['name'] as String,
      targetAmount: Money.fromDynamic(map['target_amount'], currencyCode: cur),
      currentAmount: Money.fromDynamic(map['current_amount'], currencyCode: cur),
      currencyCode: cur,
      targetDate: map['target_date'] != null ? DateTime.parse(map['target_date'] as String) : null,
      accountId: map['account_id'] as String?,
      status: (map['status'] as String?) ?? 'active',
      colorHex: (map['color_hex'] as String?) ?? '#0284C7',
      notes: map['notes'] as String?,
    );
  }
}

class SavingsGoalsRepository {
  SavingsGoalsRepository(this._client, this._localDb, {this.isOnlineCheck});
  final SupabaseClient _client;
  final LocalDatabase _localDb;
  final bool Function()? isOnlineCheck;

  bool get _isOnline => isOnlineCheck?.call() ?? true;

  Future<List<SavingsGoal>> fetchGoals() async {
    final uid = _client.auth.currentUser?.id ?? 'anon';
    return OfflineCacheHelper.fetchWithCache<List<SavingsGoal>>(
      localDb: _localDb,
      cacheKey: 'goals_$uid',
      isOnline: _isOnline,
      fetchRemote: () async {
        final rows = await _client
            .from('savings_goals')
            .select()
            .order('status', ascending: true)
            .order('target_date', ascending: true, nullsFirst: false);
        return (rows as List).cast<Map<String, dynamic>>();
      },
      parse: (raw) => (raw as List)
          .cast<Map<String, dynamic>>()
          .map(SavingsGoal.fromMap)
          .toList(),
      emptyFallback: () => const [],
    );
  }

  Future<void> createGoal({
    required String userId,
    required String name,
    required Money targetAmount,
    required Money currentAmount,
    DateTime? targetDate,
    String? accountId,
    String colorHex = '#0284C7',
    String? notes,
  }) async {
    final completed = currentAmount >= targetAmount;
    await _client.from('savings_goals').insert({
      'user_id': userId,
      'name': name.trim(),
      'target_amount': targetAmount.toDbString(),
      'current_amount': currentAmount.toDbString(),
      'currency_code': targetAmount.currencyCode,
      'target_date': targetDate?.toIso8601String().split('T').first,
      'account_id': accountId,
      'color_hex': colorHex,
      'status': completed ? 'completed' : 'active',
      'notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
    });
  }

  Future<void> updateProgress({
    required String goalId,
    required Money newCurrentAmount,
    required Money targetAmount,
  }) async {
    await _client.from('savings_goals').update({
      'current_amount': newCurrentAmount.toDbString(),
      'status': newCurrentAmount >= targetAmount ? 'completed' : 'active',
    }).eq('id', goalId);
  }

  Future<void> deleteGoal(String goalId) async {
    await _client.from('savings_goals').delete().eq('id', goalId);
  }
}

final savingsGoalsRepositoryProvider = Provider<SavingsGoalsRepository>((ref) {
  return SavingsGoalsRepository(
    ref.watch(supabaseClientProvider),
    ref.watch(localDatabaseProvider),
    isOnlineCheck: () => ref.read(syncControllerProvider).isOnline,
  );
});

final savingsGoalsProvider = FutureProvider<List<SavingsGoal>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return [];
  return ref.watch(savingsGoalsRepositoryProvider).fetchGoals();
});
