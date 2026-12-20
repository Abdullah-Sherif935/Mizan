import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/config/supabase_client.dart';
import '../../../domain/financial_engine/money.dart';
import '../../auth/data/auth_repository.dart';
import '../../debts/data/debts_repository.dart';
import '../../sync/data/local_database.dart';
import '../../sync/data/offline_cache_helper.dart';
import '../../sync/data/offline_overlay.dart';
import '../../sync/data/sync_engine.dart';
import '../../sync/domain/sync_operation.dart';
import '../domain/account_model.dart';

class AccountsRepository {
  AccountsRepository(this._client, this._localDb, this._syncEngine, {this.isOnlineCheck});

  final SupabaseClient _client;
  final LocalDatabase _localDb;
  final SyncEngine _syncEngine;
  final bool Function()? isOnlineCheck;
  static const _uuid = Uuid();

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
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw StateError('Authentication required');
    final accountId = _uuid.v4();
    final cur = currencyCode.toUpperCase();
    final liability = isLiability ?? (type == FinancialAccountType.creditCard);
    final trimmedName = name.trim();
    final trimmedInst = institutionName?.trim().isEmpty == true ? null : institutionName?.trim();
    final trimmedNotes = notes?.trim().isEmpty == true ? null : notes?.trim();

    final op = await _syncEngine.enqueueAndTrySync(
      userId: uid,
      type: SyncOpType.createFinancialAccount,
      rpcParams: {
        'p_account_id': accountId,
        'p_name': trimmedName,
        'p_account_type': type.dbValue,
        'p_currency_code': cur,
        'p_opening_balance': openingBalance.toDbString(),
        'p_is_liability': liability,
        'p_credit_limit': creditLimit?.toDbString(),
        'p_institution_name': trimmedInst,
        'p_icon': icon,
        'p_color_hex': colorHex,
        'p_notes': trimmedNotes,
        'p_include_in_net_worth': includeInNetWorth,
      },
    );
    if (op.status == SyncOpStatus.conflict) {
      await _syncEngine.discardConflict(op.id);
      throw Exception(op.lastError ?? 'Failed to create account');
    }

    final localRow = <String, dynamic>{
      'id': accountId,
      'user_id': uid,
      'ledger_account_id': 'pending_ledger_$accountId',
      'name': trimmedName,
      'account_type': type.dbValue,
      'currency_code': cur,
      'is_liability': liability,
      'opening_balance': openingBalance.toDbString(),
      'balance': openingBalance.toDbString(),
      'amount_owed': openingBalance.isNegative ? openingBalance.abs().toDbString() : '0.0000',
      'is_archived': false,
      'include_in_net_worth': includeInNetWorth,
      'icon': icon,
      'color_hex': colorHex,
      'sort_order': 999,
      'credit_limit': creditLimit?.toDbString(),
      'institution_name': trimmedInst,
      'notes': trimmedNotes,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    };

    for (final incArch in const [false, true]) {
      await OfflineCacheHelper.mutateCachedList(
        localDb: _localDb,
        cacheKey: 'accounts_${uid}_$incArch',
        transform: (curList) => [...curList.where((r) => r['id'] != accountId), localRow],
      );
    }
    return accountId;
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
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw StateError('Authentication required');
    final values = <String, dynamic>{
      'name': name.trim(),
      'account_type': type.dbValue,
      'credit_limit': creditLimit?.toDbString(),
      'institution_name': institutionName?.trim().isEmpty == true ? null : institutionName?.trim(),
      'icon': ?icon,
      'color_hex': ?colorHex,
      'notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
      'include_in_net_worth': includeInNetWorth,
    };

    final op = await _syncEngine.enqueueAndTrySync(
      userId: uid,
      type: SyncOpType.tableUpdate,
      rpcParams: {'table': 'accounts', 'id': accountId, 'values': values},
    );
    if (op.status == SyncOpStatus.conflict) {
      await _syncEngine.discardConflict(op.id);
      throw Exception(op.lastError ?? 'Failed to update account');
    }

    for (final incArch in const [false, true]) {
      await OfflineCacheHelper.mutateCachedList(
        localDb: _localDb,
        cacheKey: 'accounts_${uid}_$incArch',
        transform: (curList) => curList.map((r) {
          if (r['id'] != accountId) return r;
          return {...r, ...values};
        }).toList(),
      );
    }
  }

  Future<void> setArchived({required String accountId, required bool archived}) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw StateError('Authentication required');
    final op = await _syncEngine.enqueueAndTrySync(
      userId: uid,
      type: SyncOpType.tableUpdate,
      rpcParams: {
        'table': 'accounts',
        'id': accountId,
        'values': {'is_archived': archived},
      },
    );
    if (op.status == SyncOpStatus.conflict) {
      await _syncEngine.discardConflict(op.id);
      throw Exception(op.lastError ?? 'Failed to archive account');
    }

    await OfflineCacheHelper.mutateCachedList(
      localDb: _localDb,
      cacheKey: 'accounts_${uid}_true',
      transform: (curList) => curList.map((r) {
        if (r['id'] != accountId) return r;
        return {...r, 'is_archived': archived};
      }).toList(),
    );
    await OfflineCacheHelper.mutateCachedList(
      localDb: _localDb,
      cacheKey: 'accounts_${uid}_false',
      transform: (curList) =>
          archived ? curList.where((r) => r['id'] != accountId).toList() : curList,
    );
  }
}

final accountsRepositoryProvider = Provider<AccountsRepository>((ref) {
  return AccountsRepository(
    ref.watch(supabaseClientProvider),
    ref.watch(localDatabaseProvider),
    ref.watch(syncEngineProvider),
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
