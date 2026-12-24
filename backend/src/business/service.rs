//! Servicio principal de dominio: `RaceService`.
//!
//! ¿Por qué estas reglas viven aquí?
//! - Validación de invariantes (`lap_ms >= 40_000`, campos obligatorios no vacíos).
//! - Idempotencia por UUID delegada atómicamente al contrato `RaceRepository`.
//! - Cálculo de posiciones, mejor vuelta y puntos estilo F1 (25, 18, 15, 12, 10, 8, 6, 4, 2, 1).
//! - Sincronización por lotes resiliente: si una vuelta es inválida en un batch offline,
//!   se reporta en `rejected` sin hacer perder las demás vueltas válidas del usuario.
//!
//! Ninguna de estas reglas depende de `axum` ni de `sqlx`.

use std::collections::HashMap;
use std::sync::Arc;

use chrono::{DateTime, Utc};

use crate::business::models::{
    BatchSyncResult, DomainError, LapRecord, LeaderboardEntry, LeaderboardResult, NewLap,
    RegisterLapOutcome, RejectedLap, F1_POINTS, MIN_VALID_LAP_MS,
};
use crate::business::repository::RaceRepository;

/// Orquesta los casos de uso del dominio de Carreras de Trineos.
#[derive(Clone)]
pub struct RaceService {
    repo: Arc<dyn RaceRepository>,
}

impl RaceService {
    pub fn new(repo: Arc<dyn RaceRepository>) -> Self {
        Self { repo }
    }

    /// Calcula los puntos estilo F1 para una posición 1-indexada (1..=N).
    pub fn points_for_position(position: usize) -> u32 {
        if position == 0 {
            return 0;
        }
        F1_POINTS.get(position - 1).copied().unwrap_or(0)
    }

    /// Registra una vuelta individual validando invariantes e idempotencia por UUID.
    pub async fn register_lap(&self, new_lap: NewLap) -> Result<RegisterLapOutcome, DomainError> {
        let track_id = new_lap.track_id.trim();
        let driver_id = new_lap.driver_id.trim();
        let driver_name = new_lap.driver_name.trim();

        if track_id.is_empty() {
            return Err(DomainError::Validation(
                "El campo track_id no puede estar vacío.".to_string(),
            ));
        }
        if driver_id.is_empty() {
            return Err(DomainError::Validation(
                "El campo driver_id no puede estar vacío.".to_string(),
            ));
        }
        if driver_name.is_empty() {
            return Err(DomainError::Validation(
                "El campo driver_name no puede estar vacío.".to_string(),
            ));
        }

        // Invariante crítica de negocio: evita trampas y tiempos corruptos.
        if new_lap.lap_ms < MIN_VALID_LAP_MS {
            return Err(DomainError::InvalidLapTime {
                lap_ms: new_lap.lap_ms,
                min_ms: MIN_VALID_LAP_MS,
            });
        }

        let now = Utc::now();
        let record = LapRecord {
            id: new_lap.id,
            track_id: track_id.to_string(),
            driver_id: driver_id.to_string(),
            driver_name: driver_name.to_string(),
            lap_ms: new_lap.lap_ms,
            recorded_at: new_lap.recorded_at.unwrap_or(now),
            updated_at: now,
        };

        let (persisted, created) = self.repo.insert_lap_idempotent(record).await?;
        if created {
            Ok(RegisterLapOutcome::Created(persisted))
        } else {
            Ok(RegisterLapOutcome::AlreadyExists(persisted))
        }
    }

    /// Sincroniza un lote de vueltas capturadas en modo avión/offline.
    ///
    /// A propósito procesa cada vuelta por separado: una vuelta inválida o corrupta
    /// (por ejemplo < 40,000 ms) NO aborta el resto de las vueltas válidas del lote.
    pub async fn sync_batch(&self, laps: Vec<NewLap>) -> Result<BatchSyncResult, DomainError> {
        let mut accepted = Vec::new();
        let mut duplicates = Vec::new();
        let mut rejected = Vec::new();

        for lap in laps {
            let lap_id = lap.id;
            match self.register_lap(lap).await {
                Ok(RegisterLapOutcome::Created(record)) => accepted.push(record),
                Ok(RegisterLapOutcome::AlreadyExists(record)) => duplicates.push(record),
                Err(err @ DomainError::InvalidLapTime { .. })
                | Err(err @ DomainError::Validation(_)) => {
                    rejected.push(RejectedLap {
                        id: lap_id,
                        reason: err.to_string(),
                    });
                }
                Err(err @ DomainError::Repository(_)) => return Err(err),
            }
        }

        Ok(BatchSyncResult {
            accepted,
            duplicates,
            rejected,
            server_time: Utc::now(),
        })
    }

    /// Construye el leaderboard de un circuito ordenado por mejor tiempo ascendente
    /// y asigna puntos estilo Fórmula 1 (25, 18, 15, 12, 10, 8, 6, 4, 2, 1).
    ///
    /// Nota sobre `updated_after`:
    /// Primero se calculan las posiciones y puntos sobre TODAS las vueltas del circuito
    /// (de lo contrario un piloto aislado recibiría 25 puntos incorrectamente), y luego
    /// se filtran las filas modificadas después de `updated_after` para sync incremental.
    pub async fn get_leaderboard(
        &self,
        track_id: &str,
        updated_after: Option<DateTime<Utc>>,
    ) -> Result<LeaderboardResult, DomainError> {
        let track_id = track_id.trim();
        if track_id.is_empty() {
            return Err(DomainError::Validation(
                "El parámetro track_id es obligatorio.".to_string(),
            ));
        }

        let laps = self.repo.list_laps_by_track(track_id).await?;

        // Agregación por piloto: mejor tiempo, número de vueltas y última actualización.
        struct DriverAgg {
            driver_id: String,
            driver_name: String,
            best_lap_ms: i64,
            best_recorded_at: DateTime<Utc>,
            laps_count: u32,
            updated_at: DateTime<Utc>,
        }

        let mut by_driver: HashMap<String, DriverAgg> = HashMap::new();
        for lap in laps {
            by_driver
                .entry(lap.driver_id.clone())
                .and_modify(|agg| {
                    agg.laps_count += 1;
                    if lap.updated_at > agg.updated_at {
                        agg.updated_at = lap.updated_at;
                        agg.driver_name = lap.driver_name.clone();
                    }
                    if lap.lap_ms < agg.best_lap_ms
                        || (lap.lap_ms == agg.best_lap_ms && lap.recorded_at < agg.best_recorded_at)
                    {
                        agg.best_lap_ms = lap.lap_ms;
                        agg.best_recorded_at = lap.recorded_at;
                    }
                })
                .or_insert_with(|| DriverAgg {
                    driver_id: lap.driver_id,
                    driver_name: lap.driver_name,
                    best_lap_ms: lap.lap_ms,
                    best_recorded_at: lap.recorded_at,
                    laps_count: 1,
                    updated_at: lap.updated_at,
                });
        }

        let mut sorted: Vec<DriverAgg> = by_driver.into_values().collect();
        sorted.sort_by(|a, b| {
            a.best_lap_ms
                .cmp(&b.best_lap_ms)
                .then_with(|| a.best_recorded_at.cmp(&b.best_recorded_at))
                .then_with(|| a.driver_id.cmp(&b.driver_id))
        });

        let entries: Vec<LeaderboardEntry> = sorted
            .into_iter()
            .enumerate()
            .map(|(idx, agg)| {
                let position = (idx + 1) as u32;
                LeaderboardEntry {
                    position,
                    driver_id: agg.driver_id,
                    driver_name: agg.driver_name,
                    best_lap_ms: agg.best_lap_ms,
                    points: Self::points_for_position(idx + 1),
                    laps_count: agg.laps_count,
                    updated_at: agg.updated_at,
                }
            })
            .filter(|entry| match updated_after {
                Some(cursor) => entry.updated_at > cursor,
                None => true,
            })
            .collect();

        Ok(LeaderboardResult {
            track_id: track_id.to_string(),
            server_time: Utc::now(),
            entries,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use async_trait::async_trait;
    use tokio::sync::RwLock;
    use uuid::Uuid;

    /// Repositorio en memoria exclusivo para pruebas unitarias de la capa `business/`.
    /// Permite ejecutar `cargo test` sin levantar PostgreSQL ni Docker.
    #[derive(Default)]
    struct InMemoryRaceRepository {
        laps: RwLock<HashMap<Uuid, LapRecord>>,
    }

    #[async_trait]
    impl RaceRepository for InMemoryRaceRepository {
        async fn insert_lap_idempotent(
            &self,
            lap: LapRecord,
        ) -> Result<(LapRecord, bool), DomainError> {
            let mut store = self.laps.write().await;
            if let Some(existing) = store.get(&lap.id) {
                return Ok((existing.clone(), false));
            }
            store.insert(lap.id, lap.clone());
            Ok((lap, true))
        }

        async fn list_laps_by_track(&self, track_id: &str) -> Result<Vec<LapRecord>, DomainError> {
            let store = self.laps.read().await;
            Ok(store
                .values()
                .filter(|lap| lap.track_id == track_id)
                .cloned()
                .collect())
        }
    }

    fn make_service() -> (RaceService, Arc<InMemoryRaceRepository>) {
        let repo = Arc::new(InMemoryRaceRepository::default());
        (RaceService::new(repo.clone()), repo)
    }

    #[tokio::test]
    async fn registers_valid_lap_successfully() {
        let (service, _) = make_service();
        let lap_id = Uuid::new_v4();
        let outcome = service
            .register_lap(NewLap {
                id: lap_id,
                track_id: "alpine-loop".into(),
                driver_id: "max-frost".into(),
                driver_name: "Max Frost".into(),
                lap_ms: 45_320,
                recorded_at: Some(Utc::now()),
            })
            .await
            .expect("la vuelta válida debe guardarse");

        match outcome {
            RegisterLapOutcome::Created(record) => {
                assert_eq!(record.id, lap_id);
                assert_eq!(record.lap_ms, 45_320);
            }
            other => panic!("se esperaba Created, se obtuvo {other:?}"),
        }
    }

    #[tokio::test]
    async fn rejects_lap_below_minimum_valid_time() {
        let (service, _) = make_service();

        for invalid_ms in [0_i64, 12_500, 39_999] {
            let err = service
                .register_lap(NewLap {
                    id: Uuid::new_v4(),
                    track_id: "alpine-loop".into(),
                    driver_id: "max-frost".into(),
                    driver_name: "Max Frost".into(),
                    lap_ms: invalid_ms,
                    recorded_at: None,
                })
                .await
                .expect_err("la vuelta menor a 40000 ms debe ser rechazada");

            assert!(matches!(
                err,
                DomainError::InvalidLapTime {
                    lap_ms,
                    min_ms: MIN_VALID_LAP_MS
                } if lap_ms == invalid_ms
            ));
        }
    }

    #[tokio::test]
    async fn enforces_idempotency_by_uuid() {
        let (service, repo) = make_service();
        let same_uuid = Uuid::new_v4();

        let first = service
            .register_lap(NewLap {
                id: same_uuid,
                track_id: "glacier-drift".into(),
                driver_id: "luna-glaciar".into(),
                driver_name: "Luna Glaciar".into(),
                lap_ms: 44_100,
                recorded_at: None,
            })
            .await
            .unwrap();

        // Reenvío exacto del mismo UUID con otro tiempo: no debe duplicar ni sobrescribir.
        let second = service
            .register_lap(NewLap {
                id: same_uuid,
                track_id: "glacier-drift".into(),
                driver_id: "luna-glaciar".into(),
                driver_name: "Luna Glaciar".into(),
                lap_ms: 48_900,
                recorded_at: None,
            })
            .await
            .unwrap();

        assert!(matches!(first, RegisterLapOutcome::Created(_)));
        match second {
            RegisterLapOutcome::AlreadyExists(existing) => {
                assert_eq!(existing.id, same_uuid);
                assert_eq!(existing.lap_ms, 44_100);
            }
            other => panic!("se esperaba AlreadyExists, se obtuvo {other:?}"),
        }

        let stored = repo.list_laps_by_track("glacier-drift").await.unwrap();
        assert_eq!(stored.len(), 1);
    }

    #[tokio::test]
    async fn computes_leaderboard_sorted_with_f1_points_for_six_drivers() {
        let (service, _) = make_service();
        let times = [
            ("d1", "Max Frost", 46_000),
            ("d2", "Luna Glaciar", 42_500),
            ("d3", "Tito Piñón", 44_100),
            ("d4", "Kira Aurora", 43_200),
            ("d5", "Bruno Yeti", 49_000),
            ("d6", "Sofi Cometa", 45_000),
            // Segunda vuelta más lenta para d2: el leaderboard debe conservar su mejor vuelta (42_500)
            ("d2", "Luna Glaciar", 48_000),
        ];

        for (id, name, ms) in times {
            service
                .register_lap(NewLap {
                    id: Uuid::new_v4(),
                    track_id: "aurora-ridge".into(),
                    driver_id: id.into(),
                    driver_name: name.into(),
                    lap_ms: ms,
                    recorded_at: None,
                })
                .await
                .unwrap();
        }

        let lb = service
            .get_leaderboard("aurora-ridge", None)
            .await
            .unwrap();

        assert_eq!(lb.entries.len(), 6);
        let expected_order = [
            ("d2", 42_500, 25_u32, 2_u32),
            ("d4", 43_200, 18, 1),
            ("d3", 44_100, 15, 1),
            ("d6", 45_000, 12, 1),
            ("d1", 46_000, 10, 1),
            ("d5", 49_000, 8, 1),
        ];

        for (idx, (driver_id, best_ms, points, count)) in expected_order.iter().enumerate() {
            let entry = &lb.entries[idx];
            assert_eq!(entry.position, (idx + 1) as u32);
            assert_eq!(entry.driver_id, *driver_id);
            assert_eq!(entry.best_lap_ms, *best_ms);
            assert_eq!(entry.points, *points);
            assert_eq!(entry.laps_count, *count);
        }
    }

    #[tokio::test]
    async fn sync_batch_separates_accepted_duplicates_and_rejected() {
        let (service, _) = make_service();
        let existing_id = Uuid::new_v4();
        let valid_new_id = Uuid::new_v4();
        let invalid_id = Uuid::new_v4();

        service
            .register_lap(NewLap {
                id: existing_id,
                track_id: "pine-canyon".into(),
                driver_id: "d1".into(),
                driver_name: "Max Frost".into(),
                lap_ms: 43_000,
                recorded_at: None,
            })
            .await
            .unwrap();

        let result = service
            .sync_batch(vec![
                NewLap {
                    id: existing_id,
                    track_id: "pine-canyon".into(),
                    driver_id: "d1".into(),
                    driver_name: "Max Frost".into(),
                    lap_ms: 43_000,
                    recorded_at: None,
                },
                NewLap {
                    id: valid_new_id,
                    track_id: "pine-canyon".into(),
                    driver_id: "d2".into(),
                    driver_name: "Luna Glaciar".into(),
                    lap_ms: 44_500,
                    recorded_at: None,
                },
                NewLap {
                    id: invalid_id,
                    track_id: "pine-canyon".into(),
                    driver_id: "d3".into(),
                    driver_name: "Tito Piñón".into(),
                    lap_ms: 19_999,
                    recorded_at: None,
                },
            ])
            .await
            .unwrap();

        assert_eq!(result.accepted.len(), 1);
        assert_eq!(result.accepted[0].id, valid_new_id);
        assert_eq!(result.duplicates.len(), 1);
        assert_eq!(result.duplicates[0].id, existing_id);
        assert_eq!(result.rejected.len(), 1);
        assert_eq!(result.rejected[0].id, invalid_id);
    }

    #[tokio::test]
    async fn leaderboard_filters_by_updated_after_preserving_positions() {
        let (service, repo) = make_service();
        let t1 = DateTime::parse_from_rfc3339("2026-12-23T10:00:00Z")
            .unwrap()
            .with_timezone(&Utc);
        let cursor = DateTime::parse_from_rfc3339("2026-12-23T10:05:00Z")
            .unwrap()
            .with_timezone(&Utc);
        let t2 = DateTime::parse_from_rfc3339("2026-12-23T10:10:00Z")
            .unwrap()
            .with_timezone(&Utc);

        repo.insert_lap_idempotent(LapRecord {
            id: Uuid::new_v4(),
            track_id: "frost-volcano".into(),
            driver_id: "d1".into(),
            driver_name: "Max Frost".into(),
            lap_ms: 41_000,
            recorded_at: t1,
            updated_at: t1,
        })
        .await
        .unwrap();

        repo.insert_lap_idempotent(LapRecord {
            id: Uuid::new_v4(),
            track_id: "frost-volcano".into(),
            driver_id: "d2".into(),
            driver_name: "Luna Glaciar".into(),
            lap_ms: 43_000,
            recorded_at: t2,
            updated_at: t2,
        })
        .await
        .unwrap();

        let delta = service
            .get_leaderboard("frost-volcano", Some(cursor))
            .await
            .unwrap();

        assert_eq!(delta.entries.len(), 1);
        assert_eq!(delta.entries[0].driver_id, "d2");
        // Aunque solo se devuelve d2 por el cursor, mantiene posición 2 y 18 pts reales.
        assert_eq!(delta.entries[0].position, 2);
        assert_eq!(delta.entries[0].points, 18);
    }
}
