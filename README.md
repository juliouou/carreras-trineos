# Carreras de Trineos — Taller #4 (3 Capas en Rust + Flutter Offline-First + Blender 3D + App Store Compliance)

Sistema de telemetría, cronometraje y clasificación estilo **Mario Kart** para competencias de trineos sobre hielo y nieve. Los jugadores conducen cualquiera de los **6 competidores** (construidos a partir de una misma malla 3D base diseñada en Blender) en **5 circuitos** distintos, registran vueltas incluso en **Modo Avión** dentro de **SQLite local** y sincronizan de forma idempotente hacia un backend **Rust en arquitectura estricta de 3 capas** respaldado por **PostgreSQL 16**.

![Diorama 3D en Blender 5.3](blender/renders/diorama_blender.png)

*Render oficial generado en vivo desde [blender/carreras_trineos_diorama.blend](blender/carreras_trineos_diorama.blend) con el servidor MCP oficial de Blender Lab (`EEVEE`, 1280×720) aplicando el pipeline de `arjun988/blender-skills` (`blender-director`, `lowpoly-style`, `vehicle-artist`, `genre-racing-sports`, `lighting`).*

---

## Stack Tecnológico

| Componente | Tecnología | Detalle |
| --- | --- | --- |
| **Backend API** | Rust (`axum` 0.7, `serde`, `serde_json`, `sqlx` 0.8, `uuid` v4, `chrono`) | Arquitectura estricta de 3 capas (`presentation/`, `business/`, `persistence/`), soporte async con `tokio`, `async-trait`, `thiserror`, `tower-http` (CORS/trace), `tracing` y `dotenvy`. |
| **Base de datos** | PostgreSQL 16 (`postgres:16-alpine`) | Orquestada con Docker Compose; migración SQL con restricción `CHECK (lap_ms >= 40000)` e índices para consultas incrementales. |
| **App Móvil / Web** | Flutter + `sqflite` / `sqflite_common_ffi_web` | Enfoque **Offline-First**: SQLite nativo en Android/iOS y WebAssembly + IndexedDB en Chrome. Motor 3D local con joystick virtual y soporte `WASD` / flechas. |
| **Pipeline 3D** | Blender `5.3.1` (`bpy` headless) | Script procedural `blender/generate_sleds.py` que genera el `.blend`, el `.obj`/`.mtl` local y 6 variantes `.glb`. |
| **Cumplimiento** | `mjmirza/app-store-compliance` | Auditoría estática de `mobile/`, validación de `PrivacyInfo.xcprivacy` y configuración segura de red Android (`network_security_config.xml`). |

---

## Estructura de Carpetas

```text
carreras-trineos/
├── .gitignore
├── docker-compose.yml              # PostgreSQL 16 + Backend Rust (puerto 8080)
├── README.md                       # Documentación principal del proyecto
├── arquitectura.md                 # Diseño técnico, capas, flujos y ER
├── GUION_DEMO.md                   # Guion de demostración en clase (2–3 min)
├── COMPLIANCE_REPORT.md            # Reporte de validación app-store-compliance
├── backend/
│   ├── Cargo.toml
│   ├── Cargo.lock
│   ├── Dockerfile                  # Build multi-stage (rust:1-bookworm -> debian:bookworm-slim)
│   ├── migrations/
│   │   └── 001_init.sql            # Tabla laps, CHECK (lap_ms >= 40000) e índices
│   └── src/
│       ├── lib.rs
│       ├── main.rs                 # Bootstrap de pool SQLx, migraciones y servidor Axum
│       ├── presentation/           # HTTP / JSON (Axum + Serde)
│       │   ├── mod.rs
│       │   ├── dto.rs
│       │   └── routes.rs
│       ├── business/               # Dominio puro (SIN axum ni sqlx) + tests unitarios
│       │   ├── mod.rs
│       │   ├── models.rs
│       │   ├── repository.rs       # Puerto trait RaceRepository
│       │   └── service.rs          # RaceService + InMemoryRaceRepository (cargo test)
│       └── persistence/            # Implementación PostgreSQL (sqlx)
│           ├── mod.rs
│           └── pg_repository.rs
├── blender/
│   ├── generate_sleds.py           # Generador procedural headless en bpy
│   └── trineo_base.blend           # Escena maestra en Blender
└── mobile/
    ├── android/
    │   └── app/src/main/res/xml/
    │       └── network_security_config.xml
    ├── ios/
    │   └── Runner/
    │       └── PrivacyInfo.xcprivacy
    ├── assets/
    │   └── models/
    │       ├── trineo_base.obj     # Malla triangulada con grupos usemtl
    │       ├── trineo_base.mtl
    │       ├── trineo_base.glb
    │       ├── sled_01_frosty.glb
    │       ├── sled_02_blaze.glb
    │       ├── sled_03_mint.glb
    │       ├── sled_04_aurora.glb
    │       ├── sled_05_cobalt.glb
    │       └── sled_06_solar.glb
    ├── lib/
    │   ├── app.dart
    │   ├── data/
    │   │   ├── local_db.dart       # Persistencia SQLite (sqflite / sqflite_common_ffi_web)
    │   │   └── sync_service.dart   # Push batch + Pull incremental + test idempotencia
    │   ├── engine3d/
    │   │   ├── mesh_renderer_3d.dart
    │   │   ├── obj_parser.dart
    │   │   └── race_physics.dart
    │   ├── models/
    │   │   ├── lap.dart
    │   │   ├── racer.dart
    │   │   └── track.dart
    │   ├── screens/
    │   │   ├── home_shell.dart
    │   │   ├── race_screen.dart
    │   │   └── leaderboard_screen.dart
    │   └── widgets/
    │       ├── compliance_sheet.dart
    │       ├── sled_preview_3d.dart
    │       └── virtual_joystick.dart
    └── test/
        └── offline_logic_test.dart
```

---

## Arquitectura Resumen (3 Capas + Offline-First)

```mermaid
flowchart TB
    subgraph Client["App Flutter (Offline-First)"]
        RACE["Carrera 3D + Joystick / WASD"]
        LB["Leaderboard Local (Puntos F1)"]
        DB_LOCAL[("SQLite Local (sqflite / ffi_web)")]
        SYNC["SyncService (Push + Pull)"]
        ASSETS["Assets 3D locales (trineo_base.obj / sled_01..06.glb)"]
        ASSETS --> RACE
        RACE --> DB_LOCAL
        LB --> DB_LOCAL
        SYNC --> DB_LOCAL
    end

    subgraph Backend["Backend Rust (Docker Compose)"]
        subgraph Pres["Presentación (src/presentation/)"]
            API["Axum Router: GET /health, POST /laps, POST /sync/batch, GET /leaderboard"]
        end
        subgraph Biz["Negocio Puro (src/business/)"]
            SVC["RaceService (lap_ms >= 40000, UUID idempotente, puntos F1)"]
            PORT["trait RaceRepository"]
            SVC --> PORT
        end
        subgraph Pers["Persistencia (src/persistence/)"]
            PG["PgRaceRepository (sqlx)"]
        end
        MEM["InMemoryRaceRepository (cargo test sin DB)"]
    end

    DB_PG[("PostgreSQL 16 (tabla laps)")]

    SYNC -->|"HTTP / JSON"| API
    API --> SVC
    PG -.->|"implementa"| PORT
    MEM -.->|"implementa"| PORT
    PG --> DB_PG
```

---

## Comandos de Ejecución

### 1. Pruebas unitarias del backend (`cargo test` sin PostgreSQL)

Las pruebas de `business/` usan `InMemoryRaceRepository`, por lo que corren en contenedor sin levantar PostgreSQL:

```powershell
docker run --rm -v "D:\Proyectos\carreras-trineos\backend:/app" -v "carreras_cargo_cache:/usr/local/cargo/registry" -w /app rust:1-bookworm cargo test
```

### 2. Levantar Backend Rust + PostgreSQL 16 con Docker Compose

```powershell
docker compose up -d --build
```

Comprobación rápida de salud:

```powershell
curl.exe http://localhost:8080/health
```

> El backend escucha en `http://localhost:8080` y PostgreSQL en `localhost:5432` (credenciales de laboratorio definidas en [docker-compose.yml](docker-compose.yml)).

### 3. Regenerar los modelos 3D en Blender (modo headless)

```powershell
blender --background --python blender/generate_sleds.py
```

Especificaciones de la malla base generada (`TrineoCarreras` en Blender `5.3.1`):
- **Geometría triangulada**: **212 vértices**, **328 triángulos**.
- **5 materiales (`usemtl`)**: `chassis`, `runners`, `suit`, `helmet`, `accent`.
- **Salidas generadas**: `blender/trineo_base.blend`, `mobile/assets/models/trineo_base.obj`, `mobile/assets/models/trineo_base.mtl`, `mobile/assets/models/trineo_base.glb` y las 6 variantes `sled_01_frosty.glb` … `sled_06_solar.glb`.

### 4. Ejecutar, probar y compilar la app Flutter (Web / Chrome)

Ejecutar en Chrome:

```powershell
cd mobile && D:\flutter\bin\flutter.bat run -d chrome
```

*(En Windows PowerShell 5.1, ejecuta `cd mobile; D:\flutter\bin\flutter.bat run -d chrome`.)*

Ejecutar pruebas unitarias y generar el build web de producción:

```powershell
cd mobile; D:\flutter\bin\flutter.bat test
cd mobile; D:\flutter\bin\flutter.bat build web --release
```

### 5. Validación de cumplimiento (`mjmirza/app-store-compliance`)

La verificación se ejecuta con los scripts oficiales de `mjmirza/app-store-compliance`:
- `app-store-compliance-guard.sh` sobre el directorio `mobile/`.
- `validate-privacy-manifest.py` sobre `mobile/ios/Runner/PrivacyInfo.xcprivacy` (verifica `NSPrivacyTracking = false` y la razón de API `C617.1` para `NSPrivacyAccessedAPICategoryFileTimestamp`).
- Revisión de `mobile/android/app/src/main/res/xml/network_security_config.xml` (`cleartextTrafficPermitted="false"` por defecto, habilitando HTTP local solo hacia `localhost`, `127.0.0.1` y `10.0.2.2`).

El detalle completo de los resultados se encuentra en [COMPLIANCE_REPORT.md](COMPLIANCE_REPORT.md).

---

## Documentación de Endpoints

Base URL local: `http://localhost:8080` (en emulador Android la app usa automáticamente `http://10.0.2.2:8080`).

### 1. `GET /health`

Verifica que el servicio esté activo.

- **Código HTTP**: `200 OK`

```json
{
  "status": "ok",
  "service": "carreras-trineos-backend",
  "architecture": "3-layer (presentation / business / persistence)"
}
```

### 2. `POST /laps`

Registra una vuelta individual de forma idempotente usando el `id` (UUID v4) generado por el cliente.

**Request body:**

```json
{
  "id": "550e8400-e29b-41d4-a716-446655440000",
  "track_id": "alpine-loop",
  "driver_id": "max-frost",
  "driver_name": "Max Frost",
  "lap_ms": 45320,
  "recorded_at": "2026-12-23T18:30:00Z"
}
```

- **`201 Created`** (vuelta nueva persistida):

```json
{
  "lap": {
    "id": "550e8400-e29b-41d4-a716-446655440000",
    "track_id": "alpine-loop",
    "driver_id": "max-frost",
    "driver_name": "Max Frost",
    "lap_ms": 45320,
    "recorded_at": "2026-12-23T18:30:00Z",
    "updated_at": "2026-12-23T18:30:05Z"
  },
  "duplicate": false,
  "message": "Vuelta registrada correctamente."
}
```

- **`200 OK`** (mismo UUID reenviado — idempotencia comprobada, no se duplica):

```json
{
  "lap": {
    "id": "550e8400-e29b-41d4-a716-446655440000",
    "track_id": "alpine-loop",
    "driver_id": "max-frost",
    "driver_name": "Max Frost",
    "lap_ms": 45320,
    "recorded_at": "2026-12-23T18:30:00Z",
    "updated_at": "2026-12-23T18:30:05Z"
  },
  "duplicate": true,
  "message": "UUID ya existente: operación idempotente sin duplicados."
}
```

- **`422 Unprocessable Entity`** (tiempo `< 40000 ms` o campos obligatorios vacíos):

```json
{
  "error": "Tiempo de vuelta inválido (18500 ms). El mínimo permitido es 40000 ms para evitar trampas o corrupción.",
  "code": "INVALID_LAP_TIME"
}
```

*(Para campos vacíos como `track_id`, `driver_id` o `driver_name`, el campo `code` es `"VALIDATION_ERROR"` con HTTP `422`.)*

### 3. `POST /sync/batch`

Recibe un lote de vueltas pendientes generadas en modo avión. Es **tolerante a fallos parciales**: cada vuelta inválida se reporta en `rejected` sin descartar las vueltas válidas del mismo lote.

**Request body:**

```json
{
  "laps": [
    {
      "id": "11111111-1111-4111-8111-111111111111",
      "track_id": "alpine-loop",
      "driver_id": "max-frost",
      "driver_name": "Max Frost",
      "lap_ms": 44250,
      "recorded_at": "2026-12-23T18:31:00Z"
    },
    {
      "id": "22222222-2222-4222-8222-222222222222",
      "track_id": "alpine-loop",
      "driver_id": "luna-glaciar",
      "driver_name": "Luna Glaciar",
      "lap_ms": 18500,
      "recorded_at": "2026-12-23T18:32:00Z"
    }
  ]
}
```

- **Código HTTP**: `200 OK`

```json
{
  "accepted": [
    {
      "id": "11111111-1111-4111-8111-111111111111",
      "track_id": "alpine-loop",
      "driver_id": "max-frost",
      "driver_name": "Max Frost",
      "lap_ms": 44250,
      "recorded_at": "2026-12-23T18:31:00Z",
      "updated_at": "2026-12-23T18:33:10Z"
    }
  ],
  "duplicates": [],
  "rejected": [
    {
      "id": "22222222-2222-4222-8222-222222222222",
      "reason": "Tiempo de vuelta inválido (18500 ms). El mínimo permitido es 40000 ms para evitar trampas o corrupción."
    }
  ],
  "server_time": "2026-12-23T18:33:10Z"
}
```

### 4. `GET /leaderboard?track_id=...&updated_after=...`

Devuelve la clasificación ordenada por mejor tiempo ascendente con puntuación estilo Fórmula 1 (`25, 18, 15, 12, 10, 8, 6, 4, 2, 1`). Las posiciones y puntos se calculan **sobre todas las vueltas del circuito antes de filtrar** por el cursor opcional `updated_after` (RFC 3339 UTC) para mantener resultados consistentes en sincronización incremental.

- **`200 OK`**:

```json
{
  "track_id": "alpine-loop",
  "server_time": "2026-12-23T18:34:00Z",
  "entries": [
    {
      "position": 1,
      "driver_id": "luna-glaciar",
      "driver_name": "Luna Glaciar",
      "best_lap_ms": 42500,
      "points": 25,
      "laps_count": 2,
      "updated_at": "2026-12-23T18:33:10Z"
    },
    {
      "position": 2,
      "driver_id": "max-frost",
      "driver_name": "Max Frost",
      "best_lap_ms": 44250,
      "points": 18,
      "laps_count": 1,
      "updated_at": "2026-12-23T18:33:10Z"
    }
  ]
}
```

- **`422 Unprocessable Entity`** (si `track_id` está vacío):

```json
{
  "error": "Error de validación de dominio: El parámetro track_id es obligatorio.",
  "code": "VALIDATION_ERROR"
}
```

---

## Circuitos y Competidores

### 5 Circuitos disponibles

| # | `track_id` | Nombre | Descripción | Ancho de pista |
| --- | --- | --- | --- | --- |
| 1 | `alpine-loop` | **Circuito Alpino** | Curvas amplias entre nieve fresca | `16.0` |
| 2 | `glacier-drift` | **Curvas del Glaciar** | Hielo cristalino y chicanes rápidas | `15.0` |
| 3 | `aurora-ridge` | **Cresta Aurora** | Pista nocturna bajo luces boreales | `15.5` |
| 4 | `pine-canyon` | **Cañón de Pinos** | Rectas veloces y bosque nevado | `16.5` |
| 5 | `frost-volcano` | **Cumbre Polar** | Desafío técnico al atardecer ártico | `14.5` |

### 6 Competidores (trineo base Blender `trineo_base.obj`)

| Dorsal | `driver_id` | Nombre | Apodo | Paleta principal | Archivo `.glb` |
| --- | --- | --- | --- | --- | --- |
| `#01` | `max-frost` | **Max Frost** | Rayo Escarlata | Rojo Escarlata / Blanco | `mobile/assets/models/sled_01_frosty.glb` |
| `#07` | `luna-glaciar` | **Luna Glaciar** | Viento Cobalto | Azul Cobalto / Cian | `mobile/assets/models/sled_02_blaze.glb` |
| `#14` | `tito-pinon` | **Tito Piñón** | Turbo Esmeralda | Verde Esmeralda / Amarillo | `mobile/assets/models/sled_03_mint.glb` |
| `#23` | `kira-aurora` | **Kira Aurora** | Pulso Boreal | Violeta Neón / Rosa | `mobile/assets/models/sled_04_aurora.glb` |
| `#44` | `bruno-yeti` | **Bruno Yeti** | Furia Ártica | Naranja Fuego / Grafito | `mobile/assets/models/sled_05_cobalt.glb` |
| `#99` | `sofi-cometa` | **Sofi Cometa** | Estrella Solar | Dorado Solar / Azul Marino | `mobile/assets/models/sled_06_solar.glb` |

---

## Documentación Relacionada

- [arquitectura.md](arquitectura.md) — Diseño detallado de 3 capas, diagramas Mermaid (flujo offline-first, ER y pipeline 3D) y justificación de cada regla de negocio.
- [GUION_DEMO.md](GUION_DEMO.md) — Guion paso a paso de demostración en clase (2–3 min).
- [COMPLIANCE_REPORT.md](COMPLIANCE_REPORT.md) — Reporte de auditoría y cumplimiento con `mjmirza/app-store-compliance`.
