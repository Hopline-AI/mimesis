#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Writes bench/out/measured.json from the cheap, deterministic measurements that exist so far
# (specs/0012-benchmarks.md, "Budgets"). Today that is the size of demo/hello's programs, from the
# bench/out/sizes.json that `bazel run //demo/hello:sizes` writes; with no such file it records nothing.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p bench/out
python3 - <<'PY'
import json
from pathlib import Path

values = {}
sizes = Path("bench/out/sizes.json")
if sizes.exists():
    built = json.loads(sizes.read_text())
    values["binary.hello_bytes"] = built["hello"]
    values["binary.hello_ffi_bytes"] = built["hello_ffi"]
Path("bench/out/measured.json").write_text(json.dumps({"schema": "mimesis-measured/1", "values": values}) + "\n")
print(f"bench/out/measured.json: {len(values)} values")
PY
