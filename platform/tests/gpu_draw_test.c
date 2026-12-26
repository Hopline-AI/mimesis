/* Copyright 2026 Hopline Private Limited
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * gpu_sdl.c on lavapipe, through plat_gpu_submit and plat_gpu_readback: a lit triangle over the clear colour, a
 * rejected buffer that draws nothing, culling, depth, sky, quads, lines, textures and the palette upload. It runs with
 * PLAT_GPU_DEBUG, so the Vulkan validation layer, when installed, checks every call.
 */
#include <SDL3/SDL.h>

#include "platform/gpu_sdl.h"
#include "platform/tests/gpu_test.h"

#define LIT 0xFF3366CCu      /* (204, 102, 51): white × (ambient 0.2 + sun (0.6, 0.2, 0)) */
#define AMBIENT 0xFF333333u  /* (51, 51, 51): a back face, lit by ambient only */

static frame f;

static void init(void) {
  uint64_t times[2] = {0};
  CHECK(plat_gpu_init_times(times, 2) == PLAT_OK && times[0] > 0 && times[1] > 0);
  CHECK(plat_gpu_init_times(times, 1) == PLAT_E_ARG);
  CHECK(gpu_sdl_depth_format() == SDL_GPU_TEXTUREFORMAT_D16_UNORM);
  CHECK(readback() == PLAT_E_STATE && error_has("no frame"));
  uint8_t info[256];
  size_t n = plat_gpu_driver_info(info, sizeof info);
  CHECK(n > 0 && memchr(info, ';', n) != NULL);
  CHECK(plat_gpu_set_internal_size(0, 16) == PLAT_E_ARG && plat_gpu_set_internal_size(1921, 16) == PLAT_E_ARG);
  CHECK(plat_gpu_set_internal_size(16, 1081) == PLAT_E_ARG);
}

/* One lit triangle over the clear colour: the middle is lit, the corners are clear, and the triangle's point is up. */
static void triangle(void) {
  begin(&f);
  mesh(&f, 1, middle(0.5f));
  material(&f, 1, 0, WHITE, 0);
  scene(&f, CLEAR);
  draw_mesh(&f, 1, 1, 3);
  finish(&f, 0);
  CHECK(submit(&f) == PLAT_OK);
  CHECK(readback() == PLAT_OK);
  CHECK(is(8, 8, LIT));
  CHECK(is(0, 0, CLEAR) && is(15, 0, CLEAR) && is(0, 15, CLEAR) && is(15, 15, CLEAR));
  /* Row 5 is near the point, row 11 near the base: x 4 is outside on one and inside on the other. */
  CHECK(is(4, 5, CLEAR) && is(4, 11, LIT));
  uint8_t small[SIDE * SIDE * 4 - 1];
  CHECK(plat_gpu_readback(small, sizeof small) == PLAT_E_ARG);
  CHECK(plat_gpu_readback(NULL, sizeof pixels) == PLAT_E_ARG);
}

/* A buffer the validator rejects returns PLAT_E_CMD, says where, and leaves the last frame as it was. */
static void rejected(void) {
  begin(&f);
  scene(&f, GREEN);
  draw_mesh(&f, 1, 1, 6); /* the mesh has 3 indices */
  finish(&f, 0);
  CHECK(submit(&f) == PLAT_E_CMD && error_has("RANGE_OUT_OF_MESH at byte") && error_has("DRAW_MESH"));
  f.b[0] ^= 1;
  CHECK(submit(&f) == PLAT_E_CMD && error_has("BAD_MAGIC"));
  CHECK(plat_gpu_submit(NULL, 0) == PLAT_E_CMD);
  CHECK(plat_gpu_submit(f.b, 7) == PLAT_E_CMD);
  CHECK(readback() == PLAT_OK && is(8, 8, LIT) && is(0, 0, CLEAR));
}

/* A clockwise triangle is a back face: culled unless its material is double-sided, then lit by ambient only. */
static void culling(void) {
  const float cw[9] = {0, 0.5f, 0.5f, 0.5f, -0.5f, 0.5f, -0.5f, -0.5f, 0.5f};
  begin(&f);
  mesh(&f, 2, cw);
  material(&f, 2, 0, WHITE, MAT_TWO_SIDED);
  scene(&f, CLEAR);
  draw_mesh(&f, 2, 1, 3);
  finish(&f, 0);
  CHECK(submit(&f) == PLAT_OK && readback() == PLAT_OK && is(8, 8, CLEAR));
  begin(&f);
  scene(&f, CLEAR);
  draw_mesh(&f, 2, 2, 3);
  finish(&f, 0);
  CHECK(submit(&f) == PLAT_OK && readback() == PLAT_OK && is(8, 8, AMBIENT));
}

/* The nearer of two triangles wins whichever is drawn first. */
static void depth(void) {
  begin(&f);
  mesh(&f, 3, middle(0.2f));
  mesh(&f, 4, middle(0.8f));
  material(&f, 3, 0, RED, MAT_UNLIT);
  material(&f, 4, 0, GREEN, MAT_UNLIT);
  scene(&f, CLEAR);
  draw_mesh(&f, 3, 3, 3);
  draw_mesh(&f, 4, 4, 3);
  finish(&f, 0);
  CHECK(submit(&f) == PLAT_OK && readback() == PLAT_OK && is(8, 8, RED));
  begin(&f);
  scene(&f, CLEAR);
  draw_mesh(&f, 4, 4, 3);
  draw_mesh(&f, 3, 3, 3);
  finish(&f, 0);
  CHECK(submit(&f) == PLAT_OK && readback() == PLAT_OK && is(8, 8, RED));
}

static void quad(frame *q, float x, float y, float z, float w, float h, uint32_t uv1, uint32_t color) {
  putf(q, x);
  putf(q, y);
  putf(q, z);
  putf(q, w);
  putf(q, h);
  put(q, 0);
  put(q, uv1);
  put(q, color);
}

static void quads(frame *q, uint32_t tex, uint32_t space, uint32_t count) {
  record(q, GPU_CMD_OP_DRAW_QUADS, 0, 20 + count * GPU_CMD_QUAD_WORDS * 4);
  put(q, tex);
  put(q, space);
  put(q, count);
}

/* Sky, a world billboard, then in the overlay three screen-quad records (one textured, one half transparent) and a
 * two screen-line records: each record must find its own items in the instance buffers. */
static void overlay(void) {
  const uint32_t texels[4] = {RED, GREEN, BLUE, WHITE};
  begin(&f);
  texture(&f, 1, 2, 2, texels);
  scene(&f, CLEAR);
  record(&f, GPU_CMD_OP_DRAW_SKY, 0, GPU_CMD_SIZE_DRAW_SKY);
  put(&f, BLUE);
  put(&f, BLUE);
  put(&f, BLUE);
  quads(&f, 0, 0, 1);
  quad(&f, -0.5f, 0, 0.5f, 0.5f, 0.5f, 1 | 1u << 16, 0xFFFF00FFu); /* NDC x -0.75..-0.25, y -0.25..0.25 */
  record(&f, GPU_CMD_OP_PASS_BEGIN, 0, GPU_CMD_SIZE_PASS_BEGIN);
  put(&f, 1);
  put(&f, 0);
  put(&f, 0);
  quads(&f, 0, 1, 2);
  quad(&f, 0, 0, 0, 4, 4, 1 | 1u << 16, RED);
  quad(&f, 12, 0, 0, 4, 4, 1 | 1u << 16, GREEN);
  quads(&f, 1, 1, 1);
  quad(&f, 6, 0, 0, 4, 4, 2 | 2u << 16, WHITE);
  quads(&f, 0, 1, 1);
  quad(&f, 0, 12, 0, 4, 4, 1 | 1u << 16, 0x80FFFFFFu);
  const float lines[2][6] = {{10, 10.5f, 0, 16, 10.5f, 0}, {0, 14.5f, 0, 16, 14.5f, 0}};
  for (int l = 0; l < 2; l++) {
    record(&f, GPU_CMD_OP_DRAW_LINES, 0, 16 + GPU_CMD_LINE_WORDS * 4);
    put(&f, 1);
    put(&f, 1);
    for (int i = 0; i < 6; i++) {
      putf(&f, lines[l][i]);
    }
    put(&f, 0xFF00FFFFu);
  }
  record(&f, GPU_CMD_OP_POST, 0, GPU_CMD_SIZE_POST);
  put(&f, 0);
  put(&f, 0);
  record(&f, GPU_CMD_OP_END, 0, GPU_CMD_SIZE_END);
  memcpy(f.b + 8, &f.n, 4);
  memcpy(f.b + 12, &f.count, 4);
  CHECK(submit(&f) == PLAT_OK && readback() == PLAT_OK);
  CHECK(is(8, 4, BLUE) && is(4, 8, 0xFFFF00FFu));
  CHECK(is(1, 1, RED) && is(13, 1, GREEN));
  CHECK(is(6, 0, RED) && is(9, 0, GREEN) && is(6, 3, BLUE) && is(9, 3, WHITE));
  CHECK(is(1, 13, 0xFFFF8080u));
  CHECK(is(12, 10, 0xFF00FFFFu) && is(8, 10, BLUE) && is(8, 14, 0xFF00FFFFu) && is(8, 13, BLUE));
}

/* PALETTE_SET reaches post.frag: quantised to red and blue, the clear colour is blue and the lit triangle red. */
static void quantise(void) {
  const uint32_t colors[2] = {RED, BLUE};
  begin(&f);
  palette(&f, 2, colors);
  scene(&f, CLEAR);
  draw_mesh(&f, 1, 1, 3);
  finish(&f, 1);
  CHECK(submit(&f) == PLAT_OK && readback() == PLAT_OK && is(8, 8, RED) && is(0, 0, BLUE));
}

int main(void) {
  if (!up(PLAT_GPU_DEBUG)) {
    return 1;
  }
  init();
  triangle();
  rejected();
  culling();
  depth();
  overlay();
  quantise();
  /* A new size has no frame until the next submit. */
  CHECK(plat_gpu_set_internal_size(8, 8) == PLAT_OK && readback() == PLAT_E_STATE);
  plat_shutdown();
  return done();
}
