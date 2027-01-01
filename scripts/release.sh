#!/bin/sh
# Builds the prebuilt archive the install script downloads: dist/offsite-OS-ARCH.tar.gz holding
# offsite and offsited (and on macOS Offsite.app), plus its .sha256.
#
#   scripts/release.sh              build and test, then write the archive
#   scripts/release.sh --publish    also upload it as GitHub release vVERSION, tagged at HEAD
#                                   (needs gh, a clean tree pushed to origin/main, and a tag that
#                                   does not exist yet: bump version in offsite/package.blood first)
set -eu
cd "$(dirname "$0")/.."

publish=""
case ${1:-} in --publish) publish=1 ;; "") ;; *) echo "usage: scripts/release.sh [--publish]" >&2; exit 2 ;; esac

os=$(uname -s | tr 'A-Z' 'a-z')
arch=$(uname -m)
[ "$arch" = aarch64 ] && arch=arm64
[ "$arch" = x86_64 ] && arch=amd64
name="offsite-$os-$arch"
version=$(sed -n 's/^ *version: "\(.*\)"/\1/p' offsite/package.blood)

if [ -n "$publish" ]; then
    [ -z "$(git status --porcelain)" ] || { echo "release.sh: commit first: the archive must match the tag" >&2; exit 1; }
    git fetch -q origin main
    [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || { echo "release.sh: push first: HEAD is not origin/main" >&2; exit 1; }
fi

scripts/build.sh all
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/$name"
cp bin/offsite bin/offsited "$stage/$name/"
if [ "$os" = darwin ]; then
    scripts/make-app.sh --out "$stage/$name" >/dev/null
fi
mkdir -p dist
tar -C "$stage" -czf "dist/$name.tar.gz" "$name"
(cd dist && shasum -a 256 "$name.tar.gz" > "$name.tar.gz.sha256")
echo "wrote dist/$name.tar.gz (offsite $version)"

if [ -n "$publish" ]; then
    gh release create "v$version" "dist/$name.tar.gz" "dist/$name.tar.gz.sha256" --target "$(git rev-parse HEAD)" \
        --title "offsite $version" --notes "Install: see the README. Prebuilt for $os-$arch; other platforms build from source."
fi
