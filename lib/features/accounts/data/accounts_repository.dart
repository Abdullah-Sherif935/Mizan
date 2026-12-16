import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/config/supabase_client.dart';
import '../../../domain/financial_engine/money.dart';
import '../../auth/data/auth_repository.dart';
import '../../sync/data/local_database.dart';
import '../../sync/data/sync_engine.dart';
import '../domain/account_model.dart';

class AccountsRepository {
  AccountsRepository(this._client, this._localDb);

  final SupabaseClient _client;
  final LocalDatabase _localDb;

  Future<List<FinancialAccount>> fetchAccounts({
    required String userId,
    bool includeArchived = false,
  }) async {
    try {
      var query = _client.from('v_account_balances').select();
      if (!includeArchived) {
        query = query.eq('is_archived', false);
      }
      final rows = await query
          .order('is_liability', ascending: true)
          .order('sort_order', ascending: true)
          .order('created_at', ascending: true);

      final list = (rows as List).cast<Map<String, dynamic>>();
      await _localDb.saveCache('accounts_${userId}_$includeArchived', list);
      return list.map(FinancialAccount.fromMap).toList();
    } catch (_) {
      final cached = await _localDb.readCache('accounts_${userId}_$includeArchived');
      if (cached is List) {
        return cached
            .cast<Map<String, dynamic>>()
            .map(FinancialAccount.fromMap)
            .toList();
      }
      rethrow;
    }
  }

  Future<FinancialAccount?> fetchAccountById(String accountId) async {
    final row = await _client
        .from('v_account_balances')
        .select()
        .eq('id', accountId)
        .maybeSingle();
    return row == null ? null : FinancialAccount.fromMap(row);
  }

  Future<String> createAccount({
    required String name,
    required FinancialAccountType type,
    required String currencyCode,
    required Money openingBalance,
    bool? isLiability,
    Money? creditLimit,
    String? institutionName,
    String icon = 'account_balance_wallet',
    String colorHex = '#0F766E',
    String? notes,
    bool includeInNetWorth = true,
  }) async {
    final res = await _client.rpc('create_financial_account', params: {
      'p_name': name.trim(),
      'p_account_type': type.dbValue,
      'p_currency_code': currencyCode.toUpperCase(),
      'p_opening_balance': openingBalance.toDbString(),
      'p_is_liability': isLiability ?? (type == FinancialAccountType.creditCard),
      'p_credit_limit': creditLimit?.toDbString(),
      'p_institution_name': institutionName?.trim().isEmpty == true ? null : institutionName?.trim(),
      'p_icon': icon,
      'p_color_hex': colorHex,
      'p_notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
      'p_include_in_net_worth': includeInNetWorth,
    });
    return res.toString();
  }

  Future<void> updateAccount({
    required String accountId,
    required String name,
    required FinancialAccountType type,
    Money? creditLimit,
    String? institutionName,
    String? icon,
    String? colorHex,
    String? notes,
    required bool includeInNetWorth,
  }) async {
    await _client.from('accounts').update({
      'name': name.trim(),
      'account_type': type.dbValue,
      'credit_limit': creditLimit?.toDbString(),
      'institution_name': institutionName?.trim().isEmpty == true ? null : institutionName?.trim(),
      'icon': ?icon,
      'color_hex': ?colorHex,
      'notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
      'include_in_net_worth': includeInNetWorth,
    }).eq('id', accountId);
  }

  Future<void> setArchived({required String accountId, required bool archived}) async {
    await _client
        .from('accounts')
        .update({'is_archived': archived})
        .eq('id', accountId);
  }
}

final accountsRepositoryProvider = Provider<AccountsRepository>((ref) {
  return AccountsRepository(
    ref.watch(supabaseClientProvider),
    ref.watch(localDatabaseProvider),
  );
});

final showArchivedAccountsProvider = NotifierProvider<ShowArchivedAccountsNotifier, bool>(
  ShowArchivedAccountsNotifier.new,
);

class ShowArchivedAccountsNotifier extends Notifier<bool> {
  @override
  bool build() => false;
  void toggle() => state = !state;
  void set(bool v) => state = v;
}

final accountsListProvider = FutureProvider<List<FinancialAccount>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return [];
  final showArchived = ref.watch(showArchivedAccountsProvider);
  return ref
      .watch(accountsRepositoryProvider)
      .fetchAccounts(userId: user.id, includeArchived: showArchived);
});

final activeAccountsProvider = FutureProvider<List<FinancialAccount>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return [];
  return ref
      .watch(accountsRepositoryProvider)
      .fetchAccounts(userId: user.id, includeArchived: false);
});
