from copy import deepcopy
from pathlib import Path
import runpy
import unittest

wheel = runpy.run_path(str(Path(__file__).with_name('check-alchemy-wheel.py')))


class AlchemyWheel(unittest.TestCase):
    def test_saved_index_agrees_with_exposed_choices(self):
        key = wheel['TARGET']
        for i in range(8):
            params = {f'performance.macro.{n}': 0 for n in range(1, 9)}
            params[key] = i
            state = dict(parameters=params, read_only_performance={'PerModWl': str(i)},
                         choices={key: list(range(8))}, units={key: 'native_index'})
            wheel['target'](state, i)
            for group, field, value in [('parameters', key, bool(i)),
                                        ('parameters', 'performance.macro.1', 0.25),
                                        ('read_only_performance', 'PerModWl', '0' + str(i)),
                                        ('units', key, 'normalized'), ('choices', key, list(range(9)))]:
                wrong = deepcopy(state)
                wrong[group][field] = value
                with self.assertRaises(ValueError):
                    wheel['target'](wrong, i)
