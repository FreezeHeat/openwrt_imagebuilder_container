#!/usr/bin/env python3
"""
OpenWrt Builder Entrypoint Script
"""

import argparse
import os
import subprocess
import sys
import shutil
import shlex

OPENWRT_SRC_DIR = "/openwrt-src/openwrt"
REPO_URL = "https://github.com/openwrt/openwrt.git"

def safe_fs_operation(func, *args, **kwargs):
    try:
        func(*args, **kwargs)
    except (IOError, OSError, shutil.Error) as e:
        print(f"--- Filesystem operation failed: {e}", file=sys.stderr, flush=True)
        sys.exit(f"Fatal error during filesystem operation: {e}")

def run_cmd(command, cwd=None, check=True, stdout=None):
    print(f"--- Running: {' '.join(command)}", flush=True)
    try:
        return subprocess.run(command, check=check, cwd=cwd, stdout=stdout)
    except subprocess.CalledProcessError as e:
        print(f"--- Error executing command: {e}", file=sys.stderr, flush=True)
        sys.exit(e.returncode)

def save_config_logic(args):
    """Helper to save either a full config or a diffconfig."""
    config_src = os.path.join(OPENWRT_SRC_DIR, ".config")
    if not os.path.exists(config_src):
        print("--- No .config found. Did you save in menuconfig?", file=sys.stderr)
        return

    safe_fs_operation(os.makedirs, os.path.dirname(args.output_config), exist_ok=True)
    
    if args.full_config:
        print(f"--- Saving FULL config to {args.output_config}...", flush=True)
        safe_fs_operation(shutil.copyfile, config_src, args.output_config)
    else:
        print(f"--- Saving DIFFCONFIG (minimal) to {args.output_config}...", flush=True)
        with open(args.output_config, "w") as f:
            run_cmd(["./scripts/diffconfig.sh"], cwd=OPENWRT_SRC_DIR, stdout=f)

def setup_source(tag):
    if not os.path.exists(os.path.join(OPENWRT_SRC_DIR, ".git")):
        run_cmd(["git", "clone", REPO_URL, OPENWRT_SRC_DIR])
    else:
        run_cmd(["git", "fetch", "--all", "--prune", "--tags"], cwd=OPENWRT_SRC_DIR)

    run_cmd(["setfacl", "-d", "--set", "u::rwx,g::rx,o::rx", "."], cwd=OPENWRT_SRC_DIR)
    run_cmd(["git", "checkout", "-f", tag], cwd=OPENWRT_SRC_DIR)
    run_cmd(["git", "clean", "-fdx"], cwd=OPENWRT_SRC_DIR)
    run_cmd(["./scripts/feeds", "update", "-a"], cwd=OPENWRT_SRC_DIR)
    run_cmd(["./scripts/feeds", "install", "-a"], cwd=OPENWRT_SRC_DIR)

def handle_interactive(args):
    if args.action == "setup":
        setup_source(args.tag)
    elif args.action == "copy":
        save_config_logic(args)
    sys.exit(0)

def handle_edit(args):
    if args.action == "setup":
        setup_source(args.tag)
        safe_fs_operation(shutil.copyfile, args.input_config, os.path.join(OPENWRT_SRC_DIR, ".config"))
    elif args.action == "defconfig":
        run_cmd(["make", "defconfig"], cwd=OPENWRT_SRC_DIR)
    elif args.action == "copy":
        save_config_logic(args)
    sys.exit(0)

def handle_automated(args):
    setup_source(args.tag)
    safe_fs_operation(shutil.copyfile, args.input_config, os.path.join(OPENWRT_SRC_DIR, ".config"))
    run_cmd(["make", "defconfig"], cwd=OPENWRT_SRC_DIR)

    make_command = ["make"]
    if args.make_args:
        make_command.extend(shlex.split(args.make_args))
    else:
        make_command.append(f"-j{os.cpu_count() or 1}")
    
    make_command.extend(["download", "world"])
    run_cmd(make_command, cwd=OPENWRT_SRC_DIR)

    # Artifact Copying
    images_src_dir = os.path.join(OPENWRT_SRC_DIR, "bin/targets")
    if os.path.exists(images_src_dir):
        safe_fs_operation(os.makedirs, args.output_dir, exist_ok=True)
        target_bin_dir = os.path.join(args.output_dir, "targets")
        if os.path.exists(target_bin_dir):
            safe_fs_operation(shutil.rmtree, target_bin_dir)
        safe_fs_operation(shutil.copytree, images_src_dir, target_bin_dir, symlinks=True)
        # Always save the full config used for the build as build.config
        safe_fs_operation(shutil.copyfile, os.path.join(OPENWRT_SRC_DIR, ".config"), os.path.join(args.output_dir, "build.config"))

def main():
    os.umask(0o022)
    parser = argparse.ArgumentParser(description="OpenWrt Builder Entrypoint")
    subparsers = parser.add_subparsers(dest="mode", required=True)

    # Interactive
    i_p = subparsers.add_parser("interactive")
    i_p.add_argument("--tag", required=True)
    i_p.add_argument("--output-config", default="/build/config")
    i_p.add_argument("--full-config", action="store_true", help="Save full .config instead of diffconfig")
    i_p.add_argument("--action", choices=["setup", "copy"], help=argparse.SUPPRESS)
    i_p.set_defaults(func=handle_interactive)

    # Edit
    e_p = subparsers.add_parser("edit")
    e_p.add_argument("--tag", required=True)
    e_p.add_argument("--input-config", default="/build/config")
    e_p.add_argument("--output-config", default="/build/diffconfig.edited")
    e_p.add_argument("--full-config", action="store_true", help="Save full .config instead of diffconfig")
    e_p.add_argument("--action", choices=["setup", "defconfig", "copy"], help=argparse.SUPPRESS)
    e_p.set_defaults(func=handle_edit)

    # Automated
    a_p = subparsers.add_parser("automated")
    a_p.add_argument("--tag", required=True)
    a_p.add_argument("--input-config", default="/build/config")
    a_p.add_argument("--output-dir", default="/build/images")
    a_p.add_argument("--make-args", default="")
    a_p.set_defaults(func=handle_automated)

    # Cleanup
    c_p = subparsers.add_parser("cleanup")
    c_p.add_argument("--targetclean", action="store_true")
    c_p.add_argument("--dirclean", action="store_true")
    c_p.add_argument("--distclean", action="store_true")
    c_p.set_defaults(func=lambda args: run_cmd(["make", "distclean" if args.distclean else "dircclean" if args.dirclean else "clean"], cwd=OPENWRT_SRC_DIR))

    args = parser.parse_args()
    args.func(args)

if __name__ == "__main__":
    main()
