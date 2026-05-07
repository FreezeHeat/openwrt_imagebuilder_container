#!/usr/bin/env bash
set -euo pipefail

# --- CONSTANTS ---
readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly IMAGE_NAME="openwrt-builder"
readonly SRC_CACHE_DIR="${HOME}/.cache/openwrt-src"
readonly BUILD_IO_DIR="$(pwd)/build"
readonly THIRTY_DAYS_SEC=$((30 * 24 * 60 * 60))
readonly NUM_CPUS=4

# Detect Engine (Podman vs Docker)
if command -v podman >/dev/null 2>&1; then
  readonly DOCKER_BIN="podman"
  # --network=host: Fixes DNS/Network issues
  # --userns=keep-id: Maps your UID correctly to avoid permission issues
  readonly ENGINE_FLAGS="--network=host --userns=keep-id"
else
  readonly DOCKER_BIN="docker"
  readonly ENGINE_FLAGS=""
fi

# --- Helper Functions ---

show_help() {
  cat <<EOL
OpenWrt Build Environment Wrapper (Podman/Docker Compatible)

Usage: $0 <MODE> [OPTIONS...]

MODES:
  interactive, edit, automated, cleanup, purge
EOL
}

# FIXED: No more date string parsing errors. Uses a marker file.
check_and_rebuild_image() {
  local last_build_file="${SRC_CACHE_DIR}/.image_last_built"
  local needs_rebuild=false

  if ! $DOCKER_BIN image exists "${IMAGE_NAME}" 2>/dev/null; then
    needs_rebuild=true
  elif [[ -f "$last_build_file" ]]; then
    local last_build_time=$(cat "$last_build_file")
    local now_sec=$(date +%s)
    if (((now_sec - last_build_time) > THIRTY_DAYS_SEC)); then
      needs_rebuild=true
    fi
  fi

  if [ "$needs_rebuild" = true ]; then
    echo "--- Building/Refreshing Docker image... ---"
    $DOCKER_BIN build -t "${IMAGE_NAME}" .
    date +%s >"$last_build_file"
  fi
}

handle_purge() {
  echo "--- DANGER ZONE: PURGE MODE ---"
  read -p "Are you absolutely sure? (y/N) " -n 1 -r
  echo ""
  [[ ! $REPLY =~ ^[Yy]$ ]] && exit 1

  $DOCKER_BIN rmi "${IMAGE_NAME}" || true
  rm -rf "${SRC_CACHE_DIR}" "${BUILD_IO_DIR}"
  echo "--- Purge complete. ---"
}

# --- Main Script ---

if [[ "${1:-}" =~ ^(-h|--help|)$ ]]; then
  show_help
  exit 0
fi
if [[ "${1:-}" == "purge" ]]; then
  handle_purge
  exit 0
fi

mkdir -p "${SRC_CACHE_DIR}" "${BUILD_IO_DIR}"
check_and_rebuild_image

readonly MODE="${1:-}"
PROCESSED_ARGS=("$@")
HOST_INPUT_CONFIG=""

# RESTORED: Your configuration copying logic
if [[ "$MODE" == "edit" ]] || [[ "$MODE" == "automated" ]]; then
  for ((i = 1; i < ${#PROCESSED_ARGS[@]}; i++)); do
    if [[ "${PROCESSED_ARGS[i - 1]}" == "--input-config" ]]; then
      HOST_INPUT_CONFIG="${PROCESSED_ARGS[i]}"
      break
    fi
  done

  if [[ -n "$HOST_INPUT_CONFIG" ]] && [[ ! "$HOST_INPUT_CONFIG" =~ ^/build/ ]]; then
    CONFIG_BASENAME=$(basename "$HOST_INPUT_CONFIG")
    HOST_DEST_PATH="${BUILD_IO_DIR}/${CONFIG_BASENAME}"
    CONTAINER_ARG="/build/${CONFIG_BASENAME}"

    if [[ ! -f "$HOST_INPUT_CONFIG" ]]; then
      echo "--- Error: Input config file not found: ${HOST_INPUT_CONFIG}" >&2
      exit 1
    fi

    cp "$HOST_INPUT_CONFIG" "$HOST_DEST_PATH"

    for ((i = 1; i < ${#PROCESSED_ARGS[@]}; i++)); do
      if [[ "${PROCESSED_ARGS[i - 1]}" == "--input-config" ]]; then
        PROCESSED_ARGS[i]="$CONTAINER_ARG"
        break
      fi
    done
  fi
fi

DOCKER_RUN_FLAGS="--rm ${ENGINE_FLAGS}"
[[ "$MODE" =~ ^(interactive|edit)$ ]] && DOCKER_RUN_FLAGS="${DOCKER_RUN_FLAGS} -it"

# Safety: Ensure local scripts are executable
chmod +x "${SCRIPT_DIR}/entrypoint.sh" "${SCRIPT_DIR}/build_openwrt.py" 2>/dev/null || true

# --- EXECUTION ---
# Added :Z flags for SELinux (Podman compatibility)
$DOCKER_BIN run ${DOCKER_RUN_FLAGS} \
  --user "$(id -u):$(id -g)" \
  --cpus=${NUM_CPUS} \
  -v "${SRC_CACHE_DIR}:/openwrt-src:Z" \
  -v "${BUILD_IO_DIR}:/build:Z" \
  -v "${SCRIPT_DIR}/build_openwrt.py:/usr/local/bin/build_openwrt.py:ro,Z" \
  -v "${SCRIPT_DIR}/entrypoint.sh:/usr/local/bin/entrypoint.sh:ro,Z" \
  "${IMAGE_NAME}" \
  "${PROCESSED_ARGS[@]}"
