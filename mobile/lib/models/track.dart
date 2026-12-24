import 'package:flutter/material.dart';

/// Representa una coordenada 3D simple en el espacio de la pista.
class TrackPoint {
  final double x;
  final double y;
  final double z;

  const TrackPoint(this.x, this.y, this.z);
}

/// Variante jugable y visual de cada circuito.
enum TrackVariant { classic, mirror, turbo }

extension TrackVariantX on TrackVariant {
  String get label {
    switch (this) {
      case TrackVariant.classic:
        return 'Clásico';
      case TrackVariant.mirror:
        return 'Espejo';
      case TrackVariant.turbo:
        return 'Turbo';
    }
  }

  String get subtitle {
    switch (this) {
      case TrackVariant.classic:
        return 'Trazado original del circuito';
      case TrackVariant.mirror:
        return 'Curvas invertidas horizontalmente';
      case TrackVariant.turbo:
        return 'Doble de pads Turbo y mayor velocidad';
    }
  }

  bool get isMirrored => this == TrackVariant.mirror;
  bool get isTurbo => this == TrackVariant.turbo;
}

/// Definición de uno de los 5 circuitos de Carreras de Trineos.
class RaceTrack {
  final String id;
  final String name;
  final String subtitle;
  final String surfaceTag;
  final double roadWidth;
  final double grip;
  final double topSpeedFactor;
  final Color skyTop;
  final Color skyBottom;
  final Color groundColor;
  final Color roadColor;
  final Color kerbA;
  final Color kerbB;
  final Color propColor;
  final Color surfaceAccentColor;
  final Color gateBannerColor;
  final Color gatePostColor;
  final List<int> boostFractions;
  final List<List<int>> specialZoneRanges;
  final List<TrackPoint> controlPoints;

  const RaceTrack({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.surfaceTag,
    required this.roadWidth,
    required this.grip,
    required this.topSpeedFactor,
    required this.skyTop,
    required this.skyBottom,
    required this.groundColor,
    required this.roadColor,
    required this.kerbA,
    required this.kerbB,
    required this.propColor,
    required this.surfaceAccentColor,
    required this.gateBannerColor,
    required this.gatePostColor,
    required this.boostFractions,
    required this.specialZoneRanges,
    required this.controlPoints,
  });

  /// Genera una spline cerrada suavizada (Catmull-Rom) para el render 3D y la IA.
  /// Si [mirrored] es true, invierte el eje X para la variante Espejo.
  List<TrackPoint> sampleClosedSpline({
    int segmentsPerSpan = 8,
    bool mirrored = false,
  }) {
    final pts = controlPoints;
    final n = pts.length;
    final xSign = mirrored ? -1.0 : 1.0;
    final out = <TrackPoint>[];
    for (int i = 0; i < n; i++) {
      final p0 = pts[(i - 1 + n) % n];
      final p1 = pts[i];
      final p2 = pts[(i + 1) % n];
      final p3 = pts[(i + 2) % n];
      for (int s = 0; s < segmentsPerSpan; s++) {
        final t = s / segmentsPerSpan;
        final t2 = t * t;
        final t3 = t2 * t;

        double interp(double a, double b, double c, double d) {
          return 0.5 *
              ((2 * b) +
                  (-a + c) * t +
                  (2 * a - 5 * b + 4 * c - d) * t2 +
                  (-a + 3 * b - 3 * c + d) * t3);
        }

        out.add(TrackPoint(
          interp(p0.x, p1.x, p2.x, p3.x) * xSign,
          interp(p0.y, p1.y, p2.y, p3.y),
          interp(p0.z, p1.z, p2.z, p3.z),
        ));
      }
    }
    return out;
  }
}

/// Catálogo oficial de los 5 circuitos solicitados.
const List<RaceTrack> kRaceTracks = [
  RaceTrack(
    id: 'alpine-loop',
    name: 'Circuito Alpino',
    subtitle: 'Curvas amplias entre nieve fresca',
    surfaceTag: 'Nieve Compacta',
    roadWidth: 16,
    grip: 1.0,
    topSpeedFactor: 1.00,
    skyTop: Color(0xFF0E2A5C),
    skyBottom: Color(0xFF7EC8E3),
    groundColor: Color(0xFFDCEBF7),
    roadColor: Color(0xFF475870),
    kerbA: Color(0xFFE63946),
    kerbB: Color(0xFFF8FAFC),
    propColor: Color(0xFF1E5631),
    surfaceAccentColor: Color(0xFFEFF6FF),
    gateBannerColor: Color(0xFFE63946),
    gatePostColor: Color(0xFFF8FAFC),
    boostFractions: [10, 36, 62, 86],
    specialZoneRanges: [
      [22, 34],
      [68, 80],
    ],
    controlPoints: [
      TrackPoint(0, 0, -90),
      TrackPoint(55, 0, -75),
      TrackPoint(95, 0, -20),
      TrackPoint(75, 0, 48),
      TrackPoint(20, 0, 90),
      TrackPoint(-48, 0, 78),
      TrackPoint(-90, 0, 22),
      TrackPoint(-65, 0, -55),
    ],
  ),
  RaceTrack(
    id: 'glacier-drift',
    name: 'Curvas del Glaciar',
    subtitle: 'Hielo cristalino y chicanes rápidas',
    surfaceTag: 'Hielo Deslizante',
    roadWidth: 15,
    grip: 0.70,
    topSpeedFactor: 1.06,
    skyTop: Color(0xFF062C43),
    skyBottom: Color(0xFF5CE1E6),
    groundColor: Color(0xFFC8F0FA),
    roadColor: Color(0xFF2B6CB0),
    kerbA: Color(0xFF38BDF8),
    kerbB: Color(0xFFFFFFFF),
    propColor: Color(0xFF0EA5E9),
    surfaceAccentColor: Color(0xFF93E5FF),
    gateBannerColor: Color(0xFF0EA5E9),
    gatePostColor: Color(0xFFE0F2FE),
    boostFractions: [14, 40, 66, 88],
    specialZoneRanges: [
      [18, 36],
      [56, 74],
    ],
    controlPoints: [
      TrackPoint(0, 0, -105),
      TrackPoint(70, 0, -85),
      TrackPoint(45, 0, -30),
      TrackPoint(100, 0, 18),
      TrackPoint(55, 0, 88),
      TrackPoint(-15, 0, 62),
      TrackPoint(-80, 0, 86),
      TrackPoint(-98, 0, 8),
      TrackPoint(-58, 0, -64),
    ],
  ),
  RaceTrack(
    id: 'aurora-ridge',
    name: 'Cresta Aurora',
    subtitle: 'Pista nocturna bajo luces boreales',
    surfaceTag: 'Pista Boreal',
    roadWidth: 15.5,
    grip: 0.94,
    topSpeedFactor: 1.04,
    skyTop: Color(0xFF090C29),
    skyBottom: Color(0xFF1DB99C),
    groundColor: Color(0xFF1D3557),
    roadColor: Color(0xFF2F3E5C),
    kerbA: Color(0xFF2DD4BF),
    kerbB: Color(0xFFA78BFA),
    propColor: Color(0xFF0F766E),
    surfaceAccentColor: Color(0xFF2DD4BF),
    gateBannerColor: Color(0xFF7C3AED),
    gatePostColor: Color(0xFF2DD4BF),
    boostFractions: [12, 34, 60, 84],
    specialZoneRanges: [
      [10, 28],
      [52, 70],
    ],
    controlPoints: [
      TrackPoint(0, 0, -98),
      TrackPoint(62, 0, -80),
      TrackPoint(106, 0, -18),
      TrackPoint(68, 0, 34),
      TrackPoint(84, 0, 88),
      TrackPoint(0, 0, 102),
      TrackPoint(-78, 0, 62),
      TrackPoint(-96, 0, -18),
      TrackPoint(-48, 0, -76),
    ],
  ),
  RaceTrack(
    id: 'pine-canyon',
    name: 'Cañón de Pinos',
    subtitle: 'Rectas veloces y bosque nevado',
    surfaceTag: 'Puente Madera',
    roadWidth: 16.5,
    grip: 1.06,
    topSpeedFactor: 1.05,
    skyTop: Color(0xFF1B3A4B),
    skyBottom: Color(0xFFB7E4C7),
    groundColor: Color(0xFF2D6A4F),
    roadColor: Color(0xFF52606D),
    kerbA: Color(0xFFF59E0B),
    kerbB: Color(0xFFF8FAFC),
    propColor: Color(0xFF1B4332),
    surfaceAccentColor: Color(0xFF8B5A2B),
    gateBannerColor: Color(0xFFF59E0B),
    gatePostColor: Color(0xFF6B4226),
    boostFractions: [8, 32, 58, 82],
    specialZoneRanges: [
      [20, 38],
      [64, 80],
    ],
    controlPoints: [
      TrackPoint(0, 0, -110),
      TrackPoint(42, 0, -102),
      TrackPoint(96, 0, -46),
      TrackPoint(92, 0, 38),
      TrackPoint(32, 0, 96),
      TrackPoint(-36, 0, 96),
      TrackPoint(-95, 0, 36),
      TrackPoint(-92, 0, -48),
      TrackPoint(-40, 0, -104),
    ],
  ),
  RaceTrack(
    id: 'frost-volcano',
    name: 'Cumbre Polar',
    subtitle: 'Desafío técnico al atardecer ártico',
    surfaceTag: 'Basalto & Magma',
    roadWidth: 14.5,
    grip: 0.88,
    topSpeedFactor: 1.10,
    skyTop: Color(0xFF2B1055),
    skyBottom: Color(0xFFFF7B54),
    groundColor: Color(0xFF4A3B5C),
    roadColor: Color(0xFF332940),
    kerbA: Color(0xFFFF6B35),
    kerbB: Color(0xFFFDE68A),
    propColor: Color(0xFF7F1D1D),
    surfaceAccentColor: Color(0xFFFF5A1F),
    gateBannerColor: Color(0xFFFF5A1F),
    gatePostColor: Color(0xFF1F162B),
    boostFractions: [10, 35, 62, 85],
    specialZoneRanges: [
      [14, 30],
      [54, 72],
    ],
    controlPoints: [
      TrackPoint(0, 0, -100),
      TrackPoint(78, 0, -88),
      TrackPoint(108, 0, -22),
      TrackPoint(62, 0, 16),
      TrackPoint(90, 0, 76),
      TrackPoint(18, 0, 108),
      TrackPoint(-58, 0, 82),
      TrackPoint(-106, 0, 24),
      TrackPoint(-44, 0, -24),
      TrackPoint(-78, 0, -78),
    ],
  ),
];

RaceTrack findTrackById(String id) {
  return kRaceTracks.firstWhere(
    (t) => t.id == id,
    orElse: () => kRaceTracks.first,
  );
}
