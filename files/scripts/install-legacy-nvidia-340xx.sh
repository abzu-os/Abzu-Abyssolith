#!/usr/bin/env bash
set -euo pipefail

echo "--- Building legacy NVIDIA 340.108 driver from source ---"

# -----------------------------------------------------------------------------
# The 340xx driver packages were removed from RPM Fusion for Fedora 41+ and
# are considered dead upstream. The only path forward is to build the
# official NVIDIA 340.108 installer with a community-maintained patchset
# that makes it compatible with modern kernels.
# -----------------------------------------------------------------------------

# 1. Install the build dependencies for the kernel module and the userspace
#    components. dkms handles the module build and rebuilds it on kernel
#    updates, which is the most maintainable approach.
dnf install -y \
    dkms \
    gcc \
    make \
    kernel-devel \
    kernel-headers \
    libglvnd-devel \
    xorg-x11-server-devel \
    xorg-x11-drv-nvidia-libs \
    git

# 2. Clone the patch repository and build the kernel module.
WORKDIR="/tmp/nvidia-340-build"
rm -rf "$WORKDIR"
git clone https://github.com/dkosmari/nvidia-340.108-updated.git "$WORKDIR"
cd "$WORKDIR"

# The apply-patch.sh script downloads the official NVIDIA installer and
# patches it. The Makefile then builds and installs the kernel module via
# DKMS (the recommended path).
./apply-patch.sh
make install

# 3. Run the patched installer with --no-kernel-module to install the
#    userspace components (OpenGL libraries, Xorg driver, nvidia-smi, etc.).
#    --no-drm is used because the 340xx driver does not support kernel
#    mode setting on modern kernels; Xorg will handle modesetting instead.
./NVIDIA-Linux-x86_64-340.108.run \
    --no-kernel-module \
    --no-drm \
    --no-x-check \
    --no-nouveau-check \
    --silent

# 4. Add kernel arguments to blacklist Nouveau so it does not claim the GPU
#    before the NVIDIA driver loads.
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
