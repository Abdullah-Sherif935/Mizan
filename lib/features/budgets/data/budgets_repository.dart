import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/config/supabase_client.dart';
import '../../../domain/financial_engine/money.dart';
import '../../auth/data/auth_repository.dart';
import '../../dashboard/data/dashboard_repository.dart';
import '../../settings/presentation/preferences_controller.dart';
import '../../sync/data/local_database.dart';
import '../../sync/data/offline_cache_helper.dart';
import '../../sync/data/sync_engine.dart';
import '../../sync/domain/sync_operation.dart';

class BudgetProgressItem {
  const BudgetProgressItem({
    required this.budgetId,
    required this.name,
    required this.currencyCode,
    required this.budgetAmount,
    required this.spentAmount,
    required this.remainingAmount,
    required this.usagePct,
    required this.alertThresholdPct,
    required this.isOverBudget,
    required this.isNearLimit,
    this.categoryId,
    this.categoryName,
    this.categoryNameAr,
  });

  final String budgetId;
  final String? categoryId;
  final String? categoryName;
  final String? categoryNameAr;
  final String name;
  final String currencyCode;
  final Money budgetAmount;
  final Money spentAmount;
  final Money remainingAmount;
  final double usagePct;
  final double alertThresholdPct;
  final bool isOverBudget;
  final bool isNearLimit;

  factory BudgetProgressItem.fromMap(Map<String, dynamic> map) {
    final cur = (map['currency_code'] as String?) ?? 'EGP';
    return BudgetProgressItem(
      budgetId: map['budget_id'] as String,
      categoryId: map['category_id'] as String?,
      categoryName: map['category_name'] as String?,
      categoryNameAr: map['category_name_ar'] as String?,
      name: map['name'] as String,
      currencyCode: cur,
      budgetAmount: Money.fromDynamic(map['budget_amount'], currencyCode: cur),
      spentAmount: Money.fromDynamic(map['spent_amount'], currencyCode: cur),
      remainingAmount: Money.fromDynamic(map['remaining_amount'], currencyCode: cur),
      usagePct: (num.tryParse('${map['usage_pct']}') ?? 0).toDouble(),
      alertThresholdPct: (num.tryParse('${map['alert_threshold_pct']}') ?? 80).toDouble(),
      isOverBudget: (map['is_over_budget'] as bool?) ?? false,
      isNearLimit: (map['is_near_limit'] as bool?) ?? false,
    );
  }
}

class BudgetsRepository {
  BudgetsRepository(this._client, this._localDb, this._syncEngine, {this.isOnlineCheck});
  final SupabaseClient _client;
  final LocalDatabase _localDb;
  final SyncEngine _syncEngine;
  final bool Function()? isOnlineCheck;
  static const _uuid = Uuid();

  bool get _isOnline => isOnlineCheck?.call() ?? true;

  Future<List<BudgetProgressItem>> fetchBudgetProgress({
    required int year,
    required int month,
    required String currencyCode,
  }) async {
    final uid = _client.auth.currentUser?.id ?? 'anon';
    return OfflineCacheHelper.fetchWithCache<List<BudgetProgressItem>>(
      localDb: _localDb,
      cacheKey: 'budgets_${uid}_${currencyCode}_${year}_$month',
      isOnline: _isOnline,
      fetchRemote: () async {
        final res = await _client.rpc('get_budget_progress', params: {
          'p_year': year,
          'p_month': month,
          'p_currency': currencyCode,
        });
        return (res as List).cast<Map<String, dynamic>>();
      },
      parse: (raw) => (raw as List)
          .cast<Map<String, dynamic>>()
          .map(BudgetProgressItem.fromMap)
          .toList(),
      emptyFallback: () => const [],
    );
  }

  Future<void> upsertBudget({
    required String userId,
    required String name,
    required Money amount,
    required int year,
    required int month,
    String? categoryId,
    double alertThresholdPct = 80,
  }) async {
    final id = _uuid.v4();
    final dbRow = <String, dynamic>{
      'id': id,
      'user_id': userId,
      'category_id': categoryId,
      'name': name.trim(),
      'amount': amount.toDbString(),
      'currency_code': amount.currencyCode,
      'period_year': year,
      'period_month': month,
      'alert_threshold_pct': alertThresholdPct,
    };

    final op = await _syncEngine.enqueueAndTrySync(
      userId: userId,
      type: SyncOpType.tableInsert,
      rpcParams: {'table': 'budgets', 'values': dbRow},
    );
    if (op.status == SyncOpStatus.conflict) {
      await _syncEngine.discardConflict(op.id);
      throw Exception(op.lastError ?? 'Failed to save budget');
    }

    final progressRow = <String, dynamic>{
      'budget_id': id,
      'category_id': categoryId,
      'category_name': null,
      'category_name_ar': null,
      'name': name.trim(),
      'currency_code': amount.currencyCode,
      'budget_amount': amount.toDbString(),
      'spent_amount': '0.0000',
      'remaining_amount': amount.toDbString(),
      'usage_pct': 0,
      'alert_threshold_pct': alertThresholdPct,
      'is_over_budget': false,
      'is_near_limit': false,
    };
    await OfflineCacheHelper.mutateCachedList(
      localDb: _localDb,
      cacheKey: 'budgets_${userId}_${amount.currencyCode}_${year}_$month',
      transform: (curList) => [progressRow, ...curList.where((r) => r['budget_id'] != id)],
    );
  }

  Future<void> deleteBudget(String budgetId) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw StateError('Authentication required');
    final op = await _syncEngine.enqueueAndTrySync(
      userId: uid,
      type: SyncOpType.tableDelete,
      rpcParams: {'table': 'budgets', 'id': budgetId},
    );
    if (op.status == SyncOpStatus.conflict) {
      await _syncEngine.discardConflict(op.id);
      throw Exception(op.lastError ?? 'Failed to delete budget');
    }
    final now = DateTime.now();
    for (final cur in const ['EGP', 'USD', 'SAR', 'EUR', 'AED']) {
      await OfflineCacheHelper.mutateCachedList(
        localDb: _localDb,
        cacheKey: 'budgets_${uid}_${cur}_${now.year}_${now.month}',
        transform: (curList) => curList.where((r) => r['budget_id'] != budgetId).toList(),
      );
    }
  }
}

final budgetsRepositoryProvider = Provider<BudgetsRepository>((ref) {
  return BudgetsRepository(
    ref.watch(supabaseClientProvider),
    ref.watch(localDatabaseProvider),
    ref.watch(syncEngineProvider),
    isOnlineCheck: () => ref.read(syncControllerProvider).isOnline,
  );
});

final budgetProgressProvider = FutureProvider<List<BudgetProgressItem>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return [];
  final period = ref.watch(dashboardPeriodProvider);
  final currency = ref.watch(preferencesProvider).defaultCurrency;
  return ref.watch(budgetsRepositoryProvider).fetchBudgetProgress(
        year: period.year,
        month: period.month,
        currencyCode: currency,
      );
});
