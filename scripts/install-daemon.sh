#!/bin/sh
# Installs elsewhered as a per-user service that starts at login and restarts if it exits:
# a launchd agent on macOS, a systemd user unit on Linux.
#
#   scripts/install-daemon.sh --chrome PATH [--listen HOST:PORT] [--prefix DIR] [--url URL]
#   scripts/install-daemon.sh --print ...     show the service file, change nothing
#   scripts/install-daemon.sh --uninstall     stop and remove the service (keeps ~/.elsewhere)
#
# --listen defaults to this machine's Tailscale address (`tailscale ip -4`) on port 7878, so only
# your tailnet can reach it. Build first: scripts/build.sh daemon.
set -eu

here=$(cd "$(dirname "$0")/.." && pwd)
prefix="$HOME/.local"
chrome=""
listen=""
url=""
mode=install
label=dev.elsewhere.elsewhered

usage() { sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }

while [ $# -gt 0 ]; do
    case "$1" in
        --chrome) chrome=${2:?}; shift 2 ;;
        --listen) listen=${2:?}; shift 2 ;;
        --prefix) prefix=${2:?}; shift 2 ;;
        --url) url=${2:?}; shift 2 ;;
        --print) mode=print; shift ;;
        --uninstall) mode=uninstall; shift ;;
        -h|--help) usage ;;
        *) echo "unknown argument: $1" >&2; usage ;;
    esac
done

# ELSEWHERE_INSTALL_OS=Darwin|Linux picks the service format, for checking `--print` output elsewhere.
os=${ELSEWHERE_INSTALL_OS:-$(uname -s)}
plist="$HOME/Library/LaunchAgents/$label.plist"
unit="$HOME/.config/systemd/user/elsewhered.service"

if [ "$mode" = uninstall ]; then
    if [ "$os" = Darwin ]; then
        launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
        rm -f "$plist"
    else
        systemctl --user disable --now elsewhered.service 2>/dev/null || true
        rm -f "$unit"
        systemctl --user daemon-reload 2>/dev/null || true
    fi
    rm -f "$prefix/bin/elsewhered"
    echo "removed the elsewhered service; ~/.elsewhere (token, profile, saved tabs) is kept"
    exit 0
fi

[ -n "$chrome" ] || { echo "--chrome PATH is required (Chrome for Testing's chrome-headless-shell)" >&2; exit 2; }
if [ "$mode" = install ] && [ ! -x "$chrome" ]; then
    echo "not executable: $chrome" >&2
    exit 1
fi
if [ -z "$listen" ]; then
    if ip=$(tailscale ip -4 2>/dev/null | head -n 1) && [ -n "$ip" ]; then
        listen="$ip:7878"
    else
        echo "tailscale is not running here; pass --listen HOST:PORT (127.0.0.1:7878 for local use)" >&2
        exit 1
    fi
fi

bin="$prefix/bin/elsewhered"
log="$HOME/.elsewhere/elsewhered.log"

# Arguments, one per line, for both service formats.
args=$(printf '%s\n' "$bin" --listen "$listen" --chrome "$chrome")
if [ -n "$url" ]; then args=$(printf '%s\n%s\n%s' "$args" --url "$url"); fi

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
Description=Elsewhere remote browser daemon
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

[ -x "$here/bin/elsewhered" ] || { echo "build first: scripts/build.sh daemon" >&2; exit 1; }
mkdir -p "$prefix/bin" "$HOME/.elsewhere" "$(dirname "$target")"
install -m 0755 "$here/bin/elsewhered" "$bin"
printf '%s\n' "$content" > "$target"

if [ "$os" = Darwin ]; then
    plutil -lint "$target" >/dev/null
    launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
    launchctl bootstrap "gui/$(id -u)" "$target"
else
    systemctl --user daemon-reload
    systemctl --user enable --now elsewhered.service
fi
echo "elsewhered installed at $bin, listening on $listen; log: $log"
echo "copy ~/.elsewhere/token to the client's ~/.elsewhere/token once the daemon has created it"
