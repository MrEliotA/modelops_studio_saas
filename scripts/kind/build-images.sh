#!/usr/bin/env bash
set -euo pipefail

# Build images for the KIND overlay.
#
# Why this script is dynamic:
# - services/workers can drift over time
# - hard-coded lists silently break when a service is renamed/removed
#
# Defaults are intentionally local (mlops/*:dev) so `kind load` works without any registry.

TAG="${TAG:-dev}"
IMAGE_PREFIX="${IMAGE_PREFIX:-mlops}"

echo "[build] building services (services/*)"
for dir in services/*; do
  [[ -d "$dir" ]] || continue
  [[ -f "$dir/Dockerfile" ]] || continue
  name="$(basename "$dir")"
  echo "==> building service ${name}"
  docker build -f "$dir/Dockerfile" -t "${IMAGE_PREFIX}/${name}:${TAG}" .
done

echo "[build] building workers (workers/*)"
for dir in workers/*; do
  [[ -d "$dir" ]] || continue
  [[ -f "$dir/Dockerfile" ]] || continue
  name="$(basename "$dir")"
  echo "==> building worker ${name}"
  docker build -f "$dir/Dockerfile" -t "${IMAGE_PREFIX}/${name}:${TAG}" .
done

# Build nats bootstrap job image
echo "==> building nats-bootstrap"
docker build -f "deploy/nats-bootstrap/Dockerfile" -t "${IMAGE_PREFIX}/nats-bootstrap:${TAG}" .

echo "[build] done"
