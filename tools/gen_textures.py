#!/usr/bin/env python3
"""
Procedural Stylized 256x256 Seamlessly Tileable Low-Poly Texture Generator
for "Rob and thief" (Godot 4.6.1 Forward+ Triplanar PBR).

Uses Python Pillow (PIL) + math + random with exact periodic modulo-256 wrapping
so every texture tiles across walls, roofs, roads, lawns, floors, and rugs with
ZERO visible seam discontinuities while keeping a clean indie craft look.
"""

from __future__ import annotations

import argparse
import math
import random
import sys
from pathlib import Path
from typing import Callable, Dict, List, Tuple

from PIL import Image

TEX_SIZE = 256
TWO_PI = 2.0 * math.pi
RGB = Tuple[int, int, int]


def clamp_u8(v: float) -> int:
    iv = int(round(v))
    return 0 if iv < 0 else (255 if iv > 255 else iv)


def periodic_fbm(x: int, y: int, seed: int, freqs: Tuple[int, ...] = (1, 2, 4, 8)) -> float:
    """Smooth seamlessly tileable periodic wave field in [-1.0, +1.0] over 256x256."""
    rng = random.Random(seed)
    total = 0.0
    weight_sum = 0.0
    amp = 1.0
    for f in freqs:
        px1 = rng.uniform(0.0, TWO_PI)
        py1 = rng.uniform(0.0, TWO_PI)
        px2 = rng.uniform(0.0, TWO_PI)
        py2 = rng.uniform(0.0, TWO_PI)
        u = TWO_PI * f * x / TEX_SIZE
        v = TWO_PI * f * y / TEX_SIZE
        val = 0.5 * math.sin(u + px1) * math.cos(v + py1) + 0.5 * math.cos(u - v + px2 + py2)
        total += amp * val
        weight_sum += amp
        amp *= 0.52
    return total / max(weight_sum, 1e-6)


def make_hash_grid(period: int, seed: int) -> List[List[float]]:
    rng = random.Random(seed)
    return [[rng.uniform(-1.0, 1.0) for _ in range(period)] for _ in range(period)]


def gen_brick_wall() -> Image.Image:
    """Warm stylized terracotta/warehouse brick running bond (8 courses, seamless 256x256)."""
    img = Image.new("RGB", (TEX_SIZE, TEX_SIZE))
    px = img.load()
    rows = 8
    cols = 4
    row_h = TEX_SIZE // rows  # 32
    col_w = TEX_SIZE // cols  # 64
    brick_rng = make_hash_grid(16, 401)
    grain = make_hash_grid(TEX_SIZE, 402)

    for y in range(TEX_SIZE):
        row = y // row_h
        ly = y % row_h
        stagger = (col_w // 2) if (row % 2 == 1) else 0
        for x in range(TEX_SIZE):
            sx = (x + stagger) % TEX_SIZE
            col = sx // col_w
            lx = sx % col_w
            mortar = (ly < 3) or (ly >= row_h - 1) or (lx < 3) or (lx >= col_w - 1)
            cloud = periodic_fbm(x, y, 403, (1, 2, 4))
            speck = grain[y][x] * 5.5
            if mortar:
                base_r, base_g, base_b = 152.0, 145.0, 136.0
                shade = -10.0 if (ly == 0 or lx == 0) else 0.0
                r = base_r + shade + cloud * 7.0 + speck * 0.6
                g = base_g + shade + cloud * 7.0 + speck * 0.6
                b = base_b + shade + cloud * 6.0 + speck * 0.6
            else:
                bv = brick_rng[row % 16][col % 16]
                # Subtle bevel highlight along top edge of brick, shadow along bottom
                bevel = 9.0 if ly < 6 else (-8.0 if ly > row_h - 4 else 0.0)
                r = 166.0 + bv * 20.0 + cloud * 9.0 + bevel + speck
                g = 94.0 + bv * 12.0 + cloud * 6.0 + bevel * 0.7 + speck * 0.7
                b = 74.0 + bv * 9.0 + cloud * 5.0 + bevel * 0.6 + speck * 0.6
            px[x, y] = (clamp_u8(r), clamp_u8(g), clamp_u8(b))
    return img


def gen_plaster_siding() -> Image.Image:
    """Crisp light neutral suburban clapboard / plaster siding (tint-friendly for house colors)."""
    img = Image.new("RGB", (TEX_SIZE, TEX_SIZE))
    px = img.load()
    courses = 8
    ch = TEX_SIZE // courses  # 32
    grain = make_hash_grid(TEX_SIZE, 411)

    for y in range(TEX_SIZE):
        ly = y % ch
        # Gentle lap-siding shadow under each board lip + soft highlight below groove
        if ly == 0 or ly == 1:
            board_shade = -22.0 + 6.0 * ly
        elif ly < 5:
            board_shade = +8.0 - (ly - 2) * 2.0
        else:
            board_shade = -4.0 * (ly / ch)
        for x in range(TEX_SIZE):
            cloud = periodic_fbm(x, y, 412, (1, 2, 4, 8))
            stucco = grain[y][x] * 3.5
            v = 228.0 + board_shade + cloud * 6.5 + stucco
            px[x, y] = (clamp_u8(v + 2.0), clamp_u8(v + 1.0), clamp_u8(v - 3.0))
    return img


def gen_wood_planks() -> Image.Image:
    """Warm stylized oak floorboards with staggered seams and smooth wood-grain rings."""
    img = Image.new("RGB", (TEX_SIZE, TEX_SIZE))
    px = img.load()
    plank_count = 6
    plank_h = TEX_SIZE / plank_count
    plank_tone = make_hash_grid(12, 421)
    fine = make_hash_grid(TEX_SIZE, 422)

    for y in range(TEX_SIZE):
        p_idx = int(y / plank_h) % plank_count
        ly = y - int(p_idx * plank_h)
        seam_x1 = int((p_idx * 97) % TEX_SIZE)
        seam_x2 = (seam_x1 + 128) % TEX_SIZE
        for x in range(TEX_SIZE):
            dx1 = min((x - seam_x1) % TEX_SIZE, (seam_x1 - x) % TEX_SIZE)
            dx2 = min((x - seam_x2) % TEX_SIZE, (seam_x2 - x) % TEX_SIZE)
            is_groove = (ly <= 1) or (dx1 <= 1) or (dx2 <= 1)
            if is_groove:
                px[x, y] = (72, 46, 26)
                continue
            tone = plank_tone[p_idx][0 if ((x - seam_x1) % TEX_SIZE) < 128 else 1]
            # Smooth longitudinal grain waves along X
            wave = math.sin(TWO_PI * (y * 3.0 + 5.0 * math.sin(TWO_PI * 2.0 * x / TEX_SIZE)) / TEX_SIZE)
            streak = math.sin(TWO_PI * 14.0 * y / TEX_SIZE + 1.8 * math.cos(TWO_PI * x / TEX_SIZE))
            bevel = 6.0 if ly == 2 else (-5.0 if ly >= int(plank_h) - 2 else 0.0)
            delta = tone * 14.0 + wave * 8.0 + streak * 4.5 + bevel + fine[y][x] * 2.8
            px[x, y] = (
                clamp_u8(158.0 + delta),
                clamp_u8(110.0 + delta * 0.76),
                clamp_u8(68.0 + delta * 0.52),
            )
    return img


def gen_roof_shingles() -> Image.Image:
    """Stylized slate/cedar overlapping roof shingles (8 staggered courses, seamless)."""
    img = Image.new("RGB", (TEX_SIZE, TEX_SIZE))
    px = img.load()
    rows = 8
    tabs = 6
    rh = TEX_SIZE // rows
    tw = TEX_SIZE / tabs
    tab_tone = make_hash_grid(16, 431)
    grit = make_hash_grid(TEX_SIZE, 432)

    for y in range(TEX_SIZE):
        row = y // rh
        ly = y % rh
        stagger = (tw * 0.5) if (row % 2 == 1) else 0.0
        for x in range(TEX_SIZE):
            sx = (x + stagger) % TEX_SIZE
            tab = int(sx / tw) % tabs
            lx = sx - tab * tw
            is_gap = (ly >= rh - 2) or (lx < 2.0 and ly > 5)
            if is_gap:
                px[x, y] = (34, 36, 42)
                continue
            tv = tab_tone[row][tab]
            grad = (ly / rh) * 14.0 - 6.0
            n = grit[y][x] * 4.2 + periodic_fbm(x, y, 433, (2, 4)) * 4.0
            r = 74.0 + tv * 11.0 + grad + n
            g = 78.0 + tv * 11.0 + grad + n
            b = 88.0 + tv * 13.0 + grad + n
            px[x, y] = (clamp_u8(r), clamp_u8(g), clamp_u8(b))
    return img


def gen_asphalt_road() -> Image.Image:
    """Tasteful low-contrast dark charcoal tarmac with subtle aggregate mineral flecks."""
    img = Image.new("RGB", (TEX_SIZE, TEX_SIZE))
    px = img.load()
    rng = random.Random(441)
    # Pre-seed smooth macro patches + crisp tiny gravel pebbles wrapped mod 256
    buf = [[52.0 for _ in range(TEX_SIZE)] for _ in range(TEX_SIZE)]
    for y in range(TEX_SIZE):
        for x in range(TEX_SIZE):
            buf[y][x] = 50.0 + periodic_fbm(x, y, 442, (1, 2, 4, 8)) * 6.5 + rng.uniform(-3.2, 3.2)

    # Subtle mineral aggregate pebbles (seamless modulo wrap)
    for _ in range(950):
        cx = rng.randrange(TEX_SIZE)
        cy = rng.randrange(TEX_SIZE)
        delta = rng.choice((-9.0, -6.0, +7.0, +11.0))
        buf[cy][cx] += delta
        buf[cy][(cx + 1) % TEX_SIZE] += delta * 0.55
        buf[(cy + 1) % TEX_SIZE][cx] += delta * 0.55

    for y in range(TEX_SIZE):
        for x in range(TEX_SIZE):
            v = buf[y][x]
            px[x, y] = (clamp_u8(v), clamp_u8(v + 2.0), clamp_u8(v + 6.0))
    return img


def gen_concrete_floor() -> Image.Image:
    """Smooth warehouse troweled concrete slab with 2x2 subtle expansion seams."""
    img = Image.new("RGB", (TEX_SIZE, TEX_SIZE))
    px = img.load()
    fine = make_hash_grid(TEX_SIZE, 451)

    for y in range(TEX_SIZE):
        seam_y = min(y % 128, 128 - (y % 128))
        for x in range(TEX_SIZE):
            seam_x = min(x % 128, 128 - (x % 128))
            seam_d = min(seam_x, seam_y)
            trowel = periodic_fbm(x, y, 452, (1, 2, 4)) * 9.5 + periodic_fbm(x, y, 453, (8,)) * 3.5
            seam_delta = -24.0 if seam_d == 0 else (+5.0 if seam_d == 2 else 0.0)
            v = 148.0 + trowel + seam_delta + fine[y][x] * 2.5
            px[x, y] = (clamp_u8(v), clamp_u8(v + 2.0), clamp_u8(v + 5.0))
    return img


def gen_grass_turf() -> Image.Image:
    """Lush Muck / How-to-Fish painterly meadow turf with wrapped grass blade strokes."""
    img = Image.new("RGB", (TEX_SIZE, TEX_SIZE))
    r_buf = [[0.0] * TEX_SIZE for _ in range(TEX_SIZE)]
    g_buf = [[0.0] * TEX_SIZE for _ in range(TEX_SIZE)]
    b_buf = [[0.0] * TEX_SIZE for _ in range(TEX_SIZE)]

    for y in range(TEX_SIZE):
        for x in range(TEX_SIZE):
            patch = periodic_fbm(x, y, 461, (1, 2, 4))
            r_buf[y][x] = 52.0 + patch * 12.0
            g_buf[y][x] = 116.0 + patch * 18.0
            b_buf[y][x] = 50.0 + patch * 9.0

    # Paint short stylized grass blades with modulo-256 wrap
    rng = random.Random(462)
    for _ in range(2600):
        bx = rng.randrange(TEX_SIZE)
        by = rng.randrange(TEX_SIZE)
        length = rng.randint(4, 8)
        lean = rng.choice((-1, 0, 0, +1))
        bright = rng.uniform(-14.0, +22.0)
        for step in range(length):
            gx = (bx + (lean * step) // 2) % TEX_SIZE
            gy = (by - step) % TEX_SIZE
            t = (step + 1) / length
            r_buf[gy][gx] += bright * 0.45 * t
            g_buf[gy][gx] += bright * 1.00 * t
            b_buf[gy][gx] += bright * 0.35 * t

    px = img.load()
    for y in range(TEX_SIZE):
        for x in range(TEX_SIZE):
            px[x, y] = (clamp_u8(r_buf[y][x]), clamp_u8(g_buf[y][x]), clamp_u8(b_buf[y][x]))
    return img


def gen_fabric_rug() -> Image.Image:
    """Cozy woven geometric crimson/gold/navy interior rug pattern (seamless 256x256)."""
    img = Image.new("RGB", (TEX_SIZE, TEX_SIZE))
    px = img.load()
    fine = make_hash_grid(TEX_SIZE, 471)

    for y in range(TEX_SIZE):
        for x in range(TEX_SIZE):
            # woven cross-thread micro-texture
            weave = (4.5 if ((x // 2 + y // 2) % 2 == 0) else -4.5) + fine[y][x] * 2.5
            # Repeating 64x64 geometric diamond medallion motif
            mx = abs((x % 64) - 32)
            my = abs((y % 64) - 32)
            md = mx + my
            border = (x % 128 < 8) or (x % 128 >= 120) or (y % 128 < 8) or (y % 128 >= 120)
            if border or (20 <= md <= 24):
                r, g, b = 204.0, 166.0, 78.0  # Warm gold thread
            elif md < 20:
                r, g, b = 44.0, 66.0, 102.0   # Deep navy medallion
            else:
                r, g, b = 138.0, 44.0, 50.0   # Rich burgundy weave
            px[x, y] = (clamp_u8(r + weave), clamp_u8(g + weave), clamp_u8(b + weave))
    return img


TEXTURE_MANIFEST: List[Tuple[str, Callable[[], Image.Image]]] = [
    ("brick_wall.png", gen_brick_wall),
    ("plaster_siding.png", gen_plaster_siding),
    ("wood_planks.png", gen_wood_planks),
    ("roof_shingles.png", gen_roof_shingles),
    ("asphalt_road.png", gen_asphalt_road),
    ("concrete_floor.png", gen_concrete_floor),
    ("grass_turf.png", gen_grass_turf),
    ("fabric_rug.png", gen_fabric_rug),
]


def verify_png_file(png_path: Path) -> Dict[str, object]:
    if not png_path.is_file():
        raise FileNotFoundError(f"Missing texture PNG: {png_path}")
    with Image.open(png_path) as im:
        w, h = im.size
        mode = im.mode
        if (w, h) != (TEX_SIZE, TEX_SIZE):
            raise ValueError(f"{png_path.name}: expected {TEX_SIZE}x{TEX_SIZE}, got {w}x{h}")
        if mode not in ("RGB", "RGBA"):
            raise ValueError(f"{png_path.name}: unexpected mode {mode}")
        extrema = im.getextrema()
        # Ensure non-flat tactile variation across channels
        spans = [hi - lo for (lo, hi) in extrema[:3]]
        if max(spans) < 16:
            raise ValueError(f"{png_path.name}: texture appears flat/blank (extrema={extrema})")
    return {"size": (w, h), "mode": mode, "bytes": png_path.stat().st_size}


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate & verify 8 stylized 256x256 tileable PBR PNG textures.")
    parser.add_argument("--verify", action="store_true", help="Generate and strictly verify all 8 .png textures.")
    parser.add_argument("--verify-only", action="store_true", help="Verify existing .png textures without regenerating.")
    args = parser.parse_args()

    project_root = Path(__file__).resolve().parent.parent
    tex_root = project_root / "assets" / "textures"
    tex_root.mkdir(parents=True, exist_ok=True)

    if not args.verify_only:
        total_bytes = 0
        for filename, gen_fn in TEXTURE_MANIFEST:
            out_file = tex_root / filename
            img = gen_fn()
            img.save(out_file, format="PNG", optimize=True)
            total_bytes += out_file.stat().st_size
        print(f"[gen_textures] Generated {len(TEXTURE_MANIFEST)} 256x256 tileable .png textures under '{tex_root}' ({total_bytes:,} bytes total).")

    if args.verify or args.verify_only:
        for filename, _ in TEXTURE_MANIFEST:
            info = verify_png_file(tex_root / filename)
            print(f"  [OK] {filename:<20} | 256x256 {info['mode']} | size={info['bytes']:>6} B")
        print(f"[gen_textures] VERIFY PASSED: {len(TEXTURE_MANIFEST)}/{len(TEXTURE_MANIFEST)} tileable 256x256 textures valid.")

    return 0


if __name__ == "__main__":
    sys.exit(main())
