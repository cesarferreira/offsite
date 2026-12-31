#!/bin/sh
# Wraps bin/elsewhere into Elsewhere.app (macOS), so the client opens from Finder or the Dock.
#
#   scripts/make-app.sh [--out DIR] [--addr ssh:HOST]
#
# The app runs `elsewhere connect` with no address, so it uses ~/.elsewhere/address; --addr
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

[ -x "$here/bin/elsewhere" ] || { echo "build first: scripts/build.sh client" >&2; exit 1; }
version=$(sed -n 's/^ *version: "\(.*\)"/\1/p' "$here/elsewhere/package.blood")
app="$out/Elsewhere.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 0755 "$here/bin/elsewhere" "$app/Contents/MacOS/elsewhere"

cat > "$app/Contents/MacOS/Elsewhere" <<'EOF'
#!/bin/sh
# Finder starts apps with no arguments and no terminal: connect to the saved address and keep a log.
# The client never logs what you browse (URLs, titles, file names), so the log holds only
# connection errors.
mkdir -p "$HOME/.elsewhere"
exec "$(dirname "$0")/elsewhere" connect 2>>"$HOME/.elsewhere/client.log"
EOF
chmod 0755 "$app/Contents/MacOS/Elsewhere"

cat > "$app/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>Elsewhere</string>
    <key>CFBundleDisplayName</key>
    <string>Elsewhere</string>
    <key>CFBundleIdentifier</key>
    <string>dev.elsewhere.client</string>
    <key>CFBundleExecutable</key>
    <string>Elsewhere</string>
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

if [ -n "$addr" ]; then
    mkdir -p "$HOME/.elsewhere"
    printf '%s\n' "$addr" > "$HOME/.elsewhere/address"
    echo "saved $addr to ~/.elsewhere/address"
fi
if [ "$(uname -s)" = Darwin ]; then
    plutil -lint "$app/Contents/Info.plist" >/dev/null
    codesign --force --deep --sign - "$app" >/dev/null 2>&1 || echo "note: ad hoc signing failed; the app may need right-click > Open the first time" >&2
fi
echo "built $app"
