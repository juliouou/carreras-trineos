//! Capa de Presentación (Presentation / HTTP Layer).
//!
//! ¿Por qué vive `axum` solo aquí?
//! Porque los códigos de estado HTTP (201, 200, 422, 500), query strings, CORS y JSON
//! pertenecen al protocolo de transporte, no a las reglas de carrera ni a la base de datos.

pub mod dto;
pub mod routes;

pub use routes::create_router;
