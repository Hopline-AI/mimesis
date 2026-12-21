# 0013: Gilt Coast, the flagship combat motorcycle racer

- Status: Draft
- Owner: @2002Bishwajeet
- Epic: #TBD
- Depends on: 0005, 0006, 0007, 0008, 0009, 0010, 0011, 0012

## Summary

An original 3D combat motorcycle racer on mimesis, in `games/gilt_coast/`. You race seven rivals along coastal roads at night through traffic, and you can strike riders beside you with a single attack key. The deterministic simulation (bikes, contacts, melee, crashes, traffic, rivals, laps) is spec 0006 and the track file is spec 0009; this spec is the **game**: controls, presentation, camera, HUD, menus, audio, content, ghost races, a leaderboard verified by re-simulating replays on a free GitHub Action, a track generator for agents, performance budgets and the browser build. One track ships for the MVP (Lantern Point), two more later.

### Name

| Candidate | Why |
|---|---|
| **Gilt Coast** | "gilt" is the gold leaf of Rembrandt-era frames and the gold of dusk on the sea; short, distinctive, says "coast" |
| Lampwake | sodium lamps flicking past at night; the wake of light behind a bike |
| Saltlight | sea air and headlights; quieter, less obviously a racer |

**Pick: Gilt Coast** (`games/gilt_coast`, crate prefix `gc_`). A trademark and store-name search before launch is a human task (C-79). 0009's example track is called "Gilded Coast"; rename it to avoid confusion with the game.

## Motivation

The engine needs a demanding, original, fun game to prove itself and to show at launch: a 3D world with lighting and fog, many moving actors, physics, AI, audio and UI, in a tiny binary. Racing fits the pillars: deterministic replays make ghosts and server-verified leaderboards almost free (pillar 4 made visible), the track file is the "agent builds content" demo (pillar 1), and a strict coastal-night art direction shows off presets (pillar 3). The genre is old and generic; every character, track, name and visual here is ours.

## Design

### Crates and layout

```
engine/trackgen/              seeded track generator + track report (engine-level: MCP uses it)
games/gilt_coast/
  BUILD.bazel                 gc_game (lib), gilt_coast (window), gilt_coast_headless (no GPU)
  src/{lib,step,controls,flow,present,scenery,camera,hud,menus,audio,ghost,leaderboard}.rt
  input.map                   0005 input map (below)
  tuning/bike.tuning          0006 BikeTuning (moved here from games/racer/)
  riders.txt                  rival names, colour ramps, skill, aggression, line offset
  tracks/lantern_point.track  0009 format
  assets/{meshes,textures,sfx}/   OBJ, PNG, .sfx recipes, each with a .source line (0011)
  review.toml                 review checkpoints (0011)
```

`gc_game::step(w: &mut World, input: &Actions, f: &Frame)` is the game's one schedule (0005): `flow` (menus and mode) → `controls` (attack side, below) → `sim_race::step` (0006) → `camera` → `audio_cues`. Everything in `step` is fixed point and allocation-free; presentation (`present`, `scenery`, `hud`) runs after extract and never writes game state. Each `src/*.rt` stays under ~400 lines.

### Core loop and controls

Grid start → 3-2-1 → race 3 laps → results → retry or menu. **Arrow keys plus one attack key**: Up throttle, Down brake, Left/Right steer, and **Space** (the shim maps Space and Enter to `CONFIRM`, 0005/0008) strikes. `Escape` pauses (`BACK`). `input.map`:

```
mimesis-input 1
action throttle hold Up
action brake hold Down
action steer_left hold Left
action steer_right hold Right
action attack tap Confirm
action pause tap Back
```

0006's `Controls.attack` is a `Side`. `controls.rt` picks it inside the step, so replays stay key-only and deterministic: on `attack`, the side of the nearest rival within kick reach (lateral gap 0.3–1.6 m, `|Δs| ≤ 1.5` m), ties to the left; with nobody in reach the strike goes to the side the bike is leaning towards (a whiff still costs the recovery time). Punch vs kick is chosen by 0006's `melee_select`. The 0006 double-tap actions stay available as an alternative mapping.

### What the game adds on top of 0006

0006 owns `Bike`, `bike_step`, contacts, melee, crash and respawn, traffic, `AiDriver`, `RaceProgress` and `RaceState`. The game adds:
- `flow.rt`: `GameFlow { mode: Title | TrackSelect | Race | TimeTrial | Paused | Results | Attract, cursor: u8, timer: u16 }`, a schema resource, so menus are part of the replay. `Attract` runs an AI-only race (all eight riders are `AiDriver`s) for the title background, for the agent eval (0010) and for benchmarks.
- Riders from `riders.txt` (name ≤ 15 ASCII, colour ramp index, `skill`, `aggression`, `offset`) loaded into `AiDriver` at race start; the race seed comes from the menu (fixed per track in Time Trial).
- Results: positions, total and best-lap ticks from `RaceProgress`, shown as `m:ss.cc` (`ms = ticks × 1000 / 60`).

### Track authoring and generation

Tracks are 0009 `mimesis-track 1` files, parsed by `engine/trackfile` and built by `sim_track` (0006). `engine/trackgen` adds what agents need:
- `generate(seed: u64, req: &GenRequest) -> Vec<u8>`: `GenRequest { name, length_m, zones: [(ZoneKind, near_m)], hairpins: u8, min_straight_m }`. A seeded control-point walk (turn angles, radii, elevation steps from tables) with a closing solver that bends the last points towards the start, then `barrier`, `surface`, `traffic`, `checkpoint`, `start`, `prop` and `zone` lines placed from the request. The output always parses and builds; if it can't meet the request in 64 attempts it returns the best attempt plus `GAM010`.
- `report(def: &TrackDef, t: &Track) -> TrackReport { length_m, zones, props, hairpins, longest_straight_m, min_radius_m, max_grade }`, where a hairpin is a heading change ≥ 150° within 120 m with minimum radius ≤ 40 m, and a straight is a run with `|κ| < 1/500` per metre. MCP `track_generate`/`track_validate` (0010) and the agent eval use it.
- Scenery (`scenery.rt`, game side): `zone tunnel` → tunnel shell meshes over the road; `cliffside` → rock walls on the barrier side; `beach` and `barrier … sea` → the sea plane and a foam strip; `town` → building blocks; `prop <ident>` lines → instances of `assets/meshes/props/<ident>.obj` at the given spacing and jitter (seeded by the track `seed`). Meshes are built in 100 m chunks next to 0006's road mesh and uploaded through 0007 resources; only chunks within 400 m of the camera are drawn.

### Presentation

- `present.rt`: rider and bike poses from `Bike.state`, `lean`, `timer` and `Rider.attack` phase (windup, active, recovery): a small set of rigid part transforms per pose (no skinning). The crash tumble follows fixed arcs seeded by 0006's per-crash seed. Respawn invulnerability blinks with the screen-door flag (0007). Each bike has a headlight `SpotLight` and emissive tail light; traffic cars too; only the four nearest spots light the road (0007).
- Sparks (billboards) on barrier scrapes and hits; dust on the shoulder; all from events, capped per frame.
- `camera.rt`: fixed-point chase rig from the preset `[camera]` (distance, height, look-ahead, lag), with a short shake on hits and crashes; it writes the `Camera` component that render reads.

### HUD and menus

`hud.rt` (0007 HUD, preset typography): position `3/8`, `LAP 2/3`, race time, speed in km/h, stamina bar (0006 `Rider.stamina`), attack recovery pip, rival name tags within 25 m, a lap progress strip with a dot per rider, "WRONG WAY" from 0006's counter. `menus.rt`: Title (Race, Time Trial, Leaderboard, Controls, Quit), track select, pause, results with "submit run". All text uses `m5x7` and fits 480×270.

### Ghost races

Time Trial is the player alone (no rivals, no traffic). The best run's replay (0005 text format, whose header pins track and tuning hashes) is saved under `--data-dir` (default `$HOME/.local/share/gilt_coast/ghosts/<track-fnv>.replay`). During a run the ghost is a second `World` stepped in lockstep from that replay, drawn with the screen-door flag. The simulation is deterministic, so the ghost is the real run, not a recorded path.

### Leaderboard with replay re-simulation (free tier)

- **Verify.** `mimesis replay verify --race <f> --json` (`leaderboard.rt` + 0010) runs `run_headless` (0005) with `gc_game::step`, no GPU, and prints `{ok, track_fnv, finish_ticks, lap_ticks, state_hash}`. It fails with `GAM020` (never finished), `GAM021` (unknown track or tuning hash) or 0005's `RPL` mismatch codes.
- **Submit.** The results screen and `gilt_coast --export-run <f>` print a URL to a GitHub issue form (`.github/ISSUE_TEMPLATE/leaderboard.yml`) with the run prefilled as `base64(zlib(replay without h lines))` (upstream `examples/zlib`); a 3-lap run is about 3–4 KB, under the 8 KB URL limit. No network code in the game (Rattle has no TLS).
- **Re-simulate.** `.github/workflows/leaderboard.yml` on `issues: opened` with label `leaderboard`: decode, download the release binary named by the replay's `data game …` line, run `replay verify --race`, and if ok merge the entry into `leaderboard/<track>.json` on the `gh-pages` branch (top 100, best per name), comment the verified time and close; otherwise comment the diagnostics and label `rejected`. One submission per GitHub user per 10 minutes. Only `GITHUB_TOKEN`: free.
- **Show.** GitHub Pages renders `leaderboard/index.html` from the JSON. The native game shows local bests and the submit URL; the browser build fetches the JSON through its JS host.

### Audio

Player engine (0007 `EngineSound`, rpm from 0006 `speed` and a fake gearbox), the nearest three rival engines, traffic pass-by and horn, punch, kick, crash, barrier scrape, skid while `Drifting`, wind from speed, countdown beeps, finish sting. Stereo pan from the camera. All sounds are original `.sfx` recipes in `assets/sfx/`.

### Content list (MVP)

| Asset | Budget (0011 `[assets]`) | Notes |
|---|---|---|
| Player bike + rider | ≤ 600 tris, 128² texture | rigid parts for poses |
| Rival bikes + riders | same meshes, 3 colour ramps | names and ramps in `riders.txt` |
| Cars: sedan, van, truck | ≤ 400 tris each | emissive head and tail lights |
| Props | ≤ 150 tris each | lamp, guardrail post, rock cluster, pine, palm, signboard (original text), tunnel portal, lighthouse (≤ 400), finish arch |
| Textures | ≤ 64² props, 256² atlas | asphalt, lane paint, rock, foam, signboards |
| Track | Lantern Point, ~3.2 km | cliffs → tunnel → lighthouse hairpin → harbour straight |
| Font | `m5x7.glyphs` (0007) | |
| SFX | ~14 `.sfx` recipes | |

Later tracks: **Harbour Mile** (cranes, containers, wet-road strips) and **Switchback Cliffs** (elevation, narrow hairpins).

### Performance budgets

To be added to `bench/budgets.toml` in an owner PR (0012 format):

| Metric | Budget |
|---|---|
| `gc_game::step`, 8 riders + 32 cars | < 0.25 ms |
| Extract + encode + HUD | < 1.0 ms |
| Draws / visible triangles per frame | ≤ 1,500 / ≤ 60,000 |
| `replay verify --race`, 3 laps (~11k ticks, no GPU) | < 2 s |
| Binary (stripped, excluding system SDL3/Vulkan) | < 2 MB |
| Resident memory in a race | < 32 MB |
| Startup to first frame (native) | < 50 ms |

### Browser build

Stretch goal for M3. 0008 owns the web host (wasm imports or fd fallback, WebGPU executor for gpu_cmd, WebAudio, input). This spec only adds the game build on top of it: `scripts/build-web.sh games/gilt_coast` (rattle-wasm, 0003/0008 pins), a Pages page next to the leaderboard, and a check that a headless replay under node gives the same `h` lines as native. Integer simulation keeps replays bit-identical, so browser runs can be submitted to the leaderboard too.

## Verification

- Proved: `engine/trackgen` (memory safety, totality; generated text always parses, checked by tests), all `gc_` systems in `step` (no overflow, no out-of-bounds, zero allocation per tick via 0005's counting test).
- Determinism: `tests/golden/racer/race1.replay` (a scripted full race with melee and a crash) is verified in CI by every `h` line, on top of 0006's goldens.
- Golden images (0011): title, race start, lamp row mid-lap, melee hit, crash, results.
- Review: `mimesis review` metrics within the preset's bands at every `review.toml` checkpoint.
- Leaderboard: the workflow is exercised with a valid and a tampered replay on test issues.
- Budgets: `mimesis bench --suite racer` in the gate once the owner adds them.

## Non-goals

Multiplayer in the MVP (lockstep spike below), mouse input, upgrades or a shop, a career mode, licensed music, weather, day cycle, splitscreen, mobile, and anything resembling an existing franchise's characters, tracks, names or look.

## Open questions

- Auto-side attack lives in the game (`controls.rt`); should it move into 0006's `player_controls` so every racer game gets it? Proposed: keep it in the game until a second racer exists.
- Traffic in Time Trial for flavour? It would be identical in ghost and live runs either way; default off.
- Leaderboard identity is a free-text name plus the GitHub account that filed the issue; enough?

## Issues

Racer (M2): C-46 game skeleton (M) · C-47 single-key attack (S) · C-48 track generator + report (M) · C-49 track scenery (L) · C-50 rider and bike presentation (M) · C-51 chase camera (S) · C-52 HUD (M) · C-53 menus and game flow (M) · C-54 audio hookup (M) · C-55 vehicle meshes (M) · C-56 props, textures, Lantern Point (M) · C-57 ghost races (M) · C-58 racer goldens + determinism (S) · C-59 racer budgets (S, owner).

Leaderboard (M2): C-60 `replay verify --race` + submission blob (M) · C-61 workflow + issue form + page (M) · C-62 enable Pages and labels (S, human) · C-63 in-game leaderboard screen (S).

Browser (M3): C-64 wasm build of the game on the 0008 web host (M, needs design) · C-65 Pages deploy (S).

Later: C-66 Harbour Mile · C-67 Switchback Cliffs · C-68 retro FPS second example (needs design) · C-69 Rattle-to-SPIR-V shader backend spike (needs design) · C-70 lockstep 2-player over a socket (needs design).
