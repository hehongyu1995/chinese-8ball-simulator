#include "billiards/cue_impact.hpp"

#include <algorithm>
#include <cmath>

#include "billiards/motion.hpp"

namespace billiards {

CueTipResolution resolve_cue_tip_contact(const PhysicsConfig& cfg,
                                         const ShotInput& input) noexcept {
    CueTipResolution res;
    const double rx = std::isfinite(input.tip_x) ? input.tip_x : 0.0;
    const double ry = std::isfinite(input.tip_y) ? input.tip_y : 0.0;
    const double max_offset = std::isfinite(cfg.max_tip_offset) ? std::max(0.0, cfg.max_tip_offset) : 0.80;

    res.requested_tip_x = rx;
    res.requested_tip_y = ry;
    res.executed_tip_x = rx;
    res.executed_tip_y = ry;
    res.contact_tip_x = rx;
    res.contact_tip_y = ry;

    const double norm = std::hypot(res.executed_tip_x, res.executed_tip_y);
    res.requested_norm = norm;

    if (norm > max_offset && norm > 0.0) {
        res.exceeded_limit = true;
        res.excess_ratio = (max_offset > 1e-12) ? ((norm - max_offset) / max_offset) : norm;
        const double scale = max_offset / norm;
        res.contact_tip_x *= scale;
        res.contact_tip_y *= scale;

        if (cfg.enable_miscue) {
            res.miscued = true;
            const double excess_span = std::max(0.08, 0.96 - max_offset);
            const double t = clamp_d((norm - max_offset) / excess_span, 0.0, 1.0);
            res.grip_factor = 1.0 - 0.72 * t * t;
        }
    }

    return res;
}

CueStrikeResult compute_cue_strike(const TableSpec& spec,
                                   const PhysicsConfig& cfg,
                                   const ShotInput& input) {
    CueStrikeResult res;

    const double r = spec.ball_radius;
    const double m = spec.ball_mass;
    const double v_cue = std::max(0.0, input.speed);

    // Resolve normalized tip offset via shared contact resolver (clamped to cfg.max_tip_offset).
    const CueTipResolution tip = resolve_cue_tip_contact(cfg, input);
    const double a = tip.contact_tip_x;
    const double b = tip.contact_tip_y;
    res.clamped_tip_x = a;
    res.clamped_tip_y = b;
    res.miscued = tip.miscued;
    res.grip_factor = tip.grip_factor;
    res.requested_tip_norm = tip.requested_norm;

    const double elev_deg = clamp_d(input.elevation_deg, 0.0, 72.0);
    res.clamped_elevation_deg = elev_deg;
    const double phi = deg_to_rad(elev_deg);
    const double cos_phi = std::cos(phi);
    const double sin_phi = std::sin(phi);

    // Tip contact offsets on sphere in meters.
    const double a_m = a * r;
    const double b_m = b * r;
    const double c_m = std::sqrt(std::max(0.0, r * r - a_m * a_m - b_m * b_m));

    // Exact rigid-body impulse with effective cue mass coupling.
    const double denom = 1.0 + (m / cfg.cue_mass) + (2.5 / (r * r)) * (a_m * a_m + b_m * b_m);
    double j = ((1.0 + cfg.e_tip) * m * v_cue) / denom;
    if (cfg.enable_miscue && tip.miscued) {
        const double impulse_scale = 0.52 + 0.48 * tip.grip_factor;
        j *= impulse_scale;
    }
    res.impulse = j;

    // Lateral squirt deflection (right English a > 0 deflects launch slightly left, theta < aim_yaw).
    const double squirt_rad = -std::atan(cfg.k_squirt * (a_m * c_m) / (r * r));
    res.squirt_angle_rad = squirt_rad;

    // Shot basis vectors (right-handed: u x y = r_hat).
    const Vec3 u_hat{std::cos(input.aim_yaw), 0.0, std::sin(input.aim_yaw)};
    constexpr Vec3 y_hat{0.0, 1.0, 0.0};
    const Vec3 r_hat{-std::sin(input.aim_yaw), 0.0, std::cos(input.aim_yaw)};

    // Launch direction in slate plane including squirt deflection (and optional miscue edge-slip).
    double launch_yaw = input.aim_yaw + squirt_rad;
    if (cfg.enable_miscue && tip.miscued) {
        const double side_sign = (std::abs(a) > 1e-6) ? ((a > 0.0) ? 1.0 : -1.0) : 0.0;
        const double slip_yaw = -side_sign * clamp_d(tip.excess_ratio * 0.25, 0.0, 0.085);
        launch_yaw += slip_yaw;
    }
    const Vec3 u_launch{std::cos(launch_yaw), 0.0, std::sin(launch_yaw)};

    res.linear_vel = u_launch * ((j / m) * cos_phi);
    res.linear_vel.y = 0.0;

    // 3D initial angular velocity including elevation-induced swerve component along u_hat.
    const double inv_i = 2.5 / (m * r * r);
    res.angular_vel = (u_hat * (a_m * sin_phi) + y_hat * (a_m * cos_phi) - r_hat * b_m) * (inv_i * j);
    if (cfg.enable_miscue && tip.miscued) {
        res.angular_vel *= tip.grip_factor;
    }

    // Elevated-shot slate-pinch cloth friction impulse (PHYSICS_SPEC.md section 4.1 #6).
    if (sin_phi > 1e-9) {
        const Vec3 r_c{0.0, -r, 0.0};
        Vec3 v_c_init = res.linear_vel + cross(res.angular_vel, r_c);
        v_c_init.y = 0.0;
        const double vc_mag = v_c_init.length();
        if (vc_mag > 1e-12) {
            const double j_f_max = cfg.mu_s * j * sin_phi;
            const double j_f_stick = (2.0 / 7.0) * m * vc_mag;
            const double j_f = std::min(j_f_max, j_f_stick);
            const Vec3 j_f_vec = v_c_init * (-j_f / vc_mag);
            res.linear_vel += j_f_vec / m;
            res.linear_vel.y = 0.0;
            res.angular_vel += cross(r_c, j_f_vec) * inv_i;
        }
    }

    return res;
}

CueStrikeResult apply_cue_strike(BallState& cue_ball,
                                 const TableSpec& spec,
                                 const PhysicsConfig& cfg,
                                 const ShotInput& input) {
    const CueStrikeResult res = compute_cue_strike(spec, cfg, input);
    cue_ball.vel = res.linear_vel;
    cue_ball.omega = res.angular_vel;
    cue_ball.pos.y = spec.ball_radius;
    cue_ball.state = classify_motion_state(cue_ball, spec, cfg);
    return res;
}

double table_obstacle_height_at(const TableGeometry& geom, Vec2 xz) {
    const double hx = geom.spec.half_length();
    const double hz = geom.spec.half_width();
    const double h_c = geom.spec.cushion_height;
    const double cos_half_span = std::cos(deg_to_rad(98.0));

    // 1. Cream leather horseshoe castings around the 6 pockets (outer back arc +/-98 deg).
    for (const auto& p : geom.pockets) {
        const Vec2 rel = xz - p.center;
        const double dist = rel.length();
        if (dist >= p.drop_radius * 0.92 && dist <= p.drop_radius + 0.044) {
            Vec2 out_dir;
            if (p.kind == PocketKind::Side) {
                out_dir = {0.0, (p.center.y >= 0.0) ? 1.0 : -1.0};
            } else {
                out_dir = Vec2{(p.center.x >= 0.0) ? 1.0 : -1.0,
                               (p.center.y >= 0.0) ? 1.0 : -1.0}.normalized();
            }
            const double cos_ang = (dist > 1e-9) ? dot(rel / dist, out_dir) : -1.0;
            if (cos_ang >= cos_half_span) {
                return 0.054;
            }
        }
    }

    // 2. Inside playing surface -> open cloth.
    const double ax = std::abs(xz.x);
    const double az = std::abs(xz.y);
    if (ax < hx && az < hz) {
        return 0.0;
    }

    // 3. Outside outer table frame -> open air beyond outer rail edge.
    if (ax > hx + 0.160 || az > hz + 0.160) {
        return 0.0;
    }

    // 4. Open pocket throat (inside drop circle, outside solid rounded jaws).
    for (const auto& p : geom.pockets) {
        if ((xz - p.center).length() < p.drop_radius * 0.94) {
            bool in_jaw = false;
            for (const auto& j : geom.jaws) {
                if ((xz - j.center).length() < j.radius + 0.002) {
                    in_jaw = true;
                    break;
                }
            }
            if (!in_jaw) {
                return 0.0;
            }
        }
    }

    // 5. Rail/cushion deck (linear nose ramp up to felt top + mahogany rail + diamonds).
    const double d_out = std::max(0.0, std::max(ax - hx, az - hz));
    if (d_out < 0.010) {
        return h_c + d_out;
    }
    return 0.0475;
}

CueClearanceResult compute_cue_clearance(const TableGeometry& geom,
                                         const TableState& state,
                                         const PhysicsConfig& cfg,
                                         const ShotInput& input) {
    CueClearanceResult res;

    const BallState* cue_ball = nullptr;
    for (const auto& b : state.balls) {
        if (b.id == input.cue_ball_id) {
            cue_ball = &b;
            break;
        }
    }
    if (!cue_ball || cue_ball->state == MotionState::Pocketed) {
        return res;
    }

    const double r = geom.spec.ball_radius;
    const CueTipResolution tip = resolve_cue_tip_contact(cfg, input);
    const double a = tip.contact_tip_x;
    const double b = tip.contact_tip_y;

    const double a_m = a * r;
    const double b_m = b * r;
    const double c_m = std::sqrt(std::max(0.0, r * r - a_m * a_m - b_m * b_m));

    const Vec3 u_hat{std::cos(input.aim_yaw), 0.0, std::sin(input.aim_yaw)};
    constexpr Vec3 y_hat{0.0, 1.0, 0.0};
    const Vec3 r_hat{-std::sin(input.aim_yaw), 0.0, std::cos(input.aim_yaw)};
    const Vec3 cue_pos = cue_ball->pos;

    // Tapered cue shaft radius from PhysicsConfig (matches cue_visual.gd 1.48 m taper).
    const double tip_radius = clamp_d(cfg.cue_tip_radius, 0.0040, 0.0090);
    const double butt_radius = clamp_d(cfg.cue_butt_radius, 0.0120, 0.0220);
    auto cue_radius_at = [tip_radius, butt_radius](double d) noexcept {
        return tip_radius + (butt_radius - tip_radius) * clamp_d(d / 1.48, 0.0, 1.0);
    };

    auto check_angle = [&](double phi_rad,
                           CueBlockerType& hit_type,
                           int& hit_ball_id,
                           double& hit_dist) -> bool {
        const double cos_phi = std::cos(phi_rad);
        const double sin_phi = std::sin(phi_rad);
        const Vec3 u_c = u_hat * cos_phi - y_hat * sin_phi;
        const Vec3 y_c = u_hat * sin_phi + y_hat * cos_phi;
        const Vec3 tip_base = cue_pos + r_hat * a_m + y_c * b_m;
        const double inv_cos = 1.0 / std::max(0.2, cos_phi);

        hit_type = CueBlockerType::None;
        hit_ball_id = -1;
        hit_dist = 0.0;

        for (double d = 0.005; d <= 1.78 + 1e-9; d += 0.008) {
            const Vec3 p = tip_base - u_c * (c_m + d);
            const double r_c = cue_radius_at(d);

            const double h_obs = table_obstacle_height_at(geom, p.xz());
            if (h_obs > 0.0 && (p.y - r_c * inv_cos) < (h_obs + 0.004)) {
                hit_type = CueBlockerType::Rail;
                hit_ball_id = -1;
                hit_dist = d;
                return false;
            }

            for (const auto& other : state.balls) {
                if (other.id == cue_ball->id || other.state == MotionState::Pocketed) {
                    continue;
                }
                const double min_sep = r + r_c + 0.0035;
                if ((p - other.pos).length_sq() < min_sep * min_sep) {
                    hit_type = CueBlockerType::Ball;
                    hit_ball_id = other.id;
                    hit_dist = d;
                    return false;
                }
            }
        }
        return true;
    };

    CueBlockerType hit_type = CueBlockerType::None;
    int hit_ball_id = -1;
    double hit_dist = 0.0;
    if (check_angle(0.0, hit_type, hit_ball_id, hit_dist)) {
        return res;
    }

    double lo = 0.0;
    double hi = deg_to_rad(72.0);
    for (int iter = 0; iter < 20; ++iter) {
        const double mid = 0.5 * (lo + hi);
        CueBlockerType tmp_t = CueBlockerType::None;
        int tmp_id = -1;
        double tmp_d = 0.0;
        if (check_angle(mid, tmp_t, tmp_id, tmp_d)) {
            hi = mid;
        } else {
            lo = mid;
        }
    }

    const double phi_min = hi;
    const double probe_phi = std::max(0.0, phi_min - deg_to_rad(0.25));
    if (check_angle(probe_phi, hit_type, hit_ball_id, hit_dist)) {
        check_angle(0.0, hit_type, hit_ball_id, hit_dist);
    }

    res.min_elevation_deg = clamp_d(rad_to_deg(phi_min) + 0.6, 0.0, 72.0);
    res.blocker_type = hit_type;
    res.blocker_ball_id = hit_ball_id;
    res.blocker_dist = hit_dist;
    return res;
}

}  // namespace billiards
