import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import '../domain/sync_operation.dart';

/// Local SQLite persistence for offline-first transaction queuing and local caching.
///
/// Uses `sqflite` (SQLite) on Android, iOS, and desktop/tests (via `sqflite_common_ffi`),
/// and automatically falls back to `SharedPreferences` JSON storage on Flutter Web.
class LocalDatabase {
  LocalDatabase({this.databaseFactoryOverride, this.inMemory = false});

  final DatabaseFactory? databaseFactoryOverride;
  final bool inMemory;

  Database? _db;
  static const _webQueueKey = 'mizan_web_sync_queue_v1';
  static const _webCachePrefix = 'mizan_web_cache_';

  Future<Database?> _getDb() async {
    if (kIsWeb) return null;
    if (_db != null) return _db;

    final factory = databaseFactoryOverride ?? databaseFactory;
    final dbPath = inMemory
        ? inMemoryDatabasePath
        : p.join(await factory.getDatabasesPath(), 'mizan_offline.db');

    _db = await factory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE sync_queue (
              id TEXT PRIMARY KEY,
              user_id TEXT NOT NULL,
              idempotency_key TEXT NOT NULL UNIQUE,
              op_type TEXT NOT NULL,
              payload_json TEXT NOT NULL,
              status TEXT NOT NULL,
              retry_count INTEGER NOT NULL DEFAULT 0,
              last_error TEXT,
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL
            )
          ''');
          await db.execute(
            'CREATE INDEX idx_sync_queue_user_status ON sync_queue (user_id, status, created_at)',
          );
          await db.execute('''
            CREATE TABLE kv_cache (
              cache_key TEXT PRIMARY KEY,
              payload_json TEXT NOT NULL,
              updated_at TEXT NOT NULL
            )
          ''');
        },
      ),
    );
    return _db;
  }

  Future<void> upsertOperation(SyncOperation op) async {
    if (kIsWeb) {
      final list = await _readWebQueue();
      final idx = list.indexWhere((o) => o.id == op.id || o.idempotencyKey == op.idempotencyKey);
      if (idx >= 0) {
        list[idx] = op;
      } else {
        list.add(op);
      }
      await _writeWebQueue(list);
      return;
    }

    final db = await _getDb();
    await db!.insert(
      'sync_queue',
      op.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<SyncOperation>> getOperations(String userId, {List<SyncOpStatus>? statuses}) async {
    if (kIsWeb) {
      final list = await _readWebQueue();
      return list.where((o) {
        if (o.userId != userId) return false;
        if (statuses != null && !statuses.contains(o.status)) return false;
        return true;
      }).toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    }

    final db = await _getDb();
    String where = 'user_id = ?';
    final args = <Object>[userId];
    if (statuses != null && statuses.isNotEmpty) {
      final placeholders = List.filled(statuses.length, '?').join(',');
      where += ' AND status IN ($placeholders)';
      args.addAll(statuses.map((s) => s.value));
    }
    final rows = await db!.query(
      'sync_queue',
      where: where,
      whereArgs: args,
      orderBy: 'created_at ASC',
    );
    return rows.map(SyncOperation.fromDbMap).toList();
  }

  Future<void> deleteOperation(String id) async {
    if (kIsWeb) {
      final list = await _readWebQueue();
      list.removeWhere((o) => o.id == id);
      await _writeWebQueue(list);
      return;
    }
    final db = await _getDb();
    await db!.delete('sync_queue', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> saveCache(String key, Object value) async {
    final encoded = jsonEncode(value);
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('$_webCachePrefix$key', encoded);
      return;
    }
    final db = await _getDb();
    await db!.insert(
      'kv_cache',
      {
        'cache_key': key,
        'payload_json': encoded,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<dynamic> readCache(String key) async {
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_webCachePrefix$key');
      return raw == null ? null : jsonDecode(raw);
    }
    final db = await _getDb();
    final rows = await db!.query('kv_cache', where: 'cache_key = ?', whereArgs: [key], limit: 1);
    if (rows.isEmpty) return null;
    return jsonDecode(rows.first['payload_json'] as String);
  }

  /// Wipes locally cached read snapshots on logout to prevent cross-account visibility on shared devices.
  Future<void> clearCache() async {
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      final keys = prefs.getKeys().where((k) => k.startsWith(_webCachePrefix)).toList();
      for (final k in keys) {
        await prefs.remove(k);
      }
      return;
    }
    final db = await _getDb();
    await db!.delete('kv_cache');
  }

  Future<List<SyncOperation>> _readWebQueue() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_webQueueKey);
    if (raw == null || raw.isEmpty) return [];
    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded.map((e) => SyncOperation.fromDbMap(e as Map<String, dynamic>)).toList();
  }

  Future<void> _writeWebQueue(List<SyncOperation> ops) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_webQueueKey, jsonEncode(ops.map((e) => e.toDbMap()).toList()));
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}
