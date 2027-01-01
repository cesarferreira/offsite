#!/bin/sh
# Wraps bin/offsite into Offsite.app (macOS), so the client opens from Finder or the Dock.
#
#   scripts/make-app.sh [--out DIR] [--addr HOST]   (a Tailscale name, IP:PORT or ssh:HOST)
#
# The app runs `offsite connect` with no address, so it uses ~/.offsite/address; --addr
# writes that file. Build first: scripts/build.sh client. On macOS the bundle is signed ad hoc so
# Gatekeeper lets a locally built copy run.
set -eu

here=$(cd "$(dirname "$0")/.." && pwd)
out="$here/dist"
addr=""
while [ $# -gt 0 ]; do
    case "$1" in
        --out) out=${2:?}; shift 2 ;;
        --addr) addr=${2:?}; shift 2 ;;
        -h|--help) sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
        *) echo "unknown argument: $1" >&2; exit 2 ;;
    esac
done

[ -x "$here/bin/offsite" ] || { echo "build first: scripts/build.sh client" >&2; exit 1; }
version=$(sed -n 's/^ *version: "\(.*\)"/\1/p' "$here/offsite/package.blood")
app="$out/Offsite.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
# Not MacOS/offsite: on a case-insensitive disk (the macOS default) that is the same file as the
# MacOS/Offsite launcher below, which would overwrite the client with itself.
install -m 0755 "$here/bin/offsite" "$app/Contents/MacOS/offsite-client"

cat > "$app/Contents/MacOS/Offsite" <<'EOF'
#!/bin/sh
# Finder starts apps with no arguments and no terminal: connect to the saved address and keep a log.
# The client never logs what you browse (URLs, titles, file names), so the log holds only
# connection errors.
mkdir -p "$HOME/.offsite"
exec "$(dirname "$0")/offsite-client" connect 2>>"$HOME/.offsite/client.log"
EOF
chmod 0755 "$app/Contents/MacOS/Offsite"

cat > "$app/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>Offsite</string>
    <key>CFBundleDisplayName</key>
    <string>Offsite</string>
    <key>CFBundleIdentifier</key>
    <string>dev.offsite.client</string>
    <key>CFBundleIconFile</key>
    <string>Offsite</string>
    <key>CFBundleExecutable</key>
    <string>Offsite</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleVersion</key>
    <string>$version</string>
    <key>CFBundleShortVersionString</key>
    <string>$version</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.productivity</string>
</dict>
</plist>
EOF

# The icon: assets/icon.png (drawn by scripts/make-icon.swift) at every size macOS asks for.
if [ "$(uname -s)" = Darwin ] && [ -f "$here/assets/icon.png" ]; then
    set_dir=$(mktemp -d)/Offsite.iconset
    mkdir -p "$set_dir"
    for n in 16 32 128 256 512; do
        sips -z $n $n "$here/assets/icon.png" --out "$set_dir/icon_${n}x${n}.png" >/dev/null
        sips -z $((n * 2)) $((n * 2)) "$here/assets/icon.png" --out "$set_dir/icon_${n}x${n}@2x.png" >/dev/null
    done
    iconutil -c icns "$set_dir" -o "$app/Contents/Resources/Offsite.icns"
    rm -rf "$(dirname "$set_dir")"
fi

if [ -n "$addr" ]; then
    mkdir -p "$HOME/.offsite"
    printf '%s\n' "$addr" > "$HOME/.offsite/address"
    echo "saved $addr to ~/.offsite/address"
fi
if [ "$(uname -s)" = Darwin ]; then
    plutil -lint "$app/Contents/Info.plist" >/dev/null
    # The client first, then the bundle: --deep does not reach a Mach-O beside a script executable.
    { codesign --force --sign - "$app/Contents/MacOS/offsite-client" && codesign --force --sign - "$app"; } >/dev/null 2>&1 || echo "note: ad hoc signing failed; the app may need right-click > Open the first time" >&2
fi
echo "built $app"
