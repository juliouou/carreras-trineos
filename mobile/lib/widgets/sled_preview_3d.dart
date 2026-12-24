import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' as vm;

import '../engine3d/obj_parser.dart';
import '../models/racer.dart';

/// Vista previa 3D GPU-batched del trineo exportado de Blender.
/// Solo la tarjeta seleccionada (`animate == true`) rota continuamente; las demás
/// se renderizan estáticas en ángulo 3/4 dentro de `RepaintBoundary` (0 repintados/frame).
/// Usa **1 sola llamada `canvas.drawVertices`** + backface culling 3D.
class SledPreview3D extends StatefulWidget {
  const SledPreview3D({
    super.key,
    required this.mesh,
    required this.racer,
    this.height = 72,
    this.width = 96,
    this.animate = true,
  });

  final SledMesh? mesh;
  final RacerProfile racer;
  final double height;
  final double width;
  final bool animate;

  @override
  State<SledPreview3D> createState() => _SledPreview3DState();
}

class _SledPreview3DState extends State<SledPreview3D>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  @override
  void initState() {
    super.initState();
    _syncController();
  }

  @override
  void didUpdateWidget(covariant SledPreview3D oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) {
      _syncController();
    }
  }

  void _syncController() {
    if (widget.animate) {
      _controller ??= AnimationController(
        vsync: this,
        duration: const Duration(seconds: 7),
      );
      _controller!.repeat();
    } else {
      _controller?.stop();
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.mesh == null) {
      return SizedBox(
        width: widget.width,
        height: widget.height,
        child: const Center(child: Icon(Icons.downhill_skiing)),
      );
    }

    if (!widget.animate || _controller == null) {
      return RepaintBoundary(
        child: CustomPaint(
          size: Size(widget.width, widget.height),
          painter: _PreviewPainter(
            mesh: widget.mesh!,
            racer: widget.racer,
            angle: 0.9,
          ),
        ),
      );
    }

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller!,
        builder: (context, _) {
          return CustomPaint(
            size: Size(widget.width, widget.height),
            painter: _PreviewPainter(
              mesh: widget.mesh!,
              racer: widget.racer,
              angle: _controller!.value * math.pi * 2,
            ),
          );
        },
      ),
    );
  }
}

class _PreviewPainter extends CustomPainter {
  final SledMesh mesh;
  final RacerProfile racer;
  final double angle;

  _PreviewPainter({
    required this.mesh,
    required this.racer,
    required this.angle,
  });

  static final vm.Vector3 _lightDir = vm.Vector3(0.4, 0.85, 0.35)..normalize();
  static final Paint _paint = Paint();

  static Float32List _vx = Float32List(512);
  static Float32List _vy = Float32List(512);
  static Float32List _vz = Float32List(512);

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.5;
    final cy = size.height * 0.68;
    final scale = math.min(size.width, size.height) * 0.34;
    final cosY = math.cos(angle);
    final sinY = math.sin(angle);
    const tilt = 0.28;
    final cosT = math.cos(tilt);
    final sinT = math.sin(tilt);

    final verts = mesh.vertices;
    final vLen = verts.length;
    if (_vx.length < vLen) {
      _vx = Float32List(vLen * 2);
      _vy = Float32List(vLen * 2);
      _vz = Float32List(vLen * 2);
    }
    for (int i = 0; i < vLen; i++) {
      final v = verts[i];
      final rx = v.x * cosY + v.z * sinY;
      final rz = -v.x * sinY + v.z * cosY;
      final ry = v.y * cosT - rz * sinT;
      _vx[i] = cx + rx * scale;
      _vy[i] = cy - ry * scale;
      _vz[i] = v.y * sinT + rz * cosT;
    }

    final faces = mesh.faces;
    final order = <int>[];
    final depths = Float32List(faces.length);
    final cols = Int32List(faces.length);

    final lx = _lightDir.x;
    final ly = _lightDir.y;
    final lz = _lightDir.z;

    for (int i = 0; i < faces.length; i++) {
      final f = faces[i];
      final n = f.normal;
      final nx = n.x * cosY + n.z * sinY;
      final nz = -n.x * sinY + n.z * cosY;
      // Cámara ortográfica mira desde -Z hacia +Z (normal hacia cámara: rz < 0)
      final viewNz = n.y * sinT + nz * cosT;
      if (viewNz > 0.05) continue;

      final rawDot = nx * lx + n.y * ly + nz * lz;
      final dot = rawDot < 0.0 ? 0.0 : (rawDot > 1.0 ? 1.0 : rawDot);
      final base = racer.colorForMaterial(f.material).toARGB32();
      final factor = 0.50 + dot * 0.50;
      final r = (((base >>> 16) & 0xFF) * factor).round().clamp(0, 255);
      final g = (((base >>> 8) & 0xFF) * factor).round().clamp(0, 255);
      final b = ((base & 0xFF) * factor).round().clamp(0, 255);
      cols[i] = (0xFF << 24) | (r << 16) | (g << 8) | b;
      depths[i] = (_vz[f.a] + _vz[f.b] + _vz[f.c]) * (1.0 / 3.0);
      order.add(i);
    }

    final n = order.length;
    if (n == 0) return;
    order.sort((a, b) => depths[b].compareTo(depths[a]));

    final pos = Float32List(n * 6);
    final vcol = Int32List(n * 3);
    int pi = 0;
    int ci = 0;
    for (int k = 0; k < n; k++) {
      final idx = order[k];
      final f = faces[idx];
      pos[pi++] = _vx[f.a];
      pos[pi++] = _vy[f.a];
      pos[pi++] = _vx[f.b];
      pos[pi++] = _vy[f.b];
      pos[pi++] = _vx[f.c];
      pos[pi++] = _vy[f.c];
      final c = cols[idx];
      vcol[ci++] = c;
      vcol[ci++] = c;
      vcol[ci++] = c;
    }

    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      pos,
      colors: vcol,
    );
    canvas.drawVertices(vertices, ui.BlendMode.dst, _paint);
    vertices.dispose();
  }

  @override
  bool shouldRepaint(covariant _PreviewPainter oldDelegate) =>
      oldDelegate.angle != angle || oldDelegate.racer.id != racer.id;
}
