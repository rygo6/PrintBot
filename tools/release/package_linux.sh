#!/bin/bash
# Assemble the PrintBot AppImage.   package_linux.sh <source dir> <app build dir> <output dir>
set -euo pipefail
src="$(cd "$1" && pwd)"; b="$(cd "$2" && pwd)"; out="$3"; mkdir -p "$out"; out="$(cd "$out" && pwd)"
ver=$(sed -n 's/^set(PRINTBOT_VERSION "\(.*\)")/\1/p' "$src/version.inc")
ad="$b/AppDir"; rm -rf "$ad"; mkdir -p "$ad/bin/plugins"
install -m755 "$b/src/bambu-studio" "$b/src/print_bot-mcp" "$ad/bin/"
cp -a "$b"/src/lib*.so* "$ad/bin/"
cp -a "$b/src/plugins/." "$ad/bin/plugins/"
cp -a "$src/resources" "$ad/resources"
strip --strip-unneeded "$ad/bin/bambu-studio" "$ad/bin/print_bot-mcp" "$ad"/bin/lib*.so* "$ad"/bin/plugins/*.so
# drop identifying ELF notes / comments that strip keeps
for f in "$ad/bin/bambu-studio" "$ad/bin/print_bot-mcp" "$ad"/bin/lib*.so* "$ad"/bin/plugins/*.so; do
  [ -L "$f" ] || objcopy --remove-section=.comment "$f" 2>/dev/null || true
done
cp "$src/LICENSE" "$ad/LICENSE"
cat > "$ad/AppRun" <<'RUN'
#!/bin/bash
# PrintBot AppImage entry point.  `PrintBot-*.AppImage --mcp [args]` runs the print_bot-mcp server instead of the GUI.
HERE="$(dirname "$(readlink -f "$0")")"
export LD_LIBRARY_PATH="$HERE/bin${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
unset PYTHONHOME PYTHONPATH
export GDK_BACKEND="${GDK_BACKEND:-x11}"   # the 3D canvas is X11-only; runs through XWayland on Wayland
if [ -z "${SSL_CERT_FILE:-}" ]; then
    for f in /etc/ssl/certs/ca-certificates.crt /etc/pki/tls/certs/ca-bundle.crt /etc/ssl/ca-bundle.pem /etc/ssl/cert.pem; do
        [ -f "$f" ] && { export SSL_CERT_FILE="$f"; break; }
    done
fi
if [ "${1:-}" = "--mcp" ]; then
    shift
    exec "$HERE/bin/print_bot-mcp" --resources "$HERE/resources" "$@"
fi
exec "$HERE/bin/bambu-studio" "$@"
RUN
chmod 755 "$ad/AppRun"
cp "$src/resources/images/BambuStudio_192px.png" "$ad/printbot.png"
cat > "$ad/printbot.desktop" <<DESK
[Desktop Entry]
Name=PrintBot
GenericName=3D Printing Software
Comment=LAN-only Bambu Lab slicer with an MCP server
Exec=AppRun %U
Icon=printbot
Terminal=false
Type=Application
Categories=Graphics;3DGraphics;Engineering;
MimeType=model/stl;model/3mf;application/vnd.ms-3mfdocument;application/prs.wavefront-obj;model/step;
Keywords=3D;Printing;Slicer;slice;printer;gcode;stl;obj;3mf;
StartupNotify=false
StartupWMClass=bambu-studio
X-AppImage-Version=$ver
DESK
tool="$b/appimagetool-x86_64.AppImage"
[ -x "$tool" ] || { curl -fsSL -o "$tool" https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage; chmod +x "$tool"; }
f="$out/PrintBot-$ver-linux-x86_64.AppImage"
ARCH=x86_64 "$tool" --appimage-extract-and-run --no-appstream "$ad" "$f" > "$b/appimagetool.log" 2>&1
chmod 755 "$f"; ls -la "$f"
