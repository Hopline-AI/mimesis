/* Copyright 2026 Hopline Private Limited
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * The plat_gpu_* functions on SDL_GPU's Vulkan backend (specs/0008-platform.md, "GPU backend: SDL_GPU, decided"):
 * the device, the resource table, pipelines made once from platform/shaders, and the execution of a command buffer
 * that gpu_cmd_validate has accepted (specs/0007-render-audio.md). Handles are generation << 12 | slot; the validator
 * keeps their generations, so the table here is indexed by slot and keeps each resource's handle to tell a stale
 * reference from a live one. Like shim_sdl3.c, state lives in one static and the engine calls from one thread.
 */
#include <string.h>

#include <SDL3/SDL.h>

#include "platform/gpu_cmd.h"
#include "platform/gpu_sdl.h"
#include "platform/shaders/spirv.h"
#include "platform/shim.h"

#if SDL_BYTEORDER != SDL_LIL_ENDIAN
#error "gpu_cmd buffers are little-endian and this reads them in place"
#endif

#define SLOT(handle) ((handle) & 0xFFFu)
#define COLOR_FORMAT SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM
#define DEPTH_FORMAT SDL_GPU_TEXTUREFORMAT_D16_UNORM
#define MAX_W 1920u
#define MAX_H 1080u

enum { P_LIT, P_LIT_TWO_SIDED, P_UNLIT, P_UNLIT_TWO_SIDED, P_SKY, P_WORLD_QUADS, P_SCREEN_QUADS, P_WORLD_LINES,
       P_SCREEN_LINES, P_POST, PIPELINES };
enum { MAT_UNLIT = 1u, MAT_TWO_SIDED = 4u };

typedef struct { uint32_t handle; SDL_GPUBuffer *vertices, *indices; } mesh;
typedef struct { uint32_t handle; SDL_GPUTexture *texture; } texture;
typedef struct { uint32_t texture, base_color, emissive, flags; } material;

/* The uniform blocks of platform/shaders, in std140. */
typedef struct { float model[16]; uint32_t tint, draw_flags, base_color, emissive, material_flags, pad[3]; } draw_block;
typedef struct { float screen_size[2]; uint32_t space, pad; } space_block;
typedef struct { uint32_t zenith, mid, horizon, pad; } sky_block;
typedef struct { uint32_t dither, flags, palette_count, pad; } post_block;

/* Bytes of the transfer buffer each part of a frame takes: resource uploads first, then all of the frame's quad
 * items, then all of its line items, so each instance buffer gets one upload. */
typedef struct { uint32_t resources, quads, lines; } upload_sizes;

static struct {
  int up;
  SDL_GPUDevice *device;
  SDL_Window *window; /* claimed by the device */
  char reason[256];   /* why there is no device */
  uint64_t times[2];
  uint32_t w, h;
  int have_frame; /* post_color holds a frame at w × h */
  SDL_GPUTexture *scene_color, *scene_depth, *post_color, *white, *palette;
  SDL_GPUTextureFormat depth_format;
  SDL_GPUSampler *sampler;
  SDL_GPUGraphicsPipeline *pipelines[PIPELINES];
  SDL_GPUBuffer *quads, *lines; /* instance buffers, QUAD_CAP and LINE_CAP items */
  SDL_GPUTransferBuffer *upload, *download;
  uint32_t upload_size, download_size;
  uint32_t palette_count;
  gpu_cmd_registry registry, next;
  mesh meshes[GPU_CMD_MESH_CAP + 1];
  texture textures[GPU_CMD_TEXTURE_CAP + 1];
  material materials[GPU_CMD_MATERIAL_CAP + 1];
} g;

static uint16_t u16_at(const uint8_t *p) {
  uint16_t v;
  memcpy(&v, p, sizeof v);
  return v;
}

static uint32_t u32_at(const uint8_t *p) {
  uint32_t v;
  memcpy(&v, p, sizeof v);
  return v;
}

static uint32_t align16(uint32_t n) { return (n + 15u) & ~15u; }

/* PLAT_E_STATE before plat_init, PLAT_E_GPU with the reason when there is no device, else PLAT_OK. */
static int32_t ready(void) {
  if (!g.up) {
    return PLAT_E_STATE;
  }
  return g.device ? PLAT_OK : plat_sdl_fail(PLAT_E_GPU, g.reason, 0);
}

static SDL_GPUTexture *make_texture(uint32_t w, uint32_t h, SDL_GPUTextureFormat format, SDL_GPUTextureUsageFlags use) {
  SDL_GPUTextureCreateInfo info = {.type = SDL_GPU_TEXTURETYPE_2D, .format = format, .usage = use, .width = w,
                                   .height = h, .layer_count_or_depth = 1, .num_levels = 1};
  return SDL_CreateGPUTexture(g.device, &info);
}

static SDL_GPUBuffer *make_buffer(SDL_GPUBufferUsageFlags use, uint32_t size) {
  SDL_GPUBufferCreateInfo info = {.usage = use, .size = size};
  return SDL_CreateGPUBuffer(g.device, &info);
}

static void release_texture(SDL_GPUTexture **t) {
  if (*t) {
    SDL_ReleaseGPUTexture(g.device, *t);
    *t = NULL;
  }
}

static void release_buffer(SDL_GPUBuffer **b) {
  if (*b) {
    SDL_ReleaseGPUBuffer(g.device, *b);
    *b = NULL;
  }
}

static void release_transfer(SDL_GPUTransferBuffer **t, uint32_t *size) {
  if (*t) {
    SDL_ReleaseGPUTransferBuffer(g.device, *t);
    *t = NULL;
  }
  *size = 0;
}

/* A transfer buffer of at least `size` bytes in *t, kept from frame to frame and replaced only when too small. */
static int fit_transfer(SDL_GPUTransferBuffer **t, uint32_t *have, uint32_t size, SDL_GPUTransferBufferUsage use) {
  if (*have >= size) {
    return 1;
  }
  release_transfer(t, have);
  uint32_t want = 1u << 20;
  while (want < size) {
    want *= 2;
  }
  SDL_GPUTransferBufferCreateInfo info = {.usage = use, .size = want};
  if (!(*t = SDL_CreateGPUTransferBuffer(g.device, &info))) {
    return 0;
  }
  *have = want;
  return 1;
}

/* Submits `cmd` and waits for the GPU to finish it. */
static int finish(SDL_GPUCommandBuffer *cmd) {
  SDL_GPUFence *fence = SDL_SubmitGPUCommandBufferAndAcquireFence(cmd);
  if (!fence) {
    return 0;
  }
  int ok = SDL_WaitForGPUFences(g.device, true, &fence, 1);
  SDL_ReleaseGPUFence(g.device, fence);
  return ok;
}

/* The render targets at w × h, replacing the old ones only once all three exist. */
static int make_targets(uint32_t w, uint32_t h) {
  SDL_GPUTextureUsageFlags color = SDL_GPU_TEXTUREUSAGE_COLOR_TARGET | SDL_GPU_TEXTUREUSAGE_SAMPLER;
  SDL_GPUTexture *scene = make_texture(w, h, COLOR_FORMAT, color);
  SDL_GPUTexture *depth = make_texture(w, h, DEPTH_FORMAT, SDL_GPU_TEXTUREUSAGE_DEPTH_STENCIL_TARGET);
  SDL_GPUTexture *post = make_texture(w, h, COLOR_FORMAT, color);
  if (!scene || !depth || !post) {
    release_texture(&scene);
    release_texture(&depth);
    release_texture(&post);
    return 0;
  }
  release_texture(&g.scene_color);
  release_texture(&g.scene_depth);
  release_texture(&g.post_color);
  g.scene_color = scene;
  g.scene_depth = depth;
  g.post_color = post;
  g.depth_format = DEPTH_FORMAT;
  g.w = w;
  g.h = h;
  g.have_frame = 0;
  return 1;
}

typedef struct {
  const uint8_t *code;
  size_t len;
  uint32_t samplers, uniforms;
} shader_code;

static SDL_GPUShader *make_shader(shader_code s, SDL_GPUShaderStage stage) {
  SDL_GPUShaderCreateInfo info = {.code_size = s.len, .code = s.code, .entrypoint = "main",
                                  .format = SDL_GPU_SHADERFORMAT_SPIRV, .stage = stage, .num_samplers = s.samplers,
                                  .num_uniform_buffers = s.uniforms};
  return SDL_CreateGPUShader(g.device, &info);
}

#define CODE(name, samplers, uniforms) ((shader_code){name##_spv, sizeof name##_spv, samplers, uniforms})

/* How each pipeline draws: its shaders, its vertex input (per vertex for meshes, per instance for quads and lines),
 * its primitive and culling, and the last three: whether it draws in the scene pass, whether it tests and writes depth
 * there, and whether it blends by alpha (the overlay pass). */
typedef struct {
  shader_code vert, frag;
  const SDL_GPUVertexAttribute *attributes;
  uint32_t attribute_count, pitch;
  SDL_GPUPrimitiveType primitive;
  SDL_GPUCullMode cull;
  int scene, depth, blend;
} pipeline_desc;

static const SDL_GPUVertexAttribute mesh_input[] = {
    {0, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, 0}, {1, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT2, 12},
    {2, 0, SDL_GPU_VERTEXELEMENTFORMAT_BYTE4_NORM, 20}, {3, 0, SDL_GPU_VERTEXELEMENTFORMAT_UBYTE4_NORM, 24}};
static const SDL_GPUVertexAttribute quad_input[] = {
    {0, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, 0}, {1, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT2, 12},
    {2, 0, SDL_GPU_VERTEXELEMENTFORMAT_USHORT2, 20}, {3, 0, SDL_GPU_VERTEXELEMENTFORMAT_USHORT2, 24},
    {4, 0, SDL_GPU_VERTEXELEMENTFORMAT_UBYTE4_NORM, 28}};
static const SDL_GPUVertexAttribute line_input[] = {{0, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, 0},
                                                    {1, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, 12},
                                                    {2, 0, SDL_GPU_VERTEXELEMENTFORMAT_UBYTE4_NORM, 24}};

static SDL_GPUGraphicsPipeline *make_pipeline(const pipeline_desc *d) {
  SDL_GPUShader *vert = make_shader(d->vert, SDL_GPU_SHADERSTAGE_VERTEX);
  SDL_GPUShader *frag = make_shader(d->frag, SDL_GPU_SHADERSTAGE_FRAGMENT);
  SDL_GPUGraphicsPipeline *p = NULL;
  if (vert && frag) {
    /* Meshes read a vertex per vertex; quads and lines read an item per instance. */
    SDL_GPUVertexInputRate rate = d->attributes == mesh_input ? SDL_GPU_VERTEXINPUTRATE_VERTEX
                                                              : SDL_GPU_VERTEXINPUTRATE_INSTANCE;
    SDL_GPUVertexBufferDescription buffer = {.slot = 0, .pitch = d->pitch, .input_rate = rate};
    SDL_GPUColorTargetDescription color = {.format = COLOR_FORMAT};
    if (d->blend) {
      color.blend_state = (SDL_GPUColorTargetBlendState){
          .src_color_blendfactor = SDL_GPU_BLENDFACTOR_SRC_ALPHA,
          .dst_color_blendfactor = SDL_GPU_BLENDFACTOR_ONE_MINUS_SRC_ALPHA, .color_blend_op = SDL_GPU_BLENDOP_ADD,
          .src_alpha_blendfactor = SDL_GPU_BLENDFACTOR_ONE,
          .dst_alpha_blendfactor = SDL_GPU_BLENDFACTOR_ONE_MINUS_SRC_ALPHA, .alpha_blend_op = SDL_GPU_BLENDOP_ADD,
          .enable_blend = true};
    }
    SDL_GPUGraphicsPipelineCreateInfo info = {
        .vertex_shader = vert,
        .fragment_shader = frag,
        .vertex_input_state = {.vertex_buffer_descriptions = &buffer, .num_vertex_buffers = d->pitch ? 1 : 0,
                               .vertex_attributes = d->attributes, .num_vertex_attributes = d->attribute_count},
        .primitive_type = d->primitive,
        .rasterizer_state = {.cull_mode = d->cull, .front_face = SDL_GPU_FRONTFACE_COUNTER_CLOCKWISE,
                             .enable_depth_clip = true},
        .depth_stencil_state = {.compare_op = SDL_GPU_COMPAREOP_LESS, .enable_depth_test = d->depth,
                                .enable_depth_write = d->depth},
        .target_info = {.color_target_descriptions = &color, .num_color_targets = 1,
                        .depth_stencil_format = DEPTH_FORMAT, .has_depth_stencil_target = d->scene}};
    p = SDL_CreateGPUGraphicsPipeline(g.device, &info);
  }
  if (vert) {
    SDL_ReleaseGPUShader(g.device, vert);
  }
  if (frag) {
    SDL_ReleaseGPUShader(g.device, frag);
  }
  return p;
}

static int make_pipelines(void) {
  const SDL_GPUPrimitiveType tri = SDL_GPU_PRIMITIVETYPE_TRIANGLELIST, list = SDL_GPU_PRIMITIVETYPE_LINELIST;
  const SDL_GPUCullMode back = SDL_GPU_CULLMODE_BACK, none = SDL_GPU_CULLMODE_NONE;
  const shader_code mesh_v = CODE(mesh_vert, 0, 2), quads_v = CODE(quads_vert, 0, 2), quads_f = CODE(quads_frag, 1, 2);
  const shader_code lines_v = CODE(lines_vert, 0, 2), lines_f = CODE(lines_frag, 0, 0);
  const shader_code lit = CODE(lit_frag, 1, 2), unlit = CODE(unlit_frag, 1, 2);
  const pipeline_desc d[PIPELINES] = {
      [P_LIT] = {mesh_v, lit, mesh_input, 4, GPU_CMD_VERTEX_SIZE, tri, back, 1, 1, 0},
      [P_LIT_TWO_SIDED] = {mesh_v, lit, mesh_input, 4, GPU_CMD_VERTEX_SIZE, tri, none, 1, 1, 0},
      [P_UNLIT] = {mesh_v, unlit, mesh_input, 4, GPU_CMD_VERTEX_SIZE, tri, back, 1, 1, 0},
      [P_UNLIT_TWO_SIDED] = {mesh_v, unlit, mesh_input, 4, GPU_CMD_VERTEX_SIZE, tri, none, 1, 1, 0},
      /* The sky is drawn first and writes no depth, so whatever the scene draws covers it. */
      [P_SKY] = {CODE(sky_vert, 0, 0), CODE(sky_frag, 0, 2), NULL, 0, 0, tri, none, 1, 0, 0},
      [P_WORLD_QUADS] = {quads_v, quads_f, quad_input, 5, GPU_CMD_QUAD_WORDS * 4, tri, none, 1, 1, 0},
      [P_SCREEN_QUADS] = {quads_v, quads_f, quad_input, 5, GPU_CMD_QUAD_WORDS * 4, tri, none, 0, 0, 1},
      [P_WORLD_LINES] = {lines_v, lines_f, line_input, 3, GPU_CMD_LINE_WORDS * 4, list, none, 1, 1, 0},
      [P_SCREEN_LINES] = {lines_v, lines_f, line_input, 3, GPU_CMD_LINE_WORDS * 4, list, none, 0, 0, 1},
      [P_POST] = {CODE(fullscreen_vert, 0, 0), CODE(post_frag, 2, 1), NULL, 0, 0, tri, none, 0, 0, 0},
  };
  for (int i = 0; i < PIPELINES; i++) {
    if (!(g.pipelines[i] = make_pipeline(&d[i]))) {
      return 0;
    }
  }
  return 1;
}

/* The white texture that texture 0 means, and the palette texture, all zero until a PALETTE_SET. */
static int make_defaults(void) {
  SDL_GPUSamplerCreateInfo nearest = {.min_filter = SDL_GPU_FILTER_NEAREST, .mag_filter = SDL_GPU_FILTER_NEAREST,
                                      .address_mode_u = SDL_GPU_SAMPLERADDRESSMODE_REPEAT,
                                      .address_mode_v = SDL_GPU_SAMPLERADDRESSMODE_REPEAT};
  g.sampler = SDL_CreateGPUSampler(g.device, &nearest);
  g.white = make_texture(1, 1, COLOR_FORMAT, SDL_GPU_TEXTUREUSAGE_SAMPLER);
  g.palette = make_texture(GPU_CMD_MAX_PALETTE, 1, COLOR_FORMAT, SDL_GPU_TEXTUREUSAGE_SAMPLER);
  g.quads = make_buffer(SDL_GPU_BUFFERUSAGE_VERTEX, GPU_CMD_QUAD_CAP * GPU_CMD_QUAD_WORDS * 4);
  g.lines = make_buffer(SDL_GPU_BUFFERUSAGE_VERTEX, GPU_CMD_LINE_CAP * GPU_CMD_LINE_WORDS * 4);
  uint32_t bytes = (GPU_CMD_MAX_PALETTE + 1) * 4;
  if (!g.sampler || !g.white || !g.palette || !g.quads || !g.lines ||
      !fit_transfer(&g.upload, &g.upload_size, bytes, SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD)) {
    return 0;
  }
  uint8_t *p = SDL_MapGPUTransferBuffer(g.device, g.upload, false);
  if (!p) {
    return 0;
  }
  memset(p, 0, bytes);
  memset(p, 0xFF, 4);
  SDL_UnmapGPUTransferBuffer(g.device, g.upload);
  SDL_GPUCommandBuffer *cmd = SDL_AcquireGPUCommandBuffer(g.device);
  if (!cmd) {
    return 0;
  }
  SDL_GPUCopyPass *copy = SDL_BeginGPUCopyPass(cmd);
  SDL_GPUTextureTransferInfo white = {.transfer_buffer = g.upload};
  SDL_GPUTextureTransferInfo palette = {.transfer_buffer = g.upload, .offset = 4};
  SDL_UploadToGPUTexture(copy, &white, &(SDL_GPUTextureRegion){.texture = g.white, .w = 1, .h = 1, .d = 1}, false);
  SDL_UploadToGPUTexture(
      copy, &palette, &(SDL_GPUTextureRegion){.texture = g.palette, .w = GPU_CMD_MAX_PALETTE, .h = 1, .d = 1}, false);
  SDL_EndGPUCopyPass(copy);
  return finish(cmd);
}

int gpu_sdl_init(SDL_Window *window, uint32_t flags, uint32_t width, uint32_t height) {
  memset(&g, 0, sizeof g);
  g.up = 1;
  const char *step = "SDL_CreateGPUDevice";
  uint64_t start = SDL_GetTicksNS();
  g.device = SDL_CreateGPUDevice(SDL_GPU_SHADERFORMAT_SPIRV, (flags & PLAT_GPU_DEBUG) != 0, "vulkan");
  if (g.device && window) {
    step = "SDL_ClaimWindowForGPUDevice";
    if (SDL_ClaimWindowForGPUDevice(g.device, window)) {
      g.window = window;
      /* Without PLAT_VSYNC, the lowest-latency mode the window has; every window has VSYNC. */
      SDL_GPUPresentMode mode = SDL_GPU_PRESENTMODE_VSYNC;
      if (!(flags & PLAT_VSYNC)) {
        if (SDL_WindowSupportsGPUPresentMode(g.device, window, SDL_GPU_PRESENTMODE_IMMEDIATE)) {
          mode = SDL_GPU_PRESENTMODE_IMMEDIATE;
        } else if (SDL_WindowSupportsGPUPresentMode(g.device, window, SDL_GPU_PRESENTMODE_MAILBOX)) {
          mode = SDL_GPU_PRESENTMODE_MAILBOX;
        }
      }
      SDL_SetGPUSwapchainParameters(g.device, window, SDL_GPU_SWAPCHAINCOMPOSITION_SDR, mode);
    }
  }
  uint64_t made = SDL_GetTicksNS();
  if (g.device && (!window || g.window)) {
    step = "creating the pipelines";
    if (make_pipelines()) {
      g.times[0] = made - start;
      g.times[1] = SDL_GetTicksNS() - made;
      step = "creating the render targets";
      if (make_targets(window ? 480 : width, window ? 270 : height)) {
        step = "creating the default textures and buffers";
        if (make_defaults()) {
          return 1;
        }
      }
    }
  }
  SDL_snprintf(g.reason, sizeof g.reason, "the GPU is off: %s failed: %s", step, SDL_GetError());
  gpu_sdl_shutdown();
  g.up = 1;
  plat_sdl_fail(PLAT_OK, g.reason, 0);
  return 0;
}

void gpu_sdl_shutdown(void) {
  if (g.device) {
    SDL_WaitForGPUIdle(g.device);
    for (uint32_t i = 0; i <= GPU_CMD_MESH_CAP; i++) {
      release_buffer(&g.meshes[i].vertices);
      release_buffer(&g.meshes[i].indices);
    }
    for (uint32_t i = 0; i <= GPU_CMD_TEXTURE_CAP; i++) {
      release_texture(&g.textures[i].texture);
    }
    for (int i = 0; i < PIPELINES; i++) {
      if (g.pipelines[i]) {
        SDL_ReleaseGPUGraphicsPipeline(g.device, g.pipelines[i]);
      }
    }
    SDL_GPUTexture **textures[] = {&g.scene_color, &g.scene_depth, &g.post_color, &g.white, &g.palette};
    for (size_t i = 0; i < sizeof textures / sizeof *textures; i++) {
      release_texture(textures[i]);
    }
    release_buffer(&g.quads);
    release_buffer(&g.lines);
    release_transfer(&g.upload, &g.upload_size);
    release_transfer(&g.download, &g.download_size);
    if (g.sampler) {
      SDL_ReleaseGPUSampler(g.device, g.sampler);
    }
    if (g.window) {
      SDL_ReleaseWindowFromGPUDevice(g.device, g.window);
    }
    SDL_DestroyGPUDevice(g.device);
  }
  char reason[sizeof g.reason];
  memcpy(reason, g.reason, sizeof reason);
  memset(&g, 0, sizeof g);
  memcpy(g.reason, reason, sizeof reason);
}

SDL_GPUTextureFormat gpu_sdl_depth_format(void) {
  return g.scene_depth ? g.depth_format : SDL_GPU_TEXTUREFORMAT_INVALID;
}

/* Creates, changes and destroys what the frame's resource records say, in order. A resource that can't be created
 * stays empty and its draws are skipped; the frame then fails with PLAT_E_GPU. */
static int apply_resources(const uint8_t *buf, size_t len) {
  int ok = 1;
  for (size_t at = GPU_CMD_HEADER_SIZE; at < len; at += u32_at(buf + at + 4)) {
    const uint8_t *p = buf + at + GPU_CMD_RECORD_HEADER_SIZE;
    uint32_t handle = u32_at(p), slot = SLOT(handle);
    switch (u16_at(buf + at)) {
      case GPU_CMD_OP_MESH_CREATE: {
        mesh *m = &g.meshes[slot];
        release_buffer(&m->vertices);
        release_buffer(&m->indices);
        uint32_t vertices = u32_at(p + 4), indices = u32_at(p + 8);
        *m = (mesh){handle, make_buffer(SDL_GPU_BUFFERUSAGE_VERTEX, vertices * GPU_CMD_VERTEX_SIZE), NULL};
        if (indices > 0) {
          m->indices = make_buffer(SDL_GPU_BUFFERUSAGE_INDEX, indices * 2);
        }
        ok &= m->vertices && (indices == 0 || m->indices);
        break;
      }
      case GPU_CMD_OP_TEXTURE_CREATE: {
        texture *t = &g.textures[slot];
        release_texture(&t->texture);
        uint32_t size = u32_at(p + 4);
        *t = (texture){handle, make_texture(size & 0xFFFFu, size >> 16, COLOR_FORMAT, SDL_GPU_TEXTUREUSAGE_SAMPLER)};
        ok &= t->texture != NULL;
        break;
      }
      case GPU_CMD_OP_DESTROY: {
        uint16_t kind = u16_at(buf + at + 2);
        if (kind == GPU_CMD_KIND_MESH) {
          release_buffer(&g.meshes[slot].vertices);
          release_buffer(&g.meshes[slot].indices);
          g.meshes[slot].handle = 0;
        } else if (kind == GPU_CMD_KIND_TEXTURE) {
          release_texture(&g.textures[slot].texture);
          g.textures[slot].handle = 0;
        } else {
          g.materials[slot] = (material){0};
        }
        break;
      }
      case GPU_CMD_OP_MATERIAL_SET:
        g.materials[slot] = (material){u32_at(p + 4), u32_at(p + 8), u32_at(p + 12), u32_at(p + 16)};
        break;
      case GPU_CMD_OP_PALETTE_SET:
        g.palette_count = handle; /* the payload's first word is the count */
        break;
      default:
        break;
    }
  }
  return ok;
}

/* Lays out the frame's uploads in the transfer buffer, in buffer order. With neither `dst` nor `copy` it measures
 * them into *n; with `dst` it copies their bytes there; with `copy` it encodes the uploads. A resource's bytes are
 * uploaded only if its record's handle is still the slot's, so a resource destroyed and made again within the frame
 * gets the later record's bytes only. */
static void uploads(const uint8_t *buf, size_t len, upload_sizes *n, uint8_t *dst, SDL_GPUCopyPass *copy) {
  uint32_t at = 0, quads = n->resources, lines = n->resources + n->quads;
  for (size_t r = GPU_CMD_HEADER_SIZE; r < len; r += u32_at(buf + r + 4)) {
    const uint8_t *p = buf + r + GPU_CMD_RECORD_HEADER_SIZE;
    uint32_t handle = u32_at(p), slot = SLOT(handle);
    switch (u16_at(buf + r)) {
      case GPU_CMD_OP_MESH_CREATE: {
        uint32_t vb = u32_at(p + 4) * GPU_CMD_VERTEX_SIZE, ib = u32_at(p + 8) * 2, ib_at = align16(at + vb);
        mesh *m = &g.meshes[slot];
        if (dst) {
          memcpy(dst + at, p + 12, vb);
          memcpy(dst + ib_at, p + 12 + vb, ib);
        }
        if (copy && m->handle == handle && m->vertices && (ib == 0 || m->indices)) {
          SDL_GPUTransferBufferLocation from = {g.upload, at}, ib_from = {g.upload, ib_at};
          SDL_UploadToGPUBuffer(copy, &from, &(SDL_GPUBufferRegion){m->vertices, 0, vb}, false);
          if (ib > 0) {
            SDL_UploadToGPUBuffer(copy, &ib_from, &(SDL_GPUBufferRegion){m->indices, 0, ib}, false);
          }
        }
        at = align16(ib_at + ib);
        break;
      }
      case GPU_CMD_OP_TEXTURE_CREATE: {
        uint32_t w = u32_at(p + 4) & 0xFFFFu, h = u32_at(p + 4) >> 16, bytes = w * h * 4;
        texture *t = &g.textures[slot];
        if (dst) {
          memcpy(dst + at, p + 8, bytes);
        }
        if (copy && t->handle == handle && t->texture) {
          SDL_GPUTextureTransferInfo from = {.transfer_buffer = g.upload, .offset = at};
          SDL_UploadToGPUTexture(copy, &from, &(SDL_GPUTextureRegion){.texture = t->texture, .w = w, .h = h, .d = 1},
                                 false);
        }
        at = align16(at + bytes);
        break;
      }
      case GPU_CMD_OP_PALETTE_SET: {
        uint32_t bytes = GPU_CMD_MAX_PALETTE * 4;
        if (dst) {
          memset(dst + at, 0, bytes);
          memcpy(dst + at, p + 4, handle * 4);
        }
        if (copy) {
          /* Each upload writes the whole texture, so cycling it is safe and keeps the last palette of the frame. */
          SDL_GPUTextureTransferInfo from = {.transfer_buffer = g.upload, .offset = at};
          SDL_UploadToGPUTexture(
              copy, &from, &(SDL_GPUTextureRegion){.texture = g.palette, .w = GPU_CMD_MAX_PALETTE, .h = 1, .d = 1},
              true);
        }
        at += bytes;
        break;
      }
      case GPU_CMD_OP_DRAW_QUADS: {
        uint32_t bytes = u32_at(p + 8) * GPU_CMD_QUAD_WORDS * 4;
        if (dst) {
          memcpy(dst + quads, p + 12, bytes);
        }
        quads += bytes;
        break;
      }
      case GPU_CMD_OP_DRAW_LINES: {
        uint32_t bytes = u32_at(p + 4) * GPU_CMD_LINE_WORDS * 4;
        if (dst) {
          memcpy(dst + lines, p + 8, bytes);
        }
        lines += bytes;
        break;
      }
      default:
        break;
    }
  }
  if (!dst && !copy) {
    *n = (upload_sizes){at, quads, lines};
  }
  if (copy && n->quads > 0) {
    SDL_GPUTransferBufferLocation from = {g.upload, n->resources};
    SDL_UploadToGPUBuffer(copy, &from, &(SDL_GPUBufferRegion){g.quads, 0, n->quads}, true);
  }
  if (copy && n->lines > 0) {
    SDL_GPUTransferBufferLocation from = {g.upload, n->resources + n->quads};
    SDL_UploadToGPUBuffer(copy, &from, &(SDL_GPUBufferRegion){g.lines, 0, n->lines}, true);
  }
}

static SDL_FColor color_of(uint32_t c) {
  return (SDL_FColor){(float)(c & 0xFFu) / 255.0f, (float)((c >> 8) & 0xFFu) / 255.0f,
                      (float)((c >> 16) & 0xFFu) / 255.0f, (float)(c >> 24) / 255.0f};
}

/* The texture a handle names, or white for 0 and for a texture destroyed since a material took it. */
static SDL_GPUTexture *texture_of(uint32_t handle) {
  texture *t = &g.textures[SLOT(handle) <= GPU_CMD_TEXTURE_CAP ? SLOT(handle) : 0];
  return handle != 0 && t->handle == handle && t->texture ? t->texture : g.white;
}

static void bind_texture(SDL_GPURenderPass *pass, SDL_GPUTexture *t) {
  SDL_BindGPUFragmentSamplers(pass, 0, &(SDL_GPUTextureSamplerBinding){t, g.sampler}, 1);
}

static SDL_GPURenderPass *begin_pass(SDL_GPUCommandBuffer *cmd, const uint8_t *p, int scene, const uint8_t *frame) {
  uint32_t clear = u32_at(p + 8);
  SDL_GPUColorTargetInfo color = {.texture = g.scene_color, .clear_color = color_of(u32_at(p + 4)),
                                  .load_op = (clear & 1u) ? SDL_GPU_LOADOP_CLEAR : SDL_GPU_LOADOP_LOAD,
                                  .store_op = SDL_GPU_STOREOP_STORE};
  SDL_GPUDepthStencilTargetInfo depth = {.texture = g.scene_depth, .clear_depth = 1.0f,
                                         .load_op = (clear & 2u) ? SDL_GPU_LOADOP_CLEAR : SDL_GPU_LOADOP_LOAD,
                                         .store_op = SDL_GPU_STOREOP_STORE,
                                         .stencil_load_op = SDL_GPU_LOADOP_DONT_CARE,
                                         .stencil_store_op = SDL_GPU_STOREOP_DONT_CARE};
  SDL_GPURenderPass *pass = SDL_BeginGPURenderPass(cmd, &color, 1, scene ? &depth : NULL);
  uint32_t words = GPU_CMD_FRAME_UNIFORM_WORDS * 4;
  SDL_PushGPUVertexUniformData(cmd, 0, frame, words);
  SDL_PushGPUFragmentUniformData(cmd, 0, frame, words);
  return pass;
}

/* Records the frame's passes on `cmd`: scene, overlay and POST. Quad and line items are read from the instance
 * buffers, in the order uploads() put them there. */
static int draw(SDL_GPUCommandBuffer *cmd, const uint8_t *buf, size_t len) {
  SDL_GPURenderPass *pass = NULL;
  const uint8_t *frame = NULL;
  uint32_t quads = 0, lines = 0;
  for (size_t at = GPU_CMD_HEADER_SIZE; at < len; at += u32_at(buf + at + 4)) {
    const uint8_t *p = buf + at + GPU_CMD_RECORD_HEADER_SIZE;
    switch (u16_at(buf + at)) {
      case GPU_CMD_OP_FRAME_UNIFORMS:
        frame = p;
        break;
      case GPU_CMD_OP_PASS_BEGIN:
        if (pass) {
          SDL_EndGPURenderPass(pass);
        }
        if (!(pass = begin_pass(cmd, p, u32_at(p) == 0, frame))) {
          return 0;
        }
        break;
      case GPU_CMD_OP_DRAW_SKY:
        SDL_BindGPUGraphicsPipeline(pass, g.pipelines[P_SKY]);
        SDL_PushGPUFragmentUniformData(cmd, 1, &(sky_block){u32_at(p), u32_at(p + 4), u32_at(p + 8), 0},
                                       sizeof(sky_block));
        SDL_DrawGPUPrimitives(pass, 3, 1, 0, 0);
        break;
      case GPU_CMD_OP_DRAW_MESH: {
        const mesh *m = &g.meshes[SLOT(u32_at(p))];
        const material *mat = &g.materials[SLOT(u32_at(p + 4))];
        uint32_t first = u32_at(p + 8), count = u32_at(p + 12);
        if (count == 0 || !m->vertices || !m->indices) {
          break;
        }
        int pipeline = ((mat->flags & MAT_UNLIT) ? P_UNLIT : P_LIT) + ((mat->flags & MAT_TWO_SIDED) ? 1 : 0);
        draw_block d = {.tint = u32_at(p + 16), .draw_flags = u32_at(p + 20), .base_color = mat->base_color,
                        .emissive = mat->emissive, .material_flags = mat->flags};
        memcpy(d.model, p + 24, sizeof d.model);
        SDL_BindGPUGraphicsPipeline(pass, g.pipelines[pipeline]);
        SDL_PushGPUVertexUniformData(cmd, 1, &d, sizeof d);
        SDL_PushGPUFragmentUniformData(cmd, 1, &d, sizeof d);
        SDL_BindGPUVertexBuffers(pass, 0, &(SDL_GPUBufferBinding){m->vertices, 0}, 1);
        SDL_BindGPUIndexBuffer(pass, &(SDL_GPUBufferBinding){m->indices, 0}, SDL_GPU_INDEXELEMENTSIZE_16BIT);
        bind_texture(pass, texture_of(mat->texture));
        SDL_DrawGPUIndexedPrimitives(pass, count, 1, first, 0, 0);
        break;
      }
      case GPU_CMD_OP_DRAW_QUADS:
      case GPU_CMD_OP_DRAW_LINES: {
        int is_quads = u16_at(buf + at) == GPU_CMD_OP_DRAW_QUADS;
        uint32_t space = u32_at(is_quads ? p + 4 : p), count = u32_at(is_quads ? p + 8 : p + 4);
        uint32_t stride = is_quads ? GPU_CMD_QUAD_WORDS * 4 : GPU_CMD_LINE_WORDS * 4;
        uint32_t *first = is_quads ? &quads : &lines;
        if (count > 0) {
          space_block s = {{(float)g.w, (float)g.h}, space, 0};
          int pipeline = is_quads ? (space ? P_SCREEN_QUADS : P_WORLD_QUADS) : (space ? P_SCREEN_LINES : P_WORLD_LINES);
          SDL_BindGPUGraphicsPipeline(pass, g.pipelines[pipeline]);
          SDL_PushGPUVertexUniformData(cmd, 1, &s, sizeof s);
          SDL_BindGPUVertexBuffers(pass, 0, &(SDL_GPUBufferBinding){is_quads ? g.quads : g.lines, *first * stride}, 1);
          if (is_quads) {
            SDL_PushGPUFragmentUniformData(cmd, 1, &s, sizeof s);
            bind_texture(pass, texture_of(u32_at(p)));
          }
          SDL_DrawGPUPrimitives(pass, is_quads ? 6 : 2, count, 0, 0);
        }
        *first += count;
        break;
      }
      case GPU_CMD_OP_POST: {
        SDL_EndGPURenderPass(pass);
        SDL_GPUColorTargetInfo out = {.texture = g.post_color, .load_op = SDL_GPU_LOADOP_DONT_CARE,
                                      .store_op = SDL_GPU_STOREOP_STORE};
        if (!(pass = SDL_BeginGPURenderPass(cmd, &out, 1, NULL))) {
          return 0;
        }
        SDL_GPUTextureSamplerBinding inputs[2] = {{g.scene_color, g.sampler}, {g.palette, g.sampler}};
        SDL_BindGPUGraphicsPipeline(pass, g.pipelines[P_POST]);
        SDL_BindGPUFragmentSamplers(pass, 0, inputs, 2);
        SDL_PushGPUFragmentUniformData(cmd, 0, &(post_block){u32_at(p), u32_at(p + 4), g.palette_count, 0},
                                       sizeof(post_block));
        SDL_DrawGPUPrimitives(pass, 3, 1, 0, 0);
        SDL_EndGPURenderPass(pass);
        pass = NULL;
        break;
      }
      default:
        break;
    }
  }
  return 1;
}

void gpu_sdl_letterbox(uint32_t iw, uint32_t ih, uint32_t ww, uint32_t wh, uint32_t out[4]) {
  uint32_t scale = SDL_min(ww / iw, wh / ih), w = iw * scale, h = ih * scale;
  if (scale == 0 && (uint64_t)ww * ih <= (uint64_t)wh * iw) {
    w = ww;
    h = SDL_max((uint32_t)((uint64_t)ih * ww / iw), 1u);
  } else if (scale == 0) {
    w = SDL_max((uint32_t)((uint64_t)iw * wh / ih), 1u);
    h = wh;
  }
  out[0] = (ww - w) / 2;
  out[1] = (wh - h) / 2;
  out[2] = w;
  out[3] = h;
}

/* Clears the window's next swapchain texture to black and blits post_color into it with the nearest filter, at the
 * letterbox. A minimised window has no texture, and then nothing is shown. Returns 0 on an SDL error; the command
 * buffer is still submitted then, since SDL forbids cancelling it once a swapchain texture is acquired. */
static int present(SDL_GPUCommandBuffer *cmd) {
  SDL_GPUTexture *swap = NULL;
  uint32_t w = 0, h = 0, at[4];
  if (!SDL_WaitAndAcquireGPUSwapchainTexture(cmd, g.window, &swap, &w, &h)) {
    return 0;
  }
  if (!swap || w == 0 || h == 0) {
    return 1;
  }
  SDL_GPUColorTargetInfo black = {.texture = swap, .clear_color = {0, 0, 0, 1}, .load_op = SDL_GPU_LOADOP_CLEAR,
                                  .store_op = SDL_GPU_STOREOP_STORE};
  SDL_GPURenderPass *clear = SDL_BeginGPURenderPass(cmd, &black, 1, NULL);
  if (!clear) {
    return 0;
  }
  SDL_EndGPURenderPass(clear);
  gpu_sdl_letterbox(g.w, g.h, w, h, at);
  SDL_GPUBlitInfo blit = {.source = {.texture = g.post_color, .w = g.w, .h = g.h},
                          .destination = {.texture = swap, .x = at[0], .y = at[1], .w = at[2], .h = at[3]},
                          .load_op = SDL_GPU_LOADOP_LOAD, .filter = SDL_GPU_FILTER_NEAREST};
  SDL_BlitGPUTexture(cmd, &blit);
  return 1;
}

int32_t plat_gpu_submit(const uint8_t *cmds, size_t len) {
  int32_t state = ready();
  if (state != PLAT_OK) {
    return state;
  }
  gpu_cmd_error err;
  if (gpu_cmd_validate(cmds, len, &g.registry, &g.next, &err) != GPU_CMD_OK) {
    char message[160] = "plat_gpu_submit: ";
    gpu_cmd_describe(&err, message + 17, sizeof message - 17);
    return plat_sdl_fail(err.fault == GPU_CMD_DEAD_HANDLE ? PLAT_E_HANDLE : PLAT_E_CMD, message, 0);
  }
  /* The registry follows every frame that passed, as engine/gpu_cmd's does, even if the GPU then fails it. */
  memcpy(&g.registry, &g.next, sizeof g.registry);
  int made = apply_resources(cmds, len);
  upload_sizes n = {0};
  uploads(cmds, len, &n, NULL, NULL);
  uint32_t total = n.resources + n.quads + n.lines;
  if (total > 0) {
    uint8_t *dst = NULL;
    if (!fit_transfer(&g.upload, &g.upload_size, total, SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD) ||
        !(dst = SDL_MapGPUTransferBuffer(g.device, g.upload, true))) {
      return plat_sdl_fail(PLAT_E_GPU, "plat_gpu_submit: mapping the upload buffer", 1);
    }
    uploads(cmds, len, &n, dst, NULL);
    SDL_UnmapGPUTransferBuffer(g.device, g.upload);
  }
  SDL_GPUCommandBuffer *cmd = SDL_AcquireGPUCommandBuffer(g.device);
  if (!cmd) {
    return plat_sdl_fail(PLAT_E_GPU, "plat_gpu_submit: SDL_AcquireGPUCommandBuffer", 1);
  }
  if (total > 0) {
    SDL_GPUCopyPass *copy = SDL_BeginGPUCopyPass(cmd);
    uploads(cmds, len, &n, NULL, copy);
    SDL_EndGPUCopyPass(copy);
  }
  if (!draw(cmd, cmds, len)) {
    SDL_CancelGPUCommandBuffer(cmd);
    return plat_sdl_fail(PLAT_E_GPU, "plat_gpu_submit: SDL_BeginGPURenderPass", 1);
  }
  int shown = !g.window || present(cmd);
  if (!SDL_SubmitGPUCommandBuffer(cmd)) {
    return plat_sdl_fail(PLAT_E_GPU, "plat_gpu_submit: SDL_SubmitGPUCommandBuffer", 1);
  }
  g.have_frame = 1;
  if (!shown) {
    return plat_sdl_fail(PLAT_E_GPU, "plat_gpu_submit: presenting to the window", 1);
  }
  return made ? PLAT_OK : plat_sdl_fail(PLAT_E_GPU, "plat_gpu_submit: creating a resource", 1);
}

int32_t plat_gpu_set_internal_size(uint32_t w, uint32_t h) {
  int32_t state = ready();
  if (state != PLAT_OK) {
    return state;
  }
  if (w == 0 || h == 0 || w > MAX_W || h > MAX_H) {
    return plat_sdl_fail(PLAT_E_ARG, "plat_gpu_set_internal_size: the size must be 1x1 to 1920x1080", 0);
  }
  if ((w == g.w && h == g.h) || make_targets(w, h)) {
    return PLAT_OK;
  }
  return plat_sdl_fail(PLAT_E_GPU, "plat_gpu_set_internal_size: creating the render targets", 1);
}

int32_t plat_gpu_readback(uint8_t *dst, size_t dst_len) {
  int32_t state = ready();
  if (state != PLAT_OK) {
    return state;
  }
  uint32_t bytes = g.w * g.h * 4;
  if (dst == NULL || dst_len < bytes) {
    return plat_sdl_fail(PLAT_E_ARG, "plat_gpu_readback: dst needs internal width x height x 4 bytes", 0);
  }
  if (!g.have_frame) {
    return plat_sdl_fail(PLAT_E_STATE, "plat_gpu_readback: no frame at this internal size yet", 0);
  }
  if (!fit_transfer(&g.download, &g.download_size, bytes, SDL_GPU_TRANSFERBUFFERUSAGE_DOWNLOAD)) {
    return plat_sdl_fail(PLAT_E_GPU, "plat_gpu_readback: SDL_CreateGPUTransferBuffer", 1);
  }
  SDL_GPUCommandBuffer *cmd = SDL_AcquireGPUCommandBuffer(g.device);
  if (!cmd) {
    return plat_sdl_fail(PLAT_E_GPU, "plat_gpu_readback: SDL_AcquireGPUCommandBuffer", 1);
  }
  SDL_GPUCopyPass *copy = SDL_BeginGPUCopyPass(cmd);
  SDL_DownloadFromGPUTexture(copy, &(SDL_GPUTextureRegion){.texture = g.post_color, .w = g.w, .h = g.h, .d = 1},
                             &(SDL_GPUTextureTransferInfo){.transfer_buffer = g.download});
  SDL_EndGPUCopyPass(copy);
  const uint8_t *src = NULL;
  if (!finish(cmd) || !(src = SDL_MapGPUTransferBuffer(g.device, g.download, false))) {
    return plat_sdl_fail(PLAT_E_GPU, "plat_gpu_readback: downloading the frame", 1);
  }
  memcpy(dst, src, bytes);
  SDL_UnmapGPUTransferBuffer(g.device, g.download);
  return PLAT_OK;
}

size_t plat_gpu_driver_info(uint8_t *dst, size_t dst_len) {
  if (!g.up || !g.device || dst == NULL) {
    return 0;
  }
  SDL_PropertiesID props = SDL_GetGPUDeviceProperties(g.device);
  const char *keys[3] = {SDL_PROP_GPU_DEVICE_DRIVER_NAME_STRING, SDL_PROP_GPU_DEVICE_DRIVER_VERSION_STRING,
                         SDL_PROP_GPU_DEVICE_DRIVER_INFO_STRING};
  char info[512];
  SDL_snprintf(info, sizeof info, "%s; %s; %s", SDL_GetStringProperty(props, keys[0], "?"),
               SDL_GetStringProperty(props, keys[1], "?"), SDL_GetStringProperty(props, keys[2], "?"));
  size_t len = strlen(info), n = len < dst_len ? len : dst_len;
  /* Cut before a UTF-8 continuation byte, as plat_last_error does. */
  while (n > 0 && n < len && ((uint8_t)info[n] & 0xC0) == 0x80) {
    n--;
  }
  memcpy(dst, info, n);
  return n;
}

int32_t plat_gpu_init_times(uint64_t *out, size_t out_len) {
  int32_t state = ready();
  if (state != PLAT_OK) {
    return state;
  }
  if (out == NULL || out_len < 2) {
    return plat_sdl_fail(PLAT_E_ARG, "plat_gpu_init_times: out needs 2 words", 0);
  }
  out[0] = g.times[0];
  out[1] = g.times[1];
  return PLAT_OK;
}
