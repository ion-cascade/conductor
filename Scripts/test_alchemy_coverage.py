"""Keep the factory index, native evidence and Swift revision tables in sync."""
from pathlib import Path
import runpy
import unittest


coverage = runpy.run_path(str(Path(__file__).with_name('check-alchemy-coverage.py')))
render = coverage['render']


class FactoryIndex(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.page = coverage['PAGE'].read_text()
        cls.rows = list(coverage['from_page'](cls.page))
        cls.report = (coverage['DOCS'] / coverage['QUAL']).read_text()

    def test_exact_index(self):
        self.assertEqual(render(self.rows, self.report), self.page)
        self.assertEqual(len(self.rows), 458)
        self.assertEqual(sum(row[0] == 'Bundled' for row in self.rows), 2)
        self.assertEqual(sum(row[3] == '3' for row in self.rows), 23)
        self.assertIn('](alchemy-factory.md)', self.report)

    def test_rejects_missing_duplicate_moved_or_changed_revision(self):
        first = self.rows[0]
        for variant in (self.rows[1:], self.rows + [first],
                        [('Bass', *first[1:])] + self.rows[1:],
                        [(*first[:-1], '0' * 64)] + self.rows[1:]):
            with self.assertRaises(ValueError):
                render(variant, self.report)

    def test_rejects_missing_or_ambiguous_native_evidence(self):
        row = next(line for line in self.report.splitlines() if line.startswith('| **[Liquid Chaos]'))
        for replacement in ('', row + '\n' + row, row.replace('Failed', 'Unknown'),
                            row.replace('v162', 'v163'), row.replace('Rhythmic', 'Pad')):
            with self.assertRaises(ValueError):
                render(self.rows, self.report.replace(row, replacement))

    def test_separates_audio_from_native_state(self):
        def result(name):
            return next(line for line in self.page.splitlines() if line.startswith(f'| `{name}` ·'))
        self.assertIn('Match · [Failed]', result('Liquid Chaos'))
        self.assertIn('Match · [Failed]', result('The Rhythms'))
        self.assertIn('Changed', result('Old Vinyl Piano Mallet'))
        self.assertIn('Exact', result('Old Vinyl Piano Mallet'))
        self.assertIn('Changed', result('Sequential Acoustic Morphs'))
        self.assertIn('Exact', result('Sequential Acoustic Morphs'))
        self.assertIn('Match · Solo', result('Unstoppable Loop'))
        self.assertIn('Snapshot · Retest', result('Analog Glide Lead'))
