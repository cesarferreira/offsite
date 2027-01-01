#!/bin/sh
# Builds bin/offsited and bin/offsite, then runs the unit tests.
#
#   scripts/build.sh            build both, run tests
#   scripts/build.sh daemon     build only offsited (the Mac mini needs nothing else)
#   scripts/build.sh client     build only offsite
#   scripts/build.sh test       run the unit tests only
#
# Needs Blood 0.0.30 on PATH and Clang 20+ in $BLOOD_CC (on macOS the Xcode clang works).
set -eu
cd "$(dirname "$0")/.."

what=${1:-all}
command -v blood >/dev/null || { echo "build.sh: blood not on PATH" >&2; exit 1; }
if [ -z "${BLOOD_CC:-}" ]; then
    if [ "$(uname -s)" = Darwin ]; then BLOOD_CC=$(xcrun -f clang); export BLOOD_CC
    else echo "build.sh: set BLOOD_CC to Clang 20 or newer" >&2; exit 1; fi
fi
case $what in all|daemon|client|test) ;; *) echo "build.sh: unknown target $what (all, daemon, client, test)" >&2; exit 2 ;; esac
mkdir -p bin

case $what in
    all|daemon) (cd offsited && blood build -o ../bin/offsited) ;;
esac
case $what in
    all|client) (cd offsite && blood build -o ../bin/offsite) ;;
esac
if [ "$what" = all ] || [ "$what" = test ]; then
    # The native test engine fails to link on Blood 0.0.19 (docs/toolchain.md); the VM engine works.
    blood test --engine vm proto/lib_tests.blood offsited/input_tests.blood \
        offsited/adapt_tests.blood offsited/tabs_tests.blood offsited/downloads_tests.blood offsited/policy_tests.blood offsited/engine_tests.blood offsited/cli_tests.blood offsited/serve_tests.blood offsited/tailnet_tests.blood \
        offsite/keys_tests.blood offsite/strip_tests.blood offsite/omnibar_tests.blood offsite/tailnet_tests.blood
    # These touch real files, which the VM refuses; they link natively.
    blood test offsited/store_tests.blood offsite/save_tests.blood
fi
