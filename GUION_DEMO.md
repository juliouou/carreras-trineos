# Guion de Demo en Clase — Carreras de Trineos (Video 2 a 3 min)

Este guion cubre todos los criterios de evaluación del Taller #4: arquitectura de 3 capas en Rust, pruebas unitarias sin PostgreSQL, Blender 3D, app móvil offline-first con joystick, idempotencia, rechazo de tiempo inválido y validación con `mjmirza/app-store-compliance`.

---

## Preparación previa (antes de grabar)

1. Backend y PostgreSQL levantados:
   ```powershell
   docker compose -f D:\Proyectos\carreras-trineos\docker-compose.yml up -d
   curl.exe http://localhost:8080/health
   ```
2. App Flutter abierta en Chrome (puede redimensionarse en formato móvil con DevTools):
   ```powershell
   cd D:\Proyectos\carreras-trineos\mobile
   D:\flutter\bin\flutter.bat run -d chrome
   ```
3. Tener abiertas las pestañas de:
   - Terminal con `cargo test` ejecutado (o lista para correr).
   - Archivo `blender/trineo_base.blend` (opcional, o vista previa 3D de la app).
   - `COMPLIANCE_REPORT.md`.

---

## Escena 1 — Arquitectura de 3 capas y `cargo test` sin PostgreSQL (`0:00 - 0:35`)

- Mostrar la estructura `backend/src/`:
  - `presentation/` (Axum + DTOs JSON)
  - `business/` (puro: `RaceService`, `trait RaceRepository`, **0 imports de `axum` ni `sqlx`**)
  - `persistence/` (`PgRaceRepository` con PostgreSQL)
- Ejecutar o mostrar el resultado de las 6 pruebas unitarias en memoria:
  ```powershell
  docker run --rm -v "D:\Proyectos\carreras-trineos\backend:/app" -v "carreras_cargo_cache:/usr/local/cargo/registry" -w /app rust:1-bookworm cargo test
  ```
- Explicar brevemente: *"Probamos las invariantes de 40,000 ms, la idempotencia por UUID, el leaderboard F1 (25, 18, 15, 12, 10, 8...) y el batch sync sin levantar PostgreSQL."*

---

## Escena 2 — Modelo 3D de Blender, 5 Circuitos y 6 Competidores (`0:35 - 1:05`)

- En la pestaña **Carrera 3D**, recorrer los **5 circuitos** (`Circuito Alpino`, `Curvas del Glaciar`, `Cresta Aurora`, `Cañón de Pinos`, `Cumbre Polar`).
- Cambiar entre los **6 competidores** (`Max Frost`, `Luna Glaciar`, `Tito Piñón`, `Kira Aurora`, `Bruno Yeti`, `Sofi Cometa`) señalando la vista previa 3D rotatoria del trineo diseñado en Blender (`trineo_base.obj` + `sled_01..06.glb`).
- Pulsar **Iniciar / Registrar vuelta** y conducir brevemente usando el **joystick virtual** (mostrando la cámara 3D, los 5 rivales IA, el minimapa y el cronómetro en milisegundos).

---

## Escena 3 — Modo Avión: 2 vueltas válidas + 1 vuelta inválida (`1:05 - 1:45`)

1. Pulsar el interruptor superior **Online → Avión** (se pone rojo).
2. *(Opcional recomendado)* Activar también *Offline* en Chrome DevTools → pestaña Network para demostrar corte real de red.
3. Registrar **2 vueltas válidas** (usando conducción real o el botón **Demo rápida → Registrar vuelta válida simulada**, `>= 40,000 ms`).
   - Se puede cambiar de piloto (ej. `Max Frost` y `Luna Glaciar`) para ver ambos en el Leaderboard.
4. Registrar **1 vuelta inválida** con **Demo rápida → Registrar vuelta inválida / trampa** (`18,500 ms`).
5. Ir a la pestaña **Leaderboard**:
   - Destacar el aviso **"Fuente: SQLite Local (Offline-First)"**.
   - Mostrar que las vueltas aparecen de inmediato con badge amarillo **`pending`** y el contador rojo en la barra inferior.

---

## Escena 4 — Reconectar, Sincronizar y Validación de Tiempo Inválido (`1:45 - 2:20`)

1. Desactivar el modo *Offline* en DevTools y pulsar **Avión → Online** (se pone verde).
2. En **Leaderboard**, pulsar el botón **Sincronizar**.
3. Mostrar el resumen retornado por `POST /sync/batch` + `GET /leaderboard?updated_after=...`:
   - Las **2 vueltas válidas** pasan de `pending` a **`synced`** (verde).
   - La **vuelta de 18,500 ms** pasa a **`rejected`** (rojo) mostrando el motivo del dominio (`mínimo permitido 40000 ms`).
   - El cursor `updated_after` se actualiza con `server_time`.

---

## Escena 5 — Prueba de Idempotencia (`2:20 - 2:40`)

1. En cualquiera de las vueltas marcadas como **`synced`**, pulsar **"Probar idempotencia (reenviar UUID)"**.
2. Mostrar el diálogo con la respuesta real del backend:
   - **`HTTP 200 • duplicate: true`**
   - *"UUID ya existente: operación idempotente sin duplicados."*
3. Confirmar que el número de vueltas y la clasificación en el Leaderboard **no se duplican**.

---

## Escena 6 — Validación `mjmirza/app-store-compliance` (`2:40 - 3:00`)

- Mostrar [COMPLIANCE_REPORT.md](COMPLIANCE_REPORT.md) destacando:
  - Ejecución del script oficial `app-store-compliance-guard.sh` sobre `mobile/`.
  - Validación de `mobile/ios/Runner/PrivacyInfo.xcprivacy` con `validate-privacy-manifest.py`.
  - Configuración segura de red Android (`network_security_config.xml`) y resiliencia offline-first.
