/* Copyright 2026 Hopline Private Limited
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * The null platform: every plat_* function does nothing and returns PLAT_E_STATE or 0, as before plat_init.
 * Link tests and headless binaries that need neither SDL3 nor Vulkan link it (specs/0008-platform.md).
 */
#include "platform/shim.h"

#pragma GCC diagnostic ignored "-Wunused-parameter"

uint32_t plat_abi_version(void) { return PLAT_ABI_VERSION; }
int32_t plat_init(uint32_t flags, uint32_t width, uint32_t height, const uint8_t *title, size_t title_len) {
  return PLAT_E_STATE;
}
void plat_shutdown(void) {}
size_t plat_last_error(uint8_t *dst, size_t dst_len) { return 0; }
uint64_t plat_time_ns(void) { return 0; }
int32_t plat_window_size(uint32_t *out, size_t out_len) { return PLAT_E_STATE; }
size_t plat_poll(uint32_t *out, size_t out_len) { return 0; }
int32_t plat_audio_push(const int16_t *samples, size_t len) { return PLAT_E_STATE; }
uint32_t plat_audio_queued_frames(void) { return 0; }
int32_t plat_set_fullscreen(uint32_t on) { return PLAT_E_STATE; }
int32_t plat_gpu_set_internal_size(uint32_t w, uint32_t h) { return PLAT_E_STATE; }
int32_t plat_gpu_submit(const uint8_t *cmds, size_t len) { return PLAT_E_STATE; }
int32_t plat_gpu_readback(uint8_t *dst, size_t dst_len) { return PLAT_E_STATE; }
size_t plat_gpu_driver_info(uint8_t *dst, size_t dst_len) { return 0; }
int32_t plat_gpu_init_times(uint64_t *out, size_t out_len) { return PLAT_E_STATE; }
