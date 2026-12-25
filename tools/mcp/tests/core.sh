#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# An MCP session through a game binary's `mcp` command, over real pipes (specs/0010-agent-interface.md, "MCP server"):
# initialize, then tools/list, which returns the registry; framing errors that leave the server running; a clean
# exit when the input ends; and the scene and replay tools' file reads and writes in a game directory. Under
# `bazel test //tools/mcp:core` it runs test_game, a game binary with an empty game; by hand, pass a game binary's
# path as $1.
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

# A session in a game directory: a scene made, saved where no directory was yet, and loaded back; a scene with a
# prefab, which the server reads before the call; and a write that fails, which is a tool error, not a dead server.
game="$scratch/game"
mkdir -p "$game/prefabs"
printf 'mimesis-scene 1\nentity rider\n  Name text="rider"\nentity seat parent rider\n  Transform pos=(0,1,0)\n' \
  > "$game/prefabs/rider.scene"
printf 'mimesis-scene 1\ncapacity entities 8\nentity a from "prefabs/rider.scene"\n  Transform pos=(4,0,0)\n' \
  > "$game/prefab_scene.scene"
touch "$game/blocked"
printf 'mimesis-input 1\naction throttle hold Up\n' > "$game/input.actions"
cat > "$scratch/in2.jsonl" <<'EOF'
{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"scene_create","arguments":{"name":"pipe"}}}
{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"entity_spawn","arguments":{"components":{"Transform":{"pos":[1,2,3]}}}}}
{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"scene_save","arguments":{}}}
{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"scene_load","arguments":{"path":"scenes/pipe.scene"}}}
{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"scene_save","arguments":{"path":"blocked/x.scene"}}}
{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"scene_load","arguments":{"path":"prefab_scene.scene"}}}
{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"entity_query","arguments":{"with":["Transform"],"fields":["GlobalTransform"]}}}
{"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"name":"scene_load","arguments":{"path":"scenes/missing.scene"}}}
EOF
bin_abs=$(cd "$(dirname "$bin")" && pwd)/$(basename "$bin")
(cd "$game" && "$bin_abs" mcp < "$scratch/in2.jsonl" > "$scratch/out2.jsonl" 2> "$scratch/err2")
python3 - "$scratch/out2.jsonl" "$game" <<'PY' || fail=1
import hashlib, json, os, sys
got = [json.loads(l) for l in open(sys.argv[1], encoding="utf-8").read().split("\n")[:-1]]
game = sys.argv[2]
assert [a["id"] for a in got] == list(range(1, 9)), got
out = [a["result"]["structuredContent"] for a in got]
err = [a["result"]["isError"] for a in got]
assert err == [False, False, False, False, True, False, False, True], (err, out)
assert out[1] == {"entity": "0:0"}, out[1]
saved = open(os.path.join(game, "scenes/pipe.scene"), "rb").read()
want = {"path": "scenes/pipe.scene", "bytes": len(saved), "sha256": hashlib.sha256(saved).hexdigest()}
assert out[2] == want, out[2]
assert b"Transform pos=(1,2,3)" in saved, saved
assert out[3]["path"] == "scenes/pipe.scene" and out[3]["entities"] == 1 and out[3]["tick"] == 0, out[3]
assert out[4]["diagnostics"][0]["code"] == "MCP002" and out[4]["diagnostics"][0]["file"] == "blocked/x.scene", out[4]
assert out[5]["entities"] == 2, out[5]
# The prefab's seat sits 1 m above the instance, which is 4 m along x.
globals = sorted(e["components"]["GlobalTransform"]["pos"] for e in out[6]["entities"])
assert globals == [[4, 0, 0], [4, 1, 0]], out[6]
assert out[7]["diagnostics"][0]["code"] == "MCP002", out[7]
print(f"{len(got)} calls in a game directory, all as expected")
PY
[[ ! -s $scratch/err2 ]] || { echo "FAIL: wrote to stderr:"; cat "$scratch/err2"; fail=1; }

# A replay recorded through the binary with an action from the game's input map, written to disk, then read back by
# replay_hash and replay_play, whose files (the replay, its scene and the input map it pins) the server reads before
# each call.
cat > "$scratch/in3.jsonl" <<'EOF'
{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"scene_load","arguments":{"path":"scenes/pipe.scene"}}}
{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"replay_record","arguments":{"action":"start"}}}
{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"sim_step","arguments":{"ticks":90,"inputs":[{"tick":0,"actions":["throttle"],"analog":{"steer":0.5}}]}}}
{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"replay_record","arguments":{"action":"stop","path":"replays/pipe.replay"}}}
{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"replay_hash","arguments":{"path":"replays/pipe.replay"}}}
{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"replay_play","arguments":{"path":"replays/pipe.replay","verify":true}}}
{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"sim_run_until","arguments":{"until":{"tick":100},"max_ticks":50}}}
EOF
(cd "$game" && "$bin_abs" mcp < "$scratch/in3.jsonl" > "$scratch/out3.jsonl" 2> "$scratch/err3")
python3 - "$scratch/out3.jsonl" "$game" <<'PY' || fail=1
import json, os, sys
got = [json.loads(l) for l in open(sys.argv[1], encoding="utf-8").read().split("\n")[:-1]]
assert [a["id"] for a in got] == list(range(1, 8)), got
out = [a["result"]["structuredContent"] for a in got]
assert not any(a["result"]["isError"] for a in got), out
assert out[2]["tick"] == 90 and out[3] == {"path": "replays/pipe.replay", "ticks": 90}, out
replay = open(os.path.join(sys.argv[2], "replays/pipe.replay"), encoding="utf-8").read()
# An h line every 60 ticks ends a run, so the 90 ticks of Up and steer 42 are two runs.
assert replay.startswith("mimesis-replay 1\n") and "\nticks 90\nk 60 U a42,0,0\nh 60 " in replay, replay
assert "\nk 30 U a42,0,0\nh 90 " in replay and '\ndata "input.actions" 0x' in replay, replay
assert out[4]["ticks"] == 90 and out[4]["final_hash"] == out[2]["state_hash"], out[4]
assert out[5] == {"ticks": 90, "final_hash": out[2]["state_hash"]}, out[5]
assert out[6]["tick"] == 100 and out[6]["reason"] == "tick", out[6]
print(f"{len(got)} sim and replay calls, all as expected")
PY
[[ ! -s $scratch/err3 ]] || { echo "FAIL: wrote to stderr:"; cat "$scratch/err3"; fail=1; }

[[ $fail == 0 ]] && echo "ok"
exit $fail
