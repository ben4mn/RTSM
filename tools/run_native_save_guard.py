#!/usr/bin/env python3
"""Exercise raw headless launches against two real checkpoints in a disposable home."""

import json
import os
import re
import tempfile
import uuid
from pathlib import Path

from run_focused_tests import DEFAULT_GODOT, freeze_project, run_case

SLOTS = ("solo-a.save", "solo-b.save")


def check_guard(work: Path) -> None:
    home, project = work / "home", work / "project"
    home.mkdir()
    project.mkdir()
    freeze_project(project)
    env = os.environ.copy()
    for key in ("HOME", "CFFIXED_USER_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME",
                "XDG_CONFIG_HOME", "USERPROFILE", "APPDATA", "LOCALAPPDATA"):
        env[key] = str(home)
    godot = env.get("GODOT_BIN", str(DEFAULT_GODOT))

    def run(*args: str) -> str:
        result = run_case([godot, "--headless", "--path", str(project), *args],
                          cwd=project, env=env, timeout=90)
        log = result.stdout + result.stderr
        if result.returncode or re.search(r"^(?:SCRIPT ERROR:|ERROR:)", log, re.M):
            raise RuntimeError(log)
        return log

    def probe(expected_name: str) -> dict:
        log = run("--script", "res://tools/probe_native_save_guard.gd")
        data = json.loads(next(line.removeprefix("[SAVE_GUARD] ") for line in log.splitlines()
                               if line.startswith("[SAVE_GUARD] ")))
        directory = Path(data["user_dir"]).resolve()
        if not directory.is_relative_to(home) or directory.name != expected_name:
            raise RuntimeError(f"Refusing to use unexpected profile {directory}")
        data["user_dir"] = directory
        return data

    # A unique application name protects the ordinary game even on systems
    # where the platform ignores HOME. Check the resolved paths before writes.
    config = project / "project.godot"
    name = "pk-guard-" + uuid.uuid4().hex
    base, count = re.subn(r'^config/name=.*$', f'config/name="{name}"',
                          config.read_text(encoding="utf-8"), flags=re.M)
    if count != 1 or "config/use_custom_user_dir=" in base:
        raise RuntimeError("Expected the default user directory configuration")
    config.write_text(base, encoding="utf-8")
    if not (project / ".godot/global_script_class_cache.cfg").exists():
        run("--import")
    default = probe(name)

    # Use the existing writer and a fresh reader to prove custom profiles still
    # persist, then use their validated checkpoints as the fake player's saves.
    private = name + "-private"
    config.write_text(base.replace("[application]", '[application]\nconfig/use_custom_user_dir=true\n'
                                   f'config/custom_user_dir_name="{private}"', 1), encoding="utf-8")
    profile = probe(private)
    if profile["slots"] != ["user://" + slot for slot in SLOTS]:
        raise RuntimeError("A private profile lost its persistent slots")
    for phase in ("writer", "reader"):
        log = run("res://tools/test_solo_save.tscn", "--", "--phase=" + phase)
        if f'"phase":"{phase}"' not in log:
            raise RuntimeError(log)
    sentinels = {}
    for slot in SLOTS:
        path = default["user_dir"] / slot
        sentinels[path] = (profile["user_dir"] / slot).read_bytes()
        sentinels[path.with_name(slot + ".tmp")] = os.urandom(32)
    for path, contents in sentinels.items():
        path.write_bytes(contents)

    config.write_text(base, encoding="utf-8")
    observed = probe(name)
    if observed["user_dir"] != default["user_dir"]:
        raise RuntimeError("The raw script did not use the seeded profile")
    if observed["startup"] or observed["reload"] or observed["slots"] == default["slots"]:
        raise RuntimeError(f"Shared headless script saw persistent slots: {observed}")
    # This scene explicitly discards, directly overwrites both SLOTS, saves
    # and resumes a real match, then discards again.
    log = run("res://tools/test_release_save.tscn")
    if '"test":"release_save"' not in log:
        raise RuntimeError(log)
    for path, contents in sentinels.items():
        if path.read_bytes() != contents:
            raise RuntimeError(f"Headless fixture changed {path.name}")
    print("PASS: shared script and scene isolated, two saves and staging files intact, private restart OK")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="pk-native-save-guard-") as root:
        check_guard(Path(root).resolve())
