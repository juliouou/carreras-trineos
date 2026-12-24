import 'package:carreras_trineos/engine3d/obj_parser.dart';
import 'package:carreras_trineos/engine3d/race_physics.dart';
import 'package:carreras_trineos/models/lap.dart';
import 'package:carreras_trineos/models/racer.dart';
import 'package:carreras_trineos/models/track.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('tiene exactamente 5 circuitos y 6 competidores', () {
    expect(kRaceTracks.length, 5);
    expect(kRacers.length, 6);
    expect(kRaceTracks.map((t) => t.id).toSet().length, 5);
    expect(kRacers.map((r) => r.id).toSet().length, 6);
  });

  test('parseObj carga vértices, materiales y triangula caras', () {
    const sampleObj = '''
# modelo de prueba
v 0 0 0
v 1 0 0
v 1 1 0
v 0 1 0
usemtl chassis
f 1 2 3 4
''';
    final mesh = SledMesh.parseObj(sampleObj);
    expect(mesh.vertices.length, 4);
    expect(mesh.faces.length, 2);
    expect(mesh.faces.first.material, 'chassis');
  });

  test('computeLocalLeaderboard ordena por mejor tiempo y asigna puntos F1', () {
    final now = DateTime.utc(2026, 12, 23, 12, 0);
    final laps = [
      LapEntry(
        id: '1',
        trackId: 'alpine-loop',
        driverId: 'max-frost',
        driverName: 'Max Frost',
        lapMs: 46000,
        syncStatus: SyncStatus.pending,
        recordedAt: now,
        updatedAt: now,
      ),
      LapEntry(
        id: '2',
        trackId: 'alpine-loop',
        driverId: 'luna-glaciar',
        driverName: 'Luna Glaciar',
        lapMs: 42100,
        syncStatus: SyncStatus.synced,
        recordedAt: now,
        updatedAt: now,
      ),
      LapEntry(
        id: '3',
        trackId: 'alpine-loop',
        driverId: 'tito-pinon',
        driverName: 'Tito Piñón',
        lapMs: 18500,
        syncStatus: SyncStatus.rejected,
        errorReason: 'Menor a 40000 ms',
        recordedAt: now,
        updatedAt: now,
      ),
    ];

    final board = computeLocalLeaderboard(laps);
    expect(board.length, 2);
    expect(board[0].driverId, 'luna-glaciar');
    expect(board[0].points, 25);
    expect(board[1].driverId, 'max-frost');
    expect(board[1].points, 18);
    expect(board[1].hasPending, isTrue);
  });

  test('formatLapMs formatea correctamente mm:ss.mmm', () {
    expect(formatLapMs(45320), '00:45.320');
    expect(formatLapMs(61005), '01:01.005');
  });

  test('variantes Espejo y Turbo alteran trazado y pads de aceleración', () {
    final track = kRaceTracks.first;
    final normalSpline = track.sampleClosedSpline(segmentsPerSpan: 6);
    final mirroredSpline =
        track.sampleClosedSpline(segmentsPerSpan: 6, mirrored: true);
    expect(mirroredSpline.length, normalSpline.length);
    for (int i = 0; i < normalSpline.length; i++) {
      expect(mirroredSpline[i].x, closeTo(-normalSpline[i].x, 1e-6));
      expect(mirroredSpline[i].z, closeTo(normalSpline[i].z, 1e-6));
      expect(mirroredSpline[i].y, 0.0);
    }

    final simClassic = RaceSimulation(
      track: track,
      playerRacer: kRacers.first,
      variant: TrackVariant.classic,
    );
    final simTurbo = RaceSimulation(
      track: track,
      playerRacer: kRacers.first,
      variant: TrackVariant.turbo,
    );
    expect(simTurbo.boostIndices.length, greaterThan(simClassic.boostIndices.length));

    simTurbo.triggerBoost(duration: 1.0);
    expect(simTurbo.isBoosting, isTrue);
    simTurbo.step(0.05, const Offset(0, -1));
    expect(simTurbo.player.speed, greaterThan(2.0));
  });

  test('power-ups, semáforo 3-2-1-¡YA! y ranking en vivo funcionan', () {
    final sim = RaceSimulation(
      track: kRaceTracks.first,
      playerRacer: kRacers.first,
    );
    expect(sim.itemBoxes.isNotEmpty, isTrue);
    expect(sim.playerRank, inInclusiveRange(1, 6));

    // Semáforo 3-2-1 con Salida Turbo al acelerar en 1
    sim.startRace(withCountdown: true);
    expect(sim.isCountingDown, isTrue);
    expect(sim.countdownNumber, 3);
    for (int i = 0; i < 60; i++) {
      sim.step(0.05, i > 30 ? const Offset(0, -1) : Offset.zero);
    }
    expect(sim.isCountingDown, isFalse);
    expect(sim.running, isTrue);
    expect(sim.isBoosting, isTrue);

    // Usar los 3 power-ups
    sim.heldPowerUp = PowerUpType.snowball;
    expect(sim.usePowerUp(), isTrue);
    expect(sim.projectiles.length, 1);

    sim.heldPowerUp = PowerUpType.shield;
    expect(sim.usePowerUp(), isTrue);
    expect(sim.hasShield, isTrue);

    sim.heldPowerUp = PowerUpType.nitro;
    expect(sim.usePowerUp(), isTrue);
    expect(sim.isBoosting, isTrue);
    expect(sim.usePowerUp(), isFalse);
  });
}
