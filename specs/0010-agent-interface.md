# 0010: Agent interface: CLI, MCP server, diagnostics, Claude Code plugin

- Status: Accepted
- Owner: @2002Bishwajeet
- Epic: #50, #51
- Depends on: 0002, 0005, 0006, 0007, 0008, 0009, 0012 (0011 and 0013 build on this spec; the eval uses their issues)

## Summary

The primary way to use mimesis. One command-line interface, `mimesis`, built as a library that each game links into its own binary (for the MVP, `gilt_coast`), with subcommands `run`, `headless`, `import`, `package`, `bench`, `mcp`, `replay`, `screenshot` (and `review`, from 0011). `mimesis mcp` is a Model Context Protocol server over stdio (JSON-RPC 2.0) that exposes scenes, entities, the deterministic simulation, replays, screenshots, track authoring, budgets and diagnostics as tools. Every error, warning and budget report is a JSON diagnostic with a stable code and a suggested fix. A Claude Code plugin in `tools/claude-plugin/` installs the server and a skill that teaches an agent to build games with mimesis, and an end-to-end eval checks that an agent can build a new race track from one sentence.

## Motivation

Pillar 1 says the CLI and MCP server *are* the editor (0001). Commercial engines bolt MCP onto a running editor (docs/comparison/architecture.md §3.4); we can make "spawn, step 600 ticks, screenshot" one in-process call with no GUI and bit-identical results. Rattle cannot start processes (docs/rattle-for-engines.md §2), so the server links the engine and runs the simulation in its own process. Stable diagnostic codes let agents fix problems without parsing prose. The eval turns "agent-native" from a claim into a number we can show at launch (0014).

## Design

### Crates and binaries

| Target | Path | Contents | Proved |
|---|---|---|---|
| `json` | `tools/json/src/{lib,build,get}.rt` over `third_party/coilson/` | iluebbe/coilson @7d95ef4 (Apache-2.0, proved total against `specs/Read.antt`, `Write.antt`), vendored once at the path 0009 uses for glTF (whoever lands first vendors it, with LICENSE, NOTICE line and "modified" marks); `tools/json` adds object building and typed field access for tool arguments | yes |
| `agent_diag` | `tools/agent_diag/src/lib.rt` | the agent wrapper around 0009's `engine/diag` (extra keys, ring buffer) | yes |
| `mimesis_cli` | `tools/mimesis/src/{lib,args,cmd_*}.rt` | argument parsing and subcommands as a library: `pub struct GameInfo { name, input_map, presets, … }`, `pub fn run_cli<G: Game>(game: &mut G, info: &GameInfo, argv: &[&[u8]]) -> i32` over 0005's `Game` trait (a trait, not a function pointer, so the step's contract is checked where it is called) | yes |
| `mcp` | `tools/mcp/src/{lib,rpc,server,tools_*}.rt` | JSON-RPC framing, MCP lifecycle, tool handlers | yes, except the stdio loop |
| game binaries | `games/<g>/BUILD.bazel` | each game's binary (`gilt_coast`, and `gilt_coast_headless` without the GPU, for the MVP) has an `#[unconfined]` `main` that calls `run_cli` with the game's `Game` impl and `GameInfo`; it links `tools/mimesis`, `tools/mcp` and `platform/` (0008: `platform_ffi_sdl`, or `platform_ffi_null` for `gilt_coast_headless`), so its verdict is "modulo shim axioms" | — |
| `mimesis` | `tools/mimesis/BUILD.bazel` | the same `main` with an empty `Game`, for the commands that need no game (`import`, `bench`, `golden`, `review`, `timelapse`) | — |

Rattle cannot load code at run time (0002), so a generic binary cannot run a game's `step`. Wherever this spec or another writes `mimesis <command>` for a command that runs a game (`run`, `headless`, `screenshot`, `replay`, `mcp`, `package`), it means that game's binary: `gilt_coast <command>` for the MVP, and `<game-dir>` names the game's data directory.

Each crate stays under ~1,000 lines; tool handlers are split by family (`tools_scene.rt`, `tools_sim.rt`, `tools_render.rt`, `tools_track.rt`, `tools_meta.rt`).

### CLI

Global flags: `--json` (diagnostics as JSON Lines on stderr, results as one JSON object on stdout), `--root <dir>` (project root, default `.`), `--quiet`. Exit codes: `0` ok, `1` an error diagnostic was emitted, `2` usage error (`CLI001`), `3` internal fault (`CLI900`).

| Command | Synopsis | Result |
|---|---|---|
| `run` | `mimesis run <game-dir> [--track <file>] [--seed <n>] [--record <out.replay>] [--preset <name>]` | opens a window (shim), plays at 60 Hz |
| `headless` | `mimesis headless <game-dir> --ticks <n> [--replay <in>] [--seed <n>] [--screenshot <tick>:<out.png>]... [--hash-out <file>] [--no-render] [--capture-rgb <out|-> \| --capture-y4m <out|->] [--capture-wav <out.wav> --shots <file> --from <tick> --to <tick>]` (capture flags: 0014; frames are written at the internal resolution, `-` streams them to stdout for ffmpeg) | `run_headless` (0005) plus offscreen render on lavapipe (0008 headless mode); `--no-render` needs no GPU; prints `{tick, state_hash, screenshots[]}` |
| `import` | `mimesis import [--src <dir>] [--out <pack.mpak>] [--cache <dir>] [--preset <name>] [--check] [--json]` · `mimesis import <file> [--out <pack.mpak>] [--preset <name>] [--check] [--json]` | 0009 import driver (`asset_import::run`, both forms as 0009 defines them); with `--preset`, plus the asset lint (0011) |
| `package` | `mimesis package <game-dir> --out <dist/name-linux-x86_64.tar.gz> [--web]` | the game binary (its image stripped before `rattle link`; the joined file is never stripped, 0008), `lib/libSDL3.so.0` (Ubuntu 24.04 has no SDL3 package; the binary finds it through its `$ORIGIN/lib` rpath), the asset pack, `LICENSE`/`NOTICE`, and `run.sh`, which raises `ulimit -s` to 16 MiB when it can (the binary needs at least 8 MiB, 0008) and then execs the binary; `--web` hands off to the wasm build (`scripts/build-web.sh`, 0008/0013) |
| `bench` | `mimesis bench [--suite <name>] [--json]` | 0012 harness; budgets from `bench/budgets.toml` |
| `mcp` | `mimesis mcp [--root <dir>] [--trace-screenshots <dir>]` | MCP server on stdio |
| `replay` | `mimesis replay record <game-dir> --out <f>` · `replay play <f> [--verify] [--until <tick>]` · `replay hash <f>` · `replay verify --race <f>` (0013) | text replays, `verify` and hashes (0005) |
| `screenshot` | `mimesis screenshot <game-dir> --tick <n> --out <f.png> [--replay <f>] [--camera game|orbit|<px,py,pz:tx,ty,tz>] [--debug] [--preset <name>] [--scale <n>]` | one PNG + sidecar JSON (0007) |
| `golden`, `review`, `timelapse` | defined in 0011 and 0014 | |

`args.rt` is a small hand-written parser over `&[&[u8]]` (no allocation beyond the result), proved total; every unknown flag becomes `CLI002` with the closest known flag as the fix.

### MCP server

- **Transport.** MCP stdio: one JSON-RPC 2.0 message per line on stdin/stdout, UTF-8, no embedded newlines; stderr carries logs. Batches are rejected (`-32600`).
- **Lifecycle.** `initialize` (supported versions `["2025-11-25", "2025-06-18", "2025-03-26"]`: we answer the client's version if it is in that list, else `"2025-11-25"`, the current spec; `capabilities: { tools: { listChanged: false } }`, `serverInfo: { name: "mimesis", version }`), `notifications/initialized`, `ping`, `tools/list`, `tools/call`. Unknown methods: `-32601`. Malformed JSON: `-32700`.
- **Results.** Every tool returns `structuredContent` (JSON matching its `outputSchema`) plus a `text` item with the same JSON. Failures set `isError: true` and put the diagnostics in `structuredContent.diagnostics`. Screenshots add an `image` item (`mimeType: "image/png"`, base64).
- **State.** One server process holds one loaded project: the `World`, the scene path, the replay recorder and the diagnostics ring (last 1,024). Calls run in order; there is no concurrency to reason about.
- **Names.** Logical names are dotted (`scene.create`). On the wire, names use `_` (`scene_create`) because Claude's tool-name rule is `^[a-zA-Z0-9_-]{1,128}$`.
- **Schemas.** Component JSON schemas come from `tools/schemagen` (0009, `engine/schema/gen/components.schema.json`), so `entity_*` tools accept exactly the fields of the schema files in `engine/schema/schema.list`. Entities are strings `"<index>:<generation>"`, as that JSON Schema declares.

| Tool (wire name) | Input | Output |
|---|---|---|
| `scene_create` | `{name, preset?}` | `{path, scene}` |
| `scene_load` | `{path}` | `{path, entities, tick, state_hash}` |
| `scene_save` | `{path?}` | `{path, bytes, sha256}` |
| `entity_spawn` | `{prefab?, components: {<Comp>: {...}}}` | `{entity}` |
| `entity_query` | `{with: [Comp], without?: [Comp], limit? (≤ 500), fields?: [Comp]}` | `{entities: [{entity, components}], total}` |
| `entity_set` | `{entity, components}` | `{entity}` |
| `entity_remove` | `{entity}` | `{removed: bool}` |
| `sim_step` | `{ticks (1..=36000), inputs?: [{tick, actions: [name], analog?: {steer: -1..1, throttle: 0..1, brake: 0..1}}]}` (analog values are quantised exactly as a gamepad's, 0005) | `{tick, state_hash, events: [..≤100]}` (`state_hash` computed on demand at the last tick) |
| `sim_run_until` | `{until: {tick} | {event: name} | {component: Comp, entity, field, op, value}, max_ticks}` | `{tick, reason, state_hash}` |
| `replay_record` | `{action: "start"|"stop", path?}` | `{path?, ticks}` |
| `replay_play` | `{path, until?, verify: bool}` | `{ticks, final_hash, first_divergence?: {tick, expected, actual}}` |
| `replay_hash` | `{path}` | `{ticks, final_hash, hash_every_600: [..]}` |
| `render_screenshot` | `{tick?, camera?: "game"|"orbit"|{pos, target}, debug?: bool, preset?, scale?: 1..8}` | image + `{width, height, sha256, tick}` |
| `track_generate` | `{seed, name, length_m?, features?: [{kind, near_m?}], hairpins?, min_straight_m?}` | `{path, text, report, diagnostics}`: a `mimesis-track 1` file from `track::generate` (0009); `kind` is a 0009 feature kind |
| `track_validate` | `{path} | {text}` | `{ok, report: {length_m, features_by_kind, tunnels, hairpins, longest_straight_m, min_radius_m, max_grade}, diagnostics}`: `track::parse` + `track::build` + validation + `track::report` (0009) |
| `budget_report` | `{suite?}` | `{metrics: [{name, value, budget, unit, ok}]}` |
| `diagnostics_list` | `{since_seq?, min_severity?}` | `{diagnostics, next_seq}` |

`--trace-screenshots <dir>` saves `NNNN-<tool>.png` after every call that changes the scene or track; the showcase timelapse (0014) is made from them.

### Diagnostics

0009 owns `engine/diag`: the `Diagnostic` type, the registry `engine/diag/codes.txt` (code, severity, meaning; never reused) and the stable one-line JSON format (`code`, `severity`, `file`, `line`, `col`, `message`, `fix`, optional `edits`). Codes are three upper-case letters and three digits. The agent interface wraps that line in `tools/agent_diag` and **only adds keys** (`tick`, `entity`, `docs`, `seq`):

```json
{"code": "TRK011", "severity": "error", "file": "games/gilt_coast/tracks/lantern_point.track", "line": 14, "col": 29,
 "message": "curve radius 20 m is below the 25 m minimum", "fix": "raise the radius to at least 25",
 "edits": [{"file": "games/gilt_coast/tracks/lantern_point.track", "line": 14, "replace": "segment curve right radius 25 angle 120"}],
 "tick": null, "entity": null, "docs": "docs/diagnostics.md#trk011", "seq": 17}
```

- `edits` only when the fix is mechanical; `tick`/`entity` when the diagnostic comes from a running simulation; `seq` orders the server's ring buffer.
- Namespaces registered by this group, as lines in `engine/diag/codes.txt`: `CLI` CLI, `MCP` MCP server, `RND` render (0007), `AUD` audio (0007), `STY` style and assets (0011), `GAM` game (0013), `CAP` capture (0014), `BUD` budgets (0012). `scripts/check-diag.sh` (0009) checks that `codes.txt`, `codes.rt` and `docs/diagnostics.md` agree.
- `MCP` errors that are protocol-level (bad JSON, unknown method) are JSON-RPC errors, not diagnostics; tool failures are diagnostics with `isError: true`.

### Claude Code plugin and skill

```
.claude-plugin/marketplace.json            marketplace "mimesis" listing ./tools/claude-plugin
tools/claude-plugin/.claude-plugin/plugin.json
tools/claude-plugin/.mcp.json              {"mcpServers": {"mimesis": {"command": "gilt_coast", "args": ["mcp"]}}}   (the MVP game binary)
tools/claude-plugin/skills/mimesis/SKILL.md
tools/claude-plugin/skills/mimesis/references/{tools.md, track-format.md, workflow.md, diagnostics.md}
tools/claude-plugin/skills/mimesis-review/  (0011)
```

Install: `claude plugin marketplace add Hopline-AI/mimesis` then `claude plugin install mimesis@mimesis`. The `mimesis` skill teaches the loop: read the style preset → create or load a scene → change it with `entity_*`/`track_*` → `sim_step` and `replay_*` to test → `render_screenshot` to look → `track_validate`/`budget_report`/`diagnostics_list` until clean → run the `mimesis-review` skill before calling it done. It states the rules that matter to agents: deterministic ticks (never wall-clock), stable codes, no editing of goldens, text assets only. `tools/claude-plugin/README.md` is the human install guide.

### End-to-end agent eval

- `tools/agent-eval/tasks/track-from-sentence.toml`: `prompt = "Build a new night track along a cliff road with a tunnel, a lighthouse hairpin and a long harbour straight."`, `game = "games/gilt_coast"`, `budget_turns = 60`, `seed = 1`.
- `tools/agent-eval/run.sh <task>`: copies the repo to a temp dir, runs `claude -p --plugin-dir tools/claude-plugin --output-format json --max-turns 60 "<prompt>"` there, then scores.
- `tools/agent-eval/score.sh <workdir>` writes `score.json`: (1) **validation** (40 points): exactly one new `*.track`, `track_validate` ok, and `mimesis --json headless --no-render` of the AI-only demo race on it (`games/gilt_coast` attract mode) finishes with no error diagnostics; (2) **brief** (30): the report has `tunnel` and `lighthouse` features, a hairpin (heading change ≥ 150° within 120 m with min radius ≤ 40 m) and a straight ≥ 400 m; (3) **look** (30): `mimesis review` metrics (0011) of screenshots at three fixed ticks of the demo race against the preset. A pipeline golden keeps the scorer honest: scoring the checked-in fixture `tools/agent-eval/fixtures/expected.track` must give 100 and reproduce `tests/golden/eval/fixture-*.golden` exactly. Pass = ≥ 80.
- `.github/workflows/agent-eval.yml`: `workflow_dispatch` only, needs the `ANTHROPIC_API_KEY` secret, uploads `score.json`, the track and the screenshots.

## Verification

- `json`: the coilson proofs carry over; `bazel test //tools/json:tests` adds the JSONTestSuite `y_`/`n_` cases we vendor (MIT).
- `agent_diag`, `args`, `rpc`: proved total; tests for every code path of `args.rt`; the registry check is 0009's `scripts/check-diag.sh`.
- MCP: `tools/mcp/tests/smoke.sh` pipes a scripted session (initialize → tools/list → spawn → step 600 → screenshot → save) through `mimesis mcp` and compares the responses (minus `serverInfo.version`) to `tools/mcp/tests/smoke.expected.jsonl`, including the final `state_hash` and the screenshot's FNV-1a of RGBA (lavapipe, exact).
- CLI: `tools/mimesis/tests/cli.sh` covers each subcommand's usage errors and one happy path.
- Unverified: the `#[unconfined]` stdio loops and `main` (no contract), the shim. Counted by `scripts/unverified-lines.sh` (0008).

## Non-goals

MCP resources, prompts, sampling, HTTP/SSE transport, authentication, concurrent clients, a GUI editor or viewer, an LSP, live-attaching to a running windowed game (use replays instead).

## Open questions

- `structuredContent` and `outputSchema` need protocol 2025-06-18 or later; with `2025-03-26` we drop them and keep the `text` JSON (proposed; confirm with a real older client).
- Should `sim_step` accept raw input bitmasks as well as action names? Names are friendlier; masks are smaller in long scripts.

## Issues

Milestones: mimesis CLI, MCP server and JSON diagnostics (M1 Engine core); Claude Code plugin, mimesis skill and agent eval (M2 Playable racer).

| Key | Title | Size | Depends on |
|---|---|---|---|
| C-19 | Add tools/json on the vendored coilson JSON library | M | A-RATTLE-BUILD |
| C-20 | Add the agent diagnostics wrapper and register the CLI, MCP, RND, AUD, STY, GAM, CAP and BUD namespaces | S | C-19, B-DIAG |
| C-21 | Create the mimesis CLI skeleton with argument parsing and JSON output | M | C-20, B-21 |
| C-22 | Implement mimesis headless and mimesis screenshot | M | C-21, C-12, B-23 |
| C-23 | Implement mimesis replay record, play and hash | S | C-21, B-23 |
| C-24 | Wire mimesis run, import and bench to their subsystems | S | C-21, A-11, A-12, A-16, B-37, A-31 |
| C-25 | Implement mimesis package for Linux tarballs (bundled `libSDL3.so.0`, `$ORIGIN/lib` rpath, `run.sh` with `ulimit -s`) | M | C-21, B-33, A-38 |
| C-26 | Create the MCP server core: JSON-RPC over stdio, lifecycle and tool registry | M | C-20 |
| C-27 | Add MCP scene and entity tools | M | C-26, B-19, B-30 |
| C-28 | Add MCP simulation and replay tools | M | C-26, B-23 |
| C-29 | Add MCP render_screenshot returning PNG | S | C-26, C-12 |
| C-30 | Add MCP budget_report and diagnostics_list | S | C-26, A-31 |
| C-31 | Add MCP track_generate and track_validate | S | C-26, B-53, B-32, B-38 |
| C-32 | Add the MCP end-to-end smoke test | S | C-27, C-28, C-29 |
| C-33 | Ship the Claude Code plugin, the mimesis skill and the marketplace entry | M | C-32 |
| C-34 | Build the end-to-end agent eval: one sentence to a validated track | M | C-33, C-31, C-39, C-42, C-53 |
| C-35 | Add the agent eval workflow and its API secret (not ready) | S | C-34 |
