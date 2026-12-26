# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Runs bench/chart.py on fixture results built from the spec's own example."""

import json
import subprocess
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

HERE = Path(__file__).resolve().parent
SCRIPT = HERE.parent / "chart.py"
sys.path.insert(0, str(HERE))
from test_schema import B_METRICS, MIMESIS_ONLY, spec_example

SVG = "{http://www.w3.org/2000/svg}"


def timing(median, p99=None):
    return {"median": median, "p99": p99 or median * 1.5, "max": (p99 or median * 1.5) * 2, "runs": 10}


def result(engine, track="S", riders=512, tick_us=2.0, rss=1000, **changes):
    r = spec_example()
    r["engine"].update(name=engine, version=f"{engine}-1.0")
    r["machine"].update(cpu="Test CPU 9000", kernel="6.8.0")
    r["track"] = track
    if track == "S":
        r["case"] = {"riders": riders, "ticks": 10000, "pinned_cpu": 2}
        r["metrics"] = {"tick_us": timing(tick_us), "cycles": 100, "instructions": 200, "cache_misses": 3,
                        "branch_misses": 4, "peak_rss_kb": rss}
    elif track == "R":
        r["case"] = {"riders": 64, "frames": 3300}
        r["metrics"] = {"frame_ms": timing(4.0), "peak_rss_kb": rss}
    else:
        r["case"], r["checksum_ok"] = None, None
        names = B_METRICS + (MIMESIS_ONLY if engine == "mimesis" else [])
        r["metrics"] = {n: timing(1.0) if n.endswith(("_s", "_ms")) else 1000 for n in names}
    r.update(changes)
    return r


def run(results, out=None):
    """chart.py's exit code, stderr, and the SVGs and summary it wrote."""
    with tempfile.TemporaryDirectory() as tmp:
        folder, out = Path(tmp) / "run", Path(tmp) / "charts"
        folder.mkdir()
        for name, r in results.items():
            (folder / name).write_text(r if isinstance(r, str) else json.dumps(r))
        done = subprocess.run([sys.executable, SCRIPT, folder, "--out", out], capture_output=True, text=True)
        svgs = {p.name: p.read_text() for p in out.glob("*.svg")} if out.exists() else {}
        summary = json.loads((out / "summary.json").read_text()) if (out / "summary.json").exists() else None
    return done.returncode, done.stderr, svgs, summary


def texts(page):
    return [t.text for t in ET.fromstring(page).iter(f"{SVG}text")]


class Chart(unittest.TestCase):
    def setUp(self):
        software = result("bevy")["machine"] | {"gpu": "llvmpipe (LLVM 17.0.6, 256 bits)"}
        self.results = {
            "mimesis-S-512.json": result("mimesis", tick_us=2.0, rss=5000),
            "bevy-S-512.json": result("bevy", tick_us=3.0, rss=900),
            "bevy-S-64.json": result("bevy", riders=64, tick_us=1.0),
            "godot-S-512.json": result("godot", publishable=False),
            "raylib-S-512.json": result("raylib", checksum_ok=False),
            "bevy-R.json": result("bevy", track="R", machine=software),
            "mimesis-B.json": result("mimesis", track="B"),
            "godot-B.json": result("godot", track="B"),
        }

    def test_one_well_formed_svg_per_track_and_metric_without_excluded_runs(self):
        code, err, svgs, summary = run(self.results)
        self.assertEqual(code, 0, err)
        want = {f"S-{m}.svg" for m in ("tick_us", "cycles", "instructions", "cache_misses", "branch_misses",
                                       "peak_rss_kb")}
        want |= {f"B-{m}.svg" for m in B_METRICS + MIMESIS_ONLY}
        self.assertEqual(set(svgs), want)
        for name, page in svgs.items():
            self.assertNotIn("raylib", page)
            self.assertNotIn("llvmpipe", page)
            # Godot's track S run is unpublishable; its track B run lacks the metrics only mimesis has.
            self.assertEqual(name in {f"B-{m}.svg" for m in B_METRICS}, "godot" in page, name)
            self.assertIn("Test CPU 9000, 16 cores, SMT on, turbo on, performance governor, 6.8.0", texts(page))
        # mimesis in dusk gold, bars by case then median, a p99 whisker on timings only.
        tick = ET.fromstring(svgs["S-tick_us.svg"])
        bars = [b for b in tick.iter(f"{SVG}rect") if b.get("class") == "bar"]
        self.assertEqual([b.get("fill") for b in bars], ["#6b6b6b", "#d9a536", "#6b6b6b"])
        labels = [t for t in texts(svgs["S-tick_us.svg"]) if "riders" in (t or "")]
        self.assertEqual(labels, ["bevy, 64 riders", "mimesis, 512 riders", "bevy, 512 riders"])
        self.assertEqual(len([l for l in tick.iter(f"{SVG}line") if l.get("class") == "p99"]), 3)
        cycles = ET.fromstring(svgs["S-cycles.svg"])
        self.assertFalse([l for l in cycles.iter(f"{SVG}line") if l.get("class") == "p99"])

    def test_summary_lists_every_metric_including_those_mimesis_loses(self):
        _, _, svgs, summary = run(self.results)
        self.assertEqual(summary["schema"], "mimesis-charts/1")
        self.assertEqual(summary["run_id"], spec_example()["run_id"])
        self.assertEqual({m["chart"] for m in summary["metrics"]}, set(svgs))
        rss = next(m for m in summary["metrics"] if m["track"] == "S" and m["metric"] == "peak_rss_kb")
        self.assertEqual(rss["unit"], "KiB")
        self.assertEqual([(r["engine"], r["value"]) for r in rss["rows"]], [("bevy", 1000), ("bevy", 900),
                                                                         ("mimesis", 5000)])
        tick = next(m for m in summary["metrics"] if m["metric"] == "tick_us")
        self.assertEqual(tick["rows"][1], {"engine": "mimesis", "version": "mimesis-1.0",
                                           "case": {"riders": 512, "ticks": 10000, "pinned_cpu": 2},
                                           "median": 2.0, "p99": 3.0, "max": 6.0, "runs": 10})
        self.assertEqual(summary["excluded"], [
            {"file": "bevy-R.json", "why": "track R on a software GPU"},
            {"file": "godot-S-512.json", "why": "publishable is false"},
            {"file": "raylib-S-512.json", "why": "checksum_ok is false"},
        ])

    def test_captions_carry_the_fairness_notes(self):
        _, _, svgs, _ = run(self.results)
        cold = " ".join(texts(svgs["B-cold_build_s.svg"]))
        self.assertIn("Godot and Unity ship prebuilt engines", cold)
        self.assertIn("godot godot-1.0 (release lto=thin strip); mimesis mimesis-1.0", cold)
        self.assertIn("Rust's std", " ".join(texts(svgs["B-binary_bytes.svg"])))
        self.assertNotIn("prebuilt", " ".join(texts(svgs["B-loc.svg"])))
        self.assertIn("proof checking", " ".join(texts(svgs["B-proof_check_cold_s.svg"])))
        _, _, svgs, _ = run({"bevy-R.json": result("bevy", track="R")})
        self.assertIn("GPU: ", " ".join(texts(svgs["R-frame_ms.svg"])))

    def test_refuses_bad_files_and_mixed_machines(self):
        other = result("bevy")["machine"] | {"cpu": "another cpu"}
        for results in ({"a.json": "{"}, {"a.json": result("bevy") | {"track": "X"}},
                        {"a.json": result("bevy"), "b.json": result("mimesis", machine=other)}):
            code, err, svgs, summary = run(results)
            self.assertEqual(code, 2)
            self.assertTrue(err.startswith("chart: "), err)
            self.assertIsNone(summary)


if __name__ == "__main__":
    unittest.main()
