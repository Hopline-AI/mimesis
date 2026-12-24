/* Copyright 2026 Hopline Private Limited
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * The racer slice (specs/0012-benchmarks.md, "The racer slice") in C99 on raylib 6.0: arrays of structs, and a
 * sort-and-sweep broadphase over x for phase 2. bench/scene/reference.py is the simulation this must match.
 *
 *   racer --scene DIR --sim    --riders N --ticks T [--inputs FILE] [--tick-log FILE]   no window
 *   racer --scene DIR --render --riders N --frames F [--frame-log FILE]                  1280x720, uncapped
 *   racer --scene DIR --startup [--riders N]                                             one frame, then exit 0
 *
 * Signed >> is arithmetic (floor) under GCC and Clang, as the spec requires; every / has non-negative operands.
 */
#define _POSIX_C_SOURCE 200809L
#define _DARWIN_C_SOURCE
#include <inttypes.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "raylib.h"
#include "rlgl.h"

#define W 512
#define SIN(a) S[((a) >> 6) & 1023]
#define COS(a) S[(((a) >> 6) + 256) & 1023]

enum { LEFT = 1, RIGHT = 2, BRAKE = 4, KICK = 8 };

typedef struct { int32_t x, z, nx, nz, heading; } Waypoint;
typedef struct { int32_t from, to, action; } Input;
typedef struct {
    int32_t x, z, heading, speed, target, lap, stun, max_speed;
    int32_t px, pz, bumped; /* phase 2's pushes, applied once every pair is seen */
} Rider;

static Waypoint wp[W];
static int32_t S[1024];
static Input inputs[256];
static int ninputs;
static Rider *riders;
static int32_t *order; /* rider indices sorted by x, kept from tick to tick so the insertion sort has little to do */
static int n;

static void die(const char *what, const char *detail) {
    fprintf(stderr, "racer: %s%s\n", what, detail);
    exit(2);
}

static FILE *open_in(const char *dir, const char *name, char *path) {
    snprintf(path, 4096, "%s/%s", dir, name);
    FILE *f = fopen(path, "r");
    if (!f) die("cannot read ", path);
    return f;
}

static void load(const char *scene, const char *inputs_path) {
    char path[4096];
    FILE *f = open_in(scene, "waypoints.txt", path);
    for (int i = 0; i < W; i++)
        if (fscanf(f, "%" SCNd32 " %" SCNd32 " %" SCNd32 " %" SCNd32 " %" SCNd32, &wp[i].x, &wp[i].z, &wp[i].nx,
                   &wp[i].nz, &wp[i].heading) != 5)
            die("short file ", path);
    fclose(f);
    f = open_in(scene, "sin1024.txt", path);
    for (int i = 0; i < 1024; i++)
        if (fscanf(f, "%" SCNd32, &S[i]) != 1) die("short file ", path);
    fclose(f);
    f = inputs_path ? fopen(inputs_path, "r") : open_in(scene, "inputs.txt", path);
    if (!f) die("cannot read ", inputs_path);
    char action[16];
    Input in;
    while (fscanf(f, "%" SCNd32 " %" SCNd32 " %15s", &in.from, &in.to, action) == 3) {
        if (ninputs == 256) die("too many inputs", "");
        in.action = !strcmp(action, "LEFT") ? LEFT : !strcmp(action, "RIGHT") ? RIGHT
                  : !strcmp(action, "BRAKE") ? BRAKE : !strcmp(action, "KICK") ? KICK : 0;
        if (!in.action) die("unknown action ", action);
        inputs[ninputs++] = in;
    }
    fclose(f);
}

static void init(int riders_n) {
    n = riders_n;
    riders = calloc((size_t)n, sizeof *riders);
    order = malloc((size_t)n * sizeof *order);
    if (!riders || !order) die("out of memory", "");
    uint32_t rng = 0x2545F491u;
    for (int i = 0; i < n; i++) {
        const Waypoint *w = &wp[(i * 7) % W];
        int64_t off = ((i % 5) - 2) * 1500;
        Rider *r = &riders[i];
        r->x = w->x + (int32_t)(w->nx * off >> 16);
        r->z = w->z + (int32_t)(w->nz * off >> 16);
        r->heading = w->heading;
        r->target = ((i * 7) % W + 1) % W;
        rng ^= rng << 13;
        rng ^= rng >> 17;
        rng ^= rng << 5;
        r->max_speed = 900 + (int32_t)(rng % 200);
        order[i] = i;
    }
}

static int actions_at(int t) {
    int a = 0;
    for (int k = 0; k < ninputs; k++)
        if (inputs[k].from <= t && t < inputs[k].to) a |= inputs[k].action;
    return a;
}

static int64_t isqrt(int64_t v) {
    uint64_t m = (uint64_t)v, r = 0, bit = (uint64_t)1 << 62;
    while (bit > m) bit >>= 2;
    for (; bit; bit >>= 2) {
        if (m >= r + bit) {
            m -= r + bit;
            r = (r >> 1) + bit;
        } else {
            r >>= 1;
        }
    }
    return (int64_t)r;
}

static void tick(int t) {
    int act = actions_at(t);

    /* Phase 1: each rider in turn. */
    for (int i = 0; i < n; i++) {
        Rider *r = &riders[i];
        const Waypoint *g = &wp[r->target];
        int in = i == 0 ? act : 0;
        if (in & LEFT) {
            r->heading += 400;
        } else if (in & RIGHT) {
            r->heading -= 400;
        } else {
            int64_t cross = ((int64_t)COS(r->heading) * (g->z - r->z) - (int64_t)SIN(r->heading) * (g->x - r->x)) >> 16;
            r->heading += cross > 200 ? 400 : cross < -200 ? -400 : 0;
        }
        r->heading &= 0xFFFF;
        if (r->stun > 0) {
            r->stun--;
            r->speed = r->speed * 7 / 8;
        } else if (in & BRAKE) {
            r->speed = r->speed > 40 ? r->speed - 40 : 0;
        } else {
            r->speed = r->speed + 12 < r->max_speed ? r->speed + 12 : r->max_speed;
        }
        r->x += (int32_t)((int64_t)COS(r->heading) * r->speed >> 16);
        r->z += (int32_t)((int64_t)SIN(r->heading) * r->speed >> 16);
        int64_t lat = ((int64_t)(r->x - g->x) * g->nx + (int64_t)(r->z - g->z) * g->nz) >> 16;
        if (lat > 5000 || lat < -5000) r->speed = r->speed * 15 / 16;
        int64_t dx = g->x - r->x, dz = g->z - r->z;
        if (dx * dx + dz * dz < 8000 * 8000) {
            r->target = (r->target + 1) % W;
            r->lap += r->target == 0;
        }
    }

    /* Phase 2: every pair closer than 1.5 m is closer than that in x, so sweep the riders in x order. */
    for (int k = 1; k < n; k++) {
        int32_t id = order[k], x = riders[id].x;
        int m = k;
        for (; m > 0 && riders[order[m - 1]].x > x; m--) order[m] = order[m - 1];
        order[m] = id;
    }
    for (int i = 0; i < n; i++) riders[i].px = riders[i].pz = riders[i].bumped = 0;
    int stun_tick = t % 30 == 0, turn = t / 30;
    for (int a = 0; a < n; a++) {
        int32_t xa = riders[order[a]].x;
        for (int b = a + 1; b < n && riders[order[b]].x - xa < 1500; b++) {
            int i = order[a], j = order[b];
            if (i > j) {
                i = order[b];
                j = order[a];
            }
            Rider *ri = &riders[i], *rj = &riders[j];
            int64_t dx = rj->x - ri->x, dz = rj->z - ri->z, d2 = dx * dx + dz * dz;
            if (d2 >= 1500 * 1500) continue;
            if (d2 < 1200 * 1200) {
                ri->bumped = rj->bumped = 1;
                if (d2 == 0) {
                    ri->px -= 600;
                    rj->px += 600;
                } else {
                    int64_t d = isqrt(d2), p = (1200 - d) / 2;
                    int32_t ox = (int32_t)((dx < 0 ? -dx : dx) * p / d), oz = (int32_t)((dz < 0 ? -dz : dz) * p / d);
                    if (dx < 0) ox = -ox;
                    if (dz < 0) oz = -oz;
                    ri->px -= ox;
                    ri->pz -= oz;
                    rj->px += ox;
                    rj->pz += oz;
                }
            }
            if (stun_tick && (i + j + turn) % 7 == 0) rj->stun = 45;
            if ((act & KICK) && i == 0) rj->stun = 45;
        }
    }
    for (int i = 0; i < n; i++) {
        Rider *r = &riders[i];
        r->x += r->px;
        r->z += r->pz;
        if (r->bumped) r->speed = r->speed * 31 / 32;
    }
}

/* FNV-1a 64 over x z heading speed target lap stun of every rider, each 4 bytes little-endian. */
static void print_checksum(int ticks_run) {
    uint64_t h = 0xCBF29CE484222325u;
    for (int i = 0; i < n; i++) {
        const Rider *r = &riders[i];
        int32_t f[7] = {r->x, r->z, r->heading, r->speed, r->target, r->lap, r->stun};
        for (int k = 0; k < 7; k++)
            for (int b = 0; b < 32; b += 8) h = (h ^ (((uint32_t)f[k] >> b) & 0xFF)) * 0x100000001B3u;
    }
    printf("checksum %d %016" PRIx64 "\n", ticks_run, h);
}

static void after_tick(int t, int last) {
    if ((t + 1) % 1000 == 0 || t == last) print_checksum(t + 1);
}

static int64_t now_ns(void) {
    struct timespec ts;
#ifdef __APPLE__
    clock_gettime(CLOCK_UPTIME_RAW, &ts); /* CLOCK_MONOTONIC on macOS counts in microseconds */
#else
    clock_gettime(CLOCK_MONOTONIC, &ts);
#endif
    return (int64_t)ts.tv_sec * 1000000000 + ts.tv_nsec;
}

static int64_t *new_log(int count) {
    int64_t *log = malloc((size_t)count * sizeof *log);
    if (!log) die("out of memory", "");
    return log;
}

static void write_log(const char *path, const int64_t *log, int count) {
    if (!path) return;
    FILE *f = fopen(path, "w");
    if (!f) die("cannot write ", path);
    for (int k = 0; k < count; k++) fprintf(f, "%" PRId64 "\n", log[k]);
    if (fclose(f)) die("cannot write ", path);
}

static void sim(int ticks, const char *log_path) {
    int64_t *log = new_log(ticks);
    for (int t = 0; t < ticks; t++) {
        int64_t start = now_ns();
        tick(t);
        log[t] = now_ns() - start;
        after_tick(t, ticks - 1);
    }
    write_log(log_path, log, ticks);
}

static const char *vertex_shader =
    "#version 330\n"
    "in vec3 vertexPosition;\n"
    "uniform mat4 mvp;\n"
    "uniform mat4 matModel;\n"
    "out vec3 worldPos;\n"
    "void main() {\n"
    "    worldPos = vec3(matModel * vec4(vertexPosition, 1.0));\n"
    "    gl_Position = mvp * vec4(vertexPosition, 1.0);\n"
    "}\n";

/* Flat shading from screen-space derivatives (the OBJ files carry no normals), one directional light plus ambient,
 * and linear fog from 150 m to 400 m. */
static const char *fragment_shader =
    "#version 330\n"
    "in vec3 worldPos;\n"
    "uniform vec4 colDiffuse;\n"
    "uniform vec3 viewPos;\n"
    "out vec4 finalColor;\n"
    "void main() {\n"
    "    vec3 normal = normalize(cross(dFdx(worldPos), dFdy(worldPos)));\n"
    "    float light = 0.35 + 0.65 * max(dot(normal, -normalize(vec3(-0.3, -1.0, -0.2))), 0.0);\n"
    "    float fog = clamp((distance(worldPos, viewPos) - 150.0) / 250.0, 0.0, 1.0);\n"
    "    finalColor = vec4(mix(colDiffuse.rgb * light, vec3(27.0, 20.0, 48.0) / 255.0, fog), 1.0);\n"
    "}\n";

static Model load_model(const char *scene, const char *name, Shader shader) {
    char path[4096];
    fclose(open_in(scene, name, path));
    Model model = LoadModel(path);
    if (model.meshCount == 0) die("cannot load ", path);
    for (int m = 0; m < model.materialCount; m++) model.materials[m].shader = shader;
    return model;
}

static void render(const char *scene, int frames, const char *log_path) {
    const float turn = 2.0f * PI / 65536.0f;
    const Color fog = {27, 20, 48, 255};
    SetTraceLogLevel(LOG_WARNING);
    InitWindow(1280, 720, "mimesis racer slice: raylib");
    if (!IsWindowReady()) die("no window", "");
    RenderTexture2D target = LoadRenderTexture(640, 360);
    Shader shader = LoadShaderFromMemory(vertex_shader, fragment_shader);
    if (!IsShaderValid(shader)) die("shader failed to build", "");
    int view_loc = GetShaderLocation(shader, "viewPos");
    Model track = load_model(scene, "track_mesh.obj", shader), bike = load_model(scene, "bike.obj", shader);
    Camera3D camera = {.up = {0, 1, 0}, .fovy = 60, .projection = CAMERA_PERSPECTIVE};
    rlSetClipPlanes(0.1, 400.0);
    int64_t *log = new_log(frames);
    int f = 0;
    for (; f < frames && !WindowShouldClose(); f++) {
        int64_t start = now_ns();
        tick(f);
        const Rider *lead = &riders[0];
        float a = lead->heading * turn, fx = cosf(a), fz = sinf(a);
        Vector3 pos = {lead->x / 1000.0f, 0, lead->z / 1000.0f};
        camera.position = (Vector3){pos.x - fx * 6, 2.5f, pos.z - fz * 6};
        camera.target = (Vector3){pos.x + fx * 4, 0, pos.z + fz * 4};
        SetShaderValue(shader, view_loc, &camera.position, SHADER_UNIFORM_VEC3);
        BeginTextureMode(target);
        ClearBackground(fog);
        BeginMode3D(camera);
        rlDisableBackfaceCulling(); /* track_mesh.obj's triangles wind clockwise seen from above */
        DrawModel(track, (Vector3){0, 0, 0}, 1, GRAY);
        rlEnableBackfaceCulling();
        /* bike.obj faces +x; turning it by -heading about y points it along (cos heading, sin heading) in x-z. */
        for (int i = 0; i < n; i++)
            DrawModelEx(bike, (Vector3){riders[i].x / 1000.0f, 0, riders[i].z / 1000.0f}, (Vector3){0, 1, 0},
                        -riders[i].heading * (360.0f / 65536.0f), (Vector3){1, 1, 1}, i == 0 ? GOLD : LIGHTGRAY);
        EndMode3D();
        EndTextureMode();
        BeginDrawing();
        DrawTexturePro(target.texture, (Rectangle){0, 0, 640, -360}, (Rectangle){0, 0, 1280, 720}, (Vector2){0, 0}, 0,
                       WHITE);
        EndDrawing();
        log[f] = now_ns() - start;
        after_tick(f, frames - 1);
    }
    write_log(log_path, log, f);
    CloseWindow();
}

static int positive(const char *s) {
    char *end;
    long v = strtol(s, &end, 10);
    if (*s == '\0' || *end != '\0' || v <= 0 || v > 100000000) die("not a positive count: ", s);
    return (int)v;
}

int main(int argc, char **argv) {
    const char *mode = NULL, *scene = NULL, *inputs_path = NULL, *log_path = NULL;
    int riders_n = 0, count = 0;
    for (int k = 1; k < argc; k++) {
        const char *arg = argv[k];
        if (!strcmp(arg, "--sim") || !strcmp(arg, "--render") || !strcmp(arg, "--startup")) {
            mode = arg;
            continue;
        }
        if (k + 1 == argc) die("missing value for ", arg);
        const char *value = argv[++k];
        if (!strcmp(arg, "--scene")) scene = value;
        else if (!strcmp(arg, "--inputs")) inputs_path = value;
        else if (!strcmp(arg, "--tick-log") || !strcmp(arg, "--frame-log")) log_path = value;
        else if (!strcmp(arg, "--riders")) riders_n = positive(value);
        else if (!strcmp(arg, "--ticks") || !strcmp(arg, "--frames")) count = positive(value);
        else die("unknown option ", arg);
    }
    if (!mode || !scene) die("usage: racer --scene DIR --sim|--render|--startup [options]", "");
    if (!strcmp(mode, "--startup")) {
        riders_n = riders_n ? riders_n : 8;
        count = 1;
    }
    if (!riders_n || !count) die("needs --riders N and --ticks T (--sim) or --frames F (--render)", "");
    load(scene, inputs_path);
    init(riders_n);
    if (!strcmp(mode, "--sim")) sim(count, log_path);
    else render(scene, count, log_path);
    return 0;
}
