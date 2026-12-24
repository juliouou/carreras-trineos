# Etapa 1: compilación en modo release con Rust oficial
FROM rust:1-bookworm AS builder

WORKDIR /app

# Copiar manifiesto primero para aprovechar la caché de capas de Docker
COPY Cargo.toml ./
COPY src ./src
COPY migrations ./migrations

RUN cargo build --release --locked 2>/dev/null || cargo build --release

# Etapa 2: imagen ligera de ejecución
FROM debian:bookworm-slim AS runtime

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

COPY --from=builder /app/target/release/carreras-backend /usr/local/bin/carreras-backend
COPY --from=builder /app/migrations ./migrations

ENV BIND_ADDR=0.0.0.0:8080
EXPOSE 8080

HEALTHCHECK --interval=10s --timeout=3s --retries=3 \
  CMD curl -fsS http://127.0.0.1:8080/health || exit 1

CMD ["/usr/local/bin/carreras-backend"]
