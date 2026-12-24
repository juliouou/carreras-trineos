//! Puerto (contrato) de persistencia definido en la capa de negocio.
//!
//! ¿Por qué el `trait RaceRepository` vive en `business/` y NO en `persistence/`?
//! Por el Principio de Inversión de Dependencias (DIP): la capa de negocio declara
//! *qué* operaciones necesita sin saber *cómo* se guardan los datos. Así:
//! - `persistence::PgRaceRepository` depende de `business/` (no al revés).
//! - En `cargo test`, un `InMemoryRaceRepository` implementa este mismo trait en memoria.

use async_trait::async_trait;

use crate::business::models::{DomainError, LapRecord};

#[async_trait]
pub trait RaceRepository: Send + Sync {
    /// Inserta una vuelta de forma idempotente por `lap.id` (UUID).
    ///
    /// Retorna `(registro_persistido, created)`:
    /// - `created == true` si se creó una fila nueva.
    /// - `created == false` si el `id` ya existía (se devuelve la fila original sin duplicar).
    async fn insert_lap_idempotent(&self, lap: LapRecord) -> Result<(LapRecord, bool), DomainError>;

    /// Obtiene todas las vueltas válidas registradas para un circuito específico.
    async fn list_laps_by_track(&self, track_id: &str) -> Result<Vec<LapRecord>, DomainError>;
}
