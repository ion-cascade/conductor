from pathlib import Path
import runpy
from tempfile import TemporaryDirectory
import unittest

module = runpy.run_path(str(Path(__file__).with_name('check-alchemy-media.py')))
digest, audit = module['digest'], module['audit']


class FactoryMediaTests(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name).resolve()
        self.settings = self.home / 'Plug-In Settings/Alchemy/Pad'
        self.settings.mkdir(parents=True)
        self.samples = self.home / 'Samples/Alchemy Samples'
        self.samples.mkdir(parents=True)
        self.wave = self.samples / 'Wave.wav'
        self.wave.write_bytes(b'first')
        (self.samples / 'Tone.aaz').write_bytes(b'second')
        self.preset = self.settings / 'Test.acp'
        token, old = module['PREFIXES']
        data = (f'SFile = {token}Wave.wav\nZnFile = {old}Wave.wav\nZnFile = {token}Tone.aaz').encode()
        self.preset.write_bytes(data)
        self.revisions = {digest(b'factory/Pad/Test.acp'): digest(data)}
        self.media = {digest(data): digest('\n'.join(map(digest, [b'first', b'first', b'second'])).encode())}

    def check(self):
        return audit(self.home, self.home / 'bundled', self.revisions, self.media)

    def test_repeated_paths_and_changed_contents(self):
        report = self.check()
        self.assertEqual((report['verified_references'], report['files'], report['errors']), (3, 2, {}))
        self.wave.write_bytes(b'other')
        self.assertIn('media mismatch', self.check()['errors'].values())

    def test_missing_or_indirect_media(self):
        self.wave.unlink()
        self.assertTrue(self.check()['errors'])
        self.wave.symlink_to(self.samples / 'Tone.aaz')
        self.assertIn('missing, indirect or oversized file', self.check()['errors'].values())

    def test_preset_drift_and_missing_revision(self):
        self.preset.write_bytes(b'changed')
        self.assertIn('unrecognized preset revision', self.check()['errors'].values())
        self.preset.unlink()
        self.assertEqual(self.check()['errors']['missing_presets'], 1)
