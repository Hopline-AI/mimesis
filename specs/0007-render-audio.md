# 0007: Render command generation and audio mixing

- Status: Accepted
- Owner: @Khushiyant
- Epic: #48, #49
- Depends on: 0002, 0004, 0005, 0009 (0008 executes this format and depends on this spec; the `plat_*` names used here are its ABI)

## Summary

The proved Rattle half of rendering and sound. `engine/gpu_cmd` owns the **gpu_cmd v1** format: the plain-data, little-endian byte stream, resource uploads included, that the unverified C executor in `platform/gpu_sdl.c` submits through SDL_GPU (spec 0008). `engine/render` turns the ECS world into one buffer per frame: camera, mesh/material/texture handles, directional + ambient + spot (headlight) lights, fog, sky, retro post parameters. `engine/hud` adds the bitmap-font HUD, sprites, billboards and debug lines, and screenshots are requested on the Rattle side. `engine/audio` decodes WAV, synthesises sound effects from text recipes, mixes a voice pool in fixed point and pushes 16-bit PCM to the shim. **This spec owns the format and its meaning (including the shading rules); 0008 owns the executor, the shaders and the C ABI.**

## Motivation

Rattle has no GPU bindings, and a callback into Rattle forces `proved = False` (docs/rattle-for-engines.md §3). The only provable shape is a one-way data boundary: Rattle builds bytes, C consumes them. Putting resource uploads in the same buffer means one FFI entry point (`plat_gpu_submit`) and lets Rattle, not C, allocate handles, so the proved side can show that every buffer is well formed: known opcodes, lengths that add up, live handles, index buffers in bounds. The C side can then stay small (pillar 4). Agents get deterministic screenshots on lavapipe (pillar 1), the retro pipeline enforces a look (pillar 3), and encoding without allocation keeps frames cheap (pillar 2). Audio mixing is integer arithmetic, so it is cheap to prove and bit-identical across machines, which lets headless capture record sound next to video (0014).

## Design

### Crates

| Crate | Path | Contents | Size target |
|---|---|---|---|
| `gpu_cmd` | `engine/gpu_cmd/src/{lib,format,writer,validate}.rt` | format constants, `Writer`, `validate`, `Registry` | ~900 lines |
| `render` | `engine/render/src/{lib,camera,resources,lights,retro,extract,encode,screenshot}.rt` | world → render list → gpu_cmd | ~1,000 |
| `hud` | `engine/hud/src/{lib,glyphs,text,sprites,debug}.rt` | font, HUD widgets, sprites, billboards, debug draw | ~700 |
| `audio` | `engine/audio/src/{lib,wav,voices,mixer,synth,engine_sound,capture}.rt` | WAV, voice pool, mixer, synth, engine sound | ~1,000 (split `audio_synth` out if it grows) |

All are `rattle_library` targets with proofs. `render` uses `engine/lanes` (`Vec3x8`, `Mat4`, projections, fixed-to-float conversion; 0004) and reads the generated `World` (0009). Nothing here allocates after level load except from the per-frame `bump` arena that `engine/app` (0005) resets. `engine/gpu_cmd` is the single writer of the format; 0008's `platform/gpu_cmd.h` and `gpu_cmd_validate.c` mirror it.

### The command buffer format (gpu_cmd v1)

Little-endian, 4-byte aligned. `f32` is IEEE binary32; NaN payloads are legal bytes and the executor must not crash on them. Colours are `u32` `0xAABBGGRR` (R in the low byte) in display space: there is no sRGB conversion anywhere, the palette is the colour space.

**Header** (16 bytes): `magic u32 = 0x3143474D` (`"MGC1"`), `version u16 = 1`, `flags u16 = 0`, `total_len u32` (header + all records), `cmd_count u32`.

**Record**: `op u16`, `flags u16 = 0`, `size u32` (whole record in bytes, a multiple of 4, ≥ 8), then the payload. Fixed-size records have the size in the table; upload records are variable.

**Handles** are `u32 = generation << 12 | slot`, `slot` in `1..=4095`, `0` = none, the same encoding as 0008's resource table. **Rattle allocates them** (`Registry`), each kind has its own slot space, and destroying a resource bumps its generation, so a stale handle never matches. The generation has 20 bits; when it would wrap (after 1,048,575 destroys of one slot) the slot is **retired** for the rest of the process instead, so a handle value is never reused. `Registry` proves this (`live h → generation h < 2^20`), and running out of slots is `RND003`. Capacities (`format.rt`): `MESH_CAP 1024`, `TEXTURE_CAP 256`, `MATERIAL_CAP 256`, `DRAW_CAP 4096` per frame, `QUAD_CAP 8192`, `LINE_CAP 8192`, `SPOT_CAP 4`, `UPLOAD_CAP 8 MiB` of upload payload per frame.

| Op | Name | Size | Payload |
|---|---|---|---|
| `0x01` | `MESH_CREATE` | var | `handle`, `vertex_count` (1..=65535), `index_count` (multiple of 3, ≤ 196,605), vertices (`vertex_count × 28` B), indices (`u16 × index_count`, zero-padded to 4 B) |
| `0x02` | `TEXTURE_CREATE` | var | `handle`, `w | h << 16` (powers of two, 1..=256), texels (`w × h × 4` B RGBA8, top row first) |
| `0x03` | `DESTROY` | 12 | `handle` (any kind; kind in bits 0–1 of `flags`: 0 mesh, 1 texture, 2 material) |
| `0x04` | `MATERIAL_SET` | 28 | `handle`, `texture` (0 = white), `base_color`, `emissive` (RGB + strength in A), `flags` (bit 0 unlit, 1 cutout at α < 0.5, 2 double-sided, 3 multiply vertex colour) |
| `0x05` | `PALETTE_SET` | var | `count` (1..=256), `colors[count]` |
| `0x10` | `FRAME_UNIFORMS` | 456 | the 112-word block below |
| `0x11` | `PASS_BEGIN` | 20 | `pass` (0 scene: internal size, depth; 1 overlay: internal size, no depth, alpha blend), `clear_color`, `clear_flags` (bit 0 colour, bit 1 depth) |
| `0x20` | `DRAW_SKY` | 20 | `zenith`, `mid`, `horizon` colours (gradient over view-ray elevation, no depth write) |
| `0x21` | `DRAW_MESH` | 96 | `mesh`, `material`, `first_index`, `index_count`, `tint`, `flags` (bit 0 screen-door ghost), `model[16]` (column-major f32) |
| `0x22` | `DRAW_QUADS` | var | `texture` (0 = white), `space` (0 world billboard, 1 screen pixels), `count`, then `count × 8` words: `x y z w h` (f32), `u0 | v0 << 16`, `u1 | v1 << 16` (texels), `color` |
| `0x23` | `DRAW_LINES` | var | `space`, `count`, then `count × 7` words: `ax ay az bx by bz` (f32), `color` |
| `0x30` | `POST` | 16 | `dither` (0..=255), `flags` (bit 0 palette quantise, bit 1 dither) |
| `0x3F` | `END` | 8 | empty |

**Vertex** (28 B; 0008's pipelines use exactly this layout): `pos f32×3 @0`, `uv f32×2 @12`, `normal snorm8×4 @20` (w ignored), `color unorm8×4 @24`.

**`FRAME_UNIFORMS`** (std140-compatible words): 0–15 `view_proj`; 16–31 `inv_view_proj` (for the sky); 32–35 `camera_pos.xyz, time_s`; 36–39 `ambient.rgb, 0`; 40–43 `sun_dir.xyz` (unit, towards the light)`, 0`; 44–47 `sun_color.rgb, 0`; 48–51 `fog_color.rgb, fog_on (0|1)`; 52–55 `fog_start, fog_end, 0, 0`; 56–59 `spot_count (u32), 0, 0, 0`; 60–107 four spots of 12 words: `pos.xyz, range, dir.xyz, cos_outer, color.rgb, cos_inner`; 108–111 zero.

**Order** (anything else is rejected): header; any resource records (`0x01`–`0x05`); exactly one `FRAME_UNIFORMS`; `PASS_BEGIN 0`; at most one `DRAW_SKY` first, then `DRAW_MESH`, `DRAW_QUADS space 0`, `DRAW_LINES space 0`; `PASS_BEGIN 1`; `DRAW_QUADS space 1`, `DRAW_LINES space 1`; exactly one `POST`; `END`.

**Shading rules** that 0008's shaders implement, so a golden image means the same thing everywhere. Per pixel: `c = base × texel × (vertex colour if flag) × tint`. Lit: `c × (ambient + sun_color × max(0, n·sun_dir) + Σ spot)`, where a spot gives `color × smoothstep(cos_outer, cos_inner, dot(−L, dir)) × max(0, n·L) × clamp(1 − d/range, 0, 1)²`. Unlit skips lighting. Then `+ emissive.rgb × emissive.a`, then fog `mix(lit, fog_color, clamp((d − fog_start)/(fog_end − fog_start), 0, 1))` with `d` the eye distance. Cutout discards α < 0.5. The screen-door flag discards pixels where `bayer4[x & 3][y & 3] / 16 > 0.5`. The scene pass never blends; the overlay pass blends by alpha. `POST`: if flags bit 1 (dither), `c + (bayer4[x & 3][y & 3] / 16 − 0.5) × dither / 255`; then, if flags bit 0 (palette quantise), the nearest palette colour by squared RGB distance (ties: lowest index); with both bits clear it copies. Then 0008's integer nearest upscale.

### Proved properties

`engine/gpu_cmd/src/validate.rt`:

```rattle
pub struct Registry { /* per kind: generations, live bits; per mesh: vertex and index counts */ }
pub enum Fault { BadMagic, BadVersion, Truncated, BadSize(u32), UnknownOp(u32), OutOfOrder(u32),
                 DeadHandle(u32), IndexOutOfRange(u32), RangeOutOfMesh(u32), OverCapacity(u32),
                 BadTextureSize(u32), BadPalette(u32) }      // u32 = record number
#[total] pub fn validate(bytes: &[u8], prior: &Registry) -> Result<Registry, Fault>
    ensures { result ≡ specs.validate bytes.now prior.now }
```

`specs/Format.antt` defines `validate`, so the AnTT spec is the format's meaning. `writer.rt`:

```rattle
pub struct Writer<'a> { buf: &'a mut Vec<u8>, prior: Registry, reg: Registry, stage: Stage, count: u32 }
pub fn begin(buf: &mut Vec<u8>, prior: Registry) -> Writer        // buf reserved once at load
pub fn mesh_create(&mut self, verts: &[Vertex], indices: &[u16]) -> Result<MeshId, Fault>
    ensures ok { (h : _) → result ≡ Ok h → all_below indices.now (length verts.now) }
pub fn draw_mesh(&mut self, d: &DrawMesh) -> Result<(), Fault>   // handle live, range inside the mesh
pub fn finish(self) -> Registry
    ensures typed { specs.WriterInv self.old × result ≡ self.old.reg }
    ensures bytes { validate buf.new prior ≡ Ok result }            // C-81, the byte-level theorem
```

The proof comes in two steps, so the engine is not blocked on the hardest one.
1. **Typed invariants (C-2).** `WriterInv` is a model invariant of `Writer` over its typed state, not its bytes: the registry is consistent (every live handle has a generation below 2^20 and, for meshes, its vertex and index counts); every handle a record names is live in `reg`; every mesh index is below its `vertex_count` and every draw range lies inside its mesh; capacities hold; `stage` only moves forward through the order above; `count` equals the records written and `buf`'s length is the sum of their sizes. Every method preserves it and returns `Err` instead of writing when a check fails, so callers need no proofs of their own. This covers everything the executor relies on, and 0008's C validator re-checks the bytes at the boundary.
2. **Byte-level equivalence (C-81, L).** The headline theorem, **every byte string the `Writer` produces passes `validate`**: a per-record lemma (the little-endian encoding of each record kind parses back to that record and steps `specs.validate`'s state as the writer stepped `reg`), composed by a loop invariant over the records. This is a serializer round-trip proof over variable-length records, so it is its own issue, and nothing else depends on it. Floats are written with `to_bits` and carry no obligations. 0008's C validator re-checks buffers as defence in depth; `scripts/check-gpu-cmd-header.sh` keeps `platform/gpu_cmd.h` in step with `format.rt`.

### Camera, resources, lights, fog

- `camera.rt`: `Camera` is a fixed-point schema component (0009: `pos vec3`, `target vec3`, `fov angle`, `near fx`, `far fx`; up is +Y), so scenes, snapshots and MCP handle it like any other component. It is converted to `f32` only in extract: `view_proj(c: &Camera, aspect: f32) -> engine_lanes::Mat4` (right-handed, Vulkan depth 0..1, `Mat4::look_at` and `Mat4::perspective` from 0004, with `cot_half_fovy` computed from `fov` in fixed point). Camera *rigs* (chase, orbit) are fixed-point systems in the game; render only reads the active `Camera`.
- `resources.rt`: `Resources` holds the `Registry`, a bounding sphere per mesh for culling, and a queue of pending uploads. `upload_mesh(&MeshData) -> Result<MeshId, Fault>` and `upload_texture(&TextureData)` take 0009's plain-data types; `set_material(&MaterialDesc)`, `set_palette(&[u32])`. Uploads drain into the next frame, oldest first, up to `UPLOAD_CAP`; a larger mesh is rejected with `RND002`. Once the frame carrying an upload has been submitted, `Resources` drops its `MeshData`/`TextureData`, and the asset pack's bytes are dropped once every entry in it has been uploaded or decoded (WAVs into `Sound`), so they don't count against the 32 MB engine heap budget (0001); a re-upload after a preset or hot reload reads the pack again with `std::fs`.
- `lights.rt`: `DirLight { dir, color }`, `Ambient { color }`, `SpotLight { offset: Vec3, dir: Vec3, color: u32, range: Fx, inner_deg: u8, outer_deg: u8 }` (a headlight is a `SpotLight` on the bike entity), `Fog { color, start: Fx, end: Fx }`, `Sky { zenith, mid, horizon }`. One of each singleton per scene (`RND001` otherwise). If more than four spots are live, the four nearest the camera win, ties by entity index. These are schema components (0009) so scenes and MCP can set them. Street lamps are **not** spots (four spots can't light a row of lamps every 40 m): their light pools are baked into the road chunks' vertex colours by 0009's mesh builder and drawn with material flag bit 3, and only the lamp heads are emissive. `BlobShadow { radius: Fx }` (schema component) draws a built-in 16-triangle unlit disc mesh (`Resources::blob_mesh`, created at load) 0.02 m above `surface_height` under the entity, tinted with the preset's darkest palette entry and with the screen-door flag, so it reads as a 50 % shadow without blending in the scene pass. When a scene has no `DirLight`, `Ambient`, `Fog` or `Sky`, the style preset's `[lighting]`, `[fog]` and `[sky]` (0011) supply them; a scene's own components win.

### Retro pipeline parameters

`retro.rt`: `RetroParams { internal_w: u16, internal_h: u16, palette: Vec<u32>, dither: u8, quantise: bool }`, defined here and filled from the style preset (0011; `engine/preset` depends on `render` for this type and for `Fog` and `Sky`). Defaults: 480×270 (×4 = 1920×1080), dither 96, quantise on. `internal_*` goes to `plat_gpu_set_internal_size` when it changes; the palette is sent as `PALETTE_SET` once and after a preset reload.

### Extract and encode

`extract.rt`: `extract(w: &World, interp: &Interp, alpha: Fx, out: &mut RenderList)` walks, in each set's dense order (0005; `encode` sorts, so order here doesn't matter), `Transform` + `MeshRenderer { mesh: asset, material: u16, tint: u32 }` (0009 schema), `Sprite`, `Billboard`, the lights, `Fog`, `Sky` and the active `Camera`, converts `Fx` → `f32` with 0004's conversion, and interpolates between the previous and current tick with `alpha`. `Interp` holds last tick's world matrices by entity index; `snapshot_tick(w, interp)` runs after each fixed step. Extract never writes to the world.

`encode.rt`: `encode(list, res, retro, hud, w: &mut Writer)` frustum-culls by bounding sphere (0004 lanes culling), sorts with the stable key `pipeline << 56 | material.slot << 40 | mesh.slot << 24 | entity.index` (`entity.index < 2^24` is required: capacities above 16,777,215 entities are refused at world creation, `ECS003`), and writes the record sequence above. Budget: 4,096 draws in < 0.5 ms on one core.

### HUD, sprites, billboards, debug draw

- Fonts are text: `engine/hud/fonts/m5x7.glyphs`, one glyph per block: `glyph 0x41 advance 6` then 7 rows of `#` and `.`. `glyphs.rt` parses it (proved total; ragged rows are `RND010`) and rasterises an atlas texture at load. No binary fonts.
- `text.rt`: immediate mode in internal pixels: `Hud::text(x, y, s: &[u8], style: &TextStyle)`, `rect`, `bar(x, y, w, h, frac: u8, fg, bg)`, `image(x, y, tex, uv)`. `TextStyle { color, shadow: Option<u32>, scale: u8 }` comes from the preset's HUD typography.
- `sprites.rt`: `Sprite` (screen) and `Billboard { texture, uv, size: Vec2, color }` (camera-facing, world) components become `DRAW_QUADS`.
- `debug.rt`: `Debug::line(a, b, color)`, `aabb`, `cross(p, size)`, `axes(transform)` in both spaces, capped at `LINE_CAP` (one `RND011` warning on overflow), on when the debug flag is set (`--debug`, MCP `render_screenshot {debug}`).

### Screenshot request API

`render::screenshot`: `request(&mut self, id: u32)` marks the current frame; after `plat_gpu_submit`, the app calls `plat_gpu_readback(dst)` (0008: RGBA8 of the last post-processed frame at internal size), then `to_image(rgba, w, h, scale) -> Image` makes the window-size image by integer nearest upscale on the Rattle side (exactly what 0008's blit shows inside the letterbox), and `engine/pngenc` (0008) writes the PNG. A sidecar `<png>.json` records `{tick, camera, scale, hud_boxes: [{x, y, w, h, color}], draws, tris}` for review (0011). Headless runs, MCP `render_screenshot`, golden tests and capture (0014) all use this path, so a screenshot is the bytes the window shows.

### Audio

- `wav.rt`: ported from IndyWH/music-box-tracker `core/files/src/wav.rt` @a15e2fa (AGPL-3.0-or-later; keep the SPDX header, add a NOTICE line, mark it "Modified by Hopline Private Limited"). Keep its RIFF chunk walker (`find`, `part_named`, `format_at`, `is_known`) and contracts; change the output from 8-bit to `i16`. PCM, 1–2 channels, 8/16/24/32-bit, any rate → `Sound { rate: u32, channels: u8, frames: Vec<i16> }`. Raw `.wav` bytes come from the asset pack (0009 stores them undecoded).
- **Mixer.** music-box-tracker's mixer (`core/player/src/paula.rt`) emulates the Amiga Paula chip: four 8-bit voices fixed two per side, stepped by Amiga periods. That is the wrong model for game audio, so we **port its method, not its code**: an AnTT spec, per-function `ensures` against it, fractional stepping. `voices.rt`: `VOICE_CAP = 32`, `Voice { sound: SoundId, pos: u64 /* Q32.32 frames */, step: u32 /* Q16.16 */, gain_l: u16, gain_r: u16 /* Q1.15 */, looping: bool, priority: u8, generation: u16 }`, `VoiceId { index: u8, generation: u16 }`. `play(sound, Params) -> VoiceId` steals the lowest-priority, then oldest voice. `mixer.rt`: `mix(bank: &SoundBank, voices: &mut VoicePool, out: &mut [i16])`, stereo interleaved at 48 kHz, nearest-sample reads, `i32` accumulators, saturating clamp. Each voice's sample is multiplied by its Q1.15 gain and shifted right by 15 **before** it is accumulated, then the sum is scaled by the three bus volumes (`master`, `sfx`, `engine`, each Q1.15, set from the game's settings, 0013) and clamped. Proved: no overflow (32 × 32,767 fits `i32`), every read < `frames.len()`, finished one-shots freed, output a function of inputs only.
- **Per tick**: the app mixes exactly 800 frames (48,000 / 60) per fixed step, so audio is part of the deterministic replay.
- `synth.rt`: sound effects as text recipes (`*.sfx`, sfxr-like): `wave square|saw|noise|sine`, `freq 220 -> 80`, `attack 0.01`, `sustain 0.05`, `decay 0.3`, `vibrato 6 0.1`, `seed 3`, parsed with `engine/textio` (0005) and rendered at load with fixed-point oscillators and a seeded xorshift. Errors are `AUD0xx`.
- `engine_sound.rt`: `EngineSound { idle: SoundId, high: SoundId }` driven by `(rpm: Fx, throttle: Fx)`: two looping voices, `step` ∝ rpm, gains crossfaded by rpm and throttle. `pan(listener, pos) -> (u16, u16)`: constant-power pan from a 64-entry table, attenuation `1 / (1 + d / 8 m)`.
- **Output**: `plat_audio_push(samples)` each tick (0008); if `plat_audio_queued_frames() > 2,400` (three ticks) the push is skipped, so latency stays near 0008's two-tick target while the mix itself is unchanged. `capture.rt` writes a WAV header and the same samples to a file in headless runs.

## Verification

- **Proved**: `gpu_cmd` (validator meaning, the writer's typed invariants, then the byte-level writer theorem in C-81, capacities, generation retirement), the glyph parser, WAV parsing (inherited contracts), voice pool and mixer (overflow, bounds, determinism), synth (no overflow). `render` and `hud` prove memory safety; their float maths uses lanes / `MaybeNan` with no NaN goals.
- **Tests**: `bazel test //engine/gpu_cmd:tests //engine/render:tests //engine/hud:tests //engine/audio:tests`: writer → validator on seeded random scenes; one negative test per `Fault`; `m5x7.glyphs` parse; WAV fixtures (8/16/24-bit, mono/stereo); a fixed voice script mixed for 600 ticks matches a checked-in FNV-1a hash.
- **Golden image** (0008's text golden format, checked by a Bazel golden test like 0008's `demo/cube` so it does not wait for 0011; 0011's golden runner adopts the same file later; exact on lavapipe): `tests/golden/render/reference` (lit cube, textured quad, spot, fog, sky, palette + dither, HUD text, debug lines).
- **Benchmarks** (0012 harness): encode 4,096 draws < 0.5 ms; mix 32 voices × 800 frames < 0.1 ms.
- **Unproved**: nothing in these crates. The executor and shaders are 0008's unverified code.

## Non-goals

Shadow maps (blob shadows only), PBR, normal maps, GPU skinning, blending in the scene pass, MSAA, compressed textures, mipmaps, OGG/Opus, HRTF, reverb, streamed music, a Rattle shader language (a Later spike in 0013).

## Open questions

- Linear interpolation in the mixer: off for the crunchy retro sound, or on? Default off; revisit with the review skill.

## Issues

Milestones: Render command generation (gpu_cmd, camera, lights, HUD, screenshots) (M1 Engine core); Fixed-point audio (WAV, voice pool, mixer, synth, engine sound) (M1 Engine core).

| Key | Title | Size | Depends on |
|---|---|---|---|
| C-1 | Create engine/gpu_cmd: gpu_cmd v1 format constants, record types and Writer | L | A-RATTLE-BUILD |
| C-2 | Prove the gpu_cmd Writer's typed invariants (registry, handles, index ranges, capacities, stage order) | L | C-1 |
| C-3 | Check platform/gpu_cmd.h against engine/gpu_cmd constants | S | C-1, A-13 |
| C-4 | Add engine/render camera and view-projection | M | C-1, B-10, B-27 |
| C-5 | Add render resources: mesh, texture, material and palette uploads | M | C-1, B-33 |
| C-6 | Add lights, fog, sky and FRAME_UNIFORMS packing | M | C-4, B-27 |
| C-7 | Add retro pipeline parameters and the palette record | S | C-1 |
| C-8 | Add extract with tick interpolation | M | C-5, C-6 |
| C-9 | Encode the render list into a gpu_cmd frame with deterministic sort and culling | M | C-2, C-7, C-8 |
| C-10 | Add engine/hud: text glyph fonts, HUD widgets, sprites and billboards | M | C-5 |
| C-11 | Add debug draw lines in world and screen space | S | C-1 |
| C-12 | Add the screenshot request API with readback, upscale, PNG and sidecar | M | C-9, A-16, A-17, A-18 |
| C-13 | Add the render reference scene and its golden | S | C-12, C-10, C-11 |
| C-14 | Port the WAV reader from IndyWH/music-box-tracker to engine/audio | M | A-RATTLE-BUILD |
| C-15 | Add the 32-voice fixed-point voice pool and mixer with master, sfx and engine bus volumes | L | C-14 |
| C-16 | Add text sound-effect recipes rendered by a fixed-point synth | M | A-RATTLE-BUILD, B-12 |
| C-17 | Add the motorcycle engine sound model and stereo panning | M | C-15, B-5 |
| C-18 | Push mixed audio to the shim and write WAV for headless capture | S | C-15, A-11, B-21 |
| C-81 | Prove the byte-level theorem: every buffer the Writer produces passes `validate` | L | C-2, A-RATTLE-BUILD |
| C-82 | Add `BlobShadow`: the built-in disc mesh drawn with the screen-door flag | S | C-9, B-38, A-RATTLE-BUILD |
