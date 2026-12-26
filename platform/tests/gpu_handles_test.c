/* Copyright 2026 Hopline Private Limited
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * gpu_sdl.c's resource table on lavapipe: zero, unknown, destroyed and stale handles return PLAT_E_HANDLE and change
 * nothing, a handle made again after a destroy works, and every plat_gpu_* function answers before plat_init, without
 * a GPU and after plat_shutdown. It runs with PLAT_GPU_DEBUG, for gpu_debug_test.
 */
#include <SDL3/SDL.h>

#include "platform/tests/gpu_test.h"

#define LIT 0xFF3366CCu
#define STALE (1u << 12 | 1u) /* slot 1 at generation 1 */

static frame f;

/* A frame drawing `mesh_handle` with `material_handle` over the clear colour, after the resource records in `pre`. */
static int32_t draw(void (*pre)(frame *), uint32_t mesh_handle, uint32_t material_handle) {
  begin(&f);
  if (pre) {
    pre(&f);
  }
  scene(&f, CLEAR);
  draw_mesh(&f, mesh_handle, material_handle, 3);
  finish(&f, 0);
  return submit(&f);
}

static void make_first(frame *g) {
  mesh(g, 1, middle(0.5f));
  material(g, 1, 0, WHITE, 0);
}
static void destroy_first(frame *g) { destroy(g, GPU_CMD_KIND_MESH, 1); }
static void make_stale(frame *g) { mesh(g, STALE, middle(0.5f)); }
static void make_second(frame *g) { mesh(g, 2, middle(0.5f)); }

static void before_init(void) {
  uint64_t times[2];
  CHECK(plat_gpu_submit(f.b, 0) == PLAT_E_STATE);
  CHECK(plat_gpu_set_internal_size(16, 16) == PLAT_E_STATE);
  CHECK(plat_gpu_readback(pixels, sizeof pixels) == PLAT_E_STATE);
  CHECK(plat_gpu_driver_info(pixels, sizeof pixels) == 0);
  CHECK(plat_gpu_init_times(times, 2) == PLAT_E_STATE);
}

static void handles(void) {
  CHECK(draw(make_first, 1, 1) == PLAT_OK && readback() == PLAT_OK && is(8, 8, LIT));
  CHECK(draw(NULL, 0, 1) == PLAT_E_HANDLE && error_has("DEAD_HANDLE at byte") && error_has("DRAW_MESH"));
  CHECK(draw(NULL, 1, 0) == PLAT_E_HANDLE);
  CHECK(draw(NULL, 2, 1) == PLAT_E_HANDLE); /* never made */
  CHECK(draw(NULL, 1, 1) == PLAT_OK);
  /* A frame rejected after it made mesh 2 didn't make it: mesh 2 is still unknown, and its slot still free. */
  CHECK(draw(make_second, 1, 7) == PLAT_E_HANDLE);
  CHECK(draw(NULL, 2, 1) == PLAT_E_HANDLE);
  CHECK(draw(make_second, 2, 1) == PLAT_OK);
  /* Destroyed, then made again at the next generation: the old handle is stale, the new one draws. */
  CHECK(draw(destroy_first, 2, 1) == PLAT_OK);
  CHECK(draw(NULL, 1, 1) == PLAT_E_HANDLE);
  CHECK(draw(make_stale, STALE, 1) == PLAT_OK && readback() == PLAT_OK && is(8, 8, LIT));
  CHECK(draw(NULL, 1, 1) == PLAT_E_HANDLE);
  begin(&f);
  destroy(&f, GPU_CMD_KIND_MESH, 1);
  scene(&f, CLEAR);
  finish(&f, 0);
  CHECK(submit(&f) == PLAT_E_HANDLE); /* destroying a stale handle */
  /* The rejected frames drew nothing: the last frame is still there. */
  CHECK(readback() == PLAT_OK && is(8, 8, LIT) && is(0, 0, CLEAR));
}

/* A material whose texture is destroyed samples white, as texture 0 does, even once the slot has a new texture. */
static void destroyed_texture(void) {
  const uint32_t green = GREEN, red = RED;
  begin(&f);
  texture(&f, 1, 1, 1, &green);
  material(&f, 2, 1, WHITE, 1); /* unlit */
  scene(&f, CLEAR);
  draw_mesh(&f, 2, 2, 3);
  finish(&f, 0);
  CHECK(submit(&f) == PLAT_OK && readback() == PLAT_OK && is(8, 8, GREEN));
  begin(&f);
  destroy(&f, GPU_CMD_KIND_TEXTURE, 1);
  scene(&f, CLEAR);
  draw_mesh(&f, 2, 2, 3);
  finish(&f, 0);
  CHECK(submit(&f) == PLAT_OK && readback() == PLAT_OK && is(8, 8, WHITE));
  begin(&f);
  texture(&f, 1u | 1u << 12, 1, 1, &red);
  scene(&f, CLEAR);
  draw_mesh(&f, 2, 2, 3);
  finish(&f, 0);
  CHECK(submit(&f) == PLAT_OK && readback() == PLAT_OK && is(8, 8, WHITE));
}

/* A slot made, destroyed and made again in one frame holds the second mesh: here one that misses the middle. The
 * first is bigger, so its bytes in the second's buffers would be a validation error as well as wrong. */
static void remade_in_one_frame(void) {
  const float corner[9] = {-1, 1, 0.5f, -1, 0.75f, 0.5f, -0.75f, 1, 0.5f};
  begin(&f);
  mesh_copies(&f, 3, middle(0.5f), 4);
  destroy(&f, GPU_CMD_KIND_MESH, 3);
  mesh(&f, 3u | 1u << 12, corner);
  scene(&f, CLEAR);
  draw_mesh(&f, 3u | 1u << 12, 1, 3);
  finish(&f, 0);
  CHECK(submit(&f) == PLAT_OK && readback() == PLAT_OK && is(8, 8, CLEAR) && is(0, 0, LIT));
}

/* With a window, here one of SDL's offscreen driver, the device claims it and draws as headless. */
static void windowed(void) {
  uint64_t times[2];
  CHECK(SDL_SetHintWithPriority(SDL_HINT_VIDEO_DRIVER, "offscreen", SDL_HINT_OVERRIDE));
  CHECK(plat_init(PLAT_NO_AUDIO | PLAT_GPU_DEBUG, 64, 64, (const uint8_t *)"window", 6) == PLAT_OK);
  CHECK(plat_gpu_init_times(times, 2) == PLAT_OK && times[0] > 0);
  CHECK(plat_gpu_set_internal_size(SIDE, SIDE) == PLAT_OK);
  CHECK(draw(make_first, 1, 1) == PLAT_OK && readback() == PLAT_OK && is(8, 8, LIT));
  plat_shutdown();
}

/* Under SDL's dummy video driver there is no Vulkan surface: plat_init works, the GPU functions say why they can't. */
static void no_gpu(void) {
  uint64_t times[2];
  CHECK(SDL_SetHintWithPriority(SDL_HINT_VIDEO_DRIVER, "dummy", SDL_HINT_OVERRIDE));
  CHECK(plat_init(PLAT_NO_AUDIO, 320, 180, (const uint8_t *)"no gpu", 6) == PLAT_OK);
  CHECK(error_has("the GPU is off"));
  CHECK(plat_gpu_submit(f.b, f.n) == PLAT_E_GPU && error_has("the GPU is off: SDL_CreateGPUDevice failed"));
  CHECK(plat_gpu_set_internal_size(16, 16) == PLAT_E_GPU);
  CHECK(plat_gpu_readback(pixels, sizeof pixels) == PLAT_E_GPU);
  CHECK(plat_gpu_init_times(times, 2) == PLAT_E_GPU);
  CHECK(plat_gpu_driver_info(pixels, sizeof pixels) == 0);
  plat_shutdown();
}

int main(void) {
  before_init();
  if (!up(PLAT_GPU_DEBUG)) {
    return 1;
  }
  handles();
  destroyed_texture();
  remade_in_one_frame();
  plat_shutdown();
  before_init();
  /* A new plat_init starts with an empty table: handle 1 is new again. */
  if (up(0)) {
    CHECK(draw(make_first, 1, 1) == PLAT_OK);
    plat_shutdown();
  }
  windowed();
  no_gpu();
  return done();
}
