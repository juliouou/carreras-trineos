//! Rutas HTTP de Axum conectadas únicamente con `RaceService`.

use axum::{
    extract::{Query, State},
    http::StatusCode,
    response::{IntoResponse, Response},
    routing::{get, post},
    Json, Router,
};
use serde_json::json;
use tower_http::cors::{Any, CorsLayer};
use tower_http::trace::TraceLayer;

use crate::business::{DomainError, RaceService, RegisterLapOutcome};
use crate::presentation::dto::{
    BatchSyncRequest, CreateLapRequest, CreateLapResponse, ErrorResponse, LeaderboardQuery,
};

/// Estado compartido inyectado por Axum (contiene solo el servicio de negocio).
#[derive(Clone)]
pub struct AppState {
    pub race_service: RaceService,
}

/// Construye el `Router` HTTP con CORS habilitado para pruebas desde Flutter Web/Móvil.
pub fn create_router(race_service: RaceService) -> Router {
    let state = AppState { race_service };

    let cors = CorsLayer::new()
        .allow_origin(Any)
        .allow_methods(Any)
        .allow_headers(Any);

    Router::new()
        .route("/health", get(health_check))
        .route("/laps", post(post_lap))
        .route("/sync/batch", post(post_sync_batch))
        .route("/leaderboard", get(get_leaderboard))
        .layer(cors)
        .layer(TraceLayer::new_for_http())
        .with_state(state)
}

async fn health_check() -> impl IntoResponse {
    (
        StatusCode::OK,
        Json(json!({
            "status": "ok",
            "service": "carreras-trineos-backend",
            "architecture": "3-layer (presentation / business / persistence)"
        })),
    )
}

/// POST /laps — Registra una vuelta de forma idempotente por `id` (UUID).
/// - 201 Created: vuelta nueva persistida.
/// - 200 OK: vuelta ya existía (`duplicate: true`), no se crea duplicado.
/// - 422 Unprocessable Entity: viola invariantes de negocio (`lap_ms < 40000`).
async fn post_lap(
    State(state): State<AppState>,
    Json(payload): Json<CreateLapRequest>,
) -> Response {
    match state.race_service.register_lap(payload.into()).await {
        Ok(RegisterLapOutcome::Created(lap)) => (
            StatusCode::CREATED,
            Json(CreateLapResponse {
                lap,
                duplicate: false,
                message: "Vuelta registrada correctamente.".to_string(),
            }),
        )
            .into_response(),
        Ok(RegisterLapOutcome::AlreadyExists(lap)) => (
            StatusCode::OK,
            Json(CreateLapResponse {
                lap,
                duplicate: true,
                message: "UUID ya existente: operación idempotente sin duplicados.".to_string(),
            }),
        )
            .into_response(),
        Err(err) => domain_error_to_response(err),
    }
}

/// POST /sync/batch — Recibe un lote de vueltas pendientes desde la app móvil offline-first.
async fn post_sync_batch(
    State(state): State<AppState>,
    Json(payload): Json<BatchSyncRequest>,
) -> Response {
    let laps = payload.laps.into_iter().map(Into::into).collect();
    match state.race_service.sync_batch(laps).await {
        Ok(result) => (StatusCode::OK, Json(result)).into_response(),
        Err(err) => domain_error_to_response(err),
    }
}

/// GET /leaderboard?track_id=...&updated_after=...
async fn get_leaderboard(
    State(state): State<AppState>,
    Query(query): Query<LeaderboardQuery>,
) -> Response {
    match state
        .race_service
        .get_leaderboard(&query.track_id, query.updated_after)
        .await
    {
        Ok(result) => (StatusCode::OK, Json(result)).into_response(),
        Err(err) => domain_error_to_response(err),
    }
}

/// Mapeo centralizado de errores de dominio a códigos HTTP.
fn domain_error_to_response(err: DomainError) -> Response {
    let (status, code) = match &err {
        DomainError::InvalidLapTime { .. } => (StatusCode::UNPROCESSABLE_ENTITY, "INVALID_LAP_TIME"),
        DomainError::Validation(_) => (StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_ERROR"),
        DomainError::Repository(_) => (StatusCode::INTERNAL_SERVER_ERROR, "REPOSITORY_ERROR"),
    };

    (
        status,
        Json(ErrorResponse {
            error: err.to_string(),
            code: code.to_string(),
        }),
    )
        .into_response()
}
