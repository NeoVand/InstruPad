"""Make a chaptered listening copy of the unnormalized factory sound checks."""

import argparse
import os
from pathlib import Path
import shutil
import subprocess
import wave


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mux-only", action="store_true", help="reuse the last complete bank render")
    args = parser.parse_args()
    os.chdir(Path(__file__).resolve().parents[2])
    if not shutil.which("ffmpeg"):
        parser.error("Install FFmpeg to encode the listening copy.")
    if not args.mux_only:
        subprocess.run(["swift", "test", "-c", "release", "--filter", "FirstTouchStudies"],
                       env={**os.environ, "PAD_FIRST_TOUCH": "bank"}, check=True)

    base = Path(".build")
    names = (base / "FirstTouch.txt").read_text(encoding="utf-8").splitlines()
    if not names:
        parser.error("No voices in FirstTouch.txt. Render the bank again.")
    inputs, streams, chapters = [], [], [";FFMETADATA1", "title=First Touch", "artist=InstruPad"]
    cursor = 0
    for i, name in enumerate(names):
        path = base / ("FirstTouch-" + name.replace(" ", "") + ".wav")
        if path.parent != base or str(path) in inputs:
            parser.error(f"Invalid or duplicate voice name: {name}")
        with wave.open(str(path), "rb") as audio:
            frames = audio.getnframes()
            if (audio.getframerate(), audio.getnchannels(), audio.getsampwidth()) != (48000, 2, 3):
                parser.error(f"Expected 48 kHz stereo 24-bit PCM in {path}")
            if frames < 4800 or len(audio.readframes(frames)) != frames * 6:
                parser.error(f"Incomplete audio in {path}")
        inputs += ["-i", str(path)]
        # Give long reverbs a clean ending during the final 100 ms of rest.
        streams.append(f"[{i}:a]afade=t=out:ss={frames - 4800}:ns=4800[c{i}]")
        title = "".join(("\\" if c in "\\=;#" else "") + c for c in name)
        chapters += ["[CHAPTER]", "TIMEBASE=1/48000", f"START={cursor}",
                     f"END={cursor + frames}", f"title={title}"]
        cursor += frames

    meta = base / "FirstTouch.ffmetadata"
    meta.write_text("\n".join(chapters) + "\n", encoding="utf-8")
    streams.append("".join(f"[c{i}]" for i in range(len(names))) + f"concat=n={len(names)}:v=0:a=1[out]")
    out = base / "FirstTouch.m4a"
    subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-y", *inputs,
                    "-f", "ffmetadata", "-i", str(meta), "-filter_complex", ";".join(streams),
                    "-map", "[out]", "-map_metadata", str(len(names)), "-map_chapters", str(len(names)),
                    "-c:a", "aac", "-b:a", "224k", "-movflags", "+faststart", str(out)], check=True)
    print(f"{len(names)} instruments in {out}")


if __name__ == "__main__":
    main()
