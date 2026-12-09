#!/usr/bin/env bash
set -euo pipefail

# -----------------------------------------------------------------------------
# Final image cleanup.
#
# Removes scratch files left behind by earlier script modules. This does not
# reduce the OCI image size (the data remains in earlier layers), but it does
# reduce the ISO, because build-container-installer extracts the merged
# filesystem, in which these paths are absent.
# -----------------------------------------------------------------------------

echo "--- Final image cleanup ---"

# Package manager caches.
#
# BlueBuild mounts /var/cache/{libdnf5,zypp,apk,apt,pacman} as cache volumes
# on every RUN step, including this one. Those paths are bind mounts inside
# the container: `rm -rf` on them fails with "Device or resource busy", and
# their contents were never part of the image in the first place -- the whole
# point of --mount=type=cache is to keep package-manager downloads out of
# image layers. Only the non-mounted dnf paths are worth cleaning here.
dnf clean all 2>/dev/null || true
rm -rf /var/cache/dnf /var/cache/PackageKit 2>/dev/null || true

# R build scratch from install-sumer-r-package.sh.
rm -rf /tmp/Rtmp* /tmp/downloaded_packages 2>/dev/null || true

# Clone / extraction scratch from the other final-image scripts.
rm -rf \
    /tmp/apple2pi \
    /tmp/quiver \
    /tmp/tether \
    /tmp/cunai \
    /tmp/fono 2>/dev/null || true

# The SDE tarball is kept at /var/opt/intel-sde by the files module. Once
# install-intel-sde.sh has extracted it to /opt/intel-sde, the tarball is
# no longer needed on the running system.
rm -f /var/opt/intel-sde/*.tar.xz 2>/dev/null || true

# Generic scratch. /tmp/files and /tmp/scripts are bind mounts during module
# execution and never persist to the image; the glob matches them and rm
# reports EBUSY on the mount points, which is why the whole line is guarded
# with `2>/dev/null || true`.
rm -rf /tmp/* /var/tmp/* 2>/dev/null || true

# pipx / cargo caches -- defensive; neither tool runs in the final image
# under the current recipe, but harmless if that changes.
rm -rf /root/.cache /root/.cargo/registry /root/.cargo/git 2>/dev/null || true

echo "--- Cleanup complete ---"
