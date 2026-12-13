#!/usr/bin/env bash
# A persistent Linux slicer for automation. Never use the desktop display or session bus.
set -euo pipefail
umask 077
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ ${PRINTBOT_MCP_DISABLE:-} == 1 ]]; then
    echo "PrintBot MCP is disabled" >&2
    exit 1
fi
name=agent
if [[ ${PRINTBOT_MCP_TEST_NO_SEND:-} == 1 ]]; then name=agent-test; fi
runtime="${XDG_RUNTIME_DIR:?a user runtime directory is required}/print_bot/$name"
unit="printbot-$name.service"
source_dir="${XDG_CONFIG_HOME:-$HOME/.config}/PrintBot"
mkdir -p "$runtime"
chmod 700 "$runtime"
export PRINTBOT_MCP_SOCKET="$runtime/mcp.sock"
if [[ ${1:-} == --serve ]]; then
    unset DISPLAY WAYLAND_DISPLAY XAUTHORITY DBUS_SESSION_BUS_ADDRESS DESKTOP_STARTUP_ID XDG_ACTIVATION_TOKEN
    unset SESSION_MANAGER AT_SPI_BUS_ADDRESS GNOME_DESKTOP_SESSION_ID
    export GDK_BACKEND=x11 GDK_SCALE=1 LIBGL_ALWAYS_SOFTWARE=1 NO_AT_BRIDGE=1
    data="$runtime/profile"
    [[ -d "$data" && ! -L "$data" ]] || exit 1
    # Snapshot user preferences and printer pairing. Do not share mutable GUI state.
    for entry in BambuStudio.conf certs obn.conf obn.env printers slicer_cert.pem slicer_crl.pem slicer_key.pem system user; do
        if [[ -e "$source_dir/$entry" ]]; then cp -R -- "$source_dir/$entry" "$data/"; fi
    done
    mkdir -p "$source_dir/mcp-print-authorizations"
    ln -s "$source_dir/mcp-print-authorizations" "$data/mcp-print-authorizations"
    exec xvfb-run -a -s '-screen 0 1920x1200x24' dbus-run-session -- \
        "$here/print_bot.sh" --datadir "$data"
fi
for tool in flock systemd-run systemctl xvfb-run Xvfb xauth dbus-run-session; do
    command -v "$tool" >/dev/null || { echo "PrintBot agent requires $tool" >&2; exit 1; }
done
(
    flock -x 9
    if ! systemctl --user is-active --quiet "$unit"; then
        systemd-run --user --quiet --collect --unit="$unit" \
            --property="RuntimeDirectory=print_bot/$name/profile" --property=RuntimeDirectoryMode=0700 \
            --property=Nice=10 --property=UMask=0077 --property=StandardOutput=null --property=StandardError=null \
            --setenv="PRINTBOT_MCP_TEST_NO_SEND=${PRINTBOT_MCP_TEST_NO_SEND:-0}" \
            --setenv="XDG_CONFIG_HOME=${XDG_CONFIG_HOME:-$HOME/.config}" "$here/print_bot-agent.sh" --serve
    fi
) 9>"$runtime/start.lock"
exec "$here/build/src/print_bot-mcp" --resources "$here/resources" "$@" --gui --socket "$PRINTBOT_MCP_SOCKET" --wait 30
