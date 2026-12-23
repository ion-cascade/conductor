import hashlib
from pathlib import Path
import runpy
from tempfile import TemporaryDirectory
import unittest


verify = runpy.run_path(str(Path(__file__).with_name('check-alchemy-candidate.py')))['verify']


class CandidateTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.pid, self.exe, self.build = (Path(temp.name) / name for name in ['bridge.pid', 'live copy', 'build'])
        self.pid.write_text('22\n')
        self.exe.write_bytes(b'candidate')
        self.build.write_bytes(b'candidate')
        info = self.exe.stat()
        self.mapping = f'ftxt\nD{info.st_dev:#x}\ni{info.st_ino}\nn{self.exe}\n'
        self.children = iter(['33', '33'])

    def run_command(self, *args):
        if args[0].endswith('pgrep'):
            self.assertEqual(args[1:], ('-P', '22'))
            return next(self.children)
        self.assertTrue(args[0].endswith('lsof'))
        return 'p' + args[3] + '\n' + self.mapping

    def check(self):
        return verify(self.pid, self.exe, self.build, self.run_command)

    def test_running_copy(self):
        self.assertEqual(self.check(), dict(bridge_pid=22, server_pid=33,
                                            sha256=hashlib.sha256(b'candidate').hexdigest()))

    def test_wrong_version(self):
        self.build.write_bytes(b'next')
        with self.assertRaisesRegex(ValueError, 'candidate build'):
            self.check()

    def test_replaced_file_at_same_path(self):
        self.build.replace(self.exe)
        with self.assertRaisesRegex(ValueError, 'staged executable'):
            self.check()

    def test_wrong_mapping_even_when_later_records_match(self):
        self.mapping = self.mapping.replace('ftxt\nD', 'ftxt\nD1\nD') + self.mapping
        with self.assertRaises(ValueError):
            self.check()

    def test_missing_multiple_and_restarted_children(self):
        for children in [[''], ['33\n34'], ['33', '34']]:
            self.children = iter(children)
            with self.assertRaises(ValueError):
                self.check()

    def test_archived_build_after_removing_scratch(self):
        expected = hashlib.sha256(self.build.read_bytes()).hexdigest()
        self.build.unlink()
        result = verify(self.pid, self.exe, run=self.run_command, archived_sha256=expected)
        self.assertEqual(result, dict(bridge_pid=22, server_pid=33, sha256=expected))

    def test_requires_one_independent_reference(self):
        digest = hashlib.sha256(self.exe.read_bytes()).hexdigest()
        for candidate, archived in [(None, None), (None, digest[:-1]), (None, 'z' * 64),
                                    (self.build, digest), (self.exe, None), (None, '0' * 64)]:
            self.children = iter(['33', '33'])
            with self.assertRaises(ValueError):
                verify(self.pid, self.exe, candidate, self.run_command, archived_sha256=archived)

    def test_archived_digest_still_rechecks_child(self):
        self.children = iter(['33', '34'])
        with self.assertRaisesRegex(ValueError, 'changed during verification'):
            verify(self.pid, self.exe, run=self.run_command,
                   archived_sha256=hashlib.sha256(self.build.read_bytes()).hexdigest())
