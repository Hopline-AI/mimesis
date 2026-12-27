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
for c in import bench timelapse; do
  expect 1 CLI003 "$c"
  [[ -z $out ]] || fail "$c: wrote to stdout"
  grep -q "\`mimesis $c\` is not implemented yet" <<< "$err" || fail "$c: no message"
done
expect 1 CLI003 import --src assets --out out.mpak --check
expect 2 CLI001 import --out

# golden (specs/0011, "Golden-image tests") reads its cases and the goldens beside them: a missing case exits 1 with
# CLI004 naming it, and a malformed case or golden gives STY012 at the line. Once every file reads, the case still
# has to render, which the command line can't do yet: CLI003.
cases=$(mktemp -d)
expect 2 CLI001 golden
expect 2 CLI001 golden check
expect 2 CLI001 golden update a.case b.case
expect 2 CLI001 golden check "$cases/start.png"
expect 1 CLI004 golden check "$cases/missing.case"
grep -q "can't read the case \`$cases/missing.case\`" <<< "$err" || fail "golden: the missing case isn't named"
printf 'game games/gilt_coast\ntick soon\n' > "$cases/bad.case"
printf 'size 480 270\nfnv1a64 0x60875c1aecbcd2b5\ndriver llvmpipe\n' > "$cases/bad.golden"
expect 1 STY012 golden check "$cases/bad.case"
grep -q "^$cases/bad.case:2: error STY012" <<< "$err" || fail "golden: the bad tick line isn't named"
printf 'game games/gilt_coast\ntick 240\n' > "$cases/start.case"
expect 1 CLI004 golden check "$cases/start.case"
grep -q "can't read the golden \`$cases/start.golden\`" <<< "$err" || fail "golden: the missing golden isn't named"
expect 1 CLI003 golden update "$cases/start.case"
printf 'size 480 270\nfnv1a64 0x60875c1a\ndriver llvmpipe\n' > "$cases/start.golden"
expect 1 STY012 golden check "$cases/start.case" --tolerant
cp "$cases/bad.golden" "$cases/start.golden"
expect 1 CLI003 golden check "$cases/start.case" --reference "$cases"
grep -q 'rendering isn.t in the command line yet' <<< "$err" || fail "golden: CLI003 doesn't say why"
rm -rf "$cases"

# review (specs/0011, "mimesis review: objective metrics") measures screenshots against the preset at
# presets/<name>.preset in the project root and prints one JSON object of them; a pixel outside the palette is
# STY020 and exits 1, a share outside its band is a warning.
shots=$(mktemp -d)
mkdir "$shots/presets"
printf 'mimesis-preset 1\n[palette]\ncolor #000000\ncolor #ffffff\n[camera]\nhorizon 0.5\n[review]\ngold_share 0 1\ndark_share 0 1\nhighlight_share 0 1\nhud_contrast 4.5\nedge_density 0 1\n' > "$shots/presets/bw.preset"
python3 - "$shots" <<'PY'
import struct, sys, zlib
def png(path, rows):
    raw = b"".join(b"\0" + bytes(c for p in row for c in (p >> 16, p >> 8 & 255, p & 255, 255)) for row in rows)
    chunk = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    head = struct.pack(">IIBBBBB", len(rows[0]), len(rows), 8, 6, 0, 0, 0)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", head) + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))
png(sys.argv[1] + "/a.png", [[0xFFFFFF] * 4] * 2 + [[0] * 4] * 2)
png(sys.argv[1] + "/b.png", [[0xFFFFFF] * 4] * 2 + [[0] * 3 + [0x123456]] * 2)
PY
expect 2 CLI001 review "$shots/a.png"
expect 1 CLI004 review "$shots/a.png" --preset bw
grep -q "can't read the preset \`presets/bw.preset\`" <<< "$err" || fail "review: the missing preset isn't named"
expect 0 - --root "$shots" review "$shots/a.png" --preset bw
first=$out
python3 -c 'import json, sys
r = json.loads(sys.stdin.read())["reviews"]
assert len(r) == 1 and r[0]["palette_conformance"] == 1 and r[0]["horizon_row"] == 2 and r[0]["dark_share"] == 0.5, r' \
  <<< "$out" || fail "review: the metrics are wrong"
expect 0 - --root "$shots" review "$shots/a.png" --preset bw
[[ $out == "$first" ]] || fail "review: two runs differ"
expect 1 STY020 --root "$shots" --json review "$shots/a.png" "$shots/b.png" --preset bw
python3 -c 'import json, sys
r = json.loads(sys.stdin.read())["reviews"]
assert [x["file"].rsplit("/", 1)[1] for x in r] == ["a.png", "b.png"] and r[1]["palette_conformance"] == 0.875, r' \
  <<< "$out" || fail "review --json: stdout is not one object of both screenshots"
sed -i.bak 's/dark_share 0 1/dark_share 0 0.25/' "$shots/presets/bw.preset"
expect 0 STY022 --root "$shots" review "$shots/a.png" --preset bw
expect 1 CLI003 review --assets "$shots" --preset bw
rm -rf "$shots"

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

# `replay play` and `replay hash` need a game: the golden game's binary (engine/app/tests/golden) and its checked-in
# replay. The replay pins its scene by its path in the workspace, so this runs from the workspace (bazel: its runfiles).
game=${2:-bazel-bin/engine/app/tests/golden/golden}
replay=${3:-engine/app/testdata/golden.replay}
golden() { local bin=$game; expect "$@"; }
h() { awk -v t="$1" '$1 == "h" && $2 == t { print $3 }' "$replay"; }
fnv() { python3 -c 'import sys
h = 0xcbf29ce484222325
for b in open(sys.argv[1], "rb").read():
    h = ((h ^ b) * 0x100000001b3) % 2**64
print("0x%016x" % h)' "$1"; }
if [[ ! -x $game || ! -f $replay ]]; then
  fail "no golden binary or replay: build //engine/app/tests/golden, or pass both paths"
else
  ticks=$(awk '$1 == "ticks" { print $2 }' "$replay")
  golden 0 - replay hash "$replay"
  want="ticks $ticks"$'\n'"hash 600 $(h 600)"$'\n'"hash 1200 $(h 1200)"$'\n'"final_hash $(h "$ticks")"
  [[ $out == "$want" ]] || fail "replay hash: not the replay's own h lines"
  golden 0 - replay play "$replay" --verify
  grep -qx "verified $(grep -c '^h ' "$replay")" <<< "$out" || fail "replay play --verify: not every h line checked"
  golden 0 - --json replay play "$replay" --verify --until 600
  python3 -c 'import json, sys
d = json.loads(sys.stdin.read())
assert d == {"ticks": 600, "final_hash": sys.argv[1], "verified": 10}, d' "$(h 600)" <<< "$out" \
    || fail "replay play --json --until 600: wrong result"

  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  # A tampered h line: play --verify names its tick, the tampered hash and the world's.
  sed 's/^h 120 .*/h 120 0x0000000000000001/' "$replay" > "$tmp/h.replay"
  golden 1 RPL007 replay play "$tmp/h.replay" --verify
  grep -qx "first_divergence 120 0x0000000000000001 $(h 120)" <<< "$out" || fail "tampered h line: wrong divergence"
  grep -q "h.replay: error RPL007: after tick 120 the state hash is $(h 120)" <<< "$err" || fail "RPL007: no message"
  # Tampered input: Up taken off the first run that holds it, so it spawns half as much. The first h line after
  # the run's first tick differs.
  awk -v out="$tmp/k.replay" '
    $1 == "k" && !done && $3 ~ /U/ { sub(/U/, "", $3); if ($3 == "") $3 = "-"; from = t + 1; done = 1 }
    $1 == "k" { t += $2 }
    $1 == "h" && done && !first && $2 >= from { first = $2 }
    { print > out }
    END { print first }' "$replay" > "$tmp/first"
  golden 1 RPL007 replay play "$tmp/k.replay" --verify
  grep -q "^first_divergence $(cat "$tmp/first") $(h "$(cat "$tmp/first")") " <<< "$out" \
    || fail "tampered input: divergence not at tick $(cat "$tmp/first")"

  # The paths the replay pins are inside --root.
  mkdir -p "$tmp/root/engine/app/testdata"
  { cat engine/app/testdata/golden.scene; echo "entity extra"; } > "$tmp/root/engine/app/testdata/golden.scene"
  golden 1 RPL004 --root "$tmp/root" replay hash "$replay"
  golden 1 CLI004 --root "$tmp/none" replay hash "$replay"
  pinned="can't read \`engine/app/testdata/golden.scene\`, which the replay pins"
  grep -q "$pinned" <<< "$err" || fail "CLI004: no message"
  golden 1 CLI004 replay hash "$tmp/none.replay"
  golden 1 CLI003 replay record games/demo --out "$tmp/r.replay"
  golden 2 CLI001 replay hash
  golden 2 CLI001 replay hash "$replay" --verify
  golden 2 CLI001 replay play "$replay" --until soon

  # A scene's prefabs are read too, relative to it.
  mkdir -p "$tmp/p/scenes" "$tmp/p/prefabs"
  printf 'mimesis-scene 1\ncapacity entities 8\nentity a from "../prefabs/p.scene"\n' > "$tmp/p/scenes/s.scene"
  printf 'mimesis-scene 1\nentity p\n  Transform pos=(1,0,0)\nentity q parent p from "q.scene"\n' \
    > "$tmp/p/prefabs/p.scene"
  printf 'mimesis-scene 1\nentity q\n  Transform pos=(0,1,0)\n' > "$tmp/p/prefabs/q.scene"
  { echo "mimesis-replay 1"; echo "engine $(printf '0%.0s' {1..40}) 0x0000000000000000"
    grep '^schema ' "$replay"; echo "scene \"scenes/s.scene\" $(fnv "$tmp/p/scenes/s.scene")"; echo "seed 1"
    echo "ticks 0"; } > "$tmp/p.replay"
  golden 0 - --root "$tmp/p" replay hash "$tmp/p.replay"
  grep -qx "ticks 0" <<< "$out" || fail "prefab scene: no result"
  rm "$tmp/p/prefabs/q.scene"
  golden 1 SCN --root "$tmp/p" replay hash "$tmp/p.replay"
  grep -q 'no prefab file at "prefabs/q.scene"' <<< "$err" || fail "missing prefab: not named"

  # headless: the golden scene stepped 600 ticks gives one state hash, run after run. Through the replay, which pins
  # that scene, it is the replay's own h line, and --hash-out writes the same hash.
  golden 0 - headless engine/app/testdata --ticks 600
  first=$out
  { [[ $(head -n 1 <<< "$out") == "tick 600" ]] && grep -qxE 'state_hash 0x[0-9a-f]{16}' <<< "$out"; } \
    || fail "headless: not a tick and a state_hash"
  golden 0 - headless engine/app/testdata --ticks 600
  [[ $out == "$first" ]] || fail "headless: a second run gives another hash"
  golden 0 - --json headless engine/app/testdata --ticks 600 --replay "$replay" --hash-out "$tmp/h.txt"
  python3 -c 'import json, sys
d = json.loads(sys.stdin.read())
assert d == {"tick": 600, "state_hash": sys.argv[1], "screenshots": []}, d' "$(h 600)" <<< "$out" \
    || fail "headless --replay: not the replay's h line"
  [[ $(cat "$tmp/h.txt") == "$(h 600)" ]] || fail "headless --hash-out: wrote $(cat "$tmp/h.txt")"
  golden 1 CLI005 headless engine/app/testdata --ticks 1 --hash-out "$tmp/none/h.txt"
  [[ -z $out ]] || fail "headless --hash-out: printed a result though the hash wasn't written"
  golden 1 CLI004 headless "$tmp/none" --ticks 1
  golden 2 CLI001 headless engine/app/testdata
fi

echo "$ran runs, $failed failures"
[[ $failed == 0 ]]
