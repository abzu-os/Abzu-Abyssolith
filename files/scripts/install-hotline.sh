#!/usr/bin/env bash
set -euo pipefail

# --- Memory constraints for the Rust/Tauri release build -----------------
# The Hotline Tauri crate links OpenSSL, aws-lc, ring, libsodium, tokio,
# reqwest, tauri and rustls into a single crate. LLVM's optimizer on that
# crate exceeds the runner's container memory limit even at opt-level=1,
# aborting with "rustc-LLVM ERROR: out of memory". The following pushes
# memory usage to the absolute minimum.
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
# Force openssl-sys to use the system OpenSSL (openssl-devel) instead of
# attempting to build OpenSSL from source. This avoids the Perl dependency
# entirely and significantly speeds up the build. The system package is
# installed below alongside the other Tauri prerequisites.
export OPENSSL_NO_VENDOR=1
# -------------------------------------------------------------------------

echo "--- Building Hotline Navigator ---"

# -----------------------------------------------------------------------------
# Install Tauri system dependencies (Fedora / Universal Blue)
#
# gdk-3.0 is provided by gtk3-devel. The remaining packages are the
# standard Tauri prerequisites for Fedora and are required by other
# Rust crates in the dependency tree (webkit2gtk-sys, soup3-sys, etc.).
#
# The Perl modules are the build dependencies for OpenSSL's configure
# script. Even with OPENSSL_NO_VENDOR=1 set above, they are listed here
# as a defensive measure in case a transitive dependency forces a
# vendored build.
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

# Ensure pkg-config can find the newly installed .pc files, even if the
# base image has a non-standard PKG_CONFIG_PATH.
export PKG_CONFIG_PATH="/usr/lib64/pkgconfig:/usr/share/pkgconfig:${PKG_CONFIG_PATH:-}"

echo "  System dependencies installed."

# -----------------------------------------------------------------------------
# Ensure the Rust toolchain is available.
#
# The earlier revision of this script failed with:
#   failed to run 'cargo metadata' ... No such file or directory
# because Rust had never been installed. We install via rustup only when
# `cargo` is not already on PATH, so the toolchain version is predictable
# and independent of the distro's packaged version.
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
# AUDIT FIX: the bare `git clone` had no retry; one transient GitHub failure
# aborted the whole image build. Retry with exponential backoff inline so
# this script stays self-contained (BlueBuild runs each script in its own
# layer; /tmp/files is only guaranteed for the repo files/ tree).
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

# Install Node.js dependencies.
# AUDIT FIX: npm install hits the public registry and was equally unprotected;
# give it retries and bounded concurrency.
npm install --no-audit --no-fund --fetch-retries=5 --fetch-retry-max-delay=30000

# Build the frontend and compile the Rust binary.
# We deliberately use --no-bundle: the script only needs the raw binary
# (which it copies to /usr/local/bin below), not the .deb or .AppImage
# packages. Skipping bundling also avoids failures from linuxdeploy, which
# needs FUSE and doesn't work reliably inside the build container.
npx tauri build --target x86_64-unknown-linux-gnu --no-bundle

# The `--target x86_64-unknown-linux-gnu` flag causes Cargo to place the
# binary under target/x86_64-unknown-linux-gnu/release/, not target/release/.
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
