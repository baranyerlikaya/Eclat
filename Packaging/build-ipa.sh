#!/bin/bash
# Build for AltStore / SideStore without an Apple development team.
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v xcodebuild >/dev/null; then
    echo "This build requires macOS with Xcode 26 or newer." >&2
    exit 1
fi
xcodebuild -version
if ! xcrun -sdk iphoneos metal --version >/dev/null 2>&1; then
    echo "Metal Toolchain missing; downloading component..."
    xcodebuild -downloadComponent MetalToolchain
fi
mkdir -p build
log="$PWD/build/xcodebuild.log"
summary="$PWD/build/build-errors.txt"
rm -f "$summary"
echo "Eclat revision: $(git rev-parse --short HEAD 2>/dev/null || echo 'source archive')"
work="$(mktemp -d "$PWD/build/ipa.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
if xcodebuild -project Koda.xcodeproj -scheme Koda -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath "$work/DerivedData" \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build 2>&1 | tee "$log"; then
    :
else
    status=$?
    # Preserve the pipeline status. An empty grep result must not hide xcodebuild's exit code.
    {
        echo "Xcode build failed (exit $status). First diagnostics:"
        if grep -E -i -m 8 '(^|[[:space:]])(fatal )?error:|undefined symbols|ld: |command .* failed with' "$log"; then
            echo "Full output: build/xcodebuild.log"
        else
            tail -n 40 "$log"
        fi
    } | tee "$summary" >&2
    exit "$status"
fi
mkdir "$work/Payload"
app="$work/Payload/Eclat.app"
cp -R "$work/DerivedData/Build/Products/Release-iphoneos/Eclat.app" "$app"
codesign --force --sign - "$app/PlugIns/EclatShare.appex"
codesign --force --sign - --entitlements Koda-iOS.entitlements "$app/PlugIns/EclatWidgets.appex"
codesign --force --sign - --entitlements Koda-iOS.entitlements "$app"
codesign --verify --deep --strict "$app"
test -s "$app/Eclat"
test -s "$app/Info.plist"
(cd "$work" && zip -qry Eclat.ipa Payload && unzip -tq Eclat.ipa)
mv "$work/Eclat.ipa" build/Eclat.ipa
ls -lh build/Eclat.ipa
