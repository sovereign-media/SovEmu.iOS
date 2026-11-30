#!/usr/bin/env bash
# Builds libvpx's VP9 decoder (only the decoder: no VP8, no encoder, no tools) from the pinned
# source tarball into Libvpx.xcframework, for AppVp9Decoder (SovEmu.iOS#68): the Apple TV device
# (arm64, NEON) and simulator (arm64), and macOS (arm64) so the decoder's tests run in
# `swift test` on the host. The same release, 1.17.0, as SovEmu.Android's
# common/stream/src/main/cpp/CMakeLists.txt.
#
# Run by .github/workflows/libvpx.yml, which publishes the zip as a release asset that
# scripts/fetch-libvpx.sh pins by SHA-256; run it here only to change the build.
#
# libvpx's configure has no tvOS target. Its generic arm64 Darwin one (arm64-darwin25-gcc, which,
# unlike arm64-darwin-gcc, takes CC from the environment) adds the macOS SDK, a macOS minimum
# version and -arch. So each slice compiles through `cc` below, a wrapper around Xcode's clang that
# drops those and passes the slice's own -target and SDK instead.
#
#   scripts/build-libvpx.sh [out-dir]     # → out-dir/Libvpx.xcframework.zip (default: build/libvpx)
set -euo pipefail

VERSION=1.17.0
SHA256=1020f184046187baa2985dbde38e0691f49c44088bca7a1842b0236c6081dc0a
TVOS_MIN=18.0
MACOS_MIN=14.0

root="$(cd "$(dirname "$0")/.." && pwd)"
out="$(mkdir -p "${1:-$root/build/libvpx}" && cd "${1:-$root/build/libvpx}" && pwd)"
work="$out/work"
rm -rf "$work" "$out/Libvpx.xcframework" "$out/Libvpx.xcframework.zip"
mkdir -p "$work"

tarball="$work/libvpx.tar.gz"
curl --fail --silent --show-error --location -o "$tarball" \
  "https://github.com/webmproject/libvpx/archive/refs/tags/v$VERSION.tar.gz"
got="$(shasum -a 256 "$tarball" | cut -d' ' -f1)"
[ "$got" = "$SHA256" ] || { echo "checksum mismatch: $got" >&2; exit 1; }
tar xzf "$tarball" -C "$work"
src="$work/libvpx-$VERSION"

clang="$(xcrun --find clang)"
# One slice: name, clang -target, SDK.
build() {
  local name=$1 target=$2 sdk=$3
  local dir="$work/$name" sysroot
  sysroot="$(xcrun --sdk "$sdk" --show-sdk-path)"
  mkdir -p "$dir/bin"
  cat > "$dir/bin/cc" <<EOF
#!/usr/bin/env bash
args=()
skip=0
for a in "\$@"; do
  if [ \$skip = 1 ]; then skip=0; continue; fi
  case "\$a" in
    -isysroot|-arch) skip=1 ;;
    -miphoneos-version-min=*|-mios-simulator-version-min=*|-mmacosx-version-min=*) ;;
    *) args+=("\$a") ;;
  esac
done
exec "$clang" -target $target -isysroot "$sysroot" "\${args[@]}"
EOF
  chmod +x "$dir/bin/cc"
  (
    cd "$dir"
    CC="$dir/bin/cc" CXX="$dir/bin/cc" AS="$dir/bin/cc" LD="$dir/bin/cc" \
      AR="$(xcrun --find ar)" STRIP="$(xcrun --find strip)" \
      "$src/configure" --target=arm64-darwin25-gcc \
      --disable-vp8 --disable-vp9-encoder --disable-examples --disable-tools --disable-docs \
      --disable-unit-tests --disable-webm-io --disable-libyuv --enable-pic \
      --disable-runtime-cpu-detect --disable-neon_dotprod --disable-neon_i8mm --disable-sve \
      --disable-sve2 --enable-multithread > configure.log
    make -j"$(sysctl -n hw.ncpu)" libvpx.a > make.log
  )
  lipo -info "$dir/libvpx.a"
}

build tvos arm64-apple-tvos$TVOS_MIN appletvos
build tvos-simulator arm64-apple-tvos$TVOS_MIN-simulator appletvsimulator
build macos arm64-apple-macos$MACOS_MIN macosx

# libvpx's public headers (none depends on the build's configuration), as a module.
headers="$work/include"
mkdir -p "$headers/vpx"
cp "$src"/vpx/*.h "$headers/vpx/"
cat > "$headers/module.modulemap" <<'EOF'
module Libvpx {
  header "vpx/vpx_decoder.h"
  header "vpx/vp8dx.h"
  link "vpx"
  export *
}
EOF

args=()
for s in tvos tvos-simulator macos; do args+=(-library "$work/$s/libvpx.a" -headers "$headers"); done
xcodebuild -create-xcframework "${args[@]}" -output "$out/Libvpx.xcframework" > /dev/null
(cd "$out" && zip -qry Libvpx.xcframework.zip Libvpx.xcframework)
shasum -a 256 "$out/Libvpx.xcframework.zip"
