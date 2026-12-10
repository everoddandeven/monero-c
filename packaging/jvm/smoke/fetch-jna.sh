#!/usr/bin/env bash
# Downloads the JAR of JNA that JnaSmoke.java runs with, from Maven Central, checks its SHA-256 and prints the path of the file.
#
# usage: fetch-jna.sh <folder>
# The path that it prints is <folder>/jna-<version>.jar, as the folder was given.
#
# JNA is not in a release of GitHub and no ecosystem of Dependabot reads this file, so the version is fixed by hand. To update: set the version,
# download the JAR and the .sha1 of the release from Maven Central, check one against the other, and write the SHA-256 of the JAR here.
set -euo pipefail

if [ "$#" -ne 1 ]; then
  echo "usage: $0 <folder>" >&2
  exit 2
fi
version=5.19.1
sha256=4fb141dd8ef6b0585ffceea4bc49602fbc6312fa977e2c488794ea3e6aafecae

mkdir -p "$1"
jar=$1/jna-$version.jar
curl -fsSL --retry 3 -o "$jar" "https://repo1.maven.org/maven2/net/java/dev/jna/jna/$version/jna-$version.jar"

# sha256sum is not on macOS, and shasum is not always on Windows
if command -v sha256sum > /dev/null; then
  actual=$(sha256sum "$jar" | cut -d ' ' -f 1)
  actual=${actual#\\}
else
  actual=$(shasum -a 256 "$jar" | cut -d ' ' -f 1)
fi
if [ "$actual" != "$sha256" ]; then
  echo "jna-$version.jar has the SHA-256 $actual, expected $sha256" >&2
  exit 1
fi
echo "$jar"
