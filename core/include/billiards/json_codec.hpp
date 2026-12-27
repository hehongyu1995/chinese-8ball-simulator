#pragma once

#include <string>
#include <string_view>

#include "billiards/cue_impact.hpp"
#include "billiards/table_geometry.hpp"
#include "billiards/types.hpp"

namespace billiards {

// Serializers (deterministic formatting, zero external dependencies).
std::string to_json(const TableSpec& spec);
std::string to_json(const TableGeometry& geom);
std::string to_json(const PhysicsConfig& cfg);
std::string to_json(const TableState& state);
std::string to_json(const ShotInput& input);
std::string to_json(const FrameSample& sample);
std::string to_json(const ShotEvent& event);
std::string to_json_summary(const ShotRecord& record);
std::string to_json(const PreviewResult& preview);
std::string to_json(const CueClearanceResult& res);

// Deserializers (recursive-descent JSON parser; return true on success).
// On error, optional err_out receives a short diagnostic message.
bool from_json(std::string_view json, TableSpec& out, std::string* err_out = nullptr);
bool from_json(std::string_view json, PhysicsConfig& out, std::string* err_out = nullptr);
bool from_json(std::string_view json, TableState& out, std::string* err_out = nullptr);
bool from_json(std::string_view json, ShotInput& out, std::string* err_out = nullptr);
bool from_json(std::string_view json, FrameSample& out, std::string* err_out = nullptr);
bool from_json(std::string_view json, PreviewResult& out, std::string* err_out = nullptr);

}  // namespace billiards
