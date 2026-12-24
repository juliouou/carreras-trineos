import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/lap.dart';
import 'local_db.dart';

/// Resultado legible de un ciclo de sincronización (Push + Pull).
class SyncReport {
  final bool offline;
  final bool success;
  final int acceptedCount;
  final int duplicateCount;
  final int rejectedCount;
  final int pulledCount;
  final String message;

  const SyncReport({
    required this.offline,
    required this.success,
    this.acceptedCount = 0,
    this.duplicateCount = 0,
    this.rejectedCount = 0,
    this.pulledCount = 0,
    required this.message,
  });
}

/// Resultado de probar idempotencia reenviando el mismo UUID a `POST /laps`.
class IdempotencyCheckResult {
  final bool ok;
  final int statusCode;
  final bool duplicate;
  final String message;

  const IdempotencyCheckResult({
    required this.ok,
    required this.statusCode,
    required this.duplicate,
    required this.message,
  });
}

/// Servicio encargado de sincronizar SQLite local <-> Backend Rust (`axum`).
///
/// Cumple resiliencia offline-first: si el usuario activa Modo Avión o no hay red,
/// la app nunca se bloquea ni pierde vueltas.
class SyncService {
  SyncService({
    required this.localDb,
    String? baseUrl,
  }) : baseUrl = baseUrl ?? defaultBaseUrl;

  final LocalDb localDb;
  String baseUrl;
  bool airplaneMode = false;

  static String get defaultBaseUrl {
    if (kIsWeb) return 'http://localhost:8080';
    if (defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8080';
    }
    return 'http://localhost:8080';
  }

  /// Ejecuta el ciclo completo:
  /// 1) Push: `POST /sync/batch` con todas las vueltas `pending`.
  /// 2) Actualiza SQLite (`synced` o `rejected` con motivo).
  /// 3) Pull incremental: `GET /leaderboard?track_id=...&updated_after=...`.
  Future<SyncReport> syncAll(String trackId) async {
    if (airplaneMode) {
      return const SyncReport(
        offline: true,
        success: false,
        message: 'Modo avión activo: las vueltas permanecen seguras en SQLite local.',
      );
    }

    int acceptedCount = 0;
    int duplicateCount = 0;
    int rejectedCount = 0;
    int pulledCount = 0;

    try {
      final cleanBase = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
      final pending = await localDb.getPendingLaps();

      if (pending.isNotEmpty) {
        final pushUri = Uri.parse('$cleanBase/sync/batch');
        final pushResp = await http
            .post(
              pushUri,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'laps': pending.map((l) => l.toApiJson()).toList(),
              }),
            )
            .timeout(const Duration(seconds: 6));

        if (pushResp.statusCode < 200 || pushResp.statusCode >= 300) {
          return SyncReport(
            offline: false,
            success: false,
            message: 'El servidor respondió HTTP ${pushResp.statusCode} al sincronizar el lote.',
          );
        }

        final data = jsonDecode(pushResp.body) as Map<String, dynamic>;
        final accepted = (data['accepted'] as List<dynamic>? ?? []);
        final duplicates = (data['duplicates'] as List<dynamic>? ?? []);
        final rejected = (data['rejected'] as List<dynamic>? ?? []);

        final syncedIds = <String>[
          ...accepted.map((e) => (e as Map<String, dynamic>)['id'] as String),
          ...duplicates.map((e) => (e as Map<String, dynamic>)['id'] as String),
        ];

        await localDb.markLapsSynced(syncedIds);
        for (final item in rejected) {
          final map = item as Map<String, dynamic>;
          await localDb.markLapRejected(
            map['id'] as String,
            map['reason'] as String? ?? 'Rechazada por validación de dominio',
          );
        }

        acceptedCount = accepted.length;
        duplicateCount = duplicates.length;
        rejectedCount = rejected.length;
      }

      // Pull incremental del leaderboard usando cursor `updated_after`
      final lastSync = await localDb.getLastSyncTimestamp(trackId);
      final queryParams = <String, String>{
        'track_id': trackId,
        if (lastSync != null && lastSync.isNotEmpty) 'updated_after': lastSync,
      };
      final pullUri = Uri.parse('$cleanBase/leaderboard')
          .replace(queryParameters: queryParams);

      final pullResp = await http.get(pullUri).timeout(const Duration(seconds: 6));
      if (pullResp.statusCode == 200) {
        final pullData = jsonDecode(pullResp.body) as Map<String, dynamic>;
        final entries = (pullData['entries'] as List<dynamic>? ?? [])
            .cast<Map<String, dynamic>>();
        await localDb.upsertRemoteLeaderboardEntries(
          trackId: trackId,
          remoteEntries: entries,
        );
        final serverTime = pullData['server_time'] as String?;
        if (serverTime != null && serverTime.isNotEmpty) {
          await localDb.setLastSyncTimestamp(trackId, serverTime);
        }
        pulledCount = entries.length;
      }

      final summary = pending.isEmpty
          ? 'Sin pendientes. Pull incremental: $pulledCount cambios descargados.'
          : 'Push OK: $acceptedCount aceptadas, $duplicateCount duplicadas, '
              '$rejectedCount rechazadas. Pull: $pulledCount cambios.';

      return SyncReport(
        offline: false,
        success: true,
        acceptedCount: acceptedCount,
        duplicateCount: duplicateCount,
        rejectedCount: rejectedCount,
        pulledCount: pulledCount,
        message: summary,
      );
    } on TimeoutException {
      return const SyncReport(
        offline: true,
        success: false,
        message: 'Tiempo de espera agotado. Tus datos siguen guardados en SQLite local.',
      );
    } catch (e) {
      return SyncReport(
        offline: true,
        success: false,
        message: 'Sin conexión con el servidor ($baseUrl). Modo local activo.',
      );
    }
  }

  /// Reenvía explícitamente una vuelta ya existente con el MISMO UUID a `POST /laps`
  /// para demostrar idempotencia durante la demo en clase.
  Future<IdempotencyCheckResult> resendLapForIdempotencyTest(LapEntry lap) async {
    if (airplaneMode) {
      return const IdempotencyCheckResult(
        ok: false,
        statusCode: 0,
        duplicate: false,
        message: 'Desactiva el modo avión para comprobar idempotencia contra el backend.',
      );
    }

    try {
      final cleanBase = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
      final resp = await http
          .post(
            Uri.parse('$cleanBase/laps'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(lap.toApiJson()),
          )
          .timeout(const Duration(seconds: 6));

      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      final duplicate = body['duplicate'] == true;
      final message = body['message'] as String? ?? 'Respuesta recibida.';

      return IdempotencyCheckResult(
        ok: resp.statusCode == 200 || resp.statusCode == 201,
        statusCode: resp.statusCode,
        duplicate: duplicate,
        message: message,
      );
    } catch (e) {
      return IdempotencyCheckResult(
        ok: false,
        statusCode: 0,
        duplicate: false,
        message: 'Error de red al probar idempotencia: $e',
      );
    }
  }
}
