# 0006: Racer simulation: motorcycles, combat, traffic, rivals, laps

- Status: Accepted
- Owner: @2002Bishwajeet
- Epic: #46
- Depends on: 0004, 0005, 0009 (0013 supplies the tuning values and is the game layer on top)

## Summary

`engine/sim` is the deterministic simulation of Gilt Coast (0013), the original combat motorcycle racer. On the sampled road from `engine/track` (0009) it simulates arcade motorcycles in fixed point in **track space** `(s, d)`, resolves rider-vs-rail, rider-vs-rider and rider-vs-car contact, punches and kicks with knockback, crashes and respawns, spawns traffic, drives rivals along a racing line with rubber-banding, and times laps through checkpoints. Everything runs inside the 60 Hz fixed step with no allocation; every tick ends in a `state_hash`, so ghosts and leaderboard entries are verified by re-simulating their replays. 0013 gives the mechanics and their numbers; this spec makes them precise, proves the bike step overflow-free and puts the systems in engine crates that 0013's schedule calls.

## Motivation

The racer is the showcase (0001): it has to be fun, deterministic down to the bit (ghosts, leaderboards, agent tests) and provably overflow-free (pillar 4). A general 3D rigid-body engine would cost far more proof effort than this game needs. A road racer has one dominant structure, the road, so simulating in road coordinates makes collision a comparison of two intervals, keeps every number in a small known range, and makes range invariants, and so overflow proofs, natural.

## Design

### Crates

| Target | Path | Contents | Lines (est.) |
|---|---|---|---|
| `sim_bike` | `engine/sim/bike/` | motorcycle dynamics, drift, wheelie, off-road and rail constraint, tuning file | 800 |
| `sim_race` | `engine/sim/race/` | neighbour sort, contacts, melee, crash/respawn, traffic, progress, `step` | 1,000 |
| `sim_ai` | `engine/sim/ai/` | racing line, target speeds, rival controller | 500 |

Racer components live in `engine/sim/components.txt`, which `engine/schema/schema.list` includes (0009), so they get generated text, binary and hash codecs. These are all the racer's simulation systems: 0013 is the game layer, and its `gc_game::step` calls `sim_race::step` without adding simulation systems of its own. All quantities are `Fx` (Q16.16; metres, seconds, m/s); `dt = 1/60`. Track space: `s` along the centreline, `d` lateral (+ right), from `engine/track`'s `Track` (0009: `sample_at`, `to_world`, `wrap_delta`, `lane_center`, curvature + for right turns).

### Motorcycle (`sim_bike`)

```rattle
#[derive(Clone, Copy)] pub struct Bike {
    pub s: Fx, pub d: Fx, pub prev_s: Fx,            // prev_s: for checkpoint crossing
    pub heading: Angle,                              // body yaw relative to the track tangent
    pub course: Angle,                               // velocity direction relative to the tangent (≠ heading while drifting)
    pub speed: Fx, pub lean: Fx, pub v_lat: Fx,      // speed ≥ 0; lean in [-1, 1]; lateral knockback velocity
    pub mode: BikeMode, pub timer: u16, pub dist: Fxw,   // dist: total distance including laps
}
pub enum BikeMode { Grid, Riding, Drifting, Wheelie, Wobble, Crashing, Respawning, Finished }
#[derive(Clone, Copy)] pub struct Controls { pub throttle: Fx /*[0,1]*/, pub brake: Fx /*[0,1]*/, pub steer: Fx /*[-1,1]*/, pub attack: Attack /*None|Auto|Left|Right*/ }
```
`BikeTuning` is a schema resource loaded from `games/gilt_coast/tuning/bike.tuning` (0013's path; `key = value` lines via `textio`; ranges in the schema; out of range is `TUN0xx`; hot reloaded, 0005). Defaults from 0013: `V_MAX 62 m/s`, `A_MAX 9 m/s²`, `BRAKE 14 m/s²`, `DRAG 0.0004 /m`, `TURN_K 1.4 rad/s`, `LEAN_RATE 4 /s`, `OFFROAD_VMAX 0.55` (factor), `GRIP_RATE 0.25`, `DRIFT_RATE 0.06` (per tick).

`bike_step(b: Bike, c: Controls, t: &BikeTuning, track: &Track) -> Bike` is a short function that calls **one function per phase**, in this order. Each phase function (`longitudinal`, `lean_yaw`, `grip_drift`, `wheelie`, `kinematics`, `offroad`, `rails`) has its own `requires`/`ensures` over the fields it touches and **ends in a clamp** of those fields to their `BikeInRange` bounds, so each proof is a handful of bounded products and the clamp re-establishes the invariant cheaply; no declaration nears AnTT's step limit (0002 "keep functions small"). `throttle` and `brake` are analog (keyboard gives 0 or 1, a gamepad trigger anything between, 0005):
1. **Longitudinal**: `v_cap = V_MAX · (OFFROAD_VMAX if |d| > half_width else 1)`; `a = throttle · A_MAX · (1 − speed/v_cap)² − brake · BRAKE − DRAG · speed²` (with `throttle`, `brake` in [0, 1]); above `v_cap` the bike decelerates at `BRAKE/2` towards it; `speed = clamp(speed + a·dt, 0, V_MAX)`.
2. **Lean and yaw**: `lean` moves towards `c.steer` by at most `LEAN_RATE·dt`; `yaw_rate = TURN_K · lean / (1 + speed/20)` (0013's formula with lean as the smoothed steer), converted to BAM per tick by a constant.
3. **Grip and drift**: Riding: `course` moves towards `heading` by `GRIP_RATE` of the difference per tick. If `brake > 0.5 && |steer| > 0.5 && speed > 20`, enter `Drifting`: `course` follows at `DRIFT_RATE`, yaw gain ×1.3, `speed −= 0.5 · |heading − course|` (radians) per tick; leave after 10 ticks under 4° of slip.
4. **Wheelie** (optional, B-44): throttle held from below 12 m/s for 30 ticks → `Wheelie` for up to 90 ticks, steering ×0.3, `A_MAX` +10 %; brake ends it. Render derives the pitch from `mode` and `timer`.
5. **Track-space kinematics**: with `κ = curvature(s)`, `heading −= κ · ds` (the road turning under the bike, in BAM), `ds = speed · cos(course) · dt / (1 − κ·d)`, `d += (speed · sin(course) + v_lat) · dt`; `v_lat` decays ×0.9 per tick; `s` wraps on a loop and clamps at the ends otherwise; `dist += ds`. `|κ·d| ≤ 12/25 < 0.5` because radius ≥ 25 m (0009 `TRK011`) and `|d| ≤ 12`, so the division is safe and bounded.
6. **Off-road**: past `half_width` the bike is on the shoulder or runoff: `Wobble` for as long as it stays there (steering ×0.6, visual shake).
7. **Rails** (`constrain.rt`) at `|d| = half_width + shoulder` on a side whose barrier is `guardrail` or `wall`: `d` is clamped; if `|course| > 0.35 rad` (≈ 20°) or `speed > 30` → `Crashing` (0013); otherwise a glance: lateral velocity reflected with restitution 0.3, `speed −= 15 %`, 20 ticks `Wobble`. A `sea` side crashes on contact. A `none` side allows runoff to `|d| = 12`, then acts as a wall.

**Range invariant** (`engine/sim/bike/specs/Bike.antt`, `BikeInRange b`): `0 ≤ speed ≤ V_MAX`, `|lean| ≤ 1`, `|d| ≤ 12`, `|v_lat| ≤ 16`, `0 ≤ s < 6000`, `0 ≤ dist < 6000 · 10` (≤ 9 laps), `timer ≤ 600`. `bike_step` **requires `BikeInRange b`, `TuningInRange t` and `TrackInRange track` (radius ≥ 25, length ≤ 6 km, half width + shoulder ≤ 11, the cap of 0009's grammar; runoff on a `none` side still ends at `|d| = 12`) and ensures `BikeInRange result`**; every intermediate is bounded from these, so no `Fx` operation in the step can overflow. `BikeInRange` for every bike, and the car and rider range invariants below, are part of the generated `World`'s model invariant (0009), so `Game::step` (0005), which can carry no `requires`, has them on entry and must re-establish them on exit. Where carrying a bound is impractical the code uses `_sat` operations, each with a `sat: <why>` comment that review checks.

### Contacts, combat, crashes (`sim_race`)

**Ordering**: each tick, an index list of active bikes and cars is insertion-sorted by `(s, entity index)` (no allocation; ≤ 8 bikes and 48 cars). Pair checks walk neighbours within `|Δs| < 5 m`, wrap-aware.

**Rider vs rider**: riders are capsules 0.45 m wide and 2.0 m long in `(s, d)` (0013). On overlap: separate along `d` by half the overlap each, exchange lateral velocity (equal mass, restitution 0.4) into `v_lat`, and if one is behind it loses `min(Δspeed, 4)` while the one ahead keeps its speed. No crash from rider contact (0013); a side impact above 3 m/s lateral gives both 30 ticks of `Wobble`.

**Melee** (`melee.rt`, 0013's rules made exact). `Rider { balance: u8 /*0..100*/, strike_t: u8, strike_side: Side, strike_kind: Kind, cooldown: u8, invuln: u16 }`. A strike starts when `Controls.attack ≠ None`, `cooldown = 0` and the bike is `Riding`, `Drifting` or `Wobble`: it lasts 12 ticks and is active in ticks 4–7, then `cooldown = 30`. Side: `Left`/`Right` as given, or for `Auto` (0013's single attack key) the side of the nearest rival in reach at the start, right on a tie, and with nobody in reach the side the bike leans towards (right when `lean = 0`); a whiff still costs the cooldown. Kind: `Punch` if the target's `s` is ahead of the attacker's shoulder (`Δs > 0.2`), else `Kick`. Reach: lateral gap 0.4–1.7 m and `|Δs| ≤ 1.2`. Resolution is **two-phase**: during active ticks each attacker selects at most one target (nearest `|Δs|`, then lower entity index) from the start-of-phase state and writes a `Hit { attacker, target, kind }` event (one hit per strike); then all hits apply, so mutual hits both land and entity order never matters. Effects: punch `balance −= 14`; kick `balance −= 20` and `v_lat += 3.0` away from the attacker, 20 ticks `Wobble`. At `balance = 0`, or knocked into a rail fast enough to crash, the target crashes. Balance regenerates 1 per 20 ticks. Targets with `invuln > 0` are skipped. Rivals strike by the same rules.

**Rider vs car**: cars are boxes 4.4 × 1.9 m (0013). Rear-end or head-on contact with closing speed above 8 m/s crashes the rider; otherwise a bump (`speed = car speed − 1` behind, `v_lat ±2` from the side). Cars are not deflected; a bumped car brakes to a stop for 60 ticks, then resumes.

**Crash and respawn**: `Crashing` for 90 ticks (0013): speed decays at 12 m/s², `d` slides with `v_lat` and is rail-clamped; the scripted tumble arcs are drawn by render from `timer` and a per-crash seed drawn from the race `Rng`, so they cost the simulation nothing and stay deterministic. Then `Respawning`: same `s`, `d` = the first of `[0, lane centres nearest first]` with no rider or car within 6 m, `speed = 0`, `heading = course = 0`, `invuln = 60` ticks (no hits taken or dealt, rider contact ignored, drawn blinking), then `Riding`.

### Traffic (`traffic.rt`)

`Car { s, d, speed, lane: i8, dir: i8 /*+1 with race, −1 oncoming*/, kind: u8 /*sedan, van, truck*/, brake_timer: u8 }`, pool `TRAFFIC_CAP = 48` reserved at load (0013). Each tick: recycle cars outside `[player.s − 150, player.s + 400]` (wrap-aware); spawn into the far end of that window from the `TrafficSpan` at that `s` using the race `Rng` stream `traffic` (expected cars per 100 m per lane = `density`; oncoming share per span); speeds same-way 15–22 m/s, oncoming 18–25 m/s (0013). Cars hold their lane centre; a car closer than `max(8, 1.5 · speed)` m behind another in its lane matches its speed. No lane changes in MVP. Time Trial runs with traffic off unless the game enables it (0013).

### Rivals (`sim_ai`)

At track load, per sample: the racing line `d*(s) = clamp(−K_LINE · κ_avg(s ± 40 m) · half_width, −(half_width − 1.2), half_width − 1.2)` then a 9-tap smoothing pass; target speed `v(s) = V_MAX` if `|κ_avg| · V_MAX² ≤ A_LAT` (straights, including `κ_avg = 0`, where dividing would fail or overflow), else `isqrt(A_LAT / |κ_avg|)` (0013's `√(a_lat·R)`; here `|κ_avg| > A_LAT / V_MAX²`, so the quotient is below `V_MAX²` and in range), then a backward pass enforcing `v(s)² ≤ v(s+1)² + 2 · BRAKE_AI · 1 m` so rivals brake before corners. `AiDriver { skill: Fx /*0.85..1*/, aggression: Fx /*0..1*/, line_bias: Fx /*m*/, rng: Rng }` from 0013's `riders.txt`, with `rng = race_rng.fork(entity index)`. Per tick, producing `Controls`:
- **Steering**: lookahead `L = 8 + 0.6 · speed` m; target `d_t = d*(s + L) + line_bias + avoid`, where `avoid` moves to the freer lane when a car or slower rider occupies the target within 30 m (0013); desired course `atan2(d_t − d, L)`; `steer = clamp((desired − course) · K_STEER, −1, 1)`.
- **Speed**: `v_t = v(s + 40 m) · skill · rubber`; throttle if `speed < v_t − 0.5`, brake if `speed > v_t + 2`.
- **Rubber band**: `gap = dist(rival) − dist(player)`; `rubber = clamp(1 − gap / 500, 0.94, 1.06)` (0013's ±6 %). Off in Time Trial (no rivals there anyway).
- **Strikes**: when the player or another rival is in reach and `balance > 30`, strike with probability `aggression / 40` per eligible tick (`rng.chance`).

### Progress (`progress.rt`)

`RaceProgress { lap: u8, next_cp: u16, lap_start: u32, best_lap: u32, last_lap: u32, finish_tick: u32, wrong_way: u16 }`, times in ticks (`ms = ticks · 1000 / 60`). A rider passes checkpoint `k` when `prev_s < checkpoints[k] ≤ s` (wrap-aware); the finish line (`s = 0` on a loop, `s = length` otherwise) counts only after every checkpoint in order. Ranking key: finished first by `finish_tick`, then `(lap, next_cp, s)` descending, then entity index (0013). `RaceClock { phase: Grid | Countdown | Racing | Finished, ticks: u32 }` is a resource; the countdown is 180 ticks; 0013's `race.rt` adds Results and menus on top. Wrong way: `|heading| > 120°` with `speed > 5` for 120 ticks respawns the rider facing forward. Triggers (`boost`: `speed += 4` capped; `slick`: grip ×0.5 for 30 ticks) fire on entry and emit `TriggerEnter` events.

### The step

`sim_race::step(w: &mut World, actions: &Actions, f: &Frame)` phase order (0013's `gc_game::step` calls it between its `flow` and `camera` systems; `player_controls` maps the game's `Actions` to `Controls`, the `attack` action to `Attack::Auto`):
`player_controls → race_clock → ai_controls → bike_dynamics → traffic_update → sort_by_s → rider_contacts → car_contacts → melee_select → melee_apply → crash_respawn → progress → triggers → transforms_from_track → events_swap`. `transforms_from_track` writes `Transform` from `to_world(s, d, 0)`, heading and lean, for render extract (0007) and the camera (0013).

Leaderboards and ghosts: a run is its replay (0005; 0013 wraps it as race replay v1) whose header pins the track and tuning hashes; verification calls `run_headless` with the game's `Game` impl (0013 `GcGame`, whose `step` calls this one) and accepts the time only if every hash and the final `RaceProgress` match.

## Verification

- **Proved**: each phase function keeps its fields in range and `bike_step` preserves `BikeInRange` (overflow freedom of the motorcycle model); car and rider updates keep their range invariants; every index in pair walks, pools and sample lookups is in bounds; each strike produces at most one `Hit`; the neighbour sort allocates nothing.
- **Property tests** (`bazel test //engine/sim/race:props`): 1,000 seeds × 600 ticks of random `Controls` on `engine/track/testdata/coast_loop.track`: ranges hold; no rider passes a rail; laps and `dist` never decrease; balance in `[0, 100]`; every crash is back to `Riding` within 151 ticks; a mirrored scenario gives the mirrored outcome; identical seeds give identical traffic.
- **Replay hashes** (`bazel test //engine/sim/race:golden`): `engine/sim/testdata/golden_lap.replay` (a lap with a drift, a rail crash and a respawn), `golden_melee.replay` (punch and kick exchanges, including a mutual hit), `golden_traffic.replay` (dense traffic, a car crash) and `golden_ai.replay` (7 rivals, no input). Each pins hashes every 60 ticks. 0013's `tests/golden/racer/race1.replay` runs the full game schedule on top.
- **Zero allocation**: the 0005 allocation test over 1,000 ticks of `golden_lap`.
- **Budget**: 8 riders and 48 cars tick in under 0.2 ms on one core (0012 measures it).

## Non-goals

General rigid bodies, 3D collision meshes, jumps and airtime (0013 accepts track-relative physics), bike damage, weapons and pickups, police, netcode, lane-changing traffic, branching roads, collision with props (props stand outside the rails), the road mesh (0009's `engine/track/mesh.rt`).

## Open questions

- Feel tuning needs play-testing; every constant above is in `bike.tuning`, so this does not block code. Whether wheelie ships (B-44 can be dropped).

## Issues

| Key | Title | Size | Depends on |
|---|---|---|---|
| B-40 | Racer components, `BikeTuning` resource and tuning file | M | B-28, B-29 |
| B-41 | `sim_bike`: per-phase functions (longitudinal, lean, yaw, track-space kinematics), each with range `ensures` and a closing clamp | L | B-38, B-40 |
| B-42 | Off-road and rail constraint | M | B-41 |
| B-43 | Drift | S | B-41 |
| B-44 | Wheelie (optional) | S | B-41 |
| B-45 | `sim_race`: neighbour sort and rider-vs-rider contact | M | B-42 |
| B-46 | Melee: strikes, two-phase hits, knockback, balance | M | B-45, B-22 |
| B-47 | Crash and respawn | M | B-46 |
| B-48 | Traffic and rider-vs-car contact | M | B-42, B-6 |
| B-39 | `sim_ai`: racing line and target speeds | M | B-38 |
| B-49 | Rival controller with rubber band and strikes | M | B-39, B-47, B-48 |
| B-50 | Checkpoints, laps, timing, race clock, wrong way, triggers | M | B-42 |
| B-51 | `sim_race::step`, property tests and golden race replays | M | B-43, B-49, B-50, B-24 |
