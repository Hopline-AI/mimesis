#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The generated World (engine/world/src/generated/world.rt) keeps the shape that specs/0009-assets-schema.md asks
# for, so that no generated declaration grows with the schema: each component has its own new_ and despawn_
# function, each that isn't derived and each resource and event type its own hash_, encode_ and decode_, none of
# them more than a few lines; and World::new, despawn, world_hash, encode_world and decode_world only call them, in
# schema order. Then copies with each kind of fault must fail.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
world="$root/engine/world/src/generated/world.rt"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# "kind member derived" per type, in schema order; member is the World's field, as tools/schemagen names it. Schema
# order groups the types by kind, as 0009's World does: every component, then every resource, then every event, each
# kind in the order the schema files give it.
types() {
  grep -v '^[[:space:]]*\(#\|$\)' "$root/engine/schema/schema.list" | while read -r file; do cat "$root/$file"; done |
    awk 'function snake(s,   out, i, c) {
           out = ""
           for (i = 1; i <= length(s); i++) { c = substr(s, i, 1); if (i > 1 && c ~ /[A-Z]/) out = out "_"; out = out tolower(c) }
           return out
         }
         $1 == "component" || $1 == "resource" || $1 == "event" {
           derived = 0; for (i = 4; i <= NF; i++) if ($i == "derived") derived = 1
           n[$1]++; line[$1, n[$1]] = $1 " " ($1 == "event" ? "ev_" : "") snake($2) " " derived
         }
         END {
           split("component resource event", kinds, " ")
           for (k = 1; k <= 3; k++) for (i = 1; i <= n[kinds[k]]; i++) print line[kinds[k], i]
         }'
}

# body FILE SIGNATURE: the lines of the function whose first line starts with SIGNATURE, to its closing brace.
body() {
  awk -v sig="$2" 'index($0, sig) { on = 1; indent = match($0, /[^ ]/) - 1; next }
                   on && substr($0, 1, indent + 1) == sprintf("%" indent "s}", "") { exit }
                   on && !/^ *\{$/ && !/^ *ensures/ { print }' "$1"
}

# expect WHAT WANT GOT: the calls a top-level function makes, in order, are WANT.
expect() { [[ "$2" == "$3" ]] || { echo "$1 calls [$3], want [$2]"; return 1; }; }

check() {
  local f=$1 problems=0 sets="" stored="" news="" kind m derived name lines
  while read -r kind m derived; do
    [[ $kind == component ]] && sets+="$m "
    [[ $kind == component && $derived == 1 ]] || stored+="$m "
    news+="$m "
    names="new_$m"
    [[ $kind == component ]] && names+=" despawn_$m"
    [[ $kind == component && $derived == 1 ]] || names+=" hash_$m encode_$m decode_$m"
    for name in $names; do
      lines=$(grep -c "^fn $name(" "$f" || true)
      if [[ $lines != 1 ]]; then echo "fn $name is defined $lines times, want once"; problems=$((problems + 1)); continue; fi
      lines=$(body "$f" "fn $name(" | wc -l)
      if ((lines > 3)); then echo "fn $name has $lines lines, want at most 3"; problems=$((problems + 1)); fi
    done
    if [[ $kind == component && $derived == 1 ]]; then
      for name in hash_$m encode_$m decode_$m; do
        if grep -q "^fn $name(" "$f"; then echo "fn $name exists, but $m is derived"; problems=$((problems + 1)); fi
      done
    fi
  done < <(types)

  # Each top-level function, its lines reduced to the per-type calls; any other line is a fault.
  calls() {
    body "$f" "$1" | sed -E "$2" | while read -r line; do
      [[ -z $line ]] && continue
      # A field set from its own new_ reads "call:field=name"; the two must match.
      if [[ $line == call:*=* && ${line#call:} == "${line#*=}=${line#*=}" ]]; then line=call:${line#*=}; fi
      if [[ $line == call:* && $line != *=* ]]; then printf '%s ' "${line#call:}"; else printf 'LINE(%s) ' "$line"; fi
    done
  }
  expect "World::new" "$news" "$(calls 'pub fn new(c: &Capacities)' \
    's/^ *Ok\(World \{$//; s/^ *\}\)$//; s/^ *tick: 0,$//; s/^ *rng: Rng::from_seed\(0\),$//;
     s/^ *entities: Entities::with_capacity\(c\.entities\)\?,$//;
     s/^ *([a-z0-9_]+): new_([a-z0-9_]+)\(c?\)\??,$/call:\1=\2/')" || problems=$((problems + 1))
  expect "World::despawn" "$sets" "$(calls 'pub fn despawn(&mut self, e: Entity)' \
    's/^ *if !self\.entities\.despawn\(e\) \{$//; s/^ *return false;$//; s/^ *\}$//; s/^ *true$//;
     s/^ *despawn_([a-z0-9_]+)\(self, e\);$/call:\1/')" || problems=$((problems + 1))
  expect "world_hash" "$stored" "$(calls 'pub fn world_hash(' \
    's/^ *h\.write_u64\(w\.(tick|rng\.s\[[0-3]\])\);$//; s/^ *crate::stored::hash_entities\(&w\.entities, h\);$//;
     s/^ *hash_([a-z0-9_]+)\(w, h\);$/call:\1/')" || problems=$((problems + 1))
  expect "encode_world" "$stored" "$(calls 'pub fn encode_world(' \
    's/^ *encode_([a-z0-9_]+)\(w, out\);$/call:\1/')" || problems=$((problems + 1))
  expect "decode_world" "$stored" "$(calls 'pub fn decode_world(' \
    's/^ *Ok\(\(\)\)$//; s/^ *decode_([a-z0-9_]+)\(w, r\)\?;$/call:\1/')" || problems=$((problems + 1))
  return "$problems"
}

out=$(check "$world") || { printf 'FAIL: %s\n%s\n' "$world does not have the shape specs/0009 asks for" "$out" >&2; exit 1; }

# Each fault, planted in a copy, must be caught. The faults name the schema's own types: the first component (c),
# the first that is stored (s), the next stored type of any kind (t) and the first derived component (d).
c="" s="" t="" d=""
while read -r kind m derived; do
  [[ $kind == component && -z $c ]] && c=$m
  [[ $kind == component && $derived == 1 && -z $d ]] && d=$m
  if [[ $kind != component || $derived == 0 ]]; then
    if [[ -z $s && $kind == component ]]; then s=$m; elif [[ -n $s && -z $t ]]; then t=$m; fi
  fi
done < <(types)
[[ -n $c && -n $s && -n $t ]] || { echo "FAIL: the schema needs a component and two stored types to plant faults in" >&2; exit 1; }
plant() {
  local name=$1; shift
  sed -E "$@" "$world" > "$tmp/plant.rt"
  if cmp -s "$world" "$tmp/plant.rt"; then echo "FAIL: the plant for $name changed nothing" >&2; exit 1; fi
  if out=$(check "$tmp/plant.rt"); then echo "FAIL: a copy with $name passed" >&2; exit 1; fi
}
plant "a missing hash_" "/^fn hash_$s\(/,/^}/d"
[[ -z $d ]] || plant "a hash_ for a derived component" "s/^fn hash_$s\(/fn hash_$d(/"
plant "a loop in world_hash" "s/^    hash_$s\(w, h\);\$/    for i in 0..4 { h.write_u64(i); }/"
plant "a per-type call out of order" "s/^    encode_$s\(w, out\);\$/    encode_$t(w, out);/"
long="    crate::stored::remove(\&mut w.$c, e);"
plant "a long per-type function" "s/^    crate::stored::remove\(&mut w\.$c, e\);\$/$long\n$long\n$long\n$long/"
plant "a skipped despawn_" "/^        despawn_$c\(self, e\);\$/d"
plant "a field set from another type's new_" "s/^            $c: new_$c\(c\)\?,\$/            $c: new_$t(c)?,/"
echo "gen-shape: ok"
