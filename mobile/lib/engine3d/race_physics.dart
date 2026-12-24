import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/racer.dart';
import '../models/track.dart';

/// Tipos de Power-Up coleccionables en las cajas `?` 3D de Blender.
enum PowerUpType { nitro, snowball, shield }

extension PowerUpTypeX on PowerUpType {
  String get label {
    switch (this) {
      case PowerUpType.nitro:
        return 'NITRO POLAR';
      case PowerUpType.snowball:
        return 'BOLA DE NIEVE';
      case PowerUpType.shield:
        return 'ESCUDO HIELO';
    }
  }

  String get shortLabel {
    switch (this) {
      case PowerUpType.nitro:
        return '⚡ Nitro';
      case PowerUpType.snowball:
        return '❄️ Bola';
      case PowerUpType.shield:
        return '🛡️ Escudo';
    }
  }

  Color get color {
    switch (this) {
      case PowerUpType.nitro:
        return const Color(0xFFF59E0B);
      case PowerUpType.snowball:
        return const Color(0xFF38BDF8);
      case PowerUpType.shield:
        return const Color(0xFF2DD4BF);
    }
  }
}

/// Estado de una caja `?` flotante sobre la pista.
class ItemBoxState {
  final int id;
  final int segIndex;
  final double x;
  final double z;
  double respawnTimer;

  ItemBoxState({
    required this.id,
    required this.segIndex,
    required this.x,
    required this.z,
    this.respawnTimer = 0.0,
  });

  bool get isActive => respawnTimer <= 0.0;
}

/// Proyectil 3D lanzado por el power-up Bola de Nieve.
class ProjectileState {
  double x;
  double y;
  double z;
  final double vx;
  final double vz;
  double life;

  ProjectileState({
    required this.x,
    required this.y,
    required this.z,
    required this.vx,
    required this.vz,
    this.life = 3.2,
  });

  bool get isAlive => life > 0.0;
}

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
  double boostTimer; // segundos restantes de turbo por pad o Nitro
  double lateralDrift; // derrape lateral en hielo/curvas
  double shieldTimer; // segundos restantes de Escudo de Hielo
  double stunTimer; // penalización breve al ser golpeado por Bola de Nieve
  double hitFlashTimer; // micro-sacudida visual al colisionar
  double lapProgressTotal; // avance acumulado para ranking 1º..6º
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
    this.shieldTimer = 0,
    this.stunTimer = 0,
    this.hitFlashTimer = 0,
    this.lapProgressTotal = 0,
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
  List<ItemBoxState> itemBoxes = [];
  List<ProjectileState> projectiles = [];
  PowerUpType? heldPowerUp;

  bool running = false;
  int currentLapMs = 0;
  int completedLaps = 0;
  int? lastCompletedLapMs;
  double countdownTimer = 0.0;
  double goBannerTimer = 0.0;
  String? eventBanner;
  double eventBannerTimer = 0.0;
  int _lastNearestIndex = 0;
  bool _passedMidpoint = false;
  bool _heldThrottleInGo = false;
  int _powerUpCycle = 0;

  RaceSimulation({
    required this.track,
    required this.playerRacer,
    this.variant = TrackVariant.classic,
  }) {
    reset(track: track, playerRacer: playerRacer, variant: variant);
  }

  bool get isBoosting => player.boostTimer > 0.05;
  bool get hasShield => player.shieldTimer > 0.05;
  bool get isCountingDown => countdownTimer > 0.0;
  int get countdownNumber =>
      countdownTimer <= 0.0 ? 0 : (countdownTimer / 0.8).ceil().clamp(1, 3);
  bool get showGoBanner => goBannerTimer > 0.0;
  bool get isOnSpecialZone => _specialIndices.contains(_lastNearestIndex);
  Set<int> get boostIndices => _boostIndices;
  Set<int> get specialIndices => _specialIndices;

  /// Posición en vivo del jugador contra los 5 rivales IA (1..6).
  int get playerRank {
    int ahead = 0;
    final pProg = player.lapProgressTotal;
    for (final k in karts) {
      if (k.isPlayer) continue;
      if (k.lapProgressTotal > pProg) ahead++;
    }
    return ahead + 1;
  }

  void showEvent(String text, {double duration = 1.8}) {
    eventBanner = text;
    eventBannerTimer = duration;
  }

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

    // Colocar filas de cajas `?` a lo largo de la pista (primera fila visible tras la salida)
    itemBoxes = [];
    int boxId = 0;
    const rowFractions = [6, 30, 56, 80];
    for (final pct in rowFractions) {
      final idx = ((pct / 100.0) * n).round() % n;
      final a = spline[idx];
      final b = spline[(idx + 1) % n];
      final tx = b.x - a.x;
      final tz = b.z - a.z;
      final len = math.max(math.sqrt(tx * tx + tz * tz), 1e-4);
      final nx = -tz / len;
      final nz = tx / len;
      final lanes = pct == 6 ? const [-3.6, 0.0, 3.6] : const [-3.2, 3.2];
      for (final lane in lanes) {
        itemBoxes.add(ItemBoxState(
          id: boxId++,
          segIndex: idx,
          x: a.x + nx * lane,
          z: a.z + nz * lane,
        ));
      }
    }

    projectiles = [];
    heldPowerUp = null;
    countdownTimer = 0.0;
    goBannerTimer = 0.0;
    eventBanner = null;
    eventBannerTimer = 0.0;
    lastCompletedLapMs = null;
    _heldThrottleInGo = false;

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
        lapProgressTotal: progress,
        aiSpeed: (13.0 + (i % 3) * 1.6) * (this.variant.isTurbo ? 1.12 : 1.0),
        aiLaneOffset: lane,
      ));
    }

    currentLapMs = 0;
    completedLaps = 0;
    _lastNearestIndex = 0;
    _passedMidpoint = false;
  }

  /// Inicia la carrera; con `withCountdown: true` activa el semáforo 3-2-1-¡YA!.
  void startRace({bool withCountdown = false}) {
    currentLapMs = 0;
    _passedMidpoint = false;
    _heldThrottleInGo = false;
    if (withCountdown) {
      running = false;
      countdownTimer = 2.4;
      goBannerTimer = 0.0;
      showEvent('Acelera en 1 para Salida Turbo', duration: 2.3);
    } else {
      countdownTimer = 0.0;
      running = true;
      goBannerTimer = 0.7;
    }
  }

  void stopRace() {
    running = false;
    countdownTimer = 0.0;
  }

  /// Activa manualmente un boost (útil en tests, pads Turbo y Nitro).
  void triggerBoost({double duration = 1.45}) {
    player.boostTimer = math.max(player.boostTimer, duration);
  }

  /// Consume el power-up actual del jugador (Nitro, Bola de Nieve o Escudo).
  bool usePowerUp() {
    final item = heldPowerUp;
    if (item == null) return false;
    heldPowerUp = null;
    switch (item) {
      case PowerUpType.nitro:
        triggerBoost(duration: 2.15);
        showEvent('⚡ ¡NITRO POLAR!', duration: 1.8);
        break;
      case PowerUpType.snowball:
        const projSpeed = 76.0;
        final sinH = math.sin(player.heading);
        final cosH = math.cos(player.heading);
        projectiles.add(ProjectileState(
          x: player.x + sinH * 2.4,
          y: 0.75,
          z: player.z + cosH * 2.4,
          vx: sinH * projSpeed,
          vz: cosH * projSpeed,
        ));
        showEvent('❄️ ¡BOLA DE NIEVE!', duration: 1.5);
        break;
      case PowerUpType.shield:
        player.shieldTimer = 5.5;
        showEvent('🛡️ ¡ESCUDO DE HIELO!', duration: 1.8);
        break;
    }
    return true;
  }

  PowerUpType _nextPowerUp() {
    // Alterna con ligero sesgo a Nitro/Bola si va atrás, Escudo/Nitro si lidera
    const order = [
      PowerUpType.nitro,
      PowerUpType.snowball,
      PowerUpType.shield,
    ];
    final rank = playerRank;
    if (rank >= 4 && _powerUpCycle.isEven) {
      _powerUpCycle++;
      return PowerUpType.nitro;
    }
    final picked = order[_powerUpCycle % order.length];
    _powerUpCycle++;
    return picked;
  }

  /// Avanza la simulación usando el vector normalizado del joystick (`dx` giro, `dy` acelerar).
  void step(double dt, Offset joystickInput) {
    final safeDt = dt.clamp(0.0, 0.05);

    if (eventBannerTimer > 0.0) {
      eventBannerTimer = math.max(0.0, eventBannerTimer - safeDt);
      if (eventBannerTimer == 0.0) eventBanner = null;
    }
    if (goBannerTimer > 0.0) {
      goBannerTimer = math.max(0.0, goBannerTimer - safeDt);
    }
    if (player.shieldTimer > 0.0) {
      player.shieldTimer = math.max(0.0, player.shieldTimer - safeDt);
    }
    if (player.hitFlashTimer > 0.0) {
      player.hitFlashTimer = math.max(0.0, player.hitFlashTimer - safeDt);
    }

    // Respawn de cajas `?`
    for (final box in itemBoxes) {
      if (box.respawnTimer > 0.0) {
        box.respawnTimer = math.max(0.0, box.respawnTimer - safeDt);
      }
    }

    final throttle = (-joystickInput.dy).clamp(-1.0, 1.0);
    final steer = joystickInput.dx.clamp(-1.0, 1.0);

    // Semáforo 3-2-1-¡YA!
    if (countdownTimer > 0.0) {
      if (countdownTimer <= 0.85 && throttle > 0.35) {
        _heldThrottleInGo = true;
      }
      countdownTimer = math.max(0.0, countdownTimer - safeDt);
      if (countdownTimer == 0.0) {
        running = true;
        goBannerTimer = 0.9;
        if (_heldThrottleInGo) {
          triggerBoost(duration: 1.35);
          showEvent('⚡ ¡SALIDA TURBO!', duration: 2.0);
        } else {
          showEvent('🏁 ¡ARRANCA LA CARRERA!', duration: 1.5);
        }
      }
      return;
    }

    if (!running && joystickInput.distance > 0.15) {
      running = true;
    }

    if (running) {
      currentLapMs += (safeDt * 1000).round();
    }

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
    player.lapProgressTotal = completedLaps * spline.length + _lastNearestIndex.toDouble();

    // Detectar activación de Boost Pad en la pista
    if (_boostIndices.contains(nearest.index) &&
        nearest.distance < track.roadWidth * 0.45) {
      triggerBoost();
    }

    // Recoger cajas `?` de Power-Ups
    for (final box in itemBoxes) {
      if (!box.isActive) continue;
      final dx = box.x - player.x;
      final dz = box.z - player.z;
      if (dx * dx + dz * dz < 2.35 * 2.35) {
        box.respawnTimer = 6.5;
        if (heldPowerUp == null) {
          heldPowerUp = _nextPowerUp();
          showEvent('🎁 ${heldPowerUp!.label}', duration: 1.9);
        } else {
          // Si ya lleva ítem, da un mini turbo extra
          triggerBoost(duration: 0.75);
          showEvent('⚡ ¡MINI TURBO!', duration: 1.2);
        }
      }
    }

    // Actualizar proyectiles Bola de Nieve y detectar impacto contra rivales IA
    for (int i = projectiles.length - 1; i >= 0; i--) {
      final pr = projectiles[i];
      pr.x += pr.vx * safeDt;
      pr.z += pr.vz * safeDt;
      pr.life -= safeDt;
      bool hit = false;
      for (final k in karts) {
        if (k.isPlayer) continue;
        final dx = k.x - pr.x;
        final dz = k.z - pr.z;
        if (dx * dx + dz * dz < 2.5 * 2.5) {
          k.stunTimer = 1.9;
          k.hitFlashTimer = 0.5;
          showEvent('❄️ ¡IMPACTO A #${k.racer.number}!', duration: 1.8);
          hit = true;
          break;
        }
      }
      if (hit || !pr.isAlive) {
        projectiles.removeAt(i);
      }
    }

    // Límites de pista (el Escudo de Hielo evita perder velocidad)
    final maxAllowedDist = track.roadWidth * 0.85;
    if (nearest.distance > maxAllowedDist) {
      final pull = (nearest.distance - maxAllowedDist) * 0.45;
      final dx = nearest.point.x - player.x;
      final dz = nearest.point.z - player.z;
      final len = math.max(nearest.distance, 1e-4);
      player.x += (dx / len) * pull;
      player.z += (dz / len) * pull;
      if (!hasShield) {
        player.speed *= 0.96;
      }
    }

    // Seguimiento de checkpoints para detectar vueltas reales al cruzar meta
    final half = spline.length ~/ 2;
    if (running && (_lastNearestIndex > half - 6 && _lastNearestIndex < half + 6)) {
      _passedMidpoint = true;
    }
    if (running && _passedMidpoint && _lastNearestIndex < 4) {
      completedLaps += 1;
      lastCompletedLapMs = currentLapMs;
      currentLapMs = 0;
      _passedMidpoint = false;
      showEvent('🏁 ¡VUELTA #$completedLaps COMPLETADA!', duration: 2.2);
    }

    // Avanzar los 5 trineos rivales con IA + colisiones suaves con el jugador
    if (running) {
      for (final k in karts) {
        if (k.isPlayer) continue;
        if (k.hitFlashTimer > 0.0) {
          k.hitFlashTimer = math.max(0.0, k.hitFlashTimer - safeDt);
        }
        double aiFactor = 1.0;
        if (k.stunTimer > 0.0) {
          k.stunTimer = math.max(0.0, k.stunTimer - safeDt);
          aiFactor = 0.25;
        }
        final deltaProg = k.aiSpeed * aiFactor * safeDt;
        k.aiProgress = (k.aiProgress + deltaProg) % spline.length;
        k.lapProgressTotal += deltaProg;
        final sample = _sampleAt(k.aiProgress, k.aiLaneOffset);
        k.x = sample.x;
        k.y = sample.y;
        k.z = sample.z;
        k.heading = sample.heading;
        k.speed = k.aiSpeed * aiFactor * 2.8;

        // Colisión suave entre jugador y rival
        final dx = player.x - k.x;
        final dz = player.z - k.z;
        final dSq = dx * dx + dz * dz;
        if (dSq > 1e-4 && dSq < 2.15 * 2.15) {
          final dist = math.sqrt(dSq);
          final push = (2.15 - dist) * 0.55;
          player.x += (dx / dist) * push;
          player.z += (dz / dist) * push;
          if (!hasShield && player.hitFlashTimer <= 0.0) {
            player.speed *= 0.90;
            player.hitFlashTimer = 0.30;
          }
        }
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
