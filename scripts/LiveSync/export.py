"""Write the two offline takes as 96 PPQ multitrack MIDI, without device or transport data."""
import sys
from pathlib import Path
from struct import pack


def delta(n):
    assert n >= 0
    data = [n & 127]
    while n >= 128:
        n >>= 7
        data.insert(0, 128 | (n & 127))
    return bytes(data)


def export(path):
    header, *events = path.read_text().splitlines()
    bpm, beats, unit, length = header.split()
    tracks = [[] for _ in range(17)]
    tracks[0].append((0, b'\xff\x51\x03' + round(60_000_000 / float(bpm)).to_bytes(3, 'big')))
    tracks[0].append((0, bytes([255, 88, 4, int(beats), int(unit).bit_length() - 1, 24, 8])))
    for event in events:
        tick, status, *data = map(int, event.split())
        tracks[1 + (status & 15)].append((tick, bytes([status, *data])))
    out = Path('dist/LiveSync') / path.with_suffix('.mid').name
    out.parent.mkdir(parents=True, exist_ok=True)
    with out.open('wb') as stream:
        stream.write(pack('>4sIHHH', b'MThd', 6, 1, len(tracks), 96))
        for track in tracks:
            last = 0
            chunk = bytearray()
            for tick, msg in track:
                chunk += delta(tick - last) + msg
                last = tick
            chunk += delta(int(length) - last) + b'\xff\x2f\x00'
            stream.write(pack('>4sI', b'MTrk', len(chunk)) + chunk)


for filename in sys.argv[1:]:
    export(Path(filename))
