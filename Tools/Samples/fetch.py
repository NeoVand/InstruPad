"""Download only the CC0 recordings used to prepare this bank, pinned to source commits."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import argparse
import subprocess
from urllib.parse import quote

VCSL = 'sgossner/VCSL/c1ea7bcc3c7309650ab0da9d15c9cd1fbc4a4c7e'
VSCO = 'sgossner/VSCO-2-CE/440300901dfe9275fd84e0b7763af1f8443ae62e'


def recordings():
    for note in 'G#1 A#1 C2 D2 E2 F#2 G#2 A#2 C3 D3 E3 F#3 G#3 A#3 C4 D4 E4 F#4 G#4 A#4 C5 D5 E5'.split():
        for patch, level in [(12, 2), (16, 3)]:
            yield patch, VCSL, f'Aerophones/Reed Aerophones/Tenor Saxophone/Non-Vibrato/BrettTenor_NV_Main_{note}_vl{level}_rr1.wav'
    for note in 'G3 A3 C4 E4 G4 A4 C5 E5 G5 A5 C6 E6 G6 A6 C7'.split():
        for patch, level in [(13, 'p'), (17, 'f')]:
            yield patch, VSCO, f'Strings/Solo Violin/Arco Vib/LLVln_ArcoVib_{note}_{level}.wav'
    for note in 'C1 E1 G1 B1 D2 F2 A2 C3 E3 G3 B3 D4 F4'.split():
        yield 14, VSCO, f'Strings/Cello Section/susvib/susvib_{note}_v3_1.wav'
    for note in 'C3 E3 A3 C4 E4 A4 C5 E5 A5 C6'.split():
        yield 15, VSCO, f'Woodwinds/Flute/susNV/LDFlute_susNV_{note}_v1_1.wav'


def fetch(directory, repository, path):
    dest = directory / Path(path).name
    if dest.is_file():
        return
    temp = dest.with_suffix('.partial')
    url = 'https://raw.githubusercontent.com/' + repository + '/' + quote(path)
    subprocess.run(['curl', '-fsSL', '--retry', '3', '--max-time', '60', url, '-o', str(temp)], check=True)
    with temp.open('rb') as src:
        assert src.read(4) == b'RIFF', f'Bad WAV file from {url}'
    temp.rename(dest)
    print(dest.name, flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path)
    directory = parser.parse_args().directory
    directory.mkdir(exist_ok=True, parents=True)
    with ThreadPoolExecutor(max_workers=4) as pool:
        jobs = [pool.submit(fetch, directory, repo, path) for patch, repo, path in recordings()]
        for job in jobs:
            job.result()
