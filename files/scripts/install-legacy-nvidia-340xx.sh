#!/usr/bin/env bash
set -euo pipefail

echo "--- Building legacy NVIDIA 340.108 driver (Debian 340.108-29 patchset) ---"

# -----------------------------------------------------------------------------
# The MichelBoucey patchset lacks the ACPI backports required for kernel 7.3.
# Debian's 340.108-29 release explicitly backports the ACPI changes from
# drivers 430.09 and 510.85.02 to fix the kernel module build for Linux 7.3.
# We download the Debian source package, extract the patches, and apply them
# to the official NVIDIA installer before building with DKMS.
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
    wget \
    dpkg-dev

# 2. Download the official NVIDIA installer.
WORKDIR="/tmp/nvidia-340-build"
rm -rf "$WORKDIR"
mkdir -p "$WORKDIR"
cd "$WORKDIR"

NVIDIA_RUN="NVIDIA-Linux-x86_64-340.108.run"
wget -q -O "$NVIDIA_RUN" \
    "https://us.download.nvidia.com/XFree86/Linux-x86_64/340.108/NVIDIA-Linux-x86_64-340.108.run"
chmod +x "$NVIDIA_RUN"
./"$NVIDIA_RUN" --extract-only
NV_SRC="NVIDIA-Linux-x86_64-340.108"

# 3. Download the Debian source package (340.108-29) and extract its patches.
DEB_VERSION="340.108-29"
POOL="https://deb.debian.org/debian/pool/non-free/n/nvidia-graphics-drivers-legacy-340xx"
wget -q "${POOL}/nvidia-graphics-drivers-legacy-340xx_${DEB_VERSION}.dsc"
wget -q "${POOL}/nvidia-graphics-drivers-legacy-340xx_${DEB_VERSION}.debian.tar.xz"
tar -xf "nvidia-graphics-drivers-legacy-340xx_${DEB_VERSION}.debian.tar.xz"

# 4. Apply every Debian patch in sequence.
for patch_file in $(ls debian/patches/*.patch | sort); do
    echo "Applying $(basename "$patch_file")..."
    patch -d "$NV_SRC" -p1 < "$patch_file"
done

# 5. Detect the Fedora kernel installed in the image.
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
    exit 1
fi

echo "Building kernel module for Fedora kernel: $FEDORA_KERNEL"

# 6. DKMS wrapper to force the Fedora kernel on build/install.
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

# 7. Copy the patched source into the DKMS tree and build.
mkdir -p /usr/src/nvidia-340.108
cp -a "$NV_SRC"/. /usr/src/nvidia-340.108/

cat > /usr/src/nvidia-340.108/dkms.conf <<EOF
PACKAGE_NAME="nvidia"
PACKAGE_VERSION="340.108"
BUILT_MODULE_NAME[0]="nvidia"
DEST_MODULE_LOCATION[0]="/kernel/drivers/video"
MAKE[0]="make module KERNELRELEASE=\${kernelver}"
CLEAN="make clean"
AUTOINSTALL="yes"
EOF

PATH="/tmp/dkms-wrapper:$PATH" dkms add -m nvidia -v 340.108 2>/dev/null || true
PATH="/tmp/dkms-wrapper:$PATH" dkms build -m nvidia -v 340.108 -k "$FEDORA_KERNEL"
PATH="/tmp/dkms-wrapper:$PATH" dkms install -m nvidia -v 340.108 -k "$FEDORA_KERNEL"

# 8. Install the userspace components.
./"$NV_SRC"/nvidia-installer \
    --no-kernel-module \
    --no-drm \
    --no-x-check \
    --no-nouveau-check \
    --silent

# 9. Blacklist Nouveau.
KARGS_FILE="/usr/lib/bootc/kargs.d/10-nvidia-legacy.toml"
mkdir -p "$(dirname "$KARGS_FILE")"
cat > "$KARGS_FILE" <<'EOF'
kargs = ["rd.driver.blacklist=nouveau", "modprobe.blacklist=nouveau"]
EOF

# 10. Clean up.
cd /
rm -rf "$WORKDIR" /tmp/dkms-wrapper

echo "--- Legacy NVIDIA 340.108 driver installation complete ---"
echo "NOTE: Secure Boot must be disabled for the unsigned kernel module to load."
