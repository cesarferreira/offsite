#!/bin/sh
# Installs offsited as a per-user service that starts at login and restarts if it exits:
# a launchd agent on macOS, a systemd user unit on Linux.
#
#   scripts/install-daemon.sh --blood-browser PATH | --chrome PATH  [--port N] [--prefix DIR] [--url URL] [--allow-downloads] [--no-tailscale]
#   scripts/install-daemon.sh --print ...     show the service file, change nothing
#   scripts/install-daemon.sh --uninstall     stop and remove the service (keeps ~/.offsite)
#
# The daemon listens on 127.0.0.1 and on this machine's Tailscale address (port 7330 by default),
# never on a plain LAN address. Your own devices on the tailnet connect with `offsite HOST`;
# others pair once (`offsited pair`). --no-tailscale keeps it on loopback, reached only through
# `offsite ssh:HOST`. The engine is whichever binary you name: --blood-browser (experimental,
# controlled test pages only) or --chrome (Chromium). Build first: scripts/build.sh daemon.
set -eu

here=$(cd "$(dirname "$0")/.." && pwd)
prefix="$HOME/.local"
chrome=""
blood=""
port=7330
url=""
downloads=""
tailscale=1
mode=install
label=dev.offsite.offsited

usage() { sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }

while [ $# -gt 0 ]; do
    case "$1" in
        --chrome) chrome=${2:?}; shift 2 ;;
        --blood-browser) blood=${2:?}; shift 2 ;;
        --port) port=${2:?}; shift 2 ;;
        --prefix) prefix=${2:?}; shift 2 ;;
        --url) url=${2:?}; shift 2 ;;
        --allow-downloads) downloads=1; shift ;;
        --no-tailscale) tailscale=""; shift ;;
        --print) mode=print; shift ;;
        --uninstall) mode=uninstall; shift ;;
        -h|--help) usage ;;
        *) echo "unknown argument: $1" >&2; usage ;;
    esac
done

# OFFSITE_INSTALL_OS=Darwin|Linux picks the service format, for checking `--print` output elsewhere.
os=${OFFSITE_INSTALL_OS:-$(uname -s)}
plist="$HOME/Library/LaunchAgents/$label.plist"
unit="$HOME/.config/systemd/user/offsited.service"

if [ "$mode" = uninstall ]; then
    if [ "$os" = Darwin ]; then
        launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
        rm -f "$plist"
    else
        systemctl --user disable --now offsited.service 2>/dev/null || true
        rm -f "$unit"
        systemctl --user daemon-reload 2>/dev/null || true
    fi
    rm -f "$prefix/bin/offsited"
    echo "removed the offsited service; ~/.offsite (token, profile, saved tabs) is kept"
    exit 0
fi

if [ -n "$chrome" ] && [ -n "$blood" ]; then echo "pick one engine: --blood-browser or --chrome" >&2; exit 2; fi
engine_bin=${blood:-$chrome}
[ -n "$engine_bin" ] || { echo "name an engine: --blood-browser PATH (experimental) or --chrome PATH (chrome-headless-shell)" >&2; exit 2; }
if [ "$mode" = install ] && [ ! -x "$engine_bin" ]; then
    echo "not executable: $engine_bin" >&2
    exit 1
fi
case "$port" in ''|*[!0-9]*) echo "--port takes a number" >&2; exit 2 ;; esac
listen="127.0.0.1:$port"

bin="$prefix/bin/offsited"
log="$HOME/.offsite/offsited.log"

# Arguments, one per line, for both service formats.
if [ -n "$blood" ]; then
    args=$(printf '%s\n' "$bin" --listen "$listen" --engine blood --blood-browser "$blood")
else
    args=$(printf '%s\n' "$bin" --listen "$listen" --engine chromium --chrome "$chrome")
fi
if [ -n "$url" ]; then args=$(printf '%s\n%s\n%s' "$args" --url "$url"); fi
if [ -n "$downloads" ]; then args=$(printf '%s\n%s' "$args" --allow-downloads); fi
if [ -n "$tailscale" ]; then args=$(printf '%s\n%s' "$args" --tailscale); fi

xml_escape() { sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }

launchd_plist() {
    cat <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$label</string>
    <key>ProgramArguments</key>
    <array>
EOF
    printf '%s\n' "$args" | xml_escape | while IFS= read -r a; do printf '        <string>%s</string>\n' "$a"; done
    cat <<EOF
    </array>
    <key>EnvironmentVariables</key>
    <dict>
        <key>PATH</key>
        <string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
    </dict>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>ThrottleInterval</key>
    <integer>10</integer>
    <key>ProcessType</key>
    <string>Interactive</string>
    <key>StandardOutPath</key>
    <string>$(printf '%s' "$log" | xml_escape)</string>
    <key>StandardErrorPath</key>
    <string>$(printf '%s' "$log" | xml_escape)</string>
</dict>
</plist>
EOF
}

# systemd splits ExecStart on spaces; quote each argument and escape what it treats specially.
systemd_unit() {
    exec_line=$(printf '%s\n' "$args" | while IFS= read -r a; do
        printf '"%s" ' "$(printf '%s' "$a" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/%/%%/g' -e 's/\$/$$/g')"
    done)
    cat <<EOF
[Unit]
Description=Offsite remote browser daemon
After=network-online.target

[Service]
ExecStart=${exec_line% }
Restart=on-failure
RestartSec=5
StandardOutput=append:$log
StandardError=append:$log

[Install]
WantedBy=default.target
EOF
}

if [ "$os" = Darwin ]; then content=$(launchd_plist); target=$plist; else content=$(systemd_unit); target=$unit; fi

if [ "$mode" = print ]; then
    printf '%s\n' "$content"
    exit 0
fi

[ -x "$here/bin/offsited" ] || { echo "build first: scripts/build.sh daemon" >&2; exit 1; }
mkdir -p "$prefix/bin" "$HOME/.offsite" "$(dirname "$target")"
install -m 0755 "$here/bin/offsited" "$bin"
printf '%s\n' "$content" > "$target"

if [ "$os" = Darwin ]; then
    plutil -lint "$target" >/dev/null
    launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
    # bootout returns before launchd has removed the service; bootstrapping
    # while it is still there fails with "Input/output error".
    n=0
    while launchctl print "gui/$(id -u)/$label" >/dev/null 2>&1 && [ $n -lt 50 ]; do
        sleep 0.2; n=$((n + 1))
    done
    launchctl bootstrap "gui/$(id -u)" "$target"
else
    systemctl --user daemon-reload
    systemctl --user enable --now offsited.service
fi
echo "offsited installed at $bin, listening on $listen; log: $log"
echo "check it with: $bin doctor && $bin status"
if [ -n "$tailscale" ]; then
    echo "then on the client (same Tailscale account): offsite <this machine's Tailscale name>"
    echo "a device of another account: run '$bin pair' here, then 'offsite pair <name> CODE' there"
else
    echo "then on the client: offsite ssh:<this host> (it fetches the token over ssh)"
fi
