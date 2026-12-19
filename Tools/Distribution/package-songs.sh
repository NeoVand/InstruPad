#!/bin/bash
# Share the public example performances between the direct and Store builds.
set -euo pipefail
if [[ $# -ne 1 || -z "$1" || -L "$1" ]]; then
    echo "Usage: $0 path/to/Songs (a directory, not a symlink)" >&2
    exit 2
fi
destination=$1
examples="$(cd "$(dirname "$0")/../../Docs/Examples" && pwd)"
stage="$(mktemp -d "${TMPDIR:-/tmp}/InstruPadSongs.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
unset UNZIP UNZIPOPT

# Only stream named members to our own filenames. Never unpack paths, links,
# MIDI exports or any other files from an archive into the signed bundle.
song() {
    local member="$1.instrupad" archive="$examples/${2:-$1}.zip"
    (ulimit -f 16384; /usr/bin/unzip -p "$archive" "$member") > "$stage/$member"
    if [[ "$(/usr/bin/plutil -extract format raw "$stage/$member")" != InstruPad ]]; then
        echo "Invalid example performance: $member" >&2
        exit 1
    fi
}
song Backshore
song HarborLights
song MoonPool
song SecondTide
song FoamLines Strum
song SkipStone Strum

mkdir -p "$destination"
for file in "$stage"/*.instrupad; do
    output="$destination/${file##*/}"
    if [[ -L "$output" || -d "$output" ]]; then
        echo "Unexpected song destination: $output" >&2
        exit 1
    fi
    mv -f "$file" "$output"
done
