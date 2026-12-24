import 'package:flutter/material.dart';

import '../data/local_db.dart';
import '../data/sync_service.dart';
import '../models/lap.dart';
import '../models/racer.dart';
import '../models/track.dart';

/// Pantalla de Leaderboard Offline-First:
/// - Lee SIEMPRE primero de SQLite local.
/// - Botón "Sincronizar" envía `pending` a `POST /sync/batch`, actualiza estado a
///   `synced` o `rejected`, y descarga cambios desde `GET /leaderboard?updated_after=...`.
/// - Incluye botón "Probar idempotencia" para reenviar el mismo UUID a `POST /laps`.
class LeaderboardScreen extends StatefulWidget {
  const LeaderboardScreen({
    super.key,
    required this.selectedTrack,
    required this.onTrackChanged,
    required this.syncService,
    required this.refreshTick,
    required this.onSyncCompleted,
  });

  final RaceTrack selectedTrack;
  final ValueChanged<RaceTrack> onTrackChanged;
  final SyncService syncService;
  final int refreshTick;
  final Future<void> Function() onSyncCompleted;

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  List<LeaderboardRow> _leaderboard = [];
  List<LapEntry> _recordedLaps = [];
  String? _lastSyncCursor;
  bool _loading = true;
  bool _syncing = false;
  String? _lastStatusMessage;

  @override
  void initState() {
    super.initState();
    _loadLocalData();
  }

  @override
  void didUpdateWidget(covariant LeaderboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedTrack.id != widget.selectedTrack.id ||
        oldWidget.refreshTick != widget.refreshTick) {
      _loadLocalData();
    }
  }

  /// Lectura garantizada desde SQLite local (Offline-First).
  Future<void> _loadLocalData() async {
    setState(() => _loading = true);
    final trackId = widget.selectedTrack.id;
    final rows = await LocalDb.instance.getLocalLeaderboard(trackId);
    final laps = await LocalDb.instance.getRecordedLapsByTrack(trackId);
    final cursor = await LocalDb.instance.getLastSyncTimestamp(trackId);

    if (!mounted) return;
    setState(() {
      _leaderboard = rows;
      _recordedLaps = laps;
      _lastSyncCursor = cursor;
      _loading = false;
    });
  }

  Future<void> _handleSync() async {
    setState(() => _syncing = true);
    final report = await widget.syncService.syncAll(widget.selectedTrack.id);
    await _loadLocalData();
    await widget.onSyncCompleted();

    if (!mounted) return;
    setState(() {
      _syncing = false;
      _lastStatusMessage = report.message;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: report.success
            ? const Color(0xFF047857)
            : (report.offline ? const Color(0xFFB45309) : const Color(0xFFB91C1C)),
        content: Text(report.message),
      ),
    );
  }

  Future<void> _checkIdempotency(LapEntry lap) async {
    final result = await widget.syncService.resendLapForIdempotencyTest(lap);
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        title: Row(
          children: [
            Icon(
              result.duplicate ? Icons.verified : Icons.info_outline,
              color: result.duplicate ? const Color(0xFF34D399) : const Color(0xFFFBBF24),
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Prueba de Idempotencia',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('UUID reenviado:\n${lap.id}',
                style: const TextStyle(color: Colors.white70, fontSize: 12)),
            const SizedBox(height: 10),
            Text(
              'HTTP ${result.statusCode}  •  duplicate: ${result.duplicate}',
              style: const TextStyle(
                color: Color(0xFF38BDF8),
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(result.message, style: const TextStyle(color: Colors.white)),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Entendido'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pendingCount = _recordedLaps
        .where((l) => l.syncStatus == SyncStatus.pending)
        .length;

    return RefreshIndicator(
      onRefresh: _loadLocalData,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          // Encabezado offline-first + botón Sincronizar
          Card(
            color: const Color(0xFF0F172A),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: Colors.white12),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.storage, color: Color(0xFF38BDF8), size: 20),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Fuente: SQLite Local (Offline-First)',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      Chip(
                        label: Text('$pendingCount pending'),
                        backgroundColor: pendingCount > 0
                            ? const Color(0xFF78350F)
                            : const Color(0xFF064E3B),
                        labelStyle: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _lastSyncCursor == null
                        ? 'Último cursor updated_after: nunca sincronizado'
                        : 'Último cursor updated_after: $_lastSyncCursor',
                    style: const TextStyle(color: Colors.white60, fontSize: 11),
                  ),
                  if (_lastStatusMessage != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white10,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _lastStatusMessage!,
                        style: const TextStyle(color: Colors.white, fontSize: 12),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: FilledButton.icon(
                      onPressed: _syncing ? null : _handleSync,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0284C7),
                      ),
                      icon: _syncing
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.sync),
                      label: Text(
                        _syncing ? 'Sincronizando...' : 'Sincronizar',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          // Filtro por circuito
          SizedBox(
            height: 38,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: kRaceTracks.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final track = kRaceTracks[index];
                final active = track.id == widget.selectedTrack.id;
                return ChoiceChip(
                  selected: active,
                  label: Text(track.name),
                  onSelected: (_) => widget.onTrackChanged(track),
                  selectedColor: const Color(0xFF0284C7),
                  backgroundColor: Colors.white10,
                  labelStyle: TextStyle(
                    color: active ? Colors.white : Colors.white70,
                    fontSize: 12,
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          // Tabla de posiciones estilo F1
          Text(
            'Clasificación — ${widget.selectedTrack.name}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          if (_loading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(),
              ),
            )
          else if (_leaderboard.isEmpty)
            const Card(
              color: Color(0xFF0F172A),
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  'Aún no hay vueltas válidas en este circuito. Ve a "Carrera 3D" y registra una vuelta.',
                  style: TextStyle(color: Colors.white70),
                  textAlign: TextAlign.center,
                ),
              ),
            )
          else
            ..._leaderboard.map((row) {
              final racer = findRacerById(row.driverId);
              return Card(
                color: const Color(0xFF0F172A),
                margin: const EdgeInsets.only(bottom: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                    color: row.position == 1
                        ? const Color(0xFFF59E0B)
                        : Colors.white12,
                  ),
                ),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: racer.chassisColor,
                    foregroundColor: Colors.white,
                    child: Text(
                      'P${row.position}',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  title: Row(
                    children: [
                      Flexible(
                        child: Text(
                          row.driverName,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (row.hasPending) ...[
                        const SizedBox(width: 6),
                        const Icon(Icons.schedule, size: 15, color: Color(0xFFFBBF24)),
                      ],
                    ],
                  ),
                  subtitle: Text(
                    'Mejor: ${formatLapMs(row.bestLapMs)} (${row.bestLapMs} ms) • ${row.lapsCount} vuelta(s)',
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                  trailing: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E293B),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${row.points} PTS',
                      style: const TextStyle(
                        color: Color(0xFF38BDF8),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              );
            }),
          const SizedBox(height: 16),
          // Historial de vueltas registradas localmente (pending / synced / rejected)
          const Text(
            'Vueltas guardadas en SQLite local',
            style: TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          if (_recordedLaps.isEmpty)
            const Text(
              'No hay vueltas locales para este circuito.',
              style: TextStyle(color: Colors.white54, fontSize: 13),
            )
          else
            ..._recordedLaps.map((lap) {
              Color badgeColor;
              String badgeText;
              switch (lap.syncStatus) {
                case SyncStatus.synced:
                  badgeColor = const Color(0xFF065F46);
                  badgeText = 'synced';
                case SyncStatus.rejected:
                  badgeColor = const Color(0xFF991B1B);
                  badgeText = 'rejected';
                case SyncStatus.pending:
                  badgeColor = const Color(0xFF92400E);
                  badgeText = 'pending';
              }

              return Card(
                color: const Color(0xFF111827),
                margin: const EdgeInsets.only(bottom: 8),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${lap.driverName} — ${formatLapMs(lap.lapMs)} (${lap.lapMs} ms)',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: badgeColor,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              badgeText,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'UUID: ${lap.id}',
                        style: const TextStyle(color: Colors.white54, fontSize: 11),
                      ),
                      if (lap.errorReason != null && lap.errorReason!.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          lap.errorReason!,
                          style: const TextStyle(
                            color: Color(0xFFFCA5A5),
                            fontSize: 11,
                          ),
                        ),
                      ],
                      if (lap.syncStatus == SyncStatus.synced) ...[
                        const SizedBox(height: 6),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: () => _checkIdempotency(lap),
                            icon: const Icon(Icons.repeat, size: 16),
                            label: const Text('Probar idempotencia (reenviar UUID)'),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}
