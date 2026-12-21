#!/usr/bin/env python3
"""
Procedural Stylized 256x256 Seamlessly Tileable PBR Texture Pipeline
for "Rob and thief" (Godot 4.6.1 Forward+ Triplanar PBR — Wave G1 Overhaul).

Generates 8 complete 3-map PBR material sets (24 seamless 256x256 PNGs total):
  - <name>.png        : Rich stylized Albedo / BaseColor (preserving exact legacy filenames!)
  - <name>_normal.png : True OpenGL/Godot tangent-space Normal map via wrapped 3x3 Sobel height filter
  - <name>_rough.png  : Physically motivated Roughness map (mortar vs brick, wood grain vs polish, damp tarmac puddles)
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
HeightGrid = List[List[float]]
PBRSet = Tuple[Image.Image, Image.Image, Image.Image]


def clamp_u8(v: float) -> int:
    iv = int(round(v))
    return 0 if iv < 0 else (255 if iv > 255 else iv)


def clamp01(v: float) -> float:
    return 0.0 if v < 0.0 else (1.0 if v > 1.0 else v)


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


def sobel_height_to_normal(height: HeightGrid, strength: float = 2.8) -> Image.Image:
    """
    Convert a periodic [0..1] heightfield into an OpenGL/Godot tangent-space normal map.
    Godot 4 standard normal convention: +X right (R), +Y down/OpenGL-up (G), +Z out (B).
    Uses exact modulo-256 wrap so normal gradients have ZERO border seams!
    """
    img = Image.new("RGB", (TEX_SIZE, TEX_SIZE))
    px = img.load()
    n = TEX_SIZE
    for y in range(n):
        ym = (y - 1) % n
        yp = (y + 1) % n
        row_m = height[ym]
        row_0 = height[y]
        row_p = height[yp]
        for x in range(n):
            xm = (x - 1) % n
            xp = (x + 1) % n
            # 3x3 Sobel partial derivatives
            dh_dx = (
                (row_m[xp] + 2.0 * row_0[xp] + row_p[xp])
                - (row_m[xm] + 2.0 * row_0[xm] + row_p[xm])
            ) * 0.125
            dh_dy = (
                (row_p[xm] + 2.0 * row_p[x] + row_p[xp])
                - (row_m[xm] + 2.0 * row_m[x] + row_m[xp])
            ) * 0.125
            nx = -dh_dx * strength
            ny = -dh_dy * strength
            nz = 1.0
            inv_len = 1.0 / math.sqrt(nx * nx + ny * ny + nz * nz)
            nx *= inv_len
            ny *= inv_len
            nz *= inv_len
            px[x, y] = (
                clamp_u8((nx * 0.5 + 0.5) * 255.0),
                clamp_u8((ny * 0.5 + 0.5) * 255.0),
                clamp_u8((nz * 0.5 + 0.5) * 255.0),
            )
    return img


def rough_grid_to_image(rough: HeightGrid) -> Image.Image:
    """Encode [0..1] roughness grid into an RGB PNG (Godot roughness_texture reads channel R/G)."""
    img = Image.new("RGB", (TEX_SIZE, TEX_SIZE))
    px = img.load()
    for y in range(TEX_SIZE):
        row = rough[y]
        for x in range(TEX_SIZE):
            v = clamp_u8(clamp01(row[x]) * 255.0)
            px[x, y] = (v, v, v)
    return img


def gen_brick_wall() -> PBRSet:
    """Warm stylized terracotta/warehouse brick running bond (8 courses, recessed mortar relief)."""
    albedo = Image.new("RGB", (TEX_SIZE, TEX_SIZE))
    px = albedo.load()
    height: HeightGrid = [[0.0] * TEX_SIZE for _ in range(TEX_SIZE)]
    rough: HeightGrid = [[0.85] * TEX_SIZE for _ in range(TEX_SIZE)]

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
            micro = periodic_fbm(x, y, 404, (8, 16))
            speck = grain[y][x] * 5.5
            if mortar:
                base_r, base_g, base_b = 148.0, 141.0, 132.0
                shade = -11.0 if (ly == 0 or lx == 0) else 0.0
                r = base_r + shade + cloud * 7.0 + speck * 0.6
                g = base_g + shade + cloud * 7.0 + speck * 0.6
                b = base_b + shade + cloud * 6.0 + speck * 0.6
                # Deep recessed sandy mortar joint
                edge_d = min(ly if ly < 3 else (row_h - ly), lx if lx < 3 else (col_w - lx))
                height[y][x] = clamp01(0.14 + 0.08 * edge_d + cloud * 0.04 + grain[y][x] * 0.03)
                rough[y][x] = clamp01(0.95 + grain[y][x] * 0.04)
            else:
                bv = brick_rng[row % 16][col % 16]
                # Chamfered brick rim falloff near mortar joints for crisp normal bevels!
                dist_edge = min(ly - 3, (row_h - 2) - ly, lx - 3, (col_w - 2) - lx)
                chamfer = min(1.0, max(0.0, dist_edge / 3.5))
                bevel = 9.0 if ly < 6 else (-8.0 if ly > row_h - 4 else 0.0)
                r = 168.0 + bv * 21.0 + cloud * 9.0 + micro * 4.5 + bevel + speck
                g = 95.0 + bv * 12.0 + cloud * 6.0 + micro * 3.0 + bevel * 0.7 + speck * 0.7
                b = 74.0 + bv * 9.0 + cloud * 5.0 + micro * 2.5 + bevel * 0.6 + speck * 0.6
                height[y][x] = clamp01(0.45 + 0.44 * chamfer + bv * 0.05 + micro * 0.05 + grain[y][x] * 0.02)
                # Kiln-fired clay face is slightly smoother than porous mortar
                rough[y][x] = clamp01(0.72 - bv * 0.07 - chamfer * 0.05 + micro * 0.06)
            px[x, y] = (clamp_u8(r), clamp_u8(g), clamp_u8(b))

    return albedo, sobel_height_to_normal(height, 4.4), rough_grid_to_image(rough)


def gen_plaster_siding() -> PBRSet:
    """Crisp suburban clapboard / painted stucco lap siding (8 courses, crisp overlap shadow lip)."""
    albedo = Image.new("RGB", (TEX_SIZE, TEX_SIZE))
    px = albedo.load()
    height: HeightGrid = [[0.0] * TEX_SIZE for _ in range(TEX_SIZE)]
    rough: HeightGrid = [[0.78] * TEX_SIZE for _ in range(TEX_SIZE)]

    courses = 8
    ch = TEX_SIZE // courses  # 32
    grain = make_hash_grid(TEX_SIZE, 411)

    for y in range(TEX_SIZE):
        ly = y % ch
        if ly == 0 or ly == 1:
            board_shade = -22.0 + 6.0 * ly
            lap_h = 0.18 + 0.14 * ly
        elif ly < 5:
            board_shade = +8.0 - (ly - 2) * 2.0
            lap_h = 0.86 - (ly - 2) * 0.03
        else:
            board_shade = -4.0 * (ly / ch)
            # Sawtooth clapboard profile tapering smoothly down toward next overlap
            lap_h = 0.78 - 0.36 * ((ly - 5) / float(ch - 5))
        for x in range(TEX_SIZE):
            cloud = periodic_fbm(x, y, 412, (1, 2, 4, 8))
            brush = math.sin(TWO_PI * 24.0 * y / TEX_SIZE + 0.6 * math.sin(TWO_PI * 2.0 * x / TEX_SIZE))
            stucco = grain[y][x] * 3.5
            v = 228.0 + board_shade + cloud * 6.5 + brush * 1.6 + stucco
            px[x, y] = (clamp_u8(v + 2.0), clamp_u8(v + 1.0), clamp_u8(v - 3.0))
            height[y][x] = clamp01(lap_h + cloud * 0.035 + brush * 0.015 + grain[y][x] * 0.015)
            rough[y][x] = clamp01((0.88 if ly < 2 else 0.66) - cloud * 0.06 + grain[y][x] * 0.03)

    return albedo, sobel_height_to_normal(height, 3.6), rough_grid_to_image(rough)


def gen_wood_planks() -> PBRSet:
    """Warm satin-varnished oak floorboards with staggered seams, beveled edges, and carved wood-grain relief."""
    albedo = Image.new("RGB", (TEX_SIZE, TEX_SIZE))
    px = albedo.load()
    height: HeightGrid = [[0.0] * TEX_SIZE for _ in range(TEX_SIZE)]
    rough: HeightGrid = [[0.55] * TEX_SIZE for _ in range(TEX_SIZE)]

    plank_count = 6
    plank_h = TEX_SIZE / plank_count
    plank_tone = make_hash_grid(12, 421)
    fine = make_hash_grid(TEX_SIZE, 422)

    for y in range(TEX_SIZE):
        p_idx = int(y / plank_h) % plank_count
        ly = y - int(p_idx * plank_h)
        p_span = int((p_idx + 1) * plank_h) - int(p_idx * plank_h)
        seam_x1 = int((p_idx * 97) % TEX_SIZE)
        seam_x2 = (seam_x1 + 128) % TEX_SIZE
        for x in range(TEX_SIZE):
            dx1 = min((x - seam_x1) % TEX_SIZE, (seam_x1 - x) % TEX_SIZE)
            dx2 = min((x - seam_x2) % TEX_SIZE, (seam_x2 - x) % TEX_SIZE)
            d_end = min(dx1, dx2)
            is_groove = (ly <= 1) or (d_end <= 1)
            if is_groove:
                px[x, y] = (70, 44, 25)
                height[y][x] = 0.12
                rough[y][x] = 0.94
                continue
            tone = plank_tone[p_idx][0 if ((x - seam_x1) % TEX_SIZE) < 128 else 1]
            wave = math.sin(TWO_PI * (y * 3.0 + 5.0 * math.sin(TWO_PI * 2.0 * x / TEX_SIZE)) / TEX_SIZE)
            streak = math.sin(TWO_PI * 14.0 * y / TEX_SIZE + 1.8 * math.cos(TWO_PI * x / TEX_SIZE))
            chamfer = min(1.0, min(ly - 1, p_span - 1 - ly, d_end - 1) / 3.0)
            bevel = 6.5 if ly == 2 else (-5.5 if ly >= p_span - 2 else 0.0)
            delta = tone * 14.0 + wave * 8.5 + streak * 4.8 + bevel + fine[y][x] * 2.8
            px[x, y] = (
                clamp_u8(160.0 + delta),
                clamp_u8(111.0 + delta * 0.76),
                clamp_u8(68.0 + delta * 0.52),
            )
            height[y][x] = clamp01(0.46 + 0.36 * chamfer + wave * 0.045 + streak * 0.035 + fine[y][x] * 0.015)
            # Satin varnished hardwood planks gleam softly along dense grain ridges!
            rough[y][x] = clamp01(0.46 - tone * 0.06 - streak * 0.07 + fine[y][x] * 0.03)

    return albedo, sobel_height_to_normal(height, 3.8), rough_grid_to_image(rough)


def gen_roof_shingles() -> PBRSet:
    """Overlapping slate/architectural roof shingles (8 staggered courses, stepped shadow relief)."""
    albedo = Image.new("RGB", (TEX_SIZE, TEX_SIZE))
    px = albedo.load()
    height: HeightGrid = [[0.0] * TEX_SIZE for _ in range(TEX_SIZE)]
    rough: HeightGrid = [[0.78] * TEX_SIZE for _ in range(TEX_SIZE)]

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
                px[x, y] = (32, 34, 40)
                height[y][x] = 0.10
                rough[y][x] = 0.96
                continue
            tv = tab_tone[row][tab]
            grad = (ly / rh) * 14.0 - 6.0
            fbm = periodic_fbm(x, y, 433, (2, 4, 8))
            n = grit[y][x] * 4.2 + fbm * 4.2
            r = 74.0 + tv * 11.0 + grad + n
            g = 78.0 + tv * 11.0 + grad + n
            b = 89.0 + tv * 13.0 + grad + n
            px[x, y] = (clamp_u8(r), clamp_u8(g), clamp_u8(b))
            # Lower lip of shingle sits highest before dropping sharply at shadow step!
            step_h = 0.38 + 0.48 * (ly / float(rh - 2)) + tv * 0.05 + fbm * 0.04 + grit[y][x] * 0.025
            height[y][x] = clamp01(step_h)
            rough[y][x] = clamp01(0.74 - fbm * 0.08 + grit[y][x] * 0.05)

    return albedo, sobel_height_to_normal(height, 4.2), rough_grid_to_image(rough)


def gen_asphalt_road() -> PBRSet:
    """Rain-damp charcoal tarmac with mineral aggregate relief & subtle damp puddle roughness variation."""
    albedo = Image.new("RGB", (TEX_SIZE, TEX_SIZE))
    px = albedo.load()
    rng = random.Random(441)

    buf = [[50.0 for _ in range(TEX_SIZE)] for _ in range(TEX_SIZE)]
    height: HeightGrid = [[0.45] * TEX_SIZE for _ in range(TEX_SIZE)]
    rough: HeightGrid = [[0.84] * TEX_SIZE for _ in range(TEX_SIZE)]

    for y in range(TEX_SIZE):
        for x in range(TEX_SIZE):
            macro = periodic_fbm(x, y, 442, (1, 2, 4, 8))
            micro = rng.uniform(-3.0, 3.0)
            buf[y][x] = 48.0 + macro * 6.5 + micro
            height[y][x] = 0.50 + macro * 0.14 + micro * 0.015

    # Mineral aggregate pebbles (seamless modulo wrap)
    for _ in range(1100):
        cx = rng.randrange(TEX_SIZE)
        cy = rng.randrange(TEX_SIZE)
        delta = rng.choice((-8.0, -5.0, +7.5, +11.5))
        buf[cy][cx] += delta
        buf[cy][(cx + 1) % TEX_SIZE] += delta * 0.55
        buf[(cy + 1) % TEX_SIZE][cx] += delta * 0.55
        h_bump = 0.12 if delta > 0 else -0.08
        height[cy][cx] += h_bump
        height[cy][(cx + 1) % TEX_SIZE] += h_bump * 0.55
        height[(cy + 1) % TEX_SIZE][cx] += h_bump * 0.55

    for y in range(TEX_SIZE):
        for x in range(TEX_SIZE):
            puddle = periodic_fbm(x, y, 443, (1, 2, 3))
            v = buf[y][x]
            # Subtle tarmac moisture variation (world-space mirror puddles are driven by wet_asphalt.gdshader,
            # so tile roughness stays in satin-matte [0.68..0.90] with zero repeating daylight leopard-spot glare!)
            if puddle < -0.18:
                wet_t = min(1.0, (-0.18 - puddle) / 0.36)
                v = v * (1.0 - 0.14 * wet_t)
                height[y][x] = height[y][x] * (1.0 - 0.45 * wet_t) + 0.38 * wet_t
                rough[y][x] = clamp01(0.86 * (1.0 - wet_t) + 0.68 * wet_t)
            else:
                height[y][x] = clamp01(height[y][x])
                rough[y][x] = clamp01(0.86 + (height[y][x] - 0.5) * 0.14)
            px[x, y] = (clamp_u8(v), clamp_u8(v + 2.0), clamp_u8(v + 6.0))

    return albedo, sobel_height_to_normal(height, 3.4), rough_grid_to_image(rough)


def gen_concrete_floor() -> PBRSet:
    """Polished warehouse troweled concrete slab with 2x2 chamfered expansion joints & satin sheen."""
    albedo = Image.new("RGB", (TEX_SIZE, TEX_SIZE))
    px = albedo.load()
    height: HeightGrid = [[0.0] * TEX_SIZE for _ in range(TEX_SIZE)]
    rough: HeightGrid = [[0.62] * TEX_SIZE for _ in range(TEX_SIZE)]
    fine = make_hash_grid(TEX_SIZE, 451)

    for y in range(TEX_SIZE):
        seam_y = min(y % 128, 128 - (y % 128))
        for x in range(TEX_SIZE):
            seam_x = min(x % 128, 128 - (x % 128))
            seam_d = min(seam_x, seam_y)
            trowel = periodic_fbm(x, y, 452, (1, 2, 4))
            swirl = periodic_fbm(x, y, 453, (8, 16))
            seam_delta = -26.0 if seam_d == 0 else (-12.0 if seam_d == 1 else (+5.0 if seam_d == 2 else 0.0))
            v = 148.0 + trowel * 9.5 + swirl * 3.5 + seam_delta + fine[y][x] * 2.4
            px[x, y] = (clamp_u8(v), clamp_u8(v + 2.0), clamp_u8(v + 5.0))
            if seam_d <= 1:
                height[y][x] = 0.14 + 0.16 * seam_d
                rough[y][x] = 0.94
            else:
                chamfer = min(1.0, (seam_d - 1) / 3.0)
                height[y][x] = clamp01(0.52 + 0.26 * chamfer + trowel * 0.06 + swirl * 0.03 + fine[y][x] * 0.015)
                # Troweled warehouse concrete catches warm industrial overhead spotlights!
                rough[y][x] = clamp01(0.54 - trowel * 0.10 + swirl * 0.05)

    return albedo, sobel_height_to_normal(height, 3.5), rough_grid_to_image(rough)


def gen_grass_turf() -> PBRSet:
    """Lush painterly night-dewy meadow turf with wrapped grass blade relief & dew-sheen roughness."""
    albedo = Image.new("RGB", (TEX_SIZE, TEX_SIZE))
    r_buf = [[0.0] * TEX_SIZE for _ in range(TEX_SIZE)]
    g_buf = [[0.0] * TEX_SIZE for _ in range(TEX_SIZE)]
    b_buf = [[0.0] * TEX_SIZE for _ in range(TEX_SIZE)]
    height: HeightGrid = [[0.35] * TEX_SIZE for _ in range(TEX_SIZE)]
    rough: HeightGrid = [[0.82] * TEX_SIZE for _ in range(TEX_SIZE)]

    for y in range(TEX_SIZE):
        for x in range(TEX_SIZE):
            patch = periodic_fbm(x, y, 461, (1, 2, 4))
            r_buf[y][x] = 50.0 + patch * 12.0
            g_buf[y][x] = 115.0 + patch * 18.0
            b_buf[y][x] = 49.0 + patch * 9.0
            height[y][x] = 0.36 + patch * 0.10

    rng = random.Random(462)
    for _ in range(2800):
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
            height[gy][gx] = min(1.0, height[gy][gx] + 0.09 * t)

    px = albedo.load()
    for y in range(TEX_SIZE):
        for x in range(TEX_SIZE):
            px[x, y] = (clamp_u8(r_buf[y][x]), clamp_u8(g_buf[y][x]), clamp_u8(b_buf[y][x]))
            h = clamp01(height[y][x])
            height[y][x] = h
            rough[y][x] = clamp01(0.88 - h * 0.20)

    return albedo, sobel_height_to_normal(height, 3.0), rough_grid_to_image(rough)


def gen_fabric_rug() -> PBRSet:
    """Woven geometric crimson/gold/navy interior rug with cross-warp thread normal relief."""
    albedo = Image.new("RGB", (TEX_SIZE, TEX_SIZE))
    px = albedo.load()
    height: HeightGrid = [[0.5] * TEX_SIZE for _ in range(TEX_SIZE)]
    rough: HeightGrid = [[0.88] * TEX_SIZE for _ in range(TEX_SIZE)]
    fine = make_hash_grid(TEX_SIZE, 471)

    for y in range(TEX_SIZE):
        for x in range(TEX_SIZE):
            warp = 1.0 if ((x // 2 + y // 2) % 2 == 0) else -1.0
            weave = warp * 5.0 + fine[y][x] * 2.5
            mx = abs((x % 64) - 32)
            my = abs((y % 64) - 32)
            md = mx + my
            border = (x % 128 < 8) or (x % 128 >= 120) or (y % 128 < 8) or (y % 128 >= 120)
            if border or (20 <= md <= 24):
                r, g, b = 206.0, 168.0, 78.0  # Embroidered gold thread (raised & silkier)
                h_base = 0.68
                r_base = 0.62
            elif md < 20:
                r, g, b = 44.0, 66.0, 104.0   # Deep navy medallion
                h_base = 0.52
                r_base = 0.86
            else:
                r, g, b = 138.0, 44.0, 50.0   # Rich burgundy wool pile
                h_base = 0.48
                r_base = 0.90
            px[x, y] = (clamp_u8(r + weave), clamp_u8(g + weave), clamp_u8(b + weave))
            height[y][x] = clamp01(h_base + warp * 0.11 + fine[y][x] * 0.03)
            rough[y][x] = clamp01(r_base - warp * 0.03 + fine[y][x] * 0.03)

    return albedo, sobel_height_to_normal(height, 2.8), rough_grid_to_image(rough)


PBR_TEXTURE_SETS: List[Tuple[str, Callable[[], PBRSet]]] = [
    ("brick_wall", gen_brick_wall),
    ("plaster_siding", gen_plaster_siding),
    ("wood_planks", gen_wood_planks),
    ("roof_shingles", gen_roof_shingles),
    ("asphalt_road", gen_asphalt_road),
    ("concrete_floor", gen_concrete_floor),
    ("grass_turf", gen_grass_turf),
    ("fabric_rug", gen_fabric_rug),
]


def verify_png_file(png_path: Path, kind: str = "albedo") -> Dict[str, object]:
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
        spans = [hi - lo for (lo, hi) in extrema[:3]]
        min_span = 8 if kind in ("normal", "rough") else 16
        if max(spans) < min_span:
            raise ValueError(f"{png_path.name}: {kind} map appears flat/blank (extrema={extrema})")
        if kind == "normal":
            # Blue channel (+Z normal) in valid tangent-space normal map must stay positive (>127)
            if extrema[2][1] < 200 or extrema[2][0] < 80:
                raise ValueError(f"{png_path.name}: invalid tangent-space normal Z range {extrema[2]}")
    return {"size": (w, h), "mode": mode, "bytes": png_path.stat().st_size}


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate & verify 24 stylized 256x256 tileable PBR PNG textures (8 sets x 3 maps).")
    parser.add_argument("--verify", action="store_true", help="Generate and strictly verify all 24 PBR .png textures.")
    parser.add_argument("--verify-only", action="store_true", help="Verify existing 24 PBR .png textures without regenerating.")
    args = parser.parse_args()

    project_root = Path(__file__).resolve().parent.parent
    tex_root = project_root / "assets" / "textures"
    tex_root.mkdir(parents=True, exist_ok=True)

    if not args.verify_only:
        total_bytes = 0
        written_count = 0
        for stem, gen_fn in PBR_TEXTURE_SETS:
            albedo_im, normal_im, rough_im = gen_fn()
            for suffix, im in (("", albedo_im), ("_normal", normal_im), ("_rough", rough_im)):
                out_file = tex_root / f"{stem}{suffix}.png"
                im.save(out_file, format="PNG", optimize=True)
                total_bytes += out_file.stat().st_size
                written_count += 1
        print(
            f"[gen_textures] Generated {written_count} 256x256 tileable PBR .png maps "
            f"({len(PBR_TEXTURE_SETS)} sets: albedo + normal + rough) under '{tex_root}' ({total_bytes:,} bytes total)."
        )

    if args.verify or args.verify_only:
        verified = 0
        for stem, _ in PBR_TEXTURE_SETS:
            for suffix, kind in (("", "albedo"), ("_normal", "normal"), ("_rough", "rough")):
                fname = f"{stem}{suffix}.png"
                info = verify_png_file(tex_root / fname, kind=kind)
                verified += 1
                print(f"  [OK] {fname:<26} | 256x256 {info['mode']} ({kind:<6}) | size={info['bytes']:>6} B")
        print(f"[gen_textures] VERIFY PASSED: {verified}/{len(PBR_TEXTURE_SETS) * 3} tileable 256x256 PBR maps valid.")

    return 0


if __name__ == "__main__":
    sys.exit(main())
