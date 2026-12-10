#!/usr/bin/env bash
set -euo pipefail

echo "--- Building legacy NVIDIA 340.108 driver from source ---"

# -----------------------------------------------------------------------------
# The 340xx driver packages were removed from RPM Fusion for Fedora 41+.
# We build the official NVIDIA 340.108 installer with the community
# patchset from dkosmari/nvidia-340.108-updated.
#
# The RPM Fusion package `xorg-x11-drv-nvidia-libs` is NOT installed,
# because it conflicts with `nvidia-driver-common` from NVIDIA's CUDA
# repository (or negativo17/terra), which is already present in the base
# image. The patched installer provides the required userspace libraries.
# -----------------------------------------------------------------------------

# 1. Install build dependencies. `--exclude=nvidia-driver-common` is a
#    belt-and-braces guard against any transitive pull of the conflicting
#    package.
dnf install -y --exclude=nvidia-driver-common \
    dkms \
    gcc \
    make \
    kernel-devel \
    kernel-headers \
    libglvnd-devel \
    xorg-x11-server-devel \
    git

# 2. Clone the patch repository and build the kernel module via DKMS.
WORKDIR="/tmp/nvidia-340-build"
rm -rf "$WORKDIR"
git clone https://github.com/dkosmari/nvidia-340.108-updated.git "$WORKDIR"
cd "$WORKDIR"

./apply-patch.sh
make install

# 3. Run the patched installer to install the userspace components
#    (OpenGL libraries, Xorg driver, nvidia-smi, etc.).
#    --no-kernel-module   : DKMS already built the module.
#    --no-drm             : 340xx does not support KMS on modern kernels.
#    --no-x-check         : X is not running in the build container.
#    --no-nouveau-check   : Nouveau is blacklisted via kargs.
#    --silent             : suppress the interactive UI.
./NVIDIA-Linux-x86_64-340.108.run \
    --no-kernel-module \
    --no-drm \
    --no-x-check \
    --no-nouveau-check \
    --silent

# 4. Blacklist Nouveau via bootc kargs.
KARGS_FILE="/usr/lib/bootc/kargs.d/10-nvidia-legacy.toml"
mkdir -p "$(dirname "$KARGS_FILE")"
cat > "$KARGS_FILE" <<'EOF'
kargs = ["rd.driver.blacklist=nouveau", "modprobe.blacklist=nouveau"]
EOF

# 5. Clean up the build directory.
cd /
rm -rf "$WORKDIR"

echo "--- Legacy NVIDIA 340.108 driver installation complete ---"
echo "NOTE: Secure Boot must be disabled for the unsigned kernel module to load."
