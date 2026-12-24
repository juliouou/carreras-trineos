import 'package:flutter/material.dart';

/// Competidor montado sobre el mismo modelo 3D base diseñado en Blender
/// (`assets/models/trineo_base.obj`), diferenciándose por piloto, número y colores.
class RacerProfile {
  final String id;
  final String name;
  final String number;
  final String nickname;
  final String glbAsset;
  final Color chassisColor;
  final Color runnersColor;
  final Color suitColor;
  final Color helmetColor;
  final Color accentColor;

  const RacerProfile({
    required this.id,
    required this.name,
    required this.number,
    required this.nickname,
    required this.glbAsset,
    required this.chassisColor,
    required this.runnersColor,
    required this.suitColor,
    required this.helmetColor,
    required this.accentColor,
  });

  /// Devuelve el color asignado a cada material (`usemtl`) del archivo OBJ de Blender.
  Color colorForMaterial(String material) {
    switch (material) {
      case 'chassis':
        return chassisColor;
      case 'runners':
        return runnersColor;
      case 'suit':
        return suitColor;
      case 'helmet':
        return helmetColor;
      case 'accent':
        return accentColor;
      default:
        return chassisColor;
    }
  }
}

/// Catálogo oficial de los 6 competidores usando el trineo base de Blender.
const List<RacerProfile> kRacers = [
  RacerProfile(
    id: 'max-frost',
    name: 'Max Frost',
    number: '01',
    nickname: 'Rayo Escarlata',
    glbAsset: 'assets/models/sled_01_frosty.glb',
    chassisColor: Color(0xFFE0292E),
    runnersColor: Color(0xFFD1DEF0),
    suitColor: Color(0xFFF2F2FA),
    helmetColor: Color(0xFFF53D2E),
    accentColor: Color(0xFFFCCC26),
  ),
  RacerProfile(
    id: 'luna-glaciar',
    name: 'Luna Glaciar',
    number: '07',
    nickname: 'Viento Cobalto',
    glbAsset: 'assets/models/sled_02_blaze.glb',
    chassisColor: Color(0xFF1F70F0),
    runnersColor: Color(0xFFCCF0FF),
    suitColor: Color(0xFF1F336B),
    helmetColor: Color(0xFF2ED6FA),
    accentColor: Color(0xFFF5FAFF),
  ),
  RacerProfile(
    id: 'tito-pinon',
    name: 'Tito Piñón',
    number: '14',
    nickname: 'Turbo Esmeralda',
    glbAsset: 'assets/models/sled_03_mint.glb',
    chassisColor: Color(0xFF1AB86B),
    runnersColor: Color(0xFFD6DBE0),
    suitColor: Color(0xFFFADB38),
    helmetColor: Color(0xFF148F4D),
    accentColor: Color(0xFFFAF059),
  ),
  RacerProfile(
    id: 'kira-aurora',
    name: 'Kira Aurora',
    number: '23',
    nickname: 'Pulso Boreal',
    glbAsset: 'assets/models/sled_04_aurora.glb',
    chassisColor: Color(0xFF8F2EEB),
    runnersColor: Color(0xFFE6DBFA),
    suitColor: Color(0xFFF247A3),
    helmetColor: Color(0xFFFAE6FC),
    accentColor: Color(0xFF33F5D6),
  ),
  RacerProfile(
    id: 'bruno-yeti',
    name: 'Bruno Yeti',
    number: '44',
    nickname: 'Furia Ártica',
    glbAsset: 'assets/models/sled_05_cobalt.glb',
    chassisColor: Color(0xFFF5701A),
    runnersColor: Color(0xFF9EA8B8),
    suitColor: Color(0xFF2E333D),
    helmetColor: Color(0xFFFA9424),
    accentColor: Color(0xFF292E38),
  ),
  RacerProfile(
    id: 'sofi-cometa',
    name: 'Sofi Cometa',
    number: '99',
    nickname: 'Estrella Solar',
    glbAsset: 'assets/models/sled_06_solar.glb',
    chassisColor: Color(0xFFF5C224),
    runnersColor: Color(0xFFE0D1A8),
    suitColor: Color(0xFF1A2E66),
    helmetColor: Color(0xFFFAF5DB),
    accentColor: Color(0xFF2E8FFA),
  ),
];

RacerProfile findRacerById(String id) {
  return kRacers.firstWhere(
    (r) => r.id == id,
    orElse: () => kRacers.first,
  );
}
