#!/usr/bin/env bash
set -euo pipefail

# -----------------------------------------------------------------------------
# Final image cleanup.
#
# Removes scratch files left behind by earlier script modules. This does not
# reduce the OCI image size (the data remains in earlier layers), but it does
# reduce the ISO, because build-container-installer extracts the merged
# filesystem, in which these paths are absent.
#
# IMPORTANT: do not use a broad glob such as `/tmp/*` here. BlueBuild bind-
# mounts /tmp/files, /tmp/modules and /tmp/scripts on every RUN step, and
# /tmp/modules contains the Nushell module runner that is executing this
# script. A broad glob unlinks those files mid-run and the module runner
# fails while reading its own script. Only specific, non-mounted paths are
# listed below.
# -----------------------------------------------------------------------------

echo "--- Final image cleanup ---"

# Package manager caches.
#
# BlueBuild mounts /var/cache/{libdnf5,zypp,apk,apt,pacman} as cache volumes
# on every RUN step; `rm -rf` on them always fails with EBUSY and their
# contents were never part of the image. Only the non-mounted dnf paths are
# worth cleaning here. dnf's own summary ("Removed N files…") confirms it.
dnf clean all 2>/dev/null || true
rm -rf /var/cache/dnf /var/cache/PackageKit 2>/dev/null || true

# R build scratch from install-sumer-r-package.sh.
rm -rf /tmp/Rtmp* /tmp/downloaded_packages 2>/dev/null || true

# Clone / extraction scratch from the other final-image scripts. Each path is
# specific, so none of them can match the /tmp/{files,modules,scripts} mounts.
rm -rf \
    /tmp/apple2pi \
    /tmp/quiver \
    /tmp/triforce \
    /tmp/tether \
    /tmp/cunai \
    /tmp/fono 2>/dev/null || true

# The SDE tarball is kept at /var/opt/intel-sde by the files module. Once
# install-intel-sde.sh has extracted it to /opt/intel-sde, the tarball is
# no longer needed on the running system.
rm -f /var/opt/intel-sde/*.tar.xz 2>/dev/null || true

# pipx / cargo caches -- defensive; neither tool runs in the final image
# under the current recipe, but harmless if that changes.
rm -rf /root/.cache /root/.cargo/registry /root/.cargo/git 2>/dev/null || true

echo "--- Cleanup complete ---"

# Explicit success. With `set -euo pipefail` and the guarded removals above,
# the script should already exit 0, but stating it makes the intent explicit
# and prevents any future edit from accidentally leaving the exit status
# dependent on the last `rm`.
exit 0
