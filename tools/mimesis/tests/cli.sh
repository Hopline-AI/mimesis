#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The mimesis binary's usage errors and exit codes, for each command (specs/0010-agent-interface.md, "CLI"). Under
# `bazel test //tools/mimesis:cli` it runs the binary that bazel built; by hand, pass its path as $1 or build
# //tools/mimesis:mimesis first.
# shellcheck disable=SC2016 # the backticks are literal: messages quote commands in them
set -uo pipefail
bin=${1:-tools/mimesis/main/mimesis}
[[ -x $bin ]] || bin=bazel-bin/tools/mimesis/main/mimesis
[[ -x $bin ]] || { echo "FAIL: no mimesis binary; build //tools/mimesis:mimesis or pass its path"; exit 1; }
failed=0 ran=0
out="" err="" status=0
fail() { echo "FAIL: $*"; echo "  stdout: $out"; echo "  stderr: $err"; failed=$((failed + 1)); }
cli() {
  local o e
  o=$(mktemp) e=$(mktemp)
  "$bin" "$@" > "$o" 2> "$e"; status=$?
  out=$(cat "$o") err=$(cat "$e")
  rm -f "$o" "$e"
  ran=$((ran + 1))
}
# expect STATUS CODE ARGS...: exits STATUS, and stderr names CODE (or is empty for -).
expect() {
  local want=$1 code=$2; shift 2
  cli "$@"
  [[ $status == "$want" ]] || fail "mimesis $*: exit $status, want $want"
  if [[ $code == - ]]; then [[ -z $err ]] || fail "mimesis $*: wrote to stderr"
  else grep -q "$code" <<< "$err" || fail "mimesis $*: stderr lacks $code"; fi
}

expect 0 - --help
grep -q '^usage: mimesis ' <<< "$out" || fail "--help: no usage line"
expect 2 CLI001
expect 2 CLI001 --quiet
expect 2 CLI001 frobnicate
grep -q 'not a command' <<< "$err" || fail "frobnicate: no message"
expect 2 CLI001 imprt
grep -q 'did you mean `mimesis import`' <<< "$err" || fail "imprt: no suggestion"
expect 2 CLI002 --jsn
grep -q 'did you mean `--json`' <<< "$err" || fail "--jsn: no suggestion"
expect 2 CLI001 --root
expect 2 CLI002 bench --web
grep -q '`--web` is a flag of `mimesis package`' <<< "$err" || fail "bench --web: doesn't name the flag's command"

# The commands that need no game are stubs for now: CLI003, exit 1, nothing on stdout.
for c in import bench golden review timelapse; do
  expect 1 CLI003 "$c"
  [[ -z $out ]] || fail "$c: wrote to stdout"
  grep -q "\`mimesis $c\` is not implemented yet" <<< "$err" || fail "$c: no message"
done
expect 1 CLI003 import --src assets --out out.mpak --check
expect 2 CLI001 import --out

# A command that steps a game needs that game's binary, which the error names.
for c in run headless package mcp replay screenshot; do
  expect 2 CLI001 "$c" games/demo
  grep -q "the game's own binary, such as \`gilt_coast $c" <<< "$err" || fail "$c: doesn't name the game binary"
done
expect 2 CLI002 headless games/demo --tick 5
grep -q 'did you mean `--ticks`' <<< "$err" || fail "--tick: no suggestion"

# --json: one JSON object per line on stderr, wherever the flag is.
for args in "bench --json" "--json frobnicate" "headless --json games/demo"; do
  # shellcheck disable=SC2086 # the words are the arguments
  cli $args
  python3 -c 'import json, sys
lines = sys.stdin.read().splitlines()
assert len(lines) == 1, lines
d = json.loads(lines[0])
assert d["severity"] == "error" and d["code"].startswith("CLI") and d["docs"].startswith("docs/diagnostics.md#cli"), d' \
    <<< "$err" || fail "mimesis $args: stderr is not one JSON diagnostic"
done

echo "$ran runs, $failed failures"
[[ $failed == 0 ]]
