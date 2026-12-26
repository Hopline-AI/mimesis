// Copyright 2026 Hopline Private Limited
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// Spec 0007's FRAME_UNIFORMS block (uniform slot 0), and 0007's colour format. A shader defines UNIFORM_SET before
// including it: 1 in a vertex shader, 3 in a fragment shader (SDL_GPU's SPIR-V resource sets, specs/0008-platform.md).

// Each member sits at its word's offset (word × 4), so the executor pushes the record's 112 words unchanged.
struct Spot {
  vec3 pos;
  float range;
  vec3 dir;
  float cos_outer;
  vec3 color;
  float cos_inner;
};

layout(std140, set = UNIFORM_SET, binding = 0) uniform Frame {
  layout(offset = 0) mat4 view_proj;
  layout(offset = 64) mat4 inv_view_proj;
  layout(offset = 128) vec3 camera_pos;
  layout(offset = 140) float time_s;
  layout(offset = 144) vec3 ambient;
  layout(offset = 160) vec3 sun_dir;
  layout(offset = 176) vec3 sun_color;
  layout(offset = 192) vec3 fog_color;
  layout(offset = 204) uint fog_on;
  layout(offset = 208) float fog_start;
  layout(offset = 212) float fog_end;
  layout(offset = 224) uint spot_count;
  layout(offset = 240) Spot spots[4];
} frame;

// A 0007 colour, u32 0xAABBGGRR with R in the low byte, as RGBA in 0..1: unpackUnorm4x8's byte order.
vec4 rgba(uint c) {
  return unpackUnorm4x8(c);
}
