from copy import deepcopy
from pathlib import Path
import hashlib
import runpy
import unittest

pair = runpy.run_path(str(Path(__file__).with_name('check-alchemy-factory-pair.py')))


class FactoryPair(unittest.TestCase):
    def setUp(self):
        self.first = dict(preset='Example', project_ref='p', target_ref='t', instrument_ref='i',
                          operation='plugin.load_alchemy_preset', success=True, verified=True,
                          write_attempted=True, state='A', verify_source='native_alchemy_save_copy',
                          sound_fingerprint='b'*64, parameters={'level': 1}, routes=[], samples=[],
                          sample_digest='s', source_digests={}, read_only_pairs={}, read_only_zone_values={})
        self.second = dict(self.first, project_ref='p2', target_ref='t2', instrument_ref='i2',
                           operation='plugin.get_alchemy_state', write_attempted=False)
        self.first['loaded_preset'] = dict(name='Example', category='z_Legacy/Pad', origin='factory', sha256='a'*64)
        location = hashlib.sha256(b'factory/z_Legacy/Pad/Example.acp').hexdigest()
        self.references = ({location: 'a'*64}, {'a'*64: 'b'*64})

    def test_stale_or_unverified_reads(self):
        compare = pair['compare_state']
        compare(self.first, self.second, *self.references)
        for key in ('project_ref', 'target_ref', 'instrument_ref'):
            with self.subTest(key=key), self.assertRaises(ValueError):
                compare(self.first, dict(self.second, **{key: self.first[key]}), *self.references)
        for edit in [dict(verified=False), dict(state='B'), dict(write_attempted=True),
                     dict(verify_source='cached'), dict(parameters={'level': .9}), dict(routes=[1]),
                     dict(sample_digest='different'), dict(read_only_pairs={'pan': [.2, .1]})]:
            with self.subTest(edit=edit), self.assertRaises(ValueError):
                compare(self.first, dict(self.second, **edit), *self.references)

    def test_matching_wrong_sound_or_revision(self):
        compare = pair['compare_state']
        other = deepcopy(self.first)
        other['loaded_preset']['sha256'] = 'c'*64
        with self.assertRaises(ValueError):
            compare(other, self.second, *self.references)
        with self.assertRaises(ValueError):
            compare(dict(self.first, sound_fingerprint='d'*64), dict(self.second, sound_fingerprint='d'*64),
                    *self.references)

    def test_audio_limits(self):
        compare = pair['differences']
        base = dict(rms=-35, peak=130, centroid=500)
        self.assertEqual(compare(dict(base, peak=140, rms=-34.001, centroid=574), base), [])
        self.assertEqual(compare(dict(base, peak=150, rms=-34, centroid=576), base),
                         ['rms', 'peak', 'centroid'])
        self.assertEqual(compare(dict(base, peak=2680), dict(base, peak=2760)), ['peak'])
