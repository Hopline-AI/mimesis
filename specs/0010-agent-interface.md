# 0010: Agent interface: CLI, MCP server, diagnostics, Claude Code plugin

- Status: Draft
- Owner: @2002Bishwajeet
- Epic: #TBD
- Depends on: 0002, 0005, 0006, 0007, 0008, 0009, 0011, 0012, 0013

## Summary

The primary way to use mimesis. One binary, `mimesis`, with subcommands `run`, `headless`, `import`, `package`, `bench`, `mcp`, `replay`, `screenshot` (and `review`, from 0011). `mimesis mcp` is a Model Context Protocol server over stdio (JSON-RPC 2.0) that exposes scenes, entities, the deterministic simulation, replays, screenshots, track authoring, budgets and diagnostics as tools. Every error, warning and budget report is a JSON diagnostic with a stable code and a suggested fix. A Claude Code plugin in `tools/claude-plugin/` installs the server and a skill that teaches an agent to build games with mimesis, and an end-to-end eval checks that an agent can build a new race track from one sentence.

## Motivation

Pillar 1 says the CLI and MCP server *are* the editor (0001). Commercial engines bolt MCP onto a running editor (docs/comparison/architecture.md §3.4); we can make "spawn, step 600 ticks, screenshot" one in-process call with no GUI and bit-identical results. Rattle cannot start processes (docs/rattle-for-engines.md §2), so the server links the engine and runs the simulation in its own process. Stable diagnostic codes let agents fix problems without parsing prose. The eval turns "agent-native" from a claim into a number we can show at launch (0014).

## Design

### Crates and binaries

| Target | Path | Contents | Proved |
|---|---|---|---|
| `json` | `tools/json/src/{lib,build,get}.rt` over `third_party/coilson/` | iluebbe/coilson @7d95ef4 (Apache-2.0, proved total against `specs/Read.antt`, `Write.antt`), vendored once at the path 0009 uses for glTF (whoever lands first vendors it, with LICENSE, NOTICE line and "modified" marks); `tools/json` adds object building and typed field access for tool arguments | yes |
| `agent_diag` | `tools/agent_diag/src/lib.rt` | the agent wrapper around 0009's `engine/diag` (extra keys, ring buffer) | yes |
| `cli` | `tools/mimesis/src/{main,args,cmd_*}.rt` | argument parsing and subcommands | yes, except the `#[unconfined]` `main` |
| `mcp` | `tools/mcp/src/{lib,rpc,server,tools_*}.rt` | JSON-RPC framing, MCP lifecycle, tool handlers | yes, except the stdio loop |
| `mimesis` | `tools/mimesis/BUILD.bazel` | the binary; links `platform/` (0008) for window, GPU and audio, so its verdict is "modulo shim axioms" | — |

Each crate stays under ~1,000 lines; tool handlers are split by family (`tools_scene.rt`, `tools_sim.rt`, `tools_render.rt`, `tools_track.rt`, `tools_meta.rt`).

### CLI

Global flags: `--json` (diagnostics as JSON Lines on stderr, results as one JSON object on stdout), `--root <dir>` (project root, default `.`), `--quiet`. Exit codes: `0` ok, `1` an error diagnostic was emitted, `2` usage error (`CLI001`), `3` internal fault (`CLI900`).

| Command | Synopsis | Result |
|---|---|---|
| `run` | `mimesis run <game-dir> [--track <file>] [--seed <n>] [--record <out.replay>] [--preset <name>]` | opens a window (shim), plays at 60 Hz |
| `headless` | `mimesis headless <game-dir> --ticks <n> [--replay <in>] [--seed <n>] [--screenshot <tick>:<out.png>]... [--hash-out <file>] [--no-render] [--capture-y4m <out.y4m> --capture-wav <out.wav> --shots <file>]` | `run_headless` (0005) plus offscreen render on lavapipe (0008 headless mode); `--no-render` needs no GPU; prints `{tick, state_hash, screenshots[]}` |
| `import` | `mimesis import --src <dir> --out <pack.mpak> [--preset <name>]` | 0009 import driver (`asset_import::run`), plus the asset lint (0011) |
| `package` | `mimesis package <game-dir> --out <dist/name-linux-x86_64.tar.gz> [--web]` | stripped binary + asset pack + `run.sh`; `--web` hands off to the wasm build (0013) |
| `bench` | `mimesis bench [--suite <name>] [--json]` | 0012 harness; budgets from `bench/budgets.toml` |
| `mcp` | `mimesis mcp [--root <dir>] [--trace-screenshots <dir>]` | MCP server on stdio |
| `replay` | `mimesis replay record <game-dir> --out <f>` · `replay play <f> [--verify] [--until <tick>]` · `replay hash <f>` · `replay verify --race <f>` (0013) | text replays, `verify` and hashes (0005) |
| `screenshot` | `mimesis screenshot <game-dir> --tick <n> --out <f.png> [--replay <f>] [--camera game|orbit|<px,py,pz:tx,ty,tz>] [--debug] [--preset <name>] [--scale <n>]` | one PNG + sidecar JSON (0007) |
| `golden`, `review`, `timelapse` | defined in 0011 and 0014 | |

`args.rt` is a small hand-written parser over `&[&[u8]]` (no allocation beyond the result), proved total; every unknown flag becomes `CLI002` with the closest known flag as the fix.

### MCP server

- **Transport.** MCP stdio: one JSON-RPC 2.0 message per line on stdin/stdout, UTF-8, no embedded newlines; stderr carries logs. Batches are rejected (`-32600`).
- **Lifecycle.** `initialize` (we answer `protocolVersion: "2025-06-18"`, or the client's version if it is in our supported list, `capabilities: { tools: { listChanged: false } }`, `serverInfo: { name: "mimesis", version }`), `notifications/initialized`, `ping`, `tools/list`, `tools/call`. Unknown methods: `-32601`. Malformed JSON: `-32700`.
- **Results.** Every tool returns `structuredContent` (JSON matching its `outputSchema`) plus a `text` item with the same JSON. Failures set `isError: true` and put the diagnostics in `structuredContent.diagnostics`. Screenshots add an `image` item (`mimeType: "image/png"`, base64).
- **State.** One server process holds one loaded project: the `World`, the scene path, the replay recorder and the diagnostics ring (last 1,024). Calls run in order; there is no concurrency to reason about.
- **Names.** Logical names are dotted (`scene.create`). On the wire, names use `_` (`scene_create`) because Claude's tool-name rule is `^[a-zA-Z0-9_-]{1,128}$`.
- **Schemas.** Component JSON schemas come from `tools/schemagen` (0002), so `entity.*` tools accept exactly the fields in `engine/schema/components.txt`. Entities are strings `"<index>:<generation>"`.

| Tool (wire name) | Input | Output |
|---|---|---|
| `scene_create` | `{name, preset?}` | `{path, scene}` |
| `scene_load` | `{path}` | `{path, entities, tick, state_hash}` |
| `scene_save` | `{path?}` | `{path, bytes, sha256}` |
| `entity_spawn` | `{prefab?, components: {<Comp>: {...}}}` | `{entity}` |
| `entity_query` | `{with: [Comp], without?: [Comp], limit? (≤ 500), fields?: [Comp]}` | `{entities: [{entity, components}], total}` |
| `entity_set` | `{entity, components}` | `{entity}` |
| `entity_remove` | `{entity}` | `{removed: bool}` |
| `sim_step` | `{ticks (1..=36000), inputs?: [{tick, actions: [name]}]}` | `{tick, state_hash, events: [..≤100]}` |
| `sim_run_until` | `{until: {tick} | {event: name} | {component: Comp, entity, field, op, value}, max_ticks}` | `{tick, reason, state_hash}` |
| `replay_record` | `{action: "start"|"stop", path?}` | `{path?, ticks}` |
| `replay_play` | `{path, until?, verify: bool}` | `{ticks, final_hash, first_divergence?: {tick, expected, actual}}` |
| `replay_hash` | `{path}` | `{ticks, final_hash, hash_every_600: [..]}` |
| `render_screenshot` | `{tick?, camera?: "game"|"orbit"|{pos, target}, debug?: bool, preset?, scale?: 1..8}` | image + `{width, height, sha256, tick}` |
| `track_generate` | `{seed, name, length_m?, zones?: [{kind, near_m?}], hairpins?, min_straight_m?}` | `{path, text, report}`: a `mimesis-track 1` file (0009) from `engine/trackgen` (0013) |
| `track_validate` | `{path} | {text}` | `{ok, length_m, report: {zones, hairpins, longest_straight_m, min_radius_m, max_grade}, diagnostics}`: `trackfile::parse` + `sim_track::build` (0006) + the report |
| `budget_report` | `{suite?}` | `{metrics: [{name, value, budget, unit, ok}]}` |
| `diagnostics_list` | `{since_seq?, min_severity?}` | `{diagnostics, next_seq}` |

`--trace-screenshots <dir>` saves `NNNN-<tool>.png` after every call that changes the scene or track; the showcase timelapse (0014) is made from them.

### Diagnostics

0009 owns the diagnostic type (`engine/diag`), the registry (`diag` statements in the schema, generated into `engine/diag/src/gen/codes.rt` and `docs/diagnostics.md`) and the stable one-line JSON format. Codes are three upper-case letters and three digits, never reused (`retired`). The agent interface wraps that line and **only adds keys**:

```json
{"code": "TRK012", "severity": "error", "file": "games/gilt_coast/tracks/lantern_point.track", "line": 31, "col": 1,
 "message": "neighbouring points 612 m apart (max 500)", "fix": "insert a point between them",
 "edits": [{"file": "games/gilt_coast/tracks/lantern_point.track", "line": 32, "insert": "point 410 -380 9"}],
 "tick": null, "entity": null, "docs": "docs/diagnostics.md#trk012", "seq": 17}
```

- `edits` only when the fix is mechanical; `tick`/`entity` when the diagnostic comes from a running simulation; `seq` orders the server's ring buffer.
- New namespaces registered by this group, as `diag` lines in `engine/schema/diag_agent.txt` (listed in `engine/schema/schema.list`): `CLI` CLI, `MCP` MCP server, `RND` render (0007), `AUD` audio (0007), `STY` style and assets (0011), `GAM` game (0013), `CAP` capture (0014). `scripts/check-gen.sh` (0009) already checks that the generated registry is current.
- `MCP` errors that are protocol-level (bad JSON, unknown method) are JSON-RPC errors, not diagnostics; tool failures are diagnostics with `isError: true`.

### Claude Code plugin and skill

```
.claude-plugin/marketplace.json            marketplace "mimesis" listing ./tools/claude-plugin
tools/claude-plugin/.claude-plugin/plugin.json
tools/claude-plugin/.mcp.json              {"mcpServers": {"mimesis": {"command": "mimesis", "args": ["mcp"]}}}
tools/claude-plugin/skills/mimesis/SKILL.md
tools/claude-plugin/skills/mimesis/references/{tools.md, track-format.md, workflow.md, diagnostics.md}
tools/claude-plugin/skills/mimesis-review/  (0011)
```

Install: `claude plugin marketplace add Hopline-AI/mimesis` then `claude plugin install mimesis@mimesis`. The `mimesis` skill teaches the loop: read the style preset → create or load a scene → change it with `entity_*`/`track_*` → `sim_step` and `replay_*` to test → `render_screenshot` to look → `track_validate`/`budget_report`/`diagnostics_list` until clean → run the `mimesis-review` skill before calling it done. It states the rules that matter to agents: deterministic ticks (never wall-clock), stable codes, no editing of goldens, text assets only. `tools/claude-plugin/README.md` is the human install guide.

### End-to-end agent eval

- `tools/agent-eval/tasks/track-from-sentence.toml`: `prompt = "Build a new night track along a cliff road with a tunnel, a lighthouse hairpin and a long harbour straight."`, `game = "games/gilt_coast"`, `budget_turns = 60`, `seed = 1`.
- `tools/agent-eval/run.sh <task>`: copies the repo to a temp dir, runs `claude -p --plugin-dir tools/claude-plugin --output-format json --max-turns 60 "<prompt>"` there, then scores.
- `tools/agent-eval/score.sh <workdir>` writes `score.json`: (1) **validation** (40 points): exactly one new `*.track`, `track_validate` ok, and `mimesis --json headless --no-render` of the AI-only demo race on it (`games/gilt_coast` attract mode) finishes with no error diagnostics; (2) **brief** (30): the report has a `tunnel` zone, a `lighthouse` prop, a hairpin (heading change ≥ 150° within 120 m with min radius ≤ 40 m) and a straight ≥ 400 m; (3) **look** (30): `mimesis review` metrics (0011) of screenshots at three fixed ticks of the demo race against the preset. A pipeline golden keeps the scorer honest: scoring the checked-in fixture `tools/agent-eval/fixtures/expected.track` must give 100 and reproduce `tests/golden/eval/fixture-*.golden` exactly. Pass = ≥ 80.
- `.github/workflows/agent-eval.yml`: `workflow_dispatch` only, needs the `ANTHROPIC_API_KEY` secret, uploads `score.json`, the track and the screenshots.

## Verification

- `json`: the coilson proofs carry over; `bazel test //tools/json:tests` adds the JSONTestSuite `y_`/`n_` cases we vendor (MIT).
- `agent_diag`, `args`, `rpc`: proved total; tests for every code path of `args.rt`; the registry check is 0009's `scripts/check-gen.sh`.
- MCP: `tools/mcp/tests/smoke.sh` pipes a scripted session (initialize → tools/list → spawn → step 600 → screenshot → save) through `mimesis mcp` and compares the responses (minus `serverInfo.version`) to `tools/mcp/tests/smoke.expected.jsonl`, including the final `state_hash` and the screenshot's FNV-1a of RGBA (lavapipe, exact).
- CLI: `tools/mimesis/tests/cli.sh` covers each subcommand's usage errors and one happy path.
- Unverified: the `#[unconfined]` stdio loops and `main` (no contract), the shim. Counted by `scripts/unverified-lines.sh` (0008).

## Non-goals

MCP resources, prompts, sampling, HTTP/SSE transport, authentication, concurrent clients, a GUI editor or viewer, an LSP, live-attaching to a running windowed game (use replays instead).

## Open questions

- `structuredContent` and `outputSchema` need protocol 2025-06-18; if a client negotiates an older version, do we drop them or refuse? Proposed: drop them and keep the `text` JSON.
- Should `sim_step` accept raw input bitmasks as well as action names? Names are friendlier; masks are smaller in long scripts.

## Issues

CLI and MCP (milestone M1): C-19 JSON on vendored coilson (M) · C-20 agent diagnostics wrapper + namespaces (S) · C-21 CLI skeleton (M) · C-22 `headless` + `screenshot` (M) · C-23 `replay` (S) · C-24 `run`, `import`, `bench` wiring (S) · C-25 `package` (M) · C-26 MCP core (M) · C-27 scene/entity tools (M) · C-28 sim/replay tools (M) · C-29 `render_screenshot` (S) · C-30 budget/diagnostics tools (S) · C-31 track tools (S) · C-32 MCP smoke test (S).

Plugin and eval (milestone M2): C-33 plugin + skill + marketplace (M) · C-34 agent eval harness (M) · C-35 eval workflow + API secret (S, human).
