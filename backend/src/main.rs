//! Punto de entrada del servidor (Composition Root).
//!
//! Aquí se ensamblan las 3 capas mediante inyección de dependencias manual:
//! `PgRaceRepository` (persistence) -> `RaceService` (business) -> `create_router` (presentation).

use std::env;
use std::net::SocketAddr;
use std::sync::Arc;

use carreras_backend::{
    business::RaceService, persistence::PgRaceRepository, presentation::create_router,
};
use sqlx::postgres::PgPoolOptions;
use tracing_subscriber::{layer::SubscriberExt, util::SubscriberInitExt};

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    dotenvy::dotenv().ok();

    tracing_subscriber::registry()
        .with(
            tracing_subscriber::EnvFilter::try_from_default_env()
                .unwrap_or_else(|_| "info,carreras_backend=debug".into()),
        )
        .with(tracing_subscriber::fmt::layer())
        .init();

    let database_url = env::var("DATABASE_URL").unwrap_or_else(|_| {
        "postgres://trineos:trineos_pass@127.0.0.1:5432/carreras_trineos".to_string()
    });
    let bind_addr: SocketAddr = env::var("BIND_ADDR")
        .unwrap_or_else(|_| "0.0.0.0:8080".to_string())
        .parse()?;

    tracing::info!("Conectando a PostgreSQL...");
    let pool = PgPoolOptions::new()
        .max_connections(10)
        .connect(&database_url)
        .await?;

    tracing::info!("Ejecutando migraciones embebidas...");
    sqlx::migrate!("./migrations").run(&pool).await?;

    // Ensamblaje de capas: persistence -> business -> presentation
    let repository = Arc::new(PgRaceRepository::new(pool));
    let race_service = RaceService::new(repository);
    let app = create_router(race_service);

    tracing::info!("Servidor Carreras de Trineos escuchando en http://{}", bind_addr);
    let listener = tokio::net::TcpListener::bind(bind_addr).await?;
    axum::serve(listener, app).await?;

    Ok(())
}
