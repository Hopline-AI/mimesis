#!/usr/bin/env bash
# Puts Ergane's CI helpers (diff-guard, main-sync, lander, ...) into .harness/bin, which is git-ignored:
# Ergane is private, so its code is never committed to this public repo.
#   In CI:   ERGANE_DEPLOY_KEY (a read-only deploy key on 2002Bishwajeet/ergane) clones the pinned release.
#   Locally: uses the installed plugin (claude plugin install ergane@ergane-harness --scope project).
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
ref="$(jq -r '.extraKnownMarketplaces["ergane-harness"].source.ref' .claude/settings.json)"
version="${ref#v}"
if [[ -n "${ERGANE_DEPLOY_KEY:-}" ]]; then
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  printf '%s\n' "$ERGANE_DEPLOY_KEY" > "$tmp/key"
  chmod 600 "$tmp/key"
  # GitHub's published SSH host key (https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/githubs-ssh-key-fingerprints)
  echo 'github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl' > "$tmp/known_hosts"
  GIT_SSH_COMMAND="ssh -i $tmp/key -o IdentitiesOnly=yes -o UserKnownHostsFile=$tmp/known_hosts -o StrictHostKeyChecking=yes" \
    git clone -q --depth 1 --branch "$ref" git@github.com:2002Bishwajeet/ergane.git "$tmp/ergane"
  "$tmp/ergane/bin/ergane" vendor
else
  plugin="${ERGANE_HOME:-$HOME/.claude/plugins/cache/ergane-harness/ergane/$version}"
  [[ -x "$plugin/bin/ergane" ]] || { echo "ergane-helpers: Ergane $version not installed at $plugin (claude plugin install ergane@ergane-harness --scope project)" >&2; exit 1; }
  "$plugin/bin/ergane" vendor
fi
