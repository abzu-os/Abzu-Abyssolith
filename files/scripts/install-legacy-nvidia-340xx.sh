#!/usr/bin/env bash
set -euo pipefail

echo "--- Installing legacy NVIDIA 340xx driver with LTS kernel ---"

# --- Configuration ---
LTS_COPR="cl-jeremy/kernel-longterm-6.12"
LTS_KERNEL_PKG="kernel-longterm"
LTS_KERNEL_DEVEL="kernel-longterm-devel"

# --- Helper Function to Report Failure ---
fail_with_fallback_instructions() {
    echo "ERROR: The automated COPR installation path failed." >&2
    echo "       This most likely means the COPR project '${LTS_COPR}' has not yet" >&2
    echo "       been updated for this new Fedora release." >&2
    echo "" >&2
    echo "ACTION REQUIRED:" >&2
    echo "  1. Check the COPR project page for '${LTS_COPR}' to see if a build" >&2
    echo "     for this Fedora version is available." >&2
    echo "  2. If not, you must switch to the source-build fallback strategy." >&2
    echo "     This involves building the LTS kernel and the patched NVIDIA" >&2
    echo "     driver from source. See the script's comments for guidance." >&2
    exit 1
}

# --- Tier 1: Attempt the COPR Path ---
echo "--- Attempting to use the LTS kernel COPR (${LTS_COPR}) ---"
if ! dnf copr enable -y "${LTS_COPR}"; then
    fail_with_fallback_instructions
fi

echo "--- Installing LTS kernel and akmods from COPR ---"
if ! dnf install -y \
    "${LTS_KERNEL_PKG}" \
    "${LTS_KERNEL_DEVEL}" \
    akmods \
    gcc; then
    echo "ERROR: Failed to install LTS kernel packages from the COPR." >&2
    fail_with_fallback_instructions
fi

echo "--- Installing proprietary 340xx driver packages ---"
if ! dnf install -y \
    xorg-x11-drv-nvidia-340xx \
    akmod-nvidia-340xx; then
    echo "ERROR: Failed to install NVIDIA 340xx packages from RPM Fusion." >&2
    echo "       The driver package may have been removed from the repository." >&2
    fail_with_fallback_instructions
fi

# --- Kernel Arguments ---
KARGS_FILE="/usr/lib/bootc/kargs.d/10-nvidia-legacy.toml"
mkdir -p "$(dirname "$KARGS_FILE")"
cat > "$KARGS_FILE" <<'EOF'
kargs = ["rd.driver.blacklist=nouveau", "modprobe.blacklist=nouveau", "nvidia-drm.modeset=1"]
EOF

echo "--- Legacy NVIDIA 340xx installation script complete ---"
echo "NOTE: You must select the LTS kernel from the GRUB menu at every boot."
