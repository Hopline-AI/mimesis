# 0002: Engine architecture

- Status: Accepted
- Owner: @2002Bishwajeet
- Epic: none (frames specs 0003–0014)
- Depends on: 0001

## Summary

The shape of the engine: crates and their boundaries, the object model, the frame loop, memory rules, the data schema that feeds scenes, snapshots, MCP and diagnostics, and the platform boundary. Every subsystem spec fills in one box of this picture. Research behind it: [docs/comparison/architecture.md](../docs/comparison/architecture.md), [docs/rattle-for-engines.md](../docs/rattle-for-engines.md), [docs/prior-art.md](../docs/prior-art.md).

## Motivation

Rattle's proof system rewards some designs and punishes others: typed `Vec` columns prove easily, while type-erased archetype tables, `dyn` dispatch and raw pointers need hand proofs. Floats leave NaN goals. Declarations over AnTT's step limit fail, so crates must stay small. Choosing the architecture with those limits in mind is what keeps the whole engine provable at low cost.

## Design

### Crates

| Crate (`engine/…`) | Contents | Proved | Spec |
|---|---|---|---|
| `fixed` | `Fx` (Q16.16) and `Fxw` (Q32.32), vectors, matrices, quaternions, trig tables, deterministic RNG, FNV-1a, CRC-32 | yes | 0004 |
| `lanes` (crate `engine_lanes`) | `f32x8` render maths: `Vec3x8`, `Mat4`, projection, frustum culling, fixed-to-float conversion | yes (no NaN goals by construction) | 0004 |
| `textio` | shared line lexer and exact decimal ↔ `Fx` for every text format | yes | 0005 |
| `ecs` | `Entity`, sparse-set storage, events, the schedule convention | yes | 0005 |
| `scene` | transform hierarchy, the text scene format, prefabs, snapshots | yes | 0005 |
| `app` | the frame loop, input mapping, replay record/playback, state hash, data hot reload | yes | 0005 |
| `sim` (`sim_bike`, `sim_race`, `sim_ai`) | racer simulation in track space: motorcycles, contacts, melee, crashes, traffic, rivals, laps | yes | 0006 |
| `gpu_cmd` | the gpu_cmd v1 render command buffer format: writer, validator, handle registry | yes | 0007 |
| `render` | camera, meshes, materials, lights, fog, sky, extract, encode → render command buffers, screenshots | yes (command generation) | 0007 |
| `hud` | bitmap-font HUD, sprites, billboards, debug draw | yes | 0007 |
| `audio` | fixed-point mixer, WAV decoding, sfx synth, voice pool | yes | 0007 |
| `platform_types`, `platform_ffi` | event and key decoding; the `extern "C"` block over `platform/shim.h` | yes (imports are axioms) | 0008 |
| `pngenc` | PNG encoder for screenshots | yes | 0008 |
| `diag` | `Diagnostic`, the code registry `codes.txt`, one-line JSON | yes | 0009 |
| `components`, `world` | generated component types and codecs, the `World`, `world_hash` | yes | 0009 |
| `assets` | OBJ, static glTF and PNG import, the content-addressed asset pack | yes | 0009 |
| `track` | track file parse/write, sampling, validation, report, generator, road mesh | yes | 0009 |
| `preset` | style preset parser | yes | 0011 |
| `platform/` (C + GLSL) | `shim.h`: window, input events, audio push, time (files use `std::fs`); `gpu_sdl.c`: SDL_GPU backend executing render commands; `shaders/` | **no** (the only unverified code) | 0008 |
| `tools/…` | `mimesis` CLI library and MCP server (0010), `schemagen` (0009), `json`, `agent_diag` (0010), `review` (0011), `capture` (0014) | yes, apart from the shim and the `#[unconfined]` stdio loops | 0010 |

Rattle cannot load code at run time, so there is no generic engine executable: each game builds its own binary that links `tools/mimesis` as a library plus the game's `step` (0010). For the MVP that is `gilt_coast` (0013).

**Keep functions small.** AnTT's step limit applies to each declaration and can't be raised (Rattle REFERENCE "What is missing"), so no single function, hand-written or generated, may grow with the number of components, records or phases: split it into one function per component, record kind or phase and a short function that calls them. Crate size only sets how much a build reproves after an edit, so crates also stay under ~1,000 lines for fast iteration.

### Object model: sparse-set ECS

- `Entity = { index: u32, generation: u32 }`, allocated from Rattle's `Slots`, so stale handles are detectable.
- One sparse set per component type, built from typed `Vec<T>` (dense) and `Vec<u32>` (sparse). No archetypes, no type erasure, no raw pointers.
- Systems are plain functions `fn(&mut World, &Frame)`. The schedule is an explicit, ordered list in code. No `dyn System`, no automatic parallel scheduling.
- Iteration goes in dense order. Sets use swap-remove, so that order is a deterministic function of the operation history; snapshots keep it, so a decoded world iterates exactly as the original did (0005). No `HashMap`/`HashSet` in simulation crates (a gate lint), so no order ever depends on a hash seed.

### The frame

```
poll input (shim) → record to replay
fixed step × N at 60 Hz   [actions → gameplay → physics → transforms → events]     proved, deterministic, fixed-point
extract                   fixed-point sim → f32 render list, interpolated by alpha   one-way boundary
encode                    render list → command buffer (uploads, uniforms, draws)    proved, f32x8
submit (shim → SDL_GPU) → present → audio push (shim)                                unverified C
```

Only the fixed step changes game state. `state_hash(world)` (a 64-bit-word hash, 0004) is computed every 60 ticks and on demand, not every tick, so hashing stays out of the tick budget; it is the determinism check that replays, tests and agents use.

### Memory

- No GC, no `Rc`/`Arc` in the core.
- Capacities come from the scene file; everything is reserved once at level load with `try_reserve`.
- A per-frame bump arena holds render lists and scratch, and is reset every frame.
- **No allocation inside `step`.** A test counts allocations across 1,000 ticks and must see zero.
- Budget: engine heap peak under 32 MB for the MVP game, measured by the counting allocator (0001). Asset pack bytes and decoded `MeshData`/`TextureData` are freed once their uploads have been submitted. Process RSS, which includes the GPU driver (all of lavapipe's "GPU" memory is host memory), is reported only.

### One schema, four uses

Rattle has no procedural macros or build scripts, so a small generator (`tools/schemagen`, Rattle, 0009) reads the schema files listed in `engine/schema/schema.list` and emits:
1. text scene read/write, 2. binary snapshot encode/decode (round-trip proved), 3. MCP JSON schemas, 4. the `World` struct and `state_hash`.

Diagnostic codes are not generated: they live in the plain registry `engine/diag/codes.txt` (0009).

The generated `.rt` files are committed, and the gate checks they are up to date.

### Numbers

- Simulation: fixed-point only (`Fx`). Never `f32`/`f64`, so replays are bit-identical on any x86-64 machine and in wasm.
- Rendering: `f32x8` lanes from extract onwards.

### Platform boundary

Window, input, audio and GPU access go through `platform/shim.h` (files, clocks and file watching use Rattle's proved `std::fs`, `std::time` and `std::os::linux` inotify instead, so they add no unverified code): a C ABI of scalars and slices, **no callbacks** (a callback into Rattle forces `proved = False`). Rendering crosses it as one plain-data command buffer per frame, with resource uploads and destroys inside the buffer and handles allocated on the Rattle side (0007); the C side never calls back. Implementations: `shim_sdl3.c` + `gpu_sdl.c` (native window, Vulkan) and a headless mode (offscreen SDL_GPU target on lavapipe, screenshots to PNG, input from a replay file, audio discarded) for CI and agents. Details in 0008.

### Data hot reload

Code hot reload is impossible (no `dlopen`). Scene, level, preset and tuning files reload on change. After a code change, rebuild and replay to the same tick: determinism makes that equivalent to keeping state.

## Verification

- Every crate except `platform/` builds with proofs in the gate.
- Determinism: a golden replay whose `state_hash` sequence (every 60 ticks) is checked in CI.
- Zero allocation in `step`: allocation-counting test.
- Unverified line count (`platform/` plus any `guard:` lines) reported by `scripts/unverified-lines.sh` (0008) and tracked in `bench/budgets.toml`.

## Non-goals

A scripting VM, code hot reload, archetype ECS, automatic system parallelism, a CPU software renderer, a visual editor.

## Open questions

- Q16.16 vs Q32.32 as the default `Fx`. Q16.16 covers ±32k world units at 1/65536 precision; Q32.32 halves throughput. Decide in 0004 with a benchmark.
- Golden-image tolerance on lavapipe vs real GPUs: exact match on lavapipe in CI, perceptual tolerance elsewhere.

## Issues

Filed under the subsystem epics (0003–0014).
