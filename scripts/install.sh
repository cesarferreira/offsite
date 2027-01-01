#!/bin/sh
# Installs offsite (the client window) and offsited (the server) into ~/.local/bin, and on macOS
# Offsite.app into ~/Applications. Run it on both computers, then:
#
#   offsite serve     on the computer that runs the browser (sets it up as a login service)
#   offsite client    on the computer you sit at
#
#   curl -fsSL https://raw.githubusercontent.com/cesarferreira/offsite/main/scripts/install.sh | sh
#
# Where a prebuilt archive exists (macOS on Apple silicon) it is downloaded from the latest GitHub
# release; elsewhere the source is built, which needs git, Blood 0.0.30 and Clang 20+ (in
# $BLOOD_CC). Running it again updates. Environment:
#   PREFIX=DIR            install into DIR/bin (default ~/.local)
#   OFFSITE_ARCHIVE=PATH  install from this archive instead of downloading one
#   OFFSITE_FROM_SOURCE=1 build from source even where an archive exists
#   OFFSITE_NO_APP=1      skip Offsite.app on macOS
set -eu

repo=cesarferreira/offsite
prefix=${PREFIX:-$HOME/.local}
src=${OFFSITE_DIR:-$HOME/.local/src/offsite}

die() { echo "install.sh: $*" >&2; exit 1; }
case ${1:-} in -h|--help) sed -n '2,18p' "$0" 2>/dev/null | sed 's/^# \{0,1\}//'; exit 0 ;; esac
[ $# -eq 0 ] || echo "install.sh: note: arguments are no longer needed (ignored: $*); run 'offsite serve' on the server" >&2

os=$(uname -s)
arch=$(uname -m)
case "$os-$arch" in
    Darwin-arm64) name=offsite-darwin-arm64 ;;
    *) name="" ;;
esac

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Puts a new file at $2 by moving it into place: macOS kills a signed binary whose file was
# changed in place, and a running offsite keeps its old copy.
put() {
    cp "$1" "$(dirname "$2")/.$(basename "$2").new"
    chmod 0755 "$(dirname "$2")/.$(basename "$2").new"
    mv -f "$(dirname "$2")/.$(basename "$2").new" "$2"
}

# The archive: given, downloaded from the latest release, or "" to build from source.
archive=""
if [ -n "${OFFSITE_ARCHIVE:-}" ]; then
    archive=$OFFSITE_ARCHIVE
elif [ -n "$name" ] && [ -z "${OFFSITE_FROM_SOURCE:-}" ]; then
    url="https://github.com/$repo/releases/latest/download/$name.tar.gz"
    echo "downloading $name"
    if curl -fsSL -o "$tmp/$name.tar.gz" "$url" 2>/dev/null; then
        archive="$tmp/$name.tar.gz"
    elif command -v gh >/dev/null && gh release download -R "$repo" -p "$name.tar.gz" -D "$tmp" 2>/dev/null; then
        # The repository is private: gh downloads with your GitHub login.
        archive="$tmp/$name.tar.gz"
    else
        echo "no prebuilt archive could be downloaded; building from source" >&2
    fi
fi

if [ -n "$archive" ]; then
    tar -C "$tmp" -xzf "$archive"
    dir=$(find "$tmp" -maxdepth 2 -name offsited -type f -exec dirname {} \; | head -1)
    [ -n "$dir" ] || die "the archive holds no offsited"
else
    command -v git >/dev/null || die "git is needed to build from source"
    [ -x "$HOME/.blood/bin/blood" ] && PATH="$HOME/.blood/bin:$PATH"
    [ -x "$HOME/.local/blood/blood" ] && PATH="$HOME/.local/blood:$PATH"
    export PATH
    command -v blood >/dev/null || die "building from source needs Blood 0.0.30: https://github.com/anomalyco/blood/releases"
    if [ -z "${BLOOD_CC:-}" ] && [ "$os" != Darwin ]; then die "set BLOOD_CC to Clang 20 or newer"; fi
    if [ -d "$src/.git" ]; then
        echo "updating $src"
        git -C "$src" pull --ff-only -q
    else
        echo "cloning into $src"
        mkdir -p "$(dirname "$src")"
        git clone -q "https://github.com/$repo.git" "$src"
    fi
    (cd "$src" && blood pkg fetch >/dev/null && scripts/build.sh daemon)
    # The window needs desktop libraries a headless server may lack; the server does not.
    rm -f "$src/bin/offsite"
    (cd "$src" && scripts/build.sh client) || echo "install.sh: the window client did not build (see Requirements in the README); installing the server only" >&2
    dir="$src/bin"
    if [ "$os" = Darwin ] && [ -z "${OFFSITE_NO_APP:-}" ] && [ -x "$dir/offsite" ]; then
        (cd "$src" && scripts/make-app.sh --out "$tmp" >/dev/null)
        dir_app="$tmp"
    fi
fi

mkdir -p "$prefix/bin"
put "$dir/offsited" "$prefix/bin/offsited"
client=""
if [ -x "$dir/offsite" ]; then
    put "$dir/offsite" "$prefix/bin/offsite"
    client=1
    echo "installed $prefix/bin/offsite and $prefix/bin/offsited"
else
    rm -f "$prefix/bin/offsite"
    echo "installed $prefix/bin/offsited (server only)"
fi

app_from=${dir_app:-$dir}
if [ "$os" = Darwin ] && [ -z "${OFFSITE_NO_APP:-}" ] && [ -d "$app_from/Offsite.app" ]; then
    # Update the copy already in /Applications (where the Dock points) rather than add a second.
    apps="$HOME/Applications"
    if [ -d /Applications/Offsite.app ] && [ -w /Applications ]; then apps=/Applications; fi
    mkdir -p "$apps"
    replaced=""
    [ -d "$apps/Offsite.app" ] && replaced=1
    rm -rf "$apps/Offsite.app"
    cp -R "$app_from/Offsite.app" "$apps/"
    echo "installed $apps/Offsite.app"
    # While the old app was gone, the Dock cached a blank icon for it. Its cache is only a
    # cache: drop it and restart the Dock, which redraws every icon from the apps.
    if [ -n "$replaced" ]; then
        /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$apps/Offsite.app" 2>/dev/null || true
        rm -f "$(getconf DARWIN_USER_CACHE_DIR 2>/dev/null)com.apple.dock.iconcache"
        killall Dock 2>/dev/null || true
    fi
fi

# An installed service keeps running the old binary: restart it on the new one, with its flags.
if [ -f "$HOME/Library/LaunchAgents/dev.offsite.offsited.plist" ] || [ -f "$HOME/.config/systemd/user/offsited.service" ]; then
    echo "restarting the offsited service on the new version"
    "$prefix/bin/offsited" serve || echo "install.sh: warning: restarting the service failed; run: offsite serve" >&2
fi

case ":$PATH:" in
    *":$prefix/bin:"*) ;;
    *) echo "note: $prefix/bin is not on your PATH; add it (e.g. in ~/.zshrc: export PATH=\"$prefix/bin:\$PATH\")" ;;
esac
command -v tailscale >/dev/null || [ -d /Applications/Tailscale.app ] || \
    echo "note: install Tailscale on both computers (https://tailscale.com/download) and sign in to the same account"
echo
echo "next:"
if [ -n "$client" ]; then
    echo "  on the computer that runs the browser:  offsite serve"
    echo "  on the computer you sit at:             offsite client"
else
    echo "  here, the computer that runs the browser:  offsited serve"
fi
