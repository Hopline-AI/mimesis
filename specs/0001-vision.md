# 0001: Vision and scope

- Status: Accepted
- Owner: @2002Bishwajeet
- Epic: none (this spec frames all others)
- Depends on: none

## Summary

mimesis is an experimental 3D game engine written in Rattle, designed so that AI agents can build good games with it quickly, and so that the result is faster, smaller and safer than what mainstream engines produce. It is a research proof of concept that we compare openly against Godot, Bevy and raylib, and Unity where its licence allows (0012).

## Motivation

Mainstream engines were designed for humans clicking in an editor. Agents driving them fight binary scene formats, GUI-only workflows, nondeterministic simulation, opaque errors and multi-gigabyte installs. The result is slow iteration and games that look vibe-coded.

Rattle lets us try something no other engine can: an engine core whose memory safety (and, where we choose, functional behaviour) is *proved*, compiled by a verified backend into small native binaries. Proof goals are also precise, machine-readable feedback, which suits agents.

## Design

Four pillars, in priority order. When they conflict, the higher one wins.

### 1. Agent-native

- **MCP server and CLI are the primary interface**, not an add-on. `mimesis mcp` serves the engine over stdio. Everything an editor would do (create a scene, add entities, set components, step the simulation, take a screenshot, record and replay input, read budgets) is a tool call.
- **Text-first assets.** Scenes, prefabs, materials and style presets are line-oriented text files that diff and merge well. No binary formats in the repo, except imported meshes and textures.
- **Deterministic simulation.** Fixed timestep, fixed-point maths and seeded randomness: the same inputs give bit-identical state on any machine. An agent's test is a replay plus a state hash.
- **Structured diagnostics.** Every error, warning and budget report is JSON with a stable code, a location and a suggested fix.
- **Skills and plugin.** We ship a Claude Code skill and plugin that teach an agent the engine, and a game-building workflow from a design brief to a playable build.

### 2. Fast and tiny

Budgets are enforced by the gate (`bench/budgets.toml`), not promised in a README. Initial targets for the MVP game:

| Metric | Target |
|---|---|
| Release binary (image stripped before `rattle link`; size of the joined file, excluding the bundled `libSDL3.so.0`) | < 2 MB |
| Startup: `main` to the first `plat_gpu_submit`, excluding `plat_init` (GPU device and pipeline creation are reported separately) | < 50 ms |
| Engine heap peak, MVP race (counting allocator; process RSS, which includes the GPU driver, is reported, not budgeted) | < 32 MB |
| Simulation tick, 10k entities | < 1 ms on one core |
| Incremental rebuild after a one-line change | < 2 s (`.dev` target) |

### 3. Not sloppy

Agents generate within guardrails instead of inventing a look from scratch: style presets (palette, lighting rig, camera, typography for UI), golden-image screenshot tests, and a review skill that critiques look and feel against the preset before a game is called done.

### 4. Verified

- The engine core (maths, ECS, simulation, render command generation, asset parsing, serialization) is built with proofs. No undefined behaviour, no unchecked indexing.
- The only unproved code is `platform/`: a C layer over SDL3 (window, input, audio, and the SDL_GPU backend that submits our render commands) plus its shaders, reached through FFI with written contracts. Its size is a tracked metric.
- Selected functional properties are proved where they pay off: deterministic `step`, round-trip serialization, overflow freedom in physics.

### Architecture at a glance

```
 agents ──► tools/ (mimesis CLI, MCP server)          games/ (MVP demo, examples)
                    │                                      │
                    ▼                                      ▼
 engine/  math (fixed-point, f32x8) · ecs · sim/physics · scene · assets · render (command buffers) · audio mixing
                    │  proved Rattle
 ───────────────────┼──────────────────────────────────────────────────────  FFI boundary
 platform/          ▼  SDL3: window, input, audio out, SDL_GPU backend + shaders (Vulkan)   (unverified, small)
 outputs:   native window · headless screenshots via lavapipe (CPU Vulkan) · browser via wasm + WebGPU host (stretch)
```

Rendering is GPU-only. Rattle has no GPU bindings, so the proved Rattle side builds plain-data render command buffers (vertices, uniforms, draw calls, numeric resource handles) and the unverified C backend in `platform/` submits them through SDL_GPU. The retro look comes from a low internal resolution, nearest-neighbour upscaling and a palette/dither post-process. CI and agents render headless on lavapipe (Mesa's CPU Vulkan), so screenshots work without a GPU.

## Verification

This spec makes no code. Each subsystem spec states its own proof, test and benchmark plan, and must show how it serves the pillars.

## Non-goals

- A visual editor. The MCP server and CLI are the editor; a viewer may come later.
- A CPU software renderer, consoles, mobile, Windows or macOS native builds (Rattle targets x86-64 Linux only).
- Competing with production engines on features. We compete on speed, size, safety and agent experience.
- Recreating existing games. Demos are original designs.

## Open questions

- Browser playback through a community wasm backend: worth it for the showcase, given it sits outside Rattle's verified backend? (Tracked in the platform spec.)
- How much functional verification is worth its cost beyond memory safety? We decide per subsystem.

## Issues

None directly. Epics are filed from specs 0002 onward.
