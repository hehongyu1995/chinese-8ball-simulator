#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>

#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <string>
#include <vector>

namespace fs = std::filesystem;

namespace {

constexpr double kPi = 3.14159265358979323846;
constexpr double kTau = 2.0 * kPi;

struct Vec2 {
    double x = 0.0;
    double y = 0.0;
};

struct Vec3 {
    double x = 0.0;
    double y = 0.0;
    double z = 0.0;
};

struct ColorRGB {
    double r = 0.0;
    double g = 0.0;
    double b = 0.0;
};

inline double clamp01(double v) {
    return v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : v);
}

inline double lerp(double a, double b, double t) {
    return a + (b - a) * t;
}

inline ColorRGB lerp_rgb(const ColorRGB& a, const ColorRGB& b, double t) {
    return {lerp(a.r, b.r, t), lerp(a.g, b.g, t), lerp(a.b, b.b, t)};
}

inline ColorRGB rgb255(int r, int g, int b) {
    return {r / 255.0, g / 255.0, b / 255.0};
}

inline double smoothstep(double edge0, double edge1, double x) {
    double t = clamp01((x - edge0) / (edge1 - edge0));
    return t * t * (3.0 - 2.0 * t);
}

inline uint8_t to_u8(double v) {
    int iv = static_cast<int>(std::lround(clamp01(v) * 255.0));
    return static_cast<uint8_t>(std::clamp(iv, 0, 255));
}

inline int wrap_i(int v, int period) {
    int r = v % period;
    return r < 0 ? r + period : r;
}

inline double wrap_delta(double d, double period) {
    d = std::fmod(d + period * 0.5, period);
    if (d < 0.0) d += period;
    return d - period * 0.5;
}

inline double dot3(const Vec3& a, const Vec3& b) {
    return a.x * b.x + a.y * b.y + a.z * b.z;
}

inline Vec3 normalize3(const Vec3& v) {
    double len = std::sqrt(v.x * v.x + v.y * v.y + v.z * v.z);
    if (len < 1e-12) return {0.0, 0.0, 1.0};
    return {v.x / len, v.y / len, v.z / len};
}

// Deterministic SplitMix64 PRNG for reproducible procedural baking.
class Rng {
public:
    explicit Rng(uint64_t seed) : state_(seed) {}

    uint64_t next_u64() {
        uint64_t z = (state_ += 0x9E3779B97F4A7C15ULL);
        z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
        z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
        return z ^ (z >> 31);
    }

    double uniform01() {
        return (next_u64() >> 11) * (1.0 / 9007199254740992.0);
    }

    double range(double lo, double hi) {
        return lo + (hi - lo) * uniform01();
    }

private:
    uint64_t state_;
};

// Stateless integer hash returning [0, 1).
inline double hash2i(int x, int y, uint32_t seed) {
    uint64_t h = static_cast<uint64_t>(static_cast<uint32_t>(x)) * 0x9E3779B185EBCA87ULL;
    h ^= static_cast<uint64_t>(static_cast<uint32_t>(y)) * 0xC2B2AE3D27D4EB4FULL;
    h ^= static_cast<uint64_t>(seed) * 0x165667B19E3779F9ULL;
    h ^= h >> 30;
    h *= 0xBF58476D1CE4E5B9ULL;
    h ^= h >> 27;
    h *= 0x94D049BB133111EBULL;
    h ^= h >> 31;
    return (h >> 11) * (1.0 / 9007199254740992.0);
}

inline double hash3i(int x, int y, int z, uint32_t seed) {
    uint64_t h = static_cast<uint64_t>(static_cast<uint32_t>(x)) * 0x9E3779B185EBCA87ULL;
    h ^= static_cast<uint64_t>(static_cast<uint32_t>(y)) * 0xC2B2AE3D27D4EB4FULL;
    h ^= static_cast<uint64_t>(static_cast<uint32_t>(z)) * 0x165667B19E3779F9ULL;
    h ^= static_cast<uint64_t>(seed) * 0x27D4EB2F165667C5ULL;
    h ^= h >> 30;
    h *= 0xBF58476D1CE4E5B9ULL;
    h ^= h >> 27;
    h *= 0x94D049BB133111EBULL;
    h ^= h >> 31;
    return (h >> 11) * (1.0 / 9007199254740992.0);
}

// Smooth periodic 2D value noise over unit UV [0, 1)^2 with integer periods px, py.
double periodic_value_noise(double u, double v, int px, int py, uint32_t seed) {
    double gx = u * px;
    double gy = v * py;
    int ix = static_cast<int>(std::floor(gx));
    int iy = static_cast<int>(std::floor(gy));
    double fx = gx - ix;
    double fy = gy - iy;
    double sx = fx * fx * fx * (fx * (fx * 6.0 - 15.0) + 10.0);
    double sy = fy * fy * fy * (fy * (fy * 6.0 - 15.0) + 10.0);

    int x0 = wrap_i(ix, px);
    int x1 = wrap_i(ix + 1, px);
    int y0 = wrap_i(iy, py);
    int y1 = wrap_i(iy + 1, py);

    double n00 = hash2i(x0, y0, seed);
    double n10 = hash2i(x1, y0, seed);
    double n01 = hash2i(x0, y1, seed);
    double n11 = hash2i(x1, y1, seed);
    return lerp(lerp(n00, n10, sx), lerp(n01, n11, sx), sy);
}

double periodic_fbm(double u, double v, int base_px, int base_py, int octaves, uint32_t seed) {
    double sum = 0.0;
    double amp = 0.5;
    double norm = 0.0;
    int px = base_px;
    int py = base_py;
    for (int i = 0; i < octaves; ++i) {
        sum += amp * periodic_value_noise(u, v, px, py, seed + static_cast<uint32_t>(i * 97));
        norm += amp;
        amp *= 0.5;
        px *= 2;
        py *= 2;
    }
    return sum / norm;
}

// 3D value noise for seam-free sampling directly on the unit sphere.
double value_noise_3d(double x, double y, double z, uint32_t seed) {
    int ix = static_cast<int>(std::floor(x));
    int iy = static_cast<int>(std::floor(y));
    int iz = static_cast<int>(std::floor(z));
    double fx = x - ix;
    double fy = y - iy;
    double fz = z - iz;
    double sx = fx * fx * (3.0 - 2.0 * fx);
    double sy = fy * fy * (3.0 - 2.0 * fy);
    double sz = fz * fz * (3.0 - 2.0 * fz);

    double c000 = hash3i(ix, iy, iz, seed);
    double c100 = hash3i(ix + 1, iy, iz, seed);
    double c010 = hash3i(ix, iy + 1, iz, seed);
    double c110 = hash3i(ix + 1, iy + 1, iz, seed);
    double c001 = hash3i(ix, iy, iz + 1, seed);
    double c101 = hash3i(ix + 1, iy, iz + 1, seed);
    double c011 = hash3i(ix, iy + 1, iz + 1, seed);
    double c111 = hash3i(ix + 1, iy + 1, iz + 1, seed);

    double x00 = lerp(c000, c100, sx);
    double x10 = lerp(c010, c110, sx);
    double x01 = lerp(c001, c101, sx);
    double x11 = lerp(c011, c111, sx);
    return lerp(lerp(x00, x10, sy), lerp(x01, x11, sy), sz);
}

double fbm_3d(const Vec3& p, int octaves, uint32_t seed) {
    double sum = 0.0;
    double amp = 0.5;
    double norm = 0.0;
    double freq = 1.0;
    for (int i = 0; i < octaves; ++i) {
        sum += amp * value_noise_3d(p.x * freq, p.y * freq, p.z * freq, seed + static_cast<uint32_t>(i * 53));
        norm += amp;
        amp *= 0.5;
        freq *= 2.03;
    }
    return sum / norm;
}

struct WorleyResult {
    double f1 = 0.0;
    double f2 = 0.0;
    double id = 0.0;
};

// Periodic 2D Worley / Voronoi noise over [0, 1)^2 with integer cell counts px, py.
WorleyResult periodic_worley(double u, double v, int px, int py, uint32_t seed, double jitter = 0.86) {
    double gx = u * px;
    double gy = v * py;
    int ix = static_cast<int>(std::floor(gx));
    int iy = static_cast<int>(std::floor(gy));
    double fx = gx - ix;
    double fy = gy - iy;

    double best1 = 1e9;
    double best2 = 1e9;
    double best_id = 0.0;

    for (int dy = -1; dy <= 1; ++dy) {
        for (int dx = -1; dx <= 1; ++dx) {
            int cx = wrap_i(ix + dx, px);
            int cy = wrap_i(iy + dy, py);
            double ox = dx + 0.5 + (hash2i(cx, cy, seed) - 0.5) * jitter;
            double oy = dy + 0.5 + (hash2i(cx, cy, seed + 17U) - 0.5) * jitter;
            double rx = ox - fx;
            double ry = oy - fy;
            double d = std::sqrt(rx * rx + ry * ry);
            if (d < best1) {
                best2 = best1;
                best1 = d;
                best_id = hash2i(cx, cy, seed + 91U);
            } else if (d < best2) {
                best2 = d;
            }
        }
    }
    return {best1, best2, best_id};
}

// Generic PNG writer via ImageIO (no gamma transform, raw 8-bit buffers).
bool write_png(const fs::path& out_path, int w, int h, int channels, const uint8_t* data) {
    fs::create_directories(out_path.parent_path());

    CGColorSpaceRef cs = nullptr;
    CGBitmapInfo info = kCGBitmapByteOrderDefault;
    if (channels == 1) {
        cs = CGColorSpaceCreateDeviceGray();
        info |= kCGImageAlphaNone;
    } else if (channels == 3) {
        cs = CGColorSpaceCreateDeviceRGB();
        info |= kCGImageAlphaNone;
    } else if (channels == 4) {
        cs = CGColorSpaceCreateDeviceRGB();
        info |= kCGImageAlphaLast;
    } else {
        return false;
    }

    const size_t byte_count = static_cast<size_t>(w) * static_cast<size_t>(h) * static_cast<size_t>(channels);
    CGDataProviderRef provider = CGDataProviderCreateWithData(nullptr, data, byte_count, nullptr);
    CGImageRef image = CGImageCreate(
        static_cast<size_t>(w),
        static_cast<size_t>(h),
        8,
        static_cast<size_t>(channels * 8),
        static_cast<size_t>(w * channels),
        cs,
        info,
        provider,
        nullptr,
        false,
        kCGRenderingIntentDefault);

    std::string path_str = out_path.string();
    CFURLRef url = CFURLCreateFromFileSystemRepresentation(
        kCFAllocatorDefault,
        reinterpret_cast<const UInt8*>(path_str.c_str()),
        static_cast<CFIndex>(path_str.size()),
        false);
    CGImageDestinationRef dest = CGImageDestinationCreateWithURL(url, CFSTR("public.png"), 1, nullptr);

    bool ok = false;
    if (dest && image) {
        CGImageDestinationAddImage(dest, image, nullptr);
        ok = CGImageDestinationFinalize(dest);
    }

    if (dest) CFRelease(dest);
    if (url) CFRelease(url);
    if (image) CGImageRelease(image);
    if (provider) CGDataProviderRelease(provider);
    if (cs) CGColorSpaceRelease(cs);

    if (!ok) {
        std::fprintf(stderr, "ERROR: Failed to write PNG %s\n", path_str.c_str());
    }
    return ok;
}

// Converts a seamless periodic heightfield to an OpenGL/Godot tangent-space normal map
// (flat = (128, 128, 255), +X right, +Y up in UV space).
std::vector<uint8_t> height_to_normal_rgb(const std::vector<double>& height, int w, int h, double strength) {
    std::vector<uint8_t> rgb(static_cast<size_t>(w) * static_cast<size_t>(h) * 3, 0);
    auto sample = [&](int x, int y) -> double {
        return height[static_cast<size_t>(wrap_i(y, h)) * static_cast<size_t>(w) + static_cast<size_t>(wrap_i(x, w))];
    };

    for (int y = 0; y < h; ++y) {
        for (int x = 0; x < w; ++x) {
            double tl = sample(x - 1, y - 1);
            double t  = sample(x,     y - 1);
            double tr = sample(x + 1, y - 1);
            double l  = sample(x - 1, y);
            double r  = sample(x + 1, y);
            double bl = sample(x - 1, y + 1);
            double b  = sample(x,     y + 1);
            double br = sample(x + 1, y + 1);

            // Sobel gradients: +X is right, +Y_up is row decreasing (top - bottom).
            double dh_dx = ((tr + 2.0 * r + br) - (tl + 2.0 * l + bl)) * (1.0 / 8.0) * strength;
            double dh_dy_up = ((tl + 2.0 * t + tr) - (bl + 2.0 * b + br)) * (1.0 / 8.0) * strength;

            Vec3 n = normalize3({-dh_dx, -dh_dy_up, 1.0});
            size_t idx = (static_cast<size_t>(y) * static_cast<size_t>(w) + static_cast<size_t>(x)) * 3;
            rgb[idx + 0] = to_u8(n.x * 0.5 + 0.5);
            rgb[idx + 1] = to_u8(n.y * 0.5 + 0.5);
            rgb[idx + 2] = to_u8(n.z * 0.5 + 0.5);
        }
    }
    return rgb;
}

// Loads Arial Bold via CoreGraphics/CoreText, with fallback to HelveticaNeue-Bold.
CTFontRef load_ball_font(double size_pt) {
    const char* arial_bold_path = "/System/Library/Fonts/Supplemental/Arial Bold.ttf";
    if (fs::exists(arial_bold_path)) {
        CGDataProviderRef dp = CGDataProviderCreateWithFilename(arial_bold_path);
        if (dp) {
            CGFontRef cg_font = CGFontCreateWithDataProvider(dp);
            CGDataProviderRelease(dp);
            if (cg_font) {
                CTFontRef ct_font = CTFontCreateWithGraphicsFont(cg_font, size_pt, nullptr, nullptr);
                CGFontRelease(cg_font);
                if (ct_font) return ct_font;
            }
        }
    }
    CTFontRef fallback = CTFontCreateWithName(CFSTR("HelveticaNeue-Bold"), size_pt, nullptr);
    return fallback;
}

struct AlphaMask {
    int w = 0;
    int h = 0;
    std::vector<float> a;

    float sample_bilinear(double nx, double ny) const {
        // nx, ny in [-1, 1] -> pixel center coordinates.
        double px = (nx * 0.5 + 0.5) * w - 0.5;
        double py = (ny * 0.5 + 0.5) * h - 0.5;
        if (px < -1.0 || py < -1.0 || px > w || py > h) return 0.0f;

        int x0 = static_cast<int>(std::floor(px));
        int y0 = static_cast<int>(std::floor(py));
        double fx = px - x0;
        double fy = py - y0;

        auto get = [&](int ix, int iy) -> float {
            if (ix < 0 || ix >= w || iy < 0 || iy >= h) return 0.0f;
            return a[static_cast<size_t>(iy) * static_cast<size_t>(w) + static_cast<size_t>(ix)];
        };

        float v00 = get(x0, y0);
        float v10 = get(x0 + 1, y0);
        float v01 = get(x0, y0 + 1);
        float v11 = get(x0 + 1, y0 + 1);
        float top = static_cast<float>(lerp(v00, v10, fx));
        float bot = static_cast<float>(lerp(v01, v11, fx));
        return static_cast<float>(lerp(top, bot, fy));
    }
};

// Renders ultra-crisp bold numeral (with authentic underline bar for 6 and 9)
// centered optically inside a 256x256 grayscale alpha mask.
AlphaMask render_ball_number_mask(int ball_id, int size = 256) {
    AlphaMask mask;
    mask.w = size;
    mask.h = size;
    mask.a.assign(static_cast<size_t>(size) * static_cast<size_t>(size), 0.0f);

    std::string text = std::to_string(ball_id);
    const bool two_digit = (ball_id >= 10);
    const bool needs_underline = (ball_id == 6 || ball_id == 9);

    // Choose initial font point size and tighten tracking slightly for 10..15.
    double font_size = two_digit ? 154.0 : (needs_underline ? 166.0 : 182.0);
    double kern_val = two_digit ? -7.0 : 0.0;

    CTFontRef font = load_ball_font(font_size);
    CFStringRef cf_text = CFStringCreateWithCString(kCFAllocatorDefault, text.c_str(), kCFStringEncodingUTF8);
    CFNumberRef cf_kern = CFNumberCreate(kCFAllocatorDefault, kCFNumberDoubleType, &kern_val);

    const void* keys[3] = {kCTFontAttributeName, kCTKernAttributeName, kCTForegroundColorFromContextAttributeName};
    const void* vals[3] = {font, cf_kern, kCFBooleanTrue};
    CFDictionaryRef attrs = CFDictionaryCreate(
        kCFAllocatorDefault, keys, vals, 3, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFAttributedStringRef attr_str = CFAttributedStringCreate(kCFAllocatorDefault, cf_text, attrs);
    CTLineRef line = CTLineCreateWithAttributedString(attr_str);

    // Create high-precision 8-bit grayscale bitmap context for rendering.
    std::vector<uint8_t> buf(static_cast<size_t>(size) * static_cast<size_t>(size), 0);
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGContextRef ctx = CGBitmapContextCreate(
        buf.data(),
        static_cast<size_t>(size),
        static_cast<size_t>(size),
        8,
        static_cast<size_t>(size),
        gray,
        kCGImageAlphaNone);

    CGContextSetAllowsAntialiasing(ctx, true);
    CGContextSetShouldAntialias(ctx, true);
    CGContextSetAllowsFontSmoothing(ctx, true);
    CGContextSetShouldSmoothFonts(ctx, false);
    CGContextSetAllowsFontSubpixelPositioning(ctx, true);
    CGContextSetShouldSubpixelPositionFonts(ctx, true);
    CGContextSetGrayFillColor(ctx, 1.0, 1.0);

    CGRect bounds = CTLineGetBoundsWithOptions(line, kCTLineBoundsUseGlyphPathBounds);

    // Scale uniformly if optical bounds exceed comfortable medallion safe zone.
    double max_target_w = two_digit ? 176.0 : 148.0;
    double max_target_h = needs_underline ? 138.0 : (two_digit ? 128.0 : 154.0);
    double scale = 1.0;
    if (bounds.size.width > max_target_w) scale = std::min(scale, max_target_w / bounds.size.width);
    if (bounds.size.height > max_target_h) scale = std::min(scale, max_target_h / bounds.size.height);

    // Extra visual guard so corners of two-digit numbers stay well inside the ring.
    if (two_digit) {
        double half_diag = 0.5 * std::hypot(bounds.size.width * scale, bounds.size.height * scale);
        constexpr double kSafeRadius = 104.0;
        if (half_diag > kSafeRadius) {
            scale *= kSafeRadius / half_diag;
        }
    }

    const double bar_h = needs_underline ? 13.0 : 0.0;
    const double bar_gap = needs_underline ? 10.0 : 0.0;
    const double visual_w = bounds.size.width * scale;
    const double visual_h = bounds.size.height * scale;
    const double total_h = visual_h + (needs_underline ? (bar_gap + bar_h) : 0.0);

    // Note: In CoreGraphics default coordinates (+Y up), top of glyph sits near cg_y = size
    // which maps to row 0 (top) in buf[]. That matches ly = -dir.y / 0.44 right-side-up!
    const double group_bottom_y = (size - total_h) * 0.5;
    const double glyph_bottom_y = group_bottom_y + (needs_underline ? (bar_gap + bar_h) : 0.0);
    const double glyph_left_x = (size - visual_w) * 0.5;

    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, glyph_left_x, glyph_bottom_y);
    CGContextScaleCTM(ctx, scale, scale);
    CGContextSetTextPosition(ctx, -bounds.origin.x, -bounds.origin.y);
    CTLineDraw(line, ctx);
    CGContextRestoreGState(ctx);

    if (needs_underline) {
        const double bar_w = std::max(visual_w * 0.90, 74.0);
        const double bar_x = (size - bar_w) * 0.5;
        const double bar_y = group_bottom_y;
        const double corner_r = 2.0;
        CGRect bar_rect = CGRectMake(bar_x, bar_y, bar_w, bar_h);
        CGPathRef bar_path = CGPathCreateWithRoundedRect(bar_rect, corner_r, corner_r, nullptr);
        CGContextAddPath(ctx, bar_path);
        CGContextFillPath(ctx);
        CGPathRelease(bar_path);
    }

    CGContextRelease(ctx);
    CGColorSpaceRelease(gray);
    CFRelease(line);
    CFRelease(attr_str);
    CFRelease(attrs);
    CFRelease(cf_kern);
    CFRelease(cf_text);
    CFRelease(font);

    for (size_t i = 0; i < buf.size(); ++i) {
        mask.a[i] = buf[i] * (1.0f / 255.0f);
    }
    return mask;
}

struct ChalkSpec {
    Vec3 dir;
    double radius_rad;
    double strength;
    ColorRGB color;
};

bool bake_balls(const fs::path& out_dir) {
    constexpr int W = 1024;
    constexpr int H = 512;

    const ColorRGB ivory = rgb255(246, 241, 228);
    const ColorRGB dot_crimson = rgb255(204, 22, 28);
    const ColorRGB dot_rim_dark = rgb255(138, 12, 18);
    const ColorRGB dot_core_warm = rgb255(220, 32, 34);
    const ColorRGB ink_black = rgb255(17, 17, 21);
    const ColorRGB ring_black = rgb255(24, 24, 28);

    const std::array<ColorRGB, 9> pigments = {
        ivory,
        rgb255(238, 186, 18),  // 1 / 9: Warm Championship Yellow
        rgb255(20, 68, 198),   // 2 / 10: Deep Royal Cobalt Blue
        rgb255(208, 28, 28),   // 3 / 11: Vibrant Crimson Red
        rgb255(112, 26, 168),  // 4 / 12: Rich Tournament Purple
        rgb255(236, 90, 18),   // 5 / 13: Bright Tangelo Orange
        rgb255(16, 122, 54),   // 6 / 14: Deep Tournament Emerald
        rgb255(128, 22, 30),   // 7 / 15: Classic Burgundy Maroon
        rgb255(16, 17, 20),    // 8: Deep Phenolic Obsidian Black
    };

    // Cue ball Pro-Cup 6 dot centers.
    const std::array<Vec3, 6> pro_cup_axes = {{
        { 1,  0,  0}, {-1,  0,  0},
        { 0,  1,  0}, { 0, -1,  0},
        { 0,  0,  1}, { 0,  0, -1},
    }};
    const double dot_r_ang = std::acos(0.967);           // ~0.2576 rad
    const double medallion_r_ang = std::acos(0.862);     // ~0.5315 rad
    const double ring_in_ang = std::acos(0.884);         // ~0.4865 rad
    const double ring_out_ang = std::acos(0.876);        // ~0.5032 rad
    const double stripe_half_lat = std::asin(0.455);     // ~0.4724 rad

    // Pre-generate subtle blue-chalk specks & faint hairline smudges on the unit sphere for Ball 0.
    Rng rng(0xB111A2D0C0E00001ULL);
    std::vector<ChalkSpec> cue_chalk;
    for (int i = 0; i < 64; ++i) {
        double z = rng.range(-1.0, 1.0);
        double phi = rng.range(0.0, kTau);
        double s = std::sqrt(std::max(0.0, 1.0 - z * z));
        double shade = rng.range(0.85, 1.15);
        cue_chalk.push_back({
            {s * std::cos(phi), z, s * std::sin(phi)},
            rng.range(0.005, 0.014),
            rng.range(0.025, 0.052),
            rgb255(static_cast<int>(76 * shade), static_cast<int>(126 * shade), static_cast<int>(184 * shade)),
        });
    }
    for (int i = 0; i < 12; ++i) {
        double z = rng.range(-1.0, 1.0);
        double phi = rng.range(0.0, kTau);
        double s = std::sqrt(std::max(0.0, 1.0 - z * z));
        cue_chalk.push_back({
            {s * std::cos(phi), z, s * std::sin(phi)},
            rng.range(0.025, 0.058),
            rng.range(0.016, 0.032),
            rgb255(86, 130, 178),
        });
    }

    // 2x2 subpixel offsets for razor-sharp anti-aliasing on dots, stripes, rings, and numerals.
    const std::array<Vec2, 4> sub = {{{0.25, 0.25}, {0.75, 0.25}, {0.25, 0.75}, {0.75, 0.75}}};

    std::vector<uint8_t> rgba(static_cast<size_t>(W) * static_cast<size_t>(H) * 4, 255);

    for (int bid = 0; bid <= 15; ++bid) {
        const bool is_stripe = (bid >= 9);
        const int base_idx = is_stripe ? (bid - 8) : bid;
        const ColorRGB band_col = pigments[static_cast<size_t>(base_idx)];
        AlphaMask num_mask;
        if (bid > 0) {
            num_mask = render_ball_number_mask(bid, 256);
        }

        const double aa_ang = 0.0028;

        for (int py = 0; py < H; ++py) {
            for (int px = 0; px < W; ++px) {
                double sr = 0.0, sg = 0.0, sb = 0.0;

                for (const Vec2& so : sub) {
                    double u = (px + so.x) / W;
                    double v = (py + so.y) / H;
                    double phi = u * kTau;
                    double theta = v * kPi;
                    double sin_t = std::sin(theta);
                    double cos_t = std::cos(theta);
                    // Matches Godot 4 SphereMesh exact UV mapping:
                    // u=0 -> +Z, u=0.25 -> +X, u=0.5 -> -Z, u=0.75 -> -X; v=0 -> +Y, v=1 -> -Y.
                    Vec3 dir = {sin_t * std::sin(phi), cos_t, sin_t * std::cos(phi)};

                    // Ultra-subtle organic cast phenolic resin variation (zero seam across u=0/1).
                    double resin_n = fbm_3d(
                        {dir.x * 2.6 + bid * 3.1, dir.y * 2.6 + bid * 1.7, dir.z * 2.6},
                        3,
                        static_cast<uint32_t>(100 + bid * 17));
                    double resin_mul = 1.0 + (resin_n - 0.5) * (bid == 0 ? 0.022 : 0.026);

                    ColorRGB col = {ivory.r * resin_mul, ivory.g * resin_mul, ivory.b * resin_mul};

                    if (bid == 0) {
                        // Subtle chalk micro-specks & faint contact smudges on ivory cue ball.
                        for (const ChalkSpec& cs : cue_chalk) {
                            double dp = std::clamp(dot3(dir, cs.dir), -1.0, 1.0);
                            // Fast rejection via cosine bound before acos.
                            if (dp < std::cos(cs.radius_rad * 2.2)) continue;
                            double ang = std::acos(dp);
                            double falloff = std::exp(-(ang * ang) / (2.0 * cs.radius_rad * cs.radius_rad * 0.42));
                            col = lerp_rgb(col, cs.color, cs.strength * falloff);
                        }

                        // 6 crisp Pro-Cup crimson dots centered at ±X, ±Y, ±Z.
                        double max_dp = -1.0;
                        for (const Vec3& axis : pro_cup_axes) {
                            double dp = dot3(dir, axis);
                            if (dp > max_dp) max_dp = dp;
                        }
                        double ang = std::acos(std::clamp(max_dp, -1.0, 1.0));
                        double dot_cov = 1.0 - smoothstep(dot_r_ang - aa_ang, dot_r_ang + aa_ang, ang);
                        if (dot_cov > 0.0001) {
                            double r_norm = clamp01(ang / dot_r_ang);
                            // Slight warm center and subtle dark crimson inner rim depth under clearcoat.
                            ColorRGB dc = lerp_rgb(dot_core_warm, dot_crimson, smoothstep(0.0, 0.58, r_norm));
                            double rim_t = smoothstep(0.76, 1.0, r_norm);
                            dc = lerp_rgb(dc, dot_rim_dark, rim_t * 0.72);
                            dc.r *= (1.0 + (resin_n - 0.5) * 0.025);
                            dc.g *= (1.0 + (resin_n - 0.5) * 0.025);
                            dc.b *= (1.0 + (resin_n - 0.5) * 0.025);
                            col = lerp_rgb(col, dc, dot_cov);
                        }
                    } else {
                        ColorRGB resin_band = {
                            band_col.r * resin_mul,
                            band_col.g * resin_mul,
                            band_col.b * resin_mul,
                        };
                        if (is_stripe) {
                            double lat = std::asin(std::clamp(std::abs(dir.y), 0.0, 1.0));
                            double band_cov = 1.0 - smoothstep(stripe_half_lat - aa_ang, stripe_half_lat + aa_ang, lat);
                            col = lerp_rgb(col, resin_band, band_cov);
                        } else {
                            col = resin_band;
                        }

                        // Opposing crisp ivory number medallions at (+1, 0, 0) and (-1, 0, 0).
                        double ax = std::clamp(std::abs(dir.x), 0.0, 1.0);
                        double ang_x = std::acos(ax);
                        double med_cov = 1.0 - smoothstep(medallion_r_ang - aa_ang, medallion_r_ang + aa_ang, ang_x);
                        if (med_cov > 0.0001) {
                            ColorRGB med_col = {ivory.r * (1.0 + (resin_n - 0.5) * 0.016),
                                                ivory.g * (1.0 + (resin_n - 0.5) * 0.016),
                                                ivory.b * (1.0 + (resin_n - 0.5) * 0.016)};

                            // Very subtle cast-resin bevel darkening right at the outer medallion edge.
                            double edge_ao = smoothstep(medallion_r_ang - 0.022, medallion_r_ang, ang_x);
                            med_col = lerp_rgb(med_col, rgb255(198, 191, 174), edge_ao * 0.22);

                            // Authentic thin Aramith Pro-Cup black inner pinstripe ring (abs(dir.x) in [0.876, 0.884]).
                            double ring_cov = smoothstep(ring_in_ang - aa_ang, ring_in_ang + aa_ang, ang_x)
                                            * (1.0 - smoothstep(ring_out_ang - aa_ang, ring_out_ang + aa_ang, ang_x));
                            med_col = lerp_rgb(med_col, ring_black, ring_cov * 0.90);

                            // Sample crisp CoreText numeral mask on undistorted tangent plane.
                            double sign_x = (dir.x >= 0.0) ? 1.0 : -1.0;
                            double lx = (-dir.z * sign_x) / 0.44;
                            double ly = (-dir.y) / 0.44;
                            if (std::abs(lx) <= 1.02 && std::abs(ly) <= 1.02) {
                                float alpha = num_mask.sample_bilinear(lx, ly);
                                if (alpha > 0.001f) {
                                    med_col = lerp_rgb(med_col, ink_black, alpha);
                                }
                            }
                            col = lerp_rgb(col, med_col, med_cov);
                        }
                    }

                    sr += col.r;
                    sg += col.g;
                    sb += col.b;
                }

                size_t idx = (static_cast<size_t>(py) * static_cast<size_t>(W) + static_cast<size_t>(px)) * 4;
                rgba[idx + 0] = to_u8(sr * 0.25);
                rgba[idx + 1] = to_u8(sg * 0.25);
                rgba[idx + 2] = to_u8(sb * 0.25);
                rgba[idx + 3] = 255;
            }
        }

        fs::path p = out_dir / ("ball_" + std::to_string(bid) + ".png");
        if (!write_png(p, W, H, 4, rgba.data())) return false;
    }

    return true;
}

bool bake_ball_wear(const fs::path& out_dir) {
    constexpr int S = 512;
    std::vector<double> height(static_cast<size_t>(S) * S, 0.0);
    std::vector<double> rough(static_cast<size_t>(S) * S, 0.08);

    // 1. Ultra-subtle low-frequency phenolic resin micro-undulation (orange-peel).
    for (int y = 0; y < S; ++y) {
        double v = (y + 0.5) / S;
        for (int x = 0; x < S; ++x) {
            double u = (x + 0.5) / S;
            double peel = (periodic_fbm(u, v, 6, 6, 3, 701U) - 0.5) * 0.055
                        + (periodic_value_noise(u, v, 20, 20, 799U) - 0.5) * 0.018;
            height[static_cast<size_t>(y) * S + x] = peel;

            // Sparse soft chalk-dust scuff clouds (roughness only, no bump).
            double cloud1 = periodic_fbm(u, v, 4, 4, 4, 911U);
            double cloud2 = periodic_fbm(u, v, 9, 9, 3, 977U);
            double chalk_mask = smoothstep(0.56, 0.80, cloud1 * 0.72 + cloud2 * 0.28);
            double base_r = 0.08 + (periodic_value_noise(u, v, 16, 16, 821U) - 0.5) * 0.02;
            rough[static_cast<size_t>(y) * S + x] = clamp01(base_r + chalk_mask * 0.30);
        }
    }

    Rng rng(0x5EEDBA1112345678ULL);

    // 2. 22 subtle Hertzian impact micro-dings / kiss dimples (periodic wrap-around).
    for (int i = 0; i < 22; ++i) {
        double cx = rng.range(0.0, S);
        double cy = rng.range(0.0, S);
        double rad = rng.range(2.4, 5.8);
        double depth = rng.range(0.42, 0.92);
        double r_rough = rng.range(0.48, 0.76);
        int span = static_cast<int>(std::ceil(rad * 3.0));
        double sigma = rad * 0.62;
        double inv_2s2 = 1.0 / (2.0 * sigma * sigma);
        double rim_r = rad * 1.18;
        double rim_w = rad * 0.32;
        double inv_2rw2 = 1.0 / (2.0 * rim_w * rim_w);

        for (int dy = -span; dy <= span; ++dy) {
            int iy = wrap_i(static_cast<int>(std::floor(cy)) + dy, S);
            for (int dx = -span; dx <= span; ++dx) {
                int ix = wrap_i(static_cast<int>(std::floor(cx)) + dx, S);
                double px = wrap_delta((ix + 0.5) - cx, S);
                double py = wrap_delta((iy + 0.5) - cy, S);
                double r2 = px * px + py * py;
                double r = std::sqrt(r2);

                double cup = -depth * std::exp(-r2 * inv_2s2);
                double rim = depth * 0.16 * std::exp(-((r - rim_r) * (r - rim_r)) * inv_2rw2);
                size_t idx = static_cast<size_t>(iy) * S + static_cast<size_t>(ix);
                height[idx] += cup + rim;

                double wear = std::exp(-r2 / (2.0 * rad * rad * 0.60));
                rough[idx] = std::max(rough[idx], lerp(0.08, r_rough, wear));
            }
        }
    }

    // 3. 78 ultra-fine hairline micro-scratches & cloth-burn scuffs (quadratic Bezier curves).
    for (int i = 0; i < 78; ++i) {
        double x0 = rng.range(0.0, S);
        double y0 = rng.range(0.0, S);
        double angle = rng.range(0.0, kTau);
        double len = rng.range(9.0, 36.0);
        double bend = rng.range(-5.0, 5.0);
        double half_w = rng.range(0.55, 0.92);
        double depth = rng.range(0.11, 0.28);
        double r_rough = rng.range(0.42, 0.72);

        double tx = std::cos(angle);
        double ty = std::sin(angle);
        double nx = -ty;
        double ny = tx;

        int steps = static_cast<int>(std::ceil(len * 2.2));
        for (int s = 0; s <= steps; ++s) {
            double t = static_cast<double>(s) / steps;
            double taper = std::sin(t * kPi); // Smooth tapered ends.
            double curve = 4.0 * t * (1.0 - t) * bend;
            double px_c = x0 + tx * (t * len) + nx * curve;
            double py_c = y0 + ty * (t * len) + ny * curve;

            int bx = static_cast<int>(std::floor(px_c));
            int by = static_cast<int>(std::floor(py_c));
            int rad_i = 2;
            for (int dy = -rad_i; dy <= rad_i; ++dy) {
                int iy = wrap_i(by + dy, S);
                for (int dx = -rad_i; dx <= rad_i; ++dx) {
                    int ix = wrap_i(bx + dx, S);
                    double dpx = wrap_delta((ix + 0.5) - px_c, S);
                    double dpy = wrap_delta((iy + 0.5) - py_c, S);
                    double d = std::sqrt(dpx * dpx + dpy * dpy);
                    double core = std::exp(-(d * d) / (2.0 * half_w * half_w * 0.45));
                    double ridge = std::exp(-((d - half_w * 1.45) * (d - half_w * 1.45)) / (2.0 * 0.35 * 0.35));
                    double dh = (-depth * core + depth * 0.18 * ridge) * taper;

                    size_t idx = static_cast<size_t>(iy) * S + static_cast<size_t>(ix);
                    // Take strongest scratch impression softly to prevent over-carving intersections.
                    if (std::abs(dh) > 0.001) {
                        height[idx] += dh * 0.38;
                    }
                    double wr = lerp(0.08, r_rough, core * taper);
                    if (wr > rough[idx]) rough[idx] = wr;
                }
            }
        }
    }

    auto normal_rgb = height_to_normal_rgb(height, S, S, 2.35);
    std::vector<uint8_t> rough_u8(static_cast<size_t>(S) * S, 0);
    for (size_t i = 0; i < rough_u8.size(); ++i) {
        rough_u8[i] = to_u8(std::clamp(rough[i], 0.06, 0.90));
    }

    return write_png(out_dir / "ball_wear_normal.png", S, S, 3, normal_rgb.data())
        && write_png(out_dir / "ball_wear_roughness.png", S, S, 1, rough_u8.data());
}

bool bake_rosewood(const fs::path& out_dir) {
    constexpr int W = 1024;
    constexpr int H = 512;
    std::vector<uint8_t> albedo(static_cast<size_t>(W) * H * 3, 0);
    std::vector<double> height(static_cast<size_t>(W) * H, 0.0);
    std::vector<uint8_t> rough(static_cast<size_t>(W) * H, 0);

    const ColorRGB dark_band = rgb255(36, 14, 10);
    const ColorRGB deep_wood = rgb255(68, 25, 14);
    const ColorRGB heartwood = rgb255(112, 43, 21);
    const ColorRGB amber_vein = rgb255(138, 58, 28);
    const ColorRGB pore_col = rgb255(26, 10, 7);

    for (int y = 0; y < H; ++y) {
        double v = (y + 0.5) / H;
        for (int x = 0; x < W; ++x) {
            double u = (x + 0.5) / W;

            // Gentle, silky cathedral grain flow running along U (rail beam length).
            double warp_lo = periodic_fbm(u, v, 2, 2, 4, 2003U) - 0.5;
            double warp_hi = periodic_fbm(u, v, 6, 4, 3, 2111U) - 0.5;
            double cathedral = std::sin(u * kTau * 1.0) * 0.085 + std::sin(u * kTau * 2.0 + 0.9) * 0.045;
            double vw = v + warp_lo * 0.11 + warp_hi * 0.025 + cathedral;

            // Multi-layered fine rosewood growth streaks (no thick cartoon black ribbons).
            double g1 = std::sin(vw * 7.0 * kTau) * 0.5 + 0.5;
            double g2 = std::sin(vw * 15.0 * kTau + warp_hi * 2.2) * 0.5 + 0.5;
            double g3 = std::sin(vw * 31.0 * kTau + warp_lo * 3.0) * 0.5 + 0.5;
            double streak_noise = periodic_fbm(u, vw, 5, 32, 3, 2161U);

            double dark_streak = std::pow(1.0 - g1, 2.0) * 0.36
                               + std::pow(1.0 - g2, 2.4) * 0.32
                               + std::pow(1.0 - g3, 3.0) * 0.22
                               + (1.0 - streak_noise) * 0.24;
            dark_streak = clamp01(dark_streak);

            // Fine silky longitudinal fibers & open-grain wood pores aligned WITH warped grain vw.
            double fine_fiber = periodic_fbm(u, vw, 10, 128, 3, 2243U);
            double p_raw1 = periodic_value_noise(u, vw, 14, 260, 2357U);
            double p_raw2 = periodic_value_noise(u, vw, 28, 420, 2411U);
            double pore = smoothstep(0.72, 0.90, p_raw1) * 0.62 + smoothstep(0.76, 0.94, p_raw2) * 0.45;
            pore = clamp01(pore);

            ColorRGB col = lerp_rgb(heartwood, deep_wood, dark_streak * 0.78);
            col = lerp_rgb(col, dark_band, smoothstep(0.62, 0.95, dark_streak) * 0.72);
            col = lerp_rgb(col, amber_vein, smoothstep(0.58, 0.92, g1 * 0.45 + g2 * 0.30 + streak_noise * 0.25) * 0.46);
            double grain_mod = 0.92 + fine_fiber * 0.14;
            col = {col.r * grain_mod, col.g * grain_mod, col.b * grain_mod};
            col = lerp_rgb(col, pore_col, pore * 0.56);

            size_t i = static_cast<size_t>(y) * W + static_cast<size_t>(x);
            albedo[i * 3 + 0] = to_u8(col.r);
            albedo[i * 3 + 1] = to_u8(col.g);
            albedo[i * 3 + 2] = to_u8(col.b);

            height[i] = -pore * 0.55 + (g3 - 0.5) * 0.06 + (fine_fiber - 0.5) * 0.09;

            double satin_var = periodic_fbm(u, v, 5, 3, 3, 2503U);
            double r_val = lerp(0.16, 0.25, satin_var) + dark_streak * 0.025 + pore * 0.24;
            rough[i] = to_u8(std::clamp(r_val, 0.15, 0.52));
        }
    }

    auto normal_rgb = height_to_normal_rgb(height, W, H, 1.35);
    return write_png(out_dir / "rosewood_albedo.png", W, H, 3, albedo.data())
        && write_png(out_dir / "rosewood_normal.png", W, H, 3, normal_rgb.data())
        && write_png(out_dir / "rosewood_roughness.png", W, H, 1, rough.data());
}

bool bake_leather(const fs::path& out_dir) {
    constexpr int S = 512;
    std::vector<uint8_t> albedo(static_cast<size_t>(S) * S * 3, 0);
    std::vector<double> height(static_cast<size_t>(S) * S, 0.0);
    std::vector<uint8_t> rough(static_cast<size_t>(S) * S, 0);

    const ColorRGB base_cream = rgb255(216, 198, 162);
    const ColorRGB valley_umber = rgb255(192, 173, 138);
    const ColorRGB crown_warm = rgb255(226, 210, 176);

    for (int y = 0; y < S; ++y) {
        double v = (y + 0.5) / S;
        for (int x = 0; x < S; ++x) {
            double u = (x + 0.5) / S;

            // Organic multi-scale warp so cowhide pebbles look soft, rounded, and naturally tanned.
            double wx = (periodic_fbm(u, v, 10, 10, 2, 3109U) - 0.5) * 0.022;
            double wy = (periodic_fbm(u, v, 10, 10, 2, 3187U) - 0.5) * 0.022;
            double uw = u + wx;
            double vw = v + wy;

            WorleyResult w1 = periodic_worley(uw, vw, 40, 40, 3251U, 0.86);
            WorleyResult w2 = periodic_worley(uw, vw, 84, 84, 3329U, 0.80);

            double edge1 = w1.f2 - w1.f1;
            double edge2 = w2.f2 - w2.f1;
            // Rounded, plump cowhide dome profile (no stark polygonal wireframe cracks).
            double pebble_edge = std::pow(smoothstep(0.0, 0.52, edge1), 0.72);
            double pebble_dome = 1.0 - smoothstep(0.0, 0.72, w1.f1);
            double pebble = clamp01(pebble_edge * 0.58 + pebble_dome * 0.42);
            double micro_peb = std::pow(smoothstep(0.0, 0.46, edge2), 0.75);
            double hide_patina = periodic_fbm(u, v, 4, 4, 3, 3407U);

            double cell_var = (w1.id - 0.5) * 0.12;
            double h = pebble * (0.86 + cell_var) + micro_peb * 0.14 + (hide_patina - 0.5) * 0.09;

            ColorRGB col = lerp_rgb(valley_umber, base_cream, clamp01(pebble * 0.88 + micro_peb * 0.12));
            col = lerp_rgb(col, crown_warm, pebble_dome * pebble * 0.38);
            double patina_mul = 0.96 + hide_patina * 0.08 + cell_var * 0.14;
            col = {col.r * patina_mul, col.g * patina_mul, col.b * patina_mul};

            size_t i = static_cast<size_t>(y) * S + static_cast<size_t>(x);
            albedo[i * 3 + 0] = to_u8(col.r);
            albedo[i * 3 + 1] = to_u8(col.g);
            albedo[i * 3 + 2] = to_u8(col.b);
            height[i] = h;

            // Supple leather: smoother on pebble crests (~0.42), gently rougher in valleys (~0.62).
            double r_val = lerp(0.62, 0.42, pebble) + (hide_patina - 0.5) * 0.05;
            rough[i] = to_u8(std::clamp(r_val, 0.39, 0.66));
        }
    }

    auto normal_rgb = height_to_normal_rgb(height, S, S, 2.25);
    return write_png(out_dir / "leather_albedo.png", S, S, 3, albedo.data())
        && write_png(out_dir / "leather_normal.png", S, S, 3, normal_rgb.data())
        && write_png(out_dir / "leather_roughness.png", S, S, 1, rough.data());
}

bool bake_cloth_normal(const fs::path& out_dir) {
    constexpr int S = 512;
    std::vector<double> height(static_cast<size_t>(S) * S, 0.0);

    // Worsted 6811 wool cloth: crisp 2/2 diagonal twill + fine directional fiber fuzz.
    constexpr int kYarns = 128; // 4 px per yarn period -> crisp seamless twill weave.
    for (int y = 0; y < S; ++y) {
        double v = (y + 0.5) / S;
        double gy = v * kYarns;
        int iy = static_cast<int>(std::floor(gy));
        double fy = gy - iy;
        for (int x = 0; x < S; ++x) {
            double u = (x + 0.5) / S;
            double gx = u * kYarns;
            int ix = static_cast<int>(std::floor(gx));
            double fx = gx - ix;

            int twill = (ix + iy) & 3;
            bool warp_over = (twill < 2);

            double warp_prof = std::pow(std::sin(fx * kPi), 0.72);
            double weft_prof = std::pow(std::sin(fy * kPi), 0.72);

            // Slight longitudinal twist wave along each worsted yarn.
            double warp_wave = 0.85 + 0.15 * std::sin((gy + fx * 1.4) * kTau * 0.5);
            double weft_wave = 0.85 + 0.15 * std::sin((gx + fy * 1.4) * kTau * 0.5);

            double h_weave = warp_over
                ? (warp_prof * 0.72 * warp_wave + weft_prof * 0.24)
                : (weft_prof * 0.72 * weft_wave + warp_prof * 0.24);

            // Fine directional nap fuzz running predominantly along +X (head-to-foot break direction).
            double nap = (periodic_value_noise(u, v, 48, 160, 4127U) - 0.5) * 0.16
                       + (periodic_value_noise(u, v, 96, 256, 4219U) - 0.5) * 0.08;
            height[static_cast<size_t>(y) * S + x] = h_weave + nap;
        }
    }

    auto normal_rgb = height_to_normal_rgb(height, S, S, 1.85);
    return write_png(out_dir / "cloth_normal.png", S, S, 3, normal_rgb.data());
}

bool bake_cue_textures(const fs::path& out_dir) {
    constexpr int S = 512;
    std::vector<uint8_t> maple_albedo(static_cast<size_t>(S) * S * 3, 0);
    std::vector<double> maple_height(static_cast<size_t>(S) * S, 0.0);

    const ColorRGB maple_light = rgb255(234, 206, 160);
    const ColorRGB maple_mid = rgb255(220, 188, 139);
    const ColorRGB maple_grain = rgb255(194, 158, 110);
    const ColorRGB birdseye_dark = rgb255(166, 128, 84);

    // 7 delicate hard-rock maple birdseye knots scattered periodically.
    Rng rng(0xCAFEBABE11223344ULL);
    struct Birdseye { double u, v, rx, ry, strength; };
    std::vector<Birdseye> eyes;
    for (int i = 0; i < 7; ++i) {
        eyes.push_back({
            rng.uniform01(),
            rng.uniform01(),
            rng.range(0.016, 0.028),
            rng.range(0.028, 0.048),
            rng.range(0.45, 0.85),
        });
    }

    // Hard-rock maple shaft (grain runs vertically along V / cylinder length).
    for (int y = 0; y < S; ++y) {
        double v = (y + 0.5) / S;
        for (int x = 0; x < S; ++x) {
            double u = (x + 0.5) / S;

            double warp = (periodic_fbm(u, v, 4, 2, 3, 5003U) - 0.5) * 0.045;
            double eye_warp = 0.0;
            double eye_tone = 0.0;
            for (const Birdseye& e : eyes) {
                double du = wrap_delta(u - e.u, 1.0) / e.rx;
                double dv = wrap_delta(v - e.v, 1.0) / e.ry;
                double r = std::sqrt(du * du + dv * dv);
                if (r < 2.2) {
                    eye_warp += std::exp(-r * r * 1.1) * 0.032 * (du >= 0.0 ? 1.0 : -1.0);
                    double ring = std::exp(-((r - 0.65) * (r - 0.65)) / 0.14);
                    double center = std::exp(-(r * r) / 0.16);
                    eye_tone = std::max(eye_tone, (ring * 0.60 + center * 0.85) * e.strength);
                }
            }

            double uw = u + warp + eye_warp;
            double grain1 = std::sin(uw * 14.0 * kTau) * 0.5 + 0.5;
            double grain2 = std::sin(uw * 32.0 * kTau + warp * 12.0) * 0.5 + 0.5;
            double fine_fiber = periodic_value_noise(uw, v, 140, 14, 5113U);
            double chatoyance = periodic_fbm(u, v, 10, 40, 2, 5209U);

            ColorRGB col = lerp_rgb(maple_light, maple_mid, std::pow(1.0 - grain1, 1.6) * 0.62);
            col = lerp_rgb(col, maple_grain, std::pow(1.0 - grain2, 2.8) * 0.45);
            double sheen = 0.95 + chatoyance * 0.09 + (fine_fiber - 0.5) * 0.05;
            col = {col.r * sheen, col.g * sheen, col.b * sheen};
            col = lerp_rgb(col, birdseye_dark, clamp01(eye_tone * 0.72));

            size_t i = static_cast<size_t>(y) * S + static_cast<size_t>(x);
            maple_albedo[i * 3 + 0] = to_u8(col.r);
            maple_albedo[i * 3 + 1] = to_u8(col.g);
            maple_albedo[i * 3 + 2] = to_u8(col.b);
            maple_height[i] = (fine_fiber - 0.5) * 0.22 + (grain2 - 0.5) * 0.12 - eye_tone * 0.30;
        }
    }
    auto maple_normal = height_to_normal_rgb(maple_height, S, S, 1.15);

    // Tightly wound Irish linen grip wrap normal map (helical seamless cord wraps).
    std::vector<double> linen_height(static_cast<size_t>(S) * S, 0.0);
    constexpr int kWraps = 64;
    for (int y = 0; y < S; ++y) {
        double v = (y + 0.5) / S;
        for (int x = 0; x < S; ++x) {
            double u = (x + 0.5) / S;
            // Pitch of exactly 1 cord per horizontal wrap -> mathematically seamless!
            double strand_pos = v * kWraps + u;
            int strand_id = wrap_i(static_cast<int>(std::floor(strand_pos)), kWraps);
            double sf = strand_pos - std::floor(strand_pos);

            // Plump rounded wound cord profile + subtle per-cord thickness jitter.
            double cord_var = 0.92 + hash2i(strand_id, 13, 6007U) * 0.16;
            double cord = std::pow(std::sin(sf * kPi), 0.68) * cord_var;

            // Fine twisted linen ply ridges along each cord.
            double ply_phase = u * 84.0 + sf * 1.65 + hash2i(strand_id, 29, 6113U);
            double ply = std::sin(ply_phase * kTau) * 0.16 + 0.16;
            double fuzz = (periodic_value_noise(u, v, 192, 192, 6211U) - 0.5) * 0.10;

            linen_height[static_cast<size_t>(y) * S + x] = cord * 0.85 + ply * cord + fuzz;
        }
    }
    auto linen_normal = height_to_normal_rgb(linen_height, S, S, 2.45);

    return write_png(out_dir / "maple_albedo.png", S, S, 3, maple_albedo.data())
        && write_png(out_dir / "maple_normal.png", S, S, 3, maple_normal.data())
        && write_png(out_dir / "linen_wrap_normal.png", S, S, 3, linen_normal.data());
}

bool bake_carpet(const fs::path& out_dir) {
    constexpr int S = 512;
    std::vector<uint8_t> albedo(static_cast<size_t>(S) * S * 3, 0);
    std::vector<double> height(static_cast<size_t>(S) * S, 0.0);

    // Modern dark slate-charcoal architectural billiard hall carpet with subtle linear pinstripes.
    const ColorRGB slate_dark = rgb255(31, 35, 42);
    const ColorRGB slate_mid = rgb255(44, 49, 58);
    const ColorRGB slate_accent = rgb255(60, 68, 80);
    const ColorRGB pinstripe = rgb255(78, 88, 102);

    constexpr int kRibs = 128;   // Tuft ribs along V.
    constexpr int kLoops = 192;  // Loop beads along V.

    for (int y = 0; y < S; ++y) {
        double v = (y + 0.5) / S;
        double ly = v * kLoops;
        int ily = static_cast<int>(std::floor(ly));
        double fy = ly - ily;
        for (int x = 0; x < S; ++x) {
            double u = (x + 0.5) / S;
            double rx = u * kRibs;
            int irx = static_cast<int>(std::floor(rx));
            double fx = rx - irx;

            // Fine commercial loop-pile tuft geometry.
            double tuft_var = hash2i(wrap_i(irx, kRibs), wrap_i(ily, kLoops), 7001U);
            double rib_prof = std::pow(std::sin(fx * kPi), 0.72);
            double loop_prof = std::pow(std::sin(fy * kPi), 0.65);
            double tuft_h = rib_prof * (0.45 + 0.55 * loop_prof) * (0.72 + 0.56 * tuft_var);

            // Subtle architectural stripe motif (modern Xingpai lounge tile carpet).
            double band_u = std::fmod(u * 2.0, 1.0); // 2 symmetric architectural bands per tile.
            double broad_band = smoothstep(0.08, 0.10, band_u) * (1.0 - smoothstep(0.32, 0.34, band_u));
            double mid_band = smoothstep(0.68, 0.70, band_u) * (1.0 - smoothstep(0.76, 0.78, band_u));
            double thin_line1 = smoothstep(0.008, 0.0, std::abs(band_u - 0.115));
            double thin_line2 = smoothstep(0.006, 0.0, std::abs(band_u - 0.142));
            double thin_line3 = smoothstep(0.006, 0.0, std::abs(band_u - 0.720));
            double thin_line4 = smoothstep(0.005, 0.0, std::abs(band_u - 0.742));
            double line_accent = std::max({thin_line1, thin_line2 * 0.70, thin_line3 * 0.62, thin_line4 * 0.48});

            // Subtle tile seam edge.
            double seam_u = std::min(u, 1.0 - u);
            double seam_v = std::min(v, 1.0 - v);
            double tile_seam = 1.0 - smoothstep(0.0, 0.008, std::min(seam_u, seam_v));

            double heather = periodic_fbm(u, v, 8, 8, 3, 7121U);
            ColorRGB col = lerp_rgb(slate_dark, slate_mid, clamp01(heather * 0.68 + tuft_var * 0.32));
            col = lerp_rgb(col, slate_accent, (broad_band * 0.34 + mid_band * 0.22) + (broad_band + mid_band) * 0.12 * tuft_var);
            col = lerp_rgb(col, pinstripe, line_accent * 0.48);
            col = {col.r * (0.86 + 0.24 * tuft_h), col.g * (0.86 + 0.24 * tuft_h), col.b * (0.86 + 0.24 * tuft_h)};
            col = lerp_rgb(col, rgb255(22, 25, 30), tile_seam * 0.45);

            size_t i = static_cast<size_t>(y) * S + static_cast<size_t>(x);
            albedo[i * 3 + 0] = to_u8(col.r);
            albedo[i * 3 + 1] = to_u8(col.g);
            albedo[i * 3 + 2] = to_u8(col.b);
            height[i] = tuft_h * 0.85 - tile_seam * 0.35 + (heather - 0.5) * 0.12;
        }
    }

    auto normal_rgb = height_to_normal_rgb(height, S, S, 1.95);
    return write_png(out_dir / "carpet_albedo.png", S, S, 3, albedo.data())
        && write_png(out_dir / "carpet_normal.png", S, S, 3, normal_rgb.data());
}

} // namespace

int main() {
    auto t0 = std::chrono::steady_clock::now();

    const fs::path base_dir = "godot/assets/textures";
    const fs::path balls_dir = base_dir / "balls";
    const fs::path table_dir = base_dir / "table";

    std::printf("Baking museum-grade PBR textures into %s ...\n", base_dir.c_str());

    if (!bake_balls(balls_dir)) return 1;
    std::printf("  [OK] 16 billiard ball albedos (1024x512 RGBA)\n");

    if (!bake_ball_wear(balls_dir)) return 1;
    std::printf("  [OK] ball_wear_normal + ball_wear_roughness (512x512 seamless)\n");

    if (!bake_rosewood(table_dir)) return 1;
    std::printf("  [OK] rosewood PBR set (1024x512 seamless)\n");

    if (!bake_leather(table_dir)) return 1;
    std::printf("  [OK] leather PBR set (512x512 seamless)\n");

    if (!bake_cloth_normal(table_dir)) return 1;
    std::printf("  [OK] cloth_normal (512x512 seamless)\n");

    if (!bake_cue_textures(table_dir)) return 1;
    std::printf("  [OK] maple + linen wrap PBR maps (512x512 seamless)\n");

    if (!bake_carpet(table_dir)) return 1;
    std::printf("  [OK] carpet albedo + normal (512x512 seamless)\n");

    auto t1 = std::chrono::steady_clock::now();
    double ms = std::chrono::duration<double, std::milli>(t1 - t0).count();
    std::printf("Done! Baked 30 PNG textures in %.1f ms.\n", ms);
    return 0;
}
