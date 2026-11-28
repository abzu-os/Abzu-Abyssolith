#!/usr/bin/env bash
set -euo pipefail
trap 'echo "setup-gnustep.sh failed at line $LINENO (exit $?)" >&2' ERR

# -----------------------------------------------------------------------------
# Build a complete GNUstep stack from source using Clang + libobjc2.
#
# Order:
#   1. libobjc2 (Objective-C runtime)
#   2. libdispatch (GCD - recommended)
#   3. gnustep-make (build system)
#   4. libs-base (Foundation)
#   5. libs-gui  (AppKit + Tools/GSspell)
#   6. libs-back (display back-end)
# -----------------------------------------------------------------------------

export HOME="${HOME:-/root}"
export USER="${USER:-root}"
export LOGNAME="${LOGNAME:-root}"
export TERM="${TERM:-xterm-256color}"
export XDG_DATA_DIRS="${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"

export CC="${CC:-/usr/bin/clang-21}"
export CXX="${CXX:-/usr/bin/clang++-21}"
export LD="${LD:-/usr/bin/ld.lld}"

# libobjc2 installs into /usr/local. Every component built afterwards must
# find both the headers and the shared library there, not in the system
# directories (which may contain the GCC libobjc).
export CPPFLAGS="-I/usr/local/include ${CPPFLAGS:-}"
export LDFLAGS="-L/usr/local/lib64 -L/usr/local/lib -fuse-ld=${LD} ${LDFLAGS:-}"
export LD_LIBRARY_PATH="/usr/local/lib64:/usr/local/lib:/usr/local/System/Library/Libraries:${LD_LIBRARY_PATH:-}"

# Register the paths for the dynamic loader.
mkdir -p /etc/ld.so.conf.d
echo "/usr/local/lib64" > /etc/ld.so.conf.d/libobjc2.conf
echo "/usr/local/System/Library/Libraries" > /etc/ld.so.conf.d/gnustep.conf
ldconfig || true

BUILD_ROOT="/tmp/abzu-gnustep-build"
mkdir -p "${BUILD_ROOT}"
cd "${BUILD_ROOT}"

# ------------------------------------------------------------------
# Tell clang-21 to use the GNUstep ABI, not the GCC ABI.
# ------------------------------------------------------------------
export OBJCFLAGS="-fobjc-runtime=gnustep-2.2 ${OBJCFLAGS:-}"
export CFLAGS="-fobjc-runtime=gnustep-2.2 ${CFLAGS:-}"

# Register the paths for the dynamic loader.
mkdir -p /etc/ld.so.conf.d
echo "/usr/local/lib64" > /etc/ld.so.conf.d/libobjc2.conf
echo "/usr/local/System/Library/Libraries" > /etc/ld.so.conf.d/gnustep.conf
ldconfig || true

# ------------------------------------------------------------------
# Create the libobjc.so.4 symlink NOW,
# before any configure script runs.
# ------------------------------------------------------------------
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
pkg-config --exists x11 || { echo "ERROR: X11 headers missing."; exit 1; }
pkg-config --exists cairo || { echo "ERROR: Cairo headers missing."; exit 1; }
pkg-config --exists libffi || { echo "ERROR: libffi headers missing."; exit 1; }
pkg-config --exists gnutls || { echo "ERROR: GnuTLS headers missing."; exit 1; }
pkg-config --exists libxml-2.0 || { echo "ERROR: libxml2 headers missing."; exit 1; }
pkg-config --exists libxslt || { echo "ERROR: libxslt headers missing."; exit 1; }
pkg-config --exists zlib || { echo "ERROR: zlib headers missing."; exit 1; }
pkg-config --exists libcurl || { echo "ERROR: libcurl headers missing."; exit 1; }
echo "Prerequisites satisfied."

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
    -DCMAKE_INSTALL_PREFIX=/usr/local
make -j"$(nproc)"
make install
ldconfig
cd "${BUILD_ROOT}"

# --- 2. Build libdispatch (GCD) ---------------------------------------------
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

# --- 3. Build and install gnustep-make with Clang + libobjc2 ----------------
# CRITICAL: --with-objc-lib-flag must be "lobjc", NOT "objc2".
# libobjc2 installs libobjc.so.4.6 (with a libobjc.so symlink), so the
# linker flag is -lobjc. "objc2" would make gnustep-make look for -lobjc2,
# which does not exist, causing every downstream configure test to fail.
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
# shellcheck disable=SC1090
. "${GNUSTEP_SH}"
set -u

# Re-assert the library paths after sourcing GNUstep.sh.
export LD_LIBRARY_PATH="/usr/local/lib64:/usr/local/lib:/usr/local/System/Library/Libraries:${LD_LIBRARY_PATH:-}"

# --- 4. Build GNUstep Base (libs-base) from source --------------------------
echo "--- Building gnustep-base (libs-base) from source ---"

# 1. Compatibility symlink: some configure tests still expect libobjc.so.4
#    even though libobjc2's real SONAME is libobjc.so.4.6.
ln -sf /usr/local/lib64/libobjc.so.4.6 /usr/local/lib64/libobjc.so.4
ldconfig

# 2. Force the linker and the runtime loader to use the libobjc2 in
#    /usr/local/lib64, not the GCC runtime in /usr/lib64.
#    LIBS is used by configure's compile-and-run tests.
export LIBS="-L/usr/local/lib64 -lobjc ${LIBS:-}"
export LDFLAGS="-L/usr/local/lib64 ${LDFLAGS:-}"
export LD_LIBRARY_PATH="/usr/local/lib64:${LD_LIBRARY_PATH:-}"

git clone https://github.com/gnustep/libs-base.git
cd libs-base
./configure \
    --prefix=/usr/local \
    CC="${CC}" CXX="${CXX}" \
    CPPFLAGS="-I/usr/local/include ${CPPFLAGS:-}" \
    LDFLAGS="${LDFLAGS}" \
    LIBS="${LIBS}"
make -j"$(nproc)"
make install
ldconfig
cd "${BUILD_ROOT}"

# --- 5. Build GNUstep GUI (full, including Tools/GSspell) -------------------
echo "--- Building gnustep-gui (full, including Tools/GSspell) ---"
git clone https://github.com/gnustep/libs-gui.git
cd libs-gui

sed -i \
    's|format: _(@"\[NSApplication -init\] called more than once")|format: @"%@", _(@"[NSApplication -init] called more than once")|' \
    Source/NSApplication.m || true
echo "Patched NSApplication.m format-security violation."

sed -i -E \
    's/GS_FOR_IN\(([^,]+),\s*([^,]+),\s*([^)]+)\)/for (\1 \2 in \3) {/g' \
    Source/GSTheme.m
sed -i -E 's/GS_END_FOR\([^)]*\)/}/g' Source/GSTheme.m
echo "Patched GSTheme.m fast-enumeration macros."

GUI_OBJCFLAGS="-Wno-error=format-security -Wno-error=incompatible-pointer-types"
./configure --prefix=/usr/local
make -j"$(nproc)" OBJCFLAGS="${GUI_OBJCFLAGS}"
make install
ldconfig
cd "${BUILD_ROOT}"

# --- 6. Build GNUstep Back ---------------------------------------------------
echo "--- Building gnustep-back ---"
git clone https://github.com/gnustep/libs-back.git
cd libs-back

python3 - <<'PYEOF'
path = "Source/x11/XGServerEvent.m"
with open(path, 'r') as f:
    text = f.read()

def find_matching_paren(s, start):
    depth = 0
    i = start
    while i < len(s):
        ch = s[i]
        if ch == '(':
            depth += 1
        elif ch == ')':
            depth -= 1
            if depth == 0:
                return i
        i += 1
    return -1

out = []
i = 0
while i < len(text):
    if text.startswith("GS_FOR_IN", i):
        paren_start = text.find('(', i)
        if paren_start == -1:
            out.append(text[i:]); break
        paren_end = find_matching_paren(text, paren_start)
        if paren_end == -1:
            out.append(text[i:]); break
        args = text[paren_start + 1: paren_end]
        parts, depth, current = [], 0, []
        for ch in args:
            if ch == '(':
                depth += 1
            elif ch == ')':
                depth -= 1
            if ch == ',' and depth == 0:
                parts.append(''.join(current).strip()); current = []
            else:
                current.append(ch)
        if current:
            parts.append(''.join(current).strip())
        if len(parts) == 3:
            typ, var, coll = parts
            out.append(f"for ({typ} {var} in {coll}) {{")
        else:
            out.append(text[i: paren_end + 1])
        i = paren_end + 1
    elif text.startswith("GS_END_FOR", i):
        paren_start = text.find('(', i)
        if paren_start != -1:
            paren_end = find_matching_paren(text, paren_start)
            if paren_end != -1:
                i = paren_end + 1
                out.append("}")
                continue
        out.append(text[i]); i += 1
    else:
        out.append(text[i]); i += 1

with open(path, 'w') as f:
    f.write(''.join(out))
PYEOF
echo "Patched XGServerEvent.m fast-enumeration macros."

./configure --prefix=/usr/local
make -j"$(nproc)"
make install
ldconfig
cd "${BUILD_ROOT}"

# --- 7. Verify GSspell is installed -----------------------------------------
echo "--- Verifying GSspell is installed ---"
if ! find /usr/local -type d -name 'GSspell.service' 2>/dev/null | grep -q .; then
    echo "WARNING: GSspell.service not found after libs-gui install. Rebuilding Tools ..."
    cd "${BUILD_ROOT}/libs-gui"
    set +u
    . "${GNUSTEP_SH}"
    set -u
    export LD_LIBRARY_PATH="/usr/local/lib64:/usr/local/lib:/usr/local/System/Library/Libraries:${LD_LIBRARY_PATH:-}"
    make -C Tools -j"$(nproc)"
    make -C Tools -j"$(nproc)" install
    cd "${BUILD_ROOT}"
fi

if find /usr/local -type d -name 'GSspell.service' 2>/dev/null | grep -q .; then
    echo "GSspell.service: OK"
    find /usr/local -type d -name 'GSspell.service' 2>/dev/null
else
    echo "ERROR: GSspell.service is still missing after rebuild." >&2
    exit 1
fi

echo "--- GNUstep build complete (including libs-base and GSspell) ---"
