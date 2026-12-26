/* Copyright 2026 Hopline Private Limited
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * Between shim_sdl3.c and gpu_sdl.c; not part of the ABI in platform/shim.h.
 */
#ifndef MIMESIS_PLATFORM_GPU_SDL_H
#define MIMESIS_PLATFORM_GPU_SDL_H

#include <stdint.h>

#include <SDL3/SDL.h>

/* plat_init calls this last, with its window (NULL when headless). It creates the device and the pipelines; when it
 * can't, plat_init still succeeds and every plat_gpu_* function returns PLAT_E_GPU with the reason. */
void gpu_sdl_init(SDL_Window *window, uint32_t flags);
/* plat_shutdown calls this first, before it destroys the window. */
void gpu_sdl_shutdown(void);
/* The scene depth target's format, for the tests; SDL_GPU_TEXTUREFORMAT_INVALID when there is none. */
SDL_GPUTextureFormat gpu_sdl_depth_format(void);

/* shim_sdl3.c: keeps `message`, and SDL's error after it when `sdl` is set, for plat_last_error; returns `code`. */
int32_t plat_sdl_fail(int32_t code, const char *message, int sdl);

#endif
