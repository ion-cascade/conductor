from copy import deepcopy
from pathlib import Path
import runpy
import unittest

checker = runpy.run_path(str(Path(__file__).with_name('check-alchemy-granular-tempo.py')))


class GranularTempo(unittest.TestCase):
    def setUp(self):
        params = {'source.' + s + '.enabled': s == 'b' for s in 'abcd'}
        params.update({'source.b.granular.' + k: v for k, v in
                       [('enabled', True), ('mode', '0'), ('sync', True), ('random_time', 0), ('random_pan', 0)]})
        params['source.b.SSTempo'] = 0
        base = dict(parameters=params, operation='plugin.edit_alchemy_patch', state='A', verified=True,
                    success=True, write_attempted=True, verify_source='native_alchemy_save_copy',
                    routes=[], samples={'b': ['test.wav'] * 2}, source_digests={'b': 'digest'}, sample_digest='digest',
                    sound_fingerprint='base', target_ref='t', project_ref='p', instrument_ref='i')
        edit = deepcopy(base)
        edit['parameters']['source.b.SSTempo'] = 0.5
        edit['sound_fingerprint'] = 'edit'
        back = dict(deepcopy(edit), operation='plugin.get_alchemy_state', write_attempted=False,
                    target_ref='t2', project_ref='p2', instrument_ref='i2')
        self.states = [base, edit, back]
        self.metrics = [dict(pcm=h) for h in ['old', 'new', 'new']]
        self.bands = [[[140, 160, 220, 270, 330]] * 8, [[120, 130, 130, 140, 180]] * 8,
                      [[120, 130, 130, 140, 180]] * 8]

    def validate(self):
        checker['validate'](self.states, 'b', self.metrics, self.bands)

    def test_valid_and_refusals(self):
        self.validate()
        for key, bad in [('target_ref', 't'), ('instrument_ref', 'i'), ('project_ref', 'p'),
                         ('sound_fingerprint', 'base'), ('verified', 1), ('sample_digest', 'changed'),
                         ('source_digests', {'a': 'digest'}), ('routes', [{}]), ('write_attempted', True)]:
            with self.subTest(key=key), self.assertRaises(ValueError):
                checker['validate'](self.states[:2] + [dict(self.states[2], **{key: bad})], 'b',
                                    self.metrics, self.bands)

    def test_unrelated_or_wrong_type(self):
        for key, bad in [('source.b.SSTempo', 0.25), ('source.b.granular.sync', 1), ('source.c.enabled', True)]:
            states = deepcopy(self.states)
            states[1]['parameters'][key] = bad
            with self.assertRaises(ValueError):
                checker['validate'](states, 'b', self.metrics, self.bands)

    def test_every_note_and_exact_reopen(self):
        self.metrics[2]['pcm'] = 'other'
        with self.assertRaises(ValueError):
            self.validate()
        self.metrics[2]['pcm'] = 'new'
        self.bands[1][7] = [120, 130, 130, 140, 190]
        with self.assertRaises(ValueError):
            self.validate()

    def test_preserve_inactive_and_unknown_rows(self):
        normalize = checker['comparison_rows']
        before = ['<alchemypreset>', 'Name = one', 'Attribs = ', '<extensions>', 'B-SSTempo = 0.00000000',
                  'A-SSTempo = 0.00000000', 'Future = 1']
        after = before.copy()
        after[1:3] = ['Name = two', 'Attribs = 1']
        after[4] = 'B-SSTempo = 0.50000000'
        self.assertEqual(normalize(before, 'b'), normalize(after, 'b'))
        for i in (5, 6):
            changed = after.copy()
            changed[i] += '9'
            self.assertNotEqual(normalize(before, 'b'), normalize(changed, 'b'))
        with self.assertRaises(ValueError):
            normalize(before + [before[4]], 'b')

    def test_source_and_engine_switches(self):
        check = checker['check_isolation']
        inactive = ['<source>', 'SOn = 0']
        active = ['<source>', 'SOn = 1', 'SGrOn = 1', 'SGrMode = 0', 'SGrRTim = 0.0000',
                  'SGrRPan = 0.0000', 'SAdOn = 0', 'SVAOn = 0', 'SNsOn = 0', 'SSpOn = 0']
        lines = inactive + active + inactive * 2 + ['<extensions>', 'S2GrSync = 1']
        check(lines, 'b')
        for i, bad in [(1, 'SOn = 1'), (9, 'SVAOn = 1'), (-1, 'S2GrSync = 0')]:
            changed = lines.copy()
            changed[i] = bad
            with self.assertRaises(ValueError):
                check(changed, 'b')

    def test_transfer_requires_two_identical_named_copies_of_the_reference(self):
        import hashlib
        import tempfile
        from unittest.mock import patch
        check = checker['check_transfer']
        with tempfile.TemporaryDirectory() as tmp:
            name = 'sweep.wav'
            a, b = Path(tmp) / name, Path(tmp) / 'project' / name
            b.parent.mkdir()
            a.write_bytes(b'reference')
            b.write_bytes(a.read_bytes())
            with self.assertRaises(ValueError):
                check([a, b], name)
            with patch.dict(check.__globals__, SWEEP_WAV=hashlib.sha256(a.read_bytes()).hexdigest()):
                check([a, b], name)
                with self.assertRaises(ValueError):
                    check([a, a], name)
                with self.assertRaises(ValueError):
                    check([a, b], 'other.wav')
                b.write_bytes(b'changed')
                with self.assertRaises(ValueError):
                    check([a, b], name)

    def test_note_bands_check_all_windows_and_digest(self):
        import hashlib
        import tempfile
        import wave
        try:
            import numpy as np
        except ImportError:
            self.skipTest('PCM analysis requires NumPy')
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'fixture.wav'
            t = np.arange(4800) / 48000
            freqs = np.arange(1, 6) * 100
            tone = np.sin(2 * np.pi * freqs[:, None] * t) * 1000000
            frames = np.zeros((8, 10, 4800, 2), dtype='<i4')
            frames[:, :5, :, 0] = tone
            frames[:, :5, :, 1] = -tone
            for muted in (False, True):
                if muted:
                    frames[7, 4] = 0
                buf = frames.view('u1').reshape(-1, 4)[:, :3].tobytes()
                with wave.open(str(path), 'wb') as w:
                    w.setparams((2, 3, 48000, 384000, 'NONE', ''))
                    w.writeframes(buf)
                digest = hashlib.sha256(buf).hexdigest()
                if muted:
                    with self.assertRaises(ValueError):
                        checker['note_bands'](path, digest)
                else:
                    self.assertEqual(checker['note_bands'](path, digest), [freqs.tolist()] * 8)
                    with self.assertRaises(ValueError):
                        checker['note_bands'](path, 'other')

    def test_duplicate_zone_cannot_replace_a_missing_zone_on_another_source(self):
        check = checker['check_file_owners']
        source = ['<source>', 'SFile = ']
        zone = ['<zone>', 'ZnFile = ']
        check((source + zone) * 4)
        with self.assertRaises(ValueError):
            check(source + zone + zone + source + (source + zone) * 2)

    def test_media_digest_includes_both_roles_and_source(self):
        check = checker['check_sample_identity']
        observed = dict(source_digests={'b': 'd5b6f1b3247c115c9ddcf5a70c8191f3f677614595f534e4a108a89702049915'},
                        sample_digest='df02e7856aade3e52d62e883ec037709ad65b7c74b32c060d9085b4f4db537d4')
        check(observed, 'b')
        with self.assertRaises(ValueError):
            check(observed, 'c')
        with self.assertRaises(ValueError):
            check(dict(observed, sample_digest='changed'), 'b')

    def test_sweep_matches_the_pcm_and_wav_references(self):
        import hashlib
        import io
        import math
        import struct
        import wave
        samples = [int(14500 * math.sin(2 * math.pi * (220 * i / 48000 + 480 * (i / 48000)**2)))
                   for i in range(48000)]
        output = io.BytesIO()
        with wave.open(output, 'wb') as f:
            f.setparams((1, 2, 48000, 48000, 'NONE', ''))
            f.writeframes(struct.pack('<48000h', *samples))
        self.assertEqual(hashlib.sha256(output.getvalue()).hexdigest(), checker['SWEEP_WAV'])
        pcm = struct.pack('<48000f', *(x / 32768 for x in samples))
        self.assertEqual(hashlib.sha256(pcm).digest(), checker['SWEEP_PCM'])

    def test_sampler_roundtrip_requires_reset_and_exact_peer_state(self):
        states = deepcopy(self.states) + [deepcopy(self.states[0])]
        for d in states[1:3]:
            d['parameters'].update({'source.b.granular.mode': '1', 'source.b.SSTempo': 0})
        audio = self.metrics + [self.metrics[0]]
        bands = self.bands + [self.bands[0]]
        check = checker['validate']
        check(states, 'b', audio, bands, mode_roundtrip=True)
        for stage, key, bad in [(0, 'source.b.granular.mode', '1'), (1, 'source.b.SSTempo', 0.5),
                                (2, 'source.b.granular.mode', 1), (3, 'source.d.enabled', True)]:
            changed = deepcopy(states)
            changed[stage]['parameters'][key] = bad
            with self.subTest(key=key), self.assertRaises(ValueError):
                check(changed, 'b', audio, bands, mode_roundtrip=True)
        with self.assertRaises(ValueError):
            check(states, 'b', audio[:3] + [dict(pcm='new')], bands, mode_roundtrip=True)
        with self.assertRaises(ValueError):
            check(states, 'b', audio, [bands[0]] * 4, mode_roundtrip=True)
        with self.assertRaises(ValueError):
            check(states[:3], 'b', audio[:3], bands[:3], mode_roundtrip=True)

    def test_mode_comparison_preserves_other_sources_and_tempo(self):
        normalize = checker['comparison_rows']
        base = ['<source>', 'SGrMode = 0', '<zone>'] * 4 + ['<extensions>', 'B-SSTempo = 0.00000000']
        for slot, source in enumerate('abcd'):
            edited = base.copy()
            edited[3 * slot + 1] = 'SGrMode = 1'
            expected = normalize(base, source, mode='0')
            self.assertEqual(expected, normalize(edited, source, mode='1'))
            for index in (-1, 3 * ((slot + 1) % 4) + 1):
                wrong = edited.copy()
                wrong[index] += '9'
                self.assertNotEqual(expected, normalize(wrong, source, mode='1'))
            with self.assertRaises(ValueError):
                normalize(edited, source, mode='0')
            edited.insert(3 * slot + 1, 'SGrMode = 1')
            with self.assertRaises(ValueError):
                normalize(edited, source, mode='1')
