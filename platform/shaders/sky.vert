// Copyright 2026 Hopline Private Limited
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// One triangle over the scene target on the far plane, for sky.frag. Draw 3 vertices with no vertex buffer.
#version 450
#extension GL_GOOGLE_include_directive : require

layout(location = 0) out vec2 v_ndc;

void main() {
  v_ndc = vec2((gl_VertexIndex << 1) & 2, gl_VertexIndex & 2) * 2.0 - 1.0; // (-1, -1), (3, -1), (-1, 3)
  gl_Position = vec4(v_ndc, 1.0, 1.0);
}
