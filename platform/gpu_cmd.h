/* Copyright 2026 Hopline Private Limited
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * The C side of gpu_cmd v1, the render command buffer that crosses the FFI as one byte string. Spec 0007 owns the
 * format ("The command buffer format") and engine/gpu_cmd/src/format.rt holds it in Rattle: every constant here is
 * GPU_CMD_ and that file's name. The record structs are for executors on little-endian hosts; the validator reads
 * bytes, so it needs no alignment. gpu_cmd_validate checks a whole buffer against every rule of 0007 before a single
 * GPU call (specs/0008-platform.md).
 */
#ifndef MIMESIS_PLATFORM_GPU_CMD_H
#define MIMESIS_PLATFORM_GPU_CMD_H

#include <stddef.h>
#include <stdint.h>

#if defined(__BYTE_ORDER__) && __BYTE_ORDER__ != __ORDER_LITTLE_ENDIAN__
#error "gpu_cmd records are little-endian"
#endif

#define GPU_CMD_MAGIC 0x3143474Du /* "MGC1" */
#define GPU_CMD_VERSION 1u
#define GPU_CMD_HEADER_SIZE 16u
#define GPU_CMD_RECORD_HEADER_SIZE 8u

#define GPU_CMD_OP_MESH_CREATE 0x01u
#define GPU_CMD_OP_TEXTURE_CREATE 0x02u
#define GPU_CMD_OP_DESTROY 0x03u
#define GPU_CMD_OP_MATERIAL_SET 0x04u
#define GPU_CMD_OP_PALETTE_SET 0x05u
#define GPU_CMD_OP_FRAME_UNIFORMS 0x10u
#define GPU_CMD_OP_PASS_BEGIN 0x11u
#define GPU_CMD_OP_DRAW_SKY 0x20u
#define GPU_CMD_OP_DRAW_MESH 0x21u
#define GPU_CMD_OP_DRAW_QUADS 0x22u
#define GPU_CMD_OP_DRAW_LINES 0x23u
#define GPU_CMD_OP_POST 0x30u
#define GPU_CMD_OP_END 0x3Fu

/* The sizes of the fixed-size records, record header included. */
#define GPU_CMD_SIZE_DESTROY 12u
#define GPU_CMD_SIZE_MATERIAL_SET 28u
#define GPU_CMD_SIZE_FRAME_UNIFORMS 456u
#define GPU_CMD_SIZE_PASS_BEGIN 20u
#define GPU_CMD_SIZE_DRAW_SKY 20u
#define GPU_CMD_SIZE_DRAW_MESH 96u
#define GPU_CMD_SIZE_POST 16u
#define GPU_CMD_SIZE_END 8u

/* Live resources of each kind; per frame for draws, quads, lines and upload bytes. */
#define GPU_CMD_MESH_CAP 1024u
#define GPU_CMD_TEXTURE_CAP 256u
#define GPU_CMD_MATERIAL_CAP 256u
#define GPU_CMD_DRAW_CAP 4096u
#define GPU_CMD_QUAD_CAP 8192u
#define GPU_CMD_LINE_CAP 8192u
#define GPU_CMD_SPOT_CAP 4u
#define GPU_CMD_UPLOAD_CAP (8u * 1024u * 1024u)

#define GPU_CMD_MAX_VERTICES 65535u
#define GPU_CMD_MAX_INDICES 196605u
#define GPU_CMD_MAX_TEXTURE_SIDE 256u
#define GPU_CMD_MAX_PALETTE 256u

/* A handle is generation << 12 | slot, slot 1..=cap of its kind; 0 is no resource. A slot whose generation would
 * reach GPU_CMD_GENERATION_LIMIT is retired, so a handle value is never given out twice. */
#define GPU_CMD_SLOT_BITS 12u
#define GPU_CMD_SLOT_MASK 0xFFFu
#define GPU_CMD_GENERATION_LIMIT (1u << 20)

#define GPU_CMD_VERTEX_SIZE 28u
#define GPU_CMD_QUAD_WORDS 8u
#define GPU_CMD_LINE_WORDS 7u
#define GPU_CMD_FRAME_UNIFORM_WORDS 112u

/* DESTROY's kind, in bits 0-1 of its record flags. */
#define GPU_CMD_KIND_MESH 0u
#define GPU_CMD_KIND_TEXTURE 1u
#define GPU_CMD_KIND_MATERIAL 2u

/* Words of FRAME_UNIFORMS. Each spot is 12 words: pos.xyz, range, dir.xyz, cos_outer, color.rgb, cos_inner. */
#define GPU_CMD_FU_VIEW_PROJ 0u
#define GPU_CMD_FU_INV_VIEW_PROJ 16u
#define GPU_CMD_FU_CAMERA_POS 32u
#define GPU_CMD_FU_TIME_S 35u
#define GPU_CMD_FU_AMBIENT 36u
#define GPU_CMD_FU_SUN_DIR 40u
#define GPU_CMD_FU_SUN_COLOR 44u
#define GPU_CMD_FU_FOG_COLOR 48u
#define GPU_CMD_FU_FOG_ON 51u
#define GPU_CMD_FU_FOG_START 52u
#define GPU_CMD_FU_FOG_END 53u
#define GPU_CMD_FU_SPOT_COUNT 56u
#define GPU_CMD_FU_SPOTS 60u
#define GPU_CMD_FU_SPOT_WORDS 12u

typedef struct { uint32_t magic; uint16_t version, flags; uint32_t total_len, cmd_count; } gpu_cmd_header;
typedef struct { uint16_t op, flags; uint32_t size; } gpu_cmd_record;
/* pos f32x3, uv f32x2, normal snorm8x4 (w ignored), color unorm8x4: the layout of 0008's pipelines. */
typedef struct { float pos[3]; float uv[2]; int8_t normal[4]; uint8_t color[4]; } gpu_cmd_vertex;
/* Then vertex_count vertices, and index_count u16 indices zero-padded to 4 bytes. */
typedef struct { gpu_cmd_record rec; uint32_t handle, vertex_count, index_count; } gpu_cmd_mesh_create;
/* size is w | h << 16; then w * h RGBA8 texels, top row first. */
typedef struct { gpu_cmd_record rec; uint32_t handle, size; } gpu_cmd_texture_create;
typedef struct { gpu_cmd_record rec; uint32_t handle; } gpu_cmd_destroy;
/* flags: bit 0 unlit, 1 cutout at alpha < 0.5, 2 double-sided, 3 multiply vertex colour. */
typedef struct { gpu_cmd_record rec; uint32_t handle, texture, base_color, emissive, flags; } gpu_cmd_material_set;
/* Then count colours. */
typedef struct { gpu_cmd_record rec; uint32_t count; } gpu_cmd_palette_set;
typedef struct { gpu_cmd_record rec; uint32_t words[GPU_CMD_FRAME_UNIFORM_WORDS]; } gpu_cmd_frame_uniforms;
typedef struct { gpu_cmd_record rec; uint32_t pass, clear_color, clear_flags; } gpu_cmd_pass_begin;
typedef struct { gpu_cmd_record rec; uint32_t zenith, mid, horizon; } gpu_cmd_draw_sky;
/* flags bit 0 is the screen-door ghost; model is column-major. */
typedef struct {
  gpu_cmd_record rec;
  uint32_t mesh, material, first_index, index_count, tint, flags;
  float model[16];
} gpu_cmd_draw_mesh;
/* Then count quads; space 0 is world billboards, 1 screen pixels. */
typedef struct { gpu_cmd_record rec; uint32_t texture, space, count; } gpu_cmd_draw_quads;
typedef struct { float x, y, z, w, h; uint32_t uv0, uv1, color; } gpu_cmd_quad;
/* Then count lines. */
typedef struct { gpu_cmd_record rec; uint32_t space, count; } gpu_cmd_draw_lines;
typedef struct { float a[3], b[3]; uint32_t color; } gpu_cmd_line;
/* flags: bit 0 palette quantise, bit 1 dither. */
typedef struct { gpu_cmd_record rec; uint32_t dither, flags; } gpu_cmd_post;
typedef struct { gpu_cmd_record rec; } gpu_cmd_end;

#define GPU_CMD_AT(type, field, at) _Static_assert(offsetof(type, field) == (at), #type "." #field " is at " #at)
#define GPU_CMD_SIZE(type, size) _Static_assert(sizeof(type) == (size), #type " is " #size " bytes")
GPU_CMD_SIZE(gpu_cmd_header, GPU_CMD_HEADER_SIZE);
GPU_CMD_AT(gpu_cmd_header, magic, 0); GPU_CMD_AT(gpu_cmd_header, version, 4); GPU_CMD_AT(gpu_cmd_header, flags, 6);
GPU_CMD_AT(gpu_cmd_header, total_len, 8); GPU_CMD_AT(gpu_cmd_header, cmd_count, 12);
GPU_CMD_SIZE(gpu_cmd_record, GPU_CMD_RECORD_HEADER_SIZE);
GPU_CMD_AT(gpu_cmd_record, op, 0); GPU_CMD_AT(gpu_cmd_record, flags, 2); GPU_CMD_AT(gpu_cmd_record, size, 4);
GPU_CMD_SIZE(gpu_cmd_vertex, GPU_CMD_VERTEX_SIZE);
GPU_CMD_AT(gpu_cmd_vertex, pos, 0); GPU_CMD_AT(gpu_cmd_vertex, uv, 12); GPU_CMD_AT(gpu_cmd_vertex, normal, 20);
GPU_CMD_AT(gpu_cmd_vertex, color, 24);
GPU_CMD_SIZE(gpu_cmd_mesh_create, 20);
GPU_CMD_AT(gpu_cmd_mesh_create, handle, 8); GPU_CMD_AT(gpu_cmd_mesh_create, vertex_count, 12);
GPU_CMD_AT(gpu_cmd_mesh_create, index_count, 16);
GPU_CMD_SIZE(gpu_cmd_texture_create, 16);
GPU_CMD_AT(gpu_cmd_texture_create, handle, 8); GPU_CMD_AT(gpu_cmd_texture_create, size, 12);
GPU_CMD_SIZE(gpu_cmd_destroy, GPU_CMD_SIZE_DESTROY);
GPU_CMD_AT(gpu_cmd_destroy, handle, 8);
GPU_CMD_SIZE(gpu_cmd_material_set, GPU_CMD_SIZE_MATERIAL_SET);
GPU_CMD_AT(gpu_cmd_material_set, handle, 8); GPU_CMD_AT(gpu_cmd_material_set, texture, 12);
GPU_CMD_AT(gpu_cmd_material_set, base_color, 16); GPU_CMD_AT(gpu_cmd_material_set, emissive, 20);
GPU_CMD_AT(gpu_cmd_material_set, flags, 24);
GPU_CMD_SIZE(gpu_cmd_palette_set, 12);
GPU_CMD_AT(gpu_cmd_palette_set, count, 8);
GPU_CMD_SIZE(gpu_cmd_frame_uniforms, GPU_CMD_SIZE_FRAME_UNIFORMS);
GPU_CMD_AT(gpu_cmd_frame_uniforms, words, 8);
GPU_CMD_SIZE(gpu_cmd_pass_begin, GPU_CMD_SIZE_PASS_BEGIN);
GPU_CMD_AT(gpu_cmd_pass_begin, pass, 8); GPU_CMD_AT(gpu_cmd_pass_begin, clear_color, 12);
GPU_CMD_AT(gpu_cmd_pass_begin, clear_flags, 16);
GPU_CMD_SIZE(gpu_cmd_draw_sky, GPU_CMD_SIZE_DRAW_SKY);
GPU_CMD_AT(gpu_cmd_draw_sky, zenith, 8); GPU_CMD_AT(gpu_cmd_draw_sky, mid, 12);
GPU_CMD_AT(gpu_cmd_draw_sky, horizon, 16);
GPU_CMD_SIZE(gpu_cmd_draw_mesh, GPU_CMD_SIZE_DRAW_MESH);
GPU_CMD_AT(gpu_cmd_draw_mesh, mesh, 8); GPU_CMD_AT(gpu_cmd_draw_mesh, material, 12);
GPU_CMD_AT(gpu_cmd_draw_mesh, first_index, 16); GPU_CMD_AT(gpu_cmd_draw_mesh, index_count, 20);
GPU_CMD_AT(gpu_cmd_draw_mesh, tint, 24); GPU_CMD_AT(gpu_cmd_draw_mesh, flags, 28);
GPU_CMD_AT(gpu_cmd_draw_mesh, model, 32);
GPU_CMD_SIZE(gpu_cmd_draw_quads, 20);
GPU_CMD_AT(gpu_cmd_draw_quads, texture, 8); GPU_CMD_AT(gpu_cmd_draw_quads, space, 12);
GPU_CMD_AT(gpu_cmd_draw_quads, count, 16);
GPU_CMD_SIZE(gpu_cmd_quad, GPU_CMD_QUAD_WORDS * 4);
GPU_CMD_AT(gpu_cmd_quad, x, 0); GPU_CMD_AT(gpu_cmd_quad, w, 12); GPU_CMD_AT(gpu_cmd_quad, h, 16);
GPU_CMD_AT(gpu_cmd_quad, uv0, 20); GPU_CMD_AT(gpu_cmd_quad, uv1, 24); GPU_CMD_AT(gpu_cmd_quad, color, 28);
GPU_CMD_SIZE(gpu_cmd_draw_lines, 16);
GPU_CMD_AT(gpu_cmd_draw_lines, space, 8); GPU_CMD_AT(gpu_cmd_draw_lines, count, 12);
GPU_CMD_SIZE(gpu_cmd_line, GPU_CMD_LINE_WORDS * 4);
GPU_CMD_AT(gpu_cmd_line, a, 0); GPU_CMD_AT(gpu_cmd_line, b, 12); GPU_CMD_AT(gpu_cmd_line, color, 24);
GPU_CMD_SIZE(gpu_cmd_post, GPU_CMD_SIZE_POST);
GPU_CMD_AT(gpu_cmd_post, dither, 8); GPU_CMD_AT(gpu_cmd_post, flags, 12);
GPU_CMD_SIZE(gpu_cmd_end, GPU_CMD_SIZE_END);

/* What is wrong with a buffer: engine/gpu_cmd's Fault, plus OK. BAD_SIZE also covers a field outside its range. */
enum {
  GPU_CMD_OK = 0, GPU_CMD_BAD_MAGIC, GPU_CMD_BAD_VERSION, GPU_CMD_TRUNCATED, GPU_CMD_BAD_SIZE, GPU_CMD_UNKNOWN_OP,
  GPU_CMD_OUT_OF_ORDER, GPU_CMD_DEAD_HANDLE, GPU_CMD_INDEX_OUT_OF_RANGE, GPU_CMD_RANGE_OUT_OF_MESH,
  GPU_CMD_OVER_CAPACITY, GPU_CMD_BAD_TEXTURE_SIZE, GPU_CMD_BAD_PALETTE
};

/* Where a fault is: the record's number from 0, its byte offset and its op (0 for the header). */
typedef struct { int fault; uint32_t record, offset; uint16_t op; } gpu_cmd_error;

typedef struct { uint32_t generation; uint8_t live, retired; } gpu_cmd_slot;

/* The live resources, carried from frame to frame by the executor; slot 0 of each kind is unused. All zero is
 * empty. */
typedef struct {
  gpu_cmd_slot mesh[GPU_CMD_MESH_CAP + 1];
  gpu_cmd_slot texture[GPU_CMD_TEXTURE_CAP + 1];
  gpu_cmd_slot material[GPU_CMD_MATERIAL_CAP + 1];
  uint32_t vertex_count[GPU_CMD_MESH_CAP + 1], index_count[GPU_CMD_MESH_CAP + 1];
} gpu_cmd_registry;

/* Checks a whole frame, `len` bytes, against `prior`, the registry after the last frame that passed. On success it
 * returns GPU_CMD_OK with `next` the registry after this frame. Otherwise it returns the fault, also in `err` with
 * where it is, and `next` is not meaningful: the caller keeps `prior` and draws nothing. */
int gpu_cmd_validate(const uint8_t *buf, size_t len, const gpu_cmd_registry *prior, gpu_cmd_registry *next,
                     gpu_cmd_error *err);

const char *gpu_cmd_fault_name(int fault);
const char *gpu_cmd_op_name(uint16_t op);
/* "DEAD_HANDLE at byte 96 (record 3, DRAW_MESH)" into dst, NUL-terminated; returns its length without the NUL. */
size_t gpu_cmd_describe(const gpu_cmd_error *err, char *dst, size_t dst_len);

#endif
