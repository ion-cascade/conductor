"""Compare one Logic 44.1 kHz float freeze to its own unnormalized PCM24 output.

Diagnostic only. Never compare two separate performances as a signal-path test.
The freeze can include a tail beyond the four-bar window. No offset, resampling
or gain correction is applied. Caller must verify mode and routing in Logic.
"""
import argparse
import hashlib
import json
from pathlib import Path
import struct
import wave

FRAMES = 352800


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def freeze(path):
    import numpy as np
    data = path.read_bytes()
    require(data[:4] == b'FORM' and data[8:12] == b'AIFC'
            and int.from_bytes(data[4:8], 'big') + 8 == len(data), 'Expected intact AIFC')
    chunks = {}
    pos = 12
    while pos < len(data):
        require(pos + 8 <= len(data), 'Truncated chunk header')
        tag, size = struct.unpack_from('>4sI', data, pos)
        pos += 8
        require(pos + size <= len(data), 'Truncated chunk')
        if tag in (b'COMM', b'SSND'):
            require(tag not in chunks, 'Duplicate audio chunk')
            chunks[tag] = data[pos:pos + size]
        pos += size + size % 2
    comm, sound = chunks.get(b'COMM', b''), chunks.get(b'SSND', b'')
    require(len(comm) >= 22 and len(sound) >= 8, 'Missing audio metadata')
    channels, frames, bits, rate, codec = struct.unpack_from('>HIH10s4s', comm)
    require((channels, bits, rate, codec) == (2, 32, bytes.fromhex('400eac44000000000000'), b'fl32'),
            'Expected stereo 44.1 kHz float freeze')
    start = 8 + int.from_bytes(sound[:4], 'big')
    require(frames >= FRAMES and len(sound) - start == 8 * frames, 'Incorrect freeze size')
    x = np.frombuffer(sound, dtype='>f4', offset=start, count=2*FRAMES).reshape(-1, 2).astype(float)
    require(np.isfinite(x).all(), 'Nonfinite freeze sample')
    return x


def output(path):
    import numpy as np
    with wave.open(str(path), 'rb') as audio:
        require(audio.getparams()[:4] == (2, 3, 44100, FRAMES), 'Expected eight seconds of stereo PCM24')
        raw = audio.readframes(FRAMES)
    require(len(raw) == FRAMES * 6, 'Truncated PCM')
    b = np.frombuffer(raw, dtype=np.uint8).reshape(-1, 2, 3).astype(np.int32)
    return ((b[:, :, 0] | b[:, :, 1] << 8 | b[:, :, 2] << 16) << 8) / 2147483648.


def compare(x, y):
    import numpy as np
    require(x.shape == y.shape == (FRAMES, 2), 'Wrong window')
    require(np.isfinite(x).all() and np.isfinite(y).all(), 'Nonfinite comparison')
    require(x.any() and y.any(), 'Silence cannot establish unity')
    residual = float(np.max(np.abs(x-y)) * 8388608)
    require(residual <= 1, 'Output differs by more than one PCM24 step')
    return dict(max_residual_lsb=residual, active_frames=[int(np.any(abs(z) >= .001, axis=1).sum())
                                                         for z in (x, y)])


def audit(source, stereo, muted):
    paths = (source, stereo, muted)
    hashes = [hashlib.sha256(p.read_bytes()).hexdigest() for p in paths]
    require(not output(muted).any(), 'Mute control contains signal')
    result = compare(freeze(source), output(stereo))
    require(hashes == [hashlib.sha256(p.read_bytes()).hexdigest() for p in paths], 'Evidence changed')
    return dict(diagnostic='freeze_path', factory_qualified=False, hashes=hashes, **result)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('source', 'stereo', 'muted'):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    print(json.dumps(audit(args.source, args.stereo, args.muted), sort_keys=True))
