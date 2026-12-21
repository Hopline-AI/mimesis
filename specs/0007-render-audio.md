# 0007: Render command generation and audio mixing

- Status: Draft
- Owner: @Khushiyant
- Epic: #TBD
- Depends on: 0002, 0004, 0005, 0008, 0009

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

**Handles** are `u32 = generation << 12 | slot`, `slot` in `1..=4095`, `0` = none, the same encoding as 0008's resource table. **Rattle allocates them** (`Registry`), each kind has its own slot space, and destroying a resource bumps its generation, so a stale handle never matches. Capacities (`format.rt`): `MESH_CAP 1024`, `TEXTURE_CAP 256`, `MATERIAL_CAP 256`, `DRAW_CAP 4096` per frame, `QUAD_CAP 8192`, `LINE_CAP 8192`, `SPOT_CAP 4`, `UPLOAD_CAP 8 MiB` of upload payload per frame.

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

**Vertex** (28 B, 0008's layout): `pos f32×3 @0`, `uv f32×2 @12`, `normal snorm8×4 @20` (w ignored), `color unorm8×4 @24`.

**`FRAME_UNIFORMS`** (std140-compatible words): 0–15 `view_proj`; 16–31 `inv_view_proj` (for the sky); 32–35 `camera_pos.xyz, time_s`; 36–39 `ambient.rgb, 0`; 40–43 `sun_dir.xyz` (unit, towards the light)`, 0`; 44–47 `sun_color.rgb, 0`; 48–51 `fog_color.rgb, fog_on (0|1)`; 52–55 `fog_start, fog_end, 0, 0`; 56–59 `spot_count (u32), 0, 0, 0`; 60–107 four spots of 12 words: `pos.xyz, range, dir.xyz, cos_outer, color.rgb, cos_inner`; 108–111 zero.

**Order** (anything else is rejected): header; any resource records (`0x01`–`0x05`); exactly one `FRAME_UNIFORMS`; `PASS_BEGIN 0`; at most one `DRAW_SKY` first, then `DRAW_MESH`, `DRAW_QUADS space 0`, `DRAW_LINES space 0`; `PASS_BEGIN 1`; `DRAW_QUADS space 1`, `DRAW_LINES space 1`; exactly one `POST`; `END`.

**Shading rules** that 0008's shaders implement, so a golden image means the same thing everywhere. Per pixel: `c = base × texel × (vertex colour if flag) × tint`. Lit: `c × (ambient + sun_color × max(0, n·sun_dir) + Σ spot)`, where a spot gives `color × smoothstep(cos_outer, cos_inner, dot(−L, dir)) × max(0, n·L) × clamp(1 − d/range, 0, 1)²`. Unlit skips lighting. Then `+ emissive.rgb × emissive.a`, then fog `mix(lit, fog_color, clamp((d − fog_start)/(fog_end − fog_start), 0, 1))` with `d` the eye distance. Cutout discards α < 0.5. The screen-door flag discards pixels where `bayer4[x & 3][y & 3] / 16 > 0.5`. The scene pass never blends; the overlay pass blends by alpha. `POST` follows 0008: `c + (bayer4[x & 3][y & 3] / 16 − 0.5) × dither / 255`, then the nearest palette colour by squared RGB distance (ties: lowest index), then 0008's integer nearest upscale.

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
    ensures { validate buf.new prior ≡ Ok result }
```

The headline theorem: **every byte string the `Writer` produces passes `validate`**. That covers handle validity (no draw or material names a destroyed or never-created resource), in-bounds index buffers (every index < `vertex_count`, `first_index + index_count ≤ index_count` of the mesh), capacities, sizes and order. Each method returns `Err` instead of writing when a check fails, so callers need no proofs of their own. Floats are written with `to_bits` and carry no obligations. 0008's C validator re-checks buffers as defence in depth; `scripts/check-gpu-cmd-header.sh` keeps `platform/gpu_cmd.h` in step with `format.rt`.

### Camera, resources, lights, fog

- `camera.rt`: `Camera { pos: Vec3f, target: Vec3f, up: Vec3f, fov_y: f32 /* rad */, near: f32, far: f32 }`, `view_proj(c, aspect) -> Mat4` (right-handed, Vulkan depth 0..1, `Mat4::look_at` and `Mat4::perspective_zo` from 0004). Camera *rigs* (chase, orbit) are fixed-point systems in the game; render only reads the active `Camera`.
- `resources.rt`: `Resources` holds the `Registry`, a bounding sphere per mesh for culling, and a queue of pending uploads. `upload_mesh(&MeshData) -> Result<MeshId, Fault>` and `upload_texture(&TextureData)` take 0009's plain-data types; `set_material(&MaterialDesc)`, `set_palette(&[u32])`. Uploads drain into the next frame, oldest first, up to `UPLOAD_CAP`; a larger mesh is rejected with `RND002`.
- `lights.rt`: `DirLight { dir, color }`, `Ambient { color }`, `SpotLight { offset: Vec3, dir: Vec3, color: u32, range: Fx, inner_deg: u8, outer_deg: u8 }` (a headlight is a `SpotLight` on the bike entity), `Fog { color, start: Fx, end: Fx }`, `Sky { zenith, mid, horizon }`. One of each singleton per scene (`RND001` otherwise). If more than four spots are live, the four nearest the camera win, ties by entity index. These are schema components (0009) so scenes and MCP can set them.

### Retro pipeline parameters

`retro.rt`: `RetroParams { internal_w: u16, internal_h: u16, palette: Vec<u32>, dither: u8, quantise: bool }`, from the style preset (0011). Defaults: 480×270 (×4 = 1920×1080), dither 96, quantise on. `internal_*` goes to `plat_gpu_set_internal_size` when it changes; the palette is sent as `PALETTE_SET` once and after a preset reload.

### Extract and encode

`extract.rt`: `extract(w: &World, interp: &Interp, alpha: Fx, out: &mut RenderList)` walks, in ascending entity index, `Transform` + `MeshRenderer { mesh, material, tint }`, `Sprite`, `Billboard`, the lights, `Fog`, `Sky` and the active `Camera`, converts `Fx` → `f32` with 0004's conversion, and interpolates between the previous and current tick with `alpha`. `Interp` holds last tick's world matrices by entity index; `snapshot_tick(w, interp)` runs after each fixed step. Extract never writes to the world.

`encode.rt`: `encode(list, res, retro, hud, w: &mut Writer)` frustum-culls by bounding sphere (0004 lanes culling), sorts with the stable key `pipeline << 56 | material.slot << 40 | mesh.slot << 24 | entity.index`, and writes the record sequence above. Budget: 4,096 draws in < 0.5 ms on one core.

### HUD, sprites, billboards, debug draw

- Fonts are text: `engine/hud/fonts/m5x7.glyphs`, one glyph per block: `glyph 0x41 advance 6` then 7 rows of `#` and `.`. `glyphs.rt` parses it (proved total; ragged rows are `RND010`) and rasterises an atlas texture at load. No binary fonts.
- `text.rt`: immediate mode in internal pixels: `Hud::text(x, y, s: &[u8], style: &TextStyle)`, `rect`, `bar(x, y, w, h, frac: u8, fg, bg)`, `image(x, y, tex, uv)`. `TextStyle { color, shadow: Option<u32>, scale: u8 }` comes from the preset's HUD typography.
- `sprites.rt`: `Sprite` (screen) and `Billboard { texture, uv, size: Vec2, color }` (camera-facing, world) components become `DRAW_QUADS`.
- `debug.rt`: `Debug::line(a, b, color)`, `aabb`, `cross(p, size)`, `axes(transform)` in both spaces, capped at `LINE_CAP` (one `RND011` warning on overflow), on when the debug flag is set (`--debug`, MCP `render_screenshot {debug}`).

### Screenshot request API

`render::screenshot`: `request(&mut self, id: u32)` marks the current frame; after `plat_gpu_submit`, the app calls `plat_gpu_readback(dst)` (0008: RGBA8 of the last post-processed frame at internal size), then `to_image(rgba, w, h, scale) -> Image` makes the window-size image by integer nearest upscale on the Rattle side (exactly what 0008's blit shows inside the letterbox), and `engine/pngenc` (0008) writes the PNG. A sidecar `<png>.json` records `{tick, camera, scale, hud_boxes: [{x, y, w, h, color}], draws, tris}` for review (0011). Headless runs, MCP `render_screenshot`, golden tests and capture (0014) all use this path, so a screenshot is the bytes the window shows.

### Audio

- `wav.rt`: ported from IndyWH/music-box-tracker `core/files/src/wav.rt` @a15e2fa (AGPL-3.0-or-later; keep the SPDX header, add a NOTICE line, mark it "Modified by the mimesis contributors"). Keep its RIFF chunk walker (`find`, `part_named`, `format_at`, `is_known`) and contracts; change the output from 8-bit to `i16`. PCM, 1–2 channels, 8/16/24/32-bit, any rate → `Sound { rate: u32, channels: u8, frames: Vec<i16> }`. Raw `.wav` bytes come from the asset pack (0009 stores them undecoded).
- **Mixer.** music-box-tracker's mixer (`core/player/src/paula.rt`) emulates the Amiga Paula chip: four 8-bit voices fixed two per side, stepped by Amiga periods. That is the wrong model for game audio, so we **port its method, not its code**: an AnTT spec, per-function `ensures` against it, fractional stepping. `voices.rt`: `VOICE_CAP = 32`, `Voice { sound: SoundId, pos: u64 /* Q32.32 frames */, step: u32 /* Q16.16 */, gain_l: u16, gain_r: u16 /* Q1.15 */, looping: bool, priority: u8, generation: u16 }`, `VoiceId { index: u8, generation: u16 }`. `play(sound, Params) -> VoiceId` steals the lowest-priority, then oldest voice. `mixer.rt`: `mix(bank: &SoundBank, voices: &mut VoicePool, out: &mut [i16])`, stereo interleaved at 48 kHz, nearest-sample reads, `i32` accumulators, saturating clamp. Proved: no overflow (32 × 32,767 fits `i32`), every read < `frames.len()`, finished one-shots freed, output a function of inputs only.
- **Per tick**: the app mixes exactly 800 frames (48,000 / 60) per fixed step, so audio is part of the deterministic replay.
- `synth.rt`: sound effects as text recipes (`*.sfx`, sfxr-like): `wave square|saw|noise|sine`, `freq 220 -> 80`, `attack 0.01`, `sustain 0.05`, `decay 0.3`, `vibrato 6 0.1`, `seed 3`, parsed with `engine/textio` (0005) and rendered at load with fixed-point oscillators and a seeded xorshift. Errors are `AUD0xx`.
- `engine_sound.rt`: `EngineSound { idle: SoundId, high: SoundId }` driven by `(rpm: Fx, throttle: Fx)`: two looping voices, `step` ∝ rpm, gains crossfaded by rpm and throttle. `pan(listener, pos) -> (u16, u16)`: constant-power pan from a 64-entry table, attenuation `1 / (1 + d / 8 m)`.
- **Output**: `plat_audio_push(samples)` each tick (0008); if `plat_audio_queued_frames() > 2,400` (three ticks) the push is skipped, so latency stays near 0008's two-tick target while the mix itself is unchanged. `capture.rt` writes a WAV header and the same samples to a file in headless runs.

## Verification

- **Proved**: `gpu_cmd` (validator meaning, the writer theorem, capacities), the glyph parser, WAV parsing (inherited contracts), voice pool and mixer (overflow, bounds, determinism), synth (no overflow). `render` and `hud` prove memory safety; their float maths uses lanes / `MaybeNan` with no NaN goals.
- **Tests**: `bazel test //engine/gpu_cmd:tests //engine/render:tests //engine/hud:tests //engine/audio:tests`: writer → validator on seeded random scenes; one negative test per `Fault`; `m5x7.glyphs` parse; WAV fixtures (8/16/24-bit, mono/stereo); a fixed voice script mixed for 600 ticks matches a checked-in FNV-1a hash.
- **Golden image** (0011 format, exact on lavapipe): `tests/golden/render/reference` (lit cube, textured quad, spot, fog, sky, palette + dither, HUD text, debug lines).
- **Benchmarks** (0012 harness): encode 4,096 draws < 0.5 ms; mix 32 voices × 800 frames < 0.1 ms.
- **Unproved**: nothing in these crates. The executor and shaders are 0008's unverified code.

## Non-goals

Shadows, PBR, normal maps, GPU skinning, blending in the scene pass, MSAA, compressed textures, mipmaps, OGG/Opus, HRTF, reverb, streamed music, a Rattle shader language (a Later spike in 0013).

## Open questions

- 0008's current draft has its own command table, C-allocated handles and per-vertex lighting. This spec moves resource uploads into the buffer, Rattle-side handle allocation and per-pixel spots (needed for headlights). The two drafts must be merged before either is Accepted; this spec is the owner of the format.
- Linear interpolation in the mixer: off for the crunchy retro sound, or on? Default off; revisit with the review skill.

## Issues

Render (M1): C-1 `gpu_cmd` format + writer (L) · C-2 validator + writer theorem (L) · C-3 header consistency check (S) · C-4 camera (M) · C-5 resources and uploads (M) · C-6 lights, fog, sky, uniforms (M) · C-7 retro params + palette (S) · C-8 extract (M) · C-9 encode (M) · C-10 HUD, sprites, billboards (M) · C-11 debug draw (S) · C-12 screenshot API (M) · C-13 reference golden (S).

Audio (M1): C-14 WAV port (M) · C-15 voice pool + mixer (L) · C-16 sfx synth (M) · C-17 engine sound + pan (M) · C-18 shim push + WAV capture (S).
