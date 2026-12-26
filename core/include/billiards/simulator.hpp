#pragma once

#include "billiards/table_geometry.hpp"
#include "billiards/types.hpp"

namespace billiards {

class Simulator {
public:
    Simulator() = default;
    explicit Simulator(const TableSpec& spec, const PhysicsConfig& cfg = PhysicsConfig{});

    const TableSpec& spec() const noexcept { return spec_; }
    const TableGeometry& geometry() const noexcept { return geometry_; }
    const PhysicsConfig& config() const noexcept { return cfg_; }

    void set_table_spec(const TableSpec& spec);
    void set_config(const PhysicsConfig& cfg);

    // Deterministic full shot simulation producing keyframes + discrete events + final state.
    ShotRecord simulate_shot(const TableState& initial_state, const ShotInput& input) const;

    // Fast truncated simulation for aiming overlays (ghost ball, 90-degree tangent, trajectories).
    PreviewResult preview_shot(const TableState& initial_state,
                               const ShotInput& input,
                               double max_time_sec = 2.0) const;

private:
    TableSpec spec_{};
    PhysicsConfig cfg_{};
    TableGeometry geometry_ = build_table_geometry(spec_);
};

}  // namespace billiards
