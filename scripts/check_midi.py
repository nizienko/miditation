"""Independently verify format-1 exports from the Render executable."""
from pathlib import Path
from io import BytesIO
from struct import unpack
import sys


def vlq(stream):
    result = 0
    for _ in range(4):
        b = stream.read(1)[0]
        result = result * 128 + (b & 127)
        if b < 128:
            return result
    raise ValueError("Malformed delta time")


def check(path, bars):
    stream = BytesIO(path.read_bytes())
    assert unpack(">4sIHHH", stream.read(14)) == (b"MThd", 6, 1, 17, 96)
    count = 0
    for index in range(17):
        magic, size = unpack(">4sI", stream.read(8))
        assert magic == b"MTrk"
        track = BytesIO(stream.read(size))
        active = set()
        tick = 0
        while True:
            tick += vlq(track)
            status = track.read(1)[0]
            if status == 255:
                kind = track.read(1)[0]
                data = track.read(vlq(track))
                if kind == 47:
                    assert not data and not track.read() and not active
                    assert tick == bars * 384
                    break
                assert index == 0 and kind in (81, 88)
                continue
            assert status & 15 == index - 1
            event = status >> 4
            assert event in (8, 9, 11, 12)
            payload = track.read(1 if event == 12 else 2)
            assert max(payload) < 128
            if event == 9:
                assert payload[0] not in active and payload[1] > 0
                active.add(payload[0])
                count += 1
            if event == 8:
                active.remove(payload[0])
    assert not stream.read() and count
    print(f"{path.stem}: {count} matched note pairs")


files = sorted(Path("dist/Demos").glob("*.mid"))
assert len(files) == 8
comparison = Path("dist/Demos/Ensemble")
dry, wet = [comparison / f"Cohesion-{percent}.mid" for percent in (0, 100)]
assert dry.read_bytes() != wet.read_bytes()
for path in [*files, dry, wet]:
    check(path, int(sys.argv[1]) if len(sys.argv) > 1 else 16)
