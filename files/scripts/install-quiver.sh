#!/usr/bin/env bash
set -euo pipefail

echo "--- Installing Quiver Launcher (AppImage) ---"

# Quiver Launcher is a single launcher that replaces the standalone installs
# this image used to ship:
# * Daggerfall Unity -> Interkarma/daggerfall-unity (community catalog)
# * 2 Ship 2 Harkinian -> HarbourMasters/2ship2harkinian (community catalog)
# * Super Mario Bros. Remastered -> JHDev2006/Super-Mario-Bros.-Remastered-Public (community catalog)
# * SA Mod Manager -> not covered; use Flatpak Hedge Mod Manager
#
# Nothing is baked into the image and nothing is pre-seeded into the user's
# library. Quiver downloads, installs and updates the games per user, so the
# image stays slim and the catalog the user sees is always the live one from
# tgeorgiadis/quiver-community-app-catalog.
REPO="tgeorgiadis/quiver-launcher"
ARCH="$(uname -m)"

# Asset naming changed in Tauri v2: filenames now carry the version, e.g.
#   QuiverLauncher_4.2.1_amd64.AppImage
#   QuiverLauncher_4.2.1_arm64.apk
# so match on the architecture-suffixed extension rather than a fixed name.
# `.sig` files end with `.AppImage.sig`, which does not match `_amd64.AppImage`,
# so the signature files are excluded automatically.
case "${ARCH}" in
    x86_64)  ASSET_SUFFIX="_amd64.AppImage"  ;;
    aarch64) ASSET_SUFFIX="_arm64.AppImage"  ;;
    *)
        echo "ERROR: Unsupported architecture for Quiver Launcher: ${ARCH}" >&2
        exit 1
        ;;
esac

echo "  Querying latest release of ${REPO} (${ASSET_SUFFIX})..."
RELEASE_JSON=$(curl -fsSL "https://api.github.com/repos/${REPO}/releases/latest") || {
    echo "ERROR: Could not query releases for ${REPO}." >&2
    exit 1
}

# Match the AppImage for this architecture only.
ASSET_URL=$(echo "${RELEASE_JSON}" \
    | jq -r --arg suf "${ASSET_SUFFIX}" \
        '.assets[] | select(.name | endswith($suf)) | .browser_download_url' \
    | head -n 1)

if [ -z "${ASSET_URL}" ] || [ "${ASSET_URL}" = "null" ]; then
    echo "ERROR: No '${ASSET_SUFFIX}' asset found in the latest release of ${REPO}." >&2
    echo "  Available assets:" >&2
    echo "${RELEASE_JSON}" | jq -r '.assets[].name' >&2 || true
    # On aarch64 the upstream project currently ships only an Android .apk,
    # not a Linux ARM AppImage. Fail with an actionable message rather than
    # silently installing the wrong asset.
    if [ "${ARCH}" = "aarch64" ]; then
        echo "  NOTE: this release does not include an ARM64 Linux AppImage." >&2
        echo "        On aarch64, install Quiver Launcher from its Flatpak" >&2
        echo "        or from the upstream project directly." >&2
    fi
    exit 1
fi

TAG=$(echo "${RELEASE_JSON}" | jq -r '.tag_name')
echo "  Latest release: ${TAG}"
echo "  Downloading: ${ASSET_URL}"

mkdir -p /opt/quiver
TMP="/opt/quiver/quiver.AppImage.part"
if ! curl -fL --retry 3 --retry-delay 5 -o "${TMP}" "${ASSET_URL}"; then
    rm -f "${TMP}"
    echo "ERROR: Failed to download ${ASSET_URL}" >&2
    exit 1
fi

# Sanity check: the download must be an ELF binary, not an HTML error page.
FIRST_BYTES=$(od -A n -t x1 -N 4 "${TMP}" | tr -d ' \n')
if [ "${FIRST_BYTES}" != "7f454c46" ]; then
    rm -f "${TMP}"
    echo "ERROR: quiver.AppImage does not start with the ELF magic bytes (got ${FIRST_BYTES})." >&2
    echo "  Downloaded $(stat -c %s "${TMP}") bytes; the download probably failed." >&2
    exit 1
fi

install -Dm755 "${TMP}" /opt/quiver/quiver.AppImage
rm -f "${TMP}"

# Desktop entry.
# NOTE ON SELF-UPDATE: Quiver ships an in-app updater that rewrites the binary
# next to itself. On an immutable image /opt/quiver is not writable, so the
# updater will fail -- updates arrive by rebuilding this image instead.
mkdir -p /usr/share/applications
cat > /usr/share/applications/quiver.desktop << 'EOF'
[Desktop Entry]
Type=Application
Name=Quiver Launcher
Comment=Download, install and update GitHub/GitLab game ports, mods and tools
Exec=/opt/quiver/quiver.AppImage
Icon=applications-games
Terminal=false
Categories=Game;Utility;
Keywords=launcher;mods;github;gitlab;soh;2s2h;daggerfall;mario;wave race;
StartupNotify=true
EOF

echo "--- Quiver Launcher installed to /opt/quiver/quiver.AppImage ---"
