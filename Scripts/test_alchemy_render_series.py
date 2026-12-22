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
                add('export_run', dict(projects=[dict(opened=False)]), projects=[path], artifacts=['bounce'],
                    collision_policy='fail_if_exists', confirmed=True, bounce_settings=settings)
        add('save', dict(document_path=path, state='A', success=True, verified=True))
        self.path = path

    def run_series(self, rows):
        def check(refs, rows, wav):
            return self.path, wav, -6

        def audio(wav):
            return dict(peak_dbfs=-6, rms=-18, peak={'A': 1030, 'B': 1040, 'C': 1050}[wav], centroid=1200)

        with patch.dict(audit['pair'], check_render=check, audio=audio):
            return audit['series'](rows, self.files, existing=True)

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
