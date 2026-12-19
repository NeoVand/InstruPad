"""Build the Duet upright's soft sustains (18) and firmer attacks (19).

From the repository root, using the same dependencies as prepare.py:
python3 -B Tools/Samples/piano.py .build/piano Assets/Samples
"""
import argparse
from pathlib import Path
import warnings

import numpy as np
from scipy import signal
from scipy.interpolate import CubicSpline
from scipy.io import wavfile

from fetch import VCSL, fetch
from prepare import RATE, MS, tune

SOURCE = 'Chordophones/Zithers/Upright Piano, Knight/Sustains'


def read(file):
    with warnings.catch_warnings():
        # The original recordings include sampler metadata.
        warnings.filterwarnings('ignore', 'Chunk .non-data. not understood', wavfile.WavFileWarning)
        rate, raw = wavfile.read(file)
    assert rate == 44100 and raw.shape[1] == 2
    pair = raw[:rate*5].astype(float)
    # Some unison strings cancel in the mono sum. Use the nearer microphone
    # on those keys, measured across the attack and early decay.
    attack = pair[:rate//2]
    if np.corrcoef(attack.T)[0, 1] < .5:
        mono = pair[:, np.argmax(np.std(attack, axis=0))]
    else:
        mono = pair.mean(axis=1)
    highpass = signal.butter(3, 26, btype='highpass', fs=RATE, output='sos')
    return signal.sosfilt(highpass, signal.resample_poly(mono, 160, 147))


def prepare(file, key, soft=None):
    x = read(file)
    first = x[:RATE//2].reshape(-1, MS)
    strike = np.argmax(np.mean(first**2, axis=1) > .02*np.mean(first**2))
    x = x[max(0, strike - 3)*MS:]
    # Measure the weighted pitch of the audible partials, including in the
    # bass where the second or third harmonic can dominate the fundamental.
    hz = 440 * 2**((key-69)/12)
    offset = tune(x[:RATE], hz)
    assert abs(offset) < .25, (key, offset)
    duration = 4800 if soft is None else 906
    clock = np.arange(duration*MS) * 2**(-offset/12)
    assert clock[-1] < len(x)
    y = CubicSpline(np.arange(len(x)), x)(clock)
    if soft is not None:
        # Both hammers hit together. Line up the strongest partials too,
        # so adding the firmer layer can't hollow out the soft one.
        n = 350*MS
        correlation = signal.correlate(soft[:n].astype(float), y[:n], method='fft')
        window = 6*MS
        lag = np.argmax(correlation[n-1-window:n+window]) - window
        y = np.pad(y, (max(0, lag), 0))[max(0, -lag):][:900*MS]
        assert np.corrcoef(soft[:n], y[:n])[0, 1] > .8
    y[:2*MS] *= np.sin(np.linspace(0, np.pi/2, 2*MS))**2
    fade = (600 if soft is None else 150) * MS
    y[-fade:] *= np.cos(np.linspace(0, np.pi/2, fade))**2
    y *= .12 / np.std(y[:350*MS])
    assert np.max(abs(y)) < .95 and abs(tune(y[:RATE], hz)) < .01, key
    return np.round(32767*y).astype('<i2')


def build(directory, output):
    directory.mkdir(exist_ok=True, parents=True)
    output.mkdir(exist_ok=True, parents=True)
    # The VCSL chart starts at A-1 = 21. Use every second recorded key.
    for key in range(29, 86, 4):
        note = {1: 'C#', 5: 'F', 9: 'A'}[key % 12] + str(key//12-2)
        soft = None
        for bank, layer in ((18, 1), (19, 2)):
            name = f'Player_vl{layer}_rr1_{note}.wav'
            fetch(directory, VCSL, f'{SOURCE}/{name}')
            pcm = prepare(directory/name, key, soft)
            if layer == 1:
                soft = pcm
            wavfile.write(output/f'{bank}-{key}.wav', RATE, pcm)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path)
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    build(args.directory, args.output)
