/* Copyright 2026 Hopline Private Limited
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * shim_sdl3 under SDL's dummy video and audio drivers: what each function returns before plat_init, the records that
 * synthetic events come out as, polling into a full buffer, fullscreen, audio, headless mode and plat_last_error.
 */
#include <stdio.h>
#include <string.h>

#include <SDL3/SDL.h>

#include "platform/shim.h"

static int failures;
#define CHECK(cond) \
  do { if (!(cond)) { fprintf(stderr, "%s:%d: FAIL: %s\n", __FILE__, __LINE__, #cond); failures++; } } while (0)

static const uint8_t TITLE[] = "shim test";

static void push(SDL_Event e) { CHECK(SDL_PushEvent(&e)); }

static void key(SDL_EventType type, SDL_Scancode s, bool repeat) {
  SDL_Event e;
  SDL_zero(e);
  e.type = type;
  e.key.scancode = s;
  e.key.repeat = repeat;
  e.key.down = type == SDL_EVENT_KEY_DOWN;
  push(e);
}

/* Whether the n-th record of `out` is [kind, code, value, device]. */
static int is(const uint32_t *out, size_t n, uint32_t kind, uint32_t code, int32_t value, uint32_t device) {
  const uint32_t *r = &out[n * 4];
  return r[0] == kind && r[1] == code && r[2] == (uint32_t)value && r[3] == device;
}

static int windows(void) {
  int count = 0;
  SDL_free(SDL_GetWindows(&count));
  return count;
}

/* Drops whatever the window's creation queued. */
static void drain(void) {
  uint32_t out[64];
  while (plat_poll(out, 64) > 0) {
  }
}

static void before_init(void) {
  uint8_t bytes[16] = {0};
  uint32_t words[8] = {0};
  int16_t samples[2] = {0};
  CHECK(plat_abi_version() == PLAT_ABI_VERSION);
  CHECK(plat_last_error(bytes, sizeof bytes) == 0);
  CHECK(plat_time_ns() == 0);
  CHECK(plat_window_size(words, 8) == PLAT_E_STATE);
  CHECK(plat_poll(words, 8) == 0);
  CHECK(plat_audio_push(samples, 2) == PLAT_E_STATE);
  CHECK(plat_audio_queued_frames() == 0);
  CHECK(plat_set_fullscreen(1) == PLAT_E_STATE);
  plat_shutdown();
}

static void bad_arguments(void) {
  uint8_t message[256];
  CHECK(plat_init(0, 0, 270, TITLE, 9) == PLAT_E_ARG);
  CHECK(plat_init(0, 480, 16385, TITLE, 9) == PLAT_E_ARG);
  CHECK(plat_init(0, 480, 270, NULL, 3) == PLAT_E_ARG);
  CHECK(plat_init(0, 480, 270, TITLE, 256) == PLAT_E_ARG);
  size_t n = plat_last_error(message, sizeof message);
  CHECK(n > 0 && memcmp(message, "plat_init: the title", 20) == 0);
  /* Truncated to the room given. */
  CHECK(plat_last_error(message, 4) == 4 && memcmp(message, "plat", 4) == 0);
  CHECK(plat_last_error(NULL, 4) == 0);
  /* A failed init leaves the platform down. */
  CHECK(plat_poll((uint32_t *)message, 8) == 0);
}

static void events(void) {
  uint32_t out[64];
  CHECK(plat_init(PLAT_NO_AUDIO, 640, 360, TITLE, 9) == PLAT_OK);
  CHECK(plat_init(PLAT_NO_AUDIO, 640, 360, TITLE, 9) == PLAT_E_STATE);
  CHECK(windows() == 1);
  drain();

  key(SDL_EVENT_KEY_DOWN, SDL_SCANCODE_LEFT, false);
  key(SDL_EVENT_KEY_DOWN, SDL_SCANCODE_LEFT, true); /* a repeat: dropped */
  key(SDL_EVENT_KEY_DOWN, SDL_SCANCODE_KP_5, false); /* unmapped: dropped */
  key(SDL_EVENT_KEY_UP, SDL_SCANCODE_LEFT, false);
  key(SDL_EVENT_KEY_DOWN, SDL_SCANCODE_Z, false);
  key(SDL_EVENT_KEY_DOWN, SDL_SCANCODE_0, false);
  key(SDL_EVENT_KEY_DOWN, SDL_SCANCODE_9, false);
  key(SDL_EVENT_KEY_DOWN, SDL_SCANCODE_F12, false);
  key(SDL_EVENT_KEY_DOWN, SDL_SCANCODE_LALT, false);

  SDL_Event e;
  SDL_zero(e);
  e.type = SDL_EVENT_GAMEPAD_BUTTON_DOWN;
  e.gbutton.which = 7;
  e.gbutton.button = SDL_GAMEPAD_BUTTON_RIGHT_SHOULDER;
  push(e);
  e.type = SDL_EVENT_GAMEPAD_BUTTON_UP;
  e.gbutton.button = SDL_GAMEPAD_BUTTON_GUIDE; /* unmapped: dropped */
  push(e);
  SDL_zero(e);
  e.type = SDL_EVENT_GAMEPAD_AXIS_MOTION;
  e.gaxis.which = 7;
  e.gaxis.axis = SDL_GAMEPAD_AXIS_LEFTX;
  e.gaxis.value = -32768;
  push(e);
  e.gaxis.axis = SDL_GAMEPAD_AXIS_RIGHT_TRIGGER;
  e.gaxis.value = 32767;
  push(e);
  SDL_zero(e);
  e.type = SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED;
  e.window.data1 = 1280;
  e.window.data2 = 720;
  push(e);
  SDL_zero(e);
  e.type = SDL_EVENT_WINDOW_FOCUS_LOST;
  push(e);
  SDL_zero(e);
  e.type = SDL_EVENT_QUIT;
  push(e);

  /* Room for five records and a bit: polling stops when the next record wouldn't fit. */
  size_t n = plat_poll(out, 22);
  CHECK(n == 5);
  CHECK(is(out, 0, PLAT_EV_KEY_DOWN, PLAT_KEY_LEFT, 0, 0));
  CHECK(is(out, 1, PLAT_EV_KEY_UP, PLAT_KEY_LEFT, 0, 0));
  CHECK(is(out, 2, PLAT_EV_KEY_DOWN, PLAT_KEY_Z, 0, 0));
  CHECK(is(out, 3, PLAT_EV_KEY_DOWN, PLAT_KEY_0, 0, 0));
  CHECK(is(out, 4, PLAT_EV_KEY_DOWN, PLAT_KEY_9, 0, 0));
  /* The next call returns the rest. */
  n = plat_poll(out, 64);
  CHECK(n == 8);
  CHECK(is(out, 0, PLAT_EV_KEY_DOWN, PLAT_KEY_F12, 0, 0));
  CHECK(is(out, 1, PLAT_EV_KEY_DOWN, PLAT_KEY_LALT, 0, 0));
  CHECK(is(out, 2, PLAT_EV_PAD_DOWN, PLAT_PAD_RSHOULDER, 0, 7));
  CHECK(is(out, 3, PLAT_EV_PAD_AXIS, PLAT_AXIS_LX, -32768, 7));
  CHECK(is(out, 4, PLAT_EV_PAD_AXIS, PLAT_AXIS_RT, 32767, 7));
  CHECK(is(out, 5, PLAT_EV_RESIZE, 1280, 720, 0));
  CHECK(is(out, 6, PLAT_EV_FOCUS, 0, 0, 0));
  CHECK(is(out, 7, PLAT_EV_QUIT, 0, 0, 0));
  CHECK(plat_poll(out, 64) == 0);
  /* No room for one record: nothing is taken. */
  key(SDL_EVENT_KEY_DOWN, SDL_SCANCODE_SPACE, false);
  CHECK(plat_poll(out, 3) == 0);
  CHECK(plat_poll(out, 4) == 1 && is(out, 0, PLAT_EV_KEY_DOWN, PLAT_KEY_SPACE, 0, 0));

  uint32_t size[2] = {0};
  CHECK(plat_window_size(size, 1) == PLAT_E_ARG);
  CHECK(plat_window_size(size, 2) == PLAT_OK && size[0] > 0 && size[1] > 0);
  CHECK(plat_set_fullscreen(1) == PLAT_OK);
  CHECK(plat_set_fullscreen(0) == PLAT_OK);
  uint64_t t = plat_time_ns();
  CHECK(t > 0 && plat_time_ns() >= t);
  /* No audio was asked for: pushes are taken and dropped. */
  int16_t samples[4] = {1, 2, 3, 4};
  CHECK(plat_audio_push(samples, 4) == PLAT_OK && plat_audio_queued_frames() == 0);
  plat_shutdown();
  plat_shutdown();
  CHECK(plat_poll(out, 64) == 0 && plat_time_ns() == 0);
}

static void audio(void) {
  CHECK(plat_init(0, 320, 180, TITLE, 9) == PLAT_OK);
  int16_t samples[960];
  for (int i = 0; i < 960; i++) {
    samples[i] = (int16_t)(i * 31);
  }
  uint32_t before = plat_audio_queued_frames();
  CHECK(plat_audio_push(samples, 3) == PLAT_E_ARG);
  CHECK(plat_audio_push(NULL, 2) == PLAT_E_ARG);
  CHECK(plat_audio_push(samples, 0) == PLAT_OK);
  CHECK(plat_audio_push(samples, 960) == PLAT_OK);
  /* 480 stereo frames went in; the dummy device may already have played some. */
  uint32_t after = plat_audio_queued_frames();
  CHECK(after <= before + 480);
  CHECK(plat_audio_push(samples, 960) == PLAT_OK);
  CHECK(plat_audio_queued_frames() <= after + 480);
  plat_shutdown();
}

static void headless(void) {
  uint32_t size[2] = {0}, out[8];
  /* This test's SDL_VIDEO_DRIVER is dummy, which has no Vulkan surface for headless rendering. */
  CHECK(SDL_SetHintWithPriority(SDL_HINT_VIDEO_DRIVER, "offscreen", SDL_HINT_OVERRIDE));
  CHECK(plat_init(PLAT_HEADLESS, 480, 270, NULL, 0) == PLAT_OK);
  CHECK(strcmp(SDL_GetCurrentVideoDriver(), "offscreen") == 0 && windows() == 0);
  CHECK(plat_window_size(size, 2) == PLAT_OK && size[0] == 480 && size[1] == 270);
  CHECK(plat_set_fullscreen(1) == PLAT_OK);
  int16_t samples[2] = {5, 6};
  CHECK(plat_audio_push(samples, 2) == PLAT_OK && plat_audio_queued_frames() == 0);
  CHECK(plat_poll(out, 8) <= 2);
  plat_shutdown();
  /* The offscreen override ends with shutdown: the next init uses the dummy driver again. */
  CHECK(plat_init(PLAT_NO_AUDIO, 320, 180, TITLE, 9) == PLAT_OK);
  CHECK(strcmp(SDL_GetCurrentVideoDriver(), "dummy") == 0);
  plat_shutdown();
}

/* SDL's error, which can hold any UTF-8, is cut before a character rather than inside it. */
static void utf8_error(void) {
  uint8_t message[256];
  CHECK(SDL_SetHintWithPriority(SDL_HINT_VIDEO_DRIVER, "n\xc3\xbcll", SDL_HINT_OVERRIDE));
  CHECK(plat_init(PLAT_NO_AUDIO, 320, 180, TITLE, 9) == PLAT_E_SDL);
  size_t n = plat_last_error(message, sizeof message);
  const uint8_t *u = memchr(message, 0xc3, n);
  CHECK(n > 0 && memcmp(message, "SDL_Init: ", 10) == 0 && u != NULL);
  if (u != NULL) {
    size_t at = (size_t)(u - message);
    CHECK(plat_last_error(message, at + 1) == at);
    CHECK(plat_last_error(message, at + 2) == at + 2);
  }
  /* SDL_Quit cleared the hint, so the next init works. */
  CHECK(plat_init(PLAT_NO_AUDIO, 320, 180, TITLE, 9) == PLAT_OK);
  plat_shutdown();
}

int main(void) {
  before_init();
  bad_arguments();
  utf8_error();
  events();
  audio();
  headless();
  if (failures) {
    fprintf(stderr, "%d failed\n", failures);
    return 1;
  }
  printf("ok\n");
  return 0;
}
