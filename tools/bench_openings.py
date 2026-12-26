#!/usr/bin/env python3
"""How much an opening choice is worth: the same scripted player with one thing changed.

Every row plays the economy of seat 0 alone (the rival does nothing) through the
normal prices, walks and queues, so the difference to the first row is the price
of that choice. See tools/bench_openings.gd for the options.

  GODOT_BIN=... python3 tools/bench_openings.py --seeds 1610,1611 --out /tmp/openings.json
  GODOT_BIN=... python3 tools/bench_openings.py --only split --seconds 180
"""
from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import statistics
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
BASE = {'split': [0.7, 0.3, 0.0], 'villagers': 24, 'camp_at': 25.0, 'farms_at': 45.0, 'farms': 8, 'barracks': 4}
ROWS = {
    'base': {},
    'start all food': {'start': [8, 0, 0]},
    'start 4 food 4 wood': {'start': [4, 4, 0]},
    'start 2 food 6 wood': {'start': [2, 6, 0]},
    'split 50/50': {'split': [0.5, 0.5, 0.0]},
    'split 60/40': {'split': [0.6, 0.4, 0.0]},
    'split 60/25/15': {'split': [0.6, 0.25, 0.15]},
    'split 85/15': {'split': [0.85, 0.15, 0.0]},
    'villagers stop at 8': {'villagers': 8},
    'villagers stop at 12': {'villagers': 12},
    'villagers stop at 16': {'villagers': 16},
    'villagers stop at 32': {'villagers': 32},
    'pause 20 s': {'pause': [10.0, 30.0]},
    'pause 40 s': {'pause': [10.0, 50.0]},
    'no camp': {'camp_at': -1.0},
    'camp at once': {'camp_at': 0.0},
    'no farms while food is left': {'farms_at': -1.0},
    '14 farms from 0:30': {'farms_at': 30.0, 'farms': 14},
    'one barracks': {'barracks': 1},
    'army after 16 villagers': {'army_from': 16},
    'army after 24 villagers': {'army_from': 24},
    'age II saved from 0:01': {'age_at': 1.0, 'age_first': True},
    'age II saved from 0:45': {'age_at': 45.0, 'age_first': True},
    'age II saved from 1:30': {'age_at': 90.0, 'age_first': True},
}

parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
parser.add_argument('--seeds', default='1610')
parser.add_argument('--only', default='', help='rows whose name holds this text, and the base')
parser.add_argument('--rows', default='', help='JSON object of further rows, instead of the built-in ones')
parser.add_argument('--seconds', type=float, default=300)
parser.add_argument('--jobs', type=int, default=4)
parser.add_argument('--project', type=Path, default=ROOT, help='another working copy, to compare numbers')
parser.add_argument('--out', type=Path, default=None)
args = parser.parse_args()


def run(name: str, seed: int) -> tuple[str, dict]:
    rows = json.loads(args.rows) if args.rows else ROWS
    with tempfile.TemporaryDirectory(prefix='openings-') as home:
        output = Path(home) / 'row.json'
        options = {**BASE, **rows.get(name, {}), 'seed': seed, 'seconds': args.seconds, 'output': str(output)}
        environment = {**os.environ, 'HOME': home, 'XDG_DATA_HOME': home, 'XDG_CONFIG_HOME': home}
        done = subprocess.run([os.environ.get('GODOT_BIN', 'godot'), '--headless', '--fixed-fps', '60', '--path', str(args.project),
                               'res://tools/bench_openings.tscn', '--', '--options=' + json.dumps(options)],
                              env=environment, capture_output=True, text=True, timeout=600)
        if not output.exists():
            raise SystemExit(f'{name}: no result\n{done.stdout[-2000:]}{done.stderr[-2000:]}')
        return name, json.loads(output.read_text())


names = ['base'] + [name for name in (json.loads(args.rows) if args.rows else ROWS) if name != 'base' and args.only in name]
with ThreadPoolExecutor(args.jobs) as pool:
    results = list(pool.map(lambda job: run(*job), [(name, int(seed)) for name in names for seed in args.seeds.split(',')]))
if args.out:
    args.out.write_text(json.dumps(results))
moments = [second for second in (60, 120, 180, 240, 300) if second <= args.seconds]
print('villagers/soldiers, gathered so far, bank food+wood'.rjust(60))
print('row'.ljust(30) + ''.join(f'{second // 60}:{second % 60:02d}'.rjust(24) for second in moments) + '  Age II')
for name in names:
    runs = [result for row, result in results if row == name]
    line = name.ljust(30)
    for second in moments:
        at = [next(row for row in result['rows'] if row['t'] == second) for result in runs]
        mean = lambda pick: statistics.fmean(pick(row) for row in at)
        line += f"{mean(lambda r: r['villagers']):.0f}/{mean(lambda r: r['soldiers']):.0f} {mean(lambda r: sum(r['gathered'].values())):5.0f} {mean(lambda r: r['bank']['food']):4.0f}+{mean(lambda r: r['bank']['wood']):.0f}".rjust(24)
    ages = [result['age_time'] for result in runs]
    print(line + (f"  {statistics.fmean(ages):.0f} s" if min(ages) > 0 else ''))
    worked: dict = {}
    for result in runs:
        for source, (seconds, amount) in result['yields'].items():
            total = worked.setdefault(source, [0, 0])
            total[0] += seconds
            total[1] += amount
    print('    a minute for one villager: ' + ', '.join(f'{source} {amount / seconds * 60:.0f}' for source, (seconds, amount) in sorted(worked.items()) if seconds > 60))
