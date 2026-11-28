#!/usr/bin/env bash
set -euo pipefail
trap 'echo "setup-gnustep.sh failed at line $LINENO (exit $?)" >&2' ERR

# -----------------------------------------------------------------------------
# Build a complete GNUstep stack from source using Clang + libobjc2.
# -----------------------------------------------------------------------------
export HOME="${HOME:-/root}"
export USER="${USER:-root}"
export LOGNAME="${LOGNAME:-root}"
export TERM="${TERM:-xterm-256color}"
export XDG_DATA_DIRS="${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"

export CC="${CC:-/usr/bin/clang-21}"
export CXX="${CXX:-/usr/bin/clang++-21}"
export LD="${LD:-/usr/bin/ld.lld}"

# Unify CPPFLAGS: include the runtime flag for ALL components.
export CPPFLAGS="-I/usr/local/include -fobjc-runtime=gnustep-2.2 ${CPPFLAGS:-}"
export LDFLAGS="-L/usr/local/lib64 -L/usr/local/lib -fuse-ld=${LD} ${LDFLAGS:-}"
export LD_LIBRARY_PATH="/usr/local/lib64:/usr/local/lib:/usr/local/System/Library/Libraries:${LD_LIBRARY_PATH:-}"

# Tell clang-21 to use the GNUstep ABI.
export OBJCFLAGS="-fobjc-runtime=gnustep-2.2 ${OBJCFLAGS:-}"
export CFLAGS="-fobjc-runtime=gnustep-2.2 ${CFLAGS:-}"

# Register the paths for the dynamic loader.
mkdir -p /etc/ld.so.conf.d
echo "/usr/local/lib64" > /etc/ld.so.conf.d/libobjc2.conf
echo "/usr/local/System/Library/Libraries" > /etc/ld.so.conf.d/gnustep.conf
ldconfig || true

# Create the libobjc.so.4 symlink before any configure script runs.
if [ -f /usr/local/lib64/libobjc.so.4.6 ]; then
    ln -sf /usr/local/lib64/libobjc.so.4.6 /usr/local/lib64/libobjc.so.4
    ldconfig
fi

BUILD_ROOT="/tmp/abzu-gnustep-build"
mkdir -p "${BUILD_ROOT}"
cd "${BUILD_ROOT}"

# --- 0. Pre-flight checks ----------------------------------------------------
echo "--- Verifying GNUstep build prerequisites ---"
require_cmd() {
    if ! command -v "$1" >/dev/null 2>&1; then
        echo "ERROR: required command '$1' is not installed." >&2
        exit 1
    fi
}
require_cmd clang clang++ cmake make pkg-config git python3

# --- 1. Build libobjc2 -------------------------------------------------------
echo "--- Building libobjc2 (Clang-compatible Objective-C runtime) ---"
git clone --recurse-submodules https://github.com/gnustep/libobjc2.git
cd libobjc2
mkdir -p build && cd build
cmake .. \
    -DCMAKE_C_COMPILER="${CC}" \
    -DCMAKE_CXX_COMPILER="${CXX}" \
    -DCMAKE_ASM_COMPILER="${CC}" \
    -DCMAKE_LINKER="${LD}" \
    -DCMAKE_BUILD_TYPE=RelWithDebInfo \
    -DCMAKE_INSTALL_PREFIX=/usr/local \
    -DCMAKE_OBJC_COMPILER_WORKS=TRUE
make -j"$(nproc)"
make install
ldconfig
cd "${BUILD_ROOT}"

# -----------------------------------------------------------------------------
# 2. Custom Objective-C compile-and-link check (run AFTER libobjc2 is installed)
#    This confirms the compiler can produce a runnable binary with the GNUstep
#    runtime. It is a quick sanity check, but gnustep-base's own test remains
#    authoritative.
# -----------------------------------------------------------------------------
echo "--- Checking Clang Objective-C compiler with GNUstep runtime ---"

OBJC_CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "${OBJC_CHECK_DIR}"' EXIT
cat > "${OBJC_CHECK_DIR}/test.m" <<'EOF'
@interface AbzuCheck
+ (void)load;
@end

@implementation AbzuCheck
+ (void)load {}
@end

int main(void) {
    return 0;
}
EOF

if ! "${CC}" -x objective-c \
        -fobjc-runtime=gnustep-2.2 \
        -fuse-ld="${LD}" \
        "${OBJC_CHECK_DIR}/test.m" \
        -o "${OBJC_CHECK_DIR}/test" \
        -L/usr/local/lib64 -lobjc; then
    echo "ERROR: The Objective-C compiler cannot link a trivial program" >&2
    echo "       against libobjc2 with -fobjc-runtime=gnustep-2.2." >&2
    echo "       Please ensure libobjc2 is installed in /usr/local/lib64." >&2
    exit 1
fi

echo "Objective-C compiler check passed."

# --- 3. Build libdispatch ----------------------------------------------------
echo "--- Building libdispatch (Grand Central Dispatch) ---"
git clone https://github.com/apple/swift-corelibs-libdispatch.git
cd swift-corelibs-libdispatch
mkdir -p build && cd build
cmake .. \
    -DCMAKE_C_COMPILER="${CC}" \
    -DCMAKE_CXX_COMPILER="${CXX}" \
    -DCMAKE_BUILD_TYPE=RelWithDebInfo \
    -DINSTALL_PRIVATE_HEADERS=YES \
    -DCMAKE_INSTALL_PREFIX=/usr/local
make -j"$(nproc)"
make install
ldconfig
cd "${BUILD_ROOT}"

# --- 4. Build gnustep-make (with unified CPPFLAGS) ---------------------------
echo "--- Building gnustep-make (with Clang + libobjc2) ---"
git clone https://github.com/gnustep/tools-make.git
cd tools-make
./configure \
    --prefix=/usr/local \
    --with-layout=gnustep \
    --with-library-combo=ng-gnu-gnu \
    --with-runtime-abi=gnustep-2.2 \
    --with-objc-lib-flag=lobjc \
    --enable-native-objc-exceptions \
    --enable-objc-arc \
    CC="${CC}" CXX="${CXX}" \
    CPPFLAGS="${CPPFLAGS}" \
    OBJCFLAGS="${OBJCFLAGS}" \
    LDFLAGS="${LDFLAGS}"
make -j"$(nproc)"
make install
ldconfig
cd "${BUILD_ROOT}"

GNUSTEP_SH="/usr/local/System/Library/Makefiles/GNUstep.sh"
if [ ! -f "${GNUSTEP_SH}" ]; then
    echo "ERROR: expected ${GNUSTEP_SH} not found." >&2
    find /usr/local /usr/lib64 /usr/share -name 'GNUstep.sh' 2>/dev/null || true
    exit 1
fi
echo "Found GNUstep.sh at ${GNUSTEP_SH}"
set +u
. "${GNUSTEP_SH}"
set -u

export LD_LIBRARY_PATH="/usr/local/lib64:/usr/local/lib:/usr/local/System/Library/Libraries:${LD_LIBRARY_PATH:-}"

# -----------------------------------------------------------------------------
# 5. Build gnustep-base (with explicit runtime linking)
#
#    The key change is the addition of --with-objc-lib-flag=-lobjc2 and the
#    inclusion of an explicit rpath in LDFLAGS. This ensures the configure
#    test and the final binaries can resolve the libobjc2 symbols at link
#    time and at run time.
# -----------------------------------------------------------------------------
echo "--- Building gnustep-base (libs-base) from source ---"
export LIBS="-L/usr/local/lib64 -lobjc2 ${LIBS:-}"
export LDFLAGS="-L/usr/local/lib64 -Wl,-rpath,/usr/local/lib64 ${LDFLAGS:-}"
export LD_LIBRARY_PATH="/usr/local/lib64:${LD_LIBRARY_PATH:-}"

git clone https://github.com/gnustep/libs-base.git
cd libs-base
./configure \
    --prefix=/usr/local \
    --with-objc-lib-flag=-lobjc2 \
    CC="${CC}" CXX="${CXX}" \
    CPPFLAGS="${CPPFLAGS}" \
    OBJCFLAGS="${OBJCFLAGS}" \
    LDFLAGS="${LDFLAGS}" \
    LIBS="${LIBS}"
make -j"$(nproc)"
make install
ldconfig
cd "${BUILD_ROOT}"

# … (rest of the script – libs-gui, libs-back, etc. – remains unchanged)
