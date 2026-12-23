from copy import deepcopy
from pathlib import Path
import runpy
import unittest

wheel = runpy.run_path(str(Path(__file__).with_name('check-alchemy-wheel.py')))


class AlchemyWheel(unittest.TestCase):
    def test_saved_index_agrees_with_exposed_choices(self):
        key = wheel['TARGET']
        for size, i in [(n, k) for n in (8, 16) for k in range(n)]:
            params = {f'performance.macro.{n}': 0 for n in range(1, 9)}
            params[key] = i
            state = dict(parameters=params, read_only_performance={'PerModWl': str(i)},
                         choices={key: list(range(size))}, units={key: 'native_index'})
            wheel['target'](state, i, size)
            for group, field, value in [('parameters', key, bool(i)),
                                        ('parameters', 'performance.macro.1', 0.25),
                                        ('read_only_performance', 'PerModWl', '0' + str(i)),
                                        ('units', key, 'normalized'), ('choices', key, list(range(9)))]:
                wrong = deepcopy(state)
                wrong[group][field] = value
                with self.assertRaises(ValueError):
                    wheel['target'](wrong, i, size)

    def test_polarity_is_a_boolean_on_the_macro_one_route(self):
        key, target = wheel['POLARITY'], wheel['TARGET']
        params = {f'performance.macro.{n}': 0 for n in range(1, 9)}
        params[target] = 0
        for flag in (False, True):
            state = dict(parameters={**params, key: flag}, read_only_performance={'PerModWl': '0'},
                         choices={target: list(range(16)) + [17]}, units={key: 'bool', target: 'native_index'},
                         route_destinations=[], read_only_midi_extensions={'MIDICtrlBipolar': str(int(flag))})
            wheel['check_polarity'](state, flag)
            for group, field, value in [('parameters', key, int(flag)), ('units', key, 'normalized'),
                                        ('choices', key, []), ('parameters', target, 1),
                                        ('read_only_midi_extensions', 'MIDICtrlBipolar', str(int(not flag)))]:
                wrong = deepcopy(state)
                wrong[group][field] = value
                with self.assertRaises(ValueError):
                    wheel['check_polarity'](wrong, flag)
            with self.assertRaises(ValueError):
                wheel['check_polarity'](dict(state, route_destinations=[key]), flag)

    def test_native_17_is_not_a_contiguous_menu(self):
        key = wheel['TARGET']
        params = {f'performance.macro.{n}': 0 for n in range(1, 9)}
        params[key] = 17
        state = dict(parameters=params, read_only_performance={'PerModWl': '17'},
                     choices={key: list(range(16)) + [17]}, units={key: 'native_index'})
        wheel['target'](state, 17, 17)
        for menu in (list(range(17)), list(range(18)), list(range(16)) + [17, 18]):
            with self.assertRaises(ValueError):
                wheel['target'](dict(state, choices={key: menu}), 17, 17)

    def test_unknown_index_cannot_be_authorized_by_its_own_header(self):
        key = wheel['TARGET']
        for size, i in [(8, 8), (16, 16), (16, -1), (17, 16)]:
            params = {f'performance.macro.{n}': 0 for n in range(1, 9)}
            params[key] = i
            state = dict(parameters=params, read_only_performance={'PerModWl': str(i)},
                         choices={key: list(range(size))}, units={key: 'native_index'})
            with self.assertRaises(ValueError):
                wheel['target'](state, i, size)
