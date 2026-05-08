# OpenWrt Container for Building Images

A container environment for managing OpenWrt configurations and builds.

## AI Disclosure

While the project's foundation was laid by human hands, the majority of fixes and feature implementations were executed by AI (specifically Claude and Gemini). All scripts have been human-reviewed and tested.

## Key Features

* **Diffconfig by Default**: Interactive and Edit modes save only the changes relative to the default OpenWrt config (using `./scripts/diffconfig.sh`), making files version-control friendly.
* **Automatic Discovery**: In `automated` or `edit` modes, if no `--input-config` is provided, the script automatically looks for `./build/config` on your host.
* **TTY Handling**: Interactive modes correctly hand over the terminal to `menuconfig`, then return to Python for post-processing.

---

## Usage: `build_environment.sh`

```bash
./build_environment.sh <MODE> [OPTIONS...]

```

### Global Options

* **`--help`**: Passing this anywhere will trigger the Python help menu for that specific mode.
* **`purge`**: (Stand-alone mode) Deletes the Docker image, source cache, and build directory.

---

### Modes & Specific Options

| Mode | Purpose | Key Options |
| --- | --- | --- |
| **`interactive`** | Start a fresh configuration from scratch. | `--tag` (Required), `--output-config` (Default: `/build/config`), `--full-config` |
| **`edit`** | Load an existing config to modify it. | `--tag` (Required), `--input-config` (Default: `/build/config`), `--output-config` (Default: `/build/diffconfig.edited`), `--full-config` |
| **`automated`** | Run a full non-interactive build. | `--tag` (Required), `--input-config` (Default: `/build/config`), `--output-dir` (Default: `/build/images`), `--make-args` |
| **`cleanup`** | Clean the source directory. | `--targetclean`, `--dirclean`, `--distclean` |

#### Option Definitions

* **`--tag <tag>`**: Required. The specific OpenWrt git tag to check out (e.g., `v23.05.3`), **CHECK THE TAGS AVAILABLE TAGS BEFORE YOU USE THIS!**
* **`--full-config`**: If flagged, saves the entire `.config` file (~4000+ lines) instead of a minimal diffconfig.
* **`--input-config <path>`**: Path to the config file you want to load. If the path is outside `./build`, the script will copy it in for you.
* **`--output-config <path>`**: Specify a specific path to save your generated config to.
* **`--output-dir <path>`**: (Automated only) Directory to copy built images and the final `build.config` to.
* **`--make-args '...'`**: Pass custom arguments to the final `make` command (e.g., `'-j1 V=s'`).
* **`--targetclean` / `--dirclean` / `--distclean**`: (Cleanup only) Mutually exclusive levels of cleaning, from target-specific to complete source obliteration.

---

## Example Workflows

**1. Create a new minimal configuration:**

```bash
./build_environment.sh interactive --tag v25.12.3

```

**2. Update an existing config and save as a full file:**

```bash
./build_environment.sh edit --tag v25.12.3 --input-config ./my_configs/custom_diff --full-config

```

**3. Build a production image with verbose logging:**

```bash
./build_environment.sh automated --tag v25.12.3 --make-args 'V=s -j1'

```
