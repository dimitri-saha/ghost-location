#!/bin/sh
# Downloads the pinned prebuilt idevice xcframework (MIT, github.com/jkcoxson/idevice) into ios/Frameworks.
set -eu
VERSION=v0.1.68
SHA256=c9eccdd1942de756d746a2569d93302774ab0eff1cff314ec8118f768b3d8dc7
DEST="$(cd "$(dirname "$0")/.." && pwd)/Frameworks"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
curl -fL --proto '=https' -o "$TMP/idevice.zip" "https://github.com/jkcoxson/idevice/releases/download/$VERSION/idevice-xcframework-$VERSION.zip"
echo "$SHA256  $TMP/idevice.zip" | shasum -a 256 -c -
unzip -q "$TMP/idevice.zip" -d "$TMP"
rm -rf "$DEST/IDevice.xcframework"; mkdir -p "$DEST"
mv "$TMP/swift/IDevice.xcframework" "$DEST/"
echo "Installed IDevice.xcframework $VERSION in $DEST"
