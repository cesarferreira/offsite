#!/bin/sh
# Installs the freshly built bin/offsited into PREFIX/bin and sets it up as the login service with
# `offsited serve` (see `offsited serve --help`). For a checkout; an installed offsite runs
# `offsite serve` instead.
#
#   scripts/install-daemon.sh [--prefix DIR] [serve flags: --chrome PATH | --blood-browser PATH, --port N, --allow-downloads, --no-tailscale, ...]
#   scripts/install-daemon.sh --print ...     show the service file, change nothing
#   scripts/install-daemon.sh --uninstall     stop and remove the service (keeps ~/.offsite)
set -eu

here=$(cd "$(dirname "$0")/.." && pwd)
prefix="$HOME/.local"
if [ "${1:-}" = --prefix ]; then prefix=${2:?}; shift 2; fi

case " $* " in
    *" --print "*) exec "$here/bin/offsited" serve "$@" ;;
    *" --uninstall "*)
        prog="$here/bin/offsited"
        [ -x "$prog" ] || prog="$prefix/bin/offsited"
        "$prog" serve --uninstall
        rm -f "$prefix/bin/offsited"
        exit 0 ;;
esac
[ -x "$here/bin/offsited" ] || { echo "build first: scripts/build.sh daemon" >&2; exit 1; }
mkdir -p "$prefix/bin"
# A new file moved into place, not written over the old one: macOS kills a signed binary whose
# file was changed in place.
cp "$here/bin/offsited" "$prefix/bin/.offsited.new"
chmod 0755 "$prefix/bin/.offsited.new"
mv -f "$prefix/bin/.offsited.new" "$prefix/bin/offsited"
exec "$prefix/bin/offsited" serve "$@"
