# Dependency policy:
#   - The project's Cargo.lock is authoritative. The build runs with
#     --locked so the lockfile cannot change silently.
#   - Known environment incompatibilities (Fedora 45 / OpenSSL 4.0;
#     ashpd/zbus trait bounds) are resolved by named, conditional
#     updates using `cargo update -p <crate>` before the build.
#   - No other dependency churn is permitted.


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

echo "--- Building Hotline Navigator ---"

# -----------------------------------------------------------------------------
# Install Tauri system dependencies.
#
# The Hotline project uses vendored OpenSSL (declared in its Cargo.toml), so
# the Perl modules needed by the OpenSSL build script are installed here.
# -----------------------------------------------------------------------------
echo "  Installing Tauri system dependencies..."

dnf install -y --setopt=install_weak_deps=False \
    gtk3-devel \
    webkit2gtk4.1-devel \
    javascriptcoregtk4.1-devel \
    libsoup3-devel \
    glib2-devel \
    pkgconf-pkg-config \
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

MANIFEST="src-tauri/Cargo.toml"

# -----------------------------------------------------------------------------
# Dependency compatibility update.
#
# The project pins ashpd 0.8.1, which does not compile against the newer zbus
# trait bounds pulled in by other crates. Updating ashpd (and zbus, for
# consistency) resolves the E0277 error. The update is conditional so the
# script stays correct if the upstream project later changes its dependencies.
# -----------------------------------------------------------------------------
has_crate() {
    cargo pkgid --manifest-path "$MANIFEST" -p "$1" >/dev/null 2>&1
}

update_crate() {
    local crate="$1"
    if has_crate "$crate"; then
        echo "  Updating ${crate}..."
        cargo update --manifest-path "$MANIFEST" -p "$crate"
    else
        echo "  Skipping ${crate} (not present in dependency graph)"
    fi
}

update_crate ashpd
update_crate zbus

# Verify the resulting lockfile is internally consistent and that the
# build will not need to modify it. This fails fast if a dependency
# resolution would change, instead of discovering it minutes into the
# Tauri build.
echo "  Verifying Cargo.lock consistency with --locked..."
cargo check --locked --manifest-path src-tauri/Cargo.toml

# Install Node.js dependencies.
npm install --no-audit --no-fund --fetch-retries=5 --fetch-retry-max-delay=30000

# Build the frontend and compile the Rust binary.
npx tauri build --target x86_64-unknown-linux-gnu --no-bundle -- --locked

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
    # The builders stage starts from a bare base image that does not create
    # /usr/local/bin. Create it before installing the binary.
    mkdir -p /usr/local/bin
    cp "$BIN_SRC" /usr/local/bin/hotline-navigator
    chmod +x /usr/local/bin/hotline-navigator
    echo "Hotline Navigator installed to /usr/local/bin/hotline-navigator (from $BIN_SRC)"
else
    echo "Build failed: binary not found in either expected location"
    echo "Contents of src-tauri/target/ (for debugging):"
    ls -R src-tauri/target/ || true
    exit 1
fi

# Create a desktop entry.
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
