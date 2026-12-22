import csv
from collections import Counter
from pathlib import Path
import runpy
import unittest

sliders = runpy.run_path(str(Path(__file__).with_name('check-alchemy-sliders.py')))


class SliderEvidence(unittest.TestCase):
    def test_index_matches_source_captures_once_per_id(self):
        data = sliders['render']()
        self.assertEqual(data, sliders['OUTPUT'].read_text(encoding='utf-8'))
        rows = list(csv.DictReader(data.splitlines()))
        self.assertEqual(len({r['Logic ID'] for r in rows}), 564)
        self.assertEqual(Counter(r['Slider evidence'] for r in rows), {'Edited': 564})
        performance = [r for r in rows if r['Source tables'] == 'performance']
        self.assertEqual([int(r['Logic ID']) for r in performance], list(range(18)))
        self.assertEqual([r['Last listed slider'] for r in performance],
                         [str(1170 + 470 * i) for i in range(16)] + ['10000', '0'])
        tuning = [(r['Logic ID'], r['Patch parameter'], r['Last listed slider'])
                  for r in rows if r['Source tables'] == 'tuning']
        expected = []
        for start, field, ticks in [
            (134, 'pan', [3750, 2250, 6350, 8450]),
            (138, 'tune_coarse', [6250, 3750, 5625, 6250]),
            (142, 'tune_fine', [7500, 3200, 5400, 7100]),
        ]:
            expected.extend((str(start + i), f'source.{letter}.{field}', str(ticks[i]))
                            for i, letter in enumerate('abcd'))
        self.assertEqual(tuning, expected)
        playback = [r for r in rows if r['Source tables'] == 'playback']
        self.assertEqual([int(r['Logic ID']) for r in playback], list(range(146, 158)))
        for i, row in enumerate(playback):
            letter = 'abcd'[i % 4]
            field = ('position', 'stretch', 'filter_mix')[i // 4]
            label = ('Position', 'Speed', 'FX Send')[i // 4]
            self.assertEqual(row['Patch parameter'], f'source.{letter}.{field}')
            self.assertEqual(row['Logic name'], f'{label} {letter.upper()}')
        morph_filter = [r for r in rows if r['Source tables'] == 'morph-filter']
        self.assertEqual([int(r['Logic ID']) for r in morph_filter], [*range(250, 258), *range(260, 271)])
        self.assertEqual([r['Patch parameter'] for r in morph_filter[8:10]], ['morph.filter.x', 'morph.filter.y'])
        self.assertEqual(len({r['Last listed slider'] for r in morph_filter}), 19)
        master = [r for r in rows if r['Source tables'] == 'master-modulation']
        self.assertEqual([int(r['Logic ID']) for r in master], [*range(271, 277), *range(417, 610, 16)])
        self.assertEqual(len({r['Last listed slider'] for r in master}), 19)
        followers = [r for r in rows if r['Source tables'] == 'follower']
        self.assertEqual([int(r['Logic ID']) for r in followers], list(range(3472, 3520)))
        for offset, (field, start, step) in enumerate([('gain', 2100, 130), ('attack', 3000, 110),
                                                      ('release', 4400, 90)]):
            for slot in range(1, 17):
                row = followers[offset * 16 + slot - 1]
                self.assertEqual(row['Patch parameter'], f'envelope_follower.{slot}.{field}')
                self.assertEqual(row['Last listed slider'], str(start + step * slot))
        global_arp = [r for r in rows if r['Source tables'] == 'global-arp']
        self.assertEqual([int(r['Logic ID']) for r in global_arp], list(range(625, 666, 5)))
        self.assertEqual(len({r['Last listed slider'] for r in global_arp}), 9)
        oscillator = [r for r in rows if r['Source tables'] == 'oscillator']
        self.assertEqual([int(r['Logic ID']) for r in oscillator], [*range(3250, 3258), *range(3262, 3270)])
        self.assertEqual(len({r['Last listed slider'] for r in oscillator}), 16)
        sync = [r for r in rows if r['Source tables'] == 'sync']
        self.assertEqual([int(r['Logic ID']) for r in sync], [3298, 3299, *range(3460, 3472), 9579, 12223])
        self.assertEqual(len({r['Last listed slider'] for r in sync}), 16)
        pitch = [r for r in rows if r['Source tables'] == 'pitch-sampler']
        self.assertEqual([int(r['Logic ID']) for r in pitch], [*range(3290, 3298), *range(3352, 3356)])
        self.assertEqual(len({r['Last listed slider'] for r in pitch}), 12)
        repeated = {r['Patch parameter'] for r in rows if ',' in r['Source tables']}
        self.assertEqual(repeated, {'sequencer.16.attack', 'sequencer.16.sustain'})
        self.assertEqual(sum('automation' in r['Source tables'] and r['Slider evidence'] == 'Edited'
                             for r in rows), 195)

    def test_controls_names_distinguish_source_and_filter_direction(self):
        label = sliders['controls_label']
        self.assertEqual(label('Filt 2 Res', 'source.b.filter.2.resonance'), 'Filter 2 Res B')
        self.assertEqual(label('Filt 2 Res', 'source.d.filter.2.resonance'), 'Filter 2 Res D')
        self.assertEqual(label('Noise HiPass A', 'source.a.noise.high_pass'), 'Noise Low Cut A')
        self.assertEqual(label('Noise LoPass A', 'source.a.noise.low_pass'), 'Noise High Cut A')

    def test_never_promote_a_matching_default_or_misbound_edit(self):
        row = {'Logic ID': '7', 'Logic name': '8', 'Candidate patch parameter': 'performance.macro.8',
               'Observation': 'Matching value', 'Observed patch value': '0', 'Controls slider': '0'}
        edit = {'Logic ID': '7', 'Logic name': '8', 'Patch parameter': 'performance.macro.8',
                'Controls label': '8', 'Edited value': '0.124', 'Reopened slider': '1240'}
        combine = sliders['combine']
        self.assertEqual(list(combine([row], []))[0][3], 'Value only')
        self.assertEqual(list(combine([row], [('source', [edit])]))[0][3:], ('Edited', 'source', '1240'))
        for invalid in [[edit, edit], [{**edit, 'Controls label': '9'}], [{**edit, 'Logic ID': '8'}], [{**edit, 'Logic name': '7'}],
                        [{**edit, 'Patch parameter': 'performance.macro.7'}], [{**edit, 'Reopened slider': '1241'}]]:
            with self.assertRaises(ValueError):
                list(combine([row], [('source', invalid)]))
        with self.assertRaises(ValueError):
            list(combine([{**row, 'Observation': 'Patch only', 'Controls slider': ''}], []))
