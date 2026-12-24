#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# An MCP session through a game binary's `mcp` command, over real pipes (specs/0010-agent-interface.md, "MCP server"):
# initialize, then tools/list, which returns the registry; framing errors that leave the server running; and a
# clean exit when the input ends. Under `bazel test //tools/mcp:core` it runs test_game, a game binary with an
# empty game; by hand, pass a game binary's path as $1.
set -uo pipefail
bin=${1:-tools/mcp/tests/game/test_game}
[[ -x $bin ]] || bin=bazel-bin/tools/mcp/tests/game/test_game
[[ -x $bin ]] || { echo "FAIL: no game binary; build //tools/mcp/tests/game:test_game or pass one"; exit 1; }
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

# A client's first exchange, as Claude Code sends it, then a ping after lines the server must refuse.
cat > "$scratch/in.jsonl" <<'EOF'
{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"core.sh","version":"1"}}}
{"jsonrpc":"2.0","method":"notifications/initialized"}
{"jsonrpc":"2.0","id":1,"method":"tools/list"}

not json
[{"jsonrpc":"2.0","id":2,"method":"ping"}]
{"jsonrpc":"2.0","id":3,"method":"resources/list"}
{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"diagnostics_list","arguments":{"since":0}}}
{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"diagnostics_list","arguments":{}}}
{"jsonrpc":"2.0","id":6,"method":"ping"}
EOF
"$bin" mcp < "$scratch/in.jsonl" > "$scratch/out.jsonl" 2> "$scratch/err"
status=$?
fail=0
[[ $status == 0 ]] || { echo "FAIL: exit $status at the end of input, want 0"; fail=1; }
[[ ! -s $scratch/err ]] || { echo "FAIL: wrote to stderr:"; cat "$scratch/err"; fail=1; }

python3 - "$scratch/out.jsonl" <<'PY' || fail=1
import json, sys
lines = open(sys.argv[1], encoding="utf-8").read().split("\n")
assert lines[-1] == "", "the output ends in a newline"
got = [json.loads(l) for l in lines[:-1]]
# One answer per request, in order; none for the notification or the blank line.
assert [a["id"] for a in got] == [0, 1, None, None, 3, 4, 5, 6], [a.get("id") for a in got]
assert all(a["jsonrpc"] == "2.0" for a in got)
init = got[0]["result"]
assert init["protocolVersion"] == "2025-06-18", init
assert init["capabilities"] == {"tools": {"listChanged": False}}, init
assert init["serverInfo"]["name"] == "mimesis" and init["serverInfo"]["version"], init
tools = got[1]["result"]["tools"]
names = [t["name"] for t in tools]
assert "diagnostics_list" in names, names
for t in tools:
    assert set(t) == {"name", "title", "description", "inputSchema", "outputSchema"}, t
    assert t["inputSchema"]["type"] == "object" and t["outputSchema"]["type"] == "object", t
assert [a["error"]["code"] for a in got[2:5]] == [-32700, -32600, -32601], got[2:5]
bad = got[5]["result"]
assert bad["isError"] is True and bad["structuredContent"]["diagnostics"][0]["code"] == "MCP001", bad
# A failure fits the outputSchema too: some clients check it against failures as well.
def fits(value, schema):
    return all(k in value for k in schema.get("required", [])) and all(
        k in schema.get("properties", {}) or schema.get("additionalProperties", True) for k in value)
schema = next(t for t in tools if t["name"] == "diagnostics_list")["outputSchema"]
assert any(fits(bad["structuredContent"], s) for s in schema["anyOf"]), schema
assert json.loads(bad["content"][0]["text"]) == bad["structuredContent"], bad
listed = got[6]["result"]["structuredContent"]
assert [d["code"] for d in listed["diagnostics"]] == ["MCP001"] and listed["next_seq"] == 1, listed
assert got[7]["result"] == {}, got[7]
print(f"{len(got)} answers, all as expected; {len(tools)} tool(s): {', '.join(names)}")
PY

[[ $fail == 0 ]] && echo "ok"
exit $fail
