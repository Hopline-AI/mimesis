# 0008: Platform layer and GPU backend

- Status: Accepted
- Owner: @Khushiyant
- Epic: #4, #5
- Depends on: 0002, 0003, 0007

## Summary

The only unverified code in mimesis: `platform/`, a small C layer over SDL3 that opens a window, turns keyboard and gamepad input into fixed-size event records, pushes audio, and executes one plain-data render command buffer per frame through SDL_GPU (Vulkan) with GLSL shaders compiled to SPIR-V. The proved Rattle side reaches it through `platform/shim.h`, a callback-free C ABI of scalars and slices, declared in `engine/platform_ffi`. The retro look (low internal resolution, palette quantize, ordered dither, nearest integer upscale) is a fixed post-process pass. A headless mode renders offscreen on lavapipe and returns pixels that Rattle encodes to PNG, so CI and agents get screenshots and golden images without a GPU. A browser host implementing the same imports with WebGPU, WebAudio and keyboard events follows at M3.

## Motivation

Rattle has no GPU, window or audio bindings, and a callback into Rattle forces `proved = False` (docs/rattle-for-engines.md §3). Pillar order says agents first: every frame must be renderable headless and inspectable as a PNG. "Fast and tiny" wants little C and a small binary; "verified" wants the unverified surface small, measured and fenced off. One narrow ABI gives all of that, and lets a wasm build swap the C for JS without touching engine code.

## Design

### Layout

```
platform/
  shim.h              the whole ABI (functions, flags, event and key codes, error codes)
  gpu_cmd.h           the render command buffer format (below)
  shim_sdl3.c         window, events, time, fullscreen, audio (SDL3)
  gpu_sdl.c           SDL_GPU device, resource table, command execution, post-process, readback
  gpu_cmd_validate.c  pure C validator/decoder for gpu_cmd buffers (no SDL), also used by tests
  shim_null.c         every plat_* returns PLAT_E_STATE or 0; for link tests
  shaders/*.vert|*.frag + BUILD.bazel   GLSL 450 → SPIR-V → embedded C arrays
  tests/              cc_test files
  web/                browser host (M3)
engine/platform_types/   proved, no FFI: Key, Event, decoding, error codes, constants
engine/platform_ffi/     the extern "C" block and thin wrappers; no logic worth testing
engine/gpu_cmd/          (owned by 0007) proved writer and validator for the command buffer format
engine/pngenc/           proved PNG encoder for screenshots
```

### Build and dependencies

- SDL **3.4.22**, pinned by tarball sha256 `60311d7eb782ba4db8dcf29c01c25e04071973a464a31dd96016dcdbe3ec9427` in `scripts/fetch-sdl3.sh`. If `pkg-config --modversion sdl3` reports ≥ 3.4.0 it symlinks `third_party/sdl3/prefix` to the system prefix; otherwise it builds the tarball with CMake/Ninja (`-DSDL_SHARED=ON -DSDL_STATIC=OFF -DSDL_TESTS=OFF`) into `~/.cache/mimesis/sdl3-3.4.22` (inside the CI cache from 0003) and symlinks that. `third_party/sdl3/prefix` is git-ignored.
- `MODULE.bazel`: `new_local_repository(name = "sdl3", path = "third_party/sdl3/prefix", build_file = "//platform:sdl3.BUILD")` via `use_repo_rule("@bazel_tools//tools/build_defs/repo:local.bzl", "new_local_repository")`. `sdl3.BUILD` exposes `cc_library(name = "sdl3", hdrs = glob(["include/SDL3/*.h"]), includes = ["include"], srcs = ["lib/libSDL3.so.0"])`, adjusting `lib` vs `lib64` to what the prefix has.
- C rules load from `@rules_cc//cc:defs.bzl` (Bazel 9 has no native cc rules). C11, `-Wall -Wextra -Werror -fno-strict-aliasing`.
- `scripts/ci-packages.txt` gains `cmake ninja-build pkg-config libx11-dev libxext-dev libxrandr-dev libxcursor-dev libxi-dev libxss-dev libxkbcommon-dev libwayland-dev wayland-protocols libdecor-0-dev libasound2-dev libpulse-dev libpipewire-0.3-dev libudev-dev libvulkan-dev glslang-tools spirv-tools`. Mesa's lavapipe ICD (`mesa-vulkan-drivers`) is not in this list: 0003's `scripts/install-mesa.sh` installs it from the pinned Ubuntu snapshot, so golden images don't move when `noble-updates` ships a new Mesa.
- Binaries that use the platform: `rattle_binary(..., deps = ["//engine/platform_ffi:platform_ffi_sdl", ...], cc_deps = ["//platform:shim_sdl3"], axioms = ["platform_ffi::*"], foreign_stack = 2097152)`. Foreign code gets **2 MiB** of stack (the 100 KiB default is too small for Vulkan drivers). It must not be 8 MiB: for `main` that room comes out of `ulimit -s`, whose usual default is 8 MiB, and "a program traps as it starts if it doesn't fit" (Rattle `compiler/backend/abi/ffi/README.md`). A-38 measures the real need under lavapipe (CI) and radv (a developer machine) by running `demo/cube` with `foreign_stack` at 256 KiB, 512 KiB, 1 MiB and 2 MiB and records the smallest that passes; 2 MiB stays unless that shows it is short. At startup the binary reads `RLIMIT_STACK` with `prlimit64` (`std::os::linux`) and exits with `PLT001` ("raise `ulimit -s` to at least 8 MiB") when it is below 8 MiB; the packaged `run.sh` (0010) runs `ulimit -s 16384 2>/dev/null || true` first and documents why. `platform_ffi::*` is the **only** foreign-axiom entry allowed in the repo.
- **Two FFI targets.** The FFI README says a crate with an `extern` block names its libraries in `cc_deps`, and so does every binary above it, so `engine/platform_ffi` has two `rattle_library` targets over the same source: `platform_ffi_sdl` (`cc_deps = ["//platform:shim_sdl3"]`) and `platform_ffi_null` (`cc_deps = ["//platform:shim_null"]`). Headless verification binaries (0013's `gilt_coast_headless`, leaderboard re-simulation) link `platform_ffi_null`, so they need neither SDL3 nor Vulkan at run time.
- **Stripping and size.** Rattle joins its program onto a C/Rust *image*, and `strip` on the joined file breaks it (FFI README). So the image is stripped before `rattle link` (`-Wl,-s,--gc-sections` in the image's link options) and the joined file is never stripped; the 2 MB budget (0001, 0012) measures the joined file. The image also gets `-Wl,-rpath,'$ORIGIN/lib'` so a packaged binary finds the `libSDL3.so.0` that `mimesis package` (0010) bundles: Ubuntu 24.04 has no SDL3 package.

### `platform/shim.h`

All integers fixed-width; a Rattle slice is `(const T *ptr, size_t len)`; no struct crosses the ABI by value; nothing calls back into Rattle. Every function is safe to call in any order: before `plat_init` they return `PLAT_E_STATE` (or 0).

```c
#define PLAT_ABI_VERSION 1u
/* init flags */
#define PLAT_HEADLESS 0x1u   /* no window; render offscreen; audio discarded */
#define PLAT_NO_AUDIO 0x2u
#define PLAT_VSYNC    0x4u
#define PLAT_GPU_DEBUG 0x8u  /* SDL_GPU debug mode + Vulkan validation if present */
/* errors (negative returns) */
enum { PLAT_OK = 0, PLAT_E_ARG = -1, PLAT_E_STATE = -2, PLAT_E_SDL = -3, PLAT_E_GPU = -4,
       PLAT_E_HANDLE = -5, PLAT_E_CMD = -6, PLAT_E_IO = -7, PLAT_E_FULL = -8 };

uint32_t plat_abi_version(void);
int32_t  plat_init(uint32_t flags, uint32_t width, uint32_t height, const uint8_t *title, size_t title_len);
void     plat_shutdown(void);
size_t   plat_last_error(uint8_t *dst, size_t dst_len);       /* UTF-8 message, truncated; returns bytes written */
uint64_t plat_time_ns(void);                                   /* SDL_GetTicksNS */
int32_t  plat_window_size(uint32_t *out, size_t out_len);     /* out[0] = w, out[1] = h in pixels; needs len >= 2 */
size_t   plat_poll(uint32_t *out, size_t out_len);            /* writes whole 4-word records; returns record count */
int32_t  plat_audio_push(const int16_t *samples, size_t len);  /* interleaved stereo s16 at 48 kHz; len even */
uint32_t plat_audio_queued_frames(void);                       /* stereo frames not yet played; 0 when headless */
int32_t  plat_set_fullscreen(uint32_t on);                      /* SDL_SetWindowFullscreen (borderless desktop); no-op headless */
/* GPU: resources, uploads and the palette travel inside the command buffer (spec 0007) */
int32_t  plat_gpu_set_internal_size(uint32_t w, uint32_t h);   /* default 480x270, max 1920x1080 */
int32_t  plat_gpu_submit(const uint8_t *cmds, size_t len);    /* validate, execute, post-process, present */
int32_t  plat_gpu_readback(uint8_t *dst, size_t dst_len);     /* RGBA8 of the last post-processed frame at internal size */
size_t   plat_gpu_driver_info(uint8_t *dst, size_t dst_len);  /* "driver name; version; info" from SDL GPU device properties */
int32_t  plat_gpu_init_times(uint64_t *out, size_t out_len);   /* out[0] = ns in SDL_CreateGPUDevice + window claim, out[1] = ns creating pipelines; len >= 2 */
```

There are no file functions: files are read and written with Rattle's proved `std::fs`, and data hot reload watches them with inotify from `std::os::linux` (0005). File IO in C would only add unverified lines and a second hot-reload mechanism. `plat_gpu_init_times` lets the startup budget (0001) measure `main` → first `plat_gpu_submit` without `plat_init`, and report device and pipeline creation as their own numbers (0012).

**Events** are 4 × `u32`: `[kind, code, value (i32 bits), device]`. Kinds: 1 `KEY_DOWN`, 2 `KEY_UP`, 3 `PAD_DOWN`, 4 `PAD_UP`, 5 `PAD_AXIS` (value −32768..32767, triggers 0..32767), 6 `PAD_ADDED`, 7 `PAD_REMOVED`, 8 `QUIT`, 9 `RESIZE` (code = w, value = h), 10 `FOCUS` (value 0/1). Key repeats are dropped; unmapped keys are dropped. Keyboard `device` is 0; a gamepad's is its `SDL_JoystickID`. Up to 4 gamepads open (`SDL_OpenGamepad` on `SDL_EVENT_GAMEPAD_ADDED`). If `out` fills, polling stops and the rest stay in SDL's queue.

**Key codes** come from SDL scancodes (layout-independent): 1–4 `LEFT RIGHT UP DOWN`, 5 `SPACE`, 6 `RETURN`, 7 `ESCAPE`, 8 `TAB`, 9 `BACKSPACE`, 10 `LSHIFT`, 11 `LCTRL`, 12 `LALT`, 13–38 `A`–`Z`, 39–48 `0`–`9`, 49–60 `F1`–`F12`. **Pad buttons**: 1 `SOUTH` 2 `EAST` 3 `WEST` 4 `NORTH` 5 `BACK` 6 `START` 7 `LSHOULDER` 8 `RSHOULDER` 9–12 `DPAD_UP DOWN LEFT RIGHT` 13 `LSTICK` 14 `RSTICK`. **Axes**: 1 `LX` 2 `LY` 3 `RX` 4 `RY` 5 `LT` 6 `RT`.

**Audio** is pushed, never pulled: `SDL_OpenAudioDeviceStream(SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, {SDL_AUDIO_S16, 2, 48000}, NULL, NULL)` then `SDL_ResumeAudioStreamDevice`; `plat_audio_push` is `SDL_PutAudioStreamData`. The engine's mixer (spec 0007) keeps about two ticks (1,600 stereo frames) queued using `plat_audio_queued_frames`, and skips a push while more than three ticks (2,400) are queued.

### Render command buffer: `platform/gpu_cmd.h`

The format is **owned by [0007](0007-render-audio.md)**: header, resource upload and destroy records, uniform blocks, draw records, the palette, and handles that Rattle allocates as `generation << 12 | slot`. Resource creation and uploads travel inside the buffer, so the shim has no create/upload/destroy/palette entry points. This spec owns the C side only: `platform/gpu_cmd.h` mirrors 0007's tables with `_Static_assert` layouts, `gpu_cmd_validate.c` rejects any buffer that breaks a 0007 rule before a single GPU call (returning `PLAT_E_CMD` with the byte offset and opcode in `plat_last_error`), and `gpu_cmd_dump` prints a buffer as text for tests. A buffer that fails validation draws nothing that frame. The proved writer is `engine/gpu_cmd` (0007).

### GPU backend: SDL_GPU, decided

We use **SDL_GPU on its Vulkan backend** rather than porting FangEngine's `fangvk` (MIT). Reasons: SDL3 is already the window/input/audio dependency; SDL_GPU owns swapchains, memory, barriers, descriptor sets and Wayland/X11 surfaces, so the backend should come to about 1,500 lines of C instead of fangvk's 3.5k-line Vulkan 1.0 plus hand-written xcb; it renders offscreen with no window on lavapipe; and fangvk declares about 92 Vulkan/xcb externs inside unproved Rattle, the opposite of our "C does the API, Rattle sends plain data" boundary. What we take from FangEngine: its GLSL→SPIR-V shader workflow and conventions (`fangvk/`), and its layout-check idea (`tools/check-vk-layout.sh`) as `_Static_assert`s on `gpu_cmd.h`.

`gpu_sdl.c`: `SDL_CreateGPUDevice(SDL_GPU_SHADERFORMAT_SPIRV, debug, "vulkan")`; claim the window unless headless. Targets: `scene_color` (RGBA8, internal size), `scene_depth` (`SDL_GPU_TEXTUREFORMAT_D16_UNORM`, which `SDL_gpu.h` lists as universally supported for depth targets; nothing uses stencil, and the D24S8→D32F fallback chain isn't guaranteed to find a format), `post_color` (RGBA8, internal size). Per submit: one command buffer; copy pass for pending uploads (transfer buffers recycled); render pass on `scene_*` replaying commands; `POST` pass draws a fullscreen triangle `scene_color → post_color`; then `SDL_BlitGPUTexture` with `SDL_GPU_FILTER_NEAREST` from `post_color` to the swapchain at the largest integer scale that fits, letterboxed black (nearest downscale if the window is smaller). Pipelines are created once at init; uniforms go through `SDL_PushGPUVertexUniformData`/`FragmentUniformData` (slot 0 frame, slot 1 draw).

### Shaders

GLSL 450 compiled with `glslangValidator -V --target-env vulkan1.0` by a Bazel genrule, checked with `spirv-val`, and embedded by `platform/shaders/embed.sh` as `const uint8_t <name>_spv[]` in a generated header. No SPIR-V is committed. We chose GLSL + glslang over HLSL + SDL_shadercross because glslang is an Ubuntu package and shadercross needs DXC/SPIRV-Cross built from source, we only target Vulkan natively, FangEngine's shaders are GLSL, and the web host converts SPIR-V to WGSL with `naga` anyway. Resource sets follow SDL_GPU's SPIR-V rules: vertex textures set 0, vertex uniforms set 1; fragment textures set 2, fragment uniforms set 3. Files: `mesh.vert` + `lit.frag` (**per-pixel** lighting exactly as 0007's shading rules: base × texel × optional vertex colour × tint; ambient + sun + up to four spot lights with the smoothstep cone and quadratic range falloff; emissive; linear fog by eye distance; cutout and screen-door discards selected by material and draw flags; depth test/write, back-face cull unless double-sided), `unlit.frag` (the same without lighting), `sky.*` (gradient over view-ray elevation from `inv_view_proj`, no depth write), `lines.*`, `quads.*` (billboards and screen quads; alpha blend in the overlay pass), `post.frag`, `fullscreen.vert`. Where a shader and 0007's shading rules disagree, the shader is wrong.

**Retro post-process** (`post.frag`), per 0007's `POST` record: if flags bit 1, `c = scene(px) + (bayer4[x & 3][y & 3] / 16 − 0.5) × dither / 255`; then, if flags bit 0, the nearest palette entry by squared RGB distance (ties: lowest index) over the palette texture (256 × 1 RGBA8, filled from `PALETTE_SET`, `count` in a uniform). With both bits clear it copies. Palette and dither come from the style preset (0007/0011).

### Headless mode

`plat_init(PLAT_HEADLESS, w, h, …)` still calls `SDL_Init(SDL_INIT_VIDEO)` (with `SDL_VIDEO_DRIVER=offscreen`, below), because SDL_GPU's Vulkan backend refuses to prepare when the video driver has no `Vulkan_CreateSurface` (`src/gpu/vulkan/SDL_gpu_vulkan.c`); the offscreen driver provides one over `VK_EXT_headless_surface`, which lavapipe implements. It creates no window and calls `plat_gpu_set_internal_size(w, h)`; `submit` skips the swapchain blit; `plat_gpu_readback` downloads `post_color` through a transfer buffer and waits on a fence. Audio is discarded and `plat_poll` returns only what tests push. Input in headless runs comes from replay files on the Rattle side (spec 0005), not from the shim. `scripts/headless-env.sh` exports `VK_DRIVER_FILES` (and `VK_ICD_FILENAMES`) = `/usr/share/vulkan/icd.d/lvp_icd.x86_64.json`, `SDL_VIDEO_DRIVER=offscreen`, `SDL_AUDIO_DRIVER=dummy`; Bazel tests that render set the same through `env`. Screenshots: Rattle copies the readback into a `Vec<u8>` and `engine/pngenc` writes an RGBA8 PNG (stored deflate blocks, CRC-32 from `fixed::crc32` (0004) and Adler-32; port of the encoder in avias8/rpui, Apache-2.0, NOTICE line). **Golden images** are text files: `size W H`, `fnv1a64 0x…` of the RGBA bytes, and `driver …` from `plat_gpu_driver_info`. Exact match on lavapipe from the Mesa build pinned by 0003's snapshot (Mesa's own CI updates its lavapipe trace checksums after compiler changes, e.g. mesa!29710, so any Mesa bump moves pixels); if the driver line differs, the test fails with "lavapipe changed; regenerate with `bazel run <target>.regen`", an owner-reviewed change. The PNG goes to CI artifacts for humans.

### Unverified line count

`scripts/unverified-lines.sh [--json]` counts non-blank, non-comment lines in `platform/**/*.{c,h}`, `platform/shaders/*`, the `extern` block of `engine/platform_ffi`, and Rattle lines carrying `guard:`; `platform/web/**` is reported separately. JSON: `{"schema":"mimesis-unverified/1","c":N,"shaders":N,"rattle_ffi":N,"guards":N,"native_total":N,"web":N}`. `native_total` is checked against the `unverified.native_lines` budget in `bench/budgets.toml` (spec 0012) by the gate.

### Browser host (M3 / Later, owner @Kranium2002)

The engine builds to wasm with mikamika06/rattle-wasm @eddf482 (Apache-2.0): `rattle mir` with our pinned compiler, then rattle-wasm (built from the same Rattle tree; its `scripts/pins.sh` already pins 3237c14). rattle-wasm traps on FFI today, so a spike decides how `plat_*` reach JS: (a) preferred: patch rattle-wasm to lower the `extern "C"` block of `platform_ffi` to wasm imports in module `plat` with the same `(ptr, len)` arguments; (b) fallback: a wasm-only `platform_ffi` that writes command buffers to fd 3 and reads events from fd 4, which rattle-wasm already maps to JS host imports. Then `platform/web/`: `host.mjs` (imports, wasm memory views, and the `std::fs` calls served from a preloaded bundle through rattle-wasm's file-descriptor host imports), `input.mjs` (keydown/keyup → `PLAT_KEY_*`, `navigator.getGamepads()` polled in `plat_poll`), `audio.mjs` (AudioWorklet fed from a ring buffer; `plat_audio_queued_frames` from its fill level), `gpu_webgpu.mjs` (a port of `gpu_cmd_validate.c` plus WebGPU pipelines, WGSL generated from our SPIR-V by `naga` at build time), `index.html`. Docs must say plainly: proved source, unverified codegen on this path. Integer simulation keeps replays bit-identical with native.

## Verification

- Proved: `engine/platform_types`, `engine/pngenc` (memory safety, totality, `ensures` on sizes and decoding). `engine/platform_ffi` builds with proofs; its imports are axioms with no `ensures`, and wrappers clamp what C returns (e.g. `min(n, out.len() / 4)`), so the axioms claim nothing beyond memory safety.
- C tests (`cc_test`): event mapping with synthetic `SDL_PushEvent` under the dummy video driver; validator accept/reject cases for every rule; `_Static_assert` layouts; a lavapipe render of a known command buffer checked by pixel values.
- Cross-language: a Rattle test binary emits one buffer with every opcode; `gpu_cmd_dump` decodes it and the text must equal `platform/tests/gpu_cmd_all.expected`.
- Golden headless screenshot of `demo/cube` in CI. Unverified line budget in the gate.

## Non-goals

A CPU rasterizer; Windows/macOS native hosts; shader hot reload; file IO in C; compute shaders, shadow maps, skinning on the GPU, MSAA; mouse-look (keyboard and gamepad only for the MVP); recording audio; perceptual golden tolerance on real GPUs.

## Open questions

- Does lavapipe give byte-identical frames across runs with `LP_NUM_THREADS` > 1? A-17 checks 20 runs; if not, tests pin `LP_NUM_THREADS=1`.
- Which of options (a)/(b) for wasm imports: spike A-21.

## Issues

| Key | Title | Size | Depends on |
|---|---|---|---|
| A-10 | SDL3 fetch, Bazel wiring, `shim.h` and `shim_null.c` | M | A-RATTLE-BUILD, A-3 |
| A-11 | `shim_sdl3.c`: window, fullscreen, keyboard/gamepad events, time, audio push (no file IO) | M | A-10 |
| A-12 | `engine/platform_types` and `engine/platform_ffi` (`platform_ffi_sdl` and `platform_ffi_null` targets, stack-limit check) | M | A-10, A-RATTLE-BUILD |
| A-13 | C side of the command buffer ABI: `gpu_cmd.h`, validator, dump tool | M | A-10 |
| A-14 | GLSL shaders (per-pixel, per 0007) compiled to embedded SPIR-V | M | A-10 |
| A-15 | `gpu_sdl.c`: SDL_GPU device, resources, command execution | L | A-11, A-13, A-14 |
| A-16 | Retro post-process and integer upscale | M | A-15 |
| A-17 | Headless offscreen mode on lavapipe with readback | M | A-15 |
| A-18 | `engine/pngenc`, ported from avias8/rpui | S | A-RATTLE-BUILD, B-6 |
| A-19 | `demo/cube` with a golden headless screenshot in CI | M | A-12, A-16, A-17, A-18, C-1, A-RATTLE-BUILD |
| A-20 | `scripts/unverified-lines.sh` and its budget | S | A-10, A-31 |
| A-21 | Spike: `plat_*` as wasm imports with rattle-wasm | M | A-12, A-RATTLE-BUILD |
| A-22 | Web host: imports, keyboard, gamepad, WebAudio | M | A-21 |
| A-23 | Web host: WebGPU executor for gpu_cmd | L | A-21, A-13, A-14 |
| A-24 | Wasm build of `demo/cube`, page, and browser smoke test | M | A-22, A-23, A-RATTLE-BUILD |
| A-38 | Measure the foreign stack under lavapipe and radv; image stripping, `$ORIGIN` rpath and joined-size check | S | A-19, A-RATTLE-BUILD |
