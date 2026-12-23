import math
import runpy
import tempfile
import unittest
import wave
from pathlib import Path

loops = runpy.run_path(str(Path(__file__).with_name('check-alchemy-loops.py')))


class LoopChecks(unittest.TestCase):
    tone = b'\x00\x00\x10' * 2
    baseline = tone * loops['FRAMES']
    once = baseline[:48000 * 6] + bytes(168000 * 6) + baseline[loops['SECOND_ZONE']:]

    def check(self, mode, direct, reopened=None):
        return loops['compare'](mode, self.baseline, direct, direct if reopened is None else reopened)

    def test_one_shot_and_restore(self):
        self.assertNotEqual(self.check(0, self.once), self.check(1, self.baseline))
        with self.assertRaisesRegex(ValueError, 'kept playing'):
            self.check(0, self.baseline)
        with self.assertRaisesRegex(ValueError, 'restore'):
            self.check(1, self.once)

    def test_recall_and_other_zone(self):
        with self.assertRaisesRegex(ValueError, 'reopened'):
            self.check(2, self.once, self.baseline)
        with self.assertRaisesRegex(ValueError, 'second zone'):
            self.check(3, self.baseline[:-1] + b'\x00')

    def test_missing_channel(self):
        with self.assertRaisesRegex(ValueError, 'channel 2'):
            self.check(4, (self.tone[:3] + bytes(3)) * 48000 + self.baseline[48000 * 6:])

    def test_waveform_relationships(self):
        check = loops['check_relationships']
        check('abbcddd')
        with self.assertRaisesRegex(ValueError, 'matching groups'):
            check('abccddd')
        with self.assertRaisesRegex(ValueError, 'matching groups'):
            check('abbcdde')
        with self.assertRaisesRegex(ValueError, 'distinct audio'):
            check('abbbddd')

    def test_pitch_estimate_separates_channel_drift_from_level(self):
        def tone(frequency, gain, frame):
            value = round(gain * math.sin(math.tau * frequency * frame / 48000))
            return value.to_bytes(3, 'little', signed=True)
        audio = b''.join(tone(219.989, 800000, i) + tone(220.0, 600000, i) for i in range(48000))
        self.assertAlmostEqual(loops['early_frequency'](audio, 0), 219.989, places=4)
        self.assertAlmostEqual(loops['early_frequency'](audio, 1), 220.0, places=4)
        with self.assertRaisesRegex(ValueError, 'Missing'):
            loops['early_frequency'](bytes(len(audio)), 1)

    def test_crossfade_timing_both_channels_and_reset(self):
        compare = loops['compare_crossfades']
        short = self.baseline[:69600*6] + bytes(480*6) + self.baseline[70080*6:]
        def change(frame, pair):
            return short[:frame*6] + pair + short[(frame+1)*6:]
        long = change(67200, bytes(6))
        self.assertEqual(compare(self.baseline, short, long, self.baseline), [67200, 67200])
        for wrong in (short, change(64000, bytes(6)), change(67200, bytes(3) + self.tone[3:])):
            with self.assertRaisesRegex(ValueError, 'start'):
                compare(self.baseline, short, wrong, self.baseline)
        with self.assertRaisesRegex(ValueError, 'restore'):
            compare(self.baseline, short, long, short)

    def test_loop_points_distinguish_onset_from_release_overlap(self):
        moved = bytearray(self.baseline)
        moved[54000*6:54001*6] = bytes(6)
        moved[216313*6+3] = 2
        left, right = loops['point_difference'](self.baseline, moved)
        self.assertEqual(left['first_frame'], 54000)
        self.assertIsNone(left['last_overlap_frame'])
        self.assertEqual(right['last_overlap_frame'], 216313)
        self.assertEqual(right['peak_overlap_counts'], 2)
        moved[0] = 1
        with self.assertRaisesRegex(ValueError, 'channel 1'):
            loops['point_difference'](self.baseline, moved)

    def test_independent_sum_includes_preroll_and_last_frame(self):
        peer = bytes(6) + self.tone * 2
        tail = self.tone + bytes(12)
        mix = bytearray(self.tone * 3)
        mix[3] = 2
        mix[-3] = 1
        left, right = loops['measure_sum'](mix, tail, peer)
        self.assertEqual(left['frames'], 0)
        self.assertIsNone(left['first_frame'])
        self.assertEqual(right, dict(first_frame=0, last_frame=2, frames=2, peak_counts=2,
                                     peer_start_frame=1, tail_end_frame=0))

    def test_separate_rejects_one_count_peer_change_and_silent_control(self):
        files = dict.fromkeys(('ptbase', 'ptmove', 'tailbase', 'tailmove', 'peerbase',
                               'peeredit', 'peeredit-back', 'sepreset'), bytes(len(self.baseline)))
        with self.assertRaisesRegex(ValueError, 'Missing second-zone'):
            loops['check_separate'](files.get)
        files['peeredit-back'] = files['peerbase'][:-1] + bytes([1])
        with self.assertRaisesRegex(ValueError, 'Isolated second zone'):
            loops['check_separate'](files.get)

    def test_independent_files(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder)
            original = path / 'baseline.wav'
            with wave.open(str(original), 'wb') as f:
                f.setparams((2, 3, 48000, 0, 'NONE', ''))
                f.writeframes(self.baseline)
            (path / 'loop0.wav').hardlink_to(original)
            with self.assertRaisesRegex(ValueError, 'reused'):
                loops['check'](path)
