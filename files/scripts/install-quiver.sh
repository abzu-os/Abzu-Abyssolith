#!/usr/bin/env bash
set -euo pipefail

echo "--- Installing Quiver Launcher (AppImage) ---"

REPO="tgeorgiadis/quiver-launcher"
ARCH="$(uname -m)"
case "${ARCH}" in
    x86_64) ASSET_PATTERN="linux-x64.AppImage" ;;
    aarch64) ASSET_PATTERN="linux-arm64.AppImage" ;;
    *)
        echo "ERROR: Unsupported architecture for Quiver Launcher: ${ARCH}" >&2
        exit 1
        ;;
esac

echo "  Querying latest release of ${REPO} (${ASSET_PATTERN})..."
RELEASE_JSON=$(curl -fsSL "https://api.github.com/repos/${REPO}/releases/latest") || {
    echo "ERROR: Could not query releases for ${REPO}." >&2
    exit 1
}

# Match the AppImage asset for this architecture only. Release filenames are
# stable ("QuiverLauncher-linux-x64.AppImage"), but match on the suffix so an
# upstream version stamp in the name would not break us.
ASSET_URL=$(echo "${RELEASE_JSON}" \
    | jq -r --arg pat "${ASSET_PATTERN}" \
        '.assets[] | select(.name | endswith($pat)) | .browser_download_url' \
    | head -n 1)

if [ -z "${ASSET_URL}" ] || [ "${ASSET_URL}" = "null" ]; then
    echo "ERROR: No '${ASSET_PATTERN}' asset found in the latest release of ${REPO}." >&2
    echo "  Available assets:" >&2
    echo "${RELEASE_JSON}" | jq -r '.assets[].name' >&2 || true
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
# updater will fail -- updates arrive by rebuilding this image instead. If you
# would rather have per-user self-updates, drop the AppImage into /etc/skel
# (~/.local/share/QuiverLauncher) and point Exec at that path.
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
