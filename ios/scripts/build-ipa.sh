#!/bin/sh
# Builds an unsigned Ghost.ipa for sideloading (SideStore, AltStore, Sideloadly sign it with
# the user's own Apple Account). Output: resources/iphone/Ghost.ipa, which the Mac app bundles.
set -eu
cd "$(dirname "$0")/.."
[ -d Frameworks/IDevice.xcframework ] || scripts/fetch-idevice.sh
rm -rf build/ipa
xcodebuild -project GhostCompanion.xcodeproj -scheme GhostCompanion -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build/ipa \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY= -quiet build
mkdir -p build/ipa/Payload ../resources/iphone
cp -R build/ipa/Build/Products/Release-iphoneos/Ghost.app build/ipa/Payload/
rm -f ../resources/iphone/Ghost.ipa
(cd build/ipa && zip -qry ../../../resources/iphone/Ghost.ipa Payload)
echo "Built resources/iphone/Ghost.ipa ($(du -h ../resources/iphone/Ghost.ipa | cut -f1))"
