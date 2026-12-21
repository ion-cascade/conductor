import copy
import runpy
import unittest
import tempfile
import wave
from pathlib import Path

gate = runpy.run_path(str(Path(__file__).with_name('check-alchemy-reconnect.py')))


class ReconnectTests(unittest.TestCase):
    def test_session_requires_new_references_to_both_tracks(self):
        def session(key):
            return dict(project=dict(status='issued', project_ref=f'p{key}', file_path='test.logicx', project_epoch=key),
                        host_observation=dict(logic_build='7801'),
                        tracks=dict(coverage='complete', rows=[
                            dict(name='Conductor Control', track_index=0, track_ref=f'a{key}'),
                            dict(name='Conductor Lead', track_index=1, track_ref=f'b{key}')]))
        compare = gate['compare_sessions']
        before = session(1)
        compare(before, session(2))
        for bad in (dict(project_ref='p1'), dict(project_epoch=1), dict(file_path='other.logicx')):
            after = session(2)
            after['project'].update(bad)
            with self.assertRaises(ValueError):
                compare(before, after)
        for index in (0, 1):
            after = session(2)
            after['tracks']['rows'][index]['track_ref'] = before['tracks']['rows'][index]['track_ref']
            with self.assertRaises(ValueError):
                compare(before, after)
        after = session(2)
        after['tracks']['rows'].reverse()
        with self.assertRaises(ValueError):
            compare(before, after)

    def test_both_channels_must_be_present_and_unclipped(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / 'stereo.wav'
            for right in (0, -8388608, 8388607, 1000):
                with wave.open(str(path), 'wb') as output:
                    output.setparams((2, 3, 48000, 0, 'NONE', ''))
                    frame = b''.join(x.to_bytes(3, 'little', signed=True) for x in (2000, right))
                    output.writeframes(frame * 384000)
                if right == 1000:
                    left_db, right_db = gate['levels'](path)
                    self.assertAlmostEqual(left_db - right_db, 6.0206, places=4)
                else:
                    with self.assertRaises(ValueError):
                        list(gate['levels'](path))

    def test_requires_matching_native_evidence_and_exact_notes(self):
        for mode, count in [('control', 3), ('oldest', 33)]:
            common = dict(verified=True, state='A', success=True, project_ref='p', target_ref='t')
            patch = dict(common, instrument='Alchemy', snapshot_hash=gate['FINGERPRINTS'][mode],
                         operation='plugin.get_alchemy_state', verify_source='native_alchemy_save_copy',
                         write_attempted=False, parameters={str(i): 0.5 for i in range(864)}, samples={}, source_digests={},
                         sound_fingerprint=gate['FINGERPRINTS'][mode], routes=[{'source': 'lfo.1'}] * 4)
            midi = dict(common, operation='midi.read_track_notes', provider='native_whole_project_smf_export',
                        ppq=480, tempo_changes=[dict(microseconds_per_quarter=500000, tick=0)],
                        notes=gate['expected_notes'](mode))
            self.assertEqual(len(midi['notes']), count)
            gate['verify'](mode, patch, midi)
            for bad in (dict(parameters={'one': 0}), dict(routes=[{}]), dict(verified=False),
                         dict(sound_fingerprint='other'), dict(write_attempted=True),
                        dict(target_ref='other'), dict(verify_source='cached'), dict(snapshot_hash='stale')):
                with self.assertRaises(ValueError):
                    gate['verify'](mode, dict(patch, **bad), midi)
            for key in ('pitch', 'velocity', 'start_tick', 'end_tick', 'duration_ticks', 'channel'):
                changed = copy.deepcopy(midi)
                changed['notes'][-1][key] += 1
                with self.assertRaises(ValueError):
                    gate['verify'](mode, patch, changed)
