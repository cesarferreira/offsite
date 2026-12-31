#!/bin/sh
# Builds bin/elsewhered and bin/elsewhere, then runs the unit tests.
#
#   scripts/build.sh            build both, run tests
#   scripts/build.sh daemon     build only elsewhered (the Mac mini needs nothing else)
#   scripts/build.sh client     build only elsewhere
#   scripts/build.sh test       run the unit tests only
#
# Needs Blood 0.0.19 on PATH and Clang 20+ in $BLOOD_CC (on macOS the Xcode clang works).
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
    all|daemon) (cd elsewhered && blood build -o ../bin/elsewhered) ;;
esac
case $what in
    all|client) (cd elsewhere && blood build -o ../bin/elsewhere) ;;
esac
if [ "$what" = all ] || [ "$what" = test ]; then
    # The native test engine fails to link on Blood 0.0.19 (see README); the VM engine works.
    blood test --engine vm proto/lib_tests.blood elsewhered/input_tests.blood \
        elsewhered/adapt_tests.blood elsewhered/tabs_tests.blood elsewhered/downloads_tests.blood elsewhered/policy_tests.blood elsewhered/engine_tests.blood elsewhered/cli_tests.blood \
        elsewhere/keys_tests.blood elsewhere/strip_tests.blood elsewhere/omnibar_tests.blood
    # These touch real files, which the VM refuses; they link natively.
    blood test elsewhered/store_tests.blood elsewhere/save_tests.blood
fi
