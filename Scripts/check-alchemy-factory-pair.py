"""Audit the Conductor Echo fixture's two native responses, MIDI and stereo bounces.

Pass the initial and reopened state JSON, each followed by its render JSONL
and WAV. NumPy is used only for the offline audio comparison.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re
import runpy
import wave


def require(ok, message):
    if not ok:
        raise ValueError(message)


def compare_state(first, second, revisions, pins):
    for state, command, write in [(first, 'load_alchemy_preset', True), (second, 'get_alchemy_state', False)]:
        require(state['state'] == 'A' and state['success'] is True and state['verified'] is True
                and state['operation'] == 'plugin.' + command and state['write_attempted'] is write
                and state['verify_source'] == 'native_alchemy_save_copy', 'Unverified Alchemy operation')
    preset = first['loaded_preset']
    path = '/'.join([preset['origin'], preset['category'], preset['name']]) + '.acp'
    location = hashlib.sha256(path.encode()).hexdigest()
    require(preset['origin'] == 'factory' and preset['name'] == first['preset']
            and location in revisions and revisions[location] == preset['sha256'], 'Unknown factory revision')
    require(re.fullmatch('[a-f0-9]{64}', first['sound_fingerprint']) and first['parameters']
            and pins.get(preset['sha256']) == first['sound_fingerprint'],
            'Unpinned native fingerprint or missing parameters')
    for key in ('project_ref', 'target_ref', 'instrument_ref'):
        require(all(isinstance(x[key], str) and x[key] for x in (first, second))
                and first[key] != second[key], 'Stale ' + key)
    for key in ('preset', 'sound_fingerprint', 'parameters', 'routes', 'samples', 'sample_digest',
                'source_digests', 'read_only_pairs', 'read_only_zone_values'):
        require(first[key] == second[key], 'Reopened state differs in ' + key)


def check_render(state, rows, wav):
    commands = [r['request']['params']['arguments']['command'] for r in rows
                if r['request']['method'] == 'tools/call']
    require(len(rows) == 4 and rows[0]['request']['method'] == 'initialize'
            and commands == ['inspect_session', 'read_track_notes', 'export_run'], 'Unexpected render sequence')
    session, midi, run = [r['response']['result']['structuredContent'] for r in rows[1:]]
    project, tracks = session['project'], session['tracks']
    require(project['status'] == 'issued' and Path(project['file_path']).name == 'Conductor Echo.logicx'
            and tracks['coverage'] == 'complete' and [(r['track_index'], r['name']) for r in tracks['rows']]
            == [(0, 'Conductor Control'), (1, 'Conductor Lead')], 'Unexpected project or tracks')
    for key, ref in [('project_ref', project['project_ref']), ('target_ref', tracks['rows'][1]['track_ref'])]:
        require(state[key] == ref == midi[key] == rows[2]['request']['params']['arguments']['params'][key],
                'MIDI target mismatch')
    notes = [dict(channel=1, pitch=48, velocity=80, start_tick=t, end_tick=t+480, duration_ticks=480)
             for t in range(0, 7680, 960)]
    require(midi['verified'] is True and midi['state'] == 'A' and midi['success'] is True
            and midi['provider'] == 'native_whole_project_smf_export' and midi['notes'] == notes
            and midi['ppq'] == 480 and midi['tempo_changes'] == [dict(microseconds_per_quarter=500000, tick=0)],
            'Unexpected native MIDI')
    job, = run['projects']
    artifact, = job['artifacts']
    require(run['status'] == 'completed' and run['success'] is True and job['identity_verified'] is True
            and job['observed_project_path'] == job['project_path'] == project['file_path']
            and artifact['state'] == 'A' and artifact['verified'] is True and artifact['kind'] == 'bounce'
            and artifact['observed_bounce_range'] == dict(start='1.1.1.1', end='5.1.1.1'),
            'Unverified project or bounce range')
    path = Path(artifact['path'])
    require(path.parent.name + '.wav' == wav.name and artifact['evidence']['file_size_bytes'] == wav.stat().st_size,
            'Wrong bounce file')
    return project['file_path'], run['run_id'], artifact['evidence']['peak_dbfs']


def audio(path):
    import numpy as np
    with wave.open(str(path), 'rb') as stream:
        require(stream.getparams()[:4] == (2, 3, 48000, 384000), 'Expected 8 seconds of 48 kHz stereo PCM24')
        pcm = stream.readframes(384000)
    raw = np.frombuffer(pcm, dtype=np.uint8).reshape(384000, 2, 3).astype(np.int32)
    signed = (raw[:, :, 0] | raw[:, :, 1] << 8 | raw[:, :, 2] << 16) << 8
    values = signed / 2147483648.
    require(np.all(np.sqrt((values ** 2).mean(axis=0)) > 1e-5) and np.abs(values).max() < 1,
            'Silent channel or clipped bounce')
    blocks = values[:192000].reshape(40, 4800, 2)
    power = (np.abs(np.fft.rfft(blocks * np.hanning(4800)[None, :, None], axis=1)) ** 2).mean(axis=(0, 2))
    require(power.sum() > 0, 'Silent analysis window')
    frequencies = np.arange(len(power)) * 10
    return dict(peak_dbfs=float(20*np.log10(np.abs(values).max())), pcm=hashlib.sha256(pcm).hexdigest(), rms=float(10*np.log10((values ** 2).mean())),
                peak=int(frequencies[np.argmax(power)]), centroid=float(np.average(frequencies, weights=np.sqrt(power))))


def differences(a, b):
    failures = []
    if abs(a['rms'] - b['rms']) >= 1:
        failures.append('rms')
    if abs(a['peak'] - b['peak']) > 10:
        failures.append('peak')
    if b['centroid'] <= 0 or abs(a['centroid']/b['centroid'] - 1) >= 0.15:
        failures.append('centroid')
    return failures


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for stage in ('first', 'reopened'):
        parser.add_argument(stage, nargs=3, type=Path, metavar='FILE')
    args = parser.parse_args()
    coverage = runpy.run_path(str(Path(__file__).with_name('check-alchemy-coverage.py')))
    revisions, pins = coverage['reference_tables']()
    pairs = [args.first, args.reopened]
    first, second = states = [json.loads(s.read_text()) for s, _, _ in pairs]
    compare_state(first, second, revisions, pins)
    (p, one, peak_a), (q, two, peak_b) = [check_render(state, [json.loads(row) for row in log.read_text().splitlines()], wav)
                          for state, (_, log, wav) in zip(states, pairs)]
    require(p == q and one and two and one != two and not args.first[2].samefile(args.reopened[2]),
            'Expected two separate render runs of the same project')
    a, b = [audio(wav) for _, _, wav in pairs]
    require(abs(a['peak_dbfs'] - peak_a) <= .001 and abs(b['peak_dbfs'] - peak_b) <= .001,
            'WAV peak disagrees with export evidence')
    failures = differences(a, b)
    print(json.dumps(dict(preset=first['preset'], sound=first['sound_fingerprint'], native_match=True,
                          first=a, reopened=b, failed_audio_checks=failures), indent=2))
    return int(bool(failures))


if __name__ == '__main__':
    raise SystemExit(main())
