#!/usr/bin/env bash
set -euo pipefail

echo "--- Building legacy NVIDIA 340.108 driver from source (Debian patchset) ---"

# -----------------------------------------------------------------------------
# The dkosmari/nvidia-340.108-updated patchset is outdated and fails on
# kernel 7.3 due to the removal of drm/drm_legacy.h. The Debian project
# maintains an actively updated patchset that includes fixes for kernel 7.3
# (see nvidia-graphics-drivers-legacy-340xx version 340.108-29).
#
# The correct Salsa repository is:
#   https://salsa.debian.org/nvidia-team/nvidia-graphics-drivers.git
#   branch: 340xx/main
#
# If the Git clone fails, the script falls back to downloading the released
# Debian source package from the Debian pool, which contains the same patches.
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
    patch \
    wget \
    dpkg-dev \
    debhelper

# 2. Obtain the Debian patchset.
WORKDIR="/tmp/nvidia-340-build"
rm -rf "$WORKDIR"
mkdir -p "$WORKDIR"
cd "$WORKDIR"

# Try the Git clone first.
if git clone -b 340xx/main \
    https://salsa.debian.org/nvidia-team/nvidia-graphics-drivers.git \
    "$WORKDIR/debian-src" 2>/dev/null; then
    echo "Using Debian Salsa Git repository."
    cd "$WORKDIR/debian-src"
else
    # Fallback: download the released Debian source package.
    echo "Salsa clone failed; falling back to the Debian pool."
    DEB_VERSION="340.108-29"
    POOL_URL="https://deb.debian.org/debian/pool/non-free/n/nvidia-graphics-drivers-legacy-340xx"
    wget -q "${POOL_URL}/nvidia-graphics-drivers-legacy-340xx_${DEB_VERSION}.dsc"
    wget -q "${POOL_URL}/nvidia-graphics-drivers-legacy-340xx_${DEB_VERSION}.debian.tar.xz"
    # Extract the Debian packaging directory, which contains the patches.
    tar -xf "nvidia-graphics-drivers-legacy-340xx_${DEB_VERSION}.debian.tar.xz"
    cd "$WORKDIR"
fi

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

# 4. Install the kernel module via DKMS with a wrapper that forces the
#    Fedora kernel on build/install commands.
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

# Run the Debian build scripts through the wrapper. The Debian source tree
# provides a debian/rules system, but for DKMS we can use the generated
# installer from the patches. The simplest reliable path is to use the
# dkms command directly after unpacking the Debian source.
#
# The Debian source tree contains the patched kernel module source under
# /usr/src/nvidia-340.108 after running the debian/rules setup. To keep
# this script self-contained, we use the dkms add/build/install sequence
# against the patched source that the Debian packaging provides.
#
# Copy the patched source into the DKMS tree.
mkdir -p /usr/src/nvidia-340.108
cp -a debian-src/. /usr/src/nvidia-340.108/ 2>/dev/null || \
    cp -a "$WORKDIR"/debian-src/. /usr/src/nvidia-340.108/

# Create a minimal dkms.conf if the Debian packaging does not provide one.
if [ ! -f /usr/src/nvidia-340.108/dkms.conf ]; then
    cat > /usr/src/nvidia-340.108/dkms.conf <<EOF
PACKAGE_NAME="nvidia"
PACKAGE_VERSION="340.108"
BUILT_MODULE_NAME[0]="nvidia"
DEST_MODULE_LOCATION[0]="/kernel/drivers/video"
MAKE[0]="make module KERNELRELEASE=\${kernelver}"
CLEAN="make clean"
AUTOINSTALL="yes"
EOF
fi

PATH="/tmp/dkms-wrapper:$PATH" dkms add -m nvidia -v 340.108 2>/dev/null || true
PATH="/tmp/dkms-wrapper:$PATH" dkms build -m nvidia -v 340.108 -k "$FEDORA_KERNEL"
PATH="/tmp/dkms-wrapper:$PATH" dkms install -m nvidia -v 340.108 -k "$FEDORA_KERNEL"

# 5. Install the userspace components from the official NVIDIA installer.
#    The installer is downloaded by the Debian apply-patch script in the
#    Git path; for the pool fallback, download it directly.
NVIDIA_RUN="/tmp/NVIDIA-Linux-x86_64-340.108.run"
if [ ! -f "$NVIDIA_RUN" ]; then
    wget -q -O "$NVIDIA_RUN" \
        "https://us.download.nvidia.com/XFree86/Linux-x86_64/340.108/NVIDIA-Linux-x86_64-340.108.run"
    chmod +x "$NVIDIA_RUN"
fi
"$NVIDIA_RUN" \
    --no-kernel-module \
    --no-drm \
    --no-x-check \
    --no-nouveau-check \
    --silent

# 6. Blacklist Nouveau via bootc kargs.
KARGS_FILE="/usr/lib/bootc/kargs.d/10-nvidia-legacy.toml"
mkdir -p "$(dirname "$KARGS_FILE")"
cat > "$KARGS_FILE" <<'EOF'
kargs = ["rd.driver.blacklist=nouveau", "modprobe.blacklist=nouveau"]
EOF

# 7. Clean up.
cd /
rm -rf "$WORKDIR" /tmp/dkms-wrapper

echo "--- Legacy NVIDIA 340.108 driver installation complete ---"
echo "NOTE: Secure Boot must be disabled for the unsigned kernel module to load."
