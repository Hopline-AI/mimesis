# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Runs bench/check-budgets.py as the gate does, on fixture budgets."""

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
SCRIPT = HERE.parent / "check-budgets.py"
BUDGETS = HERE / "fixtures" / "budgets.toml"


def run(values, enforce="gate", budgets=BUDGETS):
    """Returns the exit code and the diagnostics by id."""
    with tempfile.TemporaryDirectory() as tmp:
        measured = Path(tmp) / "measured.json"
        measured.write_text(json.dumps({"schema": "mimesis-measured/1", "values": values}))
        done = subprocess.run(
            [sys.executable, SCRIPT, "--enforce", enforce, "--measured", measured, "--budgets", budgets],
            capture_output=True,
            text=True,
        )
    lines = [json.loads(it) for it in done.stdout.splitlines() if it]
    return done.returncode, {it["id"]: it for it in lines}, done.stderr


# Every gate budget within, so a test changes only what it is about.
WITHIN = {"gate.size": 100, "gate.lines": 3, "gate.required": 0}


class Budgets(unittest.TestCase):
    def test_under_and_at_the_max_pass(self):
        code, by_id, _ = run(WITHIN)
        self.assertEqual(code, 0)
        self.assertEqual({it["code"] for it in by_id.values()}, {"BUD003"})
        self.assertEqual(by_id["gate.size"], {
            "code": "BUD003", "id": "gate.size", "value": 100, "max": 100,
            "hint": "raising a budget needs an owner PR",
        })

    def test_over_fails(self):
        code, by_id, _ = run(WITHIN | {"gate.size": 101})
        self.assertEqual(code, 1)
        self.assertEqual(by_id["gate.size"]["code"], "BUD001")
        self.assertEqual(by_id["gate.size"]["value"], 101)

    def test_unmeasured_warns(self):
        values = dict(WITHIN)
        del values["gate.lines"]
        code, by_id, _ = run(values)
        self.assertEqual(code, 0)
        self.assertEqual(by_id["gate.lines"]["code"], "BUD002")
        self.assertIsNone(by_id["gate.lines"]["value"])

    def test_required_and_unmeasured_fails(self):
        values = dict(WITHIN)
        del values["gate.required"]
        code, by_id, _ = run(values)
        self.assertEqual(code, 1)
        self.assertEqual(by_id["gate.required"]["code"], "BUD002")

    def test_wrong_enforce_is_refused(self):
        code, by_id, stderr = run(WITHIN, budgets=HERE / "fixtures" / "wrong_enforce.toml")
        self.assertEqual(code, 2)
        self.assertEqual(by_id, {})
        self.assertIn("'always'", stderr)

    def test_a_report_entry_never_fails(self):
        for enforce in ("gate", "bench"):
            code, by_id, _ = run(WITHIN | {"bench.ms": 1, "report.rss": 10**12}, enforce)
            self.assertEqual(code, 0, enforce)
            self.assertEqual(by_id["report.rss"]["code"], "BUD003")
            self.assertIsNone(by_id["report.rss"]["max"])

    def test_an_unmeasured_report_entry_prints_nothing(self):
        _, by_id, _ = run(WITHIN)
        self.assertNotIn("report.rss", by_id)

    def test_each_mode_checks_only_its_own_budgets(self):
        code, by_id, _ = run(WITHIN | {"bench.ms": 51})
        self.assertEqual(code, 0)
        self.assertNotIn("bench.ms", by_id)
        code, by_id, _ = run({"gate.size": 10**9, "bench.ms": 51}, "bench")
        self.assertEqual(code, 1)
        self.assertEqual(set(by_id), {"bench.ms"})
        self.assertEqual(by_id["bench.ms"]["code"], "BUD001")


if __name__ == "__main__":
    unittest.main()
