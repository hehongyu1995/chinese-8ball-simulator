#include "billiards/json_codec.hpp"

#include <cctype>
#include <cstdlib>
#include <iomanip>
#include <locale>
#include <map>
#include <sstream>
#include <string>
#include <variant>
#include <vector>

namespace billiards {

namespace {

// ---------------------------------------------------------------------------
// Minimal deterministic JSON serializer helper
// ---------------------------------------------------------------------------
class JsonWriter {
public:
    JsonWriter() { out_.imbue(std::locale::classic()); }

    std::string str() const { return out_.str(); }

    void raw(std::string_view s) { out_ << s; }

    void number(double v) {
        if (v == 0.0) {
            out_ << "0";
            return;
        }
        out_ << std::setprecision(15) << std::defaultfloat << v;
    }

    void integer(int v) { out_ << v; }
    void boolean(bool v) { out_ << (v ? "true" : "false"); }

    void string(std::string_view s) {
        out_ << '"';
        for (char ch : s) {
            switch (ch) {
                case '"':  out_ << "\\\""; break;
                case '\\': out_ << "\\\\"; break;
                case '\b': out_ << "\\b";  break;
                case '\f': out_ << "\\f";  break;
                case '\n': out_ << "\\n";  break;
                case '\r': out_ << "\\r";  break;
                case '\t': out_ << "\\t";  break;
                default:
                    if (static_cast<unsigned char>(ch) < 0x20) {
                        out_ << "\\u00" << std::hex << std::setw(2) << std::setfill('0')
                             << static_cast<int>(static_cast<unsigned char>(ch)) << std::dec;
                    } else {
                        out_ << ch;
                    }
                    break;
            }
        }
        out_ << '"';
    }

    void key(std::string_view k) {
        string(k);
        out_ << ':';
    }

    void vec2(const Vec2& v) {
        out_ << '[';
        number(v.x);
        out_ << ',';
        number(v.y);
        out_ << ']';
    }

    void vec3(const Vec3& v) {
        out_ << '[';
        number(v.x);
        out_ << ',';
        number(v.y);
        out_ << ',';
        number(v.z);
        out_ << ']';
    }

    void quat(const Quat& q) {
        out_ << '[';
        number(q.x);
        out_ << ',';
        number(q.y);
        out_ << ',';
        number(q.z);
        out_ << ',';
        number(q.w);
        out_ << ']';
    }

    void ball_state(const BallState& b) {
        out_ << '{';
        key("id"); integer(b.id); out_ << ',';
        key("pos"); vec3(b.pos); out_ << ',';
        key("vel"); vec3(b.vel); out_ << ',';
        key("omega"); vec3(b.omega); out_ << ',';
        key("quat"); quat(b.quat); out_ << ',';
        key("state"); string(motion_state_to_string(b.state));
        out_ << '}';
    }

    void balls_array(const std::vector<BallState>& balls) {
        out_ << '[';
        for (std::size_t i = 0; i < balls.size(); ++i) {
            if (i > 0) out_ << ',';
            ball_state(balls[i]);
        }
        out_ << ']';
    }

    void shot_event(const ShotEvent& ev) {
        out_ << '{';
        key("time"); number(ev.time); out_ << ',';
        key("type"); string(shot_event_type_to_string(ev.type)); out_ << ',';
        key("ball_a"); integer(ev.ball_a); out_ << ',';
        key("ball_b"); integer(ev.ball_b); out_ << ',';
        key("pocket_index"); integer(ev.pocket_index); out_ << ',';
        key("pos"); vec3(ev.pos); out_ << ',';
        key("impulse"); number(ev.impulse); out_ << ',';
        key("from_state"); string(motion_state_to_string(ev.from_state)); out_ << ',';
        key("to_state"); string(motion_state_to_string(ev.to_state)); out_ << ',';
        key("miscued"); boolean(ev.miscued); out_ << ',';
        key("grip_factor"); number(ev.grip_factor);
        out_ << '}';
    }

private:
    std::ostringstream out_;
};

// ---------------------------------------------------------------------------
// Minimal recursive-descent JSON DOM parser
// ---------------------------------------------------------------------------
struct JsonValue {
    using Array = std::vector<JsonValue>;
    using Object = std::map<std::string, JsonValue>;
    std::variant<std::nullptr_t, bool, double, std::string, Array, Object> data = nullptr;

    bool is_null() const { return std::holds_alternative<std::nullptr_t>(data); }
    bool is_bool() const { return std::holds_alternative<bool>(data); }
    bool is_number() const { return std::holds_alternative<double>(data); }
    bool is_string() const { return std::holds_alternative<std::string>(data); }
    bool is_array() const { return std::holds_alternative<Array>(data); }
    bool is_object() const { return std::holds_alternative<Object>(data); }

    bool as_bool() const { return std::get<bool>(data); }
    double as_number() const { return std::get<double>(data); }
    const std::string& as_string() const { return std::get<std::string>(data); }
    const Array& as_array() const { return std::get<Array>(data); }
    const Object& as_object() const { return std::get<Object>(data); }

    const JsonValue* find(const std::string& k) const {
        if (!is_object()) return nullptr;
        const auto& obj = as_object();
        const auto it = obj.find(k);
        return (it == obj.end()) ? nullptr : &it->second;
    }
};

class JsonParser {
public:
    explicit JsonParser(std::string_view input) : s_(input) {}

    bool parse(JsonValue& out, std::string* err_out) {
        skip_ws();
        if (!parse_value(out, 0)) {
            if (err_out) *err_out = err_;
            return false;
        }
        skip_ws();
        if (pos_ != s_.size()) {
            err_ = "unexpected trailing characters at offset " + std::to_string(pos_);
            if (err_out) *err_out = err_;
            return false;
        }
        return true;
    }

private:
    static constexpr int kMaxDepth = 64;
    std::string_view s_;
    std::size_t pos_ = 0;
    std::string err_;

    void skip_ws() {
        while (pos_ < s_.size() && std::isspace(static_cast<unsigned char>(s_[pos_]))) {
            ++pos_;
        }
    }

    bool fail(std::string msg) {
        err_ = std::move(msg) + " at offset " + std::to_string(pos_);
        return false;
    }

    bool consume_literal(std::string_view lit) {
        if (s_.substr(pos_, lit.size()) != lit) return false;
        pos_ += lit.size();
        return true;
    }

    static void append_utf8(std::string& dst, unsigned int cp) {
        if (cp <= 0x7F) {
            dst.push_back(static_cast<char>(cp));
        } else if (cp <= 0x7FF) {
            dst.push_back(static_cast<char>(0xC0 | (cp >> 6)));
            dst.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
        } else {
            dst.push_back(static_cast<char>(0xE0 | (cp >> 12)));
            dst.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
            dst.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
        }
    }

    bool parse_string(std::string& out) {
        if (pos_ >= s_.size() || s_[pos_] != '"') return fail("expected '\"'");
        ++pos_;
        out.clear();
        while (pos_ < s_.size()) {
            const char ch = s_[pos_++];
            if (ch == '"') return true;
            if (ch == '\\') {
                if (pos_ >= s_.size()) return fail("unterminated escape sequence");
                const char esc = s_[pos_++];
                switch (esc) {
                    case '"':  out.push_back('"');  break;
                    case '\\': out.push_back('\\'); break;
                    case '/':  out.push_back('/');  break;
                    case 'b':  out.push_back('\b'); break;
                    case 'f':  out.push_back('\f'); break;
                    case 'n':  out.push_back('\n'); break;
                    case 'r':  out.push_back('\r'); break;
                    case 't':  out.push_back('\t'); break;
                    case 'u': {
                        if (pos_ + 4 > s_.size()) return fail("invalid \\u escape");
                        unsigned int cp = 0;
                        for (int k = 0; k < 4; ++k) {
                            const char h = s_[pos_++];
                            cp <<= 4;
                            if (h >= '0' && h <= '9') cp |= static_cast<unsigned int>(h - '0');
                            else if (h >= 'a' && h <= 'f') cp |= static_cast<unsigned int>(h - 'a' + 10);
                            else if (h >= 'A' && h <= 'F') cp |= static_cast<unsigned int>(h - 'A' + 10);
                            else return fail("invalid hex digit in \\u escape");
                        }
                        append_utf8(out, cp);
                        break;
                    }
                    default:
                        return fail("unknown escape character");
                }
            } else {
                out.push_back(ch);
            }
        }
        return fail("unterminated string");
    }

    bool parse_number(double& out) {
        const std::size_t start = pos_;
        if (pos_ < s_.size() && s_[pos_] == '-') ++pos_;
        if (pos_ >= s_.size() || !std::isdigit(static_cast<unsigned char>(s_[pos_]))) {
            return fail("invalid number");
        }
        while (pos_ < s_.size() && std::isdigit(static_cast<unsigned char>(s_[pos_]))) ++pos_;
        if (pos_ < s_.size() && s_[pos_] == '.') {
            ++pos_;
            if (pos_ >= s_.size() || !std::isdigit(static_cast<unsigned char>(s_[pos_]))) {
                return fail("invalid fractional number");
            }
            while (pos_ < s_.size() && std::isdigit(static_cast<unsigned char>(s_[pos_]))) ++pos_;
        }
        if (pos_ < s_.size() && (s_[pos_] == 'e' || s_[pos_] == 'E')) {
            ++pos_;
            if (pos_ < s_.size() && (s_[pos_] == '+' || s_[pos_] == '-')) ++pos_;
            if (pos_ >= s_.size() || !std::isdigit(static_cast<unsigned char>(s_[pos_]))) {
                return fail("invalid exponent in number");
            }
            while (pos_ < s_.size() && std::isdigit(static_cast<unsigned char>(s_[pos_]))) ++pos_;
        }
        std::string tmp(s_.substr(start, pos_ - start));
        char* end_ptr = nullptr;
        out = std::strtod(tmp.c_str(), &end_ptr);
        if (end_ptr != tmp.c_str() + tmp.size() || !std::isfinite(out)) {
            return fail("number out of range");
        }
        return true;
    }

    bool parse_array(JsonValue::Array& out, int depth) {
        ++pos_;  // skip '['
        skip_ws();
        out.clear();
        if (pos_ < s_.size() && s_[pos_] == ']') {
            ++pos_;
            return true;
        }
        while (true) {
            skip_ws();
            JsonValue elem;
            if (!parse_value(elem, depth + 1)) return false;
            out.push_back(std::move(elem));
            skip_ws();
            if (pos_ >= s_.size()) return fail("unterminated array");
            if (s_[pos_] == ']') {
                ++pos_;
                return true;
            }
            if (s_[pos_] != ',') return fail("expected ',' or ']'");
            ++pos_;
        }
    }

    bool parse_object(JsonValue::Object& out, int depth) {
        ++pos_;  // skip '{'
        skip_ws();
        out.clear();
        if (pos_ < s_.size() && s_[pos_] == '}') {
            ++pos_;
            return true;
        }
        while (true) {
            skip_ws();
            std::string k;
            if (!parse_string(k)) return false;
            skip_ws();
            if (pos_ >= s_.size() || s_[pos_] != ':') return fail("expected ':'");
            ++pos_;
            skip_ws();
            JsonValue val;
            if (!parse_value(val, depth + 1)) return false;
            out[std::move(k)] = std::move(val);
            skip_ws();
            if (pos_ >= s_.size()) return fail("unterminated object");
            if (s_[pos_] == '}') {
                ++pos_;
                return true;
            }
            if (s_[pos_] != ',') return fail("expected ',' or '}'");
            ++pos_;
        }
    }

    bool parse_value(JsonValue& out, int depth) {
        if (depth > kMaxDepth) return fail("nesting too deep");
        if (pos_ >= s_.size()) return fail("unexpected end of input");
        const char ch = s_[pos_];
        if (ch == '{') {
            JsonValue::Object obj;
            if (!parse_object(obj, depth)) return false;
            out.data = std::move(obj);
            return true;
        }
        if (ch == '[') {
            JsonValue::Array arr;
            if (!parse_array(arr, depth)) return false;
            out.data = std::move(arr);
            return true;
        }
        if (ch == '"') {
            std::string str;
            if (!parse_string(str)) return false;
            out.data = std::move(str);
            return true;
        }
        if (ch == 't') {
            if (!consume_literal("true")) return fail("invalid literal");
            out.data = true;
            return true;
        }
        if (ch == 'f') {
            if (!consume_literal("false")) return fail("invalid literal");
            out.data = false;
            return true;
        }
        if (ch == 'n') {
            if (!consume_literal("null")) return fail("invalid literal");
            out.data = nullptr;
            return true;
        }
        if (ch == '-' || std::isdigit(static_cast<unsigned char>(ch))) {
            double num = 0.0;
            if (!parse_number(num)) return false;
            out.data = num;
            return true;
        }
        return fail("unexpected character");
    }
};

// Extraction helpers.
bool read_opt_double(const JsonValue& obj, const std::string& key, double& dst, std::string* err) {
    const JsonValue* v = obj.find(key);
    if (!v) return true;
    if (!v->is_number()) {
        if (err) *err = "field '" + key + "' must be a number";
        return false;
    }
    dst = v->as_number();
    return true;
}

bool read_opt_int(const JsonValue& obj, const std::string& key, int& dst, std::string* err) {
    const JsonValue* v = obj.find(key);
    if (!v) return true;
    if (!v->is_number()) {
        if (err) *err = "field '" + key + "' must be a number";
        return false;
    }
    dst = static_cast<int>(std::llround(v->as_number()));
    return true;
}

bool read_opt_bool(const JsonValue& obj, const std::string& key, bool& dst, std::string* err) {
    const JsonValue* v = obj.find(key);
    if (!v) return true;
    if (!v->is_bool()) {
        if (err) *err = "field '" + key + "' must be a boolean";
        return false;
    }
    dst = v->as_bool();
    return true;
}

bool read_vec3(const JsonValue& v, Vec3& dst, std::string* err, const char* name) {
    if (!v.is_array() || v.as_array().size() != 3) {
        if (err) *err = std::string(name) + " must be a 3-element array";
        return false;
    }
    const auto& a = v.as_array();
    if (!a[0].is_number() || !a[1].is_number() || !a[2].is_number()) {
        if (err) *err = std::string(name) + " elements must be numbers";
        return false;
    }
    dst = {a[0].as_number(), a[1].as_number(), a[2].as_number()};
    return true;
}

bool read_quat(const JsonValue& v, Quat& dst, std::string* err, const char* name) {
    if (!v.is_array() || v.as_array().size() != 4) {
        if (err) *err = std::string(name) + " must be a 4-element array";
        return false;
    }
    const auto& a = v.as_array();
    if (!a[0].is_number() || !a[1].is_number() || !a[2].is_number() || !a[3].is_number()) {
        if (err) *err = std::string(name) + " elements must be numbers";
        return false;
    }
    dst = {a[0].as_number(), a[1].as_number(), a[2].as_number(), a[3].as_number()};
    return true;
}

bool parse_ball_state(const JsonValue& v, BallState& out, std::string* err) {
    if (!v.is_object()) {
        if (err) *err = "ball entry must be an object";
        return false;
    }
    BallState b;
    if (!read_opt_int(v, "id", b.id, err)) return false;
    if (const auto* pos = v.find("pos")) {
        if (!read_vec3(*pos, b.pos, err, "pos")) return false;
    }
    if (const auto* vel = v.find("vel")) {
        if (!read_vec3(*vel, b.vel, err, "vel")) return false;
    }
    if (const auto* omega = v.find("omega")) {
        if (!read_vec3(*omega, b.omega, err, "omega")) return false;
    }
    if (const auto* quat = v.find("quat")) {
        if (!read_quat(*quat, b.quat, err, "quat")) return false;
    }
    if (const auto* st = v.find("state")) {
        if (!st->is_string() || !parse_motion_state(st->as_string(), b.state)) {
            if (err) *err = "invalid ball state string";
            return false;
        }
    }
    out = b;
    return true;
}

}  // namespace

// ---------------------------------------------------------------------------
// Serializers
// ---------------------------------------------------------------------------
std::string to_json(const TableSpec& spec) {
    JsonWriter w;
    w.raw("{");
    w.key("length"); w.number(spec.length); w.raw(",");
    w.key("width"); w.number(spec.width); w.raw(",");
    w.key("ball_radius"); w.number(spec.ball_radius); w.raw(",");
    w.key("ball_mass"); w.number(spec.ball_mass); w.raw(",");
    w.key("cushion_height"); w.number(spec.cushion_height); w.raw(",");
    w.key("corner_opening"); w.number(spec.corner_opening); w.raw(",");
    w.key("side_opening"); w.number(spec.side_opening); w.raw(",");
    w.key("corner_jaw_radius"); w.number(spec.corner_jaw_radius); w.raw(",");
    w.key("side_jaw_radius"); w.number(spec.side_jaw_radius); w.raw(",");
    w.key("corner_drop_offset"); w.number(spec.corner_drop_offset); w.raw(",");
    w.key("corner_drop_radius"); w.number(spec.corner_drop_radius); w.raw(",");
    w.key("side_drop_offset"); w.number(spec.side_drop_offset); w.raw(",");
    w.key("side_drop_radius"); w.number(spec.side_drop_radius); w.raw(",");
    w.key("head_spot_x"); w.number(spec.head_spot_x); w.raw(",");
    w.key("foot_spot_x"); w.number(spec.foot_spot_x);
    w.raw("}");
    return w.str();
}

std::string to_json(const TableGeometry& geom) {
    JsonWriter w;
    w.raw("{");
    w.key("length"); w.number(geom.spec.length); w.raw(",");
    w.key("width"); w.number(geom.spec.width); w.raw(",");
    w.key("ball_radius"); w.number(geom.spec.ball_radius); w.raw(",");
    w.key("ball_diameter"); w.number(geom.spec.ball_diameter()); w.raw(",");
    w.key("ball_mass"); w.number(geom.spec.ball_mass); w.raw(",");
    w.key("cushion_height"); w.number(geom.spec.cushion_height); w.raw(",");
    w.key("corner_opening"); w.number(geom.spec.corner_opening); w.raw(",");
    w.key("side_opening"); w.number(geom.spec.side_opening); w.raw(",");
    w.key("corner_jaw_radius"); w.number(geom.spec.corner_jaw_radius); w.raw(",");
    w.key("side_jaw_radius"); w.number(geom.spec.side_jaw_radius); w.raw(",");
    w.key("corner_setback"); w.number(geom.corner_setback); w.raw(",");
    w.key("side_jaw_x"); w.number(geom.side_jaw_x); w.raw(",");
    w.key("head_spot"); w.vec3(geom.head_spot); w.raw(",");
    w.key("foot_spot"); w.vec3(geom.foot_spot); w.raw(",");
    w.key("center_spot"); w.vec3(geom.center_spot); w.raw(",");

    w.key("segments");
    w.raw("[");
    for (std::size_t i = 0; i < geom.segments.size(); ++i) {
        if (i > 0) w.raw(",");
        const auto& s = geom.segments[i];
        w.raw("{");
        w.key("id"); w.integer(s.id); w.raw(",");
        w.key("rail"); w.string(s.rail); w.raw(",");
        w.key("a"); w.vec2(s.a); w.raw(",");
        w.key("b"); w.vec2(s.b); w.raw(",");
        w.key("normal"); w.vec2(s.normal); w.raw(",");
        w.key("length"); w.number(s.length);
        w.raw("}");
    }
    w.raw("],");

    w.key("jaws");
    w.raw("[");
    for (std::size_t i = 0; i < geom.jaws.size(); ++i) {
        if (i > 0) w.raw(",");
        const auto& j = geom.jaws[i];
        w.raw("{");
        w.key("id"); w.integer(j.id); w.raw(",");
        w.key("pocket_index"); w.integer(j.pocket_index); w.raw(",");
        w.key("center"); w.vec2(j.center); w.raw(",");
        w.key("radius"); w.number(j.radius); w.raw(",");
        w.key("tangent"); w.vec2(j.tangent_point); w.raw(",");
        w.key("start_angle"); w.number(j.start_angle); w.raw(",");
        w.key("end_angle"); w.number(j.end_angle);
        w.raw("}");
    }
    w.raw("],");

    w.key("pockets");
    w.raw("[");
    for (std::size_t i = 0; i < geom.pockets.size(); ++i) {
        if (i > 0) w.raw(",");
        const auto& p = geom.pockets[i];
        w.raw("{");
        w.key("id"); w.integer(p.id); w.raw(",");
        w.key("kind"); w.string(pocket_kind_to_string(p.kind)); w.raw(",");
        w.key("center"); w.vec2(p.center); w.raw(",");
        w.key("drop_radius"); w.number(p.drop_radius); w.raw(",");
        w.key("opening"); w.number(p.opening);
        w.raw("}");
    }
    w.raw("]}");
    return w.str();
}

std::string to_json(const PhysicsConfig& cfg) {
    JsonWriter w;
    w.raw("{");
    w.key("g"); w.number(cfg.g); w.raw(",");
    w.key("mu_s"); w.number(cfg.mu_s); w.raw(",");
    w.key("mu_r"); w.number(cfg.mu_r); w.raw(",");
    w.key("mu_sp"); w.number(cfg.mu_sp); w.raw(",");
    w.key("e_bb"); w.number(cfg.e_bb); w.raw(",");
    w.key("mu_bb"); w.number(cfg.mu_bb); w.raw(",");
    w.key("e_c"); w.number(cfg.e_c); w.raw(",");
    w.key("mu_c"); w.number(cfg.mu_c); w.raw(",");
    w.key("cue_mass"); w.number(cfg.cue_mass); w.raw(",");
    w.key("e_tip"); w.number(cfg.e_tip); w.raw(",");
    w.key("k_squirt"); w.number(cfg.k_squirt); w.raw(",");
    w.key("mu_nap"); w.number(cfg.mu_nap); w.raw(",");
    w.key("dt_sub"); w.number(cfg.dt_sub); w.raw(",");
    w.key("sample_rate"); w.number(cfg.sample_rate); w.raw(",");
    w.key("max_time"); w.number(cfg.max_time); w.raw(",");
    w.key("eps_slide"); w.number(cfg.eps_slide); w.raw(",");
    w.key("eps_vel"); w.number(cfg.eps_vel); w.raw(",");
    w.key("eps_spin"); w.number(cfg.eps_spin); w.raw(",");
    w.key("max_tip_offset"); w.number(cfg.max_tip_offset); w.raw(",");
    w.key("pocket_rest_y"); w.number(cfg.pocket_rest_y); w.raw(",");
    w.key("cue_tip_radius"); w.number(cfg.cue_tip_radius); w.raw(",");
    w.key("cue_butt_radius"); w.number(cfg.cue_butt_radius); w.raw(",");
    w.key("enable_miscue"); w.boolean(cfg.enable_miscue);
    w.raw("}");
    return w.str();
}

std::string to_json(const TableState& state) {
    JsonWriter w;
    w.raw("{");
    w.key("balls");
    w.balls_array(state.balls);
    w.raw("}");
    return w.str();
}

std::string to_json(const ShotInput& input) {
    JsonWriter w;
    w.raw("{");
    w.key("cue_ball_id"); w.integer(input.cue_ball_id); w.raw(",");
    w.key("aim_yaw"); w.number(input.aim_yaw); w.raw(",");
    w.key("speed"); w.number(input.speed); w.raw(",");
    w.key("tip_x"); w.number(input.tip_x); w.raw(",");
    w.key("tip_y"); w.number(input.tip_y); w.raw(",");
    w.key("elevation_deg"); w.number(input.elevation_deg);
    w.raw("}");
    return w.str();
}

std::string to_json(const FrameSample& sample) {
    JsonWriter w;
    w.raw("{");
    w.key("time"); w.number(sample.time); w.raw(",");
    w.key("balls"); w.balls_array(sample.balls);
    w.raw("}");
    return w.str();
}

std::string to_json(const ShotEvent& event) {
    JsonWriter w;
    w.shot_event(event);
    return w.str();
}

std::string to_json_summary(const ShotRecord& record) {
    bool miscued = false;
    double grip_factor = 1.0;
    for (const auto& ev : record.events) {
        if (ev.type == ShotEventType::CueStrike) {
            miscued = ev.miscued;
            grip_factor = ev.grip_factor;
            break;
        }
    }

    JsonWriter w;
    w.raw("{");
    w.key("duration"); w.number(record.duration); w.raw(",");
    w.key("sample_count"); w.integer(static_cast<int>(record.samples.size())); w.raw(",");
    w.key("miscued"); w.boolean(miscued); w.raw(",");
    w.key("grip_factor"); w.number(grip_factor); w.raw(",");
    w.key("events");
    w.raw("[");
    for (std::size_t i = 0; i < record.events.size(); ++i) {
        if (i > 0) w.raw(",");
        w.shot_event(record.events[i]);
    }
    w.raw("],");
    w.key("final_state");
    w.raw("{");
    w.key("balls");
    w.balls_array(record.final_state.balls);
    w.raw("}}");
    return w.str();
}

std::string to_json(const PreviewResult& preview) {
    JsonWriter w;
    w.raw("{");
    w.key("cue_points");
    w.raw("[");
    for (std::size_t i = 0; i < preview.cue_points.size(); ++i) {
        if (i > 0) w.raw(",");
        w.vec3(preview.cue_points[i]);
    }
    w.raw("],");
    w.key("first_contact_ball_id"); w.integer(preview.first_contact_ball_id); w.raw(",");
    w.key("first_contact_time"); w.number(preview.first_contact_time); w.raw(",");
    w.key("ghost_ball_pos"); w.vec3(preview.ghost_ball_pos); w.raw(",");
    w.key("tangent_dir"); w.vec3(preview.tangent_dir); w.raw(",");
    w.key("object_points");
    w.raw("[");
    for (std::size_t i = 0; i < preview.object_points.size(); ++i) {
        if (i > 0) w.raw(",");
        w.vec3(preview.object_points[i]);
    }
    w.raw("],");
    w.key("will_pocket_object"); w.boolean(preview.will_pocket_object); w.raw(",");
    w.key("will_scratch"); w.boolean(preview.will_scratch); w.raw(",");
    w.key("pocketed_balls");
    w.raw("[");
    for (std::size_t i = 0; i < preview.pocketed_balls.size(); ++i) {
        if (i > 0) w.raw(",");
        const auto& pe = preview.pocketed_balls[i];
        w.raw("{");
        w.key("ball_id"); w.integer(pe.ball_id); w.raw(",");
        w.key("pocket_index"); w.integer(pe.pocket_index); w.raw(",");
        w.key("time"); w.number(pe.time);
        w.raw("}");
    }
    w.raw("]}");
    return w.str();
}

std::string to_json(const CueClearanceResult& res) {
    JsonWriter w;
    w.raw("{");
    w.key("min_elevation_deg"); w.number(res.min_elevation_deg); w.raw(",");
    w.key("blocker_type"); w.string(cue_blocker_type_to_string(res.blocker_type)); w.raw(",");
    w.key("blocker_ball_id"); w.integer(res.blocker_ball_id); w.raw(",");
    w.key("blocker_dist"); w.number(res.blocker_dist);
    w.raw("}");
    return w.str();
}

// ---------------------------------------------------------------------------
// Deserializers
// ---------------------------------------------------------------------------
bool from_json(std::string_view json, TableSpec& out, std::string* err_out) {
    JsonValue root;
    JsonParser parser(json);
    if (!parser.parse(root, err_out)) return false;
    if (!root.is_object()) {
        if (err_out) *err_out = "TableSpec must be a JSON object";
        return false;
    }

    TableSpec spec = out;
    if (!read_opt_double(root, "length", spec.length, err_out) ||
        !read_opt_double(root, "width", spec.width, err_out) ||
        !read_opt_double(root, "ball_radius", spec.ball_radius, err_out) ||
        !read_opt_double(root, "ball_mass", spec.ball_mass, err_out) ||
        !read_opt_double(root, "cushion_height", spec.cushion_height, err_out) ||
        !read_opt_double(root, "corner_opening", spec.corner_opening, err_out) ||
        !read_opt_double(root, "side_opening", spec.side_opening, err_out) ||
        !read_opt_double(root, "corner_jaw_radius", spec.corner_jaw_radius, err_out) ||
        !read_opt_double(root, "side_jaw_radius", spec.side_jaw_radius, err_out) ||
        !read_opt_double(root, "corner_drop_offset", spec.corner_drop_offset, err_out) ||
        !read_opt_double(root, "corner_drop_radius", spec.corner_drop_radius, err_out) ||
        !read_opt_double(root, "side_drop_offset", spec.side_drop_offset, err_out) ||
        !read_opt_double(root, "side_drop_radius", spec.side_drop_radius, err_out) ||
        !read_opt_double(root, "head_spot_x", spec.head_spot_x, err_out) ||
        !read_opt_double(root, "foot_spot_x", spec.foot_spot_x, err_out)) {
        return false;
    }

    auto check_range = [&](const char* name, double v, double lo, double hi) -> bool {
        if (!std::isfinite(v) || v < lo || v > hi) {
            if (err_out) {
                *err_out = std::string("TableSpec '") + name + "' out of safe range";
            }
            return false;
        }
        return true;
    };

    if (!check_range("length", spec.length, 2.20, 2.90) ||
        !check_range("width", spec.width, 1.10, 1.45) ||
        !check_range("ball_radius", spec.ball_radius, 0.024, 0.032) ||
        !check_range("ball_mass", spec.ball_mass, 0.12, 0.25) ||
        !check_range("cushion_height", spec.cushion_height, 0.025, 0.045) ||
        !check_range("corner_opening", spec.corner_opening, 0.076, 0.098) ||
        !check_range("side_opening", spec.side_opening, 0.078, 0.102) ||
        !check_range("corner_jaw_radius", spec.corner_jaw_radius, 0.036, 0.054) ||
        !check_range("side_jaw_radius", spec.side_jaw_radius, 0.032, 0.048) ||
        !check_range("corner_drop_offset", spec.corner_drop_offset, 0.015, 0.050) ||
        !check_range("corner_drop_radius", spec.corner_drop_radius, 0.042, 0.068) ||
        !check_range("side_drop_offset", spec.side_drop_offset, 0.060, 0.105) ||
        !check_range("side_drop_radius", spec.side_drop_radius, 0.040, 0.064)) {
        return false;
    }

    const double min_opening = 2.0 * spec.ball_radius + 0.012;
    if (!(spec.corner_opening > min_opening)) {
        if (err_out) *err_out = "TableSpec corner_opening must exceed 2*ball_radius + 0.012";
        return false;
    }
    if (!(spec.side_opening > min_opening)) {
        if (err_out) *err_out = "TableSpec side_opening must exceed 2*ball_radius + 0.012";
        return false;
    }

    const double max_spot_x = spec.half_length() - spec.ball_radius;
    if (!std::isfinite(spec.head_spot_x) || std::abs(spec.head_spot_x) >= max_spot_x ||
        !std::isfinite(spec.foot_spot_x) || std::abs(spec.foot_spot_x) >= max_spot_x) {
        if (err_out) *err_out = "TableSpec head_spot_x/foot_spot_x must lie inside playing length";
        return false;
    }

    out = spec;
    return true;
}

bool from_json(std::string_view json, PhysicsConfig& out, std::string* err_out) {
    JsonValue root;
    JsonParser parser(json);
    if (!parser.parse(root, err_out)) return false;
    if (!root.is_object()) {
        if (err_out) *err_out = "PhysicsConfig must be a JSON object";
        return false;
    }
    PhysicsConfig cfg = out;
    if (!read_opt_double(root, "g", cfg.g, err_out) ||
        !read_opt_double(root, "mu_s", cfg.mu_s, err_out) ||
        !read_opt_double(root, "mu_r", cfg.mu_r, err_out) ||
        !read_opt_double(root, "mu_sp", cfg.mu_sp, err_out) ||
        !read_opt_double(root, "e_bb", cfg.e_bb, err_out) ||
        !read_opt_double(root, "mu_bb", cfg.mu_bb, err_out) ||
        !read_opt_double(root, "e_c", cfg.e_c, err_out) ||
        !read_opt_double(root, "mu_c", cfg.mu_c, err_out) ||
        !read_opt_double(root, "cue_mass", cfg.cue_mass, err_out) ||
        !read_opt_double(root, "e_tip", cfg.e_tip, err_out) ||
        !read_opt_double(root, "k_squirt", cfg.k_squirt, err_out) ||
        !read_opt_double(root, "mu_nap", cfg.mu_nap, err_out) ||
        !read_opt_double(root, "dt_sub", cfg.dt_sub, err_out) ||
        !read_opt_double(root, "sample_rate", cfg.sample_rate, err_out) ||
        !read_opt_double(root, "max_time", cfg.max_time, err_out) ||
        !read_opt_double(root, "eps_slide", cfg.eps_slide, err_out) ||
        !read_opt_double(root, "eps_vel", cfg.eps_vel, err_out) ||
        !read_opt_double(root, "eps_spin", cfg.eps_spin, err_out) ||
        !read_opt_double(root, "max_tip_offset", cfg.max_tip_offset, err_out) ||
        !read_opt_double(root, "pocket_rest_y", cfg.pocket_rest_y, err_out) ||
        !read_opt_double(root, "cue_tip_radius", cfg.cue_tip_radius, err_out) ||
        !read_opt_double(root, "cue_butt_radius", cfg.cue_butt_radius, err_out) ||
        !read_opt_bool(root, "enable_miscue", cfg.enable_miscue, err_out)) {
        return false;
    }
    if (cfg.cue_mass <= 0.0 || cfg.dt_sub <= 0.0 || cfg.sample_rate <= 0.0 || cfg.max_time <= 0.0) {
        if (err_out) *err_out = "PhysicsConfig parameters cue_mass, dt_sub, sample_rate, max_time must be > 0";
        return false;
    }
    if (!(cfg.cue_tip_radius > 0.003 && cfg.cue_tip_radius < 0.012)) {
        if (err_out) *err_out = "PhysicsConfig cue_tip_radius must be in (0.003, 0.012)";
        return false;
    }
    if (!(cfg.cue_butt_radius > 0.010 && cfg.cue_butt_radius < 0.025)) {
        if (err_out) *err_out = "PhysicsConfig cue_butt_radius must be in (0.010, 0.025)";
        return false;
    }
    out = cfg;
    return true;
}

bool from_json(std::string_view json, TableState& out, std::string* err_out) {
    JsonValue root;
    JsonParser parser(json);
    if (!parser.parse(root, err_out)) return false;
    if (!root.is_object()) {
        if (err_out) *err_out = "TableState must be a JSON object";
        return false;
    }
    const JsonValue* balls = root.find("balls");
    if (!balls || !balls->is_array()) {
        if (err_out) *err_out = "TableState must contain a 'balls' array";
        return false;
    }
    TableState state;
    state.balls.reserve(balls->as_array().size());
    for (const auto& elem : balls->as_array()) {
        BallState b;
        if (!parse_ball_state(elem, b, err_out)) return false;
        state.balls.push_back(b);
    }
    out = std::move(state);
    return true;
}

bool from_json(std::string_view json, ShotInput& out, std::string* err_out) {
    JsonValue root;
    JsonParser parser(json);
    if (!parser.parse(root, err_out)) return false;
    if (!root.is_object()) {
        if (err_out) *err_out = "ShotInput must be a JSON object";
        return false;
    }
    ShotInput in = out;
    if (!read_opt_int(root, "cue_ball_id", in.cue_ball_id, err_out) ||
        !read_opt_double(root, "aim_yaw", in.aim_yaw, err_out) ||
        !read_opt_double(root, "speed", in.speed, err_out) ||
        !read_opt_double(root, "tip_x", in.tip_x, err_out) ||
        !read_opt_double(root, "tip_y", in.tip_y, err_out) ||
        !read_opt_double(root, "elevation_deg", in.elevation_deg, err_out)) {
        return false;
    }
    out = in;
    return true;
}

bool from_json(std::string_view json, FrameSample& out, std::string* err_out) {
    JsonValue root;
    JsonParser parser(json);
    if (!parser.parse(root, err_out)) return false;
    if (!root.is_object()) {
        if (err_out) *err_out = "FrameSample must be a JSON object";
        return false;
    }
    FrameSample sample;
    if (!read_opt_double(root, "time", sample.time, err_out)) return false;
    const JsonValue* balls = root.find("balls");
    if (!balls || !balls->is_array()) {
        if (err_out) *err_out = "FrameSample must contain a 'balls' array";
        return false;
    }
    sample.balls.reserve(balls->as_array().size());
    for (const auto& elem : balls->as_array()) {
        BallState b;
        if (!parse_ball_state(elem, b, err_out)) return false;
        sample.balls.push_back(b);
    }
    out = std::move(sample);
    return true;
}

bool from_json(std::string_view json, PreviewResult& out, std::string* err_out) {
    JsonValue root;
    JsonParser parser(json);
    if (!parser.parse(root, err_out)) return false;
    if (!root.is_object()) {
        if (err_out) *err_out = "PreviewResult must be a JSON object";
        return false;
    }
    PreviewResult p;
    if (const auto* cp = root.find("cue_points")) {
        if (!cp->is_array()) {
            if (err_out) *err_out = "cue_points must be an array";
            return false;
        }
        for (const auto& elem : cp->as_array()) {
            Vec3 v;
            if (!read_vec3(elem, v, err_out, "cue_points[]")) return false;
            p.cue_points.push_back(v);
        }
    }
    if (!read_opt_int(root, "first_contact_ball_id", p.first_contact_ball_id, err_out) ||
        !read_opt_double(root, "first_contact_time", p.first_contact_time, err_out)) {
        return false;
    }
    if (const auto* gp = root.find("ghost_ball_pos")) {
        if (!read_vec3(*gp, p.ghost_ball_pos, err_out, "ghost_ball_pos")) return false;
    }
    if (const auto* td = root.find("tangent_dir")) {
        if (!read_vec3(*td, p.tangent_dir, err_out, "tangent_dir")) return false;
    }
    if (const auto* op = root.find("object_points")) {
        if (!op->is_array()) {
            if (err_out) *err_out = "object_points must be an array";
            return false;
        }
        for (const auto& elem : op->as_array()) {
            Vec3 v;
            if (!read_vec3(elem, v, err_out, "object_points[]")) return false;
            p.object_points.push_back(v);
        }
    }
    if (const auto* wpo = root.find("will_pocket_object")) {
        if (!wpo->is_bool()) {
            if (err_out) *err_out = "will_pocket_object must be a boolean";
            return false;
        }
        p.will_pocket_object = wpo->as_bool();
    }
    if (const auto* ws = root.find("will_scratch")) {
        if (!ws->is_bool()) {
            if (err_out) *err_out = "will_scratch must be a boolean";
            return false;
        }
        p.will_scratch = ws->as_bool();
    }
    if (const auto* pb = root.find("pocketed_balls")) {
        if (!pb->is_array()) {
            if (err_out) *err_out = "pocketed_balls must be an array";
            return false;
        }
        for (const auto& elem : pb->as_array()) {
            if (!elem.is_object()) {
                if (err_out) *err_out = "pocketed_balls[] must be an object";
                return false;
            }
            PreviewPocketEvent ev;
            if (!read_opt_int(elem, "ball_id", ev.ball_id, err_out) ||
                !read_opt_int(elem, "pocket_index", ev.pocket_index, err_out) ||
                !read_opt_double(elem, "time", ev.time, err_out)) {
                return false;
            }
            p.pocketed_balls.push_back(ev);
        }
    }
    out = std::move(p);
    return true;
}

}  // namespace billiards
