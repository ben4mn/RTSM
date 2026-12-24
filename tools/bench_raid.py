#!/usr/bin/env python3
"""A raid on eight woodcutters near home (tools/bench_raid.gd).

  GODOT_BIN=/path/to/godot python3 tools/bench_raid.py --seeds 8 --jobs 4 [--modes riders4:alone:no,warriors5:tower:hit]

"in 20 s": villagers killed, raiders lost and buildings set on fire so long after
the raiders reached the crew. The rest is the whole raid. Values in food + wood + gold:
a villager 50, soldiers at their price. "raider" is what the raider gained: loot +
what the defender lost - his dead.
"""
import argparse, json, os, statistics, subprocess, tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PRICE, WARRIOR, VILLAGER = {"riders": 95, "warriors": 70, "archers": 75}, 70, 50
parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
parser.add_argument("--seeds", type=int, default=8)
parser.add_argument("--jobs", type=int, default=2)
parser.add_argument("--modes", default="riders4:alone:no,warriors5:alone:no,archers4:alone:no,riders4:alone:5,warriors5:alone:5,riders4:alone:sight,riders4:warriors:no,warriors5:warriors:no,riders4:tower:no")
parser.add_argument("--raiders", type=int, default=0, help="1: with the plan Raiders")
parser.add_argument("--tiles", type=int, default=10, help="how far from home they work")
args = parser.parse_args()


def run(job):
    mode, seed = job
    with tempfile.TemporaryDirectory() as home:
        out = Path(home) / "row.json"
        env = dict(os.environ, HOME=home, XDG_DATA_HOME=home, GODOT_AUDIO_DRIVER="Dummy")
        done = subprocess.run([os.environ.get("GODOT_BIN", "godot"), "--headless", "--fixed-fps", "60", "--path", str(ROOT), "res://tools/bench_raid.tscn", "--",
                               f"--force={mode.split(':')[0]}", f"--mode={mode.split(':')[1]}", f"--bell={mode.split(':')[2]}", f"--seed={seed}", f"--raiders={args.raiders}", f"--tiles={args.tiles}", f"--out={out}"], env=env, capture_output=True, text=True)
        errors = [line for line in (done.stdout + done.stderr).splitlines() if "ERROR" in line]
        if errors:
            print(mode, seed, *errors[:4], sep="\n  ")
        return json.loads(out.read_text()) if out.exists() else None


jobs = [(mode, 101 + seed) for mode in args.modes.split(",") for seed in range(args.seeds)]
with ThreadPoolExecutor(args.jobs) as pool:
    rows = [row for row in pool.map(run, jobs) if row]
print(f"{'':30}{'in 20 s':>24} |{'the whole raid':>30}")
print(f"{'mode':30}{'villagers':>10}{'raiders':>8}{'fires':>6} |{'villagers':>10}{'raiders':>8}{'guards':>7}{'fires':>6}{'loot':>6}{'secs':>6}{'lit':>6}{'hit':>6}{'raider':>8}")
for mode in args.modes.split(","):
    of = [row for row in rows if row["mode"] == "%s, %s, bell %s" % tuple(mode.split(":"))]
    if not of:
        continue
    mean = lambda pick: statistics.mean(map(pick, of))
    price = PRICE[mode.split(":")[0][:-1]]
    loot = lambda row: sum(row["loot"][kind] for kind in ("food", "wood", "gold"))
    gain = lambda row: loot(row) + row["villagers_lost"] * VILLAGER + row["guards_lost"] * WARRIOR - row["raiders_lost"] * price
    print(f"{of[0]['mode']:30}{mean(lambda r: r['judged']['villagers']):10.1f}{mean(lambda r: r['judged']['raiders']):8.1f}{mean(lambda r: r['judged']['fires']):6.1f} |"
          f"{mean(lambda r: r['villagers_lost']):10.1f}{mean(lambda r: r['raiders_lost']):8.1f}{mean(lambda r: r['guards_lost']):7.1f}"
          f"{mean(lambda r: r['loot']['buildings']):6.1f}{mean(loot):6.0f}{mean(lambda r: r['seconds']):6.0f}{mean(lambda r: r['lit']):6.1f}{mean(lambda r: r['first_hit']):6.1f}{mean(gain):+8.0f}")
