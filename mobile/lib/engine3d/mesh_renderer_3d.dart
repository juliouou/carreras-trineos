import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' as vm;

import 'obj_parser.dart';
import 'race_physics.dart';

enum _PropKind { secondary, hero, flag, grandstand }

/// Geometría precalculada de un circuito + variante para evitar `sqrt()` y allocs por frame.
class _CachedTrackGeometry {
  final String cacheKey;
  final List<_RoadSeg> segments;
  final List<_PropPlacement> props;
  final List<_OverheadArch> overheadArches;
  final _StartGateData startGate;
  final List<Offset> minimapPts;

  const _CachedTrackGeometry({
    required this.cacheKey,
    required this.segments,
    required this.props,
    required this.overheadArches,
    required this.startGate,
    required this.minimapPts,
  });

  factory _CachedTrackGeometry.build(RaceSimulation sim) {
    final spline = sim.spline;
    final n = spline.length;
    final halfRoad = sim.track.roadWidth * 0.5;
    const kerbW = 1.15;
    final segments = <_RoadSeg>[];
    final props = <_PropPlacement>[];
    final overheadArches = <_OverheadArch>[];
    late _StartGateData startGate;
    final minimapPts = <Offset>[];
    final boostSet = sim.boostIndices;
    final specialSet = sim.specialIndices;
    final archIndices = <int>{
      ((18 / 100.0) * n).round() % n,
      ((48 / 100.0) * n).round() % n,
      ((76 / 100.0) * n).round() % n,
    };

    const mapScale = 0.31;
    for (int i = 0; i < n; i++) {
      final a = spline[i];
      final b = spline[(i + 1) % n];
      final prev = spline[(i - 1 + n) % n];
      minimapPts.add(Offset(a.x * mapScale, a.z * mapScale));

      final tx = b.x - a.x;
      final tz = b.z - a.z;
      final len = math.max(math.sqrt(tx * tx + tz * tz), 1e-4);
      final utx = tx / len;
      final utz = tz / len;
      final nx = -utz;
      final nz = utx;

      final ptx = a.x - prev.x;
      final ptz = a.z - prev.z;
      final plen = math.max(math.sqrt(ptx * ptx + ptz * ptz), 1e-4);
      final turnCross = (ptx / plen) * utz - (ptz / plen) * utx;

      final oX = utx * 0.14;
      final oZ = utz * 0.14;
      final aL = vm.Vector3(a.x + nx * halfRoad, a.y, a.z + nz * halfRoad);
      final aR = vm.Vector3(a.x - nx * halfRoad, a.y, a.z - nz * halfRoad);
      final bL = vm.Vector3(b.x + nx * halfRoad + oX, b.y, b.z + nz * halfRoad + oZ);
      final bR = vm.Vector3(b.x - nx * halfRoad + oX, b.y, b.z - nz * halfRoad + oZ);

      final aKL = vm.Vector3(a.x + nx * (halfRoad + kerbW), a.y + 0.02, a.z + nz * (halfRoad + kerbW));
      final bKL = vm.Vector3(b.x + nx * (halfRoad + kerbW) + oX, b.y + 0.02, b.z + nz * (halfRoad + kerbW) + oZ);
      final aKR = vm.Vector3(a.x - nx * (halfRoad + kerbW), a.y + 0.02, a.z - nz * (halfRoad + kerbW));
      final bKR = vm.Vector3(b.x - nx * (halfRoad + kerbW) + oX, b.y + 0.02, b.z - nz * (halfRoad + kerbW) + oZ);

      const cW = 0.24;
      final isBoost = boostSet.contains(i);
      final isSpecial = specialSet.contains(i);

      final specialQuads = <_Quad>[];
      if (isSpecial) {
        final accent = sim.track.surfaceAccentColor;
        switch (sim.track.id) {
          case 'pine-canyon':
            // Tablones transversales de puente de madera
            if (i.isEven) {
              specialQuads.add(_Quad(
                vm.Vector3(a.x + nx * (halfRoad - 0.5), 0.035, a.z + nz * (halfRoad - 0.5)),
                vm.Vector3(a.x - nx * (halfRoad - 0.5), 0.035, a.z - nz * (halfRoad - 0.5)),
                vm.Vector3(b.x - nx * (halfRoad - 0.5), 0.035, b.z - nz * (halfRoad - 0.5)),
                vm.Vector3(b.x + nx * (halfRoad - 0.5), 0.035, b.z + nz * (halfRoad - 0.5)),
                accent.withValues(alpha: 0.72),
              ));
            } else {
              specialQuads.add(_Quad(
                vm.Vector3(a.x + nx * (halfRoad - 0.5), 0.035, a.z + nz * (halfRoad - 0.5)),
                vm.Vector3(a.x - nx * (halfRoad - 0.5), 0.035, a.z - nz * (halfRoad - 0.5)),
                vm.Vector3(b.x - nx * (halfRoad - 0.5), 0.035, b.z - nz * (halfRoad - 0.5)),
                vm.Vector3(b.x + nx * (halfRoad - 0.5), 0.035, b.z + nz * (halfRoad - 0.5)),
                const Color(0xFF6B4226).withValues(alpha: 0.72),
              ));
            }
            break;
          case 'glacier-drift':
            // Capa brillante de hielo resbaladizo
            specialQuads.add(_Quad(
              vm.Vector3(a.x + nx * (halfRoad * 0.85), 0.035, a.z + nz * (halfRoad * 0.85)),
              vm.Vector3(a.x - nx * (halfRoad * 0.85), 0.035, a.z - nz * (halfRoad * 0.85)),
              vm.Vector3(b.x - nx * (halfRoad * 0.85), 0.035, b.z - nz * (halfRoad * 0.85)),
              vm.Vector3(b.x + nx * (halfRoad * 0.85), 0.035, b.z + nz * (halfRoad * 0.85)),
              accent.withValues(alpha: 0.34),
            ));
            break;
          case 'aurora-ridge':
            // Carriles laterales neón boreal
            for (final side in const [-1.0, 1.0]) {
              final r0 = side * (halfRoad - 1.35);
              final r1 = side * (halfRoad - 0.55);
              specialQuads.add(_Quad(
                vm.Vector3(a.x + nx * r0, 0.04, a.z + nz * r0),
                vm.Vector3(a.x + nx * r1, 0.04, a.z + nz * r1),
                vm.Vector3(b.x + nx * r1, 0.04, b.z + nz * r1),
                vm.Vector3(b.x + nx * r0, 0.04, b.z + nz * r0),
                (i.isEven ? accent : const Color(0xFFA78BFA)).withValues(alpha: 0.82),
              ));
            }
            break;
          case 'frost-volcano':
            // Grietas/bordes incandescentes de magma
            for (final side in const [-1.0, 1.0]) {
              final r0 = side * (halfRoad - 1.25);
              final r1 = side * (halfRoad - 0.45);
              specialQuads.add(_Quad(
                vm.Vector3(a.x + nx * r0, 0.04, a.z + nz * r0),
                vm.Vector3(a.x + nx * r1, 0.04, a.z + nz * r1),
                vm.Vector3(b.x + nx * r1, 0.04, b.z + nz * r1),
                vm.Vector3(b.x + nx * r0, 0.04, b.z + nz * r0),
                (i % 3 == 0 ? const Color(0xFFFBBF24) : accent).withValues(alpha: 0.78),
              ));
            }
            break;
          default:
            // Nieve fresca en bordes del Circuito Alpino
            for (final side in const [-1.0, 1.0]) {
              final r0 = side * (halfRoad - 1.4);
              final r1 = side * halfRoad;
              specialQuads.add(_Quad(
                vm.Vector3(a.x + nx * r0, 0.035, a.z + nz * r0),
                vm.Vector3(a.x + nx * r1, 0.035, a.z + nz * r1),
                vm.Vector3(b.x + nx * r1, 0.035, b.z + nz * r1),
                vm.Vector3(b.x + nx * r0, 0.035, b.z + nz * r0),
                accent.withValues(alpha: 0.48),
              ));
            }
        }
      }

      final boostQuads = <_Quad>[];
      if (isBoost) {
        final padW = halfRoad * 0.46;
        final cx0 = (a.x + b.x) * 0.5;
        final cz0 = (a.z + b.z) * 0.5;
        // Base turquesa brillante del Turbo Pad
        boostQuads.add(_Quad(
          vm.Vector3(a.x + nx * padW, 0.05, a.z + nz * padW),
          vm.Vector3(a.x - nx * padW, 0.05, a.z - nz * padW),
          vm.Vector3(b.x - nx * padW, 0.05, b.z - nz * padW),
          vm.Vector3(b.x + nx * padW, 0.05, b.z + nz * padW),
          const Color(0xFF00F5D4),
        ));
        // Chevron dorado central que apunta en el sentido de marcha
        final tipX = cx0 + utx * 1.4;
        final tipZ = cz0 + utz * 1.4;
        final backX = cx0 - utx * 1.1;
        final backZ = cz0 - utz * 1.1;
        boostQuads.add(_Quad(
          vm.Vector3(backX + nx * (padW * 0.72), 0.06, backZ + nz * (padW * 0.72)),
          vm.Vector3(tipX + nx * 0.2, 0.06, tipZ + nz * 0.2),
          vm.Vector3(tipX - nx * 0.2, 0.06, tipZ - nz * 0.2),
          vm.Vector3(backX - nx * (padW * 0.72), 0.06, backZ - nz * (padW * 0.72)),
          const Color(0xFFFACC15),
        ));
      }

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
        specialQuads: specialQuads,
        boostQuads: boostQuads,
      ));

      if (i == 2) {
        const postH = 7.4;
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
          leftOuterBase: vm.Vector3(leftBase.x - nx * 0.85, leftBase.y, leftBase.z - nz * 0.85),
          leftOuterTop: vm.Vector3(leftTop.x - nx * 0.85, leftTop.y, leftTop.z - nz * 0.85),
          rightOuterBase: vm.Vector3(rightBase.x + nx * 0.85, rightBase.y, rightBase.z + nz * 0.85),
          rightOuterTop: vm.Vector3(rightTop.x + nx * 0.85, rightTop.y, rightTop.z + nz * 0.85),
          bannerLeft: vm.Vector3(leftTop.x, leftTop.y - 1.35, leftTop.z),
          bannerRight: vm.Vector3(rightTop.x, rightTop.y - 1.35, rightTop.z),
          upperLeft: vm.Vector3(leftTop.x, leftTop.y + 0.55, leftTop.z),
          upperRight: vm.Vector3(rightTop.x, rightTop.y + 0.55, rightTop.z),
          checkers: checkers,
        );
      }

      // 1) Gradas de campeonato flanqueando la recta de meta (Blender)
      final faceTrackYaw = math.atan2(-nx, -nz);
      if (i == 1) {
        final off = halfRoad + 6.4;
        props.add(_PropPlacement(
          pos: vm.Vector3(a.x + nx * off, 0.0, a.z + nz * off),
          yaw: faceTrackYaw,
          scale: 1.35,
          kind: _PropKind.grandstand,
        ));
      } else if (i == 4) {
        final off = halfRoad + 6.4;
        props.add(_PropPlacement(
          pos: vm.Vector3(a.x - nx * off, 0.0, a.z - nz * off),
          yaw: faceTrackYaw + math.pi,
          scale: 1.35,
          kind: _PropKind.grandstand,
        ));
      }

      // Arcos aéreos temáticos que cruzan POR ENCIMA de la pista
      if (archIndices.contains(i)) {
        const archH = 6.9;
        final lBase = vm.Vector3(a.x + nx * (halfRoad + 1.1), 0.0, a.z + nz * (halfRoad + 1.1));
        final rBase = vm.Vector3(a.x - nx * (halfRoad + 1.1), 0.0, a.z - nz * (halfRoad + 1.1));
        overheadArches.add(_OverheadArch(
          cx: a.x,
          cz: a.z,
          leftBase: lBase,
          leftOuterBase: vm.Vector3(lBase.x + nx * 0.9, 0.0, lBase.z + nz * 0.9),
          leftTop: vm.Vector3(lBase.x, archH, lBase.z),
          leftOuterTop: vm.Vector3(lBase.x + nx * 0.9, archH, lBase.z + nz * 0.9),
          rightBase: rBase,
          rightOuterBase: vm.Vector3(rBase.x - nx * 0.9, 0.0, rBase.z - nz * 0.9),
          rightTop: vm.Vector3(rBase.x, archH, rBase.z),
          rightOuterTop: vm.Vector3(rBase.x - nx * 0.9, archH, rBase.z - nz * 0.9),
          beamLeftLow: vm.Vector3(lBase.x, archH - 1.1, lBase.z),
          beamRightLow: vm.Vector3(rBase.x, archH - 1.1, rBase.z),
          beamLeftTop: vm.Vector3(lBase.x, archH + 0.35, lBase.z),
          beamRightTop: vm.Vector3(rBase.x, archH + 0.35, rBase.z),
        ));
      }

      // Set-dressing:
      // 1) Hero Landmarks (impacto inmediato cerca de salida + cada 14 segmentos)
      if (i == 9 || (i > 12 && i % 14 == 0)) {
        final onLeft = i == 9 ? false : ((i ~/ 14).isEven);
        final sign = onLeft ? 1.0 : -1.0;
        final off = halfRoad + 8.6;
        props.add(_PropPlacement(
          pos: vm.Vector3(a.x + nx * off * sign, 0.0, a.z + nz * off * sign),
          yaw: onLeft ? faceTrackYaw : faceTrackYaw + math.pi,
          scale: 1.25 + ((i * 3) % 3) * 0.12,
          kind: _PropKind.hero,
        ));
      }

      // 2) Banderas racing en curvas cerradas (lectura de velocidad y anticipación)
      if (i > 4 && i % 3 == 0 && turnCross.abs() > 0.065) {
        final outerSign = turnCross > 0 ? 1.0 : -1.0;
        final off = halfRoad + 2.35;
        props.add(_PropPlacement(
          pos: vm.Vector3(a.x + nx * off * outerSign, 0.0, a.z + nz * off * outerSign),
          yaw: outerSign > 0 ? faceTrackYaw : faceTrackYaw + math.pi,
          scale: 1.05,
          kind: _PropKind.flag,
        ));
      }

      // 3) Clústeres orgánicos de props secundarios (manteniendo el corredor libre)
      if (i % 4 == 0) {
        final offL = halfRoad + 4.4 + ((i * 5) % 4);
        final offR = halfRoad + 4.8 + ((i * 3) % 4);
        props.add(_PropPlacement(
          pos: vm.Vector3(a.x + nx * offL, 0.0, a.z + nz * offL),
          yaw: (i * 1.37) % (math.pi * 2),
          scale: 0.92 + ((i * 3) % 4) * 0.13,
          kind: _PropKind.secondary,
        ));
        props.add(_PropPlacement(
          pos: vm.Vector3(a.x - nx * offR, 0.0, a.z - nz * offR),
          yaw: (i * 2.13 + 0.8) % (math.pi * 2),
          scale: 0.88 + ((i * 5) % 4) * 0.13,
          kind: _PropKind.secondary,
        ));
        // Pequeño compañero de fondo cada 8 segmentos para profundidad de paisaje
        if (i % 8 == 0) {
          final sign = (i % 16 == 0) ? 1.0 : -1.0;
          final deepOff = halfRoad + 11.2 + ((i * 7) % 5);
          props.add(_PropPlacement(
            pos: vm.Vector3(a.x + nx * deepOff * sign, 0.0, a.z + nz * deepOff * sign),
            yaw: (i * 0.93) % (math.pi * 2),
            scale: 1.18 + ((i * 2) % 3) * 0.14,
            kind: _PropKind.secondary,
          ));
        }
      }
    }

    return _CachedTrackGeometry(
      cacheKey: '${sim.track.id}_${sim.variant.name}',
      segments: segments,
      props: props,
      overheadArches: overheadArches,
      startGate: startGate,
      minimapPts: minimapPts,
    );
  }
}

/// Colector plano reutilizable de triángulos para renderizar toda la escena 3D
/// en **1 sola llamada GPU `canvas.drawVertices`** (0 `Path()`, 0 `_DrawPoly`).
class _TriBatch {
  int _cap;
  int count = 0;
  Float32List x0;
  Float32List y0;
  Float32List x1;
  Float32List y1;
  Float32List x2;
  Float32List y2;
  Int32List argb;
  Float32List depth;
  List<int> order;

  // Buffers finales empaquetados (se reutilizan si el tamaño coincide o crecen)
  Float32List _outPos = Float32List(0);
  Int32List _outCol = Int32List(0);

  _TriBatch()
      : _cap = 4096,
        x0 = Float32List(4096),
        y0 = Float32List(4096),
        x1 = Float32List(4096),
        y1 = Float32List(4096),
        x2 = Float32List(4096),
        y2 = Float32List(4096),
        argb = Int32List(4096),
        depth = Float32List(4096),
        order = List<int>.generate(4096, (i) => i);

  void reset() => count = 0;

  void _grow() {
    final next = _cap * 2;
    Float32List growF(Float32List src) {
      final dst = Float32List(next);
      dst.setRange(0, _cap, src);
      return dst;
    }

    final newArgb = Int32List(next);
    newArgb.setRange(0, _cap, argb);
    x0 = growF(x0);
    y0 = growF(y0);
    x1 = growF(x1);
    y1 = growF(y1);
    x2 = growF(x2);
    y2 = growF(y2);
    depth = growF(depth);
    argb = newArgb;
    order = List<int>.generate(next, (i) => i);
    _cap = next;
  }

  @pragma('vm:prefer-inline')
  void add(
    double ax,
    double ay,
    double bx,
    double by,
    double cx,
    double cy,
    double d,
    int colorArgb,
  ) {
    if (count >= _cap) _grow();
    final i = count++;
    x0[i] = ax;
    y0[i] = ay;
    x1[i] = bx;
    y1[i] = by;
    x2[i] = cx;
    y2[i] = cy;
    depth[i] = d;
    argb[i] = colorArgb;
  }

  void flush(Canvas canvas, Paint paint) {
    final n = count;
    if (n == 0) return;

    // Reiniciar solo el tramo activo y ordenar de atrás hacia adelante (painter's algorithm)
    for (int i = 0; i < n; i++) {
      order[i] = i;
    }
    final activeOrder = order.sublist(0, n);
    final d = depth;
    activeOrder.sort((a, b) => d[b].compareTo(d[a]));

    final posLen = n * 6;
    final colLen = n * 3;
    if (_outPos.length != posLen) {
      _outPos = Float32List(posLen);
      _outCol = Int32List(colLen);
    }

    int pi = 0;
    int ci = 0;
    for (int k = 0; k < n; k++) {
      final idx = activeOrder[k];
      _outPos[pi++] = x0[idx];
      _outPos[pi++] = y0[idx];
      _outPos[pi++] = x1[idx];
      _outPos[pi++] = y1[idx];
      _outPos[pi++] = x2[idx];
      _outPos[pi++] = y2[idx];
      final c = argb[idx];
      _outCol[ci++] = c;
      _outCol[ci++] = c;
      _outCol[ci++] = c;
    }

    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      _outPos,
      colors: _outCol,
    );
    canvas.drawVertices(vertices, ui.BlendMode.dst, paint);
    vertices.dispose();
  }
}

/// Renderizador 3D GPU-batched 100% offline sobre Canvas Flutter:
/// - **1 sola llamada `canvas.drawVertices`** para toda la pista, props y 6 trineos.
/// - **Backface culling 3D real** usando centro y normal precalculados (~50% menos triángulos).
/// - **Frustum culling direccional** antes de proyectar segmentos y props (~75% menos trabajo).
/// - **Buffers tipados (`Float32List`/`Int32List`) reutilizables** (cero presión de GC).
/// - **Sky shader, geometría de pista y `TextPainter` cacheados**.
class RaceScenePainter extends CustomPainter {
  final RaceSimulation sim;
  final SledMesh? sledMesh;
  final Map<String, SledMesh> biomeProps;
  final Map<String, SledMesh> biomeHeroes;
  final SledMesh? raceFlagMesh;
  final SledMesh? itemBoxMesh;
  final SledMesh? grandstandMesh;

  RaceScenePainter({
    required this.sim,
    required this.sledMesh,
    required this.biomeProps,
    required this.biomeHeroes,
    required this.raceFlagMesh,
    required this.itemBoxMesh,
    required this.grandstandMesh,
    super.repaint,
  });

  static final vm.Vector3 _sunDir = vm.Vector3(0.45, 0.80, -0.35)..normalize();
  static _CachedTrackGeometry? _trackCache;
  static final Map<String, TextPainter> _labelCache = {};
  static final _TriBatch _batch = _TriBatch();

  static final Paint _fillPaint = Paint()..style = PaintingStyle.fill;
  static final Paint _strokePaint = Paint()..style = PaintingStyle.stroke;
  static final Paint _vertexPaint = Paint();
  static final Paint _skyPaint = Paint();

  // Cache de shader del cielo para no recrearlo 60 veces/s
  static String? _skyTrackId;
  static double _skyW = -1;
  static double _skyH = -1;

  // Buffers reutilizables de vértices proyectados por malla (cero allocs por frame)
  static Float32List _projX = Float32List(512);
  static Float32List _projY = Float32List(512);
  static Float32List _projZ = Float32List(512);

  // Buffers reutilizables para recorte Sutherland-Hodgman en espacio de cámara
  static final Float32List _inX = Float32List(4);
  static final Float32List _inY = Float32List(4);
  static final Float32List _inZ = Float32List(4);
  static final Float32List _clipX = Float32List(8);
  static final Float32List _clipY = Float32List(8);
  static final Float32List _clipZ = Float32List(8);

  static const Map<String, Color> _propPalette = {
    'trunk': Color(0xFF5C381F),
    'foliage': Color(0xFF1C5C33),
    'snow': Color(0xFFF0F8FF),
    'ice_main': Color(0xFF24AEF2),
    'ice_dark': Color(0xFF0C4A6E),
    'ice_highlight': Color(0xFFB8F0FF),
    'stone': Color(0xFF33456B),
    'glow': Color(0xFF2EEBC7),
    'aurora_purple': Color(0xFFA78BFA),
    'rock': Color(0xFF6B5C52),
    'basalt': Color(0xFF2E2438),
    'lava': Color(0xFFFF611A),
    'ember': Color(0xFFFFB703),
    'wood': Color(0xFF7C4A27),
    'roof': Color(0xFF8C2F39),
    'window_glow': Color(0xFFFFD166),
    'banner': Color(0xFFF97316),
    'pole': Color(0xFFE2E8F0),
    'gold': Color(0xFFFACC15),
    'item_core': Color(0xFF38BDF8),
  };

  static int _fogArgb = 0xFF7EC8E3;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final horizonY = h * 0.40;

    canvas.save();
    canvas.clipRect(Offset.zero & size);

    final trackId = sim.track.id;
    final cacheKey = '${trackId}_${sim.variant.name}';
    if (_trackCache == null || _trackCache!.cacheKey != cacheKey) {
      _trackCache = _CachedTrackGeometry.build(sim);
    }
    final geo = _trackCache!;
    final animT = DateTime.now().millisecondsSinceEpoch * 0.001;

    // 1. Cielo (shader cacheado) + atmósfera específica de cada bioma
    _drawSkyAndAtmosphere(canvas, w, h, horizonY, trackId, animT);

    // 2. Suelo del bioma (inicia exactamente en el horizonte matemático 3D)
    _fillPaint.color = sim.track.groundColor;
    canvas.drawRect(Rect.fromLTWH(0, horizonY, w, h - horizonY), _fillPaint);

    // 3. Cámara chase nivelada con FOV reactivo en Turbo y micro-sacudida al chocar
    final p = sim.player;
    _fogArgb = sim.track.skyBottom.toARGB32();
    final boostPull = p.boostTimer.clamp(0.0, 1.0);
    final camDist = 8.2 + boostPull * 1.15;
    const camHeight = 3.9;
    const pitch = -0.20;
    final sinH = math.sin(p.heading);
    final cosH = math.cos(p.heading);
    final focal = math.min(w, h) * (0.85 - boostPull * 0.08);
    final cy = horizonY - math.tan(pitch) * focal;
    final shake = p.hitFlashTimer > 0.0 ? math.sin(animT * 55.0) * 0.25 : 0.0;
    final camX = p.x - sinH * camDist + shake;
    const camY = camHeight;
    final camZ = p.z - cosH * camDist;

    final camera = _Camera(
      px: camX,
      py: camY,
      pz: camZ,
      cosNegY: math.cos(-p.heading),
      sinNegY: math.sin(-p.heading),
      cosP: math.cos(pitch),
      sinP: math.sin(pitch),
      focal: focal,
      cx: w * 0.5,
      cy: cy,
    );

    _batch.reset();

    // 4. Segmentos de pista con frustum culling direccional
    final roadArgb = sim.track.roadColor.toARGB32();
    final centerArgb = Colors.white.withValues(alpha: 0.72).toARGB32();
    final kerbAArgb = sim.track.kerbA.toARGB32();
    final kerbBArgb = sim.track.kerbB.toARGB32();

    for (final seg in geo.segments) {
      final dx = seg.cx - camX;
      final dz = seg.cz - camZ;
      final fwd = dx * sinH + dz * cosH;
      if (fwd < -18.0 || fwd > 165.0) continue;
      final side = (dx * cosH - dz * sinH).abs();
      if (side > fwd * 1.45 + 28.0) continue;

      _pushQuad(camera, seg.aL, seg.aR, seg.bR, seg.bL, roadArgb,
          depthBias: 100.0);

      if (seg.index.isEven) {
        _pushQuad(camera, seg.cAL, seg.cAR, seg.cBR, seg.cBL, centerArgb,
            depthBias: 99.5);
      }

      final kerbArgb = seg.index.isEven ? kerbAArgb : kerbBArgb;
      _pushQuad(camera, seg.aKL, seg.aL, seg.bL, seg.bKL, kerbArgb,
          depthBias: 99.8);
      _pushQuad(camera, seg.aR, seg.aKR, seg.bKR, seg.bR, kerbArgb,
          depthBias: 99.8);

      // Variantes de superficie (puente de madera, hielo, carriles neón, grietas volcánicas)
      for (final sq in seg.specialQuads) {
        _pushQuad(camera, sq.a, sq.b, sq.c, sq.d, sq.color.toARGB32(),
            depthBias: 99.2);
      }

      // Boost Pads (chevrones luminosos turquesa/dorado)
      for (final bq in seg.boostQuads) {
        _pushQuad(camera, bq.a, bq.b, bq.c, bq.d, bq.color.toARGB32(),
            depthBias: 98.7);
      }
    }

    // 5. Meta y arco tematizado por bioma
    final g = geo.startGate;
    for (final ch in g.checkers) {
      _pushQuad(camera, ch.a, ch.b, ch.c, ch.d, ch.color.toARGB32(),
          depthBias: 98.0);
    }
    final gateDx = (g.leftTop.x + g.rightTop.x) * 0.5 - camX;
    final gateDz = (g.leftTop.z + g.rightTop.z) * 0.5 - camZ;
    final gateFwd = gateDx * sinH + gateDz * cosH;
    if (gateFwd >= 7.5 && gateFwd <= 160.0) {
      final bannerArgb = sim.track.gateBannerColor.toARGB32();
      final postArgb = sim.track.gatePostColor.toARGB32();
      _pushQuad(camera, g.leftTop, g.rightTop, g.bannerRight, g.bannerLeft,
          bannerArgb);
      _pushQuad(camera, g.upperLeft, g.upperRight, g.rightTop, g.leftTop,
          postArgb);
      _pushQuad(camera, g.leftBase, g.leftOuterBase, g.leftOuterTop, g.leftTop,
          postArgb);
      _pushQuad(camera, g.rightBase, g.rightOuterBase, g.rightOuterTop,
          g.rightTop, postArgb);
    }

    // 5b. Arcos aéreos temáticos sobre la pista (para pasar por debajo)
    final archPostArgb = sim.track.gatePostColor.toARGB32();
    final archBeamArgb = sim.track.surfaceAccentColor.toARGB32();
    for (final arch in geo.overheadArches) {
      final adx = arch.cx - camX;
      final adz = arch.cz - camZ;
      final afwd = adx * sinH + adz * cosH;
      if (afwd < 4.0 || afwd > 155.0) continue;
      final aside = (adx * cosH - adz * sinH).abs();
      if (aside > afwd * 1.25 + 24.0) continue;
      _pushQuad(camera, arch.leftBase, arch.leftOuterBase, arch.leftOuterTop, arch.leftTop, archPostArgb);
      _pushQuad(camera, arch.rightBase, arch.rightOuterBase, arch.rightOuterTop, arch.rightTop, archPostArgb);
      _pushQuad(camera, arch.beamLeftLow, arch.beamRightLow, arch.beamRightTop, arch.beamLeftTop, archBeamArgb);
    }

    // 6. Set-dressing 3D real exportado desde Blender 5.3 (frustum + backface culling)
    final propMesh = biomeProps[trackId];
    final heroMesh = biomeHeroes[trackId];
    final fallbackArgb = sim.track.propColor.toARGB32();
    final flagBannerArgb = sim.track.kerbA.toARGB32();
    for (final pr in geo.props) {
      final dx = pr.pos.x - camX;
      final dz = pr.pos.z - camZ;
      final fwd = dx * sinH + dz * cosH;
      final maxDist = pr.kind == _PropKind.hero ? 145.0 : 112.0;
      if (fwd < -6.0 || fwd > maxDist) continue;
      final side = (dx * cosH - dz * sinH).abs();
      if (side > fwd * 1.18 + 20.0) continue;

      switch (pr.kind) {
        case _PropKind.hero:
          if (heroMesh != null) {
            _pushMesh(
              camera,
              heroMesh,
              pr.pos.x,
              pr.pos.y,
              pr.pos.z,
              pr.yaw,
              0.0,
              pr.scale,
              camX,
              camY,
              camZ,
              (mat) => (_propPalette[mat]?.toARGB32()) ?? fallbackArgb,
            );
          } else if (propMesh != null) {
            _pushMesh(
              camera,
              propMesh,
              pr.pos.x,
              pr.pos.y,
              pr.pos.z,
              pr.yaw,
              0.0,
              pr.scale * 1.35,
              camX,
              camY,
              camZ,
              (mat) => (_propPalette[mat]?.toARGB32()) ?? fallbackArgb,
            );
          }
          break;
        case _PropKind.flag:
          if (raceFlagMesh != null) {
            _pushMesh(
              camera,
              raceFlagMesh!,
              pr.pos.x,
              pr.pos.y,
              pr.pos.z,
              pr.yaw,
              0.0,
              pr.scale,
              camX,
              camY,
              camZ,
              (mat) => mat == 'banner'
                  ? flagBannerArgb
                  : ((_propPalette[mat]?.toARGB32()) ?? 0xFFE2E8F0),
            );
          }
          break;
        case _PropKind.grandstand:
          if (grandstandMesh != null) {
            _pushMesh(
              camera,
              grandstandMesh!,
              pr.pos.x,
              pr.pos.y,
              pr.pos.z,
              pr.yaw,
              0.0,
              pr.scale,
              camX,
              camY,
              camZ,
              (mat) => mat == 'banner'
                  ? flagBannerArgb
                  : ((_propPalette[mat]?.toARGB32()) ?? 0xFF7C4A27),
            );
          }
          break;
        case _PropKind.secondary:
          if (propMesh != null) {
            _pushMesh(
              camera,
              propMesh,
              pr.pos.x,
              pr.pos.y,
              pr.pos.z,
              pr.yaw,
              0.0,
              pr.scale,
              camX,
              camY,
              camZ,
              (mat) => (_propPalette[mat]?.toARGB32()) ?? fallbackArgb,
            );
          } else {
            _pushFallbackPine(camera, pr.pos, sim.track.propColor);
          }
      }
    }

    // 6b. Cajas `?` de Power-Up rotando y flotando (Blender)
    if (itemBoxMesh != null) {
      for (final box in sim.itemBoxes) {
        if (!box.isActive) continue;
        final dx = box.x - camX;
        final dz = box.z - camZ;
        final fwd = dx * sinH + dz * cosH;
        if (fwd < 1.5 || fwd > 125.0) continue;
        final side = (dx * cosH - dz * sinH).abs();
        if (side > fwd * 1.15 + 14.0) continue;
        final bobY = 0.55 + 0.24 * math.sin(animT * 3.4 + box.id);
        _pushMesh(
          camera,
          itemBoxMesh!,
          box.x,
          bobY,
          box.z,
          animT * 2.2 + box.id * 0.9,
          0.12 * math.sin(animT * 2.4 + box.id),
          0.95,
          camX,
          camY,
          camZ,
          (mat) => (_propPalette[mat]?.toARGB32()) ?? 0xFFFACC15,
        );
      }
    }

    // 6c. Proyectiles Bola de Nieve 3D
    for (final pr in sim.projectiles) {
      final top = vm.Vector3(pr.x, pr.y + 0.72, pr.z);
      final bot = vm.Vector3(pr.x, pr.y - 0.55, pr.z);
      final l = vm.Vector3(pr.x - 0.65, pr.y, pr.z);
      final r = vm.Vector3(pr.x + 0.65, pr.y, pr.z);
      final f = vm.Vector3(pr.x, pr.y, pr.z + 0.65);
      final b = vm.Vector3(pr.x, pr.y, pr.z - 0.65);
      _pushTri(camera, top, l, f, 0xFFE0F2FE);
      _pushTri(camera, top, f, r, 0xFFFFFFFF);
      _pushTri(camera, top, r, b, 0xFF7DD3FC);
      _pushTri(camera, top, b, l, 0xFFBAE6FD);
      _pushTri(camera, bot, f, l, 0xFF38BDF8);
      _pushTri(camera, bot, r, f, 0xFF7DD3FC);
    }

    // 7. Sombras y los 6 trineos con la malla de Blender
    final labelQueue = <_KartLabel>[];
    final shadowArgb = const Color(0x47000000).toARGB32();
    if (sledMesh != null) {
      for (final k in sim.karts) {
        final s = k.isPlayer ? 1.55 : 1.45;
        final shR = 1.15 * s;
        _pushQuad(
          camera,
          vm.Vector3(k.x - shR, k.y + 0.04, k.z - shR * 1.15),
          vm.Vector3(k.x + shR, k.y + 0.04, k.z - shR * 1.15),
          vm.Vector3(k.x + shR, k.y + 0.04, k.z + shR * 1.15),
          vm.Vector3(k.x - shR, k.y + 0.04, k.z + shR * 1.15),
          shadowArgb,
          depthBias: 3.5,
        );

        _pushMesh(
          camera,
          sledMesh!,
          k.x,
          k.y + 0.08,
          k.z,
          k.heading,
          k.bankAngle,
          s,
          camX,
          camY,
          camZ,
          (mat) => k.racer.colorForMaterial(mat).toARGB32(),
        );

        if (!k.isPlayer) {
          final tag = camera.projectOffset(k.x, k.y + 2.9 * s * 0.78, k.z);
          if (tag != null && tag.depth > 1.5 && tag.depth < 110) {
            labelQueue.add(_KartLabel(
                tag.screen, '#${k.racer.number}', k.racer.chassisColor));
          }
        }
      }
    }

    // Llamas animadas en los 2 escapes del jugador al acelerar o activar Turbo
    if (sledMesh != null && (p.speed > 5.5 || sim.isBoosting)) {
      final flick = 0.8 + 0.45 * math.sin(animT * 38.0);
      final flameLen = (sim.isBoosting ? 2.65 : 1.15) * flick;
      final outerColor = sim.isBoosting ? 0xFF00F5D4 : 0xFFFF6B35;
      final innerColor = sim.isBoosting ? 0xFFFFFFFF : 0xFFFDE047;
      for (final side in const [-0.52, 0.52]) {
        final nx = math.cos(p.heading) * side;
        final nz = -math.sin(p.heading) * side;
        final bx = p.x + nx - sinH * 1.95;
        final bz = p.z + nz - cosH * 1.95;
        final tx = bx - sinH * flameLen;
        final tz = bz - cosH * flameLen;
        final tip = vm.Vector3(tx, 0.68, tz);
        final a = vm.Vector3(bx - math.cos(p.heading) * 0.24, 0.56, bz + math.sin(p.heading) * 0.24);
        final b = vm.Vector3(bx + math.cos(p.heading) * 0.24, 0.56, bz - math.sin(p.heading) * 0.24);
        final c = vm.Vector3(bx, 0.96, bz);
        _pushTri(camera, a, b, tip, outerColor);
        _pushTri(camera, a, c, tip, innerColor);
        _pushTri(camera, b, c, tip, innerColor);
      }
    }

    // 1 sola llamada GPU drawVertices para TODA la escena 3D
    _batch.flush(canvas, _vertexPaint);

    // 7b. Estela de nieve detrás de los esquís del jugador + Aro de Escudo de Hielo
    if (p.speed > 5.0) {
      for (final side in const [-0.95, 0.95]) {
        final sx = p.x + math.cos(p.heading) * side - sinH * 2.1;
        final sz = p.z - math.sin(p.heading) * side - cosH * 2.1;
        for (int j = 0; j < 4; j++) {
          final spread = (j + 1) * 0.55;
          final puff = camera.projectOffset(
            sx - sinH * spread + math.sin(animT * 18 + j * 2.1 + side) * 0.22,
            0.22 + j * 0.12,
            sz - cosH * spread,
          );
          if (puff != null && puff.depth > 0.8) {
            final r = (sim.isBoosting ? 7.0 : 5.0) * (1.0 - j * 0.16);
            _fillPaint.color = (sim.isBoosting && p.bankAngle.abs() > 0.08
                    ? const Color(0xFF67E8F9)
                    : Colors.white)
                .withValues(alpha: 0.42 - j * 0.08);
            canvas.drawCircle(puff.screen, r, _fillPaint);
          }
        }
      }
    }
    if (sim.hasShield) {
      final center = camera.projectOffset(p.x, 1.15, p.z);
      if (center != null && center.depth > 0.8) {
        final radius = (220.0 / center.depth) * 1.15 + 6.0 * math.sin(animT * 10.0);
        _fillPaint.color = const Color(0xFF2DD4BF).withValues(alpha: 0.16);
        canvas.drawCircle(center.screen, radius, _fillPaint);
        _strokePaint
          ..strokeWidth = 3.0
          ..color = const Color(0xFF67E8F9).withValues(alpha: 0.85);
        canvas.drawCircle(center.screen, radius, _strokePaint);
      }
    }

    // 8. Atmósfera viva por bioma + líneas de velocidad al activar Boost Pad
    _drawBiomeParticles(canvas, w, h, trackId, animT);
    if (sim.isBoosting) {
      _drawBoostSpeedLines(canvas, w, h, animT);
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
    if (_skyTrackId != trackId || _skyW != w || _skyH != horizonY) {
      _skyPaint.shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [sim.track.skyTop, sim.track.skyBottom],
      ).createShader(Rect.fromLTWH(0, 0, w, horizonY + 8));
      _skyTrackId = trackId;
      _skyW = w;
      _skyH = horizonY;
    }
    canvas.drawRect(Rect.fromLTWH(0, 0, w, horizonY + 8), _skyPaint);

    if (trackId == 'aurora-ridge') {
      _fillPaint.color = Colors.white.withValues(alpha: 0.72);
      for (int i = 0; i < 30; i++) {
        final sx = ((i * 197 + 41) % 1000) * 0.001 * w;
        final sy = ((i * 83 + 17) % 100) * 0.0068 * horizonY;
        final twinkle = 0.75 + 0.25 * math.sin(t * 2.2 + i);
        canvas.drawCircle(Offset(sx, sy), ((i % 3 == 0) ? 1.8 : 1.1) * twinkle, _fillPaint);
      }
      // Doble cortina boreal ondulante (turquesa + violeta)
      final aurora1 = Path()..moveTo(0, horizonY * 0.65);
      for (int i = 0; i <= 10; i++) {
        final x = (i / 10) * w;
        final y = horizonY * (0.30 + 0.14 * math.sin(i * 0.85 + t * 0.65));
        aurora1.lineTo(x, y);
      }
      for (int i = 10; i >= 0; i--) {
        final x = (i / 10) * w;
        final y = horizonY * (0.56 + 0.11 * math.sin(i * 0.85 + t * 0.65));
        aurora1.lineTo(x, y);
      }
      aurora1.close();
      _fillPaint.color = const Color(0xFF2DD4BF).withValues(alpha: 0.26);
      canvas.drawPath(aurora1, _fillPaint);

      final aurora2 = Path()..moveTo(0, horizonY * 0.48);
      for (int i = 0; i <= 10; i++) {
        final x = (i / 10) * w;
        final y = horizonY * (0.18 + 0.11 * math.cos(i * 0.75 - t * 0.50));
        aurora2.lineTo(x, y);
      }
      for (int i = 10; i >= 0; i--) {
        final x = (i / 10) * w;
        final y = horizonY * (0.38 + 0.09 * math.cos(i * 0.75 - t * 0.50));
        aurora2.lineTo(x, y);
      }
      aurora2.close();
      _fillPaint.color = const Color(0xFFA78BFA).withValues(alpha: 0.20);
      canvas.drawPath(aurora2, _fillPaint);
    } else if (trackId == 'frost-volcano') {
      final sunX = w * 0.62;
      final sunY = horizonY * 0.74;
      _fillPaint.color = const Color(0xFFFDE68A).withValues(alpha: 0.24);
      canvas.drawCircle(Offset(sunX, sunY), 74, _fillPaint);
      _fillPaint.color = const Color(0xFFFF6B35).withValues(alpha: 0.30);
      canvas.drawCircle(Offset(sunX, sunY), 52, _fillPaint);
      _fillPaint.color = const Color(0xFFFFB703).withValues(alpha: 0.88);
      canvas.drawCircle(Offset(sunX, sunY), 34, _fillPaint);
    } else if (trackId == 'glacier-drift') {
      _fillPaint.color = Colors.white.withValues(alpha: 0.16);
      canvas.drawCircle(Offset(w * 0.28, horizonY * 0.46), 54, _fillPaint);
      _fillPaint.color = const Color(0xFFE0F2FE).withValues(alpha: 0.34);
      canvas.drawCircle(Offset(w * 0.28, horizonY * 0.46), 24, _fillPaint);
    } else if (trackId == 'pine-canyon') {
      final sunX = w * 0.74;
      final sunY = horizonY * 0.58;
      _fillPaint.color = const Color(0xFFFDE68A).withValues(alpha: 0.20);
      canvas.drawCircle(Offset(sunX, sunY), 56, _fillPaint);
      _fillPaint.color = const Color(0xFFFFE599).withValues(alpha: 0.70);
      canvas.drawCircle(Offset(sunX, sunY), 24, _fillPaint);
    } else {
      // Circuito Alpino: sol invernal nítido
      _fillPaint.color = Colors.white.withValues(alpha: 0.18);
      canvas.drawCircle(Offset(w * 0.22, horizonY * 0.40), 48, _fillPaint);
      _fillPaint.color = Colors.white.withValues(alpha: 0.58);
      canvas.drawCircle(Offset(w * 0.22, horizonY * 0.40), 20, _fillPaint);
    }

    // Doble capa de cordilleras en paralaje
    final farShift = (sim.player.heading * 95) % w;
    _fillPaint.color = sim.track.skyTop.withValues(alpha: 0.24);
    final farPath = Path()..moveTo(0, horizonY + 2);
    for (int i = -1; i <= 8; i++) {
      final baseX = i * (w / 5) - farShift * 0.18;
      final peakH = 54.0 + ((i.abs() * 37) % 48);
      farPath.lineTo(baseX + w * 0.11, horizonY - peakH);
      farPath.lineTo(baseX + w * 0.24, horizonY + 2);
    }
    farPath.close();
    canvas.drawPath(farPath, _fillPaint);

    final nearShift = (sim.player.heading * 140) % w;
    _fillPaint.color = sim.track.skyTop.withValues(alpha: 0.42);
    final nearPath = Path()..moveTo(0, horizonY + 2);
    for (int i = -1; i <= 9; i++) {
      final baseX = i * (w / 5.5) - nearShift * 0.34;
      final peakH = (trackId == 'pine-canyon' ? 46.0 : 34.0) + ((i.abs() * 29) % 38);
      nearPath.lineTo(baseX + w * 0.09, horizonY - peakH);
      nearPath.lineTo(baseX + w * 0.20, horizonY + 2);
    }
    nearPath.close();
    canvas.drawPath(nearPath, _fillPaint);
  }

  void _drawBiomeParticles(Canvas canvas, double w, double h, String trackId, double t) {
    if (trackId == 'frost-volcano') {
      // Brasas volcánicas naranjas ascendiendo desde el horizonte inferior
      for (int i = 0; i < 24; i++) {
        final x = ((i * 151.0 + math.sin(t * 1.4 + i) * 18.0) % w);
        final y = h - ((i * 97.0 + t * (48 + (i % 5) * 11)) % h);
        _fillPaint.color = (i.isEven ? const Color(0xFFFF6B35) : const Color(0xFFFACC15))
            .withValues(alpha: 0.68);
        canvas.drawCircle(Offset(x, y), (i % 3 == 0) ? 2.6 : 1.7, _fillPaint);
      }
    } else if (trackId == 'aurora-ridge') {
      // Motas luminosas boreales flotando suavemente
      for (int i = 0; i < 22; i++) {
        final x = ((i * 163.0 + t * (10 + (i % 4) * 3)) % w);
        final y = ((i * 101.0 + math.sin(t * 1.1 + i) * 24.0) % h);
        _fillPaint.color = (i.isEven ? const Color(0xFF2DD4BF) : const Color(0xFFA78BFA))
            .withValues(alpha: 0.45);
        canvas.drawCircle(Offset(x, y), (i % 3 == 0) ? 2.4 : 1.5, _fillPaint);
      }
    } else if (trackId == 'pine-canyon') {
      // Motas doradas y nieve suave cruzando el cañón
      for (int i = 0; i < 20; i++) {
        final x = ((i * 143.0 + t * (20 + (i % 4) * 5)) % w);
        final y = ((i * 93.0 + t * (26 + (i % 4) * 7)) % h);
        _fillPaint.color = (i % 3 == 0 ? const Color(0xFFFDE68A) : Colors.white)
            .withValues(alpha: 0.42);
        canvas.drawCircle(Offset(x, y), (i % 3 == 0) ? 2.1 : 1.4, _fillPaint);
      }
    } else if (trackId == 'glacier-drift') {
      // Nevisca diagonal cristalina más rápida
      _fillPaint.color = const Color(0xFFE0F2FE).withValues(alpha: 0.62);
      for (int i = 0; i < 26; i++) {
        final x = ((i * 127.0 + t * (58 + (i % 5) * 9)) % w);
        final y = ((i * 83.0 + t * (62 + (i % 4) * 11)) % h);
        canvas.drawCircle(Offset(x, y), (i % 3 == 0) ? 2.2 : 1.3, _fillPaint);
      }
    } else {
      // Circuito Alpino: nevada suave en 2 planos
      _fillPaint.color = Colors.white.withValues(alpha: 0.58);
      for (int i = 0; i < 26; i++) {
        final x = ((i * 137.0 + t * (16 + (i % 5) * 5)) % w);
        final y = ((i * 89.0 + t * (38 + (i % 4) * 10)) % h);
        canvas.drawCircle(Offset(x, y), (i % 3 == 0) ? 2.3 : 1.4, _fillPaint);
      }
    }
  }

  void _drawBoostSpeedLines(Canvas canvas, double w, double h, double t) {
    final cx = w * 0.5;
    final cy = h * 0.52;
    final maxR = math.sqrt(cx * cx + cy * cy);
    _strokePaint
      ..strokeWidth = 2.0
      ..color = const Color(0xFF67E8F9).withValues(alpha: 0.52);
    for (int i = 0; i < 12; i++) {
      final angle = (i / 12.0) * math.pi * 2 + (t * 0.8);
      final pulse = 0.64 + 0.16 * math.sin(t * 18.0 + i * 1.7);
      final x0 = cx + math.cos(angle) * (maxR * pulse);
      final y0 = cy + math.sin(angle) * (maxR * pulse);
      final x1 = cx + math.cos(angle) * (maxR * 1.05);
      final y1 = cy + math.sin(angle) * (maxR * 1.05);
      canvas.drawLine(Offset(x0, y0), Offset(x1, y1), _strokePaint);
    }
  }

  void _pushFallbackPine(_Camera cam, vm.Vector3 base, Color foliage) {
    final top = vm.Vector3(base.x, base.y + 6.5, base.z);
    final l = vm.Vector3(base.x - 2.0, base.y + 1.2, base.z);
    final r = vm.Vector3(base.x + 2.0, base.y + 1.2, base.z);
    final f = vm.Vector3(base.x, base.y + 1.2, base.z + 2.0);
    _pushTri(cam, top, l, r, foliage.toARGB32());
    _pushTri(cam, top, l, f, _shadeArgb(foliage.toARGB32(), 0.85));
    _pushTri(cam, top, r, f, _shadeArgb(foliage.toARGB32(), 1.1));
  }

  void _pushMesh(
    _Camera cam,
    SledMesh mesh,
    double posX,
    double posY,
    double posZ,
    double heading,
    double bankAngle,
    double scale,
    double camX,
    double camY,
    double camZ,
    int Function(String material) argbForMaterial,
  ) {
    final cosY = math.cos(heading);
    final sinY = math.sin(heading);
    final hasBank = bankAngle != 0.0;
    final cosB = hasBank ? math.cos(bankAngle) : 1.0;
    final sinB = hasBank ? math.sin(bankAngle) : 0.0;

    final verts = mesh.vertices;
    final vLen = verts.length;
    if (_projX.length < vLen) {
      _projX = Float32List(vLen * 2);
      _projY = Float32List(vLen * 2);
      _projZ = Float32List(vLen * 2);
    }

    final cpx = cam.px;
    final cpy = cam.py;
    final cpz = cam.pz;
    final cosNY = cam.cosNegY;
    final sinNY = cam.sinNegY;
    final cosP = cam.cosP;
    final sinP = cam.sinP;
    final focal = cam.focal;
    final cx = cam.cx;
    final cy = cam.cy;

    // Proyectar vértices usando buffers planos (cero objetos temporales)
    for (int i = 0; i < vLen; i++) {
      final v = verts[i];
      final sx = v.x * scale;
      final sy = v.y * scale;
      final sz = v.z * scale;
      final bx = hasBank ? (sx * cosB - sy * sinB) : sx;
      final by = hasBank ? (sx * sinB + sy * cosB) : sy;
      final wx = posX + bx * cosY + sz * sinY;
      final wy = posY + by;
      final wz = posZ - bx * sinY + sz * cosY;

      final dx = wx - cpx;
      final dy = wy - cpy;
      final dz = wz - cpz;
      final rx = dx * cosNY + dz * sinNY;
      final rz = -dx * sinNY + dz * cosNY;
      final py = dy * cosP - rz * sinP;
      final pz = dy * sinP + rz * cosP;

      if (pz <= 0.45) {
        _projZ[i] = -1.0;
      } else {
        final inv = focal / pz;
        _projX[i] = cx + rx * inv;
        _projY[i] = cy - py * inv;
        _projZ[i] = pz;
      }
    }

    final faces = mesh.faces;
    final sunX = _sunDir.x;
    final sunY = _sunDir.y;
    final sunZ = _sunDir.z;

    for (int fi = 0; fi < faces.length; fi++) {
      final face = faces[fi];
      final a = face.a;
      final b = face.b;
      final c = face.c;
      final za = _projZ[a];
      final zb = _projZ[b];
      final zc = _projZ[c];
      if (za <= 0 || zb <= 0 || zc <= 0) continue;

      final depth = (za + zb + zc) * (1.0 / 3.0);
      if (depth < 1.2 || depth > 145.0) continue;

      // Rotar normal en espacio de mundo
      final n = face.normal;
      final nbx = hasBank ? (n.x * cosB - n.y * sinB) : n.x;
      final nby = hasBank ? (n.x * sinB + n.y * cosB) : n.y;
      final rnx = nbx * cosY + n.z * sinY;
      final rny = nby;
      final rnz = -nbx * sinY + n.z * cosY;

      // Backface culling 3D real: descarta triángulos mirando hacia atrás (~50% menos)
      final fc = face.center;
      final fx = fc.x * scale;
      final fy = fc.y * scale;
      final fz = fc.z * scale;
      final fbx = hasBank ? (fx * cosB - fy * sinB) : fx;
      final fby = hasBank ? (fx * sinB + fy * cosB) : fy;
      final fwx = posX + fbx * cosY + fz * sinY;
      final fwy = posY + fby;
      final fwz = posZ - fbx * sinY + fz * cosY;

      final facing =
          rnx * (camX - fwx) + rny * (camY - fwy) + rnz * (camZ - fwz);
      if (facing <= -0.02) continue;

      final rawDot = rnx * sunX + rny * sunY + rnz * sunZ;
      final dot = rawDot < 0.0 ? 0.0 : (rawDot > 1.0 ? 1.0 : rawDot);
      final mat = face.material;
      final isEmissive =
          mat == 'window_glow' || mat == 'glow' || mat == 'lava' || mat == 'ember';
      final light = isEmissive ? 1.0 : (0.42 + dot * 0.58);
      final sortDepth = isEmissive ? depth - 0.35 : depth;

      _batch.add(
        _projX[a],
        _projY[a],
        _projX[b],
        _projY[b],
        _projX[c],
        _projY[c],
        sortDepth,
        _applyFog(_shadeArgb(argbForMaterial(mat), light), depth),
      );
    }
  }

  void _pushQuad(
    _Camera cam,
    vm.Vector3 a,
    vm.Vector3 b,
    vm.Vector3 c,
    vm.Vector3 d,
    int colorArgb, {
    double depthBias = 0.0,
  }) {
    const nearZ = 0.45;
    final cpx = cam.px;
    final cpy = cam.py;
    final cpz = cam.pz;
    final cosNY = cam.cosNegY;
    final sinNY = cam.sinNegY;
    final cosP = cam.cosP;
    final sinP = cam.sinP;

    void fillIn(int idx, vm.Vector3 w) {
      final dx = w.x - cpx;
      final dy = w.y - cpy;
      final dz = w.z - cpz;
      final rx = dx * cosNY + dz * sinNY;
      final rz = -dx * sinNY + dz * cosNY;
      _inX[idx] = rx;
      _inY[idx] = dy * cosP - rz * sinP;
      _inZ[idx] = dy * sinP + rz * cosP;
    }

    fillIn(0, a);
    fillIn(1, b);
    fillIn(2, c);
    fillIn(3, d);

    // Recorte Sutherland-Hodgman contra pz >= 0.45 sin asignaciones
    int outCount = 0;
    for (int i = 0; i < 4; i++) {
      final pi = (i + 3) & 3;
      final curZ = _inZ[i];
      final prevZ = _inZ[pi];
      final curIn = curZ >= nearZ;
      final prevIn = prevZ >= nearZ;
      if (curIn != prevIn) {
        final t = (nearZ - prevZ) / (curZ - prevZ);
        _clipX[outCount] = _inX[pi] + (_inX[i] - _inX[pi]) * t;
        _clipY[outCount] = _inY[pi] + (_inY[i] - _inY[pi]) * t;
        _clipZ[outCount] = nearZ;
        outCount++;
      }
      if (curIn) {
        _clipX[outCount] = _inX[i];
        _clipY[outCount] = _inY[i];
        _clipZ[outCount] = curZ;
        outCount++;
      }
    }

    if (outCount < 3) return;

    double sumZ = 0.0;
    final focal = cam.focal;
    final cx = cam.cx;
    final cy = cam.cy;
    for (int i = 0; i < outCount; i++) {
      final z = _clipZ[i];
      sumZ += z;
      final inv = focal / z;
      _clipX[i] = cx + _clipX[i] * inv;
      _clipY[i] = cy - _clipY[i] * inv;
    }

    final avgDepth = sumZ / outCount;
    if (avgDepth > 185.0) return;

    final dBiased = avgDepth + depthBias;
    final foggedColor = _applyFog(colorArgb, avgDepth);
    final sx0 = _clipX[0];
    final sy0 = _clipY[0];
    for (int i = 1; i + 1 < outCount; i++) {
      _batch.add(
        sx0,
        sy0,
        _clipX[i],
        _clipY[i],
        _clipX[i + 1],
        _clipY[i + 1],
        dBiased,
        foggedColor,
      );
    }
  }

  void _pushTri(
    _Camera cam,
    vm.Vector3 a,
    vm.Vector3 b,
    vm.Vector3 c,
    int colorArgb,
  ) {
    final pa = cam.projectOffset(a.x, a.y, a.z);
    final pb = cam.projectOffset(b.x, b.y, b.z);
    final pc = cam.projectOffset(c.x, c.y, c.z);
    if (pa == null || pb == null || pc == null) return;
    _batch.add(
      pa.screen.dx,
      pa.screen.dy,
      pb.screen.dx,
      pb.screen.dy,
      pc.screen.dx,
      pc.screen.dy,
      (pa.depth + pb.depth + pc.depth) * (1.0 / 3.0),
      colorArgb,
    );
  }

  @pragma('vm:prefer-inline')
  static int _shadeArgb(int argb, double factor) {
    final a = (argb >>> 24) & 0xFF;
    final r = (((argb >>> 16) & 0xFF) * factor).round().clamp(0, 255);
    final g = (((argb >>> 8) & 0xFF) * factor).round().clamp(0, 255);
    final b = ((argb & 0xFF) * factor).round().clamp(0, 255);
    return (a << 24) | (r << 16) | (g << 8) | b;
  }

  /// Niebla atmosférica suave hacia el color inferior del cielo en la lejanía.
  @pragma('vm:prefer-inline')
  static int _applyFog(int argb, double depth) {
    if (depth <= 58.0) return argb;
    final a = (argb >>> 24) & 0xFF;
    if (a < 230) return argb; // preservar sombras/overlays semitransparentes
    final t = ((depth - 58.0) / 102.0).clamp(0.0, 0.72);
    final r = (argb >>> 16) & 0xFF;
    final g = (argb >>> 8) & 0xFF;
    final b = argb & 0xFF;
    final fr = (_fogArgb >>> 16) & 0xFF;
    final fg = (_fogArgb >>> 8) & 0xFF;
    final fb = _fogArgb & 0xFF;
    final nr = (r + (fr - r) * t).round();
    final ng = (g + (fg - g) * t).round();
    final nb = (b + (fb - b) * t).round();
    return (a << 24) | (nr << 16) | (ng << 8) | nb;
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
  final double px;
  final double py;
  final double pz;
  final double cosNegY;
  final double sinNegY;
  final double cosP;
  final double sinP;
  final double focal;
  final double cx;
  final double cy;

  const _Camera({
    required this.px,
    required this.py,
    required this.pz,
    required this.cosNegY,
    required this.sinNegY,
    required this.cosP,
    required this.sinP,
    required this.focal,
    required this.cx,
    required this.cy,
  });

  _Projected? projectOffset(double wx, double wy, double wz) {
    final dx = wx - px;
    final dy = wy - py;
    final dz = wz - pz;

    final rx = dx * cosNegY + dz * sinNegY;
    final rz = -dx * sinNegY + dz * cosNegY;

    final ppy = dy * cosP - rz * sinP;
    final ppz = dy * sinP + rz * cosP;

    if (ppz <= 0.45) return null;

    final inv = focal / ppz;
    return _Projected(Offset(cx + rx * inv, cy - ppy * inv), ppz);
  }
}

class _Projected {
  final Offset screen;
  final double depth;

  const _Projected(this.screen, this.depth);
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
  final List<_Quad> specialQuads;
  final List<_Quad> boostQuads;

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
    required this.specialQuads,
    required this.boostQuads,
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
  final vm.Vector3 upperLeft;
  final vm.Vector3 upperRight;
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
    required this.upperLeft,
    required this.upperRight,
    required this.checkers,
  });
}

class _PropPlacement {
  final vm.Vector3 pos;
  final double yaw;
  final double scale;
  final _PropKind kind;

  const _PropPlacement({
    required this.pos,
    required this.yaw,
    required this.scale,
    required this.kind,
  });
}

class _OverheadArch {
  final double cx;
  final double cz;
  final vm.Vector3 leftBase;
  final vm.Vector3 leftOuterBase;
  final vm.Vector3 leftTop;
  final vm.Vector3 leftOuterTop;
  final vm.Vector3 rightBase;
  final vm.Vector3 rightOuterBase;
  final vm.Vector3 rightTop;
  final vm.Vector3 rightOuterTop;
  final vm.Vector3 beamLeftLow;
  final vm.Vector3 beamRightLow;
  final vm.Vector3 beamLeftTop;
  final vm.Vector3 beamRightTop;

  const _OverheadArch({
    required this.cx,
    required this.cz,
    required this.leftBase,
    required this.leftOuterBase,
    required this.leftTop,
    required this.leftOuterTop,
    required this.rightBase,
    required this.rightOuterBase,
    required this.rightTop,
    required this.rightOuterTop,
    required this.beamLeftLow,
    required this.beamRightLow,
    required this.beamLeftTop,
    required this.beamRightTop,
  });
}

class _KartLabel {
  final Offset pos;
  final String text;
  final Color color;

  const _KartLabel(this.pos, this.text, this.color);
}
