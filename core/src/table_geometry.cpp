#include "billiards/table_geometry.hpp"

#include <cmath>

namespace billiards {

namespace {

CushionSegment make_segment(int id, const char* rail, Vec2 a, Vec2 b, Vec2 inward_normal) {
    CushionSegment seg;
    seg.id = id;
    seg.rail = rail;
    seg.a = a;
    seg.b = b;
    const Vec2 diff = b - a;
    seg.length = diff.length();
    seg.tangent = (seg.length > 0.0) ? (diff / seg.length) : Vec2{1.0, 0.0};
    seg.normal = inward_normal.normalized();
    return seg;
}

JawArc make_jaw(int id,
                int pocket_index,
                Vec2 center,
                double radius,
                Vec2 tangent_dir,
                Vec2 throat_dir) {
    JawArc jaw;
    jaw.id = id;
    jaw.pocket_index = pocket_index;
    jaw.center = center;
    jaw.radius = radius;
    const Vec2 t_unit = tangent_dir.normalized();
    const Vec2 th_unit = throat_dir.normalized();
    jaw.tangent_point = center + t_unit * radius;
    jaw.start_angle = std::atan2(t_unit.y, t_unit.x);
    const double turn = (cross(t_unit, th_unit) >= 0.0) ? 1.0 : -1.0;
    jaw.end_angle = jaw.start_angle + turn * kHalfPi;
    return jaw;
}

}  // namespace

TableGeometry build_table_geometry(const TableSpec& spec) {
    TableGeometry g;
    g.spec = spec;

    const double hx = spec.half_length();
    const double hz = spec.half_width();
    const double r_jc = spec.corner_jaw_radius;
    const double r_js = spec.side_jaw_radius;

    // Exact C1-tangent setback from virtual rail corner to straight cushion endpoints.
    const double tc = (spec.corner_opening + 2.0 * r_jc) / std::sqrt(2.0) - r_jc;
    const double a_s = 0.5 * spec.side_opening;
    const double x_s = a_s + r_js;

    g.corner_setback = tc;
    g.side_jaw_x = x_s;
    g.head_spot = {spec.head_spot_x, spec.ball_radius, 0.0};
    g.foot_spot = {spec.foot_spot_x, spec.ball_radius, 0.0};
    g.center_spot = {0.0, spec.ball_radius, 0.0};

    // 6 straight cushion segments (exact endpoints match jaw tangent points).
    g.segments.reserve(6);
    g.segments.push_back(make_segment(0, "top_left",     {-(hx - tc), -hz}, {-x_s, -hz},        {0.0, 1.0}));
    g.segments.push_back(make_segment(1, "top_right",    {x_s, -hz},         {hx - tc, -hz},     {0.0, 1.0}));
    g.segments.push_back(make_segment(2, "bottom_left",  {-(hx - tc), hz},   {-x_s, hz},         {0.0, -1.0}));
    g.segments.push_back(make_segment(3, "bottom_right", {x_s, hz},          {hx - tc, hz},      {0.0, -1.0}));
    g.segments.push_back(make_segment(4, "head",         {-hx, -(hz - tc)},  {-hx, hz - tc},     {1.0, 0.0}));
    g.segments.push_back(make_segment(5, "foot",         {hx, -(hz - tc)},   {hx, hz - tc},      {-1.0, 0.0}));

    // 6 pocket drop circles:
    // 0: top-left, 1: top-side, 2: top-right, 3: bottom-left, 4: bottom-side, 5: bottom-right.
    g.pockets.reserve(6);
    g.pockets.push_back({0, PocketKind::Corner, {-(hx + spec.corner_drop_offset), -(hz + spec.corner_drop_offset)}, spec.corner_drop_radius, spec.corner_opening});
    g.pockets.push_back({1, PocketKind::Side,   {0.0, -(hz + spec.side_drop_offset)},                               spec.side_drop_radius,   spec.side_opening});
    g.pockets.push_back({2, PocketKind::Corner, {hx + spec.corner_drop_offset, -(hz + spec.corner_drop_offset)},    spec.corner_drop_radius, spec.corner_opening});
    g.pockets.push_back({3, PocketKind::Corner, {-(hx + spec.corner_drop_offset), hz + spec.corner_drop_offset},    spec.corner_drop_radius, spec.corner_opening});
    g.pockets.push_back({4, PocketKind::Side,   {0.0, hz + spec.side_drop_offset},                                  spec.side_drop_radius,   spec.side_opening});
    g.pockets.push_back({5, PocketKind::Corner, {hx + spec.corner_drop_offset, hz + spec.corner_drop_offset},       spec.corner_drop_radius, spec.corner_opening});

    // 12 C1-tangent rounded jaw arcs (8 corner + 4 side).
    g.jaws.reserve(12);
    int jaw_id = 0;

    auto add_corner_jaws = [&](int pocket_idx, double sx, double sz) {
        // Long-rail jaw circle tangent to z = sz * hz at x = sx * (hx - tc).
        const Vec2 long_center{sx * (hx - tc), sz * (hz + r_jc)};
        g.jaws.push_back(make_jaw(jaw_id++, pocket_idx, long_center, r_jc, {0.0, -sz}, {sx, 0.0}));

        // Short-rail jaw circle tangent to x = sx * hx at z = sz * (hz - tc).
        const Vec2 short_center{sx * (hx + r_jc), sz * (hz - tc)};
        g.jaws.push_back(make_jaw(jaw_id++, pocket_idx, short_center, r_jc, {-sx, 0.0}, {0.0, sz}));
    };

    auto add_side_jaws = [&](int pocket_idx, double sz) {
        // Left jaw circle tangent to z = sz * hz at x = -x_s.
        const Vec2 left_center{-x_s, sz * (hz + r_js)};
        g.jaws.push_back(make_jaw(jaw_id++, pocket_idx, left_center, r_js, {0.0, -sz}, {1.0, 0.0}));

        // Right jaw circle tangent to z = sz * hz at x = +x_s.
        const Vec2 right_center{x_s, sz * (hz + r_js)};
        g.jaws.push_back(make_jaw(jaw_id++, pocket_idx, right_center, r_js, {0.0, -sz}, {-1.0, 0.0}));
    };

    add_corner_jaws(0, -1.0, -1.0);
    add_side_jaws(1, -1.0);
    add_corner_jaws(2, +1.0, -1.0);
    add_corner_jaws(3, -1.0, +1.0);
    add_side_jaws(4, +1.0);
    add_corner_jaws(5, +1.0, +1.0);

    return g;
}

TableState make_rack_preset(const TableSpec& spec, std::string_view preset_name) {
    TableState state;
    const double r = spec.ball_radius;

    auto add_ball = [&](int id, double x, double z) {
        BallState b;
        b.id = id;
        b.pos = {x, r, z};
        b.vel = {0.0, 0.0, 0.0};
        b.omega = {0.0, 0.0, 0.0};
        b.quat = Quat::identity();
        b.state = MotionState::Stationary;
        state.balls.push_back(b);
    };

    if (preset_name == "sandbox_two_ball") {
        // Lined up on an exact 45-degree diagonal straight into the bottom-right corner pocket.
        add_ball(0, 0.35, -0.285);
        add_ball(1, 0.85, 0.215);
        return state;
    }

    if (preset_name == "practice_cuts") {
        // Classic Chinese 8-ball cut, spin, and bank practice layout.
        add_ball(0, -0.55, 0.05);   // Cue ball in open area
        add_ball(1,  0.55, -0.15);  // Medium cut to top-right corner
        add_ball(2,  0.80,  0.30);  // Cut to bottom-right corner
        add_ball(3,  0.00, -0.32);  // Side pocket shot (top-side)
        add_ball(8,  0.96, -0.02);  // Black 8 near foot rail
        add_ball(9, -0.15,  0.40);  // Bottom-left cut / rail practice
        add_ball(10, 0.32,  0.18);  // Center table position target
        add_ball(11, -0.82, -0.38); // Back-corner cut toward top-left
        return state;
    }

    // Default: "chinese_8ball" valid 16-ball triangle rack.
    // 8-ball in exact center (row 2, col 1); back corners are 1 (solid) and 9 (stripe).
    add_ball(0, spec.head_spot_x, 0.0);

    static constexpr int kRackIds[5][5] = {
        {2},
        {10, 3},
        {4, 8, 11},
        {12, 5, 13, 6},
        {1, 14, 7, 15, 9},
    };

    const double spacing = spec.ball_diameter() + 1e-4;  // Deterministic 0.1 mm rack gap
    const double row_dx = spacing * (std::sqrt(3.0) * 0.5);

    for (int row = 0; row < 5; ++row) {
        const double x = spec.foot_spot_x + static_cast<double>(row) * row_dx;
        for (int k = 0; k <= row; ++k) {
            const double z = (static_cast<double>(k) - 0.5 * static_cast<double>(row)) * spacing;
            add_ball(kRackIds[row][k], x, z);
        }
    }

    return state;
}

bool is_valid_ball_placement(const TableGeometry& geom,
                             const TableState& state,
                             int ball_id,
                             Vec2 xz) {
    const double r = geom.spec.ball_radius;
    const double hx = geom.spec.half_length();
    const double hz = geom.spec.half_width();

    if (xz.x < -hx + r || xz.x > hx - r || xz.y < -hz + r || xz.y > hz - r) {
        return false;
    }

    for (const auto& jaw : geom.jaws) {
        const double min_d = r + jaw.radius;
        if ((xz - jaw.center).length_sq() < min_d * min_d) {
            return false;
        }
    }

    for (const auto& pocket : geom.pockets) {
        if ((xz - pocket.center).length_sq() <= pocket.drop_radius * pocket.drop_radius) {
            return false;
        }
    }

    const double min_bb = geom.spec.ball_diameter();
    const double min_bb_sq = min_bb * min_bb;
    for (const auto& other : state.balls) {
        if (other.id == ball_id || other.state == MotionState::Pocketed) continue;
        if ((xz - other.pos.xz()).length_sq() < min_bb_sq) {
            return false;
        }
    }

    return true;
}

}  // namespace billiards
