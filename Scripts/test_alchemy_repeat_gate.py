from copy import deepcopy
from pathlib import Path
import json
import runpy
import unittest

scripts = Path(__file__).parent
coverage = runpy.run_path(str(scripts / 'check-alchemy-coverage.py'))
series = runpy.run_path(str(scripts / 'check-alchemy-render-series.py'))


class RepeatGate(unittest.TestCase):
    def setUp(self):
        self.name = 'Disjointed'
        old = coverage['current_records']({})[self.name]
        a = old['first']
        self.new = dict(old, reopened=a, failed_audio_checks=[], native_exports=['a'*64, 'b'*64])
        side = [a]*4
        self.report = deepcopy(dict(self.new, factory_qualified=False, diagnostic='repeat_sessions',
                                    native_exports=['c'*64, 'd'*64],
                                    repeat_sessions=dict(before=side, after=side,
                                        comparisons=series['all_comparisons'](side, side),
                                        including_anchors=series['all_comparisons']([a]*5, [a]*5))))

    def verify(self, report):
        coverage['check_repeat_evidence']({self.name: self.new}, coverage['load_repeat_reports'](json.dumps(report)))

    def test_matched_repeats_need_separate_pair(self):
        self.verify(self.report)
        with self.assertRaises(ValueError):
            self.verify(dict(self.report, native_exports=self.new['native_exports']))
        with self.assertRaises(ValueError):
            coverage['load_records'](json.dumps(self.report))
        with self.assertRaises(ValueError):
            coverage['check_repeat_evidence']({self.name: self.new}, {})

    def test_refuses_missing_comparison_or_duplicate_series(self):
        line = json.dumps(self.report)
        with self.assertRaises(ValueError):
            coverage['load_repeat_reports'](line+'\n'+line)
        self.report['repeat_sessions']['including_anchors']['across'].pop()
        with self.assertRaises(ValueError):
            self.verify(self.report)

    def test_no_omission_or_best_pair(self):
        for key in ('first', 'reopened', 'before', 'after'):
            for fields in (dict(rms=-55), dict(peak=100), dict(centroid=500),
                           dict(silent_frames=380000), dict(rms=-70, peak_dbfs=-60)):
                row = deepcopy(self.report)
                bad = dict(row['first'], pcm='e'*64, **fields)
                if key in row:
                    row[key] = bad
                else:
                    row['repeat_sessions'][key] = [*row['repeat_sessions'][key][:3], bad]
                with self.subTest(key=key, fields=fields), self.assertRaises(ValueError):
                    self.verify(row)


class ControlsContinuity(unittest.TestCase):
    def test_boundaries_include_initialization_load_and_both_closing_reads(self):
        pair = series['pair']
        target = pair['CHORD_REVISION']
        def action(name):
            return dict(response=dict(result=dict(structuredContent=dict(
                operation='plugin.' + name, state='A', success=True, verified=True,
                editor_layout_before={'view': 'controls'}, editor_layout={'view': 'controls'},
                loaded_preset={'sha256': target}))),
                request=dict(params=dict(arguments=dict(params={'keep_controls_view': True}))))
        read = 'get_alchemy_state'
        logs = [[], [None, None, action(read), None, action('initialize_alchemy'),
                     action('load_alchemy_preset'), action(read)], [], [], [],
                [None, None, action(read), action(read)]]
        check = pair['controls_boundaries']
        self.assertEqual(check(logs, target), ['controls'] * 12)
        for i, j in [(1, 2), (1, 4), (1, 5), (1, 6), (5, 2), (5, 3)]:
            for key in ('editor_layout_before', 'editor_layout'):
                for value in (None, {'view': 'editor'}):
                    bad = deepcopy(logs)
                    bad[i][j]['response']['result']['structuredContent'][key] = value
                    with self.subTest(i=i, j=j, key=key, value=value), self.assertRaises(ValueError):
                        check(bad, target)
        logs[1][5]['request']['params']['arguments']['params'].clear()
        with self.assertRaises(ValueError):
            check(logs, target)

    def test_covered_revisions_match_the_five_failed_controls_revisions(self):
        pair = series['pair']
        baseline = coverage['current_records']({})
        targets = {r['revision'] for r in baseline.values() if r['failed_audio_checks']}
        self.assertEqual(targets & set(coverage['crossfade_losses']()), pair['CONTROLS_RECHECKS'])
        self.assertEqual(len(pair['CONTROLS_RECHECKS']), 5)
        for revision in pair['CONTROLS_RECHECKS']:
            row = dict(revision=revision, controls_views=['controls'] * 12)
            coverage['check_controls_views'](row, pair)
            for views in (None, ['controls']*11, ['editor']+['controls']*11):
                with self.assertRaises(ValueError):
                    coverage['check_controls_views'](dict(row, controls_views=views), pair)
