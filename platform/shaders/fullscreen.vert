// Copyright 2026 Hopline Private Limited
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// One triangle over the whole target, for post.frag. Draw 3 vertices with no vertex buffer.
#version 450
#extension GL_GOOGLE_include_directive : require

void main() {
  gl_Position = vec4(vec2((gl_VertexIndex << 1) & 2, gl_VertexIndex & 2) * 2.0 - 1.0, 0.0, 1.0);
}
