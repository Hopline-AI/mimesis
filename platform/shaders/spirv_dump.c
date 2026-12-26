/* Copyright 2026 Hopline Private Limited
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * spirv_dump DIR: writes each module of spirv.h to DIR/<name>.spv and prints how many there are, so spirv_val_test
 * checks the bytes the executor will hand to SDL_GPU. Fails if a module isn't 4-byte aligned.
 */
#include <stdio.h>

#include "platform/shaders/spirv.h"

int main(int argc, char **argv) {
  if (argc != 2) {
    fprintf(stderr, "usage: spirv_dump DIR\n");
    return 2;
  }
  size_t n = sizeof spirv_modules / sizeof *spirv_modules;
  for (size_t i = 0; i < n; i++) {
    char path[4096];
    snprintf(path, sizeof path, "%s/%s.spv", argv[1], spirv_modules[i].name);
    if ((uintptr_t)spirv_modules[i].code % 4 != 0) {
      fprintf(stderr, "%s: not 4-byte aligned\n", spirv_modules[i].name);
      return 1;
    }
    FILE *f = fopen(path, "wb");
    if (!f || fwrite(spirv_modules[i].code, 1, spirv_modules[i].len, f) != spirv_modules[i].len || fclose(f) != 0) {
      perror(path);
      return 1;
    }
  }
  printf("%zu\n", n);
  return 0;
}
