"""Full-file comparison for initial and reopened Alchemy factory exports."""
from pathlib import Path
from tempfile import TemporaryDirectory
import hashlib
import runpy
import unittest


check = runpy.run_path(str(Path(__file__).with_name('check-alchemy-factory-pair.py')))['check_native_bytes']
audit = runpy.run_path(str(Path(__file__).with_name('check-alchemy-coverage.py')))['check_native_archive']


def export(name, tags='4017,5117', *, author='Original', source='Layer', opaque='0.10'):
    lines = ['', '<alchemypreset>', 'Version = 166', 'Name = ' + name, 'Product = Alchemy',
             'Author = ' + author, 'Attribs = ' + tags, '<source>', 'Name = ' + source,
             'Opaque = ' + opaque, '<extensions>', '']
    data = '\r\n'.join(lines).encode()
    return data + b' ' * (-len(data) % 4)


class NativeArchive(unittest.TestCase):
    def test_header_identity_and_only_the_observed_index_suffix(self):
        for length in range(1, 5):
            check(export('x' * length), export('after', '4017,5117,1'))
        check(export('before'), export('after'))
        check(export('before', ''), export('after', '1'))
        for changed in [export('before'), export(' '), export('after', '5117,4017'),
                        export('after', '1,4017,5117'), export('after', '4017,5117,1,1'),
                        export('after', '4017,5117,30000,30026'), export('after', author='Other'),
                        export('after', source='Other'), export('after', opaque='0.1'),
                        export('after\r\nName = duplicate'), export('after\r\nAttribs = '),
                        export('after') + b'    ', export('after') + b' ', export('after').replace(b'\r\n', b'\n')]:
            with self.subTest(changed=changed), self.assertRaises(ValueError):
                check(export('before'), changed)

    def test_archive_uses_both_recorded_digests_in_capture_order(self):
        first, second = export('before'), export('after', '4017,5117,1')
        hashes = [hashlib.sha256(data).hexdigest() for data in [first, second]]
        with TemporaryDirectory() as tmp:
            folder = Path(tmp)
            (folder / 'z.acp').write_bytes(first)
            path = folder / 'a.acp'
            path.write_bytes(second)
            records = {'Test': {'native_exports': hashes}}
            audit(records, folder)
            with self.assertRaisesRegex(ValueError, 'browser tag'):
                audit({'Test': {'native_exports': hashes[::-1]}}, folder)
            path.write_bytes(export('different', '4017,5117,1'))
            with self.assertRaisesRegex(ValueError, 'Missing native export for Test'):
                audit(records, folder)
