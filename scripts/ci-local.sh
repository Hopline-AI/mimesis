#!/usr/bin/env bash
# Runs exactly what the CI `gate` job runs, against an up-to-date origin/main, so a green run here means a green PR.
# Without a Rattle toolchain it skips the Rattle build, which CI never does: set MIMESIS_REQUIRE_RATTLE=1 to fail instead.
#   scripts/ci-local.sh            the full CI job
#   scripts/ci-local.sh --install  also install it as a git pre-push hook (skip once with `git push --no-verify`)
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
if [[ "${1:-}" == --install ]]; then
  hook="$(git rev-parse --git-path hooks)/pre-push"
  printf '#!/usr/bin/env bash\nexec "%s/scripts/ci-local.sh"\n' "$root" > "$hook"
  chmod +x "$hook"
  echo "installed pre-push hook: $hook"
fi
git fetch -q origin main || echo "ci-local: could not fetch origin/main, using the local copy"
[[ -x .harness/bin/diff-guard.sh ]] || scripts/ergane-helpers.sh
echo "== gate";        scripts/gate.sh
echo "== main sync";   .harness/bin/main-sync.sh
echo "== diff guard";  .harness/bin/diff-guard.sh
echo "ci-local: ok"
