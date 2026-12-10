#!/usr/bin/env bash
set -euo pipefail

echo "--- Building legacy NVIDIA 340.108 driver (Debian + 7.3 ACPI patch) ---"

# -----------------------------------------------------------------------------
# Kernel 7.3 removed struct acpi_driver and acpi_bus_register_driver.
# The Debian 340.108-29 patches handle screen_info and DRM changes but not
# this ACPI change. The Slackware legacy390 patchset includes a targeted
# kernel-7.3.patch that stubs out the ACPI driver on 7.3+.
#
# The patch header paths are kernel/nvidia/nv-acpi.c, which means the driver
# source lives under a kernel/ subdirectory inside the extracted installer.
# The script probes -p0..-p3 to find the correct strip level rather than
# assuming one.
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

# 4. Apply every Debian patch from WORKDIR with -p1. The Debian headers are
#    a/NVIDIA-Linux/... and b/NVIDIA-Linux/..., so -p1 from WORKDIR resolves
#    to NVIDIA-Linux/... which exists after the rename.
PATCH_FAILED=""
for patch_file in $(find debian/patches -name '*.patch' | sort); do
    patch_name="$(basename "$patch_file")"
    if grep -qE '^--- a/NVIDIA-Linux/' "$patch_file" \
       && ! grep -E '^--- a/NVIDIA-Linux/' "$patch_file" \
              | grep -vqE '\.(1|3|html|txt|md)$'; then
        echo "  Skipping ${patch_name} (documentation only)"
        continue
    fi
    echo "  Applying ${patch_name}..."
    if ! patch -p1 --batch --forward --no-backup-if-mismatch < "$patch_file"; then
        PATCH_FAILED="${PATCH_FAILED} ${patch_name}"
    fi
done
if [ -n "$PATCH_FAILED" ]; then
    echo "ERROR: Debian patches failed to apply:" >&2
    for p in $PATCH_FAILED; do echo "    $p" >&2; done
    exit 1
fi

# 5. Apply the kernel 7.3 ACPI patch, probing strip levels.
echo "  Fetching kernel-7.3-acpi.patch..."
SLACK_PATCH_URL="https://git.slackware.nl/slackbuilds/plain/system/nvidia-legacy390-kernel/patches/kernel-7.3.patch?h=willysr&id=5d72082cac4a922115d5ad4892a6b2fb7ffb93e2"
wget -q -O "$WORKDIR/kernel-7.3-acpi.patch" "$SLACK_PATCH_URL"

# Verify the download is a diff, not an HTML error page.
if ! head -1 "$WORKDIR/kernel-7.3-acpi.patch" | grep -q '^diff '; then
    echo "ERROR: kernel-7.3-acpi.patch is not a valid diff." >&2
    echo "  First 5 lines:" >&2
    head -5 "$WORKDIR/kernel-7.3-acpi.patch" >&2 || true
    exit 1
fi

# Probe -p0..-p3 to find the strip level that resolves the patch headers.
ACPI_APPLIED=0
for p in 0 1 2 3; do
    if ( cd "$NV_SRC" && patch -p"$p" --batch --forward --dry-run \
            --no-backup-if-mismatch < "$WORKDIR/kernel-7.3-acpi.patch" ) \
            >/dev/null 2>&1; then
        echo "  ACPI patch applies with -p$p from $NV_SRC"
        ( cd "$NV_SRC" && patch -p"$p" --batch --forward \
              --no-backup-if-mismatch < "$WORKDIR/kernel-7.3-acpi.patch" )
        ACPI_APPLIED=1
        break
    fi
done

if [ "$ACPI_APPLIED" != "1" ]; then
    echo "ERROR: kernel-7.3-acpi.patch did not apply at any strip level." >&2
    echo "  nv-acpi.c locations found under $NV_SRC:" >&2
    find "$NV_SRC" -name 'nv-acpi.c' >&2 || true
    echo "  Patch header:" >&2
    head -5 "$WORKDIR/kernel-7.3-acpi.patch" >&2 || true
    exit 1
fi

# 6. Detect the Fedora kernel installed in the image.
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
    FEDORA_KERNEL=$(ls /lib/modules/ | grep -v -F "$HOST_KERNEL" | sort -V | tail -1 || true)
fi
if [ -z "$FEDORA_KERNEL" ]; then
    echo "ERROR: could not determine the Fedora kernel version." >&2
    ls -la /lib/modules/ >&2 || true
    exit 1
fi
echo "Building kernel module for Fedora kernel: $FEDORA_KERNEL"

# 7. DKMS wrapper forcing the Fedora kernel on build/install.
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

# 8. Copy the patched source into the DKMS tree and build.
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

# 9. Install the userspace components.
./"$NV_SRC"/nvidia-installer \
    --no-kernel-module \
    --no-drm \
    --no-x-check \
    --no-nouveau-check \
    --silent

# 10. Blacklist Nouveau.
KARGS_FILE="/usr/lib/bootc/kargs.d/10-nvidia-legacy.toml"
mkdir -p "$(dirname "$KARGS_FILE")"
cat > "$KARGS_FILE" <<'EOF'
kargs = ["rd.driver.blacklist=nouveau", "modprobe.blacklist=nouveau"]
EOF

# 11. Clean up.
cd /
rm -rf "$WORKDIR" /tmp/dkms-wrapper

echo "--- Legacy NVIDIA 340.108 driver installation complete ---"
echo "NOTE: Secure Boot must be disabled for the unsigned kernel module to load."
