#!/usr/bin/env bash
# Builds the XCFramework of the macOS and iOS libraries and zips it. It has a slice for each of: macOS (libmonero-c.dylib for arm64, which links no
# libusb and is the only file), the iOS device (a static libmonero-c.a for arm64) and the iOS simulator (a static
# libmonero-c.a, x86_64 and arm64 in one file). All have the headers and a module map, so Swift can import MoneroC. Run it on macOS, which has
# lipo, codesign and xcodebuild.
#
# usage: build-xcframework.sh <version> <output folder> <macOS arm64 folder> <iOS arm64 folder> <iOS simulator arm64 folder> <iOS simulator x86_64 folder>
# The folders are the ones that CI uploads: libmonero-c.dylib for macOS and libmonero-c.a for iOS.
set -euo pipefail

if [ "$#" -ne 6 ]; then
  echo "usage: $0 <version> <output folder> <macOS arm64 folder> <iOS arm64 folder> <iOS simulator arm64 folder> <iOS simulator x86_64 folder>" >&2
  exit 2
fi
version=$1
out=$2
arm64=$3
ios=$4
simulator_arm64=$5
simulator_x86_64=$6

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
common=$root/packaging/common
name=MoneroC

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/macos" "$work/include" "$work/ios-device" "$work/ios-simulator"

library=libmonero-c.dylib
[ -s "$arm64/$library" ] || { echo "no $library in $arm64" >&2; exit 1; }
cp "$arm64/$library" "$work/macos/$library"

# a static library is not signed, and the app that links it is. The two architectures of the simulator are one file
for folder in "$ios" "$simulator_arm64" "$simulator_x86_64"; do
  [ -s "$folder/libmonero-c.a" ] || { echo "no libmonero-c.a in $folder" >&2; exit 1; }
done
cp "$ios/libmonero-c.a" "$work/ios-device/libmonero-c.a"
lipo -create "$simulator_arm64/libmonero-c.a" "$simulator_x86_64/libmonero-c.a" -output "$work/ios-simulator/libmonero-c.a"

# the headers, in the layout that monero_c.h includes them in
while read -r header; do
  mkdir -p "$work/include/$(dirname "$header")"
  cp "$root/src/$header" "$work/include/$header"
done < "$common/headers.txt"
cat > "$work/include/module.modulemap" <<'MODULEMAP'
module MoneroC {
    header "monero_c.h"
    // the static libraries of iOS need the C++ library and iconv (Boost.Locale) of the system, and the program that imports the module links them
    link "c++"
    link "iconv"
    export *
}
MODULEMAP

xcodebuild -create-xcframework \
  -library "$work/macos/libmonero-c.dylib" -headers "$work/include" \
  -library "$work/ios-device/libmonero-c.a" -headers "$work/include" \
  -library "$work/ios-simulator/libmonero-c.a" -headers "$work/include" \
  -output "$work/$name.xcframework"

# the licenses, without the source archive of libusb, which the library does not link
cp "$root/LICENSE" "$common/THIRD-PARTY-NOTICES.md" "$work/$name.xcframework/"
cp -R "$common/licenses" "$work/$name.xcframework/licenses"
rm -rf "$work/$name.xcframework/licenses/source"

mkdir -p "$out"
out=$(cd "$out" && pwd)
rm -f "$out/$name-$version.xcframework.zip"
ditto -c -k --sequesterRsrc --keepParent "$work/$name.xcframework" "$out/$name-$version.xcframework.zip"

echo "$out/$name-$version.xcframework.zip"
echo "checksum for a binaryTarget: $(shasum -a 256 "$out/$name-$version.xcframework.zip" | awk '{print $1}')"
