#!/usr/bin/env bash
set -euo pipefail

readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly IMAGE_NAME="openwrt-builder"
readonly SRC_CACHE_DIR="${HOME}/.cache/openwrt-src"
readonly BUILD_IO_DIR="$(pwd)/build"
readonly NUM_CPUS=4

# Detect Engine
if command -v podman >/dev/null 2>&1; then
  readonly DOCKER_BIN="podman"
  readonly ENGINE_FLAGS="--network=host --userns=keep-id"
else
  readonly DOCKER_BIN="docker"
  readonly ENGINE_FLAGS=""
fi

mkdir -p "${SRC_CACHE_DIR}" "${BUILD_IO_DIR}"

# Image check (simplified for brevity)
if ! $DOCKER_BIN image exists "${IMAGE_NAME}" 2>/dev/null; then
  $DOCKER_BIN build -t "${IMAGE_NAME}" .
fi

MODE="${1:-}"
PROCESSED_ARGS=("$@")

# Purge the container environment and its cache
if [[ "$MODE" == "purge" ]]; then
  echo "--- DANGER ZONE: PURGE MODE ---"
  read -p "Are you absolutely sure? (y/N) " -n 1 -r
  echo ""
  [[ ! $REPLY =~ ^[Yy]$ ]] && exit 1

  $DOCKER_BIN rmi "${IMAGE_NAME}" || true
  rm -rf "${SRC_CACHE_DIR}" "${BUILD_IO_DIR}"
  echo "--- Purge complete. ---"
  exit 0
fi

# Logic to inject default --input-config if missing and file exists
if [[ "$MODE" == "edit" ]] || [[ "$MODE" == "automated" ]]; then
  HAS_INPUT=false
  for arg in "$@"; do [[ "$arg" == "--input-config" ]] && HAS_INPUT=true; done

  if [ "$HAS_INPUT" = false ] && [ -f "${BUILD_IO_DIR}/config" ]; then
    PROCESSED_ARGS+=("--input-config" "/build/config")
  fi
fi

# Configuration Mapping Logic
for ((i = 0; i < ${#PROCESSED_ARGS[@]}; i++)); do
  if [[ "${PROCESSED_ARGS[i]}" == "--input-config" ]]; then
    FILE_PATH="${PROCESSED_ARGS[i + 1]}"
    if [[ ! "$FILE_PATH" =~ ^/build/ ]]; then
      BASENAME=$(basename "$FILE_PATH")
      cp "$FILE_PATH" "${BUILD_IO_DIR}/$BASENAME"
      PROCESSED_ARGS[i + 1]="/build/$BASENAME"
    fi
  fi
done

DOCKER_RUN_FLAGS="--rm ${ENGINE_FLAGS}"
[[ "$MODE" =~ ^(interactive|edit)$ ]] && DOCKER_RUN_FLAGS="${DOCKER_RUN_FLAGS} -it"

$DOCKER_BIN run ${DOCKER_RUN_FLAGS} \
  --user "$(id -u):$(id -g)" \
  --cpus=${NUM_CPUS} \
  -v "${SRC_CACHE_DIR}:/openwrt-src:Z" \
  -v "${BUILD_IO_DIR}:/build:Z" \
  -v "${SCRIPT_DIR}/build_openwrt.py:/usr/local/bin/build_openwrt.py:ro,Z" \
  -v "${SCRIPT_DIR}/entrypoint.sh:/usr/local/bin/entrypoint.sh:ro,Z" \
  "${IMAGE_NAME}" \
  "${PROCESSED_ARGS[@]}"
