from pathlib import Path
import csv
import runpy
import unittest

review = runpy.run_path(str(Path(__file__).with_name('check-alchemy-review.py')))


class ReviewFields(unittest.TestCase):
    def test_sections_repetition_order_and_precision(self):
        keys = {('perform', 'PerTime'), ('source', 'SMorph')}
        data = (b'<perform>\r\nPerTime = 0.000\r\n  SMorph = 3\r\nSMorph = 2\r\n'
                b'<source>\r\nSMorph = 1\r\n<source>\r\nSMorph = 0\r\n')
        self.assertEqual(review['fields'](data, keys),
                         {('perform', 'PerTime'): ('0.000',), ('source', 'SMorph'): ('1', '0')})

    def test_absence_is_not_a_value_and_reopen_changes_take_precedence(self):
        key = ('perform', 'PerTime')
        a, b = {key: ('0.000',)}, {key: ('0',)}
        files = dict(equal=a, added={}, changed=b, removed=a, absent={}, lost=a, gained={})
        pairs = dict(equal=(a, a), added=(a, a), changed=(a, a), removed=({}, {}),
                     absent=({}, {}), lost=(a, {}), gained=({}, b))
        self.assertEqual(list(review['summarize']({key}, files, pairs)),
                         [(*key, 4, 2, 1, 1, 1, 1, 1, 1, 2)])

    def test_published_review_covers_each_unresolved_field_and_pair(self):
        docs = review['DOCS']
        with (docs / 'alchemy-section-coverage.csv').open(newline='') as f:
            keys = {(r['Section'], r['Native key']) for r in csv.DictReader(f) if r['Binding review'] == 'Review'}
        with (docs / 'alchemy-review.csv').open(newline='') as f:
            rows = csv.reader(f)
            self.assertEqual(tuple(next(rows)), review['COLUMNS'])
            rows = list(rows)
        self.assertEqual([(r[0], r[1]) for r in rows], sorted(keys))
        pairs = sum(line.endswith('.acp` |') for line in (docs / 'alchemy-legacy-recall.md').read_text().splitlines())
        self.assertGreater(pairs, 0)
        guide = (docs / 'alchemy-qualification.md').read_text()
        self.assertIn(f'[{pairs} pairs of legacy exports](alchemy-legacy-recall.md)', guide)
        self.assertIn('[field comparison](alchemy-review.csv)', guide)
        varying = {row[1] for row in rows if int(row[3]) > 1}
        self.assertEqual(varying, {'GuiMode', 'Quality', 'LegMorphLinXF', 'MidiMonoMode',
                                   'MidiMonoPitchbendRange', 'PresetMilestone', 'S3LegacySpectralNoiseGain',
                                   'PerModWl', 'PerNum'})
        self.assertIn(f'{len(varying)} fields had multiple values', guide)
        self.assertEqual({row[1]: int(row[4]) for row in rows if int(row[4]) > 1},
                         {'S1LegacySpectralNoiseGain': 2, 'S2LegacySpectralNoiseGain': 2,
                          'S3LegacySpectralNoiseGain': 2, 'PerModWl': 9})
        self.assertEqual(sum(int(row[5]) == pairs for row in rows), 11)
        self.assertEqual(sum(int(row[6]) == pairs for row in rows), 58)
        self.assertEqual({row[1]: int(row[7]) for row in rows if int(row[7])},
                         {'GuiMode': 5, 'Quality': pairs})
        for row in rows:
            self.assertEqual(len(row), len(review['COLUMNS']))
            samples, installed, exported, *counts = map(int, row[2:])
            self.assertTrue(0 <= installed <= samples <= 458)
            self.assertTrue(0 <= exported <= pairs)
            self.assertTrue(all(n >= 0 for n in counts))
            self.assertEqual(sum(counts), pairs)
            self.assertEqual(counts[-1], 0)
