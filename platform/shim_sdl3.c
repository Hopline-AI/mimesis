/* Copyright 2026 Hopline Private Limited
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * The SDL3 platform: window, fullscreen, keyboard and gamepad events, time and push-only audio, for every function in
 * platform/shim.h but the plat_gpu_* ones, which are in gpu_sdl.c (specs/0008-platform.md). There is no file IO here:
 * the engine reads and watches files with Rattle's std::fs and inotify. State lives in one static, so the engine calls
 * this from one thread.
 */
#include <string.h>

#include <SDL3/SDL.h>

#include "platform/gpu_sdl.h"
#include "platform/shim.h"

/* Event records are 4 words; at most this many gamepads are open at once. */
#define WORDS 4u
#define MAX_PADS 4
#define MAX_TITLE 255u
#define MAX_SIDE 16384u
#define MAX_HEADLESS_W 1920u /* the largest internal size */
#define MAX_HEADLESS_H 1080u

static struct {
  int up;
  uint32_t flags;
  uint32_t width, height;
  SDL_Window *window;
  SDL_AudioStream *audio;
  SDL_Gamepad *pads[MAX_PADS];
  char error[256];
} plat;

/* Keeps `message`, and SDL's error after it when `sdl` is set, for plat_last_error. */
static int32_t fail(int32_t code, const char *message, int sdl) {
  if (sdl) {
    SDL_snprintf(plat.error, sizeof plat.error, "%s: %s", message, SDL_GetError());
  } else {
    SDL_snprintf(plat.error, sizeof plat.error, "%s", message);
  }
  return code;
}

int32_t plat_sdl_fail(int32_t code, const char *message, int sdl) { return fail(code, message, sdl); }

uint32_t plat_abi_version(void) { return PLAT_ABI_VERSION; }

void plat_shutdown(void) {
  if (!plat.up) {
    return;
  }
  gpu_sdl_shutdown();
  if (plat.audio) {
    SDL_DestroyAudioStream(plat.audio);
  }
  for (int i = 0; i < MAX_PADS; i++) {
    if (plat.pads[i]) {
      SDL_CloseGamepad(plat.pads[i]);
    }
  }
  if (plat.window) {
    SDL_DestroyWindow(plat.window);
  }
  /* SDL_Quit also clears hints, so headless's offscreen driver doesn't outlive it. */
  SDL_Quit();
  char error[sizeof plat.error];
  memcpy(error, plat.error, sizeof error);
  memset(&plat, 0, sizeof plat);
  memcpy(plat.error, error, sizeof error);
}

int32_t plat_init(uint32_t flags, uint32_t width, uint32_t height, const uint8_t *title, size_t title_len) {
  if (plat.up) {
    return fail(PLAT_E_STATE, "plat_init: already initialised", 0);
  }
  if (width == 0 || height == 0 || width > MAX_SIDE || height > MAX_SIDE) {
    return fail(PLAT_E_ARG, "plat_init: width and height must be 1..16384", 0);
  }
  if (title_len > MAX_TITLE || (title == NULL && title_len > 0)) {
    return fail(PLAT_E_ARG, "plat_init: the title must be at most 255 bytes", 0);
  }
  int headless = (flags & PLAT_HEADLESS) != 0;
  if (headless && (width > MAX_HEADLESS_W || height > MAX_HEADLESS_H)) {
    return fail(PLAT_E_ARG, "plat_init: headless renders at its size, which must be at most 1920x1080", 0);
  }
  /* SDL_GPU's Vulkan backend needs a video driver even with no window, so headless runs use the offscreen one, unless
   * SDL_VIDEO_DRIVER names another; then the GPU check below says why that fails. */
  if (headless) {
    SDL_SetHintWithPriority(SDL_HINT_VIDEO_DRIVER, "offscreen", SDL_HINT_NORMAL);
  }
  SDL_InitFlags want = SDL_INIT_VIDEO | (headless ? 0 : SDL_INIT_GAMEPAD);
  if (!SDL_Init(want)) {
    int32_t code = fail(PLAT_E_SDL, "SDL_Init", 1);
    SDL_Quit();
    return code;
  }
  plat.up = 1;
  plat.flags = flags;
  plat.width = width;
  plat.height = height;
  if (!headless) {
    char name[MAX_TITLE + 1];
    if (title_len > 0) {
      memcpy(name, title, title_len);
    }
    name[title_len] = 0;
    plat.window = SDL_CreateWindow(name, (int)width, (int)height, SDL_WINDOW_RESIZABLE);
    if (!plat.window) {
      int32_t code = fail(PLAT_E_SDL, "SDL_CreateWindow", 1);
      plat_shutdown();
      return code;
    }
  }
  /* No sound device is not fatal: the game runs silent, as headless, and plat_last_error says why. */
  if (!headless && !(flags & PLAT_NO_AUDIO)) {
    SDL_AudioSpec spec = {SDL_AUDIO_S16, 2, 48000};
    if (!SDL_InitSubSystem(SDL_INIT_AUDIO)) {
      fail(PLAT_OK, "audio is off: SDL_InitSubSystem", 1);
    } else {
      plat.audio = SDL_OpenAudioDeviceStream(SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, &spec, NULL, NULL);
      if (!plat.audio) {
        fail(PLAT_OK, "audio is off: SDL_OpenAudioDeviceStream", 1);
      } else if (!SDL_ResumeAudioStreamDevice(plat.audio)) {
        fail(PLAT_OK, "audio is off: SDL_ResumeAudioStreamDevice", 1);
        SDL_DestroyAudioStream(plat.audio);
        plat.audio = NULL;
      }
    }
  }
  /* A window without a GPU still works, as one without sound does; headless runs exist to render, so they fail. */
  if (!gpu_sdl_init(plat.window, flags, width, height) && headless) {
    const char *driver = SDL_GetCurrentVideoDriver();
    if (driver && strcmp(driver, "offscreen") != 0) {
      char reason[sizeof plat.error];
      memcpy(reason, plat.error, sizeof reason);
      SDL_snprintf(plat.error, sizeof plat.error, "plat_init: headless needs SDL_VIDEO_DRIVER=offscreen, not %s; %s",
                   driver, reason);
    }
    plat_shutdown();
    return PLAT_E_GPU;
  }
  return PLAT_OK;
}

size_t plat_last_error(uint8_t *dst, size_t dst_len) {
  if (dst == NULL) {
    return 0;
  }
  size_t len = strlen(plat.error), n = len < dst_len ? len : dst_len;
  /* Cut before a UTF-8 continuation byte, so what is written stays UTF-8. */
  while (n > 0 && n < len && ((uint8_t)plat.error[n] & 0xC0) == 0x80) {
    n--;
  }
  memcpy(dst, plat.error, n);
  return n;
}

uint64_t plat_time_ns(void) { return plat.up ? SDL_GetTicksNS() : 0; }

int32_t plat_window_size(uint32_t *out, size_t out_len) {
  if (!plat.up) {
    return PLAT_E_STATE;
  }
  if (out == NULL || out_len < 2) {
    return fail(PLAT_E_ARG, "plat_window_size: out needs 2 words", 0);
  }
  if (!plat.window) {
    out[0] = plat.width;
    out[1] = plat.height;
    return PLAT_OK;
  }
  int w = 0, h = 0;
  if (!SDL_GetWindowSizeInPixels(plat.window, &w, &h)) {
    return fail(PLAT_E_SDL, "SDL_GetWindowSizeInPixels", 1);
  }
  out[0] = (uint32_t)w;
  out[1] = (uint32_t)h;
  return PLAT_OK;
}

/* PLAT_KEY_* for an SDL scancode, or 0 for a key the engine doesn't map. */
static uint32_t key_code(SDL_Scancode s) {
  if (s >= SDL_SCANCODE_A && s <= SDL_SCANCODE_Z) {
    return PLAT_KEY_A + (uint32_t)(s - SDL_SCANCODE_A);
  }
  if (s >= SDL_SCANCODE_1 && s <= SDL_SCANCODE_9) {
    return PLAT_KEY_1 + (uint32_t)(s - SDL_SCANCODE_1);
  }
  if (s >= SDL_SCANCODE_F1 && s <= SDL_SCANCODE_F12) {
    return PLAT_KEY_F1 + (uint32_t)(s - SDL_SCANCODE_F1);
  }
  switch (s) {
    case SDL_SCANCODE_LEFT: return PLAT_KEY_LEFT;
    case SDL_SCANCODE_RIGHT: return PLAT_KEY_RIGHT;
    case SDL_SCANCODE_UP: return PLAT_KEY_UP;
    case SDL_SCANCODE_DOWN: return PLAT_KEY_DOWN;
    case SDL_SCANCODE_SPACE: return PLAT_KEY_SPACE;
    case SDL_SCANCODE_RETURN: return PLAT_KEY_RETURN;
    case SDL_SCANCODE_ESCAPE: return PLAT_KEY_ESCAPE;
    case SDL_SCANCODE_TAB: return PLAT_KEY_TAB;
    case SDL_SCANCODE_BACKSPACE: return PLAT_KEY_BACKSPACE;
    case SDL_SCANCODE_LSHIFT: return PLAT_KEY_LSHIFT;
    case SDL_SCANCODE_LCTRL: return PLAT_KEY_LCTRL;
    case SDL_SCANCODE_LALT: return PLAT_KEY_LALT;
    case SDL_SCANCODE_0: return PLAT_KEY_0;
    default: return 0;
  }
}

/* PLAT_PAD_* for an SDL gamepad button, or 0. */
static uint32_t pad_code(int b) {
  switch (b) {
    case SDL_GAMEPAD_BUTTON_SOUTH: return PLAT_PAD_SOUTH;
    case SDL_GAMEPAD_BUTTON_EAST: return PLAT_PAD_EAST;
    case SDL_GAMEPAD_BUTTON_WEST: return PLAT_PAD_WEST;
    case SDL_GAMEPAD_BUTTON_NORTH: return PLAT_PAD_NORTH;
    case SDL_GAMEPAD_BUTTON_BACK: return PLAT_PAD_BACK;
    case SDL_GAMEPAD_BUTTON_START: return PLAT_PAD_START;
    case SDL_GAMEPAD_BUTTON_LEFT_SHOULDER: return PLAT_PAD_LSHOULDER;
    case SDL_GAMEPAD_BUTTON_RIGHT_SHOULDER: return PLAT_PAD_RSHOULDER;
    case SDL_GAMEPAD_BUTTON_DPAD_UP: return PLAT_PAD_DPAD_UP;
    case SDL_GAMEPAD_BUTTON_DPAD_DOWN: return PLAT_PAD_DPAD_DOWN;
    case SDL_GAMEPAD_BUTTON_DPAD_LEFT: return PLAT_PAD_DPAD_LEFT;
    case SDL_GAMEPAD_BUTTON_DPAD_RIGHT: return PLAT_PAD_DPAD_RIGHT;
    case SDL_GAMEPAD_BUTTON_LEFT_STICK: return PLAT_PAD_LSTICK;
    case SDL_GAMEPAD_BUTTON_RIGHT_STICK: return PLAT_PAD_RSTICK;
    default: return 0;
  }
}

/* PLAT_AXIS_* for an SDL gamepad axis, or 0. */
static uint32_t axis_code(int a) {
  switch (a) {
    case SDL_GAMEPAD_AXIS_LEFTX: return PLAT_AXIS_LX;
    case SDL_GAMEPAD_AXIS_LEFTY: return PLAT_AXIS_LY;
    case SDL_GAMEPAD_AXIS_RIGHTX: return PLAT_AXIS_RX;
    case SDL_GAMEPAD_AXIS_RIGHTY: return PLAT_AXIS_RY;
    case SDL_GAMEPAD_AXIS_LEFT_TRIGGER: return PLAT_AXIS_LT;
    case SDL_GAMEPAD_AXIS_RIGHT_TRIGGER: return PLAT_AXIS_RT;
    default: return 0;
  }
}

static void pad_added(SDL_JoystickID id) {
  int free_slot = -1;
  for (int i = 0; i < MAX_PADS; i++) {
    if (plat.pads[i] && SDL_GetGamepadID(plat.pads[i]) == id) {
      return;
    }
    if (!plat.pads[i] && free_slot < 0) {
      free_slot = i;
    }
  }
  if (free_slot >= 0) {
    plat.pads[free_slot] = SDL_OpenGamepad(id);
  }
}

static void pad_removed(SDL_JoystickID id) {
  for (int i = 0; i < MAX_PADS; i++) {
    if (plat.pads[i] && SDL_GetGamepadID(plat.pads[i]) == id) {
      SDL_CloseGamepad(plat.pads[i]);
      plat.pads[i] = NULL;
    }
  }
}

/* The record for `e` in `r`; 0 if the engine doesn't see it. */
static int record(const SDL_Event *e, uint32_t r[WORDS]) {
  r[0] = r[1] = r[2] = r[3] = 0;
  switch (e->type) {
    case SDL_EVENT_KEY_DOWN:
    case SDL_EVENT_KEY_UP:
      if (e->key.repeat || (r[1] = key_code(e->key.scancode)) == 0) {
        return 0;
      }
      r[0] = e->type == SDL_EVENT_KEY_DOWN ? PLAT_EV_KEY_DOWN : PLAT_EV_KEY_UP;
      return 1;
    case SDL_EVENT_GAMEPAD_BUTTON_DOWN:
    case SDL_EVENT_GAMEPAD_BUTTON_UP:
      if ((r[1] = pad_code(e->gbutton.button)) == 0) {
        return 0;
      }
      r[0] = e->type == SDL_EVENT_GAMEPAD_BUTTON_DOWN ? PLAT_EV_PAD_DOWN : PLAT_EV_PAD_UP;
      r[3] = e->gbutton.which;
      return 1;
    case SDL_EVENT_GAMEPAD_AXIS_MOTION:
      if ((r[1] = axis_code(e->gaxis.axis)) == 0) {
        return 0;
      }
      r[0] = PLAT_EV_PAD_AXIS;
      r[2] = (uint32_t)(int32_t)e->gaxis.value;
      r[3] = e->gaxis.which;
      return 1;
    case SDL_EVENT_GAMEPAD_ADDED:
      pad_added(e->gdevice.which);
      r[0] = PLAT_EV_PAD_ADDED;
      r[3] = e->gdevice.which;
      return 1;
    case SDL_EVENT_GAMEPAD_REMOVED:
      pad_removed(e->gdevice.which);
      r[0] = PLAT_EV_PAD_REMOVED;
      r[3] = e->gdevice.which;
      return 1;
    case SDL_EVENT_QUIT:
      r[0] = PLAT_EV_QUIT;
      return 1;
    case SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED:
      r[0] = PLAT_EV_RESIZE;
      r[1] = (uint32_t)e->window.data1;
      r[2] = (uint32_t)e->window.data2;
      return 1;
    case SDL_EVENT_WINDOW_FOCUS_GAINED:
    case SDL_EVENT_WINDOW_FOCUS_LOST:
      r[0] = PLAT_EV_FOCUS;
      r[2] = e->type == SDL_EVENT_WINDOW_FOCUS_GAINED;
      return 1;
    default:
      return 0;
  }
}

size_t plat_poll(uint32_t *out, size_t out_len) {
  if (!plat.up || out == NULL) {
    return 0;
  }
  size_t room = out_len / WORDS, n = 0;
  SDL_PumpEvents();
  /* Takes one event at a time while a record fits, so the rest stay in SDL's queue for the next call. */
  SDL_Event e;
  while (n < room && SDL_PeepEvents(&e, 1, SDL_GETEVENT, SDL_EVENT_FIRST, SDL_EVENT_LAST) == 1) {
    if (record(&e, &out[n * WORDS])) {
      n++;
    }
  }
  return n;
}

int32_t plat_audio_push(const int16_t *samples, size_t len) {
  if (!plat.up) {
    return PLAT_E_STATE;
  }
  if (len % 2 != 0 || (samples == NULL && len > 0) || len > (size_t)SDL_MAX_SINT32 / sizeof *samples) {
    return fail(PLAT_E_ARG, "plat_audio_push: len must be even, stereo frames of s16", 0);
  }
  if (!plat.audio || len == 0) {
    return PLAT_OK;
  }
  if (!SDL_PutAudioStreamData(plat.audio, samples, (int)(len * sizeof *samples))) {
    return fail(PLAT_E_SDL, "SDL_PutAudioStreamData", 1);
  }
  return PLAT_OK;
}

uint32_t plat_audio_queued_frames(void) {
  if (!plat.up || !plat.audio) {
    return 0;
  }
  int bytes = SDL_GetAudioStreamQueued(plat.audio);
  return bytes > 0 ? (uint32_t)bytes / 4u : 0;
}

int32_t plat_set_fullscreen(uint32_t on) {
  if (!plat.up) {
    return PLAT_E_STATE;
  }
  if (!plat.window) {
    return PLAT_OK;
  }
  /* A NULL mode is borderless fullscreen at the desktop's size. */
  if (!SDL_SetWindowFullscreenMode(plat.window, NULL) || !SDL_SetWindowFullscreen(plat.window, on != 0)) {
    return fail(PLAT_E_SDL, "SDL_SetWindowFullscreen", 1);
  }
  return PLAT_OK;
}
