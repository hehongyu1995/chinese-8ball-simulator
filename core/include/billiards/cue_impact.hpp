#pragma once

#include <string_view>

#include "billiards/table_geometry.hpp"
#include "billiards/types.hpp"

namespace billiards {

struct CueTipResolution {
    double requested_tip_x = 0.0;
    double requested_tip_y = 0.0;
    double executed_tip_x = 0.0;
    double executed_tip_y = 0.0;
    double contact_tip_x = 0.0;
    double contact_tip_y = 0.0;
    double requested_norm = 0.0;
    bool exceeded_limit = false;
    double excess_ratio = 0.0;
    bool miscued = false;
    double grip_factor = 1.0;
};

struct CueStrikeResult {
    double impulse = 0.0;
    double squirt_angle_rad = 0.0;
    Vec3 linear_vel{};
    Vec3 angular_vel{};
    double clamped_tip_x = 0.0;
    double clamped_tip_y = 0.0;
    double clamped_elevation_deg = 0.0;
    bool miscued = false;
    double grip_factor = 1.0;
    double requested_tip_norm = 0.0;
};

enum class CueBlockerType {
    None,
    Rail,
    Ball,
};

inline std::string_view cue_blocker_type_to_string(CueBlockerType t) noexcept {
    switch (t) {
        case CueBlockerType::None: return "none";
        case CueBlockerType::Rail: return "rail";
        case CueBlockerType::Ball: return "ball";
    }
    return "none";
}

struct CueClearanceResult {
    double min_elevation_deg = 0.0;
    CueBlockerType blocker_type = CueBlockerType::None;
    int blocker_ball_id = -1;
    double blocker_dist = 0.0;
};

// Resolves raw requested cue tip coordinates into safely clamped contact coordinates while
// preserving uncut exceedance metadata for unified strike, clearance, and miscue modeling.
CueTipResolution resolve_cue_tip_contact(const PhysicsConfig& cfg,
                                         const ShotInput& input) noexcept;

// Returns the table rail/cushion/leather-casting obstacle height above slate at XZ (0 = open).
double table_obstacle_height_at(const TableGeometry& geom, Vec2 xz);

// Computes exact cue-ball initial linear & angular velocity per PHYSICS_SPEC.md section 4.1.
CueStrikeResult compute_cue_strike(const TableSpec& spec,
                                   const PhysicsConfig& cfg,
                                   const ShotInput& input);

// Applies the computed cue strike to the target ball in place and returns strike metadata.
CueStrikeResult apply_cue_strike(BallState& cue_ball,
                                 const TableSpec& spec,
                                 const PhysicsConfig& cfg,
                                 const ShotInput& input);

// Computes minimum cue elevation required to clear cushions, rails, pocket castings, and other balls.
CueClearanceResult compute_cue_clearance(const TableGeometry& geom,
                                         const TableState& state,
                                         const PhysicsConfig& cfg,
                                         const ShotInput& input);

}  // namespace billiards
