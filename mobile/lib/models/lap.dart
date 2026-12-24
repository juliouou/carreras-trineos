/// Constantes compartidas con las reglas de dominio del backend Rust.
const int kMinValidLapMs = 40000;
const List<int> kF1Points = [25, 18, 15, 12, 10, 8, 6, 4, 2, 1];

/// Formatea milisegundos como `mm:ss.mmm`.
String formatLapMs(int lapMs) {
  final safeMs = lapMs < 0 ? 0 : lapMs;
  final minutes = safeMs ~/ 60000;
  final seconds = (safeMs % 60000) ~/ 1000;
  final millis = safeMs % 1000;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  final mmm = millis.toString().padLeft(3, '0');
  return '$mm:$ss.$mmm';
}

/// Estado de sincronización offline-first de una vuelta en SQLite local.
enum SyncStatus { pending, synced, rejected }

extension SyncStatusX on SyncStatus {
  String get wireValue {
    switch (this) {
      case SyncStatus.pending:
        return 'pending';
      case SyncStatus.synced:
        return 'synced';
      case SyncStatus.rejected:
        return 'rejected';
    }
  }

  static SyncStatus fromWire(String raw) {
    switch (raw) {
      case 'synced':
        return SyncStatus.synced;
      case 'rejected':
        return SyncStatus.rejected;
      default:
        return SyncStatus.pending;
    }
  }
}

/// Registro local de vuelta almacenado en SQLite.
class LapEntry {
  final String id;
  final String trackId;
  final String driverId;
  final String driverName;
  final int lapMs;
  final SyncStatus syncStatus;
  final String? errorReason;
  final DateTime recordedAt;
  final DateTime updatedAt;
  final bool isRemoteCache;

  const LapEntry({
    required this.id,
    required this.trackId,
    required this.driverId,
    required this.driverName,
    required this.lapMs,
    required this.syncStatus,
    this.errorReason,
    required this.recordedAt,
    required this.updatedAt,
    this.isRemoteCache = false,
  });

  Map<String, Object?> toDbMap() => {
        'id': id,
        'track_id': trackId,
        'driver_id': driverId,
        'driver_name': driverName,
        'lap_ms': lapMs,
        'sync_status': syncStatus.wireValue,
        'error_reason': errorReason,
        'recorded_at': recordedAt.toUtc().toIso8601String(),
        'updated_at': updatedAt.toUtc().toIso8601String(),
        'is_remote_cache': isRemoteCache ? 1 : 0,
      };

  factory LapEntry.fromDbMap(Map<String, Object?> map) => LapEntry(
        id: map['id'] as String,
        trackId: map['track_id'] as String,
        driverId: map['driver_id'] as String,
        driverName: map['driver_name'] as String,
        lapMs: (map['lap_ms'] as num).toInt(),
        syncStatus: SyncStatusX.fromWire(map['sync_status'] as String),
        errorReason: map['error_reason'] as String?,
        recordedAt: DateTime.parse(map['recorded_at'] as String).toUtc(),
        updatedAt: DateTime.parse(map['updated_at'] as String).toUtc(),
        isRemoteCache: ((map['is_remote_cache'] as num?) ?? 0) == 1,
      );

  Map<String, dynamic> toApiJson() => {
        'id': id,
        'track_id': trackId,
        'driver_id': driverId,
        'driver_name': driverName,
        'lap_ms': lapMs,
        'recorded_at': recordedAt.toUtc().toIso8601String(),
      };
}

/// Fila calculada localmente para la pantalla de Leaderboard (Offline-First).
class LeaderboardRow {
  final int position;
  final String driverId;
  final String driverName;
  final int bestLapMs;
  final int points;
  final int lapsCount;
  final bool hasPending;

  const LeaderboardRow({
    required this.position,
    required this.driverId,
    required this.driverName,
    required this.bestLapMs,
    required this.points,
    required this.lapsCount,
    required this.hasPending,
  });
}

/// Función pura que calcula la clasificación estilo F1 a partir de vueltas locales.
/// Reutilizada tanto por `LocalDb` como por las pruebas unitarias.
List<LeaderboardRow> computeLocalLeaderboard(List<LapEntry> laps) {
  final valid = laps.where((l) => l.syncStatus != SyncStatus.rejected).toList();
  final Map<String, _Agg> grouped = {};

  for (final lap in valid) {
    final existing = grouped[lap.driverId];
    if (existing == null) {
      grouped[lap.driverId] = _Agg(
        driverId: lap.driverId,
        driverName: lap.driverName,
        bestLapMs: lap.lapMs,
        bestRecordedAt: lap.recordedAt,
        lapsCount: 1,
        hasPending: lap.syncStatus == SyncStatus.pending,
      );
    } else {
      existing.lapsCount += 1;
      existing.hasPending =
          existing.hasPending || lap.syncStatus == SyncStatus.pending;
      if (lap.lapMs < existing.bestLapMs ||
          (lap.lapMs == existing.bestLapMs &&
              lap.recordedAt.isBefore(existing.bestRecordedAt))) {
        existing.bestLapMs = lap.lapMs;
        existing.bestRecordedAt = lap.recordedAt;
        existing.driverName = lap.driverName;
      }
    }
  }

  final sorted = grouped.values.toList()
    ..sort((a, b) {
      final c = a.bestLapMs.compareTo(b.bestLapMs);
      if (c != 0) return c;
      return a.bestRecordedAt.compareTo(b.bestRecordedAt);
    });

  return List.generate(sorted.length, (idx) {
    final item = sorted[idx];
    final pts = idx < kF1Points.length ? kF1Points[idx] : 0;
    return LeaderboardRow(
      position: idx + 1,
      driverId: item.driverId,
      driverName: item.driverName,
      bestLapMs: item.bestLapMs,
      points: pts,
      lapsCount: item.lapsCount,
      hasPending: item.hasPending,
    );
  });
}

class _Agg {
  final String driverId;
  String driverName;
  int bestLapMs;
  DateTime bestRecordedAt;
  int lapsCount;
  bool hasPending;

  _Agg({
    required this.driverId,
    required this.driverName,
    required this.bestLapMs,
    required this.bestRecordedAt,
    required this.lapsCount,
    required this.hasPending,
  });
}
