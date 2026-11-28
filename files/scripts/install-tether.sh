#!/usr/bin/env bash
set -euo pipefail

# -----------------------------------------------------------------------------
# Install Tether (https://github.com/zackb/tether)
#
# This script avoids GitHub API rate limits by primarily using the
# /releases/latest redirect, which does not consume API quota.
# An authenticated API call is used only as a fallback.
# -----------------------------------------------------------------------------

echo "--- Installing Tether ---"

REPO="zackb/tether"
BINARY_NAME="tether.AppImage"
INSTALL_DIR="/opt/tether"

# -----------------------------------------------------------------------------
# 1. Resolve the latest version tag
# -----------------------------------------------------------------------------
echo "  Querying latest release of ${REPO}..."

TAG=""

# Primary method: parse the redirect from /releases/latest (no API rate limit)
# This is the most reliable method for CI environments.
if command -v curl >/dev/null 2>&1; then
    TAG=$(curl -sI "https://github.com/${REPO}/releases/latest" \
        | grep -i '^location:' \
        | sed -E 's|.*/tag/([^[:space:]]+).*|\1|' \
        | tr -d '\r' || true)
fi

# Fallback method: authenticated API call (only if the redirect parsing failed)
if [ -z "$TAG" ]; then
    echo "  Redirect method failed; falling back to authenticated API call..." >&2
    AUTH_HEADER=()
    if [ -n "${GITHUB_TOKEN:-}" ]; then
        AUTH_HEADER=(-H "Authorization: token ${GITHUB_TOKEN}")
    fi

    TAG=$(curl -fsSL "${AUTH_HEADER[@]}" \
        "https://api.github.com/repos/${REPO}/releases/latest" \
        | grep '"tag_name":' \
        | sed -E 's/.*"([^"]+)".*/\1/' || true)
fi

if [ -z "$TAG" ]; then
    echo "ERROR: Could not determine the latest release of ${REPO}." >&2
    echo "       This may be due to network issues or persistent rate limiting." >&2
    exit 1
fi

echo "  Latest version: ${TAG}"

# -----------------------------------------------------------------------------
# 2. Construct the download URL and install
# -----------------------------------------------------------------------------
# The asset naming convention for Tether is: tether-<version>-aarch64.AppImage
# We derive the version number from the tag (e.g., v0.3.7 -> 0.3.7).
VERSION_NUM="${TAG#v}"
DOWNLOAD_URL="https://github.com/${REPO}/releases/download/${TAG}/tether-${VERSION_NUM}-aarch64.AppImage"

echo "  Downloading: ${DOWNLOAD_URL}"

# Create the install directory.
mkdir -p "${INSTALL_DIR}"

# Download the AppImage.
if ! curl -fL --retry 3 --retry-delay 5 -o "${INSTALL_DIR}/${BINARY_NAME}" "${DOWNLOAD_URL}"; then
    echo "ERROR: Failed to download ${BINARY_NAME} from ${DOWNLOAD_URL}" >&2
    exit 1
fi

# Make it executable.
chmod +x "${INSTALL_DIR}/${BINARY_NAME}"

echo "--- Tether installed to ${INSTALL_DIR}/${BINARY_NAME} ---"
