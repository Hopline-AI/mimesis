# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Checks bench/lib/result.py's parsing, then runs bench/run.sh end to end with the null engine, on a copy of bench/
with stub tools and a fake machine, so it runs alike everywhere and leaves the repository untouched."""

import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import stubs

BENCH = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(BENCH / "lib"))
import result
import validate

SCHEMA = json.loads(validate.SCHEMA.read_text())
EXPECTED_8 = result.checksums((BENCH / "scene" / "expected.txt").read_text().split("case 64")[0])

# An engine that prints wrong checksums and takes 1 s per warm-up tick, then 1 µs per tick.
LIAR = {
    "VERSION": "0.1\nnone\n",
    "build.sh": "#!/bin/sh\n",
    "run.sh": """#!/bin/sh
while [ $# -gt 0 ]; do case "$1" in --ticks) n="$2" ;; --tick-log) log="$2" ;; esac; shift; done
echo "checksum 1000 0000000000000000"
awk -v n="$n" 'BEGIN { for (i = 0; i < n; i++) print (i < 500 ? 1000000000 : 1000) }' > "$log"
""",
}


class Parsing(unittest.TestCase):
    def test_checksums(self):
        text = "case 8 10000\nchecksum 1000 9bc2d29b53eecfea\nchecksum x y\nchecksum 2000\nnoise\nchecksum 2000 ab\n"
        self.assertEqual(result.checksums(text), {1000: "9bc2d29b53eecfea", 2000: "ab"})

    def test_checksums_must_all_match_up_to_the_last_tick(self):
        want = {1000: "a", 2000: "b", 3000: "c", 4000: "d"}
        self.assertTrue(result.checksum_ok({1000: "a", 2000: "b", 3000: "c", 4000: "d", 3300: "x"}, want, 4000))
        self.assertFalse(result.checksum_ok({1000: "a", 2000: "b", 3000: "x", 4000: "d"}, want, 4000))
        self.assertFalse(result.checksum_ok({1000: "a", 2000: "b", 3000: "c"}, want, 4000))
        self.assertTrue(result.checksum_ok({1000: "a", 2000: "b", 3000: "c", 3300: "x"}, want, 3300))
        self.assertFalse(result.checksum_ok({}, {}, 10000))
        self.assertFalse(result.checksum_ok({1000: "a"}, want, 999))

    def test_stats_are_median_nearest_rank_p99_and_max(self):
        self.assertEqual(result.stats(range(1, 101), 1), {"median": 50.5, "p99": 99, "max": 100, "runs": 1})
        self.assertEqual(result.stats([5] * 999 + [1000], 2), {"median": 5, "p99": 5, "max": 1000, "runs": 2})
        self.assertEqual(result.stats([3, 1, 2], 1)["p99"], 3)

    def test_the_warm_up_is_discarded(self):
        with tempfile.TemporaryDirectory() as tmp:
            log = Path(tmp) / "log"
            log.write_text("".join(f"{10**9}\n" for _ in range(500)) + "".join(f"{t}\n" for t in range(9500)))
            kept = result.durations(log, 10000, 500)
            self.assertEqual((len(kept), max(kept)), (9500, 9499))
            with self.assertRaisesRegex(ValueError, "10000 durations, not 10001"):
                result.durations(log, 10001, 500)

    def test_perf_counts(self):
        text = """# started on Thu Dec 24 10:00:00 2026

123,,cycles:u,1000,100.00,,
456,,instructions,1000,100.00,3.71,insn per cycle
<not supported>,,cache-misses,0,100.00,,
100,,cpu_core/branch-misses/u,500,50.00,,
<not counted>,,cpu_atom/branch-misses/u,0,0.00,,
23,,cpu_atom/branch-misses/u,500,50.00,,
7,,task-clock,1000,100.00,,
"""
        self.assertEqual(result.perf_counts(text),
                         {"cycles": 123, "instructions": 456, "cache_misses": None, "branch_misses": 123})
        self.assertEqual(result.perf_counts(""), dict.fromkeys(result.COUNTERS.values()))

    def test_peak_rss(self):
        text = '\tCommand being timed: "x"\n\tMaximum resident set size (kbytes): 98765\n\tExit status: 0\n'
        self.assertEqual(result.peak_rss_kb(text), 98765)
        self.assertIsNone(result.peak_rss_kb("Command terminated by signal 9\n"))

    def test_du_bytes(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp) / "out"
            (folder / "lib").mkdir(parents=True)
            (folder / "racer").write_bytes(b"x" * 3000)
            (folder / "lib" / "a.so").write_bytes(b"y" * 500)
            os.link(folder / "racer", folder / "racer-again")
            (folder / "link").symlink_to("racer")
            self.assertEqual(result.du_bytes(folder), 3000 + 500 + len("racer"))
            du = subprocess.run(["du", "-sb", folder], capture_output=True, text=True)
            if du.returncode == 0:  # GNU du, where there is one
                self.assertEqual(result.du_bytes(folder), int(du.stdout.split()[0]))
            self.assertIsNone(result.du_bytes(Path(tmp) / "missing"))


class Shellcheck(unittest.TestCase):
    def test_the_scripts_are_clean_where_shellcheck_is_installed(self):
        # scripts/gate.sh checks bench/*.sh only, and skips shellcheck where it isn't installed, as this test does.
        if shutil.which("shellcheck"):
            scripts = [BENCH / "run.sh", *sorted((BENCH / "lib").glob("*.sh")), *sorted(BENCH.glob("engines/*/*.sh"))]
            done = subprocess.run(["shellcheck", *scripts], capture_output=True, text=True)
            self.assertEqual(done.returncode, 0, done.stdout)


class Harness(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.bench = self.tmp / "bench"
        shutil.copytree(BENCH, self.bench, ignore=shutil.ignore_patterns("tests", "results", "out", "__pycache__"))
        shutil.copytree(self.bench / "engines/null", self.bench / "engines/null2")
        self.bin = stubs.stub_tools(self.tmp / "bin")
        self.root = stubs.fake_root(self.tmp / "root")
        self.log = self.tmp / "stub.log"
        self.out = self.tmp / "results" / "2027-02-01T10-00Z-test"

    def run_sh(self, *args, out=None, **stub):
        """run.sh's exit code and stderr, and its results by file name."""
        out = out or self.out
        env = stubs.environment(self.bin, self.root, log=str(self.log), **stub)
        done = subprocess.run(["bash", self.bench / "run.sh", "--out", out, *args], env=env, capture_output=True,
                              text=True)
        results = {p.name: json.loads(p.read_text()) for p in sorted(out.glob("*.json"))} if out.exists() else {}
        for name, it in results.items():
            self.assertEqual(list(validate.errors(it, SCHEMA)), [], name)
        return done.returncode, done.stderr, results

    def logged(self, tool):
        return [line.split(" ", 1)[1] for line in self.log.read_text().splitlines() if line.startswith(tool + " ")]

    def test_track_s_on_bare_metal(self):
        code, stderr, results = self.run_sh("--engine", "null,null2", "--track", "S", "--riders", "8,64", "--runs", "2")
        self.assertEqual(code, 0, stderr)
        self.assertEqual(sorted(results), sorted(f"{e}-S-{n}{p}.json" for e in ("null", "null2") for n in (8, 64)
                                                 for p in ("", "-allcores")))
        for name, it in results.items():
            self.assertEqual((it["publishable"], it["checksum_ok"], it["track"], it["run_id"]),
                             (True, True, "S", "2027-02-01T10-00Z-test"), name)
            self.assertEqual(it["case"]["pinned_cpu"], None if "allcores" in name else 2, name)
            self.assertEqual(it["metrics"]["tick_us"]["runs"], 2)
            self.assertEqual({k: it["metrics"][k] for k in stubs.COUNTS}, stubs.COUNTS)
            self.assertEqual(it["metrics"]["peak_rss_kb"], stubs.RSS_KB)
        it = results["null-S-8.json"]
        self.assertEqual(it["case"], {"riders": 8, "ticks": 10000, "pinned_cpu": 2})
        self.assertEqual(it["engine"], {"name": "null", "version": "1", "flags": (BENCH / "engines/null/VERSION")
                                        .read_text().splitlines()[1], "commit": "unknown"})
        self.assertEqual(it["machine"]["virt"], "none")
        # Pinned runs, then as many unpinned, with the engines taking turns within each.
        self.assertEqual(self.logged("taskset"), ["2"] * 8)
        runs = [(line.split("/engines/")[1].split("/")[0], line.split("--riders ")[1].split()[0])
                for line in self.logged("time")]
        self.assertEqual(runs, [("null", "8"), ("null2", "8")] * 4 + [("null", "64"), ("null2", "64")] * 4)
        raw = self.out / "raw"
        self.assertEqual(json.loads((raw / "machine.json").read_text()), it["machine"])
        self.assertEqual(sorted(p.name for p in (raw / "null/S-8/run-1").iterdir()),
                         ["log", "perf.csv", "stderr", "stdout", "time.txt"])
        self.assertEqual(result.checksums((raw / "null/S-8/run-2/stdout").read_text()), EXPECTED_8)

    def test_a_vm_is_refused_unless_allowed(self):
        vm = {"virt": "kvm", "perf": "broken", "time": "bsd"}
        code, stderr, results = self.run_sh("--engine", "null", "--track", "S", "--riders", "8", "--runs", "2", **vm)
        self.assertEqual(code, 1)
        self.assertIn("systemd-detect-virt says kvm", stderr)
        self.assertFalse(self.out.exists())

        code, stderr, results = self.run_sh("--engine", "null", "--track", "S", "--riders", "8", "--runs", "2",
                                            "--allow-vm", **vm)
        self.assertEqual(code, 0, stderr)
        self.assertIn("missing perf", stderr)
        self.assertEqual(sorted(results), ["null-S-8-allcores.json", "null-S-8.json"])
        for it in results.values():
            self.assertEqual((it["publishable"], it["checksum_ok"]), (False, True))
            self.assertEqual([k for k, v in it["metrics"].items() if v is None],
                             ["cycles", "instructions", "cache_misses", "branch_misses", "peak_rss_kb"])
            self.assertEqual(it["machine"]["virt"], "kvm")

    def test_a_missing_tool_is_refused_on_bare_metal_too(self):
        code, stderr, _ = self.run_sh("--engine", "null", "--track", "S", "--riders", "8", "--runs", "1",
                                      perf="broken")
        self.assertEqual(code, 1)
        self.assertIn("missing perf", stderr)
        self.assertIn("--allow-vm runs anyway", stderr)
        self.assertFalse(self.out.exists())

    def test_without_taskset_there_are_no_pinned_runs(self):
        code, stderr, results = self.run_sh("--engine", "null", "--track", "S", "--riders", "8", "--runs", "1",
                                            "--allow-vm", taskset="broken")
        self.assertEqual(code, 0, stderr)
        self.assertEqual(list(results), ["null-S-8-allcores.json"])
        self.assertFalse(results["null-S-8-allcores.json"]["publishable"])

    def test_a_noisy_governor_alone_is_let_through_by_allow_noisy(self):
        self.root = stubs.fake_root(self.tmp / "noisy", governors=("powersave",) * 4)
        code, _, _ = self.run_sh("--engine", "null", "--track", "S", "--riders", "8", "--runs", "1")
        self.assertEqual(code, 1)
        code, stderr, results = self.run_sh("--engine", "null", "--track", "S", "--riders", "8", "--runs", "1",
                                            "--allow-noisy")
        self.assertEqual(code, 0, stderr)
        self.assertEqual({it["publishable"] for it in results.values()}, {False})

    def test_wrong_checksums_are_recorded(self):
        liar = self.bench / "engines/liar"
        liar.mkdir()
        for name, text in LIAR.items():
            (liar / name).write_text(text)
            (liar / name).chmod(0o755)
        code, stderr, results = self.run_sh("--engine", "null,liar", "--track", "S", "--riders", "8", "--runs", "2")
        self.assertEqual(code, 0, stderr)
        self.assertIn("liar-S-8.json: checksums differ", stderr)
        self.assertEqual(results["liar-S-8.json"]["checksum_ok"], False)
        self.assertEqual(results["liar-S-8.json"]["metrics"]["tick_us"], {"median": 1, "p99": 1, "max": 1, "runs": 2})
        self.assertEqual(results["null-S-8.json"]["checksum_ok"], True)

    def test_track_r(self):
        code, stderr, results = self.run_sh("--engine", "null", "--track", "R", "--riders", "8", "--runs", "2")
        self.assertEqual(code, 0, stderr)
        it = results["null-R-8.json"]
        self.assertEqual((it["publishable"], it["checksum_ok"], it["case"]), (True, True, {"riders": 8, "frames": 3300}))
        self.assertEqual((it["metrics"]["frame_ms"]["runs"], it["metrics"]["peak_rss_kb"]), (2, stubs.RSS_KB))
        self.assertEqual(len((self.out / "raw/null/R-8/run-1/log").read_text().split()), 3300)
        self.assertEqual(self.logged("taskset"), [])

        code, stderr, results = self.run_sh("--engine", "null", "--track", "R", "--riders", "8", "--runs", "1",
                                            out=self.tmp / "lavapipe", gpu="llvmpipe (LLVM 17.0.6, 256 bits)")
        self.assertEqual(code, 0, stderr)
        self.assertIn("track R is measured on hardware only", stderr)
        self.assertFalse(results["null-R-8.json"]["publishable"])

    def test_track_b(self):
        source = (self.bench / "engines/null/null.py").read_text()
        code, stderr, results = self.run_sh("--engine", "null", "--track", "B", "--allow-vm")
        self.assertEqual(code, 0, stderr)
        it = results["null-B.json"]
        metrics = it["metrics"]
        self.assertEqual((it["case"], it["checksum_ok"]), (None, None))
        self.assertEqual([metrics[k]["runs"] for k in ("cold_build_s", "incremental_build_s", "startup_warm_ms")],
                         [5, 6, 10])
        self.assertEqual(metrics["binary_bytes"], stubs.STRIPPED_BYTES)
        self.assertEqual(metrics["ship_bytes"], result.du_bytes(self.bench / "engines/null/out"))
        self.assertEqual(metrics["loc"], stubs.SCC_CODE)
        self.assertEqual(metrics["unverified_lines"], len(source.splitlines()))
        self.assertEqual((self.bench / "engines/null/null.py").read_text(), source)
        self.assertEqual(self.logged("hyperfine")[:3], [
            f"--export-json {self.out}/raw/null/B/cold.json --runs 5 --prepare ./build.sh --clean ./build.sh",
            f"--export-json {self.out}/raw/null/B/incremental.json --runs 6 --prepare ./edit.sh ./build.sh",
            f"--export-json {self.out}/raw/null/B/startup-warm.json --warmup 3 ./run.sh --startup",
        ])
        if not os.access("/proc/sys/vm/drop_caches", os.W_OK):
            self.assertIn("missing drop_caches", stderr)
            self.assertEqual((metrics["startup_cold_ms"], it["publishable"]), (None, False))

    def test_bad_arguments(self):
        for args, why in [
            (["--engine", "null", "--track", "X"], "usage"),
            (["--engine", "nope", "--track", "S"], "no engine nope"),
            (["--engine", "../null", "--track", "S"], "no engine ../null"),
            (["--engine", "null", "--track", "S", "--runs", "0"], "--runs is a whole number"),
            (["--engine", "null", "--track", "S", "--riders", "8,x"], "--riders is a list"),
            (["--engine", "null", "--track"], "--track needs a value"),
        ]:
            code, stderr, _ = self.run_sh(*args)
            self.assertEqual(code, 1, args)
            self.assertIn(why, stderr, args)
        self.out.mkdir(parents=True)
        code, stderr, _ = self.run_sh("--engine", "null", "--track", "S", "--riders", "8", "--runs", "1")
        self.assertEqual(code, 1)
        self.assertIn("exists already", stderr)


if __name__ == "__main__":
    unittest.main()
