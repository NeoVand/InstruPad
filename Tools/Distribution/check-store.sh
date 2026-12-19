#!/bin/bash
# With no argument, archive locally without selecting a team or contacting Apple.
# With a path, inspect a previously built Xcode archive without modifying it.
set -euo pipefail
if [[ $# -gt 1 ]]; then
    echo "Usage: $0 [path/to/InstruPad.xcarchive]" >&2
    exit 2
fi
root="$(cd "$(dirname "$0")/../.." && pwd)"
if [[ $# -eq 1 ]]; then
    archive=$1
else
    cd "$root"
    archive="$root/.build/LocalStore.xcarchive"
    xcodebuild -quiet -project InstruPad.xcodeproj -scheme 'InstruPad Store' \
        -configuration Release -destination 'generic/platform=macOS' \
        -derivedDataPath "$root/.build/StoreDerived" -archivePath "$archive" \
        CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= archive
fi

fail() { echo "Store check failed: $*" >&2; exit 1; }
app="$archive/Products/Applications/InstruPad.app"
info="$app/Contents/Info.plist"
binary="$app/Contents/MacOS/InstruPad"
resources="$app/Contents/Resources"
[[ -f "$binary" ]] || fail "No app in $archive"
codesign --verify --deep --strict --verbose=2 "$app"
signature=$(codesign -dvv "$app" 2>&1)
[[ "$signature" == *runtime* ]] || fail "Hardened Runtime is off"
lipo "$binary" -verify_arch arm64 x86_64 || fail "Expected a universal binary"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for arch in arm64 x86_64; do
    codesign -d --arch "$arch" --entitlements - --xml "$app" > "$tmp/entitlements"
    for key in app-sandbox files.user-selected.read-write; do
        result=$(/usr/libexec/PlistBuddy -c "Print :com.apple.security.$key" "$tmp/entitlements")
        [[ "$result" == true ]] || fail "$arch missing entitlement $key"
    done
    if grep -Eq 'com.apple.security.(network|device|temporary-exception|files.all|cs.disable)' "$tmp/entitlements"; then
        fail "$arch has unexpected permissions"
    fi
done

# Regression checks for the specific APIs and development helpers used by
# the direct build. This cannot determine the outcome of App Review.
export LC_ALL=C
if grep -aEq 'PrivateFrameworks/|MultitouchSupport|AppleMultitouchDevice|MTDeviceCreate|MTRegisterContact|AXIsProcessTrusted|CGEventTapCreate|CGAssociateMouseAndMouseCursorPosition|--relaunch-after|/usr/bin/open' "$binary"; then
    fail "Direct-only code found in the Store executable"
fi
for key in CFBundleShortVersionString CFBundleVersion; do
    [[ "$(plutil -extract "$key" raw "$info")" == "$(plutil -extract "$key" raw "$root/Assets/Info.plist")" ]] ||
        fail "Check $key against Assets/Info.plist"
done
id=$(plutil -extract CFBundleIdentifier raw "$info")
[[ "$id" != "music.instrupad.InstruPad" ]] || fail "Store and direct bundle IDs must be distinct"
[[ "$(plutil -extract CFBundleIconFile raw "$info")" == AppIcon.icns ]] || fail "Missing icon reference"
plutil -lint "$info" "$resources/PrivacyInfo.xcprivacy"
for file in AppIcon.icns Ocean.metal Current.png Lagoon.jpg PrivacyInfo.xcprivacy; do
    cmp "$root/Assets/$file" "$resources/$file"
done
cmp "$root/Tools/Neural/MetalStudy/Gesture.metal" "$resources/Gesture.metal"
cmp "$root/Tools/Distribution/Privacy.txt" "$resources/Privacy.txt"
diff -qr -x .DS_Store "$root/Assets/Samples" "$resources/Samples"
/bin/bash "$root/Tools/Distribution/package-songs.sh" "$tmp/Songs"
diff -qr "$tmp/Songs" "$resources/Songs"

echo "Local Store checks passed for $id"
echo "$archive"
if [[ "$signature" == *Signature=adhoc* ]]; then
    echo "Ad hoc signature for local testing only. Archive again with your team before distribution."
else
    echo "Use Xcode Organizer to validate signing and provisioning with Apple."
fi
