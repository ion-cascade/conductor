"""Audit the Conductor Echo fixture's two native responses, MIDI and stereo bounces.

Pass the initial and reopened state JSON, each followed by its render JSONL
and WAV. NumPy is used only for the offline audio comparison.
"""
import argparse
from datetime import datetime
import hashlib
import json
import math
from pathlib import Path
import re
import runpy
import wave


def require(ok, message):
    if not ok:
        raise ValueError(message)


def same_json(left, right):
    # Python treats True == 1 and False == 0. Preserve the wire types.
    return json.dumps(left, sort_keys=True, allow_nan=False) == json.dumps(right, sort_keys=True, allow_nan=False)


# Select the affected source A zone by installed revision, never by title.
ARP_REVISION = '1e24d57c81b50027d41f4e4efc19a2726f7071e04a9ea2eaff4b4363775ab17e'
CHORD_REVISION = 'cc20863bfc0c77645895535988e9c61cae95e203b086a16917e743fd33d991c0'
VILLAIN_REVISION = '94edc9b5825ea621f1b9268a0a2150df5da2f019e5c5f8ead0527ff5880f3015'
NITROGEN_REVISION = '6ad46d2ba316e91fd9b53eba5dc115e5f9c5fc2da1310b720956276c89279b3d'
STACCATO_DA_REVISION = '1258f9c446a004da6de1fe0354b7a8c461e45d6b7c48abfb5d872a55308e811f'
STACCATO_EE_REVISION = 'e39f2c1b80380fd29a2b9793cda31bc620afd77360b96aad09d3bed490b4be20'
STACCATO_PA_REVISION = '0f4aa10d55d7cf29766109b260366aa94ad399296c6aa2ed654c99bca0a0fe9f'
CROSSFADE_ZONES = {
    STACCATO_PA_REVISION: 19,
    STACCATO_EE_REVISION: 15,
    STACCATO_DA_REVISION: 17, ARP_REVISION: 17, CHORD_REVISION: 58,
    VILLAIN_REVISION: 19, NITROGEN_REVISION: 17,
}
# Only the five crossfade-sensitive revisions still restricted at 1.19.
CONTROLS_RECHECKS = {
    CHORD_REVISION, VILLAIN_REVISION, NITROGEN_REVISION,
    '0032ec8e13d58705a74a1ad4a2532f3ae665bab711c809dee7ac4d7e61812bb2',
    'ff33a07f2bc2795f5e88d01ab11917b41ad77b39418756c2589ec7ea52a3dcb9',
}
FLUTE_REVISION = '4964b8d2238877f97761ab57dc7ed003cffa82d55de95e0a256c0dd29c83c64b'


# Logic indexes Filter Synth and Futuristic after export. Keep the same
# exact-row exceptions as AlchemyPatch.fingerprint, including tag order.
PENDING_BROWSER_TAGS = {
    '4007,4013,5100,6000,6004,6008,6013,6017,7000,7001,7004,7013,8003,8014,11001',
    '4009,5047,5049,6002,6008,6010,6012,6015,6020,7000,7001,7010,8008,8009,8011,8014,11001',
}


def check_performance_banks(data, state):
    """Check the 8 stored banks and final live bank independently of the MCP field indices."""
    lines = data.decode().splitlines()
    require(lines.count('<perform>') == 1, 'Missing or repeated performance section')
    start = lines.index('<perform>') + 1
    end = next((i for i in range(start, len(lines)) if lines[i].startswith('<')), len(lines))
    rows = [line.partition(' = ') for line in lines[start:end] if line]
    require(len(rows) == 214 and end < len(lines) and lines[end] == '<filters>', 'Unexpected performance layout')
    fields = [(f'_Contrl{i}', f'macro.{i}') for i in range(1, 9)]
    axes = [(f'_XyPad{i}{axis}', f'pad.{i}.{axis}') for i in (1, 2) for axis in 'xy']
    fields += axes + [('_EnvAtt', 'attack'), ('_EnvDec', 'decay'), ('_EnvSust', 'sustain'),
                      ('_EnvRel', 'release'), ('PerVol', 'volume')]
    for (key, sep, _), (label, _) in zip(rows[16:20], axes):
        require(key == label and sep, 'Missing XY caption')
    for bank in range(9):
        prefix = 'performance.' if bank == 8 else f'performance.snapshot.{bank+1}.'
        for offset, (key, suffix) in enumerate(fields):
            name, sep, raw = rows[20 + 17 * bank + offset]
            field = prefix + suffix
            value = state['parameters'].get(field)
            require(name == key and sep and re.fullmatch(r'0[.][0-9]{3}|1[.]000', raw)
                    and type(value) in (int, float) and float(raw) == value
                    and state['units'].get(field) == 'normalized', 'Performance bank mismatch for ' + field)


def check_native_bytes(first, reopened):
    """Compare complete Logic 13 factory copies, including opaque rows and browser metadata."""
    def split(raw):
        data = raw.rstrip(b' ')
        require(len(raw) % 4 == 0 and len(raw) - len(data) < 4 and data.endswith(b'\r\n'),
                'Unexpected native export padding')
        require(data.startswith(b'\r\n<alchemypreset>\r\n'), 'Unexpected native export header')
        # Stop at the next section. Sources can have their own Name rows.
        _, header, body = data.split(b'\r\n<', 2)
        lines = header.split(b'\r\n')
        fields = []
        for key in (b'Name = ', b'Attribs = '):
            matches = [i for i, line in enumerate(lines) if line.startswith(key)]
            require(len(matches) == 1, 'Missing or repeated export header field')
            i = matches[0]
            fields.append(lines[i][len(key):])
            lines[i] = key
        return fields[0], fields[1], lines, body

    name, tags, header, body = split(first)
    other, indexed, after_header, after_body = split(reopened)
    require(name.strip() and other.strip() and name != other, 'Expected distinct native copy names')
    # Logic may append the browser index marker after the first save.
    require(indexed in (tags, tags + b',1' if tags else b'1'), 'Unexpected browser tag change')
    require(header == after_header and body == after_body, 'Native export bytes changed on reopen')


def native_copy(path, *, allow_empty_tags=False):
    """Read the independent Logic 13 factory export, including empty zones."""
    return native_copy_bytes(path.read_bytes(), allow_empty_tags=allow_empty_tags)


def native_copy_bytes(raw, *, allow_empty_tags=False):
    """Parse the same bytes that were hashed for the archive check."""
    rows = raw.decode('utf-8').splitlines()
    markers = [i for i, row in enumerate(rows) if row.startswith('<') and row.endswith('>')]
    require(len(markers) > 2 and rows[markers[0]] == '<alchemypreset>', 'Missing native header')
    require(not any(rows[:markers[0]]), 'Unexpected data before native header')
    header = rows[markers[0]+1:markers[1]]
    copy_names = [s[7:] for s in header if s.startswith('Name = ')]
    require(len(copy_names) == 1 and copy_names[0].strip(), 'Missing unique copy name')
    require('Product = Alchemy' in header and 'Version = 166' in header, 'Wrong copy type')
    names = {'Name', 'Author', 'PresetId', 'SrchAttr', 'SrchText', 'SrchCols', 'Browse1', 'Browse2'}
    content = [rows[markers[0]]]
    for row in header:
        key, _, value = row.partition(' = ')
        if key in names:
            continue
        if key == 'Attribs' and allow_empty_tags and value in ('', '1'):
            row = 'Attribs = '
        elif key == 'Attribs':
            codes = value.split(',')
            if codes[-2:] == ['30000', '30026']:
                codes = codes[:-2]
            if codes and codes[0] == '1':
                codes = codes[1:]
            elif codes and codes[-1] == '1':
                codes = codes[:-1]
            require(len(codes) >= 2 and all(re.fullmatch('[1-9][0-9]{3}|[12][0-9]{4}', c) for c in codes),
                    'Unrecognized browser tags')
            value = ','.join(codes)
            if value in PENDING_BROWSER_TAGS:
                value = '1,' + value + ',30000,30026'
            row = 'Attribs = ' + value
        content.append(row)
    content.extend(rows[markers[1]:])
    fingerprint = hashlib.sha256('\n'.join(content).strip().encode()).hexdigest()
    return rows, markers, fingerprint, copy_names[0]


def controls_copy(path, zone):
    rows, markers, fingerprint, name = native_copy(path)
    # Zone numbers restart at each source. Never take the flag from B–D
    # when the recorded zone is absent from A.
    sources = [m for m in markers if rows[m] == '<source>']
    require(sources, 'Missing source A')
    end = sources[1] if len(sources) > 1 else len(rows)
    zones = [m for m in markers if sources[0] < m < end and rows[m] == '<zone>']
    require(0 < zone <= len(zones), 'Missing zone in source A')
    start = zones[zone-1]
    require(start < markers[-1], 'Truncated zone')
    section = rows[start+1:next(m for m in markers if m > start)]
    require([s for s in section if s.startswith('ZnLoopXE = ')] == ['ZnLoopXE = 1'], 'Missing native crossfade')
    files = [s for s in section if s.startswith('ZnFile = ')]
    require(len(files) == 1, 'Missing or ambiguous zone file')
    return fingerprint, files[0] == 'ZnFile = ', name


def check_controls_copies(first, second, copies):
    require(copies and len(copies) == 2 and not copies[0].samefile(copies[1]), 'Need two independent exports')
    revision = first['loaded_preset']['sha256']
    names = set()
    for path, state in zip(copies, (first, second)):
        sound, empty, name = controls_copy(path, CROSSFADE_ZONES.get(revision, 1))
        require(name not in names, 'Reused copy name')
        names.add(name)
        require(empty == (revision == FLUTE_REVISION) and sound == state['sound_fingerprint'],
                'Independent copy does not match the native read')


BUNDLED_LABELS = {'#default': 'User Default', '#init': 'User Initialize'}


MIDI_KEYS = {'MidiMonoMode', 'MidiMonoPitchbendRange', 'MIDICtrlA', 'MIDICtrlB',
             'MIDICtrlC', 'MIDICtrlD', 'MIDICtrlBipolar', 'HasMidiCC74AutoAssignment'}


def check_midi_copies(states, copies):
    require(copies and len(copies) == 2 and not copies[0].samefile(copies[1]),
            'Need two independent native MIDI exports')
    names = set()
    for state, path in zip(states, copies):
        rows, markers, sound, name = native_copy(path, allow_empty_tags=True)
        require(name not in names and sound == state['sound_fingerprint'], 'Wrong or reused native MIDI copy')
        names.add(name)
        start, = [m for m in markers if rows[m] == '<extensions>']
        end = next((m for m in markers if m > start), len(rows))
        midi = state['read_only_midi_extensions']
        for key in MIDI_KEYS:
            values = [row for row in rows[start+1:end] if row.startswith(key + ' = ')]
            require(values == [key + ' = ' + midi[key]], 'Native MIDI row mismatch for ' + key)


def check_factory_identity(first, revisions, pins):
    preset = first['loaded_preset']
    origin, category, name = preset['origin'], preset['category'], preset['name']
    # Match AlchemyInstalledRevisions.digest. Root entries have no folder.
    require(isinstance(name, str) and name and '/' not in name
            and ((origin == 'factory' and isinstance(category, str) and category.startswith('z_Legacy/'))
                 or (origin == 'bundled' and category == '' and name in BUNDLED_LABELS)),
            'Unexpected installed preset path')
    expected = BUNDLED_LABELS[name] if origin == 'bundled' else name
    require(expected == first['preset'], 'Unexpected Logic setting label')
    path = '/'.join(part for part in (origin, category, name + '.acp') if part)
    location = hashlib.sha256(path.encode()).hexdigest()
    require(location in revisions and revisions[location] == preset['sha256'], 'Unknown factory revision')
    require(re.fullmatch('[a-f0-9]{64}', first['sound_fingerprint']) and first['parameters']
            and pins.get(preset['sha256']) == first['sound_fingerprint'],
            'Unpinned native fingerprint or missing parameters')
    return 'Default Preset' if origin == 'bundled' and name == '#default' else expected


def compare_state(first, second, revisions, pins, *, crossfade_loss=False, controls_recall=False):
    if controls_recall:
        revision = first['loaded_preset']['sha256']
        flag = f'source.a.zone.{CROSSFADE_ZONES.get(revision, 1)}.loop_crossfade'
        require(not crossfade_loss and first.get('recall_method') == 'factory_controls_view'
                and first.get('required_reopen_view') == 'controls'
                and all(s.get('editor_layout', {}).get('view') == 'controls'
                        and (flag not in s['parameters'] if revision == FLUTE_REVISION else s['parameters'].get(flag) is True)
                        for s in (first, second)), 'Unverified Controls recall')
    else:
        require(first.get('recall_method') != 'factory_controls_view', 'Use --controls-recall')
    for state, command, write in [(first, 'load_alchemy_preset', True), (second, 'get_alchemy_state', False)]:
        require(state['state'] == 'A' and state['success'] is True and state['verified'] is True
                and state['operation'] == 'plugin.' + command and state['write_attempted'] is write
                and state['verify_source'] == 'native_alchemy_save_copy', 'Unverified Alchemy operation')
    reopened_label = check_factory_identity(first, revisions, pins)
    preset = first['loaded_preset']
    for key in ('project_ref', 'target_ref', 'instrument_ref'):
        require(all(isinstance(x[key], str) and x[key] for x in (first, second))
                and first[key] != second[key], 'Stale ' + key)
    if crossfade_loss:
        flag = f"source.a.zone.{CROSSFADE_ZONES.get(preset['sha256'], 1)}.loop_crossfade"
        require(first['parameters'].get(flag) is True and second['parameters'].get(flag) is False
                and same_json(second['parameters'], {**first['parameters'], flag: False})
                and re.fullmatch('[a-f0-9]{64}', second['sound_fingerprint'])
                and first['sound_fingerprint'] != second['sound_fingerprint'],
                'Expected only the recorded loop crossfade to be lost')
    else:
        require(first['sound_fingerprint'] == second['sound_fingerprint']
                and same_json(first['parameters'], second['parameters']), 'Reopened sound differs')
    # Logic omits the optional digest for a patch without external media.
    # Check the installed inventory independently of both returned states.
    table = Path(__file__).resolve().parents[1] / 'Sources/LogicProMCP/Instruments/AlchemyInstalledMedia.swift'
    media = dict(re.findall(r'"([a-f0-9]{64})": "([a-f0-9]{64})"', table.read_text()))
    if media.get(preset['sha256']) == hashlib.sha256(b'').hexdigest():
        for state in (first, second):
            require('sample_digest' not in state and state.get('samples') == {} and state.get('source_digests') == {},
                    'Unexpected media in a sample-free preset')
    else:
        sources = first.get('source_digests')
        require(isinstance(sources, dict) and sources and all(
            key in ('a', 'b', 'c', 'd') and isinstance(value, str) and re.fullmatch('[a-f0-9]{64}', value)
            for key, value in sources.items()), 'Invalid sample source digests')
        ordered = '\n'.join(f'{key}={sources[key]}' for key in sorted(sources))
        require(first.get('sample_digest') == hashlib.sha256(ordered.encode()).hexdigest() == second.get('sample_digest'),
                'Missing or changed sample digest')
    # Earlier sessions predate this report. Never accept it on just one side.
    if 'read_only_compatibility' in first or 'read_only_compatibility' in second:
        flags = first.get('read_only_compatibility')
        require(isinstance(flags, dict) and flags and same_json(flags, second.get('read_only_compatibility')),
                'Missing or changed playback compatibility rows')
    if 'read_only_spectral_noise_gain' in first or 'read_only_spectral_noise_gain' in second:
        gains = first.get('read_only_spectral_noise_gain')
        require(isinstance(gains, dict) and set(gains) == set('abcd')
                and all(value in ('0', '1') for value in gains.values())
                and same_json(gains, second.get('read_only_spectral_noise_gain')),
                'Missing or changed spectral noise gain flags')
    polarity = 'midi.controller_bipolar'
    if any(polarity in s.get(group, {}) for s in (first, second)
           for group in ('parameters', 'choices', 'units', 'route_destinations')):
        check_flag = runpy.run_path(str(Path(__file__).with_name('check-alchemy-review.py')))['check_controller_bipolar']
        check_flag(first)
        check_flag(second)
    timing = 'performance.time'
    if any(timing in s.get(group, {}) for s in (first, second) for group in ('parameters', 'choices', 'units')):
        check_time = runpy.run_path(str(Path(__file__).with_name('check-alchemy-review.py')))['check_performance_time']
        check_time(first)
        check_time(second)
    wheel = 'performance.mod_wheel_target'
    if any(wheel in s.get(group, {}) for s in (first, second) for group in ('parameters', 'choices', 'units')):
        # A pair must come from the same menu revision. Preserve the original
        # macro-only evidence without accepting partially populated menus.
        menu = first.get('choices', {}).get(wheel)
        current = list(range(16)) + [17]
        require(any(same_json(menu, allowed) for allowed in (list(range(8)), list(range(16)), current)),
                'Unknown wheel menu')
        readable = current + [18, 19, 21, 23, 24, 25, 26, 27] if menu == current else menu
        for s in (first, second):
            value = s['parameters'].get(wheel)
            header = s.get('read_only_performance')
            require(type(value) is int and value in readable and isinstance(header, dict)
                    and header.get('PerModWl') == str(value)
                    and same_json(s.get('choices', {}).get(wheel), menu)
                    and s.get('units', {}).get(wheel) == 'native_index',
                    'Invalid or inconsistent modulation wheel assignment')
    if 'read_only_effect_settings' in first or 'read_only_effect_settings' in second:
        setup = first.get('read_only_effect_settings')
        require(isinstance(setup, dict) and 'rack_filter_settings' in first
                and same_json(setup, second.get('read_only_effect_settings')),
                'Missing or changed read-only effect settings')
    if 'rack_filter_settings' in first or 'rack_filter_settings' in second:
        filters = first.get('rack_filter_settings')
        require(isinstance(filters, dict) and 'read_only_saved_settings' in first
                and same_json(filters, second.get('rack_filter_settings')),
                'Missing or changed rack filter settings')
    if 'read_only_saved_settings' in first or 'read_only_saved_settings' in second:
        settings = first.get('read_only_saved_settings')
        require(isinstance(settings, dict) and len(settings) == 49
                and 'read_only_midi_extensions' in first
                and same_json(settings, second.get('read_only_saved_settings')),
                'Incomplete or changed saved settings')
    if 'read_only_midi_extensions' in first or 'read_only_midi_extensions' in second:
        midi = first.get('read_only_midi_extensions')
        require(isinstance(midi, dict) and set(midi) == MIDI_KEYS
                and all(isinstance(v, str) and re.fullmatch(r'0|[1-9][0-9]{0,19}', v) and int(v) < 2**64
                        for v in midi.values())
                and same_json(midi, second.get('read_only_midi_extensions')),
                'Missing or changed MIDI extension rows')
    if 'read_only_performance' in first or 'read_only_performance' in second:
        header = first.get('read_only_performance')
        require(isinstance(header, dict) and set(header) == {'PerNum', 'PerCur', 'PerOctav', 'PerModWl', 'PerTime'}
                and header['PerNum'] in ('7', '8')
                and all(isinstance(value, str) and re.fullmatch(r'-?[0-9]+(?:\.[0-9]+)?', value)
                        for value in header.values())
                and same_json(header, second.get('read_only_performance')),
                'Missing or changed performance header')
        flags = first.get('read_only_compatibility')
        require(isinstance(flags, dict) and flags.get('LegLogN') == ['0.000'] and flags.get('LegXfad') == ['0.000'],
                'Missing native morph values')
    require(second['preset'] == reopened_label, 'Unexpected reopened setting label')
    for key in ('routes', 'samples', 'source_digests', 'read_only_pairs', 'read_only_zone_values'):
        require(key in first and key in second and same_json(first[key], second[key]),
                'Reopened state differs in ' + key)


def expected_tracks(tracks):
    return same_json([(r['track_index'], r['name']) for r in tracks['rows']],
                     [(0, 'Conductor Control'), (1, 'Conductor Lead')])


def check_render_status(run, artifact, near_silent):
    if not near_silent:
        require(run['status'] == 'completed' and run['success'] is True
                and artifact['state'] == 'A' and artifact['verified'] is True, 'Unverified bounce')
        return
    evidence = artifact['evidence']
    require(run['status'] == 'uncertain' and run['success'] is False
            and run['terminal'] is True and run['safe_to_retry'] is False
            and run['artifacts_uncertain'] == run['artifacts_total'] == 1
            and run['artifacts_verified'] == run['artifacts_failed'] == 0
            and artifact['state'] == 'B' and artifact['verified'] is False
            and artifact['bounce_fired'] is True and artifact['write_attempted'] is True
            and artifact['reason'] == 'artifact_unverified: near_silent_output'
            and evidence['verification_status'] == 'fail'
            and evidence['verification_reasons'] == ['near_silent_output'],
            'Expected a terminal near-silent bounce failure')


def check_bounce_receipt(request, project, run, artifact, near_silent):
    settings = dict(format='wav', sample_rate=48000, bit_depth=24, include_audio_tail=False,
                    range=dict(start='1.1.1.1', end='5.1.1.1'))
    require(request['confirmed'] is True and request['projects'] == [project]
            and request['artifacts'] == ['bounce'] and request['collision_policy'] == 'fail_if_exists'
            and same_json(request['bounce_settings'], settings), 'Unexpected export request')
    path = Path(artifact['path'])
    require(path.is_absolute() and '..' not in path.parts and path.suffix.lower() == '.wav'
            and str(path.parent) == request['output_root'] == run['output_root']
            and run['confirmed'] is True and run['mode'] == 'run'
            and run['collision_policy'] == 'fail_if_exists'
            and artifact['write_attempted'] is True and artifact['bounce_fired'] is True,
            'Bounce does not match the requested export')
    counts = dict(project_count=1, artifacts_total=1, artifacts_skipped=0, artifacts_failed=0,
                  artifacts_verified=int(not near_silent), artifacts_uncertain=int(near_silent))
    require(same_json({k: run[k] for k in counts}, counts), 'Inconsistent bounce totals')
    evidence = artifact['evidence']
    require(evidence['exists'] is True and evidence['source'] == 'audio_analyzer'
            and evidence['sample_rate'] == 48000 and evidence['channel_count'] == 2
            and evidence['frame_count'] == 384000 and evidence['duration_seconds'] == 8,
            'Unexpected bounce measurements')
    if not near_silent:
        require(evidence['verification_status'] == 'pass' and evidence['verification_reasons'] == [],
                'Analyzer did not verify this bounce')


MIDI_RECEIPT_FIELDS = ('verified', 'state', 'success', 'provider', 'notes', 'ppq', 'tempo_changes')


def check_phrase(midi, *, sustained=False, three_notes=False):
    require(not (sustained and three_notes), 'Conflicting MIDI fixtures')
    if three_notes:
        notes = [dict(channel=1, pitch=pitch, velocity=80, start_tick=t, end_tick=end, duration_ticks=end-t)
                 for pitch, t, end in [(48, 0, 3840), (52, 4320, 5280), (55, 5760, 6720)]]
    elif sustained:
        notes = [dict(channel=1, pitch=48, velocity=80, start_tick=0, end_tick=6720, duration_ticks=6720)]
    else:
        notes = [dict(channel=1, pitch=48, velocity=80, start_tick=t, end_tick=t+480, duration_ticks=480)
                 for t in range(0, 7680, 960)]
    require(midi['verified'] is True and midi['state'] == 'A' and midi['success'] is True
            and midi['provider'] == 'native_whole_project_smf_export' and same_json(midi['notes'], notes)
            and same_json(midi['ppq'], 480)
            and same_json(midi['tempo_changes'], [dict(microseconds_per_quarter=500000, tick=0)]),
            'Unexpected native MIDI')


def check_render(state, rows, wav, *, near_silent=False, sustained=False, three_notes=False):
    commands = [r['request']['params']['arguments']['command'] for r in rows
                if r['request']['method'] == 'tools/call']
    require(len(rows) == 4 and rows[0]['request']['method'] == 'initialize'
            and commands == ['inspect_session', 'read_track_notes', 'export_run'], 'Unexpected render sequence')
    session, midi, run = [r['response']['result']['structuredContent'] for r in rows[1:]]
    project, tracks = session['project'], session['tracks']
    require(project['status'] == 'issued' and Path(project['file_path']).name == 'Conductor Echo.logicx'
            and tracks['coverage'] == 'complete' and expected_tracks(tracks), 'Unexpected project or tracks')
    for key, ref in [('project_ref', project['project_ref']), ('target_ref', tracks['rows'][1]['track_ref'])]:
        require(state[key] == ref == midi[key] == rows[2]['request']['params']['arguments']['params'][key],
                'MIDI target mismatch')
    check_phrase(midi, sustained=sustained, three_notes=three_notes)
    job, = run['projects']
    artifact, = job['artifacts']
    check_render_status(run, artifact, near_silent)
    check_bounce_receipt(rows[3]['request']['params']['arguments']['params'], project['file_path'],
                         run, artifact, near_silent)
    require(job['identity_verified'] is True
            and job['observed_project_path'] == job['project_path'] == project['file_path']
            and artifact['kind'] == 'bounce'
            and artifact['observed_bounce_range'] == dict(start='1.1.1.1', end='5.1.1.1'),
            'Unverified project or bounce range')
    path = Path(artifact['path'])
    require(path.parent.name + '.wav' == wav.name and artifact['evidence']['file_size_bytes'] == wav.stat().st_size,
            'Wrong bounce file')
    return project['file_path'], run['run_id'], artifact['evidence']['peak_dbfs']


def check_pcm24_limits(low, high):
    # The positive rail is one code below +1 after normalization.
    require(low > -(1 << 23) and high < (1 << 23) - 1, 'Bounce reaches a PCM24 rail')


def silence_ratio(metrics):
    """Match AudioAnalyzer's three-place rounding on a 384,000-frame export."""
    frames = metrics['silent_frames']
    require(type(frames) is int and 0 <= frames <= 384000, 'Invalid silent frame count')
    return ((frames * 1000 + 192000) // 384000) / 1000


def near_silent(metrics):
    """Match AudioAnalyzer's default verification of eight-second stereo bounces."""
    import math
    ratio = silence_ratio(metrics)
    # Swift rounds to three decimal places, with ties away from zero.
    # The peak is negative. Apply the same rounding to its magnitude.
    return (math.floor(-metrics['peak_dbfs'] * 1000 + 0.5) >= 60000
            or ratio >= 0.98)


def level_bands(values):
    """Partition unweighted stereo mean square into disjoint 1 Hz bins."""
    import numpy as np
    require(values.shape == (384000, 2), 'Expected eight seconds of stereo samples')
    frames = values.reshape(8, 48000, 2)
    power = np.abs(np.fft.rfft(frames, axis=1) / 48000) ** 2
    # Only interior bins have a negative-frequency partner.
    power[:, 1:-1, :] *= 2
    stereo = power.mean(axis=2)
    require(np.allclose(stereo.sum(axis=1), (frames ** 2).mean(axis=(1, 2)), rtol=1e-10, atol=0),
            'Band energy differs from PCM')
    return dict(below_100_hz=stereo[:, :100].sum(axis=1).tolist(),
                from_100_hz=stereo[:, 100:].sum(axis=1).tolist())


def level_changes(first, reopened):
    """Signed dB change for matching seconds and for the seven others together.

    Sum linear energy before converting to dB. A silent side has no finite
    ratio. These overlapping windows never replace the full render verdict.
    """
    keys = ('below_100_hz', 'from_100_hz')
    for bands in (first, reopened):
        require(set(bands) == set(keys) and all(len(bands[k]) == 8 for k in keys)
                and all(type(x) in (int, float) and math.isfinite(x) and 0 <= x <= 1
                        for key in keys for x in bands[key]), 'Invalid one-second energy')

    def delta(a, b):
        return 10 * (math.log10(b) - math.log10(a)) if a and b else None

    def describe(a, b):
        # Sum the retained cells directly. Subtracting one loud cell from
        # the total can erase the entire contribution of a quiet tail.
        return dict(full_db=delta(math.fsum(a), math.fsum(b)),
                    by_second_db=[delta(x, y) for x, y in zip(a, b)],
                    omitting_second_db=[delta(math.fsum(a[:i] + a[i+1:]), math.fsum(b[:i] + b[i+1:]))
                                        for i in range(8)])

    def total(bands):
        return [a + b for a, b in zip(*(bands[k] for k in keys))]

    return dict(stereo=describe(total(first), total(reopened)),
                **{k: describe(first[k], reopened[k]) for k in keys})


def phrase_window(values, power):
    """Describe four seconds, keeping silence distinct from a low-frequency peak."""
    import numpy as np
    energy = np.mean(values ** 2)
    audible_bins = power.sum() > 0
    return dict(rms=float(10 * np.log10(energy)) if energy else None,
                peak=int(np.argmax(power)) * 10 if audible_bins else None,
                centroid=float(np.average(np.arange(len(power)) * 10, weights=np.sqrt(power)))
                if audible_bins else None)


def analyze_audio(path, *, include_bands=False, second_spectra=None, halves=None):
    with wave.open(str(path), 'rb') as stream:
        require(stream.getparams()[:4] == (2, 3, 48000, 384000), 'Expected 8 seconds of 48 kHz stereo PCM24')
        pcm = stream.readframes(384000)
    return analyze_pcm(pcm, include_bands=include_bands, second_spectra=second_spectra, halves=halves)


def analyze_pcm(pcm, *, include_bands=False, second_spectra=None, halves=None):
    import numpy as np
    require(len(pcm) == 384000 * 6, 'Truncated PCM24 bounce')
    raw = np.frombuffer(pcm, dtype=np.uint8).reshape(384000, 2, 3).astype(np.int32)
    signed = (raw[:, :, 0] | raw[:, :, 1] << 8 | raw[:, :, 2] << 16) << 8
    check_pcm24_limits(int(signed.min()) >> 8, int(signed.max()) >> 8)
    values = signed / 2147483648.
    require(np.all(np.sqrt((values ** 2).mean(axis=0)) > 1e-5),
            'Silent channel')
    blocks = values[:192000].reshape(40, 4800, 2)
    spectra = np.abs(np.fft.rfft(blocks * np.hanning(4800)[None, :, None], axis=1)) ** 2
    power = spectra.mean(axis=(0, 2))
    if halves is not None:
        tail = values[192000:].reshape(40, 4800, 2)
        tail_power = (np.abs(np.fft.rfft(tail * np.hanning(4800)[None, :, None], axis=1)) ** 2).mean(axis=(0, 2))
        halves.append([phrase_window(values[:192000], power), phrase_window(values[192000:], tail_power)])
    if second_spectra is not None:
        second_spectra.append(spectra.reshape(4, 10, 2401, 2).mean(axis=(1, 3)))
    require(power.sum() > 0, 'Silent analysis window')
    frequencies = np.arange(len(power)) * 10
    # One frame is silent only when BOTH channels are below -60 dBFS.
    quiet = int(np.count_nonzero((np.abs(values) < 0.001).all(axis=1)))
    metrics = dict(silent_frames=quiet, peak_dbfs=float(20*np.log10(np.abs(values).max())), pcm=hashlib.sha256(pcm).hexdigest(),
                   rms=float(10*np.log10((values ** 2).mean())), peak=int(frequencies[np.argmax(power)]),
                   centroid=float(np.average(frequencies, weights=np.sqrt(power))))
    if include_bands:
        metrics['mean_square_by_second'] = level_bands(values)
    return metrics, power


def audio(path):
    return analyze_audio(path)[0]


def peak_context(first, reopened):
    """Compare each winning 10 Hz band with the same band in the other render.

    Report relative power, not pitch. A zero-power band has no finite dB value.
    This evidence never changes the result of differences().
    """
    import math

    def measure(power, other):
        winner = max(range(len(power)), key=power.__getitem__)
        alternate = max(range(len(other)), key=other.__getitem__)
        relative = None
        if power[alternate] > 0:
            relative = 10 * (math.log10(power[alternate]) - math.log10(power[winner]))
        return dict(peak_hz=winner * 10, other_peak_hz=alternate * 10, other_peak_relative_db=relative)

    require(len(first) == len(reopened) and len(first) > 0 and max(first) > 0 and max(reopened) > 0,
            'Expected comparable non-silent spectra')
    return dict(first=measure(first, reopened), reopened=measure(reopened, first))


def peak_windows(spectra, full):
    """Locate peak changes within the original four seconds. Never rescore a pair.

    A second includes any overlapping tails and effects. The three-second
    diagnostic omits the same second on both sides without splicing PCM.
    """
    import numpy as np
    require(len(spectra) == len(full) == 2, 'Expected two spectra')
    for seconds, measured in zip(spectra, full):
        require(seconds.shape == (4, 2401) and measured.shape == (2401,)
                and np.isfinite(seconds).all() and (seconds >= 0).all()
                and np.allclose(seconds.mean(axis=0), measured, rtol=1e-12, atol=0),
                'Per-second spectrum disagrees with full measurement')

    def peak(power):
        return int(np.argmax(power)) * 10 if power.max() > 0 else None

    def compare(rows):
        a, b = map(peak, rows)
        return dict(first_hz=a, reopened_hz=b)

    return [dict(start_second=i, alone=compare([s[i] for s in spectra]),
                 omitted=compare([np.delete(s, i, axis=0).mean(axis=0) for s in spectra]))
            for i in range(4)]


def differences(a, b):
    failures = []
    if abs(a['rms'] - b['rms']) >= 1:
        failures.append('rms')
    if abs(a['peak'] - b['peak']) > 10:
        failures.append('peak')
    if b['centroid'] <= 0 or abs(a['centroid']/b['centroid'] - 1) >= 0.15:
        failures.append('centroid')
    return failures


def check_lead_solo(request, action, enabled, p, lead):
    require(request['params']['enabled'] is enabled and action['requested'] is enabled
            and action['observed'] is enabled and action['observed_before'] is (not enabled)
            and action['target_ref'] == request['params']['target_ref'] == lead
            and request['params']['project_ref'] == p['project_ref'] and same_json(action['track'], 1)
            and action['state'] == 'A' and action['verified'] is True and action['success'] is True
            and action['verification_source'] == 'ax_value', 'Unverified lead solo transition')


def check_load_chain(args, actions, project_ref, target_ref):
    initial, listing, initialized, loaded, closing, _ = actions
    preset = loaded['loaded_preset']
    identity = preset['preset_id']
    matches = [p for p in listing['presets'] if p['preset_id'] == identity]
    require(identity and len(matches) == 1 and args[4]['params']['preset_id'] == identity
            and all(matches[0][key] == preset[key] for key in ('name', 'category', 'origin')),
            'Preset request does not match a unique listed revision')
    require(args[3]['params']['confirmed'] is True and initialized['initialized'] is True
            and initialized['preset'] == 'Manual', 'Missing verified initialization')
    for request, previous in ((args[3], initial), (args[4], initialized)):
        params = request['params']
        require(params['project_ref'] == previous['project_ref'] == project_ref
                and params['target_ref'] == previous['target_ref'] == target_ref
                and previous['instrument_ref'] and params['instrument_ref'] == previous['instrument_ref']
                and previous['snapshot_hash'] and params['expected_snapshot'] == previous['snapshot_hash'],
                'Stale Alchemy write authority')
    label = BUNDLED_LABELS[preset['name']] if preset['origin'] == 'bundled' else preset['name']
    require(loaded['preset'] == closing['preset'] == label, 'Wrong native setting before close')


def controls_boundaries(logs, revision):
    """Require both sides of each observed operation, including initialization and close reads."""
    require(revision in CONTROLS_RECHECKS, 'Unexpected Controls recheck')
    views = []
    for index, operations in [(1, [(2, 'get_alchemy_state'), (4, 'initialize_alchemy'),
                                   (5, 'load_alchemy_preset'), (6, 'get_alchemy_state')]),
                              (5, [(2, 'get_alchemy_state'), (3, 'get_alchemy_state')])]:
        for position, command in operations:
            row = logs[index][position]
            state = row['response']['result']['structuredContent']
            require(state.get('operation') == 'plugin.' + command and
                    state.get('state') == 'A' and state.get('verified') is True and
                    state.get('success') is True, 'Unverified Controls boundary')
            if command == 'load_alchemy_preset':
                require(row['request']['params']['arguments']['params'].get('keep_controls_view') is True
                        and state['loaded_preset']['sha256'] == revision, 'Wrong Controls load')
            for field in ('editor_layout_before', 'editor_layout'):
                layout = state.get(field)
                require(isinstance(layout, dict) and layout.get('view') == 'controls',
                        'Missing Controls view at ' + command + ' ' + field)
                views.append(layout['view'])
    return views


def check_session_logs(logs, states, project, *, cleanup_save=None):
    """Check the two solo transitions and actual MCP sequence around a render pair."""
    sessions = _checked_sessions(logs, states, project, initial_only=False, cleanup_save=cleanup_save)
    before, after = [s['project'] for s in sessions[3:5]]
    require(after['project_epoch'] > before['project_epoch'] and after['project_ref'] != before['project_ref'],
            'Missing project change after open')


def _checked_sessions(logs, states, project, *, initial_only, cleanup_save=None):
    expected = [
        ('solo', 'save'),
        ('get_alchemy_state', 'list_alchemy_presets', 'initialize_alchemy', 'load_alchemy_preset', 'get_alchemy_state', 'save'),
        ('read_track_notes', 'export_run'),
        ('save', 'close', 'open'),
        (),
        ('get_alchemy_state', 'get_alchemy_state', 'save'),
        ('read_track_notes', 'export_run'),
        ('solo', 'save'),
    ]
    if initial_only:
        expected = expected[:3]
    if cleanup_save is not None:
        require(not initial_only, 'Unexpected cleanup save')
        expected[-1:] = [('solo',), ('save',)]
        logs = [*logs, cleanup_save]
    require(len(logs) == len(expected), 'Missing session log')
    sessions = []
    previous = None
    for i, (rows, sequence) in enumerate(zip(logs, expected)):
        require(rows and rows[0]['request']['method'] == 'initialize' and
                all(r['request']['method'] == 'tools/call' for r in rows[1:]), 'Unexpected MCP request')
        args = [r['request']['params']['arguments'] for r in rows[1:]]
        require([a['command'] for a in args] == ['inspect_session', *sequence], 'Unexpected session sequence')
        session, *actions = [r['response']['result']['structuredContent'] for r in rows[1:]]
        start, end = [datetime.fromisoformat(session['capture'][k].replace('Z', '+00:00'))
                      for k in ('began_at', 'ended_at')]
        require(start.tzinfo and start <= end and (previous is None or previous < start), 'Out-of-order sessions')
        previous = end
        p, tracks = session['project'], session['tracks']
        require(p['status'] == 'issued' and p['file_path'] == project and p['project_ref']
                and tracks['coverage'] == 'complete'
                and expected_tracks(tracks), 'Wrong session project or tracks')
        lead = tracks['rows'][1]['track_ref']
        require(lead and session['host_observation']['logic_build'] and
                (not sessions or session['host_observation'] == sessions[0]['host_observation']), 'Changed Logic build')
        for request, action in zip(args[1:], actions):
            if request['command'] == 'load_alchemy_preset' and states[0].get('recall_method') == 'factory_controls_view':
                require(request['params'].get('keep_controls_view') is True
                        and request['params']['preset_id'] == states[0]['loaded_preset']['preset_id'],
                        'Missing explicit Controls-view request')
            if request['command'] == 'save':
                require(action['state'] == 'A' and action['success'] is True and action['verified'] is True
                        and action['document_path'] == project, 'Unverified project save')
            if request['command'] == 'solo':
                check_lead_solo(request, action, i == 0, p, lead)
        if i == 8:
            prior = sessions[7]
            require(p['project_ref'] != prior['project']['project_ref']
                    and lead != prior['tracks']['rows'][1]['track_ref']
                    and tracks['rows'][1].get('is_selected') is True
                    and prior['tracks']['rows'][1].get('is_selected') is True,
                    'Missing fresh cleanup references or changed selection')
        if i in (1, 5):
            for command, action in zip(sequence[:-1], actions[:-1]):
                require(action['operation'] == 'plugin.' + command and action['success'] is True
                        and action['verified'] is True and action['state'] == 'A', 'Unverified plug-in action')
            for request, flag in ((args[1], 'open_editor'), (args[-2], 'close_editor')):
                params = request['params']
                require(params[flag] is True and params['project_ref'] == p['project_ref']
                        and params['target_ref'] == lead, 'Read requested on a different Alchemy instance')
            state = states[int(i == 5)]
            read = actions[-2]
            require(same_json(actions[-3], state) and state['project_ref'] == p['project_ref'] and state['target_ref'] == lead,
                    'Native response does not match the session')
            require(read['editor_closed'] is True
                    and read['write_attempted'] is False and read['verify_source'] == 'native_alchemy_save_copy'
                    and all(read[k] == state[k] for k in ('snapshot_hash', 'sound_fingerprint', 'project_ref', 'target_ref')),
                    'Patch changed before save')
        if i == 1:
            check_load_chain(args, actions, p['project_ref'], lead)
        if i == 3:
            close, opened = actions[-2:]
            require(same_json(args[-2]['params'], dict(confirmed=True, saving='no'))
                    and same_json(args[-1]['params'], dict(confirmed=True, path=project))
                    and close['operation'] == 'project.close' and close['success'] is True
                    and opened['operation'] == 'project.open' and opened['success'] is True
                    and opened['path'] == project, 'Missing close or open acknowledgement')
        sessions.append(session)
    return sessions


def check_initial_load(logs, state, project, view):
    """Solo, load and first bounce only. Cannot establish a reopen."""
    require(view in ('editor', 'controls') and state['editor_layout']['view'] == view,
            'Unexpected initial view')
    require(state['write_attempted'] is True and state['verify_source'] == 'native_alchemy_save_copy',
            'Unverified initial factory write')
    controls = view == 'controls'
    require((state.get('recall_method') == 'factory_controls_view') == controls,
            'Wrong load method')
    sessions = _checked_sessions(logs, [state], project, initial_only=True)
    request = logs[1][5]['request']['params']['arguments']['params']
    require(request.get('keep_controls_view', False) is controls, 'Wrong view request')
    return sessions


def audio_failures(a, b, *, near_silent, blocked, repeats=None):
    """Include the verified exporter refusal even when two quiet renders match."""
    failures = differences(a, b)
    if near_silent:
        failures.append("near_silent_output")
    if blocked and not failures:
        # A passing anchor pair can hide a failing repeat. Preserve the actual
        # pair verdict and require a measured failure in the verified series.
        require(repeats and any(row['checks'] for rows in repeats['including_anchors'].values()
                                for row in rows), 'Blocked Controls revision requires a documented audio failure')
    return failures


def parse_args(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    for stage in ('first', 'reopened'):
        parser.add_argument(stage, nargs=3, type=Path, metavar='FILE')
    parser.add_argument('--cleanup-save', type=Path,
                        help='Separate verified save after a disconnect following verified solo release')
    parser.add_argument('--session-logs', type=Path, nargs=6, metavar='JSONL',
                        help='Solo on, load, project cycle, ready, reopened read and solo off logs')
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--controls-recall', action='store_true',
                      help='Check a Controls-only factory recall, including the opt-in and original fingerprint.')
    mode.add_argument('--crossfade-loss', action='store_true',
                        help='Audit a recorded crossfade loss. A confirmed failure still returns 1.')
    parser.add_argument('--sustained-diagnostic', action='store_true',
                        help='Audit a seven-second note separately in Editor or Controls. Never qualifies a factory preset.')
    silence = parser.add_mutually_exclusive_group()
    for flag, sides in [('--near-silent', (True, True)), ('--near-silent-first', (True, False)),
                        ('--near-silent-reopened', (False, True))]:
        silence.add_argument(flag, dest='near_silent', action='store_const', const=sides,
                             default=(False, False), help='Audit only the indicated near-silent failures. '
                             'A confirmed failure on either side returns 1.')
    parser.add_argument('--controls-exports', type=Path, nargs=2, metavar=('FIRST', 'REOPENED'),
                        help='Two independent native ACP files required for Controls recall')
    parser.add_argument('--native-exports', type=Path, nargs=2, metavar=('FIRST', 'REOPENED'),
                        help='Check both native patch copies against the MIDI extension reports')
    for stage in ('before', 'after'):
        parser.add_argument('--repeat-' + stage, nargs='+', type=Path, metavar='FILE',
                            help='Existing-document series log followed by its WAVs in order. Diagnostic only.')
    parser.add_argument('--repeat-after-resume', type=Path,
                        help='Complete reconnect log after an interrupted reopened Editor calibration')
    parser.add_argument('--variation', action='store_true',
                        help='Collect a restricted revision for independent variation review')
    parser.add_argument('--phrase-halves', action='store_true',
                        help='Compare the first four notes with the last four within each bounce. Diagnostic only.')
    parser.add_argument('--level-bands', action='store_true',
                        help='Report one-second stereo energy below and from 100 Hz separately')
    args = parser.parse_args(argv)
    if args.phrase_halves and args.sustained_diagnostic:
        parser.error('--phrase-halves requires the eight-note fixture')
    return args


def check_sustained_source(args, states, records):
    """Only change note duration and repetition relative to a measured quiet pair."""
    first, second = states
    require(not args.crossfade_loss and args.session_logs and (args.native_exports or args.controls_exports),
            'Sustained diagnostic requires session logs and independent native exports')
    original = records.get(first['preset'])
    require(original and original['native_match'] is True and original['session_logs_checked'] is True
            and original['failed_audio_checks'] == ['near_silent_output']
            and original['revision'] == first['loaded_preset']['sha256']
            and original['sound'] == first['sound_fingerprint'] == second['sound_fingerprint'],
            'Expected the same near-silent factory sound')
    view = 'controls' if args.controls_recall else 'editor'
    require(all(s.get('editor_layout', {}).get('view') == view for s in states),
            'Unexpected sustained diagnostic view')


def main():
    args = parse_args()
    require(args.controls_recall == bool(args.controls_exports), 'Supply --controls-exports with --controls-recall')
    coverage = runpy.run_path(str(Path(__file__).with_name('check-alchemy-coverage.py')))
    revisions, pins = coverage['reference_tables']()
    pairs = [args.first, args.reopened]
    first, second = states = [json.loads(s.read_text()) for s, _, _ in pairs]
    if args.sustained_diagnostic:
        records = coverage['current_records'](coverage['reviewed_rechecks']())
        # Verify the original measurements and derive the view from the reviewed
        # revision table, independent of the requested diagnostic mode.
        statuses = {}
        coverage['render'](coverage['from_page'](coverage['PAGE'].read_text()),
                           (coverage['DOCS'] / coverage['RESULTS']).read_text(),
                           records=records, statuses=statuses)
        check_sustained_source(args, states, records)
        expected = 'changed' if args.controls_recall else 'matched'
        require(statuses.get(first['loaded_preset']['sha256']) == (expected, 'failed'),
                'Diagnostic does not match original factory view')
    if args.crossfade_loss:
        pins = coverage['crossfade_losses']()
    if args.controls_recall:
        require(args.session_logs, 'Controls recall requires the complete session logs')
        # A disabled revision can still have an auditable negative pair.
        # Never report a passing Controls result for one.
        pins = coverage['crossfade_losses']()
    compare_state(first, second, revisions, pins, crossfade_loss=args.crossfade_loss,
                  controls_recall=args.controls_recall)
    require(not (args.native_exports and args.controls_exports), 'Supply only one native export pair')
    exports = args.native_exports or args.controls_exports
    raw_exports = [path.read_bytes() for path in exports or []]
    for raw, state in zip(raw_exports, states):
        check_performance_banks(raw, state)
    export_hashes = [hashlib.sha256(raw).hexdigest() for raw in raw_exports]
    if exports and not args.crossfade_loss:
        check_native_bytes(*raw_exports)
    if args.controls_recall:
        check_controls_copies(first, second, args.controls_exports)
    if args.native_exports or 'read_only_midi_extensions' in first:
        require('read_only_midi_extensions' in first, 'These logs predate MIDI extension readback')
        check_midi_copies(states, exports)
        review = runpy.run_path(str(Path(__file__).with_name('check-alchemy-review.py')))
        for path, state in zip(exports, states):
            review['compare_readback'](path.read_bytes(), state)
    three_notes = first['loaded_preset']['sha256'] in coverage['three_note_revisions']()
    if args.variation:
        restricted = runpy.run_path(str(Path(__file__).with_name('check-alchemy-restricted-audio.py')))
        original = restricted['restricted']().get(first['loaded_preset']['sha256'])
        require(original and original['preset'] == first['preset']
                and original['sound'] == first['sound_fingerprint']
                and args.session_logs and exports and not args.crossfade_loss
                and not args.level_bands and not args.phrase_halves and not any(args.near_silent)
                and args.controls_recall == (original['revision'] in CONTROLS_RECHECKS)
                and args.sustained_diagnostic == (original.get('failed_audio_checks') == ['near_silent_output']),
                'Unexpected variation revision, view, MIDI or evidence')
    if three_notes:
        require(not args.phrase_halves and not args.sustained_diagnostic,
                'This revision requires the original three-note phrase')
    receipts = [[json.loads(row) for row in log.read_text().splitlines()] for _, log, _ in pairs]
    (p, one, peak_a), (q, two, peak_b) = [
        check_render(state, rows, wav, near_silent=silent, sustained=args.sustained_diagnostic,
                     three_notes=three_notes)
        for state, rows, (_, _, wav), silent in zip(states, receipts, pairs, args.near_silent)]
    require(p == q and one and two and one != two and not args.first[2].samefile(args.reopened[2]),
            'Expected two separate render runs of the same project')
    if args.cleanup_save:
        require(args.session_logs and args.variation and args.repeat_before and args.repeat_after,
                'Separate cleanup save requires a complete variation series')
    if args.session_logs:
        on, load, cycle, ready, read, off = args.session_logs
        paths = [on, load, args.first[1], cycle, ready, read, args.reopened[1], off]
        logs = [[json.loads(row) for row in path.read_text().splitlines()] for path in paths]
        cleanup = ([json.loads(row) for row in args.cleanup_save.read_text().splitlines()]
                   if args.cleanup_save else None)
        check_session_logs(logs, states, p, cleanup_save=cleanup)
    seconds = []
    halves = [] if args.phrase_halves else None
    (a, first_power), (b, reopened_power) = [
        analyze_audio(wav, include_bands=args.level_bands, second_spectra=seconds, halves=halves)
        for _, _, wav in pairs]
    require(abs(a['peak_dbfs'] - peak_a) <= .001 and abs(b['peak_dbfs'] - peak_b) <= .001,
            'WAV peak disagrees with export evidence')
    for metrics, rows in zip((a, b), receipts):
        job, = rows[3]['response']['result']['structuredContent']['projects']
        artifact, = job['artifacts']
        reported = artifact['evidence']['silence_ratio']
        require(type(reported) in (int, float) and reported == silence_ratio(metrics),
                'WAV silent frame ratio disagrees with export evidence')
    require((near_silent(a), near_silent(b)) == args.near_silent,
            'PCM silence does not match the declared export failures')
    blocked = args.controls_recall and first['loaded_preset']['sha256'] not in coverage['controls_recall_sounds']()
    resume = None
    if args.repeat_after_resume:
        require(args.variation and args.native_exports and args.repeat_before and args.repeat_after
                and not args.controls_recall, 'Reconnect requires Editor variation logs')
        resume = [json.loads(row) for row in args.repeat_after_resume.read_text().splitlines()]
        require(resume, 'Empty reconnect log')
    repeat_result = None
    if args.repeat_before or args.repeat_after:
        require(args.repeat_before and args.repeat_after and args.session_logs and exports
                and (args.variation or not args.sustained_diagnostic) and not args.crossfade_loss and not any(args.near_silent),
                'Repeat comparison requires two series, native exports and standard session evidence')
        audit = runpy.run_path(str(Path(__file__).with_name('check-alchemy-render-series.py')))
        repeats = [([json.loads(row) for row in log.read_text().splitlines()], files)
                   for log, *files in (args.repeat_before, args.repeat_after)]
        result = audit['repeat_sessions'](logs, states, repeats, [args.first[2], args.reopened[2]],
                                          three_notes=three_notes, sustained=args.sustained_diagnostic, after_resume=resume)
        result['including_anchors'] = audit['all_comparisons'](result['before'], result['after'], anchors=(a, b))
        repeat_result = result
    failures = audio_failures(a, b, near_silent=any(args.near_silent),
                              blocked=blocked and not args.sustained_diagnostic and not args.variation, repeats=repeat_result)
    report = dict(preset=first['preset'], revision=first['loaded_preset']['sha256'],
                  sound=first['sound_fingerprint'], native_match=not args.crossfade_loss,
                  session_logs_checked=bool(args.session_logs), first=a, reopened=b, failed_audio_checks=failures)
    if three_notes:
        report['original_midi'] = [{key: rows[2]['response']['result']['structuredContent'][key]
                                    for key in MIDI_RECEIPT_FIELDS} for rows in receipts]
    if (report['revision'] in CONTROLS_RECHECKS and not failures and not args.sustained_diagnostic
            and not args.crossfade_loss and not blocked):
        require(args.controls_recall and args.session_logs, 'Expected verified Controls session')
        report['controls_views'] = controls_boundaries(logs, report['revision'])
    if args.phrase_halves:
        report['phrase_halves'] = dict(first=halves[0], reopened=halves[1])
    if args.level_bands:
        report['mean_square_by_second'] = {name: data.pop('mean_square_by_second')
                                           for name, data in [('first', a), ('reopened', b)]}
        report['level_changes'] = level_changes(**report['mean_square_by_second'])
    if exports:
        require(export_hashes == [hashlib.sha256(path.read_bytes()).hexdigest() for path in exports],
                'Native exports changed during inspection')
        report['native_exports'] = export_hashes
    if args.sustained_diagnostic:
        report.update(diagnostic='sustained_7s', factory_qualified=False, controls_blocked=blocked)
    if 'peak' in failures:
        report['peak_context'] = peak_context(first_power, reopened_power)
        report['peak_context']['windows'] = peak_windows(seconds, [first_power, reopened_power])
    if repeat_result is not None:
        if blocked:
            report['controls_blocked'] = True
        report.update(diagnostic='repeat_sessions', factory_qualified=False, repeat_sessions=repeat_result)
    if args.variation:
        policy = runpy.run_path(str(Path(__file__).with_name('check-alchemy-variation.py')))
        files = [args.first[2], args.reopened[2]]
        metrics = [a, b]
        ids = [one, two]
        if repeat_result:
            for idx, side in enumerate(('before', 'after')):
                rows, wavs = repeats[idx]
                require(len(wavs) == 4, 'Variation requires four repeats per side')
                files.extend(wavs)
                metrics.extend(repeat_result[side])
                ids.extend(audit['export_ids'](rows, resume if idx else None))
        if args.controls_recall:
            report['controls_views'] = controls_boundaries(logs, report['revision'])
        report.update(diagnostic='variation_input', factory_qualified=False,
                      variation=dict(runs=ids, sustained=args.sustained_diagnostic,
                          bands=[policy['band_power'](w, m, globals()) for w, m in zip(files, metrics)],
                          original_checks=differences(a,b)))
        if args.sustained_diagnostic:
            report['held_midi'] = [{key: rows[2]['response']['result']['structuredContent'][key]
                                    for key in MIDI_RECEIPT_FIELDS} for rows in receipts]
        print(json.dumps(report, indent=2))
        return 1
    print(json.dumps(report, indent=2))
    return int(bool(args.repeat_before) or args.sustained_diagnostic or args.crossfade_loss or bool(failures))


if __name__ == '__main__':
    raise SystemExit(main())
