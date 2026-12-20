import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/config/supabase_client.dart';
import '../../../domain/financial_engine/money.dart';
import '../../auth/data/auth_repository.dart';
import '../../sync/data/local_database.dart';
import '../../sync/data/offline_cache_helper.dart';
import '../../sync/data/offline_overlay.dart';
import '../../sync/data/sync_engine.dart';
import '../../sync/domain/sync_operation.dart';

enum ProjectStatus {
  active('active'),
  completed('completed'),
  archived('archived');

  const ProjectStatus(this.dbValue);
  final String dbValue;

  static ProjectStatus fromDb(String v) {
    return ProjectStatus.values.firstWhere(
      (s) => s.dbValue == v,
      orElse: () => ProjectStatus.active,
    );
  }
}

enum ProjectTrackingMode {
  expenseOnly('expense_only'),
  incomeAndExpense('income_and_expense');

  const ProjectTrackingMode(this.dbValue);
  final String dbValue;

  bool get supportsIncome => this == ProjectTrackingMode.incomeAndExpense;

  static ProjectTrackingMode fromDb(String? v) {
    return v == 'income_and_expense'
        ? ProjectTrackingMode.incomeAndExpense
        : ProjectTrackingMode.expenseOnly;
  }
}

/// Cost & P&L tracking dimension ONLY. A Project is NOT a financial account, holds no money,
/// and never generates account balances or transfers.
class ProjectSummary {
  const ProjectSummary({
    required this.id,
    required this.name,
    required this.currencyCode,
    required this.status,
    required this.trackingMode,
    required this.colorHex,
    this.icon = 'architecture',
    required this.totalSpent,
    required this.expenseCount,
    required this.totalIncome,
    required this.incomeCount,
    required this.netProfit,
    required this.createdAt,
    this.description,
    this.budgetAmount,
    this.remainingBudget,
    this.startDate,
    this.targetEndDate,
  });

  final String id;
  final String name;
  final String? description;
  final String currencyCode;
  final Money? budgetAmount;
  final ProjectStatus status;
  final ProjectTrackingMode trackingMode;
  final String colorHex;
  final String icon;
  final DateTime? startDate;
  final DateTime? targetEndDate;
  final Money totalSpent;
  final int expenseCount;
  final Money totalIncome;
  final int incomeCount;
  final Money netProfit;
  final Money? remainingBudget;
  final DateTime createdAt;

  double? get budgetUsageRatio {
    if (budgetAmount == null || budgetAmount!.isZero) return null;
    final spent = double.tryParse(totalSpent.toDbString()) ?? 0;
    final budget = double.tryParse(budgetAmount!.toDbString()) ?? 1;
    return (spent / budget).clamp(0.0, 1.5);
  }

  bool get isOverBudget => remainingBudget != null && remainingBudget!.isNegative;

  factory ProjectSummary.fromMap(Map<String, dynamic> map) {
    final cur = (map['currency_code'] as String?) ?? 'EGP';
    final spent = Money.fromDynamic(map['total_spent'], currencyCode: cur);
    final inc = Money.fromDynamic(map['total_income'] ?? 0, currencyCode: cur);
    return ProjectSummary(
      id: map['id'] as String,
      name: map['name'] as String,
      description: map['description'] as String?,
      currencyCode: cur,
      budgetAmount: map['budget_amount'] != null
          ? Money.fromDynamic(map['budget_amount'], currencyCode: cur)
          : null,
      status: ProjectStatus.fromDb((map['status'] as String?) ?? 'active'),
      trackingMode: ProjectTrackingMode.fromDb(map['tracking_mode'] as String?),
      colorHex: (map['color_hex'] as String?) ?? '#0284C7',
      icon: (map['icon'] as String?) ?? 'architecture',
      startDate: map['start_date'] != null ? DateTime.parse(map['start_date'] as String) : null,
      targetEndDate:
          map['target_end_date'] != null ? DateTime.parse(map['target_end_date'] as String) : null,
      totalSpent: spent,
      expenseCount: (map['expense_count'] as num?)?.toInt() ?? 0,
      totalIncome: inc,
      incomeCount: (map['income_count'] as num?)?.toInt() ?? 0,
      netProfit: map['net_profit'] != null
          ? Money.fromDynamic(map['net_profit'], currencyCode: cur)
          : (inc - spent),
      remainingBudget: map['remaining_budget'] != null
          ? Money.fromDynamic(map['remaining_budget'], currencyCode: cur)
          : null,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}

class ProjectBreakdownItem {
  const ProjectBreakdownItem({
    required this.label,
    required this.totalAmount,
    required this.txCount,
    this.id,
    this.labelAr,
    this.colorHex = '#0284C7',
  });

  final String? id;
  final String label;
  final String? labelAr;
  final String colorHex;
  final Money totalAmount;
  final int txCount;

  String localizedLabel(bool isArabic) =>
      isArabic && labelAr != null && labelAr!.isNotEmpty ? labelAr! : label;
}

class ProjectDateBucket {
  const ProjectDateBucket({
    required this.date,
    required this.totalAmount,
    required this.txCount,
  });

  final DateTime date;
  final Money totalAmount;
  final int txCount;
}

class ProjectCostReport {
  const ProjectCostReport({
    required this.projectId,
    required this.name,
    required this.currencyCode,
    required this.status,
    required this.trackingMode,
    this.colorHex = '#0284C7',
    this.icon = 'architecture',
    required this.totalExpenses,
    required this.expenseCount,
    required this.totalIncome,
    required this.incomeCount,
    required this.netProfit,
    required this.byCategory,
    required this.byAccount,
    required this.byDate,
    this.description,
    this.budgetAmount,
    this.remainingBudget,
  });

  final String projectId;
  final String name;
  final String? description;
  final String currencyCode;
  final ProjectStatus status;
  final ProjectTrackingMode trackingMode;
  final String colorHex;
  final String icon;
  final Money? budgetAmount;
  final Money totalExpenses;
  final int expenseCount;
  final Money totalIncome;
  final int incomeCount;
  final Money netProfit;
  final Money? remainingBudget;
  final List<ProjectBreakdownItem> byCategory;
  final List<ProjectBreakdownItem> byAccount;
  final List<ProjectDateBucket> byDate;

  factory ProjectCostReport.fromMap(Map<String, dynamic> map) {
    final cur = (map['currency_code'] as String?) ?? 'EGP';
    final cats = (map['by_category'] as List? ?? const [])
        .cast<Map<String, dynamic>>()
        .map((c) => ProjectBreakdownItem(
              id: c['category_id'] as String?,
              label: (c['category_name'] as String?) ?? 'Uncategorized',
              labelAr: c['category_name_ar'] as String?,
              colorHex: (c['color_hex'] as String?) ?? '#64748B',
              totalAmount: Money.fromDynamic(c['total_amount'], currencyCode: cur),
              txCount: (c['tx_count'] as num?)?.toInt() ?? 0,
            ))
        .toList();

    final accs = (map['by_account'] as List? ?? const [])
        .cast<Map<String, dynamic>>()
        .map((a) => ProjectBreakdownItem(
              id: a['account_id'] as String?,
              label: (a['account_name'] as String?) ?? 'Unknown',
              colorHex: (a['color_hex'] as String?) ?? '#0F766E',
              totalAmount: Money.fromDynamic(a['total_amount'], currencyCode: cur),
              txCount: (a['tx_count'] as num?)?.toInt() ?? 0,
            ))
        .toList();

    final dates = (map['by_date'] as List? ?? const [])
        .cast<Map<String, dynamic>>()
        .map((d) => ProjectDateBucket(
              date: DateTime.parse(d['expense_date'] as String),
              totalAmount: Money.fromDynamic(d['total_amount'], currencyCode: cur),
              txCount: (d['tx_count'] as num?)?.toInt() ?? 0,
            ))
        .toList();

    final exp = Money.fromDynamic(map['total_expenses'], currencyCode: cur);
    final inc = Money.fromDynamic(map['total_income'] ?? 0, currencyCode: cur);

    return ProjectCostReport(
      projectId: map['project_id'] as String,
      name: map['name'] as String,
      description: map['description'] as String?,
      currencyCode: cur,
      status: ProjectStatus.fromDb((map['status'] as String?) ?? 'active'),
      trackingMode: ProjectTrackingMode.fromDb(map['tracking_mode'] as String?),
      colorHex: (map['color_hex'] as String?) ?? '#0284C7',
      icon: (map['icon'] as String?) ?? 'architecture',
      budgetAmount: map['budget_amount'] != null
          ? Money.fromDynamic(map['budget_amount'], currencyCode: cur)
          : null,
      totalExpenses: exp,
      expenseCount: (map['expense_count'] as num?)?.toInt() ?? 0,
      totalIncome: inc,
      incomeCount: (map['income_count'] as num?)?.toInt() ?? 0,
      netProfit: map['net_profit'] != null
          ? Money.fromDynamic(map['net_profit'], currencyCode: cur)
          : (inc - exp),
      remainingBudget: map['remaining_budget'] != null
          ? Money.fromDynamic(map['remaining_budget'], currencyCode: cur)
          : null,
      byCategory: cats,
      byAccount: accs,
      byDate: dates,
    );
  }
}

class ProjectsRepository {
  ProjectsRepository(this._client, this._localDb, this._syncEngine, {this.isOnlineCheck});
  final SupabaseClient _client;
  final LocalDatabase _localDb;
  final SyncEngine _syncEngine;
  final bool Function()? isOnlineCheck;
  static const _uuid = Uuid();

  bool get _isOnline => isOnlineCheck?.call() ?? true;

  Future<List<ProjectSummary>> fetchProjects() async {
    final uid = _client.auth.currentUser?.id;
    final base = await OfflineCacheHelper.fetchWithCache<List<ProjectSummary>>(
      localDb: _localDb,
      cacheKey: 'projects_${uid ?? 'anon'}',
      isOnline: _isOnline,
      fetchRemote: () async {
        final res = await _client.rpc('get_projects_summary');
        return (res as List).cast<Map<String, dynamic>>();
      },
      parse: (raw) => (raw as List)
          .cast<Map<String, dynamic>>()
          .map(ProjectSummary.fromMap)
          .toList(),
      emptyFallback: () => const [],
    );

    if (uid == null) return base;
    final pending = await _localDb.getOperations(
      uid,
      statuses: OfflineOverlay.activePendingStatuses,
    );
    return OfflineOverlay.applyToProjects(base, pending);
  }

  Future<ProjectCostReport> fetchProjectReport(String projectId) async {
    return OfflineCacheHelper.fetchWithCache<ProjectCostReport>(
      localDb: _localDb,
      cacheKey: 'project_report_$projectId',
      isOnline: _isOnline,
      fetchRemote: () async {
        final res = await _client.rpc('get_project_cost_report', params: {
          'p_project_id': projectId,
        });
        return res as Map<String, dynamic>;
      },
      parse: (raw) => ProjectCostReport.fromMap(Map<String, dynamic>.from(raw as Map)),
      emptyFallback: () => ProjectCostReport(
        projectId: projectId,
        name: '',
        currencyCode: 'EGP',
        status: ProjectStatus.active,
        trackingMode: ProjectTrackingMode.expenseOnly,
        totalExpenses: Money.zero(),
        expenseCount: 0,
        totalIncome: Money.zero(),
        incomeCount: 0,
        netProfit: Money.zero(),
        byCategory: const [],
        byAccount: const [],
        byDate: const [],
      ),
    );
  }

  Future<String> createProject({
    required String userId,
    required String name,
    required String currencyCode,
    ProjectTrackingMode trackingMode = ProjectTrackingMode.expenseOnly,
    String? description,
    Money? budgetAmount,
    String colorHex = '#0284C7',
    String icon = 'architecture',
    DateTime? startDate,
    DateTime? targetEndDate,
  }) async {
    final projectId = _uuid.v4();
    final cur = currencyCode.toUpperCase();
    final trimmedDesc = description?.trim().isEmpty == true ? null : description?.trim();
    final dbRow = <String, dynamic>{
      'id': projectId,
      'user_id': userId,
      'name': name.trim(),
      'description': trimmedDesc,
      'currency_code': cur,
      'budget_amount': budgetAmount?.toDbString(),
      'status': ProjectStatus.active.dbValue,
      'tracking_mode': trackingMode.dbValue,
      'color_hex': colorHex,
      'icon': icon,
      'start_date': startDate?.toIso8601String().split('T').first,
      'target_end_date': targetEndDate?.toIso8601String().split('T').first,
    };

    final op = await _syncEngine.enqueueAndTrySync(
      userId: userId,
      type: SyncOpType.tableInsert,
      rpcParams: {'table': 'projects', 'values': dbRow},
    );
    if (op.status == SyncOpStatus.conflict) {
      await _syncEngine.discardConflict(op.id);
      throw Exception(op.lastError ?? 'Failed to create project');
    }

    final summaryRow = <String, dynamic>{
      ...dbRow,
      'total_spent': '0.0000',
      'expense_count': 0,
      'total_income': '0.0000',
      'income_count': 0,
      'net_profit': '0.0000',
      'remaining_budget': budgetAmount?.toDbString(),
      'created_at': DateTime.now().toUtc().toIso8601String(),
    };
    await OfflineCacheHelper.mutateCachedList(
      localDb: _localDb,
      cacheKey: 'projects_$userId',
      transform: (curList) => [summaryRow, ...curList.where((r) => r['id'] != projectId)],
    );
    return projectId;
  }

  Future<void> updateProject({
    required String projectId,
    required String name,
    String? description,
    Money? budgetAmount,
    required ProjectStatus status,
    ProjectTrackingMode? trackingMode,
    String? colorHex,
    String? icon,
  }) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw StateError('Authentication required');
    final values = <String, dynamic>{
      'name': name.trim(),
      'description': description?.trim().isEmpty == true ? null : description?.trim(),
      'budget_amount': budgetAmount?.toDbString(),
      'status': status.dbValue,
      if (trackingMode != null) 'tracking_mode': trackingMode.dbValue,
      'color_hex': ?colorHex,
      'icon': ?icon,
    };

    final op = await _syncEngine.enqueueAndTrySync(
      userId: uid,
      type: SyncOpType.tableUpdate,
      rpcParams: {'table': 'projects', 'id': projectId, 'values': values},
    );
    if (op.status == SyncOpStatus.conflict) {
      await _syncEngine.discardConflict(op.id);
      throw Exception(op.lastError ?? 'Failed to update project');
    }

    await OfflineCacheHelper.mutateCachedList(
      localDb: _localDb,
      cacheKey: 'projects_$uid',
      transform: (curList) => curList.map((r) {
        if (r['id'] != projectId) return r;
        final curCode = (r['currency_code'] as String?) ?? 'EGP';
        final spent = Money.fromDynamic(r['total_spent'], currencyCode: curCode);
        return {
          ...r,
          ...values,
          'remaining_budget': budgetAmount != null ? (budgetAmount - spent).toDbString() : null,
        };
      }).toList(),
    );
  }
}

final projectsRepositoryProvider = Provider<ProjectsRepository>((ref) {
  return ProjectsRepository(
    ref.watch(supabaseClientProvider),
    ref.watch(localDatabaseProvider),
    ref.watch(syncEngineProvider),
    isOnlineCheck: () => ref.read(syncControllerProvider).isOnline,
  );
});

final projectsListProvider = FutureProvider<List<ProjectSummary>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return [];
  return ref.watch(projectsRepositoryProvider).fetchProjects();
});

final activeProjectsProvider = FutureProvider<List<ProjectSummary>>((ref) async {
  final all = await ref.watch(projectsListProvider.future);
  return all.where((p) => p.status == ProjectStatus.active).toList();
});

final projectCostReportProvider =
    FutureProvider.family<ProjectCostReport, String>((ref, projectId) async {
  return ref.watch(projectsRepositoryProvider).fetchProjectReport(projectId);
});
