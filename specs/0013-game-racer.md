# 0013: Gilt Coast, the flagship combat motorcycle racer

- Status: Accepted
- Owner: @2002Bishwajeet
- Epic: #53, #54, #55, #57, #58, #59, #60
- Depends on: 0005, 0006, 0007, 0008, 0009, 0010, 0011, 0012

## Summary

An original 3D combat motorcycle racer on mimesis, in `games/gilt_coast/`. You race seven rivals along coastal roads at night through traffic, and you can strike riders beside you with a single attack key. The deterministic simulation (bikes, contacts, melee, crashes, traffic, rivals, laps) is spec 0006 and the track file is spec 0009; this spec is the **game**: controls, presentation, camera, HUD, menus, audio, content, ghost races, a leaderboard verified by re-simulating replays on a free GitHub Action, performance budgets and the browser build. The track generator, track report and road mesh are engine code in 0009's `engine/track`. One track ships for the MVP (Lantern Point), two more later.

### Name

| Candidate | Why |
|---|---|
| **Gilt Coast** | "gilt" is the gold leaf of Rembrandt-era frames and the gold of dusk on the sea; short, distinctive, says "coast" |
| Lampwake | sodium lamps flicking past at night; the wake of light behind a bike |
| Saltlight | sea air and headlights; quieter, less obviously a racer |

**Pick: Gilt Coast** (`games/gilt_coast`, crate prefix `gc_`). A trademark and store-name search before launch is a human task (C-79).

## Motivation

The engine needs a demanding, original, fun game to prove itself and to show at launch: a 3D world with lighting and fog, many moving actors, physics, AI, audio and UI, in a tiny binary. Racing fits the pillars: deterministic replays make ghosts and server-verified leaderboards almost free (pillar 4 made visible), the track file is the "agent builds content" demo (pillar 1), and a strict coastal-night art direction shows off presets (pillar 3). The genre is old and generic; every character, track, name and visual here is ours.

## Design

### Crates and layout

```
games/gilt_coast/
  BUILD.bazel                 gc_game (lib), gilt_coast (window), gilt_coast_headless (no GPU)
  src/{lib,step,flow,present,scenery,camera,hud,menus,audio,ghost,leaderboard}.rt
  input.actions               0005 input map (below)
  tuning/bike.tuning          0006 BikeTuning
  riders.txt                  rival names, colour ramps, skill, aggression, line offset
  tracks/lantern_point.track  0009 format
  assets/{meshes,textures,sfx}/   OBJ, PNG, .sfx recipes, each with a .source line (0011)
  review.toml                 review checkpoints (0011)
```

`GcGame` implements 0005's `Game` trait; its `step(&mut self, w: &mut World, input: &Actions, f: &Frame)` is the game's one schedule: `flow` (menus and mode) → `sim_race::step` (0006; its `player_controls` maps `Actions` to `Controls`) → `camera` → `audio_cues`. Everything in `step` is fixed point and allocation-free; presentation (`present`, `scenery`, `hud`) runs after extract and never writes game state. Each `src/*.rt` stays under ~400 lines.

**Binaries.** Rattle cannot load a game at run time, so there is no separate engine executable for this game: `gilt_coast` and `gilt_coast_headless` each have a `main` that calls `tools/mimesis`'s `run_cli` with `GcGame` and the game's name, input map and presets (0010). Every `mimesis <command>` that runs this game, in this spec and others (`headless`, `screenshot`, `replay`, `mcp`, `run`), is `gilt_coast <command>`, or `gilt_coast_headless <command>` where no GPU is wanted (leaderboard verification, CI). `gilt_coast_headless` links 0008's `platform_ffi_null` (`cc_deps = ["//platform:shim_null"]`), so it needs neither SDL3 nor a Vulkan driver at run time.

### Core loop and controls

Grid start → 3-2-1 → race 3 laps → results → retry or menu. **Arrow keys plus one attack key**: Up throttle, Down brake, Left/Right steer, and **Space** (or Return) strikes. `Escape` pauses. `games/gilt_coast/input.actions`, in 0005's key grammar:

```
mimesis-input 1
action throttle hold Up
action brake hold Down
action steer_left hold Left
action steer_right hold Right
action attack tap Space|Return
action pause tap Escape
action fullscreen tap F11
```

**Gamepad.** 0005's `InputFrame` carries analog `steer`, `throttle` and `brake` (left stick X with a dead zone, the two triggers), quantised before the step, so a gamepad steers and throttles proportionally and replays and the state hash include it. The face button A strikes, Start pauses, and the d-pad works like the arrow keys; a held digital key overrides the analog value.

0006's `player_controls` turns analog or digital input into `Controls { throttle, brake, steer }` and the `attack` action into `Controls.attack = Auto`, and 0006's melee rules pick the side (nearest rival in reach, else the lean side) and punch vs kick inside the step, so replays stay small (keys plus three analog bytes) and deterministic. The game adds no attack logic of its own. The 0006 double-tap actions (`attack_left`, `attack_right`) stay available as an alternative `input.actions`.

### What the game adds on top of 0006

0006 owns `Bike`, `bike_step`, contacts, melee, crash and respawn, traffic, `AiDriver`, `RaceProgress` and the `RaceClock` resource. The game adds:
- `flow.rt`: `GameFlow { mode: Title | TrackSelect | Race | TimeTrial | Paused | Results | Attract, cursor: u8, timer: u16 }`, a schema resource, so menus are part of the replay. `Attract` runs an AI-only race (all eight riders are `AiDriver`s) for the title background, for the agent eval (0010) and for benchmarks.
- Riders from `riders.txt` (name ≤ 15 ASCII, colour ramp index, `skill`, `aggression`, `offset`) loaded into `AiDriver` at race start; the race seed comes from the menu (fixed per track in Time Trial).
- Results: positions, total and best-lap ticks from `RaceProgress`, shown as `m:ss.cc` (`ms = ticks × 1000 / 60`).

### Track authoring and generation

Tracks are 0009 `mimesis-track 1` files in `tracks/`, parsed, built, validated and reported on by `engine/track` (0009), which also owns the seeded generator behind MCP `track_generate` (0010) and the road mesh. The game adds the scenery:
- Scenery (`scenery.rt`): 0009 features become meshes. `tunnel` → tunnel shells over the road; `cliffs` → rock walls on that side; `sea` → the sea plane and a foam strip; `town` → building blocks; `lighthouse`, `lamps`, `palms`, `rocks`, `signs`, `harbour` and `bridge` → instances of `assets/meshes/props/<kind>.obj` at the feature's `at` or `every` spacing, `offset` and `jitter` (seeded by the track `seed`). Meshes are built in the same 100 m chunks as 0009's road mesh (`engine/track/mesh.rt`) and uploaded through 0007 resources; only chunks within 400 m of the camera are drawn.

### Presentation

- `present.rt`: rider and bike poses from `Bike.mode`, `lean`, `timer` and `Rider.strike_t` (windup ticks 1–3, active 4–7, recovery 8–12): a small set of rigid part transforms per pose (no skinning). The crash tumble follows fixed arcs seeded by 0006's per-crash seed. Respawn invulnerability blinks with the screen-door flag (0007). Each bike has a headlight `SpotLight` and emissive tail light; traffic cars too; only the four nearest spots light the road (0007).
- Sparks (billboards) on barrier scrapes and hits; dust on the shoulder; all from events, capped per frame.
- `camera.rt`: fixed-point chase rig from the preset `[camera]` (distance, height, look-ahead, lag), with a short shake on hits and crashes; it writes the `Camera` component that render reads. **Wall clamp**: the rig works in track space, so after lag it projects the camera with `track::project`, and where the side is a `wall` barrier or a tunnel it clamps the camera's `d` to `half_width + shoulder − 0.5 m` and its height under a tunnel to 4 m, moving it toward the bike along the boom; so the camera never sees through cliff walls or tunnel shells. Track-space clamping needs no raycast and is deterministic.
- **Blob shadows**: every bike, rider and car carries 0007's `BlobShadow` (bike 0.9 m, car 1.6 m), drawn as a dark disc on the road under it; there are no shadow maps.

### HUD and menus

`hud.rt` (0007 HUD, preset typography): position `3/8`, `LAP 2/3`, race time, speed in km/h, balance bar (0006 `Rider.balance`), attack cooldown pip (`Rider.cooldown`), rival name tags within 25 m, a lap progress strip with a dot per rider, "WRONG WAY" from 0006's counter. `menus.rt`: Title (Race, Time Trial, Leaderboard, Controls, Settings, Quit), track select, pause, results with "submit run". **Settings**: fullscreen on/off (0008 `plat_set_fullscreen`; F11 toggles too), and master, sfx and engine volume in ten steps (0007's mixer bus volumes). Settings are presentation, not game state: they are saved as `settings.txt` (`fullscreen 0|1`, `volume master|sfx|engine 0..10`) under `--data-dir` and never enter the replay or the hash. All text uses `m5x7` and fits 480×270.

### Ghost races

Time Trial is the player alone (no rivals, no traffic). The best run's replay (0005 text format, whose header pins track and tuning hashes) is saved under `--data-dir` (default `$HOME/.local/share/gilt_coast/ghosts/<track-fnv>.replay`). During a run the ghost is a second `World` stepped in lockstep from that replay, drawn with the screen-door flag. The simulation is deterministic, so the ghost is the real run, not a recorded path.

### Leaderboard with replay re-simulation (free tier)

- **Verify.** `mimesis replay verify --race <f> --json` (`leaderboard.rt` + 0010) runs `run_headless` (0005) with `GcGame` in `gilt_coast_headless`, no GPU or SDL, and prints `{ok, track_fnv, finish_ticks, lap_ticks, state_hash}`. It fails with `GAM020` (never finished), `GAM021` (unknown track or tuning hash) or 0005's `RPL` mismatch codes. Submitted runs carry no `h` lines, so verification trusts nothing the player sent except the inputs: the finish time is whatever re-simulating them produces.
- **Submit.** The results screen and `gilt_coast --export-run <f>` print a URL to a GitHub issue form (`.github/ISSUE_TEMPLATE/leaderboard.yml`) with the run prefilled as `base64(zlib(replay without h lines))` (upstream `examples/zlib`); a 3-lap run is about 3–4 KB, under the 8 KB URL limit. No network code in the game (Rattle has no TLS).
- **Re-simulate.** `.github/workflows/leaderboard.yml` on `issues: opened` with label `leaderboard`: decode, download the release `gilt_coast_headless` named by the replay's `engine` line (commit and image hash, 0005; an unknown engine is rejected), run `replay verify --race`, and if ok merge the entry into `leaderboard/<track>.json` on the `gh-pages` branch (top 100, best per name), comment the verified time and close; otherwise comment the diagnostics and label `rejected`. One submission per GitHub user per 10 minutes. Only `GITHUB_TOKEN`: free.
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
| `gc_game::step`, 8 riders + 48 cars (`TRAFFIC_CAP`) | < 0.25 ms |
| Extract + encode + HUD | < 1.0 ms |
| Draws / visible triangles per frame | ≤ 1,500 / ≤ 60,000 |
| `replay verify --race`, 3 laps (~11k ticks, no GPU) | < 2 s |
| Binary (joined file, image stripped before `rattle link`, excluding the bundled `libSDL3.so.0` and the system Vulkan loader) | < 2 MB |
| Engine heap peak in a race (counting allocator; process RSS reported, not budgeted) | < 32 MB |
| Startup: `main` to first `plat_gpu_submit`, excluding `plat_init` (device and pipeline creation reported) | < 50 ms |

### Browser build

Stretch goal for M3. 0008 owns the web host (wasm imports or fd fallback, WebGPU executor for gpu_cmd, WebAudio, input). This spec only adds the game build on top of it: `scripts/build-web.sh games/gilt_coast` (rattle-wasm, 0003/0008 pins), a Pages page next to the leaderboard, and a check that a headless replay under node gives the same `h` lines as native. Integer simulation keeps replays bit-identical, so browser runs can be submitted to the leaderboard too.

## Verification

- Proved: all `gc_` systems in `step` (no overflow, no out-of-bounds); zero allocation per tick via 0005's counting test.
- Determinism: `tests/golden/racer/race1.replay` (a scripted full race with melee and a crash) is verified in CI by every `h` line, on top of 0006's goldens.
- Golden images (0011): title, race start, lamp row mid-lap, melee hit, crash, results, the camera inside the tunnel (wall clamp), settings menu.
- Camera: a test drives the rig along every `wall` and tunnel span of Lantern Point and checks the camera's `d` and height stay inside the clamp at every tick.
- Settings: `settings.txt` round-trips, and a replay recorded with different volume and fullscreen settings has the same hashes.
- Review: `mimesis review` metrics within the preset's bands at every `review.toml` checkpoint.
- Leaderboard: the workflow is exercised with a valid and a tampered replay on test issues.
- Budgets: `mimesis bench --suite racer` in the gate once the owner adds them.

## Non-goals

Multiplayer in the MVP (lockstep spike below), mouse input, upgrades or a shop, a career mode, licensed music, weather, day cycle, splitscreen, mobile, and anything resembling an existing franchise's characters, tracks, names or look.

## Open questions

- Traffic in Time Trial for flavour? It would be identical in ghost and live runs either way; default off.
- Leaderboard identity is a free-text name plus the GitHub account that filed the issue; enough?

## Issues

Milestones: Gilt Coast, the flagship combat motorcycle racer (M2 Playable racer); Replay-verified leaderboard for Gilt Coast (M2 Playable racer); Gilt Coast in the browser (M3 Launch); Gilt Coast tracks 2 and 3 (Later); Original retro FPS as the second example game (Later); Rattle-to-SPIR-V shader backend research spike (Later); Lockstep 2-player Gilt Coast over a socket (Later).
C-48 (track generator) moved to 0009 as B-53.

| Key | Title | Size | Depends on |
|---|---|---|---|
| C-46 | Create the games/gilt_coast skeleton: step, input map, flow resource, headless boot | M | B-21, B-22, B-51, C-21, A-12 |
| C-47 | Ship the single attack key binding and its determinism test | S | C-46, B-46 |
| C-49 | Build track scenery: tunnels, cliffs, sea, town blocks and props | L | C-46, C-5, B-38, B-52 |
| C-50 | Present riders and bikes: poses, crash tumble, lights, sparks | M | C-46, C-8, C-12 |
| C-51 | Add the fixed-point chase camera rig with the track-space wall and tunnel clamp | S | C-46, C-38 |
| C-52 | Add the race HUD | M | C-46, C-10, C-38, C-42 |
| C-53 | Add menus and game flow: title, track select, time trial, pause, results, attract | M | C-46, C-52 |
| C-83 | Add the settings menu: fullscreen and master, sfx and engine volume, saved outside the replay | S | C-53, A-11, C-15, A-RATTLE-BUILD |
| C-84 | Add blob shadows to bikes, riders and cars | S | C-50, C-82, A-RATTLE-BUILD |
| C-85 | Add gamepad analog steering and throttle to the game's input and controls screen | S | C-47, B-21, B-22, A-RATTLE-BUILD |
| C-54 | Hook up game audio | M | C-46, C-16, C-17, C-18 |
| C-55 | Make the vehicle meshes: bike and rider, rival ramps, sedan, van, truck | M | C-45, C-38 |
| C-56 | Make props, textures and the Lantern Point track | M | C-45, B-53, C-49 |
| C-57 | Add ghost races in Time Trial | M | C-53, B-23 |
| C-58 | Add racer goldens, review checkpoints and the full-race determinism test | S | C-39, C-47, C-50, C-51, C-53, C-54, C-55, C-56 |
| C-59 | Add the racer performance budgets and bench suite (not ready) | S | C-58, A-31 |
| C-60 | Add mimesis replay verify --race on gilt_coast_headless and the submission blob | M | C-53, C-23, A-12 |
| C-61 | Add the leaderboard workflow, issue form and Pages view | M | C-60 |
| C-62 | Enable GitHub Pages and the leaderboard labels (not ready) | S | C-61 |
| C-63 | Add the in-game leaderboard screen and submit URL | S | C-60, C-53 |
| C-64 | Build Gilt Coast to wasm on the 0008 web host (not ready, needs design) | M | C-58, A-24 |
| C-65 | Deploy the browser build to GitHub Pages | S | C-64, C-62 |
| C-66 | Author the Harbour Mile track | M | C-58 |
| C-67 | Author the Switchback Cliffs track | M | C-58 |
| C-68 | Design the original retro FPS second example game (not ready, needs design) | M | C-58 |
| C-69 | Spike: compile a Rattle subset to SPIR-V for shaders (not ready, needs design) | M | C-13 |
| C-70 | Spike: lockstep 2-player Gilt Coast over a socket (not ready, needs design) | M | C-58 |
