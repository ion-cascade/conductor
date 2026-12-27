"""The repeatability diagnostic must keep all pairs and reject changed inputs."""
from copy import deepcopy
from pathlib import Path
import runpy
import unittest
from unittest.mock import patch

audit = runpy.run_path(str(Path(__file__).with_name('check-alchemy-render-series.py')))


class RepeatSeries(unittest.TestCase):
    def setUp(self):
        self.rows = [dict(request=dict(method='initialize'))]
        self.files = ['A', 'B', 'C']
        path = '/QA/Conductor Echo.logicx'
        refs = dict(project_ref='p', target_ref='t')
        state = dict(**refs, operation='plugin.get_alchemy_state', state='A', success=True, verified=True,
                     write_attempted=False, verify_source='native_alchemy_save_copy',
                     preset='test', parameters={'flag': True}, routes=[], samples={}, source_digests={},
                     sound_fingerprint='f'*64, snapshot_hash='b'*64)

        def add(command, body, **params):
            args = dict(command=command, params=params)
            self.rows.append(dict(request=dict(method='tools/call', params=dict(arguments=args)),
                                  response=dict(result=dict(structuredContent=body))))

        for i in range(5):
            instant = f'2026-12-22T01:00:0{i}Z'
            session = dict(project=dict(status='issued', file_path=path, project_ref='p', project_epoch=1,
                                        topology_generation=1),
                           tracks=dict(coverage='complete', rows=[
                               dict(track_index=0, name='Conductor Control', track_ref='c'),
                               dict(track_index=1, name='Conductor Lead', track_ref='t', is_selected=True)]),
                           capture=dict(began_at=instant, ended_at=instant),
                           host_observation=dict(logic_build='test'))
            add('inspect_session', session)
            if i in (0, 4):
                add('get_alchemy_state', dict(state, editor_closed=False), **refs, open_editor=True)
                add('get_alchemy_state', dict(state, editor_closed=True), **refs, close_editor=True)
            else:
                add('read_track_notes', {}, **refs)
                settings = dict(format='wav', sample_rate=48000, bit_depth=24, include_audio_tail=False,
                                range=dict(start='1.1.1.1', end='5.1.1.1'))
                artifact = dict(evidence=dict(silence_ratio=0.25))
                add('export_run', dict(projects=[dict(opened=False, artifacts=[artifact])]), projects=[path], artifacts=['bounce'],
                    collision_policy='fail_if_exists', confirmed=True, bounce_settings=settings)
        add('save', dict(document_path=path, state='A', success=True, verified=True))
        self.path = path

    def run_series(self, rows, *, held=False, legacy=False, resume=None):
        def check(refs, rows, wav, *, sustained, three_notes):
            self.assertIs(three_notes, legacy)
            self.assertIs(sustained, held)
            return self.path, wav, -6

        def audio(wav):
            return dict(peak_dbfs=-6, silent_frames=96000, rms=-18, peak={'A': 1030, 'B': 1040, 'C': 1050, 'D': 1060}[wav], centroid=1200)

        with patch.dict(audit['pair'], check_render=check, audio=audio):
            return audit['series'](rows, self.files, existing=True, sustained=held, three_notes=legacy, resume=resume)

    def test_reconnect_checks_each_real_segment(self):
        self.files.append('D')
        def body(row):
            return row['response']['result']['structuredContent']

        first = deepcopy(self.rows[:8])
        for index in (2, 3):
            body(first[index])['instrument_ref'] = 'original'
        second = deepcopy(self.rows)
        for index in (2, 3):
            body(second[index])['instrument_ref'] = 'fresh'
        for row in second[1:]:
            info = body(row)
            if 'capture' in info:
                for k in ('began_at', 'ended_at'):
                    info['capture'][k] = info['capture'][k].replace('01:00:', '01:01:')
                info['project']['project_ref'] = 'new'
                info['tracks']['rows'][1]['track_ref'] = 'other'
            for obj in (info, row['request']['params']['arguments']['params']):
                if 'project_ref' in obj:
                    obj.update(project_ref='new', target_ref='other')
        self.assertEqual(len(self.run_series(first, resume=second)['renders']), 4)
        for index, changes in [(2, dict(instrument_ref='original')), (2, dict(routes=[1])),
                               (3, dict(parameters={'flag': False})), (-1, dict(verified=False)),
                               (1, dict(host_observation=dict(logic_build='different')))]:
            invalid = deepcopy(second)
            body(invalid[index]).update(changes)
            with self.assertRaises(ValueError):
                self.run_series(first, resume=invalid)
        with self.assertRaises(ValueError):
            self.run_series(first[:-1], resume=second)
        with self.assertRaises(ValueError):
            self.run_series(first, resume=second[:4]+second[7:])

    def test_save_only_reconnect_keeps_closing_reads(self):
        first = deepcopy(self.rows[:-1])
        first[13:13] = deepcopy(first[10:13])
        self.files.append('D')
        second = deepcopy(self.rows[:4] + self.rows[-1:])
        def body(row):
            return row['response']['result']['structuredContent']
        for rows, idx, sec in [(first, 13, 4), (first, 16, 5), (second, 1, 6)]:
            stamp = f'2026-12-22T01:00:0{sec}Z'
            body(rows[idx])['capture'].update(began_at=stamp, ended_at=stamp)
        body(first[2])['instrument_ref'] = 'old'
        body(second[2])['instrument_ref'] = 'new'
        body(second[1])['project']['project_ref'] = 'p2'
        body(second[1])['tracks']['rows'][1]['track_ref'] = 't2'
        for r in second[2:4]:
            body(r).update(project_ref='p2', target_ref='t2')
            r['request']['params']['arguments']['params'].update(project_ref='p2', target_ref='t2')
        self.assertEqual(len(self.run_series(first, resume=second)['renders']), 4)
        body(first[-1])['samples'] = {'unexpected': True}
        with self.assertRaisesRegex(ValueError, 'Native state changed'):
            self.run_series(first, resume=second)

    def test_every_extra_render_uses_the_anchor_phrase(self):
        self.run_series(self.rows, legacy=True)

    def test_held_series_is_diagnostic_and_requires_continuous_document(self):
        report = self.run_series(self.rows, held=True)
        self.assertIs(report['factory_qualified'], False)
        self.assertEqual(report['diagnostic'], 'sustained_7s')
        with self.assertRaisesRegex(ValueError, 'one open document'):
            audit['series'](self.rows, self.files, sustained=True)

    def test_solo_is_bound_to_session_and_selected_lead(self):
        check = audit['check_solo']
        reference = self.rows[1]['response']['result']['structuredContent']
        transition = deepcopy(self.rows[:3]) + [self.rows[-1]]
        session = transition[1]['response']['result']['structuredContent']
        session['capture']['ended_at'] = '2026-12-22T00:59:59Z'
        session['capture']['began_at'] = '2026-12-22T00:59:58Z'
        transition[2]['request']['params']['arguments'] = dict(
            command='solo', params=dict(project_ref='p', target_ref='t', enabled=True))
        result = dict(requested=True, observed=True, observed_before=False, target_ref='t', track=1,
                      state='A', verified=True, success=True, verification_source='ax_value')
        transition[2]['response']['result']['structuredContent'] = result
        check(transition, True, reference)
        with self.assertRaises(ValueError):
            check(transition, False, reference)
        for change in (dict(target_ref='peer'), dict(observed_before=True), dict(observed=1)):
            transition[2]['response']['result']['structuredContent'] = dict(result, **change)
            with self.assertRaises(ValueError):
                check(transition, True, reference)

    def test_rejects_wrong_silence_in_middle_of_series(self):
        for ratio in [0.251, True, None]:
            rows = deepcopy(self.rows)
            project = rows[9]['response']['result']['structuredContent']['projects'][0]
            project['artifacts'][0]['evidence']['silence_ratio'] = ratio
            with self.assertRaisesRegex(ValueError, 'WAV silence'):
                self.run_series(rows)

    def test_nonadjacent_failure(self):
        self.assertEqual(self.run_series(self.rows)['failures'], [dict(renders=[1, 3], checks=['peak'])])

    def test_rejects_uncontrolled_runs(self):
        for i, changes in [(7, dict(project={'status': 'stale'})),
                           (9, dict(projects=[dict(opened=True)])),
                           (14, dict(parameters={'flag': 1})), (15, dict(write_attempted=True)),
                           (16, dict(verified=False))]:
            rows = deepcopy(self.rows)
            rows[i]['response']['result']['structuredContent'].update(changes)
            with self.assertRaises(ValueError):
                self.run_series(rows)
        rows = deepcopy(self.rows)
        rows[7]['response']['result']['structuredContent']['project']['project_epoch'] += 1
        with self.assertRaises(ValueError):
            self.run_series(rows)
        with self.assertRaises(ValueError):
            self.run_series(self.rows[:-1])


class FactoryComparison(unittest.TestCase):
    def setUp(self):
        self.original = dict(preset='Pad', revision='r', sound='s', failed_audio_checks=['rms', 'centroid'],
                             first=dict(peak=120, rms=-32, centroid=1500),
                             reopened=dict(peak=120, rms=-30, centroid=1000))
        self.report = dict(preset='Pad', sound='s', views=['editor']*4, export_requested_open=False,
                           renders=[dict(peak=120, rms=-32, centroid=1500),
                                    dict(peak=120, rms=-31, centroid=1000),
                                    dict(peak=120, rms=-30, centroid=1500)])

    def compare(self):
        return audit['compare_failure'](self.report, self.original, 'editor')

    def test_separate_maxima_do_not_count_as_a_joint_match(self):
        result = self.compare()
        self.assertEqual(result['pairs_checked'], 3)
        self.assertEqual(result['maximum_differences'], {'rms': 2, 'centroid': .5})
        self.assertEqual(result['pairs_reaching_all'], [])

    def test_nonadjacent_pair_and_chronological_centroid_ratio(self):
        self.report['renders'][2]['centroid'] = 1000
        self.assertEqual(self.compare()['pairs_reaching_all'], [[1, 3]])
        self.report['renders'].reverse()
        self.assertEqual(self.compare()['pairs_reaching_all'], [])

    def test_rejects_unrelated_or_unverifiable_comparisons(self):
        for changes in [dict(diagnostic='sustained_7s'), dict(preset='Other'), dict(sound='changed'), dict(export_requested_open=True),
                        dict(views=['editor']*3 + ['controls']), dict(views=[None]*4)]:
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                audit['compare_failure'](dict(self.report, **changes), self.original, 'editor')
        for checks in ([], ['near_silent_output'], ['rms', 'near_silent_output']):
            with self.assertRaises(ValueError):
                audit['compare_failure'](self.report, dict(self.original, failed_audio_checks=checks), 'editor')

    def test_historical_comparison_requires_matching_midi_and_both_pinned_logs(self):
        compare = audit['historical_comparison']
        with self.assertRaisesRegex(ValueError, 'eight notes'):
            compare(dict(self.report, preset='Random Phrase'), [])
        with self.assertRaisesRegex(ValueError, 'both historical'):
            compare(dict(self.report, preset='Liquid Chaos'), [])
        with self.assertRaisesRegex(ValueError, 'Wrong historical'):
            compare(dict(self.report, preset='The Rhythms'), [Path(__file__)] * 2)


class SessionComparison(unittest.TestCase):
    def test_balanced_series_keep_every_pair_and_direction(self):
        def render(peak, centroid=1000):
            return dict(peak=peak, rms=-23, centroid=centroid)

        first = [render(i) for i in [70, 60, 130, 130]]
        last = [render(i) for i in [130, 130, 60, 60]]
        compare = audit['all_comparisons']
        groups = compare(first, last)
        for key, n, failed in [('before', 6, 4), ('after', 6, 4), ('across', 16, 8)]:
            self.assertEqual(len(groups[key]), n)
            self.assertEqual(len({tuple(r['renders']) for r in groups[key]}), n)
            self.assertEqual(sum(r['checks'] == ['peak'] for r in groups[key]), failed)
        a, b = [render(60, 1160)] * 2, [render(60)] * 2
        self.assertTrue(all(r['checks'] == ['centroid'] for r in compare(a, b)['across']))
        self.assertTrue(all(not r['checks'] for r in compare(b, a)['across']))
        for bad in [([], []), (first, last[:2]), (a * 5, b * 5)]:
            with self.assertRaises(ValueError):
                compare(*bad)

    def test_include_original_renders_even_when_all_repeat_pairs_agree(self):
        first = dict(peak=130, rms=-23, centroid=1160)
        repeat = dict(first, centroid=1000)
        for n in (2, 4, 8):
            extra = [repeat] * n
            pairs = audit['all_comparisons'](extra, extra, anchors=(first, first))
            self.assertEqual(len(extra), n)
            for key in ('before', 'after', 'across'):
                group = pairs[key]
                self.assertEqual(len(group), (n+1)**2 if key == 'across' else n*(n+1)//2)
                self.assertEqual([r for r in group if r['checks']],
                                 [dict(renders=[1, j], checks=['centroid']) for j in range(2, n+2)])
        with self.assertRaisesRegex(ValueError, 'both original'):
            audit['all_comparisons'](extra, extra, anchors=(first,))

    def test_join_requires_disjoint_files_and_a_real_session_boundary(self):
        from tempfile import TemporaryDirectory

        def row(**fields):
            return dict(response=dict(result=dict(structuredContent=fields)))

        def capture(t):
            time = f'2026-12-01T01:00:{t:02d}Z'
            return row(capture=dict(began_at=time, ended_at=time), project=dict(file_path='/QA'),
                       host_observation=dict(logic_build='test'))

        def reads(i):
            return dict(preset='P', snapshot_hash='S', sound_fingerprint='F', parameters={'p': True},
                        routes=[], samples={}, source_digests={}, editor_layout=dict(view='editor'),
                        project_ref=i, target_ref=i, instrument_ref=i)

        def run(i):
            return row(run_id=i, projects=[dict(opened=False)])

        def session(i):
            return [{}, capture(i), row(**reads(i)), {}, {}, {}, run(i), {}, {}, run(i+1), capture(i+2), {}, {}, {}]

        logs = [[], [], [{}, capture(1), {}, run(1)], [{}, capture(6)], [], [],
                [{}, capture(7), {}, run(7)], [{}, capture(13)]]
        check = audit['repeat_sessions']
        result = dict(views=['editor']*4, renders=[dict(peak=130, rms=-10, centroid=500)]*2)
        with TemporaryDirectory() as folder, patch.dict(check.__globals__, series=lambda *a, **kw: result):
            paths = [Path(folder) / str(i) for i in range(6)]
            for path in paths:
                path.touch()
            def compare(second, files=paths[4:]):
                return check(logs, [reads(1), reads(7)], [(session(2), paths[2:4]), (second, files)], paths[:2])
            self.assertEqual(len(compare(session(8))['comparisons']['across']), 4)
            for index, replacement in [(1, capture(6)), (10, capture(13)), (6, run(2)),
                                       (2, row(**reads(2))), (2, row(**dict(reads(8), parameters={'p': 1})))]:
                changed = session(8)
                changed[index] = replacement
                with self.subTest(index=index), self.assertRaises(ValueError):
                    compare(changed)
            with self.assertRaisesRegex(ValueError, 'Repeated export'):
                compare(session(8), paths[3:5])
