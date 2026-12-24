//! Biblioteca raíz del backend de Carreras de Trineos.
//!
//! Organiza explícitamente la arquitectura en 3 capas:
//! - `business`: dominio puro, invariantes y puerto (`trait RaceRepository`).
//!   PROHIBIDO importar `axum` o `sqlx` en esta capa.
//! - `persistence`: adaptador PostgreSQL (`PgRaceRepository`) que implementa `RaceRepository`.
//! - `presentation`: capa HTTP (`axum`) que traduce DTOs JSON <-> modelos de dominio.

pub mod business;
pub mod persistence;
pub mod presentation;
