#!/usr/bin/env bash
set -euo pipefail

echo "--- Building legacy NVIDIA 340.108 driver from source ---"

# -----------------------------------------------------------------------------
# The 340xx driver packages were removed from RPM Fusion for Fedora 41+.
# We build the official NVIDIA 340.108 installer with the community
# patchset from dkosmari/nvidia-340.108-updated.
#
# DKMS KEY POINT:
# The build container shares the host kernel (e.g. 7.0.0-1020-azure), so
# `uname -r` reports the host kernel, not the Fedora kernel shipped in the
# image. The dkosmari Makefile's `install` target calls `dkms build` and
# `dkms install` without `-k`, so DKMS defaults to `uname -r` and fails.
# We intercept those two commands with a small wrapper on PATH that injects
# `-k $FEDORA_KERNEL`, leaving the upstream Makefile untouched.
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
    git

# 2. Clone the patch repository and apply patches.
WORKDIR="/tmp/nvidia-340-build"
rm -rf "$WORKDIR"
git clone https://github.com/dkosmari/nvidia-340.108-updated.git "$WORKDIR"
cd "$WORKDIR"

./apply-patch.sh

# 3. Detect the Fedora kernel installed in the image.
#
# Preference order:
#   a) the newest kernel whose name contains `.fc<number>.` (Fedora build)
#   b) any kernel that is not the container host kernel from `uname -r`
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

if [ ! -d "/lib/modules/$FEDORA_KERNEL/build" ]; then
    echo "ERROR: /lib/modules/$FEDORA_KERNEL/build is missing." >&2
    echo "  kernel-devel does not match the installed kernel." >&2
    ls -la "/lib/modules/$FEDORA_KERNEL/" >&2 || true
    exit 1
fi

# 4. Install the kernel module via the upstream Makefile, with a dkms
#    wrapper that forces the Fedora kernel on build/install commands.
#
#    `make install` is what creates /usr/src/nvidia-340.108/ and writes the
#    dkms.conf; skipping it leaves DKMS with nothing to build. Running it
#    through the wrapper preserves that setup step while redirecting the
#    kernel target.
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

PATH="/tmp/dkms-wrapper:$PATH" make install

# 5. Install the userspace components (OpenGL libraries, Xorg driver,
#    nvidia-smi, etc.) with the patched installer. The kernel module was
#    already built and installed via DKMS in the previous step.
./NVIDIA-Linux-x86_64-340.108.run \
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
