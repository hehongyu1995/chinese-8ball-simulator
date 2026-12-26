#pragma once

#include "billiards/types.hpp"

namespace billiards {

// Resolves a ball-ball collision with normal restitution and 3D tangential friction
// (CIT & SIT throw + gear-effect spin transfer).
// Returns normal impulse magnitude J_n (0 if balls are separating).
double resolve_ball_ball_collision(BallState& a,
                                   BallState& b,
                                   const TableSpec& spec,
                                   const PhysicsConfig& cfg) noexcept;

// Resolves a ball collision against a cushion or rounded jaw circle with inward XZ unit normal n.
// Incorporates 3D cushion nose height h_c, speed-attenuated restitution, and tangential spin friction.
// Returns normal impulse magnitude J_n (0 if ball is separating).
double resolve_ball_cushion_collision(BallState& ball,
                                      const Vec2& inward_normal_xz,
                                      const TableSpec& spec,
                                      const PhysicsConfig& cfg) noexcept;

}  // namespace billiards
