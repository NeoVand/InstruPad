# Rebuilding the acoustic bank

The app includes the finished bank in `Assets/Samples` and plays it offline. Rebuilding is optional. See the [recording credits and licenses](../../Assets/Samples/Credits.md).

Use Python 3.10 or newer, curl, NumPy and SciPy. From the repository root, the following commands fetch the original recordings from pinned GitHub revisions into a temporary directory, then prepare and verify a new bank there. Allow about 300 MB of free space.

```sh
work=$(mktemp -d)
python3 Tools/Samples/fetch.py "$work/raw"
python3 -B Tools/Samples/prepare.py "$work/raw" "$work/bank"
python3 -B Tools/Samples/piano.py "$work/raw" "$work/bank"
python3 -B Tools/Samples/verify.py "$work/bank"
```

Each file contains one 48 kHz, 16-bit mono WAV. Filenames use the patch number and nearest MIDI key. The manifest records tuning in fractional MIDI notes, an inclusive loop start and an exclusive loop end measured in frames. Patches 16 and 17 supply the louder dynamics of patches 12 and 13. The generator phase-aligns these pairs before finding a shared loop. It leaves eight guard samples after the end.

The Upright patch uses two one-shot banks, separate from the loop manifest. Bank 18 holds the soft string decays and bank 19 supplies firmer hammer attacks. Their integer MIDI roots run from 29 through 85 in steps of four.

To verify the bank shipped in the checkout, run `python3 -B Tools/Samples/verify.py Assets/Samples`.
