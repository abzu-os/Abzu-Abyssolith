#!/usr/bin/env bash
set -euo pipefail

# --- Memory constraints for the Rust release build -----------------------
export CARGO_BUILD_JOBS=1
export CARGO_PROFILE_RELEASE_LTO=false
export CARGO_PROFILE_RELEASE_CODEGEN_UNITS=256
export CARGO_PROFILE_RELEASE_OPT_LEVEL=0
export CARGO_PROFILE_RELEASE_DEBUG=0
export CARGO_PROFILE_RELEASE_DEBUG_ASSERTIONS=false
export CARGO_PROFILE_RELEASE_OVERFLOW_CHECKS=false
export CARGO_PROFILE_RELEASE_INCREMENTAL=false
export CARGO_PROFILE_RELEASE_PANIC=abort
export CARGO_PROFILE_RELEASE_STRIP=symbols
export RUSTFLAGS="-C debuginfo=0 -C link-arg=-Wl,--no-keep-memory"
# -------------------------------------------------------------------------

echo "--- Building Snow Macintosh Emulator ---"

# Clone with retry.
rm -rf /tmp/snow
CLONE_OK=false
for attempt in 1 2 3 4; do
    if git clone --depth 1 https://github.com/twvd/snow.git /tmp/snow; then
        CLONE_OK=true
        break
    fi
    echo "  WARNING: snow clone failed (attempt ${attempt}/4), retrying in $((attempt * 5))s..." >&2
    rm -rf /tmp/snow
    sleep $((attempt * 5))
done
if [ "$CLONE_OK" != true ]; then
    echo "ERROR: Failed to clone snow after 4 attempts." >&2
    exit 1
fi

cd /tmp/snow

# Build in and lock to release mode.
cargo build -r --locked

if [ -f "target/release/snowemu" ]; then
    # The builders stage starts from a bare base image that may not have
    # /usr/local/bin. Create it before copying the binary.
    mkdir -p /usr/local/bin
    cp "target/release/snowemu" /usr/local/bin/snowemu
    chmod +x /usr/local/bin/snowemu
    echo "Snow installed to /usr/local/bin/snowemu"
else
    echo "Build failed: snowemu binary not found"
    exit 1
fi

# Desktop entry.
mkdir -p /usr/share/applications
cat > /usr/share/applications/snowemu.desktop << 'EOF'
[Desktop Entry]
Type=Application
Name=Snow
Comment=Classic Macintosh emulator
Exec=/usr/local/bin/snowemu
Icon=computer
Terminal=false
Categories=System;Emulator;
EOF

# Cleanup.
cd /
rm -rf /tmp/snow

echo "--- Snow build complete ---"
