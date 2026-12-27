#include "billiards/simulator.hpp"

#include <algorithm>
#include <cmath>
#include <limits>
#include <utility>
#include <vector>

#include "billiards/collision.hpp"
#include "billiards/cue_impact.hpp"
#include "billiards/motion.hpp"

namespace billiards {

namespace {

enum class ContactKind {
    None,
    BallBall,
    BallSegment,
    BallJaw,
};

struct EarliestContact {
    ContactKind kind = ContactKind::None;
    double toi = 0.0;
    int a = -1;
    int b = -1;          // ball index (BallBall), segment index (BallSegment), jaw index (BallJaw)
};

// Returns earliest TOI in [0, max_t] for two moving circles of combined radius rad, or -1 if none.
double swept_circle_toi(Vec2 dp, Vec2 dv, double rad, double max_t) noexcept {
    const double c = dot(dp, dp) - rad * rad;
    const double b = dot(dp, dv);
    if (b >= 0.0) return -1.0;  // Separating or parallel.
    if (c <= 0.0) return 0.0;   // Already touching/overlapping and closing.
    const double a = dot(dv, dv);
    if (a <= 1e-18) return -1.0;
    const double disc = b * b - a * c;
    if (disc < 0.0) return -1.0;
    const double t = (-b - std::sqrt(disc)) / a;
    if (t >= 0.0 && t <= max_t) return t;
    return -1.0;
}

// Returns earliest TOI in [0, max_t] for a circle vs inward side of a straight cushion segment.
double swept_segment_toi(Vec2 p, Vec2 v, double r, const CushionSegment& seg, double max_t) noexcept {
    const double v_n = dot(v, seg.normal);
    if (v_n >= 0.0) return -1.0;  // Moving away from or parallel to rail.

    const double d_n = dot(p - seg.a, seg.normal);
    if (d_n < -0.5 * r) return -1.0;  // Already behind pocket opening wall.

    constexpr double kEndEps = 1e-9;
    if (d_n <= r) {
        const double s = dot(p - seg.a, seg.tangent);
        if (s >= -kEndEps && s <= seg.length + kEndEps) return 0.0;
        return -1.0;
    }

    const double t = (r - d_n) / v_n;
    if (t < 0.0 || t > max_t) return -1.0;

    const Vec2 p_hit = p + v * t;
    const double s_hit = dot(p_hit - seg.a, seg.tangent);
    if (s_hit >= -kEndEps && s_hit <= seg.length + kEndEps) return t;
    return -1.0;
}

EarliestContact find_earliest_contact(const std::vector<BallState>& balls,
                                      const TableGeometry& geom,
                                      double max_t) noexcept {
    EarliestContact best;
    best.toi = max_t + 1.0;

    const double r = geom.spec.ball_radius;
    const double d = geom.spec.ball_diameter();
    const std::size_t n = balls.size();

    // Ball-ball contacts.
    for (std::size_t i = 0; i < n; ++i) {
        if (balls[i].state == MotionState::Pocketed) continue;
        const Vec2 pi = balls[i].pos.xz();
        const Vec2 vi = balls[i].vel.xz();
        for (std::size_t j = i + 1; j < n; ++j) {
            if (balls[j].state == MotionState::Pocketed) continue;
            const Vec2 pj = balls[j].pos.xz();
            const Vec2 vj = balls[j].vel.xz();
            if (vi.length_sq() <= 0.0 && vj.length_sq() <= 0.0) continue;
            const double t = swept_circle_toi(pj - pi, vj - vi, d, max_t);
            if (t >= 0.0 && t < best.toi) {
                best.kind = ContactKind::BallBall;
                best.toi = t;
                best.a = static_cast<int>(i);
                best.b = static_cast<int>(j);
            }
        }
    }

    // Ball vs straight segments & jaw arcs.
    for (std::size_t i = 0; i < n; ++i) {
        if (balls[i].state == MotionState::Pocketed) continue;
        const Vec2 p = balls[i].pos.xz();
        const Vec2 v = balls[i].vel.xz();
        if (v.length_sq() <= 0.0) continue;

        for (std::size_t s = 0; s < geom.segments.size(); ++s) {
            const double t = swept_segment_toi(p, v, r, geom.segments[s], max_t);
            if (t >= 0.0 && t < best.toi) {
                best.kind = ContactKind::BallSegment;
                best.toi = t;
                best.a = static_cast<int>(i);
                best.b = static_cast<int>(s);
            }
        }

        for (std::size_t j = 0; j < geom.jaws.size(); ++j) {
            const auto& jaw = geom.jaws[j];
            const double t = swept_circle_toi(p - jaw.center, v, r + jaw.radius, max_t);
            if (t >= 0.0 && t < best.toi) {
                best.kind = ContactKind::BallJaw;
                best.toi = t;
                best.a = static_cast<int>(i);
                best.b = static_cast<int>(j);
            }
        }
    }

    return best;
}

void resolve_static_overlaps(std::vector<BallState>& balls,
                             const TableGeometry& geom) noexcept {
    const double r = geom.spec.ball_radius;
    const double d = geom.spec.ball_diameter();
    const std::size_t n = balls.size();

    for (int iter = 0; iter < 4; ++iter) {
        bool any = false;

        for (std::size_t i = 0; i < n; ++i) {
            if (balls[i].state == MotionState::Pocketed) continue;
            for (std::size_t j = i + 1; j < n; ++j) {
                if (balls[j].state == MotionState::Pocketed) continue;
                const Vec2 dp = balls[j].pos.xz() - balls[i].pos.xz();
                const double dist = dp.length();
                if (dist < d) {
                    const double pen = 0.5 * (d - dist);
                    const Vec2 n2 = (dist > 1e-12) ? (dp / dist) : Vec2{1.0, 0.0};
                    balls[i].pos.x -= n2.x * pen;
                    balls[i].pos.z -= n2.y * pen;
                    balls[j].pos.x += n2.x * pen;
                    balls[j].pos.z += n2.y * pen;
                    any = true;
                }
            }
        }

        for (std::size_t i = 0; i < n; ++i) {
            if (balls[i].state == MotionState::Pocketed) continue;
            Vec2 p = balls[i].pos.xz();

            for (const auto& seg : geom.segments) {
                const double s = dot(p - seg.a, seg.tangent);
                if (s < -1e-9 || s > seg.length + 1e-9) continue;
                const double d_n = dot(p - seg.a, seg.normal);
                if (d_n < r && d_n >= -0.02) {
                    const double pen = r - d_n;
                    p += seg.normal * pen;
                    any = true;
                }
            }

            for (const auto& jaw : geom.jaws) {
                const Vec2 dp = p - jaw.center;
                const double dist = dp.length();
                const double min_d = r + jaw.radius;
                if (dist < min_d) {
                    const Vec2 n2 = (dist > 1e-12) ? (dp / dist) : Vec2{0.0, 1.0};
                    p = jaw.center + n2 * min_d;
                    any = true;
                }
            }

            balls[i].pos.x = p.x;
            balls[i].pos.z = p.y;
        }

        if (!any) break;
    }
}

void check_pocket_drops(std::vector<BallState>& balls,
                        const TableGeometry& geom,
                        const PhysicsConfig& cfg,
                        double sim_time,
                        std::vector<ShotEvent>* events_out,
                        std::vector<PreviewPocketEvent>* preview_pockets_out) {
    for (auto& b : balls) {
        if (b.state == MotionState::Pocketed) continue;
        const Vec2 p = b.pos.xz();
        for (const auto& pocket : geom.pockets) {
            if ((p - pocket.center).length_sq() <= pocket.drop_radius * pocket.drop_radius) {
                const MotionState prev = b.state;
                b.state = MotionState::Pocketed;
                b.pos.y = cfg.pocket_rest_y;
                b.vel = {0.0, 0.0, 0.0};
                b.omega = {0.0, 0.0, 0.0};
                if (events_out != nullptr) {
                    ShotEvent ev;
                    ev.time = sim_time;
                    ev.type = ShotEventType::BallPocketed;
                    ev.ball_a = b.id;
                    ev.pocket_index = pocket.id;
                    ev.pos = b.pos;
                    ev.from_state = prev;
                    ev.to_state = MotionState::Pocketed;
                    events_out->push_back(ev);
                }
                if (preview_pockets_out != nullptr) {
                    preview_pockets_out->push_back({b.id, pocket.id, sim_time});
                }
                break;
            }
        }
    }
}

void advance_all_balls(std::vector<BallState>& balls,
                       double dt,
                       const TableSpec& spec,
                       const PhysicsConfig& cfg,
                       double sim_time,
                       std::vector<MotionState>& prev_states,
                       std::vector<ShotEvent>* events_out) {
    if (dt <= 0.0) return;
    for (std::size_t i = 0; i < balls.size(); ++i) {
        if (balls[i].state == MotionState::Pocketed) continue;
        advance_ball_motion(balls[i], dt, spec, cfg);
        if (events_out != nullptr && balls[i].state != prev_states[i]) {
            ShotEvent ev;
            ev.time = sim_time + dt;
            ev.type = ShotEventType::StateChange;
            ev.ball_a = balls[i].id;
            ev.pos = balls[i].pos;
            ev.from_state = prev_states[i];
            ev.to_state = balls[i].state;
            events_out->push_back(ev);
        }
        prev_states[i] = balls[i].state;
    }
}

bool all_balls_at_rest(const std::vector<BallState>& balls) noexcept {
    for (const auto& b : balls) {
        if (b.state != MotionState::Stationary && b.state != MotionState::Pocketed) {
            return false;
        }
    }
    return true;
}

int find_ball_index_by_id(const std::vector<BallState>& balls, int id) noexcept {
    for (std::size_t i = 0; i < balls.size(); ++i) {
        if (balls[i].id == id) return static_cast<int>(i);
    }
    return -1;
}

// Gauss-Seidel multi-contact relaxation so tightly packed rack breaks propagate momentum cleanly.
void relax_simultaneous_contacts(std::vector<BallState>& balls,
                                 const TableGeometry& geom,
                                 const PhysicsConfig& cfg,
                                 double sim_time,
                                 std::vector<std::pair<int, int>>& emitted_pairs,
                                 std::vector<ShotEvent>* events_out) {
    const double r = geom.spec.ball_radius;
    const double d = geom.spec.ball_diameter();
    const double bb_tol_sq = (d + 2e-5) * (d + 2e-5);
    const std::size_t n = balls.size();

    auto pair_already_emitted = [&](int idx_a, int idx_b) {
        if (idx_a > idx_b) std::swap(idx_a, idx_b);
        for (const auto& p : emitted_pairs) {
            if (p.first == idx_a && p.second == idx_b) return true;
        }
        return false;
    };
    auto mark_pair_emitted = [&](int idx_a, int idx_b) {
        if (idx_a > idx_b) std::swap(idx_a, idx_b);
        emitted_pairs.emplace_back(idx_a, idx_b);
    };

    for (int pass = 0; pass < 8; ++pass) {
        bool resolved_any = false;

        for (std::size_t i = 0; i < n; ++i) {
            if (balls[i].state == MotionState::Pocketed) continue;
            for (std::size_t j = i + 1; j < n; ++j) {
                if (balls[j].state == MotionState::Pocketed) continue;
                const Vec2 dp = balls[j].pos.xz() - balls[i].pos.xz();
                if (dp.length_sq() > bb_tol_sq) continue;
                const double dist = dp.length();
                if (dist <= 1e-12) continue;
                const Vec3 n3{dp.x / dist, 0.0, dp.y / dist};
                if (dot(balls[i].vel - balls[j].vel, n3) <= 1e-6) continue;

                const double j_n = resolve_ball_ball_collision(balls[i], balls[j], geom.spec, cfg);
                if (j_n > 0.0) {
                    resolved_any = true;
                    if (events_out != nullptr && j_n > 1e-5 &&
                        !pair_already_emitted(static_cast<int>(i), static_cast<int>(j))) {
                        ShotEvent ev;
                        ev.time = sim_time;
                        ev.type = ShotEventType::BallBall;
                        ev.ball_a = balls[i].id;
                        ev.ball_b = balls[j].id;
                        ev.pos = (balls[i].pos + balls[j].pos) * 0.5;
                        ev.impulse = j_n;
                        events_out->push_back(ev);
                        mark_pair_emitted(static_cast<int>(i), static_cast<int>(j));
                    }
                }
            }
        }

        for (std::size_t i = 0; i < n; ++i) {
            if (balls[i].state == MotionState::Pocketed) continue;
            const Vec2 p = balls[i].pos.xz();
            for (const auto& seg : geom.segments) {
                const double s = dot(p - seg.a, seg.tangent);
                if (s < -1e-9 || s > seg.length + 1e-9) continue;
                const double d_n = dot(p - seg.a, seg.normal);
                if (d_n >= -0.5 * r && d_n <= r + 2e-5 && dot(balls[i].vel.xz(), seg.normal) < -1e-6) {
                    const double j_n = resolve_ball_cushion_collision(balls[i], seg.normal, geom.spec, cfg);
                    if (j_n > 0.0) resolved_any = true;
                }
            }
            for (const auto& jaw : geom.jaws) {
                const Vec2 dp = p - jaw.center;
                const double max_d = r + jaw.radius + 2e-5;
                if (dp.length_sq() > max_d * max_d) continue;
                const Vec2 n2 = dp.normalized();
                if (n2.length_sq() > 0.5 && dot(balls[i].vel.xz(), n2) < -1e-6) {
                    const double j_n = resolve_ball_cushion_collision(balls[i], n2, geom.spec, cfg);
                    if (j_n > 0.0) resolved_any = true;
                }
            }
        }

        if (!resolved_any) break;
    }
}

}  // namespace

FrameSample ShotRecord::sample_at(double t) const {
    FrameSample out;
    if (samples.empty()) {
        out.time = 0.0;
        out.balls = final_state.balls;
        return out;
    }
    if (t <= samples.front().time || samples.size() == 1) {
        return samples.front();
    }
    if (t >= samples.back().time) {
        return samples.back();
    }

    auto it = std::upper_bound(
        samples.begin(),
        samples.end(),
        t,
        [](double value, const FrameSample& s) { return value < s.time; });
    const std::size_t idx1 = static_cast<std::size_t>(it - samples.begin());
    const FrameSample& s0 = samples[idx1 - 1];
    const FrameSample& s1 = samples[idx1];
    const double span = s1.time - s0.time;
    const double alpha = (span > 1e-12) ? clamp_d((t - s0.time) / span, 0.0, 1.0) : 0.0;

    out.time = t;
    out.balls.resize(s0.balls.size());
    for (std::size_t i = 0; i < s0.balls.size(); ++i) {
        const BallState& b0 = s0.balls[i];
        const BallState& b1 = s1.balls[i];
        BallState bi = b0;
        if (b0.state != b1.state && (b0.state == MotionState::Pocketed || b1.state == MotionState::Pocketed)) {
            // Avoid floating through slate when crossing a pocket event.
            bi = (alpha < 0.5) ? b0 : b1;
        } else {
            bi.pos = lerp(b0.pos, b1.pos, alpha);
            bi.vel = lerp(b0.vel, b1.vel, alpha);
            bi.omega = lerp(b0.omega, b1.omega, alpha);
            bi.quat = Quat::slerp(b0.quat, b1.quat, alpha);
            bi.state = (alpha < 0.5) ? b0.state : b1.state;
        }
        out.balls[i] = bi;
    }
    return out;
}

Simulator::Simulator(const TableSpec& spec, const PhysicsConfig& cfg)
    : spec_(spec), cfg_(cfg), geometry_(build_table_geometry(spec)) {}

void Simulator::set_table_spec(const TableSpec& spec) {
    spec_ = spec;
    geometry_ = build_table_geometry(spec);
}

void Simulator::set_config(const PhysicsConfig& cfg) {
    cfg_ = cfg;
}

ShotRecord Simulator::simulate_shot(const TableState& initial_state, const ShotInput& input) const {
    ShotRecord record;
    std::vector<BallState> balls = initial_state.balls;
    if (balls.empty()) {
        record.final_state.balls = balls;
        return record;
    }

    // Normalize resting states for all non-pocketed balls.
    std::vector<MotionState> prev_states(balls.size(), MotionState::Stationary);
    for (std::size_t i = 0; i < balls.size(); ++i) {
        if (balls[i].state != MotionState::Pocketed) {
            balls[i].pos.y = spec_.ball_radius;
            balls[i].vel.y = 0.0;
            balls[i].state = classify_motion_state(balls[i], spec_, cfg_);
        }
        prev_states[i] = balls[i].state;
    }

    const int cue_idx = find_ball_index_by_id(balls, input.cue_ball_id);
    if (cue_idx >= 0 && balls[cue_idx].state != MotionState::Pocketed) {
        const MotionState before_strike = balls[cue_idx].state;
        const CueStrikeResult strike = apply_cue_strike(balls[cue_idx], spec_, cfg_, input);
        ShotEvent strike_ev;
        strike_ev.time = 0.0;
        strike_ev.type = ShotEventType::CueStrike;
        strike_ev.ball_a = balls[cue_idx].id;
        strike_ev.pos = balls[cue_idx].pos;
        strike_ev.impulse = strike.impulse;
        strike_ev.from_state = before_strike;
        strike_ev.to_state = balls[cue_idx].state;
        strike_ev.miscued = strike.miscued;
        strike_ev.grip_factor = strike.grip_factor;
        record.events.push_back(strike_ev);
        prev_states[cue_idx] = balls[cue_idx].state;
    }

    const double dt_sub = (cfg_.dt_sub > 1e-6) ? cfg_.dt_sub : 0.0005;
    const double sample_dt = (cfg_.sample_rate > 1.0) ? (1.0 / cfg_.sample_rate) : (1.0 / 120.0);
    double next_sample_t = sample_dt;
    double sim_time = 0.0;

    record.samples.push_back({0.0, balls});
    std::vector<std::pair<int, int>> emitted_pairs;
    emitted_pairs.reserve(32);

    while (sim_time + 1e-12 < cfg_.max_time && !all_balls_at_rest(balls)) {
        const double step = std::min(dt_sub, cfg_.max_time - sim_time);
        if (step <= 1e-12) break;
        double remaining = step;
        emitted_pairs.clear();

        int guard = 0;
        constexpr int kMaxEventsPerSubstep = 32;
        while (remaining > 1e-12 && guard < kMaxEventsPerSubstep) {
            const EarliestContact contact = find_earliest_contact(balls, geometry_, remaining);
            if (contact.kind == ContactKind::None) {
                advance_all_balls(balls, remaining, spec_, cfg_, sim_time, prev_states, &record.events);
                sim_time += remaining;
                remaining = 0.0;
                break;
            }

            if (contact.toi > 0.0) {
                advance_all_balls(balls, contact.toi, spec_, cfg_, sim_time, prev_states, &record.events);
                sim_time += contact.toi;
                remaining -= contact.toi;
            }

            // Pocket drop check before secondary jaw impacts at high speed.
            check_pocket_drops(balls, geometry_, cfg_, sim_time, &record.events, nullptr);
            if (balls[contact.a].state == MotionState::Pocketed ||
                (contact.kind == ContactKind::BallBall && balls[contact.b].state == MotionState::Pocketed)) {
                prev_states[contact.a] = balls[contact.a].state;
                if (contact.kind == ContactKind::BallBall) {
                    prev_states[contact.b] = balls[contact.b].state;
                }
                ++guard;
                continue;
            }

            double j_n = 0.0;
            if (contact.kind == ContactKind::BallBall) {
                BallState& ba = balls[contact.a];
                BallState& bb = balls[contact.b];
                j_n = resolve_ball_ball_collision(ba, bb, spec_, cfg_);
                if (j_n > 0.0) {
                    ShotEvent ev;
                    ev.time = sim_time;
                    ev.type = ShotEventType::BallBall;
                    ev.ball_a = ba.id;
                    ev.ball_b = bb.id;
                    ev.pos = (ba.pos + bb.pos) * 0.5;
                    ev.impulse = j_n;
                    record.events.push_back(ev);

                    int ia = contact.a;
                    int ib = contact.b;
                    if (ia > ib) std::swap(ia, ib);
                    emitted_pairs.emplace_back(ia, ib);

                    relax_simultaneous_contacts(balls, geometry_, cfg_, sim_time, emitted_pairs, &record.events);
                    prev_states[contact.a] = ba.state;
                    prev_states[contact.b] = bb.state;
                }
            } else if (contact.kind == ContactKind::BallSegment) {
                BallState& ba = balls[contact.a];
                const auto& seg = geometry_.segments[contact.b];
                j_n = resolve_ball_cushion_collision(ba, seg.normal, spec_, cfg_);
                if (j_n > 0.0) {
                    ShotEvent ev;
                    ev.time = sim_time;
                    ev.type = ShotEventType::BallCushion;
                    ev.ball_a = ba.id;
                    ev.ball_b = seg.id;
                    ev.pos = ba.pos - Vec3{seg.normal.x, 0.0, seg.normal.y} * spec_.ball_radius;
                    ev.impulse = j_n;
                    record.events.push_back(ev);
                    prev_states[contact.a] = ba.state;
                }
            } else if (contact.kind == ContactKind::BallJaw) {
                BallState& ba = balls[contact.a];
                const auto& jaw = geometry_.jaws[contact.b];
                const Vec2 n2 = (ba.pos.xz() - jaw.center).normalized();
                j_n = resolve_ball_cushion_collision(ba, n2, spec_, cfg_);
                if (j_n > 0.0) {
                    ShotEvent ev;
                    ev.time = sim_time;
                    ev.type = ShotEventType::BallJaw;
                    ev.ball_a = ba.id;
                    ev.ball_b = jaw.id;
                    ev.pocket_index = jaw.pocket_index;
                    ev.pos = {jaw.center.x + n2.x * jaw.radius, spec_.ball_radius, jaw.center.y + n2.y * jaw.radius};
                    ev.impulse = j_n;
                    record.events.push_back(ev);
                    prev_states[contact.a] = ba.state;
                }
            }

            if (contact.toi == 0.0 && j_n <= 1e-12) {
                advance_all_balls(balls, remaining, spec_, cfg_, sim_time, prev_states, &record.events);
                sim_time += remaining;
                remaining = 0.0;
                break;
            }
            ++guard;
        }

        if (remaining > 1e-12) {
            advance_all_balls(balls, remaining, spec_, cfg_, sim_time, prev_states, &record.events);
            sim_time += remaining;
        }

        resolve_static_overlaps(balls, geometry_);
        check_pocket_drops(balls, geometry_, cfg_, sim_time, &record.events, nullptr);
        for (std::size_t i = 0; i < balls.size(); ++i) {
            prev_states[i] = balls[i].state;
        }

        if (sim_time + 1e-9 >= next_sample_t) {
            record.samples.push_back({sim_time, balls});
            while (next_sample_t <= sim_time + 1e-9) {
                next_sample_t += sample_dt;
            }
        }
    }

    // Ensure final rest sample and AllRest event are recorded.
    record.duration = sim_time;
    if (record.samples.empty() || std::abs(record.samples.back().time - sim_time) > 1e-9) {
        record.samples.push_back({sim_time, balls});
    }
    ShotEvent rest_ev;
    rest_ev.time = sim_time;
    rest_ev.type = ShotEventType::AllRest;
    record.events.push_back(rest_ev);
    record.final_state.balls = std::move(balls);

    return record;
}

PreviewResult Simulator::preview_shot(const TableState& initial_state,
                                      const ShotInput& input,
                                      double max_time_sec) const {
    PreviewResult preview;
    std::vector<BallState> balls = initial_state.balls;
    const int cue_idx = find_ball_index_by_id(balls, input.cue_ball_id);
    if (cue_idx < 0 || balls[cue_idx].state == MotionState::Pocketed) {
        return preview;
    }

    std::vector<MotionState> prev_states(balls.size(), MotionState::Stationary);
    for (std::size_t i = 0; i < balls.size(); ++i) {
        if (balls[i].state != MotionState::Pocketed) {
            balls[i].pos.y = spec_.ball_radius;
            balls[i].vel.y = 0.0;
            balls[i].state = classify_motion_state(balls[i], spec_, cfg_);
        }
        prev_states[i] = balls[i].state;
    }

    apply_cue_strike(balls[cue_idx], spec_, cfg_, input);
    prev_states[cue_idx] = balls[cue_idx].state;

    const double cap_time = clamp_d(max_time_sec, 0.05, cfg_.max_time);
    const double dt_sub = (cfg_.dt_sub > 1e-6) ? cfg_.dt_sub : 0.0005;
    constexpr double kPointSampleDt = 0.02;
    constexpr double kMinPointDistSq = 0.002 * 0.002;

    auto append_point = [&](std::vector<Vec3>& pts, const Vec3& p) {
        if (pts.empty() || (p - pts.back()).xz_length_sq() >= kMinPointDistSq) {
            pts.push_back(p);
        }
    };

    preview.cue_points.push_back(balls[cue_idx].pos);
    int obj_idx = -1;
    double sim_time = 0.0;
    double next_pt_t = kPointSampleDt;
    std::vector<std::pair<int, int>> emitted_pairs;
    std::vector<PreviewPocketEvent> pocket_events;

    while (sim_time + 1e-12 < cap_time && !all_balls_at_rest(balls)) {
        const double step = std::min(dt_sub, cap_time - sim_time);
        if (step <= 1e-12) break;
        double remaining = step;
        emitted_pairs.clear();

        int guard = 0;
        while (remaining > 1e-12 && guard < 24) {
            const EarliestContact contact = find_earliest_contact(balls, geometry_, remaining);
            if (contact.kind == ContactKind::None) {
                advance_all_balls(balls, remaining, spec_, cfg_, sim_time, prev_states, nullptr);
                sim_time += remaining;
                remaining = 0.0;
                break;
            }

            if (contact.toi > 0.0) {
                advance_all_balls(balls, contact.toi, spec_, cfg_, sim_time, prev_states, nullptr);
                sim_time += contact.toi;
                remaining -= contact.toi;
            }

            check_pocket_drops(balls, geometry_, cfg_, sim_time, nullptr, &pocket_events);
            if (balls[contact.a].state == MotionState::Pocketed ||
                (contact.kind == ContactKind::BallBall && balls[contact.b].state == MotionState::Pocketed)) {
                ++guard;
                continue;
            }

            double j_n = 0.0;
            if (contact.kind == ContactKind::BallBall) {
                if (preview.first_contact_ball_id < 0 &&
                    (contact.a == cue_idx || contact.b == cue_idx)) {
                    obj_idx = (contact.a == cue_idx) ? contact.b : contact.a;
                    preview.first_contact_ball_id = balls[obj_idx].id;
                    preview.first_contact_time = sim_time;
                    preview.ghost_ball_pos = balls[cue_idx].pos;
                    const Vec2 n2 = (balls[obj_idx].pos.xz() - balls[cue_idx].pos.xz()).normalized();
                    const Vec3 t1{-n2.y, 0.0, n2.x};
                    const Vec3 t2{n2.y, 0.0, -n2.x};
                    preview.tangent_dir = (dot(t1, balls[cue_idx].vel) >= 0.0) ? t1 : t2;
                    preview.cue_points.push_back(balls[cue_idx].pos);
                    preview.object_points.push_back(balls[obj_idx].pos);
                }

                j_n = resolve_ball_ball_collision(balls[contact.a], balls[contact.b], spec_, cfg_);
                if (j_n > 0.0) {
                    relax_simultaneous_contacts(balls, geometry_, cfg_, sim_time, emitted_pairs, nullptr);
                }
            } else if (contact.kind == ContactKind::BallSegment) {
                j_n = resolve_ball_cushion_collision(balls[contact.a], geometry_.segments[contact.b].normal, spec_, cfg_);
            } else if (contact.kind == ContactKind::BallJaw) {
                const auto& jaw = geometry_.jaws[contact.b];
                const Vec2 n2 = (balls[contact.a].pos.xz() - jaw.center).normalized();
                j_n = resolve_ball_cushion_collision(balls[contact.a], n2, spec_, cfg_);
            }

            if (contact.toi == 0.0 && j_n <= 1e-12) {
                advance_all_balls(balls, remaining, spec_, cfg_, sim_time, prev_states, nullptr);
                sim_time += remaining;
                remaining = 0.0;
                break;
            }
            ++guard;
        }

        if (remaining > 1e-12) {
            advance_all_balls(balls, remaining, spec_, cfg_, sim_time, prev_states, nullptr);
            sim_time += remaining;
        }

        resolve_static_overlaps(balls, geometry_);
        check_pocket_drops(balls, geometry_, cfg_, sim_time, nullptr, &pocket_events);

        if (sim_time + 1e-9 >= next_pt_t) {
            if (balls[cue_idx].state != MotionState::Pocketed) {
                append_point(preview.cue_points, balls[cue_idx].pos);
            }
            if (obj_idx >= 0 && balls[obj_idx].state != MotionState::Pocketed) {
                append_point(preview.object_points, balls[obj_idx].pos);
            }
            while (next_pt_t <= sim_time + 1e-9) {
                next_pt_t += kPointSampleDt;
            }
        }
    }

    if (balls[cue_idx].state != MotionState::Pocketed) {
        append_point(preview.cue_points, balls[cue_idx].pos);
    }
    if (obj_idx >= 0 && balls[obj_idx].state != MotionState::Pocketed) {
        append_point(preview.object_points, balls[obj_idx].pos);
    }

    for (const auto& pe : pocket_events) {
        if (pe.ball_id == input.cue_ball_id) preview.will_scratch = true;
        if (pe.ball_id == preview.first_contact_ball_id) preview.will_pocket_object = true;
    }
    preview.pocketed_balls = std::move(pocket_events);

    return preview;
}

}  // namespace billiards
