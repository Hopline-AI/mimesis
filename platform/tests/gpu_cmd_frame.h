/* Copyright 2026 Hopline Private Limited
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * Builds gpu_cmd frames for the tests: the accepting frame, which has every op, and variants of it that each break
 * one rule of specs/0007-render-audio.md. gpu_cmd_validate_test checks each variant's fault, and gpu_cmd_accept_gen
 * writes the accepting frame for gpu_cmd_dump.
 */
#ifndef MIMESIS_PLATFORM_TESTS_GPU_CMD_FRAME_H
#define MIMESIS_PLATFORM_TESTS_GPU_CMD_FRAME_H

#include <stdlib.h>
#include <string.h>

#include "platform/gpu_cmd.h"

typedef struct {
  uint8_t *b;
  size_t n, cap;
  uint32_t count;
  uint32_t at[8200]; /* each record's offset, for the tests' expected faults */
} gc_buf;

static void gc_u8(gc_buf *w, uint8_t v) {
  if (w->n == w->cap) {
    w->cap = w->cap ? w->cap * 2 : 4096;
    w->b = realloc(w->b, w->cap);
    if (!w->b) {
      abort();
    }
  }
  w->b[w->n++] = v;
}
static void gc_u16(gc_buf *w, uint16_t v) { gc_u8(w, (uint8_t)v); gc_u8(w, (uint8_t)(v >> 8)); }
static void gc_u32(gc_buf *w, uint32_t v) { gc_u16(w, (uint16_t)v); gc_u16(w, (uint16_t)(v >> 16)); }
static void gc_f32(gc_buf *w, float f) {
  uint32_t v;
  memcpy(&v, &f, 4);
  gc_u32(w, v);
}
static void gc_put32(gc_buf *w, size_t at, uint32_t v) {
  for (int i = 0; i < 4; i++) {
    w->b[at + (size_t)i] = (uint8_t)(v >> (8 * i));
  }
}

static void gc_begin(gc_buf *w) {
  memset(w, 0, sizeof *w);
  gc_u32(w, GPU_CMD_MAGIC);
  gc_u16(w, GPU_CMD_VERSION);
  gc_u16(w, 0);
  gc_u32(w, 0);
  gc_u32(w, 0);
}

static void gc_record(gc_buf *w, uint16_t op, uint16_t flags, uint32_t size) {
  if (w->count < sizeof w->at / sizeof *w->at) {
    w->at[w->count] = (uint32_t)w->n;
  }
  w->count++;
  gc_u16(w, op);
  gc_u16(w, flags);
  gc_u32(w, size);
}

/* Fills in total_len and cmd_count. */
static void gc_finish(gc_buf *w) {
  gc_put32(w, 8, (uint32_t)w->n);
  gc_put32(w, 12, w->count);
}

static void gc_mesh(gc_buf *w, uint32_t handle, uint32_t vertices, const uint16_t *indices, uint32_t index_count) {
  uint32_t index_bytes = (index_count * 2 + 3) / 4 * 4;
  gc_record(w, GPU_CMD_OP_MESH_CREATE, 0, 20 + vertices * GPU_CMD_VERTEX_SIZE + index_bytes);
  gc_u32(w, handle);
  gc_u32(w, vertices);
  gc_u32(w, index_count);
  for (uint32_t v = 0; v < vertices; v++) {
    gc_f32(w, (float)v);
    gc_f32(w, v == 1 ? 1.0f : 0.0f);
    gc_f32(w, -0.5f);
    gc_f32(w, 0.25f * (float)v);
    gc_f32(w, 1.0f);
    gc_u8(w, (uint8_t)-90);
    gc_u8(w, 0);
    gc_u8(w, 90);
    gc_u8(w, 0);
    gc_u32(w, 0xFF0000FFu >> (8 * (v % 4)));
  }
  for (uint32_t i = 0; i < index_count; i++) {
    gc_u16(w, indices[i]);
  }
  if (index_count % 2) {
    gc_u16(w, 0);
  }
}

static void gc_texture(gc_buf *w, uint32_t handle, uint32_t width, uint32_t height) {
  gc_record(w, GPU_CMD_OP_TEXTURE_CREATE, 0, 16 + width * height * 4);
  gc_u32(w, handle);
  gc_u32(w, width | height << 16);
  for (uint32_t t = 0; t < width * height; t++) {
    gc_u32(w, 0xFF000000u | t * 0x10203u);
  }
}

static void gc_words(gc_buf *w, uint16_t op, uint16_t flags, const uint32_t *words, uint32_t n) {
  gc_record(w, op, flags, 8 + 4 * n);
  for (uint32_t i = 0; i < n; i++) {
    gc_u32(w, words[i]);
  }
}

static void gc_uniforms(gc_buf *w, uint32_t spots, uint32_t fog_on) {
  gc_record(w, GPU_CMD_OP_FRAME_UNIFORMS, 0, GPU_CMD_SIZE_FRAME_UNIFORMS);
  float f[GPU_CMD_FRAME_UNIFORM_WORDS] = {0};
  for (int i = 0; i < 4; i++) {
    f[GPU_CMD_FU_VIEW_PROJ + 5 * i] = 1.0f;
    f[GPU_CMD_FU_INV_VIEW_PROJ + 5 * i] = 1.0f;
  }
  f[GPU_CMD_FU_CAMERA_POS + 2] = 5.0f;
  f[GPU_CMD_FU_TIME_S] = 1234.5678f;
  f[GPU_CMD_FU_AMBIENT] = f[GPU_CMD_FU_AMBIENT + 1] = f[GPU_CMD_FU_AMBIENT + 2] = 0.25f;
  f[GPU_CMD_FU_SUN_DIR + 1] = 1.0f;
  f[GPU_CMD_FU_SUN_COLOR] = 1.0f;
  f[GPU_CMD_FU_FOG_COLOR + 2] = 0.5f;
  f[GPU_CMD_FU_FOG_START] = 10.0f;
  f[GPU_CMD_FU_FOG_END] = 100.0f;
  f[GPU_CMD_FU_SPOTS + 3] = 20.0f;
  f[GPU_CMD_FU_SPOTS + 6] = -1.0f;
  f[GPU_CMD_FU_SPOTS + 7] = 0.75f;
  f[GPU_CMD_FU_SPOTS + 8] = 1.0f;
  f[GPU_CMD_FU_SPOTS + 11] = 0.875f;
  for (uint32_t i = 0; i < GPU_CMD_FRAME_UNIFORM_WORDS; i++) {
    if (i == GPU_CMD_FU_FOG_ON) {
      gc_u32(w, fog_on);
    } else if (i == GPU_CMD_FU_SPOT_COUNT) {
      gc_u32(w, spots);
    } else {
      gc_f32(w, f[i]);
    }
  }
}

static void gc_draw_mesh(gc_buf *w, uint32_t mesh, uint32_t material, uint32_t first, uint32_t count) {
  gc_record(w, GPU_CMD_OP_DRAW_MESH, 0, GPU_CMD_SIZE_DRAW_MESH);
  uint32_t head[6] = {mesh, material, first, count, 0xFFFFFFFFu, 1};
  for (int i = 0; i < 6; i++) {
    gc_u32(w, head[i]);
  }
  for (int i = 0; i < 16; i++) {
    gc_f32(w, i % 5 == 0 ? 1.0f : (i == 14 ? -3.0f : 0.0f));
  }
}

static void gc_quads(gc_buf *w, uint32_t texture, uint32_t space, uint32_t count, uint32_t written) {
  gc_record(w, GPU_CMD_OP_DRAW_QUADS, 0, 20 + written * GPU_CMD_QUAD_WORDS * 4);
  gc_u32(w, texture);
  gc_u32(w, space);
  gc_u32(w, count);
  for (uint32_t q = 0; q < written; q++) {
    gc_f32(w, 8.0f * (float)q);
    gc_f32(w, 4.0f);
    gc_f32(w, 0.0f);
    gc_f32(w, 16.0f);
    gc_f32(w, 8.0f);
    gc_u32(w, 0);
    gc_u32(w, 2 | 1u << 16);
    gc_u32(w, 0xFF00FFFFu);
  }
}

static void gc_lines(gc_buf *w, uint32_t space, uint32_t count, uint32_t written) {
  gc_record(w, GPU_CMD_OP_DRAW_LINES, 0, 16 + written * GPU_CMD_LINE_WORDS * 4);
  gc_u32(w, space);
  gc_u32(w, count);
  for (uint32_t l = 0; l < written; l++) {
    gc_f32(w, 0.0f);
    gc_f32(w, (float)l);
    gc_f32(w, 0.0f);
    gc_f32(w, 1.0f);
    gc_f32(w, (float)l);
    gc_f32(w, 2.5f);
    gc_u32(w, 0xFF00FF00u);
  }
}

/* One way to break the accepting frame; GC_ACCEPT breaks nothing. */
enum gc_variant {
  GC_ACCEPT, GC_SHORT, GC_MAGIC, GC_VERSION, GC_HEADER_FLAGS, GC_TOTAL_LONG, GC_TOTAL_SHORT, GC_COUNT,
  GC_SIZE_ALIGN, GC_SIZE_SMALL, GC_PAST_END, GC_UNKNOWN_OP, GC_RECORD_FLAGS, GC_FIXED_SIZE, GC_MESH_NO_VERTICES,
  GC_MESH_INDICES, GC_MESH_SIZE, GC_MESH_PAD, GC_MESH_INDEX, GC_MESH_SLOT0, GC_MESH_SLOT_CAP, GC_MESH_GENERATION,
  GC_MESH_TWICE, GC_TEXTURE_SIDE, GC_TEXTURE_BIG, GC_TEXTURE_SIZE, GC_UPLOAD, GC_DESTROY_DEAD, GC_DESTROY_KIND,
  GC_DESTROY_WRONG_KIND, GC_MATERIAL_TEXTURE, GC_MATERIAL_GENERATION, GC_PALETTE_EMPTY, GC_PALETTE_BIG,
  GC_PALETTE_SIZE, GC_SPOTS, GC_FOG, GC_RESOURCE_LATE, GC_UNIFORMS_TWICE, GC_NO_SCENE_PASS, GC_SKY_LATE,
  GC_QUADS_AFTER_LINES, GC_SCREEN_QUADS_IN_SCENE, GC_PASS_TWO, GC_MESH_IN_OVERLAY, GC_NO_POST, GC_AFTER_END,
  GC_NO_END, GC_DRAW_DEAD_MESH, GC_DRAW_DEAD_MATERIAL, GC_DRAW_RANGE, GC_DRAW_FIRST, GC_DRAW_CAP,
  GC_QUADS_TEXTURE, GC_QUADS_SIZE, GC_QUADS_CAP, GC_LINES_SIZE, GC_LINES_CAP, GC_POST_DITHER, GC_MESH_MANY_VERTICES,
  GC_MESH_MANY_INDICES, GC_DRAW_STALE_GENERATION, GC_PASS0_TWICE, GC_PASS1_TWICE, GC_QUADS_SPACE2, GC_LINES_SPACE2,
  GC_POST_EARLY, GC_UPLOAD_MESH, GC_DRAW_SLOT_PAST_CAP, GC_VARIANTS
};

/* The accepting frame, or the variant `v` of it, into `w` (freed by the caller). Records: 0 MESH_CREATE, 1-2
 * TEXTURE_CREATE, 3 DESTROY, 4-5 MATERIAL_SET, 6 PALETTE_SET, 7 FRAME_UNIFORMS, 8 PASS_BEGIN 0, 9 DRAW_SKY,
 * 10 DRAW_MESH, 11 DRAW_QUADS 0, 12 DRAW_LINES 0, 13 PASS_BEGIN 1, 14 DRAW_QUADS 1, 15 DRAW_LINES 1, 16 POST,
 * 17 END. */
static void gc_frame(gc_buf *w, int v) {
  gc_begin(w);
  if (v == GC_UPLOAD || v == GC_UPLOAD_MESH) {
    /* 32 textures of 256 KiB fill the 8 MiB exactly; a 33rd texture or the mesh is over. */
    for (uint32_t t = 0; t < (v == GC_UPLOAD ? 33u : 32u); t++) {
      gc_texture(w, 3 + t, 256, 256);
    }
  }
  uint16_t indices[3] = {0, 1, (uint16_t)(v == GC_MESH_INDEX ? 3 : 2)};
  uint32_t mesh = v == GC_MESH_SLOT0 ? 0 : v == GC_MESH_SLOT_CAP ? 1025 : v == GC_MESH_GENERATION ? 1u << 12 | 1 : 1;
  static uint16_t zeros[GPU_CMD_MAX_INDICES + 3];
  if (v == GC_MESH_MANY_VERTICES) {
    gc_mesh(w, mesh, GPU_CMD_MAX_VERTICES + 1, indices, 3);
  } else if (v == GC_MESH_MANY_INDICES) {
    gc_mesh(w, mesh, 3, zeros, GPU_CMD_MAX_INDICES + 3);
  } else if (v == GC_MESH_NO_VERTICES) {
    gc_mesh(w, mesh, 0, indices, 0);
  } else if (v == GC_MESH_INDICES || v == GC_MESH_SIZE || v == GC_MESH_PAD) {
    gc_mesh(w, mesh, 3, indices, 3);
    uint32_t at = w->at[w->count - 1];
    if (v == GC_MESH_INDICES) {
      gc_put32(w, at + 16, 4);
    } else if (v == GC_MESH_SIZE) {
      gc_put32(w, at + 4, 20 + 3 * 28 + 8 + 4);
      gc_u32(w, 0);
    } else {
      w->b[w->n - 2] = 7;
    }
  } else {
    gc_mesh(w, mesh, 3, indices, 3);
  }
  if (v == GC_MESH_TWICE) {
    gc_mesh(w, 1, 3, indices, 3);
  }
  if (v == GC_TEXTURE_SIDE) {
    gc_texture(w, 1, 3, 2);
  } else if (v == GC_TEXTURE_BIG) {
    gc_texture(w, 1, 512, 1);
  } else if (v == GC_TEXTURE_SIZE) {
    gc_texture(w, 1, 2, 2);
    gc_put32(w, w->at[w->count - 1] + 4, 16 + 2 * 4);
    w->n -= 2 * 4;
  } else {
    gc_texture(w, 1, 2, 2);
  }
  gc_texture(w, 2, 1, 1);
  uint32_t destroyed = v == GC_DESTROY_DEAD ? 3 : 2;
  uint16_t kind = v == GC_DESTROY_KIND ? 3 : v == GC_DESTROY_WRONG_KIND ? GPU_CMD_KIND_MESH : GPU_CMD_KIND_TEXTURE;
  gc_words(w, GPU_CMD_OP_DESTROY, kind, &destroyed, 1);
  uint32_t material[5] = {v == GC_MATERIAL_GENERATION ? 1u << 12 | 1 : 1, v == GC_MATERIAL_TEXTURE ? 2 : 1,
                          0xFFFFFFFFu, 0x40102030u, 0x8};
  gc_words(w, GPU_CMD_OP_MATERIAL_SET, 0, material, 5);
  uint32_t changed[5] = {1, 0, 0xFF808080u, 0, 0x1};
  gc_words(w, GPU_CMD_OP_MATERIAL_SET, 0, changed, 5);
  uint32_t palette[6] = {v == GC_PALETTE_EMPTY ? 0 : v == GC_PALETTE_BIG ? 257 : 4, 0xFF000000u, 0xFF0000FFu,
                         0xFF00FF00u, 0xFFFFFFFFu, 0xFF123456u};
  gc_words(w, GPU_CMD_OP_PALETTE_SET, 0, palette, v == GC_PALETTE_EMPTY ? 1 : v == GC_PALETTE_SIZE ? 6 : 5);
  gc_uniforms(w, v == GC_SPOTS ? 5 : 1, v == GC_FOG ? 2 : 1);
  if (v == GC_RESOURCE_LATE) {
    gc_words(w, GPU_CMD_OP_PALETTE_SET, 0, palette, 5);
  }
  if (v == GC_UNIFORMS_TWICE) {
    gc_uniforms(w, 1, 1);
  }
  uint32_t scene[3] = {0, 0xFF201008u, 3};
  if (v != GC_NO_SCENE_PASS) {
    gc_words(w, GPU_CMD_OP_PASS_BEGIN, 0, scene, 3);
  }
  uint32_t sky[4] = {0xFF804020u, 0xFFA06040u, 0xFFC08060u, 0};
  if (v == GC_UNKNOWN_OP) {
    w->b[w->at[w->count - 1]] = 0x12;
  }
  if (v != GC_SKY_LATE) {
    gc_words(w, GPU_CMD_OP_DRAW_SKY, v == GC_RECORD_FLAGS ? 1 : 0, sky, v == GC_FIXED_SIZE ? 4 : 3);
    if (v == GC_SIZE_ALIGN) {
      /* An op the format doesn't have: the size is checked first, for every record. */
      w->b[w->at[w->count - 1]] = 0x12;
      gc_put32(w, w->at[w->count - 1] + 4, 22);
    }
  }
  uint32_t draws = v == GC_DRAW_CAP ? 4097 : 1;
  for (uint32_t d = 0; d < draws; d++) {
    uint32_t drawn = v == GC_DRAW_DEAD_MESH ? 2 : v == GC_DRAW_STALE_GENERATION ? 1u << 12 | 1 : 1;
    /* Slot 1026 is past MESH_CAP; it would be texture 1's slot if the kinds shared one space. */
    gc_draw_mesh(w, v == GC_DRAW_SLOT_PAST_CAP ? GPU_CMD_MESH_CAP + 2 : drawn,
                 v == GC_DRAW_DEAD_MATERIAL ? 2 : 1,
                 v == GC_DRAW_RANGE ? 1 : v == GC_DRAW_FIRST ? 4 : 0, v == GC_DRAW_FIRST ? 0 : 3);
  }
  if (v == GC_SKY_LATE) {
    gc_words(w, GPU_CMD_OP_DRAW_SKY, 0, sky, 3);
  }
  /* With the overlay's 2 quads and 1 line, 8191 world quads or 8192 world lines are one over the frame's cap. */
  uint32_t world_quads = v == GC_QUADS_CAP ? GPU_CMD_QUAD_CAP - 1 : 1;
  if (v != GC_QUADS_AFTER_LINES) {
    gc_quads(w, v == GC_QUADS_TEXTURE ? 2 : 1, v == GC_SCREEN_QUADS_IN_SCENE ? 1 : 0,
             v == GC_QUADS_SIZE ? 2 : world_quads, world_quads);
  }
  uint32_t world_lines = v == GC_LINES_CAP ? GPU_CMD_LINE_CAP : 1;
  gc_lines(w, 0, v == GC_LINES_SIZE ? 0 : world_lines, world_lines);
  if (v == GC_QUADS_AFTER_LINES) {
    gc_quads(w, 1, 0, 1, 1);
  }
  uint32_t post[2] = {v == GC_POST_DITHER ? 256 : 64, 3};
  if (v == GC_PASS0_TWICE) {
    gc_words(w, GPU_CMD_OP_PASS_BEGIN, 0, scene, 3);
  }
  if (v == GC_POST_EARLY) {
    gc_words(w, GPU_CMD_OP_POST, 0, post, 2);
  }
  uint32_t overlay[3] = {v == GC_PASS_TWO ? 2 : 1, 0, 0};
  gc_words(w, GPU_CMD_OP_PASS_BEGIN, 0, overlay, 3);
  if (v == GC_PASS1_TWICE) {
    gc_words(w, GPU_CMD_OP_PASS_BEGIN, 0, overlay, 3);
  }
  if (v == GC_MESH_IN_OVERLAY) {
    gc_draw_mesh(w, 1, 1, 0, 3);
  }
  gc_quads(w, 0, v == GC_QUADS_SPACE2 ? 2 : 1, 2, 2);
  gc_lines(w, v == GC_LINES_SPACE2 ? 2 : 1, 1, 1);
  if (v != GC_NO_POST) {
    gc_words(w, GPU_CMD_OP_POST, 0, post, 2);
  }
  if (v != GC_NO_END) {
    gc_record(w, v == GC_SIZE_SMALL ? 0x3E : GPU_CMD_OP_END, 0,
              v == GC_SIZE_SMALL ? 4 : v == GC_PAST_END ? 16 : GPU_CMD_SIZE_END);
  }
  if (v == GC_AFTER_END) {
    gc_record(w, GPU_CMD_OP_END, 0, GPU_CMD_SIZE_END);
  }
  gc_finish(w);
  if (v == GC_SHORT) {
    w->n = 12;
  } else if (v == GC_MAGIC) {
    w->b[0] ^= 1;
  } else if (v == GC_VERSION) {
    w->b[4] = 2;
  } else if (v == GC_HEADER_FLAGS) {
    w->b[6] = 1;
  } else if (v == GC_TOTAL_LONG) {
    gc_put32(w, 8, (uint32_t)w->n + 4);
  } else if (v == GC_TOTAL_SHORT) {
    gc_u32(w, 0);
  } else if (v == GC_COUNT) {
    gc_put32(w, 12, w->count + 1);
  }
}

#endif
