"""Regression checks for the isolated native pan test."""
from copy import deepcopy
from pathlib import Path
import runpy
import unittest

audit = runpy.run_path(str(Path(__file__).with_name('check-alchemy-native-pan.py')))


class NativePan(unittest.TestCase):
    def test_route_isolation(self):
        base = dict(parameters={'phase': 0}, samples=[], source_digests={}, read_only_pairs={},
                    route_sources=['native.5.0', 'native.5.11'],
                    routes=[dict(destination='master.amplitude', source='native.5.0', depth=.75)])
        patch = deepcopy(base)
        patch['routes'].append(dict(destination='source.a.pan', source='native.5.0', depth=1,
                                    depth_unit='normalized', mod_map=0))
        check = audit['check_route']
        check(base, patch, 0)
        check(base, base, None)
        for invalid in [base, dict(patch, parameters={'phase': False}), dict(patch, read_only_pairs={'a': 1}),
                        dict(patch, routes=patch['routes'][1:]), dict(patch, routes=patch['routes'] * 2)]:
            with self.assertRaises(ValueError):
                check(base, invalid, 0)
        with self.assertRaises(ValueError):
            check(base, patch, 11)
        patch['routes'][1]['depth'] = True
        with self.assertRaises(ValueError):
            check(base, patch, 0)

    def test_hard_pan_and_variable_pan_are_distinct(self):
        check = audit['check_balance']
        silent, full = [0]*8, [1.4125]*8
        left, right = [0, .7]*4, [1.4125, 1.22]*4
        check(silent, full, 0)
        check(left, right, 11)
        for args in [(silent, full, 11), (left, right, 0), (silent, silent, 0), (full, silent, 0),
                     (left, full, 11), (left[:-1], right, 11), ([1]*8, [1]*8, 11)]:
            with self.assertRaises(ValueError):
                check(*args)
