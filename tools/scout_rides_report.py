#!/usr/bin/env python3
"""Rides of the player's Scout in solo matches where the player does nothing.

  GODOT_BIN=... python3 tools/scout_rides_report.py --out output/scouts --maps 0,1,2 --seeds 100-104

Prints when he found what and how often he died. Draws each ride
over its map as SVG: blue to red is time, a thick line leads sheep, a cross is a death.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import statistics
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
parser.add_argument('--out', type=Path, required=True)
parser.add_argument('--maps', default='0,1,2')
parser.add_argument('--seeds', default='100-104')
parser.add_argument('--seconds', type=float, default=480)
parser.add_argument('--difficulty', type=int, default=1)
parser.add_argument('--jobs', type=int, default=2)
parser.add_argument('--draw-seconds', type=float, default=300)
args = parser.parse_args()
first, _, last = args.seeds.partition('-')
args.out.mkdir(parents=True, exist_ok=True)
godot = os.environ.get('GODOT_BIN', '/Applications/Godot.app/Contents/MacOS/Godot')


def run(case):
    kind, seed = case
    path = (args.out / f'map{kind}-seed{seed}.json').resolve()
    path.unlink(missing_ok=True)
    with tempfile.TemporaryDirectory() as home:
        environment = dict(os.environ, HOME=home, XDG_DATA_HOME=home, XDG_CONFIG_HOME=home)
        log = subprocess.run([godot, '--headless', '--fixed-fps', '60', '--path', str(ROOT), 'res://tools/probe_scout_rides.tscn', '--',
                              f'--map={kind}', f'--seed={seed}', f'--difficulty={args.difficulty}', f'--max-seconds={args.seconds}', f'--output={path}'],
                             env=environment, capture_output=True, text=True)
    path.with_suffix('.log').write_text(log.stdout + log.stderr)
    data = json.loads(path.read_text())
    data['errors'] = (log.stdout + log.stderr).count('SCRIPT ERROR')
    return data


def draw(data, path):
    colors = {0: '#8fb573', 1: '#4b7fd0', 2: '#48703f', 3: '#e0b83a', 4: '#c0566a', 5: '#9c9886', 6: '#b9a58a'}
    size = len(data['tiles'])
    parts = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{size * 8}" height="{size * 8}" viewBox="0 0 {size} {size}">', f'<rect width="{size}" height="{size}" fill="#8fb573"/>']
    for y, row in enumerate(data['tiles']):
        parts += [f'<rect x="{x}" y="{y}" width="1.05" height="1.05" fill="{colors[tile]}"/>' for x, tile in enumerate(row) if tile in range(1, 7)]
    parts += [f'<circle cx="{x}" cy="{y}" r="2" fill="none" stroke="{color}" stroke-width=".6"/>' for (x, y), color in zip(data['spawns'], ('white', 'black'))]
    parts += [f'<circle cx="{x}" cy="{y}" r="1.5" fill="none" stroke="#ff9d2e" stroke-width=".5"/>' for x, y, *_ in data['shrines']]
    rows = [row for row in data['path'] if row[0] <= args.draw_seconds]
    for before, (time, x, y, _, sheep, _) in zip(rows, rows[1:]):
        share = int(255 * time / args.draw_seconds)
        if abs(before[1] - x) + abs(before[2] - y) < 8:
            parts.append(f'<line x1="{before[1]}" y1="{before[2]}" x2="{x}" y2="{y}" stroke="rgb({share},0,{255 - share})" stroke-width="{.8 if sheep else .35}" stroke-linecap="round"/>')
        if time % 30 == 0:
            parts.append(f'<text x="{x}" y="{y}" font-size="2.2" font-family="Helvetica">{int(time) // 60}:{int(time) % 60:02d}</text>')
    parts += [f'<path d="M{x - 1} {y - 1}l2 2m0 -2l-2 2" stroke="red" stroke-width=".6"/>' for time, x, y in data['deaths'] if time <= args.draw_seconds]
    path.write_text('\n'.join(parts + ['</svg>']))


cases = [(int(kind), seed) for kind in args.maps.split(',') for seed in range(int(first), int(last or first) + 1)]
with ThreadPoolExecutor(args.jobs) as pool:
    results = list(pool.map(run, cases))
print('map seed | sheep home, all | site  shrines    town | seen 2:00 4:00 6:00 | nearest town / its range | stood | deaths | us/frame')
for (kind, seed), data in zip(cases, results):
    sites = data['sites']
    print(f"{kind} {seed} | {data['sheep_home']:5.0f} {data['sheep_all']:5.0f} | {sites.get('0', -1):4.0f} {sites.get('1', -1):4.0f} {sites.get('2', -1):4.0f} {data['town']:6.0f} | "
          + ' '.join(f"{data['share'].get(key, 0):.0%}" for key in ('120', '240', '360'))
          + f" | {data['nearest_town']:.2f} | {data['stood']:.0f} | {[(d[0], d[1], d[2]) for d in data['deaths']]} | {data['usec'] / data['frames']:.1f}" + (' ERRORS' if data['errors'] else ''))
    draw(data, args.out / f'map{kind}-seed{seed}.svg')
middle = lambda values: statistics.median([value for value in values if value >= 0] or [-1])
print('median: first sheep', middle([d['sheep_home'] for d in results]), 'site', middle([d['sites'].get('0', -1) for d in results]),
      'town', middle([d['town'] for d in results]), 'deaths', sum(len(d['deaths']) for d in results), 'in', len(results))
