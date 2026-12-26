/* Copyright 2026 Hopline Private Limited
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * The validator of gpu_cmd v1 (specs/0007-render-audio.md, "The command buffer format"), pure C with no SDL. It checks
 * the same things in the same order as engine/gpu_cmd's Writer, so every frame the Writer finishes passes, and it is
 * the boundary check for frames that didn't come from it.
 */
#include <stdio.h>
#include <string.h>

#include "platform/gpu_cmd.h"

/* Where a frame is in the order, which only moves forward: engine/gpu_cmd/src/writer.rt's stages. */
enum { RESOURCES, UNIFORMS, SCENE, MESHES, WORLD_QUADS, WORLD_LINES, OVERLAY, OVERLAY_LINES, POSTED, ENDED };

typedef struct {
  const uint8_t *buf;
  gpu_cmd_registry *reg;
  uint32_t record, offset, size;
  uint16_t op, flags;
  int stage;
  uint64_t upload, draws, quads, lines;
} frame;

static uint32_t u32_at(const uint8_t *b, size_t at) {
  return (uint32_t)b[at] | (uint32_t)b[at + 1] << 8 | (uint32_t)b[at + 2] << 16 | (uint32_t)b[at + 3] << 24;
}

static uint16_t u16_at(const uint8_t *b, size_t at) { return (uint16_t)(b[at] | b[at + 1] << 8); }

/* Word `i` of the current record's payload. */
static uint32_t word(const frame *f, uint32_t i) { return u32_at(f->buf, f->offset + 8u + 4u * i); }

static int fault(gpu_cmd_error *err, int code, uint32_t record, uint32_t offset, uint16_t op) {
  err->fault = code;
  err->record = record;
  err->offset = offset;
  err->op = op;
  return code;
}

static gpu_cmd_slot *slots(gpu_cmd_registry *r, uint32_t kind, uint32_t *cap) {
  switch (kind) {
    case GPU_CMD_KIND_MESH: *cap = GPU_CMD_MESH_CAP; return r->mesh;
    case GPU_CMD_KIND_TEXTURE: *cap = GPU_CMD_TEXTURE_CAP; return r->texture;
    default: *cap = GPU_CMD_MATERIAL_CAP; return r->material;
  }
}

/* The slot of a live handle of `kind`, or 0. */
static uint32_t live_slot(gpu_cmd_registry *r, uint32_t kind, uint32_t handle) {
  uint32_t cap, slot = handle & GPU_CMD_SLOT_MASK;
  gpu_cmd_slot *s = slots(r, kind, &cap);
  if (slot == 0 || slot > cap || !s[slot].live || s[slot].generation != handle >> GPU_CMD_SLOT_BITS) {
    return 0;
  }
  return slot;
}

/* Makes a new handle of `kind` live: its slot must be in range, free, not retired and at the handle's generation.
 * Returns the slot, or 0 with the fault in *code. */
static uint32_t take(gpu_cmd_registry *r, uint32_t kind, uint32_t handle, int *code) {
  uint32_t cap, slot = handle & GPU_CMD_SLOT_MASK;
  gpu_cmd_slot *s = slots(r, kind, &cap);
  if (slot > cap) {
    *code = GPU_CMD_OVER_CAPACITY;
    return 0;
  }
  if (slot == 0 || s[slot].live || s[slot].retired || s[slot].generation != handle >> GPU_CMD_SLOT_BITS) {
    *code = GPU_CMD_DEAD_HANDLE;
    return 0;
  }
  s[slot].live = 1;
  return slot;
}

/* Frees a live handle's slot and moves its generation on, or retires the slot at the last generation. */
static int release(gpu_cmd_registry *r, uint32_t kind, uint32_t handle) {
  uint32_t cap, slot = live_slot(r, kind, handle);
  gpu_cmd_slot *s = slots(r, kind, &cap);
  if (slot == 0) {
    return 0;
  }
  s[slot].live = 0;
  if (s[slot].generation < GPU_CMD_GENERATION_LIMIT - 1) {
    s[slot].generation++;
  } else {
    s[slot].retired = 1;
  }
  return 1;
}

static int is_texture(gpu_cmd_registry *r, uint32_t handle) {
  return handle == 0 || live_slot(r, GPU_CMD_KIND_TEXTURE, handle) != 0;
}

/* Whether the order allows the current record, and the stage after it. The record's size is already checked. */
static int allowed(const frame *f, int *after) {
  int s = f->stage;
  uint32_t which;
  switch (f->op) {
    case GPU_CMD_OP_MESH_CREATE:
    case GPU_CMD_OP_TEXTURE_CREATE:
    case GPU_CMD_OP_DESTROY:
    case GPU_CMD_OP_MATERIAL_SET:
    case GPU_CMD_OP_PALETTE_SET: *after = RESOURCES; return s == RESOURCES;
    case GPU_CMD_OP_FRAME_UNIFORMS: *after = UNIFORMS; return s == RESOURCES;
    case GPU_CMD_OP_PASS_BEGIN:
      which = word(f, 0);
      *after = which == 0 ? SCENE : OVERLAY;
      return which == 0 ? s == UNIFORMS : which == 1 && s >= SCENE && s <= WORLD_LINES;
    case GPU_CMD_OP_DRAW_SKY: *after = MESHES; return s == SCENE;
    case GPU_CMD_OP_DRAW_MESH: *after = MESHES; return s >= SCENE && s <= MESHES;
    case GPU_CMD_OP_DRAW_QUADS:
      which = word(f, 1);
      *after = which == 0 ? WORLD_QUADS : OVERLAY;
      return which == 0 ? s >= SCENE && s <= WORLD_QUADS : which == 1 && s == OVERLAY;
    case GPU_CMD_OP_DRAW_LINES:
      which = word(f, 0);
      *after = which == 0 ? WORLD_LINES : OVERLAY_LINES;
      return which == 0 ? s >= SCENE && s <= WORLD_LINES : which == 1 && s >= OVERLAY && s <= OVERLAY_LINES;
    case GPU_CMD_OP_POST: *after = POSTED; return s >= OVERLAY && s <= OVERLAY_LINES;
    default: *after = ENDED; return s == POSTED;
  }
}

/* The fixed size of an op, 0 for a variable-size one, or -1 for an op the format doesn't have. */
static int64_t fixed_size(uint16_t op) {
  switch (op) {
    case GPU_CMD_OP_MESH_CREATE:
    case GPU_CMD_OP_TEXTURE_CREATE:
    case GPU_CMD_OP_PALETTE_SET:
    case GPU_CMD_OP_DRAW_QUADS:
    case GPU_CMD_OP_DRAW_LINES: return 0;
    case GPU_CMD_OP_DESTROY: return GPU_CMD_SIZE_DESTROY;
    case GPU_CMD_OP_MATERIAL_SET: return GPU_CMD_SIZE_MATERIAL_SET;
    case GPU_CMD_OP_FRAME_UNIFORMS: return GPU_CMD_SIZE_FRAME_UNIFORMS;
    case GPU_CMD_OP_PASS_BEGIN: return GPU_CMD_SIZE_PASS_BEGIN;
    case GPU_CMD_OP_DRAW_SKY: return GPU_CMD_SIZE_DRAW_SKY;
    case GPU_CMD_OP_DRAW_MESH: return GPU_CMD_SIZE_DRAW_MESH;
    case GPU_CMD_OP_POST: return GPU_CMD_SIZE_POST;
    case GPU_CMD_OP_END: return GPU_CMD_SIZE_END;
    default: return -1;
  }
}

/* The smallest size of a variable-size record: its header and the fixed words before its items. */
static uint32_t least_size(uint16_t op) {
  switch (op) {
    case GPU_CMD_OP_MESH_CREATE: return 20;
    case GPU_CMD_OP_TEXTURE_CREATE: return 16;
    case GPU_CMD_OP_PALETTE_SET: return 12;
    case GPU_CMD_OP_DRAW_QUADS: return 20;
    default: return 16;
  }
}

static int is_side(uint32_t s) { return s >= 1 && s <= GPU_CMD_MAX_TEXTURE_SIDE && (s & (s - 1)) == 0; }

/* The checks of one record's payload, once its size, op, flags and place in the order are right. */
static int payload(frame *f) {
  gpu_cmd_registry *r = f->reg;
  int code = GPU_CMD_OK;
  switch (f->op) {
    case GPU_CMD_OP_MESH_CREATE: {
      uint32_t handle = word(f, 0), vertices = word(f, 1), indices = word(f, 2);
      if (vertices == 0 || vertices > GPU_CMD_MAX_VERTICES || indices % 3 != 0 || indices > GPU_CMD_MAX_INDICES) {
        return GPU_CMD_BAD_SIZE;
      }
      uint64_t index_bytes = ((uint64_t)indices * 2 + 3) / 4 * 4;
      uint64_t bytes = (uint64_t)vertices * GPU_CMD_VERTEX_SIZE + index_bytes;
      if (f->size != 20 + bytes) {
        return GPU_CMD_BAD_SIZE;
      }
      size_t at = f->offset + 20u + vertices * GPU_CMD_VERTEX_SIZE;
      if (indices % 2 == 1 && u16_at(f->buf, at + 2u * indices) != 0) {
        return GPU_CMD_BAD_SIZE;
      }
      for (uint32_t i = 0; i < indices; i++) {
        if (u16_at(f->buf, at + 2u * i) >= vertices) {
          return GPU_CMD_INDEX_OUT_OF_RANGE;
        }
      }
      if (f->upload + bytes > GPU_CMD_UPLOAD_CAP) {
        return GPU_CMD_OVER_CAPACITY;
      }
      uint32_t slot = take(r, GPU_CMD_KIND_MESH, handle, &code);
      if (slot == 0) {
        return code;
      }
      f->upload += bytes;
      r->vertex_count[slot] = vertices;
      r->index_count[slot] = indices;
      return GPU_CMD_OK;
    }
    case GPU_CMD_OP_TEXTURE_CREATE: {
      uint32_t handle = word(f, 0), w = word(f, 1) & 0xFFFFu, h = word(f, 1) >> 16;
      uint64_t bytes = (uint64_t)w * h * 4;
      if (!is_side(w) || !is_side(h) || f->size != 16 + bytes) {
        return GPU_CMD_BAD_TEXTURE_SIZE;
      }
      if (f->upload + bytes > GPU_CMD_UPLOAD_CAP) {
        return GPU_CMD_OVER_CAPACITY;
      }
      if (take(r, GPU_CMD_KIND_TEXTURE, handle, &code) == 0) {
        return code;
      }
      f->upload += bytes;
      return GPU_CMD_OK;
    }
    case GPU_CMD_OP_DESTROY:
      return release(r, f->flags, word(f, 0)) ? GPU_CMD_OK : GPU_CMD_DEAD_HANDLE;
    case GPU_CMD_OP_MATERIAL_SET: {
      uint32_t handle = word(f, 0);
      if (!is_texture(r, word(f, 1))) {
        return GPU_CMD_DEAD_HANDLE;
      }
      /* A live material is changed; any other handle has to be a new one. */
      if (live_slot(r, GPU_CMD_KIND_MATERIAL, handle) == 0 && take(r, GPU_CMD_KIND_MATERIAL, handle, &code) == 0) {
        return code;
      }
      return GPU_CMD_OK;
    }
    case GPU_CMD_OP_PALETTE_SET: {
      uint32_t count = word(f, 0);
      if (count == 0 || count > GPU_CMD_MAX_PALETTE) {
        return GPU_CMD_BAD_PALETTE;
      }
      return f->size == 12 + 4 * count ? GPU_CMD_OK : GPU_CMD_BAD_SIZE;
    }
    case GPU_CMD_OP_FRAME_UNIFORMS:
      if (word(f, GPU_CMD_FU_SPOT_COUNT) > GPU_CMD_SPOT_CAP) {
        return GPU_CMD_OVER_CAPACITY;
      }
      return word(f, GPU_CMD_FU_FOG_ON) <= 1 ? GPU_CMD_OK : GPU_CMD_BAD_SIZE;
    case GPU_CMD_OP_DRAW_MESH: {
      uint32_t slot = live_slot(r, GPU_CMD_KIND_MESH, word(f, 0)), first = word(f, 2), count = word(f, 3);
      if (slot == 0 || live_slot(r, GPU_CMD_KIND_MATERIAL, word(f, 1)) == 0) {
        return GPU_CMD_DEAD_HANDLE;
      }
      if (first > r->index_count[slot] || count > r->index_count[slot] - first) {
        return GPU_CMD_RANGE_OUT_OF_MESH;
      }
      return ++f->draws > GPU_CMD_DRAW_CAP ? GPU_CMD_OVER_CAPACITY : GPU_CMD_OK;
    }
    case GPU_CMD_OP_DRAW_QUADS: {
      uint32_t count = word(f, 2);
      if (!is_texture(r, word(f, 0))) {
        return GPU_CMD_DEAD_HANDLE;
      }
      if ((f->quads += count) > GPU_CMD_QUAD_CAP) {
        return GPU_CMD_OVER_CAPACITY;
      }
      return f->size == 20 + (uint64_t)count * GPU_CMD_QUAD_WORDS * 4 ? GPU_CMD_OK : GPU_CMD_BAD_SIZE;
    }
    case GPU_CMD_OP_DRAW_LINES: {
      uint32_t count = word(f, 1);
      if ((f->lines += count) > GPU_CMD_LINE_CAP) {
        return GPU_CMD_OVER_CAPACITY;
      }
      return f->size == 16 + (uint64_t)count * GPU_CMD_LINE_WORDS * 4 ? GPU_CMD_OK : GPU_CMD_BAD_SIZE;
    }
    case GPU_CMD_OP_POST:
      return word(f, 0) <= 255 ? GPU_CMD_OK : GPU_CMD_BAD_SIZE;
    default:
      return GPU_CMD_OK;
  }
}

int gpu_cmd_validate(const uint8_t *buf, size_t len, const gpu_cmd_registry *prior, gpu_cmd_registry *next,
                     gpu_cmd_error *err) {
  memset(err, 0, sizeof *err);
  if (buf == NULL || len < GPU_CMD_HEADER_SIZE) {
    return fault(err, GPU_CMD_TRUNCATED, 0, 0, 0);
  }
  if (u32_at(buf, 0) != GPU_CMD_MAGIC) {
    return fault(err, GPU_CMD_BAD_MAGIC, 0, 0, 0);
  }
  if (u16_at(buf, 4) != GPU_CMD_VERSION || u16_at(buf, 6) != 0) {
    return fault(err, GPU_CMD_BAD_VERSION, 0, 0, 0);
  }
  uint32_t total = u32_at(buf, 8), count = u32_at(buf, 12);
  if (total > len) {
    return fault(err, GPU_CMD_TRUNCATED, 0, 0, 0);
  }
  if (total != len || len % 4 != 0) {
    return fault(err, GPU_CMD_BAD_SIZE, 0, 0, 0);
  }
  memcpy(next, prior, sizeof *next);
  frame f = {.buf = buf, .reg = next, .stage = RESOURCES};
  uint32_t at = GPU_CMD_HEADER_SIZE;
  for (; at < total; f.record++) {
    f.offset = at;
    if (total - at < GPU_CMD_RECORD_HEADER_SIZE) {
      return fault(err, GPU_CMD_TRUNCATED, f.record, at, 0);
    }
    f.op = u16_at(buf, at);
    f.flags = u16_at(buf, at + 2);
    f.size = u32_at(buf, at + 4);
    if (f.size < GPU_CMD_RECORD_HEADER_SIZE || f.size % 4 != 0) {
      return fault(err, GPU_CMD_BAD_SIZE, f.record, at, f.op);
    }
    if (f.size > total - at) {
      return fault(err, GPU_CMD_TRUNCATED, f.record, at, f.op);
    }
    int64_t fixed = fixed_size(f.op);
    if (fixed < 0) {
      return fault(err, GPU_CMD_UNKNOWN_OP, f.record, at, f.op);
    }
    /* Only DESTROY has flags: the kind, 0 to 2. */
    if (f.op == GPU_CMD_OP_DESTROY ? f.flags > GPU_CMD_KIND_MATERIAL : f.flags != 0) {
      return fault(err, GPU_CMD_BAD_SIZE, f.record, at, f.op);
    }
    if (fixed > 0 ? f.size != (uint32_t)fixed : f.size < least_size(f.op)) {
      return fault(err, GPU_CMD_BAD_SIZE, f.record, at, f.op);
    }
    int after;
    if (!allowed(&f, &after)) {
      return fault(err, GPU_CMD_OUT_OF_ORDER, f.record, at, f.op);
    }
    int code = payload(&f);
    if (code != GPU_CMD_OK) {
      return fault(err, code, f.record, at, f.op);
    }
    f.stage = after;
    at += f.size;
  }
  if (f.stage != ENDED) {
    return fault(err, GPU_CMD_TRUNCATED, f.record, at, 0);
  }
  if (f.record != count) {
    return fault(err, GPU_CMD_BAD_SIZE, 0, 0, 0);
  }
  return GPU_CMD_OK;
}

const char *gpu_cmd_fault_name(int fault) {
  static const char *const names[] = {
      "OK", "BAD_MAGIC", "BAD_VERSION", "TRUNCATED", "BAD_SIZE", "UNKNOWN_OP", "OUT_OF_ORDER", "DEAD_HANDLE",
      "INDEX_OUT_OF_RANGE", "RANGE_OUT_OF_MESH", "OVER_CAPACITY", "BAD_TEXTURE_SIZE", "BAD_PALETTE",
  };
  return fault >= 0 && fault < (int)(sizeof names / sizeof *names) ? names[fault] : "UNKNOWN_FAULT";
}

const char *gpu_cmd_op_name(uint16_t op) {
  switch (op) {
    case GPU_CMD_OP_MESH_CREATE: return "MESH_CREATE";
    case GPU_CMD_OP_TEXTURE_CREATE: return "TEXTURE_CREATE";
    case GPU_CMD_OP_DESTROY: return "DESTROY";
    case GPU_CMD_OP_MATERIAL_SET: return "MATERIAL_SET";
    case GPU_CMD_OP_PALETTE_SET: return "PALETTE_SET";
    case GPU_CMD_OP_FRAME_UNIFORMS: return "FRAME_UNIFORMS";
    case GPU_CMD_OP_PASS_BEGIN: return "PASS_BEGIN";
    case GPU_CMD_OP_DRAW_SKY: return "DRAW_SKY";
    case GPU_CMD_OP_DRAW_MESH: return "DRAW_MESH";
    case GPU_CMD_OP_DRAW_QUADS: return "DRAW_QUADS";
    case GPU_CMD_OP_DRAW_LINES: return "DRAW_LINES";
    case GPU_CMD_OP_POST: return "POST";
    case GPU_CMD_OP_END: return "END";
    default: return "?";
  }
}

size_t gpu_cmd_describe(const gpu_cmd_error *err, char *dst, size_t dst_len) {
  int n;
  if (err->op == 0 && err->offset == 0) {
    n = snprintf(dst, dst_len, "%s in the header", gpu_cmd_fault_name(err->fault));
  } else {
    n = snprintf(dst, dst_len, "%s at byte %u (record %u, op 0x%02X %s)", gpu_cmd_fault_name(err->fault),
                 (unsigned)err->offset, (unsigned)err->record, (unsigned)err->op, gpu_cmd_op_name(err->op));
  }
  if (n < 0 || dst_len == 0) {
    return 0;
  }
  return (size_t)n < dst_len ? (size_t)n : dst_len - 1;
}
