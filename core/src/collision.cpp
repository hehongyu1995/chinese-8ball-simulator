#include "billiards/collision.hpp"

#include <algorithm>
#include <cmath>

#include "billiards/motion.hpp"

namespace billiards {

double resolve_ball_ball_collision(BallState& a,
                                   BallState& b,
                                   const TableSpec& spec,
                                   const PhysicsConfig& cfg) noexcept {
    const Vec2 dp = b.pos.xz() - a.pos.xz();
    const double dist_sq = dp.length_sq();
    if (dist_sq <= 1e-24) return 0.0;

    // Early separation reject before sqrt: dot(va - vb, dp) <= 0 iff v_n <= 0.
    const Vec3 dv_ab = a.vel - b.vel;
    if (dv_ab.x * dp.x + dv_ab.z * dp.y <= 0.0) return 0.0;

    const double dist = std::sqrt(dist_sq);
    const Vec3 n{dp.x / dist, 0.0, dp.y / dist};
    const double v_n = dot(dv_ab, n);
    if (v_n <= 0.0) return 0.0;

    const double r = spec.ball_radius;
    const double m = spec.ball_mass;
    const double inv_m = 1.0 / m;
    const double inv_i = 2.5 / (m * r * r);

    const double j_n = 0.5 * (1.0 + cfg.e_bb) * m * v_n;

    const Vec3 r_a = n * r;
    const Vec3 r_b = -n * r;
    const Vec3 v_rel = (a.vel + cross(a.omega, r_a)) - (b.vel + cross(b.omega, r_b));
    const Vec3 v_t = v_rel - n * dot(v_rel, n);
    const double vt_sq = v_t.length_sq();

    Vec3 j_t_vec{};
    if (vt_sq > 1e-24) {
        const double vt_mag = std::sqrt(vt_sq);
        const double j_t = std::min((m / 7.0) * vt_mag, cfg.mu_bb * j_n);
        j_t_vec = v_t * (j_t / vt_mag);
    }

    const Vec3 j_t_xz{j_t_vec.x, 0.0, j_t_vec.z};
    const Vec3 dv = (n * j_n + j_t_xz) * inv_m;
    a.vel -= dv;
    b.vel += dv;
    a.vel.y = 0.0;
    b.vel.y = 0.0;

    a.omega += cross(r_a, -j_t_vec) * inv_i;
    b.omega += cross(r_b, j_t_vec) * inv_i;

    a.state = classify_motion_state(a, spec, cfg);
    b.state = classify_motion_state(b, spec, cfg);
    return j_n;
}

double resolve_ball_cushion_collision(BallState& ball,
                                      const Vec2& inward_normal_xz,
                                      const TableSpec& spec,
                                      const PhysicsConfig& cfg) noexcept {
    // Fast separation reject before normalizing inward_normal_xz.
    if (ball.vel.x * inward_normal_xz.x + ball.vel.z * inward_normal_xz.y >= 0.0) return 0.0;

    const Vec2 n2 = inward_normal_xz.normalized();
    if (n2.length_sq() <= 0.5) return 0.0;

    const Vec3 n{n2.x, 0.0, n2.y};
    constexpr Vec3 y_hat{0.0, 1.0, 0.0};
    const Vec3 t_hat = cross(y_hat, n);  // Horizontal tangent along rail face

    const double v_n = -dot(ball.vel, n);
    if (v_n <= 0.0) return 0.0;

    const double r = spec.ball_radius;
    const double m = spec.ball_mass;
    const double inv_i = 2.5 / (m * r * r);

    const double sin_a = clamp_d((spec.cushion_height - r) / r, -0.99, 0.99);
    const double cos_a = std::sqrt(std::max(0.0, 1.0 - sin_a * sin_a));
    const Vec3 r_c = n * (-r * cos_a) + y_hat * (r * sin_a);

    const double e_eff = clamp_d(cfg.e_c - 0.015 * v_n, 0.55, cfg.e_c);
    const double j_n = (1.0 + e_eff) * m * v_n;

    const double v_t = dot(ball.vel + cross(ball.omega, r_c), t_hat);
    double j_t = 0.0;
    if (std::abs(v_t) > 1e-12) {
        // Exact zero-slip limit for full 3D angular impulse with r_c perpendicular to t_hat is (2/7) m |v_t|.
        const double j_t_max = std::min(cfg.mu_c * j_n, (2.0 / 7.0) * m * std::abs(v_t));
        j_t = (v_t > 0.0 ? -j_t_max : j_t_max);
    }

    const Vec3 j_vec = n * j_n + t_hat * j_t;
    ball.vel += j_vec / m;
    ball.vel.y = 0.0;
    ball.omega += cross(r_c, j_vec) * inv_i;

    ball.state = classify_motion_state(ball, spec, cfg);
    return j_n;
}

}  // namespace billiards
