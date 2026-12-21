# 0014: Showcase and Twitter/X launch

- Status: Accepted
- Owner: @2002Bishwajeet
- Epic: #56
- Depends on: 0005, 0007, 0008, 0010, 0011, 0012, 0013

## Summary

How mimesis is shown to the world: a Twitter/X thread with a 15–30 s gameplay clip of Gilt Coast (0013), benchmark charts against Godot, Bevy and raylib, and Unity if 0012's spike A-29 allows (0012), the number of unverified lines in the engine, a playable browser link, and a timelapse of an agent building a track over MCP from one sentence (0010). The only engineering here is the **capture tooling**: deterministic headless capture to Y4M + WAV, a text "shot list" that directs the camera over a replay, an encode script that calls an external ffmpeg, and a timelapse composer. Everything else is a human checklist.

## Motivation

The project is research; its value is the demonstration. Each launch asset maps to a pillar: the timelapse to agent-native, the charts to fast and tiny, the clip and golden-checked screenshots to not sloppy, the unverified-lines number and the replay-verified leaderboard to verified. Capturing from a deterministic replay means the clip is reproducible from the repo by anyone, which is itself a claim worth making. Rattle has no video encoder and writing H.264 is not worth it (docs/prior-art.md §4, "Video capture"), so we write Y4M and let ffmpeg, outside the engine, make the MP4.

## Design

### Capture tooling

- `tools/capture/src/{lib,y4m,shots,timelapse}.rt` (proved, ~700 lines).
- **Frames go to ffmpeg as raw RGB, at the game's resolution.** The capture writes each frame's 480×270 RGBA readback (0007 screenshot path, `plat_gpu_readback` of `post_color`, the exact pixels the game shows) to stdout with `--capture-rgb -`, and ffmpeg does the ×4 nearest upscale and the one colour conversion. Nothing large touches the disk: a 30 s clip is 1,800 × 518,400 B ≈ 0.93 GB of raw frames, which would fit, but at 1920×1080 it would be ≈ 14.9 GB, more than a free runner's 14 GB SSD, and capturing at 1080p would also make lavapipe shade 16× the pixels for no extra detail. Converting to 4:2:0 YCbCr *before* the upscale would also smear the palette's hard edges; ffmpeg converts after it, so each 4×4 block keeps one colour.
- `y4m.rt` (optional file output, `--capture-y4m <file|->`): ported from Bndrwe/bob `src/export.rt` `y4m()` @cdb2613 (MIT; keep the notice, NOTICE line, "Modified by Hopline Private Limited"). `Y4mWriter::begin(out: &mut File, w: u32, h: u32, fps_num: u32, fps_den: u32)` writes `YUV4MPEG2 W.. H.. F60:1 Ip A1:1 C444 XCOLORRANGE=FULL`; `frame(&mut self, rgba: &[u8]) -> Result<(), CaptureError>` with `requires { length rgba = w × h × 4 }`, writing `FRAME\n` + planes. RGB→YCbCr is BT.709 full range in integer arithmetic (proved no overflow), 4:4:4 so pixel art is not subsampled. It is for archiving a master or players without a raw-RGB path; the showcase pipeline uses `--capture-rgb`.
- Headless capture (flags defined in 0010), two passes over the same deterministic replay: audio first, without a GPU, then video streamed into ffmpeg:
  ```
  gilt_coast_headless headless games/gilt_coast --replay showcase/clip.replay --shots showcase/clip.shots \
      --no-render --capture-wav out/clip.wav --from 0 --to 1800
  gilt_coast headless games/gilt_coast --replay showcase/clip.replay --shots showcase/clip.shots \
      --capture-rgb - --from 0 --to 1800 | scripts/showcase/encode.sh - out/clip.wav out/clip.mp4
  ```
  Audio is the deterministic 800-frames-per-tick mix (0007 `capture.rt`); it doesn't depend on rendering, so the two passes agree. Diagnostics go to stderr, never into the frame stream.
- `shots.rt`: the shot list overrides only the *render* camera and HUD, never the simulation, so the replay's `state_hash` sequence is unchanged:
  ```
  # showcase/clip.shots: tick-based, applied in order
  at 0     camera chase player
  at 240   camera orbit player radius 6 height 1.6 speed 0.4
  at 420   camera fixed 1210 14 -330 look player             # lighthouse wide
  at 600   camera chase rival 3
  at 780   hud off
  at 900   slowmo 3 for 90                                    # 3 output frames per tick via extract alpha
  at 990   hud on
  at 1500  camera chase player
  ```
  Parser on `engine/textio` (0005), proved total; errors `CAP0xx`.

  | Command | Arguments | Effect |
  |---|---|---|
  | `camera chase <who>` | `player`, `rival <n>`, `entity <i:g>` | preset chase rig on that rider |
  | `camera orbit <who>` | `radius <m> height <m> speed <rad/s>` | circles the target |
  | `camera fixed <x> <y> <z>` | `look <who>` or `look <x> <y> <z>` | locked-off shot |
  | `cut` / `blend <ticks>` | after a camera command | hard cut (default) or linear blend in f32 |
  | `hud on|off` | | hides the HUD layer (overlay pass still runs for captions) |
  | `slowmo <n> for <ticks>` | `n` in 1..=8 | n output frames per simulation tick |
  | `caption "<text>" for <ticks>` | ≤ 48 ASCII chars | `m5x7` caption, bottom-left, preset text colour |
  | `end` | | stops the capture | `slowmo n` renders n frames per tick with `alpha = k/n` (0007 interpolation), so slow motion needs no new simulation.
- `scripts/showcase/encode.sh <frames|-> <clip.wav> <out.mp4>` runs `ffmpeg -y -f rawvideo -pix_fmt rgba -s 480x270 -r 60 -i - -i clip.wav -vf "scale=iw*4:ih*4:flags=neighbor,scale=out_color_matrix=bt709:out_range=tv,format=yuv420p" -color_primaries bt709 -color_trc bt709 -colorspace bt709 -color_range tv -c:v libx264 -preset slow -crf 14 -profile:v high -r 60 -c:a aac -b:a 192k -movflags +faststart -t 140 out.mp4` (the rawvideo input and the bt709 tags matter: untagged H.264 is shown as BT.601 by many players, which shifts the gold palette) and checks the result with `ffprobe` against X's limits (H.264 + AAC, ≤ 1920×1200, ≤ 140 s, ≤ 512 MB). ffmpeg is a documented external dependency of this script only, never of the engine.
- `timelapse.rt`: `mimesis timelapse <trace-dir> --out <out.rgb|-> --fps 6 [--caption]` reads the `NNNN-<tool>.png` files that `mimesis mcp --trace-screenshots` writes (0010), places each on a 480×270 canvas (screenshots are at the internal resolution) and writes raw RGBA frames like the capture (ffmpeg upscales; `encode.sh --fps 6 --no-audio`), and with `--caption` draws the tool name and call number in the `m5x7` font (0007 glyph bitmaps, blitted on the CPU into the 2D image), holding the last frame for 2 s.
- `.github/workflows/showcase.yml` (`workflow_dispatch`): builds `mimesis`, installs lavapipe and ffmpeg, runs the two capture passes and the encode, uploads `clip.mp4`, the SHA-256 of the raw frame stream (computed with `tee >(sha256sum)` on the pipe) and the per-60-tick hashes as artifacts. Free runner; see the capture budget below.

### Clip storyboard

30 s, 1,800 output frames.

The replay `showcase/clip.replay` is recorded by a human playing Lantern Point, then trimmed with `mimesis replay` so it starts at the grid. Beats:

1. 0–4 s: grid, countdown, gold dusk over the sea; chase camera.
2. 4–9 s: orbit around the player through the lamp row; headlights and sodium light on the road.
3. 9–13 s: wide locked-off shot of the lighthouse hairpin as the pack sweeps through.
4. 13–18 s: chase on a rival, the player pulls alongside, a kick in 3× slow motion, rival crashes.
5. 18–24 s: tunnel, oncoming traffic, a near miss.
6. 24–30 s: harbour straight, finish line, results screen with the verified time.

Capture budget: frames are rendered at 480×270 (129,600 pixels), so lavapipe on a 4-vCPU runner is expected to take tens of milliseconds per frame, not seconds; C-73 measures it and the whole two-pass capture plus encode must finish within 30 minutes of a 6 h job.

### Launch deliverables

| # | Deliverable | Source | Owner task |
|---|---|---|---|
| 1 | 15–30 s gameplay clip (1080p60 MP4) | capture tooling above, `showcase/clip.replay` + `clip.shots` | C-77 |
| 2 | Benchmark charts: binary size, startup, RSS, headless tick time vs N | `bench/chart.py` output and `summary.json` (0012) | C-79 |
| 3 | The "unverified lines" number: C shim + shaders + FFI block + `guard:` lines, vs total proved engine lines | `scripts/unverified-lines.sh --json` field `native_total` (0008) | C-79 |
| 4 | Playable browser link | GitHub Pages build (0013 C-65) | C-80 |
| 5 | Agent-builds-a-track timelapse (≤ 45 s) | the 0010 eval run with `--trace-screenshots`, then `mimesis timelapse` | C-78 |
| 6 | Screenshot set (4 stills) | golden checkpoints (0011) at ×4 scale | C-77 |
| 7 | README landing section | below | C-75 |

### Thread outline

A draft; the final copy is written in C-79.

1. Clip. "A 3D combat motorcycle racer whose engine is machine-checked down to the binary, in under 2 MB. An AI agent built its newest track from one sentence." (Numbers filled from the bench report, not from memory.)
2. What mimesis is: an agent-native 3D engine in Rattle; MCP server + CLI as the editor; research, not a product.
3. Verified: "N lines of unverified code (a C shim over SDL3 and the shaders); everything else is proved free of undefined behaviour." Chart: unverified lines per engine, with method link.
4. Fast and tiny: binary size, startup and RSS chart vs Godot, Bevy and raylib (Unity only if measured) for the same small game (0012), with the methodology link and caveats.
5. Agent-native: the timelapse. "One sentence in, a validated track out, scored by our eval."
6. Deterministic: the leaderboard re-simulates every submitted replay on a free GitHub Action; the same replay hash on Intel, AMD and wasm.
7. Not sloppy: style presets, golden images on lavapipe, and a review skill; the four stills.
8. Play it in the browser + repo link + "built with Claude Code; here is the plugin".

Rules: every number is produced by a script in the repo and linked; no claim about another engine that 0012 did not measure; no use of other games' names in the copy.

### README landing section

Added to `README.md` above "Status": a 6–8 s looping clip (MP4 in a GitHub-hosted asset, GIF fallback made by `scripts/showcase/gif.sh`), three numbers (binary size, unverified lines, agent eval score) each linking to its source, "Play in your browser" and "Build a track with your Claude Code" (the plugin install lines from 0010), and a link to the thread.

### Demo-day checklist

`docs/showcase/demo-day.md`, one checkbox per line, each with an owner login:

- **T−7 days**: freeze the release tag; rerun the gate, `mimesis bench --suite racer` and the agent eval on it; regenerate the charts from that run only.
- **T−5**: the human name and trademark check for "Gilt Coast" is done (C-79); README and game title use the final name.
- **T−3**: capture the final clip, stills and timelapse from the tag; publish the release with `SHA256SUMS` and the toolchain hash it was built with.
- **T−2**: deploy the browser build; test in Firefox and Chrome on Linux, macOS and Windows; seed the leaderboard with three verified runs.
- **T−1**: dry-run the thread in drafts; check every link, alt text and number against the bench JSON; prepare answers for "is it really proved?" (link the verdict and the axiom list).
- **T**: post, pin, and watch issues and the leaderboard workflow for abuse (rate limit, `rejected` label).
- **T+1**: follow-up post with the eval details and how to reproduce the clip from the repo.

## Verification

- `tools/capture`: proved memory safety and overflow freedom of the YCbCr conversion; `bazel test //tools/capture:tests` checks a 4×2 Y4M (BT.709 full range, 4:4:4) against a hand-computed fixture, the raw stream length (`frames × 480 × 270 × 4`), the shot-list parser's error cases, and that capturing `tests/golden/racer/race1.replay` with and without a shot list gives the same `state_hash` sequence.
- `scripts/showcase/encode.sh` is checked in CI only when ffmpeg is present (skipped otherwise, never required by the gate).
- Human deliverables are checked by the demo-day checklist.

## Non-goals

An in-engine H.264/MP4 encoder, livestreaming, paid promotion, a trailer with external editing beyond ffmpeg concatenation, press kits for stores.

## Open questions

- Post on a weekday morning US time or align with a Rattle community event? Owner decides.

## Issues

Milestones: Showcase and Twitter/X launch (M3 Launch).

| Key | Title | Size | Depends on |
|---|---|---|---|
| C-71 | Add headless video capture: raw RGBA frames to stdout at 480×270, and the 4:4:4 Y4M writer ported from Bndrwe/bob | M | C-22, C-18 |
| C-72 | Add the shot list camera director | M | C-71, C-51 |
| C-73 | Add the ffmpeg encode script (rawvideo in, ×4 nearest, bt709 tags) and the showcase capture workflow | S | C-71 |
| C-74 | Add the timelapse composer | M | C-29, C-71, C-10, B-34 |
| C-75 | Write the README landing section (not ready) | S | A-33, A-20, C-65, C-34 |
| C-76 | Write the demo-day checklist | S | none |
| C-77 | Record the gameplay clip and stills (not ready) | S | C-72, C-73, C-58 |
| C-78 | Record the agent-builds-a-track timelapse (not ready) | S | C-74, C-35 |
| C-79 | Write the thread copy, pick the charts and check the game name (not ready) | S | A-33, A-20, C-77 |
| C-80 | Launch day (not ready) | S | C-75, C-76, C-77, C-78, C-79, C-65 |
