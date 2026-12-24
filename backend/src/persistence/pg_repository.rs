//! Implementación PostgreSQL del puerto `RaceRepository`.
//!
//! Usa `sqlx::query_as` con `#[derive(sqlx::FromRow)]` en lugar de macros `query!`
//! para que el proyecto y `docker build` compilen sin requerir una DB activa en tiempo
//! de compilación.

use async_trait::async_trait;
use chrono::{DateTime, Utc};
use sqlx::{FromRow, PgPool};
use uuid::Uuid;

use crate::business::{DomainError, LapRecord, RaceRepository};

/// Fila SQL mapeada directamente desde la tabla `laps`.
#[derive(Debug, FromRow)]
struct LapRow {
    id: Uuid,
    track_id: String,
    driver_id: String,
    driver_name: String,
    lap_ms: i64,
    recorded_at: DateTime<Utc>,
    updated_at: DateTime<Utc>,
}

impl From<LapRow> for LapRecord {
    fn from(row: LapRow) -> Self {
        Self {
            id: row.id,
            track_id: row.track_id,
            driver_id: row.driver_id,
            driver_name: row.driver_name,
            lap_ms: row.lap_ms,
            recorded_at: row.recorded_at,
            updated_at: row.updated_at,
        }
    }
}

/// Repositorio concreto respaldado por PostgreSQL.
#[derive(Clone)]
pub struct PgRaceRepository {
    pool: PgPool,
}

impl PgRaceRepository {
    pub fn new(pool: PgPool) -> Self {
        Self { pool }
    }
}

#[async_trait]
impl RaceRepository for PgRaceRepository {
    async fn insert_lap_idempotent(&self, lap: LapRecord) -> Result<(LapRecord, bool), DomainError> {
        // `ON CONFLICT (id) DO NOTHING` garantiza idempotencia atómica ante reintentos
        // concurrentes desde móviles que salen de modo avión al mismo tiempo.
        let inserted = sqlx::query_as::<_, LapRow>(
            r#"
            INSERT INTO laps (id, track_id, driver_id, driver_name, lap_ms, recorded_at, updated_at)
            VALUES ($1, $2, $3, $4, $5, $6, $7)
            ON CONFLICT (id) DO NOTHING
            RETURNING id, track_id, driver_id, driver_name, lap_ms, recorded_at, updated_at
            "#,
        )
        .bind(lap.id)
        .bind(&lap.track_id)
        .bind(&lap.driver_id)
        .bind(&lap.driver_name)
        .bind(lap.lap_ms)
        .bind(lap.recorded_at)
        .bind(lap.updated_at)
        .fetch_optional(&self.pool)
        .await
        .map_err(|e| DomainError::Repository(e.to_string()))?;

        if let Some(row) = inserted {
            return Ok((row.into(), true));
        }

        // Si hubo conflicto por UUID, recuperamos el registro original sin modificarlo.
        let existing = sqlx::query_as::<_, LapRow>(
            r#"
            SELECT id, track_id, driver_id, driver_name, lap_ms, recorded_at, updated_at
            FROM laps
            WHERE id = $1
            "#,
        )
        .bind(lap.id)
        .fetch_one(&self.pool)
        .await
        .map_err(|e| DomainError::Repository(e.to_string()))?;

        Ok((existing.into(), false))
    }

    async fn list_laps_by_track(&self, track_id: &str) -> Result<Vec<LapRecord>, DomainError> {
        let rows = sqlx::query_as::<_, LapRow>(
            r#"
            SELECT id, track_id, driver_id, driver_name, lap_ms, recorded_at, updated_at
            FROM laps
            WHERE track_id = $1
            ORDER BY lap_ms ASC, recorded_at ASC
            "#,
        )
        .bind(track_id)
        .fetch_all(&self.pool)
        .await
        .map_err(|e| DomainError::Repository(e.to_string()))?;

        Ok(rows.into_iter().map(Into::into).collect())
    }
}
