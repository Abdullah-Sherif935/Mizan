import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/config/supabase_client.dart';
import '../../auth/data/auth_repository.dart';
import '../../sync/data/local_database.dart';
import '../../sync/data/offline_cache_helper.dart';
import '../../sync/data/sync_engine.dart';

enum CategoryType {
  income('income'),
  expense('expense');

  const CategoryType(this.dbValue);
  final String dbValue;

  static CategoryType fromDb(String v) =>
      v == 'income' ? CategoryType.income : CategoryType.expense;
}

class CategoryModel {
  const CategoryModel({
    required this.id,
    required this.userId,
    required this.name,
    required this.type,
    required this.icon,
    required this.colorHex,
    required this.isSystem,
    required this.isArchived,
    required this.sortOrder,
    this.nameAr,
  });

  final String id;
  final String userId;
  final String name;
  final String? nameAr;
  final CategoryType type;
  final String icon;
  final String colorHex;
  final bool isSystem;
  final bool isArchived;
  final int sortOrder;

  String localizedName(bool isArabic) =>
      isArabic && nameAr != null && nameAr!.trim().isNotEmpty ? nameAr! : name;

  factory CategoryModel.fromMap(Map<String, dynamic> map) {
    return CategoryModel(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      name: map['name'] as String,
      nameAr: map['name_ar'] as String?,
      type: CategoryType.fromDb(map['category_type'] as String),
      icon: (map['icon'] as String?) ?? 'category',
      colorHex: (map['color_hex'] as String?) ?? '#475569',
      isSystem: (map['is_system'] as bool?) ?? false,
      isArchived: (map['is_archived'] as bool?) ?? false,
      sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
    );
  }
}

class CategoriesRepository {
  CategoriesRepository(this._client, this._localDb, {this.isOnlineCheck});
  final SupabaseClient _client;
  final LocalDatabase _localDb;
  final bool Function()? isOnlineCheck;

  bool get _isOnline => isOnlineCheck?.call() ?? true;

  Future<List<CategoryModel>> fetchCategories({bool includeArchived = false}) async {
    final uid = _client.auth.currentUser?.id ?? 'anon';
    return OfflineCacheHelper.fetchWithCache<List<CategoryModel>>(
      localDb: _localDb,
      cacheKey: 'categories_${uid}_$includeArchived',
      isOnline: _isOnline,
      fetchRemote: () async {
        var query = _client.from('categories').select();
        if (!includeArchived) {
          query = query.eq('is_archived', false);
        }
        final rows = await query
            .order('category_type', ascending: true)
            .order('sort_order', ascending: true)
            .order('name', ascending: true);
        return (rows as List).cast<Map<String, dynamic>>();
      },
      parse: (raw) => (raw as List)
          .cast<Map<String, dynamic>>()
          .map(CategoryModel.fromMap)
          .toList(),
      emptyFallback: () => const [],
    );
  }

  Future<CategoryModel> createCategory({
    required String userId,
    required String name,
    String? nameAr,
    required CategoryType type,
    String icon = 'category',
    String colorHex = '#0F766E',
  }) async {
    final row = await _client.from('categories').insert({
      'user_id': userId,
      'name': name.trim(),
      'name_ar': nameAr?.trim().isEmpty == true ? null : nameAr?.trim(),
      'category_type': type.dbValue,
      'icon': icon,
      'color_hex': colorHex,
      'is_system': false,
    }).select().single();
    return CategoryModel.fromMap(row);
  }

  Future<void> updateCategory({
    required String id,
    required String name,
    String? nameAr,
    String? colorHex,
    bool? isArchived,
  }) async {
    await _client.from('categories').update({
      'name': name.trim(),
      'name_ar': nameAr?.trim().isEmpty == true ? null : nameAr?.trim(),
      'color_hex': ?colorHex,
      'is_archived': ?isArchived,
    }).eq('id', id);
  }
}

final categoriesRepositoryProvider = Provider<CategoriesRepository>((ref) {
  return CategoriesRepository(
    ref.watch(supabaseClientProvider),
    ref.watch(localDatabaseProvider),
    isOnlineCheck: () => ref.read(syncControllerProvider).isOnline,
  );
});

final categoriesProvider = FutureProvider<List<CategoryModel>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return [];
  return ref.watch(categoriesRepositoryProvider).fetchCategories();
});
