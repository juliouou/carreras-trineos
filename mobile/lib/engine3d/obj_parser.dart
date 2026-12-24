import 'package:flutter/services.dart';
import 'package:vector_math/vector_math_64.dart';

/// Triángulo indexado asociado a un material (`usemtl`) del archivo OBJ de Blender.
class MeshFace {
  final int a;
  final int b;
  final int c;
  final String material;
  final Vector3 normal;
  final Vector3 center;

  const MeshFace({
    required this.a,
    required this.b,
    required this.c,
    required this.material,
    required this.normal,
    required this.center,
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
  static Map<String, SledMesh>? _cachedProps;
  static Map<String, SledMesh>? _cachedHeroes;
  static SledMesh? _cachedFlag;
  static SledMesh? _cachedItemBox;
  static SledMesh? _cachedGrandstand;

  /// Carga y cachea los 5 props de escenario generados por Blender para cada bioma.
  static Future<Map<String, SledMesh>> loadBiomeProps() async {
    if (_cachedProps != null) return _cachedProps!;
    const mapping = <String, String>{
      'alpine-loop': 'assets/models/prop_alpine_pine.obj',
      'glacier-drift': 'assets/models/prop_glacier_crystal.obj',
      'aurora-ridge': 'assets/models/prop_aurora_pillar.obj',
      'pine-canyon': 'assets/models/prop_canyon_rock.obj',
      'frost-volcano': 'assets/models/prop_volcano_spire.obj',
    };
    final result = <String, SledMesh>{};
    for (final entry in mapping.entries) {
      try {
        final raw = await rootBundle.loadString(entry.value);
        final parsed = parseObj(raw);
        if (parsed.faces.isNotEmpty) {
          result[entry.key] = parsed;
        }
      } catch (_) {
        // Si un prop opcional no carga, el escenario sigue usando respaldo ligero.
      }
    }
    _cachedProps = result;
    return result;
  }

  /// Carga y cachea los 5 Hero Landmarks arquitectónicos de Blender para cada bioma.
  static Future<Map<String, SledMesh>> loadBiomeHeroes() async {
    if (_cachedHeroes != null) return _cachedHeroes!;
    const mapping = <String, String>{
      'alpine-loop': 'assets/models/prop_alpine_chalet.obj',
      'glacier-drift': 'assets/models/prop_glacier_arch.obj',
      'aurora-ridge': 'assets/models/prop_aurora_arch.obj',
      'pine-canyon': 'assets/models/prop_canyon_tower.obj',
      'frost-volcano': 'assets/models/prop_volcano_arch.obj',
    };
    final result = <String, SledMesh>{};
    for (final entry in mapping.entries) {
      try {
        final raw = await rootBundle.loadString(entry.value);
        final parsed = parseObj(raw);
        if (parsed.faces.isNotEmpty) {
          result[entry.key] = parsed;
        }
      } catch (_) {
        // Opcional: si falla, el circuito mantiene sus props secundarios.
      }
    }
    _cachedHeroes = result;
    return result;
  }

  /// Carga y cachea la bandera racing de Blender para marcar curvas cerradas.
  static Future<SledMesh?> loadRaceFlag() async {
    if (_cachedFlag != null) return _cachedFlag;
    try {
      final raw = await rootBundle.loadString('assets/models/prop_race_flag.obj');
      final parsed = parseObj(raw);
      if (parsed.faces.isNotEmpty) {
        _cachedFlag = parsed;
      }
    } catch (_) {
      return null;
    }
    return _cachedFlag;
  }

  /// Carga y cachea la caja de power-up `?` de Blender (con respaldo procedural dorado).
  static Future<SledMesh> loadItemBox() async {
    if (_cachedItemBox != null) return _cachedItemBox!;
    try {
      final raw = await rootBundle.loadString('assets/models/prop_item_box.obj');
      final parsed = parseObj(raw);
      _cachedItemBox = parsed.faces.isNotEmpty ? parsed : _itemBoxFallback();
    } catch (_) {
      _cachedItemBox = _itemBoxFallback();
    }
    return _cachedItemBox!;
  }

  /// Carga y cachea la grada de espectadores low-poly de Blender para la salida.
  static Future<SledMesh?> loadGrandstand() async {
    if (_cachedGrandstand != null) return _cachedGrandstand;
    try {
      final raw = await rootBundle.loadString('assets/models/prop_grandstand.obj');
      final parsed = parseObj(raw);
      if (parsed.faces.isNotEmpty) {
        _cachedGrandstand = parsed;
      }
    } catch (_) {
      return null;
    }
    return _cachedGrandstand;
  }

  static SledMesh _itemBoxFallback() {
    final v = <Vector3>[
      Vector3(-0.6, 0.1, -0.6),
      Vector3(0.6, 0.1, -0.6),
      Vector3(0.6, 1.3, -0.6),
      Vector3(-0.6, 1.3, -0.6),
      Vector3(-0.6, 0.1, 0.6),
      Vector3(0.6, 0.1, 0.6),
      Vector3(0.6, 1.3, 0.6),
      Vector3(-0.6, 1.3, 0.6),
    ];
    final f = <MeshFace>[];
    const quads = [
      [0, 1, 2, 3],
      [5, 4, 7, 6],
      [4, 0, 3, 7],
      [1, 5, 6, 2],
      [3, 2, 6, 7],
      [4, 5, 1, 0],
    ];
    for (final q in quads) {
      final a = q[0];
      final b = q[1];
      final c = q[2];
      final d = q[3];
      final n = (v[b] - v[a]).cross(v[c] - v[a]);
      if (n.length2 > 1e-9) n.normalize();
      f.add(MeshFace(a: a, b: b, c: c, material: 'gold', normal: n, center: (v[a] + v[b] + v[c])..scale(1 / 3)));
      f.add(MeshFace(a: a, b: c, c: d, material: 'item_core', normal: n, center: (v[a] + v[c] + v[d])..scale(1 / 3)));
    }
    return SledMesh(vertices: v, faces: f);
  }

  /// Carga y cachea la malla base exportada por Blender.
  /// Si el asset fallara por cualquier motivo, usa una malla procedural de respaldo
  /// con los mismos 5 materiales para que los trineos siempre sean visibles.
  static Future<SledMesh> loadBase() async {
    if (_cached != null) return _cached!;
    try {
      final raw = await rootBundle.loadString('assets/models/trineo_base.obj');
      final parsed = parseObj(raw);
      _cached = parsed.faces.isNotEmpty ? parsed : proceduralFallback();
    } catch (_) {
      _cached = proceduralFallback();
    }
    return _cached!;
  }

  /// Malla low-poly de respaldo en memoria (mismos 5 materiales que Blender).
  static SledMesh proceduralFallback() {
    final vertices = <Vector3>[];
    final faces = <MeshFace>[];

    void addBox(
      double cx,
      double cy,
      double cz,
      double sx,
      double sy,
      double sz,
      String mat,
    ) {
      final hx = sx * 0.5;
      final hy = sy * 0.5;
      final hz = sz * 0.5;
      final base = vertices.length;
      vertices.addAll([
        Vector3(cx - hx, cy - hy, cz - hz),
        Vector3(cx + hx, cy - hy, cz - hz),
        Vector3(cx + hx, cy + hy, cz - hz),
        Vector3(cx - hx, cy + hy, cz - hz),
        Vector3(cx - hx, cy - hy, cz + hz),
        Vector3(cx + hx, cy - hy, cz + hz),
        Vector3(cx + hx, cy + hy, cz + hz),
        Vector3(cx - hx, cy + hy, cz + hz),
      ]);
      const quads = [
        [0, 1, 2, 3],
        [5, 4, 7, 6],
        [4, 0, 3, 7],
        [1, 5, 6, 2],
        [3, 2, 6, 7],
        [4, 5, 1, 0],
      ];
      for (final q in quads) {
        final a = base + q[0];
        final b = base + q[1];
        final c = base + q[2];
        final d = base + q[3];
        final n1 = (vertices[b] - vertices[a]).cross(vertices[c] - vertices[a]);
        if (n1.length2 > 1e-9) n1.normalize();
        final c1 = (vertices[a] + vertices[b] + vertices[c])..scale(1.0 / 3.0);
        final c2 = (vertices[a] + vertices[c] + vertices[d])..scale(1.0 / 3.0);
        faces.add(MeshFace(a: a, b: b, c: c, material: mat, normal: n1, center: c1));
        faces.add(MeshFace(a: a, b: c, c: d, material: mat, normal: n1, center: c2));
      }
    }

    addBox(-0.62, 0.08, 0.0, 0.16, 0.12, 2.35, 'runners');
    addBox(0.62, 0.08, 0.0, 0.16, 0.12, 2.35, 'runners');
    addBox(0.0, 0.44, 0.0, 1.24, 0.34, 2.20, 'chassis');
    addBox(0.0, 0.42, 1.22, 0.90, 0.24, 0.62, 'chassis');
    addBox(0.0, 0.88, -1.04, 1.38, 0.12, 0.28, 'accent');
    addBox(0.0, 0.88, -0.20, 0.56, 0.54, 0.44, 'suit');
    addBox(0.0, 1.38, -0.18, 0.58, 0.54, 0.62, 'helmet');
    return SledMesh(vertices: vertices, faces: faces);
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
          final v1 = vertices[b];
          final v2 = vertices[c];
          final e1 = v1 - v0;
          final e2 = v2 - v0;
          final n = e1.cross(e2);
          if (n.length2 > 1e-9) {
            n.normalize();
          } else {
            n.setValues(0, 1, 0);
          }
          final center = Vector3(
            (v0.x + v1.x + v2.x) * (1.0 / 3.0),
            (v0.y + v1.y + v2.y) * (1.0 / 3.0),
            (v0.z + v1.z + v2.z) * (1.0 / 3.0),
          );
          faces.add(MeshFace(
            a: a,
            b: b,
            c: c,
            material: currentMaterial,
            normal: n,
            center: center,
          ));
        }
      }
    }

    return SledMesh(vertices: vertices, faces: faces);
  }
}
