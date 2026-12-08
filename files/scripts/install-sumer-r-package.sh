#!/usr/bin/env bash
set -euo pipefail

echo "--- Installing R package 'sumer' ---"

# -----------------------------------------------------------------------------
# System dependencies for the sumer dependency chain.
#
# The sumer package pulls in xml2, systemfonts, textshaping, ragg, officer,
# shiny, bslib, sass, and fs, all of which compile C/C++ code against system
# libraries. The builders stage's base image does not include the -devel
# headers, so they must be installed here before install.packages() runs.
#
# Per-package requirements:
#   fs          -> libuv-devel               (uv.h, libuv.pc)
#   sass        -> C++11 compiler (bundles libsass)
#   xml2        -> libxml2-devel, libcurl-devel, openssl-devel
#   systemfonts -> fontconfig-devel, freetype-devel
#   textshaping -> harfbuzz-devel, fribidi-devel, freetype-devel
#   ragg        -> libpng-devel, libjpeg-turbo-devel, libtiff-devel,
#                  libwebp-devel, harfbuzz-devel, fribidi-devel
#   officer     -> openssl-devel (via uuid/openssl), zip (bundles)
# -----------------------------------------------------------------------------
dnf install -y --setopt=install_weak_deps=False \
    gcc \
    gcc-c++ \
    gcc-gfortran \
    make \
    libuv-devel \
    libxml2-devel \
    fontconfig-devel \
    freetype-devel \
    harfbuzz-devel \
    fribidi-devel \
    libpng-devel \
    libjpeg-turbo-devel \
    libtiff-devel \
    libwebp-devel \
    libcurl-devel \
    openssl-devel \
    pkgconf-pkg-config

# The builders stage starts from a bare base image; create the R library
# directory explicitly so the install target exists.
mkdir -p /usr/lib64/R/library

# -----------------------------------------------------------------------------
# Build-stability hardening:
#
# 1. NETWORK RESILIENCE. cloud.r-project.org redirects to a CDN; transient
#    failures previously aborted the whole ISO build. install.packages() is
#    given a named vector of mirrors and an outer retry loop, so a single
#    mirror hiccup no longer fails the build. The mirror list is trimmed to
#    the two official, currently-reachable endpoints: R queries every listed
#    repo on every resolve, so dead mirrors add latency without resilience.
#
# 2. MEMORY BOUNDS. Ncpus was previously detectCores()-1 with no cap. On
#    large runners this spawns dozens of parallel gcc processes compiling
#    C++-heavy dependencies (Rcpp, BH, ...) and the container gets OOM-killed.
#    Cap parallel compilation at 2 jobs.
#
# 3. TIMEOUTS. A hung mirror used to stall the build indefinitely. curl's
#    low-level timeouts are surfaced through R's download.file method.
# -----------------------------------------------------------------------------

CRAN_MIRRORS='c(Cloud = "https://cloud.r-project.org",
                Canonical = "https://cran.r-project.org")'

MAX_ATTEMPTS=3
ATTEMPT=1
while true; do
    echo "  sumer install attempt ${ATTEMPT}/${MAX_ATTEMPTS}"

    if Rscript --vanilla -e "
        options(
            repos = ${CRAN_MIRRORS},
            warn = 1,
            Ncpus = min(2L, max(1L, parallel::detectCores() - 1L)),
            download.file.method = 'libcurl',
            download.file.extra = c('--retry=3 --retry-delay=5 --connect-timeout=30 --speed-limit=1024 --speed-time=60')
        )
        # Deliberately omit dependencies = TRUE: it would pull every Suggests
        # package of every transitive dependency and require system libraries
        # we do not ship. Depends/Imports/LinkingTo is the correct closure.
        ok <- tryCatch({
            install.packages('sumer',
                             dependencies = c('Depends', 'Imports', 'LinkingTo'),
                             quiet = FALSE)
            TRUE
        }, error = function(e) {
            message('install.packages error: ', conditionMessage(e))
            FALSE
        })
        if (!ok) quit(status = 1)
    "; then
        break
    fi

    if [ "${ATTEMPT}" -ge "${MAX_ATTEMPTS}" ]; then
        echo "ERROR: sumer installation failed after ${MAX_ATTEMPTS} attempts." >&2
        exit 1
    fi
    ATTEMPT=$((ATTEMPT + 1))
    echo "  Attempt failed; retrying in 10s..." >&2
    sleep 10
done

# Verify the package is actually loadable. install.packages() does NOT return
# a non-zero exit code on per-package failure, so loading is the only
# deterministic check.
if ! Rscript --vanilla -e 'library(sumer)' >/dev/null 2>&1; then
    echo "ERROR: sumer is not loadable after install." >&2
    echo "  Re-running install with full dependency output for diagnostics:" >&2
    Rscript --vanilla -e "
        options(repos = ${CRAN_MIRRORS},
                download.file.method = 'libcurl')
        install.packages('sumer',
                         dependencies = c('Depends', 'Imports', 'LinkingTo'))
    " || true
    if ! Rscript --vanilla -e 'library(sumer)' >/dev/null 2>&1; then
        echo "ERROR: sumer still not loadable. Aborting build." >&2
        exit 1
    fi
fi

echo "--- sumer package installed ---"
