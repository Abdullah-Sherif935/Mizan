import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/config/supabase_client.dart';
import '../../../domain/financial_engine/money.dart';
import '../../auth/data/auth_repository.dart';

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

/// Cost-tracking dimension ONLY. A Project is NOT a financial account, holds no money,
/// and never generates account balances or transfers.
class ProjectSummary {
  const ProjectSummary({
    required this.id,
    required this.name,
    required this.currencyCode,
    required this.status,
    required this.colorHex,
    required this.totalSpent,
    required this.expenseCount,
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
  final String colorHex;
  final DateTime? startDate;
  final DateTime? targetEndDate;
  final Money totalSpent;
  final int expenseCount;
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
    return ProjectSummary(
      id: map['id'] as String,
      name: map['name'] as String,
      description: map['description'] as String?,
      currencyCode: cur,
      budgetAmount: map['budget_amount'] != null
          ? Money.fromDynamic(map['budget_amount'], currencyCode: cur)
          : null,
      status: ProjectStatus.fromDb((map['status'] as String?) ?? 'active'),
      colorHex: (map['color_hex'] as String?) ?? '#0284C7',
      startDate: map['start_date'] != null ? DateTime.parse(map['start_date'] as String) : null,
      targetEndDate:
          map['target_end_date'] != null ? DateTime.parse(map['target_end_date'] as String) : null,
      totalSpent: Money.fromDynamic(map['total_spent'], currencyCode: cur),
      expenseCount: (map['expense_count'] as num?)?.toInt() ?? 0,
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
    required this.totalExpenses,
    required this.expenseCount,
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
  final Money? budgetAmount;
  final Money totalExpenses;
  final int expenseCount;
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

    return ProjectCostReport(
      projectId: map['project_id'] as String,
      name: map['name'] as String,
      description: map['description'] as String?,
      currencyCode: cur,
      status: ProjectStatus.fromDb((map['status'] as String?) ?? 'active'),
      budgetAmount: map['budget_amount'] != null
          ? Money.fromDynamic(map['budget_amount'], currencyCode: cur)
          : null,
      totalExpenses: Money.fromDynamic(map['total_expenses'], currencyCode: cur),
      expenseCount: (map['expense_count'] as num?)?.toInt() ?? 0,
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
  ProjectsRepository(this._client);
  final SupabaseClient _client;

  Future<List<ProjectSummary>> fetchProjects() async {
    final res = await _client.rpc('get_projects_summary');
    return (res as List)
        .cast<Map<String, dynamic>>()
        .map(ProjectSummary.fromMap)
        .toList();
  }

  Future<ProjectCostReport> fetchProjectReport(String projectId) async {
    final res = await _client.rpc('get_project_cost_report', params: {
      'p_project_id': projectId,
    });
    return ProjectCostReport.fromMap(res as Map<String, dynamic>);
  }

  Future<String> createProject({
    required String userId,
    required String name,
    required String currencyCode,
    String? description,
    Money? budgetAmount,
    String colorHex = '#0284C7',
    DateTime? startDate,
    DateTime? targetEndDate,
  }) async {
    final row = await _client
        .from('projects')
        .insert({
          'user_id': userId,
          'name': name.trim(),
          'description': description?.trim().isEmpty == true ? null : description?.trim(),
          'currency_code': currencyCode.toUpperCase(),
          'budget_amount': budgetAmount?.toDbString(),
          'status': ProjectStatus.active.dbValue,
          'color_hex': colorHex,
          'start_date': startDate?.toIso8601String().split('T').first,
          'target_end_date': targetEndDate?.toIso8601String().split('T').first,
        })
        .select('id')
        .single();
    return row['id'] as String;
  }

  Future<void> updateProject({
    required String projectId,
    required String name,
    String? description,
    Money? budgetAmount,
    required ProjectStatus status,
    String? colorHex,
  }) async {
    await _client.from('projects').update({
      'name': name.trim(),
      'description': description?.trim().isEmpty == true ? null : description?.trim(),
      'budget_amount': budgetAmount?.toDbString(),
      'status': status.dbValue,
      'color_hex': ?colorHex,
    }).eq('id', projectId);
  }
}

final projectsRepositoryProvider = Provider<ProjectsRepository>((ref) {
  return ProjectsRepository(ref.watch(supabaseClientProvider));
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
