/* Copyright 2026 Hopline Private Limited
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * gpu_cmd_validate: the accepting frame passes, each variant that breaks one rule of specs/0007-render-audio.md fails
 * with its fault at its record's offset and op, and the registry carries handles from frame to frame.
 */
#include <stdio.h>
#include <string.h>

#include "platform/gpu_cmd.h"
#include "platform/tests/gpu_cmd_frame.h"

static int failures;
#define CHECK(cond) \
  do { if (!(cond)) { fprintf(stderr, "%s:%d: FAIL: %s\n", __FILE__, __LINE__, #cond); failures++; } } while (0)

static gpu_cmd_registry prior, next;

/* A variant, the fault it has, and its record (-1 for the header, -2 for just past the last record). */
typedef struct { int variant; int fault; int record; uint16_t op; const char *name; } reject;

static const reject REJECTS[] = {
    {GC_SHORT, GPU_CMD_TRUNCATED, -1, 0, "shorter than a header"},
    {GC_MAGIC, GPU_CMD_BAD_MAGIC, -1, 0, "magic"},
    {GC_VERSION, GPU_CMD_BAD_VERSION, -1, 0, "version"},
    {GC_HEADER_FLAGS, GPU_CMD_BAD_VERSION, -1, 0, "header flags"},
    {GC_TOTAL_LONG, GPU_CMD_TRUNCATED, -1, 0, "total_len past the end"},
    {GC_TOTAL_SHORT, GPU_CMD_BAD_SIZE, -1, 0, "bytes past total_len"},
    {GC_COUNT, GPU_CMD_BAD_SIZE, -1, 0, "cmd_count"},
    {GC_SIZE_ALIGN, GPU_CMD_BAD_SIZE, 9, 0x12, "size not a multiple of 4"},
    {GC_SIZE_SMALL, GPU_CMD_BAD_SIZE, 17, 0x3E, "size below 8"},
    {GC_PAST_END, GPU_CMD_TRUNCATED, 17, GPU_CMD_OP_END, "record past the end"},
    {GC_UNKNOWN_OP, GPU_CMD_UNKNOWN_OP, 8, 0x12, "unknown op"},
    {GC_RECORD_FLAGS, GPU_CMD_BAD_SIZE, 9, GPU_CMD_OP_DRAW_SKY, "record flags"},
    {GC_FIXED_SIZE, GPU_CMD_BAD_SIZE, 9, GPU_CMD_OP_DRAW_SKY, "fixed size"},
    {GC_MESH_NO_VERTICES, GPU_CMD_BAD_SIZE, 0, GPU_CMD_OP_MESH_CREATE, "no vertices"},
    {GC_MESH_INDICES, GPU_CMD_BAD_SIZE, 0, GPU_CMD_OP_MESH_CREATE, "indices not a multiple of 3"},
    {GC_MESH_SIZE, GPU_CMD_BAD_SIZE, 0, GPU_CMD_OP_MESH_CREATE, "mesh size"},
    {GC_MESH_PAD, GPU_CMD_BAD_SIZE, 0, GPU_CMD_OP_MESH_CREATE, "index padding not zero"},
    {GC_MESH_INDEX, GPU_CMD_INDEX_OUT_OF_RANGE, 0, GPU_CMD_OP_MESH_CREATE, "index past the vertices"},
    {GC_MESH_SLOT0, GPU_CMD_DEAD_HANDLE, 0, GPU_CMD_OP_MESH_CREATE, "handle 0"},
    {GC_MESH_SLOT_CAP, GPU_CMD_OVER_CAPACITY, 0, GPU_CMD_OP_MESH_CREATE, "slot past MESH_CAP"},
    {GC_MESH_GENERATION, GPU_CMD_DEAD_HANDLE, 0, GPU_CMD_OP_MESH_CREATE, "new handle at the wrong generation"},
    {GC_MESH_TWICE, GPU_CMD_DEAD_HANDLE, 1, GPU_CMD_OP_MESH_CREATE, "creating a live handle"},
    {GC_TEXTURE_SIDE, GPU_CMD_BAD_TEXTURE_SIZE, 1, GPU_CMD_OP_TEXTURE_CREATE, "side not a power of two"},
    {GC_TEXTURE_BIG, GPU_CMD_BAD_TEXTURE_SIZE, 1, GPU_CMD_OP_TEXTURE_CREATE, "side over 256"},
    {GC_TEXTURE_SIZE, GPU_CMD_BAD_TEXTURE_SIZE, 1, GPU_CMD_OP_TEXTURE_CREATE, "texels short"},
    {GC_UPLOAD, GPU_CMD_OVER_CAPACITY, 32, GPU_CMD_OP_TEXTURE_CREATE, "upload over 8 MiB"},
    {GC_DESTROY_DEAD, GPU_CMD_DEAD_HANDLE, 3, GPU_CMD_OP_DESTROY, "destroying a dead handle"},
    {GC_DESTROY_KIND, GPU_CMD_BAD_SIZE, 3, GPU_CMD_OP_DESTROY, "kind 3"},
    {GC_DESTROY_WRONG_KIND, GPU_CMD_DEAD_HANDLE, 3, GPU_CMD_OP_DESTROY, "destroying as the wrong kind"},
    {GC_MATERIAL_TEXTURE, GPU_CMD_DEAD_HANDLE, 4, GPU_CMD_OP_MATERIAL_SET, "material on a destroyed texture"},
    {GC_MATERIAL_GENERATION, GPU_CMD_DEAD_HANDLE, 4, GPU_CMD_OP_MATERIAL_SET, "material at the wrong generation"},
    {GC_PALETTE_EMPTY, GPU_CMD_BAD_PALETTE, 6, GPU_CMD_OP_PALETTE_SET, "no colours"},
    {GC_PALETTE_BIG, GPU_CMD_BAD_PALETTE, 6, GPU_CMD_OP_PALETTE_SET, "257 colours"},
    {GC_PALETTE_SIZE, GPU_CMD_BAD_SIZE, 6, GPU_CMD_OP_PALETTE_SET, "palette size"},
    {GC_SPOTS, GPU_CMD_OVER_CAPACITY, 7, GPU_CMD_OP_FRAME_UNIFORMS, "5 spots"},
    {GC_FOG, GPU_CMD_BAD_SIZE, 7, GPU_CMD_OP_FRAME_UNIFORMS, "fog_on 2"},
    {GC_RESOURCE_LATE, GPU_CMD_OUT_OF_ORDER, 8, GPU_CMD_OP_PALETTE_SET, "resource after the uniforms"},
    {GC_UNIFORMS_TWICE, GPU_CMD_OUT_OF_ORDER, 8, GPU_CMD_OP_FRAME_UNIFORMS, "uniforms twice"},
    {GC_NO_SCENE_PASS, GPU_CMD_OUT_OF_ORDER, 8, GPU_CMD_OP_DRAW_SKY, "drawing before PASS_BEGIN 0"},
    {GC_SKY_LATE, GPU_CMD_OUT_OF_ORDER, 10, GPU_CMD_OP_DRAW_SKY, "sky after a mesh"},
    {GC_QUADS_AFTER_LINES, GPU_CMD_OUT_OF_ORDER, 12, GPU_CMD_OP_DRAW_QUADS, "world quads after world lines"},
    {GC_SCREEN_QUADS_IN_SCENE, GPU_CMD_OUT_OF_ORDER, 11, GPU_CMD_OP_DRAW_QUADS, "screen quads in the scene"},
    {GC_PASS_TWO, GPU_CMD_OUT_OF_ORDER, 13, GPU_CMD_OP_PASS_BEGIN, "pass 2"},
    {GC_MESH_IN_OVERLAY, GPU_CMD_OUT_OF_ORDER, 14, GPU_CMD_OP_DRAW_MESH, "mesh in the overlay"},
    {GC_NO_POST, GPU_CMD_OUT_OF_ORDER, 16, GPU_CMD_OP_END, "END without POST"},
    {GC_AFTER_END, GPU_CMD_OUT_OF_ORDER, 18, GPU_CMD_OP_END, "record after END"},
    {GC_NO_END, GPU_CMD_TRUNCATED, -2, 0, "no END"},
    {GC_DRAW_DEAD_MESH, GPU_CMD_DEAD_HANDLE, 10, GPU_CMD_OP_DRAW_MESH, "drawing a dead mesh"},
    {GC_DRAW_DEAD_MATERIAL, GPU_CMD_DEAD_HANDLE, 10, GPU_CMD_OP_DRAW_MESH, "drawing with a dead material"},
    {GC_DRAW_RANGE, GPU_CMD_RANGE_OUT_OF_MESH, 10, GPU_CMD_OP_DRAW_MESH, "range past the mesh"},
    {GC_DRAW_FIRST, GPU_CMD_RANGE_OUT_OF_MESH, 10, GPU_CMD_OP_DRAW_MESH, "first index past the mesh"},
    {GC_DRAW_CAP, GPU_CMD_OVER_CAPACITY, 10 + 4096, GPU_CMD_OP_DRAW_MESH, "4097 draws"},
    {GC_QUADS_TEXTURE, GPU_CMD_DEAD_HANDLE, 11, GPU_CMD_OP_DRAW_QUADS, "quads on a destroyed texture"},
    {GC_QUADS_SIZE, GPU_CMD_BAD_SIZE, 11, GPU_CMD_OP_DRAW_QUADS, "quads size"},
    {GC_QUADS_CAP, GPU_CMD_OVER_CAPACITY, 14, GPU_CMD_OP_DRAW_QUADS, "8193 quads in a frame"},
    {GC_LINES_SIZE, GPU_CMD_BAD_SIZE, 12, GPU_CMD_OP_DRAW_LINES, "lines size"},
    {GC_LINES_CAP, GPU_CMD_OVER_CAPACITY, 15, GPU_CMD_OP_DRAW_LINES, "8193 lines in a frame"},
    {GC_POST_DITHER, GPU_CMD_BAD_SIZE, 16, GPU_CMD_OP_POST, "dither 256"},
    {GC_MESH_MANY_VERTICES, GPU_CMD_BAD_SIZE, 0, GPU_CMD_OP_MESH_CREATE, "65536 vertices"},
    {GC_MESH_MANY_INDICES, GPU_CMD_BAD_SIZE, 0, GPU_CMD_OP_MESH_CREATE, "196608 indices"},
    {GC_DRAW_STALE_GENERATION, GPU_CMD_DEAD_HANDLE, 10, GPU_CMD_OP_DRAW_MESH, "live slot, old generation"},
    {GC_PASS0_TWICE, GPU_CMD_OUT_OF_ORDER, 13, GPU_CMD_OP_PASS_BEGIN, "PASS_BEGIN 0 twice"},
    {GC_PASS1_TWICE, GPU_CMD_OUT_OF_ORDER, 14, GPU_CMD_OP_PASS_BEGIN, "PASS_BEGIN 1 twice"},
    {GC_QUADS_SPACE2, GPU_CMD_OUT_OF_ORDER, 14, GPU_CMD_OP_DRAW_QUADS, "quads in space 2"},
    {GC_LINES_SPACE2, GPU_CMD_OUT_OF_ORDER, 15, GPU_CMD_OP_DRAW_LINES, "lines in space 2"},
    {GC_POST_EARLY, GPU_CMD_OUT_OF_ORDER, 13, GPU_CMD_OP_POST, "POST before PASS_BEGIN 1"},
    {GC_UPLOAD_MESH, GPU_CMD_OVER_CAPACITY, 32, GPU_CMD_OP_MESH_CREATE, "mesh upload over 8 MiB"},
    {GC_DRAW_SLOT_PAST_CAP, GPU_CMD_DEAD_HANDLE, 10, GPU_CMD_OP_DRAW_MESH, "slot past MESH_CAP"},
};

static void rejects(void) {
  int seen[GC_VARIANTS] = {0};
  for (size_t i = 0; i < sizeof REJECTS / sizeof *REJECTS; i++) {
    const reject *r = &REJECTS[i];
    gc_buf w;
    gc_frame(&w, r->variant);
    gpu_cmd_error err;
    memset(&prior, 0, sizeof prior);
    int got = gpu_cmd_validate(w.b, w.n, &prior, &next, &err);
    uint32_t offset = r->record == -1 ? 0 : r->record == -2 ? (uint32_t)w.n : w.at[r->record];
    uint32_t record = r->record == -1 ? 0 : r->record == -2 ? w.count : (uint32_t)r->record;
    if (got != r->fault || err.fault != r->fault || err.record != record || err.offset != offset || err.op != r->op) {
      fprintf(stderr, "FAIL: %s: got %s at record %u byte %u op 0x%02X, want %s at record %u byte %u op 0x%02X\n",
              r->name, gpu_cmd_fault_name(got), err.record, err.offset, err.op, gpu_cmd_fault_name(r->fault), record,
              offset, r->op);
      failures++;
    }
    seen[r->variant] = 1;
    free(w.b);
  }
  /* Every variant has a case. */
  for (int v = 1; v < GC_VARIANTS; v++) {
    CHECK(seen[v]);
  }
}

static void accepts(void) {
  gc_buf w;
  gc_frame(&w, GC_ACCEPT);
  gpu_cmd_error err;
  memset(&prior, 0, sizeof prior);
  CHECK(gpu_cmd_validate(w.b, w.n, &prior, &next, &err) == GPU_CMD_OK && err.fault == GPU_CMD_OK);
  CHECK(w.count == 18);
  /* After it: mesh 1 with 3 indices, texture 1 and material 1 live; texture 2 destroyed at generation 1. */
  CHECK(next.mesh[1].live && next.vertex_count[1] == 3 && next.index_count[1] == 3);
  CHECK(next.texture[1].live && !next.texture[2].live && next.texture[2].generation == 1);
  CHECK(next.material[1].live && !next.material[2].live);
  CHECK(gpu_cmd_validate(NULL, 0, &prior, &next, &err) == GPU_CMD_TRUNCATED);
  free(w.b);
}

/* A frame at every limit that a frame may reach: 8 MiB of upload ending with a mesh, 65535 vertices, 196605 indices,
 * the last slot of each kind, 256 colours, 4 spots, an empty draw at the end of a mesh, 8192 quads and 8192 lines in
 * all, dither 255. */
static void edges(void) {
  static uint16_t indices[GPU_CMD_MAX_INDICES];
  for (uint32_t i = 0; i < GPU_CMD_MAX_INDICES; i++) {
    indices[i] = (uint16_t)(i % GPU_CMD_MAX_VERTICES);
  }
  uint32_t colors[GPU_CMD_MAX_PALETTE + 1] = {GPU_CMD_MAX_PALETTE};
  uint32_t material[5] = {GPU_CMD_MATERIAL_CAP, GPU_CMD_TEXTURE_CAP, 0xFFFFFFFFu, 0, 0};
  uint32_t scene[3] = {0, 0, 0}, overlay[3] = {1, 0, 0}, post[2] = {255, 2};
  gc_buf w;
  gc_begin(&w);
  /* 4 + 23 * 262144 + 131072 + 28 + 2228192 bytes = 8 MiB. */
  gc_texture(&w, GPU_CMD_TEXTURE_CAP, 1, 1);
  for (uint32_t t = 1; t <= 23; t++) {
    gc_texture(&w, t, 256, 256);
  }
  gc_texture(&w, 24, 128, 256);
  gc_mesh(&w, GPU_CMD_MESH_CAP, 1, NULL, 0);
  gc_mesh(&w, 1, GPU_CMD_MAX_VERTICES, indices, GPU_CMD_MAX_INDICES);
  gc_words(&w, GPU_CMD_OP_MATERIAL_SET, 0, material, 5);
  gc_words(&w, GPU_CMD_OP_PALETTE_SET, 0, colors, GPU_CMD_MAX_PALETTE + 1);
  gc_uniforms(&w, GPU_CMD_SPOT_CAP, 0);
  gc_words(&w, GPU_CMD_OP_PASS_BEGIN, 0, scene, 3);
  gc_draw_mesh(&w, 1, GPU_CMD_MATERIAL_CAP, 0, GPU_CMD_MAX_INDICES);
  gc_draw_mesh(&w, 1, GPU_CMD_MATERIAL_CAP, GPU_CMD_MAX_INDICES, 0);
  gc_draw_mesh(&w, GPU_CMD_MESH_CAP, GPU_CMD_MATERIAL_CAP, 0, 0);
  gc_quads(&w, GPU_CMD_TEXTURE_CAP, 0, GPU_CMD_QUAD_CAP - 2, GPU_CMD_QUAD_CAP - 2);
  gc_lines(&w, 0, GPU_CMD_LINE_CAP - 1, GPU_CMD_LINE_CAP - 1);
  gc_words(&w, GPU_CMD_OP_PASS_BEGIN, 0, overlay, 3);
  gc_quads(&w, 0, 1, 2, 2);
  gc_lines(&w, 1, 1, 1);
  gc_words(&w, GPU_CMD_OP_POST, 0, post, 2);
  gc_record(&w, GPU_CMD_OP_END, 0, GPU_CMD_SIZE_END);
  gc_finish(&w);
  gpu_cmd_error err;
  memset(&prior, 0, sizeof prior);
  int got = gpu_cmd_validate(w.b, w.n, &prior, &next, &err);
  if (got != GPU_CMD_OK) {
    char text[96];
    gpu_cmd_describe(&err, text, sizeof text);
    fprintf(stderr, "FAIL: the frame at every limit: %s\n", text);
    failures++;
  }
  CHECK(next.vertex_count[1] == GPU_CMD_MAX_VERTICES && next.index_count[1] == GPU_CMD_MAX_INDICES);
  CHECK(next.mesh[GPU_CMD_MESH_CAP].live && next.texture[GPU_CMD_TEXTURE_CAP].live);
  CHECK(next.material[GPU_CMD_MATERIAL_CAP].live);
  free(w.b);
}

/* A frame of the records every frame needs, after the resource records that `resources` writes. */
static void minimal(gc_buf *w, void (*resources)(gc_buf *)) {
  gc_begin(w);
  if (resources) {
    resources(w);
  }
  gc_uniforms(w, 0, 0);
  uint32_t scene[3] = {0, 0, 0}, overlay[3] = {1, 0, 0}, post[2] = {0, 0};
  gc_words(w, GPU_CMD_OP_PASS_BEGIN, 0, scene, 3);
  gc_words(w, GPU_CMD_OP_PASS_BEGIN, 0, overlay, 3);
  gc_words(w, GPU_CMD_OP_POST, 0, post, 2);
  gc_record(w, GPU_CMD_OP_END, 0, GPU_CMD_SIZE_END);
  gc_finish(w);
}

static void create_texture_2_at_generation_1(gc_buf *w) { gc_texture(w, 1u << 12 | 2, 1, 1); }
static void create_texture_2_at_generation_0(gc_buf *w) { gc_texture(w, 2, 1, 1); }
static void destroy_retiring(gc_buf *w) {
  uint32_t h = (GPU_CMD_GENERATION_LIMIT - 1) << GPU_CMD_SLOT_BITS | 5;
  gc_words(w, GPU_CMD_OP_DESTROY, GPU_CMD_KIND_TEXTURE, &h, 1);
}
static void create_texture_5(gc_buf *w) {
  gc_texture(w, (GPU_CMD_GENERATION_LIMIT - 1) << GPU_CMD_SLOT_BITS | 5, 1, 1);
}
static void destroy_before_last(gc_buf *w) {
  uint32_t h = (GPU_CMD_GENERATION_LIMIT - 2) << GPU_CMD_SLOT_BITS | 5;
  gc_words(w, GPU_CMD_OP_DESTROY, GPU_CMD_KIND_TEXTURE, &h, 1);
}

static int check(void (*resources)(gc_buf *), const gpu_cmd_registry *from, gpu_cmd_registry *to) {
  gc_buf w;
  gpu_cmd_error err;
  minimal(&w, resources);
  int got = gpu_cmd_validate(w.b, w.n, from, to, &err);
  free(w.b);
  return got;
}

static void across_frames(void) {
  gc_buf w;
  gpu_cmd_error err;
  gpu_cmd_registry first, second;
  memset(&prior, 0, sizeof prior);
  gc_frame(&w, GC_ACCEPT);
  CHECK(gpu_cmd_validate(w.b, w.n, &prior, &first, &err) == GPU_CMD_OK);
  free(w.b);
  /* A frame of nothing passes; a frame using the destroyed texture fails, so its handle never matches again. */
  CHECK(check(NULL, &first, &second) == GPU_CMD_OK);
  gc_begin(&w);
  gc_uniforms(&w, 0, 0);
  uint32_t scene[3] = {0, 0, 0};
  gc_words(&w, GPU_CMD_OP_PASS_BEGIN, 0, scene, 3);
  gc_quads(&w, 2, 0, 0, 0);
  gc_finish(&w);
  CHECK(gpu_cmd_validate(w.b, w.n, &first, &second, &err) == GPU_CMD_DEAD_HANDLE && err.record == 2);
  free(w.b);
  /* The slot comes back at the next generation only. */
  CHECK(check(create_texture_2_at_generation_0, &first, &second) == GPU_CMD_DEAD_HANDLE);
  CHECK(check(create_texture_2_at_generation_1, &first, &second) == GPU_CMD_OK);
  CHECK(second.texture[2].live && second.texture[2].generation == 1);
  /* A slot destroyed one generation before the last moves to the last; destroyed at the last, it is retired, and no
   * handle makes it live again. */
  memset(&prior, 0, sizeof prior);
  prior.texture[5].live = 1;
  prior.texture[5].generation = GPU_CMD_GENERATION_LIMIT - 2;
  CHECK(check(destroy_before_last, &prior, &first) == GPU_CMD_OK);
  CHECK(!first.texture[5].retired && first.texture[5].generation == GPU_CMD_GENERATION_LIMIT - 1);
  memset(&prior, 0, sizeof prior);
  prior.texture[5].live = 1;
  prior.texture[5].generation = GPU_CMD_GENERATION_LIMIT - 1;
  CHECK(check(destroy_retiring, &prior, &first) == GPU_CMD_OK);
  CHECK(first.texture[5].retired && !first.texture[5].live);
  CHECK(check(create_texture_5, &first, &second) == GPU_CMD_DEAD_HANDLE);
}

static void describe(void) {
  char text[96];
  gpu_cmd_error err = {GPU_CMD_DEAD_HANDLE, 3, 96, GPU_CMD_OP_DRAW_MESH};
  size_t n = gpu_cmd_describe(&err, text, sizeof text);
  CHECK(strcmp(text, "DEAD_HANDLE at byte 96 (record 3, op 0x21 DRAW_MESH)") == 0 && n == strlen(text));
  gpu_cmd_error header = {GPU_CMD_BAD_MAGIC, 0, 0, 0};
  gpu_cmd_describe(&header, text, sizeof text);
  CHECK(strcmp(text, "BAD_MAGIC in the header") == 0);
  CHECK(gpu_cmd_describe(&err, text, 5) == 4 && strcmp(text, "DEAD") == 0);
  /* Each fault's name is its constant's name without GPU_CMD_. */
#define NAMED(f) CHECK(strcmp(gpu_cmd_fault_name(f), &#f[8]) == 0)
  NAMED(GPU_CMD_OK); NAMED(GPU_CMD_BAD_MAGIC); NAMED(GPU_CMD_BAD_VERSION); NAMED(GPU_CMD_TRUNCATED);
  NAMED(GPU_CMD_BAD_SIZE); NAMED(GPU_CMD_UNKNOWN_OP); NAMED(GPU_CMD_OUT_OF_ORDER); NAMED(GPU_CMD_DEAD_HANDLE);
  NAMED(GPU_CMD_INDEX_OUT_OF_RANGE); NAMED(GPU_CMD_RANGE_OUT_OF_MESH); NAMED(GPU_CMD_OVER_CAPACITY);
  NAMED(GPU_CMD_BAD_TEXTURE_SIZE); NAMED(GPU_CMD_BAD_PALETTE);
  CHECK(strcmp(gpu_cmd_fault_name(99), "UNKNOWN_FAULT") == 0 && strcmp(gpu_cmd_op_name(0x77), "?") == 0);
}

int main(void) {
  accepts();
  edges();
  rejects();
  across_frames();
  describe();
  if (failures) {
    fprintf(stderr, "%d failed\n", failures);
    return 1;
  }
  printf("ok: %zu rejecting cases\n", sizeof REJECTS / sizeof *REJECTS);
  return 0;
}
