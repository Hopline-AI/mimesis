/* Copyright 2026 Hopline Private Limited
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * The POST pass on lavapipe (specs/0007-render-audio.md, POST; specs/0008-platform.md, "Retro post-process"): a copy
 * with both flag bits clear, Bayer dither with bit 1, the nearest palette colour with bit 0, and the letterbox the
 * window blit uses. The scene is a 16 × 16 texture drawn over the whole target as one opaque screen quad, so its
 * pixels are known exactly.
 */
#include <math.h>

#include <SDL3/SDL.h>

#include "platform/gpu_sdl.h"
#include "platform/tests/gpu_test.h"

static const int bayer[16] = {0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5};
static uint32_t scene_texels[SIDE * SIDE];
static uint32_t scene_texture; /* its handle; each frame destroys it and makes it again at the next generation */
static frame f;

/* One frame: `pre` (resource records), the scene texture over the whole target, then POST with dither and flags. */
static int32_t post(void (*pre)(frame *), uint32_t dither, uint32_t flags) {
  begin(&f);
  if (scene_texture) {
    destroy(&f, GPU_CMD_KIND_TEXTURE, scene_texture);
  }
  scene_texture = scene_texture ? scene_texture + (1u << 12) : 1;
  texture(&f, scene_texture, SIDE, SIDE, scene_texels);
  if (pre) {
    pre(&f);
  }
  scene(&f, CLEAR);
  record(&f, GPU_CMD_OP_PASS_BEGIN, 0, GPU_CMD_SIZE_PASS_BEGIN);
  put(&f, 1);
  put(&f, 0);
  put(&f, 0);
  record(&f, GPU_CMD_OP_DRAW_QUADS, 0, 20 + GPU_CMD_QUAD_WORDS * 4);
  put(&f, scene_texture);
  put(&f, 1);
  put(&f, 1);
  const float xywh[5] = {0, 0, 0, SIDE, SIDE};
  for (int i = 0; i < 5; i++) {
    putf(&f, xywh[i]);
  }
  put(&f, 0);
  put(&f, SIDE | SIDE << 16);
  put(&f, WHITE);
  record(&f, GPU_CMD_OP_POST, 0, GPU_CMD_SIZE_POST);
  put(&f, dither);
  put(&f, flags);
  record(&f, GPU_CMD_OP_END, 0, GPU_CMD_SIZE_END);
  memcpy(f.b + 8, &f.n, 4);
  memcpy(f.b + 12, &f.count, 4);
  return submit(&f);
}

static void black_white(frame *g) { palette(g, 2, (const uint32_t[]){0xFF000000u, WHITE}); }
static void four_colors(frame *g) { palette(g, 4, (const uint32_t[]){RED, GREEN, BLUE, WHITE}); }
static void red_blue(frame *g) { palette(g, 2, (const uint32_t[]){RED, BLUE}); }

/* A scene of varied colours: every channel takes many values. */
static void varied(void) {
  for (uint32_t i = 0; i < SIDE * SIDE; i++) {
    uint32_t r = i * 7 % 256, g = (i * 13 + 40) % 256, b = 255 - i * 5 % 256;
    scene_texels[i] = 0xFF000000u | b << 16 | g << 8 | r;
  }
}

static uint32_t pixel(int i) {
  uint32_t v;
  memcpy(&v, pixels + 4 * i, 4);
  return v;
}

static void copy(void) {
  varied();
  CHECK(post(NULL, 96, 0) == PLAT_OK && readback() == PLAT_OK);
  CHECK(memcmp(pixels, scene_texels, sizeof pixels) == 0);
}

/* Dither alone moves each channel by (bayer / 16 - 0.5) × dither / 255 and quantises nothing, palette or not. */
static void dither_only(void) {
  int bad = 0, unchanged = 0;
  CHECK(post(black_white, 96, 2) == PLAT_OK && readback() == PLAT_OK);
  for (int y = 0; y < SIDE; y++) {
    for (int x = 0; x < SIDE; x++) {
      int i = y * SIDE + x;
      for (int c = 0; c < 3; c++) {
        double offset = (bayer[(x & 3) * 4 + (y & 3)] / 16.0 - 0.5) * 96 / 255;
        double v = ((scene_texels[i] >> (8 * c)) & 0xFFu) / 255.0 + offset;
        long want = lround(fmin(fmax(v, 0), 1) * 255);
        bad += labs(pixels[4 * i + c] - want) > 1;
      }
      unchanged += pixel(i) == scene_texels[i];
    }
  }
  CHECK(bad == 0);
  CHECK(unchanged < SIDE * SIDE / 4);
}

/* A flat grey of 128 dithered by 16 is 120 + the Bayer matrix, the same in every 4 × 4 block. */
static void bayer_pattern(void) {
  for (int i = 0; i < SIDE * SIDE; i++) {
    scene_texels[i] = 0xFF808080u;
  }
  CHECK(post(NULL, 16, 2) == PLAT_OK && readback() == PLAT_OK);
  int bad = 0;
  for (int y = 0; y < SIDE; y++) {
    for (int x = 0; x < SIDE; x++) {
      uint8_t want = (uint8_t)(120 + bayer[(x & 3) * 4 + (y & 3)]);
      const uint8_t *p = pixels + 4 * (y * SIDE + x);
      bad += p[0] != want || p[1] != want || p[2] != want || p[3] != 255;
    }
  }
  CHECK(bad == 0);
  CHECK(pixels[4 * (0 * SIDE + 1)] == 120 + bayer[4] && pixels[4 * (1 * SIDE + 0)] == 120 + bayer[1]);
}

/* With a palette and bit 0, every pixel is a palette colour, dithered or not; a shorter palette replaces a longer. */
static void quantise(void) {
  varied();
  CHECK(post(four_colors, 0, 1) == PLAT_OK && readback() == PLAT_OK);
  CHECK(post(black_white, 96, 3) == PLAT_OK && readback() == PLAT_OK);
  int other = 0, black = 0;
  for (int i = 0; i < SIDE * SIDE; i++) {
    other += pixel(i) != 0xFF000000u && pixel(i) != WHITE;
    black += pixel(i) == 0xFF000000u;
  }
  CHECK(other == 0 && black > 0 && black < SIDE * SIDE);
  CHECK(post(red_blue, 0, 1) == PLAT_OK && readback() == PLAT_OK);
  other = 0;
  for (int i = 0; i < SIDE * SIDE; i++) {
    other += pixel(i) != RED && pixel(i) != BLUE;
  }
  CHECK(other == 0);
}

/* The window blit's placement at 480 × 270. */
static void letterbox(void) {
  uint32_t r[4];
  gpu_sdl_letterbox(480, 270, 1280, 720, r);
  CHECK(r[0] == 160 && r[1] == 90 && r[2] == 960 && r[3] == 540);
  gpu_sdl_letterbox(480, 270, 1366, 768, r);
  CHECK(r[0] == 203 && r[1] == 114 && r[2] == 960 && r[3] == 540);
  gpu_sdl_letterbox(480, 270, 300, 200, r);
  CHECK(r[0] == 0 && r[1] == 16 && r[2] == 300 && r[3] == 168);
  gpu_sdl_letterbox(480, 270, 1920, 1080, r);
  CHECK(r[0] == 0 && r[1] == 0 && r[2] == 1920 && r[3] == 1080);
  gpu_sdl_letterbox(480, 270, 2560, 1440, r);
  CHECK(r[0] == 80 && r[1] == 45 && r[2] == 2400 && r[3] == 1350);
  gpu_sdl_letterbox(480, 270, 480, 1000, r);
  CHECK(r[0] == 0 && r[1] == 365 && r[2] == 480 && r[3] == 270);
  gpu_sdl_letterbox(480, 270, 200, 400, r);
  CHECK(r[0] == 0 && r[1] == 144 && r[2] == 200 && r[3] == 112);
  gpu_sdl_letterbox(480, 270, 1, 1, r);
  CHECK(r[2] == 1 && r[3] == 1);
}

/* With a window (SDL's offscreen driver here), each submit also blits to the swapchain, with and without vsync. */
static void windowed(uint32_t vsync) {
  CHECK(SDL_SetHintWithPriority(SDL_HINT_VIDEO_DRIVER, "offscreen", SDL_HINT_OVERRIDE));
  CHECK(plat_init(PLAT_NO_AUDIO | PLAT_GPU_DEBUG | vsync, 100, 60, (const uint8_t *)"post", 4) == PLAT_OK);
  CHECK(plat_gpu_set_internal_size(SIDE, SIDE) == PLAT_OK);
  scene_texture = 0;
  for (int i = 0; i < 3; i++) {
    CHECK(post(NULL, 96, 2) == PLAT_OK);
  }
  CHECK(readback() == PLAT_OK && pixels[3] == 255);
  plat_shutdown();
}

int main(void) {
  letterbox();
  if (!up(PLAT_GPU_DEBUG)) {
    return 1;
  }
  copy();
  dither_only();
  bayer_pattern();
  quantise();
  plat_shutdown();
  windowed(0);
  windowed(PLAT_VSYNC);
  return done();
}
