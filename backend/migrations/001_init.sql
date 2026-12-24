-- Esquema inicial para persistencia de vueltas en PostgreSQL.
-- La restricción CHECK (lap_ms >= 40000) actúa como segunda línea de defensa
-- (defensa en profundidad) en la base de datos; la regla de negocio primaria
-- vive en la capa business/ (RaceService).

CREATE TABLE IF NOT EXISTS laps (
    id UUID PRIMARY KEY,
    track_id TEXT NOT NULL,
    driver_id TEXT NOT NULL,
    driver_name TEXT NOT NULL,
    lap_ms BIGINT NOT NULL CHECK (lap_ms >= 40000),
    recorded_at TIMESTAMPTZ NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Índice para acelerar sincronización incremental (GET /leaderboard?track_id=...&updated_after=...)
CREATE INDEX IF NOT EXISTS idx_laps_track_updated
    ON laps (track_id, updated_at);

-- Índice para acelerar agrupación de mejor tiempo por piloto en cada circuito
CREATE INDEX IF NOT EXISTS idx_laps_track_driver
    ON laps (track_id, driver_id);
