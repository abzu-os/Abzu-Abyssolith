#!/usr/bin/env bash
set -euo pipefail

echo "--- Installing legacy NVIDIA 340xx driver with LTS kernel ---"

# 1. Enable the COPR repository that provides the long-term kernel.
#    This is required because the 340xx driver cannot be built against
#    the current Fedora kernel.
dnf copr enable -y kwizart/kernel-longterm-6.1

# 2. Install the LTS kernel, its development headers, and the required
#    build tools for the akmod.
dnf install -y \
    kernel-longterm \
    kernel-longterm-devel \
    akmods \
    gcc

# 3. Install the proprietary 340xx driver packages from RPM Fusion.
dnf install -y \
    xorg-x11-drv-nvidia-340xx \
    akmod-nvidia-340xx

# 4. Add kernel arguments to disable Nouveau and enable the
#    NVIDIA kernel mode setting.
#    These are applied to the new LTS kernel.
KARGS_FILE="/usr/lib/bootc/kargs.d/10-nvidia-legacy.toml"
mkdir -p "$(dirname "$KARGS_FILE")"
cat > "$KARGS_FILE" <<'EOF'
kargs = ["rd.driver.blacklist=nouveau", "modprobe.blacklist=nouveau", "nvidia-drm.modeset=1"]
EOF

echo "--- Legacy NVIDIA 340xx installation script complete ---"
