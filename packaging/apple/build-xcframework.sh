#!/usr/bin/env bash
# Builds the XCFramework of the macOS and iOS libraries and zips it. It has a slice for each of: macOS (libmonero_c.dylib, x86_64 and arm64 in one
# universal file, which links no libusb and is the only file), the iOS device (a static libmonero_c.a for arm64) and the iOS simulator (a static
# libmonero_c.a, x86_64 and arm64 in one file). All have the headers and a module map, so Swift can import MoneroC. Run it on macOS, which has
# lipo, codesign and xcodebuild.
#
# usage: build-xcframework.sh <version> <output folder> <macOS x86_64 folder> <macOS arm64 folder> <iOS arm64 folder> <iOS simulator arm64 folder> <iOS simulator x86_64 folder>
# The folders are the ones that CI uploads: libmonero_c.dylib for macOS and libmonero_c.a for iOS.
set -euo pipefail

if [ "$#" -ne 7 ]; then
  echo "usage: $0 <version> <output folder> <macOS x86_64 folder> <macOS arm64 folder> <iOS arm64 folder> <iOS simulator arm64 folder> <iOS simulator x86_64 folder>" >&2
  exit 2
fi
version=$1
out=$2
x86_64=$3
arm64=$4
ios=$5
simulator_arm64=$6
simulator_x86_64=$7

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
common=$root/packaging/common
name=MoneroC

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/universal" "$work/include" "$work/ios-device" "$work/ios-simulator"

library=libmonero_c.dylib
for folder in "$x86_64" "$arm64"; do
  [ -s "$folder/$library" ] || { echo "no $library in $folder" >&2; exit 1; }
done
lipo -create "$x86_64/$library" "$arm64/$library" -output "$work/universal/$library"
# the signature of each slice stays valid, and the file is signed as a whole again
codesign --force --sign - "$work/universal/$library"

# a static library is not signed, and the app that links it is. The two architectures of the simulator are one file
for folder in "$ios" "$simulator_arm64" "$simulator_x86_64"; do
  [ -s "$folder/libmonero_c.a" ] || { echo "no libmonero_c.a in $folder" >&2; exit 1; }
done
cp "$ios/libmonero_c.a" "$work/ios-device/libmonero_c.a"
lipo -create "$simulator_arm64/libmonero_c.a" "$simulator_x86_64/libmonero_c.a" -output "$work/ios-simulator/libmonero_c.a"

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
  -library "$work/universal/libmonero_c.dylib" -headers "$work/include" \
  -library "$work/ios-device/libmonero_c.a" -headers "$work/include" \
  -library "$work/ios-simulator/libmonero_c.a" -headers "$work/include" \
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
