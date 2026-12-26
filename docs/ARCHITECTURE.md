# Chinese 8-Ball Simulator — Architecture Specification

## 1. Vision & Goals

Build a high-realism **Chinese 8-Ball (中式八球)** simulator in **Godot 4.7.2** designed primarily for learning real-world aiming, cue-ball control, spin (English/draw/follow/swerve), throw (CIT/SIT), and tight snooker-style rounded pocket play, paired with clean visuals and visual effects.

### Core Architectural Principles
1. **Physics Independence**: Do **not** use Godot's built-in 3D rigid-body physics for billiard simulation. All physics live in a zero-dependency **C++20 library (`core/`)** compiled and verified via standalone automated physics tests.
2. **Deterministic Shot Simulation**: The physics engine takes an immutable snapshot `(TableSpec, PhysicsConfig, BallState[N], ShotInput)` and produces a deterministic `ShotRecord` (timestamped trajectory keyframes + discrete physics event log). The Godot layer strictly **reads** simulation output and never mutates physics state directly.
3. **Single Source of Geometric Truth**: The C++ `TableSpec` defines exact dimensions, straight cushion segments, C¹-tangent rounded pocket jaw arcs, and pocket drop circles. Godot's procedural 3D `TableBuilder` reads this geometry directly from the C++ engine so rendered cushions/jaws match physics collisions to the millimeter.
4. **Long-Term Extensibility**: Clean layered boundaries allow M1 free-play to evolve cleanly into full Chinese 8-ball rules (M2), structured practice drills & analytics (M3), and advanced PBR/VFX/audio polish (M4) without refactoring the core.

---

## 2. Layered System Architecture

```text
┌──────────────────────────────────────────────────────────────────────┐
│ Layer 4: Presentation & Input (godot/scripts/presentation, shaders/) │
│   - Procedural 3D TableBuilder (consumes C++ table geometry JSON)    │
│   - BallView (16 balls, procedural textures, real-time spin sync)    │
│   - CueView (elevation, tip offset visual, pullback animation)       │
│   - CameraRig (Aim / Top-Down / Orbit) & Mouse+Keyboard Controller   │
│   - HUD (Strike pad, power gauge, elevation, slow-mo, shot info)     │
│   - AimAssistOverlay (Ghost ball, 90° tangent, physics preview path) │
├──────────────────────────────────────────────────────────────────────┤
│ Layer 3: Rules & Training (godot/scripts/rules, scripts/training)    │
│   - ModeController interface: FreePlayMode (M1), Chinese8Ball (M2)   │
│   - ShotHistory (undo/reset to exact pre-shot state)                 │
│   - ReplayController (0.1x–2.0x playback speed, replay last shot)    │
│   - BallInHandController (free ball placement on table)              │
├──────────────────────────────────────────────────────────────────────┤
│ Layer 2: Native Bridge (gdext/)                                      │
│   - Thin C++ GDExtension compiled directly against Godot 4.7.2's     │
│     `gdextension_interface.h` (zero external deps, builds in <1s)    │
│   - Exposes `BilliardsEngine` (inherits RefCounted)                  │
├──────────────────────────────────────────────────────────────────────┤
│ Layer 1: Pure C++20 Billiards Physics Core (core/)                   │
│   - Double-precision math, Chinese 8-ball table geometry             │
│   - Cue impact (squirt, spin, elevation), 3-phase cloth motion       │
│   - Ball-ball collision (restitution + CIT/SIT throw)                │
│   - Ball-cushion & rounded jaw collision (3D cushion height + spin)  │
│   - 2000 Hz sub-stepped CCD simulator + trajectory sampler           │
│   - Standalone unit & numerical physics test suite (`core/tests/`)   │
└──────────────────────────────────────────────────────────────────────┘
```

---

## 3. Repository Structure

```text
.
├── Makefile
├── README.md
├── docs/
│   ├── ARCHITECTURE.md
│   └── PHYSICS_SPEC.md
├── core/
│   ├── include/billiards/
│   │   ├── math.hpp              # Vec2, Vec3, Quat (double precision)
│   │   ├── types.hpp             # TableSpec, PhysicsConfig, BallState, ShotInput, ShotEvent, ShotRecord
│   │   ├── table_geometry.hpp    # Exact 9ft Chinese 8-ball segments, jaw arcs, pockets, spots
│   │   ├── cue_impact.hpp        # Tip offset, elevation, squirt, linear/angular impulse
│   │   ├── motion.hpp            # Sliding / rolling / spinning / pocketed cloth motion
│   │   ├── collision.hpp         # Ball-ball (CIT/SIT) and ball-cushion/jaw (3D spin rebound)
│   │   ├── simulator.hpp         # Sub-stepped CCD solver, ShotRecord sampling, fast preview
│   │   └── json_codec.hpp        # Zero-dependency JSON serializer/deserializer
│   ├── src/
│   │   ├── table_geometry.cpp
│   │   ├── cue_impact.cpp
│   │   ├── motion.cpp
│   │   ├── collision.cpp
│   │   ├── simulator.cpp
│   │   └── json_codec.cpp
│   └── tests/
│       └── test_physics.cpp      # Automated physics & geometry verification suite
├── gdext/
│   ├── include/
│   │   └── gdextension_interface.h   # Dumped from local Godot 4.7.2
│   └── src/
│       └── billiards_gdext.cpp       # Thin GDExtension wrapper registering `BilliardsEngine`
└── godot/
    ├── project.godot
    ├── bin/
    │   ├── billiards.gdextension
    │   └── libbilliards_gdext.macos.arm64.dylib
    ├── scenes/
    │   └── main.tscn
    ├── shaders/
    │   ├── cloth.gdshader
    │   └── ball_pbr.gdshader
    └── scripts/
        ├── core/
        │   └── sim_bridge.gd         # Typed GDScript facade over BilliardsEngine
        ├── rules/
        │   ├── game_mode.gd          # Base mode interface
        │   └── free_play_mode.gd     # M1 free-play & rack presets
        ├── training/
        │   ├── shot_history.gd       # Pre-shot stack for instant undo/reset
        │   ├── replay_controller.gd  # Playback clock, slow-mo speed, replay
        │   └── aim_assist.gd         # 3D ImmediateMesh overlay (aim, ghost ball, tangent, preview)
        └── presentation/
            ├── main.gd               # Root orchestrator connecting input, sim, replay, visuals
            ├── table_builder.gd      # Procedural 3D table matching C++ geometry JSON
            ├── ball_manager.gd       # 16 3D ball meshes + procedural numbered/striped textures
            ├── cue_visual.gd         # 3D cue stick positioned by aim, elevation, tip offset, charge
            ├── camera_rig.gd         # Aim / Top-Down / Orbit camera controller
            └── hud_controller.gd     # Strike pad, power meter, controls help, telemetry
```

---

## 4. Module Interface Contracts

### 4.1 GDExtension Class: `BilliardsEngine` (inherits `RefCounted`)

To ensure 100% ABI stability with Godot 4.7.2 (no fragile builtin-method hashes, no external `godot-cpp` dependency), `BilliardsEngine` uses Godot's official C ABI (`gdextension_interface.h`, `classdb_register_extension_class6`) with simple `String` / `float` / `bool` / `int` arguments and return values:

| Method | Signature | Description |
| :--- | :--- | :--- |
| `get_version` | `() -> String` | Returns engine version string (smoke-test hook). |
| `get_table_geometry_json` | `() -> String` | Returns exact table dimensions, cushion segments, rounded jaw arcs, pocket drop circles, and baulk/foot spots. |
| `get_default_config_json` | `() -> String` | Returns default `PhysicsConfig` JSON. |
| `set_config_json` | `(config_json: String) -> bool` | Applies custom `PhysicsConfig` (returns `true` on valid parse). |
| `get_rack_state_json` | `(preset_name: String) -> String` | Returns initial `TableState` JSON (`"chinese_8ball"`, `"practice_cuts"`, `"sandbox_two_ball"`). |
| `simulate_shot_json` | `(state_json: String, shot_json: String) -> String` | Runs full deterministic simulation, caches `ShotRecord` internally, and returns summary JSON (`duration`, `sample_count`, `events`, `final_state`). |
| `sample_last_shot_json` | `(time_sec: float) -> String` | Interpolates the cached `ShotRecord` at `time_sec` (position lerp + quaternion slerp) and returns ball transforms, velocities, angular velocities, and motion states. |
| `get_last_shot_duration` | `() -> float` | Returns total duration (seconds) of the cached `ShotRecord`. |
| `preview_shot_json` | `(state_json: String, shot_json: String, max_time_sec: float) -> String` | Runs a fast truncated simulation and returns aiming-aid data: cue-ball trajectory points, first object-ball contact point (ghost ball), 90° tangent vector, and object-ball trajectory points. |

### 4.2 Core JSON Schemas

#### `TableState`
```json
{
  "balls": [
    {
      "id": 0,
      "pos": [ -0.635, 0.028575, 0.0 ],
      "vel": [ 0.0, 0.0, 0.0 ],
      "omega": [ 0.0, 0.0, 0.0 ],
      "quat": [ 0.0, 0.0, 0.0, 1.0 ],
      "state": "stationary"
    }
  ]
}
```
- `id`: `0` = cue ball; `1..7` = solids (全色); `8` = black 8-ball; `9..15` = stripes (花色).
- `quat`: `[x, y, z, w]` (matching Godot `Quaternion(x, y, z, w)`).
- `state`: `"stationary" | "spinning" | "sliding" | "rolling" | "pocketed"`.

#### `ShotInput`
```json
{
  "cue_ball_id": 0,
  "aim_yaw": 0.0,
  "speed": 3.5,
  "tip_x": 0.0,
  "tip_y": 0.0,
  "elevation_deg": 3.0
}
```
- `aim_yaw`: radians in XZ plane (`0.0` = `+X` toward foot rail; `+pi/2` = `+Z` toward near/right rail).
- `speed`: cue stick impact speed in `m/s` (`0.2 .. 11.0`).
- `tip_x`: normalized horizontal English in `[-0.80, +0.80]` (`+` = right English, `-` = left English).
- `tip_y`: normalized vertical strike height in `[-0.80, +0.80]` (`+` = topspin/follow, `-` = backspin/draw).
- `elevation_deg`: cue elevation above horizontal in `[0.0, 60.0]` degrees.

---

## 5. Build System (`Makefile`)

Requires only Apple `clang++` (C++20), `make`, and local `godot` 4.7.2:
- `make test`: Builds `build/test_physics` with `-std=c++20 -O2 -Wall -Wextra` and runs the entire physics verification suite.
- `make gdext`: Compiles `core/src/*.cpp` + `gdext/src/billiards_gdext.cpp` into `godot/bin/libbilliards_gdext.macos.arm64.dylib` (shared library, arm64).
- `make all`: Runs `make test` and `make gdext`.
- `make clean`: Removes `build/` and compiled `.dylib`.

---

## 6. Controls, Camera & Audio Specification (v2 — Ergonomic PC Play)

### 6.1 4K / HiDPI UI Scaling
- `godot/project.godot` uses `window/size/viewport_width=1440`, `window/size/viewport_height=810`, `window/stretch/mode="canvas_items"`, `window/stretch/aspect="expand"` so UI scales sharply on 4K/Retina displays while 3D renders at native display resolution.
- Runtime UI scale toggle (`85% / 100% / 115% / 130%`) via `Window.content_scale_factor` in HUD.

### 6.2 Mouse + Keyboard Controls (ShootersPool / Pure Pool Inspired)

| Input | Action |
| :--- | :--- |
| **Left-Click Drag (Aim View `1`)** | Rotate aiming yaw smoothly (`Shift` = 6× fine sniper precision) |
| **Left-Click / Drag on Table (Top-Down `2` / Orbit `3`)** | **Direct Point-to-Aim**: cue aims straight toward the cursor position on the table plane |
| **`A` / `D`** (`+Shift` micro-adjust) | Keyboard aiming yaw rotation |
| **Right-Click Drag** | Orbit / tilt camera freely around cue ball or table |
| **Mouse Wheel** | Smooth camera zoom in / out |
| **`Tab`** | Instant toggle between **Aim View (`1`)** and **Top-Down Tactical View (`2`)** |
| **`1` / `2` / `3`** | Camera presets: `1` Aim view, `2` Top-Down tactical view, `3` Free Broadcast Orbit |
| **`V`** | Cycle post-shot camera policy: `智能跟拍(推荐)` / `原地观球` / `俯视观球` |
| **Hold `Space` + Pull Mouse Back (release to shoot)** | **Manual pull-back stroke**: draw cue back to exact power, release to strike (if mouse stays still, smooth gradual ramp; RMB/`Esc` cancels) |
| **`W` / `S` + `Enter` (or HUD「出杆」)** | Dial exact preset power (`m/s`) and strike directly at that speed |
| **HUD Strike Pad / Hold `E`+Mouse / `I` `J` `K` `L` (`C` center)** | Adjust cue tip offset (high/low spin, left/right English) |
| **`Q` / `Z`** (or HUD Elevation Slider) | Adjust cue elevation angle (`3°` – `45°`) |
| **`R` / `T` / `[` `]`** | Undo & reset pre-shot (`R`) / Replay last shot (`T`) / Playback speed (`0.1x`–`2.0x`) |
| **`G` / `B` / `H`** | Cycle aim assist (`G`) / Ball-in-Hand placement (`B`) / Toggle help (`H`) |
| **`F1` / `F2` / `F3`** | Load preset racks: `F1` 16-Ball Chinese 8-Ball, `F2` Cut & Spin Practice, `F3` Two-Ball Sandbox |

### 6.3 Smart Post-Shot Camera (No Dizzy Cue-Ball Chasing)
- Never glue the camera to the moving cue ball during a shot.
- In `智能跟拍` (default):
  1. **Impact hold (`0.00–0.18s`)**: camera remains steady at the shooter's eye point as the cue strikes through and the cue ball departs.
  2. **Elevated Action Framing (`0.18s → rest`)**: camera smoothly elevates (`~1.35 m`) and pulls back on the shooter's side to frame the full table action, gently tracking the clamped weighted center of active cue + target balls so both object-ball potting and cue-ball position play remain clearly visible.
  3. **Settle beat (`0.55s` after rest)**: holds briefly so the player can read the final layout, then smoothly returns behind the cue ball (or stays in Top-Down / Orbit if chosen).

### 6.4 Realistic Audio Architecture (`godot/assets/audio/` + `procedural_audio.gd`)
- Uses mastered **real CC0 recorded billiard audio assets** (sliced & normalized `.wav` samples with multi-variant pools) combined with continuous velocity-driven cloth rolling sound:
  - Multiple velocity-mapped real phenolic **ball-ball clack** variants (soft / medium / hard + subtle pitch & low-pass variation for authentic break scatter)
  - Real **cue stick leather-tip strike** variants (soft touch to power break)
  - Real damped **rubber cushion thump** & tight **pocket jaw** variants
  - Real multi-stage **pocket drop / liner rattle** variants
  - Continuous **velvet cloth rolling** loop modulated dynamically by total active ball kinetic speed on the table
  - Subtle `AudioEffectReverb` on the SFX bus (short warm billiard-room early reflections) and stereo panning based on world X position (`[-L/2, +L/2]`) relative to camera!

---

## 7. Decoupled Mode Layer Architecture (v3 — Extensible for Challenges, AI Match & Arcade)

To keep the C++20 physics engine (`core/`), GDExtension bridge (`gdext/`), and reusable 3D table runtime (`main.gd`, `table_builder.gd`, `ball_manager.gd`, `aim_assist.gd`, `procedural_audio.gd`) completely decoupled from game rules and progression:

1. **Zero Core Coupling**: Layers 1 & 2 (`core/`, `gdext/`, `sim_bridge.gd`) have zero awareness of menus, lessons, rules, AI opponents, or progression.
2. **Stateless Physics Event Analyzer (`godot/scripts/rules/shot_evaluator.gd`)**:
   - Pure helper converting C++ `ShotSummary` + `final_state` into structured facts (`first_hit_ball_id`, `pocketed_balls`, `banked_ball_ids`, `jaw_hit_ball_ids`, `combo_hit`, `scratched`, `ball_positions`). Reusable across Challenges, Official CBSA 8-Ball Match rules, AI shot scoring, and Arcade modes.
3. **Polymorphic Capability-Driven `GameMode` (`godot/scripts/rules/game_mode.gd`)**:
   - Declares UI/input capabilities (`get_hud_capabilities()`) so `HudController` and `main.gd` never hardcode mode-specific branches.
   - Implementations:
     - `FreePlayMode`: Existing sandbox (`chinese_8ball` / `practice_cuts` / `sandbox_two_ball`, free ball-in-hand, undo).
     - `ChallengeMode` + `ChallengeCatalog` + `ProgressStore`: 15-stage unlocked curriculum (4 Beginner + 4 Intermediate + 4 Advanced + 3 Legendary Chinese 8-Ball Highlights), Sand-Table 3D opening briefing with floating callouts (`SandTableOverlay`), interactive Coach Demo + Guided Practice markers, multi-shot run-out support, smart physics-based coach diagnostics, and persistent 1–3 star ratings.
     - Future drop-ins: `MatchMode` (CBSA rules + AI opponent) and `ArcadeMode` (combo/streak/time-attack) plug into the exact same `GameMode` interface.

## 8. Phased Roadmap

- **M0 (Done)**: Toolchain check, `ARCHITECTURE.md`, `PHYSICS_SPEC.md`, GDExtension header capture.
- **M1 (Done)**: Pure C++20 physics core (69 tests), Godot 4.7.2 GDExtension, Xingpai-style crafted 3D table & pockets, 20 CC0 real audio samples, 4K HiDPI UI, ergonomic controls & smart broadcast camera, 4K aiming ribbons, automatic 3D cue clearance & elevated physics.
- **M2 (Current Target — Main Menu & 15-Stage Coach Challenge Academy)**:
  - Decoupled capability-driven `GameMode` + `ShotEvaluator` + `ProgressStore`.
  - Live 3D Main Menu (`AppMode.MENU`) choosing between **教学挑战 (15 关全解锁)** and **自由练球**.
  - Sand-table tactical overview briefing with 3D rings + crisp 4K callout labels (`母球`/`目标球`/`障碍球`/`目标袋`/`走位区`).
  - Interactive **教练带打 (Coach Demo → Guided Practice markers)** and **独立实战**, including 3 Legendary Chinese 8-Ball Highlights (swerve around obstacle, two-rail position kill, 2-shot closing run-out).
- **M3 (Official Chinese 8-Ball Match & AI Opponent)**:
  - Full CBSA Chinese 8-ball match mode + C++ lookahead AI opponent built cleanly on `GameMode` + `ShotEvaluator`.
- **M4 (Arcade Modes & Visual/Room Polish)**:
  - Trick-shot / streak arcade modes, rich billiard lounge environment, chalk & impact particle effects.
