"""Verify the bundled bank or a fresh rebuild without opening an audio device."""
import argparse
import json
from pathlib import Path
import numpy as np
from scipy.io import wavfile

from prepare import note_number, RATE, recordings, tune


def verify(folder):
    metadata = json.loads((folder / 'regions.json').read_text())
    expected = {(patch, note_number(path, patch)) for patch, _, path in recordings()}
    loops = {}
    errors = []
    for r in metadata:
        patch, root, start, end = r['patch'], r['root'], r['loopStart'], r['loopEnd']
        note = round(root)
        key = (patch, note)
        expected.remove(key)
        rate, raw = wavfile.read(folder/f'{patch}-{note}.wav')
        assert rate == RATE and raw.ndim == 1 and raw.dtype == np.int16, key
        assert RATE/2 < start < end - RATE and len(raw) == end + 8, key
        assert np.array_equal(raw[end:], raw[start:start+8]), key
        x = raw.astype(float)/32768
        assert np.max(abs(x)) <= .99 and .16 < np.std(x[start:end]) < .19, key
        err = tune(x[start:end], 440*2**((root-69)/12))*100
        assert abs(err) < 8, (key, err)
        errors.append(abs(err))
        if patch >= 16:
            assert loops[(patch-4, note)] == (start, end), key
        loops[key] = (start, end)
    assert not expected, expected
    strikes = 0
    for note in range(29, 86, 4):
        for bank, length in [(18, 4.8), (19, .9)]:
            path = folder/f'{bank}-{note}.wav'
            rate, raw = wavfile.read(path)
            assert rate == RATE and raw.shape == (round(RATE*length),) and raw.dtype == np.int16, path
            x = raw.astype(float)/32768
            assert np.max(abs(x)) <= .95 and .115 < np.std(x[:round(RATE*.35)]) < .125, path
            assert abs(tune(x[:RATE], 440*2**((note-69)/12))) < .011, path
            assert raw[-1] == 0, path
            strikes += 1
    print(f'{len(loops)} sustained and {strikes} piano samples passed. Largest sustain tuning deviation {max(errors):.2f} cents.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path)
    verify(parser.parse_args().directory)
