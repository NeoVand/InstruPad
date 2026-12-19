#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

# Reject mistyped preview flags before entering the default replacement path.
destination=""
if (( $# )); then
    if [[ "$1" != --side-by-side || $# -gt 2 ]] ||
       [[ $# -eq 2 && ! "$2" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; then
        echo "Usage: $0 [--side-by-side [label]]" >&2
        exit 2
    fi
    version="$(plutil -extract CFBundleShortVersionString raw Assets/Info.plist)"
    destination="dist/$version${2:+-$2}"
    if [[ -e "$destination/InstruPad.app" || -L "$destination/InstruPad.app" ]]; then
        echo "Build already exists in $destination." >&2
        exit 1
    fi
fi

scratch="${SWIFT_SCRATCH_PATH:-.build}"
swift build -c release --scratch-path "$scratch"

# Stage a fresh bundle so renamed assets never linger on the next build.
mkdir -p dist
stage="$(mktemp -d dist/.package.XXXXXXXX)"
trap 'rm -rf "$stage"' EXIT
app="$stage/InstruPad.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
cp -X "$scratch/release/InstruPad" "$contents/MacOS/"
cp -X Assets/Info.plist "$contents/"
cp -X Assets/AppIcon.icns Assets/Ocean.metal Assets/Lagoon.jpg Assets/Current.png Tools/Neural/MetalStudy/Gesture.metal "$contents/Resources/"
cp -RX Assets/Samples "$contents/Resources/"
/bin/bash Tools/Distribution/package-songs.sh "$contents/Resources/Songs"

codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict "$app"
if [[ -n "$destination" ]]; then
    # Two sequential previews may share a marketing version. Never replace
    # either preview, even if another build finished while we compiled.
    mkdir -p "$destination"
    mv -n "$app" "$destination/"
    if [[ -d "$app" ]]; then
        echo "Build already exists in $destination." >&2
        exit 1
    fi
    printf 'Built %s/%s/InstruPad.app\n' "$PWD" "$destination"
    exit 0
fi
rm -rf dist/InstruPad.app
mv "$app" dist/
printf 'Built %s/dist/InstruPad.app\n' "$PWD"
