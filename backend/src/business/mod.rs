//! Capa de Lógica de Negocio (Business / Domain Layer).
//!
//! ¿Por qué existe esta separación estricta?
//! - Esta capa encapsula las reglas del juego (mínimo 40,000 ms, idempotencia por UUID,
//!   y tabla de puntuación estilo F1).
//! - NO importa `axum` (HTTP) ni `sqlx` (PostgreSQL). Así podemos cambiar el motor de
//!   base de datos o exponer gRPC/CLI sin tocar una sola línea de lógica de negocio,
//!   y ejecutar `cargo test` sin levantar PostgreSQL.

pub mod models;
pub mod repository;
pub mod service;

pub use models::{
    BatchSyncResult, DomainError, LapRecord, LeaderboardEntry, LeaderboardResult, NewLap,
    RegisterLapOutcome, RejectedLap, F1_POINTS, MIN_VALID_LAP_MS,
};
pub use repository::RaceRepository;
pub use service::RaceService;
