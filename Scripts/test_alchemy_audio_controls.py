import hashlib
import runpy
import tempfile
import unittest
import wave
from pathlib import Path

try:
    import numpy as np
except ImportError:
    np = None

controls = runpy.run_path(str(Path(__file__).with_name('check-alchemy-audio-controls.py')))


class AudioControls(unittest.TestCase):
    def test_incomplete_archive_is_refused(self):
        with self.assertRaisesRegex(ValueError, '394 independent'):
            controls['audit']([], {})

    def test_duplicate_recording_is_refused_before_analysis(self):
        rows = [dict(revision=i, native_match=True, session_logs_checked=True,
                     native_exports=[str(2 * i), str(2 * i + 1)]) for i in range(394)]
        with self.assertRaisesRegex(ValueError, 'Repeated WAV'):
            controls['audit'](rows, {str(i): __file__ for i in range(788)})

    @unittest.skipIf(np is None, 'Offline PCM checks need NumPy')
    def test_rank_does_not_override_original_failure_or_accept_ties(self):
        def row(name, level):
            metrics = dict(rms=-30, peak=130, centroid=500, silent_frames=0, peak_dbfs=-10)
            return dict(preset=name, revision=name, first=metrics, reopened=dict(metrics, rms=level),
                        failed_audio_checks=['rms'] if level == -28 else [])
        rows = [row('A', -28), row('B', -30), row('C', -30)]
        features = np.array([[1., 0.], [0., 1.], [0., 1.]])
        results = controls['compare'](rows, features, features)
        self.assertEqual([r['rank'] for r in results], ['first', 'tie', 'tie'])
        self.assertEqual(results[0]['original_failures'], ['rms'])
        self.assertEqual(results[0]['other_revisions_within_limits'], ['B', 'C'])
        self.assertEqual(results[1]['other_revisions_within_limits'], ['C'])
        swapped = controls['compare'](rows, features, features[::-1])
        self.assertEqual(swapped[0]['rank'], 'behind')
        rows[0]['failed_audio_checks'] = []
        with self.assertRaisesRegex(ValueError, 'verdict changed'):
            controls['compare'](rows, features, features)

    @unittest.skipIf(np is None, 'Offline PCM checks need NumPy')
    def test_stereo_time_positions_tail_and_digest(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / 'check.wav'

            def probe(frame, channel):
                pcm = bytearray(384000 * 6)
                pcm[frame * 6 + channel * 3 + 2] = 128
                with wave.open(str(path), 'wb') as stream:
                    stream.setparams((2, 3, 48000, 0, 'NONE', ''))
                    stream.writeframes(pcm)
                return controls['spectrum'](path, hashlib.sha256(pcm).hexdigest())

            tail = probe(380000, 1)
            self.assertAlmostEqual(float(tail @ tail), 1)
            self.assertEqual(float(tail @ probe(380000, 0)), 0)
            self.assertEqual(float(tail @ probe(2000, 1)), 0)
            with self.assertRaisesRegex(ValueError, 'PCM disagrees'):
                controls['spectrum'](path, 'a' * 64)

    @unittest.skipIf(np is None, 'Offline PCM checks need NumPy')
    def test_changed_metrics_cannot_keep_a_valid_digest(self):
        samples = np.zeros((384000, 2, 3), dtype=np.uint8)
        samples[2000, :, 2] = 64
        pcm = samples.tobytes()
        metrics, _ = controls['pair']['analyze_pcm'](pcm)
        check = controls['verified_metrics']
        self.assertEqual(check(pcm, metrics), metrics)
        for key in ('rms', 'centroid', 'peak_dbfs', 'peak', 'silent_frames'):
            with self.subTest(key=key), self.assertRaisesRegex(ValueError, key):
                check(pcm, {**metrics, key: metrics[key] + 1})
        with self.assertRaisesRegex(ValueError, 'peak'):
            check(pcm, dict(metrics, peak=False))
        with self.assertRaisesRegex(ValueError, 'Unexpected archived'):
            check(pcm, dict(metrics, extra=True))

    @unittest.skipIf(np is None, 'Offline PCM checks need NumPy')
    def test_direction_diagnostic_keeps_original_verdict(self):
        def row(name, a, b, failed):
            metrics = dict(rms=-30, peak=130, silent_frames=0, peak_dbfs=-10)
            return dict(preset=name, revision=name, first=dict(metrics, centroid=a),
                        reopened=dict(metrics, centroid=b), failed_audio_checks=failed)
        rows = [row('A', 100, 116, []), row('B', 116, 100, ['centroid'])]
        result = controls['compare'](rows, np.eye(2), np.eye(2))
        self.assertEqual([r['original_failures'] for r in result], [[], ['centroid']])
        self.assertEqual([r['reverse_failures'] for r in result], [['centroid'], []])
