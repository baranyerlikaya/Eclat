#!/bin/bash
# Build for AltStore / SideStore without an Apple development team.
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v xcodebuild >/dev/null; then
    echo "This build requires macOS with Xcode 26 or newer." >&2
    exit 1
fi
xcodebuild -version
mkdir -p build
work="$(mktemp -d "$PWD/build/ipa.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
# Cloud sync is optional. This build uses the app's native Swift targets only.
xcodebuild -project Koda.xcodeproj -scheme Koda -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath "$work/DerivedData" \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
mkdir "$work/Payload"
app="$work/Payload/Koda.app"
cp -R "$work/DerivedData/Build/Products/Release-iphoneos/Koda.app" "$app"
codesign --force --sign - "$app/PlugIns/KodaShare.appex"
codesign --force --sign - --entitlements Koda-iOS.entitlements "$app/PlugIns/KodaWidgets.appex"
codesign --force --sign - --entitlements Koda-iOS.entitlements "$app"
codesign --verify --deep --strict "$app"
test -s "$app/Koda"
test -s "$app/Info.plist"
(cd "$work" && zip -qry Eclat.ipa Payload && unzip -tq Eclat.ipa)
mv "$work/Eclat.ipa" build/Eclat.ipa
ls -lh build/Eclat.ipa
