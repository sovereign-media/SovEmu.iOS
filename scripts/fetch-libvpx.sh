#!/usr/bin/env bash
# Downloads the pinned Libvpx.xcframework (libvpx's VP9 decoder for tvOS and macOS, built by
# scripts/build-libvpx.sh and published by the libvpx workflow as a release of this repository)
# into Packages/Libvpx, where the app's own VP9 decoder is built over it (SovEmu.iOS#68).
#
# Fetched rather than built on every clone, as scripts/fetch-webrtc.sh fetches WebRTC: the bytes
# are pinned by SHA-256 here. Run after a clone, and again when TAG changes. The framework itself
# is gitignored. To move it: change build-libvpx.sh, tag `libvpx-<version>-<build>` on main, and
# put that tag and the SHA-256 its release prints here.
set -euo pipefail

TAG=libvpx-1.17.0-1
SHA256=2b29426a2d040dd4efa6c580dafde957c5f4116c6a8c1c40c779b832e4d1280f

root="$(cd "$(dirname "$0")/.." && pwd)"
dest="$root/Packages/Libvpx"
stamp="$dest/Libvpx.xcframework/.version"

if [ -f "$stamp" ] && [ "$(cat "$stamp")" = "$TAG" ]; then
  echo "libvpx $TAG already present"
  exit 0
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
url="https://github.com/sovereign-media/SovEmu.iOS/releases/download/$TAG/Libvpx.xcframework.zip"
echo "fetching $url"
curl --fail --silent --show-error --location -o "$tmp/libvpx.zip" "$url"
got="$(shasum -a 256 "$tmp/libvpx.zip" | cut -d' ' -f1)"
[ "$got" = "$SHA256" ] || { echo "checksum mismatch: $got" >&2; exit 1; }

rm -rf "$dest/Libvpx.xcframework"
unzip -q "$tmp/libvpx.zip" -d "$tmp/out"
mv "$tmp/out/Libvpx.xcframework" "$dest/"
echo "$TAG" > "$stamp"
echo "libvpx $TAG ready"
