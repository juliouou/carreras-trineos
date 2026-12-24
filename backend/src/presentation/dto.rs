//! DTOs de entrada/salida HTTP serializados con Serde.

use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::business::{LapRecord, NewLap};

/// Cuerpo JSON para `POST /laps`.
#[derive(Debug, Deserialize)]
pub struct CreateLapRequest {
    pub id: Uuid,
    pub track_id: String,
    pub driver_id: String,
    pub driver_name: String,
    pub lap_ms: i64,
    pub recorded_at: Option<DateTime<Utc>>,
}

impl From<CreateLapRequest> for NewLap {
    fn from(req: CreateLapRequest) -> Self {
        Self {
            id: req.id,
            track_id: req.track_id,
            driver_id: req.driver_id,
            driver_name: req.driver_name,
            lap_ms: req.lap_ms,
            recorded_at: req.recorded_at,
        }
    }
}

/// Respuesta JSON para `POST /laps`.
#[derive(Debug, Serialize)]
pub struct CreateLapResponse {
    pub lap: LapRecord,
    /// `true` cuando el UUID ya existía en el servidor (idempotencia comprobada).
    pub duplicate: bool,
    pub message: String,
}

/// Cuerpo JSON para `POST /sync/batch`.
#[derive(Debug, Deserialize)]
pub struct BatchSyncRequest {
    pub laps: Vec<CreateLapRequest>,
}

/// Parámetros query string para `GET /leaderboard?track_id=...&updated_after=...`.
#[derive(Debug, Deserialize)]
pub struct LeaderboardQuery {
    pub track_id: String,
    pub updated_after: Option<DateTime<Utc>>,
}

/// Cuerpo estándar de error JSON.
#[derive(Debug, Serialize)]
pub struct ErrorResponse {
    pub error: String,
    pub code: String,
}
