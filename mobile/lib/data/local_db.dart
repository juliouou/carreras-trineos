import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

import '../models/lap.dart';

/// Capa de persistencia local SQLite (Offline-First).
///
/// - En Android/iOS usa `sqflite` nativo directamente.
/// - En Web (Chrome) usa `sqflite_common_ffi_web` respaldado por WebAssembly + IndexedDB.
/// - Toda vuelta se guarda primero aquí con `sync_status = 'pending'`.
/// - El Leaderboard lee siempre primero de esta base local.
class LocalDb {
  LocalDb._();
  static final LocalDb instance = LocalDb._();

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _open();
    return _db!;
  }

  Future<Database> _open() async {
    if (kIsWeb) {
      databaseFactory = databaseFactoryFfiWeb;
      return databaseFactory.openDatabase(
        'carreras_trineos.db',
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: _onCreate,
        ),
      );
    }

    final dbDir = await getDatabasesPath();
    final dbPath = p.join(dbDir, 'carreras_trineos.db');
    return openDatabase(
      dbPath,
      version: 1,
      onCreate: _onCreate,
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE laps (
        id TEXT PRIMARY KEY,
        track_id TEXT NOT NULL,
        driver_id TEXT NOT NULL,
        driver_name TEXT NOT NULL,
        lap_ms INTEGER NOT NULL,
        sync_status TEXT NOT NULL,
        error_reason TEXT,
        recorded_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        is_remote_cache INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE INDEX idx_local_laps_track ON laps (track_id, sync_status)
    ''');
    await db.execute('''
      CREATE TABLE sync_meta (
        track_id TEXT PRIMARY KEY,
        last_updated_after TEXT NOT NULL
      )
    ''');
  }

  /// Guarda una vuelta al instante con `sync_status = 'pending'`.
  Future<void> insertLocalLap(LapEntry lap) async {
    final db = await database;
    await db.insert(
      'laps',
      lap.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  /// Devuelve todas las vueltas pendientes de sincronizar hacia `POST /sync/batch`.
  Future<List<LapEntry>> getPendingLaps() async {
    final db = await database;
    final rows = await db.query(
      'laps',
      where: 'sync_status = ? AND is_remote_cache = 0',
      whereArgs: [SyncStatus.pending.wireValue],
      orderBy: 'recorded_at ASC',
    );
    return rows.map(LapEntry.fromDbMap).toList();
  }

  Future<int> countPendingLaps() async {
    final db = await database;
    final result = await db.rawQuery(
      "SELECT COUNT(*) AS cnt FROM laps WHERE sync_status = 'pending' AND is_remote_cache = 0",
    );
    if (result.isEmpty) return 0;
    return (result.first['cnt'] as num?)?.toInt() ?? 0;
  }

  /// Marca un conjunto de UUIDs como `synced`.
  Future<void> markLapsSynced(List<String> ids) async {
    if (ids.isEmpty) return;
    final db = await database;
    final batch = db.batch();
    final now = DateTime.now().toUtc().toIso8601String();
    for (final id in ids) {
      batch.update(
        'laps',
        {
          'sync_status': SyncStatus.synced.wireValue,
          'error_reason': null,
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
    }
    await batch.commit(noResult: true);
  }

  /// Marca una vuelta como `rejected` conservando el motivo devuelto por el backend.
  Future<void> markLapRejected(String id, String reason) async {
    final db = await database;
    await db.update(
      'laps',
      {
        'sync_status': SyncStatus.rejected.wireValue,
        'error_reason': reason,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Actualiza la caché local con cambios descargados de `GET /leaderboard?updated_after=...`.
  Future<void> upsertRemoteLeaderboardEntries({
    required String trackId,
    required List<Map<String, dynamic>> remoteEntries,
  }) async {
    if (remoteEntries.isEmpty) return;
    final db = await database;
    final batch = db.batch();

    for (final entry in remoteEntries) {
      final driverId = entry['driver_id'] as String;
      final driverName = entry['driver_name'] as String;
      final bestLapMs = (entry['best_lap_ms'] as num).toInt();
      final updatedAt = entry['updated_at'] as String;
      final syntheticId = 'remote-best::$trackId::$driverId';

      batch.insert(
        'laps',
        {
          'id': syntheticId,
          'track_id': trackId,
          'driver_id': driverId,
          'driver_name': driverName,
          'lap_ms': bestLapMs,
          'sync_status': SyncStatus.synced.wireValue,
          'error_reason': null,
          'recorded_at': updatedAt,
          'updated_at': updatedAt,
          'is_remote_cache': 1,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    await batch.commit(noResult: true);
  }

  /// Lee todas las vueltas de un circuito (incluyendo pending, synced y rejected)
  /// excluyendo snapshots sintéticos del servidor para el historial detallado.
  Future<List<LapEntry>> getRecordedLapsByTrack(String trackId) async {
    final db = await database;
    final rows = await db.query(
      'laps',
      where: 'track_id = ? AND is_remote_cache = 0',
      whereArgs: [trackId],
      orderBy: 'recorded_at DESC',
    );
    return rows.map(LapEntry.fromDbMap).toList();
  }

  /// Lee siempre primero de SQLite local para construir el Leaderboard offline-first.
  Future<List<LeaderboardRow>> getLocalLeaderboard(String trackId) async {
    final db = await database;
    final rows = await db.query(
      'laps',
      where: 'track_id = ?',
      whereArgs: [trackId],
    );
    final entries = rows.map(LapEntry.fromDbMap).toList();
    return computeLocalLeaderboard(entries);
  }

  Future<String?> getLastSyncTimestamp(String trackId) async {
    final db = await database;
    final rows = await db.query(
      'sync_meta',
      where: 'track_id = ?',
      whereArgs: [trackId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['last_updated_after'] as String?;
  }

  Future<void> setLastSyncTimestamp(String trackId, String isoTimestamp) async {
    final db = await database;
    await db.insert(
      'sync_meta',
      {
        'track_id': trackId,
        'last_updated_after': isoTimestamp,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}
