import json
from pathlib import Path
import runpy
import tempfile
import unittest

audit = runpy.run_path(str(Path(__file__).with_name('check-alchemy-conditional.py')))


class ConditionalBindings(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.files = [Path(folder.name) / (name + '.acp') for name in ('initial', 'reopened')]
        params = {'effects.2.1.enabled': True}
        rows = ['<effects>', 'NumEffects = 1', 'EffectRack = 1', 'EffectSlot = 0', 'EffectType = 1']
        for rack in range(5):
            rows.extend(f'Slt{i}On = {int(rack == 1 and i == 1)}' for i in range(1, 6))
        rows.extend(['<modulators>', 'SeqNum = 1'])
        for n in (1, 7):
            rows.extend(['<seq>', f'SeqNStep = {n}'])
            for key, suffix in audit['SEQ'].items():
                vector = suffix.startswith('steps.')
                rows.append(key + ' = ' + ('0 ' * (n if vector else 1)).strip())
                if n == 1:
                    params['sequencer.1.' + suffix] = [False if key == 'Tie' else 0] if vector else 0
        for letter in 'abcd':
            root = f'source.{letter}.'
            rows.append('<source>')
            rows.extend(f'S{x}EfxRot = 0' for x in 'ABCD')
            params[root+'send_destination'] = 0
            rows.extend(['ZnNum = 1', 'GpNum = 1', 'GpName = Group', 'GpTrig = 1', 'GpFadTim = 0.000',
                         'GpPoly = 0', 'StNum = 1', 'StType = 0', 'StLgcOp = 0', '<zone>',
                         'ZnFile = ' + ('Tone.wav' if letter == 'a' else '')])
            if letter == 'a':
                for key, value in dict(name='Group', trigger=1, fade_seconds=0, polyphony=0).items():
                    params[root+'group.1.'+key] = value
            for key, suffix in audit['ZONE'].items():
                rows.append(key + ' = 0')
                if letter == 'a':
                    params[root+'zone.1.'+suffix] = False if key == 'ZnLoopXE' else 0
        self.params, self.rows = params, rows

    def run_pair(self):
        for path in self.files:
            header = ['', '<alchemypreset>', 'Version = 166', 'Product = Alchemy',
                      'Name = '+path.stem, 'Attribs = ']
            data = '\r\n'.join(header+self.rows+['']).encode()
            data += b' ' * (-len(data) % 4)
            path.write_bytes(data)
            digest = audit['pair']['native_copy_bytes'](data, allow_empty_tags=True)[2]
            state = dict(state='A', verified=True, verify_source='native_alchemy_save_copy',
                         parameters=self.params, sound_fingerprint=digest, routes=[],
                         project_ref=path.stem, instrument_ref=path.stem, target_ref=path.stem)
            path.with_suffix('.json').write_text(json.dumps(state))
        return audit['audit'](*self.files)

    def test_occurrences(self):
        self.assertEqual(audit['inventory'](), 42)
        self.assertEqual(self.run_pair(), {'effects.direct': 1, 'effects.empty': 24,
            'seq.direct': 10, 'seq.tail': 10, 'source.direct': 8, 'source.mirror': 12,
            'source.empty': 12, 'zone.direct': 18, 'zone.empty': 54})

    def test_shadow_bindings(self):
        for key in ['effects.1.1.enabled', 'effects.2.5.enabled', 'effects.1.1.type_5.FilType', 'source.b.group.1.name', 'source.d.zone.1.volume',
                    'sequencer.2.steps.values', 'source.a.zone.2.pan']:
            with self.subTest(key=key):
                self.params[key] = 0
                with self.assertRaisesRegex(ValueError, 'binding'):
                    self.run_pair()
                del self.params[key]

    def test_wire_types_and_routing(self):
        for key, value in [('effects.2.1.enabled', 1), ('source.a.zone.1.loop_crossfade', 0),
                           ('sequencer.1.steps.ties', [0]), ('source.a.zone.1.fade_top', 3)]:
            with self.subTest(key=key):
                old, self.params[key] = self.params[key], value
                with self.assertRaisesRegex(ValueError, 'Mismatch'):
                    self.run_pair()
                self.params[key] = old

    def test_mirror_divergence(self):
        self.rows[self.rows.index('SDEfxRot = 0')] = 'SDEfxRot = 2'
        with self.assertRaisesRegex(ValueError, 'Divergent send'):
            self.run_pair()

    def test_duplicate(self):
        self.rows.append('ZnGroup = 0')
        with self.assertRaisesRegex(ValueError, 'repeated ZnGroup'):
            self.run_pair()
