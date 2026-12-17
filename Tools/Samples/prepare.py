"""Prepare matched dynamics and sustain loops for InstruPad from CC0 multisamples."""
import argparse
from collections import defaultdict
import json
from math import gcd
from pathlib import Path
import re

import numpy as np
from scipy import signal
from scipy.io import wavfile
from scipy.ndimage import gaussian_filter1d
from scipy.interpolate import CubicSpline

from fetch import recordings

RATE = 48000
SECOND = RATE
MS = RATE // 1000
LENGTH = 4200  # milliseconds including analysis handles


def note_number(name, patch):
    natural, sharp, octave = re.search(r'_([A-G])(#?)(\d)_', name).groups()
    # Most of these instruments use C3=60, except for the solo violin.
    offset = 1 if patch in (13, 17) else 2
    return 12 * (int(octave) + offset) + [9, 11, 0, 2, 4, 5, 7][ord(natural) - 65] + bool(sharp)


def read(path):
    rate, raw = wavfile.read(path)
    x = raw.astype(float).mean(axis=1)
    if rate != RATE:
        divisor = gcd(rate, RATE)
        x = signal.resample_poly(x, RATE//divisor, rate//divisor)
    band = signal.butter(6, [34, 16000], 'bandpass', fs=RATE, output='sos')
    x = signal.sosfiltfilt(band, x[:5*RATE])

    # Keep the breath and bow attacks but discard dead air before the first
    # audible gesture. Compress slow changes a little to keep loops balanced.
    energy = (x[:5*RATE].reshape(-1, MS)**2).mean(axis=1)
    ref = np.median(energy[500:4000])
    start = max(0, np.argmax(gaussian_filter1d(energy, 3) > .055*ref) - 14)
    env = np.maximum(.14*ref, gaussian_filter1d(energy, 50))
    x *= np.interp(np.arange(len(x)) / MS, np.arange(len(env)), (ref/env)**.32)
    return x[start*MS:(start+LENGTH)*MS] / np.sqrt(ref)


def partials(x, hz):
    """Complex demodulation of the first partials at one-millisecond intervals."""
    spectrum = np.fft.rfft(x)
    bands = []
    for harmonic in range(1, 7):
        center = hz*harmonic*LENGTH/1000
        width = min(hz*.34, hz*harmonic*.05 + 16) * LENGTH/1000
        bins = np.arange(-int(width), int(width)+1)
        selected = np.zeros(LENGTH, dtype=complex)
        selected[bins] = spectrum[round(center)+bins] * np.minimum(1, 3*(1 - abs(bins)/width))
        phase = np.exp(2j*np.pi*(round(center)-center)*np.arange(LENGTH)/LENGTH)
        bands.append(np.fft.ifft(selected)*phase)
    return np.asarray(bands)


def match_layers(soft, loud, hz):
    """Put both takes on one pitch curve so the player can morph between
    dynamics without hearing two independent vibratos or large phase dips."""
    bands = np.stack([partials(soft, hz), partials(loud, hz)])
    strength = np.quantile(abs(bands[:, :, 150:-50]), .15, axis=2)
    h = np.argmax(strength.prod(axis=0)) + 1
    # Phase departure from equal temperament in units of input samples.
    phase = np.unwrap(np.angle(bands[:, h-1]), axis=1) * RATE / (2*np.pi*h*hz)
    phase = gaussian_filter1d(phase, 4, axis=1)
    phase -= phase[:, 80:81]
    phase[:, :55] = phase[:, 55:56]
    phase = gaussian_filter1d(phase, 4, axis=1)
    # Correct long-term tuning, retain most of the performer's natural vibrato.
    vibrato = .75 * (phase[1] - gaussian_filter1d(phase[1], 100))
    vibrato[:80] *= np.linspace(0, 1, 80)
    clock = np.arange(LENGTH)*MS
    frames = np.arange(len(soft))
    positions = np.array([np.interp(clock + vibrato, clock+p, clock) for p in phase])
    # Resolve the remaining constant phase ambiguity by matching the complete
    # waveform over the sustain. Use cubic interpolation for the final warp.
    probes = []
    for source, curve in zip([soft, loud], positions):
        t = frames[RATE//4:-RATE//2]
        probes.append(np.interp(np.interp(t, clock, curve), frames, source))
    corr = signal.correlate(probes[1], probes[0], mode='full', method='fft')
    limit = round(.52*RATE/hz)
    middle = len(corr)//2
    best = np.argmax(corr[middle-limit:middle+limit+1])+middle-limit
    a, b, c = corr[best-1:best+2]
    offset = best-middle + .5*(c-a)/(2*b-c-a)
    positions[1] += offset
    return [CubicSpline(frames, src)(np.interp(frames, clock, curve).clip(0,len(src)-1))
            for src, curve in zip([soft, loud], positions)]


def sustain(takes, ensemble):
    """Find a long, phase- and level-matched loop shared by all the dynamics."""
    width = (210 if ensemble else 84) * MS
    low, high = 3050*MS, 3910*MS
    energies = [np.r_[0, np.cumsum(x**2)] for x in takes]
    best = -np.inf
    for start in range(690*MS, 1270*MS, 30*MS):
        score = np.zeros(high-low+1)
        for x, energy in zip(takes, energies):
            match = signal.correlate(x[low-width:high], x[start-width:start], mode='valid', method='fft')
            total = energy[low:high+1]-energy[low-width:high+1-width] + energy[start]-energy[start-width]
            score += 2*match / total
        index = int(np.argmax(score))
        if score[index] > best:
            best, head, end = score[index], start, low+index

    for x in takes:
        src = x[head-width:head]
        dst = x[end-width:end]
        correlation = np.corrcoef(src, dst)[0, 1]
        fade = .5 - .5*np.cos(np.linspace(0, np.pi, width))
        gain = 1 / np.sqrt(1-2*(1-correlation)*fade*(1-fade))
        dst[:] = gain * ((1-fade)*dst + fade*src)
        x[end:end+8] = x[head:head+8]
    return head, end, best / len(takes)


def tune(x, hz):
    # Centroid of the first few harmonics for single dynamics and ensembles.
    power = np.abs(np.fft.rfft(x*np.hanning(len(x)), n=4*RATE))**2
    mass, total = 0, 0
    for h in range(1, 7):
        center = hz*4*h
        bins = np.arange(round(.97*center), round(1.03*center)+1)
        mass += np.sum(power[bins]*12*np.log2(bins/center))
        total += np.sum(power[bins])
    return mass / total


def finish(x, start, end):
    x = x[:end+8] * (.177 / np.std(x[start:end]))
    x[:3*MS] *= np.linspace(0, 1, 3*MS)**2
    # Smoothly limit only the largest peaks.
    return np.sign(x) * (np.minimum(.79, abs(x)) + .19*np.tanh(np.maximum(0, abs(x)-.79)/.19))


def prepare(src, output):
    groups = defaultdict(list)
    for patch, repo, path in recordings():
        key = note_number(path, patch)
        groups[(patch-4 if patch >= 16 else patch, key)].append(src / Path(path).name)

    regions = []
    for (patch, key), files in groups.items():
        hz = 440 * 2**((key-69)/12)
        takes = [read(file) for file in files]
        if len(takes) == 2:
            takes = match_layers(*takes, hz)
        start, end, corr = sustain(takes, patch == 14)
        takes = [finish(x, start, end) for x in takes]
        root = key + (tune(takes[0][start:end], hz) if len(takes) == 1 else 0)
        for i, x in enumerate(takes):
            part = patch + i*4
            wavfile.write(output/f'{part}-{key}.wav', RATE, np.round(x*32767).astype('<i2'))
            regions.append(dict(patch=part, root=round(root, 5), loopStart=start, loopEnd=end))
        dynamic = np.corrcoef([x[start:end] for x in takes])[0, 1] if len(takes) == 2 else 0
        print(f'{patch}/{key} loop correlation {corr:.2f} dynamics {dynamic:.2f} '
              f'tuning {(root-key)*100:+.1f} ct', flush=True)
    (output / 'regions.json').write_text(json.dumps(regions, indent=2)+'\n')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path)
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    args.output.mkdir(exist_ok=True, parents=True)
    prepare(args.directory, args.output)
