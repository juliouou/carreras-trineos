import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../data/local_db.dart';
import '../engine3d/mesh_renderer_3d.dart';
import '../engine3d/obj_parser.dart';
import '../engine3d/race_physics.dart';
import '../models/lap.dart';
import '../models/racer.dart';
import '../models/track.dart';
import '../widgets/sled_preview_3d.dart';
import '../widgets/virtual_joystick.dart';

class _HudSnapshot {
  final int lapMs;
  final int speedKmh;
  final int progressPct;
  final int rank;
  final bool running;
  final bool boosting;
  final bool hasShield;
  final PowerUpType? heldPowerUp;
  final int countdownNumber;
  final bool showGo;
  final String? eventBanner;
  final int fps;

  const _HudSnapshot({
    required this.lapMs,
    required this.speedKmh,
    required this.progressPct,
    required this.rank,
    required this.running,
    required this.boosting,
    required this.hasShield,
    required this.heldPowerUp,
    required this.countdownNumber,
    required this.showGo,
    required this.eventBanner,
    required this.fps,
  });
}

class _SceneTickNotifier extends ChangeNotifier {
  void tick() => notifyListeners();
}

/// Pantalla principal de simulación 3D optimizada a VSync:
/// - Usa `Ticker` (`requestAnimationFrame`) + `ChangeNotifier` (`repaint:`) en `RepaintBoundary`
///   para NO reconstruir todo el árbol de widgets 60 veces por segundo.
/// - El HUD numérico se actualiza solo a ~15 Hz con `ValueListenableBuilder`.
class RaceScreen extends StatefulWidget {
  const RaceScreen({
    super.key,
    required this.selectedTrack,
    required this.selectedRacer,
    required this.onTrackChanged,
    required this.onRacerChanged,
    required this.sledMesh,
    required this.biomeProps,
    required this.biomeHeroes,
    required this.raceFlagMesh,
    required this.itemBoxMesh,
    required this.grandstandMesh,
    required this.airplaneMode,
    required this.onLapSaved,
  });

  final RaceTrack selectedTrack;
  final RacerProfile selectedRacer;
  final ValueChanged<RaceTrack> onTrackChanged;
  final ValueChanged<RacerProfile> onRacerChanged;
  final SledMesh? sledMesh;
  final Map<String, SledMesh> biomeProps;
  final Map<String, SledMesh> biomeHeroes;
  final SledMesh? raceFlagMesh;
  final SledMesh? itemBoxMesh;
  final SledMesh? grandstandMesh;
  final bool airplaneMode;
  final Future<void> Function() onLapSaved;

  @override
  State<RaceScreen> createState() => _RaceScreenState();
}

class _RaceScreenState extends State<RaceScreen>
    with SingleTickerProviderStateMixin {
  final Uuid _uuid = const Uuid();
  late RaceSimulation _sim;
  late final Ticker _ticker;
  final _SceneTickNotifier _sceneTick = _SceneTickNotifier();
  final ValueNotifier<_HudSnapshot> _hud = ValueNotifier(
    const _HudSnapshot(
      lapMs: 0,
      speedKmh: 0,
      progressPct: 0,
      rank: 6,
      running: false,
      boosting: false,
      hasShield: false,
      heldPowerUp: null,
      countdownNumber: 0,
      showGo: false,
      eventBanner: null,
      fps: 60,
    ),
  );

  TrackVariant _variant = TrackVariant.classic;
  int _lastSavedLapCount = 0;
  Duration _lastElapsed = Duration.zero;
  double _hudAccum = 0.0;
  int _fpsFrames = 0;
  double _fpsAccum = 0.0;
  int _currentFps = 60;
  Offset _joystickInput = Offset.zero;
  final Set<LogicalKeyboardKey> _pressedKeys = {};
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _sim = RaceSimulation(
      track: widget.selectedTrack,
      playerRacer: widget.selectedRacer,
    );
    _ticker = createTicker(_onTick)..start();
  }

  _HudSnapshot _buildSnapshot() {
    return _HudSnapshot(
      lapMs: _sim.currentLapMs,
      speedKmh: (_sim.player.speed.abs() * 3.8).round(),
      progressPct: _sim.progressPercent,
      rank: _sim.playerRank,
      running: _sim.running,
      boosting: _sim.isBoosting,
      hasShield: _sim.hasShield,
      heldPowerUp: _sim.heldPowerUp,
      countdownNumber: _sim.countdownNumber,
      showGo: _sim.showGoBanner,
      eventBanner: _sim.eventBanner,
      fps: _currentFps,
    );
  }

  void _onTick(Duration elapsed) {
    final dt = _lastElapsed == Duration.zero
        ? 0.016
        : (elapsed - _lastElapsed).inMicroseconds / 1e6;
    _lastElapsed = elapsed;

    _sim.step(dt, _mergedInput());
    _sceneTick.tick();

    // Auto-guardar vuelta en SQLite al cruzar meta después de completar un giro real
    if (_sim.completedLaps > _lastSavedLapCount &&
        _sim.lastCompletedLapMs != null) {
      _lastSavedLapCount = _sim.completedLaps;
      _saveLapToLocalSqlite(
        _sim.lastCompletedLapMs!,
        label: 'Vuelta #$_lastSavedLapCount',
      );
    }

    // Actualizar FPS y texto HUD cada ~66 ms (~15 Hz) para evitar rebuilds innecesarios
    _fpsFrames += 1;
    _fpsAccum += dt;
    if (_fpsAccum >= 0.45) {
      _currentFps = (_fpsFrames / _fpsAccum).round().clamp(1, 240);
      _fpsFrames = 0;
      _fpsAccum = 0.0;
    }

    _hudAccum += dt;
    if (_hudAccum >= 0.066) {
      _hudAccum = 0.0;
      _hud.value = _buildSnapshot();
    }
  }

  @override
  void didUpdateWidget(covariant RaceScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedTrack.id != widget.selectedTrack.id ||
        oldWidget.selectedRacer.id != widget.selectedRacer.id) {
      _lastSavedLapCount = 0;
      _sim.reset(
        track: widget.selectedTrack,
        playerRacer: widget.selectedRacer,
        variant: _variant,
      );
      _hud.value = _buildSnapshot();
      _sceneTick.tick();
    }
  }

  void _onVariantChanged(TrackVariant next) {
    if (_variant == next) return;
    _lastSavedLapCount = 0;
    setState(() => _variant = next);
    _sim.reset(
      track: widget.selectedTrack,
      playerRacer: widget.selectedRacer,
      variant: next,
    );
    _hud.value = _buildSnapshot();
    _sceneTick.tick();
  }

  void _useHeldPowerUp() {
    if (_sim.usePowerUp()) {
      _hud.value = _buildSnapshot();
      _sceneTick.tick();
    }
    _focusNode.requestFocus();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _sceneTick.dispose();
    _hud.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Offset _mergedInput() {
    double dx = _joystickInput.dx;
    double dy = _joystickInput.dy;

    if (_pressedKeys.contains(LogicalKeyboardKey.arrowLeft) ||
        _pressedKeys.contains(LogicalKeyboardKey.keyA)) {
      dx -= 1.0;
    }
    if (_pressedKeys.contains(LogicalKeyboardKey.arrowRight) ||
        _pressedKeys.contains(LogicalKeyboardKey.keyD)) {
      dx += 1.0;
    }
    if (_pressedKeys.contains(LogicalKeyboardKey.arrowUp) ||
        _pressedKeys.contains(LogicalKeyboardKey.keyW)) {
      dy -= 1.0;
    }
    if (_pressedKeys.contains(LogicalKeyboardKey.arrowDown) ||
        _pressedKeys.contains(LogicalKeyboardKey.keyS)) {
      dy += 1.0;
    }

    return Offset(dx.clamp(-1.0, 1.0), dy.clamp(-1.0, 1.0));
  }

  Future<void> _saveLapToLocalSqlite(int lapMs, {String label = 'Vuelta'}) async {
    final now = DateTime.now().toUtc();
    final entry = LapEntry(
      id: _uuid.v4(),
      trackId: widget.selectedTrack.id,
      driverId: widget.selectedRacer.id,
      driverName: widget.selectedRacer.name,
      lapMs: lapMs,
      syncStatus: SyncStatus.pending,
      recordedAt: now,
      updatedAt: now,
    );

    await LocalDb.instance.insertLocalLap(entry);
    await widget.onLapSaved();

    if (!mounted) return;
    final isWarning = lapMs < kMinValidLapMs;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: isWarning ? const Color(0xFFB45309) : const Color(0xFF047857),
        behavior: SnackBarBehavior.floating,
        content: Text(
          '$label guardada en SQLite (pending): ${formatLapMs(lapMs)} ($lapMs ms) '
          '• UUID ${entry.id.substring(0, 8)}...'
          '${isWarning ? " — Será rechazada al sincronizar (< 40000 ms)" : ""}',
        ),
      ),
    );
  }

  Future<void> _onMainButtonPressed() async {
    if (!_sim.running && !_sim.isCountingDown) {
      _sim.startRace(withCountdown: true);
      _hud.value = _buildSnapshot();
      _focusNode.requestFocus();
      return;
    }
    if (_sim.isCountingDown) return;
    final measuredMs = _sim.currentLapMs;
    _sim.startRace(withCountdown: false);
    _hud.value = _buildSnapshot();
    await _saveLapToLocalSqlite(measuredMs, label: 'Vuelta cronometrada');
  }

  void _openDemoQuickMenu() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Acciones rápidas para demo en clase',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Permite probar al instante las reglas del backend (mínimo 40,000 ms e idempotencia) sin esperar 40s por vuelta.',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 14),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                tileColor: const Color(0xFF064E3B),
                leading: const Icon(Icons.timer, color: Color(0xFF34D399)),
                title: const Text('Registrar vuelta válida simulada',
                    style: TextStyle(color: Colors.white)),
                subtitle: const Text('44,250 ms (supera mínimo de 40,000 ms)',
                    style: TextStyle(color: Colors.white70)),
                onTap: () async {
                  Navigator.pop(ctx);
                  final offset = (DateTime.now().millisecond % 7000);
                  await _saveLapToLocalSqlite(
                    41500 + offset,
                    label: 'Vuelta válida (demo)',
                  );
                },
              ),
              const SizedBox(height: 10),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                tileColor: const Color(0xFF7C2D12),
                leading: const Icon(Icons.warning_amber, color: Color(0xFFFBBF24)),
                title: const Text('Registrar vuelta inválida / trampa',
                    style: TextStyle(color: Colors.white)),
                subtitle: const Text('18,500 ms (debe rechazarse al sincronizar)',
                    style: TextStyle(color: Colors.white70)),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _saveLapToLocalSqlite(
                    18500,
                    label: 'Vuelta inválida (demo)',
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return KeyboardListener(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: (event) {
        if (event is KeyDownEvent) {
          _pressedKeys.add(event.logicalKey);
          if (event.logicalKey == LogicalKeyboardKey.space) {
            _useHeldPowerUp();
          }
        } else if (event is KeyUpEvent) {
          _pressedKeys.remove(event.logicalKey);
        }
      },
      child: Column(
        children: [
          _SelectorsBar(
            selectedTrack: widget.selectedTrack,
            selectedRacer: widget.selectedRacer,
            selectedVariant: _variant,
            onTrackChanged: widget.onTrackChanged,
            onRacerChanged: widget.onRacerChanged,
            onVariantChanged: _onVariantChanged,
            sledMesh: widget.sledMesh,
          ),
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Lienzo 3D aislado en RepaintBoundary: solo este widget se repinta a VSync
                RepaintBoundary(
                  child: ClipRect(
                    child: CustomPaint(
                      painter: RaceScenePainter(
                        sim: _sim,
                        sledMesh: widget.sledMesh,
                        biomeProps: widget.biomeProps,
                        biomeHeroes: widget.biomeHeroes,
                        raceFlagMesh: widget.raceFlagMesh,
                        itemBoxMesh: widget.itemBoxMesh,
                        grandstandMesh: widget.grandstandMesh,
                        repaint: _sceneTick,
                      ),
                    ),
                  ),
                ),
                // HUD superior izquierdo (actualizado a ~15 Hz sin reconstruir el resto)
                Positioned(
                  left: 12,
                  top: 12,
                  child: ValueListenableBuilder<_HudSnapshot>(
                    valueListenable: _hud,
                    builder: (context, snap, _) {
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.56),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.white24),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  widget.airplaneMode
                                      ? Icons.airplanemode_active
                                      : Icons.wifi,
                                  size: 14,
                                  color: widget.airplaneMode
                                      ? const Color(0xFFF87171)
                                      : const Color(0xFF34D399),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  widget.selectedTrack.name,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: widget.selectedTrack.kerbA.withValues(alpha: 0.35),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: widget.selectedTrack.kerbA.withValues(alpha: 0.75),
                                    ),
                                  ),
                                  child: Text(
                                    _variant == TrackVariant.classic
                                        ? widget.selectedTrack.surfaceTag
                                        : '${widget.selectedTrack.surfaceTag} • ${_variant.label}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                if (snap.boosting) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF00F5D4).withValues(alpha: 0.85),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Text(
                                      '⚡ TURBO',
                                      style: TextStyle(
                                        color: Color(0xFF020617),
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 4),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: snap.rank == 1
                                        ? const Color(0xFFFACC15)
                                        : (snap.rank == 2
                                            ? const Color(0xFFE2E8F0)
                                            : (snap.rank == 3
                                                ? const Color(0xFFF97316)
                                                : Colors.white24)),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '${snap.rank}º / 6',
                                    style: TextStyle(
                                      color: snap.rank <= 3
                                          ? const Color(0xFF020617)
                                          : Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  formatLapMs(snap.lapMs),
                                  style: const TextStyle(
                                    color: Color(0xFF38BDF8),
                                    fontWeight: FontWeight.w800,
                                    fontSize: 24,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                                if (snap.hasShield) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF2DD4BF).withValues(alpha: 0.85),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Text(
                                      '🛡️ ESCUDO',
                                      style: TextStyle(
                                        color: Color(0xFF020617),
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            Text(
                              '${snap.speedKmh} km/h  •  Avance ${snap.progressPct}%  •  #${widget.selectedRacer.number}  •  ${snap.fps} FPS',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                // Joystick virtual (inferior izquierda)
                Positioned(
                  left: 18,
                  bottom: 18,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      VirtualJoystick(
                        onChanged: (offset) => _joystickInput = offset,
                      ),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'Joystick / WASD',
                          style: TextStyle(color: Colors.white70, fontSize: 10),
                        ),
                      ),
                    ],
                  ),
                ),
                // Semáforo 3-2-1-¡YA! y Banner flotante de eventos
                Positioned.fill(
                  child: IgnorePointer(
                    child: ValueListenableBuilder<_HudSnapshot>(
                      valueListenable: _hud,
                      builder: (context, snap, _) {
                        return Stack(
                          children: [
                            if (snap.countdownNumber > 0 || snap.showGo)
                              Center(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.62),
                                    borderRadius: BorderRadius.circular(22),
                                    border: Border.all(
                                      color: snap.showGo
                                          ? const Color(0xFF34D399)
                                          : (snap.countdownNumber == 1
                                              ? const Color(0xFFFACC15)
                                              : const Color(0xFFF87171)),
                                      width: 2.5,
                                    ),
                                  ),
                                  child: Text(
                                    snap.showGo ? '¡YA!' : '${snap.countdownNumber}',
                                    style: TextStyle(
                                      color: snap.showGo
                                          ? const Color(0xFF34D399)
                                          : (snap.countdownNumber == 1
                                              ? const Color(0xFFFACC15)
                                              : Colors.white),
                                      fontSize: 54,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              ),
                            if (snap.eventBanner != null)
                              Positioned(
                                top: 14,
                                left: 0,
                                right: 0,
                                child: Center(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF0F172A).withValues(alpha: 0.88),
                                      borderRadius: BorderRadius.circular(18),
                                      border: Border.all(color: const Color(0xFF38BDF8)),
                                    ),
                                    child: Text(
                                      snap.eventBanner!,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
                // Botones de acción (inferior derecha)
                Positioned(
                  right: 16,
                  bottom: 22,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Slot táctil de Power-Up (Espacio)
                      ValueListenableBuilder<_HudSnapshot>(
                        valueListenable: _hud,
                        builder: (context, snap, _) {
                          final item = snap.heldPowerUp;
                          return FilledButton.icon(
                            onPressed: item == null ? null : _useHeldPowerUp,
                            style: FilledButton.styleFrom(
                              backgroundColor: item != null
                                  ? item.color
                                  : Colors.black.withValues(alpha: 0.55),
                              disabledBackgroundColor:
                                  Colors.black.withValues(alpha: 0.48),
                              disabledForegroundColor: Colors.white54,
                              foregroundColor: const Color(0xFF020617),
                              side: BorderSide(
                                color: item != null
                                    ? Colors.white
                                    : Colors.white24,
                                width: item != null ? 1.8 : 1.0,
                              ),
                            ),
                            icon: Icon(
                              item == PowerUpType.nitro
                                  ? Icons.local_fire_department
                                  : (item == PowerUpType.snowball
                                      ? Icons.ac_unit
                                      : (item == PowerUpType.shield
                                          ? Icons.shield
                                          : Icons.help_outline)),
                              size: 18,
                            ),
                            label: Text(
                              item != null
                                  ? '${item.shortLabel} [Espacio]'
                                  : 'Caja ? vacía',
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 8),
                      FilledButton.tonalIcon(
                        onPressed: _openDemoQuickMenu,
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.black.withValues(alpha: 0.65),
                          foregroundColor: const Color(0xFFFBBF24),
                        ),
                        icon: const Icon(Icons.bolt, size: 18),
                        label: const Text('Demo rápida'),
                      ),
                      const SizedBox(height: 10),
                      ValueListenableBuilder<_HudSnapshot>(
                        valueListenable: _hud,
                        builder: (context, snap, _) {
                          return SizedBox(
                            height: 52,
                            child: FilledButton.icon(
                              onPressed: _onMainButtonPressed,
                              style: FilledButton.styleFrom(
                                backgroundColor: snap.running
                                    ? const Color(0xFF10B981)
                                    : const Color(0xFF0284C7),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 18),
                              ),
                              icon: Icon(
                                snap.running ? Icons.flag : Icons.play_arrow,
                              ),
                              label: Text(
                                snap.countdownNumber > 0
                                    ? 'Preparado...'
                                    : (snap.running
                                        ? 'Registrar vuelta'
                                        : 'Iniciar / Registrar vuelta'),
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SelectorsBar extends StatelessWidget {
  const _SelectorsBar({
    required this.selectedTrack,
    required this.selectedRacer,
    required this.selectedVariant,
    required this.onTrackChanged,
    required this.onRacerChanged,
    required this.onVariantChanged,
    required this.sledMesh,
  });

  final RaceTrack selectedTrack;
  final RacerProfile selectedRacer;
  final TrackVariant selectedVariant;
  final ValueChanged<RaceTrack> onTrackChanged;
  final ValueChanged<RacerProfile> onRacerChanged;
  final ValueChanged<TrackVariant> onVariantChanged;
  final SledMesh? sledMesh;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF0F172A),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        children: [
          SizedBox(
            height: 34,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: kRaceTracks.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final track = kRaceTracks[index];
                final active = track.id == selectedTrack.id;
                return ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  selected: active,
                  label: Text('${index + 1}. ${track.name}'),
                  onSelected: (_) => onTrackChanged(track),
                  selectedColor: const Color(0xFF0284C7),
                  labelStyle: TextStyle(
                    color: active ? Colors.white : Colors.white70,
                    fontSize: 12,
                    fontWeight: active ? FontWeight.bold : FontWeight.normal,
                  ),
                  backgroundColor: Colors.white10,
                  side: BorderSide(
                    color: active ? const Color(0xFF38BDF8) : Colors.white24,
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Text(
                'Variante:',
                style: TextStyle(
                  color: Colors.white60,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final v in TrackVariant.values) ...[
                        Tooltip(
                          message: v.subtitle,
                          child: ChoiceChip(
                            visualDensity: const VisualDensity(
                              vertical: -3,
                            ),
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            labelPadding:
                                const EdgeInsets.symmetric(horizontal: 4),
                            selected: selectedVariant == v,
                            avatar: selectedVariant == v
                                ? null
                                : Icon(
                                    v == TrackVariant.turbo
                                        ? Icons.bolt
                                        : (v == TrackVariant.mirror
                                            ? Icons.swap_horiz
                                            : Icons.route),
                                    size: 14,
                                    color: v == TrackVariant.turbo
                                        ? const Color(0xFFFBBF24)
                                        : Colors.white70,
                                  ),
                            label: Text(v.label),
                            onSelected: (_) => onVariantChanged(v),
                            selectedColor: v == TrackVariant.turbo
                                ? const Color(0xFFF59E0B)
                                : const Color(0xFF7C3AED),
                            checkmarkColor: v == TrackVariant.turbo
                                ? const Color(0xFF020617)
                                : Colors.white,
                            labelStyle: TextStyle(
                              color: selectedVariant == v
                                  ? (v == TrackVariant.turbo
                                      ? const Color(0xFF020617)
                                      : Colors.white)
                                  : Colors.white70,
                              fontSize: 11.5,
                              fontWeight: selectedVariant == v
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                            backgroundColor: Colors.white10,
                            side: BorderSide(
                              color: selectedVariant == v
                                  ? (v == TrackVariant.turbo
                                      ? const Color(0xFFFDE047)
                                      : const Color(0xFFC4B5FD))
                                  : Colors.white24,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
              ),
              Text(
                selectedTrack.surfaceTag,
                style: const TextStyle(
                  color: Colors.white54,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 62,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: kRacers.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final racer = kRacers[index];
                final active = racer.id == selectedRacer.id;
                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onRacerChanged(racer),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: active
                          ? racer.chassisColor.withValues(alpha: 0.25)
                          : Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: active ? racer.chassisColor : Colors.white24,
                        width: active ? 2 : 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Solo el piloto activo rota; los otros 5 quedan estáticos para ahorrar CPU
                        SledPreview3D(
                          mesh: sledMesh,
                          racer: racer,
                          width: 48,
                          height: 44,
                          animate: active,
                        ),
                        const SizedBox(width: 6),
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '#${racer.number} ${racer.name}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                            Text(
                              racer.nickname,
                              style: const TextStyle(
                                color: Colors.white60,
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
