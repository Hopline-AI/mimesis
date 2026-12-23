#!/usr/bin/env bash
# The definition of done. CI runs this; run it locally before opening a PR.
#   Docs/specs checks and scripts/tests/*-test.sh always run.
#   Rattle builds and proofs run when a toolchain is found (see docs/BUILDING-RATTLE.md).
#   MIMESIS_REQUIRE_RATTLE=1 makes a missing toolchain a failure (the CI gate sets it).
#   MIMESIS_BAZEL_CONFIG=ci runs Bazel with --config=ci from .bazelrc.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

echo "== specs and docs"
scripts/check-specs.sh

echo "== diagnostic codes"
scripts/check-diag.sh

echo "== shell scripts"
if command -v shellcheck >/dev/null; then shellcheck scripts/*.sh scripts/tests/*.sh; else echo "shellcheck not installed, skipped"; fi
for t in scripts/tests/*-test.sh; do bash "$t"; done

echo "== rattle"
if scripts/rattle-env.sh >/dev/null 2>&1; then
  (set -x; bazel test ${MIMESIS_BAZEL_CONFIG:+"--config=$MIMESIS_BAZEL_CONFIG"} //...)
else
  if [[ "${MIMESIS_REQUIRE_RATTLE:-0}" == 1 ]]; then
    echo "no Rattle toolchain found and MIMESIS_REQUIRE_RATTLE=1" >&2
    scripts/rattle-env.sh || true
    exit 1
  fi
  echo "no Rattle toolchain found: skipped Rattle build (docs/BUILDING-RATTLE.md)"
fi
echo "gate: ok"
