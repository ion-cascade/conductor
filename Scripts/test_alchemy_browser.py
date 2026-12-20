import hashlib
import runpy
import sqlite3
import tempfile
import unittest
from contextlib import closing
from pathlib import Path


audit = runpy.run_path(str(Path(__file__).with_name('check-alchemy-browser.py')))['audit']


class BrowserAudit(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.home = Path(scratch.name).resolve()
        self.factory = self.home / 'Music/Logic Pro Library.bundle/Plug-In Settings/Alchemy'
        self.index = self.home / 'Music/Audio Music Apps/Plug-In Settings/Alchemy/Alchemy_Preset_Ratings_And_Tags.db'
        self.index.parent.mkdir(parents=True)
        self.revisions = ''
        with closing(sqlite3.connect(self.index)) as db:
            db.execute('CREATE TABLE items (item_name TEXT, storage_path TEXT, enabled INT)')
            for category in ('Keys', 'Pads'):
                relative = category + '/Example.acp'
                path = self.factory / relative
                path.parent.mkdir(parents=True)
                data = ('Version = 166\r\n' + category).encode()
                path.write_bytes(data)
                location = hashlib.sha256(('factory/' + relative).encode()).hexdigest()
                self.revisions += f'"{location}": "{hashlib.sha256(data).hexdigest()}",\n'
                db.execute('INSERT INTO items VALUES (?, ?, 1)', ('Example', str(path)))
            db.commit()

    def test_duplicate_titles_stay_distinct(self):
        before = self.index.read_bytes()
        result = audit(self.home, self.revisions)
        self.assertEqual(result['errors'], {})
        self.assertEqual(result['duplicate_titles'], 1)
        self.assertEqual(result['indexed_paths'], 2)
        self.assertEqual(self.index.read_bytes(), before)

    def test_changed_missing_and_unindexed(self):
        (self.factory / 'Keys/Example.acp').write_bytes(b'Version = 162\n')
        (self.factory / 'Pads/Example.acp').rename(self.factory / 'Pads/Another.acp')
        result = audit(self.home, self.revisions)
        self.assertEqual(result['errors'], {'unrecognized_revision': 1, 'invalid_or_missing_file': 1,
                                            'unindexed_files': 1})

    def test_index_repetition_disabled_and_title_change(self):
        with closing(sqlite3.connect(self.index)) as db:
            db.execute("INSERT INTO items SELECT 'Other', storage_path, 0 FROM items LIMIT 1")
            db.commit()
        result = audit(self.home, self.revisions)
        self.assertEqual(result['errors'], {'duplicate_paths': 1, 'disabled': 1, 'title_mismatch': 1})
