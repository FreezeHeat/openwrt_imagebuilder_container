# Base environment with build dependencies
FROM debian:stable-slim as openwrt-environment
# Invalidate cache for new packages
# (this causes the image to re-run apt-get commands)
ARG CACHEBUST=1
# Non-interactive shell for apt (including apt-get)
ARG DEBIAN_FRONTEND=noninteractive
# Update + upgrade packages and install dependencies in a single layer
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    clang \
    flex \
    bison \
    g++ \
    gawk \
    gcc-multilib \
    g++-multilib \
    gettext \
    git \
    libncurses5-dev \
    libssl-dev \
    python3 \
    python3-setuptools \
    rsync \
    swig \
    unzip \
    zlib1g-dev \
    file \
    wget \
    acl \
    ca-certificates \
    && apt-get full-upgrade -y \
    && apt-get autoremove -y \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

# Define the working directory and set up the non-root user
ARG OPENWRT_DIR='/openwrt-src'
# Add a system-user, with no log entries and directory permissions
# -r system | -U same name user group | -d set home directory
RUN mkdir -p ${OPENWRT_DIR} \
    && useradd --no-log-init -r -U -d ${OPENWRT_DIR} openwrt \
    && chown -R openwrt:openwrt ${OPENWRT_DIR}

WORKDIR ${OPENWRT_DIR}
USER openwrt
# Required for git commands to work on a different filesystem/mountpoint
ENV GIT_DISCOVERY_ACROSS_FILESYSTEM=1
# The umask 022 is set in the entrypoint, 
# as it needs to apply to the running process.

# Final Builder image
FROM openwrt-environment as openwrt-builder

# Add the entrypoint script
COPY --chown=openwrt:openwrt build_openwrt.py /usr/local/bin/
# --- NEW: Copy the new Bash entrypoint and set permissions ---
COPY --chown=openwrt:openwrt entrypoint.sh /usr/local/bin/
RUN chmod +x /usr/local/bin/build_openwrt.py /usr/local/bin/entrypoint.sh
# -----------------------------------------------------------

# Set the ENTRYPOINT to our new script
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
# Default CMD still shows help, which the entrypoint.sh passes to Python
CMD ["--help"]
