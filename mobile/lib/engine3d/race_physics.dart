import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/racer.dart';
import '../models/track.dart';

/// Estado dinámico de un competidor en la escena 3D.
class KartState {
  final RacerProfile racer;
  final bool isPlayer;
  double x;
  double y;
  double z;
  double heading; // radianes; 0 apunta hacia +Z
  double speed;
  double bankAngle; // inclinación lateral al girar
  double boostTimer; // segundos restantes de turbo por pad
  double lateralDrift; // derrape lateral en hielo/curvas
  double aiProgress; // índice flotante a lo largo de la spline cerrada
  double aiSpeed;
  double aiLaneOffset;

  KartState({
    required this.racer,
    required this.isPlayer,
    required this.x,
    required this.y,
    required this.z,
    required this.heading,
    this.speed = 0,
    this.bankAngle = 0,
    this.boostTimer = 0,
    this.lateralDrift = 0,
    this.aiProgress = 0,
    this.aiSpeed = 0,
    this.aiLaneOffset = 0,
  });
}

/// Motor físico ligero para conducción con joystick y rivales IA sobre los 5 circuitos.
class RaceSimulation {
  RaceTrack track;
  RacerProfile playerRacer;
  TrackVariant variant;
  late List<TrackPoint> spline;
  late List<KartState> karts;
  late KartState player;
  Set<int> _boostIndices = const {};
  Set<int> _specialIndices = const {};

  bool running = false;
  int currentLapMs = 0;
  int completedLaps = 0;
  int _lastNearestIndex = 0;
  bool _passedMidpoint = false;

  RaceSimulation({
    required this.track,
    required this.playerRacer,
    this.variant = TrackVariant.classic,
  }) {
    reset(track: track, playerRacer: playerRacer, variant: variant);
  }

  bool get isBoosting => player.boostTimer > 0.05;
  bool get isOnSpecialZone => _specialIndices.contains(_lastNearestIndex);
  Set<int> get boostIndices => _boostIndices;
  Set<int> get specialIndices => _specialIndices;

  void reset({
    RaceTrack? track,
    RacerProfile? playerRacer,
    TrackVariant? variant,
  }) {
    if (track != null) this.track = track;
    if (playerRacer != null) this.playerRacer = playerRacer;
    if (variant != null) this.variant = variant;

    spline = this.track.sampleClosedSpline(
          segmentsPerSpan: 18,
          mirrored: this.variant.isMirrored,
        );
    final n = spline.length;

    // Precalcular pads Turbo (en modo Turbo se duplican los pads intermedios)
    final boosts = <int>{};
    for (final pct in this.track.boostFractions) {
      final idx = ((pct / 100.0) * n).round() % n;
      boosts.add(idx);
      if (this.variant.isTurbo) {
        final extra = (((pct + 12) % 100) / 100.0 * n).round() % n;
        boosts.add(extra);
      }
    }
    _boostIndices = boosts;

    // Precalcular zonas especiales de superficie (puente madera, hielo, neón, lava)
    final special = <int>{};
    for (final range in this.track.specialZoneRanges) {
      if (range.length < 2) continue;
      final start = ((range[0] / 100.0) * n).floor().clamp(0, n - 1);
      final end = ((range[1] / 100.0) * n).ceil().clamp(0, n - 1);
      for (int i = start; i <= end; i++) {
        special.add(i);
      }
    }
    _specialIndices = special;

    final p0 = spline[0];
    final p1 = spline[1];
    final startHeading = math.atan2(p1.x - p0.x, p1.z - p0.z);

    player = KartState(
      racer: this.playerRacer,
      isPlayer: true,
      x: p0.x,
      y: 0.0,
      z: p0.z,
      heading: startHeading,
    );

    karts = [player];
    final rivals = kRacers.where((r) => r.id != this.playerRacer.id).toList();
    for (int i = 0; i < rivals.length; i++) {
      final progress = (1.5 + i * 1.3) % n;
      final lane = i.isEven ? -3.0 : 3.0;
      final pos = _sampleAt(progress, lane);
      karts.add(KartState(
        racer: rivals[i],
        isPlayer: false,
        x: pos.x,
        y: 0.0,
        z: pos.z,
        heading: pos.heading,
        aiProgress: progress,
        aiSpeed: (13.0 + (i % 3) * 1.6) * (this.variant.isTurbo ? 1.12 : 1.0),
        aiLaneOffset: lane,
      ));
    }

    currentLapMs = 0;
    completedLaps = 0;
    _lastNearestIndex = 0;
    _passedMidpoint = false;
  }

  void startRace() {
    running = true;
    currentLapMs = 0;
    _passedMidpoint = false;
  }

  void stopRace() {
    running = false;
  }

  /// Activa manualmente un boost (útil en tests y pads Turbo).
  void triggerBoost({double duration = 1.45}) {
    player.boostTimer = math.max(player.boostTimer, duration);
  }

  /// Avanza la simulación usando el vector normalizado del joystick (`dx` giro, `dy` acelerar).
  void step(double dt, Offset joystickInput) {
    final safeDt = dt.clamp(0.0, 0.05);

    if (!running && joystickInput.distance > 0.15) {
      running = true;
    }

    if (running) {
      currentLapMs += (safeDt * 1000).round();
    }

    // Física estilo Mario Kart controlada por joystick:
    // dy < 0 (hacia arriba) acelera hacia adelante; dy > 0 frena/reversa.
    final throttle = (-joystickInput.dy).clamp(-1.0, 1.0);
    final steer = joystickInput.dx.clamp(-1.0, 1.0);

    final onIceZone =
        track.id == 'glacier-drift' && _specialIndices.contains(_lastNearestIndex);
    final effectiveGrip = (track.grip * (onIceZone ? 0.78 : 1.0)).clamp(0.45, 1.25);

    var maxSpeed =
        38.0 * track.topSpeedFactor * (variant.isTurbo ? 1.15 : 1.0);
    if (player.boostTimer > 0.0) {
      player.boostTimer = math.max(0.0, player.boostTimer - safeDt);
      maxSpeed *= 1.42;
      if (player.speed < maxSpeed * 0.78) {
        player.speed += 52.0 * safeDt;
      }
    }

    final accel = 28.0 * (0.85 + 0.15 * effectiveGrip);
    final drag = 1.6 * effectiveGrip;

    if (throttle.abs() > 0.05) {
      player.speed += throttle * accel * safeDt;
    } else if (player.boostTimer <= 0.0) {
      player.speed -= player.speed * drag * safeDt;
    }
    player.speed = player.speed.clamp(-14.0, maxSpeed);

    final speedFactor = (player.speed.abs() / maxSpeed).clamp(0.25, 1.0);
    final directionSign = player.speed >= -0.2 ? 1.0 : -1.0;
    final turnRate = 2.15 * (0.72 + 0.28 * effectiveGrip);
    player.heading += steer * turnRate * speedFactor * directionSign * safeDt;

    final targetBank = -steer * (0.28 + (1.0 - effectiveGrip) * 0.18) * speedFactor;
    player.bankAngle += (targetBank - player.bankAngle) * math.min(1.0, safeDt * 10.0);

    final targetDrift = -steer * (1.0 - effectiveGrip).clamp(0.0, 0.5) * speedFactor * 3.5;
    player.lateralDrift += (targetDrift - player.lateralDrift) * math.min(1.0, safeDt * 6.0);

    final forwardX = math.sin(player.heading);
    final forwardZ = math.cos(player.heading);
    player.x += (forwardX * player.speed + forwardZ * player.lateralDrift) * safeDt;
    player.z += (forwardZ * player.speed - forwardX * player.lateralDrift) * safeDt;

    // Mantener al jugador suavemente sobre la pista y altura correcta
    final nearest = _findNearestPoint(player.x, player.z);
    _lastNearestIndex = nearest.index;
    player.y += (nearest.point.y - player.y) * math.min(1.0, safeDt * 8.0);

    // Detectar activación de Boost Pad en la pista
    if (_boostIndices.contains(nearest.index) &&
        nearest.distance < track.roadWidth * 0.45) {
      triggerBoost();
    }

    final maxAllowedDist = track.roadWidth * 0.85;
    if (nearest.distance > maxAllowedDist) {
      final pull = (nearest.distance - maxAllowedDist) * 0.45;
      final dx = nearest.point.x - player.x;
      final dz = nearest.point.z - player.z;
      final len = math.max(nearest.distance, 1e-4);
      player.x += (dx / len) * pull;
      player.z += (dz / len) * pull;
      player.speed *= 0.96;
    }

    // Seguimiento de checkpoints para detectar vueltas reales si el jugador recorre la pista
    final half = spline.length ~/ 2;
    if (running && (_lastNearestIndex > half - 6 && _lastNearestIndex < half + 6)) {
      _passedMidpoint = true;
    }
    if (running && _passedMidpoint && _lastNearestIndex < 4) {
      completedLaps += 1;
      _passedMidpoint = false;
    }

    // Avanzar los 5 trineos rivales con IA cuando la carrera esté en marcha
    if (running) {
      for (final k in karts) {
        if (k.isPlayer) continue;
        k.aiProgress = (k.aiProgress + k.aiSpeed * safeDt) % spline.length;
        final sample = _sampleAt(k.aiProgress, k.aiLaneOffset);
        k.x = sample.x;
        k.y = sample.y;
        k.z = sample.z;
        k.heading = sample.heading;
        k.speed = k.aiSpeed * 2.8;
      }
    }
  }

  /// Devuelve el avance aproximado (0..100%) alrededor del circuito.
  int get progressPercent => ((_lastNearestIndex / spline.length) * 100).round();

  _Sample _sampleAt(double progress, double laneOffset) {
    final n = spline.length;
    final i0 = progress.floor() % n;
    final i1 = (i0 + 1) % n;
    final t = progress - progress.floor();

    final a = spline[i0];
    final b = spline[i1];
    final tx = b.x - a.x;
    final tz = b.z - a.z;
    final len = math.max(math.sqrt(tx * tx + tz * tz), 1e-4);
    final nx = -tz / len;
    final nz = tx / len;

    return _Sample(
      x: a.x + tx * t + nx * laneOffset,
      y: a.y + (b.y - a.y) * t,
      z: a.z + tz * t + nz * laneOffset,
      heading: math.atan2(tx, tz),
    );
  }

  _Nearest _findNearestPoint(double x, double z) {
    int bestIdx = 0;
    double bestDistSq = double.infinity;
    for (int i = 0; i < spline.length; i++) {
      final p = spline[i];
      final dx = p.x - x;
      final dz = p.z - z;
      final dSq = dx * dx + dz * dz;
      if (dSq < bestDistSq) {
        bestDistSq = dSq;
        bestIdx = i;
      }
    }
    return _Nearest(
      index: bestIdx,
      point: spline[bestIdx],
      distance: math.sqrt(bestDistSq),
    );
  }
}

class _Sample {
  final double x;
  final double y;
  final double z;
  final double heading;

  const _Sample({
    required this.x,
    required this.y,
    required this.z,
    required this.heading,
  });
}

class _Nearest {
  final int index;
  final TrackPoint point;
  final double distance;

  const _Nearest({
    required this.index,
    required this.point,
    required this.distance,
  });
}
