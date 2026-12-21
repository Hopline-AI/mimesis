# 0011: Quality guardrails: style presets, golden images, review skill, art direction

- Status: Accepted
- Owner: @Kranium2002
- Epic: #52
- Depends on: 0005, 0007, 0008, 0009, 0010

## Summary

Pillar 3, "not sloppy", made mechanical. A **style preset** is a text file that fixes the palette, lighting rig, fog, camera framing, HUD typography, retro parameters and asset budgets; the engine reads it, so agents tune a game inside a designed look instead of inventing one. The default preset is **dusk gold coastal night** (`presets/dusk_gold.preset`; `dusk_gold` is the identifier track files use, 0009), matching the Rembrandt-themed brand. **Golden-image tests** compare headless frames byte for byte on a pinned lavapipe, in 0008's text golden format. `mimesis review` computes objective style metrics from screenshots, and the **`mimesis-review` skill** wraps them in an agent critique against the preset. An art-direction document and asset style rules complete the set for the flagship racer (0013).

## Motivation

Agent-made games usually look vibe-coded: random colours, default lighting, unreadable UI. Humans fix that with an art director; we fix it with constraints the engine enforces (palette quantisation in post means a game *cannot* show an off-palette pixel), regression tests that catch visual drift exactly, and a review loop that names concrete faults with stable codes. Everything is text and headless, so it serves pillar 1 too.

## Design

### Preset file format

`presets/<ident>.preset`, UTF-8, line-oriented, read with `engine/textio` (0005). `# comment`; `[section]`; `key value...`. Unknown keys are errors (`STY001`, with the closest known key as the fix). Colours are `#rrggbb` or a palette index `p<n>`. Lengths in metres, angles in degrees, all parsed to fixed point.

```
mimesis-preset 1
name "dusk gold coastal night"

[palette]                       # at most 256 entries, order = index
color #0b0d17 ink-night
color #141a2e deep-navy
...

[retro]
internal 480 270
dither bayer4 96                # strength 0..255, 0007 POST
upscale integer
letterbox p0

[lighting]
sun dir -0.35 0.25 -0.90 color #d9a536 intensity 0.55     # low gold key from the west
ambient #1e2742 0.65
headlight color #fae3a0 range 38 inner 14 outer 26
lamp color #ee8f45 range 14 inner 35 outer 60              # sodium street lamps

[fog]
color #2b3657 start 60 end 220

[sky]
gradient #0b0d17 #3d4a6e #b8801f                           # zenith, mid, horizon glow

[camera]
chase distance 5.2 height 1.9 look_ahead 7 fov 62 lag 0.12
horizon 0.38                                               # horizon row as a share of height

[hud]
font m5x7 scale 2
text #f4efe2 shadow #0b0d17
accent p19 warn p31
margin 8

[assets]
tris vehicle 600 prop 150 track_per_100m 2000 visible 60000
texture vehicle 128 prop 64 atlas 256
alpha cutout-only

[review]
gold_share 0.03 0.18
dark_share 0.45 0.80
highlight_share 0.005 0.06
hud_contrast 4.5
edge_density 0.04 0.22
```

`engine/preset/src/{lib,parse,model}.rt` (proved total parser over `&[u8]` on `textio`, ~600 lines) yields `Preset { palette: Vec<u32>, retro: RetroParams, lighting: LightRig, fog: Fog, sky: Sky, camera: CameraRig, hud: HudStyle, assets: AssetRules, review: ReviewBands }`. `engine/preset` owns the *meaning*; `render` (0007) and the game consume the structs. `RetroParams`, `Fog` and `Sky` are 0007's types (`engine/preset` depends on `render` for them); the preset's lighting, fog and sky fill a scene's components only when the scene has none of its own (0007). Presets hot-reload with scenes (0005); `mimesis run --preset <name>` and MCP `render_screenshot {preset}` override the game's default.

### The default palette (32 colours)

| Ramp | Indices | Colours |
|---|---|---|
| Night | 0–5 | `#0b0d17` `#141a2e` `#1e2742` `#2b3657` `#3d4a6e` `#56628a` |
| Sea | 6–9 | `#0f2a33` `#164552` `#22606b` `#3a7f80` |
| Umber (Rembrandt browns) | 10–15 | `#1c130e` `#2e1f15` `#4a3121` `#6b4a2e` `#8c6a43` `#a88a5c` |
| Gold | 16–21 | `#5e3b12` `#8a5a17` `#b8801f` `#d9a536` `#f0c75e` `#fae3a0` |
| Warm | 22–25 | `#7a2a17` `#a8401c` `#d2642a` `#ee8f45` |
| Neutral | 26–30 | `#3a3a40` `#55555c` `#8a8a90` `#c9c3b4` `#f4efe2` |
| Signal | 31 | `#c23b3b` |

A second preset, `presets/test_neutral.preset` (16 greys, no fog, no dither), keeps engine golden tests independent of art changes.

### Golden-image tests

- A case is `tests/golden/<suite>/<name>.case` plus `<name>.golden`:
  ```
  game games/gilt_coast
  replay tests/golden/racer/start.replay
  tick 240
  camera game
  preset dusk_gold
  scale 1
  ```
  The `.golden` file is 0008's text format: `size W H`, `fnv1a64 0x…` of the RGBA bytes, `driver …` from `plat_gpu_driver_info`. No PNGs are committed (text-first, 0001); reference PNGs are CI artifacts of `main` and are also published to `gh-pages/goldens/` so humans and agents can look at them.
- `mimesis golden check [<case>...]` renders each case through the 0007 screenshot path and compares the hash. On mismatch it writes `<name>.actual.png`, fetches nothing, and emits `STY010 {fnv_expected, fnv_actual}`; if a reference PNG is available locally (`--reference <dir>`, e.g. a downloaded CI artifact) it also writes `<name>.diff.png` (differing pixels in palette red over a darkened copy) with `pixels`, `max_delta` and `bbox`. `mimesis golden update <case>` rewrites the `.golden` file. 0008's `bazel run <target>.regen` targets call the same code.
- **Exact on lavapipe.** CI sources 0008's `scripts/headless-env.sh` (lavapipe ICD, offscreen SDL, dummy audio) with Mesa installed from the Ubuntu snapshot pinned in `scripts/mesa-snapshot.txt` (0003's `scripts/install-mesa.sh`, `apt-get install --snapshot <id>` from snapshot.ubuntu.com). An apt version pin can't hold, because `noble-updates` lists only the newest Mesa, and lavapipe output does move between Mesa versions (Mesa's own CI updates lavapipe trace checksums after compiler changes, e.g. mesa!29710). Bumping the snapshot ID is an owner PR that regenerates every golden in the same change. If the `driver` line differs (another Mesa, a real GPU), the case fails with `STY011` ("lavapipe changed; regenerate in an owner PR"); with `--tolerant` and a reference PNG it instead passes when ≤ 0.1 % of pixels differ by ≤ 2/255, for local work on real GPUs.
- Bazel: `//tests/golden:golden_test` (an `sh_test` over `scripts/golden.sh`), tagged `golden`, run by `scripts/gate.sh` when a Vulkan ICD is present.
- **Protection.** Adding a new golden is fine in any PR. Changing an existing `.golden` is an owner-PR change: add `tests/golden/**/*.golden` to `diff_guard.protected` in `.harness/config.toml` with a carve-out for new files (owner issue C-41). The PR links the old and new reference PNGs.

### `mimesis review`: objective metrics

`tools/review/src/{lib,metrics,assets}.rt`, `mimesis review <png>... --preset <name> [--json]`. Screenshots carry the 0007 sidecar `<png>.json` (`tick, camera, scale, hud_boxes, draws, tris`), which review reads when present.

| Metric | Definition | Code if outside band |
|---|---|---|
| `palette_conformance` | share of pixels exactly in the palette; must be 1.0 | `STY020` |
| `gold_share` | share in the gold ramp | `STY021` (too gaudy / too flat) |
| `dark_share` | share with luma < 0.2 | `STY022` |
| `highlight_share` | share with luma > 0.8 (chiaroscuro needs a few bright accents) | `STY023` |
| `hud_contrast` | WCAG contrast of each HUD box's text colour against the median background under it | `STY024` |
| `edge_density` | share of pixels with a palette change to the right or below (busy vs empty frames) | `STY025` |
| `horizon_row` | row with the largest mean sky→ground luma step, vs `[camera] horizon` ± 0.06 | `STY026` |

PNGs are decoded with 0009's decoder. Results are deterministic JSON with 0010-wrapped diagnostics. `--assets <dir>` runs the asset lint below instead.

### The `mimesis-review` skill

`tools/claude-plugin/skills/mimesis-review/SKILL.md` (shipped by the plugin, 0010). Procedure: (1) take screenshots through MCP at the game's review checkpoints (`games/<g>/review.toml`: e.g. race start, mid-lap at a lamp row, a melee hit, a crash, the results screen); (2) run `mimesis review --json` on them; (3) read the preset and `docs/art/<game>.md`; (4) critique each image against a fixed rubric (palette discipline, value structure and focal point, silhouette readability at 480×270, HUD legibility and hierarchy, consistency with the reference shots, originality: nothing that imitates an existing game's look or branding); (5) output a JSON report `{verdict: pass|fail, metrics, findings: [{image, code?, severity, what, why, fix}]}`. The skill must not call a game done while any metric is out of band or any finding is `error`. `references/rubric.md` holds the rubric with good/bad examples.

### Art direction for the racer

`docs/art/gilt_coast.md` (owner-written; agents read it, never edit it): mood (the last minutes of dusk into night on a coastal road; one warm low key light, deep cool shadows, sodium lamps and headlights as the only other light, the sea a dark teal band with a gold glint), shape language (chunky low-poly, readable silhouettes, no thin detail below 2 internal pixels), colour scripting per track section, camera and motion rules (speed shown by lamp-post rhythm and fog, not motion blur), HUD layout sketch, a "never" list (no chrome text, no lens flares, no neon cyberpunk, no imitation of any existing racing franchise), and the review checkpoints with reference screenshots once they exist.

### Asset style rules

`docs/art/asset-rules.md`, enforced by the asset lint (`tools/review/src/assets.rt`, run by `mimesis import` and `mimesis review --assets`):

- Units metres, +Y up, −Z forward, origin at ground centre. Bike + rider 1.9–2.3 m long.
- Triangle budgets per category from the asset's path (`games/<g>/assets/meshes/{vehicles,props,track}/`), from `[assets] tris`: `STY030`.
- Textures power-of-two, ≤ the category limit, every texel's RGB exactly in the palette, alpha only 0 or 255: `STY031`, `STY032`, `STY033`.
- Flat shading by default (split normals); smooth only on named groups `smooth_*`.
- Original work only: every asset has a `<file>.source` text line (author, tool, date, "original"); missing or unknown provenance is `STY034`.

## Verification

- `engine/preset`: proved total parser; `bazel test //engine/preset:tests` parses both shipped presets and a negative case per diagnostic.
- Golden runner: tests with synthetic frames (equal, one pixel off, size mismatch, driver mismatch); then the 0007 reference scene is the first real golden.
- `mimesis review`: metric unit tests on synthetic images with known answers; a checked-in `tests/review/expected.json` for the reference scene.
- Asset lint: fixtures that break each rule.
- The skill is checked by the agent eval (0010), which scores screenshots with `mimesis review`.

## Non-goals

Perceptual or learned image metrics, automatic "beautification", per-platform goldens for real GPUs, a colour-grading pipeline, user-facing settings menus for graphics.

## Open questions

- Is exactness stable across lavapipe thread counts? 0008 (A-17) measures it; if not, `headless-env.sh` pins `LP_NUM_THREADS=1`.
- Should text goldens also be generated for the browser host (0008 web)? Not exact across browsers; probably tolerant mode only.

## Issues

Milestones: Quality guardrails (presets, golden images, review) (M2 Playable racer).

| Key | Title | Size | Depends on |
|---|---|---|---|
| C-36 | Create engine/preset: the style preset parser | M | A-RATTLE-BUILD, B-5, B-12 |
| C-37 | Add the dusk gold coastal night preset and the test-neutral preset | S | C-36 |
| C-38 | Apply presets to render, HUD and camera | M | C-37, C-9, C-10, C-12 |
| C-39 | Build the golden-image runner: mimesis golden check and update | M | C-12, C-21 |
| C-40 | Run golden tests in CI on lavapipe from the pinned Ubuntu snapshot | S | C-39, A-17, A-3 |
| C-41 | Protect existing golden images in the harness config (not ready) | S | C-40 |
| C-42 | Implement mimesis review style metrics | M | C-36, C-21, B-34 |
| C-43 | Write the mimesis-review skill | S | C-42, C-33 |
| C-44 | Write the Gilt Coast art-direction document (not ready) | S | C-37 |
| C-45 | Add asset style rules and the asset lint | M | C-42, B-37 |
