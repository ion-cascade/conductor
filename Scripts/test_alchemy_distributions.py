import json
from math import log
from pathlib import Path
import runpy
import unittest

ROOT = Path(__file__).resolve().parent
audit = runpy.run_path(str(ROOT / 'check-alchemy-distributions.py'))
pair = runpy.run_path(str(ROOT / 'check-alchemy-factory-pair.py'))


class Distributions(unittest.TestCase):
    def setUp(self):
        self.group = [(-25 + i % 2, log(1400), .5, .5, *([0.] * 8)) for i in range(10)]
        self.wrong = {
            'level': [(r[0]-5, *r[1:]) for r in self.group],
            'centroid': [(r[0], log(2800), *r[2:]) for r in self.group],
            'bands': [(*r[:2], 0., 0., 1., *([0.] * 7)) for r in self.group]
        }

    def test_holdout_cannot_set_limits(self):
        positive = [self.group] * 4
        result = audit['decision'](positive, self.wrong)
        self.assertEqual(result['limits'], audit['FLOORS'])
        self.assertEqual(result['refused'], {**{k: [k] for k in self.wrong}, 'attenuated': ['level']})
        for index in (2, 3):
            for kind, rows in self.wrong.items():
                changed = positive.copy()
                changed[index] = rows
                with self.assertRaisesRegex(ValueError, kind):
                    audit['decision'](changed, self.wrong)

    def test_missed_wrong_sound_blocks_credit(self):
        self.wrong['bands'] = self.group
        with self.assertRaisesRegex(ValueError, 'Failed to reject bands'):
            audit['decision']([self.group] * 4, self.wrong)

    def test_energy_detects_equal_mean_changed_shape(self):
        centre = [(-25, *self.group[0][1:])] * 10
        split = [(-16, *centre[0][1:])] + [(-26, *centre[0][1:])] * 9
        self.assertEqual(audit['failure'](centre, split, audit['CAPS']), 'distribution')
        self.assertIsNone(audit['failure'](split, split[::-1], audit['CAPS']))

    def test_archived_negatives_and_silence(self):
        archive = ROOT.parent / 'docs/conductor/alchemy-variation-failures.jsonl'
        for first, _ in map(json.loads, archive.read_text().splitlines()):
            before, after = audit['features'](first, pair)
            self.assertEqual(len(before), 5)
            self.assertEqual(len(after), 5)
            self.assertEqual(after[0][0], first['reopened']['rms'])
            self.assertEqual(before[1][2:], tuple(first['variation']['bands'][2]))
            first['repeat_sessions']['after'][-1]['silent_frames'] = 384000
            with self.assertRaisesRegex(ValueError, 'Quiet'):
                audit['features'](first, pair)

    def test_incomplete_groups(self):
        with self.assertRaisesRegex(ValueError, 'ten performances'):
            audit['failure'](self.group, self.group[:-1], audit['CAPS'])
        with self.assertRaisesRegex(ValueError, 'Missing positive'):
            audit['decision']([self.group] * 3, self.wrong)

    def test_real_records_reject_changed_middle_load(self):
        coverage = runpy.run_path(str(ROOT / 'check-alchemy-coverage.py'))
        name = 'Disjointed'
        candidate = {name: coverage['reviewed_rechecks']()[name]}
        path = coverage['DOCS'] / 'alchemy-factory-repeats.jsonl'
        first = coverage['load_repeat_reports'](path.read_text())[name]
        check = coverage['check_repeat_evidence']
        check(candidate, {name: first})
        middle = first['distribution'][1]
        for field, value, reason in [
                ('native_match', False, 'Unverified'),
                ('native_exports', first['native_exports'], 'Reused distribution copy'),
                ('variation', dict(middle['variation'], runs=first['variation']['runs']), 'Reused run')]:
            with self.subTest(field=field), self.assertRaisesRegex(ValueError, reason):
                edited = list(first['distribution'])
                edited[1] = {**middle, field: value}
                check(candidate, {name: dict(first, distribution=edited)})
