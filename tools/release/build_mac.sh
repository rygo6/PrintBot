#!/bin/bash
# Release build of PrintBot for macOS arm64 (deps + app + zip) from a neutral path.
#
#   tools/release/build_mac.sh              # BUILD_ROOT defaults to /private/var/tmp/pb
#
# Same approach as build_linux.sh: copy the tree to a neutral root, build deps and app with
# path maps. Homebrew dylibs the deps pick up (zstd, Imath, liblzma) are bundled by package_mac.sh.
# Env: BUILD_ROOT, JOBS, OSX_DEPLOYMENT_TARGET (default 11.3), DEP_DOWNLOAD_CACHE, SKIP_DEPS=1.
set -euo pipefail
repo="$(cd "$(dirname "$0")/../.." && pwd)"
root="${BUILD_ROOT:-/private/var/tmp/pb}"
jobs="${JOBS:-$(sysctl -n hw.ncpu)}"
target="${OSX_DEPLOYMENT_TARGET:-11.3}"
src="$root/src"; deps="$root/deps-build"; app="$root/app-build"; out="$root/out"
dd="$deps/BambuStudio_deps"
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
  cd "$root"   # outside any git work tree: dependency patches are applied relative to their own source dir
  log "deps: configure"
  cmake -S "$src/deps" -B "$deps" -G Ninja -DDESTDIR="$dd" -DOPENSSL_ARCH=darwin64-arm64-cc \
        -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET="$target" \
        -DDEP_REPRODUCIBLE_PATHS=ON > "$root/deps_configure.log" 2>&1
  log "deps: build"
  CMAKE_BUILD_PARALLEL_LEVEL="$jobs" cmake --build "$deps" --target deps > "$root/deps_build.log" 2>&1
  log "deps: done"
fi

log "app: configure"
cmake -S "$src" -B "$app" -G Ninja -DCMAKE_BUILD_TYPE=Release -DBBL_RELEASE_TO_PUBLIC=1 -DBBL_INTERNAL_TESTING=0 \
      -DCMAKE_PREFIX_PATH="$dd/usr/local" \
      -DOPENSSL_ROOT_DIR="$dd/usr/local" -DCMAKE_MACOSX_RPATH=ON -DCMAKE_MACOSX_BUNDLE=ON \
      -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET="$target" \
      -DPRINTBOT_BUNDLE_NETWORKING=ON -DPRINTBOT_LAN_ONLY=ON -DPRINTBOT_REPRODUCIBLE_PATHS=ON \
      > "$root/app_configure.log" 2>&1
log "app: build"
cmake --build "$app" -j "$jobs" > "$root/app_build.log" 2>&1
log "app: package"
"$src/tools/release/package_mac.sh" "$src" "$app" "$out"
log "privacy check"
"$repo/tools/release/check_artifact_privacy.sh" "$out"/PrintBot-*-macos-*.zip | tee "$root/privacy_mac.txt"
