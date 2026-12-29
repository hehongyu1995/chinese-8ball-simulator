#include "billiards/simulator.hpp"

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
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
    int b = -1;  // ball index (BallBall), segment index (BallSegment), jaw index (BallJaw)
};

// Small-buffer-optimized container avoiding heap allocations in the 16-ball hot loop.
template <typename T, std::size_t StackCap>
class SmallBuf {
public:
    void clear() noexcept {
        size_ = 0;
        if (using_heap_) {
            heap_.clear();
        }
    }

    void resize(std::size_t n) {
        if (n <= StackCap) {
            using_heap_ = false;
            size_ = n;
        } else {
            heap_.resize(n);
            using_heap_ = true;
            size_ = n;
        }
    }

    void resize(std::size_t n, const T& val) {
        if (n <= StackCap) {
            using_heap_ = false;
            size_ = n;
            std::fill_n(stack_.data(), n, val);
        } else {
            heap_.assign(n, val);
            using_heap_ = true;
            size_ = n;
        }
    }

    void push_back(const T& v) {
        if (!using_heap_ && size_ < StackCap) {
            stack_[size_++] = v;
        } else {
            if (!using_heap_) {
                heap_.assign(stack_.data(), stack_.data() + size_);
                using_heap_ = true;
            }
            heap_.push_back(v);
            size_ = heap_.size();
        }
    }

    std::size_t size() const noexcept { return size_; }
    bool empty() const noexcept { return size_ == 0; }
    T* data() noexcept { return using_heap_ ? heap_.data() : stack_.data(); }
    const T* data() const noexcept { return using_heap_ ? heap_.data() : stack_.data(); }
    T& operator[](std::size_t i) noexcept { return data()[i]; }
    const T& operator[](std::size_t i) const noexcept { return data()[i]; }

private:
    std::array<T, StackCap> stack_{};
    std::vector<T> heap_;
    std::size_t size_ = 0;
    bool using_heap_ = false;
};

struct FastSegment {
    double ax = 0.0;
    double az = 0.0;
    double nx = 0.0;
    double nz = 0.0;
    double tx = 0.0;
    double tz = 0.0;
    double length = 0.0;
    int id = 0;
};

struct FastJaw {
    double cx = 0.0;
    double cz = 0.0;
    double radius = 0.0;
    double min_d = 0.0;
    double min_d_sq = 0.0;
    int id = 0;
    int pocket_index = 0;
};

struct FastPocket {
    double cx = 0.0;
    double cz = 0.0;
    double drop_r = 0.0;
    double drop_r_sq = 0.0;
    int id = 0;
};

struct FastTableData {
    double r = 0.0;
    double d = 0.0;
    double d_sq = 0.0;
    SmallBuf<FastSegment, 16> segments;
    SmallBuf<FastJaw, 32> jaws;
    SmallBuf<FastPocket, 16> pockets;

    // Proven safe interior box: any ball center inside [safe_min_x, safe_max_x] x [safe_min_z, safe_max_z]
    // is strictly clear of every cushion segment, jaw circle, and pocket drop circle.
    bool has_safe_box = false;
    double safe_min_x = 0.0;
    double safe_max_x = 0.0;
    double safe_min_z = 0.0;
    double safe_max_z = 0.0;
};

double point_to_box_dist_sq(double px, double pz,
                            double min_x, double max_x,
                            double min_z, double max_z) noexcept {
    const double dx = (px < min_x) ? (min_x - px) : ((px > max_x) ? (px - max_x) : 0.0);
    const double dz = (pz < min_z) ? (min_z - pz) : ((pz > max_z) ? (pz - max_z) : 0.0);
    return dx * dx + dz * dz;
}

FastTableData build_fast_table_data(const TableGeometry& geom) {
    FastTableData fg;
    fg.r = geom.spec.ball_radius;
    fg.d = geom.spec.ball_diameter();
    fg.d_sq = fg.d * fg.d;

    for (const auto& s : geom.segments) {
        fg.segments.push_back({s.a.x, s.a.y, s.normal.x, s.normal.y, s.tangent.x, s.tangent.y, s.length, s.id});
    }
    for (const auto& j : geom.jaws) {
        const double min_d = fg.r + j.radius;
        fg.jaws.push_back({j.center.x, j.center.y, j.radius, min_d, min_d * min_d, j.id, j.pocket_index});
    }
    for (const auto& p : geom.pockets) {
        fg.pockets.push_back({p.center.x, p.center.y, p.drop_radius, p.drop_radius * p.drop_radius, p.id});
    }

    constexpr double kSafeMargin = 1e-5;
    double smin_x = -geom.spec.half_length() + fg.r + kSafeMargin;
    double smax_x = geom.spec.half_length() - fg.r - kSafeMargin;
    double smin_z = -geom.spec.half_width() + fg.r + kSafeMargin;
    double smax_z = geom.spec.half_width() - fg.r - kSafeMargin;

    bool valid = (smin_x < smax_x) && (smin_z < smax_z);

    // Dynamically prove that every segment, jaw, and pocket is strictly outside the safe box.
    if (valid) {
        for (std::size_t i = 0; i < fg.segments.size(); ++i) {
            const FastSegment& seg = fg.segments[i];
            const double cx = (seg.nx >= 0.0) ? smin_x : smax_x;
            const double cz = (seg.nz >= 0.0) ? smin_z : smax_z;
            const double min_dn = (cx - seg.ax) * seg.nx + (cz - seg.az) * seg.nz;
            if (min_dn <= fg.r + 1e-7) {
                valid = false;
                break;
            }
        }
    }
    if (valid) {
        for (std::size_t i = 0; i < fg.jaws.size(); ++i) {
            const FastJaw& jaw = fg.jaws[i];
            const double need = jaw.min_d + 1e-7;
            if (point_to_box_dist_sq(jaw.cx, jaw.cz, smin_x, smax_x, smin_z, smax_z) <= need * need) {
                valid = false;
                break;
            }
        }
    }
    if (valid) {
        for (std::size_t i = 0; i < fg.pockets.size(); ++i) {
            const FastPocket& p = fg.pockets[i];
            const double need = p.drop_r + 1e-7;
            if (point_to_box_dist_sq(p.cx, p.cz, smin_x, smax_x, smin_z, smax_z) <= need * need) {
                valid = false;
                break;
            }
        }
    }

    fg.has_safe_box = valid;
    if (valid) {
        fg.safe_min_x = smin_x;
        fg.safe_max_x = smax_x;
        fg.safe_min_z = smin_z;
        fg.safe_max_z = smax_z;
    }
    return fg;
}

struct SweptBox {
    double min_x = 0.0;
    double max_x = 0.0;
    double min_z = 0.0;
    double max_z = 0.0;
};

struct SimWorkspace {
    SmallBuf<int, 32> active_idx;   // All non-pocketed balls (ascending index order)
    SmallBuf<int, 32> moving_idx;   // Sliding or Rolling balls (ascending index order)
    SmallBuf<int, 32> motion_idx;   // Balls needing advance_ball_motion (ascending index order)
    SmallBuf<uint8_t, 32> is_moving;
    SmallBuf<double, 32> safe_budget;
    SmallBuf<SweptBox, 32> swept_boxes;
    SmallBuf<MotionState, 32> prev_states;
    SmallBuf<std::pair<int, int>, 64> emitted_pairs;
    int spinning_count = 0;

    void init(std::size_t n) {
        is_moving.resize(n, 0);
        safe_budget.resize(n, 0.0);
        swept_boxes.resize(n);
        prev_states.resize(n, MotionState::Stationary);
        active_idx.clear();
        moving_idx.clear();
        motion_idx.clear();
        emitted_pairs.clear();
        spinning_count = 0;
    }

    void rebuild_lists(const std::vector<BallState>& balls) noexcept {
        active_idx.clear();
        moving_idx.clear();
        motion_idx.clear();
        spinning_count = 0;
        const std::size_t n = balls.size();
        uint8_t* mov_flags = is_moving.data();
        for (std::size_t i = 0; i < n; ++i) {
            const BallState& b = balls[i];
            mov_flags[i] = 0;
            if (b.state == MotionState::Pocketed) continue;
            const int idx = static_cast<int>(i);
            active_idx.push_back(idx);
            if (b.state == MotionState::Sliding || b.state == MotionState::Rolling) {
                moving_idx.push_back(idx);
                motion_idx.push_back(idx);
                mov_flags[i] = 1;
            } else if (b.state == MotionState::Spinning) {
                motion_idx.push_back(idx);
                ++spinning_count;
            } else if (b.vel.length_sq() > 0.0 || b.omega.length_sq() > 0.0) {
                // Stationary with tiny unzeroed residual velocity: zero it on next advance_ball_motion.
                motion_idx.push_back(idx);
            }
        }
    }

    bool all_at_rest() const noexcept {
        return moving_idx.empty() && spinning_count == 0;
    }
};

// Returns earliest TOI in [0, max_t] for two moving circles of combined radius rad, or -1 if none.
double swept_circle_toi(Vec2 dp, Vec2 dv, double rad, double max_t) noexcept {
    const double c = dot(dp, dp) - rad * rad;
    const double b = dot(dp, dv);
    if (b >= 0.0) return -1.0;  // Separating or parallel.
    if (c <= 0.0) return 0.0;   // Already touching/overlapping and closing.
    const double a = dot(dv, dv);
    if (a <= 1e-18) return -1.0;

    // Convex parabola early-out: if vertex -b/a > max_t and f(max_t) > 0, no root exists in [0, max_t].
    if (-b > a * max_t) {
        const double f_end = (a * max_t + 2.0 * b) * max_t + c;
        if (f_end > 1e-15) return -1.0;
    }

    const double disc = b * b - a * c;
    if (disc < 0.0) return -1.0;
    const double t = (-b - std::sqrt(disc)) / a;
    if (t >= 0.0 && t <= max_t) return t;
    return -1.0;
}

// Returns earliest TOI in [0, max_t] for a circle vs inward side of a straight cushion segment.
inline double swept_segment_toi(double px, double pz,
                                double vx, double vz,
                                double r,
                                const FastSegment& seg,
                                double max_t) noexcept {
    const double v_n = vx * seg.nx + vz * seg.nz;
    if (v_n >= 0.0) return -1.0;  // Moving away from or parallel to rail.

    const double dx = px - seg.ax;
    const double dz = pz - seg.az;
    const double d_n = dx * seg.nx + dz * seg.nz;
    if (d_n < -0.5 * r) return -1.0;  // Already behind pocket opening wall.

    constexpr double kEndEps = 1e-9;
    if (d_n <= r) {
        const double s = dx * seg.tx + dz * seg.tz;
        if (s >= -kEndEps && s <= seg.length + kEndEps) return 0.0;
        return -1.0;
    }

    const double t = (r - d_n) / v_n;
    if (t < 0.0 || t > max_t) return -1.0;

    const double hit_dx = dx + vx * t;
    const double hit_dz = dz + vz * t;
    const double s_hit = hit_dx * seg.tx + hit_dz * seg.tz;
    if (s_hit >= -kEndEps && s_hit <= seg.length + kEndEps) return t;
    return -1.0;
}

inline bool is_inside_safe_box(double x, double z, const FastTableData& fg) noexcept {
    return x > fg.safe_min_x && x < fg.safe_max_x && z > fg.safe_min_z && z < fg.safe_max_z;
}

// Computes exact conservative per-ball travel budgets guaranteeing zero contacts, zero overlaps,
// and zero pocket drops while each moving ball's cumulative displacement stays below safe_budget[idx].
bool compute_safe_budgets(const std::vector<BallState>& balls,
                          const FastTableData& fg,
                          SimWorkspace& ws,
                          double step) noexcept {
    if (!fg.has_safe_box) return false;

    const std::size_t m_count = ws.moving_idx.size();
    const std::size_t a_count = ws.active_idx.size();
    const int* mov = ws.moving_idx.data();
    const int* act = ws.active_idx.data();
    const uint8_t* mov_flags = ws.is_moving.data();
    double* budgets = ws.safe_budget.data();

    constexpr double kBudgetSafety = 1e-7;

    // 1. Wall / jaw / pocket clearance (fast reject before O(M*N) pair scan).
    for (std::size_t mi = 0; mi < m_count; ++mi) {
        const int i = mov[mi];
        const BallState& bi = balls[i];
        const double wall_clear = std::min(
            std::min(bi.pos.x - fg.safe_min_x, fg.safe_max_x - bi.pos.x),
            std::min(bi.pos.z - fg.safe_min_z, fg.safe_max_z - bi.pos.z));
        const double sweep_l1 = (std::abs(bi.vel.x) + std::abs(bi.vel.z)) * step;
        if (wall_clear <= sweep_l1 + kBudgetSafety) {
            return false;
        }
        budgets[i] = wall_clear;
    }

    // 2. Pairwise ball clearances using L_inf lower-bound filtering to skip sqrt on distant balls.
    const double d = fg.d;
    for (std::size_t mi = 0; mi < m_count; ++mi) {
        const int i = mov[mi];
        const BallState& bi = balls[i];
        const double pix = bi.pos.x;
        const double piz = bi.pos.z;
        double bud = budgets[i];
        const double sweep_l1 = (std::abs(bi.vel.x) + std::abs(bi.vel.z)) * step;

        for (std::size_t aj = 0; aj < a_count; ++aj) {
            const int j = act[aj];
            if (j == i) continue;
            const double dx = balls[j].pos.x - pix;
            const double dz = balls[j].pos.z - piz;
            const double linf = std::max(std::abs(dx), std::abs(dz));
            if (mov_flags[j]) {
                // Moving-vs-moving: split available gap symmetrically (0.5 each).
                if (linf - d >= 2.0 * bud) continue;
                const double dist = std::sqrt(dx * dx + dz * dz);
                const double half_gap = 0.5 * (dist - d);
                if (half_gap < bud) bud = half_gap;
            } else {
                // Moving-vs-stationary/spinning: non-translating ball stays put until contact.
                if (linf - d >= bud) continue;
                const double dist = std::sqrt(dx * dx + dz * dz);
                const double gap = dist - d;
                if (gap < bud) bud = gap;
            }
            if (bud <= sweep_l1 + kBudgetSafety) {
                return false;
            }
        }
        budgets[i] = bud - kBudgetSafety;
    }

    return true;
}

EarliestContact find_earliest_contact_fast(const std::vector<BallState>& balls,
                                           const FastTableData& fg,
                                           SimWorkspace& ws,
                                           double max_t) noexcept {
    EarliestContact best;
    best.toi = max_t + 1.0;

    const std::size_t m_count = ws.moving_idx.size();
    if (m_count == 0) return best;

    const std::size_t a_count = ws.active_idx.size();
    const int* mov = ws.moving_idx.data();
    const int* act = ws.active_idx.data();
    const uint8_t* mov_flags = ws.is_moving.data();
    SweptBox* boxes = ws.swept_boxes.data();

    const double r = fg.r;
    const double d = fg.d;

    // Precompute swept AABBs for moving balls once per query.
    for (std::size_t mi = 0; mi < m_count; ++mi) {
        const int i = mov[mi];
        const BallState& bi = balls[i];
        const double x0 = bi.pos.x;
        const double z0 = bi.pos.z;
        const double x1 = x0 + bi.vel.x * max_t;
        const double z1 = z0 + bi.vel.z * max_t;
        boxes[i] = {
            (x0 < x1) ? x0 : x1,
            (x0 > x1) ? x0 : x1,
            (z0 < z1) ? z0 : z1,
            (z0 > z1) ? z0 : z1,
        };
    }

    // 1. Ball-ball contacts (only pairs with at least one moving ball).
    // Preserves canonical lexicographical tie-breaking on exact equal TOI.
    for (std::size_t mi = 0; mi < m_count; ++mi) {
        const int i = mov[mi];
        const SweptBox& box_i = boxes[i];
        const double exp_min_x = box_i.min_x - d;
        const double exp_max_x = box_i.max_x + d;
        const double exp_min_z = box_i.min_z - d;
        const double exp_max_z = box_i.max_z + d;

        for (std::size_t aj = 0; aj < a_count; ++aj) {
            const int j = act[aj];
            if (mov_flags[j]) {
                if (j <= i) continue;  // Test each moving-moving pair once.
                const SweptBox& box_j = boxes[j];
                if (box_j.max_x < exp_min_x || box_j.min_x > exp_max_x ||
                    box_j.max_z < exp_min_z || box_j.min_z > exp_max_z) {
                    continue;
                }
            } else {
                const Vec3& pj = balls[j].pos;
                if (pj.x < exp_min_x || pj.x > exp_max_x ||
                    pj.z < exp_min_z || pj.z > exp_max_z) {
                    continue;
                }
            }

            // Canonical (a < b) ordering matches original (pj - pi, vj - vi) sign convention.
            const int ca = (i < j) ? i : j;
            const int cb = (i < j) ? j : i;
            const BallState& ba = balls[ca];
            const BallState& bb = balls[cb];
            const double limit = (best.toi < max_t) ? best.toi : max_t;
            const double t = swept_circle_toi(bb.pos.xz() - ba.pos.xz(),
                                              bb.vel.xz() - ba.vel.xz(),
                                              d, limit);
            if (t >= 0.0) {
                if (t < best.toi ||
                    (t == best.toi && (ca < best.a || (ca == best.a && cb < best.b)))) {
                    best.kind = ContactKind::BallBall;
                    best.toi = t;
                    best.a = ca;
                    best.b = cb;
                }
            }
        }
    }

    // 2. Ball vs straight segments & jaw arcs (moving_idx is already in ascending index order).
    const std::size_t num_segs = fg.segments.size();
    const std::size_t num_jaws = fg.jaws.size();
    const FastSegment* segs = fg.segments.data();
    const FastJaw* jaws = fg.jaws.data();

    for (std::size_t mi = 0; mi < m_count; ++mi) {
        const int i = mov[mi];
        const BallState& bi = balls[i];
        const double vx = bi.vel.x;
        const double vz = bi.vel.z;
        if (vx * vx + vz * vz <= 0.0) continue;

        if (fg.has_safe_box) {
            const SweptBox& box_i = boxes[i];
            if (box_i.min_x > fg.safe_min_x && box_i.max_x < fg.safe_max_x &&
                box_i.min_z > fg.safe_min_z && box_i.max_z < fg.safe_max_z) {
                continue;
            }
        }

        const double px = bi.pos.x;
        const double pz = bi.pos.z;

        for (std::size_t s = 0; s < num_segs; ++s) {
            const double limit = (best.toi < max_t) ? best.toi : max_t;
            const double t = swept_segment_toi(px, pz, vx, vz, r, segs[s], limit);
            if (t >= 0.0 && t < best.toi) {
                best.kind = ContactKind::BallSegment;
                best.toi = t;
                best.a = i;
                best.b = static_cast<int>(s);
            }
        }

        for (std::size_t j = 0; j < num_jaws; ++j) {
            const FastJaw& jaw = jaws[j];
            const double limit = (best.toi < max_t) ? best.toi : max_t;
            const double t = swept_circle_toi({px - jaw.cx, pz - jaw.cz}, {vx, vz}, jaw.min_d, limit);
            if (t >= 0.0 && t < best.toi) {
                best.kind = ContactKind::BallJaw;
                best.toi = t;
                best.a = i;
                best.b = static_cast<int>(j);
            }
        }
    }

    return best;
}

// Canonical full static-overlap resolution (returns true if all 4 passes still saw overlaps).
bool resolve_static_overlaps_full(std::vector<BallState>& balls,
                                  const FastTableData& fg,
                                  const SimWorkspace& ws) noexcept {
    const double r = fg.r;
    const double d = fg.d;
    const double d_sq = fg.d_sq;
    const std::size_t a_count = ws.active_idx.size();
    const int* act = ws.active_idx.data();
    const std::size_t num_segs = fg.segments.size();
    const std::size_t num_jaws = fg.jaws.size();
    const FastSegment* segs = fg.segments.data();
    const FastJaw* jaws = fg.jaws.data();

    for (int iter = 0; iter < 4; ++iter) {
        bool any = false;

        for (std::size_t ai = 0; ai < a_count; ++ai) {
            const int i = act[ai];
            for (std::size_t aj = ai + 1; aj < a_count; ++aj) {
                const int j = act[aj];
                const double dpx = balls[j].pos.x - balls[i].pos.x;
                const double dpz = balls[j].pos.z - balls[i].pos.z;
                const double dist_sq = dpx * dpx + dpz * dpz;
                if (dist_sq <= d_sq) {
                    const double dist = std::sqrt(dist_sq);
                    if (dist < d) {
                        const double pen = 0.5 * (d - dist);
                        const double nx = (dist > 1e-12) ? (dpx / dist) : 1.0;
                        const double nz = (dist > 1e-12) ? (dpz / dist) : 0.0;
                        balls[i].pos.x -= nx * pen;
                        balls[i].pos.z -= nz * pen;
                        balls[j].pos.x += nx * pen;
                        balls[j].pos.z += nz * pen;
                        any = true;
                    }
                }
            }
        }

        for (std::size_t ai = 0; ai < a_count; ++ai) {
            const int i = act[ai];
            double px = balls[i].pos.x;
            double pz = balls[i].pos.z;

            if (fg.has_safe_box && is_inside_safe_box(px, pz, fg)) {
                continue;
            }

            for (std::size_t s = 0; s < num_segs; ++s) {
                const FastSegment& seg = segs[s];
                const double dx = px - seg.ax;
                const double dz = pz - seg.az;
                const double s_proj = dx * seg.tx + dz * seg.tz;
                if (s_proj < -1e-9 || s_proj > seg.length + 1e-9) continue;
                const double d_n = dx * seg.nx + dz * seg.nz;
                if (d_n < r && d_n >= -0.02) {
                    const double pen = r - d_n;
                    px += seg.nx * pen;
                    pz += seg.nz * pen;
                    any = true;
                }
            }

            for (std::size_t j = 0; j < num_jaws; ++j) {
                const FastJaw& jaw = jaws[j];
                const double dpx = px - jaw.cx;
                const double dpz = pz - jaw.cz;
                const double dist_sq = dpx * dpx + dpz * dpz;
                if (dist_sq <= jaw.min_d_sq) {
                    const double dist = std::sqrt(dist_sq);
                    if (dist < jaw.min_d) {
                        const double nx = (dist > 1e-12) ? (dpx / dist) : 0.0;
                        const double nz = (dist > 1e-12) ? (dpz / dist) : 1.0;
                        px = jaw.cx + nx * jaw.min_d;
                        pz = jaw.cz + nz * jaw.min_d;
                        any = true;
                    }
                }
            }

            balls[i].pos.x = px;
            balls[i].pos.z = pz;
        }

        if (!any) return false;
    }
    return true;
}

// Fast read-only overlap probe over moving balls; falls back to exact canonical resolver only if triggered.
bool resolve_static_overlaps_fast(std::vector<BallState>& balls,
                                  const FastTableData& fg,
                                  const SimWorkspace& ws,
                                  bool force_full) noexcept {
    if (force_full) {
        return resolve_static_overlaps_full(balls, fg, ws);
    }

    const std::size_t m_count = ws.moving_idx.size();
    const std::size_t a_count = ws.active_idx.size();
    const int* mov = ws.moving_idx.data();
    const int* act = ws.active_idx.data();
    const uint8_t* mov_flags = ws.is_moving.data();

    const double r = fg.r;
    const double d = fg.d;
    const double d_sq = fg.d_sq;
    const std::size_t num_segs = fg.segments.size();
    const std::size_t num_jaws = fg.jaws.size();
    const FastSegment* segs = fg.segments.data();
    const FastJaw* jaws = fg.jaws.data();

    bool found_overlap = false;
    for (std::size_t mi = 0; mi < m_count && !found_overlap; ++mi) {
        const int i = mov[mi];
        const double px = balls[i].pos.x;
        const double pz = balls[i].pos.z;

        for (std::size_t aj = 0; aj < a_count; ++aj) {
            const int j = act[aj];
            if (j == i || (mov_flags[j] && j < i)) continue;
            const double dpx = balls[j].pos.x - px;
            const double dpz = balls[j].pos.z - pz;
            const double dist_sq = dpx * dpx + dpz * dpz;
            if (dist_sq <= d_sq && std::sqrt(dist_sq) < d) {
                found_overlap = true;
                break;
            }
        }
        if (found_overlap) break;

        if (fg.has_safe_box && is_inside_safe_box(px, pz, fg)) {
            continue;
        }

        for (std::size_t s = 0; s < num_segs; ++s) {
            const FastSegment& seg = segs[s];
            const double dx = px - seg.ax;
            const double dz = pz - seg.az;
            const double s_proj = dx * seg.tx + dz * seg.tz;
            if (s_proj < -1e-9 || s_proj > seg.length + 1e-9) continue;
            const double d_n = dx * seg.nx + dz * seg.nz;
            if (d_n < r && d_n >= -0.02) {
                found_overlap = true;
                break;
            }
        }
        if (found_overlap) break;

        for (std::size_t j = 0; j < num_jaws; ++j) {
            const FastJaw& jaw = jaws[j];
            const double dpx = px - jaw.cx;
            const double dpz = pz - jaw.cz;
            const double dist_sq = dpx * dpx + dpz * dpz;
            if (dist_sq <= jaw.min_d_sq && std::sqrt(dist_sq) < jaw.min_d) {
                found_overlap = true;
                break;
            }
        }
    }

    if (found_overlap) {
        return resolve_static_overlaps_full(balls, fg, ws);
    }
    return false;
}

bool check_pocket_drops_fast(std::vector<BallState>& balls,
                             const FastTableData& fg,
                             const PhysicsConfig& cfg,
                             const SimWorkspace& ws,
                             double sim_time,
                             bool check_all_active,
                             std::vector<ShotEvent>* events_out,
                             std::vector<PreviewPocketEvent>* preview_pockets_out) {
    const int* list = check_all_active ? ws.active_idx.data() : ws.moving_idx.data();
    const std::size_t count = check_all_active ? ws.active_idx.size() : ws.moving_idx.size();
    const std::size_t num_pockets = fg.pockets.size();
    const FastPocket* pockets = fg.pockets.data();

    bool any_pocketed = false;
    for (std::size_t k = 0; k < count; ++k) {
        BallState& b = balls[list[k]];
        if (b.state == MotionState::Pocketed) continue;
        const double px = b.pos.x;
        const double pz = b.pos.z;
        if (fg.has_safe_box && is_inside_safe_box(px, pz, fg)) {
            continue;
        }
        for (std::size_t p = 0; p < num_pockets; ++p) {
            const FastPocket& pocket = pockets[p];
            const double dx = px - pocket.cx;
            const double dz = pz - pocket.cz;
            if (dx * dx + dz * dz <= pocket.drop_r_sq) {
                const MotionState prev = b.state;
                b.state = MotionState::Pocketed;
                b.pos.y = cfg.pocket_rest_y;
                b.vel = {0.0, 0.0, 0.0};
                b.omega = {0.0, 0.0, 0.0};
                any_pocketed = true;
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
    return any_pocketed;
}

// Advances only active non-stationary balls in ascending index order.
// Returns true if active/moving/spinning lists need rebuilding.
bool advance_active_balls(std::vector<BallState>& balls,
                          double dt,
                          const TableSpec& spec,
                          const PhysicsConfig& cfg,
                          double sim_time,
                          SimWorkspace& ws,
                          std::vector<ShotEvent>* events_out) {
    if (dt <= 0.0) return false;
    const std::size_t count = ws.motion_idx.size();
    const int* indices = ws.motion_idx.data();
    MotionState* prev_states = ws.prev_states.data();
    bool lists_dirty = false;

    for (std::size_t k = 0; k < count; ++k) {
        const int i = indices[k];
        BallState& b = balls[i];
        if (b.state == MotionState::Pocketed) {
            lists_dirty = true;
            continue;
        }
        const MotionState before = b.state;
        advance_ball_motion(b, dt, spec, cfg);
        if (events_out != nullptr && b.state != prev_states[i]) {
            ShotEvent ev;
            ev.time = sim_time + dt;
            ev.type = ShotEventType::StateChange;
            ev.ball_a = b.id;
            ev.pos = b.pos;
            ev.from_state = prev_states[i];
            ev.to_state = b.state;
            events_out->push_back(ev);
        }
        prev_states[i] = b.state;
        if (b.state == MotionState::Stationary ||
            ((before == MotionState::Sliding || before == MotionState::Rolling) &&
             b.state != MotionState::Sliding && b.state != MotionState::Rolling)) {
            lists_dirty = true;
        }
    }
    return lists_dirty;
}

int find_ball_index_by_id(const std::vector<BallState>& balls, int id) noexcept {
    for (std::size_t i = 0; i < balls.size(); ++i) {
        if (balls[i].id == id) return static_cast<int>(i);
    }
    return -1;
}

// Gauss-Seidel multi-contact relaxation so tightly packed rack breaks propagate momentum cleanly.
void relax_simultaneous_contacts(std::vector<BallState>& balls,
                                 const FastTableData& fg,
                                 const TableSpec& spec,
                                 const PhysicsConfig& cfg,
                                 const SimWorkspace& ws,
                                 double sim_time,
                                 SmallBuf<std::pair<int, int>, 64>& emitted_pairs,
                                 std::vector<ShotEvent>* events_out) {
    const double r = fg.r;
    const double d = fg.d;
    const double bb_tol_sq = (d + 2e-5) * (d + 2e-5);
    const std::size_t a_count = ws.active_idx.size();
    const int* act = ws.active_idx.data();
    const std::size_t num_segs = fg.segments.size();
    const std::size_t num_jaws = fg.jaws.size();
    const FastSegment* segs = fg.segments.data();
    const FastJaw* jaws = fg.jaws.data();

    auto pair_already_emitted = [&](int idx_a, int idx_b) noexcept {
        if (idx_a > idx_b) std::swap(idx_a, idx_b);
        const std::size_t ep_n = emitted_pairs.size();
        const auto* ep = emitted_pairs.data();
        for (std::size_t k = 0; k < ep_n; ++k) {
            if (ep[k].first == idx_a && ep[k].second == idx_b) return true;
        }
        return false;
    };
    auto mark_pair_emitted = [&](int idx_a, int idx_b) {
        if (idx_a > idx_b) std::swap(idx_a, idx_b);
        emitted_pairs.push_back({idx_a, idx_b});
    };

    for (int pass = 0; pass < 8; ++pass) {
        bool resolved_any = false;

        for (std::size_t ai = 0; ai < a_count; ++ai) {
            const int i = act[ai];
            for (std::size_t aj = ai + 1; aj < a_count; ++aj) {
                const int j = act[aj];
                const Vec2 dp = balls[j].pos.xz() - balls[i].pos.xz();
                const double dist_sq = dp.length_sq();
                if (dist_sq > bb_tol_sq) continue;
                const double dist = std::sqrt(dist_sq);
                if (dist <= 1e-12) continue;
                const Vec3 n3{dp.x / dist, 0.0, dp.y / dist};
                if (dot(balls[i].vel - balls[j].vel, n3) <= 1e-6) continue;

                const double j_n = resolve_ball_ball_collision(balls[i], balls[j], spec, cfg);
                if (j_n > 0.0) {
                    resolved_any = true;
                    if (events_out != nullptr && j_n > 1e-5 && !pair_already_emitted(i, j)) {
                        ShotEvent ev;
                        ev.time = sim_time;
                        ev.type = ShotEventType::BallBall;
                        ev.ball_a = balls[i].id;
                        ev.ball_b = balls[j].id;
                        ev.pos = (balls[i].pos + balls[j].pos) * 0.5;
                        ev.impulse = j_n;
                        events_out->push_back(ev);
                        mark_pair_emitted(i, j);
                    }
                }
            }
        }

        for (std::size_t ai = 0; ai < a_count; ++ai) {
            const int i = act[ai];
            const double px = balls[i].pos.x;
            const double pz = balls[i].pos.z;
            if (fg.has_safe_box && is_inside_safe_box(px, pz, fg)) {
                continue;
            }
            for (std::size_t s = 0; s < num_segs; ++s) {
                const FastSegment& seg = segs[s];
                const double dx = px - seg.ax;
                const double dz = pz - seg.az;
                const double s_proj = dx * seg.tx + dz * seg.tz;
                if (s_proj < -1e-9 || s_proj > seg.length + 1e-9) continue;
                const double d_n = dx * seg.nx + dz * seg.nz;
                if (d_n >= -0.5 * r && d_n <= r + 2e-5 &&
                    (balls[i].vel.x * seg.nx + balls[i].vel.z * seg.nz) < -1e-6) {
                    const double j_n = resolve_ball_cushion_collision(balls[i], {seg.nx, seg.nz}, spec, cfg);
                    if (j_n > 0.0) resolved_any = true;
                }
            }
            for (std::size_t j = 0; j < num_jaws; ++j) {
                const FastJaw& jaw = jaws[j];
                const Vec2 dp{px - jaw.cx, pz - jaw.cz};
                const double max_d = jaw.min_d + 2e-5;
                if (dp.length_sq() > max_d * max_d) continue;
                const Vec2 n2 = dp.normalized();
                if (n2.length_sq() > 0.5 && dot(balls[i].vel.xz(), n2) < -1e-6) {
                    const double j_n = resolve_ball_cushion_collision(balls[i], n2, spec, cfg);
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

    const FastTableData fg = build_fast_table_data(geometry_);
    SimWorkspace ws;
    ws.init(balls.size());

    // Normalize resting states for all non-pocketed balls.
    for (std::size_t i = 0; i < balls.size(); ++i) {
        if (balls[i].state != MotionState::Pocketed) {
            balls[i].pos.y = spec_.ball_radius;
            balls[i].vel.y = 0.0;
            balls[i].state = classify_motion_state(balls[i], spec_, cfg_);
        }
        ws.prev_states[i] = balls[i].state;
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
        record.events.reserve(128);
        record.events.push_back(strike_ev);
        ws.prev_states[cue_idx] = balls[cue_idx].state;
    }

    const double dt_sub = (cfg_.dt_sub > 1e-6) ? cfg_.dt_sub : 0.0005;
    const double sample_rate = (cfg_.sample_rate > 1.0) ? cfg_.sample_rate : 120.0;
    const double sample_dt = 1.0 / sample_rate;
    double next_sample_t = sample_dt;
    double sim_time = 0.0;

    const std::size_t est_samples =
        std::min<std::size_t>(static_cast<std::size_t>(std::max(1.0, cfg_.max_time) * sample_rate) + 4, 1024);
    record.samples.reserve(est_samples);
    record.samples.push_back({0.0, balls});

    ws.rebuild_lists(balls);

    bool need_full_overlap_check = true;
    bool need_initial_pocket_check = true;
    bool budget_valid = false;
    int budget_cooldown = 0;

    while (sim_time + 1e-12 < cfg_.max_time && !ws.all_at_rest()) {
        const double step = std::min(dt_sub, cfg_.max_time - sim_time);
        if (step <= 1e-12) break;

        // Safe-flight fast path: when every moving ball has proven clearance from all other balls,
        // rails, jaws, and pockets, skip contact search, overlap scan, and pocket drop scan.
        bool can_fast_flight = !need_full_overlap_check && !need_initial_pocket_check && fg.has_safe_box;
        if (can_fast_flight && !budget_valid) {
            if (budget_cooldown > 0) {
                --budget_cooldown;
                can_fast_flight = false;
            } else if (compute_safe_budgets(balls, fg, ws, step)) {
                budget_valid = true;
            } else {
                budget_cooldown = 6;
                can_fast_flight = false;
            }
        }
        if (can_fast_flight) {
            const std::size_t m_count = ws.moving_idx.size();
            const int* mov = ws.moving_idx.data();
            const double* budgets = ws.safe_budget.data();
            for (std::size_t mi = 0; mi < m_count; ++mi) {
                const int idx = mov[mi];
                const BallState& b = balls[idx];
                const double sweep_l1 = (std::abs(b.vel.x) + std::abs(b.vel.z)) * step;
                if (sweep_l1 >= budgets[idx]) {
                    can_fast_flight = false;
                    budget_valid = false;
                    // Immediately try refreshing budgets in case balls just separated further.
                    if (compute_safe_budgets(balls, fg, ws, step)) {
                        budget_valid = true;
                        can_fast_flight = true;
                    } else {
                        budget_cooldown = 6;
                    }
                    break;
                }
            }
        }

        if (can_fast_flight) {
            const std::size_t count = ws.motion_idx.size();
            const int* indices = ws.motion_idx.data();
            const uint8_t* mov_flags = ws.is_moving.data();
            double* budgets = ws.safe_budget.data();
            MotionState* prev_states = ws.prev_states.data();
            bool lists_dirty = false;
            bool budget_broken = false;

            for (std::size_t k = 0; k < count; ++k) {
                const int i = indices[k];
                BallState& b = balls[i];
                const bool was_moving = (mov_flags[i] != 0);
                const double old_x = b.pos.x;
                const double old_z = b.pos.z;

                advance_ball_motion(b, step, spec_, cfg_);

                if (b.state != prev_states[i]) {
                    ShotEvent ev;
                    ev.time = sim_time + step;
                    ev.type = ShotEventType::StateChange;
                    ev.ball_a = b.id;
                    ev.pos = b.pos;
                    ev.from_state = prev_states[i];
                    ev.to_state = b.state;
                    record.events.push_back(ev);
                    prev_states[i] = b.state;
                }

                if (was_moving) {
                    const double disp_l1 = std::abs(b.pos.x - old_x) + std::abs(b.pos.z - old_z);
                    budgets[i] -= disp_l1;
                    if (budgets[i] <= 0.0) {
                        budget_broken = true;
                    }
                    if (b.state != MotionState::Sliding && b.state != MotionState::Rolling) {
                        lists_dirty = true;
                    }
                } else if (b.state == MotionState::Stationary) {
                    lists_dirty = true;
                }
            }

            sim_time += step;
            if (lists_dirty) {
                ws.rebuild_lists(balls);
            }
            if (budget_broken) {
                budget_valid = false;
                need_full_overlap_check = resolve_static_overlaps_fast(balls, fg, ws, true);
                if (check_pocket_drops_fast(balls, fg, cfg_, ws, sim_time, true, &record.events, nullptr)) {
                    ws.rebuild_lists(balls);
                    for (std::size_t i = 0; i < balls.size(); ++i) {
                        ws.prev_states[i] = balls[i].state;
                    }
                }
            }

            if (sim_time + 1e-9 >= next_sample_t) {
                record.samples.push_back({sim_time, balls});
                while (next_sample_t <= sim_time + 1e-9) {
                    next_sample_t += sample_dt;
                }
            }
            continue;
        }

        // Exact event-driven substep path (near rails, near another ball, or initial substep).
        double remaining = step;
        ws.emitted_pairs.clear();
        bool had_collision = false;
        bool any_ball_stopped = false;

        int guard = 0;
        constexpr int kMaxEventsPerSubstep = 32;
        while (remaining > 1e-12 && guard < kMaxEventsPerSubstep) {
            const EarliestContact contact = find_earliest_contact_fast(balls, fg, ws, remaining);
            if (contact.kind == ContactKind::None) {
                if (advance_active_balls(balls, remaining, spec_, cfg_, sim_time, ws, &record.events)) {
                    ws.rebuild_lists(balls);
                    any_ball_stopped = true;
                }
                sim_time += remaining;
                remaining = 0.0;
                break;
            }

            had_collision = true;
            budget_valid = false;
            budget_cooldown = 0;

            if (contact.toi > 0.0) {
                if (advance_active_balls(balls, contact.toi, spec_, cfg_, sim_time, ws, &record.events)) {
                    ws.rebuild_lists(balls);
                    any_ball_stopped = true;
                }
                sim_time += contact.toi;
                remaining -= contact.toi;
            }

            // Pocket drop check before secondary jaw impacts at high speed.
            if (check_pocket_drops_fast(balls, fg, cfg_, ws, sim_time, true, &record.events, nullptr)) {
                ws.rebuild_lists(balls);
            }
            if (balls[contact.a].state == MotionState::Pocketed ||
                (contact.kind == ContactKind::BallBall && balls[contact.b].state == MotionState::Pocketed)) {
                ws.prev_states[contact.a] = balls[contact.a].state;
                if (contact.kind == ContactKind::BallBall) {
                    ws.prev_states[contact.b] = balls[contact.b].state;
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
                    ws.emitted_pairs.push_back({ia, ib});

                    relax_simultaneous_contacts(balls, fg, spec_, cfg_, ws, sim_time, ws.emitted_pairs, &record.events);
                    ws.prev_states[contact.a] = ba.state;
                    ws.prev_states[contact.b] = bb.state;
                    ws.rebuild_lists(balls);
                }
            } else if (contact.kind == ContactKind::BallSegment) {
                BallState& ba = balls[contact.a];
                const FastSegment& seg = fg.segments[contact.b];
                j_n = resolve_ball_cushion_collision(ba, {seg.nx, seg.nz}, spec_, cfg_);
                if (j_n > 0.0) {
                    ShotEvent ev;
                    ev.time = sim_time;
                    ev.type = ShotEventType::BallCushion;
                    ev.ball_a = ba.id;
                    ev.ball_b = seg.id;
                    ev.pos = ba.pos - Vec3{seg.nx, 0.0, seg.nz} * spec_.ball_radius;
                    ev.impulse = j_n;
                    record.events.push_back(ev);
                    ws.prev_states[contact.a] = ba.state;
                    ws.rebuild_lists(balls);
                }
            } else if (contact.kind == ContactKind::BallJaw) {
                BallState& ba = balls[contact.a];
                const FastJaw& jaw = fg.jaws[contact.b];
                const Vec2 n2 = Vec2{ba.pos.x - jaw.cx, ba.pos.z - jaw.cz}.normalized();
                j_n = resolve_ball_cushion_collision(ba, n2, spec_, cfg_);
                if (j_n > 0.0) {
                    ShotEvent ev;
                    ev.time = sim_time;
                    ev.type = ShotEventType::BallJaw;
                    ev.ball_a = ba.id;
                    ev.ball_b = jaw.id;
                    ev.pocket_index = jaw.pocket_index;
                    ev.pos = {jaw.cx + n2.x * jaw.radius, spec_.ball_radius, jaw.cz + n2.y * jaw.radius};
                    ev.impulse = j_n;
                    record.events.push_back(ev);
                    ws.prev_states[contact.a] = ba.state;
                    ws.rebuild_lists(balls);
                }
            }

            if (contact.toi == 0.0 && j_n <= 1e-12) {
                if (advance_active_balls(balls, remaining, spec_, cfg_, sim_time, ws, &record.events)) {
                    ws.rebuild_lists(balls);
                    any_ball_stopped = true;
                }
                sim_time += remaining;
                remaining = 0.0;
                break;
            }
            ++guard;
        }

        if (remaining > 1e-12) {
            if (advance_active_balls(balls, remaining, spec_, cfg_, sim_time, ws, &record.events)) {
                ws.rebuild_lists(balls);
                any_ball_stopped = true;
            }
            sim_time += remaining;
        }

        const bool force_full_overlap = need_full_overlap_check || had_collision || any_ball_stopped;
        need_full_overlap_check = resolve_static_overlaps_fast(balls, fg, ws, force_full_overlap);
        const bool check_all_pockets = need_initial_pocket_check || had_collision || any_ball_stopped;
        need_initial_pocket_check = false;
        const bool any_pocketed =
            check_pocket_drops_fast(balls, fg, cfg_, ws, sim_time, check_all_pockets, &record.events, nullptr);
        if (any_pocketed) {
            ws.rebuild_lists(balls);
        }
        if (had_collision || any_pocketed) {
            for (std::size_t i = 0; i < balls.size(); ++i) {
                ws.prev_states[i] = balls[i].state;
            }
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

    const FastTableData fg = build_fast_table_data(geometry_);
    SimWorkspace ws;
    ws.init(balls.size());

    for (std::size_t i = 0; i < balls.size(); ++i) {
        if (balls[i].state != MotionState::Pocketed) {
            balls[i].pos.y = spec_.ball_radius;
            balls[i].vel.y = 0.0;
            balls[i].state = classify_motion_state(balls[i], spec_, cfg_);
        }
        ws.prev_states[i] = balls[i].state;
    }

    apply_cue_strike(balls[cue_idx], spec_, cfg_, input);
    ws.prev_states[cue_idx] = balls[cue_idx].state;
    ws.rebuild_lists(balls);

    const double cap_time = clamp_d(max_time_sec, 0.05, cfg_.max_time);
    const double dt_sub = (cfg_.dt_sub > 1e-6) ? cfg_.dt_sub : 0.0005;
    constexpr double kPointSampleDt = 0.02;
    constexpr double kMinPointDistSq = 0.002 * 0.002;

    auto append_point = [&](std::vector<Vec3>& pts, const Vec3& p) {
        if (pts.empty() || (p - pts.back()).xz_length_sq() >= kMinPointDistSq) {
            pts.push_back(p);
        }
    };

    preview.cue_points.reserve(128);
    preview.object_points.reserve(128);
    preview.cue_points.push_back(balls[cue_idx].pos);
    int obj_idx = -1;
    double sim_time = 0.0;
    double next_pt_t = kPointSampleDt;
    std::vector<PreviewPocketEvent> pocket_events;
    pocket_events.reserve(16);

    bool need_full_overlap_check = true;
    bool need_initial_pocket_check = true;
    bool budget_valid = false;
    int budget_cooldown = 0;

    while (sim_time + 1e-12 < cap_time && !ws.all_at_rest()) {
        const double step = std::min(dt_sub, cap_time - sim_time);
        if (step <= 1e-12) break;

        bool can_fast_flight = !need_full_overlap_check && !need_initial_pocket_check && fg.has_safe_box;
        if (can_fast_flight && !budget_valid) {
            if (budget_cooldown > 0) {
                --budget_cooldown;
                can_fast_flight = false;
            } else if (compute_safe_budgets(balls, fg, ws, step)) {
                budget_valid = true;
            } else {
                budget_cooldown = 6;
                can_fast_flight = false;
            }
        }
        if (can_fast_flight) {
            const std::size_t m_count = ws.moving_idx.size();
            const int* mov = ws.moving_idx.data();
            const double* budgets = ws.safe_budget.data();
            for (std::size_t mi = 0; mi < m_count; ++mi) {
                const int idx = mov[mi];
                const BallState& b = balls[idx];
                const double sweep_l1 = (std::abs(b.vel.x) + std::abs(b.vel.z)) * step;
                if (sweep_l1 >= budgets[idx]) {
                    can_fast_flight = false;
                    budget_valid = false;
                    if (compute_safe_budgets(balls, fg, ws, step)) {
                        budget_valid = true;
                        can_fast_flight = true;
                    } else {
                        budget_cooldown = 6;
                    }
                    break;
                }
            }
        }

        if (can_fast_flight) {
            const std::size_t count = ws.motion_idx.size();
            const int* indices = ws.motion_idx.data();
            const uint8_t* mov_flags = ws.is_moving.data();
            double* budgets = ws.safe_budget.data();
            bool lists_dirty = false;
            bool budget_broken = false;

            for (std::size_t k = 0; k < count; ++k) {
                const int i = indices[k];
                BallState& b = balls[i];
                const bool was_moving = (mov_flags[i] != 0);
                const double old_x = b.pos.x;
                const double old_z = b.pos.z;

                advance_ball_motion(b, step, spec_, cfg_);

                if (was_moving) {
                    const double disp_l1 = std::abs(b.pos.x - old_x) + std::abs(b.pos.z - old_z);
                    budgets[i] -= disp_l1;
                    if (budgets[i] <= 0.0) {
                        budget_broken = true;
                    }
                    if (b.state != MotionState::Sliding && b.state != MotionState::Rolling) {
                        lists_dirty = true;
                    }
                } else if (b.state == MotionState::Stationary) {
                    lists_dirty = true;
                }
            }

            sim_time += step;
            if (lists_dirty) {
                ws.rebuild_lists(balls);
            }
            if (budget_broken) {
                budget_valid = false;
                need_full_overlap_check = resolve_static_overlaps_fast(balls, fg, ws, true);
                if (check_pocket_drops_fast(balls, fg, cfg_, ws, sim_time, true, nullptr, &pocket_events)) {
                    ws.rebuild_lists(balls);
                }
            }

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
            continue;
        }

        double remaining = step;
        ws.emitted_pairs.clear();
        bool had_collision = false;
        bool any_ball_stopped = false;

        int guard = 0;
        while (remaining > 1e-12 && guard < 24) {
            const EarliestContact contact = find_earliest_contact_fast(balls, fg, ws, remaining);
            if (contact.kind == ContactKind::None) {
                if (advance_active_balls(balls, remaining, spec_, cfg_, sim_time, ws, nullptr)) {
                    ws.rebuild_lists(balls);
                    any_ball_stopped = true;
                }
                sim_time += remaining;
                remaining = 0.0;
                break;
            }

            had_collision = true;
            budget_valid = false;
            budget_cooldown = 0;

            if (contact.toi > 0.0) {
                if (advance_active_balls(balls, contact.toi, spec_, cfg_, sim_time, ws, nullptr)) {
                    ws.rebuild_lists(balls);
                    any_ball_stopped = true;
                }
                sim_time += contact.toi;
                remaining -= contact.toi;
            }

            if (check_pocket_drops_fast(balls, fg, cfg_, ws, sim_time, true, nullptr, &pocket_events)) {
                ws.rebuild_lists(balls);
            }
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
                    relax_simultaneous_contacts(balls, fg, spec_, cfg_, ws, sim_time, ws.emitted_pairs, nullptr);
                    ws.rebuild_lists(balls);
                }
            } else if (contact.kind == ContactKind::BallSegment) {
                const FastSegment& seg = fg.segments[contact.b];
                j_n = resolve_ball_cushion_collision(balls[contact.a], {seg.nx, seg.nz}, spec_, cfg_);
                if (j_n > 0.0) {
                    ws.rebuild_lists(balls);
                }
            } else if (contact.kind == ContactKind::BallJaw) {
                const FastJaw& jaw = fg.jaws[contact.b];
                const Vec2 n2 = Vec2{balls[contact.a].pos.x - jaw.cx, balls[contact.a].pos.z - jaw.cz}.normalized();
                j_n = resolve_ball_cushion_collision(balls[contact.a], n2, spec_, cfg_);
                if (j_n > 0.0) {
                    ws.rebuild_lists(balls);
                }
            }

            if (contact.toi == 0.0 && j_n <= 1e-12) {
                if (advance_active_balls(balls, remaining, spec_, cfg_, sim_time, ws, nullptr)) {
                    ws.rebuild_lists(balls);
                    any_ball_stopped = true;
                }
                sim_time += remaining;
                remaining = 0.0;
                break;
            }
            ++guard;
        }

        if (remaining > 1e-12) {
            if (advance_active_balls(balls, remaining, spec_, cfg_, sim_time, ws, nullptr)) {
                ws.rebuild_lists(balls);
                any_ball_stopped = true;
            }
            sim_time += remaining;
        }

        const bool force_full_overlap = need_full_overlap_check || had_collision || any_ball_stopped;
        need_full_overlap_check = resolve_static_overlaps_fast(balls, fg, ws, force_full_overlap);
        const bool check_all_pockets = need_initial_pocket_check || had_collision || any_ball_stopped;
        need_initial_pocket_check = false;
        if (check_pocket_drops_fast(balls, fg, cfg_, ws, sim_time, check_all_pockets, nullptr, &pocket_events)) {
            ws.rebuild_lists(balls);
        }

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
