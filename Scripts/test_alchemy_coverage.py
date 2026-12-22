"""Keep the factory index, native evidence and Swift revision tables in sync."""
from pathlib import Path
import hashlib
import re
import runpy
import unittest


coverage = runpy.run_path(str(Path(__file__).with_name('check-alchemy-coverage.py')))
render = coverage['render']


class FactoryIndex(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.page = coverage['PAGE'].read_text()
        cls.rows = list(coverage['from_page'](cls.page))
        cls.report = (coverage['DOCS'] / coverage['RESULTS']).read_text()

    def test_release_check_rejects_each_factory_gap(self):
        check = coverage['require_factory_complete']
        check(458, 0, 0, 0)
        for counts in [(457, 0, 0, 0), (459, 0, 0, 0), (458, 1, 0, 0),
                       (458, 0, 1, 0), (458, 0, 0, 1)]:
            with self.subTest(counts=counts), self.assertRaisesRegex(ValueError, 'Factory qualification incomplete'):
                check(*counts)

    def test_release_check_uses_verified_records_across_both_views(self):
        header = self.page.split('Use Find', 1)[0]
        editor, controls, failed, changed, pending = [int(n) for n in re.findall(r'^- \*\*(\d+)\*\* ', header, re.M)]
        if editor + controls == len(self.rows):
            self.assertEqual(render(self.rows, self.report, require_complete=True), self.page)
        else:
            with self.assertRaises(ValueError) as error:
                render(self.rows, self.report, require_complete=True)
            self.assertIn(f'{pending} pending, {failed} failed audio comparisons, {changed} changed', str(error.exception))

    def test_exact_index(self):
        self.assertEqual(render(self.rows, self.report), self.page)
        self.assertIn('](alchemy-reopened.md)', (coverage['DOCS'] / coverage['QUAL']).read_text())
        self.assertEqual(len(self.rows), 458)
        self.assertEqual(sum(row[0] == 'Bundled' for row in self.rows), 2)
        self.assertEqual(sum(row[3] == '3' for row in self.rows), 23)
        self.assertIn('](alchemy-factory.md)', self.report)

    def test_summary_counts_each_revision_once_across_views(self):
        header, rows = self.page.split('Use Find', 1)
        totals = [int(n) for n in re.findall(r'^- \*\*(\d+)\*\* ', header, re.M)]
        entries = [s for s in rows.splitlines() if s.startswith('| `')]
        editor = [s for s in entries if ' | Match · ' in s or ' | Snapshot · ' in s]
        failures = sum('[Failed]' in s for s in editor)
        controls = sum('[Controls passed]' in s for s in entries)
        unresolved = sum('[Changed]' in s and '[Controls passed]' not in s for s in entries)
        pending = sum(s.endswith(' | Pending |') for s in entries)
        self.assertEqual(totals, [len(editor) - failures, controls, failures, unresolved, pending])
        self.assertEqual(sum(totals), len(self.rows))
        self.assertIn(f'{sum(totals[:2])} of {len(self.rows)} presets passed both', header)

    def test_controls_pass_requires_matching_native_evidence(self):
        from unittest.mock import patch
        pins = coverage['controls_recall_sounds']()
        self.assertEqual(self.page.count('[Controls passed]'), len(pins))
        key = next(iter(pins))
        for variant in [{**pins, key: '0'*64}, {k: v for k, v in pins.items() if k != key}]:
            with patch.dict(render.__globals__, controls_recall_sounds=lambda: variant):
                with self.assertRaisesRegex(ValueError, 'Controls evidence'):
                    render(self.rows, self.report)

    def test_legacy_crossfade_rows_preserve_order_and_boundaries(self):
        check = coverage['check_crossfades']
        rows = [b'ZnLoopXE = 0', b'ZnLoopXE = 255', b'ZnLoopXE = 2']
        expected = hashlib.sha256(b'\n'.join(rows)).hexdigest()
        check(b'ZnNum = 3\r\n' + b'\r\nZnLoopXF = 0.1\r\n'.join(rows) + b'\r\n', expected)
        for changed in [rows[::-1], rows[:-1], rows + rows[:1], [rows[0], rows[1], b'ZnLoopXE = 1']]:
            with self.assertRaisesRegex(ValueError, 'Changed crossfade rows'):
                check(b'\n'.join(changed), expected)
        for data in [b'ZnLoopXE = 256', b'ZnLoopXE = 1', b'ZnLoopXE = -1', b'ZnLoopXE = 2 = 3']:
            with self.assertRaisesRegex(ValueError, 'Invalid legacy crossfade values'):
                check(data, hashlib.sha256(data).hexdigest())

    def test_legacy_links_match_installed_version(self):
        for name, version, wrong in [('Arcadia', 162, 163), ('Rain on Windscreen', 163, 162)]:
            link = f'[{name}](alchemy-legacy-recall.md#version-{version})'
            self.assertIn(link, self.report)
            with self.assertRaisesRegex(ValueError, 'Wrong legacy version link'):
                render(self.rows, self.report.replace(link, link.replace(str(version), str(wrong))))

    def test_legacy_exports_track_swift_fixtures_and_native_results(self):
        guide = (coverage['DOCS'] / 'alchemy-legacy-recall.md').read_text()
        tests = (coverage['ROOT'] / 'Tests/LogicProMCPTests/AlchemyLegacyRecallTests.swift').read_text()
        matches = coverage['evidence'](self.report)
        for version in ('162', '163'):
            section = guide.split('## Version ' + version + '\n', 1)[1].split('\n## ', 1)[0]
            command = f'legacy{version}RecallMatchesOnlySelectedRevision'
            self.assertIn('swift test --filter ' + command, section)
            body = tests.split(f'func {command}() throws {{', 1)[1].split('\n}', 1)[0]
            fixtures = re.findall(r'^\s*"([^"]+)": "([^"]+)"', body, re.M)
            self.assertTrue(fixtures)
            self.assertEqual(len(fixtures), len(dict(fixtures)))
            copies = re.findall(r'^\| (.+?) \| `([^`]+)` \| `([^`]+)` \|$', section, re.M)
            self.assertCountEqual(copies, [(name, stem+'118.acp', stem+'back118.acp') for name, stem in fixtures])
            for name, _ in fixtures:
                self.assertEqual(matches[name][1], version)
            candidates = sum(row[2] == version and row[0] != 'Bundled' for row in self.rows)
            self.assertIn(f'checkLegacyCopies(version: {version}, count: {candidates},', body)
            self.assertIn(f'{len(copies) * 2 * (candidates - 1)} substitutions', section)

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

    def test_requires_exact_refused_revisions(self):
        from unittest.mock import patch
        losses = coverage['crossfade_losses']()
        self.assertEqual(len(losses), len(coverage['REFUSED']))
        key = next(iter(losses))
        for variant in [{k: v for k, v in losses.items() if k != key}, {**losses, '0'*64: '1'*64}]:
            with patch.dict(render.__globals__, crossfade_losses=lambda: variant), self.assertRaises(ValueError):
                render(self.rows, self.report)

    def test_separates_audio_from_native_state(self):
        def result(name):
            return next(line for line in self.page.splitlines() if line.startswith(f'| `{name}` ·'))
        self.assertIn('Match · [Failed](alchemy-reopened.md#rhythmic)', result('Liquid Chaos'))
        self.assertIn('Match · [Failed]', result('The Rhythms'))
        self.assertIn('Changed', result('Old Vinyl Piano Mallet'))
        self.assertIn('Exact', result('Old Vinyl Piano Mallet'))
        self.assertIn('Changed', result('Sequential Acoustic Morphs'))
        self.assertIn('Exact', result('Sequential Acoustic Morphs'))
        self.assertIn('[Changed]', result('Organic Android'))
        self.assertIn('[Failed]', result('Organic Android'))
        self.assertNotIn('Exact', result('Organic Android'))
        self.assertIn('[Changed](alchemy-qualification.md#factory-loop-crossfades) · Solo', result('Space Pan Flute'))
        self.assertIn('Changed', result('Ta Ta Arps'))
        self.assertIn('Exact', result('Ta Ta Arps'))
        self.assertIn('Match · Solo', result('Unstoppable Loop'))
        self.assertIn('Snapshot · Retest', result('Analog Glide Lead'))

    def test_result_bank_must_match_visible_heading(self):
        for text in (self.report.replace('## Bass\n', '## Drums\n'),
                     self.report + '\n## More sounds\n',
                     self.report + '\n<!-- results -->\n',
                     self.report + '\n| **Bad row** |\n'):
            with self.assertRaises(ValueError):
                render(self.rows, text)

    def test_both_recaps_follow_the_same_results(self):
        guide = (coverage['DOCS'] / coverage['QUAL']).read_text()
        compat = (coverage['DOCS'] / 'compatibility.md').read_text()
        update = coverage['summaries']
        self.assertEqual(update(self.report, guide, compat), (guide, compat))
        stale = re.sub(r'Of those \d+ presets,', 'Of those 0 presets,', compat)
        self.assertNotEqual(stale, compat)
        self.assertEqual(update(self.report, guide, stale), (guide, compat))
        start = self.report.index('| **', self.report.index('## Woodwinds\n'))
        row = '| **New voice** · Woodwinds, v162 — Level failed. <!-- audio Failed --> |\n'
        added = self.report[:start] + row + self.report[start:]
        q, c = update(added, guide, compat)
        count = len(coverage['evidence'](self.report))
        self.assertIn(f'covers {count+1} presets', q)
        self.assertIn(f'checks {count} of those', c)
        self.assertIn('New voice', c)
        self.assertEqual(update(self.report, q, c), (guide, compat))
        note = 'Keep this observation. '
        annotated = compat.replace('Conductor refuses [presets that lost', note + 'Conductor refuses [presets that lost')
        self.assertIn(note, update(added, guide, annotated)[1])
        with self.assertRaises(ValueError):
            update(self.report, guide + guide, compat)
        with self.assertRaises(ValueError):
            update(self.report, guide, '')
