#!/usr/bin/env bash
set -euo pipefail

# --- Memory constraints for the Rust/Tauri release build -----------------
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
export NODE_OPTIONS=--max-old-space-size=2048
export RUSTFLAGS="-C debuginfo=0 -C link-arg=-Wl,--no-keep-memory"
# -------------------------------------------------------------------------

# --- OpenSSL build configuration -----------------------------------------
export OPENSSL_NO_VENDOR=1
# -------------------------------------------------------------------------

echo "--- Building Hotline Navigator ---"

# -----------------------------------------------------------------------------
# Install Tauri system dependencies (Fedora / Universal Blue)
# -----------------------------------------------------------------------------
echo "  Installing Tauri system dependencies..."

dnf install -y --setopt=install_weak_deps=False \
    gtk3-devel \
    webkit2gtk4.1-devel \
    javascriptcoregtk4.1-devel \
    libsoup3-devel \
    glib2-devel \
    pkgconf-pkg-config \
    openssl-devel \
    perl-Time-Piece \
    perl-File-Copy \
    perl-File-Compare \
    perl-IPC-Cmd \
    perl-FindBin \
    libappindicator-gtk3-devel \
    librsvg2-devel \
    libxdo-devel \
    curl wget file

export PKG_CONFIG_PATH="/usr/lib64/pkgconfig:/usr/share/pkgconfig:${PKG_CONFIG_PATH:-}"

echo "  System dependencies installed."

# -----------------------------------------------------------------------------
# Ensure the Rust toolchain is available.
# -----------------------------------------------------------------------------
if ! command -v cargo >/dev/null 2>&1; then
    echo "  Rust toolchain not found. Installing via rustup..."
    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | \
        sh -s -- -y --profile minimal --default-toolchain stable
fi

if [ -f "$HOME/.cargo/env" ]; then
    # shellcheck disable=SC1091
    . "$HOME/.cargo/env"
fi
export PATH="$HOME/.cargo/bin:$PATH"

echo "  Rust:  $(rustc  --version)"
echo "  Cargo: $(cargo  --version)"

# Clone the repository.
rm -rf /tmp/hotline
CLONE_OK=false
for attempt in 1 2 3 4; do
    if git clone --depth 1 https://github.com/fuzzywalrus/hotline.git /tmp/hotline; then
        CLONE_OK=true
        break
    fi
    echo "  WARNING: hotline clone failed (attempt ${attempt}/4), retrying in $((attempt * 5))s..." >&2
    rm -rf /tmp/hotline
    sleep $((attempt * 5))
done
if [ "$CLONE_OK" != true ]; then
    echo "ERROR: Failed to clone hotline after 4 attempts." >&2
    exit 1
fi

# Build the Tauri application
cd /tmp/hotline/hotline-tauri

# -----------------------------------------------------------------------------
# Resolve critical dependency incompatibilities before building.
#
# 1. OpenSSL 4.0: Pin openssl-sys and openssl to versions with OpenSSL 4
#    support.
# 2. curl-sys: The libcurl FFI bindings also check the system OpenSSL
#    version and must be updated for the same reason.
# 3. ashpd/zbus conflict: Update ashpd to a version compatible with the
#    newer zbus library pulled in by other dependencies. Update zbus itself
#    to keep the D-Bus stack consistent.
# -----------------------------------------------------------------------------
echo "  Pinning openssl-sys to 0.9.114 and openssl to 0.10.78..."
cargo update --manifest-path src-tauri/Cargo.toml --precise 0.9.114 -p openssl-sys
cargo update --manifest-path src-tauri/Cargo.toml --precise 0.10.78 -p openssl

echo "  Updating curl-sys for OpenSSL 4.0 compatibility..."
cargo update --manifest-path src-tauri/Cargo.toml -p curl-sys

echo "  Updating ashpd and zbus to resolve version incompatibility..."
cargo update --manifest-path src-tauri/Cargo.toml -p ashpd
cargo update --manifest-path src-tauri/Cargo.toml -p zbus

# Install Node.js dependencies.
npm install --no-audit --no-fund --fetch-retries=5 --fetch-retry-max-delay=30000

# Build the frontend and compile the Rust binary.
npx tauri build --target x86_64-unknown-linux-gnu --no-bundle

# Locate the resulting binary.
BIN_SRC=""
for candidate in \
    "src-tauri/target/x86_64-unknown-linux-gnu/release/hotline-tauri" \
    "src-tauri/target/release/hotline-tauri"
do
    if [ -f "$candidate" ]; then
        BIN_SRC="$candidate"
        break
    fi
done

if [ -n "$BIN_SRC" ]; then
    cp "$BIN_SRC" /usr/local/bin/hotline-navigator
    chmod +x /usr/local/bin/hotline-navigator
    echo "Hotline Navigator installed to /usr/local/bin/hotline-navigator (from $BIN_SRC)"
else
    echo "Build failed: binary not found in either expected location"
    echo "Contents of src-tauri/target/ (for debugging):"
    ls -R src-tauri/target/ || true
    exit 1
fi

# Create a desktop entry
mkdir -p /usr/share/applications
cat > /usr/share/applications/hotline-navigator.desktop << 'EOF'
[Desktop Entry]
Type=Application
Name=Hotline Navigator
Comment=A modern Hotline client
Exec=/usr/local/bin/hotline-navigator
Icon=internet-web-browser
Terminal=false
Categories=Network;Chat;
EOF

# Cleanup
cd /
rm -rf /tmp/hotline

echo "--- Hotline Navigator build complete ---"
