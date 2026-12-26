/* Copyright 2026 Hopline Private Limited
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * PLAT_HEADLESS with no display (specs/0008-platform.md, "Headless mode"): SDL's offscreen video driver, no window,
 * rendering at the init size on lavapipe, readback, the driver string, and a clear failure when SDL_VIDEO_DRIVER names
 * a driver that can't render headless.
 */
#include <SDL3/SDL.h>

#include "platform/tests/gpu_test.h"

#define W 64
#define H 36

static uint8_t frame_pixels[W * H * 4];
static frame f;

static int at(int x, int y, uint32_t rgba) {
  uint32_t v;
  memcpy(&v, frame_pixels + 4 * (y * W + x), 4);
  if (v != rgba) {
    fprintf(stderr, "  pixel (%d, %d) is 0x%08X, not 0x%08X\n", x, y, v, rgba);
  }
  return v == rgba;
}

static void renders(void) {
  uint32_t size[2] = {0};
  CHECK(plat_init(PLAT_HEADLESS, W, H, NULL, 0) == PLAT_OK);
  CHECK(strcmp(SDL_GetCurrentVideoDriver(), "offscreen") == 0);
  CHECK(plat_window_size(size, 2) == PLAT_OK && size[0] == W && size[1] == H);
  /* The internal size is the init size: the frame reads back as exactly W × H. */
  begin(&f);
  mesh(&f, 1, middle(0.5f));
  material(&f, 1, 0, WHITE, MAT_UNLIT);
  scene(&f, CLEAR);
  draw_mesh(&f, 1, 1, 3);
  finish(&f, 0);
  CHECK(submit(&f) == PLAT_OK);
  CHECK(plat_gpu_readback(frame_pixels, sizeof frame_pixels - 1) == PLAT_E_ARG);
  CHECK(plat_gpu_readback(frame_pixels, sizeof frame_pixels) == PLAT_OK);
  CHECK(at(W / 2, H / 2, WHITE) && at(0, 0, CLEAR) && at(W - 1, H - 1, CLEAR));
  char info[256] = {0};
  size_t n = plat_gpu_driver_info((uint8_t *)info, sizeof info - 1);
  CHECK(n > 0 && (strstr(info, "llvmpipe") || strstr(info, "lavapipe")));
  printf("driver: %s\n", info);
  plat_shutdown();
}

static void bad_size(void) {
  CHECK(plat_init(PLAT_HEADLESS, 1921, 1080, NULL, 0) == PLAT_E_ARG && error_has("at most 1920x1080"));
  CHECK(plat_init(PLAT_HEADLESS, 1920, 1081, NULL, 0) == PLAT_E_ARG);
  CHECK(plat_init(PLAT_HEADLESS, 1920, 1080, NULL, 0) == PLAT_OK);
  plat_shutdown();
}

/* SDL's dummy video driver has no Vulkan surface: headless init fails, names the driver it needs, and leaves the
 * platform down. The hint goes with SDL_Quit, so the next init works again. */
static void wrong_driver(void) {
  CHECK(SDL_SetHintWithPriority(SDL_HINT_VIDEO_DRIVER, "dummy", SDL_HINT_OVERRIDE));
  CHECK(plat_init(PLAT_HEADLESS, W, H, NULL, 0) == PLAT_E_GPU);
  CHECK(error_has("plat_init: headless needs SDL_VIDEO_DRIVER=offscreen, not dummy; the GPU is off"));
  CHECK(plat_gpu_submit(f.b, f.n) == PLAT_E_STATE && plat_time_ns() == 0);
  CHECK(plat_init(PLAT_HEADLESS, W, H, NULL, 0) == PLAT_OK);
  plat_shutdown();
}

int main(void) {
  /* SDL reads the display variables from its own copy of the environment. */
  SDL_UnsetEnvironmentVariable(SDL_GetEnvironment(), "DISPLAY");
  SDL_UnsetEnvironmentVariable(SDL_GetEnvironment(), "WAYLAND_DISPLAY");
  renders();
  bad_size();
  wrong_driver();
  return done();
}
