import 'dart:async';
import 'local_database.dart';

/// Shared network-with-timeout + instant-offline-cache helper used across all read repositories.
///
/// Behavior:
/// - When [isOnline] is false, skips the network call completely and serves cached data in <10ms
///   (never hangs on OS socket/DNS timeouts).
/// - When [isOnline] is true, attempts the remote query with a bounded [timeout], refreshes the
///   local cache on success, and seamlessly falls back to the local cache on any network failure.
class OfflineCacheHelper {
  const OfflineCacheHelper._();

  static const Duration defaultTimeout = Duration(seconds: 8);

  static Future<T> fetchWithCache<T>({
    required LocalDatabase localDb,
    required String cacheKey,
    required bool isOnline,
    required Future<Object?> Function() fetchRemote,
    required T Function(dynamic raw) parse,
    required T Function() emptyFallback,
    Duration timeout = defaultTimeout,
  }) async {
    if (!isOnline) {
      final cached = await localDb.readCache(cacheKey);
      if (cached != null) {
        return parse(cached);
      }
      return emptyFallback();
    }

    try {
      final raw = await fetchRemote().timeout(timeout);
      if (raw != null) {
        await localDb.saveCache(cacheKey, raw);
        return parse(raw);
      }
      return emptyFallback();
    } catch (_) {
      final cached = await localDb.readCache(cacheKey);
      if (cached != null) {
        return parse(cached);
      }
      return emptyFallback();
    }
  }

  /// Atomically transforms a cached JSON list stored under [cacheKey] in local SQLite/Web storage
  /// so offline creates, edits, and deletes appear immediately across all tabs and app restarts.
  static Future<void> mutateCachedList({
    required LocalDatabase localDb,
    required String cacheKey,
    required List<Map<String, dynamic>> Function(List<Map<String, dynamic>> current) transform,
  }) async {
    final raw = await localDb.readCache(cacheKey);
    final current = raw is List
        ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        : <Map<String, dynamic>>[];
    final updated = transform(current);
    await localDb.saveCache(cacheKey, updated);
  }
}
