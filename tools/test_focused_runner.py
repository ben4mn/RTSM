"""Real subprocess coverage for scoped timeout cleanup; no Godot required."""

import ctypes
from argparse import Namespace
from contextlib import redirect_stdout
import io
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock

from run_focused_tests import run_case, run_suite


def process_is_running(pid: int) -> bool:
    if os.name == "nt":
        kernel = ctypes.WinDLL("kernel32", use_last_error=True)
        kernel.OpenProcess.argtypes = [ctypes.c_ulong, ctypes.c_int, ctypes.c_ulong]
        kernel.OpenProcess.restype = ctypes.c_void_p
        kernel.GetExitCodeProcess.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_ulong)]
        kernel.CloseHandle.argtypes = [ctypes.c_void_p]
        handle = kernel.OpenProcess(0x1000, 0, pid)
        if not handle:
            return False
        code = ctypes.c_ulong()
        try:
            if not kernel.GetExitCodeProcess(handle, ctypes.byref(code)):
                raise ctypes.WinError(ctypes.get_last_error())
            return code.value == 259  # STILL_ACTIVE
        finally:
            kernel.CloseHandle(handle)
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    stat = Path("/proc") / str(pid) / "stat"
    return not stat.is_file() or stat.read_text().split(") ", 1)[1][0] != "Z"


class FocusedRunnerTests(unittest.TestCase):
    def test_native_fixture_is_explicitly_unrun_until_opted_in(self):
        with tempfile.TemporaryDirectory() as folder:
            project = Path(folder)
            (project / "tools").mkdir()
            (project / "tools" / "test_ordinary.tscn").write_text("fixture")
            (project / "tools" / "test_sacred_annotation_visibility.tscn").write_text("fixture")
            (project / "project.godot").write_text("[application]\nconfig/name=\"Fixture\"\n")
            for native in (False, True):
                with self.subTest(native=native):
                    log = project / ("native.log" if native else "headless.log")
                    args = Namespace(godot=Path("fake-godot"), only=[], timeout=10.0, log=log, native_rendering=native)
                    with mock.patch("run_focused_tests.run_case", return_value=subprocess.CompletedProcess([], 0, "ok", "")) as run, redirect_stdout(io.StringIO()):
                        self.assertEqual(run_suite(args, project), 0)
                    receipt = json.loads(log.with_suffix(".receipt.json").read_text())
                    self.assertTrue(receipt["source_unchanged"])
                    self.assertEqual(len(receipt["cases"]), 2 if native else 1)
                    self.assertEqual(len(receipt["not_run"]), 0 if native else 1)
                    if native:
                        native_call = next(call for call in run.call_args_list if any("sacred_annotation" in str(arg) for arg in call.args[0]))
                        self.assertNotIn("--headless", native_call.args[0])
                        capture = Path(native_call.kwargs["env"]["AOEM_CAPTURE_UX_DIR"])
                        self.assertTrue(capture.is_dir())
                        self.assertTrue(capture.is_relative_to(project.resolve()))
                        self.assertTrue(receipt["unique_user_dirs"])
                    else:
                        self.assertEqual(receipt["not_run"][0]["status"], "NOT RUN")
                        self.assertIn("--native-rendering", receipt["not_run"][0]["reason"])
                        self.assertIn("1/1 passed; 0 failed; 1 native-only NOT RUN", log.read_text())
                        self.assertTrue(all("--headless" in call.args[0] for call in run.call_args_list))

    def run_fake_suite(self, outputs, known, jobs=1):
        """Run cases whose process result is (exit code, output) or "timeout"."""
        with tempfile.TemporaryDirectory() as folder:
            project = Path(folder)
            (project / "tools").mkdir()
            for name in outputs:
                (project / "tools" / f"{name}.tscn").write_text("fixture")
            (project / "tools" / "known_failures.json").write_text(json.dumps(known))
            (project / "project.godot").write_text("[application]\nconfig/name=\"Fixture\"\n")
            seen = []

            def fake(command, *, cwd, env, timeout):
                name = Path(command[-1]).stem
                seen.append((name, str(cwd), env["HOME"]))
                if outputs[name] == "timeout":
                    raise subprocess.TimeoutExpired(command, timeout, output="")
                code, text = outputs[name]
                return subprocess.CompletedProcess(command, code, text, "")

            args = Namespace(godot=Path("fake-godot"), only=[], timeout=10.0, log=project / "run.log", jobs=jobs)
            printed = io.StringIO()
            with mock.patch("run_focused_tests.run_case", side_effect=fake), redirect_stdout(printed):
                code = run_suite(args, project)
        return code, printed.getvalue(), seen

    def test_only_new_failures_and_unexpected_passes_fail_the_run(self):
        broken = {"reason": "ERROR: [FAIL] width 12.5 of 30"}
        good, red = (0, "ok"), (1, "ERROR: [FAIL] width 14 of 31")
        cases = [
            ("known failure", {"test_a": red, "test_b": good}, {"test_a": broken}, 0, []),
            ("new failure", {"test_a": red, "test_b": red}, {"test_a": broken}, 1, ["NEW FAILURES: test_b"]),
            ("other message", {"test_a": (1, "ERROR: [FAIL] no button")}, {"test_a": broken}, 1, ["NEW FAILURES: test_a"]),
            ("unexpected pass", {"test_a": good}, {"test_a": broken}, 1, ["UNEXPECTED PASSES: test_a"]),
            ("flaky pass", {"test_a": good}, {"test_a": dict(broken, flaky=True)}, 0, []),
            ("known timeout", {"test_a": "timeout"}, {"test_a": {"reason": "timeout"}}, 0, []),
            ("new timeout", {"test_a": "timeout"}, {}, 1, ["NEW FAILURES: test_a"]),
        ]
        for label, outputs, known, expected, lines in cases:
            with self.subTest(label):
                code, printed, _seen = self.run_fake_suite(outputs, known)
                self.assertEqual(code, expected, printed)
                for line in lines:
                    self.assertIn(line, printed)

    def test_jobs_run_every_case_once_in_separate_copies_and_homes(self):
        outputs = {f"test_{index}": (0, "ok") for index in range(12)}
        code, printed, seen = self.run_fake_suite(outputs, {}, jobs=3)
        self.assertEqual(code, 0, printed)
        self.assertEqual(sorted(name for name, _copy, _home in seen), sorted(outputs))
        copies = {copy for _name, copy, _home in seen}
        self.assertEqual(len(copies), len({(copy, home) for _name, copy, home in seen}), "two copies shared a home")
        self.assertNotIn(os.environ.get("HOME"), {home for _name, _copy, home in seen})

    def test_cli_reports_unicode_path_under_legacy_output_encoding(self):
        with tempfile.TemporaryDirectory() as folder:
            missing = Path(folder) / "missing-godot-\u2192.exe"
            environment = dict(os.environ, PYTHONIOENCODING="cp1252")
            result = subprocess.run(
                [sys.executable, str(Path(__file__).with_name("run_focused_tests.py")), "--godot", str(missing)],
                env=environment, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=10,
            )
        self.assertEqual(result.returncode, 2, result.stderr.decode(errors="replace"))
        self.assertIn(str(missing), result.stderr.decode("utf-8"))
        self.assertNotIn("Traceback", result.stderr.decode("utf-8"))

    def test_case_retains_output_and_exit_status(self):
        with tempfile.TemporaryDirectory() as folder:
            result = run_case([sys.executable, "-c", "import sys; print('out'); print('err',file=sys.stderr); sys.exit(7)"], cwd=Path(folder), env=os.environ.copy(), timeout=10)
        self.assertEqual(result.returncode, 7)
        self.assertEqual(result.stdout.strip(), "out")
        self.assertEqual(result.stderr.strip(), "err")

    def test_timeout_removes_owned_descendant_and_preserves_unrelated_process(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            child_pid_path = root / "owned-child.pid"
            fixture = root / "spawn_child.py"
            fixture.write_text(
                "import subprocess,sys,time\nfrom pathlib import Path\n"
                "child=subprocess.Popen([sys.executable,'-c','import time; time.sleep(120)'])\n"
                "Path(sys.argv[1]).write_text(str(child.pid))\n"
                "print('owned child ready',flush=True)\ntime.sleep(120)\n",
                encoding="utf-8", newline="\n",
            )
            sentinel = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(120)"])
            child_pid = None
            try:
                started = time.monotonic()
                with self.assertRaises(subprocess.TimeoutExpired) as raised:
                    run_case([sys.executable, str(fixture), str(child_pid_path)], cwd=root, env=os.environ.copy(), timeout=2.0)
                self.assertLess(time.monotonic() - started, 12.0)
                self.assertIn("owned child ready", raised.exception.output)
                child_pid = int(child_pid_path.read_text())
                self.assertFalse(process_is_running(child_pid), "timed-out wrapper left its child alive")
                self.assertIsNone(sentinel.poll(), "cleanup affected an unrelated process")
            finally:
                sentinel.kill()
                sentinel.wait(timeout=10)
                # A failing regression must also clean up its own recorded child.
                if child_pid is None and child_pid_path.exists():
                    child_pid = int(child_pid_path.read_text())
                if child_pid is not None and process_is_running(child_pid):
                    if os.name == "nt":
                        subprocess.run(["taskkill", "/PID", str(child_pid), "/T", "/F"], capture_output=True, timeout=15, check=False)
                    else:
                        os.kill(child_pid, signal.SIGKILL)


if __name__ == "__main__":
    unittest.main()
