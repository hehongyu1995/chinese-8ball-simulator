#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <filesystem>
#include <string>
#include <vector>

namespace fs = std::filesystem;

namespace {

constexpr int kSize = 512;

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

inline ColorRGB add_rgb(const ColorRGB& a, const ColorRGB& b) {
    return {a.r + b.r, a.g + b.g, a.b + b.b};
}

inline ColorRGB mul_rgb(const ColorRGB& a, double s) {
    return {a.r * s, a.g * s, a.b * s};
}

inline ColorRGB mul_rgb_c(const ColorRGB& a, const ColorRGB& b) {
    return {a.r * b.r, a.g * b.g, a.b * b.b};
}

inline ColorRGB rgb255(int r, int g, int b) {
    return {r / 255.0, g / 255.0, b / 255.0};
}

inline double smoothstep(double edge0, double edge1, double x) {
    double t = clamp01((x - edge0) / (edge1 - edge0));
    return t * t * (3.0 - 2.0 * t);
}

inline uint8_t to_u8(double v) {
    // Simple sRGB-friendly clamp; colors are crafted directly in display sRGB space.
    int iv = static_cast<int>(std::lround(clamp01(v) * 255.0));
    return static_cast<uint8_t>(std::clamp(iv, 0, 255));
}

inline double dot3(const Vec3& a, const Vec3& b) {
    return a.x * b.x + a.y * b.y + a.z * b.z;
}

inline Vec3 normalize3(const Vec3& v) {
    double len = std::sqrt(v.x * v.x + v.y * v.y + v.z * v.z);
    if (len < 1e-12) return {0.0, 0.0, 1.0};
    return {v.x / len, v.y / len, v.z / len};
}

inline Vec3 reflect3(const Vec3& incident, const Vec3& normal) {
    double d = 2.0 * dot3(incident, normal);
    return {incident.x - d * normal.x, incident.y - d * normal.y, incident.z - d * normal.z};
}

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

double value_noise(double x, double y, uint32_t seed) {
    int ix = static_cast<int>(std::floor(x));
    int iy = static_cast<int>(std::floor(y));
    double fx = x - ix;
    double fy = y - iy;
    double ux = fx * fx * (3.0 - 2.0 * fx);
    double uy = fy * fy * (3.0 - 2.0 * fy);

    double v00 = hash2i(ix, iy, seed);
    double v10 = hash2i(ix + 1, iy, seed);
    double v01 = hash2i(ix, iy + 1, seed);
    double v11 = hash2i(ix + 1, iy + 1, seed);

    return lerp(lerp(v00, v10, ux), lerp(v01, v11, ux), uy);
}

double fbm(double x, double y, int octaves, uint32_t seed) {
    double sum = 0.0;
    double amp = 0.5;
    double freq = 1.0;
    double norm = 0.0;
    for (int i = 0; i < octaves; ++i) {
        sum += amp * value_noise(x * freq, y * freq, seed + static_cast<uint32_t>(i * 97));
        norm += amp;
        amp *= 0.5;
        freq *= 2.03;
    }
    return norm > 0.0 ? (sum / norm) : 0.0;
}

// Signed distance to rounded rectangle centered at origin with half-extents (hx, hy) and radius r.
double sd_rounded_box(double x, double y, double hx, double hy, double r) {
    double qx = std::abs(x) - (hx - r);
    double qy = std::abs(y) - (hy - r);
    double ox = std::max(qx, 0.0);
    double oy = std::max(qy, 0.0);
    return std::sqrt(ox * ox + oy * oy) + std::min(std::max(qx, qy), 0.0) - r;
}

// Signed distance to rotated diamond centered at origin with half-axes (rx, ry).
double sd_diamond(double x, double y, double rx, double ry) {
    double ax = std::abs(x) / rx;
    double ay = std::abs(y) / ry;
    return (ax + ay - 1.0) * std::min(rx, ry) * 0.70710678;
}

bool write_png_rgba(const fs::path& out_path, int w, int h, const uint8_t* data) {
    fs::create_directories(out_path.parent_path());

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGBitmapInfo info = static_cast<CGBitmapInfo>(kCGBitmapByteOrderDefault) |
                        static_cast<CGBitmapInfo>(kCGImageAlphaLast);

    const size_t byte_count = static_cast<size_t>(w) * static_cast<size_t>(h) * 4;
    CGDataProviderRef provider = CGDataProviderCreateWithData(nullptr, data, byte_count, nullptr);
    CGImageRef image = CGImageCreate(
        static_cast<size_t>(w),
        static_cast<size_t>(h),
        8,
        32,
        static_cast<size_t>(w * 4),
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
    return CTFontCreateWithName(CFSTR("HelveticaNeue-Bold"), size_pt, nullptr);
}

struct AlphaMask {
    int size = 0;
    std::vector<float> a;

    float sample_bilinear(double nx, double ny) const {
        // nx, ny in [-1, 1] with +ny UP (matching sphere local Y).
        double px = (nx * 0.5 + 0.5) * size - 0.5;
        double py = (-ny * 0.5 + 0.5) * size - 0.5;
        if (px < -1.0 || py < -1.0 || px > size || py > size) return 0.0f;

        int x0 = static_cast<int>(std::floor(px));
        int y0 = static_cast<int>(std::floor(py));
        double fx = px - x0;
        double fy = py - y0;

        auto get = [&](int ix, int iy) -> float {
            if (ix < 0 || ix >= size || iy < 0 || iy >= size) return 0.0f;
            return a[static_cast<size_t>(iy) * static_cast<size_t>(size) + static_cast<size_t>(ix)];
        };

        float top = static_cast<float>(lerp(get(x0, y0), get(x0 + 1, y0), fx));
        float bot = static_cast<float>(lerp(get(x0, y0 + 1), get(x0 + 1, y0 + 1), fx));
        return static_cast<float>(lerp(top, bot, fy));
    }
};

// Renders crisp optically centered "8" glyph via CoreText into a high-resolution alpha mask.
AlphaMask render_eight_mask(int mask_size = 512) {
    AlphaMask out;
    out.size = mask_size;
    out.a.assign(static_cast<size_t>(mask_size) * static_cast<size_t>(mask_size), 0.0f);

    CTFontRef font = load_ball_font(mask_size * 0.78);
    CFStringRef text = CFSTR("8");
    const void* keys[2] = {kCTFontAttributeName, kCTForegroundColorFromContextAttributeName};
    const void* vals[2] = {font, kCFBooleanTrue};
    CFDictionaryRef attrs = CFDictionaryCreate(
        kCFAllocatorDefault, keys, vals, 2,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFAttributedStringRef attr_str = CFAttributedStringCreate(kCFAllocatorDefault, text, attrs);
    CTLineRef line = CTLineCreateWithAttributedString(attr_str);

    // Measure tight visual ink bounds via CoreText image bounds on an initial canvas.
    std::vector<uint8_t> buf(static_cast<size_t>(mask_size) * static_cast<size_t>(mask_size), 0);
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGContextRef ctx = CGBitmapContextCreate(
        buf.data(),
        static_cast<size_t>(mask_size),
        static_cast<size_t>(mask_size),
        8,
        static_cast<size_t>(mask_size),
        gray,
        static_cast<CGBitmapInfo>(kCGImageAlphaNone));

    CGRect bounds = CTLineGetBoundsWithOptions(line, kCTLineBoundsUseGlyphPathBounds);
    const double target_h = mask_size * 0.70;
    const double scale = (bounds.size.height > 1.0) ? (target_h / bounds.size.height) : 1.0;

    CGContextSetAllowsAntialiasing(ctx, true);
    CGContextSetShouldAntialias(ctx, true);
    CGContextSetShouldSmoothFonts(ctx, false);
    CGContextSetGrayFillColor(ctx, 1.0, 1.0);

    // Draw scaled & optically centered. Note: CGBitmapContext y=0 is bottom (last memory row).
    CGContextTranslateCTM(ctx, mask_size * 0.5, mask_size * 0.5);
    CGContextScaleCTM(ctx, scale, scale);
    CGContextSetTextPosition(
        ctx,
        -(bounds.origin.x + bounds.size.width * 0.5),
        -(bounds.origin.y + bounds.size.height * 0.5));
    CTLineDraw(line, ctx);

    for (size_t i = 0; i < buf.size(); ++i) {
        out.a[i] = buf[i] / 255.0f;
    }

    CGContextRelease(ctx);
    CGColorSpaceRelease(gray);
    CFRelease(line);
    CFRelease(attr_str);
    CFRelease(attrs);
    CFRelease(font);
    return out;
}

// Evaluates deep Xingpai emerald-green worsted felt with diagonal twill weave & overhead lamp glow.
ColorRGB eval_felt(double x, double y) {
    // Shift overhead spotlight subtly upward-left to match the overhead pool-hall key light.
    double dx = (x - 246.0) / 256.0;
    double dy = (y - 228.0) / 256.0;
    double dist = std::sqrt(dx * dx + dy * dy);

    const ColorRGB emerald_core = rgb255(22, 134, 90);
    const ColorRGB emerald_mid = rgb255(11, 88, 59);
    const ColorRGB emerald_deep = rgb255(5, 48, 33);

    double t1 = smoothstep(0.0, 0.72, dist);
    double t2 = smoothstep(0.55, 1.38, dist);
    ColorRGB col = lerp_rgb(emerald_core, emerald_mid, t1);
    col = lerp_rgb(col, emerald_deep, t2);

    // Subtle worsted wool diagonal twill weave + organic micro-nap.
    double warp = std::sin((x * 0.85 + y * 0.85) * 1.15);
    double weft = std::sin((x * 0.85 - y * 0.85) * 1.30);
    double twill = (warp * 0.55 + weft * 0.45) * 0.022;
    double macro_mottle = (fbm(x * 0.032, y * 0.032, 3, 1201U) - 0.5) * 0.065;
    double micro_nap = (fbm(x * 0.24, y * 0.24, 2, 2309U) - 0.5) * 0.042;
    double grain = 1.0 + twill + macro_mottle + micro_nap;

    // Slight warm overhead sheen in the upper spotlight pool.
    double warm_pool = std::exp(-((x - 242.0) * (x - 242.0) + (y - 210.0) * (y - 210.0)) / (2.0 * 165.0 * 165.0));
    col = {col.r * grain + warm_pool * 0.020, col.g * grain + warm_pool * 0.024, col.b * grain + warm_pool * 0.006};

    return col;
}

// Evaluates warm polished rosewood border rail frame with brushed-gold inner inlay & subtle brass sights.
ColorRGB eval_rosewood_frame(double x, double y, ColorRGB felt_col) {
    const double cx = x - 256.0;
    const double cy = y - 256.0;

    // Inner felt window: rounded rectangle leaving ~36px rosewood rail rim around the perimeter.
    const double inner_half = 222.0;
    const double inner_radius = 48.0;
    double d_inner = sd_rounded_box(cx, cy, inner_half, inner_half, inner_radius);

    // Recessed drop shadow cast by the rosewood rail cushion onto the emerald felt.
    if (d_inner < 0.0) {
        double shadow_dist = -d_inner;
        double rail_ao = std::exp(-shadow_dist / 13.0) * 0.58;
        // Slightly stronger shadow along the top & left rails (overhead-left lighting).
        double side_bias = clamp01(0.85 + (-cx - cy) * 0.0012);
        double shade = 1.0 - rail_ao * side_bias;
        felt_col = mul_rgb(felt_col, shade);
    }

    // Crisp brushed-gold inner chamfered inlay frame right along the rosewood edge.
    const double gold_outer = d_inner;        // Inside border starts at d_inner = 0
    const double gold_width = 5.5;
    double gold_alpha = smoothstep(-0.7, 0.7, gold_outer) * (1.0 - smoothstep(gold_width - 0.7, gold_width + 0.7, gold_outer));

    // Rosewood body covers d_inner >= 0.
    double wood_alpha = smoothstep(-0.7, 0.7, d_inner);
    if (wood_alpha <= 0.001 && gold_alpha <= 0.001) {
        return felt_col;
    }

    // Directional grain running horizontally on top/bottom rails, vertically on left/right rails.
    bool horiz_rail = std::abs(cy) >= std::abs(cx);
    double gu = horiz_rail ? x : y;
    double gv = horiz_rail ? y : x;
    double grain_warp = fbm(gu * 0.015, gv * 0.06, 3, 4111U) * 18.0;
    double rings = 0.5 + 0.5 * std::sin((gv * 0.24 + grain_warp * 0.19) * 1.45);
    double fine_streak = fbm(gu * 0.008, gv * 0.30, 3, 4219U);
    double pore = smoothstep(0.68, 0.96, fbm(gu * 0.18, gv * 0.55, 2, 4391U));

    const ColorRGB rw_dark = rgb255(44, 15, 11);
    const ColorRGB rw_mid = rgb255(94, 33, 21);
    const ColorRGB rw_warm = rgb255(132, 52, 29);

    ColorRGB wood = lerp_rgb(rw_dark, rw_mid, clamp01(rings * 0.58 + fine_streak * 0.42));
    wood = lerp_rgb(wood, rw_warm, smoothstep(0.55, 0.95, rings) * 0.42);
    wood = mul_rgb(wood, 1.0 - pore * 0.22);

    // Subtle lacquer bevel lighting on the rail frame (brighter top-left, deeper bottom-right).
    double edge_t = clamp01(d_inner / 34.0);
    double bevel_light = lerp(1.18, 0.72, edge_t);
    double diag_light = 0.92 + (-cx * 0.45 - cy * 0.55) / 512.0 * 0.36;
    wood = mul_rgb(wood, bevel_light * diag_light);

    // Subtle brushed-gold hairline pinstripe 15px into the wood for classic Xingpai luxury craftsmanship.
    double pin_d = std::abs(d_inner - 17.5);
    double pin_alpha = (1.0 - smoothstep(0.4, 1.25, pin_d)) * 0.42;

    // Tiny brushed-brass diamond rail sights centered along the 4 edges.
    double sight_alpha = 0.0;
    const double sight_pos = 239.0;
    sight_alpha = std::max(sight_alpha, 1.0 - smoothstep(-0.6, 0.6, sd_diamond(cx, cy + sight_pos, 9.5, 5.2)));
    sight_alpha = std::max(sight_alpha, 1.0 - smoothstep(-0.6, 0.6, sd_diamond(cx, cy - sight_pos, 9.5, 5.2)));
    sight_alpha = std::max(sight_alpha, 1.0 - smoothstep(-0.6, 0.6, sd_diamond(cx + sight_pos, cy, 5.2, 9.5)));
    sight_alpha = std::max(sight_alpha, 1.0 - smoothstep(-0.6, 0.6, sd_diamond(cx - sight_pos, cy, 5.2, 9.5)));

    // Brushed gold anisotropic sheen angled along the key light.
    double brushed = (fbm(gu * 0.06, gv * 0.75, 2, 5113U) - 0.5) * 0.14;
    double gold_sheen = 0.80 + 0.34 * std::sin((x * 0.011 - y * 0.013) + 0.8) + brushed;
    const ColorRGB gold_base = rgb255(214, 174, 96);
    const ColorRGB gold_hi = rgb255(248, 226, 166);
    ColorRGB gold_flat = lerp_rgb(mul_rgb(gold_base, 0.72), gold_hi, clamp01((gold_sheen - 0.52) * 1.15));
    // Chamfer ridge clamped strictly to [0, 1] so outer gold accents never turn dark!
    double ridge = clamp01(1.0 - std::abs((d_inner / gold_width) * 2.0 - 1.0));
    ColorRGB gold_trim = mul_rgb(gold_flat, 0.86 + 0.26 * ridge);

    // Subtle dark recess framing the 4 brushed-brass diamond sights so they pop like inlaid hardware.
    ColorRGB sight_gold = lerp_rgb(mul_rgb(gold_base, 0.76), gold_hi, clamp01(0.45 + (-cx * 0.35 - cy * 0.45) / 512.0));

    ColorRGB result = lerp_rgb(felt_col, wood, wood_alpha);
    result = lerp_rgb(result, gold_trim, clamp01(gold_alpha));
    result = lerp_rgb(result, mul_rgb(gold_flat, 0.88), clamp01(pin_alpha));
    result = lerp_rgb(result, sight_gold, clamp01(sight_alpha * 0.94));
    return result;
}

// Cue geometry parameters (aimed directly through the center of the 8-ball from bottom-left).
struct CueConfig {
    Vec2 tip_center{149.0, 335.0};      // Inside the 66% safe zone circle (r ~ 133px from center)
    Vec2 dir_to_butt{-0.7885, 0.6150};  // Exact unit vector from ball center through tip toward butt
    double tip_half_w = 9.0;
    double taper_per_px = 0.0135;       // Gentle natural pro-taper toward butt
};

// Projects point (x, y) into cue-local coords: s >= 0 along cue toward butt, v perpendicular.
void cue_coords(double x, double y, const CueConfig& cue, double& s, double& v) {
    double dx = x - cue.tip_center.x;
    double dy = y - cue.tip_center.y;
    s = dx * cue.dir_to_butt.x + dy * cue.dir_to_butt.y;
    v = -dx * cue.dir_to_butt.y + dy * cue.dir_to_butt.x;
}

// Evaluates soft cast shadow of the maple cue onto the emerald felt.
double eval_cue_shadow(double x, double y, const CueConfig& cue) {
    double s = 0.0, v = 0.0;
    // Offset shadow slightly down-right from overhead-left key light.
    cue_coords(x - 7.5, y - 12.0, cue, s, v);
    if (s < -14.0) return 0.0;
    double hw = cue.tip_half_w + std::max(0.0, s) * cue.taper_per_px;
    double tip_dist = (s < 0.0) ? std::sqrt(s * s + v * v) - hw : std::abs(v) - hw;
    double soft = 1.0 - smoothstep(-3.0, 17.0, tip_dist);
    return soft * 0.42;
}

// Evaluates layered chalked Kamui leather tip, dark pad, ivory ferrule, and birdseye maple shaft.
ColorRGB eval_cue(double x, double y, const CueConfig& cue, double& out_alpha) {
    double s = 0.0, v = 0.0;
    cue_coords(x, y, cue, s, v);

    const double hw_raw = cue.tip_half_w + std::max(0.0, s) * cue.taper_per_px;
    // Slight domed crown on the leather tip extending for s in [-4.5, 5.5].
    double s_tip_end = -4.2;
    if (s < s_tip_end - 2.0 || std::abs(v) > hw_raw + 2.0) {
        out_alpha = 0.0;
        return {};
    }

    // Smooth dome taper for the very front of the leather tip.
    double hw = hw_raw;
    if (s < 3.0) {
        double t = clamp01((s - s_tip_end) / (3.0 - s_tip_end));
        hw = hw_raw * std::sqrt(clamp01(1.0 - (1.0 - t) * (1.0 - t)));
    }
    double edge_dist = std::abs(v) - hw;
    if (s < s_tip_end) {
        out_alpha = 0.0;
        return {};
    }
    out_alpha = 1.0 - smoothstep(-0.45, 0.55, edge_dist);
    if (out_alpha <= 0.001) return {};

    // Cylindrical normal fraction nv in [-1, 1]; light comes from upper-left (-v side in this orientation).
    double nv = std::clamp(v / std::max(hw, 0.5), -1.0, 1.0);
    double nz = std::sqrt(std::max(0.0, 1.0 - nv * nv));
    // Perpendicular vector (-dir.y, dir.x) points down-right (+0.6066, +0.795) so -nv faces upper-left!
    double cyl_diff = clamp01(0.32 + 0.68 * nz + (-nv) * 0.44);
    double spec = std::pow(clamp01(0.76 * nz + (-nv) * 0.64), 22.0);
    double edge_ao = 0.66 + 0.34 * nz;

    // Zones along cue from front (s = -4.2) toward butt:
    //   [-4.2 .. 7.5]: Master/Kamui chalked layered leather tip (slate-blue chalk crown + dark leather skirt)
    //   [ 7.5 .. 9.5]: Crisp black carbon/fiber ferrule pad
    //   [ 9.5 .. 31.0]: Warm ivory ferrule with subtle satin sheen
    //   [31.0 ..   +]: Hard rock birdseye maple shaft
    ColorRGB base_col;
    double gloss = 0.35;

    if (s < 7.5) {
        double chalk_t = 1.0 - smoothstep(1.0, 6.2, s);
        double chalk_noise = fbm(s * 0.65, v * 0.72, 2, 6011U);
        const ColorRGB leather = rgb255(68, 48, 36);
        const ColorRGB leather_layer = rgb255(44, 30, 22);
        const ColorRGB chalk_blue = rgb255(54, 126, 178);
        const ColorRGB chalk_hi = rgb255(108, 178, 222);

        double layer = 0.5 + 0.5 * std::sin(s * 2.8);
        ColorRGB tip_body = lerp_rgb(leather_layer, leather, layer);
        ColorRGB chalk = lerp_rgb(chalk_blue, chalk_hi, clamp01(chalk_noise * 0.8 + 0.2));
        base_col = lerp_rgb(tip_body, chalk, clamp01(chalk_t * (0.72 + 0.28 * chalk_noise)));
        gloss = 0.08 * (1.0 - chalk_t * 0.7);
    } else if (s < 9.5) {
        base_col = rgb255(28, 27, 30);
        gloss = 0.45;
    } else if (s < 31.0) {
        // Subtle seam shadow between ferrule and maple shaft.
        double seam = 1.0 - std::exp(-(31.0 - s) / 1.4) * 0.22;
        double ivory_var = (fbm(s * 0.14, v * 0.40, 2, 6199U) - 0.5) * 0.04;
        base_col = mul_rgb(rgb255(242, 234, 212), seam + ivory_var);
        gloss = 0.52;
    } else {
        // Warm tournament hard-rock maple shaft with subtle longitudinal grain lines.
        double grain = fbm(s * 0.032, v * 0.45, 3, 6317U);
        double ring = 0.5 + 0.5 * std::sin((v * 0.55 + grain * 4.2) * 2.1);
        double joint_shadow = 1.0 - std::exp(-(s - 31.0) / 1.8) * 0.18;
        const ColorRGB maple_light = rgb255(228, 192, 134);
        const ColorRGB maple_warm = rgb255(188, 138, 78);
        base_col = lerp_rgb(maple_warm, maple_light, clamp01(ring * 0.62 + grain * 0.38));
        base_col = mul_rgb(base_col, joint_shadow);
        gloss = 0.44;
    }

    ColorRGB lit = mul_rgb(base_col, cyl_diff * edge_ao);
    // Add subtle green felt bounce on the lower-right side (+nv) of the cylindrical shaft.
    double felt_bounce = clamp01(nv) * (1.0 - nz * 0.55) * 0.22;
    lit = add_rgb(lit, mul_rgb(rgb255(18, 118, 76), felt_bounce));
    // Satin/lacquer specular stripe along the shaft.
    lit = add_rgb(lit, mul_rgb(rgb255(255, 248, 226), spec * gloss));
    return lit;
}

// Evaluates the glossy 3D-shaded black Aramith 8-ball on the emerald felt.
ColorRGB eval_ball(
    double x,
    double y,
    double ball_cx,
    double ball_cy,
    double ball_r,
    const AlphaMask& eight_mask,
    double& out_alpha) {
    // Ball-local coordinates: +bx right, +by UP.
    double bx = (x - ball_cx) / ball_r;
    double by = -(y - ball_cy) / ball_r;
    double r2 = bx * bx + by * by;
    double r = std::sqrt(r2);

    // Analytic anti-aliased edge on top of supersampling.
    double pixel_eps = 1.0 / ball_r;
    out_alpha = 1.0 - smoothstep(1.0 - pixel_eps * 0.5, 1.0 + pixel_eps * 0.5, r);
    if (out_alpha <= 0.001) return {};

    // Clamp radial coordinate slightly inside 1.0 for clean rim normal math.
    double cr = std::min(r, 0.9999);
    double nx = (r > 1e-8) ? (bx / r * cr) : 0.0;
    double ny = (r > 1e-8) ? (by / r * cr) : 0.0;
    double nz = std::sqrt(std::max(0.0, 1.0 - cr * cr));
    Vec3 N{nx, ny, nz};

    // Very subtle upward-right optical orientation so the ball feels palpably 3D.
    constexpr double kPitch = -0.055; // Negative rotates front normal slightly upward (+Y)
    constexpr double kYaw = 0.035;    // Slight twist toward viewer
    double cp = std::cos(kPitch), sp = std::sin(kPitch);
    double cy = std::cos(kYaw), sy = std::sin(kYaw);
    // Apply yaw around Y then pitch around X to map N into medallion/glyph space.
    Vec3 Nyaw{N.x * cy + N.z * sy, N.y, -N.x * sy + N.z * cy};
    Vec3 Nm{Nyaw.x, Nyaw.y * cp - Nyaw.z * sp, Nyaw.y * sp + Nyaw.z * cp};

    // Subtle white/ivory medallion + Arial Bold "8" mapped onto the 3D sphere.
    const double medallion_cos = 0.855; // Balanced Aramith proportion with clear obsidian rim around highlight
    double med_mask = smoothstep(medallion_cos - 0.006, medallion_cos + 0.006, Nm.z);

    // Subtle dark hairline around medallion edge (phenolic depth).
    double med_rim = std::exp(-std::pow((Nm.z - medallion_cos) / 0.0085, 2.0)) * 0.25;

    // Sample the crisp "8" glyph in projected tangent space on the medallion.
    const double chord_scale = std::sqrt(std::max(1e-6, 1.0 - medallion_cos * medallion_cos));
    double glyph_alpha = 0.0;
    if (Nm.z > 0.72) {
        double gx = Nm.x / (chord_scale * 0.86);
        double gy = Nm.y / (chord_scale * 0.86);
        glyph_alpha = static_cast<double>(eight_mask.sample_bilinear(gx, gy));
    }

    const ColorRGB obsidian = rgb255(16, 18, 22);
    const ColorRGB ivory = rgb255(247, 242, 228);
    const ColorRGB ink_black = rgb255(15, 16, 20);

    // Base surface albedo before clearcoat lighting.
    ColorRGB med_col = lerp_rgb(ivory, ink_black, clamp01(glyph_alpha));
    // Subtle curvature darkening near the medallion perimeter.
    double med_inner_ao = 0.94 + 0.06 * smoothstep(medallion_cos, 1.0, Nm.z);
    med_col = mul_rgb(med_col, med_inner_ao);

    ColorRGB albedo = lerp_rgb(obsidian, med_col, med_mask);
    albedo = mul_rgb(albedo, 1.0 - med_rim * (1.0 - med_mask * 0.4));

    // Lighting setup: warm overhead-left studio pool-hall fixture perched clearly on the obsidian crown!
    const Vec3 V{0.0, 0.0, 1.0};
    const Vec3 L_key = normalize3({-0.58, 0.72, 0.38});
    const Vec3 L_fill = normalize3({0.68, 0.20, 0.70});
    const Vec3 L_rim = normalize3({0.62, 0.68, -0.39});
    const Vec3 H_key = normalize3({L_key.x + V.x, L_key.y + V.y, L_key.z + V.z});

    double ndl_key = std::max(0.0, dot3(N, L_key));
    double ndl_fill = std::max(0.0, dot3(N, L_fill));
    double ndv = std::max(0.0, dot3(N, V));

    // Soft diffuse shading (broad warm wrap keeps ivory medallion luminous even with high key light).
    ColorRGB key_col = rgb255(255, 246, 228);
    ColorRGB fill_col = rgb255(204, 224, 242);
    ColorRGB diff = add_rgb(
        add_rgb(mul_rgb(rgb255(190, 198, 192), 0.34), mul_rgb(key_col, ndl_key * 0.72)),
        mul_rgb(fill_col, ndl_fill * 0.30));

    // Subtle green felt bounce light wrapping along the lower limb of the 8-ball.
    double bounce_w = clamp01((-N.y * 0.85 + 0.16) * (0.40 + 0.60 * (1.0 - ndv)));
    ColorRGB felt_bounce = mul_rgb(rgb255(30, 162, 108), bounce_w * 0.26);

    // Slight sphere-edge ambient occlusion so the ball has lush rounded volume.
    double sphere_ao = 0.76 + 0.24 * smoothstep(0.0, 0.65, ndv);
    ColorRGB col = mul_rgb(mul_rgb_c(albedo, diff), sphere_ao);

    // Emerald cloth reflection tinted more visibly onto the glossy dark obsidian body.
    col = add_rgb(col, mul_rgb(felt_bounce, lerp(1.0, 0.20, med_mask)));

    // Schlick Fresnel clearcoat reflection (phenolic resin F0 ~ 0.045).
    double fresnel = 0.045 + 0.955 * std::pow(1.0 - ndv, 4.2);

    // Studio environment reflection via R = reflect(-V, N).
    Vec3 R = reflect3({0.0, 0.0, -1.0}, N);

    // 1. Broad curved overhead Xingpai pool-hall softbox perched cleanly in upper-left obsidian crescent!
    const Vec3 box_dir = normalize3({-0.50, 0.68, 0.54});
    const Vec3 box_u = normalize3({0.80, 0.60, 0.0});
    const Vec3 box_v = normalize3({
        box_dir.y * box_u.z - box_dir.z * box_u.y,
        box_dir.z * box_u.x - box_dir.x * box_u.z,
        box_dir.x * box_u.y - box_dir.y * box_u.x});
    double bu = dot3(R, box_u);
    double bv = dot3(R, box_v);
    double bz = dot3(R, box_dir);
    double softbox = 0.0;
    if (bz > 0.0) {
        double sd_box = sd_rounded_box(bu / bz, bv / bz, 0.34, 0.145, 0.080);
        softbox = 1.0 - smoothstep(-0.045, 0.085, sd_box);
        softbox *= smoothstep(0.45, 0.85, bz);
    }

    // 2. Crisp overhead studio specular hotspot perched cleanly on the black resin above the medallion.
    double spec_tight = std::pow(std::max(0.0, dot3(N, H_key)), 180.0);
    double spec_broad = std::pow(std::max(0.0, dot3(N, H_key)), 24.0);

    // 3. Subtle secondary cool rim reflection on upper-right edge for crisp dark-ball silhouette.
    double rim_band = std::pow(clamp01(1.0 - ndv), 2.7) * clamp01(0.24 + dot3(N, L_rim) * 0.88 + N.y * 0.38);
    double bottom_rim = std::pow(clamp01(1.0 - ndv), 2.8) * clamp01(-N.y * 0.90);

    // 4. Subtle dark-emerald horizon bounce in the glossy obsidian coat.
    double horizon_ref = std::exp(-std::pow((R.y + 0.38) / 0.34, 2.0)) * fresnel;

    // Slight attenuation over the white medallion so the "8" stays razor crisp while still feeling resin-coated.
    double coat_strength = lerp(1.0, 0.30, med_mask);
    col = add_rgb(col, mul_rgb(rgb255(255, 249, 236), softbox * 0.56 * coat_strength));
    col = add_rgb(col, mul_rgb(rgb255(255, 251, 240), spec_tight * 1.15 * lerp(1.0, 0.55, med_mask)));
    col = add_rgb(col, mul_rgb(rgb255(255, 244, 218), spec_broad * 0.30 * coat_strength));
    col = add_rgb(col, mul_rgb(rgb255(202, 224, 214), rim_band * 0.52 * lerp(1.0, 0.25, med_mask)));
    col = add_rgb(col, mul_rgb(rgb255(36, 174, 116), bottom_rim * 0.24 * lerp(1.0, 0.20, med_mask)));
    col = add_rgb(col, mul_rgb(rgb255(20, 126, 84), horizon_ref * 0.30 * (1.0 - med_mask)));

    return col;
}

} // namespace

int main() {
    const fs::path out_path = "godot/assets/icon_android.png";
    const AlphaMask eight_mask = render_eight_mask(512);

    // Central composition sits well inside Android adaptive icon 66% safe circle (r = 169px from 256,256):
    // 8-ball center (258, 250), radius 122px -> farthest point from (256,256) is 128px (<< 169px).
    // Cue tip center (149, 335) -> distance from (256,256) is 133px, ferrule ends at ~164px (< 169px).
    const double ball_cx = 258.0;
    const double ball_cy = 250.0;
    const double ball_r = 122.0;
    const CueConfig cue{};

    std::vector<uint8_t> rgba(static_cast<size_t>(kSize) * static_cast<size_t>(kSize) * 4, 255);

    // 3x3 supersampling everywhere gives silky anti-aliasing on weave, cue, medallion, and "8".
    constexpr int kSamples = 3;
    constexpr double kInvSamples = 1.0 / (kSamples * kSamples);

    for (int py = 0; py < kSize; ++py) {
        for (int px = 0; px < kSize; ++px) {
            ColorRGB accum{};
            for (int sy = 0; sy < kSamples; ++sy) {
                double y = py + (sy + 0.5) / kSamples;
                for (int sx = 0; sx < kSamples; ++sx) {
                    double x = px + (sx + 0.5) / kSamples;

                    // 1. Deep Xingpai emerald-green worsted felt radial gradient.
                    ColorRGB col = eval_felt(x, y);

                    // 2. Soft grounded contact shadow + rich directional cast shadow under the 8-ball.
                    {
                        double cdx = (x - (ball_cx + 3.0)) / (ball_r * 0.94);
                        double cdy = (y - (ball_cy + 14.0)) / (ball_r * 0.90);
                        double cdist = std::sqrt(cdx * cdx + cdy * cdy);
                        double contact = std::exp(-cdist * cdist * 2.0) * 0.66;

                        double sdx = (x - (ball_cx + 26.0)) / (ball_r * 1.18);
                        double sdy = (y - (ball_cy + 34.0)) / (ball_r * 1.10);
                        double sdist = std::sqrt(sdx * sdx + sdy * sdy);
                        double cast_shadow = std::exp(-sdist * sdist * 2.1) * 0.58;

                        double shadow = clamp01(std::max(contact, cast_shadow * 0.94));
                        col = mul_rgb(col, 1.0 - shadow * 0.80);
                    }

                    // 3. Cue stick soft shadow on felt.
                    double cue_shadow = eval_cue_shadow(x, y, cue);
                    if (cue_shadow > 0.001) {
                        col = mul_rgb(col, 1.0 - cue_shadow);
                    }

                    // 4. Diagonal maple cue tip accent (underneath rosewood outer rim frame).
                    double cue_alpha = 0.0;
                    ColorRGB cue_col = eval_cue(x, y, cue, cue_alpha);
                    if (cue_alpha > 0.001) {
                        col = lerp_rgb(col, cue_col, cue_alpha);
                    }

                    // 5. Glossy 3D-shaded black Aramith 8-Ball.
                    double ball_alpha = 0.0;
                    ColorRGB ball_col = eval_ball(x, y, ball_cx, ball_cy, ball_r, eight_mask, ball_alpha);
                    if (ball_alpha > 0.001) {
                        col = lerp_rgb(col, ball_col, ball_alpha);
                    }

                    // 6. Warm rosewood & brushed-gold outer border rail frame.
                    col = eval_rosewood_frame(x, y, col);

                    accum = add_rgb(accum, col);
                }
            }

            const size_t idx = (static_cast<size_t>(py) * static_cast<size_t>(kSize) + static_cast<size_t>(px)) * 4;
            rgba[idx + 0] = to_u8(accum.r * kInvSamples);
            rgba[idx + 1] = to_u8(accum.g * kInvSamples);
            rgba[idx + 2] = to_u8(accum.b * kInvSamples);
            rgba[idx + 3] = 255;
        }
    }

    if (!write_png_rgba(out_path, kSize, kSize, rgba.data())) {
        return 1;
    }

    std::printf("Wrote %dx%d RGBA Android launcher icon to %s\n", kSize, kSize, out_path.c_str());
    return 0;
}
