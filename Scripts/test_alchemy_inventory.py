"""Check the published comparison only. Native editing requires separate evidence."""
import csv
import json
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

    def test_reopened_controls_by_logic_id(self):
        guide = Path(__file__).resolve().parents[1] / 'docs/conductor'

        def table(name):
            with (guide / f'alchemy-{name}.csv').open(encoding='utf-8', newline='') as f:
                rows = list(csv.DictReader(f))
            self.assertEqual(len(rows), len({int(r['Logic ID']) for r in rows}))
            return {int(r['Logic ID']): r for r in rows}

        inventory = table('automation')
        matched = {i for i, row in inventory.items() if row['Observation'] == 'Matching value'}
        for name, total, added in [('source', 50, 44), ('engine', 52, 48), ('arp', 36, 36), ('analysis', 48, 48),
                                   ('symmetry', 4, 4)]:
            rows = table(name + '-readback')
            self.assertEqual(len(rows), total)
            self.assertEqual(len(rows.keys() - matched), added)
            self.assertEqual(len({r['Controls label'] for r in rows.values()}), total)
            for i, row in rows.items():
                with self.subTest(table=name, native_id=i):
                    parameter = inventory[i]['Candidate patch parameter']
                    self.assertEqual(row['Patch parameter'], parameter)
                    label = inventory[i]['Logic name']
                    self.assertEqual(row['Logic name'], label)
                    # Filter labels omit the source in the automation list.
                    if label.startswith('Filt '):
                        label = 'Filter ' + label[5:] + ' ' + parameter.split('.')[1].upper()
                    elif label.startswith('Vol '):
                        label = 'Volume ' + label[4:]
                    label = label.replace('Noise HiPass', 'Noise Low Cut').replace('Noise LoPass', 'Noise High Cut')
                    label = label.replace('RandTime', 'Random Time').replace('RandPan', 'Random Pan')
                    label = label.replace('Ana KTrack', 'Ana Key Track').replace('Ana Centre', 'Ana Center')
                    label = label.replace('Synth Centre', 'Synth Center').replace('Synth Select', 'Synth Vowel')
                    self.assertEqual(row['Controls label'], label)
                    tick = int(row['Reopened slider'])
                    self.assertIn(tick, range(10001))
                    self.assertEqual(Decimal(row['Edited value']) * 10000, tick)
            matched.update(rows)

        self.assertEqual(matched, set(inventory))
        summary = f'{len(matched)} slider matches'
        self.assertIn(summary, (guide / 'alchemy-qualification.md').read_text(encoding='utf-8'))

    def test_native_sections_distinguish_row_counts_from_control_counts(self):
        guide = Path(__file__).resolve().parents[1] / 'docs/conductor'
        with (guide / 'alchemy-section-coverage.csv').open(encoding='utf-8', newline='') as f:
            rows = list(csv.DictReader(f))
        keys = [(row['Section'], row['Native key']) for row in rows]
        self.assertEqual(keys, sorted(set(keys)))
        classifications = Counter()
        direct = other = 0
        for row in rows:
            bound = int(row['Rows with direct parameter'])
            rest = int(row['Other rows'])
            kind = row['Binding review']
            self.assertGreaterEqual(min(bound, rest), 0)
            self.assertGreater(bound + rest, 0)
            if bound:
                self.assertEqual(kind, 'Varies by occurrence' if rest else 'Direct')
            else:
                self.assertIn(kind, {'Metadata', 'Structure', 'File reference', 'Review', 'Empty slot',
                                     'Step count', 'Curve header', 'Filter version', 'Voice limit dependency',
                                     'Browser metadata', 'Effect layout', 'Group start rule', 'Snapshot update',
                                     'Legacy effect slot', 'Zone boundary', 'Marker header', 'Effect payload',
                                     'Legacy playback flag'})
                if kind == 'Empty slot':
                    self.assertEqual(row['Section'], 'effects')
                    self.assertRegex(row['Native key'], r'^Slt([5-9]|1[0-6])On$')
                    self.assertEqual(rest, 40)
            classifications[kind] += 1
            direct += bound
            other += rest
        for kind, expected in [
            ('Effect payload', {'ExtraData'}),
            ('Legacy playback flag', {'LegSpGai', 'LegBtRed', 'LegPorta', 'LegClip', 'LegSpVol',
                                      'LegArpSu', 'LegAdGai', 'LegGrFB', 'LegEfAmp', 'LegArpKl',
                                      'LegV1Arp', 'LegMorph', 'LegPchMr', 'LegLfoRG', 'LegLfRGS'}),
            ('Legacy effect slot', {f'LegacyMap{i}' for i in range(1, 23)}),
            ('Zone boundary', {'ZnSmpOff', 'ZnSmpEnd', 'ZnLoopS', 'ZnLoopE'}),
            ('Marker header', {'ZnSlceMk', 'ZnWarpMk'}),
            ('Filter version', {'F1Ver', 'F2Ver', 'SF1Ver', 'SF2Ver', 'SF3Ver', 'DelF1Ver', 'DelF2Ver'}),
            ('Browser metadata', {'Attribs', 'Browse1', 'Browse2', 'SrchAttr', 'SrchCols', 'SrchText'}),
            ('Group start rule', {'StNum', 'StType', 'StLgcOp'}),
            ('Effect layout', {'LegacySpectralFX', 'NewAdditiveEffects'}),
            ('Step count', {'arpNumSteps', 'SeqNStep'}),
            ('Curve header', {'MsegEnv', 'MmpMap'}),
            ('Voice limit dependency', {'NmViPho3', 'NmViPho4', 'NmViPad1', 'NmViPad2'}),
        ]:
            self.assertEqual({r['Native key'] for r in rows if r['Binding review'] == kind}, expected)
        self.assertEqual({(r['Section'], r['Native key']) for r in rows
                          if r['Binding review'] == 'Snapshot update'},
                         {('alchemypreset', 'SnapUpd'), ('perform', 'SnapUpd')})
        self.assertEqual(classifications['Empty slot'], 12)
        report = (guide / 'alchemy-qualification.md').read_text(encoding='utf-8')
        self.assertIn(f'{len(keys)} distinct section and key pairs', report)
        self.assertIn(f"{classifications['Direct']} had a direct parameter", report)
        self.assertIn(f"{classifications['Varies by occurrence']} varied by occurrence", report)
        self.assertIn(f"{sum(1 for row in rows if row['Rows with direct parameter'] == '0')} had no direct binding", report)
        self.assertIn(f'{direct + other:,} top-level rows', report)
        self.assertIn(f'{direct:,} start a parameter binding', report)
        self.assertIn(f"{classifications['Review']} need individual review", report)

    def test_factory_summaries_match_reopened_presets(self):
        guide = Path(__file__).resolve().parents[1] / 'docs/conductor'
        report = (guide / 'alchemy-qualification.md').read_text(encoding='utf-8')
        compatibility = (guide / 'compatibility.md').read_text(encoding='utf-8')
        table = (guide / 'alchemy-reopened.md').read_text(encoding='utf-8')
        names = [row.split('**')[1].split('](')[0].lstrip('[')
                 for row in table.splitlines() if row.startswith('| **')]
        self.assertEqual(len(names), len(set(names)))
        self.assertIn('Analog Glide Lead', names)
        fingerprints = len(names)
        self.assertIn(f'covers {len(names)} presets opened', report)
        self.assertIn(f'For {fingerprints} of them Conductor checks the full sound fingerprint', report)
        self.assertIn(f'rendered {len(names)} presets', compatibility)
        self.assertIn(f'Conductor checks {fingerprints} of those', compatibility)

    def test_factory_section_bindings_include_every_additional_route_inventory_key(self):
        guide = Path(__file__).resolve().parents[1] / 'docs/conductor'
        with (guide / 'alchemy-section-coverage.csv').open(newline='') as f:
            baseline = {(r['Section'], r['Native key']) for r in csv.DictReader(f)}
        with (guide / 'alchemy-factory-bindings.csv').open(newline='') as f:
            rows = list(csv.reader(f))
        self.assertEqual(rows[0], ['Section', 'Native key', 'Factory direct', 'Factory other',
                                   'Diagnostic direct', 'Diagnostic other'])
        counts = {(s, k): (int(a), int(b), int(c), int(d)) for s, k, a, b, c, d in rows[1:]}
        self.assertEqual(len(counts), len(rows) - 1)
        self.assertTrue(baseline <= counts.keys())
        self.assertTrue(all(min(values) >= 0 and sum(values) > 0 for values in counts.values()))
        routes = json.loads((guide / 'alchemy-route-inventory.json').read_text())
        additional = {s + '.' + k: sum(counts[s, k][:2]) for s, k in counts.keys() - baseline}
        self.assertEqual(additional, routes['factory_1_18']['additional_rows'])
        self.assertEqual(tuple(map(sum, zip(*counts.values()))), (559148, 255959, 10207, 4806))
        self.assertEqual(counts['effects', 'FilType'][:2], (75, 4))
        self.assertEqual(counts['effects', 'Slt5On'][:2], (119, 1851))
        for slot in range(1, 17):
            a, b, c, d = counts['effects', f'Slt{slot}On']
            self.assertEqual((a + b, c + d), (394 * 5, 7 * 5))
