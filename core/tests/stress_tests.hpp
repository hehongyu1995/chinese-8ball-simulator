#pragma once

#include <algorithm>
#include <chrono>
#include <cmath>
#include <iomanip>
#include <iostream>
#include <limits>
#include <numeric>
#include <string>
#include <thread>
#include <vector>

#include "billiards/collision.hpp"
#include "billiards/cue_impact.hpp"
#include "billiards/json_codec.hpp"
#include "billiards/math.hpp"
#include "billiards/motion.hpp"
#include "billiards/simulator.hpp"
#include "billiards/table_geometry.hpp"
#include "billiards/types.hpp"

namespace billiards_stress_tests {

using namespace billiards;

using CheckFn = void (*)(bool, const std::string&);

inline BallState make_stress_ball(int id, double x, double z, double r) {
    BallState b;
    b.id = id;
    b.pos = {x, r, z};
    return b;
}

inline const BallState* find_stress_ball(const std::vector<BallState>& balls, int id) {
    for (const auto& b : balls) {
        if (b.id == id) return &b;
    }
    return nullptr;
}

inline double total_kinetic_energy(const std::vector<BallState>& balls, const TableSpec& spec) noexcept {
    const double half_m = 0.5 * spec.ball_mass;
    const double half_i = 0.5 * spec.ball_inertia();
    double e = 0.0;
    for (const auto& b : balls) {
        if (b.state == MotionState::Pocketed) continue;
        e += half_m * b.vel.length_sq() + half_i * b.omega.length_sq();
    }
    return e;
}

struct FrameIntegrity {
    bool all_finite = true;
    bool all_in_bounds = true;
    bool all_unit_quat = true;
    double min_ball_sep = 1e9;
};

inline FrameIntegrity audit_ball_frame(const std::vector<BallState>& balls,
                                       const TableGeometry& geom) noexcept {
    FrameIntegrity res;
    const double r = geom.spec.ball_radius;
    const double hx = geom.spec.half_length();
    const double hz = geom.spec.half_width();

    for (std::size_t i = 0; i < balls.size(); ++i) {
        const auto& b = balls[i];
        if (!b.pos.is_finite() || !b.vel.is_finite() || !b.omega.is_finite() || !b.quat.is_finite()) {
            res.all_finite = false;
            continue;
        }
        if (std::abs(b.quat.length() - 1.0) > 1e-7) {
            res.all_unit_quat = false;
        }
        if (b.state == MotionState::Pocketed) continue;

        if (std::abs(b.pos.x) > hx + 0.06 || std::abs(b.pos.z) > hz + 0.06) {
            res.all_in_bounds = false;
        } else if (std::abs(b.pos.x) > hx - r + 2e-4 || std::abs(b.pos.z) > hz - r + 2e-4) {
            const bool near_side = (std::abs(b.pos.x) < geom.spec.side_opening * 0.5 + 0.005 &&
                                    std::abs(b.pos.z) > hz - r);
            const bool near_corner = (std::abs(b.pos.x) > hx - geom.corner_setback - 0.005 &&
                                      std::abs(b.pos.z) > hz - geom.corner_setback - 0.005);
            if (!near_side && !near_corner) {
                res.all_in_bounds = false;
            }
        }

        for (std::size_t j = i + 1; j < balls.size(); ++j) {
            const auto& o = balls[j];
            if (o.state == MotionState::Pocketed) continue;
            const double dist = (b.pos.xz() - o.pos.xz()).length();
            if (dist < res.min_ball_sep) res.min_ball_sep = dist;
        }
    }
    return res;
}

inline TableState make_midgame_bench_state(const Simulator& sim) {
    const TableState rack = make_rack_preset(sim.spec(), "chinese_8ball");
    ShotInput brk;
    brk.cue_ball_id = 0;
    brk.aim_yaw = 0.015;
    brk.speed = 9.5;
    brk.tip_y = 0.1;
    brk.elevation_deg = 2.0;
    TableState mid = sim.simulate_shot(rack, brk).final_state;
    for (auto& b : mid.balls) {
        if (b.id == 0 && b.state == MotionState::Pocketed) {
            b.state = MotionState::Stationary;
            b.pos = {-0.75, sim.spec().ball_radius, 0.05};
            b.vel = {};
            b.omega = {};
        }
    }
    return mid;
}

inline std::vector<ShotInput> make_ai_60_bench_shots(const TableState& mid) {
    std::vector<ShotInput> shots;
    shots.reserve(60);

    Vec2 cue_pos{0.0, 0.0};
    for (const auto& b : mid.balls) {
        if (b.id == 0) {
            cue_pos = b.pos.xz();
            break;
        }
    }

    int count = 0;
    const double speeds[4] = {1.8, 2.8, 4.0, 5.5};
    const double tip_xs[3] = {0.0, 0.35, -0.35};
    const double tip_ys[3] = {0.0, 0.45, -0.45};
    for (const auto& b : mid.balls) {
        if (b.id == 0 || b.state == MotionState::Pocketed) continue;
        const Vec2 diff = b.pos.xz() - cue_pos;
        const double base_yaw = std::atan2(diff.y, diff.x);
        for (int k = 0; k < 4 && count < 60; ++k) {
            ShotInput s;
            s.cue_ball_id = 0;
            s.aim_yaw = base_yaw + (static_cast<double>(k) - 1.5) * 0.035;
            s.speed = speeds[count % 4];
            s.tip_x = tip_xs[count % 3];
            s.tip_y = tip_ys[(count / 3) % 3];
            s.elevation_deg = (count % 5 == 0) ? 8.0 : 3.0;
            shots.push_back(s);
            ++count;
        }
    }
    while (shots.size() < 60) {
        ShotInput s;
        s.cue_ball_id = 0;
        s.aim_yaw = -kPi + (static_cast<double>(shots.size()) / 60.0) * kTwoPi;
        s.speed = 3.2;
        s.tip_x = 0.2;
        s.tip_y = -0.2;
        s.elevation_deg = 3.0;
        shots.push_back(s);
    }
    return shots;
}

// ---------------------------------------------------------------------------
// Test 18: 15-Ball Extreme-Power (10.5 m/s) Break Monotone Energy & Integrity
// ---------------------------------------------------------------------------
inline void stress_10_5_mps_break_energy_monotone(CheckFn check) {
    std::cout << "\n[Test 18] 15-Ball 10.5 m/s Extreme Break Energy Monotonicity & Integrity\n";
    const Simulator sim;
    const TableState rack = make_rack_preset(sim.spec(), "chinese_8ball");
    const ShotInput shot{0, 0.008, 10.5, 0.12, 0.15, 2.5};

    const ShotRecord run1 = sim.simulate_shot(rack, shot);
    const ShotRecord run2 = sim.simulate_shot(rack, shot);

    double prev_energy = std::numeric_limits<double>::infinity();
    double initial_energy = 0.0;
    double max_energy_increase = 0.0;
    bool all_samples_finite = true;
    bool all_samples_in_bounds = true;
    bool all_samples_unit_quat = true;
    double worst_min_sep = 1e9;

    for (std::size_t s = 0; s < run1.samples.size(); ++s) {
        const auto& sample = run1.samples[s];
        const double e = total_kinetic_energy(sample.balls, sim.spec());
        if (s == 0) {
            initial_energy = e;
        } else if (e > prev_energy) {
            max_energy_increase = std::max(max_energy_increase, e - prev_energy);
        }
        prev_energy = e;

        const FrameIntegrity fi = audit_ball_frame(sample.balls, sim.geometry());
        all_samples_finite = all_samples_finite && fi.all_finite;
        all_samples_in_bounds = all_samples_in_bounds && fi.all_in_bounds;
        all_samples_unit_quat = all_samples_unit_quat && fi.all_unit_quat;
        worst_min_sep = std::min(worst_min_sep, fi.min_ball_sep);
    }

    const double final_energy = total_kinetic_energy(run1.final_state.balls, sim.spec());
    const bool deterministic = (run1.duration == run2.duration) &&
                               (to_json_summary(run1) == to_json_summary(run2));

    std::cout << "    E_init=" << initial_energy << " J, E_final=" << final_energy
              << " J, max_dE_pos=" << max_energy_increase
              << " J, min_sep=" << (worst_min_sep * 1000.0) << " mm\n";

    check(initial_energy > 4.0 && final_energy <= 1e-12,
          "10.5 m/s break launches with > 4.0 J and dissipates to 0 J at rest");
    check(max_energy_increase <= 1e-6,
          "Total mechanical kinetic energy is monotonically non-increasing across all frames");
    check(all_samples_finite && all_samples_unit_quat,
          "Zero NaNs/Infs and all quaternions remain unit-norm across every break frame");
    check(all_samples_in_bounds && worst_min_sep >= sim.spec().ball_diameter() - 2e-4,
          "Zero wall tunneling and zero inter-ball overlap across entire 10.5 m/s break");
    check(deterministic, "10.5 m/s extreme break is bit-identical across repeated runs");
}

// ---------------------------------------------------------------------------
// Test 19: Multi-Angle Extreme Break Stability Sweep (9.0 .. 10.8 m/s)
// ---------------------------------------------------------------------------
inline void stress_multiball_break_angle_sweep(CheckFn check) {
    std::cout << "\n[Test 19] Multi-Angle 16-Ball Power Break Sweep (9.0..10.8 m/s)\n";
    const Simulator sim;
    const TableState rack = make_rack_preset(sim.spec(), "chinese_8ball");

    const ShotInput breaks[5] = {
        {0,  0.000, 10.8,  0.00,  0.00, 2.0},
        {0,  0.025, 10.2,  0.30,  0.20, 3.0},
        {0, -0.025, 10.2, -0.30, -0.25, 3.0},
        {0,  0.045,  9.5,  0.40,  0.35, 5.0},
        {0, -0.040,  9.0, -0.45, -0.40, 4.0},
    };

    bool all_ok = true;
    for (int i = 0; i < 5; ++i) {
        const ShotRecord rec = sim.simulate_shot(rack, breaks[i]);
        const FrameIntegrity fi = audit_ball_frame(rec.final_state.balls, sim.geometry());
        bool all_rest = true;
        for (const auto& b : rec.final_state.balls) {
            if (b.state != MotionState::Stationary && b.state != MotionState::Pocketed) {
                all_rest = false;
            }
        }
        if (!fi.all_finite || !fi.all_in_bounds || !fi.all_unit_quat || !all_rest ||
            fi.min_ball_sep < sim.spec().ball_diameter() - 1e-4 || rec.duration >= sim.config().max_time) {
            all_ok = false;
        }
    }
    check(all_ok, "All 5 high-energy multi-angle/spin breaks settle cleanly with zero escapes or overlaps");
}

// ---------------------------------------------------------------------------
// Test 20: Cloth Nap (mu_nap) Directional Symmetry & Monotonicity
// ---------------------------------------------------------------------------
inline void stress_cloth_nap_symmetry_and_monotonicity(CheckFn check) {
    std::cout << "\n[Test 20] Cloth Nap (mu_nap) Symmetry & Rolling Monotonicity\n";
    const TableSpec spec;
    const double r = spec.ball_radius;

    auto roll_dist = [&](double mu_nap, double aim_yaw) {
        PhysicsConfig cfg;
        cfg.mu_nap = mu_nap;
        Simulator sim(spec, cfg);
        TableState st;
        st.balls.push_back(make_stress_ball(0, 0.0, 0.0, r));
        // Pure-roll tip_y = 0.40 at 0.42 m/s -> ~0.60 m roll (< 0.635 m half-width, zero rail hits).
        const ShotInput shot{0, aim_yaw, 0.42, 0.0, 0.40, 0.0};
        const ShotRecord rec = sim.simulate_shot(st, shot);
        const BallState* c = find_stress_ball(rec.final_state.balls, 0);
        return c->pos.xz().length();
    };

    const double d_iso_pos = roll_dist(0.0, 0.0);
    const double d_iso_neg = roll_dist(0.0, kPi);
    const double d_with_nap = roll_dist(+0.003, 0.0);
    const double d_against_nap = roll_dist(+0.003, kPi);
    const double d_neg_nap_pos = roll_dist(-0.003, 0.0);
    const double d_neg_nap_neg = roll_dist(-0.003, kPi);
    const double d_ortho_iso = roll_dist(0.0, kHalfPi);
    const double d_ortho_nap = roll_dist(+0.003, kHalfPi);

    std::cout << "    with=+X(" << d_with_nap << " m) > iso(" << d_iso_pos
              << " m) > against=-X(" << d_against_nap << " m)\n";

    check(std::abs(d_iso_pos - d_iso_neg) < 1e-12,
          "Isotropic cloth (mu_nap=0) is exact symmetric between +X and -X");
    check(d_with_nap > d_iso_pos + 0.05 && d_against_nap < d_iso_pos - 0.05,
          "Positive mu_nap extends +X with-nap roll and shortens -X against-nap roll");
    check(std::abs(d_with_nap - d_neg_nap_neg) < 1e-12 &&
          std::abs(d_against_nap - d_neg_nap_pos) < 1e-12,
          "Exact sign-flip symmetry: (+mu_nap, -X) == (-mu_nap, +X) within 1e-12 m");
    check(std::abs(d_ortho_iso - d_ortho_nap) < 1e-12,
          "Orthogonal (+Z) roll distance is invariant to X-axis mu_nap");

    const double naps[5] = {0.0, 0.001, 0.002, 0.003, 0.004};
    bool with_mono = true;
    bool against_mono = true;
    double prev_with = -1.0;
    double prev_against = 1e9;
    for (double nap : naps) {
        const double dw = roll_dist(nap, 0.0);
        const double da = roll_dist(nap, kPi);
        if (!(dw > prev_with)) with_mono = false;
        if (!(da < prev_against)) against_mono = false;
        prev_with = dw;
        prev_against = da;
    }
    check(with_mono && against_mono,
          "With-nap distance increases and against-nap drag increases strictly monotonically across mu_nap=0..0.004");
}

// ---------------------------------------------------------------------------
// Test 21: Cloth Nap Long-Table Draw Back-Pull Drag Monotonicity
// ---------------------------------------------------------------------------
inline void stress_cloth_nap_draw_return_drag(CheckFn check) {
    std::cout << "\n[Test 21] Long-Table Draw Return Drag Monotonicity under mu_nap\n";
    const TableSpec spec;
    const double r = spec.ball_radius;

    auto measure_draw_return = [&](double mu_nap) {
        PhysicsConfig cfg;
        cfg.mu_nap = mu_nap;
        Simulator sim(spec, cfg);
        TableState st;
        st.balls.push_back(make_stress_ball(0, -0.20, 0.0, r));
        st.balls.push_back(make_stress_ball(1, +0.30, 0.0, r));
        // Moderate draw speed so cue ball pulls back cleanly without rebounding off head rail.
        const ShotInput shot{0, 0.0, 2.5, 0.0, -0.65, 0.0};
        const ShotRecord rec = sim.simulate_shot(st, shot);
        const BallState* cue = find_stress_ball(rec.final_state.balls, 0);
        // Contact happens near +0.30 - 2R; draw return travels in -X (against +mu_nap).
        return (+0.30 - 2.0 * r) - cue->pos.x;
    };

    const double ret0 = measure_draw_return(0.0);
    const double ret1 = measure_draw_return(0.002);
    const double ret2 = measure_draw_return(0.004);
    std::cout << "    draw return distance: nap=0 -> " << ret0
              << " m, nap=0.002 -> " << ret1 << " m, nap=0.004 -> " << ret2 << " m\n";
    check(ret0 > ret1 && ret1 > ret2 && ret2 > 0.15,
          "Long-table draw back-pull against nap decreases strictly monotonically as mu_nap rises");
}

// ---------------------------------------------------------------------------
// Test 22: Continuous Grip-Decay Miscue C^1 Smoothness across r in [0, 0.94]
// ---------------------------------------------------------------------------
inline void stress_miscue_c1_continuity_full_range(CheckFn check) {
    std::cout << "\n[Test 22] Miscue Continuous Grip-Decay C^1 Smoothness over r in [0, 0.94]\n";
    const TableSpec spec;
    PhysicsConfig cfg;
    cfg.enable_miscue = true;

    constexpr int kSteps = 470;  // r = 0.000 .. 0.940 in 0.002 increments
    constexpr double kDr = 0.002;
    std::vector<double> grips(kSteps + 1);
    std::vector<double> impulses(kSteps + 1);
    std::vector<double> omegas(kSteps + 1);
    std::vector<double> speeds(kSteps + 1);

    for (int i = 0; i <= kSteps; ++i) {
        const double r_off = i * kDr;
        const CueStrikeResult s = compute_cue_strike(spec, cfg, ShotInput{0, 0.0, 4.0, r_off, 0.0, 0.0});
        grips[i] = s.grip_factor;
        impulses[i] = s.impulse;
        omegas[i] = s.angular_vel.length();
        speeds[i] = s.linear_vel.xz_length();
    }

    // 1. C^0 continuity check across the entire [0, 0.94] interval (no cliff jumps).
    double max_dgrip = 0.0;
    double max_dimp_rel = 0.0;
    double max_domega_rel = 0.0;
    for (int i = 0; i < kSteps; ++i) {
        max_dgrip = std::max(max_dgrip, std::abs(grips[i + 1] - grips[i]));
        max_dimp_rel = std::max(max_dimp_rel, std::abs(impulses[i + 1] - impulses[i]) / std::max(1e-9, impulses[i]));
        if (i >= 5) {
            max_domega_rel = std::max(max_domega_rel,
                                      std::abs(omegas[i + 1] - omegas[i]) / std::max(1e-9, omegas[i]));
        }
    }

    // 2. C^1 derivative continuity of grip_factor(r) at the boundary r = max_tip_offset = 0.80.
    constexpr double kEps = 1e-5;
    const double g_left = resolve_cue_tip_contact(cfg, ShotInput{0, 0.0, 4.0, 0.80 - kEps, 0.0, 0.0}).grip_factor;
    const double g_mid = resolve_cue_tip_contact(cfg, ShotInput{0, 0.0, 4.0, 0.80, 0.0, 0.0}).grip_factor;
    const double g_right = resolve_cue_tip_contact(cfg, ShotInput{0, 0.0, 4.0, 0.80 + kEps, 0.0, 0.0}).grip_factor;
    const double dg_left = (g_mid - g_left) / kEps;
    const double dg_right = (g_right - g_mid) / kEps;

    // 3. C^1 derivative smoothness of grip_factor on the interior of (0.80, 0.94] (second-diff bound).
    double max_d2_grip = 0.0;
    const int idx_80 = 400;  // 400 * 0.002 = 0.800
    for (int i = idx_80 + 1; i < kSteps; ++i) {
        const double d1_prev = (grips[i] - grips[i - 1]) / kDr;
        const double d1_next = (grips[i + 1] - grips[i]) / kDr;
        max_d2_grip = std::max(max_d2_grip, std::abs(d1_next - d1_prev));
    }

    // 4. Radial (2D) isotropy of grip_factor across 8 tip angles at r = 0.88.
    bool radial_isotropic = true;
    const double ref_grip = resolve_cue_tip_contact(cfg, ShotInput{0, 0.0, 4.0, 0.88, 0.0, 0.0}).grip_factor;
    for (int k = 0; k < 8; ++k) {
        const double ang = k * (kPi / 4.0);
        const auto res = resolve_cue_tip_contact(cfg, ShotInput{0, 0.0, 4.0, 0.88 * std::cos(ang), 0.88 * std::sin(ang), 0.0});
        if (std::abs(res.grip_factor - ref_grip) > 1e-12) radial_isotropic = false;
    }

    std::cout << "    max_dgrip/step=" << max_dgrip << ", dg(0.80-)=" << dg_left
              << ", dg(0.80+)=" << dg_right << ", max_d2_grip=" << max_d2_grip << "\n";

    check(max_dgrip < 0.02 && max_dimp_rel < 0.02 && max_domega_rel < 0.25,
          "C^0 continuity holds across entire r in [0, 0.94] with zero cliff jumps");
    check(std::abs(dg_left) < 1e-12 && std::abs(dg_right) < 1e-3,
          "C^1 derivative of grip_factor is continuous (slope=0) across r=max_tip_offset=0.80");
    check(max_d2_grip < 0.15 && radial_isotropic,
          "Second-order smoothness on (0.80, 0.94] and exact 2D radial isotropy of grip_factor");
}

// ---------------------------------------------------------------------------
// Test 23: Extreme Thin Cut (85 deg - 88.5 deg) CIT & Gear-Effect Stability
// ---------------------------------------------------------------------------
inline void stress_extreme_thin_cut_85_to_89_deg_cit(CheckFn check) {
    std::cout << "\n[Test 23] Extreme Thin Cut (85/87/88.5 deg) CIT & Stability\n";
    const Simulator sim;
    const double r = sim.spec().ball_radius;
    const double d = sim.spec().ball_diameter();

    bool all_valid = true;
    for (double cut_deg : {85.0, 87.0, 88.5}) {
        const double cut_rad = deg_to_rad(cut_deg);
        const Vec2 ghost{-d * std::cos(cut_rad), -d * std::sin(cut_rad)};
        TableState st;
        st.balls.push_back(make_stress_ball(0, ghost.x - 0.35, ghost.y, r));
        st.balls.push_back(make_stress_ball(1, 0.0, 0.0, r));
        const ShotInput shot{0, 0.0, 3.0, 0.0, 0.0, 0.0};
        const ShotRecord rec = sim.simulate_shot(st, shot);

        bool hit = false;
        double cit_throw = 0.0;
        double e_before = 0.0;
        double e_after = 0.0;
        for (const auto& ev : rec.events) {
            if (ev.type == ShotEventType::BallBall) {
                hit = true;
                e_before = total_kinetic_energy(rec.sample_at(std::max(0.0, ev.time - 0.002)).balls, sim.spec());
                const FrameSample post = rec.sample_at(ev.time + 0.004);
                e_after = total_kinetic_energy(post.balls, sim.spec());
                const BallState* obj = find_stress_ball(post.balls, 1);
                const double actual_deg = rad_to_deg(std::atan2(obj->vel.z, obj->vel.x));
                cit_throw = actual_deg - cut_deg;
                break;
            }
        }
        const FrameIntegrity fi = audit_ball_frame(rec.final_state.balls, sim.geometry());
        std::cout << "    cut=" << cut_deg << " deg -> hit=" << (hit ? "yes" : "no")
                  << ", CIT=" << cit_throw << " deg, E_after<=E_before: "
                  << (e_after <= e_before + 1e-6 ? "yes" : "no") << "\n";
        if (!hit || !fi.all_finite || !fi.all_in_bounds ||
            !(cit_throw < -0.1 && cit_throw > -15.0) || !(e_after <= e_before + 1e-6)) {
            all_valid = false;
        }
    }
    check(all_valid, "85/87/88.5 deg extreme thin cuts produce stable CIT throw with passive energy dissipation");
}

// ---------------------------------------------------------------------------
// Test 24: High-Speed 3-Ball Frozen Linear Chain (Newton's Cradle Convergence)
// ---------------------------------------------------------------------------
inline void stress_three_ball_frozen_linear_chain(CheckFn check) {
    std::cout << "\n[Test 24] High-Speed (10.0 m/s) 3-Ball Frozen Collinear Chain\n";
    const Simulator sim;
    const double r = sim.spec().ball_radius;
    const double d = sim.spec().ball_diameter();

    TableState st;
    st.balls.push_back(make_stress_ball(0, -0.50, 0.0, r));
    st.balls.push_back(make_stress_ball(1,  0.00, 0.0, r));
    st.balls.push_back(make_stress_ball(2,     d, 0.0, r));
    st.balls.push_back(make_stress_ball(3, 2 * d, 0.0, r));

    const auto t0 = std::chrono::steady_clock::now();
    const ShotRecord rec = sim.simulate_shot(st, ShotInput{0, 0.0, 10.0, 0.0, 0.0, 0.0});
    const double ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count();

    const FrameIntegrity fi = audit_ball_frame(rec.final_state.balls, sim.geometry());
    double v3_post = 0.0;
    double v1_post = 0.0;
    for (const auto& ev : rec.events) {
        if (ev.type == ShotEventType::BallBall) {
            const FrameSample post = rec.sample_at(ev.time + 0.005);
            v1_post = find_stress_ball(post.balls, 1)->vel.xz_length();
            v3_post = find_stress_ball(post.balls, 3)->vel.xz_length();
            break;
        }
    }

    std::cout << "    3-ball frozen chain: time=" << ms << " ms, v1_post=" << v1_post
              << " m/s, v3_post=" << v3_post << " m/s, min_sep=" << (fi.min_ball_sep * 1000.0) << " mm\n";
    check(fi.all_finite && fi.all_in_bounds && fi.min_ball_sep >= d - 1e-4,
          "Frozen 3-ball chain terminates finitely with zero NaN and zero interpenetration");
    check(v3_post > 6.0 && v3_post > v1_post * 3.0 && ms < 50.0,
          "Momentum propagates cleanly through frozen chain to end ball 3 without stalling");
}

// ---------------------------------------------------------------------------
// Test 25: High-Speed 3-Ball Frozen Triangle Cluster (Symmetry & Finite Steps)
// ---------------------------------------------------------------------------
inline void stress_three_ball_frozen_triangle_cluster(CheckFn check) {
    std::cout << "\n[Test 25] High-Speed (10.0 m/s) 3-Ball Frozen Equilateral Triangle\n";
    const Simulator sim;
    const double r = sim.spec().ball_radius;
    const double d = sim.spec().ball_diameter();
    const double dx = d * (std::sqrt(3.0) * 0.5);

    TableState st;
    st.balls.push_back(make_stress_ball(0, -0.50,  0.0, r));
    st.balls.push_back(make_stress_ball(1,  0.00,  0.0, r));
    st.balls.push_back(make_stress_ball(2,    dx, -0.5 * d, r));
    st.balls.push_back(make_stress_ball(3,    dx, +0.5 * d, r));

    const ShotRecord rec = sim.simulate_shot(st, ShotInput{0, 0.0, 10.0, 0.0, 0.0, 0.0});
    const FrameIntegrity fi = audit_ball_frame(rec.final_state.balls, sim.geometry());
    // Inspect rear pair immediately post-contact (before multi-rail reflections).
    bool split_ok = false;
    for (const auto& ev : rec.events) {
        if (ev.type == ShotEventType::BallBall) {
            const FrameSample post = rec.sample_at(ev.time + 0.015);
            const BallState* b2 = find_stress_ball(post.balls, 2);
            const BallState* b3 = find_stress_ball(post.balls, 3);
            split_ok = (b2->vel.z < -0.5 && b3->vel.z > 0.5 && b2->vel.x > 0.5 && b3->vel.x > 0.5);
            break;
        }
    }
    check(fi.all_finite && fi.all_in_bounds && fi.min_ball_sep >= d - 1e-4,
          "Frozen 3-ball triangle resolves cleanly with zero overlap and zero NaN");
    check(split_ok, "Head-on strike splits rear pair oppositely into -Z and +Z with strong +X launch");
}

// ---------------------------------------------------------------------------
// Test 26: Frozen Ball Against Cushion Pinch at 8.0 m/s
// ---------------------------------------------------------------------------
inline void stress_frozen_ball_cushion_pinch(CheckFn check) {
    std::cout << "\n[Test 26] Cushion-Frozen Ball Head-On Pinch (8.0 m/s)\n";
    const Simulator sim;
    const double r = sim.spec().ball_radius;
    const double hx = sim.spec().half_length();

    TableState st;
    st.balls.push_back(make_stress_ball(0, hx - r - 0.35, 0.0, r));
    st.balls.push_back(make_stress_ball(1, hx - r, 0.0, r));

    const ShotRecord rec = sim.simulate_shot(st, ShotInput{0, 0.0, 8.0, 0.0, 0.0, 0.0});
    const FrameIntegrity fi = audit_ball_frame(rec.final_state.balls, sim.geometry());
    int rail_hits = 0;
    for (const auto& ev : rec.events) {
        if (ev.type == ShotEventType::BallCushion) ++rail_hits;
    }
    check(fi.all_finite && fi.all_in_bounds && fi.min_ball_sep >= sim.spec().ball_diameter() - 1e-4 && rail_hits >= 1,
          "8.0 m/s pinch against foot cushion resolves cleanly with zero rail tunneling");
}

// ---------------------------------------------------------------------------
// Test 27: High-Speed Corner Pocket Jaw Rattle (9.5 m/s)
// ---------------------------------------------------------------------------
inline void stress_corner_pocket_jaw_rattle_high_speed(CheckFn check) {
    std::cout << "\n[Test 27] High-Speed (9.5 m/s) Corner Jaw Graze & Rattle\n";
    const Simulator sim;
    const double r = sim.spec().ball_radius;
    const double hx = sim.spec().half_length();
    const double hz = sim.spec().half_width();
    const double inv_s2 = 1.0 / std::sqrt(2.0);
    const double off = 0.026;

    TableState st;
    st.balls.push_back(make_stress_ball(0, (hx - 0.55) - off * inv_s2, (hz - 0.55) + off * inv_s2, r));
    const ShotRecord rec = sim.simulate_shot(st, ShotInput{0, deg_to_rad(45.0), 9.5, 0.25, 0.0, 0.0});

    int jaw_hits = 0;
    for (const auto& ev : rec.events) {
        if (ev.type == ShotEventType::BallJaw) ++jaw_hits;
    }
    const FrameIntegrity fi = audit_ball_frame(rec.final_state.balls, sim.geometry());
    check(jaw_hits >= 1 && fi.all_finite && fi.all_in_bounds,
          "9.5 m/s corner jaw graze triggers BallJaw without tunneling or NaN");
}

// ---------------------------------------------------------------------------
// Test 28: Rail-Hugging Ball Past Side Pocket Opening
// ---------------------------------------------------------------------------
inline void stress_side_pocket_rail_hugging_pass(CheckFn check) {
    std::cout << "\n[Test 28] Rail-Hugging Parallel Roll Past Side Pocket\n";
    const Simulator sim;
    const double r = sim.spec().ball_radius;
    const double hz = sim.spec().half_width();

    TableState st;
    st.balls.push_back(make_stress_ball(0, -0.55, -hz + r + 0.001, r));
    // Pure roll at 0.58 m/s travels ~1.14 m along the long rail, crossing x=0 side pocket cleanly.
    const ShotRecord rec = sim.simulate_shot(st, ShotInput{0, 0.0, 0.58, 0.0, 0.40, 0.0});
    const BallState* c = find_stress_ball(rec.final_state.balls, 0);
    const FrameIntegrity fi = audit_ball_frame(rec.final_state.balls, sim.geometry());

    check(c->state == MotionState::Stationary && c->pos.x > 0.20 && fi.all_in_bounds,
          "Ball rolling cleanly parallel along long rail passes side pocket without false drop");
}

// ---------------------------------------------------------------------------
// Test 29: Extreme 72-Degree Massé Shot Swerve & Quaternion Stability
// ---------------------------------------------------------------------------
inline void stress_elevated_masse_72deg_extreme_spin(CheckFn check) {
    std::cout << "\n[Test 29] Extreme 72-Degree Massé Shot Curve & Quaternion Unit Norm\n";
    const Simulator sim;
    const double r = sim.spec().ball_radius;

    TableState st;
    st.balls.push_back(make_stress_ball(0, -0.50, 0.0, r));
    const ShotRecord rec = sim.simulate_shot(st, ShotInput{0, 0.0, 3.0, 0.80, -0.20, 72.0});
    const BallState* c = find_stress_ball(rec.final_state.balls, 0);
    const FrameIntegrity fi = audit_ball_frame(rec.final_state.balls, sim.geometry());
    double max_z = -1e9;
    for (const auto& s : rec.samples) {
        max_z = std::max(max_z, s.balls[0].pos.z);
    }

    check(fi.all_finite && fi.all_in_bounds && fi.all_unit_quat && c->state == MotionState::Stationary,
          "72 deg massé shot finishes cleanly with finite unit quaternion and in-bounds rest");
    check(max_z > 0.02, "72 deg right-English massé curves strongly to +Z (max_z > 2 cm)");
}

// ---------------------------------------------------------------------------
// Test 30: Pure Vertical Spin Analytical Decay & Zero-Velocity Backspin Launch
// ---------------------------------------------------------------------------
inline void stress_pure_spinning_and_zero_vel_backspin(CheckFn check) {
    std::cout << "\n[Test 30] Pure Vertical Spin Analytical Decay & Zero-Vel Backspin\n";
    const Simulator sim;
    const double r = sim.spec().ball_radius;
    const PhysicsConfig& cfg = sim.config();

    // 30a: Pure vertical spin stays fixed in XZ and stops at exact analytical time.
    {
        TableState st;
        BallState b = make_stress_ball(0, 0.0, 0.0, r);
        b.omega = {0.0, 120.0, 0.0};
        b.state = MotionState::Spinning;
        st.balls.push_back(b);

        const ShotRecord rec = sim.simulate_shot(st, ShotInput{99, 0.0, 0.0, 0.0, 0.0, 0.0});
        const BallState* end_b = find_stress_ball(rec.final_state.balls, 0);
        const double expected_t = (120.0 - cfg.eps_spin) * r / (2.5 * cfg.mu_sp * cfg.g);
        check(end_b->state == MotionState::Stationary &&
              end_b->pos.xz().length() < 1e-12 &&
              std::abs(rec.duration - expected_t) < 0.002,
              "Pure Spinning ball holds XZ exactly and decays at analytical t_stop");
    }

    // 30b: Zero linear velocity + strong backspin accelerates backwards cleanly.
    {
        TableState st;
        BallState b = make_stress_ball(0, 0.20, 0.0, r);
        b.omega = {0.0, 0.0, 100.0};  // vc.x = +R*100 > 0 -> ax < 0 (moves -X)
        st.balls.push_back(b);

        const ShotRecord rec = sim.simulate_shot(st, ShotInput{99, 0.0, 0.0, 0.0, 0.0, 0.0});
        const BallState* end_b = find_stress_ball(rec.final_state.balls, 0);
        check(end_b->state == MotionState::Stationary && end_b->pos.x < 0.05,
              "Zero-velocity sliding ball with pure backspin accelerates backward (-X) and rests cleanly");
    }
}

// ---------------------------------------------------------------------------
// Test 31: Degenerate Inputs (Zero, Negative, Epsilon Speed & NaN Tip)
// ---------------------------------------------------------------------------
inline void stress_zero_and_degenerate_inputs(CheckFn check) {
    std::cout << "\n[Test 31] Degenerate Inputs (Zero/Negative/Epsilon Speed & NaN Tip)\n";
    const Simulator sim;
    const double r = sim.spec().ball_radius;
    TableState st;
    st.balls.push_back(make_stress_ball(0, 0.0, 0.0, r));

    const ShotRecord r_zero = sim.simulate_shot(st, ShotInput{0, 0.0, 0.0, 0.0, 0.0, 0.0});
    const ShotRecord r_neg = sim.simulate_shot(st, ShotInput{0, 0.0, -5.0, 0.0, 0.0, 0.0});
    const ShotRecord r_eps = sim.simulate_shot(st, ShotInput{0, 0.0, 1e-4, 0.0, 0.0, 0.0});
    const double qnan = std::numeric_limits<double>::quiet_NaN();
    const ShotRecord r_nan = sim.simulate_shot(st, ShotInput{0, 0.0, 2.0, qnan, qnan, 0.0});

    check(r_zero.duration == 0.0 && r_neg.duration == 0.0,
          "Zero and negative shot speeds clamp cleanly with duration == 0.0");
    check(audit_ball_frame(r_eps.final_state.balls, sim.geometry()).all_finite &&
          audit_ball_frame(r_nan.final_state.balls, sim.geometry()).all_finite &&
          r_nan.duration > 1.0 && r_nan.events.size() >= 3,
          "Epsilon speed and NaN tip inputs sanitize cleanly without NaN propagation");
}

// ---------------------------------------------------------------------------
// Test 32: Pre-Overlapping Initial Ball State Recovery
// ---------------------------------------------------------------------------
inline void stress_initial_overlap_recovery(CheckFn check) {
    std::cout << "\n[Test 32] Pre-Overlapping Initial State Recovery\n";
    const Simulator sim;
    const double r = sim.spec().ball_radius;
    const double d = sim.spec().ball_diameter();
    const double hz = sim.spec().half_width();

    TableState st;
    st.balls.push_back(make_stress_ball(0, -0.40, 0.0, r));
    st.balls.push_back(make_stress_ball(1,  0.10, 0.0, r));
    st.balls.push_back(make_stress_ball(2,  0.10 + d - 0.001, 0.0, r));  // 1 mm overlap
    st.balls.push_back(make_stress_ball(3,  0.30, hz - r + 0.0005, r));  // 0.5 mm into cushion

    const ShotRecord rec = sim.simulate_shot(st, ShotInput{0, 0.0, 2.5, 0.0, 0.0, 0.0});
    const FrameIntegrity fi = audit_ball_frame(rec.final_state.balls, sim.geometry());
    check(fi.all_finite && fi.all_in_bounds && fi.min_ball_sep >= d - 1e-4,
          "Pre-overlapping balls & rail penetration separate cleanly with zero residual overlap");
}

// ---------------------------------------------------------------------------
// Test 33: 36-Ball Crowded Table Heap-Fallback Stress Test
// ---------------------------------------------------------------------------
inline void stress_36_balls_heap_fallback(CheckFn check) {
    std::cout << "\n[Test 33] 36-Ball Crowded Table (SmallBuf Heap-Fallback) Stress\n";
    const Simulator sim;
    const double r = sim.spec().ball_radius;
    const double d = sim.spec().ball_diameter();

    TableState st;
    int id = 0;
    st.balls.push_back(make_stress_ball(id++, -0.90, 0.0, r));
    for (int row = 0; row < 5; ++row) {
        for (int col = 0; col < 7; ++col) {
            st.balls.push_back(make_stress_ball(id++, -0.20 + col * 0.14, -0.35 + row * 0.17, r));
        }
    }

    const ShotRecord r1 = sim.simulate_shot(st, ShotInput{0, 0.03, 8.5, 0.2, 0.2, 2.0});
    const ShotRecord r2 = sim.simulate_shot(st, ShotInput{0, 0.03, 8.5, 0.2, 0.2, 2.0});
    const FrameIntegrity fi = audit_ball_frame(r1.final_state.balls, sim.geometry());

    check(r1.final_state.balls.size() == 36 && fi.all_finite && fi.all_in_bounds &&
          fi.min_ball_sep >= d - 1e-4 && to_json_summary(r1) == to_json_summary(r2),
          "36-ball heap-fallback simulation is deterministic, overlap-free, and in-bounds");
}

// ---------------------------------------------------------------------------
// Test 34: Extreme Fast/Slow Cloth & Tight/Wide Pocket Table Configs
// ---------------------------------------------------------------------------
inline void stress_extreme_cloth_and_pocket_configs(CheckFn check) {
    std::cout << "\n[Test 34] Extreme Fast/Slow Cloth & Tight/Wide Pocket Configs\n";
    TableSpec tight_spec;
    tight_spec.corner_opening = 0.080;
    tight_spec.side_opening = 0.082;
    TableSpec wide_spec;
    wide_spec.corner_opening = 0.091;
    wide_spec.side_opening = 0.093;

    PhysicsConfig fast_cfg;
    fast_cfg.mu_r = 0.008;
    PhysicsConfig slow_cfg;
    slow_cfg.mu_r = 0.030;

    Simulator sim_fast(tight_spec, fast_cfg);
    Simulator sim_slow(wide_spec, slow_cfg);

    TableState st;
    st.balls.push_back(make_stress_ball(0, -1.00, 0.0, tight_spec.ball_radius));
    // Pure roll at 0.50 m/s -> fast cloth (~1.59 m) & slow cloth (~0.42 m), both stop before foot rail.
    const ShotInput roll{0, 0.0, 0.50, 0.0, 0.40, 0.0};
    const ShotRecord r_fast = sim_fast.simulate_shot(st, roll);
    const ShotRecord r_slow = sim_slow.simulate_shot(st, roll);

    const double dx_fast = find_stress_ball(r_fast.final_state.balls, 0)->pos.x - (-1.00);
    const double dx_slow = find_stress_ball(r_slow.final_state.balls, 0)->pos.x - (-1.00);
    check(dx_fast > dx_slow * 2.5 &&
          audit_ball_frame(r_fast.final_state.balls, sim_fast.geometry()).all_in_bounds &&
          audit_ball_frame(r_slow.final_state.balls, sim_slow.geometry()).all_in_bounds,
          "Fast cloth (mu_r=0.008) rolls > 2.5x farther than slow cloth (mu_r=0.030) cleanly");
}

// ---------------------------------------------------------------------------
// Test 35: Direct Collision Kernel Momentum & Energy Conservation Laws
// ---------------------------------------------------------------------------
inline void stress_collision_momentum_and_energy_laws(CheckFn check) {
    std::cout << "\n[Test 35] Direct Collision Kernel Momentum & Energy Conservation\n";
    const TableSpec spec;
    const double r = spec.ball_radius;
    const double d = spec.ball_diameter();

    // 35a: Elastic frictionless ball-ball -> exact linear momentum & KE conservation.
    PhysicsConfig elastic_cfg;
    elastic_cfg.e_bb = 1.0;
    elastic_cfg.mu_bb = 0.0;
    double max_p_err = 0.0;
    double max_e_err = 0.0;
    for (int k = 0; k < 36; ++k) {
        const double ang = k * (kTwoPi / 36.0);
        BallState a = make_stress_ball(0, 0.0, 0.0, r);
        BallState b = make_stress_ball(1, d * std::cos(ang), d * std::sin(ang), r);
        a.vel = {3.5 * std::cos(ang + 0.3), 0.0, 3.5 * std::sin(ang + 0.3)};
        b.vel = {-1.2 * std::cos(ang - 0.5), 0.0, -1.2 * std::sin(ang - 0.5)};
        const Vec3 p0 = (a.vel + b.vel) * spec.ball_mass;
        const double e0 = total_kinetic_energy({a, b}, spec);
        resolve_ball_ball_collision(a, b, spec, elastic_cfg);
        const Vec3 p1 = (a.vel + b.vel) * spec.ball_mass;
        const double e1 = total_kinetic_energy({a, b}, spec);
        max_p_err = std::max(max_p_err, (p1 - p0).length());
        max_e_err = std::max(max_e_err, std::abs(e1 - e0));
    }

    // 35b: Standard inelastic + friction ball-ball & cushion -> momentum conserved, energy passive.
    const PhysicsConfig std_cfg;
    double max_std_p_err = 0.0;
    bool all_passive = true;
    for (int k = 0; k < 24; ++k) {
        const double ang = k * (kTwoPi / 24.0);
        BallState a = make_stress_ball(0, 0.0, 0.0, r);
        BallState b = make_stress_ball(1, d * std::cos(ang), d * std::sin(ang), r);
        a.vel = {4.0 * std::cos(ang + 0.4), 0.0, 4.0 * std::sin(ang + 0.4)};
        a.omega = {15.0, 40.0, -25.0};
        const Vec3 p0 = (a.vel + b.vel) * spec.ball_mass;
        const double e0 = total_kinetic_energy({a, b}, spec);
        resolve_ball_ball_collision(a, b, spec, std_cfg);
        const Vec3 p1 = (a.vel + b.vel) * spec.ball_mass;
        const double e1 = total_kinetic_energy({a, b}, spec);
        max_std_p_err = std::max(max_std_p_err, (p1 - p0).length());
        if (e1 > e0 + 1e-10) all_passive = false;

        BallState c = make_stress_ball(2, 0.0, 0.0, r);
        c.vel = {3.0, 0.0, -2.5};
        c.omega = {-20.0, 60.0, 35.0};
        const double ec0 = total_kinetic_energy({c}, spec);
        const double jc = resolve_ball_cushion_collision(c, {0.0, 1.0}, spec, std_cfg);
        const double ec1 = total_kinetic_energy({c}, spec);
        if (jc <= 0.0 || c.vel.z <= 0.0 || ec1 > ec0 + 1e-10) all_passive = false;
    }

    check(max_p_err < 1e-12 && max_e_err < 1e-12,
          "Elastic frictionless ball-ball collision conserves momentum & energy (< 1e-12)");
    check(max_std_p_err < 1e-12 && all_passive,
          "Inelastic frictional ball-ball & cushion collisions conserve XZ momentum and never create energy");
}

// ---------------------------------------------------------------------------
// Test 36: Preview vs Simulate First-Contact & Pocket Prediction Exact Match
// ---------------------------------------------------------------------------
inline void stress_preview_matches_simulate(CheckFn check) {
    std::cout << "\n[Test 36] Preview vs Full Simulate Consistency across 12 Shots\n";
    const Simulator sim;
    const TableState pc = make_rack_preset(sim.spec(), "practice_cuts");

    bool all_match = true;
    for (int k = 0; k < 12; ++k) {
        const ShotInput s{0, -kPi + k * (kTwoPi / 12.0), 3.2, (k % 3 - 1) * 0.3, 0.1, 3.0};
        const PreviewResult pv = sim.preview_shot(pc, s, 2.0);
        const ShotRecord rec = sim.simulate_shot(pc, s);

        int sim_first_id = -1;
        double sim_first_t = -1.0;
        for (const auto& ev : rec.events) {
            if (ev.type == ShotEventType::BallBall && ev.time <= 2.0 + 1e-9 &&
                (ev.ball_a == 0 || ev.ball_b == 0)) {
                sim_first_id = (ev.ball_a == 0) ? ev.ball_b : ev.ball_a;
                sim_first_t = ev.time;
                break;
            }
        }
        if (pv.first_contact_ball_id != sim_first_id) all_match = false;
        if (sim_first_id >= 0 && std::abs(pv.first_contact_time - sim_first_t) > 1e-9) all_match = false;

        std::size_t sim_pockets_in_window = 0;
        for (const auto& ev : rec.events) {
            if (ev.type == ShotEventType::BallPocketed && ev.time <= 2.0 + 1e-9) {
                ++sim_pockets_in_window;
            }
        }
        if (pv.pocketed_balls.size() != sim_pockets_in_window) all_match = false;
    }
    check(all_match, "preview_shot matches simulate_shot 100% on first-contact ID/time and pockets");
}

// ---------------------------------------------------------------------------
// Test 37: ShotRecord::sample_at Boundary & Pocket-Crossing Safety
// ---------------------------------------------------------------------------
inline void stress_sample_at_boundaries(CheckFn check) {
    std::cout << "\n[Test 37] ShotRecord::sample_at Boundary & Pocket-Crossing Interpolation\n";
    const Simulator sim;
    const TableState sb = make_rack_preset(sim.spec(), "sandbox_two_ball");
    const ShotRecord rec = sim.simulate_shot(sb, ShotInput{0, deg_to_rad(45.0), 3.0, 0.2, 0.2, 0.0});

    bool ok = true;
    const FrameSample s_neg = rec.sample_at(-1.0);
    const FrameSample s_end = rec.sample_at(rec.duration + 5.0);
    if (s_neg.time != 0.0 || std::abs(s_end.time - rec.duration) > 1e-9) ok = false;

    for (int k = 0; k <= 50; ++k) {
        const double t = (rec.duration * k) / 50.0;
        const FrameSample fs = rec.sample_at(t);
        for (const auto& b : fs.balls) {
            if (!b.pos.is_finite() || std::abs(b.quat.length() - 1.0) > 1e-7) ok = false;
            // Must never float partway between ball_radius and pocket_rest_y.
            const bool on_slate = std::abs(b.pos.y - sim.spec().ball_radius) < 1e-9;
            const bool in_pocket = std::abs(b.pos.y - sim.config().pocket_rest_y) < 1e-9;
            if (!on_slate && !in_pocket) ok = false;
        }
    }
    check(ok, "sample_at() handles negative/past-end times and discrete pocket Y transitions cleanly");
}

// ---------------------------------------------------------------------------
// Test 38: 60-Shot Sequential AI Candidate Simulation Throughput Benchmark
// ---------------------------------------------------------------------------
inline void stress_ai_60_candidate_throughput_benchmark(CheckFn check) {
    std::cout << "\n[Test 38] 60-Shot Sequential AI Candidate Throughput Benchmark\n";
    const Simulator sim;
    const TableState mid = make_midgame_bench_state(sim);
    const std::vector<ShotInput> shots = make_ai_60_bench_shots(mid);
    const TableState rack = make_rack_preset(sim.spec(), "chinese_8ball");
    const ShotInput brk{0, 0.008, 10.5, 0.12, 0.15, 2.5};

    // Warmup
    (void)sim.simulate_shot(mid, shots[0]);

    const auto t_brk0 = std::chrono::steady_clock::now();
    const ShotRecord brk_rec = sim.simulate_shot(rack, brk);
    const double brk_ms = std::chrono::duration<double, std::milli>(
                              std::chrono::steady_clock::now() - t_brk0)
                              .count();

    const auto t0 = std::chrono::steady_clock::now();
    bool all_valid = true;
    std::size_t total_events = 0;
    for (const auto& s : shots) {
        const ShotRecord rec = sim.simulate_shot(mid, s);
        total_events += rec.events.size();
        const FrameIntegrity fi = audit_ball_frame(rec.final_state.balls, sim.geometry());
        if (!fi.all_finite || !fi.all_in_bounds) all_valid = false;
    }
    const double total_ms = std::chrono::duration<double, std::milli>(
                                std::chrono::steady_clock::now() - t0)
                                .count();
    const double ms_per_shot = total_ms / static_cast<double>(shots.size());
    const double shots_per_sec = 1000.0 / std::max(1e-6, ms_per_shot);

    std::cout << "    16-ball 10.5 m/s break : " << brk_ms << " ms (" << brk_rec.events.size() << " events)\n"
              << "    AI 60-shot sequential  : " << total_ms << " ms total (" << ms_per_shot
              << " ms/shot, " << shots_per_sec << " shots/s, " << total_events << " events)\n";

    check(all_valid && total_events >= 120,
          "All 60 AI candidate simulations produce valid finite in-bounds states");
    check(ms_per_shot < 3.0 && brk_ms < 8.0,
          "Optimized throughput meets target (< 3.0 ms/shot AI batch & < 8.0 ms 10.5 m/s break)");
}

// ---------------------------------------------------------------------------
// Test 39: 60-Shot Concurrent Multi-Threaded AI Candidate Thread-Safety & Speed
// ---------------------------------------------------------------------------
inline void stress_ai_60_candidate_concurrent_multithread(CheckFn check) {
    std::cout << "\n[Test 39] 60-Shot Concurrent (4-Thread) AI Candidate Thread-Safety & Speed\n";
    const Simulator sim;
    const TableState mid = make_midgame_bench_state(sim);
    const std::vector<ShotInput> shots = make_ai_60_bench_shots(mid);

    // Sequential reference summaries for bit-identical cross-check.
    std::vector<std::string> seq_summaries(shots.size());
    for (std::size_t i = 0; i < shots.size(); ++i) {
        seq_summaries[i] = to_json_summary(sim.simulate_shot(mid, shots[i]));
    }

    constexpr std::size_t kThreads = 4;
    std::vector<std::string> par_summaries(shots.size());
    const auto t0 = std::chrono::steady_clock::now();
    {
        std::vector<std::thread> workers;
        workers.reserve(kThreads);
        for (std::size_t tid = 0; tid < kThreads; ++tid) {
            workers.emplace_back([&, tid]() {
                for (std::size_t i = tid; i < shots.size(); i += kThreads) {
                    par_summaries[i] = to_json_summary(sim.simulate_shot(mid, shots[i]));
                }
            });
        }
        for (auto& w : workers) w.join();
    }
    const double par_ms = std::chrono::duration<double, std::milli>(
                              std::chrono::steady_clock::now() - t0)
                              .count();

    bool bit_identical = true;
    for (std::size_t i = 0; i < shots.size(); ++i) {
        if (par_summaries[i] != seq_summaries[i]) {
            bit_identical = false;
            break;
        }
    }

    std::cout << "    AI 60-shot concurrent (" << kThreads << " threads): " << par_ms
              << " ms total (" << (par_ms / static_cast<double>(shots.size())) << " ms/shot)\n";
    check(bit_identical,
          "4-thread concurrent simulate_shot() is 100% thread-safe & bit-identical to sequential");
}

inline void run_all_stress_tests(CheckFn check) {
    stress_10_5_mps_break_energy_monotone(check);
    stress_multiball_break_angle_sweep(check);
    stress_cloth_nap_symmetry_and_monotonicity(check);
    stress_cloth_nap_draw_return_drag(check);
    stress_miscue_c1_continuity_full_range(check);
    stress_extreme_thin_cut_85_to_89_deg_cit(check);
    stress_three_ball_frozen_linear_chain(check);
    stress_three_ball_frozen_triangle_cluster(check);
    stress_frozen_ball_cushion_pinch(check);
    stress_corner_pocket_jaw_rattle_high_speed(check);
    stress_side_pocket_rail_hugging_pass(check);
    stress_elevated_masse_72deg_extreme_spin(check);
    stress_pure_spinning_and_zero_vel_backspin(check);
    stress_zero_and_degenerate_inputs(check);
    stress_initial_overlap_recovery(check);
    stress_36_balls_heap_fallback(check);
    stress_extreme_cloth_and_pocket_configs(check);
    stress_collision_momentum_and_energy_laws(check);
    stress_preview_matches_simulate(check);
    stress_sample_at_boundaries(check);
    stress_ai_60_candidate_throughput_benchmark(check);
    stress_ai_60_candidate_concurrent_multithread(check);
}

}  // namespace billiards_stress_tests
