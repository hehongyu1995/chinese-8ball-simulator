#include "billiards/motion.hpp"

#include <algorithm>
#include <cmath>

namespace billiards {

namespace {

void decay_vertical_spin(double& omega_y, double dt, double r, const PhysicsConfig& cfg) noexcept {
    if (std::abs(omega_y) <= 0.0 || dt <= 0.0) return;
    const double decel = (2.5 * cfg.mu_sp * cfg.g) / r;
    const double delta = decel * dt;
    if (std::abs(omega_y) <= delta) {
        omega_y = 0.0;
    } else {
        omega_y -= (omega_y > 0.0 ? delta : -delta);
    }
}

void integrate_orientation(BallState& ball, double dt) noexcept {
    const double w_mag = ball.omega.length();
    if (w_mag <= 1e-12 || dt <= 0.0) return;
    const Quat dq = Quat::from_axis_angle(ball.omega / w_mag, w_mag * dt);
    ball.quat = (dq * ball.quat).normalized();
}

void advance_rolling(BallState& ball,
                     double dt,
                     const TableSpec& spec,
                     const PhysicsConfig& cfg) noexcept {
    if (dt <= 0.0) return;
    const double r = spec.ball_radius;
    const double v_mag = ball.vel.xz_length();
    if (v_mag <= cfg.eps_vel) {
        ball.vel = {0.0, 0.0, 0.0};
        ball.omega.x = 0.0;
        ball.omega.z = 0.0;
        decay_vertical_spin(ball.omega.y, dt, r, cfg);
        return;
    }

    const double vx_hat = ball.vel.x / v_mag;
    const double vz_hat = ball.vel.z / v_mag;

    // Optional directional cloth nap hook (mu_nap == 0 -> isotropic rolling resistance).
    double mu_eff = cfg.mu_r;
    if (cfg.mu_nap != 0.0) {
        mu_eff = std::max(0.001, cfg.mu_r - cfg.mu_nap * vx_hat);
    }

    const double decel = mu_eff * cfg.g;
    const double dv = decel * dt;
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
    }

    decay_vertical_spin(ball.omega.y, dt, r, cfg);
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
    const Vec3 vc = compute_cloth_slip_velocity(ball, spec.ball_radius);
    if (vc.xz_length() > cfg.eps_slide) return MotionState::Sliding;
    if (ball.vel.xz_length() > cfg.eps_vel) return MotionState::Rolling;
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
        integrate_orientation(ball, dt);
        ball.state = classify_motion_state(ball, spec, cfg);
        if (ball.state == MotionState::Stationary) {
            ball.omega = {0.0, 0.0, 0.0};
        }
        return;
    }

    if (state == MotionState::Sliding) {
        const Vec3 vc = compute_cloth_slip_velocity(ball, r);
        const double vc_mag = vc.xz_length();
        const double t_roll = (vc_mag > 0.0 && cfg.mu_s > 0.0)
                                  ? ((2.0 * vc_mag) / (7.0 * cfg.mu_s * cfg.g))
                                  : 0.0;

        const double dt_slide = std::min(dt, t_roll);
        const double ux = vc.x / vc_mag;
        const double uz = vc.z / vc_mag;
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
                advance_rolling(ball, dt_rem, spec, cfg);
                integrate_orientation(ball, dt_rem);
            }
        }
    } else {
        // Rolling phase.
        advance_rolling(ball, dt, spec, cfg);
        integrate_orientation(ball, dt);
    }

    ball.pos.y = r;
    ball.state = classify_motion_state(ball, spec, cfg);
    if (ball.state == MotionState::Stationary) {
        ball.vel = {0.0, 0.0, 0.0};
        ball.omega = {0.0, 0.0, 0.0};
    }
}

}  // namespace billiards
