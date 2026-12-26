/* Copyright 2026 Hopline Private Limited
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * Golden images need lavapipe to draw a frame the same way every time (specs/0008-platform.md, "Open questions"). This
 * renders one frame 20 times, each in a fresh plat_init at 480 × 270: lighting, a textured sky-to-overlay scene,
 * lines, dither and palette quantise. Every readback must be byte-identical.
 */
#include "platform/tests/gpu_test.h"

#define W 480
#define H 270
#define RUNS 20

static uint8_t frame_pixels[W * H * 4];
static frame f;

static void build(void) {
  const uint32_t texels[4] = {RED, GREEN, BLUE, WHITE};
  const uint32_t colors[8] = {0xFF000000u, 0xFF202040u, 0xFF4060A0u, 0xFF3366CCu,
                              0xFF80C0F0u, RED, GREEN, WHITE};
  const float big[9] = {-0.9f, -0.8f, 0.4f, 0.8f, -0.6f, 0.6f, 0.1f, 0.9f, 0.5f};
  begin(&f);
  mesh(&f, 1, big);
  mesh(&f, 2, middle(0.3f));
  texture(&f, 1, 2, 2, texels);
  material(&f, 1, 0, WHITE, 0);
  material(&f, 2, 1, WHITE, MAT_TWO_SIDED);
  palette(&f, 8, colors);
  scene(&f, CLEAR);
  record(&f, GPU_CMD_OP_DRAW_SKY, 0, GPU_CMD_SIZE_DRAW_SKY);
  put(&f, BLUE);
  put(&f, 0xFF808080u);
  put(&f, WHITE);
  draw_mesh(&f, 1, 1, 3);
  draw_mesh(&f, 2, 2, 3);
  record(&f, GPU_CMD_OP_PASS_BEGIN, 0, GPU_CMD_SIZE_PASS_BEGIN);
  put(&f, 1);
  put(&f, 0);
  put(&f, 0);
  record(&f, GPU_CMD_OP_DRAW_QUADS, 0, 20 + GPU_CMD_QUAD_WORDS * 4);
  put(&f, 1);
  put(&f, 1);
  put(&f, 1);
  const float quad[5] = {10, 10, 0, 64, 48};
  for (int i = 0; i < 5; i++) {
    putf(&f, quad[i]);
  }
  put(&f, 0);
  put(&f, 2 | 2u << 16);
  put(&f, 0xA0FFFFFFu);
  record(&f, GPU_CMD_OP_DRAW_LINES, 0, 16 + GPU_CMD_LINE_WORDS * 4);
  put(&f, 1);
  put(&f, 1);
  const float line[6] = {5, 260, 0, 470, 20, 0};
  for (int i = 0; i < 6; i++) {
    putf(&f, line[i]);
  }
  put(&f, 0xFF00FFFFu);
  record(&f, GPU_CMD_OP_POST, 0, GPU_CMD_SIZE_POST);
  put(&f, 96);
  put(&f, 3);
  record(&f, GPU_CMD_OP_END, 0, GPU_CMD_SIZE_END);
  memcpy(f.b + 8, &f.n, 4);
  memcpy(f.b + 12, &f.count, 4);
}

static uint64_t fnv1a64(const uint8_t *p, size_t n) {
  uint64_t h = 0xcbf29ce484222325u;
  for (size_t i = 0; i < n; i++) {
    h = (h ^ p[i]) * 0x100000001b3u;
  }
  return h;
}

int main(void) {
  build();
  uint64_t first = 0;
  int same = 0;
  for (int run = 0; run < RUNS; run++) {
    if (plat_init(PLAT_HEADLESS, W, H, NULL, 0) != PLAT_OK) {
      fprintf(stderr, "run %d: plat_init failed\n", run);
      return 1;
    }
    memset(frame_pixels, 0, sizeof frame_pixels);
    CHECK(submit(&f) == PLAT_OK && plat_gpu_readback(frame_pixels, sizeof frame_pixels) == PLAT_OK);
    uint64_t h = fnv1a64(frame_pixels, sizeof frame_pixels);
    if (run == 0) {
      first = h;
    }
    same += h == first;
    plat_shutdown();
  }
  printf("fnv1a64 0x%016llx in %d of %d runs\n", (unsigned long long)first, same, RUNS);
  CHECK(same == RUNS);
  /* A frame of one colour would pass trivially: this one has the clear colour, sky, meshes and overlay in it. */
  int distinct = 0;
  for (int i = 1; i < W * H && distinct < 8; i++) {
    distinct += memcmp(frame_pixels + 4 * i, frame_pixels + 4 * (i - 1), 4) != 0;
  }
  CHECK(distinct >= 8);
  return done();
}
