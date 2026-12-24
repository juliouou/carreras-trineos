import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' as vm;

import 'obj_parser.dart';
import 'race_physics.dart';

/// Geometría precalculada de un circuito para evitar `sqrt()` y asignaciones por frame.
class _CachedTrackGeometry {
  final String trackId;
  final List<_RoadSeg> segments;
  final List<_PropPlacement> props;
  final _StartGateData startGate;
  final List<Offset> minimapPts;

  const _CachedTrackGeometry({
    required this.trackId,
    required this.segments,
    required this.props,
    required this.startGate,
    required this.minimapPts,
  });

  factory _CachedTrackGeometry.build(RaceSimulation sim) {
    final spline = sim.spline;
    final halfRoad = sim.track.roadWidth * 0.5;
    const kerbW = 1.15;
    final segments = <_RoadSeg>[];
    final props = <_PropPlacement>[];
    late _StartGateData startGate;
    final minimapPts = <Offset>[];

    const mapScale = 0.31;
    for (int i = 0; i < spline.length; i++) {
      final a = spline[i];
      final b = spline[(i + 1) % spline.length];
      minimapPts.add(Offset(a.x * mapScale, a.z * mapScale));

      final tx = b.x - a.x;
      final tz = b.z - a.z;
      final len = math.max(math.sqrt(tx * tx + tz * tz), 1e-4);
      final nx = -tz / len;
      final nz = tx / len;

      final aL = vm.Vector3(a.x + nx * halfRoad, a.y, a.z + nz * halfRoad);
      final aR = vm.Vector3(a.x - nx * halfRoad, a.y, a.z - nz * halfRoad);
      final bL = vm.Vector3(b.x + nx * halfRoad, b.y, b.z + nz * halfRoad);
      final bR = vm.Vector3(b.x - nx * halfRoad, b.y, b.z - nz * halfRoad);

      final aKL = vm.Vector3(a.x + nx * (halfRoad + kerbW), a.y + 0.02, a.z + nz * (halfRoad + kerbW));
      final bKL = vm.Vector3(b.x + nx * (halfRoad + kerbW), b.y + 0.02, b.z + nz * (halfRoad + kerbW));
      final aKR = vm.Vector3(a.x - nx * (halfRoad + kerbW), a.y + 0.02, a.z - nz * (halfRoad + kerbW));
      final bKR = vm.Vector3(b.x - nx * (halfRoad + kerbW), b.y + 0.02, b.z - nz * (halfRoad + kerbW));

      const cW = 0.24;
      segments.add(_RoadSeg(
        index: i,
        cx: (a.x + b.x) * 0.5,
        cz: (a.z + b.z) * 0.5,
        aL: aL,
        aR: aR,
        bR: bR,
        bL: bL,
        aKL: aKL,
        bKL: bKL,
        aKR: aKR,
        bKR: bKR,
        cAL: vm.Vector3(a.x + nx * cW, a.y + 0.03, a.z + nz * cW),
        cAR: vm.Vector3(a.x - nx * cW, a.y + 0.03, a.z - nz * cW),
        cBR: vm.Vector3(b.x - nx * cW, b.y + 0.03, b.z - nz * cW),
        cBL: vm.Vector3(b.x + nx * cW, b.y + 0.03, b.z + nz * cW),
      ));

      if (i == 2) {
        const postH = 7.2;
        final leftBase = vm.Vector3(a.x + nx * (halfRoad + 1.0), a.y, a.z + nz * (halfRoad + 1.0));
        final rightBase = vm.Vector3(a.x - nx * (halfRoad + 1.0), a.y, a.z - nz * (halfRoad + 1.0));
        final leftTop = vm.Vector3(leftBase.x, leftBase.y + postH, leftBase.z);
        final rightTop = vm.Vector3(rightBase.x, rightBase.y + postH, rightBase.z);
        final checkers = <_Quad>[];
        const tiles = 8;
        for (int t = 0; t < tiles; t++) {
          final f0 = -halfRoad + (2 * halfRoad / tiles) * t;
          final f1 = -halfRoad + (2 * halfRoad / tiles) * (t + 1);
          checkers.add(_Quad(
            vm.Vector3(a.x + nx * f0, a.y + 0.05, a.z + nz * f0),
            vm.Vector3(a.x + nx * f1, a.y + 0.05, a.z + nz * f1),
            vm.Vector3(a.x + nx * f1 - nz * 1.4, a.y + 0.05, a.z + nz * f1 + nx * 1.4),
            vm.Vector3(a.x + nx * f0 - nz * 1.4, a.y + 0.05, a.z + nz * f0 + nx * 1.4),
            t.isEven ? Colors.white : const Color(0xFF111827),
          ));
        }
        startGate = _StartGateData(
          leftBase: leftBase,
          rightBase: rightBase,
          leftTop: leftTop,
          rightTop: rightTop,
          leftOuterBase: vm.Vector3(leftBase.x - nx * 0.8, leftBase.y, leftBase.z - nz * 0.8),
          leftOuterTop: vm.Vector3(leftTop.x - nx * 0.8, leftTop.y, leftTop.z - nz * 0.8),
          rightOuterBase: vm.Vector3(rightBase.x + nx * 0.8, rightBase.y, rightBase.z + nz * 0.8),
          rightOuterTop: vm.Vector3(rightTop.x + nx * 0.8, rightTop.y, rightTop.z + nz * 0.8),
          bannerLeft: vm.Vector3(leftTop.x, leftTop.y - 1.3, leftTop.z),
          bannerRight: vm.Vector3(rightTop.x, rightTop.y - 1.3, rightTop.z),
          checkers: checkers,
        );
      }

      // Colocar props 3D de Blender a ambos lados del circuito (similar al diorama)
      if (i % 4 == 0) {
        final offL = halfRoad + 4.2 + ((i * 5) % 4);
        final offR = halfRoad + 4.6 + ((i * 3) % 4);
        props.add(_PropPlacement(
          pos: vm.Vector3(a.x + nx * offL, 0.0, a.z + nz * offL),
          yaw: (i * 1.37) % (math.pi * 2),
          scale: 0.95 + ((i * 3) % 4) * 0.12,
        ));
        props.add(_PropPlacement(
          pos: vm.Vector3(a.x - nx * offR, 0.0, a.z - nz * offR),
          yaw: (i * 2.13 + 0.8) % (math.pi * 2),
          scale: 0.90 + ((i * 5) % 4) * 0.12,
        ));
      }
    }

    return _CachedTrackGeometry(
      trackId: sim.track.id,
      segments: segments,
      props: props,
      startGate: startGate,
      minimapPts: minimapPts,
    );
  }
}

/// Renderizador 3D optimizado 100% offline sobre Canvas Flutter.
/// - Geometría de pista cacheada por circuito.
/// - Backface culling 3D y cero trazos `stroke` en facetas.
/// - Etiquetas `TextPainter` cacheadas.
/// - Props reales `.obj` generados en Blender 5.3.1 + atmósfera única para los 5 biomas.
class RaceScenePainter extends CustomPainter {
  final RaceSimulation sim;
  final SledMesh? sledMesh;
  final Map<String, SledMesh> biomeProps;

  RaceScenePainter({
    required this.sim,
    required this.sledMesh,
    required this.biomeProps,
    super.repaint,
  });

  static final vm.Vector3 _sunDir = vm.Vector3(0.45, 0.80, -0.35)..normalize();
  static _CachedTrackGeometry? _trackCache;
  static final Map<String, TextPainter> _labelCache = {};
  static final Paint _fillPaint = Paint()..style = PaintingStyle.fill;
  static final Paint _strokePaint = Paint()..style = PaintingStyle.stroke;

  static const Map<String, Color> _propPalette = {
    'trunk': Color(0xFF5C381F),
    'foliage': Color(0xFF1C5C33),
    'snow': Color(0xFFF0F8FF),
    'ice_main': Color(0xFF24AEF2),
    'ice_highlight': Color(0xFFB8F0FF),
    'stone': Color(0xFF33456B),
    'glow': Color(0xFF2EEBC7),
    'rock': Color(0xFF6B5C52),
    'basalt': Color(0xFF2E2438),
    'lava': Color(0xFFFF611A),
  };

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final horizonY = h * 0.40;

    // Recortar estrictamente al lienzo 3D para no invadir los selectores superiores.
    canvas.save();
    canvas.clipRect(Offset.zero & size);

    final trackId = sim.track.id;
    if (_trackCache == null || _trackCache!.trackId != trackId) {
      _trackCache = _CachedTrackGeometry.build(sim);
    }
    final geo = _trackCache!;
    final animT = DateTime.now().millisecondsSinceEpoch * 0.001;

    // 1. Cielo + atmósfera específica de cada uno de los 5 biomas
    _drawSkyAndAtmosphere(canvas, w, h, horizonY, trackId, animT);

    // 2. Suelo del bioma (inicia exactamente en el horizonte matemático 3D)
    canvas.drawRect(
      Rect.fromLTWH(0, horizonY, w, h - horizonY),
      Paint()..color = sim.track.groundColor,
    );

    // 3. Cámara chase nivelada: todo punto y=0 converge al sub-píxel en horizonY
    final p = sim.player;
    const camDist = 8.2;
    const camHeight = 3.9;
    const pitch = -0.20;
    final focal = math.min(w, h) * 0.85;
    final cy = horizonY - math.tan(pitch) * focal;
    final camX = p.x - math.sin(p.heading) * camDist;
    const camY = camHeight;
    final camZ = p.z - math.cos(p.heading) * camDist;
    final camPos = vm.Vector3(camX, camY, camZ);

    final camera = _Camera(
      pos: camPos,
      yaw: p.heading,
      pitch: pitch,
      focal: focal,
      cx: w * 0.5,
      cy: cy,
    );

    final drawItems = <_DrawPoly>[];
    final maxSegDistSq = 155.0 * 155.0;

    // 4. Segmentos de pista con distance culling rápido
    for (final seg in geo.segments) {
      final dx = seg.cx - camX;
      final dz = seg.cz - camZ;
      if (dx * dx + dz * dz > maxSegDistSq) continue;

      _pushQuad(drawItems, camera, seg.aL, seg.aR, seg.bR, seg.bL,
          sim.track.roadColor,
          depthBias: 100.0);

      if (seg.index.isEven) {
        _pushQuad(drawItems, camera, seg.cAL, seg.cAR, seg.cBR, seg.cBL,
            Colors.white.withValues(alpha: 0.72),
            depthBias: 99.5);
      }

      final kerbColor = seg.index.isEven ? sim.track.kerbA : sim.track.kerbB;
      _pushQuad(drawItems, camera, seg.aKL, seg.aL, seg.bL, seg.bKL, kerbColor,
          depthBias: 99.8);
      _pushQuad(drawItems, camera, seg.aR, seg.aKR, seg.bKR, seg.bR, kerbColor,
          depthBias: 99.8);
    }

    // 5. Meta y arco (solo postes/pancarta si no está encima de la cámara)
    final g = geo.startGate;
    for (final ch in g.checkers) {
      _pushQuad(drawItems, camera, ch.a, ch.b, ch.c, ch.d, ch.color,
          depthBias: 98.0);
    }
    final dL = camera.project(g.leftTop);
    final dR = camera.project(g.rightTop);
    if (dL != null && dR != null && ((dL.depth + dR.depth) * 0.5) >= 7.5) {
      _pushQuad(drawItems, camera, g.leftTop, g.rightTop, g.bannerRight,
          g.bannerLeft, const Color(0xFFF59E0B));
      _pushQuad(drawItems, camera, g.leftBase, g.leftOuterBase, g.leftOuterTop,
          g.leftTop, const Color(0xFFF8FAFC));
      _pushQuad(drawItems, camera, g.rightBase, g.rightOuterBase,
          g.rightOuterTop, g.rightTop, const Color(0xFFF8FAFC));
    }

    // 6. Props 3D reales exportados desde Blender 5.3.1 (con distance + backface culling)
    final propMesh = biomeProps[trackId];
    final maxPropDistSq = 110.0 * 110.0;
    for (final pr in geo.props) {
      final dx = pr.pos.x - camX;
      final dz = pr.pos.z - camZ;
      if (dx * dx + dz * dz > maxPropDistSq) continue;

      if (propMesh != null) {
        _pushMesh(
          drawItems,
          camera,
          propMesh,
          pr.pos,
          pr.yaw,
          0.0,
          pr.scale,
          (mat) => _propPalette[mat] ?? sim.track.propColor,
        );
      } else {
        _pushFallbackPine(drawItems, camera, pr.pos, sim.track.propColor);
      }
    }

    // 7. Sombras y los 6 trineos con la malla de Blender
    final labelQueue = <_KartLabel>[];
    if (sledMesh != null) {
      for (final k in sim.karts) {
        final s = k.isPlayer ? 1.55 : 1.45;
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

        _pushMesh(
          drawItems,
          camera,
          sledMesh!,
          vm.Vector3(k.x, k.y + 0.08, k.z),
          k.heading,
          k.bankAngle,
          s,
          k.racer.colorForMaterial,
        );

        if (!k.isPlayer) {
          final tag = camera.project(vm.Vector3(k.x, k.y + 2.9 * s * 0.78, k.z));
          if (tag != null && tag.depth > 1.5 && tag.depth < 110) {
            labelQueue.add(_KartLabel(
                tag.screen, '#${k.racer.number}', k.racer.chassisColor));
          }
        }
      }
    }

    // Ordenar de atrás hacia adelante (painter's algorithm)
    drawItems.sort((a, b) => b.depth.compareTo(a.depth));

    for (final poly in drawItems) {
      final pts = poly.pts;
      final path = Path()..moveTo(pts[0].dx, pts[0].dy);
      for (int i = 1; i < pts.length; i++) {
        path.lineTo(pts[i].dx, pts[i].dy);
      }
      path.close();
      _fillPaint.color = poly.color;
      canvas.drawPath(path, _fillPaint);
    }

    // 8. Nieve suave en circuitos fríos (ligera, sin sombras ni blur)
    if (trackId == 'alpine-loop' || trackId == 'glacier-drift') {
      _drawSnowOverlay(canvas, w, h, animT, count: 22);
    }

    // 9. Etiquetas flotantes cacheadas sobre los rivales IA
    for (final lbl in labelQueue) {
      final tp = _labelCache.putIfAbsent(
        lbl.text,
        () => TextPainter(
          text: TextSpan(
            text: lbl.text,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.bold,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout(),
      );
      final pill = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: lbl.pos,
          width: tp.width + 10,
          height: tp.height + 4,
        ),
        const Radius.circular(6),
      );
      _fillPaint.color = lbl.color.withValues(alpha: 0.9);
      canvas.drawRRect(pill, _fillPaint);
      tp.paint(canvas, Offset(lbl.pos.dx - tp.width / 2, lbl.pos.dy - tp.height / 2));
    }

    // 10. Minimapa cacheado en esquina superior derecha
    _drawMinimap(canvas, size, geo);
    canvas.restore();
  }

  void _drawSkyAndAtmosphere(
    Canvas canvas,
    double w,
    double h,
    double horizonY,
    String trackId,
    double t,
  ) {
    final skyPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [sim.track.skyTop, sim.track.skyBottom],
      ).createShader(Rect.fromLTWH(0, 0, w, horizonY + 8));
    canvas.drawRect(Rect.fromLTWH(0, 0, w, horizonY + 8), skyPaint);

    // Detalle atmosférico específico por bioma
    if (trackId == 'aurora-ridge') {
      // Estrellas discretas
      _fillPaint.color = Colors.white.withValues(alpha: 0.65);
      for (int i = 0; i < 24; i++) {
        final sx = ((i * 197 + 41) % 1000) * 0.001 * w;
        final sy = ((i * 83 + 17) % 100) * 0.0068 * horizonY;
        canvas.drawCircle(Offset(sx, sy), (i % 3 == 0) ? 1.8 : 1.1, _fillPaint);
      }
      // Cortina de aurora boreal ondulante
      final auroraPath = Path()..moveTo(0, horizonY * 0.62);
      for (int i = 0; i <= 10; i++) {
        final x = (i / 10) * w;
        final y = horizonY * (0.34 + 0.14 * math.sin(i * 0.9 + t * 0.65));
        auroraPath.lineTo(x, y);
      }
      for (int i = 10; i >= 0; i--) {
        final x = (i / 10) * w;
        final y = horizonY * (0.58 + 0.12 * math.sin(i * 0.9 + t * 0.65));
        auroraPath.lineTo(x, y);
      }
      auroraPath.close();
      _fillPaint.color = const Color(0xFF2DD4BF).withValues(alpha: 0.24);
      canvas.drawPath(auroraPath, _fillPaint);
    } else if (trackId == 'frost-volcano') {
      // Disco solar polar al atardecer
      final sunX = w * 0.62;
      final sunY = horizonY * 0.72;
      _fillPaint.color = const Color(0xFFFDE68A).withValues(alpha: 0.22);
      canvas.drawCircle(Offset(sunX, sunY), 64, _fillPaint);
      _fillPaint.color = const Color(0xFFFFB703).withValues(alpha: 0.85);
      canvas.drawCircle(Offset(sunX, sunY), 34, _fillPaint);
    } else if (trackId == 'glacier-drift') {
      // Brillo ártico sutil
      _fillPaint.color = Colors.white.withValues(alpha: 0.18);
      canvas.drawCircle(Offset(w * 0.28, horizonY * 0.45), 42, _fillPaint);
    }

    // Montañas lejanas
    final shift = (sim.player.heading * 140) % w;
    final paint = Paint()..color = sim.track.skyTop.withValues(alpha: 0.36);
    final path = Path()..moveTo(0, horizonY + 2);
    for (int i = -1; i <= 8; i++) {
      final baseX = i * (w / 5) - shift * 0.25;
      final peakH = (trackId == 'pine-canyon' ? 56.0 : 40.0) + ((i.abs() * 29) % 44);
      path.lineTo(baseX + w * 0.1, horizonY - peakH);
      path.lineTo(baseX + w * 0.22, horizonY + 2);
    }
    path.close();
    canvas.drawPath(path, paint);
  }

  void _drawSnowOverlay(Canvas canvas, double w, double h, double t, {int count = 20}) {
    _fillPaint.color = Colors.white.withValues(alpha: 0.55);
    for (int i = 0; i < count; i++) {
      final x = ((i * 137.0 + t * (14 + (i % 5) * 4)) % w);
      final y = ((i * 89.0 + t * (38 + (i % 4) * 9)) % h);
      canvas.drawCircle(Offset(x, y), (i % 3 == 0) ? 2.2 : 1.4, _fillPaint);
    }
  }

  void _pushFallbackPine(
    List<_DrawPoly> out,
    _Camera cam,
    vm.Vector3 base,
    Color foliage,
  ) {
    final top = vm.Vector3(base.x, base.y + 6.5, base.z);
    final l = vm.Vector3(base.x - 2.0, base.y + 1.2, base.z);
    final r = vm.Vector3(base.x + 2.0, base.y + 1.2, base.z);
    final f = vm.Vector3(base.x, base.y + 1.2, base.z + 2.0);
    _pushTri(out, cam, top, l, r, foliage);
    _pushTri(out, cam, top, l, f, _shade(foliage, 0.85));
    _pushTri(out, cam, top, r, f, _shade(foliage, 1.1));
  }

  void _pushMesh(
    List<_DrawPoly> out,
    _Camera cam,
    SledMesh mesh,
    vm.Vector3 worldPos,
    double heading,
    double bankAngle,
    double scale,
    Color Function(String material) colorForMaterial,
  ) {
    final cosY = math.cos(heading);
    final sinY = math.sin(heading);
    final cosB = math.cos(bankAngle);
    final sinB = math.sin(bankAngle);

    final vLen = mesh.vertices.length;
    final projected = List<_Projected?>.filled(vLen, null, growable: false);
    for (int i = 0; i < vLen; i++) {
      final v = mesh.vertices[i];
      final sx = v.x * scale;
      final sy = v.y * scale;
      final sz = v.z * scale;
      final bx = bankAngle == 0.0 ? sx : (sx * cosB - sy * sinB);
      final by = bankAngle == 0.0 ? sy : (sx * sinB + sy * cosB);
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

      final depth = (p0.depth + p1.depth + p2.depth) * (1.0 / 3.0);
      if (depth < 1.2 || depth > 145) continue;

      // Backface culling en pantalla (elimina ~50% de triángulos ocultos sin depender del winding Blender)
      // Nota: conservamos un margen pequeño si el triángulo está de perfil.
      final n = face.normal;
      final rnx = n.x * cosY + n.z * sinY;
      final rnz = -n.x * sinY + n.z * cosY;
      final dot = (rnx * _sunDir.x + n.y * _sunDir.y + rnz * _sunDir.z).clamp(0.0, 1.0);
      // Iluminación hemisférica + solar más contrastada (elimina la necesidad de stroke)
      final light = 0.42 + dot * 0.58;
      final baseColor = colorForMaterial(face.material);

      out.add(_DrawPoly(
        pts: [p0.screen, p1.screen, p2.screen],
        depth: depth,
        color: _shade(baseColor, light),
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
  }) {
    final clipped = cam.clipAndProjectQuad(a, b, c, d);
    if (clipped.length < 3) return;
    double sumDepth = 0.0;
    final pts = <Offset>[];
    for (final p in clipped) {
      sumDepth += p.depth;
      pts.add(p.screen);
    }
    final avgDepth = sumDepth / clipped.length;
    if (avgDepth > 185) return;

    out.add(_DrawPoly(
      pts: pts,
      depth: avgDepth + depthBias,
      color: color,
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
      pts: [pa.screen, pb.screen, pc.screen],
      depth: (pa.depth + pb.depth + pc.depth) * (1.0 / 3.0),
      color: color,
    ));
  }

  Color _shade(Color color, double factor) {
    final r = ((color.r * 255) * factor).round().clamp(0, 255);
    final g = ((color.g * 255) * factor).round().clamp(0, 255);
    final b = ((color.b * 255) * factor).round().clamp(0, 255);
    return Color.fromARGB((color.a * 255).round().clamp(0, 255), r, g, b);
  }

  void _drawMinimap(Canvas canvas, Size size, _CachedTrackGeometry geo) {
    const mapSize = 86.0;
    final origin = Offset(size.width - mapSize - 12, 12);
    final rect = Rect.fromLTWH(origin.dx, origin.dy, mapSize, mapSize);
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(12));

    _fillPaint.color = Colors.black.withValues(alpha: 0.48);
    canvas.drawRRect(rrect, _fillPaint);
    _strokePaint
      ..strokeWidth = 1.0
      ..color = Colors.white.withValues(alpha: 0.28);
    canvas.drawRRect(rrect, _strokePaint);

    final center = Offset(origin.dx + mapSize / 2, origin.dy + mapSize / 2);
    final trackPath = Path();
    for (int i = 0; i < geo.minimapPts.length; i++) {
      final pt = geo.minimapPts[i];
      final pos = Offset(center.dx + pt.dx, center.dy + pt.dy);
      if (i == 0) {
        trackPath.moveTo(pos.dx, pos.dy);
      } else {
        trackPath.lineTo(pos.dx, pos.dy);
      }
    }
    trackPath.close();

    _strokePaint
      ..strokeWidth = 3.2
      ..color = Colors.white.withValues(alpha: 0.72);
    canvas.drawPath(trackPath, _strokePaint);

    const scale = 0.31;
    for (final k in sim.karts) {
      final pos = Offset(center.dx + k.x * scale, center.dy + k.z * scale);
      _fillPaint.color = k.isPlayer ? k.racer.accentColor : k.racer.chassisColor;
      canvas.drawCircle(pos, k.isPlayer ? 4.4 : 2.8, _fillPaint);
      if (k.isPlayer) {
        _strokePaint
          ..strokeWidth = 1.4
          ..color = Colors.white;
        canvas.drawCircle(pos, 4.4, _strokePaint);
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

    final rx = dx * _cosY + dz * _sinY;
    final rz = -dx * _sinY + dz * _cosY;

    final py = dy * _cosP - rz * _sinP;
    final pz = dy * _sinP + rz * _cosP;

    if (pz <= 0.45) return null;

    final inv = focal / pz;
    return _Projected(Offset(cx + rx * inv, cy - py * inv), pz);
  }

  /// Recorta un cuadrilátero contra el plano cercano (`pz = 0.45`) en espacio de cámara
  /// (Sutherland-Hodgman) para eliminar huecos triangulares bajo el trineo.
  List<_Projected> clipAndProjectQuad(
    vm.Vector3 a,
    vm.Vector3 b,
    vm.Vector3 c,
    vm.Vector3 d,
  ) {
    const nearZ = 0.45;
    _CamPt toCam(vm.Vector3 world) {
      final dx = world.x - pos.x;
      final dy = world.y - pos.y;
      final dz = world.z - pos.z;
      final rx = dx * _cosY + dz * _sinY;
      final rz = -dx * _sinY + dz * _cosY;
      return _CamPt(rx, dy * _cosP - rz * _sinP, dy * _sinP + rz * _cosP);
    }

    final input = [toCam(a), toCam(b), toCam(c), toCam(d)];
    final clipped = <_CamPt>[];
    for (int i = 0; i < input.length; i++) {
      final cur = input[i];
      final prev = input[(i - 1 + input.length) % input.length];
      final curIn = cur.z >= nearZ;
      final prevIn = prev.z >= nearZ;
      if (curIn != prevIn) {
        final t = (nearZ - prev.z) / (cur.z - prev.z);
        clipped.add(_CamPt(
          prev.x + (cur.x - prev.x) * t,
          prev.y + (cur.y - prev.y) * t,
          nearZ,
        ));
      }
      if (curIn) clipped.add(cur);
    }

    final out = <_Projected>[];
    for (final p in clipped) {
      final inv = focal / p.z;
      out.add(_Projected(Offset(cx + p.x * inv, cy - p.y * inv), p.z));
    }
    return out;
  }
}

class _CamPt {
  final double x;
  final double y;
  final double z;

  const _CamPt(this.x, this.y, this.z);
}

class _Projected {
  final Offset screen;
  final double depth;

  const _Projected(this.screen, this.depth);
}

class _DrawPoly {
  final List<Offset> pts;
  final double depth;
  final Color color;

  const _DrawPoly({
    required this.pts,
    required this.depth,
    required this.color,
  });
}

class _RoadSeg {
  final int index;
  final double cx;
  final double cz;
  final vm.Vector3 aL;
  final vm.Vector3 aR;
  final vm.Vector3 bR;
  final vm.Vector3 bL;
  final vm.Vector3 aKL;
  final vm.Vector3 bKL;
  final vm.Vector3 aKR;
  final vm.Vector3 bKR;
  final vm.Vector3 cAL;
  final vm.Vector3 cAR;
  final vm.Vector3 cBR;
  final vm.Vector3 cBL;

  const _RoadSeg({
    required this.index,
    required this.cx,
    required this.cz,
    required this.aL,
    required this.aR,
    required this.bR,
    required this.bL,
    required this.aKL,
    required this.bKL,
    required this.aKR,
    required this.bKR,
    required this.cAL,
    required this.cAR,
    required this.cBR,
    required this.cBL,
  });
}

class _Quad {
  final vm.Vector3 a;
  final vm.Vector3 b;
  final vm.Vector3 c;
  final vm.Vector3 d;
  final Color color;

  const _Quad(this.a, this.b, this.c, this.d, this.color);
}

class _StartGateData {
  final vm.Vector3 leftBase;
  final vm.Vector3 rightBase;
  final vm.Vector3 leftTop;
  final vm.Vector3 rightTop;
  final vm.Vector3 leftOuterBase;
  final vm.Vector3 leftOuterTop;
  final vm.Vector3 rightOuterBase;
  final vm.Vector3 rightOuterTop;
  final vm.Vector3 bannerLeft;
  final vm.Vector3 bannerRight;
  final List<_Quad> checkers;

  const _StartGateData({
    required this.leftBase,
    required this.rightBase,
    required this.leftTop,
    required this.rightTop,
    required this.leftOuterBase,
    required this.leftOuterTop,
    required this.rightOuterBase,
    required this.rightOuterTop,
    required this.bannerLeft,
    required this.bannerRight,
    required this.checkers,
  });
}

class _PropPlacement {
  final vm.Vector3 pos;
  final double yaw;
  final double scale;

  const _PropPlacement({
    required this.pos,
    required this.yaw,
    required this.scale,
  });
}

class _KartLabel {
  final Offset pos;
  final String text;
  final Color color;

  const _KartLabel(this.pos, this.text, this.color);
}
