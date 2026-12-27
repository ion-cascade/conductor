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

    def test_targeted_preflight_reopens_media_and_does_not_qualify_the_bank(self):
        target = next(iter(self.media))
        (self.settings / 'Other.acp').write_bytes(b'unrelated')
        def check():
            return audit(self.home, self.home / 'bundled', self.revisions, self.media, target_revision=target)

        report = check()
        self.assertEqual(report['scope'], 'single_revision')
        self.assertEqual(report['verified_revision'], target)
        self.assertEqual(report['verified_media'], self.media[target])
        self.assertEqual(report['verified_references'], 3)
        self.assertTrue(self.check()['errors'])
        self.wave.write_bytes(b'wrong')
        self.assertIn('media mismatch', check()['errors'].values())
        self.wave.unlink()
        self.assertNotIn('verified_revision', check())
        self.preset.unlink()
        self.assertEqual(check()['errors']['missing_presets'], 1)

    def test_targeted_preflight_rejects_unknown_ambiguous_or_changed_preset(self):
        target = next(iter(self.media))
        for revision, table in [('', self.revisions), ('0'*64, self.revisions),
                                (target, {**self.revisions, 'b'*64: target})]:
            result = audit(self.home, self.home / 'bundled', table, self.media, target_revision=revision)
            self.assertIn('target', result['errors'])
        self.preset.write_bytes(b'wrong')
        result = audit(self.home, self.home / 'bundled', self.revisions, self.media, target_revision=target)
        self.assertIn('unrecognized preset revision', result['errors'].values())
        self.assertNotIn('verified_media', result)

    def test_ordered_full_paths_and_empty_zones(self):
        token, old = module['PREFIXES']
        layout = module['layout_digest']
        header = '<source>\nSFile = \nZnNum = 0\n'
        first = f'<source>\nSFile = {module["MAP"]}Old.exs\nZnNum = 2\n'
        zone = '<zone>\nZnFile = '
        left, right = zone + token + 'A/Hit.wav\n', zone + token + 'B/Hit.wav\n'
        data = first + left + right + header * 3
        expected = layout(data.encode())
        self.assertEqual(expected, layout(data.replace(token, old).replace('\n', '\r\n').encode()))
        for other in (first + right + left + header * 3, data.replace('A/', 'B/'),
                      data.replace('Old.exs', 'New.exs'), header + first + left + right + header * 2,
                      first + zone + '\n' + right + header * 3):
            self.assertNotEqual(expected, layout(other.encode()))
        for extra in ('<other>', ' znnum=0', ' sfile=other.wav', ' ZnFile=other.wav'):
            with self.subTest(extra=extra), self.assertRaises(ValueError):
                layout((first + extra + '\n' + left + right + header * 3).encode())
        for bad in (data + header, data.replace('ZnNum = 2', 'ZnNum = 1'), data.replace('B/', '../'),
                    data.replace('ZnNum = 2', 'ZnNum = 2\nZnNum = 2'), data.replace('<zone>', '<other>')):
            with self.assertRaises(ValueError):
                layout(bad.encode())

    def test_only_publish_layouts_after_complete_media_verification(self):
        source = '<source>\nSFile = \nZnNum = 0\n'
        data = (source * 3 + '<source>\nSFile = \nZnNum = 1\n<zone>\nZnFile = '
                + module['PREFIXES'][0] + 'Wave.wav\n').encode()
        self.preset.write_bytes(data)
        revisions = {digest(b'factory/Pad/Test.acp'): digest(data)}
        hashes = {digest(data): digest(digest(b'first').encode())}
        args = (self.home, self.home / 'bundled', revisions, hashes)
        self.assertNotIn('layouts', audit(*args))
        self.assertEqual(audit(*args, include_layouts=True)['layouts'],
                         {digest(data): module['layout_digest'](data)})
        self.wave.write_bytes(b'changed')
        self.assertNotIn('layouts', audit(*args, include_layouts=True))
