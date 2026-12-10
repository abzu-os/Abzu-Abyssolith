#!/usr/bin/env bash
set -euo pipefail

echo "--- Building legacy NVIDIA 340.108 driver (Debian 340.108-29 patchset) ---"

# -----------------------------------------------------------------------------
# The MichelBoucey patchset lacked the ACPI backports required for kernel 7.3.
# Debian's 340.108-29 backports the ACPI changes from drivers 430.09 and
# 510.85.02 to fix the kernel module build for Linux 7.3.
#
# The Debian patches are written against a directory named `NVIDIA-Linux/`.
# The NVIDIA installer extracts itself into `NVIDIA-Linux-x86_64-340.108/`,
# so the directory is renamed after extraction to match the patch headers.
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
    dpkg-dev \
    patch

# 2. Download the official NVIDIA installer and extract it.
WORKDIR="/tmp/nvidia-340-build"
rm -rf "$WORKDIR"
mkdir -p "$WORKDIR"
cd "$WORKDIR"

NVIDIA_RUN="NVIDIA-Linux-x86_64-340.108.run"
wget -q -O "$NVIDIA_RUN" \
    "https://us.download.nvidia.com/XFree86/Linux-x86_64/340.108/NVIDIA-Linux-x86_64-340.108.run"
chmod +x "$NVIDIA_RUN"
./"$NVIDIA_RUN" --extract-only

# Rename to match the directory name used by the Debian patch headers.
mv NVIDIA-Linux-x86_64-340.108 NVIDIA-Linux
NV_SRC="NVIDIA-Linux"

# 3. Download the Debian source package and extract its patches.
DEB_VERSION="340.108-29"
POOL="https://deb.debian.org/debian/pool/non-free/n/nvidia-graphics-drivers-legacy-340xx"
wget -q "${POOL}/nvidia-graphics-drivers-legacy-340xx_${DEB_VERSION}.dsc"
wget -q "${POOL}/nvidia-graphics-drivers-legacy-340xx_${DEB_VERSION}.debian.tar.xz"
tar -xf "nvidia-graphics-drivers-legacy-340xx_${DEB_VERSION}.debian.tar.xz"

# 4. Apply every Debian patch in order.
#
# Patches are applied from WORKDIR with -p1, so the header
#     --- a/NVIDIA-Linux/path/to/file
# resolves to
#     NVIDIA-Linux/path/to/file
# which now exists after the rename.
#
# Cosmetic patches (man pages) are allowed to fail — they do not affect the
# kernel module. Kernel-relevant patches must succeed; if one fails, the
# script aborts with a clear message rather than letting DKMS fail later
# with a less informative error.
PATCH_FAILED=""
for patch_file in $(find debian/patches -name '*.patch' | sort); do
    patch_name="$(basename "$patch_file")"

    # Determine whether this patch touches anything other than docs.
    if grep -qE '^--- a/NVIDIA-Linux/' "$patch_file" \
       && ! grep -E '^--- a/NVIDIA-Linux/' "$patch_file" \
              | grep -vqE '\.(1|3|html|txt|md)$'; then
        echo "  Skipping ${patch_name} (documentation only)"
        continue
    fi

    echo "  Applying ${patch_name}..."
    if ! patch -p1 --batch --forward --no-backup-if-mismatch < "$patch_file"; then
        PATCH_FAILED="${PATCH_FAILED} ${patch_name}"
        echo "  ERROR: ${patch_name} did not apply cleanly" >&2
    fi
done

if [ -n "$PATCH_FAILED" ]; then
    echo "ERROR: the following non-documentation patches failed to apply:" >&2
    for p in $PATCH_FAILED; do
        echo "    $p" >&2
    done
    echo "This means the Debian 340.108-29 patches do not match this installer" >&2
    echo "or this kernel. The build cannot proceed without them." >&2
    exit 1
fi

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

# 6. DKMS wrapper forcing the Fedora kernel on build/install.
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

# 8. Install the userspace components from the patched installer.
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
