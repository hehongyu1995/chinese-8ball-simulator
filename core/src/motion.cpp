#include "billiards/motion.hpp"

#include <algorithm>
#include <cmath>

namespace billiards {

namespace {

void decay_vertical_spin(double& omega_y, double dt, double r, const PhysicsConfig& cfg) noexcept {
    if (omega_y == 0.0 || dt <= 0.0) return;
    const double decel = (2.5 * cfg.mu_sp * cfg.g) / r;
    const double delta = decel * dt;
    if (std::abs(omega_y) <= delta) {
        omega_y = 0.0;
    } else {
        omega_y -= (omega_y > 0.0 ? delta : -delta);
    }
}

inline void normalize_quat_fast(Quat& q) noexcept {
    const double q_sq = q.length_sq();
    if (q_sq <= 1e-30) {
        q = Quat::identity();
    } else if (std::abs(q_sq - 1.0) <= 1e-12) {
        // First-order Newton-Raphson rsqrt is exact to < 1e-24 when |q_sq - 1| <= 1e-12.
        const double inv = 0.5 * (3.0 - q_sq);
        q = {q.x * inv, q.y * inv, q.z * inv, q.w * inv};
    } else {
        const double inv = 1.0 / std::sqrt(q_sq);
        q = {q.x * inv, q.y * inv, q.z * inv, q.w * inv};
    }
}

void integrate_orientation_with_mag(BallState& ball, double w_mag, double dt) noexcept {
    if (w_mag <= 1e-12 || dt <= 0.0) return;
    const double angle = w_mag * dt;
    if (angle <= 1e-15) return;
    const double half = 0.5 * angle;
    const double s = std::sin(half) / w_mag;
    const Quat dq{ball.omega.x * s, ball.omega.y * s, ball.omega.z * s, std::cos(half)};
    Quat q = dq * ball.quat;
    normalize_quat_fast(q);
    ball.quat = q;
}

void integrate_orientation(BallState& ball, double dt) noexcept {
    const double w_sq = ball.omega.length_sq();
    if (w_sq <= 1e-24 || dt <= 0.0) return;
    integrate_orientation_with_mag(ball, std::sqrt(w_sq), dt);
}

// Advances pure rolling phase and returns the new horizontal speed (>= 0) so the caller can
// integrate orientation without a redundant sqrt when omega.y == 0.
double advance_rolling(BallState& ball,
                       double dt,
                       const TableSpec& spec,
                       const PhysicsConfig& cfg) noexcept {
    if (dt <= 0.0) return ball.vel.xz_length();
    const double r = spec.ball_radius;
    const double v_sq = ball.vel.xz_length_sq();
    if (v_sq <= cfg.eps_vel * cfg.eps_vel) {
        ball.vel = {0.0, 0.0, 0.0};
        ball.omega.x = 0.0;
        ball.omega.z = 0.0;
        decay_vertical_spin(ball.omega.y, dt, r, cfg);
        return 0.0;
    }

    const double v_mag = std::sqrt(v_sq);
    const double vx_hat = ball.vel.x / v_mag;
    const double vz_hat = ball.vel.z / v_mag;

    // Optional directional cloth nap hook (mu_nap == 0 -> isotropic rolling resistance).
    double mu_eff = cfg.mu_r;
    if (cfg.mu_nap != 0.0) {
        mu_eff = std::max(0.001, cfg.mu_r - cfg.mu_nap * vx_hat);
    }

    const double decel = mu_eff * cfg.g;
    const double dv = decel * dt;
    double new_v_mag = 0.0;
    if (dv >= v_mag) {
        const double t_stop = (decel > 0.0) ? (v_mag / decel) : 0.0;
        ball.pos.x += ball.vel.x * t_stop * 0.5;
        ball.pos.z += ball.vel.z * t_stop * 0.5;
        ball.vel = {0.0, 0.0, 0.0};
        ball.omega.x = 0.0;
        ball.omega.z = 0.0;
    } else {
        const double ax = -decel * vx_hat;
        const double az = -decel * vz_hat;
        ball.pos.x += ball.vel.x * dt + 0.5 * ax * dt * dt;
        ball.pos.z += ball.vel.z * dt + 0.5 * az * dt * dt;
        ball.vel.x += ax * dt;
        ball.vel.z += az * dt;
        ball.vel.y = 0.0;
        // Enforce exact pure-roll constraint.
        ball.omega.z = -ball.vel.x / r;
        ball.omega.x = ball.vel.z / r;
        new_v_mag = v_mag - dv;
    }

    decay_vertical_spin(ball.omega.y, dt, r, cfg);
    return new_v_mag;
}

}  // namespace

Vec3 compute_cloth_slip_velocity(const BallState& ball, double ball_radius) noexcept {
    return {
        ball.vel.x + ball_radius * ball.omega.z,
        0.0,
        ball.vel.z - ball_radius * ball.omega.x,
    };
}

MotionState classify_motion_state(const BallState& ball,
                                  const TableSpec& spec,
                                  const PhysicsConfig& cfg) noexcept {
    if (ball.state == MotionState::Pocketed) return MotionState::Pocketed;
    const double vcx = ball.vel.x + spec.ball_radius * ball.omega.z;
    const double vcz = ball.vel.z - spec.ball_radius * ball.omega.x;
    if (vcx * vcx + vcz * vcz > cfg.eps_slide * cfg.eps_slide) return MotionState::Sliding;
    if (ball.vel.xz_length_sq() > cfg.eps_vel * cfg.eps_vel) return MotionState::Rolling;
    if (std::abs(ball.omega.y) > cfg.eps_spin) return MotionState::Spinning;
    return MotionState::Stationary;
}

void advance_ball_motion(BallState& ball,
                         double dt,
                         const TableSpec& spec,
                         const PhysicsConfig& cfg) noexcept {
    if (ball.state == MotionState::Pocketed || dt <= 0.0) return;

    const double r = spec.ball_radius;
    const MotionState state = classify_motion_state(ball, spec, cfg);

    if (state == MotionState::Stationary) {
        ball.vel = {0.0, 0.0, 0.0};
        ball.omega = {0.0, 0.0, 0.0};
        ball.state = MotionState::Stationary;
        return;
    }

    if (state == MotionState::Spinning) {
        ball.vel = {0.0, 0.0, 0.0};
        ball.omega.x = 0.0;
        ball.omega.z = 0.0;
        decay_vertical_spin(ball.omega.y, dt, r, cfg);
        integrate_orientation_with_mag(ball, std::abs(ball.omega.y), dt);
        if (std::abs(ball.omega.y) > cfg.eps_spin) {
            ball.state = MotionState::Spinning;
        } else {
            ball.omega = {0.0, 0.0, 0.0};
            ball.state = MotionState::Stationary;
        }
        return;
    }

    if (state == MotionState::Sliding) {
        const double vcx = ball.vel.x + r * ball.omega.z;
        const double vcz = ball.vel.z - r * ball.omega.x;
        const double vc_mag = std::sqrt(vcx * vcx + vcz * vcz);
        const double t_roll = (vc_mag > 0.0 && cfg.mu_s > 0.0)
                                  ? ((2.0 * vc_mag) / (7.0 * cfg.mu_s * cfg.g))
                                  : 0.0;

        const double dt_slide = std::min(dt, t_roll);
        const double ux = vcx / vc_mag;
        const double uz = vcz / vc_mag;
        const double ax = -cfg.mu_s * cfg.g * ux;
        const double az = -cfg.mu_s * cfg.g * uz;
        const double alpha_x = (-2.5 / r) * az;
        const double alpha_z = (2.5 / r) * ax;

        ball.pos.x += ball.vel.x * dt_slide + 0.5 * ax * dt_slide * dt_slide;
        ball.pos.z += ball.vel.z * dt_slide + 0.5 * az * dt_slide * dt_slide;
        ball.vel.x += ax * dt_slide;
        ball.vel.z += az * dt_slide;
        ball.vel.y = 0.0;
        ball.omega.x += alpha_x * dt_slide;
        ball.omega.z += alpha_z * dt_slide;
        decay_vertical_spin(ball.omega.y, dt_slide, r, cfg);
        integrate_orientation(ball, dt_slide);

        if (t_roll <= dt) {
            // Exact transition from sliding into pure roll.
            ball.omega.z = -ball.vel.x / r;
            ball.omega.x = ball.vel.z / r;
            const double dt_rem = dt - t_roll;
            if (dt_rem > 0.0) {
                const double new_v = advance_rolling(ball, dt_rem, spec, cfg);
                if (ball.omega.y == 0.0) {
                    integrate_orientation_with_mag(ball, new_v / r, dt_rem);
                } else {
                    integrate_orientation(ball, dt_rem);
                }
            }
        }
        ball.pos.y = r;
        ball.state = classify_motion_state(ball, spec, cfg);
        if (ball.state == MotionState::Stationary) {
            ball.vel = {0.0, 0.0, 0.0};
            ball.omega = {0.0, 0.0, 0.0};
        }
    } else {
        // Rolling phase: advance_rolling enforces exact pure-roll constraint (vc == 0).
        const double new_v = advance_rolling(ball, dt, spec, cfg);
        if (ball.omega.y == 0.0) {
            integrate_orientation_with_mag(ball, new_v / r, dt);
        } else {
            integrate_orientation(ball, dt);
        }
        ball.pos.y = r;
        if (ball.vel.xz_length_sq() > cfg.eps_vel * cfg.eps_vel) {
            ball.state = MotionState::Rolling;
        } else if (std::abs(ball.omega.y) > cfg.eps_spin) {
            ball.state = MotionState::Spinning;
        } else {
            ball.state = MotionState::Stationary;
            ball.vel = {0.0, 0.0, 0.0};
            ball.omega = {0.0, 0.0, 0.0};
        }
    }
}

}  // namespace billiards
