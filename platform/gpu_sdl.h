/* Copyright 2026 Hopline Private Limited
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * Between shim_sdl3.c and gpu_sdl.c; not part of the ABI in platform/shim.h.
 */
#ifndef MIMESIS_PLATFORM_GPU_SDL_H
#define MIMESIS_PLATFORM_GPU_SDL_H

#include <stdint.h>

#include <SDL3/SDL.h>

/* plat_init calls this last, with its window (NULL when headless) and size. It creates the device, the pipelines and
 * the targets: at 480x270 for a window, at the init size headless. It returns 0 when it can't; then every plat_gpu_*
 * function returns PLAT_E_GPU with the reason, which plat_last_error also has. */
int gpu_sdl_init(SDL_Window *window, uint32_t flags, uint32_t width, uint32_t height);
/* plat_shutdown calls this first, before it destroys the window. */
void gpu_sdl_shutdown(void);
/* Where an internal-size frame (iw × ih) goes in a ww × wh window: out = x, y, w, h. The largest integer scale that
 * fits, centred; when the window is smaller than the frame, the largest size of the frame's shape that fits. */
void gpu_sdl_letterbox(uint32_t iw, uint32_t ih, uint32_t ww, uint32_t wh, uint32_t out[4]);
/* The scene depth target's format, for the tests; SDL_GPU_TEXTUREFORMAT_INVALID when there is none. */
SDL_GPUTextureFormat gpu_sdl_depth_format(void);

/* shim_sdl3.c: keeps `message`, and SDL's error after it when `sdl` is set, for plat_last_error; returns `code`. */
int32_t plat_sdl_fail(int32_t code, const char *message, int sdl);

#endif
