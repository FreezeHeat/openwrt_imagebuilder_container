#!/usr/bin/env bash
# -e: Exit on error
# -u: Exit on unset variables
# -o pipefail: Exit if any command in a pipeline fails
set -euo pipefail

# --- CONSTANTS ---

# Determine the absolute path of the script's directory
# This ensures we can mount files correctly regardless of where we run the command from
readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

readonly IMAGE_NAME="openwrt-builder"
readonly SRC_CACHE_DIR="${HOME}/.cache/openwrt-src"
readonly BUILD_IO_DIR="$(pwd)/build"
readonly THIRTY_DAYS_IN_SECONDS=$((30 * 24 * 60 * 60))
readonly NUM_CPUS=4 # Number of CPU cores to use

# --- Helper Functions ---

show_help() {
    cat << EOL
OpenWrt Build Environment Wrapper

Usage: $0 <MODE> [OPTIONS...]

MODES:
  interactive       Run 'make menuconfig' to create a new config.
  edit              Load an existing config into 'make menuconfig'.
  automated         Run a full build from a config file.
  cleanup           Cleans up build artifacts (--targetclean, --dirclean, --distclean).
  purge             Completely removes the Docker image and host cache.

OPTIONS:
  -h, --help        Show this help message.
  --make-args '...' Pass custom arguments to make (e.g., --make-args '-j1 V=s').

EOL
}

handle_purge() {
    echo "--- DANGER ZONE: PURGE MODE ---"
    echo "This will permanently delete:"
    echo "1. The Docker image: ${IMAGE_NAME}"
    echo "2. The host source cache: ${SRC_CACHE_DIR}"
    echo "3. The host build output dir: ${BUILD_IO_DIR}"
    echo ""
    read -p "Are you absolutely sure? (y/N) " -n 1 -r
    echo "" 

    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        echo "--- Purge cancelled. ---"
        exit 1
    fi

    echo "--- Deleting Docker image ${IMAGE_NAME}... ---"
    sudo docker rmi "${IMAGE_NAME}" || echo "Image not found, skipping."

    echo "--- Deleting host source cache ${SRC_CACHE_DIR}... ---"
    rm -rf "${SRC_CACHE_DIR}"

    echo "--- Deleting host build output ${BUILD_IO_DIR}... ---"
    rm -rf "${BUILD_IO_DIR}"

    echo "--- Purge complete. ---"
}

get_date_seconds() {
    local date_str="$1"
    local gnu_date
    if gnu_date=$(date -d "$date_str" +%s 2>/dev/null); then
        echo "$gnu_date"
        return 0
    fi
    echo "Error: Could not parse date string '$1'." >&2
    return 1
}

check_and_rebuild_image() {
    local image_created_at
    local image_created_sec
    local now_sec

    if sudo docker image inspect "${IMAGE_NAME}" > /dev/null 2>&1; then
        image_created_at=$(sudo docker image inspect "${IMAGE_NAME}" --format='{{.Created}}')
        image_created_sec=$(get_date_seconds "${image_created_at}")
        now_sec=$(date +%s)

        if (( (now_sec - image_created_sec) > THIRTY_DAYS_IN_SECONDS )); then
            echo "--- Docker image '${IMAGE_NAME}' is older than 30 days. Forcing rebuild."
            sudo docker build --no-cache -t "${IMAGE_NAME}" .
        else
            echo "--- Docker image '${IMAGE_NAME}' is up to date. Skipping build."
        fi
    else
        echo "--- Docker image '${IMAGE_NAME}' not found. Performing initial build."
        sudo docker build -t "${IMAGE_NAME}" .
        echo "--- Build complete. ---"
    fi
}

# --- Main Script ---

# 1. Check for Help
if [[ "${1:-}" == "-h" ]] || [[ "${1:-}" == "--help" ]] || [[ -z "${1:-}" ]]; then
    show_help
    exit 0
fi

# 2. Check for Purge (Runs immediately and exits)
if [[ "${1:-}" == "purge" ]]; then
    handle_purge
    exit 0
fi

# 3. Ensure Directories Exist
mkdir -p "${SRC_CACHE_DIR}"
mkdir -p "${BUILD_IO_DIR}"

# 4. Check Docker Image
check_and_rebuild_image

# 5. Argument Processing
readonly MODE="${1:-}"
PROCESSED_ARGS=("$@") 
HOST_INPUT_CONFIG=""

# Handle --input-config mapping
if [[ "$MODE" == "edit" ]] || [[ "$MODE" == "automated" ]]; then
    for (( i=1; i < ${#PROCESSED_ARGS[@]}; i++ )); do
        if [[ "${PROCESSED_ARGS[i-1]}" == "--input-config" ]]; then
            HOST_INPUT_CONFIG="${PROCESSED_ARGS[i]}"
            break
        fi
    done

    if [[ -n "$HOST_INPUT_CONFIG" ]] && [[ ! "$HOST_INPUT_CONFIG" =~ ^/build/ ]]; then
        CONFIG_BASENAME=$(basename "$HOST_INPUT_CONFIG")
        HOST_DEST_PATH="${BUILD_IO_DIR}/${CONFIG_BASENAME}"
        CONTAINER_ARG="/build/${CONFIG_BASENAME}"

        if [[ ! -f "$HOST_INPUT_CONFIG" ]]; then
            echo "--- Error: Input config file not found at host path: ${HOST_INPUT_CONFIG}" >&2
            exit 1
        fi
        
        echo "--- Copying host config file ${HOST_INPUT_CONFIG} to ${HOST_DEST_PATH}."
        cp "$HOST_INPUT_CONFIG" "$HOST_DEST_PATH"
        
        for (( i=1; i < ${#PROCESSED_ARGS[@]}; i++ )); do
            if [[ "${PROCESSED_ARGS[i-1]}" == "--input-config" ]]; then
                PROCESSED_ARGS[i]="$CONTAINER_ARG"
                break
            fi
        done
        
        if [[ "$MODE" == "edit" ]]; then
            OUTPUT_FOUND=false
            for (( i=1; i < ${#PROCESSED_ARGS[@]}; i++ )); do
                if [[ "${PROCESSED_ARGS[i-1]}" == "--output-config" ]]; then
                    OUTPUT_FOUND=true
                    break
                fi
            done
            if [[ "$OUTPUT_FOUND" == "false" ]]; then
                 echo "--- NOTE: Using default output config path: /build/.config.edited"
            fi
        fi
    fi
fi

DOCKER_FLAGS="--rm"

if [[ "$MODE" == "interactive" ]] || [[ "$MODE" == "edit" ]]; then
    echo "--- Running in INTERACTIVE mode ---"
    DOCKER_FLAGS="${DOCKER_FLAGS} -it"
elif [[ "$MODE" == "automated" ]]; then
    echo "--- Running in AUTOMATED mode ---"
elif [[ "$MODE" == "cleanup" ]]; then
    echo "--- Running in CLEANUP mode ---"
else
    echo "--- Unknown mode '$MODE'. Running default command. ---"
fi

echo "--- Host Source Cache: ${SRC_CACHE_DIR}"
echo "--- Host Build I/O:    ${BUILD_IO_DIR}"
echo "----------------------------------------"

# --- SAFETY: Ensure local scripts are executable before mounting ---
# This prevents 'Permission denied' errors inside the container
if [[ -f "${SCRIPT_DIR}/entrypoint.sh" ]]; then
    chmod +x "${SCRIPT_DIR}/entrypoint.sh"
fi
if [[ -f "${SCRIPT_DIR}/build_openwrt.py" ]]; then
    chmod +x "${SCRIPT_DIR}/build_openwrt.py"
fi

# --- DOCKER RUN ---
# We use -v to mount the local scripts (:ro = read-only) over the container's scripts.
# This ensures the container always uses your latest code changes.
sudo docker run ${DOCKER_FLAGS} \
    --user "$(id -u):$(id -g)" \
    --cpus=${NUM_CPUS} \
    -v "${SRC_CACHE_DIR}:/openwrt-src" \
    -v "${BUILD_IO_DIR}:/build" \
    -v "${SCRIPT_DIR}/build_openwrt.py:/usr/local/bin/build_openwrt.py:ro" \
    -v "${SCRIPT_DIR}/entrypoint.sh:/usr/local/bin/entrypoint.sh:ro" \
    "${IMAGE_NAME}" \
    "${PROCESSED_ARGS[@]}"
