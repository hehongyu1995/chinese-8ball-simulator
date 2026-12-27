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
┌────────────────────────────────────────────────────────────────────────┐
│ Layer 4: Presentation, Input, Audio, Haptics & Isolated VR             │
│   Desktop / Mobile (godot/scripts/presentation, godot/shaders/)        │
│   - TableBuilder, BallManager (16-ball contact AO), CueVisual          │
│   - CameraRig (Aim / Top-Down / Orbit / Smart Broadcast follow)        │
│   - InputRouter (DESKTOP / MOBILE mutex), MobileControls, HudController│
│   - HapticsManager (Android linear motor), GraphicsManager             │
│   - CoachAvatarController (42K tris, 23 bones, 12 anims w/ IK turns)   │
│   - VfxManager & ShotCalloutHud (Hot-Hand fireball / blue plasma)      │
│   - MusicManager (7 D-minor Lyria 4 tracks, 4-tier adaptive director)  │
│   - VoiceManager (89 OGGs, 2-stage FIFO queue) & ProceduralAudio       │
│   - MenuController, LanLobbyModal, SettingsMenu, GlossaryModal         │
│   LAN Networking (godot/scripts/net/)                                  │
│   - LanProtocol (4B length-prefixed JSON), LanDiscovery (UDP+Multicast)│
│   - LanSession (TCP authoritative sync, 15Hz watch, heartbeat RTT)     │
│   Experimental Quest 2 VR (godot/scripts/vr/, feature: quest_vr)       │
│   - VrSessionManager, VrCueController, VrWorldUi, VrHandTracker        │
├────────────────────────────────────────────────────────────────────────┤
│ Layer 3: Rules & Training (godot/scripts/rules, scripts/training)      │
│   - GameMode interface: FreePlayMode, ChallengeMode (15 stages),       │
│     MatchMode (CBSA PVE & LAN PVP rules w/ authoritative snapshots)    │
│   - AiPlayer (Easy / Medium / Hard search via C++ SimBridge preview)   │
│   - ShotEvaluator (stateless ShotSummary analyzer)                     │
│   - ShotCalloutClassifier (9 pot modes + scratch), BilliardGlossary    │
│   - ChallengeCatalog, ProgressStore                                    │
│   - AimAssist, SandTableOverlay, ShotHistory, ReplayController         │
├────────────────────────────────────────────────────────────────────────┤
│ Layer 2: Native Bridge & Core Services (gdext/, godot/scripts/core/)   │
│   - Thin C++ GDExtension over Godot 4.7.2 `gdextension_interface.h`    │
│   - android_crash_logger.hpp (Android native signal crash logger)      │
│   - SimBridge, GraphicsSettings, CrashDiag, UiFont (NotoSansSC OFL)    │
├────────────────────────────────────────────────────────────────────────┤
│ Layer 1: Pure C++20 Billiards Physics Core (core/)                     │
│   - Double-precision math, Chinese 8-ball table geometry               │
│   - Cue impact (squirt, spin, elevation), 3-phase cloth motion         │
│   - Ball-ball collision (restitution + CIT/SIT throw)                  │
│   - Ball-cushion & rounded jaw collision (3D cushion height + spin)    │
│   - Sub-stepped CCD simulator + trajectory sampler + unit test suite   │
└────────────────────────────────────────────────────────────────────────┘
```

---

## 3. Repository Structure

```text
.
├── Makefile
├── AGENTS.md
├── README.md
├── docs/
│   ├── ARCHITECTURE.md
│   └── PHYSICS_SPEC.md
├── tools/
│   ├── bake_textures.mm               # CoreGraphics 30x 1024x512 PBR textures
│   ├── bake_android_icon.mm           # CoreGraphics Android launcher icon
│   ├── bake_coach_billiard_anims.py   # Blender 5.x: bakes 5 billiard anims (12 total) onto coach_avatar.glb
│   ├── build_android_apk.sh           # Builds arm64 .so & exports Android APK
│   ├── generate_voices.py             # Coach, contextual pot, PVE & LAN PVP voice generator (Ark Seed Audio)
│   ├── generate_callout_voices.py     # 13 announcer callout voices (Ark Seed Audio)
│   ├── generate_lounge_bgm.py         # 4 lounge D-minor tracks (Lyria 4)
│   └── generate_dynamic_bgm.py        # 3 adaptive hot D-minor loops (Lyria 4)
├── core/
│   ├── include/billiards/
│   │   ├── math.hpp                   # Vec2, Vec3, Quat (double precision)
│   │   ├── types.hpp                  # TableSpec, PhysicsConfig, BallState, ShotInput, ShotEvent, ShotRecord
│   │   ├── table_geometry.hpp         # Exact 9ft Chinese 8-ball segments, jaw arcs, pockets, spots
│   │   ├── cue_impact.hpp             # Tip offset, elevation, squirt, linear/angular impulse
│   │   ├── motion.hpp                 # Sliding / rolling / spinning / pocketed cloth motion
│   │   ├── collision.hpp              # Ball-ball (CIT/SIT) and ball-cushion/jaw (3D spin rebound)
│   │   ├── simulator.hpp              # Sub-stepped CCD solver, ShotRecord sampling, fast preview
│   │   └── json_codec.hpp             # Zero-dependency JSON serializer/deserializer
│   ├── src/
│   │   ├── table_geometry.cpp
│   │   ├── cue_impact.cpp
│   │   ├── motion.cpp
│   │   ├── collision.cpp
│   │   ├── simulator.cpp
│   │   └── json_codec.cpp
│   └── tests/
│       └── test_physics.cpp           # Automated physics & geometry verification suite
├── gdext/
│   ├── include/
│   │   └── gdextension_interface.h    # Dumped from local Godot 4.7.2
│   └── src/
│       ├── android_crash_logger.hpp   # Native Android signal crash logger
│       └── billiards_gdext.cpp        # Thin GDExtension wrapper registering `BilliardsEngine`
└── godot/
    ├── project.godot
    ├── export_presets.cfg             # [preset.0] Android phone (1.2.1) | [preset.1] Android Quest VR (1.0.0-vr)
    ├── openxr_action_map.tres         # Quest 2 OpenXR action bindings (isolated)
    ├── assets/                        # Audio (89 voice + 7 music OGGs), NotoSansSC font, 3D coach, PBR textures
    ├── bin/
    │   ├── billiards.gdextension
    │   ├── libbilliards_gdext.macos.arm64.dylib
    │   └── libbilliards_gdext.android.arm64.so
    ├── scenes/
    │   └── main.tscn
    ├── shaders/
    │   ├── aim_ribbon.gdshader
    │   ├── ball_pbr.gdshader          # Includes Hot-Hand fireball / blue plasma states
    │   ├── cloth.gdshader
    │   ├── ghost_ball.gdshader
    │   ├── pocket_net.gdshader
    │   └── target_zone.gdshader
    ├── tests/
    │   └── smoke_test.gd              # 25 automated end-to-end smoke test sections
    └── scripts/
        ├── core/
        │   ├── sim_bridge.gd          # Typed GDScript facade over BilliardsEngine
        │   ├── graphics_settings.gd   # Quality presets + non-quality audio/haptics prefs
        │   ├── crash_diag.gd          # Cross-platform crash diagnostics & log persistence
        │   └── ui_font.gd             # Built-in SIL OFL NotoSansSC-Medium.otf loader (Zero-Tofu)
        ├── net/
        │   ├── lan_protocol.gd        # 4B big-endian JSON framing, IPv4/broadcast utils, room rule labels
        │   ├── lan_discovery.gd       # UDP LAN room advertising/browsing + Android WifiManager.MulticastLock
        │   └── lan_session.gd         # TCP 1v1 Host/Guest session, heartbeat RTT, 15Hz sync, authoritative shots
        ├── rules/
        │   ├── game_mode.gd           # Base capability-driven mode interface
        │   ├── free_play_mode.gd      # Free-play & rack presets
        │   ├── challenge_catalog.gd   # 15-stage curriculum definitions
        │   ├── challenge_mode.gd      # Challenge Academy controller
        │   ├── match_mode.gd          # Full CBSA Chinese 8-Ball PVE & LAN PVP rules + authoritative snapshots
        │   ├── ai_player.gd           # 3-tier AI opponent (Easy / Medium / Hard)
        │   ├── shot_evaluator.gd      # Stateless physics event analyzer
        │   ├── shot_callout_classifier.gd # Horizon-style pot classification (9 modes + scratch)
        │   ├── billiard_glossary.gd   # 21-term Chinese 8-Ball jargon & physics glossary
        │   └── progress_store.gd      # Persistent challenge star ratings & stats
        ├── training/
        │   ├── shot_history.gd        # Pre-shot stack for instant undo/reset
        │   ├── replay_controller.gd   # Playback clock, slow-mo speed, replay
        │   ├── aim_assist.gd          # 3D ImmediateMesh overlay (aim, ghost ball, tangent, preview)
        │   └── sand_table_overlay.gd  # 3D tactical overview rings & callout markers
        ├── presentation/
        │   ├── main.gd                # Root orchestrator connecting input, sim, replay, modes, visuals
        │   ├── table_builder.gd       # Procedural 3D table matching C++ geometry JSON
        │   ├── ball_manager.gd        # 16 3D ball meshes + PBR textures + contact AO
        │   ├── cue_visual.gd          # 3D cue stick positioned by aim, elevation, tip offset, charge
        │   ├── camera_rig.gd          # Aim / Top-Down / Orbit / smart broadcast camera
        │   ├── input_router.gd        # Mutual-exclusive DESKTOP / MOBILE input abstraction
        │   ├── mobile_controls.gd     # Touch aiming, vernier wheel, pull-back gauge, ball-in-hand drag
        │   ├── haptics_manager.gd     # Android linear motor haptics (vernier, impulses, bow tension, roll)
        │   ├── hud_controller.gd      # Desktop HUD, strike pad, power meter, telemetry
        │   ├── menu_controller.gd     # 4-card Main menu, stage roadmap & PVE/PVP result modals
        │   ├── lan_lobby_modal.gd     # LAN PVP room creation, UDP browser, IP direct join & rule lock UI
        │   ├── settings_menu.gd       # Graphics, audio, dynamic OST & haptics settings
        │   ├── glossary_modal.gd      # In-game glossary browser
        │   ├── crash_report_modal.gd  # Diagnostic report viewer
        │   ├── graphics_manager.gd    # Runtime quality, shadows & ReflectionProbe management
        │   ├── coach_avatar_controller.gd # 3D coach avatar (42K tris, 23 bones, 12 anims w/ IK)
        │   ├── vfx_manager.gd         # CPUParticles3D-only chalk, flame tongue & pocket VFX
        │   ├── shot_callout_hud.gd    # Streak ribbons & Horizon-style shot callouts
        │   ├── procedural_audio.gd    # Real CC0 SFX pools, cloth roll loop & 4 baked stingers
        │   ├── voice_manager.gd       # 89 OGG voice clips with strict 2-stage FIFO queue
        │   └── music_manager.gd       # 7 D-minor Lyria 4 tracks & 4-tier adaptive director
        └── vr/                        # Strictly isolated experimental Quest 2 OpenXR layer
            ├── vr_session_manager.gd  # 90Hz OpenXR lifecycle, foveation, comfort snap
            ├── vr_cue_controller.gd   # Touch controller cue aiming, pullback & thumbstick yaw
            ├── vr_world_ui.gd         # 1152x384 2Hz scoreboard, auto-flipping Quick Bar, floating menu
            └── vr_hand_tracker.gd     # Optional OpenXR bare-hand MultiMesh renderer (disabled by default)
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

### 6.4 Realistic Audio, Voiceover & Adaptive Dynamic OST
- **Mastered CC0 SFX (`procedural_audio.gd`)**:
  - Multi-variant velocity-mapped real phenolic ball-ball clacks, leather-tip cue strikes, damped rubber cushion thumps, tight pocket jaw impacts, and multi-stage pocket drops/rattles.
  - Continuous velocity-driven velvet cloth rolling loop (with Godot 4.7 Android safety guard: looping `AudioStreamWAV` sets `loop_end = frames - 2` to prevent Scudo guard-page SIGSEGV).
  - Subtle `AudioEffectReverb` on the SFX bus, stereo panning from world X position, collision audio throttling, and 4 baked ignition/extinguish stingers for the Hot-Hand state.
- **Voiceover (`voice_manager.gd` — 89 Chinese OGG Clips)**:
  - Breakdown: **40** original coach lines + **14** single-source-of-truth contextual pot reactions (`clean` / `jaw_kiss` / `jaw_rattle` / `bank` / `combo` / `break` / `hot`) + **13** Seed Audio announcer callouts + **12** PVE match lines + **10** LAN PVP turn/ball-in-hand/start/result lines.
  - Strict two-stage FIFO queue: announcer callout completes (`0.16s` gap) before coach follow-up speaks; never truncates or overlaps. Triggers `-7.5 dB` music ducking while active.
- **Adaptive Original Soundtrack (`music_manager.gd` — 7 D-Minor `Lyria 4` Tracks)**:
  - **4 slow lounge tracks** (`82–98 BPM`, `loop=false`, `-16.8 LUFS`, crossfaded rotation).
  - **3 adaptive hot loops** (`112 / 120 / 130 BPM`, `loop=true`, `-16.0 / -15.6 / -15.0 LUFS`) driven by a 4-tier state director tied to shot streak / Hot-Hand tiers.
  - Controlled by the independent `dynamic_hot_music` preference in `GraphicsSettings` (does not alter graphics `preset`).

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

### 7.1 PVE AI MatchMode & 3D Coach IK (`MatchMode`, `AiPlayer`, `CoachAvatarController`)
- `MatchMode` implements standard CBSA Chinese 8-Ball rules (break validity, open table → solids `1–7` / stripes `9–15`, fouls & ball-in-hand, black 8-ball endgame) strictly inside Layer 3.
- `AiPlayer` provides 3 difficulty tiers (`easy`, `medium`, `hard`) searching candidate shots through C++ `SimBridge` preview calls.
- `CoachAvatarController` drives a 42K-tri, 23-bone 3D avatar with **12 animations** (7 base + 5 billiard animations baked by `tools/bake_coach_billiard_anims.py`), sightline avoidance, and IK-aligned opponent turns.

### 7.2 Mobile Input Routing & Android Linear Haptics (`InputRouter`, `MobileControls`, `HapticsManager`)
- `InputRouter` strictly separates `DESKTOP` and `MOBILE` interaction pipelines so mobile controls never interfere with PC keyboard/mouse bindings or 4K `ui_scale`.
- `MobileControls` handles safe-area layout, drag rough-aim, vernier fine-aim wheel, pull-back power gauge with horizontal cancel zone, tip-spin/elevation popups, and live ball-in-hand drag preview with off-screen rail clamping.
- `HapticsManager` targets Android linear motors (`permissions/vibrate=true` in `[preset.0]`), synthesizing vernier gear ticks, 4-tier collision impulses, pull-bow tension ticks/hold, rolling yield feedback, and LAN PVP dual-pulse turn-notify wakeups (`play_turn_notify`), governed by non-quality settings `haptics_strength` and `haptics_roll_enabled`.

### 7.3 LAN PVP Cross-Platform Multiplayer (`godot/scripts/net/`, `LanLobbyModal`, `MatchMode`)
- **Discovery & Transport**:
  - `LanProtocol`: 4-byte big-endian length-prefixed UTF-8 JSON framing (`MAX_FRAME_BYTES = 256 KiB`), IPv4 private-LAN/subnet broadcast discovery, endpoint parser (`IP` or `IP:port`), and Zero-Emoji nickname sanitization.
  - `LanDiscovery`: `PacketPeerUDP` room advertising (`19847`) and live browsing with `3.8s` TTL and native Android `WifiManager.MulticastLock` guard via Godot 4.7 `AndroidRuntime` + `JavaClassWrapper` (zero Gradle plugins required). Manual IP direct join remains available when routers block broadcast.
  - `LanSession`: `TCPServer` + `StreamPeerTCP` (`set_no_delay(true)`) 1v1 session with 8-port fallback (`19848..19855`), protocol/capacity rejection (`房间已满`), `1.5s` ping/pong RTT telemetry, `8.0s` timeout detection, and graceful rematch voting.
- **Deterministic Playback + Host Authoritative Reconciliation**:
  - Active turn player streams throttled `15 Hz` aiming, tip offset, elevation, pull-back power, and live ball-in-hand drag previews to the spectating peer (`PlayPhase.REMOTE_WAIT`).
  - On strike, Host evaluates the shot in ~2ms via C++ `SimBridge` + an isolated `MatchMode` clone and emits a single `shot_commit` packet carrying `shot_input`, authoritative `final_state`, `turn_result`, and `match_state`. Both peers render the full 60 FPS deterministic shot locally and reconcile identically at rest, eliminating cross-device drift.
- **Lobby Fair-Play Rule Locking**:
  - Host configures `starter_policy`, `aim_assist_level` (`0..3`), and `allow_top_down` (`bool`) before match start; rules are advertised in UDP room cards and synced to the guest lobby.
  - Once in match, both rules are strictly locked via `MatchMode.get_hud_capabilities()` (`allow_aim_assist_cycle = false`, `allow_top_down = pvp_allow_top_down`, `allow_replay = false`). Disabling top-down blocks `TOP_DOWN` camera/post-shot modes and switches mandatory ball-in-hand placement to 3D `ORBIT` view; single-player preferences are restored automatically on match exit.
- **Turn Wakeup UX**: Turn handoff to the local player plays one of the new `pvp_your_turn_*` / `pvp_your_turn_bih` voice lines alongside a turn banner and `HapticsManager.play_turn_notify()`. Android `[preset.0]` enables `INTERNET`, `ACCESS_NETWORK_STATE`, `ACCESS_WIFI_STATE`, `CHANGE_WIFI_MULTICAST_STATE`, and `VIBRATE`.

### 7.4 Isolated Experimental Meta Quest 2 VR Layer (`godot/scripts/vr/`)
- **Feature-Gate Isolation**: Entire VR subsystem lives under `godot/scripts/vr/` plus `godot/openxr_action_map.tres`, gated by `xr/openxr/enabled.quest_vr=true` in `godot/project.godot` so Desktop macOS and Android Phone builds remain 100% unaffected.
- **Export Preset (`[preset.1]` `"Android Quest VR"`)**: Package `com.chinese8ball.simulator.vr` (`versionCode=1`, `versionName="1.0.0-vr"`, `custom_features="quest_vr"`), Gradle build using Godot 4.7 native Khronos OpenXR 1.1 Loader (`GodotVR/godot_openxr_vendors` `5.2.1-stable`). Output APK: `dist/Chinese8Ball-QuestVR-arm64.apk`.
- **Verified Hardware Target**: Physical **Meta Quest 2** (Horizon OS v74, Android 12, Adreno 650) at **90 Hz**, `1.0x` native stereo resolution, `MSAA 4x`, and gentle Low Dynamic FFR (`foveation_level=1`, `foveation_dynamic=true`, `foveation_with_subsampled_images=false`).
- **Components & UX**:
  - `VrSessionManager`: 90Hz OpenXR lifecycle, foveation config, zero-nausea static-world comfort alignment, and discrete A/X Comfort Snap.
  - `VrCueController`: Single Right / Single Left / Dual Touch controller support with thumbstick aiming, pullback shooting, and comfort yaw.
  - `VrWorldUi`: Crisp `1152×384` spatial scoreboard (2Hz throttled), auto-flipping Quick Bar, and 3D Floating Menu.
  - `VrHandTracker`: MultiMesh bare-hand skeleton renderer scaffold (currently disabled via `hand_tracking=false`).
- **Repository Hygiene (2-Step Restore)**: `godot/android/` and `godot/addons/godotopenxrvendors/` are excluded in `.gitignore` to keep the repository lean. To build the Quest VR preset on a fresh checkout:
  1. Extract Godot **4.7.2-stable** `android_source.zip` into `godot/android/build/`.
  2. Install **`GodotVR/godot_openxr_vendors` `5.2.1-stable`** into `godot/addons/godotopenxrvendors/`.

### 7.5 Typography, Diagnostics, Mobile Performance & Test Gate
- **Zero-Tofu Typography (`UiFont`)**: All UI loads bundled SIL OFL `res://assets/fonts/NotoSansSC-Medium.otf`; Emoji are forbidden in UI strings.
- **Diagnostics**: `CrashDiag` + `CrashReportModal` paired with native signal crash logging in `gdext/src/android_crash_logger.hpp`.
- **Vulkan Mobile 60 FPS Guardrails**: 100% `CPUParticles3D` (zero `GPUParticles3D`), static table shadow culling, ETC2/BPTC texture compression, packed 16-ball contact AO, and clamped `TableReflectionProbe` (`box_projection=false`, `AMBIENT_DISABLED`, `intensity <= 0.50`) to eliminate green cloth bleed.
- **Automated Regression Gate**: `godot/tests/smoke_test.gd` runs **25 sections** end-to-end (including Section 22 PVE/AI/Coach IK, Section 23 Android Linear Haptics, Section 24 Quest 2 VR Crisp 90Hz & Zero-Nausea Comfort, and Section 25 LAN PVP Protocol/Discovery/Session/Dual-Main Loopback & Hardcore Rule Locking) and must finish with `0 failure(s)`.

## 8. Phased Roadmap

- **M0–M1 (Done · `v1.0-pc-complete`, `b2ff348`)**: Pure C++20 physics core, Godot 4.7.2 GDExtension, procedural Xingpai-style 3D table, 30 baked PBR textures, 20 CC0 audio samples, 15-stage Coach Challenge Academy, 4K HiDPI UI, smart broadcast camera, and PC polish.
- **M2 (Done · `v1.0.1 – v1.0.11`)**: Android `arm64-v8a` port (`InputRouter` + `MobileControls`), `CrashDiag` + native signal logger & WAV `loop_end` fix, Vulkan Mobile 60 FPS optimization, 3D Coach Avatar & `TableReflectionProbe` fix, built-in `NotoSansSC` Zero-Tofu font + 21-term `BilliardGlossary`, Horizon-style `ShotCalloutHud` + Hot-Hand fireball/blue plasma shaders, 7-track D-minor `Lyria 4` adaptive OST + 4 stingers, and 14 contextual coach pot lines.
- **M3 (Done · `v1.1.0 – v1.1.3`)**: Full CBSA **PVE AI MatchMode** (`MatchMode`, 3-tier `AiPlayer`, 12 PVE lines, 12-anim IK Coach turns), **Android Linear Haptics** (`HapticsManager`), and polished mobile Ball-in-Hand drag/clamping.
- **M4 (Experimental Done · `1.0.0-vr`, shelved)**: Isolated Meta Quest 2 OpenXR 90Hz VR port (`godot/scripts/vr/`), verified on hardware. Latest VR APK: `dist/Chinese8Ball-QuestVR-arm64.apk`.
- **M5 (Done · `v1.2.0 – v1.2.1`)**: Cross-platform **LAN PVP Multiplayer** (`LanProtocol`, `LanDiscovery` w/ Android `MulticastLock`, `LanSession` Host-authoritative sync, `LanLobbyModal`, 10 PVP turn/BIH/result voice clips, linear haptic turn wakeup, and locked room rules for aim-assist & top-down camera). Latest phone APK: `dist/Chinese8Ball-arm64-1.2.1.apk` (`versionCode=18`, `73.4 MiB`).
- **Next**: LAN PVP match formats (best-of-3/5, optional shot clock, quick taunts/emotes), 3D coach face/hot-hand reaction refinement, and Arcade streak/time-attack modes.
