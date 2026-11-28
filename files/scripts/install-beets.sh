#!/usr/bin/env bash
set -euo pipefail

# -----------------------------------------------------------------------------
# Install Beets via pipx.
#
# The "chroma" extra pulls in PyGObject, which pipx builds from source.
# Building PyGObject (and its pycairo dependency) requires the C development
# headers and meson/ninja. These are not present in the base image, so we
# install them first.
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

# Install beets with the same extras as before.
# pipx will now be able to build PyGObject from source.
pipx install --force \
    'beets[chroma,fetchart,lastgenre,lyrics,replaygain,web]'

echo "--- Beets installed ---"
