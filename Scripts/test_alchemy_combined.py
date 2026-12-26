"""Exercise the offline Add+Spec verifier without distributing any Logic patches."""
import hashlib
import json
from pathlib import Path
import runpy
import tempfile
import unittest
import struct
import wave

audit = runpy.run_path(str(Path(__file__).with_name('check-alchemy-combined.py')))


class Combined(unittest.TestCase):
    def test_analysis_requires_correct_path_and_payload(self):
        path = '~/Music/source.wav'
        header = b'AAZ\x14' + path.encode() + b'\0'
        for data in (header, header[1:] + b'x', header.replace(b'source', b'other') + b'x', header[:-1]):
            with self.assertRaises(ValueError):
                audit['analysis_digest'](data, path)
        self.assertEqual(audit['analysis_digest'](header + b'x', path), hashlib.sha256(header + b'x').hexdigest())

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.home = Path('/Users/fixture')
        self.wavs = [self.root / 'a.wav', self.root / 'b.wav']
        self.audio = {}
        for key, wav, sample in zip('ab', self.wavs, (-32768, 16384)):
            with wave.open(str(wav), 'wb') as out:
                out.setparams((1, 2, 48000, 1, 'NONE', ''))
                out.writeframes(struct.pack('<h', sample))
            payload = struct.pack('<f', -1.0 if key == 'a' else .5)
            self.audio[key] = hashlib.sha256(payload).digest()
        self.first, self.originals = self.capture('first')
        self.back, _ = self.capture('back', self.originals)

    def capture(self, name, prior=None, opaque='0', keys='ab', payload=None):
        folder = self.root / name
        folder.mkdir()
        lines = ['', '<alchemypreset>', 'Version = 166', 'Name = ' + name,
                 'Product = Alchemy', 'Attribs = ', '<perform>', 'Opaque = ' + opaque]
        state = dict(verified=True, state='A', verify_source='native_alchemy_save_copy',
                     parameters={}, units={}, samples={}, source_digests={}, routes=[],
                     project_ref=name, target_ref=name, instrument_ref=name)
        if prior:
            state.update(prior_analysis_equivalence='unverified', spectral_analysis_by_source={})
        hashes = {}
        canonical = []
        for key in 'abcd':
            active = key in keys
            lines.append('<source>')
            for row, suffix in zip(('SOn', 'SAdOn', 'SSpOn', 'SGrOn', 'SVAOn', 'SNsOn'),
                                   ('', 'additive.', 'spectral.', 'granular.', 'oscillator.', 'noise.')):
                flag = active and row in ('SOn', 'SAdOn', 'SSpOn')
                field = f'source.{key}.{suffix}enabled'
                state['parameters'][field] = flag
                state['units'][field] = 'bool'
                lines.append(f'{row} = {int(flag)}')
            lines += ['SAdMode = 1', 'SFmtAOn = 1', 'ZnNum = 1']
            if not active:
                lines += ['SFile = ', '<zone>', 'ZnFile = ']
                continue
            src = f'~/Music/{key}.wav'
            file = f'{name}{key.upper()}0000-{key}-ASF.aaz'
            blob = b'AAZ\x14' + src.encode() + b'\0' + (payload or name).encode()
            (folder / file).write_bytes(blob)
            digest = hashes[key] = hashlib.sha256(blob).hexdigest()
            state['samples'][key] = [key + '.wav', digest + '.aaz']
            record = f'pcm1|{key}|0|4676829883349860352|1|1|'.encode() + self.audio[key]
            state['source_digests'][key] = hashlib.sha256(record + f'aaz1|{key}|1|{digest}'.encode()).hexdigest()
            if prior:
                state['spectral_analysis_by_source'][key] = dict(
                    packaged_analysis_sha256=prior[key], fresh_analysis_sha256=digest,
                    prior_analysis_equivalence='unverified')
            canonical.append((len(lines), src, digest))
            lines += ['SFile = ' + src, '<zone>', f'ZnFile = ~/copies/{name}/{file}']
        ordered = '\n'.join(f'{key}={value}' for key, value in state['source_digests'].items())
        state['sample_digest'] = hashlib.sha256(ordered.encode()).hexdigest()
        copy = folder.with_suffix('.acp')
        data = ('\r\n'.join(lines) + '\r\n').encode()
        copy.write_bytes(data + b' ' * (-len(data) % 4))
        for i, src, digest in canonical:
            lines[i] = 'SFile = ' + str(self.home) + src[1:]
            lines[i+2] = f'ZnFile = {self.home}/Music/Audio Music Apps/Plug-In Settings/Alchemy/Conductor/Analysis/{digest}.aaz'
        del lines[3]
        state['snapshot_hash'] = state['snapshot'] = hashlib.sha256('\n'.join(lines).strip().encode()).hexdigest()
        report = folder.with_suffix('.json')
        report.write_text(json.dumps(state))
        return (copy, report), hashes

    def test_reopen_preserves_original_and_fresh_hashes(self):
        result = audit['compare'](self.first, self.back, self.home, self.wavs)
        self.assertEqual(result['original'], self.originals)
        self.assertNotEqual(result['fresh'], result['original'])
        self.assertEqual(result['prior_analysis_equivalence'], 'unverified')

    def test_reject_changed_inactive_rows_and_foreign_prior(self):
        for other in (self.capture('changed', self.originals, '1'),
                      self.capture('foreign', {**self.originals, 'b': self.originals['a']})):
            with self.assertRaises(ValueError):
                audit['compare'](self.first, other[0], self.home, self.wavs)

    def test_reject_replaced_or_missing_analysis(self):
        file = self.root / 'back/backB0000-b-ASF.aaz'
        file.write_bytes(file.read_bytes() + b'changed')
        with self.assertRaises(ValueError):
            audit['compare'](self.first, self.back, self.home, self.wavs)
        file.unlink()
        with self.assertRaises(ValueError):
            audit['compare'](self.first, self.back, self.home, self.wavs)

    def test_reject_stale_reference_or_false_equivalence(self):
        report = self.back[1]
        state = json.loads(report.read_text())
        for changes in ({'instrument_ref': 'first'}, {'prior_analysis_equivalence': 'verified'},
                        {'snapshot_hash': '0' * 64}, {'verified': False}):
            report.write_text(json.dumps({**state, **changes}))
            with self.assertRaises(ValueError):
                audit['compare'](self.first, self.back, self.home, self.wavs)

    def test_wrong_order_replacement_and_truncation(self):
        for inputs in (self.wavs[::-1], [self.wavs[0]] * 2):
            with self.assertRaises(ValueError):
                audit['compare'](self.first, self.back, self.home, inputs)
        b = self.wavs[1]
        original = b.read_bytes()
        for altered in (self.wavs[0].read_bytes(), original[:-1]):
            b.write_bytes(altered)
            with self.assertRaises(ValueError):
                audit['compare'](self.first, self.back, self.home, self.wavs)

    def test_each_digest_on_both_sides(self):
        for path in (self.first[1], self.back[1]):
            state = json.loads(path.read_text())
            for field in ('a', 'b', 'aggregate'):
                changed = json.loads(json.dumps(state))
                if field == 'aggregate':
                    changed['sample_digest'] = '0' * 64
                else:
                    changed['source_digests'][field] = '0' * 64
                path.write_text(json.dumps(changed))
                with self.assertRaisesRegex(ValueError, 'digest mismatch'):
                    audit['compare'](self.first, self.back, self.home, self.wavs)
                path.write_text(json.dumps(state))

    def test_stereo_hash_uses_channel_order_within_each_block(self):
        path = self.root / 'stereo.wav'
        with wave.open(str(path), 'wb') as out:
            out.setparams((2, 2, 48000, 16385, 'NONE', ''))
            out.writeframes(struct.pack('<hh', 16384, -8192)*16384 + struct.pack('<hh', -32768, 0))
        planar = struct.pack('<f', .5)*16384 + struct.pack('<f', -.25)*16384 + struct.pack('<ff', -1, 0)
        self.assertEqual(audit['pcm_record'](path, 'b'),
                         b'pcm1|b|0|4676829883349860352|2|16385|' + hashlib.sha256(planar).digest())

    def test_single_source_requires_explicit_scope(self):
        first, prior = self.capture('only', keys='a')
        back, _ = self.capture('next', prior, keys='a')
        inputs = self.wavs[:1]
        with self.assertRaises(ValueError):
            audit['compare'](first, back, self.home, inputs)
        with self.assertRaises(ValueError):
            audit['compare'](self.first, self.back, self.home, inputs, single=True)
        project = self.root / 'samples'
        project.mkdir()
        (project / '#initA0000-a-ASF.aaz').write_bytes((self.root / 'only/onlyA0000-a-ASF.aaz').read_bytes())
        result = audit['compare'](first, back, self.home, inputs, single=True, project=project)
        self.assertEqual(result['project_to_export']['a']['changed_positions'], 4)
        self.assertEqual(result['project_to_export']['a']['length_difference'], 0)
        self.assertEqual(result['prior_analysis_equivalence'], 'unverified')

    def test_project_files_must_match_each_original_independently(self):
        project = self.root / 'samples'
        project.mkdir()
        def compare():
            return audit['compare'](self.first, self.back, self.home, self.wavs, project=project)
        for key in 'AB':
            with self.assertRaisesRegex(ValueError, 'Missing independent project analysis'):
                compare()
            src = self.root / f'first/first{key}0000-{key.lower()}-ASF.aaz'
            dest = project / f'#init{key}0000-{key.lower()}-ASF.aaz'
            dest.hardlink_to(src)
            with self.assertRaisesRegex(ValueError, 'Missing independent project analysis'):
                compare()
            dest.unlink()
            dest.symlink_to(src)
            with self.assertRaisesRegex(ValueError, 'Missing independent project analysis'):
                compare()
            dest.unlink()
            dest.write_bytes(src.read_bytes())
        result = compare()
        self.assertEqual(set(result['project_to_export']), {'a', 'b'})
        for key in 'AB':
            self.assertEqual(result['project_to_export'][key.lower()]['length_difference'], -1)
            dest = project / f'#init{key}0000-{key.lower()}-ASF.aaz'
            data = dest.read_bytes()
            dest.write_bytes(data[:-1] + b'X')
            with self.assertRaisesRegex(ValueError, 'Project analysis changed'):
                compare()
            dest.write_bytes(data)

    def test_transfer_requires_two_original_files_and_an_isolated_matching_load(self):
        project = self.root / 'transfer'
        project.mkdir()
        copies = []
        for key in 'AB':
            blob = (self.root / f'first/first{key}0000-{key.lower()}-ASF.aaz').read_bytes()
            (project / f'#init{key}0000-{key.lower()}-ASF.aaz').write_bytes(blob)
            dest = project / (self.originals[key.lower()] + '.aaz')
            dest.write_bytes(blob)
            copies.append(dest)
        load, _ = self.capture('load', self.originals, payload='back')
        state = json.loads(load[1].read_bytes())
        state.update(operation='plugin.load_alchemy_preset', recall_method='portable_analysis_pair',
                     success=True, write_attempted=True)

        def compare(**changes):
            load[1].write_text(json.dumps({**state, **changes}))
            return audit['compare'](self.first, self.back, self.home, self.wavs, project=project, transfer=load)

        result = compare()
        self.assertEqual(result['fresh'], result['transfer'])
        for dest in copies:
            blob = dest.read_bytes()
            dest.unlink()
            with self.assertRaisesRegex(ValueError, 'Missing independent project analysis'):
                compare()
            dest.write_bytes(blob + b'X')
            with self.assertRaisesRegex(ValueError, 'Project analysis changed'):
                compare()
            dest.write_bytes(blob)
        for changed in [dict(recall_method='project_analysis_pair'), dict(project_ref='back'),
                        dict(parameters={**state['parameters'], 'performance.macro.1.automatic_label': False}),
                        dict(routes=[{}]), dict(success=False), dict(write_attempted=False)]:
            with self.assertRaises(ValueError):
                compare(**changed)
        with self.assertRaises(ValueError):
            audit['compare'](self.first, self.back, self.home, self.wavs, transfer=load)
