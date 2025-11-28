# OpenWrt Container for building images from SDK
A more or less friendly container which allows you to:

* Create configuration files with `make menconfig`
* Edit configuration files with `make menuconfig`
* Automatically build an image with a provided `.config` file
* Clean up the build environment
* Purge the container itself (for a re-build)

This does requires knowledge of how to use the Image Builder and its menu

## `build_environment.sh`
Wrapper script for the container

```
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
```

NOTE: The script has a readonly `NUM_CPUS=4` which you can change according to your system

## `Dockerfile`
* The Docker container itself, it's based on debian-slim
* The container uses the host's `~/.cache/openwrt-src` directory to store the build files
* The `build` directory is used as the target of export for `.config` files and built images

## `entrypoint.sh`
This script is copied over to the container and is required for `make
menuconfig` to work

## `build_openwrt.py`
The main logic, which automates everything inside the container
