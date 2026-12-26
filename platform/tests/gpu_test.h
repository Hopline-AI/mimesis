/* Copyright 2026 Hopline Private Limited
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * For the GPU tests: frames built record by record (specs/0007-render-audio.md) and a 16 × 16 headless platform on
 * lavapipe. The frame uniforms are fixed: identity view_proj, ambient 0.2, a sun straight down -Z with colour
 * (0.6, 0.2, 0), no fog and no spots, so a lit, white, front-facing triangle is (0.8, 0.4, 0.2) = (204, 102, 51).
 */
#ifndef MIMESIS_PLATFORM_TESTS_GPU_TEST_H
#define MIMESIS_PLATFORM_TESTS_GPU_TEST_H

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "platform/gpu_cmd.h"
#include "platform/shim.h"

#define SIDE 16
#define CLEAR 0xFF402010u /* (16, 32, 64) */
#define WHITE 0xFFFFFFFFu
#define RED 0xFF0000FFu
#define GREEN 0xFF00FF00u
#define BLUE 0xFFFF0000u
#define MAT_UNLIT 1u
#define MAT_TWO_SIDED 4u

static int failures;
#define CHECK(c)                                                         \
  do {                                                                   \
    if (!(c)) {                                                          \
      fprintf(stderr, "%s:%d: CHECK(%s) failed\n", __FILE__, __LINE__, #c); \
      failures++;                                                        \
    }                                                                    \
  } while (0)

typedef struct {
  uint8_t b[1 << 16];
  uint32_t n, count;
} frame;

static inline void put(frame *f, uint32_t v) {
  memcpy(f->b + f->n, &v, 4);
  f->n += 4;
}
static inline void putf(frame *f, float v) {
  memcpy(f->b + f->n, &v, 4);
  f->n += 4;
}
static inline void record(frame *f, uint16_t op, uint16_t flags, uint32_t size) {
  put(f, op | (uint32_t)flags << 16);
  put(f, size);
  f->count++;
}

static inline void begin(frame *f) {
  f->n = f->count = 0;
  put(f, GPU_CMD_MAGIC);
  put(f, GPU_CMD_VERSION);
  put(f, 0);
  put(f, 0);
}

/* `copies` of a triangle with normals +Z and white vertex colours, indexed in order; `p` is its corners' x, y, z. */
static inline void mesh_copies(frame *f, uint32_t handle, const float p[9], uint32_t copies) {
  uint32_t n = 3 * copies;
  record(f, GPU_CMD_OP_MESH_CREATE, 0, 20 + n * GPU_CMD_VERTEX_SIZE + (n * 2 + 3) / 4 * 4);
  put(f, handle);
  put(f, n);
  put(f, n);
  for (uint32_t v = 0; v < n; v++) {
    putf(f, p[3 * (v % 3)]);
    putf(f, p[3 * (v % 3) + 1]);
    putf(f, p[3 * (v % 3) + 2]);
    putf(f, 0);
    putf(f, 0);
    put(f, 127u << 16); /* normal (0, 0, 127, 0) */
    put(f, WHITE);
  }
  for (uint32_t i = 0; i < n; i += 2) {
    put(f, i | (i + 1 < n ? i + 1 : 0) << 16);
  }
}
static inline void mesh(frame *f, uint32_t handle, const float p[9]) { mesh_copies(f, handle, p, 1); }

/* A w × h texture, texel i coloured texels[i]. */
static inline void texture(frame *f, uint32_t handle, uint32_t w, uint32_t h, const uint32_t *texels) {
  record(f, GPU_CMD_OP_TEXTURE_CREATE, 0, 16 + w * h * 4);
  put(f, handle);
  put(f, w | h << 16);
  for (uint32_t i = 0; i < w * h; i++) {
    put(f, texels[i]);
  }
}

static inline void material(frame *f, uint32_t handle, uint32_t tex, uint32_t base, uint32_t flags) {
  record(f, GPU_CMD_OP_MATERIAL_SET, 0, GPU_CMD_SIZE_MATERIAL_SET);
  put(f, handle);
  put(f, tex);
  put(f, base);
  put(f, 0);
  put(f, flags);
}

static inline void destroy(frame *f, uint16_t kind, uint32_t handle) {
  record(f, GPU_CMD_OP_DESTROY, kind, GPU_CMD_SIZE_DESTROY);
  put(f, handle);
}

static inline void palette(frame *f, uint32_t count, const uint32_t *colors) {
  record(f, GPU_CMD_OP_PALETTE_SET, 0, 12 + 4 * count);
  put(f, count);
  for (uint32_t i = 0; i < count; i++) {
    put(f, colors[i]);
  }
}

/* FRAME_UNIFORMS, then PASS_BEGIN 0 clearing colour and depth. */
static inline void scene(frame *f, uint32_t clear) {
  float words[GPU_CMD_FRAME_UNIFORM_WORDS] = {0};
  for (int i = 0; i < 4; i++) {
    words[GPU_CMD_FU_VIEW_PROJ + 5 * i] = words[GPU_CMD_FU_INV_VIEW_PROJ + 5 * i] = 1.0f;
  }
  for (int i = 0; i < 3; i++) {
    words[GPU_CMD_FU_AMBIENT + i] = 0.2f;
  }
  words[GPU_CMD_FU_SUN_DIR + 2] = 1.0f;
  words[GPU_CMD_FU_SUN_COLOR] = 0.6f;
  words[GPU_CMD_FU_SUN_COLOR + 1] = 0.2f;
  record(f, GPU_CMD_OP_FRAME_UNIFORMS, 0, GPU_CMD_SIZE_FRAME_UNIFORMS);
  for (uint32_t i = 0; i < GPU_CMD_FRAME_UNIFORM_WORDS; i++) {
    putf(f, words[i]);
  }
  record(f, GPU_CMD_OP_PASS_BEGIN, 0, GPU_CMD_SIZE_PASS_BEGIN);
  put(f, 0);
  put(f, clear);
  put(f, 3);
}

static inline void draw_mesh(frame *f, uint32_t mesh_handle, uint32_t material_handle, uint32_t count) {
  record(f, GPU_CMD_OP_DRAW_MESH, 0, GPU_CMD_SIZE_DRAW_MESH);
  put(f, mesh_handle);
  put(f, material_handle);
  put(f, 0);
  put(f, count);
  put(f, WHITE);
  put(f, 0);
  for (int i = 0; i < 16; i++) {
    putf(f, i % 5 == 0 ? 1.0f : 0.0f);
  }
}

/* PASS_BEGIN 1 without clearing, POST with `post_flags`, END; then total_len and cmd_count. */
static inline void finish(frame *f, uint32_t post_flags) {
  record(f, GPU_CMD_OP_PASS_BEGIN, 0, GPU_CMD_SIZE_PASS_BEGIN);
  put(f, 1);
  put(f, 0);
  put(f, 0);
  record(f, GPU_CMD_OP_POST, 0, GPU_CMD_SIZE_POST);
  put(f, 0);
  put(f, post_flags);
  record(f, GPU_CMD_OP_END, 0, GPU_CMD_SIZE_END);
  memcpy(f->b + 8, &f->n, 4);
  memcpy(f->b + 12, &f->count, 4);
}

static inline int32_t submit(const frame *f) { return plat_gpu_submit(f->b, f->n); }

/* The front-facing (counter-clockwise) triangle over the middle of the target, at depth z. */
static inline const float *middle(float z) {
  static float p[9];
  const float corners[9] = {-0.5f, -0.5f, 0, 0.5f, -0.5f, 0, 0, 0.5f, 0};
  for (int i = 0; i < 9; i++) {
    p[i] = i % 3 == 2 ? z : corners[i];
  }
  return p;
}

static uint8_t pixels[SIDE * SIDE * 4];

/* Reads the last frame back into `pixels`. */
static inline int32_t readback(void) { return plat_gpu_readback(pixels, sizeof pixels); }

/* Whether pixel (x, y), from the top left, is `rgba` (0xAABBGGRR) give or take one in each channel. */
static inline int is(int x, int y, uint32_t rgba) {
  const uint8_t *p = pixels + 4 * (y * SIDE + x);
  for (int c = 0; c < 4; c++) {
    if (abs((int)p[c] - (int)((rgba >> (8 * c)) & 0xFFu)) > 1) {
      fprintf(stderr, "  pixel (%d, %d) is %d %d %d %d, not 0x%08X\n", x, y, p[0], p[1], p[2], p[3], rgba);
      return 0;
    }
  }
  return 1;
}

/* Whether plat_last_error contains `text`. */
static inline int error_has(const char *text) {
  char message[257] = {0};
  plat_last_error((uint8_t *)message, 256);
  if (strstr(message, text)) {
    return 1;
  }
  fprintf(stderr, "  last error \"%s\" lacks \"%s\"\n", message, text);
  return 0;
}

/* plat_init headless on 16 × 16 with `flags` added; the GPU must be up. */
static inline int up(uint32_t flags) {
  if (plat_init(PLAT_HEADLESS | PLAT_NO_AUDIO | flags, SIDE, SIDE, NULL, 0) != PLAT_OK ||
      plat_gpu_set_internal_size(SIDE, SIDE) != PLAT_OK) {
    char message[257] = {0};
    plat_last_error((uint8_t *)message, 256);
    fprintf(stderr, "no GPU: %s\n", message);
    return 0;
  }
  return 1;
}

static inline int done(void) {
  if (failures) {
    fprintf(stderr, "%d failed\n", failures);
    return 1;
  }
  return 0;
}

#endif
