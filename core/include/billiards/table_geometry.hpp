#pragma once

#include <string>
#include <string_view>
#include <vector>

#include "billiards/math.hpp"
#include "billiards/types.hpp"

namespace billiards {

// Straight cushion line segment in XZ plane (y = 0).
// Inward normal points from rail face into playing surface.
struct CushionSegment {
    int id = 0;
    std::string rail;
    Vec2 a{};
    Vec2 b{};
    Vec2 normal{};
    Vec2 tangent{};
    double length = 0.0;
};

// Rounded pocket jaw circle in XZ plane.
// Angles use atan2(z - center.y, x - center.x), unwrapped so arc sweeps
// continuously from start_angle (straight-rail tangent) to end_angle (pocket throat).
struct JawArc {
    int id = 0;
    int pocket_index = 0;
    Vec2 center{};
    double radius = 0.0;
    Vec2 tangent_point{};
    double start_angle = 0.0;
    double end_angle = 0.0;
};

enum class PocketKind {
    Corner,
    Side,
};

inline std::string_view pocket_kind_to_string(PocketKind k) noexcept {
    return (k == PocketKind::Corner) ? "corner" : "side";
}

struct PocketCircle {
    int id = 0;
    PocketKind kind = PocketKind::Corner;
    Vec2 center{};
    double drop_radius = 0.0;
    double opening = 0.0;
};

struct TableGeometry {
    TableSpec spec;
    double corner_setback = 0.0;  // t_c from virtual corner to tangent point
    double side_jaw_x = 0.0;      // x_s from table center to side jaw tangent
    Vec3 head_spot{};
    Vec3 foot_spot{};
    Vec3 center_spot{};
    std::vector<CushionSegment> segments;  // 6 straight cushions
    std::vector<JawArc> jaws;              // 12 C1-tangent jaw circles
    std::vector<PocketCircle> pockets;     // 6 pocket drop circles
};

TableGeometry build_table_geometry(const TableSpec& spec = TableSpec{});

// Preset names: "chinese_8ball", "practice_cuts", "sandbox_two_ball".
// Unknown preset returns "chinese_8ball" rack.
TableState make_rack_preset(const TableSpec& spec, std::string_view preset_name);

// Checks whether a ball center (x, z) is clear of cushions, jaws, pocket drops, and other balls.
bool is_valid_ball_placement(const TableGeometry& geom,
                             const TableState& state,
                             int ball_id,
                             Vec2 xz);

}  // namespace billiards
