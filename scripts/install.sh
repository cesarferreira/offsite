#!/bin/sh
# Installs Elsewhere from source: the server (elsewhered, as a login service) or the client.
#
#   curl -fsSL https://raw.githubusercontent.com/cesarferreira/elsewhere/main/scripts/install.sh | sh -s -- server --chrome PATH
#   curl -fsSL https://raw.githubusercontent.com/cesarferreira/elsewhere/main/scripts/install.sh | sh -s -- server --blood-browser PATH
#   curl -fsSL https://raw.githubusercontent.com/cesarferreira/elsewhere/main/scripts/install.sh | sh -s -- client --host mini
#
# server: builds elsewhered and runs scripts/install-daemon.sh with the remaining arguments
#         (--chrome PATH or --blood-browser PATH, plus e.g. --port N, --allow-downloads).
# client: builds elsewhere into ~/.local/bin; with --host HOST it remembers ssh:HOST as the
#         server, and on macOS also installs ~/Applications/Elsewhere.app.
#
# Needs git, Blood 0.0.19 on PATH (https://github.com/anomalyco/blood/releases) and Clang 20+ in
# $BLOOD_CC (on macOS the Xcode clang is used). The source goes to $ELSEWHERE_DIR
# (default ~/.local/src/elsewhere); running the script again updates and rebuilds it.
set -eu

repo=${ELSEWHERE_REPO:-https://github.com/cesarferreira/elsewhere.git}
dir=${ELSEWHERE_DIR:-$HOME/.local/src/elsewhere}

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
install -m 0755 bin/elsewhere "$HOME/.local/bin/elsewhere"
echo "installed $HOME/.local/bin/elsewhere"
if [ -n "$host" ]; then
    mkdir -p "$HOME/.elsewhere"
    printf 'ssh:%s\n' "$host" > "$HOME/.elsewhere/address"
    echo "server: ssh:$host (in ~/.elsewhere/address)"
fi
if [ "$(uname -s)" = Darwin ]; then
    if [ -n "$host" ]; then scripts/make-app.sh --addr "ssh:$host"; else scripts/make-app.sh; fi
    mkdir -p "$HOME/Applications"
    rm -rf "$HOME/Applications/Elsewhere.app"
    cp -R dist/Elsewhere.app "$HOME/Applications/"
    echo "installed $HOME/Applications/Elsewhere.app"
fi
echo "check ssh works without a prompt (ssh ${host:-HOST} true), then run: elsewhere connect${host:+ ssh:$host}"
