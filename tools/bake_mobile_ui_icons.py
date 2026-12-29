#!/usr/bin/env python3
# /// script
# requires-python = ">=3.9"
# dependencies = [
#   "pillow",
#   "numpy",
# ]
# ///
"""
Scheme B (Neon Street · Street-Tech / ZZZ × Streetball Art) mobile UI asset baker.

Generates:
  - 32 pure-white RGBA 96x96 icons (4x supersampled from 384x384 LANCZOS):
      godot/assets/textures/ui/icons/ic_<name>.png
  - 2 seamless tiling pure-white RGBA street-tech textures:
      godot/assets/textures/ui/street_halftone.png      (128x128)
      godot/assets/textures/ui/street_hazard_strip.png  (256x32)
  - Visual QA contact sheet:
      /tmp/ui_audit_2026/icons_contact_sheet_neon.png

Run via:
    uv run tools/bake_mobile_ui_icons.py
"""

from __future__ import annotations

import argparse
import math
from pathlib import Path
from typing import Callable, Dict, List, Sequence, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFont

# ---------------------------------------------------------------------------
# Constants & Style Tokens (384x384 4x supersampling -> 96x96 RGBA)
# ---------------------------------------------------------------------------
SUPERSAMPLE_SIZE = 384
TARGET_SIZE = 96
CENTER = 192.0
SW = 26.0  # Primary stroke width on 384 canvas (~6.5px at 96px)

ICON_NAMES: Tuple[str, ...] = (
    "trophy",
    "ghost",
    "lan",
    "academy",
    "sandbox",
    "cue",
    "table",
    "tip",
    "gear",
    "book",
    "user",
    "menu",
    "replay",
    "cam_top",
    "cam_pro",
    "eye_crouch",
    "play",
    "close",
    "check",
    "lock",
    "star_fill",
    "star_empty",
    "flame",
    "bolt",
    "volume",
    "haptic",
    "reset",
    "info",
    "chevron_right",
    "calendar",
    "medal",
    "target",
)

Point = Tuple[float, float]


# ---------------------------------------------------------------------------
# Vector / Geometry Primitives on 384x384 Grayscale Alpha Mask
# ---------------------------------------------------------------------------
def new_canvas() -> Tuple[Image.Image, ImageDraw.ImageDraw]:
    img = Image.new("L", (SUPERSAMPLE_SIZE, SUPERSAMPLE_SIZE), 0)
    return img, ImageDraw.Draw(img)


def mask_to_pure_white_rgba(mask_hi: Image.Image, target_wh: Tuple[int, int]) -> Image.Image:
    alpha = mask_hi.resize(target_wh, Image.Resampling.LANCZOS)
    white = Image.new("L", target_wh, 255)
    return Image.merge("RGBA", (white, white, white, alpha))


def rot_pt(pt: Point, cx: float, cy: float, deg: float) -> Point:
    rad = math.radians(deg)
    ca, sa = math.cos(rad), math.sin(rad)
    dx, dy = pt[0] - cx, pt[1] - cy
    return (cx + dx * ca - dy * sa, cy + dx * sa + dy * ca)


def rot_pts(pts: Sequence[Point], cx: float, cy: float, deg: float) -> List[Point]:
    return [rot_pt(p, cx, cy, deg) for p in pts]


def chamfer_rect_pts(
    x0: float,
    y0: float,
    x1: float,
    y1: float,
    c: float | Tuple[float, float, float, float] = 18.0,
) -> List[Point]:
    if isinstance(c, (int, float)):
        ctl = ctr = cbr = cbl = float(c)
    else:
        ctl, ctr, cbr, cbl = [float(v) for v in c]
    pts: List[Point] = []
    # Top-left
    if ctl > 0:
        pts.extend([(x0, y0 + ctl), (x0 + ctl, y0)])
    else:
        pts.append((x0, y0))
    # Top-right
    if ctr > 0:
        pts.extend([(x1 - ctr, y0), (x1, y0 + ctr)])
    else:
        pts.append((x1, y0))
    # Bottom-right
    if cbr > 0:
        pts.extend([(x1, y1 - cbr), (x1 - cbr, y1)])
    else:
        pts.append((x1, y1))
    # Bottom-left
    if cbl > 0:
        pts.extend([(x0 + cbl, y1), (x0, y1 - cbl)])
    else:
        pts.append((x0, y1))
    return pts


def chamfer_poly(pts: Sequence[Point], chamfer: float) -> List[Point]:
    """Cut every vertex of a closed polygon by `chamfer` px along adjacent edges."""
    n = len(pts)
    out: List[Point] = []
    for i in range(n):
        p_prev = pts[(i - 1) % n]
        p_curr = pts[i]
        p_next = pts[(i + 1) % n]
        v1x, v1y = p_prev[0] - p_curr[0], p_prev[1] - p_curr[1]
        v2x, v2y = p_next[0] - p_curr[0], p_next[1] - p_curr[1]
        l1 = math.hypot(v1x, v1y)
        l2 = math.hypot(v2x, v2y)
        if l1 < 1e-4 or l2 < 1e-4:
            out.append(p_curr)
            continue
        d1 = min(chamfer, l1 * 0.45)
        d2 = min(chamfer, l2 * 0.45)
        out.append((p_curr[0] + v1x / l1 * d1, p_curr[1] + v1y / l1 * d1))
        out.append((p_curr[0] + v2x / l2 * d2, p_curr[1] + v2y / l2 * d2))
    return out


def draw_poly(draw: ImageDraw.ImageDraw, pts: Sequence[Point], fill: int = 255) -> None:
    draw.polygon([(round(x, 2), round(y, 2)) for x, y in pts], fill=fill)


def draw_circle(
    draw: ImageDraw.ImageDraw,
    cx: float,
    cy: float,
    r: float,
    fill: int = 255,
    steps: int = 72,
) -> None:
    pts = [
        (cx + r * math.cos(2.0 * math.pi * i / steps), cy + r * math.sin(2.0 * math.pi * i / steps))
        for i in range(steps)
    ]
    draw_poly(draw, pts, fill=fill)


def draw_ring(
    draw: ImageDraw.ImageDraw,
    cx: float,
    cy: float,
    r_out: float,
    r_in: float,
    fill: int = 255,
    steps: int = 96,
) -> None:
    draw_circle(draw, cx, cy, r_out, fill=fill, steps=steps)
    if r_in > 0:
        draw_circle(draw, cx, cy, r_in, fill=0, steps=steps)


def draw_arc_band(
    draw: ImageDraw.ImageDraw,
    cx: float,
    cy: float,
    r_out: float,
    r_in: float,
    deg_start: float,
    deg_end: float,
    fill: int = 255,
    steps: int = 72,
) -> None:
    """Analytical annular arc polygon (angles in degrees, 0=right, 90=down)."""
    outer: List[Point] = []
    inner: List[Point] = []
    for i in range(steps + 1):
        t = i / steps
        ang = math.radians(deg_start + (deg_end - deg_start) * t)
        ca, sa = math.cos(ang), math.sin(ang)
        outer.append((cx + r_out * ca, cy + r_out * sa))
        inner.append((cx + r_in * ca, cy + r_in * sa))
    draw_poly(draw, outer + list(reversed(inner)), fill=fill)


def draw_seg(
    draw: ImageDraw.ImageDraw,
    p0: Point,
    p1: Point,
    width: float,
    fill: int = 255,
    cap: str = "butt",
) -> None:
    """Draw an exact analytical stroked line segment."""
    dx, dy = p1[0] - p0[0], p1[1] - p0[1]
    length = math.hypot(dx, dy)
    if length < 1e-5:
        if cap == "round":
            draw_circle(draw, p0[0], p0[1], width * 0.5, fill=fill)
        return
    ux, uy = dx / length, dy / length
    nx, ny = -uy * (width * 0.5), ux * (width * 0.5)
    ext = width * 0.5 if cap == "square" else 0.0
    a = (p0[0] - ux * ext, p0[1] - uy * ext)
    b = (p1[0] + ux * ext, p1[1] + uy * ext)
    if cap == "chamfer":
        c = width * 0.30
        pts = [
            (p0[0] + ux * c + nx, p0[1] + uy * c + ny),
            (p1[0] - ux * c + nx, p1[1] - uy * c + ny),
            (p1[0] + nx * 0.55, p1[1] + ny * 0.55),
            (p1[0] - nx * 0.55, p1[1] - ny * 0.55),
            (p1[0] - ux * c - nx, p1[1] - uy * c - ny),
            (p0[0] + ux * c - nx, p0[1] + uy * c - ny),
            (p0[0] - nx * 0.55, p0[1] - ny * 0.55),
            (p0[0] + nx * 0.55, p0[1] + ny * 0.55),
        ]
        draw_poly(draw, pts, fill=fill)
        return
    pts = [
        (a[0] + nx, a[1] + ny),
        (b[0] + nx, b[1] + ny),
        (b[0] - nx, b[1] - ny),
        (a[0] - nx, a[1] - ny),
    ]
    draw_poly(draw, pts, fill=fill)
    if cap == "round":
        draw_circle(draw, p0[0], p0[1], width * 0.5, fill=fill, steps=36)
        draw_circle(draw, p1[0], p1[1], width * 0.5, fill=fill, steps=36)


def draw_polyline(
    draw: ImageDraw.ImageDraw,
    pts: Sequence[Point],
    width: float,
    closed: bool = False,
    join: str = "miter",
    miter_limit: float = 2.4,
    cap: str = "butt",
    fill: int = 255,
) -> None:
    """Clean analytical polyline with exact miter/bevel joins."""
    n = len(pts)
    if n < 2:
        return
    segs = n if closed else n - 1
    for i in range(segs):
        draw_seg(draw, pts[i], pts[(i + 1) % n], width, fill=fill, cap="butt")

    # Join vertices
    hw = width * 0.5
    v_indices = range(n) if closed else range(1, n - 1)
    for i in v_indices:
        p_prev = pts[(i - 1) % n]
        p_curr = pts[i]
        p_next = pts[(i + 1) % n]
        d1x, d1y = p_curr[0] - p_prev[0], p_curr[1] - p_prev[1]
        d2x, d2y = p_next[0] - p_curr[0], p_next[1] - p_curr[1]
        l1, l2 = math.hypot(d1x, d1y), math.hypot(d2x, d2y)
        if l1 < 1e-4 or l2 < 1e-4:
            continue
        u1x, u1y = d1x / l1, d1y / l1
        u2x, u2y = d2x / l2, d2y / l2
        # Cross product tells which side is the outer turn
        cross = u1x * u2y - u1y * u2x
        if abs(cross) < 1e-4:
            continue
        sign = 1.0 if cross > 0 else -1.0
        n1x, n1y = -u1y * sign * hw, u1x * sign * hw
        n2x, n2y = -u2y * sign * hw, u2x * sign * hw
        # Actually outer normals point opposite to the turn side
        n1x, n1y = -n1x, -n1y
        n2x, n2y = -n2x, -n2y
        o1 = (p_curr[0] + n1x, p_curr[1] + n1y)
        o2 = (p_curr[0] + n2x, p_curr[1] + n2y)
        if join == "round":
            draw_circle(draw, p_curr[0], p_curr[1], hw, fill=fill, steps=32)
        elif join == "bevel":
            draw_poly(draw, [p_curr, o1, o2], fill=fill)
        else:
            # Intersect o1 + t*u1 = o2 + s*u2
            denom = u1x * u2y - u1y * u2x
            if abs(denom) > 1e-5:
                t = ((o2[0] - o1[0]) * u2y - (o2[1] - o1[1]) * u2x) / denom
                miter_pt = (o1[0] + t * u1x, o1[1] + t * u1y)
                dist = math.hypot(miter_pt[0] - p_curr[0], miter_pt[1] - p_curr[1])
                if dist <= hw * miter_limit:
                    draw_poly(draw, [p_curr, o1, miter_pt, o2], fill=fill)
                else:
                    draw_poly(draw, [p_curr, o1, o2], fill=fill)
            else:
                draw_poly(draw, [p_curr, o1, o2], fill=fill)

    if not closed and cap == "round":
        draw_circle(draw, pts[0][0], pts[0][1], hw, fill=fill, steps=32)
        draw_circle(draw, pts[-1][0], pts[-1][1], hw, fill=fill, steps=32)


def draw_chamfer_frame(
    draw: ImageDraw.ImageDraw,
    x0: float,
    y0: float,
    x1: float,
    y1: float,
    c: float,
    stroke: float = SW,
    fill: int = 255,
) -> None:
    draw_poly(draw, chamfer_rect_pts(x0, y0, x1, y1, c), fill=fill)
    c_in = max(0.0, c - stroke * 0.42)
    draw_poly(
        draw,
        chamfer_rect_pts(x0 + stroke, y0 + stroke, x1 - stroke, y1 - stroke, c_in),
        fill=0,
    )


def star_pts(
    cx: float,
    cy: float,
    r_out: float,
    r_in: float,
    n: int = 5,
    rot_deg: float = -90.0,
) -> List[Point]:
    pts: List[Point] = []
    for i in range(n * 2):
        r = r_out if i % 2 == 0 else r_in
        ang = math.radians(rot_deg + i * 180.0 / n)
        pts.append((cx + r * math.cos(ang), cy + r * math.sin(ang)))
    return pts


def regular_poly_pts(
    cx: float,
    cy: float,
    r: float,
    n: int,
    rot_deg: float = 0.0,
) -> List[Point]:
    return [
        (
            cx + r * math.cos(math.radians(rot_deg + i * 360.0 / n)),
            cy + r * math.sin(math.radians(rot_deg + i * 360.0 / n)),
        )
        for i in range(n)
    ]


# ---------------------------------------------------------------------------
# 32 Bespoke Street-Tech Icon Drawers (safe zone 48..336 on 384x384 canvas)
# ---------------------------------------------------------------------------
def icon_trophy(draw: ImageDraw.ImageDraw) -> None:
    # Angular handles (drawn behind / merged cleanly)
    draw_polyline(
        draw,
        [(114, 92), (56, 92), (56, 152), (82, 186), (126, 186)],
        width=22,
        join="miter",
    )
    draw_polyline(
        draw,
        [(270, 92), (328, 92), (328, 152), (302, 186), (258, 186)],
        width=22,
        join="miter",
    )
    # Main chamfered chalice cup
    cup = [
        (106, 62),
        (278, 62),
        (268, 178),
        (228, 224),
        (156, 224),
        (116, 178),
    ]
    draw_poly(draw, cup, fill=255)
    # Recessed tactical chevron/diamond accent on cup chest
    draw_poly(draw, [(192, 102), (222, 134), (192, 166), (162, 134)], fill=0)
    draw_poly(draw, [(192, 120), (206, 134), (192, 148), (178, 134)], fill=255)
    # Stem
    draw_poly(draw, [(172, 220), (212, 220), (220, 276), (164, 276)], fill=255)
    # Two-tier chamfered pedestal base
    draw_poly(draw, chamfer_rect_pts(134, 270, 250, 298, (10, 10, 0, 0)), fill=255)
    draw_poly(draw, chamfer_rect_pts(104, 298, 280, 330, (12, 12, 0, 0)), fill=255)
    # Crisp negative-space seam between cup and stem collar
    draw_poly(draw, [(154, 232), (230, 232), (230, 242), (154, 242)], fill=0)
    # Reconnect slim center core through collar
    draw_poly(draw, [(176, 222), (208, 222), (208, 246), (176, 246)], fill=255)


def icon_ghost(draw: ImageDraw.ImageDraw) -> None:
    # Faceted street-art ghost dome + sharp 3-tooth jagged hem
    dome_pts: List[Point] = []
    cx, cy = 192.0, 164.0
    rx, ry = 104.0, 106.0
    for i in range(49):
        ang = math.radians(180.0 + 180.0 * i / 48.0)
        dome_pts.append((cx + rx * math.cos(ang), cy + ry * math.sin(ang)))
    # Sharp bottom sawtooth skirt (3 bold peaks, 2 deep notches)
    skirt = [
        (296, 164),
        (296, 326),
        (256, 286),
        (224, 326),
        (192, 288),
        (160, 326),
        (128, 286),
        (88, 326),
        (88, 164),
    ]
    draw_poly(draw, dome_pts + skirt, fill=255)
    # Street-tech brow bevel cutout + fierce angled arcade visor eyes
    left_eye = [(126, 148), (174, 164), (168, 200), (124, 188)]
    right_eye = [(258, 148), (210, 164), (216, 200), (260, 188)]
    draw_poly(draw, left_eye, fill=0)
    draw_poly(draw, right_eye, fill=0)
    # Subtle mischievous grin chevron cutout
    draw_polyline(
        draw,
        [(160, 232), (192, 248), (224, 232)],
        width=16,
        join="miter",
        fill=0,
    )


def icon_lan(draw: ImageDraw.ImageDraw) -> None:
    # Street-tech broadcast / LAN link: chamfered diamond hub + 3 crisp beveled arcs (strictly inside 48..336)
    cx, cy = 192.0, 286.0
    # Diamond core node at bottom
    draw_poly(
        draw,
        [(cx, cy - 32), (cx + 32, cy), (cx, cy + 32), (cx - 32, cy)],
        fill=255,
    )
    # 3 concentric thick signal arcs radiating upward
    for r_mid, spread in ((82.0, 42.0), (134.0, 44.0), (186.0, 45.0)):
        draw_arc_band(
            draw,
            cx,
            cy,
            r_mid + SW * 0.5,
            r_mid - SW * 0.5,
            -90.0 - spread,
            -90.0 + spread,
            fill=255,
            steps=64,
        )
    # Small side link nodes flanking the base for LAN peer clarity
    draw_poly(draw, chamfer_rect_pts(64, 272, 114, 300, 8), fill=255)
    draw_poly(draw, chamfer_rect_pts(270, 272, 320, 300, 8), fill=255)
    draw_seg(draw, (114, 286), (146, 286), 16, fill=255)
    draw_seg(draw, (238, 286), (270, 286), 16, fill=255)


def icon_academy(draw: ImageDraw.ImageDraw) -> None:
    # Sharp mortarboard cap top diamond
    top_board = [(192, 68), (336, 144), (192, 220), (48, 144)]
    draw_poly(draw, top_board, fill=255)
    # Clean negative-space separator below front V of board
    draw_polyline(
        draw,
        [(84, 174), (192, 232), (300, 174)],
        width=18,
        join="miter",
        fill=0,
    )
    # Cap skull base underneath
    base = [
        (108, 198),
        (192, 242),
        (276, 198),
        (276, 276),
        (192, 316),
        (108, 276),
    ]
    draw_poly(draw, base, fill=255)
    # Tassel cord & chamfered weight on right side
    draw_seg(draw, (314, 156), (314, 250), 18, fill=255)
    draw_poly(draw, [(314, 246), (334, 272), (314, 304), (294, 272)], fill=255)


def icon_sandbox(draw: ImageDraw.ImageDraw) -> None:
    # Billiards triangle rack with 3 bold balls inside
    tri = [(192, 54), (334, 310), (50, 310)]
    outer = chamfer_poly(tri, 22.0)
    draw_poly(draw, outer, fill=255)
    # Inner triangle cutout (inset cleanly by ~25px)
    tri_in = [(192, 104), (290, 282), (94, 282)]
    draw_poly(draw, chamfer_poly(tri_in, 10.0), fill=0)
    # 3 bold billiard balls racked inside (1 top + 2 bottom)
    draw_circle(draw, 192, 174, 29, fill=255)
    draw_circle(draw, 152, 240, 29, fill=255)
    draw_circle(draw, 232, 240, 29, fill=255)
    # Iconic "8" spot dot on top ball
    draw_circle(draw, 192, 174, 10, fill=0)


def icon_cue(draw: ImageDraw.ImageDraw) -> None:
    # Diagonal 45-deg tapered billiards cue from bottom-left to top-right (bold mobile mass)
    def rpoly(pts: Sequence[Point], fill: int = 255) -> None:
        draw_poly(draw, rot_pts(pts, 192.0, 192.0, -45.0), fill=fill)

    # Butt bumper (leftmost)
    rpoly(chamfer_rect_pts(18, 168, 44, 216, (7, 0, 0, 7)), fill=255)
    # Main cue body tapering cleanly from butt (half-w=24) to shaft end (half-w=12.5)
    rpoly([(52, 168), (294, 179.5), (294, 204.5), (52, 216)], fill=255)
    # Tactical grip wrap diagonal cutouts near butt
    for gx in (92, 122):
        rpoly([(gx, 165), (gx + 12, 165), (gx + 2, 219), (gx - 10, 219)], fill=0)
    # Ferrule collar (separated by clean 12px seam)
    rpoly([(306, 179.5), (336, 181), (336, 203), (306, 204.5)], fill=255)
    # Domed leather tip at far right
    rpoly([(345, 181.5), (360, 184.5), (366, 192), (360, 199.5), (345, 202.5)], fill=255)


def icon_table(draw: ImageDraw.ImageDraw) -> None:
    # Top-down Chinese 8-Ball table with unbroken outer cabinet rail & 6 inner pocket jaws
    x0, y0, x1, y1 = 48.0, 92.0, 336.0, 292.0
    rail = 32.0
    # Unbroken chamfered outer rail cabinet
    draw_poly(draw, chamfer_rect_pts(x0, y0, x1, y1, 22), fill=255)
    # Playing bed cutout
    ix0, iy0, ix1, iy1 = x0 + rail, y0 + rail, x1 - rail, y1 - rail
    draw_poly(draw, chamfer_rect_pts(ix0, iy0, ix1, iy1, 8), fill=0)
    # 6 pocket cutouts biting cleanly into the INNER cushion edge (outer rail stays 100% solid)
    pockets = [
        (ix0 + 2, iy0 + 2, 21),
        (ix1 - 2, iy0 + 2, 21),
        (ix0 + 2, iy1 - 2, 21),
        (ix1 - 2, iy1 - 2, 21),
        (192.0, iy0 - 4, 19),
        (192.0, iy1 + 4, 19),
    ]
    for px, py, pr in pockets:
        draw_circle(draw, px, py, pr, fill=0)
    # Baulk line & cue ball + object ball inside playing bed
    draw_seg(draw, (134, iy0 + 10), (134, iy1 - 10), 12, fill=255)
    draw_circle(draw, 134, 192, 18, fill=255)
    draw_circle(draw, 248, 192, 21, fill=255)
    draw_circle(draw, 248, 192, 7, fill=0)


def icon_tip(draw: ImageDraw.ImageDraw) -> None:
    # Zoomed-in 45-deg macro cue tip (thick shaft + ferrule + domed leather tip + impact arc)
    def rpoly(pts: Sequence[Point], fill: int = 255) -> None:
        draw_poly(draw, rot_pts(pts, 192.0, 192.0, -45.0), fill=fill)

    # Thick zoomed-in lower shaft section (bottom-left in rotated view)
    rpoly(chamfer_rect_pts(44, 144, 140, 240, (12, 0, 0, 12)), fill=255)
    # Crisp ferrule collar (separated by 16px negative-space seam)
    rpoly([(156, 148), (218, 151), (218, 233), (156, 236)], fill=255)
    # Subtle ferrule tech band detail cutout
    rpoly(chamfer_rect_pts(178, 174, 196, 210, 4), fill=0)
    # Prominent domed leather tip (separated by 14px seam)
    dome: List[Point] = [(232, 152), (254, 152)]
    for i in range(33):
        ang = math.radians(-90.0 + 180.0 * i / 32.0)
        dome.append((254.0 + 44.0 * math.cos(ang), 192.0 + 40.0 * math.sin(ang)))
    dome.append((232, 232))
    rpoly(dome, fill=255)
    # Crisp curved cue-ball / chalk contact arc right in front of the leather tip dome
    arc_pts_out: List[Point] = []
    arc_pts_in: List[Point] = []
    for i in range(33):
        ang = math.radians(130.0 + 100.0 * i / 32.0)  # arc curving around the tip
        arc_pts_out.append((382.0 + 70.0 * math.cos(ang), 192.0 + 70.0 * math.sin(ang)))
        arc_pts_in.append((382.0 + 46.0 * math.cos(ang), 192.0 + 46.0 * math.sin(ang)))
    rpoly(arc_pts_out + list(reversed(arc_pts_in)), fill=255)


def icon_gear(draw: ImageDraw.ImageDraw) -> None:
    # Machined 8-tooth street-tech gear with bold clean circular bore
    cx, cy = 192.0, 192.0
    r_tip = 142.0
    r_root = 104.0
    n_teeth = 8
    pts: List[Point] = []
    step = 360.0 / n_teeth
    for i in range(n_teeth):
        base = i * step
        for ang_off, r in (
            (-17.0, r_root),
            (-11.0, r_tip),
            (11.0, r_tip),
            (17.0, r_root),
        ):
            ang = math.radians(base + ang_off)
            pts.append((cx + r * math.cos(ang), cy + r * math.sin(ang)))
    draw_poly(draw, pts, fill=255)
    # Clean bold circular bore cutout
    draw_circle(draw, cx, cy, 52.0, fill=0)


def icon_book(draw: ImageDraw.ImageDraw) -> None:
    # Open tactical handbook / glossary with angled spine & clean page lines
    left_page = [
        (54, 88),
        (158, 88),
        (184, 114),
        (184, 304),
        (156, 282),
        (54, 282),
    ]
    right_page = [
        (330, 88),
        (226, 88),
        (200, 114),
        (200, 304),
        (228, 282),
        (330, 282),
    ]
    draw_poly(draw, chamfer_poly(left_page, 8.0), fill=255)
    draw_poly(draw, chamfer_poly(right_page, 8.0), fill=255)
    # Spine base cradle underneath
    draw_polyline(
        draw,
        [(54, 308), (160, 308), (192, 326), (224, 308), (330, 308)],
        width=18,
        join="miter",
        fill=255,
    )
    # Crisp text-bar cutouts on both pages
    for ly in (136, 178, 220):
        draw_poly(draw, [(80, ly), (154, ly), (154, ly + 18), (80, ly + 18)], fill=0)
    for ry, rx1 in ((136, 304), (178, 304), (220, 274)):
        draw_poly(draw, [(230, ry), (rx1, ry), (rx1, ry + 18), (230, ry + 18)], fill=0)


def icon_user(draw: ImageDraw.ImageDraw) -> None:
    # Street-tech profile avatar: chamfered head + armored jacket shoulders
    draw_poly(draw, chamfer_rect_pts(136, 62, 248, 174, 34), fill=255)
    # Subtle visor detail cut? Keep silhouette ultra clean! Just crisp collar V on shoulders.
    shoulders = [
        (68, 326),
        (68, 248),
        (114, 204),
        (158, 204),
        (192, 238),
        (226, 204),
        (270, 204),
        (316, 248),
        (316, 326),
    ]
    draw_poly(draw, shoulders, fill=255)
    # Clean bottom chamfer accents
    draw_poly(draw, [(68, 326), (68, 306), (88, 326)], fill=0)
    draw_poly(draw, [(316, 326), (316, 306), (296, 326)], fill=0)


def icon_menu(draw: ImageDraw.ImageDraw) -> None:
    # Three bold street-tech bars with dynamic slanted right cut on middle bar
    h = 30.0
    # Top bar
    draw_poly(draw, [(58, 92), (326, 92), (312, 92 + h), (58, 92 + h)], fill=255)
    # Middle bar (slightly shorter with sharp tech slant)
    draw_poly(draw, [(58, 177), (274, 177), (260, 177 + h), (58, 177 + h)], fill=255)
    # Small accent square on right of middle bar
    draw_poly(draw, [(296, 177), (326, 177), (326, 177 + h), (282, 177 + h)], fill=255)
    # Bottom bar
    draw_poly(draw, [(58, 262), (326, 262), (312, 262 + h), (58, 262 + h)], fill=255)


def icon_replay(draw: ImageDraw.ImageDraw) -> None:
    # Bold counter-clockwise replay ring + center play triangle (distinct from reset)
    cx, cy = 192.0, 196.0
    r_mid = 114.0
    # Arc starts cleanly inside arrowhead base (-108 deg) and sweeps clockwise to +168 deg
    draw_arc_band(draw, cx, cy, r_mid + 13, r_mid - 13, -108.0, 168.0, fill=255, steps=84)
    # Sharp arrowhead pointing counter-clockwise at top-left
    ang_tip = math.radians(-148.0)
    tip = (cx + r_mid * math.cos(ang_tip), cy + r_mid * math.sin(ang_tip))
    ang_b = math.radians(-106.0)
    b_out = (cx + (r_mid + 36) * math.cos(ang_b), cy + (r_mid + 36) * math.sin(ang_b))
    b_in = (cx + (r_mid - 36) * math.cos(ang_b), cy + (r_mid - 36) * math.sin(ang_b))
    draw_poly(draw, [tip, b_out, b_in], fill=255)
    # Solid play triangle centered inside the ring
    play_tri = [(164, 150), (242, 196), (164, 242)]
    draw_poly(draw, chamfer_poly(play_tri, 7.0), fill=255)


def icon_cam_top(draw: ImageDraw.ImageDraw) -> None:
    # 4 corner viewfinder brackets framing an unbroken top-down miniature billiards table
    sw = 24.0
    arm = 64.0
    x0, y0, x1, y1 = 54.0, 58.0, 330.0, 326.0
    draw_polyline(draw, [(x0, y0 + arm), (x0, y0), (x0 + arm, y0)], sw, join="miter")
    draw_polyline(draw, [(x1 - arm, y0), (x1, y0), (x1, y0 + arm)], sw, join="miter")
    draw_polyline(draw, [(x1, y1 - arm), (x1, y1), (x1 - arm, y1)], sw, join="miter")
    draw_polyline(draw, [(x0 + arm, y1), (x0, y1), (x0, y1 - arm)], sw, join="miter")
    # Unbroken inner top-down pool table frame with subtle inner corner pocket notches
    draw_chamfer_frame(draw, 104, 124, 280, 260, 14, stroke=22, fill=255)
    for px, py in ((128, 148), (256, 148), (128, 236), (256, 236)):
        draw_circle(draw, px, py, 10, fill=0)
    draw_circle(draw, 192, 192, 20, fill=255)


def icon_cam_pro(draw: ImageDraw.ImageDraw) -> None:
    # Street-tech broadcast / pro camera body + lens hood + top viewfinder
    # Top handle/viewfinder block
    draw_poly(draw, chamfer_rect_pts(84, 78, 190, 122, (12, 12, 0, 0)), fill=255)
    # Main chamfered camera body
    draw_poly(draw, chamfer_rect_pts(54, 114, 244, 286, 22), fill=255)
    # Lens hood trapezoid on the right (separated by a crisp 14px gap)
    lens = [(258, 152), (332, 116), (332, 284), (258, 248)]
    draw_poly(draw, chamfer_poly(lens, 8.0), fill=255)
    # Cutout lens aperture / status ring on camera body
    draw_circle(draw, 148, 200, 44, fill=0)
    draw_circle(draw, 148, 200, 22, fill=255)
    # Tiny REC indicator square cutout top-right of body
    draw_poly(draw, [(204, 138), (222, 138), (222, 156), (204, 156)], fill=0)


def icon_eye_crouch(draw: ImageDraw.ImageDraw) -> None:
    # Sharp geometric faceted eye with precision aim reticle inside
    # Build smooth pointed almond eye using quadratic curves (approximated cleanly)
    top_curve: List[Point] = []
    bot_curve: List[Point] = []
    steps = 40
    for i in range(steps + 1):
        t = i / steps
        x = 50.0 + (334.0 - 50.0) * t
        # Arch height peaking at t=0.5
        arch = math.sin(math.pi * t) ** 0.85 * 96.0
        top_curve.append((x, 192.0 - arch))
        bot_curve.append((x, 192.0 + arch))
    draw_poly(draw, top_curve + list(reversed(bot_curve)), fill=255)

    # Inner hollow almond cutout
    top_in: List[Point] = []
    bot_in: List[Point] = []
    for i in range(steps + 1):
        t = i / steps
        x = 84.0 + (300.0 - 84.0) * t
        arch = math.sin(math.pi * t) ** 0.88 * 68.0
        top_in.append((x, 192.0 - arch))
        bot_in.append((x, 192.0 + arch))
    draw_poly(draw, top_in + list(reversed(bot_in)), fill=0)

    # Center iris ring + crisp pupil dot with generous contrast gap
    draw_ring(draw, 192.0, 192.0, 52.0, 30.0, fill=255)
    draw_circle(draw, 192.0, 192.0, 17.0, fill=255)
    # Subtle horizontal aim-line ticks extending inside the eye
    draw_seg(draw, (108, 192), (144, 192), 14, fill=255)
    draw_seg(draw, (240, 192), (276, 192), 14, fill=255)


def icon_play(draw: ImageDraw.ImageDraw) -> None:
    # Bold right-pointing chamfered play triangle (optically centered)
    tri = [(96, 66), (318, 192), (96, 318)]
    draw_poly(draw, chamfer_poly(tri, 18.0), fill=255)


def icon_close(draw: ImageDraw.ImageDraw) -> None:
    # Bold crisp X with 45-deg chamfered tips
    draw_seg(draw, (78, 78), (306, 306), 32, fill=255, cap="chamfer")
    draw_seg(draw, (306, 78), (78, 306), 32, fill=255, cap="chamfer")


def icon_check(draw: ImageDraw.ImageDraw) -> None:
    # Bold angular street-tech checkmark
    draw_polyline(
        draw,
        [(68, 196), (154, 282), (318, 102)],
        width=32,
        join="miter",
        cap="butt",
        fill=255,
    )


def icon_lock(draw: ImageDraw.ImageDraw) -> None:
    # Sturdy chamfered shackle
    shackle = [
        (124, 178),
        (124, 104),
        (158, 70),
        (226, 70),
        (260, 104),
        (260, 178),
    ]
    draw_polyline(draw, shackle, width=28, join="miter", fill=255)
    # Chamfered padlock body
    draw_poly(draw, chamfer_rect_pts(82, 168, 302, 326, 22), fill=255)
    # Crisp keyhole cutout
    draw_circle(draw, 192, 228, 22, fill=0)
    draw_poly(draw, [(180, 238), (204, 238), (210, 286), (174, 286)], fill=0)


def icon_star_fill(draw: ImageDraw.ImageDraw) -> None:
    pts = star_pts(192.0, 202.0, 144.0, 62.0, n=5, rot_deg=-90.0)
    draw_poly(draw, pts, fill=255)


def icon_star_empty(draw: ImageDraw.ImageDraw) -> None:
    # Matches star_fill silhouette 1:1 with beefy uniform hollow stroke (~24px)
    pts_out = star_pts(192.0, 202.0, 144.0, 62.0, n=5, rot_deg=-90.0)
    pts_in = star_pts(192.0, 202.0, 82.0, 35.5, n=5, rot_deg=-90.0)
    draw_poly(draw, pts_out, fill=255)
    draw_poly(draw, pts_in, fill=0)


def icon_flame(draw: ImageDraw.ImageDraw) -> None:
    # Dynamic street-art flame with sculpted S-crest apex + sharp left fire lick
    outer: List[Point] = [
        (192, 332),
        (244, 326),
        (282, 294),
        (300, 248),
        (296, 196),
        (272, 148),
        (240, 112),
        (214, 78),
        (206, 48),   # razor main crest flicking slightly up-right
        (182, 86),
        (164, 126),
        (146, 162),
        (124, 118),  # sculpted sharp left flame tongue
        (104, 158),
        (88, 204),
        (90, 254),
        (112, 296),
        (148, 324),
    ]
    sharp_indices = {8, 12}
    pts = list(outer)
    for _ in range(2):
        nxt: List[Point] = []
        n = len(pts)
        for i in range(n):
            p0 = pts[i]
            p1 = pts[(i + 1) % n]
            if i in sharp_indices:
                nxt.append(p0)
                nxt.append((p0[0] * 0.68 + p1[0] * 0.32, p0[1] * 0.68 + p1[1] * 0.32))
            elif (i + 1) % n in sharp_indices:
                nxt.append((p0[0] * 0.32 + p1[0] * 0.68, p0[1] * 0.32 + p1[1] * 0.68))
            else:
                nxt.append((p0[0] * 0.75 + p1[0] * 0.25, p0[1] * 0.75 + p1[1] * 0.25))
                nxt.append((p0[0] * 0.25 + p1[0] * 0.75, p0[1] * 0.25 + p1[1] * 0.75))
        pts = nxt
        sharp_indices = set()
    draw_poly(draw, pts, fill=255)

    # Inner flame core cutout (sculpted sharp teardrop)
    inner = [
        (194, 296),
        (224, 282),
        (234, 250),
        (222, 214),
        (198, 170),
        (170, 214),
        (158, 250),
        (168, 282),
    ]
    draw_poly(draw, chamfer_poly(inner, 8.0), fill=0)


def icon_bolt(draw: ImageDraw.ImageDraw) -> None:
    # Razor-sharp high-voltage lightning bolt
    pts = [
        (226, 52),
        (82, 214),
        (182, 214),
        (154, 332),
        (304, 166),
        (202, 166),
    ]
    draw_poly(draw, pts, fill=255)


def icon_volume(draw: ImageDraw.ImageDraw) -> None:
    # Bold chamfered speaker cone + 2 concentric sound arcs
    speaker = [
        (56, 146),
        (114, 146),
        (192, 82),
        (208, 82),
        (208, 302),
        (192, 302),
        (114, 238),
        (56, 238),
    ]
    draw_poly(draw, chamfer_poly(speaker, 6.0), fill=255)
    # 2 sound wave arcs radiating right from (198, 192)
    draw_arc_band(draw, 196.0, 192.0, 82.0, 56.0, -46.0, 46.0, fill=255, steps=48)
    draw_arc_band(draw, 196.0, 192.0, 134.0, 108.0, -50.0, 50.0, fill=255, steps=56)


def icon_haptic(draw: ImageDraw.ImageDraw) -> None:
    # Centered chamfered smartphone body + bold single vibration zigzags (ultra crisp at 32px)
    draw_chamfer_frame(draw, 124, 62, 260, 322, 22, stroke=26, fill=255)
    # Top speaker slot & bottom home pill inside phone
    draw_poly(draw, chamfer_rect_pts(172, 104, 212, 118, 4), fill=255)
    draw_poly(draw, chamfer_rect_pts(166, 270, 218, 288, 4), fill=255)
    # Left bold vibration zigzag
    draw_polyline(
        draw,
        [(94, 102), (62, 147), (94, 192), (62, 237), (94, 282)],
        width=24,
        join="miter",
    )
    # Right bold vibration zigzag (symmetric)
    draw_polyline(
        draw,
        [(290, 102), (322, 147), (290, 192), (322, 237), (290, 282)],
        width=24,
        join="miter",
    )


def icon_reset(draw: ImageDraw.ImageDraw) -> None:
    # Crisp dual-arc refresh loop (clearly distinct from replay; seamless arrowhead join)
    cx, cy = 192.0, 192.0
    r_mid = 110.0
    # Upper-right arc ending seamlessly inside arrowhead 1 base (-44 deg)
    draw_arc_band(draw, cx, cy, r_mid + 13, r_mid - 13, -162.0, -44.0, fill=255, steps=64)
    a_tip1 = math.radians(-8.0)
    a_base1 = math.radians(-46.0)
    draw_poly(
        draw,
        [
            (cx + r_mid * math.cos(a_tip1), cy + r_mid * math.sin(a_tip1)),
            (cx + (r_mid + 36) * math.cos(a_base1), cy + (r_mid + 36) * math.sin(a_base1)),
            (cx + (r_mid - 36) * math.cos(a_base1), cy + (r_mid - 36) * math.sin(a_base1)),
        ],
        fill=255,
    )
    # Lower-left arc ending seamlessly inside arrowhead 2 base (136 deg)
    draw_arc_band(draw, cx, cy, r_mid + 13, r_mid - 13, 18.0, 136.0, fill=255, steps=64)
    a_tip2 = math.radians(172.0)
    a_base2 = math.radians(134.0)
    draw_poly(
        draw,
        [
            (cx + r_mid * math.cos(a_tip2), cy + r_mid * math.sin(a_tip2)),
            (cx + (r_mid + 36) * math.cos(a_base2), cy + (r_mid + 36) * math.sin(a_base2)),
            (cx + (r_mid - 36) * math.cos(a_base2), cy + (r_mid - 36) * math.sin(a_base2)),
        ],
        fill=255,
    )


def icon_info(draw: ImageDraw.ImageDraw) -> None:
    # Bold chamfered octagon badge frame + crisp geometric "i"
    draw_chamfer_frame(draw, 58, 58, 326, 326, 62, stroke=26, fill=255)
    # Top dot (chamfered square)
    draw_poly(draw, chamfer_rect_pts(176, 114, 208, 146, 6), fill=255)
    # Vertical stem with subtle top-left flag & bottom tech bar
    draw_poly(draw, [(176, 168), (208, 168), (208, 272), (176, 272)], fill=255)
    draw_poly(draw, [(160, 168), (208, 168), (208, 192), (160, 192)], fill=255)
    draw_poly(draw, [(158, 248), (226, 248), (226, 272), (158, 272)], fill=255)


def icon_chevron_right(draw: ImageDraw.ImageDraw) -> None:
    # Bold street-tech right chevron (optically centered)
    draw_polyline(
        draw,
        [(134, 72), (258, 192), (134, 312)],
        width=32,
        join="miter",
        cap="butt",
        fill=255,
    )


def icon_calendar(draw: ImageDraw.ImageDraw) -> None:
    # Bold chamfered calendar frame + twin top rings + solid header + crisp 3x2 day grid
    draw_chamfer_frame(draw, 60, 94, 324, 324, 20, stroke=24, fill=255)
    # Solid header band
    draw_poly(draw, chamfer_rect_pts(60, 94, 324, 158, (20, 20, 0, 0)), fill=255)
    # Crisp generous cutouts around ring tabs inside header
    draw_poly(draw, [(100, 94), (158, 94), (158, 134), (100, 134)], fill=0)
    draw_poly(draw, [(226, 94), (284, 94), (284, 134), (226, 134)], fill=0)
    # Two bold top binder ring tabs
    draw_poly(draw, chamfer_rect_pts(112, 56, 146, 122, 8), fill=255)
    draw_poly(draw, chamfer_rect_pts(238, 56, 272, 122, 8), fill=255)
    # Clean 3x2 date squares inside body
    xs = (104, 174, 244)
    ys = (182, 238)
    for row_i, y in enumerate(ys):
        for col_i, x in enumerate(xs):
            c = 8 if (row_i == 1 and col_i == 2) else 4
            draw_poly(draw, chamfer_rect_pts(x, y, x + 36, y + 36, c), fill=255)


def icon_medal(draw: ImageDraw.ImageDraw) -> None:
    # Twin V-ribbon straps descending from top
    left_ribbon = [(92, 56), (152, 56), (192, 154), (142, 154)]
    right_ribbon = [(292, 56), (232, 56), (192, 154), (242, 154)]
    draw_poly(draw, left_ribbon, fill=255)
    draw_poly(draw, right_ribbon, fill=255)
    # Crisp negative-space seam separating ribbon and medallion
    draw_circle(draw, 192.0, 234.0, 106.0, fill=0)
    # Bold chamfered 12-gon / octagon-accented medallion disc
    draw_poly(draw, regular_poly_pts(192.0, 234.0, 94.0, 12, 15.0), fill=255)
    # Crisp 5-point star cutout in center of medallion
    draw_poly(draw, star_pts(192.0, 238.0, 52.0, 22.0, n=5, rot_deg=-90.0), fill=0)


def icon_target(draw: ImageDraw.ImageDraw) -> None:
    # Tactical precision reticle: outer ring + 4 cardinal crosshair ticks + center bullseye
    cx, cy = 192.0, 192.0
    draw_ring(draw, cx, cy, 114.0, 88.0, fill=255)
    # 4 cardinal crosshair ticks extending cleanly outward and slightly inward
    sw = 24.0
    draw_seg(draw, (cx, 50), (cx, 124), sw, fill=255)
    draw_seg(draw, (cx, 260), (cx, 334), sw, fill=255)
    draw_seg(draw, (50, cy), (124, cy), sw, fill=255)
    draw_seg(draw, (260, cy), (334, cy), sw, fill=255)
    # Center bullseye dot
    draw_circle(draw, cx, cy, 28.0, fill=255)


ICON_DRAWERS: Dict[str, Callable[[ImageDraw.ImageDraw], None]] = {
    "trophy": icon_trophy,
    "ghost": icon_ghost,
    "lan": icon_lan,
    "academy": icon_academy,
    "sandbox": icon_sandbox,
    "cue": icon_cue,
    "table": icon_table,
    "tip": icon_tip,
    "gear": icon_gear,
    "book": icon_book,
    "user": icon_user,
    "menu": icon_menu,
    "replay": icon_replay,
    "cam_top": icon_cam_top,
    "cam_pro": icon_cam_pro,
    "eye_crouch": icon_eye_crouch,
    "play": icon_play,
    "close": icon_close,
    "check": icon_check,
    "lock": icon_lock,
    "star_fill": icon_star_fill,
    "star_empty": icon_star_empty,
    "flame": icon_flame,
    "bolt": icon_bolt,
    "volume": icon_volume,
    "haptic": icon_haptic,
    "reset": icon_reset,
    "info": icon_info,
    "chevron_right": icon_chevron_right,
    "calendar": icon_calendar,
    "medal": icon_medal,
    "target": icon_target,
}


# ---------------------------------------------------------------------------
# Seamless Tiling Street-Tech Textures
# ---------------------------------------------------------------------------
def bake_street_halftone(out_path: Path) -> Image.Image:
    """
    128x128 seamless tiling 45-deg industrial fine diagonal lines + subtle halftone dots.
    Pure white RGB=(255,255,255) with low, clean anti-aliased alpha.
    Rendered at 4x (512x512) and LANCZOS downsampled to 128x128.
    """
    ss = 4
    w = h = 128 * ss  # 512x512
    period = 16 * ss  # 64px in hi-res -> 8 exact diagonal periods per tile (100% seamless)

    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)

    # 1) Fine 45-deg industrial diagonal stripes along u = (x + y) % period
    u = np.mod(xx + yy, period)
    dist_stripe = np.minimum(u, period - u)
    # Stripe half-width ~ 4.4px in hi-res (~1.1px at 128px), smooth edge
    stripe_mask = np.clip((4.8 - dist_stripe) / 2.0, 0.0, 1.0)
    stripe_alpha = stripe_mask * 30.0  # ~11.8% peak alpha

    # 2) Subtle offset halftone dot grid halfway between stripes
    # Centered at u = period/2 and v = (x - y) % period = 0
    du = np.mod(xx + yy - period * 0.5 + period * 0.5, period) - period * 0.5
    dv = np.mod(xx - yy + period * 0.5, period) - period * 0.5
    # Euclidean distance in rotated coordinates (scale by 1/sqrt(2))
    dist_dot = np.hypot(du, dv) / math.sqrt(2.0)
    dot_radius = 6.2  # ~1.55px radius at 128px
    dot_mask = np.clip((dot_radius - dist_dot) / 2.0, 0.0, 1.0)
    dot_alpha = dot_mask * 40.0  # ~15.7% peak alpha

    alpha_hi = np.clip(np.maximum(stripe_alpha, dot_alpha), 0.0, 255.0).astype(np.uint8)
    mask_hi = Image.fromarray(alpha_hi, mode="L")
    rgba = mask_to_pure_white_rgba(mask_hi, (128, 128))
    rgba.save(out_path, format="PNG", optimize=True)
    return rgba


def bake_street_hazard_strip(out_path: Path) -> Image.Image:
    """
    256x32 horizontal seamless tiling 45-deg hazard diagonal slashes.
    Pure white RGB=(255,255,255) with crisp anti-aliased alpha.
    Rendered at 4x (1024x128) and LANCZOS downsampled to 256x32.
    """
    ss = 4
    w, h = 256 * ss, 32 * ss  # 1024x128
    period = 32 * ss  # 128px in hi-res -> 8 exact slashes across 256px (100% seamless)
    half_period = period * 0.5  # 50/50 bold caution stripe ratio

    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    # 45-deg forward slash (bottom-left to top-right): u = (x + y) % period
    u = np.mod(xx + yy, period)
    # Signed distance into [0, half_period] band with smooth 2px AA transition in hi-res
    edge_a = np.clip((u - 1.0) / 2.0, 0.0, 1.0)
    edge_b = np.clip((half_period - 1.0 - u) / 2.0, 0.0, 1.0)
    band = np.minimum(edge_a, edge_b)
    # Wrap-around AA at u near 0 and period
    alpha_hi = np.clip(band * 255.0, 0.0, 255.0).astype(np.uint8)

    mask_hi = Image.fromarray(alpha_hi, mode="L")
    rgba = mask_to_pure_white_rgba(mask_hi, (256, 32))
    rgba.save(out_path, format="PNG", optimize=True)
    return rgba


# ---------------------------------------------------------------------------
# Visual QA Contact Sheet Generator
# ---------------------------------------------------------------------------
def tint_rgba(img: Image.Image, rgb: Tuple[int, int, int]) -> Image.Image:
    _, _, _, a = img.split()
    r = Image.new("L", img.size, rgb[0])
    g = Image.new("L", img.size, rgb[1])
    b = Image.new("L", img.size, rgb[2])
    return Image.merge("RGBA", (r, g, b, a))


def load_label_font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    candidates = [
        "/System/Library/Fonts/Menlo.ttc",
        "/System/Library/Fonts/SFNSMono.ttf",
        "/System/Library/Fonts/Helvetica.ttc",
    ]
    for path in candidates:
        if Path(path).exists():
            try:
                return ImageFont.truetype(path, size)
            except Exception:
                pass
    return ImageFont.load_default()


def build_contact_sheet(
    icons: Dict[str, Image.Image],
    halftone: Image.Image,
    hazard: Image.Image,
    out_path: Path,
) -> None:
    cols = 8
    rows = 4
    cell_w = 248
    cell_h = 162
    pad = 28
    header_h = 68
    footer_h = 196

    sheet_w = pad * 2 + cols * cell_w
    sheet_h = pad * 2 + header_h + rows * cell_h + footer_h
    bg = Image.new("RGBA", (sheet_w, sheet_h), (16, 18, 24, 255))
    draw = ImageDraw.Draw(bg)

    font_title = load_label_font(26)
    font_label = load_label_font(16)
    font_sub = load_label_font(14)

    neon_lime = (217, 255, 63)     # #D9FF3F
    elec_orange = (255, 87, 34)    # #FF5722
    tech_cyan = (28, 232, 255)     # #1CE8FF
    pure_white = (255, 255, 255)

    draw.text(
        (pad, pad),
        "SCHEME B · STREET-TECH MOBILE UI ICONS (32 x 96px) — WHITE / #D9FF3F / 32px MICRO",
        fill=neon_lime,
        font=font_title,
    )
    draw.text(
        (pad, pad + 34),
        "4x Supersampled (384->96 LANCZOS) · Pure White RGB=(255,255,255) + Crisp AA Alpha",
        fill=(155, 165, 182),
        font=font_sub,
    )

    for idx, name in enumerate(ICON_NAMES):
        col = idx % cols
        row = idx // cols
        x0 = pad + col * cell_w
        y0 = pad + header_h + row * cell_h

        # Card backdrop
        draw.rectangle(
            [x0 + 6, y0 + 6, x0 + cell_w - 6, y0 + cell_h - 6],
            fill=(24, 27, 36, 255),
            outline=(46, 52, 68, 255),
            width=1,
        )

        ic = icons[name]
        ic_lime = tint_rgba(ic, neon_lime)
        ic_micro = tint_rgba(ic.resize((32, 32), Image.Resampling.LANCZOS), tech_cyan)

        # Dual 96x96 preview (White left, Neon Lime right)
        bg.alpha_composite(ic, (x0 + 18, y0 + 16))
        bg.alpha_composite(ic_lime, (x0 + 124, y0 + 16))
        # Micro 32x32 HUD-scale preview badge on bottom-right
        draw.rectangle(
            [x0 + cell_w - 48, y0 + cell_h - 46, x0 + cell_w - 12, y0 + cell_h - 10],
            fill=(12, 14, 20, 255),
            outline=(58, 66, 84, 255),
            width=1,
        )
        bg.alpha_composite(ic_micro, (x0 + cell_w - 46, y0 + cell_h - 44))

        # Label
        draw.text((x0 + 18, y0 + 122), f"ic_{name}", fill=pure_white, font=font_label)

    # Bottom section: Seamless Tiling Texture Verification
    fy0 = pad + header_h + rows * cell_h + 18
    draw.text(
        (pad, fy0),
        "SEAMLESS TILING TEXTURES VERIFICATION (4x TILED — CHECK ZERO SEAMS)",
        fill=elec_orange,
        font=font_label,
    )

    # 1) street_halftone.png tiled 4x1 on dark panel, tinted white & neon lime
    ht_box_x, ht_box_y = pad, fy0 + 28
    draw.rectangle([ht_box_x, ht_box_y, ht_box_x + 512, ht_box_y + 128], fill=(20, 23, 30, 255), outline=(65, 74, 92, 255))
    for i in range(4):
        tile = halftone if i < 2 else tint_rgba(halftone, neon_lime)
        bg.alpha_composite(tile, (ht_box_x + i * 128, ht_box_y))
    draw.text((ht_box_x + 8, ht_box_y + 134), "street_halftone.png (128x128, 4x tiled: white / #D9FF3F)", fill=(180, 190, 205), font=font_sub)

    # 2) street_hazard_strip.png tiled 4x1 in #D9FF3F and #FF5722
    hz_box_x, hz_box_y = pad + 560, fy0 + 36
    draw.rectangle([hz_box_x, hz_box_y, hz_box_x + 1024, hz_box_y + 32], fill=(14, 16, 22, 255), outline=(65, 74, 92, 255))
    hz_lime = tint_rgba(hazard, neon_lime)
    for i in range(4):
        bg.alpha_composite(hz_lime, (hz_box_x + i * 256, hz_box_y))

    hz_box_y2 = hz_box_y + 54
    draw.rectangle([hz_box_x, hz_box_y2, hz_box_x + 1024, hz_box_y2 + 32], fill=(14, 16, 22, 255), outline=(65, 74, 92, 255))
    hz_orange = tint_rgba(hazard, elec_orange)
    for i in range(4):
        bg.alpha_composite(hz_orange, (hz_box_x + i * 256, hz_box_y2))

    draw.text(
        (hz_box_x, hz_box_y2 + 44),
        "street_hazard_strip.png (256x32, 4x horizontally tiled: #D9FF3F / #FF5722)",
        fill=(180, 190, 205),
        font=font_sub,
    )

    out_path.parent.mkdir(parents=True, exist_ok=True)
    bg.convert("RGB").save(out_path, format="PNG", optimize=True)


# ---------------------------------------------------------------------------
# Main Entrypoint & Verification
# ---------------------------------------------------------------------------
def verify_pure_white_rgba(path: Path, expected_wh: Tuple[int, int]) -> None:
    img = Image.open(path)
    assert img.mode == "RGBA", f"{path}: expected RGBA, got {img.mode}"
    assert img.size == expected_wh, f"{path}: expected {expected_wh}, got {img.size}"
    arr = np.asarray(img)
    rgb = arr[..., :3]
    alpha = arr[..., 3]
    assert np.all(rgb == 255), f"{path}: non-white RGB pixel detected"
    assert int(alpha.max()) > 0, f"{path}: completely empty alpha channel"


def main() -> None:
    parser = argparse.ArgumentParser(description="Bake 32 street-tech mobile UI icons + 2 tiling textures.")
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=Path(__file__).resolve().parent.parent,
        help="Repository root path",
    )
    parser.add_argument(
        "--contact-sheet",
        type=Path,
        default=Path("/tmp/ui_audit_2026/icons_contact_sheet_neon.png"),
        help="Output path for visual QA contact sheet",
    )
    args = parser.parse_args()

    ui_dir = args.repo_root / "godot" / "assets" / "textures" / "ui"
    icons_dir = ui_dir / "icons"
    icons_dir.mkdir(parents=True, exist_ok=True)

    assert len(ICON_NAMES) == 32, f"Expected 32 icons, got {len(ICON_NAMES)}"
    assert set(ICON_NAMES) == set(ICON_DRAWERS.keys()), "Icon name/drawer mismatch"

    baked_icons: Dict[str, Image.Image] = {}
    for name in ICON_NAMES:
        mask, draw = new_canvas()
        ICON_DRAWERS[name](draw)
        rgba = mask_to_pure_white_rgba(mask, (TARGET_SIZE, TARGET_SIZE))
        out_path = icons_dir / f"ic_{name}.png"
        rgba.save(out_path, format="PNG", optimize=True)
        verify_pure_white_rgba(out_path, (TARGET_SIZE, TARGET_SIZE))
        baked_icons[name] = rgba

    halftone_path = ui_dir / "street_halftone.png"
    hazard_path = ui_dir / "street_hazard_strip.png"
    halftone = bake_street_halftone(halftone_path)
    hazard = bake_street_hazard_strip(hazard_path)
    verify_pure_white_rgba(halftone_path, (128, 128))
    verify_pure_white_rgba(hazard_path, (256, 32))

    build_contact_sheet(baked_icons, halftone, hazard, args.contact_sheet)

    print(f"Baked {len(baked_icons)} icons -> {icons_dir}")
    print(f"Baked halftone -> {halftone_path} (128x128 RGBA pure white)")
    print(f"Baked hazard   -> {hazard_path} (256x32 RGBA pure white)")
    print(f"Contact sheet  -> {args.contact_sheet}")


if __name__ == "__main__":
    main()
