// Copyright 2026 Hopline Private Limited
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// The draw block of DRAW_QUADS and DRAW_LINES (uniform slot 1): the record's space, and the internal size in pixels
// for space 1, where positions are pixels from the top-left corner.
layout(std140, set = UNIFORM_SET, binding = 1) uniform Space {
  layout(offset = 0) vec2 screen_size;
  layout(offset = 8) uint space;
} draw;

const uint SPACE_WORLD = 0u;
const uint SPACE_SCREEN = 1u;

// A pixel position to clip space: NDC is +Y up under SDL_GPU, and the overlay pass has no depth.
vec4 screen_to_clip(vec2 px) {
  return vec4(px.x / draw.screen_size.x * 2.0 - 1.0, 1.0 - px.y / draw.screen_size.y * 2.0, 0.0, 1.0);
}
