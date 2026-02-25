#!/usr/bin/env bash
set -euo pipefail

# Load locally-built images into the kind cluster.
#
# This script mirrors scripts/kind/build-images.sh and intentionally avoids
# hard-coding a service list.

CLUSTER_NAME="${CLUSTER_NAME:-${KIND_CLUSTER_NAME:-mlops}}"
TAG="${TAG:-dev}"
IMAGE_PREFIX="${IMAGE_PREFIX:-mlops}"

images=()

for dir in services/*; do
  [[ -d "$dir" ]] || continue
  [[ -f "$dir/Dockerfile" ]] || continue
  name="$(basename "$dir")"
  images+=("${IMAGE_PREFIX}/${name}:${TAG}")
done

for dir in workers/*; do
  [[ -d "$dir" ]] || continue
  [[ -f "$dir/Dockerfile" ]] || continue
  name="$(basename "$dir")"
  images+=("${IMAGE_PREFIX}/${name}:${TAG}")
done

images+=("${IMAGE_PREFIX}/nats-bootstrap:${TAG}")

for img in "${images[@]}"; do
  echo "==> loading ${img}"
  kind load docker-image --name "${CLUSTER_NAME}" "${img}"
done

echo "[load] done"
