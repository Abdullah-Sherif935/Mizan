import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/config/supabase_client.dart';
import '../../../domain/financial_engine/money.dart';
import '../../auth/data/auth_repository.dart';
import '../../debts/data/debts_repository.dart';
import '../../sync/data/local_database.dart';
import '../../sync/data/offline_cache_helper.dart';
import '../../sync/data/offline_overlay.dart';
import '../../sync/data/sync_engine.dart';
import '../domain/account_model.dart';

class AccountsRepository {
  AccountsRepository(this._client, this._localDb, {this.isOnlineCheck});

  final SupabaseClient _client;
  final LocalDatabase _localDb;
  final bool Function()? isOnlineCheck;

  bool get _isOnline => isOnlineCheck?.call() ?? true;

  Future<List<FinancialAccount>> fetchAccounts({
    required String userId,
    bool includeArchived = false,
  }) async {
    final base = await OfflineCacheHelper.fetchWithCache<List<FinancialAccount>>(
      localDb: _localDb,
      cacheKey: 'accounts_${userId}_$includeArchived',
      isOnline: _isOnline,
      fetchRemote: () async {
        var query = _client.from('v_account_balances').select();
        if (!includeArchived) {
          query = query.eq('is_archived', false);
        }
        final rows = await query
            .order('is_liability', ascending: true)
            .order('sort_order', ascending: true)
            .order('created_at', ascending: true);
        return (rows as List).cast<Map<String, dynamic>>();
      },
      parse: (raw) => (raw as List)
          .cast<Map<String, dynamic>>()
          .map(FinancialAccount.fromMap)
          .toList(),
      emptyFallback: () => const [],
    );

    final pending = await _localDb.getOperations(
      userId,
      statuses: OfflineOverlay.activePendingStatuses,
    );
    if (pending.isEmpty) return base;

    final rawDebts = await _localDb.readCache('debts_$userId');
    final baseDebts = rawDebts is List
        ? rawDebts.cast<Map<String, dynamic>>().map(DebtRecord.fromMap).toList()
        : const <DebtRecord>[];
    return OfflineOverlay.applyToAccounts(base, pending, baseDebts: baseDebts);
  }

  Future<FinancialAccount?> fetchAccountById(String accountId) async {
    final uid = _client.auth.currentUser?.id;
    if (_isOnline) {
      try {
        final row = await _client
            .from('v_account_balances')
            .select()
            .eq('id', accountId)
            .maybeSingle()
            .timeout(OfflineCacheHelper.defaultTimeout);
        if (row != null) {
          final acc = FinancialAccount.fromMap(row);
          if (uid != null) {
            final pending = await _localDb.getOperations(
              uid,
              statuses: OfflineOverlay.activePendingStatuses,
            );
            if (pending.isNotEmpty) {
              return OfflineOverlay.applyToAccounts([acc], pending).first;
            }
          }
          return acc;
        }
      } catch (_) {
        // Fall back to cached accounts below
      }
    }
    if (uid != null) {
      final list = await fetchAccounts(userId: uid, includeArchived: true);
      for (final a in list) {
        if (a.id == accountId) return a;
      }
      final active = await fetchAccounts(userId: uid, includeArchived: false);
      for (final a in active) {
        if (a.id == accountId) return a;
      }
    }
    return null;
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
    isOnlineCheck: () => ref.read(syncControllerProvider).isOnline,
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
