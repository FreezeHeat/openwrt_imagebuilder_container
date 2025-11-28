#!/usr/bin/env python3
"""
OpenWrt Builder Entrypoint Script

This script manages the OpenWrt build process inside the Docker container.
It supports three modes:
1.  interactive: Create a .config from scratch using 'make menuconfig'.
2.  edit: Load an existing .config into 'make menuconfig' for editing.
3.  automated: Build a complete image from a provided .config file.
"""

import argparse
import os
import subprocess
import sys
import shutil
import shlex

# This is the directory *inside* the container where OpenWrt source lives
# It's mounted from the host's ~/.cache/openwrt-src
OPENWRT_SRC_DIR = "/openwrt-src/openwrt"
REPO_URL = "https://github.com/openwrt/openwrt.git"


def safe_fs_operation(func, *args, **kwargs):
    """
    Helper function to run filesystem operations with error handling.
    e.g., safe_fs_operation(os.makedirs, "/path/to/dir", exist_ok=True)
    """
    try:
        func(*args, **kwargs)
    except (IOError, OSError, shutil.Error) as e:
        print(f"--- Filesystem operation failed: {e}", file=sys.stderr, flush=True)
        # Exit on fatal file errors
        sys.exit(f"Fatal error during filesystem operation: {e}")


def run_cmd(command, cwd=None, check=True):
    """
    Helper function to run a shell command.
    """
    print(f"--- Running: {' '.join(command)}", flush=True)
    try:
        # For non-menuconfig commands, use check=True
        subprocess.run(command, check=check, cwd=cwd)
            
    except subprocess.CalledProcessError as e:
        print(f"--- Error executing command: {e}", file=sys.stderr, flush=True)
        sys.exit(e.returncode)
    except FileNotFoundError as e:
        print(f"--- Command not found: {e}", file=sys.stderr, flush=True)
        sys.exit(1)

def setup_source(tag):
    """
    Clones or updates the OpenWrt source code and checks out a specific tag.
    """
    # Check if a .git directory exists
    if not os.path.exists(os.path.join(OPENWRT_SRC_DIR, ".git")):
        print(f"--- Cloning OpenWrt repository to {OPENWRT_SRC_DIR}...", flush=True)
        run_cmd(["git", "clone", REPO_URL, OPENWRT_SRC_DIR])
    else:
        print(f"--- Source directory {OPENWRT_SRC_DIR} already exists. Fetching updates.", flush=True)
        # Fetch all tags and branches also sync branches, meaning it
        # deletes local non-matching branches
        run_cmd(["git", "fetch", "--all", "--prune", "--tags"], cwd=OPENWRT_SRC_DIR)

    # Apply default ACLs to the source directory.
    print(f"--- Applying default ACLs to {OPENWRT_SRC_DIR}...", flush=True)
    # These are required for non-crashing OpenWRT builds
    run_cmd(["setfacl", "-d", "--set", "u::rwx,g::rx,o::rx", "."], cwd=OPENWRT_SRC_DIR)

    print(f"--- Checking out tag: {tag}", flush=True)
    # Use -f to force checkout, in case the local state is detached
    run_cmd(["git", "checkout", "-f", tag], cwd=OPENWRT_SRC_DIR)
    # Clean the repository thoroughly
    # -f force clean, can cause data loss | -d remove untracked directories
    # -x removes ignored files
    run_cmd(["git", "clean", "-fdx"], cwd=OPENWRT_SRC_DIR)

    print("--- Updating feeds...", flush=True)
    run_cmd(["./scripts/feeds", "update", "-a"], cwd=OPENWRT_SRC_DIR)
    print("--- Installing feeds...", flush=True)
    run_cmd(["./scripts/feeds", "install", "-a"], cwd=OPENWRT_SRC_DIR)

def handle_interactive(args):
    """
    Handles 'interactive' mode phases: setup or copy.
    """
    if args.action == "setup":
        print("--- INTERACTIVE: Setup Phase ---", flush=True)
        setup_source(args.tag)
        print("--- Setup complete. Handing back to Bash for 'make menuconfig' ---", flush=True)
        sys.exit(0)

    elif args.action == "copy":
        print("--- INTERACTIVE: Copy Phase ---", flush=True)
        config_path = os.path.join(OPENWRT_SRC_DIR, ".config")
        if os.path.exists(config_path):
            print(f"--- Copying generated .config to {args.output_config} (in container)", flush=True)
            safe_fs_operation(os.makedirs, os.path.dirname(args.output_config), exist_ok=True)
            safe_fs_operation(shutil.copyfile, config_path, args.output_config)
            print(f"--- Config file saved. Find it in your host's './build' directory.", flush=True)
        else:
            print("--- No .config file found after 'make menuconfig'. Did you save your changes?", file=sys.stderr, flush=True)
            print("--- Nothing to copy.", file=sys.stderr, flush=True)
        sys.exit(0)
    else:
        print(f"--- Error: Unknown action '{args.action}' for interactive mode.", file=sys.stderr, flush=True)
        sys.exit(1)


def handle_edit(args):
    """
    Handles 'edit' mode phases: setup, defconfig, or copy.
    """
    if args.action == "setup":
        print("--- EDIT: Setup Phase ---", flush=True)
        if not os.path.exists(args.input_config):
            print(f"--- Error: Input config file not found at {args.input_config}", file=sys.stderr, flush=True)
            sys.exit(1)
        
        setup_source(args.tag)
        
        print(f"--- Copying {args.input_config} to {OPENWRT_SRC_DIR}/.config", flush=True)
        safe_fs_operation(shutil.copyfile, args.input_config, os.path.join(OPENWRT_SRC_DIR, ".config"))
        print("--- Setup complete. Handing back to Bash. ---", flush=True)
        sys.exit(0)

    elif args.action == "defconfig":
        print("--- EDIT: Defconfig Phase ---", flush=True)
        print("--- Running 'make defconfig' to validate and expand config... ---", flush=True)
        run_cmd(["make", "defconfig"], cwd=OPENWRT_SRC_DIR)
        print("--- Defconfig complete. Handing back to Bash for 'make menuconfig' ---", flush=True)
        sys.exit(0)

    elif args.action == "copy":
        print("--- EDIT: Copy Phase ---", flush=True)
        config_path = os.path.join(OPENWRT_SRC_DIR, ".config")
        if os.path.exists(config_path):
            print(f"--- Copying edited .config to {args.output_config} (in container)", flush=True)
            safe_fs_operation(os.makedirs, os.path.dirname(args.output_config), exist_ok=True)
            safe_fs_operation(shutil.copyfile, config_path, args.output_config)
            print(f"--- Edited config file saved. Find it in your host's './build' directory.", flush=True)
        else:
            print("--- No .config file found after 'make menuconfig'. Did you save your changes?", file=sys.stderr, flush=True)
            print("--- Nothing to copy.", file=sys.stderr, flush=True)
        sys.exit(0)
    
    else:
        print(f"--- Error: Unknown action '{args.action}' for edit mode.", file=sys.stderr, flush=True)
        sys.exit(1)


def handle_automated(args):
    """
    Runs the automated build mode from a provided .config file.
    (This is run end-to-end, no 'action' splitting needed)
    """
    if not os.path.exists(args.input_config):
        print(f"--- Error: Config file not found at {args.input_config}", file=sys.stderr, flush=True)
        print("--- Please mount your .config file to this path.", file=sys.stderr, flush=True)
        sys.exit(1)

    setup_source(args.tag)

    print(f"--- Copying {args.input_config} to {OPENWRT_SRC_DIR}/.config", flush=True)
    safe_fs_operation(shutil.copyfile, args.input_config, os.path.join(OPENWRT_SRC_DIR, ".config"))

    print("--- Expanding and validating config with 'make defconfig'...", flush=True)
    run_cmd(["make", "defconfig"], cwd=OPENWRT_SRC_DIR)

    print("--- Starting automated build. This will take a long time...", flush=True)

    # Build the make command dynamically
    make_command = ["make"]
    
    if args.make_args:
        # Use shlex to safely split the string ' -j1 V=s ' into ['-j1', 'V=s']
        custom_args = shlex.split(args.make_args)
        print(f"--- Using custom make arguments: {custom_args}", flush=True)
        make_command.extend(custom_args)
    else:
        # Default to using all CPUs if no args provided
        nproc = os.cpu_count() or 1
        print(f"--- Using default parallel jobs: -j{nproc}", flush=True)
        make_command.append(f"-j{nproc}")

    # Append targets (usually flags come before targets, but for make it's flexible)
    make_command.extend(["download", "world"])
    
    run_cmd(make_command, cwd=OPENWRT_SRC_DIR)

    print("--- Build complete. Copying artifacts...", flush=True)
    images_src_dir = os.path.join(OPENWRT_SRC_DIR, "bin/targets")
    
    if not os.path.exists(images_src_dir):
        print(f"--- No build artifacts found in {images_src_dir}. Build may have failed.", file=sys.stderr, flush=True)
        return

    safe_fs_operation(os.makedirs, args.output_dir, exist_ok=True)
    
    # Copy the entire bin/targets structure
    print(f"--- Copying all build artifacts from {images_src_dir} to {args.output_dir} (in container)", flush=True)
    target_bin_dir = os.path.join(args.output_dir, "targets")
    if os.path.exists(target_bin_dir):
        print(f"--- Cleaning old artifacts from {target_bin_dir}", flush=True)
        safe_fs_operation(shutil.rmtree, target_bin_dir)
        
    # symlinks - copies pointers instead of files (as link)
    safe_fs_operation(shutil.copytree, images_src_dir, target_bin_dir, symlinks=True)
    
    # Also copy the final .config used for the build
    final_config_path = os.path.join(OPENWRT_SRC_DIR, ".config")
    if os.path.exists(final_config_path):
        safe_fs_operation(shutil.copyfile, final_config_path, os.path.join(args.output_dir, "build.config"))


    print(f"--- Images and build artifacts copied to your host's './build/images' directory.", flush=True)

def handle_cleanup(args):
    """
    Cleans up the OpenWrt source directory by running the appropriate 'make clean' command.
    (This is run end-to-end, no 'action' splitting needed)
    """
    # Check if there's a .git file in the directory
    if not os.path.exists(os.path.join(OPENWRT_SRC_DIR, ".git")):
        print(f"--- Error: OpenWrt source directory not found at {OPENWRT_SRC_DIR}", file=sys.stderr, flush=True)
        print("--- Run a build command first to clone the repository.", file=sys.stderr, flush=True)
        sys.exit(1)
        
    os.chdir(OPENWRT_SRC_DIR)

    # Determine the primary clean command based on the flags
    clean_command = "clean" # Default to 'make clean'
    
    if args.targetclean:
        clean_command = "targetclean"
    if args.dirclean:
        clean_command = "dirclean"
    if args.distclean:
        clean_command = "distclean"

    if clean_command == "distclean":
        print("--- Running 'make distclean' (Complete obliteration)!", flush=True)
        print("--- NOTE: This removes all source, toolchain, and feeds. You must re-run `setup_source` (via any build mode) before building again.", flush=True)
    elif clean_command == "dirclean":
        print("--- Running 'make dirclean' to remove toolchain and build directories...", flush=True)
    elif clean_command == "targetclean":
        print("--- Running 'make targetclean' to remove target-specific toolchain components...", flush=True)
    else: # clean_command == "clean"
        print("--- Running 'make clean' to remove built files and intermediate objects...", flush=True)
    
    run_cmd(["make", clean_command], cwd=OPENWRT_SRC_DIR)
    
    print("--- Cleanup complete. ---", flush=True)

def main():
    """
    Main function to parse arguments and dispatch to handlers.
    """
    # Set umask for the entire process to ensure files are group-readable
    os.umask(0o022)

    parser = argparse.ArgumentParser(
        description="OpenWrt Builder Entrypoint",
        formatter_class=argparse.RawTextHelpFormatter
    )
    subparsers = parser.add_subparsers(dest="mode", required=True, help="Build mode")

    # --- Interactive Mode ---
    interactive_parser = subparsers.add_parser(
        "interactive", 
        help="Run 'make menuconfig' to create a new config."
    )
    interactive_parser.add_argument(
        "--tag", 
        required=True, 
        help="OpenWrt git tag (e.g., v23.05.3)"
    )
    # Default is inside the mounted /build directory
    interactive_parser.add_argument(
        "--output-config", 
        default="/build/.config", 
        help="Path to save the generated .config file (default: /build/.config)"
    )
    # NEW: Action flag for the bash orchestrator
    interactive_parser.add_argument(
        "--action",
        choices=["setup", "copy"],
        help=argparse.SUPPRESS # Hide from user help
    )
    interactive_parser.set_defaults(func=handle_interactive)

    # --- Edit Mode ---
    edit_parser = subparsers.add_parser(
        "edit", 
        help="Load an existing .config file into 'make menuconfig'."
    )
    edit_parser.add_argument(
        "--tag", 
        required=True, 
        help="OpenWrt git tag (e.g., v23.05.3)"
    )
    edit_parser.add_argument(
        "--input-config", 
        required=True, 
        help="Path to the .config file to load (e.g., /build/.config)"
    )
    edit_parser.add_argument(
        "--output-config", 
        default="/build/.config.edited", 
        help="Path to save the edited .config file (default: /build/.config.edited)"
    )
    # NEW: Action flag for the bash orchestrator
    edit_parser.add_argument(
        "--action",
        choices=["setup", "defconfig", "copy"],
        help=argparse.SUPPRESS # Hide from user help
    )
    edit_parser.set_defaults(func=handle_edit)

    # --- Automated Mode ---
    automated_parser = subparsers.add_parser(
        "automated", 
        help="Run a full automated build from a .config file."
    )
    automated_parser.add_argument(
        "--tag", 
        required=True, 
        help="OpenWrt git tag (e.g., v23.05.3)"
    )
    automated_parser.add_argument(
        "--input-config", 
        required=True, 
        help="Path to the .config file to use (e.g., /build/.config)"
    )
    automated_parser.add_argument(
        "--output-dir", 
        default="/build/images", 
        help="Directory to copy built images to (default: /build/images)"
    )
    automated_parser.add_argument(
        "--make-args", 
        default="", 
        help="Additional arguments for the final 'make' command (e.g., -j1 V=s)"
    )
    automated_parser.set_defaults(func=handle_automated)

    # --- Cleanup Mode ---
    cleanup_parser = subparsers.add_parser(
        "cleanup",
        help="Cleans up build artifacts using different 'make' commands. Default is 'make clean'."
    )
    
    cleanup_group = cleanup_parser.add_mutually_exclusive_group()
    cleanup_group.add_argument(
        "--targetclean",
        action="store_true",
        help="Runs 'make targetclean' to clean target-specific toolchain/build components."
    )
    cleanup_group.add_argument(
        "--dirclean",
        action="store_true",
        help="Runs 'make dirclean' for a full clean of compiled files and toolchain."
    )
    cleanup_group.add_argument(
        "--distclean",
        action="store_true",
        help="Runs 'make distclean' (most destructive). Obliterates source, requires re-setup of feeds."
    )
    cleanup_parser.set_defaults(func=handle_cleanup) 


    args = parser.parse_args()
    
    # Call the function associated with the chosen subparser
    args.func(args)

if __name__ == "__main__":
    main()
