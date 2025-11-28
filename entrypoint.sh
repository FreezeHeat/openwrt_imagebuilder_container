#!/usr/bin/env bash
# -e: Exit on error
# -u: Exit on unset variables
# -o pipefail: Exit if any command in a pipeline fails
set -euo pipefail

# Path to the source directory inside the container
readonly OPENWRT_SRC_DIR="/openwrt-src/openwrt"

# Get the mode from the first argument (or default to empty)
readonly MODE="${1:-}"

# Check for help flags. The Python script still handles this.
if [[ "$MODE" == "-h" ]] || [[ "$MODE" == "--help" ]]; then
    /usr/local/bin/build_openwrt.py "$@"
    exit $?
fi

# --- Main Dispatch ---

if [[ "$MODE" == "interactive" ]] || [[ "$MODE" == "edit" ]]; then
    
    echo "--- Running in INTERACTIVE mode with Bash TTY handling ---"
    
    # 1. RUN PYTHON SETUP PHASE: Sets up source, checks out tag, copies input config
    # Pass all arguments safely after the first (the mode)
    echo "--- Running Python setup phase... ---"
    /usr/local/bin/build_openwrt.py "$@" --action setup
    
    # Check if setup failed
    if [ $? -ne 0 ]; then
        echo "--- Setup failed. Exiting. ---" >&2
        exit 1
    fi
    
    # 2. RUN BASH INTERACTIVE PHASE: Run menuconfig in the source directory
    echo -e "\n--- Starting 'make menuconfig' ---"
    
    # Run make defconfig to validate/expand the config (essential)
    if [ "$MODE" == "edit" ]; then
        /usr/local/bin/build_openwrt.py "$@" --action defconfig
    fi
    
    # Execute menuconfig directly, allowing it to take over the TTY
    (cd "${OPENWRT_SRC_DIR}" && make menuconfig)
    
    # Reset the terminal state (in case menuconfig exit was dirty)
    stty sane
    
    # 3. RUN PYTHON COPY PHASE: Copies the final .config back to the host mount
    echo -e "\n--- Running Python copy phase... ---"
    /usr/local/bin/build_openwrt.py "$@" --action copy
    
    echo "--- Interactive session complete. ---"

elif [[ "$MODE" == "automated" ]] || [[ "$MODE" == "cleanup" ]]; then
    
    # NON-INTERACTIVE MODES: Let the Python script handle everything end-to-end
    /usr/local/bin/build_openwrt.py "$@"

else
    echo "--- Unknown mode '$MODE'. Running default command. ---" >&2
    /usr/local/bin/build_openwrt.py "$@"
fi
