#pragma once

#include "billiards/types.hpp"

namespace billiards {

// Returns contact-point velocity of ball bottom relative to slate cloth (XZ plane, y = 0).
Vec3 compute_cloth_slip_velocity(const BallState& ball, double ball_radius) noexcept;

// Classifies a non-pocketed ball's MotionState from its current linear and angular velocity.
MotionState classify_motion_state(const BallState& ball,
                                  const TableSpec& spec,
                                  const PhysicsConfig& cfg) noexcept;

// Advances a single ball by dt under 3-phase cloth friction (Sliding -> Rolling -> Spinning)
// and integrates its 3D orientation quaternion.
void advance_ball_motion(BallState& ball,
                         double dt,
                         const TableSpec& spec,
                         const PhysicsConfig& cfg) noexcept;

}  // namespace billiards
