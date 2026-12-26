#pragma once

#include <algorithm>
#include <cmath>
#include <numbers>

namespace billiards {

inline constexpr double kPi = std::numbers::pi_v<double>;
inline constexpr double kHalfPi = kPi * 0.5;
inline constexpr double kTwoPi = kPi * 2.0;

inline constexpr double deg_to_rad(double deg) noexcept { return deg * (kPi / 180.0); }
inline constexpr double rad_to_deg(double rad) noexcept { return rad * (180.0 / kPi); }

inline constexpr double clamp_d(double v, double lo, double hi) noexcept {
    return (v < lo) ? lo : ((v > hi) ? hi : v);
}

struct Vec2 {
    double x = 0.0;
    double y = 0.0;

    constexpr Vec2() noexcept = default;
    constexpr Vec2(double x_, double y_) noexcept : x(x_), y(y_) {}

    constexpr Vec2 operator+(const Vec2& o) const noexcept { return {x + o.x, y + o.y}; }
    constexpr Vec2 operator-(const Vec2& o) const noexcept { return {x - o.x, y - o.y}; }
    constexpr Vec2 operator-() const noexcept { return {-x, -y}; }
    constexpr Vec2 operator*(double s) const noexcept { return {x * s, y * s}; }
    constexpr Vec2 operator/(double s) const noexcept { return {x / s, y / s}; }

    constexpr Vec2& operator+=(const Vec2& o) noexcept {
        x += o.x;
        y += o.y;
        return *this;
    }
    constexpr Vec2& operator-=(const Vec2& o) noexcept {
        x -= o.x;
        y -= o.y;
        return *this;
    }
    constexpr Vec2& operator*=(double s) noexcept {
        x *= s;
        y *= s;
        return *this;
    }

    constexpr double length_sq() const noexcept { return x * x + y * y; }
    double length() const noexcept { return std::sqrt(length_sq()); }

    Vec2 normalized(double eps = 1e-12) const noexcept {
        const double len = length();
        if (len <= eps) return {0.0, 0.0};
        return {x / len, y / len};
    }

    bool is_finite() const noexcept { return std::isfinite(x) && std::isfinite(y); }
};

inline constexpr Vec2 operator*(double s, const Vec2& v) noexcept { return v * s; }
inline constexpr double dot(const Vec2& a, const Vec2& b) noexcept { return a.x * b.x + a.y * b.y; }
inline constexpr double cross(const Vec2& a, const Vec2& b) noexcept { return a.x * b.y - a.y * b.x; }

struct Vec3 {
    double x = 0.0;
    double y = 0.0;
    double z = 0.0;

    constexpr Vec3() noexcept = default;
    constexpr Vec3(double x_, double y_, double z_) noexcept : x(x_), y(y_), z(z_) {}

    constexpr Vec3 operator+(const Vec3& o) const noexcept { return {x + o.x, y + o.y, z + o.z}; }
    constexpr Vec3 operator-(const Vec3& o) const noexcept { return {x - o.x, y - o.y, z - o.z}; }
    constexpr Vec3 operator-() const noexcept { return {-x, -y, -z}; }
    constexpr Vec3 operator*(double s) const noexcept { return {x * s, y * s, z * s}; }
    constexpr Vec3 operator/(double s) const noexcept { return {x / s, y / s, z / s}; }

    constexpr Vec3& operator+=(const Vec3& o) noexcept {
        x += o.x;
        y += o.y;
        z += o.z;
        return *this;
    }
    constexpr Vec3& operator-=(const Vec3& o) noexcept {
        x -= o.x;
        y -= o.y;
        z -= o.z;
        return *this;
    }
    constexpr Vec3& operator*=(double s) noexcept {
        x *= s;
        y *= s;
        z *= s;
        return *this;
    }

    constexpr double length_sq() const noexcept { return x * x + y * y + z * z; }
    double length() const noexcept { return std::sqrt(length_sq()); }
    constexpr double xz_length_sq() const noexcept { return x * x + z * z; }
    double xz_length() const noexcept { return std::sqrt(xz_length_sq()); }
    constexpr Vec2 xz() const noexcept { return {x, z}; }

    Vec3 normalized(double eps = 1e-12) const noexcept {
        const double len = length();
        if (len <= eps) return {0.0, 0.0, 0.0};
        return {x / len, y / len, z / len};
    }

    bool is_finite() const noexcept {
        return std::isfinite(x) && std::isfinite(y) && std::isfinite(z);
    }
};

inline constexpr Vec3 operator*(double s, const Vec3& v) noexcept { return v * s; }
inline constexpr double dot(const Vec3& a, const Vec3& b) noexcept {
    return a.x * b.x + a.y * b.y + a.z * b.z;
}
inline constexpr Vec3 cross(const Vec3& a, const Vec3& b) noexcept {
    return {
        a.y * b.z - a.z * b.y,
        a.z * b.x - a.x * b.z,
        a.x * b.y - a.y * b.x,
    };
}
inline constexpr Vec3 lerp(const Vec3& a, const Vec3& b, double t) noexcept {
    return a + (b - a) * t;
}

// Stored as (x, y, z, w) matching Godot Quaternion(x, y, z, w).
struct Quat {
    double x = 0.0;
    double y = 0.0;
    double z = 0.0;
    double w = 1.0;

    constexpr Quat() noexcept = default;
    constexpr Quat(double x_, double y_, double z_, double w_) noexcept
        : x(x_), y(y_), z(z_), w(w_) {}

    static constexpr Quat identity() noexcept { return {0.0, 0.0, 0.0, 1.0}; }

    static Quat from_axis_angle(const Vec3& axis, double angle_rad) noexcept {
        const double len = axis.length();
        if (len <= 1e-15 || std::abs(angle_rad) <= 1e-15) return identity();
        const double half = 0.5 * angle_rad;
        const double s = std::sin(half) / len;
        return {axis.x * s, axis.y * s, axis.z * s, std::cos(half)};
    }

    constexpr double length_sq() const noexcept { return x * x + y * y + z * z + w * w; }
    double length() const noexcept { return std::sqrt(length_sq()); }

    Quat normalized() const noexcept {
        const double len = length();
        if (len <= 1e-15) return identity();
        const double inv = 1.0 / len;
        return {x * inv, y * inv, z * inv, w * inv};
    }

    constexpr Quat operator*(const Quat& o) const noexcept {
        return {
            w * o.x + x * o.w + y * o.z - z * o.y,
            w * o.y - x * o.z + y * o.w + z * o.x,
            w * o.z + x * o.y - y * o.x + z * o.w,
            w * o.w - x * o.x - y * o.y - z * o.z,
        };
    }

    bool is_finite() const noexcept {
        return std::isfinite(x) && std::isfinite(y) && std::isfinite(z) && std::isfinite(w);
    }

    static constexpr double dot(const Quat& a, const Quat& b) noexcept {
        return a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w;
    }

    static Quat slerp(const Quat& a_in, const Quat& b_in, double t) noexcept {
        const Quat a = a_in.normalized();
        Quat b = b_in.normalized();
        double cos_theta = dot(a, b);
        if (cos_theta < 0.0) {
            b = {-b.x, -b.y, -b.z, -b.w};
            cos_theta = -cos_theta;
        }
        if (cos_theta > 0.99995) {
            return Quat{
                a.x + (b.x - a.x) * t,
                a.y + (b.y - a.y) * t,
                a.z + (b.z - a.z) * t,
                a.w + (b.w - a.w) * t,
            }.normalized();
        }
        cos_theta = clamp_d(cos_theta, -1.0, 1.0);
        const double theta = std::acos(cos_theta);
        const double sin_theta = std::sin(theta);
        const double wa = std::sin((1.0 - t) * theta) / sin_theta;
        const double wb = std::sin(t * theta) / sin_theta;
        return Quat{
            wa * a.x + wb * b.x,
            wa * a.y + wb * b.y,
            wa * a.z + wb * b.z,
            wa * a.w + wb * b.w,
        }.normalized();
    }
};

}  // namespace billiards
