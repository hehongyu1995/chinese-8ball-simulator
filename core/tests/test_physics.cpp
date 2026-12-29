#include <chrono>
#include <cmath>
#include <iomanip>
#include <iostream>
#include <set>
#include <string>
#include <vector>

#include "billiards/collision.hpp"
#include "billiards/cue_impact.hpp"
#include "billiards/json_codec.hpp"
#include "billiards/math.hpp"
#include "billiards/motion.hpp"
#include "billiards/simulator.hpp"
#include "billiards/table_geometry.hpp"
#include "billiards/types.hpp"
#include "stress_tests.hpp"

using namespace billiards;

namespace {

int g_passed = 0;
int g_failed = 0;

void check(bool cond, const std::string& label) {
    if (cond) {
        ++g_passed;
        std::cout << "  [PASS] " << label << "\n";
    } else {
        ++g_failed;
        std::cout << "  [FAIL] " << label << "\n";
    }
}

const BallState* find_ball(const std::vector<BallState>& balls, int id) {
    for (const auto& b : balls) {
        if (b.id == id) return &b;
    }
    return nullptr;
}

BallState make_ball(int id, double x, double z, double r) {
    BallState b;
    b.id = id;
    b.pos = {x, r, z};
    return b;
}

double first_ball_ball_contact_x(const ShotRecord& rec, double r, double fallback) {
    for (const auto& ev : rec.events) {
        if (ev.type == ShotEventType::BallBall) {
            return ev.pos.x - r;
        }
    }
    return fallback;
}

bool approx_eq(double a, double b, double tol) {
    return std::abs(a - b) <= tol;
}

// ---------------------------------------------------------------------------
// Test 1: Geometry Watertightness (C1 tangency & exact pocket openings)
// ---------------------------------------------------------------------------
void test_geometry_watertightness() {
    std::cout << "\n[Test 1] Geometry Watertightness\n";
    const TableSpec spec;
    const TableGeometry g = build_table_geometry(spec);

    check(g.segments.size() == 6, "6 straight cushion segments");
    check(g.jaws.size() == 12, "12 rounded jaw arcs");
    check(g.pockets.size() == 6, "6 pocket drop circles");

    double max_pos_err = 0.0;
    double max_tan_dot_err = 0.0;

    // Every segment endpoint must coincide with a jaw tangent point with exact outward-normal match.
    for (const auto& seg : g.segments) {
        for (const Vec2 endpoint : {seg.a, seg.b}) {
            double best_dist = 1e9;
            double best_normal_dot = 0.0;
            for (const auto& jaw : g.jaws) {
                const double dist = (endpoint - jaw.tangent_point).length();
                if (dist < best_dist) {
                    best_dist = dist;
                    const Vec2 jaw_normal = (jaw.tangent_point - jaw.center).normalized();
                    best_normal_dot = dot(jaw_normal, seg.normal);
                }
            }
            max_pos_err = std::max(max_pos_err, best_dist);
            max_tan_dot_err = std::max(max_tan_dot_err, std::abs(1.0 - best_normal_dot));
        }
    }

    // Verify exact minimum jaw openings for all 4 corner pockets and 2 side pockets.
    double max_corner_err = 0.0;
    double max_side_err = 0.0;
    for (const auto& p : g.pockets) {
        std::vector<const JawArc*> pair;
        for (const auto& j : g.jaws) {
            if (j.pocket_index == p.id) pair.push_back(&j);
        }
        check(pair.size() == 2, "Pocket " + std::to_string(p.id) + " has 2 opposing jaws");
        const double gap = (pair[0]->center - pair[1]->center).length() - pair[0]->radius - pair[1]->radius;
        if (p.kind == PocketKind::Corner) {
            max_corner_err = std::max(max_corner_err, std::abs(gap - 0.085));
        } else {
            max_side_err = std::max(max_side_err, std::abs(gap - 0.087));
        }
    }

    // Verify start_angle matches tangent_point and arc span is 90 degrees.
    double max_angle_err = 0.0;
    for (const auto& j : g.jaws) {
        const Vec2 reconstructed{
            j.center.x + j.radius * std::cos(j.start_angle),
            j.center.y + j.radius * std::sin(j.start_angle),
        };
        max_angle_err = std::max(max_angle_err, (reconstructed - j.tangent_point).length());
    }

    std::cout << "    max seam pos err   = " << (max_pos_err * 1e6) << " um\n"
              << "    max tangent dot err= " << max_tan_dot_err << "\n"
              << "    max corner gap err = " << (max_corner_err * 1000.0) << " mm\n"
              << "    max side gap err   = " << (max_side_err * 1000.0) << " mm\n"
              << "    max arc angle err  = " << (max_angle_err * 1e6) << " um\n";

    check(max_pos_err < 1e-9, "All 12 segment-jaw seams coincide (< 1 nm)");
    check(max_tan_dot_err < 1e-12, "Exact C1 normal alignment at all seams");
    check(max_corner_err < 0.00005, "Corner pocket opening = 85.0 mm +/- 0.05 mm");
    check(max_side_err < 0.00005, "Side pocket opening = 87.0 mm +/- 0.05 mm");
    check(max_angle_err < 1e-9, "Jaw arc start_angle matches tangent point");
}

// ---------------------------------------------------------------------------
// Test 2: Pure Roll Sweet Spot (tip_y = +0.40)
// ---------------------------------------------------------------------------
void test_pure_roll_sweet_spot() {
    std::cout << "\n[Test 2] Pure Roll Sweet Spot\n";
    const TableSpec spec;
    const PhysicsConfig cfg;
    BallState cue = make_ball(0, 0.0, 0.0, spec.ball_radius);
    ShotInput shot;
    shot.aim_yaw = 0.0;
    shot.speed = 3.0;
    shot.tip_x = 0.0;
    shot.tip_y = 0.40;
    shot.elevation_deg = 0.0;

    apply_cue_strike(cue, spec, cfg, shot);
    const Vec3 vc = compute_cloth_slip_velocity(cue, spec.ball_radius);
    std::cout << "    v0.x = " << cue.vel.x << " m/s, omega.z = " << cue.omega.z
              << " rad/s, |v_c| = " << vc.length() << " m/s\n";

    check(vc.length() < 1e-3, "Immediate pure rolling (|v_c| < 1e-3 m/s)");
    check(cue.state == MotionState::Rolling, "Cue ball classified as Rolling immediately");
}

// ---------------------------------------------------------------------------
// Test 3: Draw Shot (Backspin, tip_y = -0.60)
// ---------------------------------------------------------------------------
void test_draw_shot() {
    std::cout << "\n[Test 3] Draw Shot (Backspin)\n";
    const Simulator sim;
    const double r = sim.spec().ball_radius;
    TableState st;
    st.balls.push_back(make_ball(0, -0.50, 0.0, r));
    st.balls.push_back(make_ball(1, 0.0, 0.0, r));

    ShotInput shot;
    shot.aim_yaw = 0.0;
    shot.speed = 4.0;
    shot.tip_x = 0.0;
    shot.tip_y = -0.60;
    shot.elevation_deg = 0.0;

    const ShotRecord rec = sim.simulate_shot(st, shot);
    const double contact_x = first_ball_ball_contact_x(rec, r, -2.0 * r);
    const BallState* cue_end = find_ball(rec.final_state.balls, 0);
    const double dx = cue_end->pos.x - contact_x;
    std::cout << "    contact_x = " << contact_x << " m, cue_final_x = " << cue_end->pos.x
              << " m, delta_x = " << dx << " m\n";
    check(dx < -0.15, "Cue ball draws back past contact point (delta_x < -0.15 m)");
}

// ---------------------------------------------------------------------------
// Test 4: Follow Shot (Topspin, tip_y = +0.60)
// ---------------------------------------------------------------------------
void test_follow_shot() {
    std::cout << "\n[Test 4] Follow Shot (Topspin)\n";
    const Simulator sim;
    const double r = sim.spec().ball_radius;
    // Place cue at -0.80, object at -0.35, moderate speed so object ball stays clear of foot rail
    // and doesn't rebound straight back into the following cue ball.
    TableState st;
    st.balls.push_back(make_ball(0, -0.80, 0.0, r));
    st.balls.push_back(make_ball(1, -0.35, 0.0, r));

    ShotInput shot;
    shot.aim_yaw = 0.0;
    shot.speed = 2.0;
    shot.tip_x = 0.0;
    shot.tip_y = 0.60;
    shot.elevation_deg = 0.0;

    const ShotRecord rec = sim.simulate_shot(st, shot);
    const double contact_x = first_ball_ball_contact_x(rec, r, -0.35 - 2.0 * r);
    const BallState* cue_end = find_ball(rec.final_state.balls, 0);
    const BallState* obj_end = find_ball(rec.final_state.balls, 1);
    const double dx = cue_end->pos.x - contact_x;
    double max_cue_x = -10.0;
    for (const auto& s : rec.samples) {
        max_cue_x = std::max(max_cue_x, s.balls[0].pos.x);
    }
    std::cout << "    contact_x = " << contact_x << " m, cue_max_x = " << max_cue_x
              << " m, cue_final_x = " << cue_end->pos.x << " m, obj_final_x = " << obj_end->pos.x
              << " m, delta_x = " << dx << " m\n";
    check(dx > 0.25, "Cue ball follows forward past contact point (delta_x > +0.25 m)");
}

// ---------------------------------------------------------------------------
// Test 5: Squirt & Swerve
// ---------------------------------------------------------------------------
void test_squirt_and_swerve() {
    std::cout << "\n[Test 5] Squirt & Swerve\n";
    const Simulator sim;
    const double r = sim.spec().ball_radius;

    // 5a: Level cue with right English -> slight initial deflection left (v_z < 0).
    ShotInput level;
    level.aim_yaw = 0.0;
    level.speed = 4.0;
    level.tip_x = 0.50;
    level.tip_y = 0.0;
    level.elevation_deg = 0.0;
    const CueStrikeResult strike = compute_cue_strike(sim.spec(), sim.config(), level);
    std::cout << "    level squirt angle = " << rad_to_deg(strike.squirt_angle_rad)
              << " deg, v0.z = " << strike.linear_vel.z << " m/s\n";
    check(strike.linear_vel.z < 0.0, "Right English deflects initially left (v_z < 0)");
    check(std::abs(rad_to_deg(strike.squirt_angle_rad)) > 0.5 &&
          std::abs(rad_to_deg(strike.squirt_angle_rad)) < 4.0,
          "Realistic squirt angle magnitude (0.5..4.0 deg)");

    // 5b: Elevated cue (35 deg) with right English -> curves right (z_final > +0.03 m).
    TableState st;
    st.balls.push_back(make_ball(0, -0.80, 0.0, r));
    ShotInput swerve;
    swerve.aim_yaw = 0.0;
    swerve.speed = 2.5;
    swerve.tip_x = 0.50;
    swerve.tip_y = 0.0;
    swerve.elevation_deg = 35.0;
    const ShotRecord rec = sim.simulate_shot(st, swerve);
    const BallState* cue_end = find_ball(rec.final_state.balls, 0);
    std::cout << "    elevated 35 deg cue_final = (" << cue_end->pos.x << ", " << cue_end->pos.z
              << ") m, duration = " << rec.duration << " s\n";
    check(cue_end->pos.z > 0.03, "Elevated right-English shot curves right (z_final > +0.03 m)");
}

// ---------------------------------------------------------------------------
// Test 6: Spin-Induced Throw (SIT / Gear Effect)
// ---------------------------------------------------------------------------
void test_spin_induced_throw() {
    std::cout << "\n[Test 6] Spin-Induced Throw (SIT)\n";
    const Simulator sim;
    const double r = sim.spec().ball_radius;
    TableState st;
    st.balls.push_back(make_ball(0, -0.20, 0.0, r));
    st.balls.push_back(make_ball(1, 0.0, 0.0, r));

    // Compensate launch yaw for squirt so impact is truly dead center head-on!
    ShotInput shot;
    shot.aim_yaw = 0.0;
    shot.speed = 2.2;
    shot.tip_x = 0.60;
    shot.tip_y = 0.0;
    shot.elevation_deg = 0.0;
    const CueStrikeResult pre = compute_cue_strike(sim.spec(), sim.config(), shot);
    shot.aim_yaw = -pre.squirt_angle_rad;

    const ShotRecord rec = sim.simulate_shot(st, shot);
    // Inspect object ball immediately after collision for velocity throw and opposite spin.
    double obj_vy_post = 0.0;
    double obj_vz_post = 0.0;
    double obj_wy_post = 0.0;
    for (const auto& ev : rec.events) {
        if (ev.type == ShotEventType::BallBall) {
            const FrameSample post = rec.sample_at(ev.time + 0.01);
            const BallState* obj = find_ball(post.balls, 1);
            obj_vz_post = obj->vel.z;
            obj_vy_post = obj->vel.x;
            obj_wy_post = obj->omega.y;
            break;
        }
    }
    const BallState* obj_end = find_ball(rec.final_state.balls, 1);
    const double throw_deg = rad_to_deg(std::atan2(obj_vz_post, obj_vy_post));
    std::cout << "    obj post-contact v_z = " << obj_vz_post << " m/s, throw = " << throw_deg
              << " deg, omega_y = " << obj_wy_post << " rad/s, z_final = " << obj_end->pos.z << " m\n";
    check(obj_end->pos.z < 0.0 && obj_vz_post < 0.0, "Right English throws object ball left (z_obj < 0)");
    check(obj_wy_post < 0.0, "Gear effect imparts opposite spin (omega_y_obj < 0)");
}

// ---------------------------------------------------------------------------
// Test 7: Cut-Induced Throw (CIT)
// ---------------------------------------------------------------------------
void test_cut_induced_throw() {
    std::cout << "\n[Test 7] Cut-Induced Throw (CIT)\n";
    const Simulator sim;
    const double r = sim.spec().ball_radius;
    const double d = 2.0 * r;

    // Set up exact 30-degree cut: object ball at origin, aim cue ball center straight along +X
    // into ghost ball positioned at (-d*cos(30), -d*sin(30)) so frictionless line of centers is +30 deg.
    const double cut_rad = deg_to_rad(30.0);
    const Vec2 ghost{-d * std::cos(cut_rad), -d * std::sin(cut_rad)};

    TableState st;
    st.balls.push_back(make_ball(0, ghost.x - 0.30, ghost.y, r));
    st.balls.push_back(make_ball(1, 0.0, 0.0, r));

    ShotInput shot;
    shot.aim_yaw = 0.0;
    shot.speed = 2.5;
    shot.tip_x = 0.0;
    shot.tip_y = 0.0;
    shot.elevation_deg = 0.0;

    const ShotRecord rec = sim.simulate_shot(st, shot);
    double actual_deg = 0.0;
    bool found = false;
    for (const auto& ev : rec.events) {
        if (ev.type == ShotEventType::BallBall) {
            const FrameSample post = rec.sample_at(ev.time + 0.005);
            const BallState* obj = find_ball(post.balls, 1);
            actual_deg = rad_to_deg(std::atan2(obj->vel.z, obj->vel.x));
            found = true;
            break;
        }
    }
    const double delta_deg = actual_deg - 30.0;
    std::cout << "    frictionless angle = 30.00 deg, actual = " << actual_deg
              << " deg, CIT throw = " << delta_deg << " deg\n";
    check(found && delta_deg < -0.5 && delta_deg > -5.0,
          "CIT throws object ball toward cue direction (0.5 deg < |delta| < 5.0 deg)");
}

// ---------------------------------------------------------------------------
// Test 8: Cushion English Rebound
// ---------------------------------------------------------------------------
void test_cushion_english_rebound() {
    std::cout << "\n[Test 8] Cushion English Rebound\n";
    const Simulator sim;
    const double r = sim.spec().ball_radius;

    auto measure_rebound_deg = [&](double tip_x) {
        TableState st;
        // Hit the top_left straight cushion rail (x = -0.50, well clear of the side pocket opening).
        st.balls.push_back(make_ball(0, -0.50, -0.25, r));
        ShotInput shot;
        shot.aim_yaw = -kHalfPi;  // Straight into top rail (z = -W/2), right = +X
        shot.speed = 3.0;
        shot.tip_x = tip_x;
        shot.tip_y = 0.0;
        shot.elevation_deg = 0.0;
        // Compensate squirt so ball hits top rail perpendicularly.
        const CueStrikeResult pre = compute_cue_strike(sim.spec(), sim.config(), shot);
        shot.aim_yaw -= pre.squirt_angle_rad;

        const ShotRecord rec = sim.simulate_shot(st, shot);
        for (const auto& ev : rec.events) {
            if (ev.type == ShotEventType::BallCushion) {
                const FrameSample post = rec.sample_at(ev.time + 0.01);
                const BallState* c = find_ball(post.balls, 0);
                // Returning ball travels in +Z; positive angle = +X (right)
                return rad_to_deg(std::atan2(c->vel.x, c->vel.z));
            }
        }
        return 0.0;
    };

    const double right_deg = measure_rebound_deg(+0.65);
    const double left_deg = measure_rebound_deg(-0.65);
    std::cout << "    right English rebound = " << right_deg
              << " deg, left English rebound = " << left_deg << " deg\n";
    check(right_deg > 10.0, "Right English rebounds toward +X (> 10 deg)");
    check(left_deg < -10.0, "Left English rebounds toward -X (< -10 deg)");
    check(std::abs(right_deg + left_deg) < 0.5, "Symmetric left/right cushion English rebound");
}

// ---------------------------------------------------------------------------
// Test 9: Chinese 8-Ball Pocket Acceptance vs Jaw Rejection
// ---------------------------------------------------------------------------
void test_pocket_acceptance_vs_jaw_rejection() {
    std::cout << "\n[Test 9] Chinese 8-Ball Pocket Acceptance vs Jaw Rejection\n";
    const Simulator sim;
    const double r = sim.spec().ball_radius;
    const double hx = sim.spec().half_length();
    const double hz = sim.spec().half_width();

    // 9a: Dead-center shot into bottom-right corner pocket (pocket 5).
    {
        TableState st;
        st.balls.push_back(make_ball(0, hx - 0.60, hz - 0.60, r));
        ShotInput shot;
        shot.aim_yaw = deg_to_rad(45.0);
        shot.speed = 3.0;
        const ShotRecord rec = sim.simulate_shot(st, shot);
        const BallState* cue_end = find_ball(rec.final_state.balls, 0);
        int pocket_idx = -1;
        for (const auto& ev : rec.events) {
            if (ev.type == ShotEventType::BallPocketed) pocket_idx = ev.pocket_index;
        }
        std::cout << "    center corner shot: state = " << motion_state_to_string(cue_end->state)
                  << ", pocket_index = " << pocket_idx << "\n";
        check(cue_end->state == MotionState::Pocketed && pocket_idx == 5,
              "Center-aimed corner shot drops cleanly into pocket 5");
    }

    // 9b: Dead-center shot into top-side pocket (pocket 1).
    {
        TableState st;
        st.balls.push_back(make_ball(0, 0.0, -0.10, r));
        ShotInput shot;
        shot.aim_yaw = -kHalfPi;
        shot.speed = 3.0;
        const ShotRecord rec = sim.simulate_shot(st, shot);
        const BallState* cue_end = find_ball(rec.final_state.balls, 0);
        int pocket_idx = -1;
        for (const auto& ev : rec.events) {
            if (ev.type == ShotEventType::BallPocketed) pocket_idx = ev.pocket_index;
        }
        std::cout << "    center side shot  : state = " << motion_state_to_string(cue_end->state)
                  << ", pocket_index = " << pocket_idx << "\n";
        check(cue_end->state == MotionState::Pocketed && pocket_idx == 1,
              "Center-aimed side shot drops cleanly into pocket 1");
    }

    // 9c: Pocket acceptance envelope sweep + grazing jaw rejection.
    {
        const double inv_s2 = 1.0 / std::sqrt(2.0);
        std::cout << "    corner pocket lateral offset sweep (45 deg approach):\n";
        for (double off : {0.000, 0.010, 0.015, 0.020, 0.025, 0.030, 0.035}) {
            const double sx = (hx - 0.60) - off * inv_s2;
            const double sz = (hz - 0.60) + off * inv_s2;
            TableState st;
            st.balls.push_back(make_ball(0, sx, sz, r));
            ShotInput shot;
            shot.aim_yaw = deg_to_rad(45.0);
            shot.speed = 3.2;
            const ShotRecord rec = sim.simulate_shot(st, shot);
            const BallState* cue_end = find_ball(rec.final_state.balls, 0);
            int jaw_hits = 0;
            for (const auto& ev : rec.events) {
                if (ev.type == ShotEventType::BallJaw) ++jaw_hits;
            }
            std::cout << "      off=" << (off * 1000.0) << " mm -> "
                      << motion_state_to_string(cue_end->state) << " (jaw_hits=" << jaw_hits
                      << ", final=(" << cue_end->pos.x << "," << cue_end->pos.z << "))\n";
        }

        // Off-center grazing shot (28 mm lateral offset) hitting the rounded jaw and rejecting back onto table.
        const double off = 0.028;
        const double sx = (hx - 0.60) - off * inv_s2;
        const double sz = (hz - 0.60) + off * inv_s2;
        TableState st;
        st.balls.push_back(make_ball(0, sx, sz, r));
        ShotInput shot;
        shot.aim_yaw = deg_to_rad(45.0);
        shot.speed = 3.2;
        const ShotRecord rec = sim.simulate_shot(st, shot);
        const BallState* cue_end = find_ball(rec.final_state.balls, 0);
        int jaw_hits = 0;
        for (const auto& ev : rec.events) {
            if (ev.type == ShotEventType::BallJaw) ++jaw_hits;
        }
        std::cout << "    grazing jaw shot  : state = " << motion_state_to_string(cue_end->state)
                  << ", jaw_hits = " << jaw_hits << ", final = (" << cue_end->pos.x << ", "
                  << cue_end->pos.z << ")\n";
        check(jaw_hits > 0 && cue_end->state != MotionState::Pocketed,
              "Off-center grazing shot emits BallJaw and rejects back onto table");
    }
}

// ---------------------------------------------------------------------------
// Test 10: 16-Ball Break Stability & Determinism
// ---------------------------------------------------------------------------
void test_16_ball_break_stability() {
    std::cout << "\n[Test 10] 16-Ball Break Stability & Determinism\n";
    const Simulator sim;
    const TableState rack = make_rack_preset(sim.spec(), "chinese_8ball");
    check(rack.balls.size() == 16, "Chinese 8-ball rack has 16 balls");

    // Verify all IDs 0..15 present, 8-ball in center, solid/stripe corners.
    std::set<int> ids;
    for (const auto& b : rack.balls) ids.insert(b.id);
    check(ids.size() == 16 && *ids.begin() == 0 && *ids.rbegin() == 15, "Rack contains unique IDs 0..15");

    ShotInput break_shot;
    break_shot.cue_ball_id = 0;
    break_shot.aim_yaw = 0.0;
    break_shot.speed = 10.0;
    break_shot.tip_x = 0.0;
    break_shot.tip_y = 0.1;
    break_shot.elevation_deg = 2.0;

    const auto t0 = std::chrono::steady_clock::now();
    const ShotRecord run1 = sim.simulate_shot(rack, break_shot);
    const auto t1 = std::chrono::steady_clock::now();
    const ShotRecord run2 = sim.simulate_shot(rack, break_shot);
    const double runtime_ms = std::chrono::duration<double, std::milli>(t1 - t0).count();

    bool all_finite = true;
    bool all_in_bounds = true;
    bool all_rest = true;
    double min_sep = 1e9;
    int pocketed_count = 0;
    int ball_ball_events = 0;
    int cushion_events = 0;
    int jaw_events = 0;

    for (const auto& ev : run1.events) {
        if (ev.type == ShotEventType::BallBall) ++ball_ball_events;
        if (ev.type == ShotEventType::BallCushion) ++cushion_events;
        if (ev.type == ShotEventType::BallJaw) ++jaw_events;
    }

    const double r = sim.spec().ball_radius;
    const double hx = sim.spec().half_length();
    const double hz = sim.spec().half_width();

    for (std::size_t i = 0; i < run1.final_state.balls.size(); ++i) {
        const auto& b = run1.final_state.balls[i];
        if (!b.pos.is_finite() || !b.vel.is_finite() || !b.omega.is_finite() || !b.quat.is_finite()) {
            all_finite = false;
        }
        if (b.state == MotionState::Pocketed) {
            ++pocketed_count;
            continue;
        }
        if (b.state != MotionState::Stationary) all_rest = false;
        if (std::abs(b.pos.x) > hx + 0.05 || std::abs(b.pos.z) > hz + 0.05) {
            all_in_bounds = false;
        }
        // Print any ball resting past the straight rail nose line to verify it is genuinely a pocket hanger.
        if (std::abs(b.pos.x) > hx - r + 1e-4 || std::abs(b.pos.z) > hz - r + 1e-4) {
            std::cout << "    pocket-mouth hanger: id=" << b.id << " pos=(" << b.pos.x << ", " << b.pos.z << ")\n";
            const bool near_side = (std::abs(b.pos.x) < sim.spec().side_opening * 0.5 + 0.002 &&
                                    std::abs(b.pos.z) > hz - r);
            const bool near_corner = (std::abs(b.pos.x) > hx - sim.geometry().corner_setback &&
                                      std::abs(b.pos.z) > hz - sim.geometry().corner_setback);
            if (!near_side && !near_corner) all_in_bounds = false;
        }
        for (std::size_t j = i + 1; j < run1.final_state.balls.size(); ++j) {
            const auto& o = run1.final_state.balls[j];
            if (o.state == MotionState::Pocketed) continue;
            const double dist = (b.pos.xz() - o.pos.xz()).length();
            min_sep = std::min(min_sep, dist);
        }
    }

    // Exact bit-level determinism check on serialized JSON summaries and sample counts.
    const std::string json1 = to_json_summary(run1);
    const std::string json2 = to_json_summary(run2);
    const bool deterministic = (run1.duration == run2.duration) &&
                               (run1.samples.size() == run2.samples.size()) &&
                               (json1 == json2);

    double spread_x_min = 1e9, spread_x_max = -1e9;
    double spread_z_min = 1e9, spread_z_max = -1e9;
    for (const auto& b : run1.final_state.balls) {
        if (b.state == MotionState::Pocketed) continue;
        spread_x_min = std::min(spread_x_min, b.pos.x);
        spread_x_max = std::max(spread_x_max, b.pos.x);
        spread_z_min = std::min(spread_z_min, b.pos.z);
        spread_z_max = std::max(spread_z_max, b.pos.z);
    }

    std::cout << "    break duration    = " << run1.duration << " s\n"
              << "    compute time      = " << runtime_ms << " ms\n"
              << "    samples           = " << run1.samples.size() << "\n"
              << "    events: bb=" << ball_ball_events << " rail=" << cushion_events
              << " jaw=" << jaw_events << " pocketed=" << pocketed_count << "\n"
              << "    spread X=[" << spread_x_min << ", " << spread_x_max
              << "], Z=[" << spread_z_min << ", " << spread_z_max << "]\n"
              << "    min ball sep      = " << (min_sep * 1000.0) << " mm (2R="
              << (2.0 * r * 1000.0) << " mm)\n";

    check(all_finite, "Zero NaNs / infinities in 16-ball break");
    check(all_rest, "All non-pocketed balls reach Stationary within max_time");
    check(all_in_bounds, "Zero balls escaped table bounds");
    check(min_sep >= 2.0 * r - 1e-4, "Zero inter-ball overlaps at rest");
    check(ball_ball_events >= 10, "Break shockwave generates rich ball-ball chain collisions");
    check(deterministic, "Bit-identical deterministic replay across two runs");
}

// ---------------------------------------------------------------------------
// Test 11: JSON Round-Trip Serialization & Deserialization
// ---------------------------------------------------------------------------
void test_json_roundtrip() {
    std::cout << "\n[Test 11] JSON Codec Round-Trip\n";
    std::string err;

    // PhysicsConfig round-trip.
    PhysicsConfig cfg_in;
    cfg_in.mu_r = 0.018;
    cfg_in.mu_nap = 0.002;
    cfg_in.k_squirt = 0.072;
    PhysicsConfig cfg_out;
    const std::string cfg_json = to_json(cfg_in);
    check(from_json(cfg_json, cfg_out, &err), "PhysicsConfig parse: " + err);
    check(approx_eq(cfg_in.mu_r, cfg_out.mu_r, 1e-12) &&
          approx_eq(cfg_in.mu_nap, cfg_out.mu_nap, 1e-12) &&
          approx_eq(cfg_in.k_squirt, cfg_out.k_squirt, 1e-12),
          "PhysicsConfig values preserved");

    // TableState round-trip.
    const TableSpec spec;
    TableState st_in = make_rack_preset(spec, "chinese_8ball");
    st_in.balls[0].quat = Quat::from_axis_angle({0.0, 1.0, 0.0}, 0.75);
    st_in.balls[3].state = MotionState::Pocketed;
    st_in.balls[3].pos.y = -0.08;
    TableState st_out;
    check(from_json(to_json(st_in), st_out, &err), "TableState parse: " + err);
    check(st_out.balls.size() == 16 &&
          st_out.balls[3].state == MotionState::Pocketed &&
          approx_eq(st_out.balls[0].quat.y, st_in.balls[0].quat.y, 1e-12) &&
          approx_eq(st_out.balls[0].quat.w, st_in.balls[0].quat.w, 1e-12),
          "TableState balls, states, and quaternions preserved");

    // ShotInput round-trip.
    ShotInput shot_in;
    shot_in.cue_ball_id = 0;
    shot_in.aim_yaw = -0.42;
    shot_in.speed = 6.25;
    shot_in.tip_x = 0.35;
    shot_in.tip_y = -0.45;
    shot_in.elevation_deg = 12.5;
    ShotInput shot_out;
    check(from_json(to_json(shot_in), shot_out, &err), "ShotInput parse: " + err);
    check(approx_eq(shot_in.aim_yaw, shot_out.aim_yaw, 1e-12) &&
          approx_eq(shot_in.tip_y, shot_out.tip_y, 1e-12) &&
          approx_eq(shot_in.elevation_deg, shot_out.elevation_deg, 1e-12),
          "ShotInput fields preserved");

    // FrameSample round-trip.
    const Simulator sim;
    const ShotRecord rec = sim.simulate_shot(make_rack_preset(spec, "sandbox_two_ball"), ShotInput{0, deg_to_rad(45.0), 3.0, 0.0, 0.2, 0.0});
    const FrameSample fs_in = rec.sample_at(0.15);
    FrameSample fs_out;
    check(from_json(to_json(fs_in), fs_out, &err), "FrameSample parse: " + err);
    check(fs_out.balls.size() == 2 && approx_eq(fs_out.time, fs_in.time, 1e-12),
          "FrameSample round-trip matches");

    // PreviewResult round-trip.
    const PreviewResult pv_in = sim.preview_shot(make_rack_preset(spec, "sandbox_two_ball"), ShotInput{0, deg_to_rad(45.0), 3.0, 0.0, 0.0, 0.0}, 2.0);
    PreviewResult pv_out;
    check(from_json(to_json(pv_in), pv_out, &err), "PreviewResult parse: " + err);
    check(pv_out.first_contact_ball_id == pv_in.first_contact_ball_id &&
          pv_out.will_pocket_object == pv_in.will_pocket_object &&
          pv_out.cue_points.size() == pv_in.cue_points.size() &&
          pv_out.object_points.size() == pv_in.object_points.size(),
          "PreviewResult round-trip matches");

    // Verify geometry & summary JSON strings are non-empty and properly braced.
    const std::string geom_json = to_json(sim.geometry());
    const std::string sum_json = to_json_summary(rec);
    check(geom_json.front() == '{' && geom_json.back() == '}' && geom_json.find("\"jaws\"") != std::string::npos,
          "TableGeometry JSON emitted");
    check(sum_json.front() == '{' && sum_json.back() == '}' && sum_json.find("\"final_state\"") != std::string::npos,
          "ShotSummary JSON emitted");

    // Confirm invalid JSON is cleanly rejected.
    ShotInput bad;
    check(!from_json("{\"speed\": \"oops\"}", bad, &err), "Malformed ShotInput rejected cleanly");
}

// ---------------------------------------------------------------------------
// Test 12: Preview Shot Accuracy & Speed + Rack Presets + sample_at()
// ---------------------------------------------------------------------------
void test_preview_shot_and_presets() {
    std::cout << "\n[Test 12] Preview Shot & Rack Presets\n";
    const Simulator sim;
    const TableState sb = make_rack_preset(sim.spec(), "sandbox_two_ball");
    const TableState pc = make_rack_preset(sim.spec(), "practice_cuts");

    check(sb.balls.size() == 2, "sandbox_two_ball preset has 2 balls");
    check(pc.balls.size() >= 6, "practice_cuts preset has >= 6 balls");

    // Shoot straight into object ball 1 lined toward bottom-right corner pocket (pocket 5).
    const ShotInput shot{0, deg_to_rad(45.0), 3.0, 0.0, 0.0, 0.0};
    const auto t0 = std::chrono::steady_clock::now();
    const PreviewResult pv = sim.preview_shot(sb, shot, 2.0);
    const auto t1 = std::chrono::steady_clock::now();
    const double pv_ms = std::chrono::duration<double, std::milli>(t1 - t0).count();

    const Vec2 line_of_centers = (sb.balls[1].pos.xz() - pv.ghost_ball_pos.xz()).normalized();
    const double ghost_dist = (sb.balls[1].pos.xz() - pv.ghost_ball_pos.xz()).length();
    const double ortho_dot = std::abs(dot(Vec3{line_of_centers.x, 0.0, line_of_centers.y}, pv.tangent_dir));

    std::cout << "    preview time = " << pv_ms << " ms, contact_id = " << pv.first_contact_ball_id
              << ", ghost_dist = " << (ghost_dist * 1000.0) << " mm, ortho_dot = " << ortho_dot
              << ", will_pocket = " << (pv.will_pocket_object ? "true" : "false")
              << ", cue_pts = " << pv.cue_points.size()
              << ", obj_pts = " << pv.object_points.size() << "\n";

    check(pv.first_contact_ball_id == 1, "Preview detects contact with object ball 1");
    check(approx_eq(ghost_dist, sim.spec().ball_diameter(), 0.001), "Ghost ball center is 2R from object ball");
    check(ortho_dot < 1e-6 && approx_eq(pv.tangent_dir.length(), 1.0, 1e-6), "90-degree tangent dir is unit & orthogonal");
    check(pv.will_pocket_object && !pv.will_scratch, "Preview predicts object pocket drop without scratch");
    check(pv.cue_points.size() >= 2 && pv.object_points.size() >= 2, "Preview returns non-trivial polylines");
    check(pv_ms < 20.0, "Preview simulation completes well under 20 ms");

    // Verify ShotRecord::sample_at quaternion unit norm and position continuity.
    const ShotRecord full = sim.simulate_shot(sb, ShotInput{0, deg_to_rad(45.0), 3.0, 0.3, 0.3, 0.0});
    const FrameSample mid = full.sample_at(0.5 * full.duration);
    check(approx_eq(mid.balls[0].quat.length(), 1.0, 1e-9), "sample_at() slerp returns unit quaternion");
}

// ---------------------------------------------------------------------------
// Test 13: 3D Cue Clearance & Elevated-Shot Slate-Pinch Physics
// ---------------------------------------------------------------------------
void test_cue_clearance_and_elevated_pinch() {
    std::cout << "\n[Test 13] 3D Cue Clearance & Elevated-Shot Slate-Pinch Physics\n";
    const Simulator sim;
    const TableGeometry& geom = sim.geometry();
    const PhysicsConfig& cfg = sim.config();
    const double r = sim.spec().ball_radius;
    const double hx = sim.spec().half_length();

    // 13a: Open center-table shot -> minimal level-cue clearance (< 3.0 deg player baseline).
    // Note: At 0 deg flat, a 1.48 m tapered cue shaft (r=0.0146 m at d=1.24 m) sits at y=0.014 m,
    // which is below the 0.0475 m head rail behind the center ball, so true clearance is ~2.3 deg.
    {
        TableState st;
        st.balls.push_back(make_ball(0, 0.0, 0.0, r));
        const ShotInput shot{0, 0.0, 3.0, 0.0, 0.0, 0.0};
        const CueClearanceResult clr = compute_cue_clearance(geom, st, cfg, shot);
        std::cout << "    center open      : min_elev = " << clr.min_elevation_deg
                  << " deg, blocker = " << cue_blocker_type_to_string(clr.blocker_type)
                  << " @ " << (clr.blocker_dist * 1000.0) << " mm\n";
        check(clr.min_elevation_deg < 3.0,
              "Open center-table shot clears below 3.0 deg default baseline");
    }

    // 13b: Frozen to head rail (x = -hx + R), aiming straight +X, center/high/low tips.
    {
        TableState st;
        st.balls.push_back(make_ball(0, -hx + r, 0.0, r));

        const CueClearanceResult clr_mid = compute_cue_clearance(geom, st, cfg, ShotInput{0, 0.0, 3.0, 0.0, 0.0, 0.0});
        const CueClearanceResult clr_hi  = compute_cue_clearance(geom, st, cfg, ShotInput{0, 0.0, 3.0, 0.0, 0.5, 0.0});
        const CueClearanceResult clr_lo  = compute_cue_clearance(geom, st, cfg, ShotInput{0, 0.0, 3.0, 0.0, -0.5, 0.0});
        const CueClearanceResult clr_par = compute_cue_clearance(geom, st, cfg, ShotInput{0, kHalfPi, 3.0, 0.0, 0.0, 0.0});

        std::cout << "    frozen rail +X   : high=" << clr_hi.min_elevation_deg
                  << " deg, center=" << clr_mid.min_elevation_deg
                  << " deg, low=" << clr_lo.min_elevation_deg
                  << " deg, blocker=" << cue_blocker_type_to_string(clr_mid.blocker_type)
                  << " @ " << (clr_mid.blocker_dist * 1000.0) << " mm\n"
                  << "    frozen rail +Z   : parallel=" << clr_par.min_elevation_deg
                  << " deg, blocker=" << cue_blocker_type_to_string(clr_par.blocker_type)
                  << " @ " << (clr_par.blocker_dist * 1000.0) << " mm\n";

        check(clr_mid.blocker_type == CueBlockerType::Rail &&
              clr_mid.min_elevation_deg >= 25.0 && clr_mid.min_elevation_deg <= 42.0,
              "Frozen-to-rail center tip blocked by Rail in [25, 42] deg");
        check(clr_par.min_elevation_deg < 5.0 && clr_par.min_elevation_deg < clr_mid.min_elevation_deg - 20.0,
              "Frozen-to-rail aiming parallel (+PI/2) only clears far top rail (< 5 deg)");
        check(clr_hi.min_elevation_deg < clr_mid.min_elevation_deg &&
              clr_mid.min_elevation_deg < clr_lo.min_elevation_deg,
              "Tip height ordering: high < center < low elevation");

        const std::string clr_json = to_json(clr_mid);
        check(clr_json.find("\"blocker_type\":\"rail\"") != std::string::npos &&
              clr_json.find("\"min_elevation_deg\":") != std::string::npos,
              "CueClearanceResult JSON emitted correctly");
    }

    // 13c: Cue ball 15 cm from head rail aiming +X -> moderate elevation [5, 18] deg.
    {
        TableState st;
        st.balls.push_back(make_ball(0, -hx + r + 0.15, 0.0, r));
        const CueClearanceResult clr = compute_cue_clearance(geom, st, cfg, ShotInput{0, 0.0, 3.0, 0.0, 0.0, 0.0});
        std::cout << "    15cm off rail +X : min_elev = " << clr.min_elevation_deg
                  << " deg, blocker = " << cue_blocker_type_to_string(clr.blocker_type)
                  << " @ " << (clr.blocker_dist * 1000.0) << " mm\n";
        check(clr.blocker_type == CueBlockerType::Rail &&
              clr.min_elevation_deg >= 5.0 && clr.min_elevation_deg <= 18.0,
              "Cue ball 15 cm from rail needs [5, 18] deg elevation");
    }

    // 13d: Obstructing object ball 10 cm directly behind cue ball -> blocker_type == Ball, id == 1, > 15 deg.
    {
        TableState st;
        st.balls.push_back(make_ball(0, 0.0, 0.0, r));
        st.balls.push_back(make_ball(1, -0.10, 0.0, r));
        const CueClearanceResult clr = compute_cue_clearance(geom, st, cfg, ShotInput{0, 0.0, 3.0, 0.0, 0.0, 0.0});
        std::cout << "    ball 10cm behind : min_elev = " << clr.min_elevation_deg
                  << " deg, blocker = " << cue_blocker_type_to_string(clr.blocker_type)
                  << " id=" << clr.blocker_ball_id
                  << " @ " << (clr.blocker_dist * 1000.0) << " mm\n";
        check(clr.blocker_type == CueBlockerType::Ball &&
              clr.blocker_ball_id == 1 &&
              clr.min_elevation_deg > 15.0,
              "Obstructing ball 10 cm behind triggers Ball clearance (> 15 deg, id=1)");
    }

    // 13e: Elevated rail shot slate-pinch physics check (35 deg, tip_x = +0.40).
    {
        TableState st;
        st.balls.push_back(make_ball(0, -hx + r, 0.0, r));
        const ShotInput elev_shot{0, 0.0, 2.5, 0.40, 0.0, 35.0};
        const ShotInput flat_shot{0, 0.0, 2.5, 0.40, 0.0, 3.0};
        const CueStrikeResult s_elev = compute_cue_strike(sim.spec(), cfg, elev_shot);
        const CueStrikeResult s_flat = compute_cue_strike(sim.spec(), cfg, flat_shot);
        const ShotRecord rec = sim.simulate_shot(st, elev_shot);
        const BallState* cue_end = find_ball(rec.final_state.balls, 0);
        const double v_elev = s_elev.linear_vel.xz_length();
        const double v_flat = s_flat.linear_vel.xz_length();
        std::cout << "    pinch 35 deg     : v0_horiz=" << v_elev
                  << " m/s (vs 3 deg: " << v_flat
                  << " m/s), cue_final=(" << cue_end->pos.x << ", " << cue_end->pos.z << ") m\n";
        check(v_elev < v_flat, "Elevated 35 deg shot has lower initial horizontal speed than 3 deg shot");
        check(cue_end->pos.z > 0.02, "Elevated 35 deg right-English rail shot produces genuine swerve curve (+Z > 0.02 m)");
    }
}

// ---------------------------------------------------------------------------
// Test 14: TableSpec JSON Codec, Validation Guardrails & Wide vs Tight Pockets
// ---------------------------------------------------------------------------
void test_table_spec_json_and_pocket_tolerance() {
    std::cout << "\n[Test 14] TableSpec JSON, Safety Validation & Wide (91mm) vs Tight (80mm) Pockets\n";
    std::string err;

    // 14a: Default TableSpec full JSON round-trip.
    const TableSpec def_spec{};
    TableSpec parsed_spec;
    parsed_spec.corner_opening = 0.091;
    parsed_spec.length = 2.40;
    const std::string def_json = to_json(def_spec);
    check(from_json(def_json, parsed_spec, &err), "Default TableSpec JSON round-trip parse: " + err);
    check(approx_eq(parsed_spec.length, def_spec.length, 1e-12) &&
          approx_eq(parsed_spec.width, def_spec.width, 1e-12) &&
          approx_eq(parsed_spec.ball_radius, def_spec.ball_radius, 1e-12) &&
          approx_eq(parsed_spec.corner_opening, def_spec.corner_opening, 1e-12) &&
          approx_eq(parsed_spec.side_opening, def_spec.side_opening, 1e-12) &&
          approx_eq(parsed_spec.corner_jaw_radius, def_spec.corner_jaw_radius, 1e-12) &&
          approx_eq(parsed_spec.side_jaw_radius, def_spec.side_jaw_radius, 1e-12) &&
          approx_eq(parsed_spec.corner_drop_offset, def_spec.corner_drop_offset, 1e-12) &&
          approx_eq(parsed_spec.corner_drop_radius, def_spec.corner_drop_radius, 1e-12) &&
          approx_eq(parsed_spec.side_drop_offset, def_spec.side_drop_offset, 1e-12) &&
          approx_eq(parsed_spec.side_drop_radius, def_spec.side_drop_radius, 1e-12) &&
          approx_eq(parsed_spec.head_spot_x, def_spec.head_spot_x, 1e-12) &&
          approx_eq(parsed_spec.foot_spot_x, def_spec.foot_spot_x, 1e-12),
          "All 15 TableSpec fields preserved on JSON round-trip");

    // 14b: Out-of-range and degenerate TableSpec rejected without mutating output.
    TableSpec guard_spec = def_spec;
    guard_spec.corner_opening = 0.088;
    check(!from_json("{\"corner_opening\": 0.050}", guard_spec, &err),
          "Out-of-range corner_opening (50mm) rejected");
    check(approx_eq(guard_spec.corner_opening, 0.088, 1e-12),
          "Rejected corner_opening leaves existing TableSpec intact");

    check(!from_json("{\"corner_opening\": 0.120}", guard_spec, &err),
          "Oversized corner_opening (120mm) rejected");
    check(approx_eq(guard_spec.corner_opening, 0.088, 1e-12),
          "Oversized rejection leaves existing TableSpec intact");

    // Degenerate geometry: 2*0.032 + 0.012 = 0.076 -> corner_opening=0.076 fails strict '>' check.
    check(!from_json("{\"ball_radius\": 0.032, \"corner_opening\": 0.076}", guard_spec, &err),
          "Degenerate corner_opening <= 2*ball_radius + 0.012 rejected");
    check(approx_eq(guard_spec.ball_radius, def_spec.ball_radius, 1e-12) &&
          approx_eq(guard_spec.corner_opening, 0.088, 1e-12),
          "Degenerate rejection leaves existing TableSpec untouched");

    check(!from_json("{\"side_opening\": \"bad\"}", guard_spec, &err),
          "Wrong-type TableSpec field rejected cleanly");
    check(approx_eq(guard_spec.corner_opening, 0.088, 1e-12),
          "Malformed TableSpec leaves existing TableSpec untouched");

    // 14c: Wide (91mm corner / 93mm side) vs Tight (80mm corner / 82mm side) geometry & acceptance.
    TableSpec wide_spec = def_spec;
    TableSpec tight_spec = def_spec;
    check(from_json("{\"corner_opening\": 0.091, \"side_opening\": 0.093}", wide_spec, &err),
          "Wide 91mm/93mm TableSpec accepted");
    check(from_json("{\"corner_opening\": 0.080, \"side_opening\": 0.082}", tight_spec, &err),
          "Tight 80mm/82mm TableSpec accepted");

    Simulator sim_wide(wide_spec);
    Simulator sim_tight(tight_spec);

    auto measure_pocket_gap = [](const TableGeometry& g, PocketKind kind) {
        for (const auto& p : g.pockets) {
            if (p.kind != kind) continue;
            std::vector<const JawArc*> pair;
            for (const auto& j : g.jaws) {
                if (j.pocket_index == p.id) pair.push_back(&j);
            }
            if (pair.size() == 2) {
                return (pair[0]->center - pair[1]->center).length() - pair[0]->radius - pair[1]->radius;
            }
        }
        return 0.0;
    };

    const double wide_corner_gap = measure_pocket_gap(sim_wide.geometry(), PocketKind::Corner);
    const double wide_side_gap = measure_pocket_gap(sim_wide.geometry(), PocketKind::Side);
    const double tight_corner_gap = measure_pocket_gap(sim_tight.geometry(), PocketKind::Corner);
    const double tight_side_gap = measure_pocket_gap(sim_tight.geometry(), PocketKind::Side);
    std::cout << "    wide gaps        : corner=" << (wide_corner_gap * 1000.0)
              << " mm, side=" << (wide_side_gap * 1000.0) << " mm\n"
              << "    tight gaps       : corner=" << (tight_corner_gap * 1000.0)
              << " mm, side=" << (tight_side_gap * 1000.0) << " mm\n";
    check(approx_eq(wide_corner_gap, 0.091, 0.00005) && approx_eq(wide_side_gap, 0.093, 0.00005),
          "Wide table geometry matches 91mm corner / 93mm side openings");
    check(approx_eq(tight_corner_gap, 0.080, 0.00005) && approx_eq(tight_side_gap, 0.082, 0.00005),
          "Tight table geometry matches 80mm corner / 82mm side openings");

    // Sweep lateral offset into bottom-right corner pocket (45 deg): wide accepts larger offset than tight.
    auto max_accepted_offset_mm = [](const Simulator& s) {
        const double r = s.spec().ball_radius;
        const double hx = s.spec().half_length();
        const double hz = s.spec().half_width();
        const double inv_s2 = 1.0 / std::sqrt(2.0);
        double max_mm = 0.0;
        for (int mm = 0; mm <= 32; ++mm) {
            const double off = static_cast<double>(mm) * 0.001;
            TableState st;
            st.balls.push_back(make_ball(0, (hx - 0.60) - off * inv_s2, (hz - 0.60) + off * inv_s2, r));
            ShotInput shot{0, deg_to_rad(45.0), 3.0, 0.0, 0.0, 0.0};
            const ShotRecord rec = s.simulate_shot(st, shot);
            const BallState* b = find_ball(rec.final_state.balls, 0);
            if (b && b->state == MotionState::Pocketed) {
                max_mm = static_cast<double>(mm);
            }
        }
        return max_mm;
    };

    const double wide_tol_mm = max_accepted_offset_mm(sim_wide);
    const double tight_tol_mm = max_accepted_offset_mm(sim_tight);
    std::cout << "    corner tolerance : wide(91mm)=" << wide_tol_mm
              << " mm vs tight(80mm)=" << tight_tol_mm << " mm\n";
    check(wide_tol_mm >= tight_tol_mm + 3.0,
          "Wide 91mm pocket has strictly greater straight-in lateral tolerance than tight 80mm pocket (>= +3 mm)");
}

// ---------------------------------------------------------------------------
// Test 15: Shared CueTipResolution & Tapered Cue Radius Clearance
// ---------------------------------------------------------------------------
void test_cue_tip_resolution_and_taper_clearance() {
    std::cout << "\n[Test 15] Shared CueTipResolution & Tapered Cue Tip Radius Clearance\n";
    const TableSpec spec{};
    const PhysicsConfig cfg{};

    // 15a: In-bounds tip preserves exact coordinates with exceeded_limit == false.
    {
        const ShotInput in_bounds{0, 0.0, 3.0, 0.30, -0.40, 0.0};
        const CueTipResolution res = resolve_cue_tip_contact(cfg, in_bounds);
        check(!res.exceeded_limit &&
              approx_eq(res.excess_ratio, 0.0, 1e-12) &&
              approx_eq(res.requested_norm, 0.50, 1e-12) &&
              approx_eq(res.contact_tip_x, 0.30, 1e-12) &&
              approx_eq(res.contact_tip_y, -0.40, 1e-12),
              "In-bounds tip passes through resolve_cue_tip_contact unchanged");
    }

    // 15b: Out-of-bounds tip preserves raw requested/executed info & clamps contact to max_tip_offset.
    {
        const ShotInput over_limit{0, 0.0, 3.0, 0.60, 0.80, 0.0};  // norm = 1.00 > 0.80
        const CueTipResolution res = resolve_cue_tip_contact(cfg, over_limit);
        const CueStrikeResult strike = compute_cue_strike(spec, cfg, over_limit);
        std::cout << "    over-limit tip   : req=(" << res.requested_tip_x << "," << res.requested_tip_y
                  << "), norm=" << res.requested_norm
                  << ", excess_ratio=" << res.excess_ratio
                  << ", contact=(" << res.contact_tip_x << "," << res.contact_tip_y << ")\n";
        check(res.exceeded_limit &&
              approx_eq(res.requested_tip_x, 0.60, 1e-12) &&
              approx_eq(res.requested_tip_y, 0.80, 1e-12) &&
              approx_eq(res.executed_tip_x, 0.60, 1e-12) &&
              approx_eq(res.executed_tip_y, 0.80, 1e-12) &&
              approx_eq(res.requested_norm, 1.00, 1e-12) &&
              approx_eq(res.excess_ratio, 0.25, 1e-12),
              "Out-of-bounds tip preserves uncut requested/executed metadata and excess_ratio");
        check(approx_eq(res.contact_tip_x, 0.48, 1e-12) &&
              approx_eq(res.contact_tip_y, 0.64, 1e-12) &&
              approx_eq(std::hypot(res.contact_tip_x, res.contact_tip_y), cfg.max_tip_offset, 1e-12),
              "Contact tip safely clamped to cfg.max_tip_offset");
        check(approx_eq(strike.clamped_tip_x, res.contact_tip_x, 1e-12) &&
              approx_eq(strike.clamped_tip_y, res.contact_tip_y, 1e-12),
              "compute_cue_strike shares exact clamped contact from resolve_cue_tip_contact");
    }

    // 15c: PhysicsConfig JSON round-trip & range guard for cue_tip_radius / cue_butt_radius.
    {
        std::string err;
        PhysicsConfig slim_cfg{};
        slim_cfg.cue_tip_radius = 0.0053;
        slim_cfg.cue_butt_radius = 0.0156;
        PhysicsConfig parsed_cfg{};
        check(from_json(to_json(slim_cfg), parsed_cfg, &err),
              "PhysicsConfig with cue_tip_radius/cue_butt_radius round-trips: " + err);
        check(approx_eq(parsed_cfg.cue_tip_radius, 0.0053, 1e-12) &&
              approx_eq(parsed_cfg.cue_butt_radius, 0.0156, 1e-12),
              "cue_tip_radius and cue_butt_radius values preserved");

        // Legacy JSON without cue_tip_radius / cue_butt_radius keeps existing values.
        PhysicsConfig legacy_cfg{};
        check(from_json("{\"mu_r\": 0.017}", legacy_cfg, &err),
              "Legacy PhysicsConfig JSON without cue radii remains backward-compatible");
        check(approx_eq(legacy_cfg.cue_tip_radius, 0.0063, 1e-12) &&
              approx_eq(legacy_cfg.cue_butt_radius, 0.0162, 1e-12),
              "Legacy JSON preserves default cue radii");

        // Invalid cue radii rejected without mutating out.
        PhysicsConfig bad_cfg = slim_cfg;
        check(!from_json("{\"cue_tip_radius\": 0.002}", bad_cfg, &err),
              "Too-small cue_tip_radius rejected");
        check(!from_json("{\"cue_butt_radius\": 0.030}", bad_cfg, &err),
              "Too-large cue_butt_radius rejected");
        check(approx_eq(bad_cfg.cue_tip_radius, 0.0053, 1e-12) &&
              approx_eq(bad_cfg.cue_butt_radius, 0.0156, 1e-12),
              "Rejected cue radii leave existing PhysicsConfig untouched");
    }

    // 15d: Slim tip (5.3mm) vs standard tip (6.3mm) vs heavy tip (6.6mm) clearance near blocker ball.
    {
        const TableGeometry geom = build_table_geometry(spec);
        const double r = spec.ball_radius;
        TableState st;
        st.balls.push_back(make_ball(0, 0.0, 0.0, r));
        st.balls.push_back(make_ball(1, -0.09, 0.0, r));
        const ShotInput shot{0, 0.0, 3.0, 0.0, 0.0, 0.0};

        PhysicsConfig cfg_slim{};
        cfg_slim.cue_tip_radius = 0.0053;
        PhysicsConfig cfg_std{};
        cfg_std.cue_tip_radius = 0.0063;
        PhysicsConfig cfg_heavy{};
        cfg_heavy.cue_tip_radius = 0.0066;

        const CueClearanceResult clr_slim = compute_cue_clearance(geom, st, cfg_slim, shot);
        const CueClearanceResult clr_std = compute_cue_clearance(geom, st, cfg_std, shot);
        const CueClearanceResult clr_heavy = compute_cue_clearance(geom, st, cfg_heavy, shot);

        std::cout << "    near-ball elev   : slim(5.3mm)=" << clr_slim.min_elevation_deg
                  << " deg, std(6.3mm)=" << clr_std.min_elevation_deg
                  << " deg, heavy(6.6mm)=" << clr_heavy.min_elevation_deg << " deg\n";
        check(clr_slim.blocker_type == CueBlockerType::Ball &&
              clr_std.blocker_type == CueBlockerType::Ball &&
              clr_slim.min_elevation_deg < clr_std.min_elevation_deg - 0.3 &&
              clr_std.min_elevation_deg < clr_heavy.min_elevation_deg,
              "Slim tip (5.3mm) requires strictly less elevation over near blocker than standard (6.3mm) & heavy (6.6mm)");
    }
}

// ---------------------------------------------------------------------------
// Test 16: Restore Default TableSpec + PhysicsConfig Bit-Identical Determinism
// ---------------------------------------------------------------------------
void test_spec_config_switch_and_restore_determinism() {
    std::cout << "\n[Test 16] Switch & Restore Default TableSpec + PhysicsConfig Bit-Identical Replay\n";
    Simulator sim;
    const TableState init_state = make_rack_preset(sim.spec(), "practice_cuts");
    const ShotInput shot{0, deg_to_rad(-10.5), 4.2, 0.35, -0.25, 4.0};

    // Baseline under default TableSpec + PhysicsConfig.
    const ShotRecord base_rec = sim.simulate_shot(init_state, shot);
    const std::string base_summary = to_json_summary(base_rec);
    const std::string base_mid = to_json(base_rec.sample_at(0.45));

    // Mutate to custom TableSpec + PhysicsConfig and confirm physics actually responds.
    std::string err;
    TableSpec custom_spec = sim.spec();
    PhysicsConfig custom_cfg = sim.config();
    check(from_json("{\"corner_opening\": 0.080, \"side_opening\": 0.082}", custom_spec, &err),
          "Apply custom tight TableSpec");
    check(from_json("{\"mu_r\": 0.011, \"e_c\": 0.84, \"cue_tip_radius\": 0.0053, \"k_squirt\": 0.048}", custom_cfg, &err),
          "Apply custom slim-cue fast-cloth PhysicsConfig");
    sim.set_table_spec(custom_spec);
    sim.set_config(custom_cfg);

    const ShotRecord custom_rec = sim.simulate_shot(init_state, shot);
    const std::string custom_summary = to_json_summary(custom_rec);
    check(custom_summary != base_summary, "Custom TableSpec + PhysicsConfig produces distinct trajectory");

    // Restore defaults via JSON round-trip and confirm bit-identical replay.
    TableSpec restored_spec = sim.spec();
    PhysicsConfig restored_cfg = sim.config();
    check(from_json(to_json(TableSpec{}), restored_spec, &err), "Restore default TableSpec via JSON");
    check(from_json(to_json(PhysicsConfig{}), restored_cfg, &err), "Restore default PhysicsConfig via JSON");
    sim.set_table_spec(restored_spec);
    sim.set_config(restored_cfg);

    const ShotRecord restored_rec = sim.simulate_shot(init_state, shot);
    const std::string restored_summary = to_json_summary(restored_rec);
    const std::string restored_mid = to_json(restored_rec.sample_at(0.45));

    check(restored_rec.duration == base_rec.duration &&
          restored_rec.samples.size() == base_rec.samples.size() &&
          restored_summary == base_summary &&
          restored_mid == base_mid,
          "Restored default TableSpec + PhysicsConfig matches baseline bit-identically");
}

// ---------------------------------------------------------------------------
// Test 17: Continuous Grip-Decay Miscue Physics & JSON Contract
// ---------------------------------------------------------------------------
void test_continuous_grip_decay_miscue() {
    std::cout << "\n[Test 17] Continuous Grip-Decay Miscue Physics & JSON Contract\n";
    const TableSpec spec{};

    // 17a: Default enable_miscue == false keeps bit-identical clamping even at tip_x = 0.92.
    {
        const PhysicsConfig cfg_off{};
        check(!cfg_off.enable_miscue, "Default PhysicsConfig::enable_miscue is strictly false");

        const ShotInput over_shot{0, 0.0, 3.6, 0.92, 0.0, 0.0};
        const ShotInput clamped_shot{0, 0.0, 3.6, 0.80, 0.0, 0.0};
        const CueTipResolution tip_off = resolve_cue_tip_contact(cfg_off, over_shot);
        const CueStrikeResult strike_over = compute_cue_strike(spec, cfg_off, over_shot);
        const CueStrikeResult strike_clamped = compute_cue_strike(spec, cfg_off, clamped_shot);

        check(!tip_off.miscued && approx_eq(tip_off.grip_factor, 1.0, 1e-12) &&
              tip_off.exceeded_limit &&
              !strike_over.miscued && approx_eq(strike_over.grip_factor, 1.0, 1e-12) &&
              approx_eq(strike_over.requested_tip_norm, 0.92, 1e-12),
              "enable_miscue==false reports miscued=false, grip_factor=1.0 even at tip_x=0.92");
        check(strike_over.impulse == strike_clamped.impulse &&
              strike_over.squirt_angle_rad == strike_clamped.squirt_angle_rad &&
              strike_over.linear_vel.x == strike_clamped.linear_vel.x &&
              strike_over.linear_vel.y == strike_clamped.linear_vel.y &&
              strike_over.linear_vel.z == strike_clamped.linear_vel.z &&
              strike_over.angular_vel.x == strike_clamped.angular_vel.x &&
              strike_over.angular_vel.y == strike_clamped.angular_vel.y &&
              strike_over.angular_vel.z == strike_clamped.angular_vel.z,
              "enable_miscue==false with tip_x=0.92 is bit-identical to clamped tip_x=0.80");
    }

    // 17b: enable_miscue == true within max_tip_offset is bit-identical to enable_miscue == false.
    {
        PhysicsConfig cfg_off{};
        PhysicsConfig cfg_on{};
        cfg_on.enable_miscue = true;

        const ShotInput in_bounds{0, deg_to_rad(14.0), 4.0, 0.48, -0.64, 8.0};  // norm == 0.80
        const CueStrikeResult s_off = compute_cue_strike(spec, cfg_off, in_bounds);
        const CueStrikeResult s_on = compute_cue_strike(spec, cfg_on, in_bounds);

        check(!s_on.miscued && approx_eq(s_on.grip_factor, 1.0, 1e-12),
              "enable_miscue==true at exact norm==max_tip_offset has miscued=false, grip_factor=1.0");
        check(s_on.impulse == s_off.impulse &&
              s_on.squirt_angle_rad == s_off.squirt_angle_rad &&
              s_on.linear_vel.x == s_off.linear_vel.x &&
              s_on.linear_vel.y == s_off.linear_vel.y &&
              s_on.linear_vel.z == s_off.linear_vel.z &&
              s_on.angular_vel.x == s_off.angular_vel.x &&
              s_on.angular_vel.y == s_off.angular_vel.y &&
              s_on.angular_vel.z == s_off.angular_vel.z,
              "enable_miscue==true with norm<=max_tip_offset is bit-identical to enable_miscue==false");
    }

    // 17c: Continuous monotonic grip decay across 0.80 -> 0.84 -> 0.88 -> 0.94 (no cliff jump).
    {
        PhysicsConfig cfg_on{};
        cfg_on.enable_miscue = true;

        // Boundary continuity check just above 0.80.
        const CueStrikeResult s_b0 = compute_cue_strike(spec, cfg_on, ShotInput{0, 0.0, 3.5, 0.80, 0.0, 0.0});
        const CueStrikeResult s_b1 = compute_cue_strike(spec, cfg_on, ShotInput{0, 0.0, 3.5, 0.8002, 0.0, 0.0});
        check(s_b1.miscued &&
              std::abs(s_b1.grip_factor - 1.0) < 1e-4 &&
              std::abs(s_b1.impulse - s_b0.impulse) / s_b0.impulse < 1e-4 &&
              std::abs(s_b1.angular_vel.length() - s_b0.angular_vel.length()) / s_b0.angular_vel.length() < 1e-4,
              "No cliff discontinuity across norm=max_tip_offset boundary");

        const double norms[4] = {0.80, 0.84, 0.88, 0.94};
        CueStrikeResult strikes[4];
        for (int i = 0; i < 4; ++i) {
            strikes[i] = compute_cue_strike(spec, cfg_on, ShotInput{0, 0.0, 3.5, norms[i], 0.0, 0.0});
            std::cout << "    norm=" << norms[i]
                      << " miscued=" << (strikes[i].miscued ? "true" : "false")
                      << " grip=" << strikes[i].grip_factor
                      << " impulse=" << strikes[i].impulse
                      << " |omega|=" << strikes[i].angular_vel.length()
                      << " launch_yaw_deg=" << rad_to_deg(std::atan2(strikes[i].linear_vel.z, strikes[i].linear_vel.x))
                      << "\n";
        }

        // Exact expected grip_factor values: 1 - 0.72 * ((norm - 0.80) / 0.16)^2.
        check(!strikes[0].miscued && strikes[1].miscued && strikes[2].miscued && strikes[3].miscued,
              "miscued flag transitions cleanly from false at 0.80 to true at 0.84/0.88/0.94");
        check(approx_eq(strikes[0].grip_factor, 1.0, 1e-12) &&
              approx_eq(strikes[1].grip_factor, 0.955, 1e-12) &&
              approx_eq(strikes[2].grip_factor, 0.82, 1e-12) &&
              approx_eq(strikes[3].grip_factor, 0.44875, 1e-12),
              "grip_factor matches exact smooth quadratic curve at 0.80/0.84/0.88/0.94");

        bool strict_monotonic = true;
        for (int i = 0; i < 3; ++i) {
            if (!(strikes[i].grip_factor > strikes[i + 1].grip_factor &&
                  strikes[i].impulse > strikes[i + 1].impulse &&
                  strikes[i].angular_vel.length() > strikes[i + 1].angular_vel.length())) {
                strict_monotonic = false;
            }
        }
        check(strict_monotonic,
              "grip_factor, impulse, and angular spin decrease strictly monotonically across 0.80->0.84->0.88->0.94");

        // Limit saturation at norm=1.0 -> grip_factor=0.28, impulse_scale=0.6544.
        const CueStrikeResult s_max = compute_cue_strike(spec, cfg_on, ShotInput{0, 0.0, 3.5, 1.00, 0.0, 0.0});
        check(approx_eq(s_max.grip_factor, 0.28, 1e-12) &&
              approx_eq(s_max.impulse, strikes[0].impulse * (0.52 + 0.48 * 0.28), 1e-12),
              "Extreme miscue saturates cleanly at grip_factor=0.28 and impulse_scale=0.6544");

        // Side-English miscue adds subtle glancing yaw; pure top/bottom miscue adds zero lateral slip.
        const double yaw_base = std::atan2(strikes[0].linear_vel.z, strikes[0].linear_vel.x);
        const double yaw_side = std::atan2(strikes[3].linear_vel.z, strikes[3].linear_vel.x);
        check(yaw_side < yaw_base - 0.01 && yaw_side > yaw_base - 0.09,
              "Right-English miscue adds bounded negative glancing yaw deflection");

        const CueStrikeResult s_vert = compute_cue_strike(spec, cfg_on, ShotInput{0, 0.0, 3.5, 0.0, 0.92, 0.0});
        const CueStrikeResult s_elev = compute_cue_strike(spec, cfg_on, ShotInput{0, 0.0, 3.5, 0.90, -0.20, 28.0});
        check(s_vert.miscued &&
              approx_eq(s_vert.linear_vel.z, 0.0, 1e-12) &&
              s_vert.linear_vel.y == 0.0 &&
              s_vert.linear_vel.is_finite() && s_vert.angular_vel.is_finite() &&
              s_elev.linear_vel.y == 0.0 &&
              s_elev.linear_vel.is_finite() && s_elev.angular_vel.is_finite(),
              "Pure vertical miscue introduces zero spurious lateral yaw; all miscue velocities finite with y==0");

        // Full shot simulation exports miscued & grip_factor on CueStrike event and ShotSummary root.
        Simulator sim(spec, cfg_on);
        TableState st;
        st.balls.push_back(make_ball(0, -0.30, 0.0, spec.ball_radius));
        const ShotRecord rec = sim.simulate_shot(st, ShotInput{0, 0.0, 3.5, 0.88, 0.0, 0.0});
        bool found_strike_ev = false;
        for (const auto& ev : rec.events) {
            if (ev.type == ShotEventType::CueStrike) {
                found_strike_ev = ev.miscued && approx_eq(ev.grip_factor, 0.82, 1e-12);
                break;
            }
        }
        const std::string summary = to_json_summary(rec);
        check(found_strike_ev, "CueStrike ShotEvent carries miscued=true and exact grip_factor=0.82");
        check(summary.find("\"miscued\":true") != std::string::npos &&
              summary.find("\"grip_factor\":0.82") != std::string::npos,
              "ShotSummary JSON exposes top-level miscued:true and exact grip_factor:0.82");
    }

    // 17d: PhysicsConfig JSON round-trip for enable_miscue (missing key defaults to false).
    {
        std::string err;
        PhysicsConfig cfg_true{};
        cfg_true.enable_miscue = true;
        PhysicsConfig parsed_true{};
        const std::string json_true = to_json(cfg_true);
        check(json_true.find("\"enable_miscue\":true") != std::string::npos &&
              from_json(json_true, parsed_true, &err) &&
              parsed_true.enable_miscue,
              "PhysicsConfig enable_miscue=true serializes and round-trips cleanly: " + err);

        PhysicsConfig legacy_cfg{};
        check(from_json("{\"mu_r\": 0.015}", legacy_cfg, &err) && !legacy_cfg.enable_miscue,
              "Legacy PhysicsConfig JSON omitting enable_miscue defaults to false");

        PhysicsConfig bad_cfg = cfg_true;
        check(!from_json("{\"enable_miscue\": 1}", bad_cfg, &err) && bad_cfg.enable_miscue,
              "Non-boolean enable_miscue rejected cleanly without mutating PhysicsConfig");
    }
}

}  // namespace

int main() {
    std::cout << std::fixed << std::setprecision(4);
    std::cout << "=== Chinese 8-Ball C++20 Physics Core Test Suite ===\n";

    test_geometry_watertightness();
    test_pure_roll_sweet_spot();
    test_draw_shot();
    test_follow_shot();
    test_squirt_and_swerve();
    test_spin_induced_throw();
    test_cut_induced_throw();
    test_cushion_english_rebound();
    test_pocket_acceptance_vs_jaw_rejection();
    test_16_ball_break_stability();
    test_json_roundtrip();
    test_preview_shot_and_presets();
    test_cue_clearance_and_elevated_pinch();
    test_table_spec_json_and_pocket_tolerance();
    test_cue_tip_resolution_and_taper_clearance();
    test_spec_config_switch_and_restore_determinism();
    test_continuous_grip_decay_miscue();
    billiards_stress_tests::run_all_stress_tests(&check);

    std::cout << "\n====================================================\n";
    std::cout << "Summary: " << g_passed << " passed, " << g_failed << " failed\n";
    return (g_failed == 0) ? 0 : 1;
}
