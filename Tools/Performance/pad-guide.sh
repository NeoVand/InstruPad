#!/bin/bash
# Rebuild the two-pass, 90 BPM lesson without the player's files or speakers.
set -euo pipefail
cd "$(dirname "$0")/../.."
command -v ffmpeg >/dev/null || { echo 'Install ffmpeg with libx264 to render this lesson.' >&2; exit 1; }
case "${1:-}" in
    '') PAD_BAND_AUDIO=1 PAD_SONG_AUDIO=1 swift test -c release \
            --filter 'DuetTakeAudioTests|SongLibraryTests.testTwelveLocalPreviewMixes'
        PAD_PAD_FILM=1 swift test -c release --filter PadGuideFilm ;;
    --mux-only) ;;
    *) echo "Usage: $0 [--mux-only]" >&2; exit 2 ;;
esac

# The second pass begins at frame 320 / sample 512000. Crossfade
# the last 24 ms into the backing loop's tail without shifting the beat.
ffmpeg -nostdin -hide_banner -loglevel error -y -i .build/PadGuide-Picture.mp4 \
    -i .build/Backshore-Mix.wav -i .build/Backshore-Backing.wav \
    -filter_complex '[2:a]asplit[copy][second];[copy]atrim=start_sample=510848,asetpts=PTS-STARTPTS[tail];
        [1:a][tail]acrossfade=ns=1152[first];[first][second]concat=n=2:v=0:a=1,
        afade=t=in:ns=480,afade=t=out:ss=1001440:ns=22560,volume=8dB[lesson]' \
    -map 0:v -map '[lesson]' -c:v copy -c:a aac -b:a 256k -movflags +faststart \
    -metadata title='InstruPad • Play along with Backshore' .build/PadGuide.mp4
