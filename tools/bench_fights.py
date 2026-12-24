#!/usr/bin/env python3
"""Run tools/bench_fights.tscn in parallel and print army value left per policy.

  GODOT_BIN=/path/to/godot python3 tools/bench_fights.py --seeds 20 --jobs 2 --out /tmp/after.json [--before /tmp/before.json]

net = own value left minus enemy value left (food + wood + gold), mean and
standard deviation over the seeds. "vs walk" counts the same seeds: better / same / worse.
"""
import argparse, json, os, statistics, subprocess, tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
parser.add_argument("--seeds", type=int, default=20)
parser.add_argument("--jobs", type=int, default=2)
parser.add_argument("--only", default="", help="comma list of fights")
parser.add_argument("--policies", default="", help="comma list of policies")
parser.add_argument("--out", type=Path)
parser.add_argument("--before", type=Path, help="results of an earlier run to compare with")
args = parser.parse_args()


def run(job: int) -> list:
    count = args.seeds // args.jobs + (job < args.seeds % args.jobs)
    first = 1 + sum(args.seeds // args.jobs + (j < args.seeds % args.jobs) for j in range(job))
    if not count:
        return []
    with tempfile.TemporaryDirectory() as home:
        out = Path(home) / "rows.json"
        env = dict(os.environ, HOME=home, XDG_DATA_HOME=home, GODOT_AUDIO_DRIVER="Dummy")
        done = subprocess.run([os.environ.get("GODOT_BIN", "godot"), "--headless", "--path", str(ROOT), "res://tools/bench_fights.tscn", "--",
                               f"--seeds={count}", f"--first={first}", f"--only={args.only}", f"--policies={args.policies}", f"--out={out}"],
                              env=env, capture_output=True, text=True)
        text = done.stdout + done.stderr
        errors = [line for line in text.splitlines() if "ERROR" in line]
        if errors:
            print("\n".join(errors[:8]))
        print(*[line for line in text.splitlines() if line.startswith("[FIGHTS]")])
        return json.loads(out.read_text())


def grouped(rows: list) -> dict:
    result = {}
    for row in rows:
        result.setdefault((row["fight"], row["policy"]), {})[row["seed"]] = row
    return result


def net(row: dict) -> float:
    return row["left"][0] - row["left"][1]


with ThreadPoolExecutor(args.jobs) as pool:
    rows = [row for part in pool.map(run, range(args.jobs)) for row in part]
if args.out:
    args.out.write_text(json.dumps(rows))
now = grouped(rows)
before = grouped(json.loads(args.before.read_text())) if args.before else {}
print(f"{'fight':12}{'policy':9}{'net':>7}{'sd':>6}{'left':>6}{'enemy':>7}{'secs':>6}{'idle':>6}{'room':>6}{'hid':>5}{'stk':>5}  {'vs walk':10}{'before':>7}")
for (fight, policy), seeds in now.items():
    nets = [net(row) for row in seeds.values()]
    mean = lambda values: statistics.mean(list(values))
    walk = now.get((fight, "walk"), {})
    pairs = [net(row) - net(walk[seed]) for seed, row in seeds.items() if seed in walk]
    versus = f"{sum(p > 0 for p in pairs)}/{sum(p == 0 for p in pairs)}/{sum(p < 0 for p in pairs)}" if policy != "walk" else ""
    old = before.get((fight, policy))
    print(f"{fight:12}{policy:9}{mean(nets):7.0f}{statistics.pstdev(nets):6.0f}"
          f"{mean(r['left'][0] / r['start'][0] for r in seeds.values()):6.0%}{mean(r['left'][1] / max(1, r['start'][1]) for r in seeds.values()):7.0%}"
          f"{mean(r['seconds'] for r in seeds.values()):6.1f}{mean(r['idle'] for r in seeds.values()):6.1%}{mean(r.get('room', 0) for r in seeds.values()):6.1f}{mean(r.get('hidden', 0) for r in seeds.values()):5.0%}{mean(r.get('stacked', 0) for r in seeds.values()):5.0%}  {versus:10}"
          f"{mean(net(r) for r in old.values()) if old else float('nan'):7.0f}")
