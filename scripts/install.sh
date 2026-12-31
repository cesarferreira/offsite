#!/bin/sh
# Installs Offsite from source: the server (offsited, as a login service) or the client.
#
#   curl -fsSL https://raw.githubusercontent.com/cesarferreira/offsite/main/scripts/install.sh | sh -s -- server --chrome PATH
#   curl -fsSL https://raw.githubusercontent.com/cesarferreira/offsite/main/scripts/install.sh | sh -s -- server --blood-browser PATH
#   curl -fsSL https://raw.githubusercontent.com/cesarferreira/offsite/main/scripts/install.sh | sh -s -- client --host mac-mini
#
# server: builds offsited and runs scripts/install-daemon.sh with the remaining arguments
#         (--chrome PATH or --blood-browser PATH, plus e.g. --port N, --allow-downloads).
# client: builds offsite into ~/.local/bin; with --host HOST (a Tailscale name, or ssh:HOST) it remembers it as the
#         server, and on macOS also installs ~/Applications/Offsite.app.
#
# Needs git, Blood 0.0.19 on PATH (https://github.com/anomalyco/blood/releases) and Clang 20+ in
# $BLOOD_CC (on macOS the Xcode clang is used). The source goes to $OFFSITE_DIR
# (default ~/.local/src/offsite); running the script again updates and rebuilds it.
set -eu

repo=${OFFSITE_REPO:-https://github.com/cesarferreira/offsite.git}
dir=${OFFSITE_DIR:-$HOME/.local/src/offsite}

usage() { sed -n '2,16p' "$0" 2>/dev/null | sed 's/^# \{0,1\}//' || true; }
die() { echo "install.sh: $*" >&2; exit 1; }

role=${1:-}
case $role in
    server|client) shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "usage: install.sh server --chrome PATH | --blood-browser PATH [install-daemon options]" >&2
       echo "       install.sh client [--host HOST]" >&2
       exit 2 ;;
esac

command -v git >/dev/null || die "git is needed"
[ -x "$HOME/.blood/bin/blood" ] && PATH="$HOME/.blood/bin:$PATH"
[ -x "$HOME/.local/blood/blood" ] && PATH="$HOME/.local/blood:$PATH"
command -v blood >/dev/null || die "Blood 0.0.19 is needed: see https://github.com/anomalyco/blood/releases"
case $(blood --version 2>/dev/null) in
    *0.0.19*) ;;
    *) echo "install.sh: warning: built and tested with Blood 0.0.19; found $(blood --version 2>/dev/null | head -1)" >&2 ;;
esac
if [ -z "${BLOOD_CC:-}" ] && [ "$(uname -s)" != Darwin ]; then die "set BLOOD_CC to Clang 20 or newer"; fi
export PATH

if [ -d "$dir/.git" ]; then
    echo "updating $dir"
    git -C "$dir" pull --ff-only -q
else
    echo "cloning $repo into $dir"
    mkdir -p "$(dirname "$dir")"
    git clone -q "$repo" "$dir"
fi
cd "$dir"
# Blood's package dependencies (pkg/ui, pkg/bsqlite, ...) into its cache; a new machine has none.
echo "fetching Blood packages"
blood pkg fetch >/dev/null

if [ "$role" = server ]; then
    scripts/build.sh daemon
    scripts/install-daemon.sh "$@"
    exit 0
fi

host=""
while [ $# -gt 0 ]; do
    case $1 in
        --host) host=${2:?--host takes a value}; shift 2 ;;
        *) die "unknown client option: $1" ;;
    esac
done
scripts/build.sh client
mkdir -p "$HOME/.local/bin"
install -m 0755 bin/offsite "$HOME/.local/bin/offsite"
echo "installed $HOME/.local/bin/offsite"
if [ -n "$host" ]; then
    mkdir -p "$HOME/.offsite"
    printf '%s\n' "$host" > "$HOME/.offsite/address"
    echo "server: $host (in ~/.offsite/address)"
fi
if [ "$(uname -s)" = Darwin ]; then
    if [ -n "$host" ]; then scripts/make-app.sh --addr "$host"; else scripts/make-app.sh; fi
    mkdir -p "$HOME/Applications"
    rm -rf "$HOME/Applications/Offsite.app"
    cp -R dist/Offsite.app "$HOME/Applications/"
    echo "installed $HOME/Applications/Offsite.app"
fi
echo "run: offsite${host:+ $host}   (a device of another Tailscale account first runs: offsite pair ${host:-HOST} CODE)"
