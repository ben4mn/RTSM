"""Guard against silently accepting a partial or failed battle profile."""

from contextlib import redirect_stdout
import io
import os
from pathlib import Path
import sys
import tempfile
import unittest

from run_population_battle_profile import SAMPLE_ACTIONS, run_godot, validate_report


def complete_report():
    return {
        'production_feature': True, 'failures': [], 'frames': {'count': 1},
        'population': [100, 100], 'living': [100, 100], 'working': [30, 30],
        'rosters': [{'workers': 30, 'scouts': 1, 'fighters': 69} for _ in range(2)],
        'timeline': [{'population': [100, 100], 'cpu': {}}],
        'input': [{'action': action, 'accepted': True} for action in SAMPLE_ACTIONS * 4],
        'army_orders': [{'kind': kind, 'selected': 60, 'accepted_units': 40}
                        for kind in ['move', 'direct_attack', 'attack_move'] * 4],
    }


class BattleProfileTests(unittest.TestCase):
    def test_real_script_error_stops_a_stalled_child(self):
        with tempfile.TemporaryDirectory() as directory, redirect_stdout(io.StringIO()):
            log = Path(directory) / 'run.log'
            script = ('import time; print("SCRIPT ERROR: fixture failed", flush=True); '
                      'time.sleep(5); print("still running")')
            with self.assertRaises(SystemExit) as failure:
                run_godot([sys.executable, '-c', script], directory, os.environ, log)
            self.assertNotEqual(failure.exception.code, 0)
            self.assertNotIn('still running', log.read_text(encoding='utf-8'))

    def test_rejects_invalid_load_or_missing_inputs(self):
        validate_report(complete_report(), False)
        for change in [
            lambda r: r['rosters'][0].update(workers=31, fighters=68),
            lambda r: r['timeline'][0].update(population=[99, 100]),
            lambda r: r['timeline'].clear(),
            lambda r: r['input'].pop(),
            lambda r: r['input'][2].update(accepted=False),
            lambda r: r['army_orders'].pop(),
            lambda r: r['army_orders'][0].update(accepted_units=39),
            lambda r: r['army_orders'][0].update(selected=59),
        ]:
            report = complete_report()
            change(report)
            with self.subTest(change=change), self.assertRaises(RuntimeError):
                validate_report(report, False)

    def test_casualty_reopen_is_also_checked(self):
        report = complete_report()
        reopen = {'action': 'army Move arm reopen after casualty', 'accepted': True}
        report['input'].insert(20, reopen)
        validate_report(report, False)
        reopen['accepted'] = False
        with self.assertRaises(RuntimeError):
            validate_report(report, False)

    def test_instrumentation_must_record_cpu_calls(self):
        report = complete_report()
        with self.assertRaises(RuntimeError):
            validate_report(report, True)
        report['timeline'][0]['cpu']['live_unit_index.order_sort'] = {'calls': 1}
        validate_report(report, True)


if __name__ == '__main__':
    unittest.main()
