#!/usr/bin/env python3
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Writes one result file from the raw measurements bench/run.sh made of an engine on one track and case
(specs/0012-benchmarks.md, "Results format"), after checking it against bench/schema/result.schema.json.

Tracks S and R pool the tick (or frame) durations of every run after the warm-up, ticks 0-499 or frames 0-299, into
the median, p99 and max; their counts are each run's, median_low over the runs. A run's checksums must match
bench/scene/expected.txt up to its last tick, or the file says checksum_ok: false. A metric no tool could measure is
null, and makes the file unpublishable.
"""

import argparse
import json
import os
import statistics
import sys
from pathlib import Path

from validate import SCHEMA, errors

BENCH = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(BENCH / "scene"))
from reference import expected

WARMUP = {"S": 500, "R": 300}
COUNTERS = {"cycles": "cycles", "instructions": "instructions", "cache-misses": "cache_misses",
            "branch-misses": "branch_misses"}
SOFTWARE_GPUS = ("llvmpipe", "lavapipe", "swiftshader", "unknown")


def checksums(text):
    """The `checksum TICK HEX` lines of a port's stdout, by tick."""
    found = {}
    for words in (line.split() for line in text.splitlines()):
        if len(words) == 3 and words[0] == "checksum" and words[1].isdigit():
            found[int(words[1])] = words[2]
    return found


def checksum_ok(got, want, length):
    """Every checksum `want` has up to the run's last tick is in `got` and the same; no checksum to compare fails."""
    due = [tick for tick in want if tick <= length]
    return bool(due) and all(got.get(tick) == want[tick] for tick in due)


def stats(values, runs):
    """The median, nearest-rank p99 and max of the values, pooled from `runs` runs."""
    ordered = sorted(values)
    return {"median": statistics.median(ordered), "p99": ordered[-(-99 * len(ordered) // 100) - 1],
            "max": ordered[-1], "runs": runs}


def durations(path, length, warmup):
    """A tick or frame log's nanosecond durations after the warm-up; the log must hold `length` of them."""
    values = [int(it) for it in path.read_text().split()]
    if len(values) != length:
        raise ValueError(f"{path}: {len(values)} durations, not {length}")
    return values[warmup:]


def perf_counts(text):
    """The counters in `perf stat -x,` output, None for one perf couldn't count. Event modifiers (cycles:u, when
    perf_event_paranoid is 2) are dropped, and a hybrid CPU's per-PMU lines (cpu_core/cycles/) are added up."""
    counts = {}
    for line in text.splitlines():
        fields = line.split(",")
        if line.startswith("#") or len(fields) < 3:
            continue
        event = fields[2].split(":")[0]
        name = COUNTERS.get(event.split("/")[1] if "/" in event else event)
        if name:
            counts.setdefault(name, None)
            if fields[0].isdigit():
                counts[name] = (counts[name] or 0) + int(fields[0])
    return {name: counts.get(name) for name in COUNTERS.values()}


def peak_rss_kb(text):
    """The peak RSS in GNU `time -v` output, or None."""
    for line in text.splitlines():
        key, _, value = line.strip().partition(": ")
        if key == "Maximum resident set size (kbytes)":
            return int(value)
    return None


def hyperfine(path, scale):
    """The timing in a `hyperfine --export-json` file, times `scale`; None without the file."""
    if not path.exists():
        return None
    times = json.loads(path.read_text())["results"][0]["times"]
    return stats([t * scale for t in times], len(times))


def du_bytes(folder):
    """What GNU `du -sb` prints (coreutils 9): the apparent size of the files and links in a folder, directories
    counting zero and hard links once."""
    if not folder.is_dir():
        return None
    seen, total = set(), 0
    for top, dirs, files in os.walk(folder):
        links = [name for name in dirs if os.path.islink(os.path.join(top, name))]  # os.walk doesn't enter these
        for name in files + links:
            st = os.lstat(os.path.join(top, name))
            if (st.st_dev, st.st_ino) not in seen:
                seen.add((st.st_dev, st.st_ino))
                total += st.st_size
    return total


def read(path, parse):
    return parse(path.read_text()) if path.exists() else None


def median_count(values):
    return None if None in values else statistics.median_low(values)


def run_metrics(track, raw, riders, length):
    """Track S or R: the metrics of the run folders in `raw`, and whether every run's checksums are right."""
    runs = sorted(raw.glob("run-*"))
    if not runs:
        raise ValueError(f"{raw}: no runs")
    want = checksums("\n".join(expected(BENCH / "scene" / "expected.txt").get(riders, [])))
    pooled, ok, rss, counters = [], True, [], []
    for run in runs:
        pooled += durations(run / "log", length, WARMUP[track])
        ok &= checksum_ok(checksums((run / "stdout").read_text()), want, length)
        rss.append(read(run / "time.txt", peak_rss_kb))
        counters.append(read(run / "perf.csv", perf_counts) or dict.fromkeys(COUNTERS.values()))
    if track == "R":
        return {"frame_ms": stats([ns / 1e6 for ns in pooled], len(runs)), "peak_rss_kb": median_count(rss)}, ok
    metrics = {"tick_us": stats([ns / 1e3 for ns in pooled], len(runs))}
    metrics |= {name: median_count([it[name] for it in counters]) for name in COUNTERS.values()}
    return metrics | {"peak_rss_kb": median_count(rss)}, ok


def build_metrics(raw, engine_dir):
    """Track B: what run.sh measured in `raw`, and the port's own metrics from its metrics.sh."""
    binary = raw / "racer"
    return json.loads((raw / "metrics.json").read_text()) | {
        "cold_build_s": hyperfine(raw / "cold.json", 1),
        "incremental_build_s": hyperfine(raw / "incremental.json", 1),
        "binary_bytes": binary.stat().st_size if binary.exists() else None,
        "ship_bytes": du_bytes(engine_dir / "out"),
        "startup_warm_ms": hyperfine(raw / "startup-warm.json", 1000),
        "startup_cold_ms": hyperfine(raw / "startup-cold.json", 1000),
        "loc": read(raw / "scc.json", lambda text: sum(lang["Code"] for lang in json.loads(text))),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--engine", required=True)
    parser.add_argument("--track", choices="SRB", required=True)
    parser.add_argument("--riders", type=int, help="tracks S and R")
    parser.add_argument("--length", type=int, help="ticks (track S) or frames (track R) in each run")
    parser.add_argument("--pin", type=int, help="the CPU track S runs were pinned to, if any")
    parser.add_argument("--raw", type=Path, required=True, help="the raw measurements: run-*/ folders, or track B's")
    parser.add_argument("--machine", type=Path, required=True, help="machine.json")
    parser.add_argument("--run-id", required=True)
    parser.add_argument("--commit", required=True)
    parser.add_argument("--publishable", choices=("true", "false"), required=True, help="what machine.sh said")
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()

    machine = json.loads(args.machine.read_text())
    engine_dir = BENCH / "engines" / args.engine
    version, flags = ((engine_dir / "VERSION").read_text().splitlines() + ["", ""])[:2]
    if args.track == "B":
        case, ok, metrics = None, None, build_metrics(args.raw, engine_dir)
    else:
        metrics, ok = run_metrics(args.track, args.raw, args.riders, args.length)
        case = ({"riders": args.riders, "frames": args.length} if args.track == "R"
                else {"riders": args.riders, "ticks": args.length, "pinned_cpu": args.pin})

    why_not = [f"{name} unmeasured" for name, value in metrics.items() if value is None]
    if args.track == "R" and any(it in machine["gpu"].lower() for it in SOFTWARE_GPUS):
        why_not.append(f"the GPU is {machine['gpu']}: track R is measured on hardware only")
    if args.publishable == "true" and why_not:
        print(f"result.py: {args.out.name} is not publishable: {', '.join(why_not)}", file=sys.stderr)

    result = {
        "schema": "mimesis-bench/1",
        "run_id": args.run_id,
        "publishable": args.publishable == "true" and not why_not,
        "machine": machine,
        "engine": {"name": args.engine, "version": version.strip(), "flags": flags.strip(), "commit": args.commit},
        "track": args.track,
        "case": case,
        "checksum_ok": ok,
        "metrics": metrics,
    }
    problems = list(errors(result, json.loads(SCHEMA.read_text())))
    if problems:
        print(f"result.py: {args.out} breaks the schema:\n  " + "\n  ".join(problems), file=sys.stderr)
        return 1
    args.out.write_text(json.dumps(result, indent=2) + "\n")
    if ok is False:
        print(f"result.py: {args.out.name}: checksums differ from bench/scene/expected.txt", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
