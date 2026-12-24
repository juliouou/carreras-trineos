import 'package:flutter/services.dart';
import 'package:vector_math/vector_math_64.dart';

/// Triángulo indexado asociado a un material (`usemtl`) del archivo OBJ de Blender.
class MeshFace {
  final int a;
  final int b;
  final int c;
  final String material;
  final Vector3 normal;

  const MeshFace({
    required this.a,
    required this.b,
    required this.c,
    required this.material,
    required this.normal,
  });
}

/// Malla 3D cargada desde `assets/models/trineo_base.obj`.
class SledMesh {
  final List<Vector3> vertices;
  final List<MeshFace> faces;

  const SledMesh({
    required this.vertices,
    required this.faces,
  });

  static SledMesh? _cached;

  /// Carga y cachea la malla base exportada por Blender.
  static Future<SledMesh> loadBase() async {
    if (_cached != null) return _cached!;
    final raw = await rootBundle.loadString('assets/models/trineo_base.obj');
    _cached = parseObj(raw);
    return _cached!;
  }

  /// Parsea texto OBJ triangulado (soporta quads haciendo fan triangulation).
  static SledMesh parseObj(String source) {
    final vertices = <Vector3>[];
    final faces = <MeshFace>[];
    String currentMaterial = 'chassis';

    for (final rawLine in source.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;

      if (line.startsWith('v ')) {
        final parts = line.split(RegExp(r'\s+'));
        if (parts.length >= 4) {
          final x = double.parse(parts[1]);
          final y = double.parse(parts[2]);
          final z = double.parse(parts[3]);
          vertices.add(Vector3(x, y, z));
        }
      } else if (line.startsWith('usemtl ')) {
        currentMaterial = line.substring(7).trim();
      } else if (line.startsWith('f ')) {
        final tokens = line.split(RegExp(r'\s+')).skip(1).toList();
        if (tokens.length < 3) continue;
        final indices = tokens.map((tok) {
          final idxStr = tok.split('/').first;
          final rawIdx = int.parse(idxStr);
          return rawIdx < 0 ? vertices.length + rawIdx : rawIdx - 1;
        }).toList();

        for (int i = 1; i + 1 < indices.length; i++) {
          final a = indices[0];
          final b = indices[i];
          final c = indices[i + 1];
          if (a < 0 ||
              b < 0 ||
              c < 0 ||
              a >= vertices.length ||
              b >= vertices.length ||
              c >= vertices.length) {
            continue;
          }
          final v0 = vertices[a];
          final e1 = vertices[b] - v0;
          final e2 = vertices[c] - v0;
          final n = e1.cross(e2);
          if (n.length2 > 1e-9) {
            n.normalize();
          } else {
            n.setValues(0, 1, 0);
          }
          faces.add(MeshFace(
            a: a,
            b: b,
            c: c,
            material: currentMaterial,
            normal: n,
          ));
        }
      }
    }

    return SledMesh(vertices: vertices, faces: faces);
  }
}
