#!/usr/bin/env python3
"""Run every focused Godot regression with per-case isolation and timeouts.

Fails only for a new failure or for a case in known_failures.json that passes.
"""

from __future__ import annotations

import argparse
import fnmatch
import hashlib
import json
import os
import queue
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import uuid
from pathlib import Path


PROJECT_ROOT = Path(__file__).resolve().parent.parent
TOOLS_DIR = PROJECT_ROOT / "tools"
DEFAULT_GODOT = Path("/Applications/Godot.app/Contents/MacOS/Godot")
ENDING_SCENARIOS = ("victory_menu", "elimination_menu", "defeat_restart", "pause_quit")
KNOWN_FAILURES = "known_failures.json"
NATIVE_RENDER_CASES = {
    "test_sacred_annotation_visibility": "Requires native viewport pixels; headless rendering cannot validate annotation visibility",
}


def terminate_process_tree(process: subprocess.Popen) -> None:
    """Stop a live owned child tree; POSIX callers must use start_new_session."""
    if process.poll() is not None:
        return
    if os.name == "nt":
        # Kill the still-owned wrapper and descendants before the wrapper
        # disappears. subprocess.run's default timeout kills only its PID.
        terminated = subprocess.run(
            ["taskkill", "/PID", str(process.pid), "/T", "/F"],
            capture_output=True, timeout=15, check=False,
        )
        if terminated.returncode != 0 and process.poll() is None:
            raise RuntimeError("Cannot terminate owned process tree: " + str(process.pid))
    else:
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass


def run_case(command: list[str], *, cwd: Path, env: dict[str, str], timeout: float) -> subprocess.CompletedProcess:
    """Bound one owned process tree, including Godot's Windows console child."""
    process = subprocess.Popen(
        command, cwd=cwd, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        text=True, encoding="utf-8", errors="replace", start_new_session=os.name != "nt",
    )
    try:
        stdout, stderr = process.communicate(timeout=timeout)
    except subprocess.TimeoutExpired as exc:
        terminate_process_tree(process)
        stdout, stderr = process.communicate(timeout=15)
        exc.output = stdout
        exc.stderr = stderr
        raise
    return subprocess.CompletedProcess(command, process.returncode, stdout, stderr)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--godot",
        type=Path,
        default=Path(os.environ.get("GODOT_BIN", DEFAULT_GODOT)),
        help="Godot executable (defaults to the project-standard macOS path)",
    )
    parser.add_argument("--timeout", type=float, default=120.0, help="Per-case timeout in seconds")
    parser.add_argument("--log", type=Path, help="Optional combined evidence log")
    parser.add_argument("--only", action="append", default=[], metavar="PATTERN", help="Run matching case names (glob; repeatable). Default runs every discovered case")
    parser.add_argument("--jobs", type=int, default=1, metavar="N", help="Run N cases at once, each worker in its own frozen copy and private home")
    parser.add_argument("--native-rendering", action="store_true", help="Also run native-only pixel fixtures in visible windows, with private capture directories")
    return parser.parse_args()


def discover_cases(godot: Path, project_root: Path = PROJECT_ROOT) -> list[tuple[str, list[str]]]:
    prefix = [str(godot), "--headless", "--path", str(project_root)]
    cases: list[tuple[str, list[str]]] = []
    tools_dir = project_root / "tools"

    scene_stems: set[str] = set()
    for scene in sorted(tools_dir.glob("test_*.tscn")):
        scene_stems.add(scene.stem)
        # The perimeter scene funds two Feudal economies; the raid scene walks
        # sixteen paid A/B economies; worker recovery includes two more raids.
        # Fixed60 preserves their 60Hz/4x simulation
        # while finishing within the unchanged per-case wall timeout.
        fixed_step_scenes = {"test_building_perimeter_work", "test_paid_proactive_worker_raid", "test_paid_worker_recovery"}
        case_prefix = [*prefix, "--fixed-fps", "60"] if scene.stem in fixed_step_scenes else prefix
        cases.append((scene.stem, [*case_prefix, f"res://tools/{scene.name}"]))

    for script in sorted(tools_dir.glob("test_*.gd")):
        # Online scenarios require a listening match service and two independent
        # clients; tools/run_online_tests.py owns their paired lifecycle.
        if script.name.startswith("test_online_"):
            continue
        if script.stem in scene_stems:
            continue
        resource_path = f"res://tools/{script.name}"
        if script.name == "test_match_endings.gd":
            for scenario in ENDING_SCENARIOS:
                cases.append(
                    (
                        f"{script.stem}:{scenario}",
                        [*prefix, "--script", resource_path, "--", f"--scenario={scenario}"],
                    )
                )
        else:
            cases.append((script.stem, [*prefix, "--script", resource_path]))

    return cases


def freeze_project(destination: Path) -> None:
    """Copy only runtime/test inputs; never pull build/output/private state in."""
    ignore = shutil.ignore_patterns("__pycache__", "*.pyc", "node_modules", ".DS_Store")
    for name in ("scripts", "scenes", "assets", "addons", "tools", "web"):
        if (PROJECT_ROOT / name).is_dir():
            shutil.copytree(PROJECT_ROOT / name, destination / name, ignore=ignore)
    for name in ("project.godot", "icon.svg", "icon.svg.import"):
        if (PROJECT_ROOT / name).is_file():
            shutil.copy2(PROJECT_ROOT / name, destination / name)
    cache = PROJECT_ROOT / ".godot"
    if cache.is_dir():
        (destination / ".godot").mkdir()
        for name in ("global_script_class_cache.cfg", "uid_cache.bin"):
            if (cache / name).is_file():
                shutil.copy2(cache / name, destination / ".godot" / name)
        if (cache / "imported").is_dir():
            shutil.copytree(cache / "imported", destination / ".godot" / "imported")


def runtime_hashes(project: Path) -> dict[str, str]:
    paths: list[Path] = []
    for name in ("scripts", "scenes", "assets", "addons", "tools", "web"):
        paths.extend(path for path in (project / name).rglob("*") if path.is_file())
    return {str(path.relative_to(project)): hashlib.sha256(path.read_bytes()).hexdigest() for path in sorted(paths)}


def failure_reason(output: str, timed_out: bool = False) -> str:
    """First failing line, or "timeout". Stored in tools/known_failures.json."""
    if timed_out:
        return "timeout"
    match = re.search(r"^[ \t]*((?:SCRIPT ERROR|ERROR|\[FAIL\]).*)$", output, re.MULTILINE)
    lines = [line.strip() for line in output.splitlines() if line.strip()]
    return (match.group(1).strip() if match else (lines[-1] if lines else "no output"))[:200]


def load_known_failures(project: Path) -> dict[str, dict]:
    path = project / "tools" / KNOWN_FAILURES
    return json.loads(path.read_text(encoding="utf-8")) if path.is_file() else {}


def same_failure(known: str, reason: str) -> bool:
    """A red case can hide a new break, so its message must match too. Numbers
    vary between runs, and a slow case may stop at a different place."""
    if "timeout" in (known, reason):
        return True
    return re.sub(r"[\d.]+", "#", known) == re.sub(r"[\d.]+", "#", reason)


def run_suite(args: argparse.Namespace, project: Path) -> int:
    cases = discover_cases(args.godot, project)
    if args.only:
        cases = [(name, command) for name, command in cases if any(fnmatch.fnmatchcase(name, pattern) for pattern in args.only)]
        if not cases:
            print("No focused cases match --only", file=sys.stderr)
            return 2

    native_rendering = bool(getattr(args, "native_rendering", False))
    not_run = [
        {"case": name, "status": "NOT RUN", "reason": NATIVE_RENDER_CASES[name] + "; enable --native-rendering"}
        for name, _command in cases if name in NATIVE_RENDER_CASES and not native_rendering
    ]
    names = [name for name, _command in cases if native_rendering or name not in NATIVE_RENDER_CASES]
    jobs = max(1, min(getattr(args, "jobs", 1), len(names)))
    known = load_known_failures(project)

    transcript: list[str] = []
    failures: list[str] = []
    new_failures: list[str] = []
    unexpected_passes: list[str] = []
    records: list[dict] = []
    source_hashes = runtime_hashes(project)
    base_config = (project / "project.godot").read_text(encoding="utf-8")
    base_config = "\n".join(line for line in base_config.splitlines() if not line.startswith(("config/use_custom_user_dir=", "config/custom_user_dir_name=")))
    private_user_dirs: dict[str, str] = {}
    log_path = args.log if args.log else PROJECT_ROOT / "output" / "focused-tests" / ("run-" + uuid.uuid4().hex[:12] + ".log")
    if not log_path.is_absolute():
        log_path = PROJECT_ROOT / log_path
    log_path.parent.mkdir(parents=True, exist_ok=True)
    artifact_path = log_path.with_suffix("").with_name(log_path.stem + "-artifacts")
    source_unchanged: bool | None = None

    def save_receipt(completed: bool = False) -> None:
        log_path.with_suffix(".receipt.json").write_text(json.dumps({
            "source_project": str(PROJECT_ROOT), "frozen_runtime_sha256": source_hashes,
            "base_project_sha256": hashlib.sha256(base_config.encode("utf-8")).hexdigest(),
            "source_unchanged": source_unchanged, "jobs": jobs, "completed": completed,
            "private_user_dirs": private_user_dirs,
            "unique_user_dirs": len(private_user_dirs) == len(set(private_user_dirs.values())),
            "cases": records, "failures": failures, "new_failures": new_failures,
            "unexpected_passes": unexpected_passes, "fixture_artifacts": str(artifact_path),
            "not_run": not_run, "native_rendering": native_rendering,
        }, indent=2) + "\n", encoding="utf-8")

    save_receipt()

    for skipped in not_run:
        line = f"[NOT RUN] {skipped['case']}: {skipped['reason']}"
        print(line, flush=True)
        transcript.append(line)

    pending: queue.SimpleQueue = queue.SimpleQueue()
    for name in names:
        pending.put(name)
    lock = threading.Lock()
    errors: list[BaseException] = []

    def run_one(name: str, command: list[str], copy: Path, home: Path) -> None:
        # Each case starts with fresh preferences, even after a preceding test
        # intentionally saves Settings. The user's ordinary game is untouched.
        user_dir = "aoem-focused-probes/" + uuid.uuid4().hex
        config = base_config.replace("[application]", '[application]\nconfig/use_custom_user_dir=true\nconfig/custom_user_dir_name="' + user_dir + '"', 1)
        (copy / "project.godot").write_text(config + "\n", encoding="utf-8", newline="\n")
        environment = dict(
            os.environ, GODOT_AUDIO_DRIVER="Dummy", HOME=str(home), XDG_DATA_HOME=str(home / "data"),
            XDG_CONFIG_HOME=str(home / "config"), XDG_CACHE_HOME=str(home / "cache"),
        )
        if name in NATIVE_RENDER_CASES:
            command = [argument for argument in command if argument != "--headless"]
            capture = artifact_path / "native" / name
            capture.mkdir(parents=True, exist_ok=True)
            environment["AOEM_CAPTURE_UX_DIR"] = str(capture.resolve())
        timed_out = False
        try:
            result = run_case(command, cwd=copy, env=environment, timeout=args.timeout)
            output = "\n".join(part.rstrip() for part in (result.stdout, result.stderr) if part.strip())
            # Godot can return success after a script fails to parse. Require
            # clean engine diagnostics as well as a successful process exit.
            has_engine_error = re.search(r"^(?:SCRIPT ERROR:|ERROR:)", output, re.MULTILINE) is not None
            if result.returncode != 0:
                status = f"FAIL (exit {result.returncode})"
            elif has_engine_error:
                status = "FAIL (engine diagnostic)"
            else:
                status = "PASS"
        except subprocess.TimeoutExpired as exc:
            timed_out = True
            output = "\n".join(
                part.decode(errors="replace").rstrip() if isinstance(part, bytes) else part.rstrip()
                for part in (exc.stdout or "", exc.stderr or "")
                if part
            )
            status = f"FAIL (timeout after {args.timeout:.0f}s)"
        record = {"case": name, "status": status, "user_dir": user_dir}
        expected = known.get(name)
        note = ""
        with lock:
            if status != "PASS":
                record["reason"] = failure_reason(output, timed_out)
                failures.append(name)
                if expected is not None and same_failure(expected["reason"], record["reason"]):
                    note = " (known)"
                else:
                    note = " <-- NEW" if expected is None else " <-- NEW, it used to fail with: " + expected["reason"]
                    new_failures.append(name)
            elif expected is not None and not expected.get("flaky", False):
                note = " <-- PASSES NOW, remove it from " + KNOWN_FAILURES
                unexpected_passes.append(name)
            private_user_dirs[name] = user_dir
            records.append(record)
            lines = [f"=== [{len(records)}/{len(names)}] {name} ==="] + ([output] if output else []) + [f"[{status}] {name}{note}"]
            print("\n".join(lines), flush=True)
            transcript.extend(lines)
            # Preserve progress when a long suite is interrupted.
            log_path.write_text("\n".join(transcript) + "\n", encoding="utf-8")
            save_receipt()

    def work(copy: Path, home: Path) -> None:
        try:
            commands = dict(discover_cases(args.godot, copy))
            while not errors:
                try:
                    name = pending.get_nowait()
                except queue.Empty:
                    return
                run_one(name, commands[name], copy, home)
        except BaseException as exc:  # Re-raised below, on the main thread.
            errors.append(exc)

    with tempfile.TemporaryDirectory(prefix="aoem-focused-jobs-") as folder:
        copies = [project]
        for index in range(1, jobs):
            copies.append(Path(folder) / f"project-{index}")
            shutil.copytree(project, copies[-1])
        workers = []
        for index, copy in enumerate(copies):
            home = Path(folder) / f"home-{index}"
            home.mkdir()
            workers.append(threading.Thread(target=work, args=(copy, home)))
        for worker in workers:
            worker.start()
        for worker in workers:
            worker.join()
        if errors:
            raise errors[0]
        source_unchanged = all(runtime_hashes(copy) == source_hashes for copy in copies)
        for copy in copies:
            if (copy / "output").is_dir():
                shutil.copytree(copy / "output", artifact_path, dirs_exist_ok=True)

    failures.sort()
    new_failures.sort()
    unexpected_passes.sort()
    passed = len(names) - len(failures)
    if not source_unchanged:
        new_failures.append("frozen_runtime_changed")
    summary = f"FOCUSED_SUITE: {passed}/{len(names)} passed; {len(failures)} failed"
    if not_run:
        summary += f"; {len(not_run)} native-only NOT RUN (requires --native-rendering)"
    for line in (
        summary,
        "NEW FAILURES: " + (", ".join(new_failures) or "none"),
        "UNEXPECTED PASSES: " + (", ".join(unexpected_passes) or "none"),
    ):
        print(line)
        transcript.append(line)

    log_path.write_text("\n".join(transcript) + "\n", encoding="utf-8")
    save_receipt(completed=True)
    print(f"Saved log: {log_path}")

    return 1 if new_failures or unexpected_passes else (0 if names else 2)


def main() -> int:
    # Godot diagnostics include Unicode names/arrows. Windows pipe defaults
    # can be cp1252 even though run_case correctly decodes the engine as UTF-8.
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8", errors="replace")
    args = parse_args()
    if not args.godot.is_file() or not os.access(args.godot, os.X_OK):
        print(f"Godot executable is unavailable: {args.godot}", file=sys.stderr)
        return 2
    with tempfile.TemporaryDirectory(prefix="aoem-focused-frozen-") as folder:
        project = Path(folder)
        freeze_project(project)
        return run_suite(args, project)


if __name__ == "__main__":
    raise SystemExit(main())
