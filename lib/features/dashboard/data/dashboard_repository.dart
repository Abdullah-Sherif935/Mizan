import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/config/supabase_client.dart';
import '../../../domain/financial_engine/money.dart';
import '../../accounts/domain/account_model.dart';
import '../../auth/data/auth_repository.dart';
import '../../categories/data/categories_repository.dart';
import '../../circles/data/circles_repository.dart';
import '../../debts/data/debts_repository.dart';
import '../../projects/data/projects_repository.dart';
import '../../settings/presentation/preferences_controller.dart';
import '../../sync/data/local_database.dart';
import '../../sync/data/offline_cache_helper.dart';
import '../../sync/data/offline_overlay.dart';
import '../../sync/data/sync_engine.dart';

enum DashboardPeriodMode { monthly, yearly }

class DashboardPeriod {
  const DashboardPeriod({
    required this.mode,
    required this.year,
    required this.month,
    this.isAllTime = false,
  });

  static const DashboardPeriod allTime = DashboardPeriod(
    mode: DashboardPeriodMode.yearly,
    year: 2000,
    month: 1,
    isAllTime: true,
  );

  final DashboardPeriodMode mode;
  final int year;
  final int month;
  final bool isAllTime;

  DateTime get startUtc => isAllTime
      ? DateTime.utc(1970, 1, 1)
      : (mode == DashboardPeriodMode.monthly
          ? DateTime.utc(year, month, 1)
          : DateTime.utc(year, 1, 1));

  DateTime get endUtc => isAllTime
      ? DateTime.utc(2100, 1, 1)
      : (mode == DashboardPeriodMode.monthly
          ? DateTime.utc(year, month + 1, 1)
          : DateTime.utc(year + 1, 1, 1));

  DashboardPeriod? get previousPeriod {
    if (isAllTime) return null;
    if (mode == DashboardPeriodMode.yearly) {
      return DashboardPeriod(mode: DashboardPeriodMode.yearly, year: year - 1, month: 1);
    }
    final prev = DateTime(year, month - 1, 1);
    return DashboardPeriod(mode: DashboardPeriodMode.monthly, year: prev.year, month: prev.month);
  }

  /// Elapsed days in this period (capped to today for the current month/year so daily average is accurate).
  int get elapsedDays {
    final now = DateTime.now();
    if (isAllTime) return 30;
    if (mode == DashboardPeriodMode.monthly) {
      final totalDays = DateTime(year, month + 1, 0).day;
      if (year == now.year && month == now.month) return now.day.clamp(1, totalDays);
      return totalDays;
    }
    final isLeap = (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0);
    final totalDays = isLeap ? 366 : 365;
    if (year == now.year) {
      return now.difference(DateTime(year, 1, 1)).inDays + 1;
    }
    return totalDays;
  }

  DashboardPeriod copyWith({DashboardPeriodMode? mode, int? year, int? month, bool? isAllTime}) {
    return DashboardPeriod(
      mode: mode ?? this.mode,
      year: year ?? this.year,
      month: month ?? this.month,
      isAllTime: isAllTime ?? this.isAllTime,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DashboardPeriod &&
      other.mode == mode &&
      other.year == year &&
      other.month == month &&
      other.isAllTime == isAllTime;

  @override
  int get hashCode => Object.hash(mode, year, month, isAllTime);
}

class DashboardSummary {
  const DashboardSummary({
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

  factory DashboardSummary.empty(String currency) {
    final z = Money.zero(currencyCode: currency);
    return DashboardSummary(
      currencyCode: currency,
      accountAssets: z,
      accountLiabilities: z,
      moneyOwedToMe: z,
      moneyIOwe: z,
      totalAssets: z,
      totalLiabilities: z,
      netWorth: z,
      periodIncome: z,
      periodExpenses: z,
      netCashFlow: z,
    );
  }

  factory DashboardSummary.fromMap(Map<String, dynamic> map) {
    final cur = (map['currency_code'] as String?) ?? 'EGP';
    return DashboardSummary(
      currencyCode: cur,
      accountAssets: Money.fromDynamic(map['account_assets'], currencyCode: cur),
      accountLiabilities: Money.fromDynamic(map['account_liabilities'], currencyCode: cur),
      moneyOwedToMe: Money.fromDynamic(map['money_owed_to_me'], currencyCode: cur),
      moneyIOwe: Money.fromDynamic(map['money_i_owe'], currencyCode: cur),
      totalAssets: Money.fromDynamic(map['total_assets'], currencyCode: cur),
      totalLiabilities: Money.fromDynamic(map['total_liabilities'], currencyCode: cur),
      netWorth: Money.fromDynamic(map['net_worth'], currencyCode: cur),
      periodIncome: Money.fromDynamic(map['period_income'], currencyCode: cur),
      periodExpenses: Money.fromDynamic(map['period_expenses'], currencyCode: cur),
      netCashFlow: Money.fromDynamic(map['net_cash_flow'], currencyCode: cur),
    );
  }
}

class CategorySpendingSlice {
  const CategorySpendingSlice({
    required this.categoryName,
    required this.categoryNameAr,
    required this.colorHex,
    required this.totalAmount,
    required this.transactionCount,
    this.categoryId,
  });

  final String? categoryId;
  final String categoryName;
  final String categoryNameAr;
  final String colorHex;
  final Money totalAmount;
  final int transactionCount;

  String localizedName(bool isArabic) => isArabic ? categoryNameAr : categoryName;

  factory CategorySpendingSlice.fromMap(Map<String, dynamic> map, String currency) {
    return CategorySpendingSlice(
      categoryId: map['category_id'] as String?,
      categoryName: (map['category_name'] as String?) ?? 'Uncategorized',
      categoryNameAr: (map['category_name_ar'] as String?) ?? 'غير مصنف',
      colorHex: (map['color_hex'] as String?) ?? '#64748B',
      totalAmount: Money.fromDynamic(map['total_amount'], currencyCode: currency),
      transactionCount: (map['transaction_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class ProjectSpendingSlice {
  const ProjectSpendingSlice({
    required this.projectName,
    required this.projectNameAr,
    required this.colorHex,
    required this.icon,
    required this.totalAmount,
    required this.transactionCount,
    this.projectId,
  });

  final String? projectId;
  final String projectName;
  final String projectNameAr;
  final String colorHex;
  final String icon;
  final Money totalAmount;
  final int transactionCount;

  bool get isUnassigned => projectId == null;

  String localizedName(bool isArabic) => isArabic ? projectNameAr : projectName;

  factory ProjectSpendingSlice.fromMap(Map<String, dynamic> map, String currency) {
    return ProjectSpendingSlice(
      projectId: map['project_id'] as String?,
      projectName: (map['project_name'] as String?) ?? 'Other Expenses',
      projectNameAr: (map['project_name_ar'] as String?) ?? 'مصاريف أخرى',
      colorHex: (map['color_hex'] as String?) ?? '#64748B',
      icon: (map['icon'] as String?) ?? 'category',
      totalAmount: Money.fromDynamic(map['total_amount'], currencyCode: currency),
      transactionCount: (map['transaction_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class MonthlyCashflowPoint {
  const MonthlyCashflowPoint({
    required this.monthNum,
    required this.incomeTotal,
    required this.expenseTotal,
    required this.netCashflow,
  });

  final int monthNum;
  final Money incomeTotal;
  final Money expenseTotal;
  final Money netCashflow;

  factory MonthlyCashflowPoint.fromMap(Map<String, dynamic> map, String currency) {
    return MonthlyCashflowPoint(
      monthNum: (map['month_num'] as num).toInt(),
      incomeTotal: Money.fromDynamic(map['income_total'], currencyCode: currency),
      expenseTotal: Money.fromDynamic(map['expense_total'], currencyCode: currency),
      netCashflow: Money.fromDynamic(map['net_cashflow'], currencyCode: currency),
    );
  }
}

class DashboardRepository {
  DashboardRepository(this._client, this._localDb, {this.isOnlineCheck});
  final SupabaseClient _client;
  final LocalDatabase _localDb;
  final bool Function()? isOnlineCheck;

  bool get _isOnline => isOnlineCheck?.call() ?? true;

  String _periodKey(DashboardPeriod period) => period.isAllTime
      ? 'all_time'
      : '${period.mode.name}_${period.year}_${period.month}';

  Future<DashboardSummary> fetchSummary({
    required String currencyCode,
    required DashboardPeriod period,
  }) async {
    final uid = _client.auth.currentUser?.id;
    final base = await OfflineCacheHelper.fetchWithCache<DashboardSummary>(
      localDb: _localDb,
      cacheKey: 'dash_summary_${uid ?? 'anon'}_${currencyCode}_${_periodKey(period)}',
      isOnline: _isOnline,
      fetchRemote: () async {
        final res = await _client.rpc('get_dashboard_summary', params: {
          'p_currency': currencyCode,
          'p_period_start': period.startUtc.toIso8601String(),
          'p_period_end': period.endUtc.toIso8601String(),
        });
        return res is Map ? Map<String, dynamic>.from(res) : null;
      },
      parse: (raw) => DashboardSummary.fromMap(Map<String, dynamic>.from(raw as Map)),
      emptyFallback: () => DashboardSummary.empty(currencyCode),
    );

    if (uid == null) return base;
    final pending = await _localDb.getOperations(
      uid,
      statuses: OfflineOverlay.activePendingStatuses,
    );
    if (pending.isEmpty) return base;

    final rawAcc = await _localDb.readCache('accounts_${uid}_false');
    final baseAccounts = rawAcc is List
        ? rawAcc.cast<Map<String, dynamic>>().map(FinancialAccount.fromMap).toList()
        : const <FinancialAccount>[];
    final rawDebts = await _localDb.readCache('debts_$uid');
    final baseDebts = rawDebts is List
        ? rawDebts.cast<Map<String, dynamic>>().map(DebtRecord.fromMap).toList()
        : const <DebtRecord>[];
    final rawCircles = await _localDb.readCache('circles_$uid');
    final baseCircles = rawCircles is List
        ? rawCircles
            .whereType<Map>()
            .map((m) => SavingsCircleSummary.fromMap(Map<String, dynamic>.from(m)))
            .toList()
        : const <SavingsCircleSummary>[];

    return OfflineOverlay.applyToDashboardSummary(
      base: base,
      period: period,
      pendingOps: pending,
      baseAccounts: baseAccounts,
      baseDebts: baseDebts,
      baseCircles: baseCircles,
    );
  }

  Future<List<CategorySpendingSlice>> fetchSpendingByCategory({
    required String currencyCode,
    required DashboardPeriod period,
  }) async {
    final uid = _client.auth.currentUser?.id;
    final base = await OfflineCacheHelper.fetchWithCache<List<CategorySpendingSlice>>(
      localDb: _localDb,
      cacheKey: 'dash_spending_${uid ?? 'anon'}_${currencyCode}_${_periodKey(period)}',
      isOnline: _isOnline,
      fetchRemote: () async {
        final res = await _client.rpc('get_spending_by_category', params: {
          'p_currency': currencyCode,
          'p_period_start': period.startUtc.toIso8601String(),
          'p_period_end': period.endUtc.toIso8601String(),
        });
        return (res as List).cast<Map<String, dynamic>>();
      },
      parse: (raw) => (raw as List)
          .cast<Map<String, dynamic>>()
          .map((m) => CategorySpendingSlice.fromMap(m, currencyCode))
          .toList(),
      emptyFallback: () => const [],
    );

    if (uid == null) return base;
    final pending = await _localDb.getOperations(
      uid,
      statuses: OfflineOverlay.activePendingStatuses,
    );
    if (pending.isEmpty) return base;

    final rawCats = await _localDb.readCache('categories_${uid}_false');
    final cats = rawCats is List
        ? rawCats.cast<Map<String, dynamic>>().map(CategoryModel.fromMap).toList()
        : const <CategoryModel>[];

    return OfflineOverlay.applyToSpendingByCategory(
      baseSlices: base,
      currencyCode: currencyCode,
      period: period,
      pendingOps: pending,
      categories: cats,
    );
  }

  Future<List<ProjectSpendingSlice>> fetchSpendingByProject({
    required String currencyCode,
    required DashboardPeriod period,
  }) async {
    final uid = _client.auth.currentUser?.id;
    final base = await OfflineCacheHelper.fetchWithCache<List<ProjectSpendingSlice>>(
      localDb: _localDb,
      cacheKey: 'dash_proj_spending_${uid ?? 'anon'}_${currencyCode}_${_periodKey(period)}',
      isOnline: _isOnline,
      fetchRemote: () async {
        final res = await _client.rpc('get_spending_by_project', params: {
          'p_currency': currencyCode,
          'p_period_start': period.startUtc.toIso8601String(),
          'p_period_end': period.endUtc.toIso8601String(),
        });
        return (res as List).cast<Map<String, dynamic>>();
      },
      parse: (raw) => (raw as List)
          .cast<Map<String, dynamic>>()
          .map((m) => ProjectSpendingSlice.fromMap(m, currencyCode))
          .toList(),
      emptyFallback: () => const [],
    );

    if (uid == null) return base;
    final pending = await _localDb.getOperations(
      uid,
      statuses: OfflineOverlay.activePendingStatuses,
    );
    if (pending.isEmpty) return base;

    final rawProjs = await _localDb.readCache('projects_$uid');
    final projs = rawProjs is List
        ? rawProjs.cast<Map<String, dynamic>>().map(ProjectSummary.fromMap).toList()
        : const <ProjectSummary>[];

    return OfflineOverlay.applyToSpendingByProject(
      baseSlices: base,
      currencyCode: currencyCode,
      period: period,
      pendingOps: pending,
      projects: projs,
    );
  }

  Future<List<MonthlyCashflowPoint>> fetchMonthlySeries({
    required int year,
    required String currencyCode,
  }) async {
    final uid = _client.auth.currentUser?.id;
    return OfflineCacheHelper.fetchWithCache<List<MonthlyCashflowPoint>>(
      localDb: _localDb,
      cacheKey: 'dash_series_${uid ?? 'anon'}_${currencyCode}_$year',
      isOnline: _isOnline,
      fetchRemote: () async {
        final res = await _client.rpc('get_monthly_cashflow_series', params: {
          'p_year': year,
          'p_currency': currencyCode,
        });
        return (res as List).cast<Map<String, dynamic>>();
      },
      parse: (raw) => (raw as List)
          .cast<Map<String, dynamic>>()
          .map((m) => MonthlyCashflowPoint.fromMap(m, currencyCode))
          .toList(),
      emptyFallback: () => const [],
    );
  }
}

final dashboardRepositoryProvider = Provider<DashboardRepository>((ref) {
  return DashboardRepository(
    ref.watch(supabaseClientProvider),
    ref.watch(localDatabaseProvider),
    isOnlineCheck: () => ref.read(syncControllerProvider).isOnline,
  );
});

class DashboardPeriodNotifier extends Notifier<DashboardPeriod> {
  @override
  DashboardPeriod build() {
    final now = DateTime.now();
    return DashboardPeriod(mode: DashboardPeriodMode.monthly, year: now.year, month: now.month);
  }

  void setMode(DashboardPeriodMode mode) =>
      state = state.copyWith(mode: mode, isAllTime: false);

  void setAllTime() => state = state.copyWith(isAllTime: true);

  void previous() {
    if (state.isAllTime) return;
    if (state.mode == DashboardPeriodMode.yearly) {
      state = state.copyWith(year: state.year - 1);
    } else {
      final prev = DateTime(state.year, state.month - 1, 1);
      state = state.copyWith(year: prev.year, month: prev.month);
    }
  }

  void next() {
    if (state.isAllTime) return;
    if (state.mode == DashboardPeriodMode.yearly) {
      state = state.copyWith(year: state.year + 1);
    } else {
      final nxt = DateTime(state.year, state.month + 1, 1);
      state = state.copyWith(year: nxt.year, month: nxt.month);
    }
  }
}

final dashboardPeriodProvider = NotifierProvider<DashboardPeriodNotifier, DashboardPeriod>(
  DashboardPeriodNotifier.new,
);

final dashboardSummaryProvider = FutureProvider<DashboardSummary>((ref) async {
  final user = ref.watch(currentUserProvider);
  final currency = ref.watch(preferencesProvider).defaultCurrency;
  if (user == null) return DashboardSummary.empty(currency);
  final period = ref.watch(dashboardPeriodProvider);
  return ref
      .watch(dashboardRepositoryProvider)
      .fetchSummary(currencyCode: currency, period: period);
});

final spendingByCategoryProvider = FutureProvider<List<CategorySpendingSlice>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return [];
  final currency = ref.watch(preferencesProvider).defaultCurrency;
  final period = ref.watch(dashboardPeriodProvider);
  return ref
      .watch(dashboardRepositoryProvider)
      .fetchSpendingByCategory(currencyCode: currency, period: period);
});

final spendingByProjectProvider = FutureProvider<List<ProjectSpendingSlice>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return [];
  final currency = ref.watch(preferencesProvider).defaultCurrency;
  final period = ref.watch(dashboardPeriodProvider);
  return ref
      .watch(dashboardRepositoryProvider)
      .fetchSpendingByProject(currencyCode: currency, period: period);
});

final previousPeriodSummaryProvider = FutureProvider<DashboardSummary?>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return null;
  final currency = ref.watch(preferencesProvider).defaultCurrency;
  final period = ref.watch(dashboardPeriodProvider);
  final prev = period.previousPeriod;
  if (prev == null) return null;
  return ref
      .watch(dashboardRepositoryProvider)
      .fetchSummary(currencyCode: currency, period: prev);
});

final monthlyCashflowSeriesProvider = FutureProvider<List<MonthlyCashflowPoint>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return [];
  final currency = ref.watch(preferencesProvider).defaultCurrency;
  final period = ref.watch(dashboardPeriodProvider);
  return ref
      .watch(dashboardRepositoryProvider)
      .fetchMonthlySeries(year: period.year, currencyCode: currency);
});

/// All-time Home dashboard summary (ignores period filters — aggregates every posted transaction).
final homeDashboardSummaryProvider = FutureProvider<DashboardSummary>((ref) async {
  final user = ref.watch(currentUserProvider);
  final currency = ref.watch(preferencesProvider).defaultCurrency;
  if (user == null) return DashboardSummary.empty(currency);
  return ref
      .watch(dashboardRepositoryProvider)
      .fetchSummary(currencyCode: currency, period: DashboardPeriod.allTime);
});

/// All-time spending by category for the Home dashboard.
final homeSpendingByCategoryProvider = FutureProvider<List<CategorySpendingSlice>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return [];
  final currency = ref.watch(preferencesProvider).defaultCurrency;
  return ref
      .watch(dashboardRepositoryProvider)
      .fetchSpendingByCategory(currencyCode: currency, period: DashboardPeriod.allTime);
});

/// All-time spending grouped by Project for the Home dashboard (unassigned expenses -> "مصاريف أخرى").
final homeSpendingByProjectProvider = FutureProvider<List<ProjectSpendingSlice>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return [];
  final currency = ref.watch(preferencesProvider).defaultCurrency;
  return ref
      .watch(dashboardRepositoryProvider)
      .fetchSpendingByProject(currencyCode: currency, period: DashboardPeriod.allTime);
});

/// Current-year monthly cashflow series for the Home dashboard bar chart.
final homeMonthlyCashflowSeriesProvider = FutureProvider<List<MonthlyCashflowPoint>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return [];
  final currency = ref.watch(preferencesProvider).defaultCurrency;
  return ref
      .watch(dashboardRepositoryProvider)
      .fetchMonthlySeries(year: DateTime.now().year, currencyCode: currency);
});
