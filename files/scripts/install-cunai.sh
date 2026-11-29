#!/usr/bin/env bash
set -euo pipefail

echo "--- Installing CunAI ---"

# Linux x64 AppImage — confirmed URL
CUNAI_URL="https://artifacts.cunai.app/latest/cunai.AppImage"
INSTALL_DIR="/opt/cunai"
TMP="${INSTALL_DIR}/cunai.AppImage.part"

mkdir -p "${INSTALL_DIR}"

if ! curl -fL --retry 3 --retry-delay 5 -o "${TMP}" "${CUNAI_URL}"; then
    rm -f "${TMP}"
    echo "ERROR: Failed to download CunAI from ${CUNAI_URL}" >&2
    exit 1
fi

# Reject an HTML error page masquerading as an AppImage.
FIRST_BYTES=$(od -A n -t x1 -N 4 "${TMP}" | tr -d ' \n')
if [ "${FIRST_BYTES}" != "7f454c46" ]; then
    rm -f "${TMP}"
    echo "ERROR: downloaded file is not an ELF AppImage (magic ${FIRST_BYTES})." >&2
    exit 1
fi

install -Dm755 "${TMP}" "${INSTALL_DIR}/cunai.AppImage"
rm -f "${TMP}"

echo "--- CunAI AppImage installed to ${INSTALL_DIR}/cunai.AppImage ---"
echo "--- On first launch, the app will download the embedding model ---"
