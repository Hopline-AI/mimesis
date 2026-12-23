# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Checks bench/lib/validate.py against bench/schema/result.schema.json, starting from the spec's own example."""

import copy
import json
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

BENCH = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(BENCH / "lib"))
import validate

SCHEMA = json.loads(validate.SCHEMA.read_text())
SPEC = BENCH.parent / "specs" / "0012-benchmarks.md"
S_METRICS = ["tick_us", "cycles", "instructions", "cache_misses", "branch_misses", "peak_rss_kb"]
B_METRICS = ["cold_build_s", "incremental_build_s", "binary_bytes", "ship_bytes", "startup_warm_ms", "startup_cold_ms",
             "loc", "unverified_lines"]
MIMESIS_ONLY = ["proof_check_cold_s", "proof_check_warm_s", "startup_engine_ms", "startup_device_ms",
                "startup_pipelines_ms", "engine_heap_peak_kb"]
TIMING = {"median": 1.5, "p99": 2.0, "max": 3.0, "runs": 5}


def spec_example():
    """The JSON example under "Results format" in specs/0012-benchmarks.md."""
    section = SPEC.read_text().split("### Results format", 1)[1]
    return json.loads(re.search(r"```json\n(.*?)\n```", section, re.S).group(1))


def problems(result):
    return list(validate.errors(result, SCHEMA))


def track(name, metrics, case, checksum_ok, engine="bevy"):
    result = spec_example()
    result.update(track=name, metrics=metrics, case=case, checksum_ok=checksum_ok)
    result["engine"]["name"] = engine
    return result


def track_r():
    return track("R", {"frame_ms": TIMING, "peak_rss_kb": 80000}, {"riders": 64, "frames": 3300}, True)


def track_b(engine="bevy", extra=()):
    metrics = {name: TIMING if name.endswith(("_s", "_ms")) else 1000 for name in B_METRICS + list(extra)}
    return track("B", metrics, None, None, engine)


class Schema(unittest.TestCase):
    def assertRejected(self, result, *fragments):
        found = problems(result)
        self.assertTrue(found, "accepted")
        for fragment in fragments:
            self.assertTrue(any(fragment in it for it in found), f"no problem mentions {fragment!r}: {found}")

    def test_the_spec_example_is_valid(self):
        self.assertEqual(problems(spec_example()), [])

    def test_every_track_s_metric_is_required(self):
        for name in S_METRICS:
            result = spec_example()
            del result["metrics"][name]
            self.assertRejected(result, f"$.metrics: lacks {name!r}")

    def test_every_top_level_field_is_required(self):
        for name in SCHEMA["required"]:
            result = spec_example()
            del result[name]
            self.assertRejected(result, f"$: lacks {name!r}")

    def test_metric_names_are_fixed(self):
        result = spec_example()
        result["metrics"]["tick_ms"] = result["metrics"].pop("tick_us")
        self.assertRejected(result, "$.metrics: lacks 'tick_us'", "$.metrics.tick_ms: is not allowed here")

    def test_counts_are_integers_and_timings_are_whole(self):
        for name, value, fragment in [
            ("cycles", 1.5, "not integer or null"),
            ("cycles", True, "not integer or null"),
            ("cycles", -1, "below 0"),
            ("tick_us", {"median": 1, "max": 2, "runs": 3}, "$.metrics.tick_us: lacks 'p99'"),
            ("tick_us", 12.5, "not object or null"),
            ("tick_us", TIMING | {"runs": 0}, "$.metrics.tick_us.runs: is 0, below 1"),
        ]:
            result = spec_example()
            result["metrics"][name] = value
            self.assertRejected(result, fragment)

    def test_unmeasured_metrics_are_null_and_never_published(self):
        result = spec_example()
        result["metrics"]["cycles"] = None
        self.assertRejected(result, "$.metrics.cycles: is null")
        result["publishable"] = False
        self.assertEqual(problems(result), [])

    def test_only_bare_metal_x86_under_the_performance_governor_is_published(self):
        for field, value in [("virt", "kvm"), ("arch", "aarch64"), ("governor", "powersave")]:
            result = spec_example()
            result["machine"][field] = value
            self.assertRejected(result, f"$.machine.{field}: is \"{value}\"")
            result["publishable"] = False
            self.assertEqual(problems(result), [])

    def test_the_machine_and_engine_have_every_field(self):
        for part in ("machine", "engine"):
            for name in spec_example()[part]:
                result = spec_example()
                del result[part][name]
                self.assertRejected(result, f"$.{part}: lacks {name!r}")

    def test_track_r(self):
        self.assertEqual(problems(track_r()), [])
        result = track_r()
        del result["metrics"]["frame_ms"]
        self.assertRejected(result, "lacks 'frame_ms'")
        result = track_r()
        result["metrics"]["cycles"] = 1
        self.assertRejected(result, "$.metrics.cycles: is not allowed here")
        result = track_r()
        result["case"] = {"riders": 64, "ticks": 3300, "pinned_cpu": None}
        self.assertRejected(result, "$.case: lacks 'frames'")

    def test_track_b(self):
        self.assertEqual(problems(track_b()), [])
        for name in B_METRICS:
            result = track_b()
            del result["metrics"][name]
            self.assertRejected(result, f"lacks {name!r}")
        result = track_b()
        result["checksum_ok"] = True
        self.assertRejected(result, "$.checksum_ok: is true, not null")

    def test_mimesis_has_its_own_track_b_metrics(self):
        self.assertRejected(track_b("mimesis"), *(f"lacks {name!r}" for name in MIMESIS_ONLY))
        self.assertEqual(problems(track_b("mimesis", MIMESIS_ONLY)), [])
        self.assertEqual(problems(track_b("raylib", ["proof_check_cold_s"])), [])

    def test_the_track_decides_the_case(self):
        result = spec_example()
        result["track"] = "X"
        self.assertRejected(result, "$.track: is \"X\", not one of")
        result = spec_example()
        result["case"] = None
        self.assertRejected(result, "$.case: is null, not object")

    def test_an_unknown_keyword_is_an_error_not_a_pass(self):
        with self.assertRaises(ValueError):
            list(validate.errors({}, {"maximum": 3}))

    def test_the_command_line(self):
        with tempfile.TemporaryDirectory() as tmp:
            good, bad = Path(tmp) / "good.json", Path(tmp) / "bad.json"
            good.write_text(json.dumps(spec_example()))
            broken = copy.deepcopy(spec_example())
            del broken["metrics"]["peak_rss_kb"]
            bad.write_text(json.dumps(broken))
            run = [sys.executable, BENCH / "lib" / "validate.py"]
            self.assertEqual(subprocess.run(run + [good], capture_output=True).returncode, 0)
            done = subprocess.run(run + [good, bad], capture_output=True, text=True)
            self.assertEqual(done.returncode, 1)
            self.assertEqual(done.stderr, f"{bad}: $.metrics: lacks 'peak_rss_kb'\n")


if __name__ == "__main__":
    unittest.main()
