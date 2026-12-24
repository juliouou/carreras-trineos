//! Modelos, constantes y errores de dominio.
//!
//! ¿Por qué viven en `business/`?
//! Porque `MIN_VALID_LAP_MS` y `F1_POINTS` son reglas propias del reglamento deportivo
//! de Carreras de Trineos. Si estuvieran en `presentation/` (controlador HTTP), un
//! segundo canal de entrada (por ejemplo un worker o CLI) podría saltarse la validación.
//! Si estuvieran solo en SQL, no podríamos probarlas sin una base de datos real.

use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use thiserror::Error;
use uuid::Uuid;

/// Tiempo mínimo válido de una vuelta en milisegundos (40 segundos).
/// Evita trampas, glitches de cronómetro o corrupción de datos desde el cliente.
pub const MIN_VALID_LAP_MS: i64 = 40_000;

/// Tabla de puntos estilo Fórmula 1 para las primeras 10 posiciones.
pub const F1_POINTS: [u32; 10] = [25, 18, 15, 12, 10, 8, 6, 4, 2, 1];

/// Representa una vuelta persistida y validada dentro del dominio.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct LapRecord {
    pub id: Uuid,
    pub track_id: String,
    pub driver_id: String,
    pub driver_name: String,
    pub lap_ms: i64,
    pub recorded_at: DateTime<Utc>,
    pub updated_at: DateTime<Utc>,
}

/// Datos necesarios para solicitar el registro de una nueva vuelta.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct NewLap {
    pub id: Uuid,
    pub track_id: String,
    pub driver_id: String,
    pub driver_name: String,
    pub lap_ms: i64,
    /// Marca de tiempo de cuando ocurrió la vuelta en el móvil (clave en offline-first).
    pub recorded_at: Option<DateTime<Utc>>,
}

/// Resultado explícito de intentar registrar una vuelta de forma idempotente.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum RegisterLapOutcome {
    /// El UUID no existía y la vuelta fue insertada correctamente.
    Created(LapRecord),
    /// El UUID ya existía; no se duplicó y se retorna el registro original.
    AlreadyExists(LapRecord),
}

/// Detalle de una vuelta rechazada durante una sincronización por lotes.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RejectedLap {
    pub id: Uuid,
    pub reason: String,
}

/// Resumen de resultado para `POST /sync/batch`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BatchSyncResult {
    pub accepted: Vec<LapRecord>,
    pub duplicates: Vec<LapRecord>,
    pub rejected: Vec<RejectedLap>,
    pub server_time: DateTime<Utc>,
}

/// Fila calculada de la tabla de clasificación (Leaderboard).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct LeaderboardEntry {
    pub position: u32,
    pub driver_id: String,
    pub driver_name: String,
    pub best_lap_ms: i64,
    pub points: u32,
    pub laps_count: u32,
    pub updated_at: DateTime<Utc>,
}

/// Respuesta de consulta del leaderboard para un circuito dado.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct LeaderboardResult {
    pub track_id: String,
    pub server_time: DateTime<Utc>,
    pub entries: Vec<LeaderboardEntry>,
}

/// Errores tipados del dominio, independientes de códigos HTTP o errores SQL.
#[derive(Debug, Error)]
pub enum DomainError {
    #[error("Tiempo de vuelta inválido ({lap_ms} ms). El mínimo permitido es {min_ms} ms para evitar trampas o corrupción.")]
    InvalidLapTime { lap_ms: i64, min_ms: i64 },

    #[error("Error de validación de dominio: {0}")]
    Validation(String),

    #[error("Error de persistencia: {0}")]
    Repository(String),
}
