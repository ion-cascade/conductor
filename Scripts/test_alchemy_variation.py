import importlib.util
import hashlib
import json
from pathlib import Path
import runpy
import tempfile
import unittest
import wave

root = Path(__file__).parent
policy = runpy.run_path(str(root / 'check-alchemy-variation.py'))
pair = runpy.run_path(str(root / 'check-alchemy-factory-pair.py'))


class Variation(unittest.TestCase):
    def setUp(self):
        self.renders = [dict(pcm=f'{i:064x}', peak_dbfs=-8., silent_frames=0,
                             centroid=1400., rms=-25., peak=70) for i in range(12)]
        self.bands = [[.5, .5] + [0.] * 8 for _ in self.renders]

    def check(self):
        r = self.renders
        return policy['evaluate'](r[:5], r[5:10], r[10:], self.bands, pair)['failures']

    def test_variable_peaks_and_levels(self):
        for i, r in enumerate(self.renders):
            if i % 2:
                r.update(peak=390, rms=-23.5, centroid=1650.)
                self.bands[i][:2] = [.4, .6]
        self.assertFalse(self.check())

    def test_stable_shift_cannot_inflate_baseline(self):
        for r in self.renders[5:10]:
            r['rms'] += 1.5
        self.assertIn('reopen', self.check())

    def test_unrelated_spectrum_despite_identical_peak_and_centroid(self):
        for i in range(5, 10):
            self.bands[i] = [0.] * 9 + [1.]
        self.assertIn('reopen', self.check())

    def test_candidate_is_never_used_to_calibrate(self):
        self.renders[10]['centroid'] *= 1.5
        self.assertIn('candidate', self.check())
        self.renders[11]['rms'] -= 2
        self.assertIn('candidate_reopened', self.check())

    def test_rejects_nitrogen_port_despite_native_match_and_audible_output(self):
        coverage = runpy.run_path(str(root / 'check-alchemy-coverage.py'))
        failures = root.parent / 'docs/conductor/alchemy-variation-failures.jsonl'
        calibration, independent = json.loads(failures.read_text().splitlines()[0])
        for record in (calibration, independent):
            self.assertEqual(record['preset'], 'Nitrogen Port')
            for key in ('native_exports', 'variation'):
                copy = dict(preset=record['preset'], native_exports=[])
                copy[key] = record[key]
                with self.assertRaisesRegex(ValueError, 'Reused failed variation input'):
                    coverage['reject_reused_variation_inputs']([copy])
            self.assertTrue(record['native_match'])
            self.assertFalse(record['factory_qualified'])
            for side in ('first', 'reopened'):
                self.assertFalse(pair['near_silent'](record[side]))
        with self.assertRaisesRegex(ValueError, 'Variation outside declared limits: candidate_reopened$'):
            policy['assemble'](calibration, independent, coverage)

    def test_single_extreme_render(self):
        self.renders[3]['rms'] -= 10
        self.assertIn('outlier_4', self.check())

    def test_refuse_quiet_conflict_missing_malformed(self):
        for change in [dict(silent_frames=384000), dict(peak_dbfs=0), dict(rms=float('nan')),
                       dict(pcm=self.renders[0]['pcm'], rms=-21.)]:
            original = self.renders[-1]
            self.renders[-1] = dict(original, **change)
            with self.assertRaises(ValueError):
                self.check()
            self.renders[-1] = original
        self.bands[-1][1] = .8
        with self.assertRaises(ValueError):
            self.check()
        self.bands.pop()
        with self.assertRaises(ValueError):
            self.check()

    @unittest.skipUnless(importlib.util.find_spec('numpy'), 'NumPy required')
    def test_actual_24bit_band_extraction_and_hash(self):
        import numpy as np
        tone = np.rint(np.sin(2*np.pi*300*np.arange(384000)/48000)*500000).astype('<i4')
        pcm = np.repeat(tone, 2).view(np.uint8).reshape(-1,4)[:,:3].tobytes()
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'tone.wav'
            with wave.open(str(path), 'wb') as w:
                w.setparams((2,3,48000,0,'NONE',''))
                w.writeframes(pcm)
            m = pair['audio'](path)
            self.assertGreater(policy['band_power'](path,m,pair)[3], .99)
            with self.assertRaises(ValueError):
                policy['band_power'](path,dict(m, pcm=hashlib.sha256(b'other').hexdigest()),pair)


class Admission(unittest.TestCase):
    def setUp(self):
        self.coverage = runpy.run_path(str(root / 'check-alchemy-coverage.py'))
        series = runpy.run_path(str(root / 'check-alchemy-render-series.py'))
        row = self.coverage['current_records']({})['Disjointed']
        self.rows = []
        for n, offset, char in [(10, 0, 'a'), (2, 10, 'c')]:
            before = row['first']
            after = dict(before, peak=before['peak'] + 100, pcm='f'*64)
            report = dict(row, first=before, reopened=after, failed_audio_checks=['peak'],
                          diagnostic='variation_input', factory_qualified=False,
                          variation=dict(sustained=False, original_checks=['peak'],
                              runs=[f'export-{i+offset:016x}' for i in range(n)],
                              bands=[[.1]*10 for _ in range(n)]),
                          native_exports=[char*64, chr(ord(char)+1)*64])
            if n == 10:
                a, b = [before]*4, [after]*4
                report['repeat_sessions'] = dict(before=a, after=b,
                    comparisons=series['all_comparisons'](a, b),
                    including_anchors=series['all_comparisons']([before]*5, [after]*5))
            self.rows.append(report)

    def test_binds_reports_and_retains_original_verdict(self):
        result = policy['assemble'](*self.rows, self.coverage)
        self.assertEqual(result['candidate']['variation']['original_checks'], ['peak'])
        self.assertEqual(len(result['repeats']['repeat_sessions']['including_anchors']['across']), 25)

    def test_reject_reused_export(self):
        self.rows[1]['variation']['runs'][0] = self.rows[0]['variation']['runs'][0]
        with self.assertRaisesRegex(ValueError, 'reused export'):
            policy['assemble'](*self.rows, self.coverage)

    def test_refuse_midi_override_or_omitted_failure(self):
        self.rows[1]['variation']['sustained'] = True
        with self.assertRaises(ValueError):
            policy['assemble'](*self.rows, self.coverage)
        self.rows[1]['variation']['sustained'] = False
        self.rows[1]['failed_audio_checks'] = []
        with self.assertRaises(ValueError):
            policy['assemble'](*self.rows, self.coverage)
