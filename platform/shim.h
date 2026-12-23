/* Copyright 2026 Hopline Private Limited
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * The whole ABI between the proved engine and the C platform layer: specs/0008-platform.md, "platform/shim.h".
 * The block from PLAT_ABI_VERSION to plat_gpu_init_times is the spec's, verbatim; the codes below it are the spec's
 * prose as constants. All integers are fixed-width, a Rattle slice is (const T *ptr, size_t len), no struct crosses
 * the ABI by value, and nothing calls back into Rattle. Every function is safe to call in any order: before plat_init
 * they return PLAT_E_STATE (or 0). There are no file functions: Rattle's std::fs does file IO.
 */
#ifndef MIMESIS_PLATFORM_SHIM_H
#define MIMESIS_PLATFORM_SHIM_H

#include <stddef.h>
#include <stdint.h>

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

/* Event kinds. plat_poll writes events as 4 x u32: [kind, code, value (i32 bits), device]. The keyboard's device is
 * 0, a gamepad's its SDL_JoystickID. Key repeats and unmapped keys are dropped. */
enum { PLAT_EV_KEY_DOWN = 1, PLAT_EV_KEY_UP = 2, PLAT_EV_PAD_DOWN = 3, PLAT_EV_PAD_UP = 4,
       PLAT_EV_PAD_AXIS = 5,    /* value -32768..32767, triggers 0..32767 */
       PLAT_EV_PAD_ADDED = 6, PLAT_EV_PAD_REMOVED = 7, PLAT_EV_QUIT = 8,
       PLAT_EV_RESIZE = 9,      /* code = w, value = h */
       PLAT_EV_FOCUS = 10 };    /* value 0/1 */

/* Key codes, from SDL scancodes (layout-independent) */
enum { PLAT_KEY_LEFT = 1, PLAT_KEY_RIGHT = 2, PLAT_KEY_UP = 3, PLAT_KEY_DOWN = 4, PLAT_KEY_SPACE = 5,
       PLAT_KEY_RETURN = 6, PLAT_KEY_ESCAPE = 7, PLAT_KEY_TAB = 8, PLAT_KEY_BACKSPACE = 9, PLAT_KEY_LSHIFT = 10,
       PLAT_KEY_LCTRL = 11, PLAT_KEY_LALT = 12,
       PLAT_KEY_A = 13, PLAT_KEY_B = 14, PLAT_KEY_C = 15, PLAT_KEY_D = 16, PLAT_KEY_E = 17, PLAT_KEY_F = 18,
       PLAT_KEY_G = 19, PLAT_KEY_H = 20, PLAT_KEY_I = 21, PLAT_KEY_J = 22, PLAT_KEY_K = 23, PLAT_KEY_L = 24,
       PLAT_KEY_M = 25, PLAT_KEY_N = 26, PLAT_KEY_O = 27, PLAT_KEY_P = 28, PLAT_KEY_Q = 29, PLAT_KEY_R = 30,
       PLAT_KEY_S = 31, PLAT_KEY_T = 32, PLAT_KEY_U = 33, PLAT_KEY_V = 34, PLAT_KEY_W = 35, PLAT_KEY_X = 36,
       PLAT_KEY_Y = 37, PLAT_KEY_Z = 38,
       PLAT_KEY_0 = 39, PLAT_KEY_1 = 40, PLAT_KEY_2 = 41, PLAT_KEY_3 = 42, PLAT_KEY_4 = 43, PLAT_KEY_5 = 44,
       PLAT_KEY_6 = 45, PLAT_KEY_7 = 46, PLAT_KEY_8 = 47, PLAT_KEY_9 = 48,
       PLAT_KEY_F1 = 49, PLAT_KEY_F2 = 50, PLAT_KEY_F3 = 51, PLAT_KEY_F4 = 52, PLAT_KEY_F5 = 53, PLAT_KEY_F6 = 54,
       PLAT_KEY_F7 = 55, PLAT_KEY_F8 = 56, PLAT_KEY_F9 = 57, PLAT_KEY_F10 = 58, PLAT_KEY_F11 = 59,
       PLAT_KEY_F12 = 60 };

/* Gamepad buttons */
enum { PLAT_PAD_SOUTH = 1, PLAT_PAD_EAST = 2, PLAT_PAD_WEST = 3, PLAT_PAD_NORTH = 4, PLAT_PAD_BACK = 5,
       PLAT_PAD_START = 6, PLAT_PAD_LSHOULDER = 7, PLAT_PAD_RSHOULDER = 8, PLAT_PAD_DPAD_UP = 9,
       PLAT_PAD_DPAD_DOWN = 10, PLAT_PAD_DPAD_LEFT = 11, PLAT_PAD_DPAD_RIGHT = 12, PLAT_PAD_LSTICK = 13,
       PLAT_PAD_RSTICK = 14 };

/* Gamepad axes */
enum { PLAT_AXIS_LX = 1, PLAT_AXIS_LY = 2, PLAT_AXIS_RX = 3, PLAT_AXIS_RY = 4, PLAT_AXIS_LT = 5, PLAT_AXIS_RT = 6 };

#endif
