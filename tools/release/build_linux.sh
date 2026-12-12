#!/bin/bash
# Release build of PrintBot for Linux (deps + app + AppImage) from a neutral path.
#
#   tools/release/build_linux.sh            # BUILD_ROOT defaults to /var/tmp/pb
#
# The working tree (tracked + untracked, non-ignored files) is copied to $BUILD_ROOT/src so
# no home directory or user name can end up in compiler command lines, __FILE__ strings,
# configure summaries (OpenCV, FFmpeg, OpenSSL) or debug info. On top of that, deps and app
# are built with path maps (DEP_REPRODUCIBLE_PATHS / PRINTBOT_REPRODUCIBLE_PATHS).
# Env: BUILD_ROOT, JOBS (default nproc), DEP_DOWNLOAD_CACHE (dir with already downloaded
# dependency archives, laid out like deps/build/<Name>/), SKIP_DEPS=1 to reuse built deps.
set -euo pipefail
repo="$(cd "$(dirname "$0")/../.." && pwd)"
root="${BUILD_ROOT:-/var/tmp/pb}"
jobs="${JOBS:-$(nproc)}"
src="$root/src"; deps="$root/deps-build"; app="$root/app-build"; out="$root/out"
log() { echo "$(date +%H:%M) $*" | tee -a "$root/PROGRESS.txt"; }
case "$root" in "$HOME"*|*"$(id -un)"*) echo "BUILD_ROOT must not contain the home dir or user name"; exit 1;; esac
mkdir -p "$root" "$out"

log "sync source -> $src"
mkdir -p "$src"
(cd "$repo" && git ls-files -co --exclude-standard -z \
   | while IFS= read -r -d '' f; do [ -e "$f" ] && printf '%s\0' "$f"; done | tar --null -T - -cf -) | tar -xf - -C "$src"

if [ "${SKIP_DEPS:-0}" != 1 ]; then
  mkdir -p "$deps"
  if [ -n "${DEP_DOWNLOAD_CACHE:-}" ]; then
    for d in "$DEP_DOWNLOAD_CACHE"/*/; do
      n="$(basename "$d")"; ls "$d"/*.tar.* "$d"/*.zip "$d"/*.tgz >/dev/null 2>&1 || continue
      mkdir -p "$deps/$n"; cp -n "$d"/*.tar.* "$d"/*.zip "$d"/*.tgz "$deps/$n/" 2>/dev/null || true
    done
  fi
  log "deps: configure"
  cd "$root"   # outside any git work tree: dependency patches are applied relative to their own source dir
  cmake -S "$src/deps" -B "$deps" -G Ninja -DCMAKE_POLICY_VERSION_MINIMUM=3.5 -DDEP_WX_GTK3=ON \
        -DDEP_REPRODUCIBLE_PATHS=ON > "$root/deps_configure.log" 2>&1
  log "deps: build"
  CMAKE_BUILD_PARALLEL_LEVEL="$jobs" cmake --build "$deps" > "$root/deps_build.log" 2>&1
  log "deps: done"
fi

log "app: configure"
cmake -S "$src" -B "$app" -G Ninja -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_PREFIX_PATH="$deps/destdir/usr/local" -DSLIC3R_STATIC=1 -DSLIC3R_GTK=3 -DSLIC3R_PCH=ON \
      -DBBL_RELEASE_TO_PUBLIC=1 -DBBL_INTERNAL_TESTING=0 -DPRINTBOT_BUNDLE_NETWORKING=ON -DPRINTBOT_LAN_ONLY=ON \
      -DPRINTBOT_REPRODUCIBLE_PATHS=ON > "$root/app_configure.log" 2>&1
log "app: build"
cmake --build "$app" -j "$jobs" > "$root/app_build.log" 2>&1
log "app: package"
"$src/tools/release/package_linux.sh" "$src" "$app" "$out"
log "privacy check"
"$repo/tools/release/check_artifact_privacy.sh" "$out"/PrintBot-*-linux-*.AppImage | tee "$root/privacy_linux.txt"
