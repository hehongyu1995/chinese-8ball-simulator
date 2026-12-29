#!/usr/bin/env python3
# /// script
# requires-python = ">=3.9"
# dependencies = [
#   "pillow",
#   "numpy",
# ]
# ///
"""
Scheme B (Neon Street / Techwear Billiards) Mobile UI Icon & Texture Baker.

Generates:
  - 32 crisp ZZZ x street-ball tactical UI icons (96x96 RGBA, pure white RGB + AA alpha)
    drawn at 384x384 (4x supersampled) and downsampled via LANCZOS on the alpha channel
    only to guarantee zero dark-fringing under any Godot modulate tint.
    Output: godot/assets/textures/ui/icons/ic_<name>.png
  - 2 seamless industrial street UI textures (pure white RGB + AA alpha):
    - godot/assets/textures/ui/street_halftone.png (128x128 seamless)
    - godot/assets/textures/ui/street_hazard_strip.png (256x32 seamless)
  - 1 high-res visual QA contact sheet:
    - /tmp/ui_audit_2026/icons_contact_sheet.png

Run via:
    uv run tools/bake_mobile_ui_icons.py
"""

from __future__ import annotations

import math
from pathlib import Path
from typing import Callable, Iterable, Sequence

import numpy as np
from PIL import Image, ImageDraw, ImageFont

REPO_ROOT = Path(__file__).resolve().parent.parent
ICONS_DIR = REPO_ROOT / "godot" / "assets" / "textures" / "ui" / "icons"
UI_TEX_DIR = REPO_ROOT / "godot" / "assets" / "textures" / "ui"
CONTACT_SHEET_PATH = Path("/tmp/ui_audit_2026/icons_contact_sheet.png")
FONT_PATH = REPO_ROOT / "godot" / "assets" / "fonts" / "NotoSansSC-Medium.otf"

S = 384          # 4x supersampled canvas size
OUT = 96         # final icon output size
WHITE = 255
BLACK = 0

Point = tuple[float, float]


# ---------------------------------------------------------------------------
# Pure alpha canvas & crisp geometric drawing helpers (at 384x384)
# ---------------------------------------------------------------------------

def new_mask() -> Image.Image:
    return Image.new("L", (S, S), 0)


def mask_to_white_rgba(mask_hi: Image.Image, out_size: int = OUT) -> Image.Image:
    """Downsample single-channel alpha mask with LANCZOS and pair with pure white RGB."""
    alpha = mask_hi.resize((out_size, out_size), Image.Resampling.LANCZOS)
    w = Image.new("L", (out_size, out_size), 255)
    return Image.merge("RGBA", (w, w, w, alpha))


def composite_alpha(dst: Image.Image, src: Image.Image, subtract: bool = False) -> Image.Image:
    da = np.asarray(dst, dtype=np.float32) / 255.0
    sa = np.asarray(src, dtype=np.float32) / 255.0
    if subtract:
        out = da * (1.0 - sa)
    else:
        out = np.clip(da + sa * (1.0 - da), 0.0, 1.0)
    return Image.fromarray(np.round(out * 255.0).astype(np.uint8), mode="L")


def chamfer_poly(pts: Sequence[Point], bevel: float | Sequence[float]) -> list[Point]:
    """Chamfer every vertex of a closed polygon by a distance `bevel`."""
    n = len(pts)
    out: list[Point] = []
    for i in range(n):
        b = bevel[i] if isinstance(bevel, (list, tuple)) else bevel
        if b <= 0.0:
            out.append(pts[i])
            continue
        p_prev = pts[(i - 1) % n]
        p_curr = pts[i]
        p_next = pts[(i + 1) % n]
        v1 = (p_prev[0] - p_curr[0], p_prev[1] - p_curr[1])
        v2 = (p_next[0] - p_curr[0], p_next[1] - p_curr[1])
        l1 = math.hypot(*v1)
        l2 = math.hypot(*v2)
        if l1 < 1e-5 or l2 < 1e-5:
            out.append(p_curr)
            continue
        d1 = min(b, l1 * 0.48)
        d2 = min(b, l2 * 0.48)
        out.append((p_curr[0] + v1[0] / l1 * d1, p_curr[1] + v1[1] / l1 * d1))
        out.append((p_curr[0] + v2[0] / l2 * d2, p_curr[1] + v2[1] / l2 * d2))
    return out


def chamfer_rect(x0: float, y0: float, x1: float, y1: float, b: float | Sequence[float]) -> list[Point]:
    return chamfer_poly([(x0, y0), (x1, y0), (x1, y1), (x0, y1)], b)


def regular_poly(cx: float, cy: float, r: float, sides: int, rot_deg: float = -90.0) -> list[Point]:
    pts: list[Point] = []
    for i in range(sides):
        a = math.radians(rot_deg + i * (360.0 / sides))
        pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


def star_poly(cx: float, cy: float, r_out: float, r_in: float, points: int = 5, rot_deg: float = -90.0) -> list[Point]:
    pts: list[Point] = []
    for i in range(points * 2):
        r = r_out if i % 2 == 0 else r_in
        a = math.radians(rot_deg + i * (180.0 / points))
        pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


def stroke_polyline_poly(p0: Point, p1: Point, width: float) -> list[Point]:
    """Flat-capped crisp thick segment polygon."""
    dx = p1[0] - p0[0]
    dy = p1[1] - p0[1]
    L = math.hypot(dx, dy)
    if L < 1e-5:
        return []
    nx = -dy / L * (width * 0.5)
    ny = dx / L * (width * 0.5)
    return [
        (p0[0] + nx, p0[1] + ny),
        (p1[0] + nx, p1[1] + ny),
        (p1[0] - nx, p1[1] - ny),
        (p0[0] - nx, p0[1] - ny),
    ]


def draw_thick_arc(
    draw: ImageDraw.ImageDraw,
    cx: float,
    cy: float,
    r_mid: float,
    thickness: float,
    start_deg: float,
    end_deg: float,
    fill: int = WHITE,
    steps: int = 96,
    round_caps: bool = False,
) -> None:
    """Crisp ring-sector arc polygon with exact flat radial ends (or round caps)."""
    r_in = r_mid - thickness * 0.5
    r_out = r_mid + thickness * 0.5
    if end_deg < start_deg:
        start_deg, end_deg = end_deg, start_deg
    span = end_deg - start_deg
    n = max(8, int(steps * max(span, 10.0) / 360.0))
    outer: list[Point] = []
    inner: list[Point] = []
    for i in range(n + 1):
        a = math.radians(start_deg + span * (i / n))
        ca, sa = math.cos(a), math.sin(a)
        outer.append((cx + r_out * ca, cy + r_out * sa))
        inner.append((cx + r_in * ca, cy + r_in * sa))
    poly = outer + list(reversed(inner))
    draw.polygon(poly, fill=fill)
    if round_caps:
        hr = thickness * 0.5
        for deg in (start_deg, end_deg):
            a = math.radians(deg)
            px = cx + r_mid * math.cos(a)
            py = cy + r_mid * math.sin(a)
            draw.ellipse([px - hr, py - hr, px + hr, py + hr], fill=fill)


def draw_ring(draw: ImageDraw.ImageDraw, cx: float, cy: float, r_out: float, r_in: float, fill: int = WHITE) -> None:
    draw.ellipse([cx - r_out, cy - r_out, cx + r_out, cy + r_out], fill=fill)
    if r_in > 0:
        draw.ellipse([cx - r_in, cy - r_in, cx + r_in, cy + r_in], fill=BLACK)


def draw_thick_stroke_path(
    draw: ImageDraw.ImageDraw,
    pts: Sequence[Point],
    width: float,
    closed: bool = False,
    fill: int = WHITE,
    miter_limit: float = 2.6,
) -> None:
    """Draw a uniform crisp flat/miter-joined stroke along a polyline."""
    if len(pts) < 2:
        return
    segs = list(pts)
    n = len(segs)
    if closed:
        # Build offset outer and inner polygons using edge normals & miter intersection
        def edge_normal(a: Point, b: Point) -> Point:
            dx, dy = b[0] - a[0], b[1] - a[1]
            L = math.hypot(dx, dy) or 1.0
            return (-dy / L, dx / L)

        def intersect_lines(p1: Point, d1: Point, p2: Point, d2: Point) -> Point | None:
            det = d1[0] * d2[1] - d1[1] * d2[0]
            if abs(det) < 1e-6:
                return None
            t = ((p2[0] - p1[0]) * d2[1] - (p2[1] - p1[1]) * d2[0]) / det
            return (p1[0] + t * d1[0], p1[1] + t * d1[1])

        def offset_poly(sign: float) -> list[Point]:
            hw = width * 0.5 * sign
            res: list[Point] = []
            for i in range(n):
                p_prev = segs[(i - 1) % n]
                p_curr = segs[i]
                p_next = segs[(i + 1) % n]
                n1 = edge_normal(p_prev, p_curr)
                n2 = edge_normal(p_curr, p_next)
                d1 = (p_curr[0] - p_prev[0], p_curr[1] - p_prev[1])
                d2 = (p_next[0] - p_curr[0], p_next[1] - p_curr[1])
                o1 = (p_curr[0] + n1[0] * hw, p_curr[1] + n1[1] * hw)
                o2 = (p_curr[0] + n2[0] * hw, p_curr[1] + n2[1] * hw)
                ip = intersect_lines(o1, d1, o2, d2)
                if ip is None or math.hypot(ip[0] - p_curr[0], ip[1] - p_curr[1]) > abs(hw) * miter_limit:
                    res.append(o1)
                    res.append(o2)
                else:
                    res.append(ip)
            return res

        # Use SDF-style polygon fill minus inner polygon for guaranteed no self-overlap holes
        # Determine winding
        area = sum(segs[i][0] * segs[(i + 1) % n][1] - segs[(i + 1) % n][0] * segs[i][1] for i in range(n))
        outer_sign = -1.0 if area > 0 else 1.0
        inner_sign = -outer_sign
        draw.polygon(offset_poly(outer_sign), fill=fill)
        draw.polygon(offset_poly(inner_sign), fill=BLACK)
        return

    # Open polyline: flat caps + clean miter joints via segment quads + corner fills
    def seg_dir(a: Point, b: Point) -> Point:
        dx, dy = b[0] - a[0], b[1] - a[1]
        L = math.hypot(dx, dy) or 1.0
        return (dx / L, dy / L)

    hw = width * 0.5
    left_pts: list[Point] = []
    right_pts: list[Point] = []

    def intersect_lines(p1: Point, d1: Point, p2: Point, d2: Point) -> Point | None:
        det = d1[0] * d2[1] - d1[1] * d2[0]
        if abs(det) < 1e-6:
            return None
        t = ((p2[0] - p1[0]) * d2[1] - (p2[1] - p1[1]) * d2[0]) / det
        return (p1[0] + t * d1[0], p1[1] + t * d1[1])

    for i in range(n):
        if i == 0:
            d = seg_dir(segs[0], segs[1])
            nx, ny = -d[1] * hw, d[0] * hw
            left_pts.append((segs[0][0] + nx, segs[0][1] + ny))
            right_pts.append((segs[0][0] - nx, segs[0][1] - ny))
        elif i == n - 1:
            d = seg_dir(segs[n - 2], segs[n - 1])
            nx, ny = -d[1] * hw, d[0] * hw
            left_pts.append((segs[-1][0] + nx, segs[-1][1] + ny))
            right_pts.append((segs[-1][0] - nx, segs[-1][1] - ny))
        else:
            d1 = seg_dir(segs[i - 1], segs[i])
            d2 = seg_dir(segs[i], segs[i + 1])
            n1 = (-d1[1] * hw, d1[0] * hw)
            n2 = (-d2[1] * hw, d2[0] * hw)
            lp = intersect_lines((segs[i][0] + n1[0], segs[i][1] + n1[1]), d1,
                                 (segs[i][0] + n2[0], segs[i][1] + n2[1]), d2)
            rp = intersect_lines((segs[i][0] - n1[0], segs[i][1] - n1[1]), d1,
                                 (segs[i][0] - n2[0], segs[i][1] - n2[1]), d2)
            if lp is None or math.hypot(lp[0] - segs[i][0], lp[1] - segs[i][1]) > hw * miter_limit:
                left_pts.append((segs[i][0] + n1[0], segs[i][1] + n1[1]))
                left_pts.append((segs[i][0] + n2[0], segs[i][1] + n2[1]))
            else:
                left_pts.append(lp)
            if rp is None or math.hypot(rp[0] - segs[i][0], rp[1] - segs[i][1]) > hw * miter_limit:
                right_pts.append((segs[i][0] - n1[0], segs[i][1] - n1[1]))
                right_pts.append((segs[i][0] - n2[0], segs[i][1] - n2[1]))
            else:
                right_pts.append(rp)
    draw.polygon(left_pts + list(reversed(right_pts)), fill=fill)


def draw_polyline_sdf(mask: Image.Image, pts: Sequence[Point], width: float, closed: bool = False) -> Image.Image:
    """Exact rounded-stroke or crisp-chamfer polyline via Pillow fallback."""
    d = ImageDraw.Draw(mask)
    draw_thick_stroke_path(d, pts, width, closed=closed, fill=WHITE)
    return mask


def stroke_closed_sdf(size: int, poly: Sequence[Point], width: float, bevel: float = 0.0) -> Image.Image:
    """Exact uniform-width closed polygon stroke using numpy point-to-segment distance."""
    pts = list(poly)
    if bevel > 0.0:
        pts = chamfer_poly(pts, bevel)
    n = len(pts)
    ys, xs = np.mgrid[0:size, 0:size].astype(np.float32)
    min_d2 = np.full((size, size), 1e12, dtype=np.float32)
    for i in range(n):
        ax, ay = pts[i]
        bx, by = pts[(i + 1) % n]
        vx, vy = bx - ax, by - ay
        l2 = vx * vx + vy * vy
        if l2 < 1e-6:
            continue
        t = np.clip(((xs - ax) * vx + (ys - ay) * vy) / l2, 0.0, 1.0)
        px = ax + t * vx
        py = ay + t * vy
        d2 = (xs - px) ** 2 + (ys - py) ** 2
        min_d2 = np.minimum(min_d2, d2)
    dist = np.sqrt(min_d2)
    hw = width * 0.5
    alpha = np.clip(hw + 0.75 - dist, 0.0, 1.0)
    return Image.fromarray(np.round(alpha * 255.0).astype(np.uint8), mode="L")


def stroke_closed_sharp_miter(poly: Sequence[Point], width: float) -> Image.Image:
    """Draw a closed polygon outline with razor-sharp miter corners."""
    m = new_mask()
    d = ImageDraw.Draw(m)
    draw_thick_stroke_path(d, poly, width, closed=True, fill=WHITE, miter_limit=3.6)
    return m


def rotate_pts(pts: Sequence[Point], cx: float, cy: float, deg: float) -> list[Point]:
    a = math.radians(deg)
    ca, sa = math.cos(a), math.sin(a)
    out: list[Point] = []
    for x, y in pts:
        rx, ry = x - cx, y - cy
        out.append((cx + rx * ca - ry * sa, cy + rx * sa + ry * ca))
    return out


# ---------------------------------------------------------------------------
# 32 Individual ZZZ x Street-Ball Techwear Icons
# Safe area roughly 44..340 on 384x384 canvas.
# ---------------------------------------------------------------------------

def ic_trophy() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    # Handles (bold angular C brackets)
    left_h = [(108, 92), (56, 92), (52, 166), (112, 198)]
    right_h = [(276, 92), (328, 92), (332, 166), (272, 198)]
    draw_thick_stroke_path(d, chamfer_poly(left_h, 14), 24, closed=False, fill=WHITE)
    draw_thick_stroke_path(d, chamfer_poly(right_h, 14), 24, closed=False, fill=WHITE)
    # Cup bowl (bold chamfered goblet)
    bowl = chamfer_poly([
        (104, 62), (280, 62),
        (268, 178), (222, 232),
        (162, 232), (116, 178),
    ], [8, 8, 22, 20, 20, 22])
    d.polygon(bowl, fill=WHITE)
    # Diagonal ZZZ sheen cutout in bowl
    d.polygon([(142, 92), (168, 92), (154, 174), (132, 152)], fill=BLACK)
    # Horizontal notch gap separating stem
    d.rectangle([140, 232, 244, 248], fill=BLACK)
    # Stem
    d.polygon([(166, 248), (218, 248), (224, 286), (160, 286)], fill=WHITE)
    # Stepped base
    base = chamfer_poly([(106, 294), (278, 294), (294, 330), (90, 330)], [10, 10, 6, 6])
    d.polygon(base, fill=WHITE)
    # Center star cut in cup? Tiny crisp diamond notch in base instead
    d.polygon([(192, 304), (206, 312), (192, 320), (178, 312)], fill=BLACK)
    return m


def draw_tangent_arrowhead(
    draw: ImageDraw.ImageDraw,
    cx: float,
    cy: float,
    r_mid: float,
    angle_deg: float,
    clockwise: bool,
    length: float = 78.0,
    half_width: float = 52.0,
    fill: int = WHITE,
) -> None:
    """Draw a crisp arrowhead mathematically aligned to the tangent of an arc."""
    a = math.radians(angle_deg)
    # Outward radial unit vector
    rx, ry = math.cos(a), math.sin(a)
    # Tangent unit vector in screen coords (y-down: increasing angle is clockwise!)
    if clockwise:
        tx, ty = -ry, rx
    else:
        tx, ty = ry, -rx
    bx = cx + r_mid * rx
    by = cy + r_mid * ry
    # Slight overlap backwards into the arc for a seamless miter join
    back_x = bx - tx * (length * 0.18)
    back_y = by - ty * (length * 0.18)
    tip = (bx + tx * (length * 0.82), by + ty * (length * 0.82))
    p_out = (back_x + rx * half_width, back_y + ry * half_width)
    p_in = (back_x - rx * half_width, back_y - ry * half_width)
    draw.polygon([tip, p_out, p_in], fill=fill)


def ic_ghost() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    # Bold street-ghost silhouette: wide round dome head + crisp 3-tooth jagged hem
    d.ellipse([70, 44, 314, 268], fill=WHITE)
    body = [(70, 156), (314, 156), (314, 330), (260, 290), (192, 338), (124, 290), (70, 330)]
    d.polygon(body, fill=WHITE)
    # Clean sharp visor mask cutout higher on the dome
    visor = chamfer_poly([(102, 102), (282, 102), (268, 162), (192, 152), (116, 162)], [14, 14, 18, 10, 18])
    d.polygon(visor, fill=BLACK)
    # Menacing slanted glowing eyes inside visor
    d.polygon([(124, 118), (176, 134), (166, 148), (124, 140)], fill=WHITE)
    d.polygon([(260, 118), (208, 134), (218, 148), (260, 140)], fill=WHITE)
    # Crisp figure-"8" carved below visor: draw BOTH black outer lobes first, then BOTH white inner holes!
    r1_o, r1_i = 23, 8
    r2_o, r2_i = 27, 10
    y1, y2 = 200, 244
    d.ellipse([192 - r1_o, y1 - r1_o, 192 + r1_o, y1 + r1_o], fill=BLACK)
    d.ellipse([192 - r2_o, y2 - r2_o, 192 + r2_o, y2 + r2_o], fill=BLACK)
    d.ellipse([192 - r1_i, y1 - r1_i, 192 + r1_i, y1 + r1_i], fill=WHITE)
    d.ellipse([192 - r2_i, y2 - r2_i, 192 + r2_i, y2 + r2_i], fill=WHITE)
    return m


def ic_lan() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    # Upper Wi-Fi arcs radiating up from central broadcast hub
    cx, cy = 192, 218
    draw_thick_arc(d, cx, cy, 136, 26, 224, 316, fill=WHITE)
    draw_thick_arc(d, cx, cy, 82, 26, 220, 320, fill=WHITE)
    # Central core diamond node
    d.polygon([(cx, cy - 30), (cx + 30, cy), (cx, cy + 30), (cx - 30, cy)], fill=WHITE)
    # Vertical trunk down to dual-endpoint LAN bus
    d.rectangle([cx - 12, cy + 28, cx + 12, 286], fill=WHITE)
    # Horizontal link bar
    d.rectangle([92, 276, 292, 300], fill=WHITE)
    # Left & Right chamfered terminal nodes (dual-end LAN)
    d.polygon(chamfer_rect(48, 254, 112, 322, 10), fill=WHITE)
    d.polygon(chamfer_rect(272, 254, 336, 322, 10), fill=WHITE)
    # Cutout inner dots in terminals
    d.polygon(chamfer_rect(68, 276, 92, 300, 4), fill=BLACK)
    d.polygon(chamfer_rect(292, 276, 316, 300, 4), fill=BLACK)
    return m


def ic_academy() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    # Mortarboard diamond top (bold, sharp horizontal span)
    top = [(192, 62), (344, 146), (192, 224), (40, 146)]
    d.polygon(top, fill=WHITE)
    # Lower skull band separated by crisp black groove
    cap_cut = [(92, 186), (192, 238), (292, 186), (292, 214), (192, 264), (92, 214)]
    d.polygon(cap_cut, fill=BLACK)
    cap_base = chamfer_poly([
        (106, 204), (192, 250), (278, 204),
        (278, 276), (192, 318), (106, 276),
    ], [0, 0, 0, 16, 12, 16])
    d.polygon(cap_base, fill=WHITE)
    # Tassel string seamlessly anchored to right corner of mortarboard
    d.rectangle([310, 156, 330, 258], fill=WHITE)
    d.polygon([(320, 244), (342, 298), (298, 298)], fill=WHITE)
    return m


def ic_sandbox() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    # Bold chamfered triangle rack
    tri = chamfer_poly([(192, 50), (340, 316), (44, 316)], 20)
    m = stroke_closed_sharp_miter(tri, 26)
    d = ImageDraw.Draw(m)
    # 6 racked solid billiard balls (1-2-3 pyramid) cleanly aligned inside
    r_ball = 24
    # Row 1 (apex)
    rows = [
        (192, 150),
        (160, 208), (224, 208),
        (128, 266), (192, 266), (256, 266),
    ]
    for bx, by in rows:
        d.ellipse([bx - r_ball, by - r_ball, bx + r_ball, by + r_ball], fill=WHITE)
    return m


def ic_cue() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    # Sleeker tapered billiard cue from bottom-left (butt) to top-right (tip)
    butt_len_pts = [
        (44, 306), (76, 338),
        (338, 70), (318, 50),
    ]
    d.polygon(butt_len_pts, fill=WHITE)

    def cut_band(t0: float, t1: float) -> None:
        p0 = (60 + (328 - 60) * t0, 322 + (60 - 322) * t0)
        p1 = (60 + (328 - 60) * t1, 322 + (60 - 322) * t1)
        d.polygon(stroke_polyline_poly(p0, p1, 74), fill=BLACK)

    # Authentic butt wrap, joint collar, and tip ferrule cuts
    cut_band(0.14, 0.175)
    cut_band(0.45, 0.485)
    cut_band(0.87, 0.905)

    # Chunky tilted chalk cube tucked clearly in bottom-right corner
    chalk = chamfer_poly(rotate_pts([(226, 228), (326, 228), (326, 328), (226, 328)], 276, 278, -12), 14)
    d.polygon(chalk, fill=WHITE)
    # Recessed circular wear crater on chalk face
    d.ellipse([248, 250, 304, 306], fill=BLACK)
    d.ellipse([264, 266, 288, 290], fill=WHITE)
    return m


def ic_table() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    # Classic wide pool table rail frame (2:1 proportions, zero ticket resemblance!)
    outer = chamfer_rect(36, 104, 348, 280, 18)
    d.polygon(outer, fill=WHITE)
    # Crisp dark playing cloth interior (wider opening so rails feel sleek & table-like)
    inner = chamfer_rect(64, 132, 320, 252, 8)
    d.polygon(inner, fill=BLACK)
    # 6 clean pocket circular cutouts strictly centered on corners & side midpoints
    pockets = [
        (56, 124, 21), (192, 114, 19), (328, 124, 21),
        (56, 260, 21), (192, 270, 19), (328, 260, 21),
    ]
    for px, py, pr in pockets:
        d.ellipse([px - pr, py - pr, px + pr, py + pr], fill=BLACK)
    # Clean baulk line + cue ball + object ball (unmistakably billiards!)
    d.rectangle([120, 132, 132, 252], fill=WHITE)
    d.ellipse([104, 170, 148, 214], fill=BLACK)
    d.ellipse([110, 176, 142, 208], fill=WHITE)
    # Foot-side object ball + faint rack triangle apex dot
    d.ellipse([244, 174, 280, 210], fill=WHITE)
    d.ellipse([255, 185, 269, 199], fill=BLACK)
    return m


def ic_tip() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    cx, cy = 192, 192
    # Bold cue ball outer circle
    draw_ring(d, cx, cy, 132, 104, fill=WHITE)
    # Clean inner crosshairs (thicker so visible at 24px!)
    d.rectangle([cx - 8, 92, cx + 8, 292], fill=WHITE)
    d.rectangle([92, cy - 8, 292, cy + 8], fill=WHITE)
    # Short cardinal outer ticks distinguishing it from ic_target
    tw = 22
    d.rectangle([cx - tw / 2, 42, cx + tw / 2, 82], fill=WHITE)
    d.rectangle([cx - tw / 2, 302, cx + tw / 2, 342], fill=WHITE)
    d.rectangle([42, cy - tw / 2, 82, cy + tw / 2], fill=WHITE)
    d.rectangle([302, cy - tw / 2, 342, cy + tw / 2], fill=WHITE)
    # Prominent off-center English strike point (upper-right) with bold dark isolation halo
    sx, sy = 240, 144
    d.ellipse([sx - 44, sy - 44, sx + 44, sy + 44], fill=BLACK)
    d.ellipse([sx - 28, sy - 28, sx + 28, sy + 28], fill=WHITE)
    return m


def ic_gear() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    cx, cy = 192, 192
    # 8 deep chunky chamfered industrial gear teeth (deeper valleys pop at 24px!)
    n_teeth = 8
    r_root = 92
    r_tip = 152
    pts: list[Point] = []
    step = 360.0 / n_teeth
    for i in range(n_teeth):
        base = i * step - 90.0
        for off, r in [(-18, r_root), (-11.5, r_tip), (11.5, r_tip), (18, r_root)]:
            a = math.radians(base + off)
            pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    d.polygon(pts, fill=WHITE)
    # Solid root hub ring
    d.ellipse([cx - r_root - 4, cy - r_root - 4, cx + r_root + 4, cy + r_root + 4], fill=WHITE)
    # Sharp hexagonal inner cutout + solid hex bore
    d.polygon(regular_poly(cx, cy, 52, 6, rot_deg=0.0), fill=BLACK)
    d.polygon(regular_poly(cx, cy, 22, 6, rot_deg=0.0), fill=WHITE)
    return m


def ic_book() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    # Open spread book with crisp angled pages
    left_page = chamfer_poly([(46, 86), (178, 108), (178, 314), (46, 286)], [10, 6, 6, 10])
    right_page = chamfer_poly([(338, 86), (206, 108), (206, 314), (338, 286)], [10, 6, 6, 10])
    d.polygon(left_page, fill=WHITE)
    d.polygon(right_page, fill=WHITE)
    # Small spine connector bar at bottom
    d.polygon([(172, 294), (212, 294), (204, 326), (180, 326)], fill=WHITE)
    # Crisp page content cutouts (diagonal parallel to top edge)
    for y_off in (0, 48, 96):
        d.polygon([(74, 134 + y_off), (154, 148 + y_off), (154, 168 + y_off), (74, 154 + y_off)], fill=BLACK)
        d.polygon([(230, 148 + y_off), (310, 134 + y_off), (310, 154 + y_off), (230, 168 + y_off)], fill=BLACK)
    return m


def ic_user() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    cx, cy = 192, 192
    # Hexagonal badge outer border
    outer_hex = regular_poly(cx, cy, 148, 6, rot_deg=-90.0)
    m = stroke_closed_sharp_miter(outer_hex, 26)
    d = ImageDraw.Draw(m)
    # Crisp player head inside
    d.ellipse([cx - 46, 98, cx + 46, 190], fill=WHITE)
    # Sharp angled tactical shoulders clipped cleanly to hexagon interior
    shoulders = chamfer_poly([
        (106, 286), (108, 232), (146, 206),
        (192, 224), (238, 206), (276, 232), (278, 286),
    ], [6, 14, 6, 0, 6, 14, 6])
    sh_mask = new_mask()
    ImageDraw.Draw(sh_mask).polygon(shoulders, fill=WHITE)
    inner_clip = new_mask()
    ImageDraw.Draw(inner_clip).polygon(regular_poly(cx, cy, 128, 6, rot_deg=-90.0), fill=WHITE)
    clipped = Image.fromarray(
        np.minimum(np.asarray(sh_mask), np.asarray(inner_clip)), mode="L"
    )
    m = composite_alpha(m, clipped)
    return m


def ic_menu() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    # Signature ZZZ 3 slanted unequal parallelogram bars (skewed -16 deg)
    skew = 22
    h = 38
    bars = [
        (56, 86, 336),     # top: full length
        (110, 173, 314),   # middle: shorter & pushed right
        (48, 260, 276),    # bottom: medium-long shifted left
    ]
    for x0, y0, x1 in bars:
        poly = [(x0 + skew, y0), (x1 + skew, y0), (x1 - skew, y0 + h), (x0 - skew, y0 + h)]
        d.polygon(poly, fill=WHITE)
    return m


def ic_replay() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    cx, cy = 192, 192
    # Bold clockwise open arc ending cleanly at -62 deg (upper-right)
    r_mid = 112
    draw_thick_arc(d, cx, cy, r_mid, 34, -10, 298, fill=WHITE)
    # Mathematically tangent arrowhead continuing clockwise seamlessly!
    draw_tangent_arrowhead(d, cx, cy, r_mid, angle_deg=-62, clockwise=True, length=82, half_width=52)
    # Small crisp inner play triangle
    play = chamfer_poly([(164, 144), (242, 192), (164, 240)], 8)
    d.polygon(play, fill=WHITE)
    return m


def ic_cam_top() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    cx, cy = 192, 198
    # 4 heavy corner viewfinder brackets
    arm = 62
    th = 28
    x0, y0, x1, y1 = 44, 52, 340, 336
    corners = [
        [(x0, y0 + arm), (x0, y0), (x0 + arm, y0)],
        [(x1 - arm, y0), (x1, y0), (x1, y0 + arm)],
        [(x1, y1 - arm), (x1, y1), (x1 - arm, y1)],
        [(x0 + arm, y1), (x0, y1), (x0, y1 - arm)],
    ]
    for c in corners:
        draw_thick_stroke_path(d, c, th, closed=False, fill=WHITE)
    # Top-down circular lens ring + solid center bullseye
    draw_ring(d, cx, cy, 74, 46, fill=WHITE)
    d.ellipse([cx - 24, cy - 24, cx + 24, cy + 24], fill=WHITE)
    # Crisp overhead camera indicator chevron cleanly spaced above ring
    d.polygon([(cx, 46), (cx + 26, 78), (cx - 26, 78)], fill=WHITE)
    return m


def ic_cam_pro() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    # Tactical broadcast/action camera body (left) + angled lens cone (right)
    body = chamfer_rect(46, 114, 242, 274, 20)
    d.polygon(body, fill=WHITE)
    # Top hot-shoe viewfinder tab
    tab = chamfer_poly([(86, 78), (168, 78), (186, 118), (72, 118)], [10, 10, 0, 0])
    d.polygon(tab, fill=WHITE)
    # Lens cone separated by crisp black air gap
    cone = chamfer_poly([(256, 152), (340, 106), (340, 282), (256, 236)], [0, 10, 10, 0])
    d.polygon(cone, fill=WHITE)
    # Lens aperture cutout & REC dot inside body
    draw_ring(d, 144, 194, 42, 18, fill=BLACK)
    d.ellipse([70, 138, 94, 162], fill=BLACK)
    return m


def ic_eye_crouch() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    cx, cy = 192, 166
    # Sleek faceted cyber-eye silhouette (wider sharp almond)
    outer_eye = [
        (36, cy),
        (114, 96), (270, 96),
        (348, cy),
        (270, 236), (114, 236),
    ]
    d.polygon(outer_eye, fill=WHITE)
    # Inner dark eye cavity
    inner_eye = [
        (74, cy),
        (128, 124), (256, 124),
        (310, cy),
        (256, 208), (128, 208),
    ]
    d.polygon(inner_eye, fill=BLACK)
    # Bold sharp pupil with clean angled cyber glint
    d.ellipse([cx - 42, cy - 42, cx + 42, cy + 42], fill=WHITE)
    d.polygon([(cx + 10, cy - 26), (cx + 28, cy - 10), (cx + 12, cy + 6), (cx - 6, cy - 10)], fill=BLACK)
    # Crisp table horizon rail line right beneath the eye
    d.polygon(chamfer_rect(48, 286, 336, 314, 6), fill=WHITE)
    d.rectangle([48, 266, 72, 290], fill=WHITE)
    d.rectangle([312, 266, 336, 290], fill=WHITE)
    return m


def ic_play() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    # Optical-centered bold chamfered right-pointing triangle
    tri = chamfer_poly([(94, 58), (322, 192), (94, 326)], 18)
    d.polygon(tri, fill=WHITE)
    return m


def ic_close() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    # Bold clean X with flat perpendicular caps
    w = 48
    d.polygon(stroke_polyline_poly((78, 78), (306, 306), w), fill=WHITE)
    d.polygon(stroke_polyline_poly((306, 78), (78, 306), w), fill=WHITE)
    return m


def ic_check() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    # Punchy mitered angular checkmark
    pts = [(54, 198), (150, 294), (334, 96)]
    draw_thick_stroke_path(d, pts, 48, closed=False, fill=WHITE, miter_limit=3.0)
    return m


def ic_lock() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    cx = 192
    # Heavy rounded-arch shackle
    draw_thick_arc(d, cx, 134, 66, 34, 180, 360, fill=WHITE)
    d.rectangle([cx - 83, 134, cx - 49, 182], fill=WHITE)
    d.rectangle([cx + 49, 134, cx + 83, 182], fill=WHITE)
    # Sturdy chamfered padlock body
    body = chamfer_rect(76, 174, 308, 336, 22)
    d.polygon(body, fill=WHITE)
    # Crisp keyhole cutout
    d.ellipse([cx - 28, 212, cx + 28, 268], fill=BLACK)
    d.polygon([(cx - 14, 252), (cx + 14, 252), (cx + 22, 300), (cx - 22, 300)], fill=BLACK)
    return m


def ic_star_fill() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    # Optical center shifted slightly down for crisp visual balance
    pts = star_poly(192, 200, 146, 62, points=5, rot_deg=-90.0)
    d.polygon(pts, fill=WHITE)
    return m


def ic_star_empty() -> Image.Image:
    # Exact same outer geometry as ic_star_fill, chunky sharp outline
    pts = star_poly(192, 200, 146, 62, points=5, rot_deg=-90.0)
    return stroke_closed_sharp_miter(pts, 24)


def ic_flame() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    # Razor-sharp dynamic asymmetrical cyber-street flame
    outer = chamfer_poly([
        (210, 38),    # main tall sharp crest
        (258, 124),
        (294, 88),    # crisp right flame spike
        (318, 186),
        (296, 274),
        (232, 336),
        (146, 336),
        (78, 270),
        (68, 184),
        (106, 108),   # crisp left flame spike
        (130, 162),
        (162, 112),
    ], [2, 10, 2, 20, 34, 24, 24, 34, 24, 2, 8, 10])
    d.polygon(outer, fill=WHITE)
    # Sleek sharp inner flame tear cutout
    inner = chamfer_poly([
        (198, 174),
        (240, 242),
        (220, 296),
        (164, 296),
        (146, 246),
    ], [2, 14, 22, 22, 14])
    d.polygon(inner, fill=BLACK)
    return m


def ic_bolt() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    # Aggressive chunky street-lightning bolt
    pts = [
        (236, 40),
        (92, 208),
        (182, 208),
        (144, 344),
        (296, 168),
        (206, 168),
    ]
    d.polygon(pts, fill=WHITE)
    return m


def ic_volume() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    # Left chamfered speaker cabinet + sharp horn cone
    horn = chamfer_poly([
        (42, 142), (100, 142), (180, 76),
        (180, 308), (100, 242), (42, 242),
    ], [12, 0, 8, 8, 0, 12])
    d.polygon(horn, fill=WHITE)
    d.rectangle([90, 142, 102, 242], fill=BLACK)
    # Well-spaced twin bold sound wave arcs
    draw_thick_arc(d, 186, 192, 78, 26, -42, 42, fill=WHITE)
    draw_thick_arc(d, 186, 192, 138, 26, -46, 46, fill=WHITE)
    return m


def ic_haptic() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    # Center sturdy smartphone slab (slightly wider for cleaner balance)
    phone = chamfer_rect(120, 56, 264, 328, 22)
    d.polygon(phone, fill=WHITE)
    # Hollow screen cutout
    d.polygon(chamfer_rect(144, 98, 240, 274, 6), fill=BLACK)
    # Home bar indicator
    d.rectangle([170, 292, 214, 308], fill=BLACK)
    # Left & Right crisp zigzag vibration waves with clean margin
    left_w = [(84, 108), (48, 150), (84, 192), (48, 234), (84, 276)]
    right_w = [(300, 108), (336, 150), (300, 192), (336, 234), (300, 276)]
    draw_thick_stroke_path(d, left_w, 24, closed=False, fill=WHITE, miter_limit=2.8)
    draw_thick_stroke_path(d, right_w, 24, closed=False, fill=WHITE, miter_limit=2.8)
    return m


def ic_reset() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    cx, cy = 192, 192
    # Bold counter-clockwise open arc ending cleanly at -118 deg (upper-left)
    r_mid = 112
    draw_thick_arc(d, cx, cy, r_mid, 34, -118, 190, fill=WHITE)
    # Mathematically tangent arrowhead continuing CCW seamlessly!
    draw_tangent_arrowhead(d, cx, cy, r_mid, angle_deg=-118, clockwise=False, length=82, half_width=52)
    return m


def ic_info() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    cx, cy = 192, 192
    # Solid bold chamfered hexagon badge
    hex_poly = regular_poly(cx, cy, 146, 6, rot_deg=-90.0)
    d.polygon(hex_poly, fill=WHITE)
    # Crisp cutout exclamation mark (!) — bold tactical bar + diamond dot
    bar = [(168, 92), (216, 92), (208, 224), (176, 224)]
    d.polygon(bar, fill=BLACK)
    d.polygon(chamfer_rect(170, 246, 214, 290, 8), fill=BLACK)
    return m


def ic_chevron_right() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    # Bold sharp `>` chevron, optically centered
    pts = [(128, 70), (266, 192), (128, 314)]
    draw_thick_stroke_path(d, pts, 48, closed=False, fill=WHITE, miter_limit=3.0)
    return m


def ic_calendar() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    # Top twin binding tabs
    d.polygon(chamfer_rect(108, 46, 144, 110, 6), fill=WHITE)
    d.polygon(chamfer_rect(240, 46, 276, 110, 6), fill=WHITE)
    # Outer calendar frame
    frame = chamfer_rect(54, 82, 330, 330, 22)
    d.polygon(frame, fill=WHITE)
    # Hollow body below chunky solid header band
    d.polygon(chamfer_rect(82, 160, 302, 302, 8), fill=BLACK)
    # Crisp 2x2 day blocks inside (one star/diamond-ish highlight feel)
    blocks = [
        (106, 184, 174, 232),
        (210, 184, 278, 232),
        (106, 248, 174, 286),
        (210, 248, 278, 286),
    ]
    for i, (x0, y0, x1, y1) in enumerate(blocks):
        if i == 1:
            # Chamfered highlight block representing "TODAY"
            d.polygon(chamfer_rect(x0, y0, x1, y1, 10), fill=WHITE)
            d.polygon(chamfer_rect(x0 + 18, y0 + 12, x1 - 18, y1 - 12, 4), fill=BLACK)
        else:
            d.polygon(chamfer_rect(x0, y0, x1, y1, 6), fill=WHITE)
    return m


def ic_medal() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    # Twin V-ribbons rising to top corners
    left_r = [(78, 46), (156, 46), (206, 166), (144, 184)]
    right_r = [(306, 46), (228, 46), (178, 166), (240, 184)]
    d.polygon(left_r, fill=WHITE)
    d.polygon(right_r, fill=WHITE)
    # Clean black gap ring separating ribbon from medallion
    d.polygon(regular_poly(192, 238, 114, 8, rot_deg=22.5), fill=BLACK)
    # Bold chamfered octagon medallion
    d.polygon(regular_poly(192, 238, 98, 8, rot_deg=22.5), fill=WHITE)
    # Crisp 5-point star cutout inside medallion
    d.polygon(star_poly(192, 242, 54, 23, points=5, rot_deg=-90.0), fill=BLACK)
    return m


def ic_target() -> Image.Image:
    m = new_mask()
    d = ImageDraw.Draw(m)
    cx, cy = 192, 192
    # Broken-quadrant precision concentric reticle (clearly distinct from ic_tip!)
    for start_deg, end_deg in [(16, 74), (106, 164), (196, 254), (286, 344)]:
        draw_thick_arc(d, cx, cy, 114, 26, start_deg, end_deg, fill=WHITE)
    # 4 crisp long tactical crosshair ticks sitting cleanly in the open gaps
    tw = 24
    d.rectangle([cx - tw / 2, 34, cx + tw / 2, 128], fill=WHITE)
    d.rectangle([cx - tw / 2, 256, cx + tw / 2, 350], fill=WHITE)
    d.rectangle([34, cy - tw / 2, 128, cy + tw / 2], fill=WHITE)
    d.rectangle([256, cy - tw / 2, 350, cy + tw / 2], fill=WHITE)
    # Solid center bullseye diamond-dot
    d.ellipse([cx - 32, cy - 32, cx + 32, cy + 32], fill=WHITE)
    return m


# Exact 32 required icon names in order
ICON_SPECS: list[tuple[str, Callable[[], Image.Image]]] = [
    ("trophy", ic_trophy),
    ("ghost", ic_ghost),
    ("lan", ic_lan),
    ("academy", ic_academy),
    ("sandbox", ic_sandbox),
    ("cue", ic_cue),
    ("table", ic_table),
    ("tip", ic_tip),
    ("gear", ic_gear),
    ("book", ic_book),
    ("user", ic_user),
    ("menu", ic_menu),
    ("replay", ic_replay),
    ("cam_top", ic_cam_top),
    ("cam_pro", ic_cam_pro),
    ("eye_crouch", ic_eye_crouch),
    ("play", ic_play),
    ("close", ic_close),
    ("check", ic_check),
    ("lock", ic_lock),
    ("star_fill", ic_star_fill),
    ("star_empty", ic_star_empty),
    ("flame", ic_flame),
    ("bolt", ic_bolt),
    ("volume", ic_volume),
    ("haptic", ic_haptic),
    ("reset", ic_reset),
    ("info", ic_info),
    ("chevron_right", ic_chevron_right),
    ("calendar", ic_calendar),
    ("medal", ic_medal),
    ("target", ic_target),
]


# ---------------------------------------------------------------------------
# 2 Seamless Industrial Street Textures
# ---------------------------------------------------------------------------

def bake_street_halftone() -> Image.Image:
    """128x128 seamless pure-white low-alpha 45° diagonal hatch + subtle halftone dots."""
    size = 128
    # Use 4x supersample for smooth diagonal stripes & dots
    ss = 4
    n = size * ss
    ys, xs = np.mgrid[0:n, 0:n].astype(np.float32)

    # 1) Fine 45° diagonal industrial hatch (period divides 128 cleanly: 16px * ss = 64)
    p_stripe = 16.0 * ss
    d_stripe = np.abs(((xs + ys) % p_stripe) - p_stripe * 0.5)
    stripe_a = np.clip((3.5 - d_stripe) * 0.65, 0.0, 1.0) * 0.095  # max ~24/255

    # 2) Subtle staggered halftone dot matrix (period divides 128 cleanly: 16px * ss = 64)
    p_dot = 16.0 * ss
    gx = (xs % p_dot) - p_dot * 0.5
    gy = (ys % p_dot) - p_dot * 0.5
    r1 = np.hypot(gx, gy)
    gx2 = ((xs + p_dot * 0.5) % p_dot) - p_dot * 0.5
    gy2 = ((ys + p_dot * 0.5) % p_dot) - p_dot * 0.5
    r2 = np.hypot(gx2, gy2)
    r_dot = np.minimum(r1, r2)
    # Soft circular dot radius ~ 1.9px @ 1x = 7.6px @ 4x
    dot_a = np.clip((8.0 - r_dot) * 0.25, 0.0, 1.0) * 0.085  # max ~22/255

    alpha_hi = np.clip(stripe_a + dot_a * (1.0 - stripe_a), 0.0, 1.0)
    # Average down 4x4 cleanly (periodic-safe box downsample)
    alpha_lo = alpha_hi.reshape(size, ss, size, ss).mean(axis=(1, 3))
    alpha_img = Image.fromarray(np.round(alpha_lo * 255.0).astype(np.uint8), mode="L")
    w = Image.new("L", (size, size), 255)
    return Image.merge("RGBA", (w, w, w, alpha_img))


def bake_street_hazard_strip() -> Image.Image:
    """256x32 horizontally seamless pure-white crisp 45° industrial hazard slashes."""
    width, height = 256, 32
    ss = 4
    w_hi, h_hi = width * ss, height * ss
    ys, xs = np.mgrid[0:h_hi, 0:w_hi].astype(np.float32)

    # Period 32px @ 1x divides both 256 (8x) and 32 (1x) seamlessly!
    period = 32.0 * ss
    phase = (xs + ys) % period
    # 50% duty cycle with crisp 1.0px AA edge
    half = period * 0.5
    dist_to_edge = np.minimum(
        np.minimum(phase, np.abs(phase - half)),
        period - phase,
    )
    inside = phase < half
    aa = np.clip(0.5 + np.where(inside, dist_to_edge, -dist_to_edge) * 0.55, 0.0, 1.0)
    alpha_lo = aa.reshape(height, ss, width, ss).mean(axis=(1, 3))
    alpha_img = Image.fromarray(np.round(alpha_lo * 255.0).astype(np.uint8), mode="L")
    w = Image.new("L", (width, height), 255)
    return Image.merge("RGBA", (w, w, w, alpha_img))


# ---------------------------------------------------------------------------
# Visual QA Contact Sheet
# ---------------------------------------------------------------------------

def render_contact_sheet(
    icons: list[tuple[str, Image.Image]],
    halftone: Image.Image,
    hazard: Image.Image,
    out_path: Path,
) -> None:
    out_path.parent.mkdir(parents=True, exist_ok=True)
    cols = 8
    rows = 4
    cell_w = 196
    cell_h = 196
    pad = 28
    header_h = 84
    tex_band_h = 152

    W = pad * 2 + cols * cell_w
    H = header_h + pad + rows * cell_h + tex_band_h + pad

    bg = (11, 13, 18, 255)
    card_bg = (22, 26, 36, 255)
    card_border = (48, 56, 72, 255)
    lime = (217, 255, 63)    # #D9FF3F
    orange = (255, 87, 34)   # #FF5722
    cyan = (28, 232, 255)    # #1CE8FF
    white = (255, 255, 255)

    canvas = Image.new("RGBA", (W, H), bg)
    draw = ImageDraw.Draw(canvas)

    try:
        title_font = ImageFont.truetype(str(FONT_PATH), 30)
        label_font = ImageFont.truetype(str(FONT_PATH), 16)
        small_font = ImageFont.truetype(str(FONT_PATH), 13)
    except Exception:
        title_font = ImageFont.load_default()
        label_font = ImageFont.load_default()
        small_font = ImageFont.load_default()

    # Header bar
    draw.rectangle([0, 0, W, header_h], fill=(16, 19, 27, 255))
    draw.rectangle([0, header_h - 4, W, header_h], fill=lime + (255,))
    draw.text(
        (pad, 24),
        "Scheme B Mobile UI Icons — 32 × (96×96 RGBA) + 2 Seamless Street Textures",
        font=title_font,
        fill=white + (255,),
    )
    draw.text(
        (W - 430, 32),
        "Left: #D9FF3F (96px)  |  Right: White (48px) / Accent (24px)",
        font=small_font,
        fill=(165, 178, 198, 255),
    )

    def tint(icon: Image.Image, rgb: tuple[int, int, int], size: int) -> Image.Image:
        resized = icon.resize((size, size), Image.Resampling.LANCZOS)
        a = resized.split()[3]
        return Image.merge("RGBA", (
            Image.new("L", (size, size), rgb[0]),
            Image.new("L", (size, size), rgb[1]),
            Image.new("L", (size, size), rgb[2]),
            a,
        ))

    for idx, (name, img) in enumerate(icons):
        c = idx % cols
        r = idx // cols
        x = pad + c * cell_w
        y = header_h + pad + r * cell_h

        # Card
        draw.rectangle([x + 6, y + 6, x + cell_w - 6, y + cell_h - 6], fill=card_bg, outline=card_border, width=2)
        # Subtle corner lime tick
        draw.polygon([(x + 6, y + 6), (x + 22, y + 6), (x + 6, y + 22)], fill=lime + (255,))

        # Main 96px icon tinted electric lime (#D9FF3F)
        canvas.alpha_composite(tint(img, lime, 96), (x + 18, y + 34))
        # Secondary 48px white preview (checks medium readability)
        canvas.alpha_composite(tint(img, white, 48), (x + 128, y + 38))
        # Micro 24px preview tinted cyan/orange (checks tiny mobile icon legibility)
        accent = orange if idx % 2 == 0 else cyan
        canvas.alpha_composite(tint(img, accent, 24), (x + 140, y + 100))

        # Index & exact filename label
        draw.text((x + 18, y + cell_h - 36), f"{idx + 1:02d}  ic_{name}", font=label_font, fill=(224, 232, 245, 255))

    # Bottom band: Seamless texture tiling verification
    ty = header_h + pad + rows * cell_h + 12
    draw.rectangle([pad + 6, ty, W - pad - 6, ty + tex_band_h - 18], fill=card_bg, outline=card_border, width=2)

    # Halftone 3x1 seamless tile preview (left half)
    hx, hy = pad + 26, ty + 34
    ht_panel = Image.new("RGBA", (640, 84), (16, 20, 28, 255))
    ht_lime = tint(halftone, lime, 128)
    for tx in range(0, 640, 128):
        ht_panel.alpha_composite(ht_lime, (tx, 0))
    canvas.alpha_composite(ht_panel, (hx, hy))
    draw.rectangle([hx, hy, hx + 640, hy + 84], outline=(70, 82, 102, 255), width=1)
    draw.text((hx, ty + 10), "street_halftone.png  (128×128 seamless, 5× tiled, tinted #D9FF3F)", font=small_font, fill=lime + (255,))

    # Hazard strip seamless tile preview (right half)
    zx, zy = pad + 706, ty + 48
    hz_panel = Image.new("RGBA", (820, 32), (18, 20, 26, 255))
    hz_lime = tint(hazard, lime, 256)
    hz_lime = Image.merge("RGBA", (
        Image.new("L", (256, 32), lime[0]),
        Image.new("L", (256, 32), lime[1]),
        Image.new("L", (256, 32), lime[2]),
        hazard.split()[3],
    ))
    hz_orange = Image.merge("RGBA", (
        Image.new("L", (256, 32), orange[0]),
        Image.new("L", (256, 32), orange[1]),
        Image.new("L", (256, 32), orange[2]),
        hazard.split()[3],
    ))
    for tx in range(0, 820, 256):
        hz_panel.alpha_composite(hz_lime, (tx, 0))
    canvas.alpha_composite(hz_panel, (zx, zy))
    hz_panel2 = Image.new("RGBA", (820, 24), (18, 20, 26, 255))
    for tx in range(0, 820, 256):
        hz_panel2.alpha_composite(hz_orange.crop((0, 0, 256, 24)), (tx, 0))
    canvas.alpha_composite(hz_panel2, (zx, zy + 40))
    draw.text((zx, ty + 10), "street_hazard_strip.png  (256×32 seamless, tiled, tinted #D9FF3F / #FF5722)", font=small_font, fill=orange + (255,))

    canvas.save(out_path, "PNG")


def main() -> None:
    ICONS_DIR.mkdir(parents=True, exist_ok=True)
    UI_TEX_DIR.mkdir(parents=True, exist_ok=True)

    baked_icons: list[tuple[str, Image.Image]] = []
    for name, fn in ICON_SPECS:
        mask = fn()
        # Sanity assert: pure alpha single-channel 384x384 before downsample
        assert mask.mode == "L" and mask.size == (S, S), f"Bad mask for {name}"
        rgba = mask_to_white_rgba(mask, OUT)
        out_file = ICONS_DIR / f"ic_{name}.png"
        rgba.save(out_file, "PNG", optimize=True)
        baked_icons.append((name, rgba))

    halftone = bake_street_halftone()
    halftone.save(UI_TEX_DIR / "street_halftone.png", "PNG", optimize=True)

    hazard = bake_street_hazard_strip()
    hazard.save(UI_TEX_DIR / "street_hazard_strip.png", "PNG", optimize=True)

    render_contact_sheet(baked_icons, halftone, hazard, CONTACT_SHEET_PATH)
    print(f"Generated {len(baked_icons)} icons -> {ICONS_DIR}")
    print(f"Generated 2 seamless textures -> {UI_TEX_DIR}")
    print(f"Contact sheet -> {CONTACT_SHEET_PATH}")


if __name__ == "__main__":
    main()
