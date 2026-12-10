#!/usr/bin/env bash
set -euo pipefail

echo "--- Building legacy NVIDIA 340.108 driver from source (MichelBoucey patchset) ---"

# -----------------------------------------------------------------------------
# The Debian patchset did not resolve the kernel 7.3 compilation failure on
# Fedora. The MichelBoucey/nvidia-340xx repository is actively maintained and
# includes a dedicated 0022-kernel-7.3.patch, making it the most likely source
# of a successful build on the 7.3.8 Fedora kernel.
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

# 2. Clone the MichelBoucey patchset.
WORKDIR="/tmp/nvidia-340-build"
rm -rf "$WORKDIR"
git clone https://github.com/MichelBoucey/nvidia-340xx.git "$WORKDIR"
cd "$WORKDIR"

# 3. Download the official NVIDIA installer. The patchset expects the
#    installer to be present in the build directory.
NVIDIA_RUN="NVIDIA-Linux-x86_64-340.108.run"
if [ ! -f "$NVIDIA_RUN" ]; then
    wget -q -O "$NVIDIA_RUN" \
        "https://us.download.nvidia.com/XFree86/Linux-x86_64/340.108/NVIDIA-Linux-x86_64-340.108.run"
    chmod +x "$NVIDIA_RUN"
fi

# 4. Unpack the installer and apply every patch in order.
#    The MichelBoucey repository provides numbered patches (0001, 0002, ...,
#    0022-kernel-7.3.patch). Applying them in sequence is the intended method.
./"$NVIDIA_RUN" --extract-only
NV_SRC="NVIDIA-Linux-x86_64-340.108"

for patch_file in $(ls [0-9][0-9][0-9][0-9]-*.patch | sort); do
    echo "Applying ${patch_file}..."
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
    echo "  uname -r reports (host kernel, ignored): $HOST_KERNEL" >&2
    exit 1
fi

echo "Building kernel module for Fedora kernel: $FEDORA_KERNEL"

# 6. Install the kernel module via DKMS with a wrapper that forces the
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

# The MichelBoucey patchset is designed for direct module compilation. We
# copy the patched source into the DKMS tree and run the DKMS commands
# through the wrapper so the module is built for the Fedora kernel.
mkdir -p /usr/src/nvidia-340.108
cp -a "$NV_SRC"/. /usr/src/nvidia-340.108/

# Create a minimal dkms.conf if the patchset does not provide one.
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

# 7. Install the userspace components from the official NVIDIA installer.
#    The installer is already extracted and patched.
./"$NV_SRC"/nvidia-installer \
    --no-kernel-module \
    --no-drm \
    --no-x-check \
    --no-nouveau-check \
    --silent

# 8. Blacklist Nouveau via bootc kargs.
KARGS_FILE="/usr/lib/bootc/kargs.d/10-nvidia-legacy.toml"
mkdir -p "$(dirname "$KARGS_FILE")"
cat > "$KARGS_FILE" <<'EOF'
kargs = ["rd.driver.blacklist=nouveau", "modprobe.blacklist=nouveau"]
EOF

# 9. Clean up.
cd /
rm -rf "$WORKDIR" /tmp/dkms-wrapper

echo "--- Legacy NVIDIA 340.108 driver installation complete ---"
echo "NOTE: Secure Boot must be disabled for the unsigned kernel module to load."
