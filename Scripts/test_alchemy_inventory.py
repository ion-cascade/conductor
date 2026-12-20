"""Check the published comparison only. Native editing requires separate evidence."""
import csv
import unittest
from collections import Counter
from decimal import Decimal
from pathlib import Path


class AlchemyInventory(unittest.TestCase):
    def test_candidate_crosswalk(self):
        guide = Path(__file__).resolve().parents[1] / 'docs/conductor'
        with (guide / 'alchemy-automation.csv').open(encoding='utf-8', newline='') as f:
            rows = list(csv.DictReader(f))
        self.assertEqual(len(rows), 564)
        self.assertEqual(len({int(r['Logic ID']) for r in rows}), len(rows))
        self.assertEqual(len({r['Candidate patch parameter'] for r in rows}), len(rows))
        self.assertEqual(Counter(r['Observation'] for r in rows),
                         {'Matching value': 384, 'Patch only': 180})
        edited = [r for r in rows if r['Candidate patch parameter'].split('.')[0] in
                  ('lfo', 'envelope', 'sequencer') and
                  2 <= int(r['Candidate patch parameter'].split('.')[1]) <= 16]
        self.assertEqual(len(edited), 195)
        self.assertEqual(len({r['Controls slider'] for r in edited}), 195)
        self.assertTrue(all(r['Observation'] == 'Matching value' for r in edited))
        for r in rows:
            with self.subTest(native_id=r['Logic ID']):
                self.assertTrue(r['Logic name'])
                self.assertRegex(r['Candidate patch parameter'], r'^[a-z][a-z0-9_.]+$')
                self.assertEqual(bool(r['Observed patch value']), r['Observation'] != 'Module absent')
                self.assertEqual(bool(r['Controls slider']), r['Observation'] == 'Matching value')
                if r['Observation'] == 'Matching value':
                    self.assertEqual(Decimal(r['Observed patch value']) * 10000, int(r['Controls slider']))
