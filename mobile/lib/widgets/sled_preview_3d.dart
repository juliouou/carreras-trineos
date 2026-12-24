import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' as vm;

import '../engine3d/obj_parser.dart';
import '../models/racer.dart';

/// Vista previa 3D rotatoria del trineo exportado de Blender para el selector de piloto.
class SledPreview3D extends StatefulWidget {
  const SledPreview3D({
    super.key,
    required this.mesh,
    required this.racer,
    this.height = 72,
    this.width = 96,
  });

  final SledMesh? mesh;
  final RacerProfile racer;
  final double height;
  final double width;

  @override
  State<SledPreview3D> createState() => _SledPreview3DState();
}

class _SledPreview3DState extends State<SledPreview3D>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 7),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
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

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return CustomPaint(
          size: Size(widget.width, widget.height),
          painter: _PreviewPainter(
            mesh: widget.mesh!,
            racer: widget.racer,
            angle: _controller.value * math.pi * 2,
          ),
        );
      },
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

    final pts = mesh.vertices.map((v) {
      final rx = v.x * cosY + v.z * sinY;
      final rz = -v.x * sinY + v.z * cosY;
      final ry = v.y * cosT - rz * sinT;
      final pz = v.y * sinT + rz * cosT;
      return _Pt(Offset(cx + rx * scale, cy - ry * scale), pz);
    }).toList();

    final faces = <_FaceDraw>[];
    for (final f in mesh.faces) {
      final a = pts[f.a];
      final b = pts[f.b];
      final c = pts[f.c];
      final n = f.normal;
      final nx = n.x * cosY + n.z * sinY;
      final nz = -n.x * sinY + n.z * cosY;
      final dot = (nx * _lightDir.x + n.y * _lightDir.y + nz * _lightDir.z)
          .clamp(0.0, 1.0);
      final base = racer.colorForMaterial(f.material);
      final factor = 0.55 + dot * 0.45;
      final col = Color.fromARGB(
        255,
        ((base.r * 255) * factor).round().clamp(0, 255),
        ((base.g * 255) * factor).round().clamp(0, 255),
        ((base.b * 255) * factor).round().clamp(0, 255),
      );
      faces.add(_FaceDraw(
        [a.offset, b.offset, c.offset],
        (a.z + b.z + c.z) / 3.0,
        col,
      ));
    }

    faces.sort((a, b) => b.depth.compareTo(a.depth));
    final paint = Paint()..style = PaintingStyle.fill;
    for (final fd in faces) {
      final path = Path()
        ..moveTo(fd.pts[0].dx, fd.pts[0].dy)
        ..lineTo(fd.pts[1].dx, fd.pts[1].dy)
        ..lineTo(fd.pts[2].dx, fd.pts[2].dy)
        ..close();
      paint.color = fd.color;
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _PreviewPainter oldDelegate) =>
      oldDelegate.angle != angle || oldDelegate.racer.id != racer.id;
}

class _Pt {
  final Offset offset;
  final double z;

  const _Pt(this.offset, this.z);
}

class _FaceDraw {
  final List<Offset> pts;
  final double depth;
  final Color color;

  const _FaceDraw(this.pts, this.depth, this.color);
}
