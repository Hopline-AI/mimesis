// Copyright 2026 Hopline Private Limited
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// The draw block of a mesh (uniform slot 1), shared by mesh.vert, lit.frag and unlit.frag. The executor packs it
// from DRAW_MESH and the MATERIAL_SET of its material; colours are 0007's u32s.
layout(std140, set = UNIFORM_SET, binding = 1) uniform Draw {
  layout(offset = 0) mat4 model;       // DRAW_MESH model, column-major
  layout(offset = 64) uint tint;       // DRAW_MESH tint
  layout(offset = 68) uint draw_flags; // DRAW_MESH flags: bit 0 screen-door ghost
  layout(offset = 72) uint base_color; // MATERIAL_SET base_color
  layout(offset = 76) uint emissive;   // MATERIAL_SET emissive: RGB, strength in A
  layout(offset = 80) uint material_flags; // MATERIAL_SET flags: bit 1 cutout, bit 3 multiply vertex colour
} draw;
