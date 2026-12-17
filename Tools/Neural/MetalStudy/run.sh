#!/bin/sh
set -eu
cd "$(dirname "$0")"
src=../../../Sources/Gesture
scratch=$(mktemp -d)
trap 'rm -f "$scratch/gesture.o" "$scratch/ref.o" "$scratch/study" "$scratch/gesture.mlmodel"; rmdir "$scratch"' EXIT
xcrun clang++ -O3 -std=c++17 -I"$src/include" -c "$src/Gesture.cpp" -o "$scratch/gesture.o"
xcrun clang++ -O3 -std=c++17 -I"$src" -I"$src/include" -c Reference.cpp -o "$scratch/ref.o"
if [ "${1:-}" = "--coreml" ]; then
    xcrun swiftc -O -parse-as-library -import-objc-header Reference.h CoreMLStudy.swift \
        "$scratch/gesture.o" "$scratch/ref.o" -lc++ -o "$scratch/study"
    "$scratch/study" "$scratch/gesture.mlmodel"
    exit 0
fi
xcrun swiftc -O -import-objc-header Reference.h GestureBatch.swift Additive.swift main.swift \
    "$scratch/gesture.o" "$scratch/ref.o" -lc++ -o "$scratch/study"
"$scratch/study" "$@"
