#!/usr/bin/env bash
set -euo pipefail

echo "--- Building legacy NVIDIA 340.108 driver from source (Debian patchset) ---"

# -----------------------------------------------------------------------------
# The dkosmari/nvidia-340.108-updated patchset is outdated and fails on
# kernel 7.3 due to the removal of drm/drm_legacy.h. The Debian project
# maintains an actively updated patchset that includes fixes for kernel 7.3
# (see nvidia-graphics-drivers-legacy-340xx version 340.108-29).
#
# This script uses the Debian patchset, which is the most reliable source
# for compatibility with modern kernels.
# -----------------------------------------------------------------------------

# 1. Build dependencies.
dnf install -y --exclude=nvidia-driver-common \
    dkms \
    gcc \
    make \
    kernel-devel \
    kernel-headers \
    libglvnd-devel \
    xorg-x11-server-devel \
    git \
    patch

# 2. Clone the Debian patchset repository and apply patches.
WORKDIR="/tmp/nvidia-340-build"
rm -rf "$WORKDIR"
git clone https://salsa.debian.org/nvidia-team/nvidia-graphics-driver.git "$WORKDIR"
cd "$WORKDIR"

# Checkout the branch for the 340xx series.
git checkout 340xx/main

# The apply-patch.sh script downloads the official NVIDIA installer and
# applies the Debian patches. It is located in the debian/ directory.
./debian/scripts/apply-patch.sh

# 3. Detect the Fedora kernel installed in the image.
HOST_KERNEL="$(uname -r)"
FEDORA_KERNEL=""

for kdir in /lib/modules/*; do
    [ -d "$kdir" ] || continue
    kver="$(basename "$kdir")"
    [ "$kver" = "$HOST_KERNEL" ] && continue
    if echo "$kver" | grep -qE '\.fc[0-9]+\.'; then
        FEDORA_KERNEL="$kver"
    fi
done

if [ -z "$FEDORA_KERNEL" ]; then
    FEDORA_KERNEL=$(ls /lib/modules/ \
        | grep -v -F "$HOST_KERNEL" \
        | sort -V \
        | tail -1 || true)
fi

if [ -z "$FEDORA_KERNEL" ]; then
    echo "ERROR: could not determine the Fedora kernel version." >&2
    ls -la /lib/modules/ >&2 || true
    echo "  uname -r reports (host kernel, ignored): $HOST_KERNEL" >&2
    exit 1
fi

echo "Building kernel module for Fedora kernel: $FEDORA_KERNEL"

# 4. Install the kernel module via the Debian build system, with a dkms
#    wrapper that forces the Fedora kernel on build/install commands.
REAL_DKMS="$(command -v dkms)"
mkdir -p /tmp/dkms-wrapper
cat > /tmp/dkms-wrapper/dkms <<WRAPPER
#!/bin/bash
case "\$1" in
    build|install)
        has_k=0
        for arg in "\$@"; do
            if [ "\$arg" = "-k" ] || [ "\$arg" = "--kernelver" ] || [[ "\$arg" == --kernelver=* ]]; then
                has_k=1
                break
            fi
        done
        if [ "\$has_k" = "0" ]; then
            exec "$REAL_DKMS" "\$@" -k "$FEDORA_KERNEL"
        fi
        ;;
esac
exec "$REAL_DKMS" "\$@"
WRAPPER
chmod +x /tmp/dkms-wrapper/dkms

# Run the Debian build scripts. The 'debian/rules' system is complex; a
# simpler approach is to use the generated installer.
# The apply-patch.sh script creates a patched NVIDIA installer.
# Run it with --dkms to build the kernel module via DKMS.
PATH="/tmp/dkms-wrapper:$PATH" ./NVIDIA-Linux-x86_64-340.108.run \
    --dkms \
    --no-drm \
    --no-x-check \
    --no-nouveau-check \
    --silent

# 5. Blacklist Nouveau via bootc kargs.
KARGS_FILE="/usr/lib/bootc/kargs.d/10-nvidia-legacy.toml"
mkdir -p "$(dirname "$KARGS_FILE")"
cat > "$KARGS_FILE" <<'EOF'
kargs = ["rd.driver.blacklist=nouveau", "modprobe.blacklist=nouveau"]
EOF

# 6. Clean up.
cd /
rm -rf "$WORKDIR" /tmp/dkms-wrapper

echo "--- Legacy NVIDIA 340.108 driver installation complete ---"
echo "NOTE: Secure Boot must be disabled for the unsigned kernel module to load."
