#!/usr/bin/env python3
"""Run from an imported Godot 4.6 checkout: python3 tools/run_levy_journey.py.

Uses temporary projects and private device state. The two readers resume the
writer's checkpoint independently. The authority and two clients run together
on a random loopback port. All six processes are headless.
"""
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get("GODOT_BIN", "/Applications/Godot.app/Contents/MacOS/Godot")


def main():
    if not (ROOT / ".godot/global_script_class_cache.cfg").is_file():
        raise SystemExit("Import this checkout in Godot 4.6 before running the probe.")
    with tempfile.TemporaryDirectory(prefix="levy-journey-") as tmp:
        stage = Path(tmp)
        env = {k: v for k, v in os.environ.items() if not k.startswith("AOEM_")}
        env.update(HOME=tmp, XDG_DATA_HOME=tmp, XDG_CONFIG_HOME=tmp, XDG_CACHE_HOME=tmp)
        jobs = {}

        def start(name, phase, *args):
            project = stage / name
            project.mkdir()
            for entry in (".godot", "scripts", "assets", "scenes", "tools", "addons", "icon.svg", "icon.svg.import"):
                (project / entry).symlink_to(ROOT / entry)
            user = stage.name + "-" + ("solo" if phase in ("write", "refund", "complete") else name)
            config = (ROOT / "project.godot").read_text()
            config = config.replace("[application]", f'[application]\nconfig/use_custom_user_dir=true\nconfig/custom_user_dir_name="{user}"', 1)
            (project / "project.godot").write_text(config)
            command = [GODOT, "--headless", "--max-fps", "30", "--path", str(project),
                       "res://tools/probe_levy_journey.tscn", "--", phase, *args]
            with (stage / f"{name}.log").open("w") as log:
                jobs[name] = subprocess.Popen(command, env=env, stdout=log, stderr=subprocess.STDOUT)

        def output(name):
            return (stage / f"{name}.log").read_text(errors="replace")

        def result(name):
            status = jobs[name].wait(timeout=45)
            log = output(name)
            rows = re.findall(r"^LEVY_RESULT (.+)$", log, re.M)
            if status or "ERROR:" in log or len(rows) != 1:
                raise RuntimeError(f"{name} failed with status {status}")
            report = json.loads(rows[0])
            if report["failures"] or not report["checks"]:
                raise RuntimeError(f"{name} invalid checks")
            print(rows[0], flush=True)
            return report

        try:
            for phase in ("write", "refund", "complete"):
                start(phase, phase)
                result(phase)
            start("server", "server")
            deadline = time.monotonic() + 10
            while not (port := re.search(r"^LEVY_PORT (\d+)$", output("server"), re.M)):
                if jobs["server"].poll() is not None or time.monotonic() > deadline:
                    raise RuntimeError("No loopback listener")
                time.sleep(0.05)
            for client in ("a", "b"):
                start(client, "client", port[1])
            server, a, b = (result(name) for name in ("server", "a", "b"))
            if {a["slot"], b["slot"]} != {0, 1} or not server["paid_tick"] == a["paid_tick"] == b["paid_tick"] > 0:
                raise RuntimeError("Expected both seats to verify the same paid snapshot")
            print("PASS levy save, resume, refund, completion and two WebSocket seats")
        except Exception:
            for name in jobs:
                print(name, output(name)[-3000:])
            raise
        finally:
            for job in jobs.values():
                if job.poll() is None:
                    job.kill()
                    job.wait()


if __name__ == "__main__":
    main()
