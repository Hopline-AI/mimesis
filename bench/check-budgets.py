#!/usr/bin/env python3
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Checks measured values against bench/budgets.toml (specs/0012-benchmarks.md, "Budgets").

Prints one JSON diagnostic per budget: BUD001 exceeded, BUD002 unmeasured, BUD003 within budget. Exits 1 if a
budget is exceeded, or required and unmeasured; 2 if the files are malformed. A budget with enforce = "report" has
no max: it is printed when measured and never fails.
"""

import argparse
import json
import sys
import tomllib
from pathlib import Path

HINT = "raising a budget needs an owner PR"
ENFORCE = ("gate", "bench", "report")


def check(budgets, values, enforce):
    """Returns the diagnostics for one --enforce mode and whether any of them fails it."""
    lines, failed = [], False
    for budget in budgets:
        kind = budget.get("enforce")
        if kind not in ENFORCE:
            raise ValueError(f"budget {budget.get('id')!r}: enforce is {kind!r}, not one of {', '.join(ENFORCE)}")
        if kind == "report":
            if budget["id"] in values:
                lines.append(line("BUD003", budget["id"], values[budget["id"]], None))
            continue
        if not isinstance(budget.get("max"), (int, float)):
            raise ValueError(f"budget {budget.get('id')!r}: enforce = {kind!r} needs a numeric max")
        if kind != enforce:
            continue
        value = values.get(budget["id"])
        if value is None:
            failed |= budget.get("required", False) is True
            lines.append(line("BUD002", budget["id"], None, budget["max"]))
        elif value > budget["max"]:
            failed = True
            lines.append(line("BUD001", budget["id"], value, budget["max"]))
        else:
            lines.append(line("BUD003", budget["id"], value, budget["max"]))
    return lines, failed


def line(code, id, value, max):
    return json.dumps({"code": code, "id": id, "value": value, "max": max, "hint": HINT})


def load(budgets_path, measured_path):
    budgets = tomllib.loads(Path(budgets_path).read_text())
    if budgets.get("schema") != "mimesis-budgets/1":
        raise ValueError(f"{budgets_path}: schema is not mimesis-budgets/1")
    measured = json.loads(Path(measured_path).read_text())
    if measured.get("schema") != "mimesis-measured/1":
        raise ValueError(f"{measured_path}: schema is not mimesis-measured/1")
    return budgets.get("budget", []), measured.get("values", {})


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--enforce", required=True, choices=["gate", "bench"])
    parser.add_argument("--measured", required=True, help="bench/out/measured.json, as measure-gate.sh writes it")
    parser.add_argument("--budgets", default=Path(__file__).resolve().parent / "budgets.toml")
    args = parser.parse_args()
    try:
        budgets, values = load(args.budgets, args.measured)
        lines, failed = check(budgets, values, args.enforce)
    except (OSError, ValueError, KeyError) as error:
        print(f"check-budgets: {error}", file=sys.stderr)
        return 2
    print("\n".join(lines))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
