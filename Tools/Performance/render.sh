#!/bin/sh
# Offline only. No physical trackpad, microphone, or system audio capture.
set -eu
cd "$(dirname "$0")/../.."
command -v ffmpeg >/dev/null || { echo "This export needs ffmpeg with libx264." >&2; exit 1; }
PAD_LAST_LIGHT=1 swift test -c release --filter PerformanceMovieTests
folder=.build/last-light
mkdir -p Docs/Video
ffmpeg -loglevel error -y -framerate 30 -i "$folder/%04d.jpg" -i "$folder/the-last-light.wav" \
    -map 0:v -map 1:a -shortest -vf "scale=1200:840:flags=lanczos:out_color_matrix=bt709:out_range=tv" \
    -pix_fmt yuv420p -colorspace bt709 -color_primaries bt709 -color_trc bt709 \
    -c:v libx264 -preset slow -crf 18 -maxrate 3000k -bufsize 3800k -movflags +faststart \
    -c:a aac -b:a 256k -af "afade=t=in:d=0.06,afade=t=out:st=21:d=1" Docs/Video/the-last-light.mp4
# Keep a short silent preview in the README for readers on GitHub.
ffmpeg -loglevel error -y -ss 10.7 -t 2.12 -i Docs/Video/the-last-light.mp4 \
    -filter_complex "fps=18,scale=660:-1:flags=lanczos,split[a][b];[a]palettegen[p];[b][p]paletteuse=dither=bayer:bayer_scale=4" \
    -loop 0 Docs/Video/vibrato.gif
