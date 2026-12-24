#!/usr/bin/env python3
"""Ten matches in which nobody touches anything after the opening: how long villagers stand about.

  GODOT_BIN=... python3 tools/villagers_at_work.py --difficulty 0 --jobs 3 --out output/before.json
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
parser.add_argument('--matches', type=int, default=10)
parser.add_argument('--difficulty', type=int, default=0)
parser.add_argument('--seed-base', type=int, default=3100)
parser.add_argument('--jobs', type=int, default=3)
parser.add_argument('--out', type=Path, required=True)
args = parser.parse_args()


def play(index: int) -> dict:
    with tempfile.TemporaryDirectory() as home:
        report = Path(home) / 'report.json'
        command = [os.environ.get('GODOT_BIN', 'godot'), '--headless', '--fixed-fps', '60', '--path', str(ROOT), 'res://tools/probe_villagers_at_work.tscn', '--',
                   f'--seed={args.seed_base + index}', f'--map={index % 3}', f'--civ={index % 3}', f'--difficulty={args.difficulty}', f'--output={report}']
        done = subprocess.run(command, capture_output=True, text=True, env={**os.environ, 'HOME': home}, timeout=1500)
        if not report.exists():
            raise SystemExit(done.stdout[-2000:] + done.stderr[-2000:])
        lines = (done.stdout + done.stderr).splitlines()
        wrong = [' '.join(lines[at:at + 2]) for at, line in enumerate(lines) if 'SCRIPT ERROR' in line]
        errors = len(wrong)
        print('\n'.join(sorted(set(wrong))), end='\n' if wrong else '')
        return {**json.loads(report.read_text()), 'errors': errors}


with ThreadPoolExecutor(args.jobs) as pool:
    rows = list(pool.map(play, range(args.matches)))
args.out.write_text(json.dumps(rows))
total = {key: sum(row[key] for row in rows) for key in ('all', 'idle', 'hiding', 'deaths', 'near_enemies', 'errors')}
for index, row in enumerate(rows):
    print(f"{args.seed_base + index}: end {row['end']:.0f}  villagers {row['villagers']}  idle {row['idle']:.0f} of {row['all']:.0f} s ({row['idle'] / max(1, row['all']):.0%})"
          f"  hiding {row['hiding']:.0f}  deaths {row['deaths']}  farms {row['farms']}  gathered {row['gathered']}  stock {row['stock']}")
gathered = sum(sum(row['gathered'].values()) for row in rows)
print(f"ALL: idle {total['idle']:.0f} of {total['all']:.0f} villager seconds ({total['idle'] / total['all']:.1%}), hiding {total['hiding']:.0f}, near enemies {total['near_enemies']:.0f}, deaths {total['deaths']}, gathered {gathered}, script errors {total['errors']}")
