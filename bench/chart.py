#!/usr/bin/env python3
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Draws one run's results as charts (specs/0012-benchmarks.md, "Charts"), with the Python standard library alone.

    python3 bench/chart.py bench/results/<run_id> --out bench/charts/

Writes one SVG per track and metric, TRACK-METRIC.svg: a horizontal bar per engine and case at the median, with a
whisker to the p99 for timings, mimesis in dusk gold and the others in greys, and a caption with the machine, the
versions and the fairness notes. Tracks are never mixed in one chart. Also writes summary.json, every metric charted
and the files left out. Leaves out unpublishable files, runs whose checksums differ, and track R on a software GPU.
Exits 2 if a file isn't a valid result, or one chart would mix machines.
"""

import argparse
import json
import sys
from pathlib import Path
from xml.sax.saxutils import escape

BENCH = Path(__file__).resolve().parent
sys.path.insert(0, str(BENCH / "lib"))
from validate import SCHEMA, errors

GOLD = "#d9a536"  # 0011 palette index 19, dusk gold
GREYS = ("#6b6b6b", "#8f8f8f", "#b0b0b0", "#cfcfcf")
SOFTWARE_GPUS = ("llvmpipe", "lavapipe", "swiftshader", "unknown")  # as bench/lib/result.py marks them
UNITS = (("_us", "µs"), ("_ms", "ms"), ("_s", "s"), ("_kb", "KiB"), ("_bytes", "bytes"))
PREBUILT = ("godot", "unity")
WIDTH, LABEL, BARS, ROW, TOP = 760, 230, 360, 26, 44


def unit(metric):
    return next((name for suffix, name in UNITS if metric.endswith(suffix)), "")


def left_out(result):
    """Why a result is not charted, or None."""
    if result["publishable"] is not True:
        return "publishable is false"
    if result["checksum_ok"] is False:
        return "checksum_ok is false"
    if result["track"] == "R" and any(it in result["machine"]["gpu"].lower() for it in SOFTWARE_GPUS):
        return "track R on a software GPU"
    return None


def load(folder):
    """The results in the folder to chart, and the files left out with why. Raises ValueError for a bad file."""
    if not folder.is_dir():
        raise ValueError(f"{folder}: no such folder")
    schema = json.loads(SCHEMA.read_text())
    kept, excluded = [], []
    for path in sorted(folder.glob("*.json")):
        try:
            result = json.loads(path.read_text())
        except json.JSONDecodeError as error:
            raise ValueError(f"{path}: not JSON: {error}") from None
        problems = list(errors(result, schema))
        if problems:
            raise ValueError(f"{path}: {problems[0]}")
        why = left_out(result)
        if why:
            excluded.append({"file": path.name, "why": why})
        else:
            kept.append(result)
    return kept, excluded


def case_label(result):
    case = result["case"]
    return "" if case is None else f"{case['riders']} riders"


def rows_of(results):
    """Each (track, metric) and its rows, one per engine and case, by case then median."""
    charts = {}
    for result in results:
        for metric, value in result["metrics"].items():  # the schema allows no null in a publishable result
            row = {"engine": result["engine"]["name"], "version": result["engine"]["version"],
                   "case": result["case"], "result": result}
            row.update(value if isinstance(value, dict) else {"value": value})
            charts.setdefault((result["track"], metric), []).append(row)
    for rows in charts.values():
        rows.sort(key=lambda r: ((r["case"] or {}).get("riders", 0), r.get("median", r.get("value")), r["engine"]))
    return dict(sorted(charts.items()))


def caption(track, metric, rows):
    """The caption's lines. Raises ValueError if the rows come from more than one machine."""
    machines = {json.dumps(r["result"]["machine"], sort_keys=True) for r in rows}
    if len(machines) > 1:
        raise ValueError(f"{track}-{metric}: the results come from {len(machines)} machines; one chart holds one")
    m = rows[0]["result"]["machine"]
    turbo = {True: "on", False: "off", None: "unknown"}[m["turbo"]]
    lines = [f"{m['cpu']}, {m['cores']} cores, SMT {'on' if m['smt'] else 'off'}, turbo {turbo}, "
             f"{m['governor']} governor, {m['kernel']}"]
    if track == "R":
        lines.append(f"GPU: {m['gpu']} ({m['gpu_driver']})")
    engines = {}
    for r in rows:
        e = r["result"]["engine"]
        engines.setdefault(e["name"], f"{e['name']} {e['version']} ({e['flags']})")
    lines.append("; ".join(engines[name] for name in sorted(engines)))
    if track == "B" and metric.endswith("build_s") and any(name in PREBUILT for name in engines):
        lines.append("Godot and Unity ship prebuilt engines, so their builds are cheap by construction.")
    if metric in ("binary_bytes", "ship_bytes") and "mimesis" in engines:
        lines.append("A Rattle FFI binary carries Rust's std in its image.")
    if metric.startswith("proof_check"):
        lines.append("mimesis proof checking, reported apart from its build time.")
    return lines


def number(x):
    return f"{x:,}" if isinstance(x, int) else f"{x:,.3g}"


def svg(track, metric, rows):
    """One chart's SVG text."""
    lines = caption(track, metric, rows)
    greys = {}
    for name in sorted({r["engine"] for r in rows} - {"mimesis"}):
        greys[name] = GREYS[len(greys) % len(GREYS)]
    top = max(max(r.get("p99", r.get("value", 0)), r.get("median", 0)) for r in rows) or 1
    scale = BARS / top
    height = TOP + ROW * len(rows) + 16 + 16 * len(lines)
    u = unit(metric)
    out = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{WIDTH}" height="{height}" '
           f'viewBox="0 0 {WIDTH} {height}" font-family="sans-serif" font-size="12">',
           f'<rect width="{WIDTH}" height="{height}" fill="#ffffff"/>',
           f'<text x="12" y="24" font-size="15" font-weight="bold">{escape(metric)}'
           f'{escape(f" ({u})" if u else "")}, track {track}, lower is better</text>']
    for k, r in enumerate(rows):
        y = TOP + ROW * k
        value = r.get("median", r.get("value"))
        label = r["engine"] + (f", {case_label(r['result'])}" if r["case"] else "")
        fill = GOLD if r["engine"] == "mimesis" else greys[r["engine"]]
        out.append(f'<text x="{LABEL - 8}" y="{y + 15}" text-anchor="end">{escape(label)}</text>')
        out.append(f'<rect class="bar" x="{LABEL}" y="{y + 3}" width="{value * scale:.1f}" height="{ROW - 8}" '
                   f'fill="{fill}"/>')
        end = value * scale
        if "p99" in r:
            end = max(end, r["p99"] * scale)
            out.append(f'<line class="p99" x1="{LABEL + value * scale:.1f}" x2="{LABEL + r["p99"] * scale:.1f}" '
                       f'y1="{y + ROW / 2 - 1}" y2="{y + ROW / 2 - 1}" stroke="#333333" stroke-width="1.5"/>')
        shown = number(value) + (f" (p99 {number(r['p99'])})" if "p99" in r else "")
        out.append(f'<text x="{LABEL + end + 6:.1f}" y="{y + 15}">{escape(shown)}</text>')
    y = TOP + ROW * len(rows) + 16
    for k, line in enumerate(lines):
        out.append(f'<text class="caption" x="12" y="{y + 16 * k}" fill="#555555" font-size="11">'
                   f'{escape(line)}</text>')
    out.append("</svg>")
    return "\n".join(out) + "\n"


def summary_row(r):
    row = {"engine": r["engine"], "version": r["version"], "case": r["case"]}
    row.update({k: r[k] for k in ("median", "p99", "max", "runs", "value") if k in r})
    return row


def chart(folder, out):
    """Writes the charts and summary.json; returns the summary."""
    results, excluded = load(folder)
    charts = rows_of(results)
    pages = {key: svg(*key, rows) for key, rows in charts.items()}
    out.mkdir(parents=True, exist_ok=True)
    metrics = []
    for (track, metric), rows in charts.items():
        name = f"{track}-{metric}.svg"
        (out / name).write_text(pages[(track, metric)])
        metrics.append({"track": track, "metric": metric, "unit": unit(metric), "chart": name,
                        "rows": [summary_row(r) for r in rows]})
    run_ids = sorted({r["run_id"] for r in results})
    summary = {"schema": "mimesis-charts/1", "run_id": run_ids[0] if len(run_ids) == 1 else folder.name,
               "metrics": metrics, "excluded": excluded}
    (out / "summary.json").write_text(json.dumps(summary, indent=2, ensure_ascii=False) + "\n")
    return summary


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("results", type=Path, help="bench/results/<run_id>")
    parser.add_argument("--out", type=Path, required=True, help="where the SVGs and summary.json go")
    args = parser.parse_args()
    try:
        summary = chart(args.results, args.out)
    except (OSError, ValueError) as error:
        print(f"chart: {error}", file=sys.stderr)
        return 2
    print(f"chart: {len(summary['metrics'])} charts, {len(summary['excluded'])} files left out, in {args.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
