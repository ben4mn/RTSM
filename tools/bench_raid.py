#!/usr/bin/env python3
"""Four Horsemen on eight woodcutters 20 tiles from home (tools/bench_raid.gd).

  GODOT_BIN=/path/to/godot python3 tools/bench_raid.py --seeds 8 --jobs 4 [--modes alone:no,tower:hit]

Values in food + wood + gold: a villager 50, a Horseman and a Warrior at their
price. "raider" is what the raider gained: loot + what the defender lost - his dead.
"""
import argparse, json, os, statistics, subprocess, tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RIDER, WARRIOR, VILLAGER = 95, 70, 50
parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
parser.add_argument("--seeds", type=int, default=8)
parser.add_argument("--jobs", type=int, default=2)
parser.add_argument("--modes", default="alone:no,alone:hit,alone:sight,warriors:no,warriors:hit,warriors:sight,tower:no,tower:hit,tower:sight")
parser.add_argument("--raiders", type=int, default=0, help="1: with the plan Raiders")
args = parser.parse_args()


def run(job):
    mode, seed = job
    with tempfile.TemporaryDirectory() as home:
        out = Path(home) / "row.json"
        env = dict(os.environ, HOME=home, XDG_DATA_HOME=home, GODOT_AUDIO_DRIVER="Dummy")
        done = subprocess.run([os.environ.get("GODOT_BIN", "godot"), "--headless", "--fixed-fps", "60", "--path", str(ROOT), "res://tools/bench_raid.tscn", "--",
                               f"--mode={mode.split(':')[0]}", f"--bell={mode.split(':')[1]}", f"--seed={seed}", f"--raiders={args.raiders}", f"--out={out}"], env=env, capture_output=True, text=True)
        errors = [line for line in (done.stdout + done.stderr).splitlines() if "ERROR" in line]
        if errors:
            print(mode, seed, *errors[:4], sep="\n  ")
        return json.loads(out.read_text()) if out.exists() else None


jobs = [(mode, 101 + seed) for mode in args.modes.split(",") for seed in range(args.seeds)]
with ThreadPoolExecutor(args.jobs) as pool:
    rows = [row for row in pool.map(run, jobs) if row]
print(f"{'mode':16}{'runs':>5}{'tiles':>7}{'villagers':>11}{'riders':>8}{'guards':>8}{'camps':>7}{'loot':>7}{'secs':>6}{'lit':>6}{'hit':>6}{'raider':>8}")
for mode in args.modes.split(","):
    of = [row for row in rows if row["mode"] == mode.replace(":", ", bell ")]
    if not of:
        continue
    mean = lambda pick: statistics.mean(map(pick, of))
    loot = lambda row: sum(row["loot"][kind] for kind in ("food", "wood", "gold"))
    gain = lambda row: loot(row) + row["villagers_lost"] * VILLAGER + row["guards_lost"] * WARRIOR - row["riders_lost"] * RIDER
    print(f"{mode:16}{len(of):5}{mean(lambda r: r['tiles']):7.1f}{mean(lambda r: r['villagers_lost']):11.1f}{mean(lambda r: r['riders_lost']):8.1f}{mean(lambda r: r['guards_lost']):8.1f}"
          f"{mean(lambda r: r['loot']['buildings']):7.1f}{mean(loot):7.0f}{mean(lambda r: r['seconds']):6.0f}{mean(lambda r: r['lit']):6.1f}{mean(lambda r: r['first_hit']):6.1f}{mean(gain):+8.0f}")
