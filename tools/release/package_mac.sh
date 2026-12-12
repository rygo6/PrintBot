#!/bin/bash
# Package PrintBot.app (arm64) and zip it.   package_mac.sh <source dir> <app build dir> <output dir>
# Real resources, MCP relay and network plugin inside the bundle; any non-system dylib is
# bundled into Contents/Frameworks; build-machine rpaths removed; stripped; ad-hoc signed.
set -euo pipefail
src="$(cd "$1" && pwd)"; b="$(cd "$2" && pwd)/src"; out="$3"; mkdir -p "$out"; out="$(cd "$out" && pwd)"
ver=$(sed -n 's/^set(PRINTBOT_VERSION "\(.*\)")/\1/p' "$src/version.inc")
stage="$out/stage"; zip="$out/PrintBot-$ver-macos-arm64.zip"
rm -rf "$stage" "$zip"; mkdir -p "$stage"
app="$stage/PrintBot.app"
cp -pR "$b/BambuStudio.app" "$app"
rm -rf "$app/Contents/Resources"
cp -R "$src/resources" "$app/Contents/Resources"
find "$app" -name .DS_Store -delete
install -m 755 "$b/print_bot-mcp" "$app/Contents/MacOS/print_bot-mcp"
test -f "$app/Contents/MacOS/plugins/libbambu_networking.dylib"
# only Mach-O may live in Contents/MacOS for a valid signature
mv "$app/Contents/MacOS/plugins/LICENSE.open-bamboo-networking" "$app/Contents/Resources/"
cp "$src/LICENSE" "$app/Contents/Resources/LICENSE"

fw="$app/Contents/Frameworks"; mkdir -p "$fw"
ext_deps() { otool -L "$1" | tail -n +2 | awk '{print $1}' | grep -vE '^(/System/|/usr/lib/|@)' || true; }
fix_file() {
  local f="$1" ref prefix name
  case "$f" in "$fw"/*) prefix="@loader_path";; *) prefix="@executable_path/../Frameworks";; esac
  for ref in $(ext_deps "$f"); do
    name=$(basename "$ref")
    if [ ! -f "$fw/$name" ]; then
      cp -L "$ref" "$fw/$name"; chmod 644 "$fw/$name"
      install_name_tool -id "@rpath/$name" "$fw/$name" 2>/dev/null
      fix_file "$fw/$name"
    fi
    install_name_tool -change "$ref" "$prefix/$name" "$f" 2>/dev/null
  done
}
macho=("$app/Contents/MacOS/BambuStudio" "$app/Contents/MacOS/print_bot-mcp" "$app"/Contents/MacOS/plugins/*.dylib)
for f in "${macho[@]}"; do fix_file "$f"; done
rmdir "$fw" 2>/dev/null || true
for f in "${macho[@]}" "$fw"/*.dylib; do
  [ -f "$f" ] || continue
  # drop absolute (build machine) rpaths; bundled libs are referenced via @executable_path/@loader_path
  for rp in $(otool -l "$f" | awk '/cmd LC_RPATH/{getline; getline; print $2}' | grep -v '^@' || true); do
    install_name_tool -delete_rpath "$rp" "$f" 2>/dev/null || true
  done
  strip -x "$f" 2>/dev/null || true
  left=$(ext_deps "$f"); [ -z "$left" ] || { echo "unbundled deps in $f: $left"; exit 1; }
done
for f in "$fw"/*.dylib "$app"/Contents/MacOS/plugins/*.dylib "$app/Contents/MacOS/print_bot-mcp"; do
  [ -f "$f" ] && codesign --force --sign - --timestamp=none "$f"
done
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict "$app"
ditto -c -k --sequesterRsrc --keepParent "$app" "$zip"
ls -l "$zip"; shasum -a 256 "$zip"
