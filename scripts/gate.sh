#!/usr/bin/env bash
# The definition of done. CI runs this; run it locally before opening a PR.
#   Docs/specs checks always run.
#   Rattle builds and proofs run when a toolchain is found (see docs/BUILDING-RATTLE.md).
#   MIMESIS_REQUIRE_RATTLE=1 makes a missing toolchain a failure (the self-hosted CI job sets it).
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

echo "== specs and docs"
scripts/check-specs.sh

echo "== shell scripts"
if command -v shellcheck >/dev/null; then shellcheck scripts/*.sh; else echo "shellcheck not installed, skipped"; fi

echo "== rattle"
if scripts/rattle-env.sh >/dev/null 2>&1; then
  bazel test //...
else
  if [[ "${MIMESIS_REQUIRE_RATTLE:-0}" == 1 ]]; then
    echo "no Rattle toolchain found and MIMESIS_REQUIRE_RATTLE=1" >&2
    scripts/rattle-env.sh || true
    exit 1
  fi
  echo "no Rattle toolchain found: skipped Rattle build (docs/BUILDING-RATTLE.md)"
fi
echo "gate: ok"
