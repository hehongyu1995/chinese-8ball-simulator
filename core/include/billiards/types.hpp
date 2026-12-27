#pragma once

#include <string>
#include <string_view>
#include <vector>

#include "billiards/math.hpp"

namespace billiards {

enum class MotionState {
    Stationary,
    Spinning,
    Sliding,
    Rolling,
    Pocketed,
};

inline std::string_view motion_state_to_string(MotionState s) noexcept {
    switch (s) {
        case MotionState::Stationary: return "stationary";
        case MotionState::Spinning:   return "spinning";
        case MotionState::Sliding:    return "sliding";
        case MotionState::Rolling:    return "rolling";
        case MotionState::Pocketed:   return "pocketed";
    }
    return "stationary";
}

inline bool parse_motion_state(std::string_view s, MotionState& out) noexcept {
    if (s == "stationary") { out = MotionState::Stationary; return true; }
    if (s == "spinning")   { out = MotionState::Spinning;   return true; }
    if (s == "sliding")    { out = MotionState::Sliding;    return true; }
    if (s == "rolling")    { out = MotionState::Rolling;    return true; }
    if (s == "pocketed")   { out = MotionState::Pocketed;   return true; }
    return false;
}

enum class ShotEventType {
    CueStrike,
    BallBall,
    BallCushion,
    BallJaw,
    BallPocketed,
    StateChange,
    AllRest,
};

inline std::string_view shot_event_type_to_string(ShotEventType t) noexcept {
    switch (t) {
        case ShotEventType::CueStrike:    return "cue_strike";
        case ShotEventType::BallBall:     return "ball_ball";
        case ShotEventType::BallCushion:  return "ball_cushion";
        case ShotEventType::BallJaw:      return "ball_jaw";
        case ShotEventType::BallPocketed: return "ball_pocketed";
        case ShotEventType::StateChange:  return "state_change";
        case ShotEventType::AllRest:      return "all_rest";
    }
    return "all_rest";
}

struct TableSpec {
    double length = 2.540;             // Playing length (X), cushion nose to nose
    double width = 1.270;              // Playing width (Z), cushion nose to nose
    double ball_radius = 0.028575;     // 2.25 in diameter / 2
    double ball_mass = 0.170;          // Phenolic ball mass (kg)
    double cushion_height = 0.03629;   // Nose height above slate (0.635 * D)
    double corner_opening = 0.085;     // Min jaw gap at corner pocket (m)
    double side_opening = 0.087;       // Min jaw gap at side pocket (m)
    double corner_jaw_radius = 0.045;  // Rounded snooker-style corner jaw radius (m)
    double side_jaw_radius = 0.040;    // Rounded snooker-style side jaw radius (m)
    double corner_drop_offset = 0.030; // Corner pocket drop circle center offset past rail corner
    double corner_drop_radius = 0.054; // Corner pocket drop circle radius
    double side_drop_offset = 0.082;   // Side pocket drop circle center offset past long rail
    double side_drop_radius = 0.048;   // Side pocket drop circle radius
    double head_spot_x = -0.635;       // Baulk line (-L/4)
    double foot_spot_x = 0.635;        // Rack apex spot (+L/4)

    constexpr double ball_diameter() const noexcept { return 2.0 * ball_radius; }
    constexpr double ball_inertia() const noexcept {
        return 0.4 * ball_mass * ball_radius * ball_radius;
    }
    constexpr double half_length() const noexcept { return 0.5 * length; }
    constexpr double half_width() const noexcept { return 0.5 * width; }
};

struct PhysicsConfig {
    double g = 9.81;             // Gravity (m/s^2)
    double mu_s = 0.20;          // Cloth sliding friction
    double mu_r = 0.015;         // Cloth rolling resistance
    double mu_sp = 0.044;        // Cloth vertical spin decay friction
    double e_bb = 0.93;          // Ball-ball restitution
    double mu_bb = 0.06;         // Ball-ball friction (CIT/SIT throw)
    double e_c = 0.78;           // Cushion base normal restitution
    double mu_c = 0.20;          // Cushion tangential friction (English rebound)
    double cue_mass = 0.54;      // Effective cue mass (~19 oz)
    double e_tip = 0.72;         // Leather tip restitution
    double k_squirt = 0.065;     // Squirt deflection constant
    double mu_nap = 0.0;         // Optional directional cloth nap bias (0 = isotropic)
    double dt_sub = 0.0005;      // 2000 Hz base physics substep
    double sample_rate = 120.0;  // Trajectory capture rate (Hz)
    double max_time = 30.0;      // Safety cap (s)

    // Motion classification thresholds.
    double eps_slide = 1e-4;
    double eps_vel = 1e-4;
    double eps_spin = 1e-3;
    double max_tip_offset = 0.80;
    double pocket_rest_y = -0.08;

    // Cue shaft taper radii (matches cue_visual.gd defaults: 12.6 mm tip, 32.4 mm butt).
    double cue_tip_radius = 0.0063;
    double cue_butt_radius = 0.0162;

    // Optional continuous grip-decay miscue model (default false for bit-identical legacy physics).
    bool enable_miscue = false;
};

struct BallState {
    int id = 0;
    Vec3 pos{};
    Vec3 vel{};
    Vec3 omega{};
    Quat quat = Quat::identity();
    MotionState state = MotionState::Stationary;
};

struct ShotInput {
    int cue_ball_id = 0;
    double aim_yaw = 0.0;        // rad, 0 = +X, +pi/2 = +Z
    double speed = 3.0;          // m/s
    double tip_x = 0.0;          // normalized [-0.80, +0.80] (+ = right English)
    double tip_y = 0.0;          // normalized [-0.80, +0.80] (+ = topspin/follow)
    double elevation_deg = 0.0;  // degrees [0, 72]
};

struct ShotEvent {
    double time = 0.0;
    ShotEventType type = ShotEventType::AllRest;
    int ball_a = -1;
    int ball_b = -1;
    int pocket_index = -1;
    Vec3 pos{};
    double impulse = 0.0;
    MotionState from_state = MotionState::Stationary;
    MotionState to_state = MotionState::Stationary;
    bool miscued = false;
    double grip_factor = 1.0;
};

struct FrameSample {
    double time = 0.0;
    std::vector<BallState> balls;
};

struct TableState {
    std::vector<BallState> balls;
};

struct ShotRecord {
    double duration = 0.0;
    std::vector<FrameSample> samples;
    std::vector<ShotEvent> events;
    TableState final_state;

    FrameSample sample_at(double t) const;
};

struct PreviewPocketEvent {
    int ball_id = -1;
    int pocket_index = -1;
    double time = 0.0;
};

struct PreviewResult {
    std::vector<Vec3> cue_points;
    int first_contact_ball_id = -1;
    double first_contact_time = -1.0;
    Vec3 ghost_ball_pos{};
    Vec3 tangent_dir{};
    std::vector<Vec3> object_points;
    bool will_pocket_object = false;
    bool will_scratch = false;
    std::vector<PreviewPocketEvent> pocketed_balls;
};

}  // namespace billiards
