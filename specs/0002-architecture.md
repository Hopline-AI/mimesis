# 0002: Engine architecture

- Status: Draft
- Owner: @2002Bishwajeet
- Epic: none (frames specs 0004–0011)
- Depends on: 0001

## Summary

The shape of the engine: crates and their boundaries, the object model, the frame loop, memory rules, the data schema that feeds scenes, snapshots, MCP and diagnostics, and the platform boundary. Every subsystem spec fills in one box of this picture. Research behind it: [docs/comparison/architecture.md](../docs/comparison/architecture.md), [docs/rattle-for-engines.md](../docs/rattle-for-engines.md), [docs/prior-art.md](../docs/prior-art.md).

## Motivation

Rattle's proof system rewards some designs and punishes others: typed `Vec` columns prove easily, while type-erased archetype tables, `dyn` dispatch and raw pointers need hand proofs. Floats leave NaN goals. Declarations over AnTT's step limit fail, so crates must stay small. Choosing the architecture with those limits in mind is what keeps the whole engine provable at low cost.

## Design

### Crates

| Crate (`engine/…`) | Contents | Proved | Spec |
|---|---|---|---|
| `fixed` | `Fx` (Q16.16 / Q32.32), vectors, matrices, quaternions, trig tables, deterministic RNG | yes | 0004 |
| `lanes` | `f32x8` render maths: `Vec3x8`, `Mat4`, clipping, MaybeNan-safe ops | yes (no NaN goals by construction) | 0004 |
| `ecs` | `Entity`, sparse-set storage, the `World`, ordered schedule, events | yes | 0005 |
| `scene` | transform hierarchy, the text scene format, prefabs, snapshots | yes | 0005 |
| `sim` | collision (AABB, sphere, capsule vs level geometry), character controller, projectiles, triggers | yes | 0006 |
| `render` | camera, meshes, materials, lights, sprites, HUD, debug draw → render command buffers | yes (command generation) | 0007 |
| `audio` | fixed-point mixer, WAV decoding, voice pool | yes | 0007 |
| `assets` | OBJ, static glTF and PNG import, the content-addressed asset pack | yes | 0009 |
| `app` | the frame loop, input mapping, replay record/playback, state hash | yes | 0005 |
| `platform/` (C + HLSL) | `shim.h`: window, input events, audio push, time, files; `gpu_sdl.c`: SDL_GPU backend executing render commands; `shaders/` | **no** (the only unverified code) | 0008 |
| `tools/mimesis` | CLI: `run`, `headless`, `import`, `package`, `bench`, `mcp` | yes, apart from the shim | 0010 |

Each crate stays under ~1,000 lines of Rattle so it fits AnTT's per-declaration step limit; split before you grow.

### Object model: sparse-set ECS

- `Entity = { index: u32, generation: u32 }`, allocated from Rattle's `Slots`, so stale handles are detectable.
- One sparse set per component type, built from typed `Vec<T>` (dense) and `Vec<u32>` (sparse). No archetypes, no type erasure, no raw pointers.
- Systems are plain functions `fn(&mut World, &Frame)`. The schedule is an explicit, ordered list in code. No `dyn System`, no automatic parallel scheduling.
- Iteration goes in ascending entity index, so order is fixed by contract and simulation is deterministic.

### The frame

```
poll input (shim) → record to replay
fixed step × N at 60 Hz   [actions → gameplay → physics → transforms → events]     proved, deterministic, fixed-point
extract                   fixed-point sim → f32 render list, interpolated by alpha   one-way boundary
encode                    render list → command buffer (uploads, uniforms, draws)    proved, f32x8
submit (shim → SDL_GPU) → present → audio push (shim)                                unverified C
```

Only the fixed step changes game state. `state_hash(world)` after every tick is the determinism check that replays, tests and agents use.

### Memory

- No GC, no `Rc`/`Arc` in the core.
- Capacities come from the scene file; everything is reserved once at level load with `try_reserve`.
- A per-frame bump arena holds render lists and scratch, and is reset every frame.
- **No allocation inside `step`.** A test counts allocations across 1,000 ticks and must see zero.
- Budget: RSS under 32 MB for the MVP game (0001).

### One schema, four uses

Rattle has no procedural macros or build scripts, so a small generator (`tools/schemagen`, Rattle) reads `engine/schema/components.txt` and emits:
1. text scene read/write, 2. binary snapshot encode/decode (round-trip proved), 3. MCP tool and JSON schemas, 4. diagnostic codes.

The generated `.rt` files are committed, and the gate checks they are up to date.

### Numbers

- Simulation: fixed-point only (`Fx`). Never `f32`/`f64`, so replays are bit-identical on any x86-64 machine and in wasm.
- Rendering: `f32x8` lanes from extract onwards.

### Platform boundary

All OS access goes through `platform/shim.h`: a C ABI of scalars and slices, **no callbacks** (a callback into Rattle forces `proved = False`). Rendering crosses it as one plain-data command buffer per frame plus resource uploads by handle; the C side never calls back. Implementations: `shim_sdl3.c` + `gpu_sdl.c` (native window, Vulkan) and a headless mode (offscreen SDL_GPU target on lavapipe, screenshots to PNG, input from a replay file, audio discarded) for CI and agents. Details in 0008.

### Data hot reload

Code hot reload is impossible (no `dlopen`). Scene, level, preset and tuning files reload on change. After a code change, rebuild and replay to the same tick: determinism makes that equivalent to keeping state.

## Verification

- Every crate except `platform/` builds with proofs in the gate.
- Determinism: a golden replay whose per-tick `state_hash` sequence is checked in CI.
- Zero allocation in `step`: allocation-counting test.
- Unverified line count (`platform/` plus any `guard:` lines) reported by `mimesis bench` and tracked in `bench/budgets.toml`.

## Non-goals

A scripting VM, code hot reload, archetype ECS, automatic system parallelism, a CPU software renderer, a visual editor.

## Open questions

- Q16.16 vs Q32.32 as the default `Fx`. Q16.16 covers ±32k world units at 1/65536 precision; Q32.32 halves throughput. Decide in 0004 with a benchmark.
- Golden-image tolerance on lavapipe vs real GPUs: exact match on lavapipe in CI, perceptual tolerance elsewhere.
- Shader source language: HLSL via SDL_shadercross (SPIR-V now, WGSL/MSL later) vs GLSL via glslang.

## Issues

Filed under the subsystem epics (0003–0013).
