from copy import deepcopy
from pathlib import Path
import runpy
import unittest

audit = runpy.run_path(str(Path(__file__).with_name('check-alchemy-depth.py')))


class RouteDepth(unittest.TestCase):
    def setUp(self):
        child = dict(destination='depth', source='macro.7', mod_map=3, depth=1)
        first = dict(destination='source.a.tune_coarse', source='lfo.1', mod_map=1, depth=.562)
        other = dict(first, source='lfo.2')
        self.rows = [first, other, dict(first, mod_map=2, depth=.5, depth_routes=[child, child.copy()])]
        self.edit = dict(action='set', destination=first['destination'], via=['lfo.1'], source='macro.7',
                         occurrences=[2, 2], depth=.05)

    def test_count_matching_sources_only_and_preserve_siblings(self):
        expected = deepcopy(self.rows)
        expected[2]['depth_routes'][1]['depth'] = .05
        after, reset = audit['change_depth'](self.rows, self.edit)
        self.assertEqual(after, expected)
        self.assertEqual(reset, dict(self.edit, depth=1))
        self.assertEqual(audit['change_depth'](after, dict(reset, depth=1.0))[0], self.rows)
        self.assertIs(type(self.rows[2]['depth_routes'][1]['depth']), int)

    def test_ambiguous_stale_and_malformed_selectors(self):
        plain = {k: v for k, v in self.edit.items() if k != 'occurrences'}
        for change in [plain, dict(self.edit, source='macro.8'), dict(self.edit, via=[]),
                       dict(self.edit, action='add'), dict(self.edit, more=1),
                       dict(self.edit, via=['lfo.2']), dict(self.edit, depth=1),
                       *[dict(self.edit, occurrences=x) for x in ([2], [2, True], [1, 1], [2, 3], [2, 0])],
                       *[dict(self.edit, depth=x) for x in (True, False, '1', -.1, 1.2, .00001)]]:
            with self.subTest(change=change), self.assertRaises(ValueError):
                audit['change_depth'](self.rows, change)
        unique = dict(action='set', source='lfo.2', destination=self.edit['destination'], depth=0)
        self.assertEqual(audit['change_depth'](self.rows, unique)[0][1]['depth'], 0)
        with self.assertRaises(ValueError):
            audit['change_depth'](self.rows, dict(unique, occurrences=[1]))

    def test_native_difference_includes_exactly_one_depth(self):
        def export(name, depth):
            raw = (b'\r\n<alchemypreset>\r\nName = ' + name + b'\r\nAttribs = 3\r\n<source>\r\n'
                   b'  Depth = 0.5000 0.0000 1\r\n    Depth = ' + depth + b'\r\nOpaque = 4\r\n')
            return raw + b' ' * (-len(raw) % 4)

        original = export(b'original', b'1.0000')
        edited = export(b'edited', b'0.0500')
        reset = dict(self.edit, depth=1.0)
        audit['verify_bytes'](original, edited, self.edit, reset)
        for other in (edited.replace(b'0.5000', b'0.3100'), edited.replace(b'0.0500', b'0.0900'),
                      edited.replace(b'Opaque = 4', b'Opaque = 5'), edited.replace(b'0.0500', b'1.0000')):
            with self.assertRaises(ValueError):
                audit['verify_bytes'](original, other, self.edit, reset)

    def test_authority_tied_to_immediately_preceding_native_read(self):
        refs = dict(project_ref='p', target_ref='t', instrument_ref='i')
        params = dict(refs, expected_snapshot='s')
        prior = dict(refs, snapshot_hash='s')
        audit['check_authority'](params, prior)
        for key in params:
            with self.subTest(key=key), self.assertRaises(ValueError):
                audit['check_authority']({**params, key: 'changed'}, prior)

    def test_report_preserves_every_comparison_even_when_one_disagrees(self):
        groups = [[dict(peak=130, centroid=210, rms=-30, pcm='a') for _ in range(3)] for _ in range(4)]
        groups[2][2].update(peak=260, rms=-33, pcm='b')
        report = audit['compare_renders'](groups)
        self.assertEqual(len(report['recall']), 9)
        self.assertEqual(sum(bool(p['differences']) for p in report['recall']), 3)
        self.assertEqual(sum(p['identical'] for p in report['within']['reopened']), 1)
        self.assertTrue(all(p['identical'] for p in report['reset']))
        with self.assertRaises(ValueError):
            audit['compare_renders']([*groups[:3], groups[3][:2]])


class AdditivePitch(unittest.TestCase):
    def test_pitch_diagnostic_rejects_incomplete_series(self):
        for n in (4, 6, 10):
            with self.assertRaisesRegex(ValueError, 'three renders'):
                audit['audit']([[None] * n for _ in range(4)], [], [], pitch='a')

    def test_pitch_requires_synthesis_and_single_target(self):
        key = 'source.b.additive.pitch_variation'
        prior = {key: 1, 'source.b.enabled': True, 'source.b.additive.enabled': True,
                 'source.b.additive.mode': '0'}
        change = audit['pitch_change']
        self.assertEqual(change({key: 0.0}, 'b', 0, prior), {key: 0})
        self.assertEqual(change({key: 1}, 'b', 1, {**prior, key: 0}), {key: 1})
        for bad in ({key: False}, {key: '0'}, {key: 1}, {key: 0, 'other': 2}, {}):
            with self.assertRaises(ValueError):
                change(bad, 'b', 0, prior)
        for name, value in prior.items():
            with self.assertRaises(ValueError):
                change({key: 0}, 'b', 0, {**prior, name: '1' if name.endswith('mode') else False})

    def test_export_only_allows_selected_source(self):
        def native(name, levels):
            data = b'\r\n<alchemypreset>\r\nName = ' + name + b'\r\nAttribs = 3\r\n'
            for level in levels:
                data += b'<source>\r\nSOn = 1\r\nSAdPVar = ' + level + b'.0000\r\nOpaque = 4\r\n'
            return data + b' ' * (-len(data) % 4)

        original = native(b'base', [b'1'] * 4)
        edit = native(b'edit', [b'1', b'0', b'1', b'1'])
        verify = audit['verify_pitch_bytes']
        verify(original, edit, 'b')
        for wrong in 'acd':
            with self.assertRaises(ValueError):
                verify(original, edit, wrong)
        for bad in (edit.replace(b'Opaque = 4', b'Opaque = 1', 1),
                    edit.replace(b'1.0000', b'0.0000', 1), edit.replace(b'0.0000', b'0.1000'),
                    edit.replace(b'SAdPVar = 0.0000', b'SAdPVar = 0.0000\r\nSAdPVar = 0.0000')):
            with self.assertRaises(ValueError):
                verify(original, bad, 'b')
