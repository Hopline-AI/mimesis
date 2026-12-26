/* Copyright 2026 Hopline Private Limited
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * Writes the accepting gpu_cmd frame of gpu_cmd_frame.h to stdout: the fixture of //platform/tools:gpu_cmd_dump.
 */
#include <stdio.h>

#include "platform/tests/gpu_cmd_frame.h"

int main(void) {
  gc_buf w;
  gc_frame(&w, GC_ACCEPT);
  int ok = fwrite(w.b, 1, w.n, stdout) == w.n && fflush(stdout) == 0;
  free(w.b);
  return ok ? 0 : 1;
}
