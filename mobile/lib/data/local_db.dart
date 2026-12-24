import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

import '../models/lap.dart';

/// Capa de persistencia local SQLite (Offline-First).
///
/// - En Android/iOS usa `sqflite` nativo directamente.
/// - En Web (Chrome) usa `databaseFactoryFfiWebNoWebWorker` (WASM + IndexedDB sin
///   depender de SharedWorker, evitando bloqueos en `flutter run -d chrome`).
/// - Si el navegador bloquea WASM/IndexedDB, usa un fallback seguro en memoria
///   para que la interfaz 3D y el Leaderboard jamás se queden colgados.
class LocalDb {
  LocalDb._();
  static final LocalDb instance = LocalDb._();

  Database? _db;
  bool _useMemoryFallback = false;
  final Map<String, LapEntry> _memLaps = {};
  final Map<String, String> _memSyncMeta = {};

  bool get usingMemoryFallback => _useMemoryFallback;

  Future<Database?> _tryDatabase() async {
    if (_useMemoryFallback) return null;
    if (_db != null) return _db!;
    try {
      _db = await _open().timeout(const Duration(seconds: 5));
      return _db!;
    } catch (e) {
      debugPrint('LocalDb: SQLite no disponible ($e), usando almacén local en memoria.');
      _useMemoryFallback = true;
      return null;
    }
  }

  Future<Database> _open() async {
    if (kIsWeb) {
      databaseFactory = databaseFactoryFfiWebNoWebWorker;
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
    final db = await _tryDatabase();
    if (db == null) {
      _memLaps.putIfAbsent(lap.id, () => lap);
      return;
    }
    await db.insert(
      'laps',
      lap.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  /// Devuelve todas las vueltas pendientes de sincronizar hacia `POST /sync/batch`.
  Future<List<LapEntry>> getPendingLaps() async {
    final db = await _tryDatabase();
    if (db == null) {
      final list = _memLaps.values
          .where((l) => l.syncStatus == SyncStatus.pending && !l.isRemoteCache)
          .toList()
        ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
      return list;
    }
    final rows = await db.query(
      'laps',
      where: 'sync_status = ? AND is_remote_cache = 0',
      whereArgs: [SyncStatus.pending.wireValue],
      orderBy: 'recorded_at ASC',
    );
    return rows.map(LapEntry.fromDbMap).toList();
  }

  Future<int> countPendingLaps() async {
    final db = await _tryDatabase();
    if (db == null) {
      return _memLaps.values
          .where((l) => l.syncStatus == SyncStatus.pending && !l.isRemoteCache)
          .length;
    }
    final result = await db.rawQuery(
      "SELECT COUNT(*) AS cnt FROM laps WHERE sync_status = 'pending' AND is_remote_cache = 0",
    );
    if (result.isEmpty) return 0;
    return (result.first['cnt'] as num?)?.toInt() ?? 0;
  }

  /// Marca un conjunto de UUIDs como `synced`.
  Future<void> markLapsSynced(List<String> ids) async {
    if (ids.isEmpty) return;
    final now = DateTime.now().toUtc();
    final db = await _tryDatabase();
    if (db == null) {
      for (final id in ids) {
        final prev = _memLaps[id];
        if (prev != null) {
          _memLaps[id] = LapEntry(
            id: prev.id,
            trackId: prev.trackId,
            driverId: prev.driverId,
            driverName: prev.driverName,
            lapMs: prev.lapMs,
            syncStatus: SyncStatus.synced,
            errorReason: null,
            recordedAt: prev.recordedAt,
            updatedAt: now,
            isRemoteCache: prev.isRemoteCache,
          );
        }
      }
      return;
    }
    final batch = db.batch();
    final nowIso = now.toIso8601String();
    for (final id in ids) {
      batch.update(
        'laps',
        {
          'sync_status': SyncStatus.synced.wireValue,
          'error_reason': null,
          'updated_at': nowIso,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
    }
    await batch.commit(noResult: true);
  }

  /// Marca una vuelta como `rejected` conservando el motivo devuelto por el backend.
  Future<void> markLapRejected(String id, String reason) async {
    final now = DateTime.now().toUtc();
    final db = await _tryDatabase();
    if (db == null) {
      final prev = _memLaps[id];
      if (prev != null) {
        _memLaps[id] = LapEntry(
          id: prev.id,
          trackId: prev.trackId,
          driverId: prev.driverId,
          driverName: prev.driverName,
          lapMs: prev.lapMs,
          syncStatus: SyncStatus.rejected,
          errorReason: reason,
          recordedAt: prev.recordedAt,
          updatedAt: now,
          isRemoteCache: prev.isRemoteCache,
        );
      }
      return;
    }
    await db.update(
      'laps',
      {
        'sync_status': SyncStatus.rejected.wireValue,
        'error_reason': reason,
        'updated_at': now.toIso8601String(),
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
    final db = await _tryDatabase();
    if (db == null) {
      for (final entry in remoteEntries) {
        final driverId = entry['driver_id'] as String;
        final driverName = entry['driver_name'] as String;
        final bestLapMs = (entry['best_lap_ms'] as num).toInt();
        final updatedAt = DateTime.parse(entry['updated_at'] as String).toUtc();
        final syntheticId = 'remote-best::$trackId::$driverId';
        _memLaps[syntheticId] = LapEntry(
          id: syntheticId,
          trackId: trackId,
          driverId: driverId,
          driverName: driverName,
          lapMs: bestLapMs,
          syncStatus: SyncStatus.synced,
          errorReason: null,
          recordedAt: updatedAt,
          updatedAt: updatedAt,
          isRemoteCache: true,
        );
      }
      return;
    }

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
    final db = await _tryDatabase();
    if (db == null) {
      final list = _memLaps.values
          .where((l) => l.trackId == trackId && !l.isRemoteCache)
          .toList()
        ..sort((a, b) => b.recordedAt.compareTo(a.recordedAt));
      return list;
    }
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
    final db = await _tryDatabase();
    if (db == null) {
      final entries = _memLaps.values.where((l) => l.trackId == trackId).toList();
      return computeLocalLeaderboard(entries);
    }
    final rows = await db.query(
      'laps',
      where: 'track_id = ?',
      whereArgs: [trackId],
    );
    final entries = rows.map(LapEntry.fromDbMap).toList();
    return computeLocalLeaderboard(entries);
  }

  Future<String?> getLastSyncTimestamp(String trackId) async {
    final db = await _tryDatabase();
    if (db == null) return _memSyncMeta[trackId];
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
    final db = await _tryDatabase();
    if (db == null) {
      _memSyncMeta[trackId] = isoTimestamp;
      return;
    }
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
