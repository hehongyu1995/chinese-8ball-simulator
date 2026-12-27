#include "gdextension_interface.h"

#include <cstdint>
#include <cstring>
#include <string>
#include <vector>

#include "billiards/cue_impact.hpp"
#include "billiards/json_codec.hpp"
#include "billiards/simulator.hpp"
#include "billiards/table_geometry.hpp"
#include "android_crash_logger.hpp"

namespace {

constexpr const char* kEngineVersion = "billiards-core/0.1.0 (godot-4.7-c-abi)";
constexpr const char* kClassName = "BilliardsEngine";
constexpr const char* kParentClassName = "RefCounted";

// Godot 4 PropertyHint / PropertyUsage constants (stable across 4.x).
constexpr uint32_t kPropertyHintNone = 0;
constexpr uint32_t kPropertyUsageDefault = 6;  // STORAGE | EDITOR

struct GdString {
    alignas(8) uint8_t data[8]{};
};

struct GdStringName {
    alignas(8) uint8_t data[8]{};
};

struct GdApi {
    GDExtensionInterfaceGetProcAddress get_proc = nullptr;

    GDExtensionInterfaceStringNewWithUtf8CharsAndLen2 string_new_utf8 = nullptr;
    GDExtensionInterfaceStringToUtf8Chars string_to_utf8 = nullptr;
    GDExtensionInterfaceStringNameNewWithLatin1Chars string_name_new_latin1 = nullptr;

    GDExtensionInterfaceVariantGetType variant_get_type = nullptr;
    GDExtensionInterfaceVariantDestroy variant_destroy = nullptr;
    GDExtensionVariantFromTypeConstructorFunc variant_from_string = nullptr;
    GDExtensionVariantFromTypeConstructorFunc variant_from_bool = nullptr;
    GDExtensionVariantFromTypeConstructorFunc variant_from_float = nullptr;
    GDExtensionTypeFromVariantConstructorFunc variant_to_string = nullptr;
    GDExtensionTypeFromVariantConstructorFunc variant_to_bool = nullptr;
    GDExtensionTypeFromVariantConstructorFunc variant_to_int = nullptr;
    GDExtensionTypeFromVariantConstructorFunc variant_to_float = nullptr;
    GDExtensionPtrDestructor string_destroy = nullptr;
    GDExtensionPtrDestructor string_name_destroy = nullptr;

    GDExtensionInterfaceClassdbConstructObject3 classdb_construct_object3 = nullptr;
    GDExtensionInterfaceClassdbRegisterExtensionClass6 classdb_register_class6 = nullptr;
    GDExtensionInterfaceClassdbRegisterExtensionClassMethod classdb_register_method = nullptr;
    GDExtensionInterfaceClassdbUnregisterExtensionClass classdb_unregister_class = nullptr;

    GDExtensionInterfaceObjectSetInstance object_set_instance = nullptr;
    GDExtensionInterfaceObjectSetInstanceBinding object_set_instance_binding = nullptr;
    GDExtensionInterfacePrintError print_error = nullptr;
};

GdApi g_api;
GDExtensionClassLibraryPtr g_library = nullptr;
GdStringName g_class_name;
GdStringName g_parent_class_name;
bool g_class_registered = false;

template <typename Fn>
Fn load_proc(GDExtensionInterfaceGetProcAddress get_proc, const char* name) {
    return reinterpret_cast<Fn>(reinterpret_cast<void*>(get_proc(name)));
}

void log_error(const char* msg, const char* fn, int32_t line) {
    if (g_api.print_error) {
        g_api.print_error(msg, fn, __FILE__, line, 0);
    }
}

void make_gd_string(GdString& dst, const std::string& s) {
    std::memset(&dst, 0, sizeof(dst));
    g_api.string_new_utf8(&dst, s.data(), static_cast<GDExtensionInt>(s.size()));
}

void make_gd_string_c(GdString& dst, const char* s) {
    std::memset(&dst, 0, sizeof(dst));
    g_api.string_new_utf8(&dst, s, static_cast<GDExtensionInt>(std::strlen(s)));
}

void destroy_gd_string(GdString& s) {
    if (g_api.string_destroy) {
        g_api.string_destroy(&s);
    }
}

void assign_gd_string_ptr(GDExtensionStringPtr dst, const std::string& s) {
    if (g_api.string_destroy) {
        g_api.string_destroy(dst);
    }
    g_api.string_new_utf8(dst, s.data(), static_cast<GDExtensionInt>(s.size()));
}

std::string read_gd_string(GDExtensionConstStringPtr src) {
    const GDExtensionInt len = g_api.string_to_utf8(src, nullptr, 0);
    if (len <= 0) return {};
    std::string out(static_cast<std::size_t>(len), '\0');
    g_api.string_to_utf8(src, out.data(), len);
    return out;
}

void make_gd_string_name(GdStringName& dst, const char* s) {
    std::memset(&dst, 0, sizeof(dst));
    g_api.string_name_new_latin1(&dst, s, 0);
}

void destroy_gd_string_name(GdStringName& sn) {
    if (g_api.string_name_destroy) {
        g_api.string_name_destroy(&sn);
    }
}

// Variant conversion helpers (r_ret from Godot starts initialized as NIL).
void set_variant_string(GDExtensionVariantPtr r_ret, const std::string& s) {
    GdString gs;
    make_gd_string(gs, s);
    g_api.variant_destroy(r_ret);
    g_api.variant_from_string(r_ret, &gs);
    destroy_gd_string(gs);
}

void set_variant_bool(GDExtensionVariantPtr r_ret, bool v) {
    uint8_t b = v ? 1 : 0;
    g_api.variant_destroy(r_ret);
    g_api.variant_from_bool(r_ret, &b);
}

void set_variant_float(GDExtensionVariantPtr r_ret, double v) {
    g_api.variant_destroy(r_ret);
    g_api.variant_from_float(r_ret, &v);
}

bool get_variant_string(GDExtensionConstVariantPtr v, std::string& out) {
    if (g_api.variant_get_type(v) != GDEXTENSION_VARIANT_TYPE_STRING) return false;
    GdString gs;
    std::memset(&gs, 0, sizeof(gs));
    g_api.variant_to_string(&gs, const_cast<GDExtensionVariantPtr>(v));
    out = read_gd_string(&gs);
    destroy_gd_string(gs);
    return true;
}

bool get_variant_int(GDExtensionConstVariantPtr v, int64_t& out) {
    if (g_api.variant_get_type(v) != GDEXTENSION_VARIANT_TYPE_INT) return false;
    g_api.variant_to_int(&out, const_cast<GDExtensionVariantPtr>(v));
    return true;
}

bool get_variant_float(GDExtensionConstVariantPtr v, double& out) {
    const auto t = g_api.variant_get_type(v);
    if (t == GDEXTENSION_VARIANT_TYPE_FLOAT) {
        g_api.variant_to_float(&out, const_cast<GDExtensionVariantPtr>(v));
        return true;
    }
    if (t == GDEXTENSION_VARIANT_TYPE_INT) {
        int64_t iv = 0;
        g_api.variant_to_int(&iv, const_cast<GDExtensionVariantPtr>(v));
        out = static_cast<double>(iv);
        return true;
    }
    return false;
}

void set_call_ok(GDExtensionCallError* r_error) {
    if (r_error) {
        r_error->error = GDEXTENSION_CALL_OK;
        r_error->argument = 0;
        r_error->expected = 0;
    }
}

void set_call_error(GDExtensionCallError* r_error,
                    GDExtensionCallErrorType err,
                    int32_t arg = 0,
                    int32_t expected = 0) {
    if (r_error) {
        r_error->error = err;
        r_error->argument = arg;
        r_error->expected = expected;
    }
}

bool check_arg_count(GDExtensionInt actual, GDExtensionInt expected, GDExtensionCallError* r_error) {
    if (actual < expected) {
        set_call_error(r_error, GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS, 0, static_cast<int32_t>(expected));
        return false;
    }
    if (actual > expected) {
        set_call_error(r_error, GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS, 0, static_cast<int32_t>(expected));
        return false;
    }
    return true;
}

std::string make_error_json(const std::string& msg) {
    std::string escaped;
    escaped.reserve(msg.size());
    for (char ch : msg) {
        if (ch == '"' || ch == '\\') {
            escaped.push_back('\\');
            escaped.push_back(ch);
        } else if (ch == '\n') {
            escaped += "\\n";
        } else if (ch == '\r') {
            escaped += "\\r";
        } else {
            escaped.push_back(ch);
        }
    }
    return std::string("{\"error\":\"") + escaped + "\"}";
}

// ---------------------------------------------------------------------------
// Native instance backing BilliardsEngine (RefCounted)
// ---------------------------------------------------------------------------
struct BilliardsEngineInstance {
    billiards::Simulator sim{};
    billiards::ShotRecord last_record{};
    bool has_last_record = false;

    std::string get_version() const { return kEngineVersion; }

    std::string get_table_geometry_json() const {
        return billiards::to_json(sim.geometry());
    }

    std::string get_default_table_spec_json() const {
        return billiards::to_json(billiards::TableSpec{});
    }

    bool set_table_spec_json(const std::string& json) {
        billiards::TableSpec spec = sim.spec();
        std::string err;
        if (!billiards::from_json(json, spec, &err)) {
            log_error(err.c_str(), "BilliardsEngine::set_table_spec_json", __LINE__);
            return false;
        }
        sim.set_table_spec(spec);
        has_last_record = false;
        last_record = billiards::ShotRecord{};
        return true;
    }

    std::string get_default_config_json() const {
        return billiards::to_json(billiards::PhysicsConfig{});
    }

    bool set_config_json(const std::string& json) {
        billiards::PhysicsConfig cfg = sim.config();
        std::string err;
        if (!billiards::from_json(json, cfg, &err)) {
            log_error(err.c_str(), "BilliardsEngine::set_config_json", __LINE__);
            return false;
        }
        sim.set_config(cfg);
        return true;
    }

    std::string get_rack_state_json(const std::string& preset_name) const {
        return billiards::to_json(billiards::make_rack_preset(sim.spec(), preset_name));
    }

    bool is_valid_ball_placement(const std::string& state_json, int64_t ball_id, double x, double z) const {
        billiards::TableState state;
        std::string err;
        if (!billiards::from_json(state_json, state, &err)) {
            log_error(err.c_str(), "BilliardsEngine::is_valid_ball_placement", __LINE__);
            return false;
        }
        return billiards::is_valid_ball_placement(sim.geometry(), state, static_cast<int>(ball_id), {x, z});
    }

    std::string simulate_shot_json(const std::string& state_json, const std::string& shot_json) {
        billiards::TableState state;
        billiards::ShotInput input;
        std::string err;
        if (!billiards::from_json(state_json, state, &err)) {
            log_error(err.c_str(), "BilliardsEngine::simulate_shot_json", __LINE__);
            return make_error_json(err);
        }
        if (!billiards::from_json(shot_json, input, &err)) {
            log_error(err.c_str(), "BilliardsEngine::simulate_shot_json", __LINE__);
            return make_error_json(err);
        }
        last_record = sim.simulate_shot(state, input);
        has_last_record = true;
        return billiards::to_json_summary(last_record);
    }

    double get_last_shot_duration() const {
        return has_last_record ? last_record.duration : 0.0;
    }

    std::string sample_last_shot_json(double time_sec) const {
        if (!has_last_record) {
            return make_error_json("no shot simulated yet");
        }
        return billiards::to_json(last_record.sample_at(time_sec));
    }

    std::string preview_shot_json(const std::string& state_json,
                                  const std::string& shot_json,
                                  double max_time_sec) const {
        billiards::TableState state;
        billiards::ShotInput input;
        std::string err;
        if (!billiards::from_json(state_json, state, &err)) {
            log_error(err.c_str(), "BilliardsEngine::preview_shot_json", __LINE__);
            return make_error_json(err);
        }
        if (!billiards::from_json(shot_json, input, &err)) {
            log_error(err.c_str(), "BilliardsEngine::preview_shot_json", __LINE__);
            return make_error_json(err);
        }
        return billiards::to_json(sim.preview_shot(state, input, max_time_sec));
    }

    std::string compute_cue_clearance_json(const std::string& state_json,
                                           const std::string& shot_json) const {
        billiards::TableState state;
        billiards::ShotInput input;
        std::string err;
        if (!billiards::from_json(state_json, state, &err)) {
            log_error(err.c_str(), "BilliardsEngine::compute_cue_clearance_json", __LINE__);
            return make_error_json(err);
        }
        if (!billiards::from_json(shot_json, input, &err)) {
            log_error(err.c_str(), "BilliardsEngine::compute_cue_clearance_json", __LINE__);
            return make_error_json(err);
        }
        return billiards::to_json(billiards::compute_cue_clearance(sim.geometry(), state, sim.config(), input));
    }

    bool install_crash_logger(const std::string& log_path) const {
        return billiards_diag::install_native_crash_logger(log_path);
    }
};

BilliardsEngineInstance* as_engine(GDExtensionClassInstancePtr p_instance) {
    return static_cast<BilliardsEngineInstance*>(p_instance);
}

// ---------------------------------------------------------------------------
// Method dispatchers (both call_func and ptrcall_func)
// ---------------------------------------------------------------------------
#define CHECK_INSTANCE(p_inst, r_err)                                  \
    auto* eng = as_engine(p_inst);                                     \
    if (!eng) {                                                        \
        set_call_error(r_err, GDEXTENSION_CALL_ERROR_INSTANCE_IS_NULL); \
        return;                                                        \
    }

// 1. get_version() -> String
void call_get_version(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr*, GDExtensionInt argc, GDExtensionVariantPtr r_ret, GDExtensionCallError* r_err) {
    CHECK_INSTANCE(p_inst, r_err);
    if (!check_arg_count(argc, 0, r_err)) return;
    set_variant_string(r_ret, eng->get_version());
    set_call_ok(r_err);
}
void ptr_get_version(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr*, GDExtensionTypePtr r_ret) {
    if (auto* eng = as_engine(p_inst)) assign_gd_string_ptr(r_ret, eng->get_version());
}

// 2. get_table_geometry_json() -> String
void call_get_table_geometry_json(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr*, GDExtensionInt argc, GDExtensionVariantPtr r_ret, GDExtensionCallError* r_err) {
    CHECK_INSTANCE(p_inst, r_err);
    if (!check_arg_count(argc, 0, r_err)) return;
    set_variant_string(r_ret, eng->get_table_geometry_json());
    set_call_ok(r_err);
}
void ptr_get_table_geometry_json(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr*, GDExtensionTypePtr r_ret) {
    if (auto* eng = as_engine(p_inst)) assign_gd_string_ptr(r_ret, eng->get_table_geometry_json());
}

// 3. get_default_config_json() -> String
void call_get_default_config_json(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr*, GDExtensionInt argc, GDExtensionVariantPtr r_ret, GDExtensionCallError* r_err) {
    CHECK_INSTANCE(p_inst, r_err);
    if (!check_arg_count(argc, 0, r_err)) return;
    set_variant_string(r_ret, eng->get_default_config_json());
    set_call_ok(r_err);
}
void ptr_get_default_config_json(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr*, GDExtensionTypePtr r_ret) {
    if (auto* eng = as_engine(p_inst)) assign_gd_string_ptr(r_ret, eng->get_default_config_json());
}

// 4. set_config_json(config_json: String) -> bool
void call_set_config_json(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr* args, GDExtensionInt argc, GDExtensionVariantPtr r_ret, GDExtensionCallError* r_err) {
    CHECK_INSTANCE(p_inst, r_err);
    if (!check_arg_count(argc, 1, r_err)) return;
    std::string cfg_json;
    if (!get_variant_string(args[0], cfg_json)) {
        set_call_error(r_err, GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT, 0, GDEXTENSION_VARIANT_TYPE_STRING);
        return;
    }
    set_variant_bool(r_ret, eng->set_config_json(cfg_json));
    set_call_ok(r_err);
}
void ptr_set_config_json(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr* args, GDExtensionTypePtr r_ret) {
    if (auto* eng = as_engine(p_inst)) {
        const bool ok = eng->set_config_json(read_gd_string(args[0]));
        *static_cast<uint8_t*>(r_ret) = ok ? 1 : 0;
    }
}

// 5. get_rack_state_json(preset_name: String) -> String
void call_get_rack_state_json(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr* args, GDExtensionInt argc, GDExtensionVariantPtr r_ret, GDExtensionCallError* r_err) {
    CHECK_INSTANCE(p_inst, r_err);
    if (!check_arg_count(argc, 1, r_err)) return;
    std::string preset;
    if (!get_variant_string(args[0], preset)) {
        set_call_error(r_err, GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT, 0, GDEXTENSION_VARIANT_TYPE_STRING);
        return;
    }
    set_variant_string(r_ret, eng->get_rack_state_json(preset));
    set_call_ok(r_err);
}
void ptr_get_rack_state_json(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr* args, GDExtensionTypePtr r_ret) {
    if (auto* eng = as_engine(p_inst)) {
        assign_gd_string_ptr(r_ret, eng->get_rack_state_json(read_gd_string(args[0])));
    }
}

// 6. is_valid_ball_placement(state_json: String, ball_id: int, x: float, z: float) -> bool
void call_is_valid_ball_placement(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr* args, GDExtensionInt argc, GDExtensionVariantPtr r_ret, GDExtensionCallError* r_err) {
    CHECK_INSTANCE(p_inst, r_err);
    if (!check_arg_count(argc, 4, r_err)) return;
    std::string state_json;
    int64_t ball_id = 0;
    double x = 0.0;
    double z = 0.0;
    if (!get_variant_string(args[0], state_json)) {
        set_call_error(r_err, GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT, 0, GDEXTENSION_VARIANT_TYPE_STRING);
        return;
    }
    if (!get_variant_int(args[1], ball_id)) {
        set_call_error(r_err, GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT, 1, GDEXTENSION_VARIANT_TYPE_INT);
        return;
    }
    if (!get_variant_float(args[2], x)) {
        set_call_error(r_err, GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT, 2, GDEXTENSION_VARIANT_TYPE_FLOAT);
        return;
    }
    if (!get_variant_float(args[3], z)) {
        set_call_error(r_err, GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT, 3, GDEXTENSION_VARIANT_TYPE_FLOAT);
        return;
    }
    set_variant_bool(r_ret, eng->is_valid_ball_placement(state_json, ball_id, x, z));
    set_call_ok(r_err);
}
void ptr_is_valid_ball_placement(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr* args, GDExtensionTypePtr r_ret) {
    if (auto* eng = as_engine(p_inst)) {
        const std::string state_json = read_gd_string(args[0]);
        const int64_t ball_id = *static_cast<const int64_t*>(args[1]);
        const double x = *static_cast<const double*>(args[2]);
        const double z = *static_cast<const double*>(args[3]);
        *static_cast<uint8_t*>(r_ret) = eng->is_valid_ball_placement(state_json, ball_id, x, z) ? 1 : 0;
    }
}

// 7. simulate_shot_json(state_json: String, shot_json: String) -> String
void call_simulate_shot_json(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr* args, GDExtensionInt argc, GDExtensionVariantPtr r_ret, GDExtensionCallError* r_err) {
    CHECK_INSTANCE(p_inst, r_err);
    if (!check_arg_count(argc, 2, r_err)) return;
    std::string state_json;
    std::string shot_json;
    if (!get_variant_string(args[0], state_json)) {
        set_call_error(r_err, GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT, 0, GDEXTENSION_VARIANT_TYPE_STRING);
        return;
    }
    if (!get_variant_string(args[1], shot_json)) {
        set_call_error(r_err, GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT, 1, GDEXTENSION_VARIANT_TYPE_STRING);
        return;
    }
    set_variant_string(r_ret, eng->simulate_shot_json(state_json, shot_json));
    set_call_ok(r_err);
}
void ptr_simulate_shot_json(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr* args, GDExtensionTypePtr r_ret) {
    if (auto* eng = as_engine(p_inst)) {
        assign_gd_string_ptr(r_ret, eng->simulate_shot_json(read_gd_string(args[0]), read_gd_string(args[1])));
    }
}

// 8. get_last_shot_duration() -> float
void call_get_last_shot_duration(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr*, GDExtensionInt argc, GDExtensionVariantPtr r_ret, GDExtensionCallError* r_err) {
    CHECK_INSTANCE(p_inst, r_err);
    if (!check_arg_count(argc, 0, r_err)) return;
    set_variant_float(r_ret, eng->get_last_shot_duration());
    set_call_ok(r_err);
}
void ptr_get_last_shot_duration(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr*, GDExtensionTypePtr r_ret) {
    if (auto* eng = as_engine(p_inst)) {
        *static_cast<double*>(r_ret) = eng->get_last_shot_duration();
    }
}

// 9. sample_last_shot_json(time_sec: float) -> String
void call_sample_last_shot_json(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr* args, GDExtensionInt argc, GDExtensionVariantPtr r_ret, GDExtensionCallError* r_err) {
    CHECK_INSTANCE(p_inst, r_err);
    if (!check_arg_count(argc, 1, r_err)) return;
    double time_sec = 0.0;
    if (!get_variant_float(args[0], time_sec)) {
        set_call_error(r_err, GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT, 0, GDEXTENSION_VARIANT_TYPE_FLOAT);
        return;
    }
    set_variant_string(r_ret, eng->sample_last_shot_json(time_sec));
    set_call_ok(r_err);
}
void ptr_sample_last_shot_json(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr* args, GDExtensionTypePtr r_ret) {
    if (auto* eng = as_engine(p_inst)) {
        const double time_sec = *static_cast<const double*>(args[0]);
        assign_gd_string_ptr(r_ret, eng->sample_last_shot_json(time_sec));
    }
}

// 10. preview_shot_json(state_json: String, shot_json: String, max_time_sec: float) -> String
void call_preview_shot_json(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr* args, GDExtensionInt argc, GDExtensionVariantPtr r_ret, GDExtensionCallError* r_err) {
    CHECK_INSTANCE(p_inst, r_err);
    if (!check_arg_count(argc, 3, r_err)) return;
    std::string state_json;
    std::string shot_json;
    double max_time_sec = 2.0;
    if (!get_variant_string(args[0], state_json)) {
        set_call_error(r_err, GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT, 0, GDEXTENSION_VARIANT_TYPE_STRING);
        return;
    }
    if (!get_variant_string(args[1], shot_json)) {
        set_call_error(r_err, GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT, 1, GDEXTENSION_VARIANT_TYPE_STRING);
        return;
    }
    if (!get_variant_float(args[2], max_time_sec)) {
        set_call_error(r_err, GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT, 2, GDEXTENSION_VARIANT_TYPE_FLOAT);
        return;
    }
    set_variant_string(r_ret, eng->preview_shot_json(state_json, shot_json, max_time_sec));
    set_call_ok(r_err);
}
void ptr_preview_shot_json(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr* args, GDExtensionTypePtr r_ret) {
    if (auto* eng = as_engine(p_inst)) {
        const double max_time_sec = *static_cast<const double*>(args[2]);
        assign_gd_string_ptr(r_ret, eng->preview_shot_json(read_gd_string(args[0]), read_gd_string(args[1]), max_time_sec));
    }
}

// 11. compute_cue_clearance_json(state_json: String, shot_json: String) -> String
void call_compute_cue_clearance_json(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr* args, GDExtensionInt argc, GDExtensionVariantPtr r_ret, GDExtensionCallError* r_err) {
    CHECK_INSTANCE(p_inst, r_err);
    if (!check_arg_count(argc, 2, r_err)) return;
    std::string state_json;
    std::string shot_json;
    if (!get_variant_string(args[0], state_json)) {
        set_call_error(r_err, GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT, 0, GDEXTENSION_VARIANT_TYPE_STRING);
        return;
    }
    if (!get_variant_string(args[1], shot_json)) {
        set_call_error(r_err, GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT, 1, GDEXTENSION_VARIANT_TYPE_STRING);
        return;
    }
    set_variant_string(r_ret, eng->compute_cue_clearance_json(state_json, shot_json));
    set_call_ok(r_err);
}
void ptr_compute_cue_clearance_json(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr* args, GDExtensionTypePtr r_ret) {
    if (auto* eng = as_engine(p_inst)) {
        assign_gd_string_ptr(r_ret, eng->compute_cue_clearance_json(read_gd_string(args[0]), read_gd_string(args[1])));
    }
}

// 12. install_crash_logger(log_path: String) -> bool
void call_install_crash_logger(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr* args, GDExtensionInt argc, GDExtensionVariantPtr r_ret, GDExtensionCallError* r_err) {
    CHECK_INSTANCE(p_inst, r_err);
    if (!check_arg_count(argc, 1, r_err)) return;
    std::string log_path;
    if (!get_variant_string(args[0], log_path)) {
        set_call_error(r_err, GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT, 0, GDEXTENSION_VARIANT_TYPE_STRING);
        return;
    }
    set_variant_bool(r_ret, eng->install_crash_logger(log_path));
    set_call_ok(r_err);
}
void ptr_install_crash_logger(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr* args, GDExtensionTypePtr r_ret) {
    if (auto* eng = as_engine(p_inst)) {
        *static_cast<uint8_t*>(r_ret) = eng->install_crash_logger(read_gd_string(args[0])) ? 1 : 0;
    }
}

// 13. get_default_table_spec_json() -> String
void call_get_default_table_spec_json(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr*, GDExtensionInt argc, GDExtensionVariantPtr r_ret, GDExtensionCallError* r_err) {
    CHECK_INSTANCE(p_inst, r_err);
    if (!check_arg_count(argc, 0, r_err)) return;
    set_variant_string(r_ret, eng->get_default_table_spec_json());
    set_call_ok(r_err);
}
void ptr_get_default_table_spec_json(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr*, GDExtensionTypePtr r_ret) {
    if (auto* eng = as_engine(p_inst)) assign_gd_string_ptr(r_ret, eng->get_default_table_spec_json());
}

// 14. set_table_spec_json(spec_json: String) -> bool
void call_set_table_spec_json(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr* args, GDExtensionInt argc, GDExtensionVariantPtr r_ret, GDExtensionCallError* r_err) {
    CHECK_INSTANCE(p_inst, r_err);
    if (!check_arg_count(argc, 1, r_err)) return;
    std::string spec_json;
    if (!get_variant_string(args[0], spec_json)) {
        set_call_error(r_err, GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT, 0, GDEXTENSION_VARIANT_TYPE_STRING);
        return;
    }
    set_variant_bool(r_ret, eng->set_table_spec_json(spec_json));
    set_call_ok(r_err);
}
void ptr_set_table_spec_json(void*, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr* args, GDExtensionTypePtr r_ret) {
    if (auto* eng = as_engine(p_inst)) {
        const bool ok = eng->set_table_spec_json(read_gd_string(args[0]));
        *static_cast<uint8_t*>(r_ret) = ok ? 1 : 0;
    }
}

// ---------------------------------------------------------------------------
// PropertyInfo & Method registration RAII helpers
// ---------------------------------------------------------------------------
struct OwnedPropertyInfo {
    GdStringName name{};
    GdStringName class_name{};
    GdString hint_string{};
    GDExtensionPropertyInfo info{};

    OwnedPropertyInfo(GDExtensionVariantType type, const char* prop_name) {
        make_gd_string_name(name, prop_name);
        make_gd_string_name(class_name, "");
        make_gd_string_c(hint_string, "");
        info.type = type;
        info.name = &name;
        info.class_name = &class_name;
        info.hint = kPropertyHintNone;
        info.hint_string = &hint_string;
        info.usage = kPropertyUsageDefault;
    }

    ~OwnedPropertyInfo() {
        destroy_gd_string_name(name);
        destroy_gd_string_name(class_name);
        destroy_gd_string(hint_string);
    }

    OwnedPropertyInfo(const OwnedPropertyInfo&) = delete;
    OwnedPropertyInfo& operator=(const OwnedPropertyInfo&) = delete;
};

struct ArgSpec {
    GDExtensionVariantType type;
    const char* name;
};

void register_method(const char* method_name,
                     GDExtensionClassMethodCall call_fn,
                     GDExtensionClassMethodPtrCall ptr_fn,
                     bool is_const,
                     GDExtensionVariantType ret_type,
                     const std::vector<ArgSpec>& args) {
    GdStringName sn_method;
    make_gd_string_name(sn_method, method_name);

    OwnedPropertyInfo ret_prop(ret_type, "");
    std::vector<OwnedPropertyInfo*> arg_owners;
    std::vector<GDExtensionPropertyInfo> arg_infos;
    std::vector<GDExtensionClassMethodArgumentMetadata> arg_meta;
    arg_owners.reserve(args.size());
    arg_infos.reserve(args.size());
    arg_meta.reserve(args.size());

    for (const auto& a : args) {
        auto* owner = new OwnedPropertyInfo(a.type, a.name);
        arg_owners.push_back(owner);
        arg_infos.push_back(owner->info);
        arg_meta.push_back(GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE);
    }

    GDExtensionClassMethodInfo mi{};
    mi.name = &sn_method;
    mi.method_userdata = nullptr;
    mi.call_func = call_fn;
    mi.ptrcall_func = ptr_fn;
    mi.method_flags = GDEXTENSION_METHOD_FLAG_NORMAL | (is_const ? GDEXTENSION_METHOD_FLAG_CONST : 0u);
    mi.has_return_value = 1;
    mi.return_value_info = &ret_prop.info;
    mi.return_value_metadata = GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;
    mi.argument_count = static_cast<uint32_t>(args.size());
    mi.arguments_info = arg_infos.empty() ? nullptr : arg_infos.data();
    mi.arguments_metadata = arg_meta.empty() ? nullptr : arg_meta.data();
    mi.default_argument_count = 0;
    mi.default_arguments = nullptr;

    g_api.classdb_register_method(g_library, &g_class_name, &mi);

    for (auto* owner : arg_owners) {
        delete owner;
    }
    destroy_gd_string_name(sn_method);
}

// ---------------------------------------------------------------------------
// Instance lifecycle callbacks (Godot 4.7 GDExtensionClassCreationInfo6)
// ---------------------------------------------------------------------------
void* binding_create(void*, void*) { return nullptr; }
void binding_free(void*, void*, void*) {}
GDExtensionBool binding_reference(void*, void*, GDExtensionBool) { return 1; }

constexpr GDExtensionInstanceBindingCallbacks kBindingCallbacks{
    &binding_create,
    &binding_free,
    &binding_reference,
};

GDExtensionObjectPtr billiards_create_instance(void* /*p_class_userdata*/,
                                               GDExtensionBool /*p_notify_postinitialize*/) {
    auto* inst = new BilliardsEngineInstance();
    GDExtensionObjectPtr obj = g_api.classdb_construct_object3(&g_parent_class_name);
    g_api.object_set_instance(obj, &g_class_name, inst);
    g_api.object_set_instance_binding(obj, g_library, inst, &kBindingCallbacks);
    return obj;
}

void billiards_free_instance(void* /*p_class_userdata*/, GDExtensionClassInstancePtr p_instance) {
    delete as_engine(p_instance);
}

void initialize_level(void* /*p_userdata*/, GDExtensionInitializationLevel p_level) {
    if (p_level != GDEXTENSION_INITIALIZATION_SCENE) return;

    make_gd_string_name(g_class_name, kClassName);
    make_gd_string_name(g_parent_class_name, kParentClassName);

    GDExtensionClassCreationInfo6 ci{};
    ci.is_virtual = 0;
    ci.is_abstract = 0;
    ci.is_exposed = 1;
    ci.is_runtime = 0;
    ci.icon_path = nullptr;
    ci.create_instance_func = &billiards_create_instance;
    ci.free_instance_func = &billiards_free_instance;
    ci.class_userdata = nullptr;

    g_api.classdb_register_class6(g_library, &g_class_name, &g_parent_class_name, &ci);
    g_class_registered = true;

    register_method("get_version", &call_get_version, &ptr_get_version, true,
                    GDEXTENSION_VARIANT_TYPE_STRING, {});
    register_method("get_table_geometry_json", &call_get_table_geometry_json, &ptr_get_table_geometry_json, true,
                    GDEXTENSION_VARIANT_TYPE_STRING, {});
    register_method("get_default_table_spec_json", &call_get_default_table_spec_json, &ptr_get_default_table_spec_json, true,
                    GDEXTENSION_VARIANT_TYPE_STRING, {});
    register_method("set_table_spec_json", &call_set_table_spec_json, &ptr_set_table_spec_json, false,
                    GDEXTENSION_VARIANT_TYPE_BOOL,
                    {{GDEXTENSION_VARIANT_TYPE_STRING, "spec_json"}});
    register_method("get_default_config_json", &call_get_default_config_json, &ptr_get_default_config_json, true,
                    GDEXTENSION_VARIANT_TYPE_STRING, {});
    register_method("set_config_json", &call_set_config_json, &ptr_set_config_json, false,
                    GDEXTENSION_VARIANT_TYPE_BOOL,
                    {{GDEXTENSION_VARIANT_TYPE_STRING, "config_json"}});
    register_method("get_rack_state_json", &call_get_rack_state_json, &ptr_get_rack_state_json, true,
                    GDEXTENSION_VARIANT_TYPE_STRING,
                    {{GDEXTENSION_VARIANT_TYPE_STRING, "preset_name"}});
    register_method("is_valid_ball_placement", &call_is_valid_ball_placement, &ptr_is_valid_ball_placement, true,
                    GDEXTENSION_VARIANT_TYPE_BOOL,
                    {
                        {GDEXTENSION_VARIANT_TYPE_STRING, "state_json"},
                        {GDEXTENSION_VARIANT_TYPE_INT, "ball_id"},
                        {GDEXTENSION_VARIANT_TYPE_FLOAT, "x"},
                        {GDEXTENSION_VARIANT_TYPE_FLOAT, "z"},
                    });
    register_method("simulate_shot_json", &call_simulate_shot_json, &ptr_simulate_shot_json, false,
                    GDEXTENSION_VARIANT_TYPE_STRING,
                    {
                        {GDEXTENSION_VARIANT_TYPE_STRING, "state_json"},
                        {GDEXTENSION_VARIANT_TYPE_STRING, "shot_json"},
                    });
    register_method("get_last_shot_duration", &call_get_last_shot_duration, &ptr_get_last_shot_duration, true,
                    GDEXTENSION_VARIANT_TYPE_FLOAT, {});
    register_method("sample_last_shot_json", &call_sample_last_shot_json, &ptr_sample_last_shot_json, true,
                    GDEXTENSION_VARIANT_TYPE_STRING,
                    {{GDEXTENSION_VARIANT_TYPE_FLOAT, "time_sec"}});
    register_method("preview_shot_json", &call_preview_shot_json, &ptr_preview_shot_json, true,
                    GDEXTENSION_VARIANT_TYPE_STRING,
                    {
                        {GDEXTENSION_VARIANT_TYPE_STRING, "state_json"},
                        {GDEXTENSION_VARIANT_TYPE_STRING, "shot_json"},
                        {GDEXTENSION_VARIANT_TYPE_FLOAT, "max_time_sec"},
                    });
    register_method("compute_cue_clearance_json", &call_compute_cue_clearance_json, &ptr_compute_cue_clearance_json, true,
                    GDEXTENSION_VARIANT_TYPE_STRING,
                    {
                        {GDEXTENSION_VARIANT_TYPE_STRING, "state_json"},
                        {GDEXTENSION_VARIANT_TYPE_STRING, "shot_json"},
                    });
    register_method("install_crash_logger", &call_install_crash_logger, &ptr_install_crash_logger, true,
                    GDEXTENSION_VARIANT_TYPE_BOOL,
                    {{GDEXTENSION_VARIANT_TYPE_STRING, "log_path"}});
}

void deinitialize_level(void* /*p_userdata*/, GDExtensionInitializationLevel p_level) {
    if (p_level != GDEXTENSION_INITIALIZATION_SCENE) return;
    if (g_class_registered) {
        g_api.classdb_unregister_class(g_library, &g_class_name);
        g_class_registered = false;
    }
    destroy_gd_string_name(g_class_name);
    destroy_gd_string_name(g_parent_class_name);
}

bool load_api(GDExtensionInterfaceGetProcAddress get_proc) {
    g_api.get_proc = get_proc;
    g_api.string_new_utf8 = load_proc<GDExtensionInterfaceStringNewWithUtf8CharsAndLen2>(get_proc, "string_new_with_utf8_chars_and_len2");
    g_api.string_to_utf8 = load_proc<GDExtensionInterfaceStringToUtf8Chars>(get_proc, "string_to_utf8_chars");
    g_api.string_name_new_latin1 = load_proc<GDExtensionInterfaceStringNameNewWithLatin1Chars>(get_proc, "string_name_new_with_latin1_chars");

    g_api.variant_get_type = load_proc<GDExtensionInterfaceVariantGetType>(get_proc, "variant_get_type");
    g_api.variant_destroy = load_proc<GDExtensionInterfaceVariantDestroy>(get_proc, "variant_destroy");

    auto get_from = load_proc<GDExtensionInterfaceGetVariantFromTypeConstructor>(get_proc, "get_variant_from_type_constructor");
    auto get_to = load_proc<GDExtensionInterfaceGetVariantToTypeConstructor>(get_proc, "get_variant_to_type_constructor");
    auto get_dtor = load_proc<GDExtensionInterfaceVariantGetPtrDestructor>(get_proc, "variant_get_ptr_destructor");

    if (!get_from || !get_to || !get_dtor) return false;

    g_api.variant_from_string = get_from(GDEXTENSION_VARIANT_TYPE_STRING);
    g_api.variant_from_bool = get_from(GDEXTENSION_VARIANT_TYPE_BOOL);
    g_api.variant_from_float = get_from(GDEXTENSION_VARIANT_TYPE_FLOAT);
    g_api.variant_to_string = get_to(GDEXTENSION_VARIANT_TYPE_STRING);
    g_api.variant_to_bool = get_to(GDEXTENSION_VARIANT_TYPE_BOOL);
    g_api.variant_to_int = get_to(GDEXTENSION_VARIANT_TYPE_INT);
    g_api.variant_to_float = get_to(GDEXTENSION_VARIANT_TYPE_FLOAT);
    g_api.string_destroy = get_dtor(GDEXTENSION_VARIANT_TYPE_STRING);
    g_api.string_name_destroy = get_dtor(GDEXTENSION_VARIANT_TYPE_STRING_NAME);

    g_api.classdb_construct_object3 = load_proc<GDExtensionInterfaceClassdbConstructObject3>(get_proc, "classdb_construct_object3");
    g_api.classdb_register_class6 = load_proc<GDExtensionInterfaceClassdbRegisterExtensionClass6>(get_proc, "classdb_register_extension_class6");
    g_api.classdb_register_method = load_proc<GDExtensionInterfaceClassdbRegisterExtensionClassMethod>(get_proc, "classdb_register_extension_class_method");
    g_api.classdb_unregister_class = load_proc<GDExtensionInterfaceClassdbUnregisterExtensionClass>(get_proc, "classdb_unregister_extension_class");

    g_api.object_set_instance = load_proc<GDExtensionInterfaceObjectSetInstance>(get_proc, "object_set_instance");
    g_api.object_set_instance_binding = load_proc<GDExtensionInterfaceObjectSetInstanceBinding>(get_proc, "object_set_instance_binding");
    g_api.print_error = load_proc<GDExtensionInterfacePrintError>(get_proc, "print_error");

    return g_api.string_new_utf8 &&
           g_api.string_to_utf8 &&
           g_api.string_name_new_latin1 &&
           g_api.variant_get_type &&
           g_api.variant_destroy &&
           g_api.variant_from_string &&
           g_api.variant_from_bool &&
           g_api.variant_from_float &&
           g_api.variant_to_string &&
           g_api.variant_to_int &&
           g_api.variant_to_float &&
           g_api.string_destroy &&
           g_api.string_name_destroy &&
           g_api.classdb_construct_object3 &&
           g_api.classdb_register_class6 &&
           g_api.classdb_register_method &&
           g_api.classdb_unregister_class &&
           g_api.object_set_instance &&
           g_api.object_set_instance_binding;
}

}  // namespace

extern "C" __attribute__((visibility("default"))) GDExtensionBool billiards_gdext_init(
    GDExtensionInterfaceGetProcAddress p_get_proc_address,
    GDExtensionClassLibraryPtr p_library,
    GDExtensionInitialization* r_initialization) {
    if (!p_get_proc_address || !r_initialization) return 0;
    g_library = p_library;
    if (!load_api(p_get_proc_address)) return 0;

    r_initialization->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
    r_initialization->userdata = nullptr;
    r_initialization->initialize = &initialize_level;
    r_initialization->deinitialize = &deinitialize_level;
    return 1;
}
