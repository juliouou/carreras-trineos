# Arquitectura del Proyecto — Carreras de Trineos (Taller #4)

Este documento explica el diseño técnico del sistema de telemetría y tiempos de carrera estilo Mario Kart construido con:
- **Backend**: Rust (`axum`, `serde`, `sqlx`, `uuid`, `chrono`) en **arquitectura estricta de 3 capas** + PostgreSQL 16 en Docker Compose.
- **Frontend móvil**: Flutter (`sqflite` en móvil y `sqflite_common_ffi_web` en Web) bajo enfoque **Offline-First** con motor 3D local y joystick virtual.
- **Pipeline 3D**: Blender (`bpy` headless) generando un trineo base y 6 variantes de competidores.
- **Cumplimiento de tiendas**: Validación con `mjmirza/app-store-compliance`.

---

## 1. Arquitectura de 3 Capas del Backend en Rust

El backend aplica **Separación de Responsabilidades** e **Inversión de Dependencias (DIP)**. La capa de negocio (`business/`) **no importa `axum` ni `sqlx`**.

```mermaid
flowchart TB
    subgraph Client["App Móvil Flutter (Offline-First)"]
        UI["Carrera 3D + Leaderboard"]
        SQLITE["SQLite Local (pending / synced / rejected)"]
        SYNC["SyncService (Push + Pull)"]
        UI --> SQLITE
        UI --> SYNC
        SYNC --> SQLITE
    end

    subgraph Backend["Backend Rust (Docker Compose)"]
        subgraph Pres["Capa de Presentación (src/presentation/)"]
            ROUTES["Axum Router: GET /health, POST /laps, POST /sync/batch, GET /leaderboard"]
            DTO["DTOs JSON (Serde) y mapeo HTTP"]
            ROUTES --> DTO
        end

        subgraph Biz["Capa de Negocio Pura (src/business/) - SIN axum ni sqlx"]
            SVC["RaceService"]
            RULES["Reglas: lap_ms >= 40000, UUID idempotente, puntos F1"]
            PORT["trait RaceRepository (Puerto)"]
            SVC --> RULES
            SVC --> PORT
        end

        subgraph Pers["Capa de Persistencia (src/persistence/)"]
            PG["PgRaceRepository (sqlx)"]
        end

        subgraph Tests["Pruebas Unitarias (cargo test sin DB)"]
            MEM["InMemoryRaceRepository"]
        end
    end

    DB[("PostgreSQL 16 (laps)")]

    SYNC -->|"HTTP / JSON"| ROUTES
    DTO --> SVC
    PG -.->|"implementa"| PORT
    MEM -.->|"implementa"| PORT
    PG --> DB
```

### ¿Por qué cada regla vive en su capa?

| Regla o responsabilidad | Capa donde vive | Justificación arquitectónica |
| --- | --- | --- |
| Rutas HTTP, query params, CORS, códigos `201/200/422/500` | `presentation/` | Pertenecen al protocolo de transporte HTTP. Si mañana se añade gRPC o WebSockets, la lógica de carrera no cambia. |
| Mínimo válido `lap_ms >= 40000` | `business/` (+ `CHECK` en DB) | Regla deportiva anti-trampa y anti-corrupción. En `business/` se prueba sin DB y protege todos los canales de entrada; el `CHECK` SQL actúa como defensa en profundidad. |
| Idempotencia por `id` UUID | `business/` + `persistence/` | `business/` define el contrato `insert_lap_idempotent` y los estados `Created` / `AlreadyExists`; `persistence/` garantiza atomicidad con `ON CONFLICT (id) DO NOTHING`. |
| Tabla de puntos F1 (`25, 18, 15, 12, 10, 8, 6, 4, 2, 1`) | `business/` | Cálculo puro de dominio. Se verifica con `InMemoryRaceRepository` sin depender de SQL ni HTTP. |
| `sync_batch` tolerante a fallos parciales | `business/` | Una vuelta inválida enviada desde modo avión no debe hacer perder las vueltas válidas del mismo lote. |
| Cálculo de posiciones antes de filtrar `updated_after` | `business/` | Evita un error clásico de sincronización incremental: si se filtrara antes de ordenar, un piloto aislado recibiría 25 puntos incorrectos. |
| Queries SQL, índices y mapeo `FromRow` | `persistence/` | Detalles específicos de PostgreSQL encapsulados tras `trait RaceRepository`. |

---

## 2. Flujo de Sincronización Offline-First

Toda vuelta se almacena primero en **SQLite local** con un UUID generado en el dispositivo y `sync_status = 'pending'`. La pantalla de **Leaderboard** lee siempre primero de SQLite.

```mermaid
sequenceDiagram
    actor U as Piloto
    participant App as Flutter (Carrera 3D)
    participant Local as SQLite Local
    participant Sync as SyncService
    participant API as Rust Backend (Axum)
    participant PG as PostgreSQL 16

    Note over U,Local: Fase 1 — Modo Avión (sin red)
    U->>App: Conduce con joystick y pulsa "Iniciar / Registrar vuelta"
    App->>Local: INSERT laps (uuid, lap_ms, sync_status='pending')
    U->>App: Abre pantalla Leaderboard
    App->>Local: SELECT laps por track_id (calcula ranking local)
    Local-->>App: Tabla visible al instante incluso sin Internet

    Note over U,PG: Fase 2 — Reconexión y Sincronización
    U->>App: Desactiva Modo Avión y pulsa "Sincronizar"
    App->>Sync: syncAll(track_id)
    Sync->>Local: SELECT * FROM laps WHERE sync_status='pending'
    Sync->>API: POST /sync/batch { laps: [...] }
    API->>PG: INSERT ... ON CONFLICT (id) DO NOTHING
    API-->>Sync: 200 OK { accepted, duplicates, rejected, server_time }
    Sync->>Local: UPDATE accepted/duplicates -> 'synced'
    Sync->>Local: UPDATE rejected -> 'rejected' + error_reason

    Note over Sync,PG: Fase 3 — Pull Incremental
    Sync->>API: GET /leaderboard?track_id=...&updated_after=cursor
    API->>PG: SELECT laps WHERE track_id = $1
    API-->>Sync: 200 OK { entries, server_time }
    Sync->>Local: UPSERT cache remota + guardar nuevo cursor updated_after
    App->>Local: Recargar Leaderboard local actualizado
```

---

## 3. Modelo de Datos (PostgreSQL y SQLite Local)

```mermaid
erDiagram
    PG_LAPS {
        uuid id PK "Generado por el movil (idempotencia)"
        text track_id "1 de los 5 circuitos"
        text driver_id "1 de los 6 competidores"
        text driver_name "Nombre visible del piloto"
        bigint lap_ms "CHECK (lap_ms >= 40000)"
        timestamptz recorded_at "Instante de la vuelta offline"
        timestamptz updated_at "Cursor para updated_after"
    }

    SQLITE_LAPS {
        text id PK "UUID v4 o clave de cache remota"
        text track_id "Identificador del circuito"
        text driver_id "Identificador del piloto"
        text driver_name "Nombre del piloto"
        integer lap_ms "Tiempo en milisegundos"
        text sync_status "pending | synced | rejected"
        text error_reason "Motivo si fue rechazada"
        text recorded_at "ISO-8601 UTC"
        text updated_at "ISO-8601 UTC"
        integer is_remote_cache "0 local / 1 snapshot remoto"
    }

    SQLITE_SYNC_META {
        text track_id PK "Circuito sincronizado"
        text last_updated_after "Ultimo server_time ISO-8601"
    }

    SQLITE_LAPS ||--o{ PG_LAPS : "POST /sync/batch"
    SQLITE_SYNC_META ||--o{ SQLITE_LAPS : "cursor pull incremental"
```

---

## 4. Pipeline 3D (Blender -> Assets Locales -> Motor 3D Flutter Offline)

Para garantizar que el motor 3D funcione **100% en Modo Avión** (sin CDNs ni descargas externas), toda la geometría generada en Blender se empaqueta dentro de `mobile/assets/models/`.

```mermaid
flowchart LR
    SCRIPT["blender/generate_sleds.py (bpy)"] --> BLENDER["Blender Headless"]
    BLENDER --> BLEND["blender/trineo_base.blend"]
    BLENDER --> OBJ["mobile/assets/models/trineo_base.obj (grupos usemtl)"]
    BLENDER --> GLB["mobile/assets/models/sled_01..06.glb (6 competidores)"]
    OBJ --> PARSER["SledMesh.parseObj()"]
    PARSER --> ENGINE["RaceScenePainter + RaceSimulation (3D Offline)"]
    JOY["VirtualJoystick + WASD"] --> ENGINE
    TRACKS["5 Circuitos Catmull-Rom"] --> ENGINE
    RACERS["6 Paletas de Piloto y Color"] --> ENGINE
    ENGINE --> SCREEN["Escena 3D 60 fps + Cronometro ms"]
```

---

## 5. Circuitos y Competidores

### 5 Circuitos implementados
1. `alpine-loop` — **Circuito Alpino** (nieve fresca, curvas amplias)
2. `glacier-drift` — **Curvas del Glaciar** (hielo cristalino, chicanes)
3. `aurora-ridge` — **Cresta Aurora** (pista nocturna boreal)
4. `pine-canyon` — **Cañón de Pinos** (rectas veloces en bosque nevado)
5. `frost-volcano` — **Cumbre Polar** (trazado técnico al atardecer ártico)

### 6 Competidores (misma geometría base Blender, pilotos y colores distintos)
1. `#01 Max Frost` — Rojo Escarlata / Blanco (`sled_01_frosty.glb`)
2. `#07 Luna Glaciar` — Azul Cobalto / Cian (`sled_02_blaze.glb`)
3. `#14 Tito Piñón` — Verde Esmeralda / Amarillo (`sled_03_mint.glb`)
4. `#23 Kira Aurora` — Violeta Neón / Rosa (`sled_04_aurora.glb`)
5. `#44 Bruno Yeti` — Naranja Fuego / Grafito (`sled_05_cobalt.glb`)
6. `#99 Sofi Cometa` — Dorado Solar / Azul Marino (`sled_06_solar.glb`)
