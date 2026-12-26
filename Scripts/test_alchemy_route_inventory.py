from copy import deepcopy
from pathlib import Path
import runpy
import unittest


audit = runpy.run_path(str(Path(__file__).with_name('check-alchemy-route-inventory.py')))
inspect = audit['inspect']


class RouteInventory(unittest.TestCase):
    def setUp(self):
        self.data = b"""<source>
<source>
SAdEP5 = 0.1250 0.0000 2
  Type = 1
  Id = 0
  ModMap = 1
  Depth = 0.7500 0.0000 1
    Type = 2
    Id = 0
    ModMap = 2
    Depth = 0.5000
  Type = 1
  Id = 1
  ModMap = 0
  Depth = 0.0000
<lfo>
<ahdsr>
"""
        name = 'source.b.additive.effect.2.parameter.1'
        nested = dict(source='envelope.1', destination='depth', depth=.5, mod_map=2, depth_unit='normalized')
        self.state = dict(parameters={name: .125}, route_sources=['lfo.1', 'envelope.1'], routes=[
            dict(source='lfo.1', destination=name, depth=.75, mod_map=1, depth_unit='normalized', depth_routes=[nested]),
            dict(source='native.1.1', destination=name, depth=0, mod_map=0, depth_unit='normalized')])

    def test_nested_and_unavailable_sources(self):
        keys, routed, nested, changed = inspect(self.data, self.state)
        self.assertEqual(changed, [])
        self.assertEqual(keys, {('source', 'SAdEP5'): 1})
        self.assertEqual(routed, {('source', 'SAdEP5'): 2})
        self.assertEqual(nested, 1)
        for change in (dict(source='lfo.2'), dict(depth=True), dict(destination='depth'), dict(mod_map=3)):
            mutated = deepcopy(self.state)
            mutated['routes'][1].update(change)
            self.assertTrue(inspect(self.data, mutated)[-1])
        self.state['routes'].reverse()
        self.assertTrue(inspect(self.data, self.state)[-1])

    def test_malformed_nested_routes_and_invented_source(self):
        for before, after in [(b'    ModMap', b'  ModMap'), (b'SAdEP5', b'Unknown'), (b'0.1250', b'0.1251'),
                              (b'0.0000 2', b'0.0000 1'), (b'0.0000 1', b'0.0000 2')]:
            with self.subTest(before=before), self.assertRaises(ValueError):
                inspect(self.data.replace(before, after), self.state)
        self.state['route_sources'].append('lfo.2')
        with self.assertRaisesRegex(ValueError, 'Source modules'):
            inspect(self.data, self.state)

    def test_bank_and_rack_offsets(self):
        resolve = audit['destination']
        self.assertEqual(resolve('arp', 1, 'ArpMode', 1, []), 'arp.global.mode')
        self.assertEqual(resolve('arp', 1, 'ArpMode', 5, []), 'arp.d.mode')
        self.assertEqual(resolve('effects', 1, 'FilMix', 1, [4, 15, 3]), 'effects.5.16.type_3.FilMix')
        self.assertEqual(resolve('filters', 1, 'F2FxMix', 1, []), 'filter.2.mix')
        with self.assertRaises(ValueError):
            resolve('effects', 1, 'FilMix', 1, [4, 16, 3])

    def test_destination_and_child_mismatches_identify_the_affected_control(self):
        name = 'source.b.additive.effect.2.parameter.1'
        self.state['routes'][0]['depth_routes'][0]['mod_map'] = 0
        self.assertEqual(inspect(self.data, self.state)[-1], [name])
        self.state['routes'][0]['destination'] = 'source.a.level'
        self.assertEqual(inspect(self.data, self.state)[-1], ['source.a.level', name])

    def test_published_totals_preserve_the_historical_discrepancy(self):
        import json
        coverage = audit['coverage']
        path = coverage['DOCS'] / 'alchemy-route-inventory.json'
        report = json.loads(path.read_text(), object_pairs_hook=coverage['unique_fields'])
        for key, pairs, parents, nested, fields in [('factory_1_18', 394, 13540, 1552, 662),
                                                      ('diagnostic_1_19', 7, 245, 34, 651)]:
            row = report[key]
            sections = row['by_section'].values()
            self.assertEqual((row['pairs'], row['parents'], row['nested']), (pairs, parents, nested))
            self.assertEqual(row['native_keys'], fields)
            self.assertEqual(row['baseline_missing'], 0)
            self.assertEqual(len(row['additional_rows']), fields - 636)
            for count in ('native_keys', 'routed_keys', 'parents'):
                self.assertEqual(row[count], sum(s[count] for s in sections))
        self.assertEqual(report['factory_1_18']['ordered_route_mismatches'],
                         {'Scrapyard Bass': ['source.c.filter.2.cutoff']})
        self.assertEqual(report['diagnostic_1_19']['ordered_route_mismatches'], {})
