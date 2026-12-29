#!/usr/bin/env python3
# /// script
# requires-python = ">=3.9"
# dependencies = [
#   "pillow",
#   "numpy",
# ]
# ///
"""
Reusable 2.5D Live-Portrait asset baker for Chinese 8-Ball Simulator.

Converts raw portrait expression images (e.g. 1024x1024 JPEGs) into:
  - Pixel-aligned 512x512 RGB PNGs: idle.png, focus.png, taunt.png, smug.png, tilted.png, rage.png
  - Alignment MAE verification report against idle.png (outside the face box)
  - Ultra-smooth 512x512 8-bit grayscale 2.5D depth map: depth.png

Designed for zero-tearing 2.5D UV-displacement parallax in Godot 4.7.
Run directly if pillow+numpy are installed, or via:
    uv run tools/bake_portrait_assets.py
"""

from __future__ import annotations

import argparse
from collections import deque
from pathlib import Path
from typing import Dict, List, Optional, Tuple

DEFAULT_SRC_DIR = Path(
    "/Users/hehongyu/.t3/userdata/providers/antigravity/"
    "ac0a3dfd6dddb20962cecff6ee5fe65e19d3923be20e52c5ab52ff877f7e4c32/"
    "antigravity-acp/brain/9374b0f6-6be7-456d-8651-02bb57b65617"
)
DEFAULT_OUT_DIR = Path("godot/assets/textures/portraits/tour_1_huangmao")

EXPRESSIONS: List[str] = ["idle", "focus", "taunt", "smug", "tilted", "rage"]

AUTO_DISCOVER_PATTERNS: Dict[str, List[str]] = {
    "idle": ["raw_idle_*.jpg", "raw_idle_*.png", "idle_*.jpg", "idle_*.png"],
    "focus": ["focus_expression_*.jpg", "focus_expression_*.png", "focus_*.jpg"],
    "taunt": ["taunt_expression_*.jpg", "taunt_expression_*.png", "taunt_*.jpg"],
    "smug": ["smug_expression_*.jpg", "smug_expression_*.png", "smug_*.jpg"],
    "tilted": [
        "tilted_expression_*.jpg",
        "tilted_expression_*.png",
        "tilted_portrait_*.jpg",
        "tilted_portrait_*.png",
        "tilted_*.jpg",
    ],
    "rage": ["rage_expression_*.jpg", "rage_expression_*.png", "rage_*.jpg"],
}

# Normalized face box excluded from outer alignment MAE check: x in [0.34..0.72], y in [0.22..0.60]
FACE_BOX_NORM = (0.34, 0.22, 0.72, 0.60)


def check_imaging_libs() -> Dict[str, Optional[str]]:
    status: Dict[str, Optional[str]] = {}
    for mod_name in ("PIL", "numpy", "scipy", "cv2"):
        try:
            mod = __import__(mod_name)
            status[mod_name] = str(getattr(mod, "__version__", "installed"))
        except ImportError:
            status[mod_name] = None
    return status


def discover_image(src_dir: Path, expr: str, explicit: Optional[Path]) -> Optional[Path]:
    if explicit is not None:
        return explicit if explicit.is_file() else None
    if not src_dir.is_dir():
        return None
    for pattern in AUTO_DISCOVER_PATTERNS[expr]:
        matches = sorted(src_dir.glob(pattern))
        if matches:
            return matches[-1]
    return None


def smoothstep(edge0: float, edge1: float, x):
    import numpy as np

    if edge0 < edge1:
        t = np.clip((x - edge0) / (edge1 - edge0), 0.0, 1.0)
        return t * t * (3.0 - 2.0 * t)
    elif edge0 > edge1:
        t = np.clip((x - edge1) / (edge0 - edge1), 0.0, 1.0)
        return 1.0 - t * t * (3.0 - 2.0 * t)
    return (x >= edge0).astype(np.float32)


def morphological_filter(mask, size: int, op: str):
    """Binary dilate/erode using PIL MaxFilter/MinFilter (fast, zero scipy dep)."""
    import numpy as np
    from PIL import Image, ImageFilter

    img = Image.fromarray((mask.astype(np.uint8) * 255), mode="L")
    filt = ImageFilter.MaxFilter(size) if op == "dilate" else ImageFilter.MinFilter(size)
    return np.asarray(img.filter(filt)) > 127


def morph_close(mask, size: int):
    return morphological_filter(morphological_filter(mask, size, "dilate"), size, "erode")


def morph_open(mask, size: int):
    return morphological_filter(morphological_filter(mask, size, "erode"), size, "dilate")


def keep_largest_component(mask, seed_xy: Optional[Tuple[int, int]] = None):
    """Keep the largest 4-connected True component (or the one containing seed_xy)."""
    import numpy as np

    h, w = mask.shape
    visited = np.zeros((h, w), dtype=bool)
    best_pixels: List[Tuple[int, int]] = []
    chosen_pixels: Optional[List[Tuple[int, int]]] = None

    if seed_xy is not None:
        sy = max(0, min(h - 1, seed_xy[1]))
        sx = max(0, min(w - 1, seed_xy[0]))
    else:
        sy, sx = -1, -1

    for y in range(h):
        for x in range(w):
            if not mask[y, x] or visited[y, x]:
                continue
            q = deque([(y, x)])
            visited[y, x] = True
            comp: List[Tuple[int, int]] = []
            contains_seed = False
            while q:
                cy, cx = q.popleft()
                comp.append((cy, cx))
                if cy == sy and cx == sx:
                    contains_seed = True
                if cy > 0 and mask[cy - 1, cx] and not visited[cy - 1, cx]:
                    visited[cy - 1, cx] = True
                    q.append((cy - 1, cx))
                if cy + 1 < h and mask[cy + 1, cx] and not visited[cy + 1, cx]:
                    visited[cy + 1, cx] = True
                    q.append((cy + 1, cx))
                if cx > 0 and mask[cy, cx - 1] and not visited[cy, cx - 1]:
                    visited[cy, cx - 1] = True
                    q.append((cy, cx - 1))
                if cx + 1 < w and mask[cy, cx + 1] and not visited[cy, cx + 1]:
                    visited[cy, cx + 1] = True
                    q.append((cy, cx + 1))
            if contains_seed:
                chosen_pixels = comp
            if len(comp) > len(best_pixels):
                best_pixels = comp

    target = chosen_pixels if (chosen_pixels and len(chosen_pixels) > 200) else best_pixels
    out = np.zeros((h, w), dtype=bool)
    if target:
        ys, xs = zip(*target)
        out[list(ys), list(xs)] = True
    return out


def floodfill_background(bg_passable, seed_mask):
    """4-connected floodfill from seed_mask through bg_passable pixels."""
    import numpy as np

    h, w = bg_passable.shape
    bg = np.zeros((h, w), dtype=bool)
    q = deque()
    ys, xs = np.where(seed_mask & bg_passable)
    for y, x in zip(ys.tolist(), xs.tolist()):
        bg[y, x] = True
        q.append((y, x))

    while q:
        cy, cx = q.popleft()
        if cy > 0 and bg_passable[cy - 1, cx] and not bg[cy - 1, cx]:
            bg[cy - 1, cx] = True
            q.append((cy - 1, cx))
        if cy + 1 < h and bg_passable[cy + 1, cx] and not bg[cy + 1, cx]:
            bg[cy + 1, cx] = True
            q.append((cy + 1, cx))
        if cx > 0 and bg_passable[cy, cx - 1] and not bg[cy, cx - 1]:
            bg[cy, cx - 1] = True
            q.append((cy, cx - 1))
        if cx + 1 < w and bg_passable[cy, cx + 1] and not bg[cy, cx + 1]:
            bg[cy, cx + 1] = True
            q.append((cy, cx + 1))
    return bg


def fill_horizontal_gaps(mask, max_gap_px: int = 52):
    """Fill dark interior holes sandwiched horizontally between FG pixels within max_gap_px."""
    import numpy as np

    h, w = mask.shape
    out = mask.copy()
    for y in range(h):
        xs = np.flatnonzero(mask[y])
        if xs.size < 2:
            continue
        gaps = np.diff(xs)
        for idx in np.flatnonzero((gaps > 1) & (gaps <= max_gap_px)):
            out[y, xs[idx] : xs[idx + 1]] = True
    return out


def segment_foreground(rgb_arr, has_cv2: bool):
    """
    Segment the crisp cel-shaded character silhouette from the blurred background.

    Color-independent across blonde, burgundy, black, and salt-and-pepper hair,
    while keeping bright upper-left/upper-right studio lights & bokeh in BG.
    Uses cv2.grabCut when OpenCV is available; otherwise uses an edge-stopping
    floodfill on RGB+luminance ink outlines, dark-ink valleys, skin cues, and
    bay bridging on a working 256x256 grid, then upsamples smoothly back to full size.
    """
    import numpy as np
    from PIL import Image, ImageFilter

    h, w, _ = rgb_arr.shape
    work_size = 256
    small_img = Image.fromarray(rgb_arr.astype(np.uint8), mode="RGB").resize(
        (work_size, work_size), Image.Resampling.BILINEAR
    )
    arr = np.asarray(small_img, dtype=np.float32)
    r, g, b = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2]

    # Luminance & HSV-like saturation
    lum = 0.299 * r + 0.587 * g + 0.114 * b
    maxc = np.maximum(np.maximum(r, g), b)
    minc = np.minimum(np.minimum(r, g), b)
    sat = (maxc - minc) / (maxc + 1e-4)

    # Crisp comic outline gradient (luminance + per-channel RGB so burgundy/blue hair edges pop)
    def blurred_grad(ch, radius=0.7):
        sm = np.asarray(
            Image.fromarray(np.clip(ch, 0, 255).astype(np.uint8), mode="L").filter(
                ImageFilter.GaussianBlur(radius=radius)
            ),
            dtype=np.float32,
        )
        gy, gx = np.gradient(sm)
        return np.hypot(gx, gy)

    grad_lum = blurred_grad(lum, 0.7)
    grad_rgb = np.maximum(np.maximum(blurred_grad(r, 0.7), blurred_grad(g, 0.7)), blurred_grad(b, 0.7))
    grad = np.maximum(grad_lum, grad_rgb * 0.90)

    # Dark-ink valley detector (character ink lines are sharper & darker than local blur)
    lum_soft = np.asarray(
        Image.fromarray(np.clip(lum, 0, 255).astype(np.uint8), mode="L").filter(
            ImageFilter.GaussianBlur(radius=2.0)
        ),
        dtype=np.float32,
    )
    ink_dark = np.maximum(0.0, lum_soft - lum)

    # Normalized coordinates
    yy, xx = np.mgrid[0:work_size, 0:work_size]
    xn = xx / float(work_size - 1)
    yn = yy / float(work_size - 1)

    # Strict outer frame & upper corner background priors (keeps arena spotlights & lamps strictly BG)
    bg_region_top = yn < 0.055
    bg_region_upper_left = (xn < 0.19) & (yn < 0.56)
    bg_region_upper_right = (xn > 0.79) & (yn < 0.62)
    bg_region_bot_right = (xn > 0.90) & (yn > 0.74)

    # Broad anatomical envelope where the head/hair/shoulders can live
    head_env = ((xn - 0.52) / 0.24) ** 2 + ((yn - 0.34) / 0.285) ** 2 <= 1.0
    crown_env = ((xn - 0.51) / 0.19) ** 2 + ((yn - 0.19) / 0.13) ** 2 <= 1.0
    neck_env = (np.abs(xn - 0.495) <= 0.135) & (yn >= 0.49) & (yn <= 0.72)
    shoulder_half_w = 0.235 + 0.295 * np.clip((yn - 0.58) / 0.38, 0.0, 1.0) ** 0.76
    shoulder_env = (yn >= 0.58) & (np.abs(xn - 0.46) <= shoulder_half_w)

    # Auto-detect optional flowing left ponytail (warm low-mid-lum hair strands beside head; ignores bright lights)
    left_flank = (xn >= 0.22) & (xn <= 0.34) & (yn >= 0.22) & (yn <= 0.56)
    left_hair_px = left_flank & (lum < 145.0) & (r > g + 6.0) & (grad > 6.5)
    has_left_ponytail = float(left_hair_px.mean()) > 0.08

    char_envelope = head_env | crown_env | neck_env | shoulder_env
    if has_left_ponytail:
        pony_env = ((xn - 0.33) / 0.125) ** 2 + ((yn - 0.385) / 0.29) ** 2 <= 1.0
        char_envelope = char_envelope | pony_env

    # Universal color-independent foreground cues
    is_crisp_ink = ((grad > 12.5) | ((grad > 8.5) & (ink_dark > 6.5))) & char_envelope
    # Suppress smooth upper-corner fluorescent/spotlight glare outside the head dome
    upper_bg_glare = (
        (yn < 0.34) & ((xn < 0.31) | (xn > 0.71)) & (ink_dark < 8.0) & ~head_env & ~crown_env
    )
    if has_left_ponytail:
        upper_bg_glare &= ~((xn >= 0.23) & (lum < 130.0) & (r > g + 6.0))
    # Exclude soft warm bokeh/table edge behind right cheek/jaw
    right_cheek_bokeh = (xn > 0.69) & (yn > 0.40) & (yn < 0.63) & (grad < 24.0)

    # Universal cel-shaded skin cue (face, ears, neck, bare shoulders)
    is_skin_cue = (
        (r > g + 5.0)
        & (g > b + 6.0)
        & (r > 90.0)
        & (lum > 68.0)
        & (sat > 0.12)
        & (sat < 0.68)
        & char_envelope
        & ~upper_bg_glare
    )

    # Edge-stopping barrier: dilate crisp contours slightly so floodfill stops right at the silhouette
    fg_barrier = (
        (is_crisp_ink | is_skin_cue)
        & ~bg_region_top
        & ~bg_region_upper_left
        & ~bg_region_upper_right
        & ~bg_region_bot_right
        & ~upper_bg_glare
        & ~right_cheek_bokeh
    )
    fg_barrier_closed = morphological_filter(fg_barrier, 3, "dilate")

    # Background seeds along outer frame & upper corner regions
    border_seed = (
        bg_region_top
        | ((xn < 0.025) & (yn < 0.78))
        | (xn > 0.975)
        | bg_region_bot_right
        | (bg_region_upper_left & ~fg_barrier_closed)
        | (bg_region_upper_right & ~fg_barrier_closed)
        | (upper_bg_glare & ~fg_barrier_closed)
    )

    # Floodfill passable background around the barrier
    bg_passable = (~fg_barrier_closed) | bg_region_top | bg_region_bot_right
    bg_flood = floodfill_background(bg_passable, border_seed)

    # Initial foreground mask: not reached by outer BG floodfill (plus sure interior core)
    fg_raw = (~bg_flood) & char_envelope
    head_core = ((xn - 0.52) / 0.145) ** 2 + ((yn - 0.36) / 0.215) ** 2 <= 1.0
    torso_core = (yn >= 0.68) & (
        np.abs(xn - 0.46) <= (0.19 + 0.18 * np.clip((yn - 0.68) / 0.30, 0.0, 1.0))
    )
    fg_raw |= head_core | torso_core | is_skin_cue
    fg_raw &= ~right_cheek_bokeh

    # Bridge dark-hair crown dips, ponytail shadows, and dark vest collar bays inside char_envelope
    fg_bridged = fill_horizontal_gaps(fg_raw, max_gap_px=52) & char_envelope
    # Vertical bridge restricted strictly to upper hair crown (y < 0.32) so neck/cheek curve stays sculpted
    crown_y_end = int(0.32 * work_size)
    crown_vert = fill_horizontal_gaps(fg_bridged[:crown_y_end, :].T, max_gap_px=34).T
    fg_bridged[:crown_y_end, :] = crown_vert & char_envelope[:crown_y_end, :]

    # Clean noise & remove thin stray background rim lines
    fg_clean = morph_close(fg_bridged, 5)
    fg_clean = morph_open(fg_clean, 7)

    # Fill any interior holes by flooding from inverted borders
    inv_seed = np.zeros_like(fg_clean)
    inv_seed[0, :] = True
    inv_seed[:, 0] = inv_seed[:, 0] | (yn[:, 0] < 0.78)
    inv_seed[:, -1] = True
    inv_seed[-1, xn[-1, :] > 0.90] = True
    true_bg = floodfill_background(~fg_clean, inv_seed)
    fg_filled = ~true_bg

    # Keep only the character component (drops any isolated background lamp/spotlight islands)
    fg_main = keep_largest_component(fg_filled, seed_xy=(int(work_size * 0.50), int(work_size * 0.45)))

    # Clamp outer top & upper corners strictly to BG so distant lamps/spotlights never leak in
    hard_bg = bg_region_top | bg_region_upper_left | bg_region_upper_right | bg_region_bot_right
    fg_main &= ~hard_bg

    if has_cv2:
        import cv2

        trimap = np.full((work_size, work_size), cv2.GC_PR_BGD, dtype=np.uint8)
        trimap[fg_main] = cv2.GC_PR_FGD
        sure_fg = morphological_filter(fg_main, 7, "erode") | head_core | torso_core
        sure_bg = morphological_filter(~fg_main, 9, "erode") | hard_bg
        trimap[sure_fg] = cv2.GC_FGD
        trimap[sure_bg] = cv2.GC_BGD

        bgd_model = np.zeros((1, 65), np.float64)
        fgd_model = np.zeros((1, 65), np.float64)
        bgr_u8 = np.ascontiguousarray(arr[:, :, ::-1].astype(np.uint8))
        cv2.grabCut(bgr_u8, trimap, None, bgd_model, fgd_model, 4, cv2.GC_INIT_WITH_MASK)
        fg_gc = (trimap == cv2.GC_FGD) | (trimap == cv2.GC_PR_FGD)
        fg_gc &= ~hard_bg
        fg_main = keep_largest_component(fg_gc, seed_xy=(int(work_size * 0.50), int(work_size * 0.45)))

    # Smooth upsample back to full (h, w) with slight edge softening
    fg_img = Image.fromarray((fg_main.astype(np.uint8) * 255), mode="L").filter(
        ImageFilter.GaussianBlur(radius=1.8)
    )
    fg_full = np.asarray(fg_img.resize((w, h), Image.Resampling.BILINEAR), dtype=np.float32) / 255.0
    return fg_full


def build_depth_map(idle_img, blur_radius: float, has_cv2: bool):
    """
    Build an ultra-smooth 2.5D depth map (0..255 grayscale 'L') from idle_img:
      - Background tapers smoothly to 0.00..0.12
      - Head dome centered near (0.52, 0.37): 0.85 -> 1.00 (nose/eyes highest)
      - Neck centered near (0.50, 0.62): 0.70 -> 0.76
      - Shoulders & bomber jacket (y > 0.60, cx=0.48, rx=0.44): 0.62 -> 0.80
      - Subtle local relief + generous Gaussian blur (~14px) for zero-tearing UV parallax
    """
    import numpy as np
    from PIL import Image, ImageFilter

    rgb_arr = np.asarray(idle_img.convert("RGB"), dtype=np.float32)
    h, w, _ = rgb_arr.shape
    yy, xx = np.mgrid[0:h, 0:w]
    xn = xx / float(w - 1)
    yn = yy / float(h - 1)

    # 1) Foreground silhouette mask in [0, 1]
    fg_mask = segment_foreground(rgb_arr, has_cv2=has_cv2)

    # 2) Subtle background depth gradient: top corners 0.00..0.03, lower room horizon ~0.09..0.12
    bg_depth = 0.015 + 0.085 * smoothstep(0.06, 0.95, yn)
    # Slightly push far-left & far-right upper walls back further for extra diorama pop
    side_vignette = smoothstep(0.18, 0.50, np.abs(xn - 0.50))
    bg_depth *= 1.0 - 0.35 * side_vignette * (1.0 - smoothstep(0.50, 0.85, yn))
    bg_depth = np.clip(bg_depth, 0.0, 0.12)

    # 3) Anatomical bust depth dome
    # Head spherical dome centered near (0.52, 0.37), rx=0.21, ry=0.26
    hx = (xn - 0.52) / 0.21
    hy = (yn - 0.37) / 0.26
    hr2 = hx * hx + hy * hy
    head_sphere = np.sqrt(np.clip(1.0 - hr2, 0.0, 1.0))
    # Nose / eyes micro-peak slightly forward-right matching 3/4 gaze near (0.55, 0.43)
    nose_peak = np.exp(-(((xn - 0.55) / 0.09) ** 2 + ((yn - 0.43) / 0.11) ** 2))
    # Keep head in 0.85..1.00 across silhouette (spiky hair stays proud around 0.84..0.90)
    head_depth = 0.83 + 0.14 * head_sphere + 0.035 * nose_peak
    head_weight = smoothstep(1.38, 0.72, np.sqrt(hr2)) * (1.0 - smoothstep(0.56, 0.67, yn))

    # Neck cylinder near (0.50, 0.62) -> 0.70..0.76
    nx_norm = (xn - 0.50) / 0.13
    ny_norm = (yn - 0.62) / 0.11
    neck_cyl = np.sqrt(np.clip(1.0 - nx_norm * nx_norm, 0.0, 1.0))
    neck_depth = 0.69 + 0.075 * neck_cyl
    neck_weight = np.exp(-(nx_norm * nx_norm * 0.55 + ny_norm * ny_norm * 0.85))

    # Shoulders & bomber jacket (y > 0.60, centered x=0.48, wide rx=0.44) -> 0.62..0.80
    sx = (xn - 0.48) / 0.44
    chest_curve = np.sqrt(np.clip(1.0 - 0.82 * sx * sx, 0.0, 1.0))
    # Front chest zipper ridge slightly closer than rear shoulder edges
    zipper_bump = np.exp(-(((xn - 0.49) / 0.14) ** 2)) * smoothstep(0.64, 0.82, yn)
    shoulder_depth = 0.62 + 0.14 * chest_curve + 0.045 * zipper_bump
    # Lower chest comes slightly closer toward camera at bottom edge
    shoulder_depth += 0.025 * smoothstep(0.76, 1.0, yn) * chest_curve

    # Blend shoulder -> neck -> head smoothly so there are zero step seams
    bust_depth = shoulder_depth.copy()
    bust_depth = np.maximum(bust_depth, shoulder_depth * (1.0 - neck_weight) + neck_depth * neck_weight)
    # Softly blend neck over upper jacket collar transition
    collar_blend = smoothstep(0.54, 0.67, yn)
    bust_upper = neck_depth * np.clip(neck_weight + 0.25, 0.0, 1.0) + 0.66 * (1.0 - np.clip(neck_weight + 0.25, 0.0, 1.0))
    bust_depth = bust_upper * (1.0 - collar_blend) + bust_depth * collar_blend

    # Smoothly layer head dome on top of neck/shoulders
    head_blend = smoothstep(0.66, 0.52, yn) * smoothstep(1.65, 0.78, np.sqrt(hr2))
    bust_depth = bust_depth * (1.0 - head_blend) + head_depth * head_blend

    # Subtle local sculptural cue from blurred luminance (keeps dark jacket low-variance, gently pops face/hair)
    lum = 0.299 * rgb_arr[:, :, 0] + 0.587 * rgb_arr[:, :, 1] + 0.114 * rgb_arr[:, :, 2]
    lum_soft = np.asarray(
        Image.fromarray(np.clip(lum, 0, 255).astype(np.uint8), mode="L").filter(
            ImageFilter.GaussianBlur(radius=6.0)
        ),
        dtype=np.float32,
    ) / 255.0
    bust_depth += (lum_soft - 0.5) * 0.032 * head_weight
    bust_depth = np.clip(bust_depth, 0.60, 1.00)

    # 4) Compose foreground & background using soft silhouette mask
    depth = bg_depth * (1.0 - fg_mask) + bust_depth * fg_mask
    depth = np.clip(depth, 0.0, 1.0)

    # 5) Generous Gaussian blur for silky zero-tearing UV parallax across all boundaries
    depth_u8 = np.clip(np.round(depth * 255.0), 0, 255).astype(np.uint8)
    depth_img = Image.fromarray(depth_u8, mode="L").filter(
        ImageFilter.GaussianBlur(radius=blur_radius)
    )

    # Mildly re-stretch peak ONLY if blur pulled nose peak below 0.96, while keeping bg <= 0.12
    d_arr = np.asarray(depth_img, dtype=np.float32) / 255.0
    face_peak = float(d_arr[int(0.32 * h) : int(0.50 * h), int(0.44 * w) : int(0.62 * w)].max())
    if face_peak > 0.2:
        d_arr = np.clip(d_arr / face_peak, 0.0, 1.0)
    # Gently suppress ultra-low corner floor to stay clean near 0.00..0.12
    depth_final = Image.fromarray(np.clip(np.round(d_arr * 255.0), 0, 255).astype(np.uint8), mode="L")
    return depth_final


def print_depth_stats(depth_img) -> None:
    import numpy as np

    d = np.asarray(depth_img, dtype=np.float32) / 255.0
    h, w = d.shape

    def sample(xn: float, yn: float, r: int = 8) -> float:
        cx, cy = int(xn * (w - 1)), int(yn * (h - 1))
        patch = d[max(0, cy - r) : min(h, cy + r + 1), max(0, cx - r) : min(w, cx + r + 1)]
        return float(patch.mean())

    stats = {
        "min": float(d.min()),
        "max": float(d.max()),
        "face_center (0.52,0.42)": sample(0.52, 0.42),
        "hair_top    (0.50,0.19)": sample(0.50, 0.19),
        "neck        (0.50,0.62)": sample(0.50, 0.62),
        "shoulder_L  (0.28,0.82)": sample(0.28, 0.82),
        "chest_zip   (0.49,0.85)": sample(0.49, 0.85),
        "shoulder_R  (0.72,0.84)": sample(0.72, 0.84),
        "bg_top_L    (0.10,0.12)": sample(0.10, 0.12),
        "bg_top_R    (0.90,0.12)": sample(0.90, 0.12),
        "bg_mid_L    (0.10,0.45)": sample(0.10, 0.45),
        "bg_mid_R    (0.90,0.45)": sample(0.90, 0.45),
    }
    print("\nDepth Map Stats (normalized [0..1] / 8-bit [0..255]):")
    print("-" * 52)
    for k, v in stats.items():
        print(f"  {k:<24s}: {v:.3f}  ({int(round(v * 255)):3d})")
    print("-" * 52)


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Bake aligned 512x512 portrait PNGs and a smooth 2.5D depth map."
    )
    parser.add_argument("--src-dir", type=Path, default=DEFAULT_SRC_DIR, help="Source portrait folder")
    parser.add_argument("--out-dir", type=Path, default=DEFAULT_OUT_DIR, help="Output portrait folder")
    parser.add_argument("--size", type=int, default=512, help="Output square resolution (default: 512)")
    parser.add_argument(
        "--blur-radius",
        type=float,
        default=14.0,
        help="Final Gaussian blur radius in pixels for depth.png (default: 14.0)",
    )
    for expr in EXPRESSIONS:
        parser.add_argument(f"--{expr}", type=Path, default=None, help=f"Explicit source path for {expr}")
    args = parser.parse_args()

    libs = check_imaging_libs()
    print("Python Imaging Libraries:")
    for name, ver in libs.items():
        print(f"  - {name:<6s}: {ver if ver else 'missing'}")

    if libs["PIL"] is None or libs["numpy"] is None:
        print(
            "\nERROR: pillow and numpy are required. Run with:\n"
            "  uv run tools/bake_portrait_assets.py"
        )
        return 1

    import numpy as np
    from PIL import Image

    out_dir = args.out_dir
    out_dir.mkdir(parents=True, exist_ok=True)
    size = int(args.size)

    # Resolve all available expressions
    resolved: Dict[str, Optional[Path]] = {}
    for expr in EXPRESSIONS:
        resolved[expr] = discover_image(args.src_dir, expr, getattr(args, expr))

    if resolved["idle"] is None:
        print(f"\nERROR: Could not find 'idle' source portrait in {args.src_dir}")
        return 1

    baked_arrays: Dict[str, np.ndarray] = {}
    idle_img = None

    print(f"\nBaking portraits ({size}x{size} RGB PNG) -> {out_dir}")
    for expr in EXPRESSIONS:
        src_path = resolved[expr]
        if src_path is None:
            print(f"  [SKIP] {expr:<6s}: not found")
            continue
        with Image.open(src_path) as raw:
            rgb = raw.convert("RGB")
            if rgb.size != (size, size):
                rgb = rgb.resize((size, size), Image.Resampling.LANCZOS)
            out_path = out_dir / f"{expr}.png"
            rgb.save(out_path, format="PNG", optimize=True)
            baked_arrays[expr] = np.asarray(rgb, dtype=np.float32)
            if expr == "idle":
                idle_img = rgb.copy()
            kb = out_path.stat().st_size / 1024.0
            print(f"  [ OK ] {expr:<6s}: {src_path.name} -> {out_path.name} ({kb:.1f} KiB)")

    # Alignment MAE report outside face box x in [0.34..0.72], y in [0.22..0.60]
    idle_arr = baked_arrays["idle"]
    yy, xx = np.mgrid[0:size, 0:size]
    xn = xx / float(size)
    yn = yy / float(size)
    x0, y0, x1, y1 = FACE_BOX_NORM
    face_mask = (xn >= x0) & (xn <= x1) & (yn >= y0) & (yn <= y1)
    outer_mask = ~face_mask

    print(
        f"\nAlignment MAE vs idle.png "
        f"(outer = outside face box x[{x0:.2f}..{x1:.2f}], y[{y0:.2f}..{y1:.2f}]):"
    )
    print(f"{'Expr':<8s} {'Outer MAE':>10s} {'Outer P95':>10s} {'Face MAE':>10s} {'Source':>36s}")
    print("-" * 78)
    for expr in EXPRESSIONS:
        if expr not in baked_arrays:
            continue
        diff = np.abs(baked_arrays[expr] - idle_arr).mean(axis=2)
        outer_mae = float(diff[outer_mask].mean())
        outer_p95 = float(np.percentile(diff[outer_mask], 95))
        face_mae = float(diff[face_mask].mean())
        src_name = resolved[expr].name if resolved[expr] else "-"
        print(f"{expr:<8s} {outer_mae:10.3f} {outer_p95:10.3f} {face_mae:10.3f} {src_name:>36s}")

    # Depth map generation
    has_cv2 = libs["cv2"] is not None
    method = "cv2.grabCut + bust dome" if has_cv2 else "edge-stopping floodfill + bust dome"
    print(f"\nGenerating 2.5D depth map ({method}, blur={args.blur_radius:.1f}px)...")
    depth_img = build_depth_map(idle_img, blur_radius=args.blur_radius, has_cv2=has_cv2)
    depth_path = out_dir / "depth.png"
    depth_img.save(depth_path, format="PNG", optimize=True)
    print(f"  [ OK ] depth.png saved ({depth_path.stat().st_size / 1024.0:.1f} KiB) -> {depth_path}")
    print_depth_stats(depth_img)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
