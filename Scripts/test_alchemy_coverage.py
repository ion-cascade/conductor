"""Keep the factory index, native evidence and Swift revision tables in sync."""
from pathlib import Path
import hashlib
import re
import runpy
import unittest
from unittest.mock import patch


coverage = runpy.run_path(str(Path(__file__).with_name('check-alchemy-coverage.py')))
render = coverage['render']


def original_scope(case):
    """Replay the pinned 1.18 verdicts separately from the current release index."""
    updates = coverage['reviewed_rechecks']()
    controls = coverage['controls_recall_sounds']()
    guide = coverage['controls_guide']()
    report = case.report
    for name, row in updates.items():
        if name in coverage['REFUSED']:
            del controls[row['revision']]
            guide = ''.join(line for line in guide.splitlines(True)
                            if not line.startswith(f'| `{name}` |'))
        else:
            lines = [line for line in report.splitlines() if line.startswith('| **')
                     and line.split('**')[1].split('](')[0].lstrip('[') == name]
            line, = lines
            report = report.replace(line, line.replace('audio Solo passed', 'audio Failed'))
    case.report = report
    fixture = patch.dict(render.__globals__, controls_recall_sounds=lambda: controls,
                         controls_guide=lambda: guide, reviewed_rechecks=lambda: {})
    fixture.start()
    case.addCleanup(fixture.stop)


class FactoryIndex(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.page = coverage['PAGE'].read_text()
        cls.rows = list(coverage['from_page'](cls.page))
        cls.report = (coverage['DOCS'] / coverage['RESULTS']).read_text()

    def test_factory_list_uses_the_checked_revision_and_view(self):
        statuses = {}
        render(self.rows, self.report, statuses=statuses)
        revisions, _ = coverage['reference_tables']()
        def lookup(group, name):
            path = "factory/" + coverage["relative"](group, name)
            return statuses[revisions[hashlib.sha256(path.encode()).hexdigest()]]
        self.assertEqual(lookup("Arpeggiated", "Happy Splashes"), ("matched", "solo_passed"))
        rechecks = coverage['reviewed_rechecks']()
        for name in ("Analog Glide Lead", "Hydro Sub"):
            expected = "solo_passed" if name in rechecks else "failed"
            self.assertEqual(lookup("Bass", name), ("matched", expected))
        self.assertEqual(lookup("Arpeggiated", "Arp Psychedelic Chord"), ("changed", "controls_passed"))
        self.assertEqual(lookup("Vocals", "Vocal Percussion"), ("changed", "controls_passed"))
        self.assertIn(lookup("Drums", "Pebble Snare")[1], ("controls_passed", "controls_exact"))
        self.assertEqual(coverage['swift_results'](statuses, coverage['current_records'](coverage['reviewed_rechecks']())),
                         (coverage['SOURCE'] / 'AlchemyFactoryChecks.swift').read_text())
        self.assertEqual(len(statuses), len(self.rows) - self.page.count(' | Pending |'))

    def test_controls_failures_are_separate_from_editor_results(self):
        original_scope(self)
        records = coverage['load_records'](coverage['RECORDS'].read_text())
        statuses = {}
        page = render(self.rows, self.report, records=records, statuses=statuses)
        swift = coverage['swift_results'](statuses, records)
        for name, editor, reason, label in [
                ('Arp Psychedelic Chord', 'not_rendered', 'peak', 'dominant frequency'),
                ('Contemporary Villain', 'solo_passed', 'rms', 'level'),
                ('Nitrogen Port', 'failed', 'near_silent_output', 'near silence'),
                ('The Sad Choir', 'not_rendered', 'rms', 'level'),
                ('Vocal Percussion', 'failed', 'peak', 'dominant frequency')]:
            rev = records[name]['revision']
            self.assertEqual(statuses[rev], ('changed', editor))
            self.assertIn(f'"{rev}": "{reason}"', swift)
            row = next(r for r in page.splitlines() if r.startswith(f'| `{name}` ·'))
            anchor = name.lower().replace(' ', '-')
            self.assertIn(f'[Controls failed](alchemy-controls-recall.md#{anchor}) ({label})', row)
        records['The Sad Choir']['failed_audio_checks'] = ['peak']
        with self.assertRaisesRegex(ValueError, 'comparison disagrees'):
            render(self.rows, self.report, records=records)

    def test_118_scope_rejects_missing_new_or_swapped_results(self):
        original_scope(self)
        statuses = {}
        render(self.rows, self.report, statuses=statuses)
        check = coverage['require_118_scope']
        check(statuses)
        failed = next(k for k, v in statuses.items() if v == ('matched', 'failed'))
        passed = next(k for k, v in statuses.items() if v == ('matched', 'solo_passed'))
        missing = statuses.copy()
        del missing[failed]
        for altered in (missing, {**missing, '0'*64: statuses[failed]},
                        {**statuses, failed: statuses[passed]},
                        {**statuses, failed: statuses[passed], passed: statuses[failed]}):
            with self.assertRaisesRegex(ValueError, 'Changed 1.18'):
                check(altered)

    def test_release_check_rejects_each_factory_gap(self):
        check = coverage['require_factory_complete']
        check(458, 0, 0, 0)
        for counts in [(457, 0, 0, 0), (459, 0, 0, 0), (458, 1, 0, 0),
                       (458, 0, 1, 0), (458, 0, 0, 1)]:
            with self.subTest(counts=counts), self.assertRaisesRegex(ValueError, 'Factory qualification incomplete'):
                check(*counts)

    def test_release_check_uses_verified_records_across_both_views(self):
        header = self.page.split('Use Find', 1)[0]
        editor, controls, failed, changed, pending = [int(n) for n in re.findall(r'^- \*\*(\d+)\*\* ', header, re.M)]
        if editor + controls == len(self.rows):
            self.assertEqual(render(self.rows, self.report, require_complete=True), self.page)
        else:
            with self.assertRaises(ValueError) as error:
                render(self.rows, self.report, require_complete=True)
            self.assertIn(f'{pending} pending, {failed} failed audio comparisons, {changed} changed', str(error.exception))

    def test_exact_index(self):
        self.assertEqual(render(self.rows, self.report), self.page)
        self.assertIn('](alchemy-reopened.md)', (coverage['DOCS'] / coverage['QUAL']).read_text())
        self.assertEqual(len(self.rows), 458)
        self.assertEqual(sum(row[0] == 'Bundled' for row in self.rows), 2)
        self.assertEqual(sum(row[3] == '3' for row in self.rows), 23)
        self.assertIn('](alchemy-factory.md)', self.report)

    def test_summary_counts_each_revision_once_across_views(self):
        header, rows = self.page.split('Use Find', 1)
        totals = [int(n) for n in re.findall(r'^- \*\*(\d+)\*\* ', header, re.M)]
        entries = [s for s in rows.splitlines() if s.startswith('| `')]
        editor = [s for s in entries if ' | Match · ' in s or ' | Snapshot · ' in s]
        failures = sum('[Failed]' in s for s in editor)
        controls = sum('[Controls passed]' in s for s in entries)
        unresolved = sum('[Changed]' in s and '[Controls passed]' not in s for s in entries)
        pending = sum(s.endswith(' | Pending |') for s in entries)
        self.assertEqual(totals, [len(editor) - failures, controls, failures, unresolved, pending])
        self.assertEqual(sum(totals), len(self.rows))
        self.assertIn(f'{sum(totals[:2])} of {len(self.rows)} presets passed both', header)

    def test_controls_pass_requires_matching_native_evidence(self):
        from unittest.mock import patch
        pins = coverage['controls_recall_sounds']()
        self.assertEqual(self.page.count('[Controls passed]'), len(pins))
        key = next(iter(pins))
        for variant in [{**pins, key: '0'*64}, {k: v for k, v in pins.items() if k != key}]:
            with patch.dict(render.__globals__, controls_recall_sounds=lambda: variant):
                with self.assertRaisesRegex(ValueError, 'Controls evidence'):
                    render(self.rows, self.report)

    def test_legacy_crossfade_rows_preserve_order_and_boundaries(self):
        check = coverage['check_crossfades']
        rows = [b'ZnLoopXE = 0', b'ZnLoopXE = 255', b'ZnLoopXE = 2']
        expected = hashlib.sha256(b'\n'.join(rows)).hexdigest()
        check(b'ZnNum = 3\r\n' + b'\r\nZnLoopXF = 0.1\r\n'.join(rows) + b'\r\n', expected)
        for changed in [rows[::-1], rows[:-1], rows + rows[:1], [rows[0], rows[1], b'ZnLoopXE = 1']]:
            with self.assertRaisesRegex(ValueError, 'Changed crossfade rows'):
                check(b'\n'.join(changed), expected)
        for data in [b'ZnLoopXE = 256', b'ZnLoopXE = 1', b'ZnLoopXE = -1', b'ZnLoopXE = 2 = 3']:
            with self.assertRaisesRegex(ValueError, 'Invalid legacy crossfade values'):
                check(data, hashlib.sha256(data).hexdigest())

    def test_legacy_links_match_installed_version(self):
        for name, version, wrong in [('Arcadia', 162, 163), ('Rain on Windscreen', 163, 162)]:
            link = f'[{name}](alchemy-legacy-recall.md#version-{version})'
            self.assertIn(link, self.report)
            with self.assertRaisesRegex(ValueError, 'Wrong legacy version link'):
                render(self.rows, self.report.replace(link, link.replace(str(version), str(wrong))))

    def test_legacy_exports_track_swift_fixtures_and_native_results(self):
        guide = (coverage['DOCS'] / 'alchemy-legacy-recall.md').read_text()
        tests = (coverage['ROOT'] / 'Tests/LogicProMCPTests/AlchemyLegacyRecallTests.swift').read_text()
        matches = coverage['evidence'](self.report)
        for version in ('162', '163'):
            section = guide.split('## Version ' + version + '\n', 1)[1].split('\n## ', 1)[0]
            command = f'legacy{version}RecallMatchesOnlySelectedRevision'
            self.assertIn('swift test --filter ' + command, section)
            body = tests.split(f'func {command}() throws {{', 1)[1].split('\n}', 1)[0]
            fixtures = re.findall(r'^\s*"([^"]+)": "([^"]+)"', body, re.M)
            self.assertTrue(fixtures)
            self.assertEqual(len(fixtures), len(dict(fixtures)))
            copies = re.findall(r'^\| (.+?) \| `([^`]+)` \| `([^`]+)` \|$', section, re.M)
            self.assertCountEqual(copies, [(name, stem+'118.acp', stem+'back118.acp') for name, stem in fixtures])
            for name, _ in fixtures:
                self.assertEqual(matches[name][1], version)
            candidates = sum(row[2] == version and row[0] != 'Bundled' for row in self.rows)
            self.assertIn(f'checkLegacyCopies(version: {version}, count: {candidates},', body)
            self.assertIn(f'{len(copies) * 2 * (candidates - 1)} substitutions', section)

    def test_rejects_missing_duplicate_moved_or_changed_revision(self):
        first = self.rows[0]
        for variant in (self.rows[1:], self.rows + [first],
                        [('Bass', *first[1:])] + self.rows[1:],
                        [(*first[:-1], '0' * 64)] + self.rows[1:]):
            with self.assertRaises(ValueError):
                render(variant, self.report)

    def test_rejects_missing_or_ambiguous_native_evidence(self):
        row = next(line for line in self.report.splitlines() if line.startswith('| **[Liquid Chaos]'))
        for replacement in ('', row + '\n' + row, re.sub(r'<!-- audio [^>]+ -->', '<!-- audio Unknown -->', row),
                            row.replace('v162', 'v163'), row.replace('Rhythmic', 'Pad')):
            with self.assertRaises(ValueError):
                render(self.rows, self.report.replace(row, replacement))

    def test_requires_exact_refused_revisions(self):
        from unittest.mock import patch
        losses = coverage['crossfade_losses']()
        self.assertEqual(len(losses), len(coverage['REFUSED']))
        key = next(iter(losses))
        for variant in [{k: v for k, v in losses.items() if k != key}, {**losses, '0'*64: '1'*64}]:
            with patch.dict(render.__globals__, crossfade_losses=lambda: variant), self.assertRaises(ValueError):
                render(self.rows, self.report)

    def test_separates_audio_from_native_state(self):
        def result(name):
            return next(line for line in self.page.splitlines() if line.startswith(f'| `{name}` ·'))
        rechecks = coverage['reviewed_rechecks']()
        for name, bank in [('Liquid Chaos', 'rhythmic'), ('The Rhythms', 'arpeggiated'),
                           ('Analog Glide Lead', 'bass')]:
            verdict = 'Solo' if name in rechecks else f'[Failed](alchemy-reopened.md#{bank})'
            self.assertIn(f'Match · {verdict}', result(name))
        self.assertIn('Changed', result('Old Vinyl Piano Mallet'))
        self.assertIn('Exact', result('Old Vinyl Piano Mallet'))
        self.assertIn('Changed', result('Sequential Acoustic Morphs'))
        self.assertIn('Exact', result('Sequential Acoustic Morphs'))
        self.assertIn('[Changed]', result('Organic Android'))
        self.assertIn('[Failed]', result('Organic Android'))
        self.assertNotIn('Exact', result('Organic Android'))
        self.assertIn('[Changed](alchemy-qualification.md#factory-loop-crossfades) · Solo', result('Space Pan Flute'))
        self.assertIn('Changed', result('Ta Ta Arps'))
        self.assertIn('Exact', result('Ta Ta Arps'))
        self.assertIn('Match · Solo', result('Unstoppable Loop'))

    def test_result_bank_must_match_visible_heading(self):
        for text in (self.report.replace('## Bass\n', '## Drums\n'),
                     self.report + '\n## More sounds\n',
                     self.report + '\n<!-- results -->\n',
                     self.report + '\n| **Bad row** |\n'):
            with self.assertRaises(ValueError):
                render(self.rows, text)

    def test_both_recaps_follow_the_same_results(self):
        guide = (coverage['DOCS'] / coverage['QUAL']).read_text()
        compat = (coverage['DOCS'] / 'compatibility.md').read_text()
        update = coverage['summaries']
        self.assertEqual(update(self.report, guide, compat), (guide, compat))
        stale = re.sub(r'Of those \d+ presets,', 'Of those 0 presets,', compat)
        self.assertNotEqual(stale, compat)
        self.assertEqual(update(self.report, guide, stale), (guide, compat))
        start = self.report.index('| **', self.report.index('## Woodwinds\n'))
        row = '| **New voice** · Woodwinds, v162 — Level failed. <!-- audio Failed --> |\n'
        added = self.report[:start] + row + self.report[start:]
        q, c = update(added, guide, compat)
        count = len(coverage['evidence'](self.report))
        self.assertIn(f'covers {count+1} presets', q)
        self.assertIn(f'checks {count+1} of those', c)
        self.assertIn('New voice', c)
        self.assertEqual(update(self.report, q, c), (guide, compat))
        note = 'Keep this observation. '
        annotated = compat.replace('Conductor refuses [presets that lost', note + 'Conductor refuses [presets that lost')
        self.assertIn(note, update(added, guide, annotated)[1])
        with self.assertRaises(ValueError):
            update(self.report, guide + guide, compat)
        with self.assertRaises(ValueError):
            update(self.report, guide, '')

class FactorySessionEvidence(unittest.TestCase):
    def setUp(self):
        self.rows = list(coverage['from_page'](coverage['PAGE'].read_text()))
        self.report = (coverage['DOCS'] / coverage['RESULTS']).read_text()
        original_scope(self)
        self.records = coverage['load_records'](coverage['RECORDS'].read_text())

    def test_rejects_relabelled_failure_including_carried_rows(self):
        for preset in ('Warm Bell Pad', 'Mud Flats'):
            row = next(r for r in self.report.splitlines() if r.startswith('| **' + preset + '**'))
            fake = row.replace('audio Failed', 'audio Solo passed')
            self.assertNotEqual(fake, row)
            with self.subTest(preset=preset), self.assertRaisesRegex(ValueError, preset):
                render(self.rows, self.report.replace(row, fake))

    def test_rejects_missing_editor_or_controls_measurements(self):
        for preset in ('Dancing Horses', 'Endless Strummer', 'Vocal Percussion'):
            changed = self.records.copy()
            del changed[preset]
            with self.subTest(preset=preset), self.assertRaisesRegex(ValueError, preset):
                render(self.rows, self.report, records=changed)

    def test_rejects_stale_or_incomplete_sessions(self):
        name = 'Dancing Horses'
        record = self.records[name]
        for key, value in [('revision', '0'*64), ('sound', '0'*64), ('session_logs_checked', 1),
                           ('native_match', False), ('carried_from', 'edited'), ('reopened', None),
                           ('native_exports', []), ('native_exports', ['a'*64]*2),
                           ('native_exports', self.records['Cutie Pie']['native_exports'])]:
            changed = {**self.records, name: {**record, key: value}}
            with self.subTest(key=key), self.assertRaises(ValueError):
                render(self.rows, self.report, records=changed)

    def test_recomputes_audio_and_keeps_silent_exports_failed(self):
        for name in ('Warm Bell Pad', 'Gothic Bells', 'Water Keys', 'Drifting Choir',
                     "Siren's Call", 'Emerging From Ice', 'Arp Psychedelic Chord', 'The Sad Choir'):
            changed = {**self.records, name: {**self.records[name], 'failed_audio_checks': []}}
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, 'comparison disagrees'):
                render(self.rows, self.report, records=changed)

    def test_requires_usable_comparable_audio(self):
        name = 'Cutie Pie'
        record = self.records[name]
        for field, bad in [('silent_frames', True), ('silent_frames', -1), ('silent_frames', 384001),
                           ('pcm', 'invalid'), ('peak', True), ('peak', 391), ('centroid', float('nan')),
                           ('rms', 1), ('rms', record['first']['rms'] - 0.1)]:
            changed = {**self.records, name: {**record, 'first': {**record['first'], field: bad}}}
            with self.subTest(field=field), self.assertRaisesRegex(ValueError, name):
                render(self.rows, self.report, records=changed)

    def test_diagnostic_cannot_replace_a_quiet_factory_record(self):
        import json
        for name in ('Drifting Choir', 'Nitrogen Port'):
            row = self.records[name]
            for extra in [dict(diagnostic='sustained_7s'), dict(factory_qualified=False),
                          dict(diagnostic='sustained_7s', factory_qualified=True)]:
                with self.subTest(name=name, extra=extra), self.assertRaisesRegex(ValueError, 'Diagnostic'):
                    coverage['load_records']('', [json.dumps(dict(row, **extra))])

    def test_new_report_import_matches_original_index(self):
        import json
        new = self.records.pop('Dancing Horses')
        remaining = coverage['encode_records'](self.records.values())
        merged = coverage['load_records'](remaining, [json.dumps(new, indent=2)])
        self.assertEqual(render(self.rows, self.report, records=merged), render(self.rows, self.report))

    def test_exact_failed_revision_can_receive_a_reviewed_pair(self):
        original = coverage['RECORDS'].read_bytes()
        name = 'Warm Bell Pad'
        prior = self.records[name]
        self.assertTrue(prior['failed_audio_checks'])
        # Synthetic fixture only. The original verdict must still block import
        # until the independently reviewed index agrees with the new pair.
        new = dict(prior, reopened=prior['first'], failed_audio_checks=[], native_exports=['a'*64, 'b'*64])
        updated = coverage['current_records']({name: new})
        with self.assertRaisesRegex(ValueError, 'outcome disagrees'):
            render(self.rows, self.report, records=updated)
        row = next(r for r in self.report.splitlines() if r.startswith('| **' + name + '**'))
        report = self.report.replace(row, row.replace('audio Failed', 'audio Solo passed'))
        statuses = {}
        render(self.rows, report, records=updated, statuses=statuses)
        self.assertEqual(statuses[prior['revision']], ('matched', 'solo_passed'))
        self.assertEqual(coverage['RECORDS'].read_bytes(), original)
        with self.assertRaisesRegex(ValueError, 'incomplete'):
            render(self.rows, report, records=updated, require_complete=True)

    def test_recheck_cannot_reuse_evidence_or_rewrite_prior_passes(self):
        name = 'Warm Bell Pad'
        old = self.records[name]
        new = dict(old, failed_audio_checks=[], native_exports=['a'*64, 'b'*64])
        for item in (old, dict(new, revision='f'*64), dict(new, sound='f'*64),
                     dict(new, native_exports=old['native_exports']),
                     dict(new, native_exports=self.records['Cutie Pie']['native_exports']),
                     self.records['Cutie Pie'], dict(new, preset='Unknown')):
            with self.subTest(preset=item['preset']), self.assertRaises(ValueError):
                coverage['current_records']({item['preset']: item})
        with self.assertRaisesRegex(ValueError, 'comparison disagrees'):
            render(self.rows, self.report, records=coverage['current_records']({name: new}))

    def test_recheck_never_reuses_a_diagnostic_copy_even_without_labels(self):
        schema = set(self.records['Warm Bell Pad'])
        for name, diagnostic in coverage['historical_diagnostics']().items():
            row = {key: diagnostic[key] for key in schema}
            row['failed_audio_checks'] = []
            for digest in diagnostic['native_exports']:
                for copies in ([digest, 'b'*64], ['a'*64, digest]):
                    with self.subTest(name=name, digest=digest), self.assertRaisesRegex(ValueError, 'fresh native'):
                        coverage['current_records']({name: dict(row, native_exports=copies)})

    def test_exclude_both_anchors_of_failed_series_and_changed_input_experiments(self):
        import json
        path = coverage['DOCS'] / 'alchemy-excluded-exports.jsonl'
        excluded = coverage['excluded_exports']()
        self.assertEqual(len(excluded), 47)
        for line in path.read_text().splitlines():
            row = json.loads(line)
            old = self.records[row['preset']]
            self.assertTrue(old['failed_audio_checks'])
            for digest in row['native_exports']:
                self.assertRegex(digest, r'^[a-f0-9]{64}$')
                self.assertNotIn(digest, old['native_exports'])
                for copies in ([digest, 'b'*64], ['a'*64, digest]):
                    reduced = dict(old, reopened=old['first'], failed_audio_checks=[], native_exports=copies)
                    with self.subTest(name=row['preset'], copies=copies), self.assertRaisesRegex(ValueError, 'fresh native'):
                        coverage['current_records']({row['preset']: reduced})

    def test_five_carried_failures_require_their_original_midi_twice(self):
        from copy import deepcopy
        historical = coverage['load_records'](coverage['HISTORICAL_AUDIO'].read_text())
        three = coverage['three_note_revisions']()
        self.assertEqual({r['preset'] for r in historical.values() if r['revision'] in three},
                         {'Mud Flats', 'Kaleidoscope Skies', 'Random Phrase',
                          'Mystic Stringed Pluck', 'Tools Of Construction'})
        midi = dict(state='A', verified=True, success=True, ppq=480, provider='native_whole_project_smf_export',
                    tempo_changes=[dict(microseconds_per_quarter=500000, tick=0)],
                    notes=[dict(channel=1, pitch=p, velocity=80, start_tick=t, end_tick=e, duration_ticks=e-t)
                           for p, t, e in [(48, 0, 3840), (52, 4320, 5280), (55, 5760, 6720)]])
        def accept(candidate, evidence):
            coverage['current_records']({candidate['preset']: dict(candidate, original_midi=evidence)})

        for name, row in historical.items():
            candidate = dict(preset=name, revision=row['revision'], sound=row['sound'],
                             native_exports=['a'*64, 'b'*64], failed_audio_checks=[])
            if row['revision'] not in three:
                with self.assertRaisesRegex(ValueError, 'Unexpected three-note'):
                    accept(candidate, [midi, midi])
                continue
            accept(candidate, [midi, midi])
            with self.assertRaisesRegex(ValueError, 'Missing original MIDI'):
                render(self.rows, self.report, records={**self.records, name: candidate})
            with self.assertRaisesRegex(ValueError, 'both original'):
                coverage['current_records']({name: candidate})
            with self.assertRaisesRegex(ValueError, 'both original'):
                accept(candidate, [midi])
        name = 'Mud Flats'
        candidate.update(preset=name, revision=historical[name]['revision'], sound=historical[name]['sound'])
        for side in (0, 1):
            for key in midi['notes'][0]:
                bad = [deepcopy(midi), deepcopy(midi)]
                bad[side]['notes'][0][key] += 1
                with self.subTest(side=side, field=key), self.assertRaisesRegex(ValueError, 'native MIDI'):
                    accept(candidate, bad)
            for change in (dict(ppq=480.0), dict(verified=1), dict(notes=[]),
                           dict(tempo_changes=[dict(microseconds_per_quarter=500000, tick=False)])):
                bad = [midi, midi]
                bad[side] = dict(midi, **change)
                with self.assertRaisesRegex(ValueError, 'native MIDI'):
                    accept(candidate, bad)

    def test_rechecks_cannot_share_or_repeat_a_copy(self):
        failed = [r for r in self.records.values() if r['failed_audio_checks']]
        a, b = [dict(row, failed_audio_checks=[], native_exports=['a'*64, 'b'*64]) for row in failed[:2]]
        for copies in (['c'*64, 'a'*64], ['c'*64]*2, ['c'*64], [], ['c'*64, 'z'*64]):
            with self.subTest(copies=copies), self.assertRaisesRegex(ValueError, 'fresh native'):
                coverage['current_records']({a['preset']: a, b['preset']: dict(b, native_exports=copies)})

    def test_recheck_locks_the_original_archive(self):
        from unittest.mock import Mock, patch
        changed = coverage['RECORDS'].read_text().replace('Warm Bell Pad', 'Different')
        with patch.dict(render.__globals__, RECORDS=Mock(read_text=lambda: changed)):
            with self.assertRaisesRegex(ValueError, 'Changed 1.18'):
                coverage['current_records']({})

    def test_refuses_duplicate_fields_and_repeated_imports(self):
        row = coverage['encode_records']([self.records['Cutie Pie']])
        with self.assertRaisesRegex(ValueError, 'Duplicate factory evidence'):
            coverage['load_records'](row, [row])
        with self.assertRaisesRegex(ValueError, 'Duplicate field'):
            coverage['load_records']('{"preset":"one","preset":"two"}')

    def test_carried_set_cannot_grow_by_copying_a_prior_result(self):
        import unittest.mock
        archive = coverage['CARRIED'].read_text()
        changed = archive.replace('"preset":"#default"', '"preset":"extra"')
        self.assertNotEqual(archive, changed)
        with unittest.mock.patch.dict(render.__globals__, CARRIED=unittest.mock.Mock(read_text=lambda: changed)):
            with self.assertRaisesRegex(ValueError, 'Changed historical factory evidence'):
                render(self.rows, self.report)

    def test_archived_audio_only_explains_original_failures(self):
        reasons = coverage['historical_failures']({})
        archive = coverage['load_records'](coverage['CARRIED'].read_text())
        expected = {
            'Kaleidoscope Skies': 'peak,centroid', 'Liquid Chaos': 'peak',
            'Mud Flats': 'peak', 'Mystic Stringed Pluck': 'rms', 'Random Phrase': 'peak',
            'The Rhythms': 'rms', 'Tools Of Construction': 'peak',
        }
        self.assertEqual(reasons, {archive[k]['revision']: v for k, v in expected.items()})
        for name in expected:
            revision = archive[name]['revision']
            for checks in ([], ['centroid']):
                newer = {name: {'revision': revision, 'failed_audio_checks': checks}}
                self.assertNotIn(revision, coverage['historical_failures'](newer))
                swift = coverage['swift_results']({}, newer)
                self.assertEqual(swift.count(revision), int(bool(checks)))
                if checks:
                    self.assertIn(f'"{revision}": "centroid"', swift)

    def test_archived_audio_cannot_substitute_for_native_exports(self):
        rows = coverage['load_records'](coverage['HISTORICAL_AUDIO'].read_text())
        with self.assertRaisesRegex(ValueError, 'Incomplete factory session'):
            render(self.rows, self.report, records={**self.records, **rows})

    def test_archived_audio_rejects_changed_measurements(self):
        import unittest.mock
        archive = coverage['HISTORICAL_AUDIO'].read_bytes()
        altered = archive.replace(b'"peak":130,', b'"peak":140,')
        self.assertNotEqual(archive, altered)
        with unittest.mock.patch.dict(render.__globals__, HISTORICAL_AUDIO=unittest.mock.Mock(read_bytes=lambda: altered)):
            with self.assertRaisesRegex(ValueError, 'Changed historical audio'):
                coverage['historical_failures']({})
