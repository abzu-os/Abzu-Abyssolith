#!/usr/bin/env bash
set -euo pipefail

# -----------------------------------------------------------------------------
# Install Beets via pipx.
#
# The "chroma" extra pulls in PyGObject, which pipx builds from source.
# Building PyGObject (and its pycairo dependency) requires the C development
# headers and meson/ninja. These are not present in the base image, so we
# install them first.
#
# pipx's default install location is ~/.local/bin. The recipe's copy module
# expects the 'beet' shim at /usr/local/bin/beet, so we use --global together
# with PIPX_GLOBAL_BIN_DIR to place it there.
# -----------------------------------------------------------------------------

echo "--- Installing Beets via pipx ---"

# Build dependencies for PyGObject / pycairo on Fedora.
# See https://pygobject.gnome.org/devguide/dev_environ.html#fedora
dnf install -y --setopt=install_weak_deps=False \
    python3-devel \
    python3-wheel \
    python3-cairo-devel \
    cairo-devel \
    cairo-gobject-devel \
    gobject-introspection-devel \
    glib2-devel \
    pkgconf-pkg-config \
    gcc \
    meson \
    ninja-build \
    zlib-devel \
    bzip2-devel \
    readline-devel \
    sqlite-devel \
    openssl-devel \
    tk-devel

# The builders stage starts from a bare base image that may not have
# /usr/local/bin. Create it before pipx writes the shim.
mkdir -p /usr/local/bin

# Place the 'beet' shim in /usr/local/bin so the recipe's copy module finds it.
export PIPX_GLOBAL_BIN_DIR=/usr/local/bin

pipx install --global --force \
    'beets[chroma,fetchart,lastgenre,lyrics,replaygain,web]'

echo "--- Beets installed ---"
