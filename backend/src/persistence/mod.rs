//! Capa de Persistencia (Persistence / Data Access Layer).
//!
//! ¿Por qué vive aquí `sqlx` y las consultas SQL?
//! Porque son detalles de infraestructura específicos de PostgreSQL. La capa de negocio
//! nunca ejecuta SQL ni conoce columnas o `PgPool`.

pub mod pg_repository;

pub use pg_repository::PgRaceRepository;
