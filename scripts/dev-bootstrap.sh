#!/usr/bin/env bash
set -euo pipefail

# Bootstrap local docker-compose environment:
# - waits for Postgres
# - applies SQL migrations
# - ensures MinIO buckets exist
# - bootstraps NATS JetStream streams

echo "==> Waiting for Postgres..."
until docker compose exec -T postgres pg_isready -U postgres -d mlops >/dev/null 2>&1; do
  sleep 1
done

echo "==> Applying migrations..."
for f in migrations/*.sql; do
  [ -f "$f" ] || continue
  echo "Applying $(basename "$f")"
  docker compose exec -T postgres psql -U postgres -d mlops -f "/migrations/$(basename "$f")"
done

echo "==> Ensuring MinIO buckets (mlflow, mlops-artifacts, rag-docs)..."
# Use the compose-managed helper container (avoids guessing the network name).
docker compose run --rm minio-bootstrap >/dev/null

echo "==> Bootstrapping NATS JetStream streams..."
docker compose run --rm nats-bootstrap

echo "Done."
