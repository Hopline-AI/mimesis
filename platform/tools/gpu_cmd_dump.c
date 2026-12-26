/* Copyright 2026 Hopline Private Limited
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * gpu_cmd_dump FILE: prints a gpu_cmd buffer as text, one line per record with its byte offset, then a line per item
 * (vertex, quad, line, spot). It checks the buffer with gpu_cmd_validate first, against an empty registry, and on a
 * fault prints only the fault to stderr and exits 1. Floats print with 9 significant digits, so they read back exact;
 * texels print as their FNV-1a 64 hash. Exit 2 is a usage or file error.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "platform/gpu_cmd.h"

static const uint8_t *buf;

static uint32_t u32_at(size_t at) {
  return (uint32_t)buf[at] | (uint32_t)buf[at + 1] << 8 | (uint32_t)buf[at + 2] << 16 | (uint32_t)buf[at + 3] << 24;
}

static float f32_at(size_t at) {
  uint32_t v = u32_at(at);
  float f;
  memcpy(&f, &v, sizeof f);
  return f;
}

/* `n` floats from `at`, each after a space. */
static void floats(size_t at, int n) {
  for (int i = 0; i < n; i++) {
    printf(" %.9g", (double)f32_at(at + 4u * (size_t)i));
  }
}

static void vertices(size_t at, uint32_t count) {
  for (uint32_t v = 0; v < count; v++, at += GPU_CMD_VERTEX_SIZE) {
    printf("  vertex %u pos", v);
    floats(at, 3);
    printf(" uv");
    floats(at + 12, 2);
    printf(" normal %d %d %d %d color 0x%08X\n", (int8_t)buf[at + 20], (int8_t)buf[at + 21], (int8_t)buf[at + 22],
           (int8_t)buf[at + 23], u32_at(at + 24));
  }
}

static void uniforms(size_t w) {
  static const struct { const char *name; uint32_t word; int n; } blocks[] = {
      {"view_proj", GPU_CMD_FU_VIEW_PROJ, 16}, {"inv_view_proj", GPU_CMD_FU_INV_VIEW_PROJ, 16},
      {"camera_pos", GPU_CMD_FU_CAMERA_POS, 3}, {"time_s", GPU_CMD_FU_TIME_S, 1},
      {"ambient", GPU_CMD_FU_AMBIENT, 3},       {"sun_dir", GPU_CMD_FU_SUN_DIR, 3},
      {"sun_color", GPU_CMD_FU_SUN_COLOR, 3},   {"fog_color", GPU_CMD_FU_FOG_COLOR, 3},
      {"fog_start", GPU_CMD_FU_FOG_START, 1},   {"fog_end", GPU_CMD_FU_FOG_END, 1},
  };
  for (size_t i = 0; i < sizeof blocks / sizeof *blocks; i++) {
    printf("  %s", blocks[i].name);
    floats(w + 4u * blocks[i].word, blocks[i].n);
    printf("\n");
  }
  uint32_t spots = u32_at(w + 4u * GPU_CMD_FU_SPOT_COUNT);
  printf("  fog_on %u spot_count %u\n", u32_at(w + 4u * GPU_CMD_FU_FOG_ON), spots);
  for (uint32_t s = 0; s < spots; s++) {
    size_t at = w + 4u * (GPU_CMD_FU_SPOTS + GPU_CMD_FU_SPOT_WORDS * s);
    printf("  spot %u pos", s);
    floats(at, 3);
    printf(" range");
    floats(at + 12, 1);
    printf(" dir");
    floats(at + 16, 3);
    printf(" cos_outer");
    floats(at + 28, 1);
    printf(" color");
    floats(at + 32, 3);
    printf(" cos_inner");
    floats(at + 44, 1);
    printf("\n");
  }
}

static void record(size_t at, uint16_t op, uint16_t flags, uint32_t size) {
  size_t p = at + GPU_CMD_RECORD_HEADER_SIZE;
  printf("@%zu %s", at, gpu_cmd_op_name(op));
  switch (op) {
    case GPU_CMD_OP_MESH_CREATE: {
      uint32_t count = u32_at(p + 4), indices = u32_at(p + 8);
      printf(" handle 0x%X vertices %u indices %u\n", u32_at(p), count, indices);
      vertices(p + 12, count);
      size_t i = p + 12 + (size_t)count * GPU_CMD_VERTEX_SIZE;
      printf("  indices");
      for (uint32_t k = 0; k < indices; k++) {
        printf(" %u", (unsigned)(buf[i + 2 * k] | buf[i + 2 * k + 1] << 8));
      }
      printf("\n");
      return;
    }
    case GPU_CMD_OP_TEXTURE_CREATE: {
      uint64_t hash = 0xCBF29CE484222325u;
      for (size_t i = p + 8; i < at + size; i++) {
        hash = (hash ^ buf[i]) * 0x100000001B3u;
      }
      printf(" handle 0x%X size %ux%u texels fnv1a64 0x%016llX\n", u32_at(p), u32_at(p + 4) & 0xFFFFu,
             u32_at(p + 4) >> 16, (unsigned long long)hash);
      return;
    }
    case GPU_CMD_OP_DESTROY: {
      static const char *const kinds[] = {"mesh", "texture", "material"};
      printf(" %s 0x%X\n", kinds[flags], u32_at(p));
      return;
    }
    case GPU_CMD_OP_MATERIAL_SET:
      printf(" handle 0x%X texture 0x%X base_color 0x%08X emissive 0x%08X flags 0x%X\n", u32_at(p), u32_at(p + 4),
             u32_at(p + 8), u32_at(p + 12), u32_at(p + 16));
      return;
    case GPU_CMD_OP_PALETTE_SET:
      printf(" count %u colors", u32_at(p));
      for (uint32_t i = 0; i < u32_at(p); i++) {
        printf(" 0x%08X", u32_at(p + 4 + 4u * i));
      }
      printf("\n");
      return;
    case GPU_CMD_OP_FRAME_UNIFORMS:
      printf("\n");
      uniforms(p);
      return;
    case GPU_CMD_OP_PASS_BEGIN:
      printf(" pass %u clear_color 0x%08X clear_flags 0x%X\n", u32_at(p), u32_at(p + 4), u32_at(p + 8));
      return;
    case GPU_CMD_OP_DRAW_SKY:
      printf(" zenith 0x%08X mid 0x%08X horizon 0x%08X\n", u32_at(p), u32_at(p + 4), u32_at(p + 8));
      return;
    case GPU_CMD_OP_DRAW_MESH:
      printf(" mesh 0x%X material 0x%X first_index %u index_count %u tint 0x%08X flags 0x%X\n  model", u32_at(p),
             u32_at(p + 4), u32_at(p + 8), u32_at(p + 12), u32_at(p + 16), u32_at(p + 20));
      floats(p + 24, 16);
      printf("\n");
      return;
    case GPU_CMD_OP_DRAW_QUADS: {
      uint32_t count = u32_at(p + 8);
      printf(" texture 0x%X space %u count %u\n", u32_at(p), u32_at(p + 4), count);
      for (uint32_t q = 0; q < count; q++) {
        size_t i = p + 12 + 4u * GPU_CMD_QUAD_WORDS * q;
        printf("  quad %u xyz", q);
        floats(i, 3);
        printf(" wh");
        floats(i + 12, 2);
        printf(" uv0 %u,%u uv1 %u,%u color 0x%08X\n", u32_at(i + 20) & 0xFFFFu, u32_at(i + 20) >> 16,
               u32_at(i + 24) & 0xFFFFu, u32_at(i + 24) >> 16, u32_at(i + 28));
      }
      return;
    }
    case GPU_CMD_OP_DRAW_LINES: {
      uint32_t count = u32_at(p + 4);
      printf(" space %u count %u\n", u32_at(p), count);
      for (uint32_t l = 0; l < count; l++) {
        size_t i = p + 8 + 4u * GPU_CMD_LINE_WORDS * l;
        printf("  line %u a", l);
        floats(i, 3);
        printf(" b");
        floats(i + 12, 3);
        printf(" color 0x%08X\n", u32_at(i + 24));
      }
      return;
    }
    case GPU_CMD_OP_POST:
      printf(" dither %u flags 0x%X\n", u32_at(p), u32_at(p + 4));
      return;
    default:
      printf("\n");
      return;
  }
}

int main(int argc, char **argv) {
  if (argc != 2) {
    fprintf(stderr, "usage: gpu_cmd_dump FILE\n");
    return 2;
  }
  FILE *f = fopen(argv[1], "rb");
  if (!f) {
    perror(argv[1]);
    return 2;
  }
  uint8_t *data = NULL;
  size_t len = 0, cap = 0, n;
  do {
    if (len == cap) {
      cap = cap ? cap * 2 : 65536;
      uint8_t *grown = realloc(data, cap);
      if (!grown) {
        fprintf(stderr, "%s: out of memory\n", argv[1]);
        return 2;
      }
      data = grown;
    }
    n = fread(data + len, 1, cap - len, f);
    len += n;
  } while (n > 0);
  int bad = ferror(f);
  fclose(f);
  if (bad) {
    perror(argv[1]);
    return 2;
  }
  static gpu_cmd_registry empty, after;
  gpu_cmd_error err;
  if (gpu_cmd_validate(data, len, &empty, &after, &err) != GPU_CMD_OK) {
    char text[128];
    gpu_cmd_describe(&err, text, sizeof text);
    fprintf(stderr, "%s: %s\n", argv[1], text);
    return 1;
  }
  buf = data;
  printf("gpu_cmd version %u total_len %u cmd_count %u\n", (unsigned)(buf[4] | buf[5] << 8), u32_at(8), u32_at(12));
  for (size_t at = GPU_CMD_HEADER_SIZE; at < len; at += u32_at(at + 4)) {
    record(at, (uint16_t)(buf[at] | buf[at + 1] << 8), (uint16_t)(buf[at + 2] | buf[at + 3] << 8), u32_at(at + 4));
  }
  free(data);
  return 0;
}
