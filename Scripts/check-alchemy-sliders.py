"""Join independent Controls readbacks by Logic ID, keeping the original observations intact."""
import argparse
import csv
from decimal import Decimal
import io
from pathlib import Path
import re
import sys

DOCS = Path(__file__).resolve().parents[1] / 'docs/conductor'
OUTPUT = DOCS / 'alchemy-slider-evidence.csv'
EDIT_TABLES = (
    'source', 'engine', 'arp', 'analysis', 'symmetry', 'performance', 'tuning', 'playback',
    'morph-filter', 'master-modulation', 'follower', 'global-arp', 'oscillator', 'sync', 'pitch-sampler',
)


def read_table(name):
    with (DOCS / f'alchemy-{name}.csv').open(encoding='utf-8', newline='') as source:
        return list(csv.DictReader(source))


def observation(value, tick):
    if not re.fullmatch(r'0|[1-9][0-9]{0,4}', tick) or int(tick) > 10000 or Decimal(value) * 10000 != int(tick):
        raise ValueError('Slider does not match the patch value')
    return tick


def controls_label(label, path):
    # Logic abbreviates some automation names and omits the source letter
    # on all twelve filter banks. Bind the Controls row to the actual source.
    source = re.fullmatch(r'source\.([a-d])\.(.+)', path)
    if not source:
        return label
    letter, field = source.groups()
    if re.fullmatch(r'filter\.[123]\.(cutoff|resonance|drive)', field):
        return label.replace('Filt ', 'Filter ') + ' ' + letter.upper()
    aliases = {
        'level': 'Volume',
        'noise.high_pass': 'Noise Low Cut',
        'noise.low_pass': 'Noise High Cut',
        'granular.random_pan': 'Granular Random Pan',
        'granular.random_time': 'Granular Random Time',
        'formant.analysis.key_tracking': 'Formant Ana Key Track',
        'formant.analysis.centre': 'Formant Ana Center',
        'formant.synthesis.centre': 'Formant Synth Center',
        'formant.synthesis.select': 'Formant Synth Vowel',
    }
    return aliases[field] + ' ' + letter.upper() if field in aliases else label


def combine(inventory, tables):
    by_id = {}
    paths = set()
    for row in inventory:
        key = int(row['Logic ID'])
        path = row['Candidate patch parameter']
        if key in by_id or path in paths:
            raise ValueError('Duplicate Logic ID or patch parameter')
        paths.add(path)
        edits = []
        tick = row['Controls slider']
        if row['Observation'] == 'Matching value':
            observation(row['Observed patch value'], tick)
            # Only these 195 values were changed in the original two-edit run.
            if re.fullmatch(r'(lfo|envelope|sequencer)\.([2-9]|1[0-6])\..+', path):
                edits.append('automation')
        elif row['Observation'] != 'Patch only' or tick:
            raise ValueError('Inconsistent initial observation')
        by_id[key] = [row['Logic name'], path, edits, tick]
    for name, rows in tables:
        seen = set()
        for row in rows:
            key = int(row['Logic ID'])
            if key not in by_id or key in seen:
                raise ValueError('Unexpected or repeated Logic ID in ' + name)
            seen.add(key)
            label, path, edits, _ = by_id[key]
            if (row['Logic name'], row['Patch parameter']) != (label, path):
                raise ValueError('Changed binding for ' + path)
            if row.get('Controls label') != controls_label(label, path):
                raise ValueError('Changed Controls label for ' + path)
            by_id[key][3] = observation(row['Edited value'], row['Reopened slider'])
            edits.append(name)
    for key, (label, path, edits, tick) in sorted(by_id.items()):
        if not tick:
            raise ValueError('No independent slider for ' + path)
        yield (key, label, path, 'Edited' if edits else 'Value only', ', '.join(edits) or 'automation', tick)


def render():
    text = io.StringIO()
    writer = csv.writer(text, lineterminator='\n')
    writer.writerow(('Logic ID', 'Logic name', 'Patch parameter', 'Slider evidence', 'Source tables', 'Last listed slider'))
    writer.writerows(combine(read_table('automation'), [(k, read_table(k + '-readback')) for k in EDIT_TABLES]))
    return text.getvalue()


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--update', action='store_true', help='Rebuild the slider evidence table')
    args = parser.parse_args()
    expected = render()
    if args.update:
        OUTPUT.write_text(expected, encoding='utf-8')
    elif OUTPUT.read_text(encoding='utf-8') != expected:
        sys.exit('Slider evidence changed. Review the source tables before running with --update.')
