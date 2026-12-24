/* Copyright 2026 Hopline Private Limited
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * Links shim_null, so every function in platform/shim.h has to be defined, and checks what each returns: the ABI
 * version, and PLAT_E_STATE or 0 from the rest, as before plat_init.
 */
#include <stdio.h>

#include "platform/shim.h"

static int failures;
#define CHECK(cond) \
  do { if (!(cond)) { fprintf(stderr, "FAIL: %s\n", #cond); failures++; } } while (0)

int main(void) {
  uint8_t bytes[16] = {0};
  uint32_t words[8] = {0};
  uint64_t times[2] = {0};
  int16_t samples[2] = {0};

  /* The Rattle side (engine/platform_ffi) declares version 1: change both together. */
  CHECK(plat_abi_version() == 1u);
  CHECK(plat_init(PLAT_HEADLESS | PLAT_NO_AUDIO, 480, 270, bytes, 4) == PLAT_E_STATE);
  plat_shutdown();
  CHECK(plat_last_error(bytes, sizeof bytes) == 0);
  CHECK(plat_time_ns() == 0);
  CHECK(plat_window_size(words, 2) == PLAT_E_STATE);
  CHECK(plat_poll(words, 8) == 0);
  CHECK(plat_audio_push(samples, 2) == PLAT_E_STATE);
  CHECK(plat_audio_queued_frames() == 0);
  CHECK(plat_set_fullscreen(1) == PLAT_E_STATE);
  CHECK(plat_gpu_set_internal_size(480, 270) == PLAT_E_STATE);
  CHECK(plat_gpu_submit(bytes, sizeof bytes) == PLAT_E_STATE);
  CHECK(plat_gpu_readback(bytes, sizeof bytes) == PLAT_E_STATE);
  CHECK(plat_gpu_driver_info(bytes, sizeof bytes) == 0);
  CHECK(plat_gpu_init_times(times, 2) == PLAT_E_STATE);
  if (failures == 0) printf("abi_test: ok\n");
  return failures != 0;
}
