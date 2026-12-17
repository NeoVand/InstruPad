#!/bin/sh
set -eu
cd "$(dirname "$0")"/../..
bin=$(mktemp -d)
trap 'rm -f "$bin/rs-test" "$bin/color-test.o" "$bin/MasterTest" "$bin/VoiceClean"; rmdir "$bin"' EXIT
for suite in MasterTest VoiceClean; do
    clang++ -std=c++17 -O3 -Wall -Wextra -Werror "$@" -ISources/Resonator \
        "Tools/DSP/$suite.cpp" -o "$bin/$suite"
    "$bin/$suite"
done
clang -std=c11 -O3 -Wall -Wextra -Werror "$@" -ISources/Resonator/include \
    -c Tools/DSP/ColorTest.c -o "$bin/color-test.o"
clang++ -std=c++17 -O3 -Wall -Wextra -Werror "$@" -ISources/Resonator/include \
    Sources/Resonator/Resonator.cpp Tools/DSP/Test.cpp "$bin/color-test.o" -o "$bin/rs-test"
"$bin/rs-test"
