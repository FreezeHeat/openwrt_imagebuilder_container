# OpenWrt Container for Building Images

A container for managing OpenWrt configurations and builds.

# AI Discolsure
While the idea and the start of the project's scripts were done by human hands, most fixes and now all implementations were done by AI (Specifically Claude and Gemini), the scripts were reviewed and tested by a human.

## Key Features
* **Diffconfig by Default**: Interactive and Edit modes save only the changes relative to the default OpenWrt config, making files easier to manage and version control.
* **Automatic Discovery**: In automated mode, if no input is specified, the script looks for `./build/config` automatically.

## Usage: `build_environment.sh`

```bash
Usage: ./build_environment.sh <MODE> [OPTIONS...]

MODES:
  interactive   Start a fresh config. Saves to 'build/config' as a diffconfig.
  edit          Load an existing config. Saves to 'build/diffconfig.edited'.
  automated     Build images. Defaults to using 'build/config' if present.
  cleanup       Standard 'make clean' routines.
  purge         Removes the Docker image and host cache.

OPTIONS:
  --help                Help for each mode (RECOMMENDED)
  --tag <tag>           Required. OpenWrt git tag (e.g., v23.05.3).
  --full-config         Save the entire .config instead of a diffconfig.
  --input-config <path> Specify a specific config file to load.
  --output-config <path> Specify a specific path to save your config to.
  --make-args '...'     Pass custom arguments to make (e.g., '-j1 V=s').
