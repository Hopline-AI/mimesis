# mimesis vs. the engine landscape (Dec 2026)

Status: research note, written 2026-12-21. mimesis does not exist yet; every "mimesis" cell is a
**target** and has to be earned by measurement. Versions and facts were checked against the
sources linked inline. Cells marked *(measure)* are estimates that the benchmark below must
replace before anything is published.

## 1. Versions in scope

| Engine | Current line (Dec 2026) | Notes |
|---|---|---|
| Godot | 4.7.2 stable; 4.8 in beta 5 | 4.6 (Jan 2026) made Jolt the default 3D physics and shipped LibGodot ([Phoronix](https://phoronix.com/news/godot-4.6-released)); 4.7 added HDR output ([Phoronix](https://phoronix.com/news/godot-4.7-released)); 4.8 betas since Oct 2026 ([godotengine.org](https://godotengine.org/article/dev-snapshot-godot-4-8-beta-5/)) |
| Unreal | 5.8 (Jun 2026) | Epic calls 5.8 the last planned major UE5 release before UE6 ([Epic](https://www.unrealengine.com/en-US/news/unreal-engine-5-8-is-now-available)) |
| Bevy | 0.20 (Oct 8 2026) | 0.19 brought the new BSN scene system ([bevy.org](https://bevy.org/news/bevy-0-19/)); 0.20 moved shaders to WESL ([bevy.org](https://bevy.org/news/bevy-0-20/)) |
| Fyrox | 1.0.x (Mar 24 2026) | First stable release, adds an export CLI for CI ([fyrox.rs](https://fyrox.rs/blog/post/fyrox-game-engine-1-0-0/)) |
| raylib | 6.0 (Apr 23 2026) | Adds `rlsw`, a CPU-only software renderer, and a headless memory-framebuffer platform ([raylib devlog](https://raysan5.itch.io/raylib/devlog/1497342/raylib-60-released), [AlternativeTo](https://alternativeto.net/news/2026/4/raylib-6-0-adds-cpu-only-software-renderer-and-new-memory-framebuffer-backend/)) |
| macroquad | 0.4.x | A small Rust crate on miniquad ([docs.rs](https://docs.rs/crate/macroquad/0.4.16)) |

## 2. Comparison table

| | Godot 4.x | Unreal 5.x | Bevy | Fyrox | macroquad / raylib | **mimesis (target)** |
|---|---|---|---|---|---|---|
| Implementation language | C++ | C++ | Rust | Rust | Rust / C99 | Rattle (verified, Rust-like) |
| Architecture | Scene tree of nodes, plus servers (Physics/Rendering) | Actor + component, UObject reflection, Mass ECS for crowds | ECS (archetype + sparse-set storage), systems scheduled in parallel | Scene graph with typed handles, plugins/scripts | Immediate mode, no imposed architecture | Data-oriented ECS with a fixed-step, single-threaded deterministic core |
| Memory-safety story | Manual C++ plus refcounting; GDScript is memory safe | Manual C++ plus a UObject GC; Blueprints are safe | Safe Rust API; `unsafe` inside the ECS storage and wgpu stack | Safe Rust API; `unsafe` in internals and FFI | Safe Rust wrapper over unsafe GL (macroquad); plain C (raylib) | Engine core proved memory safe; arithmetic and indexing are proof goals. Unverified only at C FFI (window/input/audio) |
| Scripting | GDScript, C#, GDExtension (C++/Rust/etc.) | Blueprints, C++; Verse in UEFN | Rust only (systems are Rust functions) | Rust scripts, hot reload | The host language | Rattle only at first; a data-driven text format for levels and tuning |
| Editor | Full editor, itself built in Godot | Full editor, very heavy | No official editor yet; Feathers widgets and BSN prepare one ([bevy.org](https://bevy.org/news/bevy-0-19/)) | Full editor (FyroxEd) | None | None by design: text files plus CLI and a TUI inspector |
| Clean build | Engine prebuilt; project export takes seconds | Engine prebuilt from launcher; a source build takes hours, C++ project builds take minutes | Minutes for a clean build; the docs push `dynamic_linking`, lld/mold and Cranelift to cut iteration time ([Bevy setup](https://bevy.org/learn/quick-start/getting-started/setup/)) | Minutes (a large Rust tree) | Seconds (macroquad is small, raylib is a C library) | Seconds for engine + game; the proof check runs separately and is cached |
| Minimal release binary | Tens of MB for the export template; stripping cuts 5-10x from a debug build, and disabling 3D saves about 15% ([Godot docs](https://docs.godotengine.org/en/stable/engine_details/development/compiling/optimizing_for_size.html)) *(measure)* | Hundreds of MB packaged *(measure)* | Several MB to tens of MB, depending on features *(measure)* | Tens of MB *(measure)* | About 1-2 MB *(measure)* | Under 1 MB static, headless build |
| Headless / CLI | `--headless`, `--script`, `--export-release <preset> <path>` ([Godot CLI docs](https://docs.godotengine.org/en/stable/tutorials/editor/command_line_tutorial.html)); unknown flags are silently ignored | Dedicated-server targets, `-nullrhi`, commandlets, Unreal MCP inside the editor ([Epic docs](https://dev.epicgames.com/documentation/en-us/unreal-engine/unreal-mcp-in-unreal-editor)) | `MinimalPlugins` / `ScheduleRunnerPlugin` run without a window | Export CLI in 1.0 | raylib 6 memory platform runs headless ([raylib devlog](https://raysan5.itch.io/raylib/devlog/1497342/raylib-60-released)) | Headless first: the simulation is a library; a renderer is just another consumer |
| Determinism | Not guaranteed; physics uses floats ([GDQuest](https://www.gdquest.com/library/glossary/deterministic_simulation)); people reach for fixed-point plugins or Rapier | Not guaranteed across machines; Chaos offers a fixed step and some determinism flags | Not guaranteed; parallel scheduling can reorder. Rapier has an `enhanced-determinism` feature for cross-platform results ([Rapier docs](https://rapier.rs/docs/user_guides/rust/determinism/)), and Bevy needs `libm` for deterministic trig | Not guaranteed | Up to the user | Proved: the `step(state, inputs) -> state` function is pure, uses fixed-point integers, and its contract says so |
| License | MIT | Proprietary EULA; 5% royalty on game revenue above $1M lifetime ([Epic EULA](https://www.unrealengine.com/eula/unrealengine)) | MIT / Apache-2.0 | MIT | MIT-Apache-2.0 / zlib | Research only (to be decided) |
| Agent-friendliness | Good: text scenes (`.tscn`), headless CLI, community MCP servers. Weak: silently ignored flags, editor-centric workflow | Mixed: official Unreal MCP and Assistant panel ([Epic docs](https://dev.epicgames.com/documentation/en-us/unreal-engine/unreal-mcp-in-unreal-editor)), but binary `.uasset`s, huge builds, Windows-first | Good: code-only, `cargo` diagnostics in JSON, Bevy Remote Protocol. Weak: breaking API every ~4 months | Fair: code plus editor-authored binary/RON assets | Very good: one file, fast builds, plain code | Design goal: text-only assets, a single CLI, JSON diagnostics, replay files, golden-state hashes |

The Unreal 5.8 notes also mention Unreal MCP and LLM workflows in the editor
([Epic 5.8](https://www.unrealengine.com/en-US/news/unreal-engine-5-8-is-now-available)). Even
the heaviest engine now treats agents as users, which raises the bar.

## 3. What to learn from each

- **Godot**: text scene format diffs well in git and agents can edit it; one binary does
  everything, including `--headless` and export. The "servers" split (physics and rendering as
  services behind an API) is what lets it run headless at all. Lesson: one executable, one
  text format, every editor action also a CLI command.
  Avoid: flags that fail silently ([Godot CLI docs](https://docs.godotengine.org/en/stable/tutorials/editor/command_line_tutorial.html)).
  An agent needs a non-zero exit and a JSON error.
- **Unreal**: Mass ECS and fixed-step physics show that even a big engine moves hot loops into
  data-oriented storage. Unreal MCP shows the shape of an agent API: toolsets registered in a
  registry and found by tool search ([Epic docs](https://dev.epicgames.com/documentation/en-us/unreal-engine/unreal-mcp-in-unreal-editor)).
  Avoid: binary assets and hour-long builds.
- **Bevy**: ECS ergonomics (systems as plain functions, queries as types), plugins, the
  `MinimalPlugins` headless path, and a scene format (BSN) that is text and code at once.
  Avoid: compile times that need `dynamic_linking` and a special linker to stay usable
  ([Bevy setup](https://bevy.org/learn/quick-start/getting-started/setup/)), and parallel
  scheduling that makes ordering, and thus determinism, implicit.
- **Fyrox**: typed handles into pools (generational indices) as the safe answer to pointers
  between scene objects; the 1.0 export CLI for CI ([fyrox.rs](https://fyrox.rs/blog/post/fyrox-game-engine-1-0-0/)).
  Rattle's `std::slot` (`Slot`/`Slots`) fits the same pattern and avoids raw pointers, which
  Rattle can verify only by hand.
- **macroquad / raylib**: small API, instant builds, one-file games, examples as docs. raylib 6's
  `rlsw` software renderer is the fair rendering baseline for a CPU renderer comparison.
- **Rapier**: documents exactly which determinism level holds (local vs. cross-platform), what
  breaks it (SIMD width, std float trig), and what it costs ([Rapier docs](https://rapier.rs/docs/user_guides/rust/determinism/)).
  mimesis should write its guarantees down as precisely, then prove them.

## 4. Where verification gives a real advantage

Rattle facts this section relies on (from the Rattle guide shipped with the toolchain):
contracts and proofs are written in AnTT; `+`, `[i]` and `as` are proof goals with **no run-time
check**; `f64` maps to a `Float` model that the default tactic does not reason about; raw pointers
need hand proofs; C FFI is outside the proof.

1. **No UB in the engine core.** The ECS storage, the scheduler, the physics step and the
   software rasterizer compile with zero `unsafe` and zero unverified lines. Compare: Bevy's
   ECS and every C++ engine rely on reviewed but unproved unsafe code. Claim to publish: "N lines
   of engine, 0 unverified, M lines of FFI shim (listed)".
2. **Proved bounds-check elimination.** Rust removes bounds checks only when LLVM can see them
   away; in Rattle an index is a discharged proof obligation, so the hot loops (component column
   iteration, rasterizer spans, broadphase grid cells) carry no checks *and* no risk. This is
   a speed and a safety claim at once, measurable by the frame-time benchmark.
3. **Proved deterministic simulation.** Make `step : (State, Inputs) -> State` a total, pure
   function over fixed-point integers (Q16.16 or Q32.32), with entity iteration order defined by
   the contract (sorted entity IDs, not hash order). The proof says: same state and inputs give
   the same output bytes. Lockstep netcode and replays then need only the input log. Nobody in
   the table can prove this; the best (Rapier) offers a tested build flag.
4. **Proved overflow freedom in physics.** Fixed-point needs range bounds; contracts on
   positions/velocities (`|v| ≤ VMAX`, world bounds) make overflow impossible, not just unlikely.
5. **Proved serialization.** A round-trip contract `decode(encode(s)) == Some(s)` for save files,
   replays and snapshots, plus "decode never panics or reads out of bounds on any input". This
   kills a common crash and exploit class (malformed saves, network packets).
6. **Agent leverage.** A verifier is a precise, machine-readable oracle: an agent that breaks an
   invariant gets a named open goal, not a flaky test. That is the agent-friendliness story
   that no other engine can tell.

Honest limits: anything touching floats, threads or FFI costs much more proof effort; the
renderer's output correctness (pixels) is tested, not proved; and "verified" covers only what
the contracts say (see Rattle's threat model docs). Keep the claims to what is proved.

## 5. Benchmark methodology: the same small game in each engine

### Principles

- **Split simulation from rendering.** mimesis renders on the CPU; Godot, Unreal and Bevy render on
  the GPU. Comparing frame times across that boundary is meaningless. Report three tracks:
  - **Track S (simulation, headless)**: the game logic and physics only, no window, fixed step,
    scripted inputs. This is the main, fair comparison.
  - **Track R-CPU (software rendering)**: mimesis vs. raylib 6 `rlsw` (and optionally a minimal
    software blitter in Bevy/macroquad) into an offscreen buffer at a fixed resolution.
  - **Track B (build and ship)**: build times, binary size, startup, lines of code.
  Never put a GPU number next to a CPU-renderer number in one chart.
- **Same game, same rules.** A written spec (section 6) with fixed constants, a fixed seed, a
  fixed input script, and a final-state checksum every implementation must print. If the
  checksums of two runs of one engine differ, that is itself a result (determinism).
- **Idiomatic, not tuned to death.** Each port uses the engine's recommended path (GDScript +
  built-in physics for Godot, Blueprint-free C++ for Unreal, plain ECS for Bevy). Publish the
  code. Invite engine experts to send PRs before the post goes out.
- **Pinned everything.** Engine versions, compiler versions, flags (`--release`, `lto`,
  `codegen-units`, Godot export template, UE Shipping config), and the machine: CPU model, RAM,
  kernel, governor set to `performance`, turbo noted, SMT noted, nothing else running.

### Metrics and how to measure them on Linux

| Metric | Track | How | Notes |
|---|---|---|---|
| Cold build time | B | `hyperfine --prepare 'make clean-all' --runs 5 'make build'` | Clean includes dependency compile (`cargo clean`, delete `Intermediate/` and `Binaries/` for UE). For Godot/Unreal, report "prebuilt engine" separately from "engine from source". Drop caches only if all engines get the same treatment. |
| Incremental rebuild | B | `hyperfine --prepare 'touch src/systems/movement.*' 'make build'` | Change one gameplay constant in one file; same edit for every engine. For Godot, time to re-export/run since there is no compile. |
| Proof-check time (mimesis only) | B | `hyperfine 'bazel build //game'` with and without a cached proof | Report separately so build time is not hidden. |
| Release binary size | B | `strip` then `stat -c %s`; also `du -sh` of the full shipped folder (data packs, `.pck`, shared libs) | Report both "executable" and "total to ship". Note static vs dynamic linking. |
| Startup to first frame | B | Each game prints a monotonic timestamp at first presented frame (or first sim tick headless); wrap with `hyperfine --warmup 3 './game --frames 1'` | Measure warm cache and cold cache (`echo 3 > /proc/sys/vm/drop_caches`) separately. |
| Steady-state frame time, N entities | S | Run 10 000 fixed ticks headless for N = 1k, 10k, 100k; record per-tick time with `CLOCK_MONOTONIC`; report median, p99, max | Discard the first 500 ticks. Pin with `taskset -c 2`. Repeat 10 runs. Report single-thread and all-cores separately: Bevy's parallel scheduler should not be penalised or hidden. |
| CPU counters | S | `perf stat -e cycles,instructions,cache-misses,branch-misses ./game --headless ...` | Explains *why* one is faster; a good chart for Twitter. |
| Peak memory | S, B | `/usr/bin/time -v` → "Maximum resident set size" | Also sample RSS at tick 5 000 from `/proc/self/status` to separate load cost from steady state. |
| Determinism | S | Run 100 times, and on two different CPUs (Intel and AMD), compare the printed state hash every 100 ticks | Binary result per engine, plus first divergent tick. |
| Software render frame time | R-CPU | Render 640x360 into memory for 1 000 frames, same scene, median/p99 | Only mimesis vs. raylib `rlsw` (vs. other CPU paths). |
| Lines of code (game) | B | `tokei` or `scc` on the game folder only, excluding generated files | Note Godot scene files and UE config separately from code. |
| Unsafe / unverified lines | B | Rust: `cargo geiger` and `rg -c 'unsafe'` over the engine and its dependency tree; C/C++: all lines count as unverified; mimesis: lines outside the proof (FFI shim, `unproved` items) | Report engine + dependencies, not just the game. This is mimesis's headline metric. |

### Pitfalls

- **GPU vs CPU rendering** (above). Also: vsync caps frame time, so headless runs must disable
  it, and windowed runs must report "uncapped".
- **Debug vs release.** Godot's editor run is not an export; Unreal Development is not Shipping;
  Rust debug is 10-50x slower. Benchmark only release/shipping builds.
- **Warm-up and JIT.** GDScript has no JIT, but C# and caches do; always discard warm-up ticks.
- **Fixed step vs variable step.** Force every engine to a fixed 60 Hz tick and N ticks per run;
  otherwise faster engines simply do more work.
- **Different physics quality.** Jolt or Chaos solve more than a simple impulse solver. Use the
  same tiny physics spec (circles and axis-aligned boxes, no rotation) and implement it in user
  code for every engine, *and* separately report built-in physics. Otherwise you compare
  solvers, not engines.
- **Thermal throttling and noise.** Use `hyperfine`'s statistics, report spread, interleave runs.
- **Prebuilt engines.** Godot and Unreal ship a precompiled engine, so a "cold build" of a game
  there is cheap by construction. Say so in the chart caption.
- **Cherry-picking.** Publish all numbers, including the ones mimesis loses (editor, features,
  rendering quality, ecosystem). A table where mimesis wins every row will not be believed.

## 6. Candidate game designs

All three are original, 2D, fit in a terminal (Unicode half-blocks or braille) or a 320x180 software
framebuffer, use only circles and axis-aligned boxes, and run a fixed-point fixed-step simulation that
scales from 10 to 100 000 entities by a single parameter.

### A. "Tidewell" (recommended)

A top-down arena where the player steers a **pump** that pulls or pushes a field of thousands of
**drift motes** (particles) around a walled basin. Motes merge when two of the same colour touch
(size grows, count shrinks) and split when they hit spikes. Goal: herd motes of each colour into
matching wells before the tide timer runs out; a scripted "AI pump" plays the same game for the
headless benchmark.

- ECS: entities are motes, wells, spikes, pumps; components `Pos`, `Vel`, `Radius`, `Colour`,
  `Merge`, `Lifetime`. Merge/split are structural changes (spawn/despawn every tick), which stresses
  storage and generational IDs.
- Physics: circle-circle and circle-box collision, uniform-grid broadphase, a radial force field.
- Determinism: merge order matters (who absorbs whom), so it fails visibly if iteration order is
  not defined. A replay of 60 s of input must reproduce the final mote count and positions exactly.
- Scaling: N motes is the benchmark knob. Looks good in a 15 s clip (swirling colour fields).

### B. "Cinderline"

A 1-D-ish side view of a **fuse network**: the player lays fuse segments on a grid; sparks travel
along them, ignite crates that burst into debris that falls under gravity and can light other
fuses. Goal: detonate all targets with a limited fuse budget.

- ECS: sparks, debris, crates, fuse cells; event-heavy (ignite, burst).
- Physics: gravity, box stacking, debris (circle) settling. Stacking needs a better solver, which is
  more work in a week.
- Determinism: chain reactions amplify any divergence; nice for a "same replay, same explosion" demo.
- Risk: puzzle design and level authoring take time away from the engine.

### C. "Orrery Siege"

Two players (or a player and a script) place small **satellites** around a central mass; each
satellite orbits under n-body-lite gravity (each body attracted only to the few nearest heavy
bodies via a grid) and fires slow pellets. Last side with satellites wins.

- ECS: bodies, pellets, emitters; pellets are spawned and destroyed constantly.
- Physics: gravity integration (semi-implicit Euler in fixed point), circle collisions.
- Determinism: orbits are chaotic, so this is the strongest demonstration of bit-exact lockstep,
  and the natural setup for a two-process lockstep demo over a socket.
- Risk: fixed-point gravity needs careful range proofs (`1/r^2` near zero), which is good
  verification material but may blow the one-week budget.

### Recommendation

Build **Tidewell** first. It has the simplest physics (no stacking, no `1/r^2`), the most
structural ECS churn, a single scaling knob for the headless benchmark, a clear visual in both a
terminal and a CPU framebuffer, and a determinism failure that is obvious on screen. Its proof
targets are tractable: grid indexing (bounds), fixed-point ranges (overflow), deterministic merge
order (sorted IDs), and replay round-trip (serialization). Keep Orrery Siege as the follow-up
"two machines, one simulation" lockstep demo.

Showcase plan for the post: (1) a 15 s clip of Tidewell at 50k motes in a terminal; (2) one chart
of headless tick time vs N for all engines, single-thread; (3) a table of cold build, incremental
build, binary size, startup, RSS; (4) "unverified lines in engine + deps" per engine; (5) the same
replay hash printed on an Intel and an AMD machine.
