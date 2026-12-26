"""Keep the second measurements separate from the qualification ledger."""
from pathlib import Path
import runpy
import unittest

scripts = Path(__file__).parent
coverage = runpy.run_path(str(scripts / 'check-alchemy-coverage.py'))
series = runpy.run_path(str(scripts / 'check-alchemy-render-series.py'))
archive = coverage['DOCS'] / 'alchemy-historical-diagnostics.jsonl'


class HistoricalDiagnostics(unittest.TestCase):
    def test_recompute_each_reopen_and_uninterrupted_comparison(self):
        raw = archive.read_bytes().replace(b'\r\n', b'\n')
        inventory = runpy.run_path(str(scripts / 'check-alchemy-field-inventory.py'))
        with self.assertRaisesRegex(ValueError, 'Diagnostic cannot replace'):
            coverage['load_records'](raw.decode())
        originals = coverage['load_records'](coverage['HISTORICAL_AUDIO'].read_text())
        reasons = coverage['historical_failures']({})
        rows = inventory['historical_diagnostics']().values()
        self.assertCountEqual([r['preset'] for r in rows], list(originals))
        carried = coverage['load_records'](coverage['CARRIED'].read_text())
        expected = {name: (r['revision'], r['sound'], r['outcome'], False) for name, r in carried.items()}
        measurements = {}
        receipts = set()
        for row in rows:
            name = row['preset']
            old = originals[name]
            self.assertIs(row.pop('factory_qualified'), False)
            for key in ('parameters', 'routes'):
                self.assertGreater(row.pop(key), 0)
            logs = row.pop('render_logs')
            self.assertEqual(len(logs), 2)
            standard = old['midi_pitches'] == [48] * 8
            self.assertIs(row.pop('same_original_pitches'), standard)
            if standard:
                logs.append(row.pop('series_log'))
                renders = row.pop('series')
                self.assertEqual(len(renders), 4)
                report = dict(preset=name, sound=row['sound'], views=['editor']*4,
                              export_requested_open=False, renders=renders)
                old['failed_audio_checks'] = reasons[old['revision']].split(',')
                self.assertEqual(row.pop('comparison'), series['compare_failure'](report, old, 'editor'))
            for log in logs:
                self.assertRegex(log, r'^[a-f0-9]{64}$')
                self.assertNotIn(log, receipts)
                receipts.add(log)
            outcome = 'Failed' if row['failed_audio_checks'] else 'Solo passed'
            expected[name] = old['revision'], old['sound'], outcome, False
            measurements[name] = row
        # Reuse the pair metrics and export checks in memory only.
        coverage['check_records'](measurements, expected)
