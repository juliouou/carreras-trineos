import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' as vm;

import '../models/racer.dart';
import '../models/track.dart';
import 'obj_parser.dart';
import 'race_physics.dart';

/// Renderizador 3D 100% offline sobre Canvas Flutter.
/// Proyecta la pista, el arco de meta, árboles/rocas low-poly y la malla real
/// exportada desde Blender (`SledMesh`) para los 6 competidores.
class RaceScenePainter extends CustomPainter {
  final RaceSimulation sim;
  final SledMesh? sledMesh;

  RaceScenePainter({
    required this.sim,
    required this.sledMesh,
  });

  static final vm.Vector3 _sunDir = vm.Vector3(0.45, 0.80, -0.35)..normalize();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final horizonY = h * 0.42;

    // Recortar estrictamente el dibujo 3D al área del escenario para nunca
    // invadir la barra superior de circuitos y pilotos.
    canvas.save();
    canvas.clipRect(Offset.zero & size);

    // 1. Cielo con gradiente del bioma del circuito
    final skyPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [sim.track.skyTop, sim.track.skyBottom],
      ).createShader(Rect.fromLTWH(0, 0, w, horizonY + 8));
    canvas.drawRect(Rect.fromLTWH(0, 0, w, horizonY + 8), skyPaint);

    // Montañas lejanas para profundidad visual
    _drawMountains(canvas, w, horizonY);

    // 2. Suelo
    final groundPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          sim.track.groundColor.withValues(alpha: 0.92),
          sim.track.groundColor,
        ],
      ).createShader(Rect.fromLTWH(0, horizonY, w, h - horizonY));
    canvas.drawRect(Rect.fromLTWH(0, horizonY, w, h - horizonY), groundPaint);

    // 3. Configurar cámara en tercera persona detrás del trineo del jugador
    final p = sim.player;
    final camDist = 8.2;
    final camHeight = 3.9;
    final camX = p.x - math.sin(p.heading) * camDist;
    final camY = p.y + camHeight;
    final camZ = p.z - math.cos(p.heading) * camDist;
    final yaw = p.heading;
    final pitch = -0.23;

    final camera = _Camera(
      pos: vm.Vector3(camX, camY, camZ),
      yaw: yaw,
      pitch: pitch,
      focal: math.min(w, h) * 0.85,
      cx: w * 0.5,
      cy: horizonY + h * 0.04,
    );

    final drawItems = <_DrawPoly>[];

    // 4. Segmentos 3D del circuito + bordes rojo/blanco (kerbs)
    final spline = sim.spline;
    final halfRoad = sim.track.roadWidth * 0.5;
    final kerbW = 1.15;

    for (int i = 0; i < spline.length; i++) {
      final a = spline[i];
      final b = spline[(i + 1) % spline.length];
      final tx = b.x - a.x;
      final tz = b.z - a.z;
      final len = math.max(math.sqrt(tx * tx + tz * tz), 1e-4);
      final nx = -tz / len;
      final nz = tx / len;

      final aL = vm.Vector3(a.x + nx * halfRoad, a.y, a.z + nz * halfRoad);
      final aR = vm.Vector3(a.x - nx * halfRoad, a.y, a.z - nz * halfRoad);
      final bL = vm.Vector3(b.x + nx * halfRoad, b.y, b.z + nz * halfRoad);
      final bR = vm.Vector3(b.x - nx * halfRoad, b.y, b.z - nz * halfRoad);

      // Asfalto/hielo
      _pushQuad(drawItems, camera, aL, aR, bR, bL, sim.track.roadColor,
          depthBias: 100.0);

      // Línea central segmentada
      if (i.isEven) {
        final cW = 0.25;
        _pushQuad(
          drawItems,
          camera,
          vm.Vector3(a.x + nx * cW, a.y + 0.03, a.z + nz * cW),
          vm.Vector3(a.x - nx * cW, a.y + 0.03, a.z - nz * cW),
          vm.Vector3(b.x - nx * cW, b.y + 0.03, b.z - nz * cW),
          vm.Vector3(b.x + nx * cW, b.y + 0.03, b.z + nz * cW),
          Colors.white.withValues(alpha: 0.7),
          depthBias: 99.5,
        );
      }

      // Bordes estilo circuito
      final kerbColor = i.isEven ? sim.track.kerbA : sim.track.kerbB;
      _pushQuad(
        drawItems,
        camera,
        vm.Vector3(a.x + nx * (halfRoad + kerbW), a.y + 0.02,
            a.z + nz * (halfRoad + kerbW)),
        aL,
        bL,
        vm.Vector3(b.x + nx * (halfRoad + kerbW), b.y + 0.02,
            b.z + nz * (halfRoad + kerbW)),
        kerbColor,
        depthBias: 99.8,
      );
      _pushQuad(
        drawItems,
        camera,
        aR,
        vm.Vector3(a.x - nx * (halfRoad + kerbW), a.y + 0.02,
            a.z - nz * (halfRoad + kerbW)),
        vm.Vector3(b.x - nx * (halfRoad + kerbW), b.y + 0.02,
            b.z - nz * (halfRoad + kerbW)),
        bR,
        kerbColor,
        depthBias: 99.8,
      );

      // Meta a cuadros y pórtico en i == 0
      if (i == 0) {
        _drawStartGate(drawItems, camera, a, nx, nz, halfRoad);
      }

      // Pinos / cristales de nieve cada 4 segmentos
      if (i % 4 == 2) {
        final side = (i % 8 == 2) ? 1.0 : -1.0;
        final off = halfRoad + 6.5;
        _pushPineTree(
          drawItems,
          camera,
          vm.Vector3(a.x + nx * side * off, a.y, a.z + nz * side * off),
          sim.track.propColor,
        );
      }
    }

    // 5. Renderizar sombras y los 6 trineos con la malla real de Blender
    final meshToDraw = sledMesh;
    final labelQueue = <_KartLabel>[];
    if (meshToDraw != null) {
      for (final k in sim.karts) {
        final s = k.isPlayer ? 1.55 : 1.45;
        // Sombra proyectada en la pista bajo cada trineo
        final shR = 1.15 * s;
        _pushQuad(
          drawItems,
          camera,
          vm.Vector3(k.x - shR, k.y + 0.04, k.z - shR * 1.15),
          vm.Vector3(k.x + shR, k.y + 0.04, k.z - shR * 1.15),
          vm.Vector3(k.x + shR, k.y + 0.04, k.z + shR * 1.15),
          vm.Vector3(k.x - shR, k.y + 0.04, k.z + shR * 1.15),
          Colors.black.withValues(alpha: 0.28),
          depthBias: 3.5,
        );

        _pushSledMesh(
          drawItems,
          camera,
          meshToDraw,
          k.racer,
          vm.Vector3(k.x, k.y + 0.08, k.z),
          k.heading,
          k.bankAngle,
          scale: s,
        );

        if (!k.isPlayer) {
          final tag = camera.project(vm.Vector3(k.x, k.y + 2.9 * s * 0.78, k.z));
          if (tag != null && tag.depth > 1.5 && tag.depth < 110) {
            labelQueue.add(_KartLabel(tag.screen, '#${k.racer.number}', k.racer.chassisColor));
          }
        }
      }
    }

    // Ordenar de atrás hacia adelante (painter's algorithm)
    drawItems.sort((a, b) => b.depth.compareTo(a.depth));

    final fillPaint = Paint()..style = PaintingStyle.fill;
    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6;

    for (final poly in drawItems) {
      final path = Path()..moveTo(poly.points[0].dx, poly.points[0].dy);
      for (int i = 1; i < poly.points.length; i++) {
        path.lineTo(poly.points[i].dx, poly.points[i].dy);
      }
      path.close();
      fillPaint.color = poly.color;
      canvas.drawPath(path, fillPaint);
      if (poly.outline) {
        strokePaint.color = Colors.black.withValues(alpha: 0.12);
        canvas.drawPath(path, strokePaint);
      }
    }

    // Etiquetas flotantes discretas (#07, #14, ...) sobre los rivales IA
    for (final lbl in labelQueue) {
      final tp = TextPainter(
        text: TextSpan(
          text: lbl.text,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 10,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final padX = 5.0;
      final padY = 2.0;
      final pill = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: lbl.pos,
          width: tp.width + padX * 2,
          height: tp.height + padY * 2,
        ),
        const Radius.circular(6),
      );
      canvas.drawRRect(pill, Paint()..color = lbl.color.withValues(alpha: 0.88));
      tp.paint(canvas, Offset(lbl.pos.dx - tp.width / 2, lbl.pos.dy - tp.height / 2));
    }

    // 6. Minimapa discreto en esquina superior derecha
    _drawMinimap(canvas, size);
    canvas.restore();
  }

  void _drawMountains(Canvas canvas, double w, double horizonY) {
    final shift = (sim.player.heading * 140) % w;
    final paint = Paint()..color = sim.track.skyTop.withValues(alpha: 0.35);
    final path = Path()..moveTo(0, horizonY + 2);
    for (int i = -1; i <= 8; i++) {
      final baseX = i * (w / 5) - shift * 0.25;
      final peakH = 42.0 + ((i.abs() * 29) % 44);
      path.lineTo(baseX + w * 0.1, horizonY - peakH);
      path.lineTo(baseX + w * 0.22, horizonY + 2);
    }
    path.close();
    canvas.drawPath(path, paint);
  }

  void _drawStartGate(
    List<_DrawPoly> out,
    _Camera cam,
    TrackPoint a,
    double nx,
    double nz,
    double halfRoad,
  ) {
    final postH = 7.5;
    final leftBase = vm.Vector3(a.x + nx * (halfRoad + 1), a.y, a.z + nz * (halfRoad + 1));
    final rightBase = vm.Vector3(a.x - nx * (halfRoad + 1), a.y, a.z - nz * (halfRoad + 1));
    final leftTop = vm.Vector3(leftBase.x, leftBase.y + postH, leftBase.z);
    final rightTop = vm.Vector3(rightBase.x, rightBase.y + postH, rightBase.z);

    // Pancarta superior de meta y postes laterales
    final bannerLeft = vm.Vector3(leftTop.x, leftTop.y - 1.3, leftTop.z);
    final bannerRight = vm.Vector3(rightTop.x, rightTop.y - 1.3, rightTop.z);
    final dL = cam.project(leftTop);
    final dR = cam.project(rightTop);
    if (dL != null && dR != null && ((dL.depth + dR.depth) * 0.5) >= 12.0) {
      _pushQuad(
        out,
        cam,
        leftTop,
        rightTop,
        bannerRight,
        bannerLeft,
        const Color(0xFFF59E0B),
        outline: true,
      );
      _pushQuad(
        out,
        cam,
        leftBase,
        vm.Vector3(leftBase.x - nx * 0.8, leftBase.y, leftBase.z - nz * 0.8),
        vm.Vector3(leftTop.x - nx * 0.8, leftTop.y, leftTop.z - nz * 0.8),
        leftTop,
        const Color(0xFFF8FAFC),
        outline: true,
      );
      _pushQuad(
        out,
        cam,
        rightBase,
        vm.Vector3(rightBase.x + nx * 0.8, rightBase.y, rightBase.z + nz * 0.8),
        vm.Vector3(rightTop.x + nx * 0.8, rightTop.y, rightTop.z + nz * 0.8),
        rightTop,
        const Color(0xFFF8FAFC),
        outline: true,
      );
    }

    // Franja a cuadros sobre el asfalto
    const tiles = 8;
    for (int t = 0; t < tiles; t++) {
      final f0 = -halfRoad + (2 * halfRoad / tiles) * t;
      final f1 = -halfRoad + (2 * halfRoad / tiles) * (t + 1);
      final c = t.isEven ? Colors.white : const Color(0xFF111827);
      _pushQuad(
        out,
        cam,
        vm.Vector3(a.x + nx * f0, a.y + 0.05, a.z + nz * f0),
        vm.Vector3(a.x + nx * f1, a.y + 0.05, a.z + nz * f1),
        vm.Vector3(a.x + nx * f1 - nz * 1.4, a.y + 0.05, a.z + nz * f1 + nx * 1.4),
        vm.Vector3(a.x + nx * f0 - nz * 1.4, a.y + 0.05, a.z + nz * f0 + nx * 1.4),
        c,
        depthBias: 98.0,
      );
    }
  }

  void _pushPineTree(
    List<_DrawPoly> out,
    _Camera cam,
    vm.Vector3 base,
    Color foliage,
  ) {
    final c = cam.project(base);
    if (c == null || c.depth > 150) return;

    final top = vm.Vector3(base.x, base.y + 7.2, base.z);
    final l = vm.Vector3(base.x - 2.1, base.y + 1.4, base.z);
    final r = vm.Vector3(base.x + 2.1, base.y + 1.4, base.z);
    final f = vm.Vector3(base.x, base.y + 1.4, base.z + 2.1);

    _pushTri(out, cam, top, l, r, foliage);
    _pushTri(out, cam, top, l, f, _shade(foliage, 0.85));
    _pushTri(out, cam, top, r, f, _shade(foliage, 1.1));
  }

  void _pushSledMesh(
    List<_DrawPoly> out,
    _Camera cam,
    SledMesh mesh,
    RacerProfile racer,
    vm.Vector3 worldPos,
    double heading,
    double bankAngle, {
    double scale = 1.2,
  }) {
    final cosY = math.cos(heading);
    final sinY = math.sin(heading);
    final cosB = math.cos(bankAngle);
    final sinB = math.sin(bankAngle);

    // Pre-proyectar vértices transformados del trineo
    final projected =
        List<_Projected?>.filled(mesh.vertices.length, null, growable: false);
    for (int i = 0; i < mesh.vertices.length; i++) {
      final v = mesh.vertices[i];
      final sx = v.x * scale;
      final sy = v.y * scale;
      final sz = v.z * scale;

      // Inclinación lateral (banking) en curvas
      final bx = sx * cosB - sy * sinB;
      final by = sx * sinB + sy * cosB;

      // Rotación heading en Y
      final wx = worldPos.x + bx * cosY + sz * sinY;
      final wy = worldPos.y + by;
      final wz = worldPos.z - bx * sinY + sz * cosY;

      projected[i] = cam.project(vm.Vector3(wx, wy, wz));
    }

    for (final face in mesh.faces) {
      final p0 = projected[face.a];
      final p1 = projected[face.b];
      final p2 = projected[face.c];
      if (p0 == null || p1 == null || p2 == null) continue;

      final depth = (p0.depth + p1.depth + p2.depth) / 3.0;
      if (depth < 1.2 || depth > 160) continue;

      // Iluminación direccional lambertiana sencilla
      final n = face.normal;
      final rnx = n.x * cosY + n.z * sinY;
      final rnz = -n.x * sinY + n.z * cosY;
      final dot = (rnx * _sunDir.x + n.y * _sunDir.y + rnz * _sunDir.z).clamp(0.0, 1.0);
      final light = 0.52 + dot * 0.48;
      final baseColor = racer.colorForMaterial(face.material);

      out.add(_DrawPoly(
        points: [p0.screen, p1.screen, p2.screen],
        depth: depth,
        color: _shade(baseColor, light),
        outline: true,
      ));
    }
  }

  void _pushQuad(
    List<_DrawPoly> out,
    _Camera cam,
    vm.Vector3 a,
    vm.Vector3 b,
    vm.Vector3 c,
    vm.Vector3 d,
    Color color, {
    double depthBias = 0.0,
    bool outline = false,
  }) {
    final pa = cam.project(a);
    final pb = cam.project(b);
    final pc = cam.project(c);
    final pd = cam.project(d);
    if (pa == null || pb == null || pc == null || pd == null) return;
    final avgDepth = (pa.depth + pb.depth + pc.depth + pd.depth) * 0.25;
    if (avgDepth > 180) return;

    out.add(_DrawPoly(
      points: [pa.screen, pb.screen, pc.screen, pd.screen],
      depth: avgDepth + depthBias,
      color: color,
      outline: outline,
    ));
  }

  void _pushTri(
    List<_DrawPoly> out,
    _Camera cam,
    vm.Vector3 a,
    vm.Vector3 b,
    vm.Vector3 c,
    Color color,
  ) {
    final pa = cam.project(a);
    final pb = cam.project(b);
    final pc = cam.project(c);
    if (pa == null || pb == null || pc == null) return;
    out.add(_DrawPoly(
      points: [pa.screen, pb.screen, pc.screen],
      depth: (pa.depth + pb.depth + pc.depth) / 3.0,
      color: color,
      outline: false,
    ));
  }

  Color _shade(Color color, double factor) {
    final r = ((color.r * 255) * factor).round().clamp(0, 255);
    final g = ((color.g * 255) * factor).round().clamp(0, 255);
    final b = ((color.b * 255) * factor).round().clamp(0, 255);
    return Color.fromARGB((color.a * 255).round().clamp(0, 255), r, g, b);
  }

  void _drawMinimap(Canvas canvas, Size size) {
    const mapSize = 86.0;
    final origin = Offset(size.width - mapSize - 12, 12);
    final rect = Rect.fromLTWH(origin.dx, origin.dy, mapSize, mapSize);

    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(12)),
      Paint()..color = Colors.black.withValues(alpha: 0.48),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(12)),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = Colors.white.withValues(alpha: 0.28),
    );

    const scale = 0.31;
    final center = Offset(origin.dx + mapSize / 2, origin.dy + mapSize / 2);

    final trackPath = Path();
    for (int i = 0; i < sim.spline.length; i++) {
      final pt = sim.spline[i];
      final pos = Offset(center.dx + pt.x * scale, center.dy + pt.z * scale);
      if (i == 0) {
        trackPath.moveTo(pos.dx, pos.dy);
      } else {
        trackPath.lineTo(pos.dx, pos.dy);
      }
    }
    trackPath.close();

    canvas.drawPath(
      trackPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..color = Colors.white.withValues(alpha: 0.72),
    );

    for (final k in sim.karts) {
      final pos = Offset(center.dx + k.x * scale, center.dy + k.z * scale);
      canvas.drawCircle(
        pos,
        k.isPlayer ? 4.4 : 2.8,
        Paint()..color = k.isPlayer ? k.racer.accentColor : k.racer.chassisColor,
      );
      if (k.isPlayer) {
        canvas.drawCircle(
          pos,
          4.4,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4
            ..color = Colors.white,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant RaceScenePainter oldDelegate) => true;
}

class _Camera {
  final vm.Vector3 pos;
  final double yaw;
  final double pitch;
  final double focal;
  final double cx;
  final double cy;
  late final double _cosY = math.cos(-yaw);
  late final double _sinY = math.sin(-yaw);
  late final double _cosP = math.cos(pitch);
  late final double _sinP = math.sin(pitch);

  _Camera({
    required this.pos,
    required this.yaw,
    required this.pitch,
    required this.focal,
    required this.cx,
    required this.cy,
  });

  _Projected? project(vm.Vector3 world) {
    final dx = world.x - pos.x;
    final dy = world.y - pos.y;
    final dz = world.z - pos.z;

    // Girar al espacio de la cámara
    final rx = dx * _cosY + dz * _sinY;
    final rz = -dx * _sinY + dz * _cosY;

    final py = dy * _cosP - rz * _sinP;
    final pz = dy * _sinP + rz * _cosP;

    if (pz <= 1.1) return null;

    final sx = cx + (rx / pz) * focal;
    final sy = cy - (py / pz) * focal;
    return _Projected(Offset(sx, sy), pz);
  }
}

class _Projected {
  final Offset screen;
  final double depth;

  const _Projected(this.screen, this.depth);
}

class _DrawPoly {
  final List<Offset> points;
  final double depth;
  final Color color;
  final bool outline;

  const _DrawPoly({
    required this.points,
    required this.depth,
    required this.color,
    required this.outline,
  });
}

class _KartLabel {
  final Offset pos;
  final String text;
  final Color color;

  const _KartLabel(this.pos, this.text, this.color);
}
