#!/usr/bin/env python3
"""
Procedural Low-Poly Flat-Shaded PBR glTF 2.0 (.glb) Asset Generator & Verifier
for "Rob and thief" (Godot 4.6.1 Forward+ / Jolt Physics).

Pure Python 3.12 stdlib only (struct, json, math, pathlib, argparse, sys).
Generates all 36 articulated / static .glb models under assets/models/ with:
  - Binary glTF 2.0 header (magic=0x46546C67, version=2)
  - 4-byte padded JSON chunk (0x20 space) + 4-byte padded BIN chunk (0x00 null)
  - Unindexed split-vertex triangles with exact unit flat face normals
  - Exact float32 min/max bounds on POSITION and NORMAL accessors
  - Clean Muck / How-to-Fish inspired PBR materials + KHR_materials_emissive_strength
"""

from __future__ import annotations

import argparse
import json
import math
import struct
import sys
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

Vec3 = Tuple[float, float, float]
Mat4 = List[List[float]]

GLB_MAGIC = 0x46546C67
GLB_VERSION = 2
CHUNK_JSON = 0x4E4F534A
CHUNK_BIN = 0x004E4942
COMPONENT_FLOAT = 5126
TARGET_ARRAY_BUFFER = 34962


# =============================================================================
# 1. IEEE-754 Float32 & 3D Linear Algebra Utilities
# =============================================================================

def f32(val: float) -> float:
    """Round Python float64 to exact IEEE-754 float32 for bit-accurate bounds."""
    return struct.unpack("<f", struct.pack("<f", float(val)))[0]


def v3(x: float, y: float, z: float) -> Vec3:
    return (float(x), float(y), float(z))


def v_add(a: Vec3, b: Vec3) -> Vec3:
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def v_sub(a: Vec3, b: Vec3) -> Vec3:
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def v_mul(a: Vec3, s: float) -> Vec3:
    return (a[0] * s, a[1] * s, a[2] * s)


def v_dot(a: Vec3, b: Vec3) -> float:
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def v_cross(a: Vec3, b: Vec3) -> Vec3:
    return (
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    )


def v_len(a: Vec3) -> float:
    return math.sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2])


def v_norm(a: Vec3) -> Optional[Vec3]:
    length = v_len(a)
    if length < 1e-9:
        return None
    inv = 1.0 / length
    nx, ny, nz = f32(a[0] * inv), f32(a[1] * inv), f32(a[2] * inv)
    nlen = math.sqrt(nx * nx + ny * ny + nz * nz)
    if nlen < 1e-9:
        return None
    return (f32(nx / nlen), f32(ny / nlen), f32(nz / nlen))


def mat4_identity() -> Mat4:
    return [
        [1.0, 0.0, 0.0, 0.0],
        [0.0, 1.0, 0.0, 0.0],
        [0.0, 0.0, 1.0, 0.0],
        [0.0, 0.0, 0.0, 1.0],
    ]


def mat4_mul(a: Mat4, b: Mat4) -> Mat4:
    out = [[0.0] * 4 for _ in range(4)]
    for r in range(4):
        for c in range(4):
            out[r][c] = (
                a[r][0] * b[0][c]
                + a[r][1] * b[1][c]
                + a[r][2] * b[2][c]
                + a[r][3] * b[3][c]
            )
    return out


def mat4_translate(tx: float, ty: float, tz: float) -> Mat4:
    return [
        [1.0, 0.0, 0.0, float(tx)],
        [0.0, 1.0, 0.0, float(ty)],
        [0.0, 0.0, 1.0, float(tz)],
        [0.0, 0.0, 0.0, 1.0],
    ]


def mat4_scale(sx: float, sy: float, sz: float) -> Mat4:
    return [
        [float(sx), 0.0, 0.0, 0.0],
        [0.0, float(sy), 0.0, 0.0],
        [0.0, 0.0, float(sz), 0.0],
        [0.0, 0.0, 0.0, 1.0],
    ]


def mat4_rot_x(rad: float) -> Mat4:
    c, s = math.cos(rad), math.sin(rad)
    return [
        [1.0, 0.0, 0.0, 0.0],
        [0.0, c, -s, 0.0],
        [0.0, s, c, 0.0],
        [0.0, 0.0, 0.0, 1.0],
    ]


def mat4_rot_y(rad: float) -> Mat4:
    c, s = math.cos(rad), math.sin(rad)
    return [
        [c, 0.0, s, 0.0],
        [0.0, 1.0, 0.0, 0.0],
        [-s, 0.0, c, 0.0],
        [0.0, 0.0, 0.0, 1.0],
    ]


def mat4_rot_z(rad: float) -> Mat4:
    c, s = math.cos(rad), math.sin(rad)
    return [
        [c, -s, 0.0, 0.0],
        [s, c, 0.0, 0.0],
        [0.0, 0.0, 1.0, 0.0],
        [0.0, 0.0, 0.0, 1.0],
    ]


def mat4_trs(
    pos: Vec3 = (0.0, 0.0, 0.0),
    rot_deg: Vec3 = (0.0, 0.0, 0.0),
    scale: Vec3 = (1.0, 1.0, 1.0),
) -> Mat4:
    rx = math.radians(rot_deg[0])
    ry = math.radians(rot_deg[1])
    rz = math.radians(rot_deg[2])
    m = mat4_translate(pos[0], pos[1], pos[2])
    if abs(ry) > 1e-9:
        m = mat4_mul(m, mat4_rot_y(ry))
    if abs(rx) > 1e-9:
        m = mat4_mul(m, mat4_rot_x(rx))
    if abs(rz) > 1e-9:
        m = mat4_mul(m, mat4_rot_z(rz))
    if scale != (1.0, 1.0, 1.0):
        m = mat4_mul(m, mat4_scale(scale[0], scale[1], scale[2]))
    return m


def mat4_det3(m: Mat4) -> float:
    return (
        m[0][0] * (m[1][1] * m[2][2] - m[1][2] * m[2][1])
        - m[0][1] * (m[1][0] * m[2][2] - m[1][2] * m[2][0])
        + m[0][2] * (m[1][0] * m[2][1] - m[1][1] * m[2][0])
    )


def mat4_apply(m: Mat4, p: Vec3) -> Vec3:
    return (
        m[0][0] * p[0] + m[0][1] * p[1] + m[0][2] * p[2] + m[0][3],
        m[1][0] * p[0] + m[1][1] * p[1] + m[1][2] * p[2] + m[1][3],
        m[2][0] * p[0] + m[2][1] * p[1] + m[2][2] * p[2] + m[2][3],
    )


def quat_from_euler_deg(rx_deg: float, ry_deg: float, rz_deg: float) -> List[float]:
    """Convert intrinsic Y-X-Z Euler angles (degrees) to glTF quaternion [x, y, z, w]."""
    hx = math.radians(rx_deg) * 0.5
    hy = math.radians(ry_deg) * 0.5
    hz = math.radians(rz_deg) * 0.5
    cx, sx = math.cos(hx), math.sin(hx)
    cy, sy = math.cos(hy), math.sin(hy)
    cz, sz = math.cos(hz), math.sin(hz)
    # q = qY * qX * qZ
    qx = cy * sx * cz + sy * cx * sz
    qy = sy * cx * cz - cy * sx * sz
    qz = cy * cx * sz - sy * sx * cz
    qw = cy * cx * cz + sy * sx * sz
    qlen = math.sqrt(qx * qx + qy * qy + qz * qz + qw * qw)
    return [f32(qx / qlen), f32(qy / qlen), f32(qz / qlen), f32(qw / qlen)]


# =============================================================================
# 2. PBR Material Palette (Muck + How to Fish Low-Poly Contrast Style)
# =============================================================================

MATERIAL_PALETTE: Dict[str, Dict[str, object]] = {
    # Matte Cloth & Character Surfaces (roughness ~0.86 - 0.92, metallic 0.0)
    "mask_tintable": {
        "baseColor": [0.88, 0.90, 0.94, 1.0],
        "metallic": 0.0,
        "roughness": 0.88,
    },
    "skin_pill": {
        "baseColor": [0.92, 0.73, 0.58, 1.0],
        "metallic": 0.0,
        "roughness": 0.86,
    },
    "eye_white": {
        "baseColor": [0.97, 0.98, 0.99, 1.0],
        "metallic": 0.0,
        "roughness": 0.24,
    },
    "eye_pupil": {
        "baseColor": [0.03, 0.03, 0.04, 1.0],
        "metallic": 0.0,
        "roughness": 0.12,
    },
    "cloth_dark": {
        "baseColor": [0.13, 0.14, 0.18, 1.0],
        "metallic": 0.0,
        "roughness": 0.90,
    },
    "cloth_pants": {
        "baseColor": [0.18, 0.21, 0.27, 1.0],
        "metallic": 0.0,
        "roughness": 0.89,
    },
    "cloth_civ_teal": {
        "baseColor": [0.19, 0.48, 0.54, 1.0],
        "metallic": 0.0,
        "roughness": 0.88,
    },
    "cloth_civ_cream": {
        "baseColor": [0.84, 0.80, 0.71, 1.0],
        "metallic": 0.0,
        "roughness": 0.88,
    },
    "cloth_guard_suit": {
        "baseColor": [0.14, 0.15, 0.20, 1.0],
        "metallic": 0.0,
        "roughness": 0.86,
    },
    "cloth_police_navy": {
        "baseColor": [0.09, 0.19, 0.42, 1.0],
        "metallic": 0.0,
        "roughness": 0.86,
    },
    "cloth_swat_olive": {
        "baseColor": [0.13, 0.17, 0.15, 1.0],
        "metallic": 0.05,
        "roughness": 0.85,
    },
    "cloth_crimson": {
        "baseColor": [0.72, 0.11, 0.13, 1.0],
        "metallic": 0.0,
        "roughness": 0.85,
    },
    "kevlar_olive": {
        "baseColor": [0.26, 0.33, 0.22, 1.0],
        "metallic": 0.05,
        "roughness": 0.86,
    },
    "ceramic_tan": {
        "baseColor": [0.52, 0.46, 0.34, 1.0],
        "metallic": 0.10,
        "roughness": 0.80,
    },
    "rubber_black": {
        "baseColor": [0.08, 0.08, 0.10, 1.0],
        "metallic": 0.0,
        "roughness": 0.88,
    },
    "wood_warm": {
        "baseColor": [0.46, 0.26, 0.12, 1.0],
        "metallic": 0.0,
        "roughness": 0.80,
    },
    "wood_walnut": {
        "baseColor": [0.30, 0.17, 0.09, 1.0],
        "metallic": 0.0,
        "roughness": 0.84,
    },
    "wood_light": {
        "baseColor": [0.70, 0.52, 0.31, 1.0],
        "metallic": 0.0,
        "roughness": 0.78,
    },
    "foliage_dark": {
        "baseColor": [0.10, 0.28, 0.13, 1.0],
        "metallic": 0.0,
        "roughness": 0.90,
    },
    "foliage_mid": {
        "baseColor": [0.16, 0.40, 0.18, 1.0],
        "metallic": 0.0,
        "roughness": 0.88,
    },
    "foliage_bright": {
        "baseColor": [0.24, 0.50, 0.22, 1.0],
        "metallic": 0.0,
        "roughness": 0.86,
    },
    "safe_steel": {
        "baseColor": [0.34, 0.38, 0.44, 1.0],
        "metallic": 0.82,
        "roughness": 0.28,
    },
    "folder_manila": {
        "baseColor": [0.85, 0.72, 0.43, 1.0],
        "metallic": 0.0,
        "roughness": 0.86,
    },
    "paper_white": {
        "baseColor": [0.95, 0.95, 0.93, 1.0],
        "metallic": 0.0,
        "roughness": 0.84,
    },
    "ziptie_yellow": {
        "baseColor": [0.94, 0.77, 0.10, 1.0],
        "metallic": 0.08,
        "roughness": 0.52,
    },
    "marble_dark": {
        "baseColor": [0.11, 0.12, 0.15, 1.0],
        "metallic": 0.12,
        "roughness": 0.28,
    },
    "card_vip_blue": {
        "baseColor": [0.09, 0.32, 0.72, 1.0],
        "metallic": 0.40,
        "roughness": 0.26,
    },
    # Shiny Metals, Gold, Weapons & Vehicles (metallic ~0.65 - 0.96, roughness ~0.16 - 0.38)
    "gold_shiny": {
        "baseColor": [1.00, 0.78, 0.18, 1.0],
        "metallic": 0.95,
        "roughness": 0.18,
    },
    "steel_bright": {
        "baseColor": [0.83, 0.86, 0.90, 1.0],
        "metallic": 0.92,
        "roughness": 0.20,
    },
    "gunmetal": {
        "baseColor": [0.22, 0.24, 0.28, 1.0],
        "metallic": 0.90,
        "roughness": 0.24,
    },
    "cast_iron": {
        "baseColor": [0.15, 0.16, 0.18, 1.0],
        "metallic": 0.85,
        "roughness": 0.38,
    },
    "crowbar_red": {
        "baseColor": [0.78, 0.12, 0.10, 1.0],
        "metallic": 0.68,
        "roughness": 0.30,
    },
    "van_navy": {
        "baseColor": [0.14, 0.21, 0.32, 1.0],
        "metallic": 0.60,
        "roughness": 0.35,
    },
    "appliance_white": {
        "baseColor": [0.88, 0.90, 0.92, 1.0],
        "metallic": 0.25,
        "roughness": 0.32,
    },
    "glass_dark": {
        "baseColor": [0.07, 0.11, 0.16, 1.0],
        "metallic": 0.22,
        "roughness": 0.12,
    },
    # Glowing Emissive Accents (strict [0..1] emissiveFactor + KHR_materials_emissive_strength)
    "emissive_red": {
        "baseColor": [1.00, 0.18, 0.12, 1.0],
        "metallic": 0.10,
        "roughness": 0.20,
        "emissive": [1.00, 0.12, 0.08],
        "emissiveStrength": 3.0,
    },
    "emissive_amber": {
        "baseColor": [1.00, 0.62, 0.12, 1.0],
        "metallic": 0.10,
        "roughness": 0.20,
        "emissive": [1.00, 0.55, 0.08],
        "emissiveStrength": 2.6,
    },
    "emissive_green": {
        "baseColor": [0.18, 1.00, 0.42, 1.0],
        "metallic": 0.10,
        "roughness": 0.20,
        "emissive": [0.15, 1.00, 0.38],
        "emissiveStrength": 2.5,
    },
    "emissive_cyan": {
        "baseColor": [0.20, 0.90, 1.00, 1.0],
        "metallic": 0.15,
        "roughness": 0.15,
        "emissive": [0.16, 0.85, 1.00],
        "emissiveStrength": 2.8,
    },
    "emissive_headlight": {
        "baseColor": [1.00, 0.96, 0.84, 1.0],
        "metallic": 0.10,
        "roughness": 0.18,
        "emissive": [1.00, 0.94, 0.78],
        "emissiveStrength": 2.5,
    },
}


# =============================================================================
# 3. Faceted Flat-Shaded MeshBuilder & Binary glTF 2.0 Scene Exporter
# =============================================================================

class MeshBuilder:
    """Collects split-vertex flat-shaded triangles grouped by material name."""

    def __init__(self, name: str) -> None:
        self.name = name
        # mat_name -> list of (p0, p1, p2) in CCW outward order
        self.tris_by_mat: Dict[str, List[Tuple[Vec3, Vec3, Vec3]]] = {}

    def is_empty(self) -> bool:
        return not any(self.tris_by_mat.values())

    def add_tri(
        self,
        p0: Vec3,
        p1: Vec3,
        p2: Vec3,
        mat: str,
        xform: Optional[Mat4] = None,
    ) -> None:
        if mat not in MATERIAL_PALETTE:
            raise KeyError(f"Unknown material '{mat}'")
        if xform is not None:
            tp0 = mat4_apply(xform, p0)
            tp1 = mat4_apply(xform, p1)
            tp2 = mat4_apply(xform, p2)
            if mat4_det3(xform) < 0.0:
                tp1, tp2 = tp2, tp1
        else:
            tp0, tp1, tp2 = p0, p1, p2

        n = v_norm(v_cross(v_sub(tp1, tp0), v_sub(tp2, tp0)))
        if n is None:
            return  # Skip zero-area degenerate triangles
        self.tris_by_mat.setdefault(mat, []).append((tp0, tp1, tp2))

    def add_quad(
        self,
        p0: Vec3,
        p1: Vec3,
        p2: Vec3,
        p3: Vec3,
        mat: str,
        xform: Optional[Mat4] = None,
    ) -> None:
        """Emit 2 triangles for CCW outward quad (p0 -> p1 -> p2 -> p3)."""
        self.add_tri(p0, p1, p2, mat, xform)
        self.add_tri(p0, p2, p3, mat, xform)

    def merge(self, other: "MeshBuilder", xform: Optional[Mat4] = None) -> None:
        for mat, tris in other.tris_by_mat.items():
            for p0, p1, p2 in tris:
                self.add_tri(p0, p1, p2, mat, xform)

    def add_box(
        self,
        size: Vec3,
        mat: str,
        center: Vec3 = (0.0, 0.0, 0.0),
        xform: Optional[Mat4] = None,
    ) -> None:
        hx, hy, hz = size[0] * 0.5, size[1] * 0.5, size[2] * 0.5
        cx, cy, cz = center
        x0, x1 = cx - hx, cx + hx
        y0, y1 = cy - hy, cy + hy
        z0, z1 = cz - hz, cz + hz
        # +Z, -Z, +X, -X, +Y, -Y (all CCW from outside)
        self.add_quad((x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1), mat, xform)
        self.add_quad((x1, y0, z0), (x0, y0, z0), (x0, y1, z0), (x1, y1, z0), mat, xform)
        self.add_quad((x1, y0, z1), (x1, y0, z0), (x1, y1, z0), (x1, y1, z1), mat, xform)
        self.add_quad((x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0), mat, xform)
        self.add_quad((x0, y1, z1), (x1, y1, z1), (x1, y1, z0), (x0, y1, z0), mat, xform)
        self.add_quad((x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1), mat, xform)

    def add_tapered_box(
        self,
        bot_size: Tuple[float, float],
        top_size: Tuple[float, float],
        height: float,
        mat: str,
        base_center: Vec3 = (0.0, 0.0, 0.0),
        top_offset: Tuple[float, float] = (0.0, 0.0),
        xform: Optional[Mat4] = None,
    ) -> None:
        """Tapered rectangular frustum from y=base_center.y to base_center.y + height."""
        bx, bz = bot_size[0] * 0.5, bot_size[1] * 0.5
        tx, tz = top_size[0] * 0.5, top_size[1] * 0.5
        cx, y0, cz = base_center
        y1 = y0 + height
        tcx, tcz = cx + top_offset[0], cz + top_offset[1]

        b0 = (cx - bx, y0, cz + bz)
        b1 = (cx + bx, y0, cz + bz)
        b2 = (cx + bx, y0, cz - bz)
        b3 = (cx - bx, y0, cz - bz)

        t0 = (tcx - tx, y1, tcz + tz)
        t1 = (tcx + tx, y1, tcz + tz)
        t2 = (tcx + tx, y1, tcz - tz)
        t3 = (tcx - tx, y1, tcz - tz)

        self.add_quad(b0, b1, t1, t0, mat, xform)  # +Z
        self.add_quad(b1, b2, t2, t1, mat, xform)  # +X
        self.add_quad(b2, b3, t3, t2, mat, xform)  # -Z
        self.add_quad(b3, b0, t0, t3, mat, xform)  # -X
        self.add_quad(t0, t1, t2, t3, mat, xform)  # +Y
        self.add_quad(b3, b2, b1, b0, mat, xform)  # -Y

    def add_loft(
        self,
        rings: Sequence[Sequence[Vec3]],
        mat: str,
        cap_bottom: bool = True,
        cap_top: bool = True,
        xform: Optional[Mat4] = None,
    ) -> None:
        """
        Loft a sequence of rings ordered from bottom to top.
        Each ring has N>=3 vertices ordered CCW when viewed from +Y
        (e.g. (cx + rx*cos(t), y, cz - rz*sin(t)) for t in 0..2pi).
        """
        if len(rings) < 2:
            return
        n = len(rings[0])
        for k in range(len(rings) - 1):
            ra = rings[k]
            rb = rings[k + 1]
            for i in range(n):
                ni = (i + 1) % n
                self.add_quad(ra[i], ra[ni], rb[ni], rb[i], mat, xform)

        if cap_bottom:
            r0 = rings[0]
            c0 = (
                sum(p[0] for p in r0) / n,
                sum(p[1] for p in r0) / n,
                sum(p[2] for p in r0) / n,
            )
            for i in range(n):
                ni = (i + 1) % n
                self.add_tri(c0, r0[ni], r0[i], mat, xform)

        if cap_top:
            rt = rings[-1]
            ct = (
                sum(p[0] for p in rt) / n,
                sum(p[1] for p in rt) / n,
                sum(p[2] for p in rt) / n,
            )
            for i in range(n):
                ni = (i + 1) % n
                self.add_tri(ct, rt[i], rt[ni], mat, xform)

    def add_cylinder(
        self,
        r_bot: float,
        r_top: float,
        height: float,
        mat: str,
        segments: int = 8,
        base_center: Vec3 = (0.0, 0.0, 0.0),
        scale_xz: Tuple[float, float] = (1.0, 1.0),
        cap_bottom: bool = True,
        cap_top: bool = True,
        xform: Optional[Mat4] = None,
    ) -> None:
        cx, y0, cz = base_center
        y1 = y0 + height
        sx, sz = scale_xz
        ring_bot: List[Vec3] = []
        ring_top: List[Vec3] = []
        for i in range(segments):
            ang = (2.0 * math.pi * i) / segments
            ca, sa = math.cos(ang), math.sin(ang)
            ring_bot.append((cx + r_bot * sx * ca, y0, cz - r_bot * sz * sa))
            ring_top.append((cx + r_top * sx * ca, y1, cz - r_top * sz * sa))
        self.add_loft(
            [ring_bot, ring_top],
            mat,
            cap_bottom=cap_bottom and r_bot > 1e-6,
            cap_top=cap_top and r_top > 1e-6,
            xform=xform,
        )

    def add_pill_capsule(
        self,
        radius: float,
        cyl_height: float,
        mat: str,
        segments: int = 10,
        cap_rings: int = 3,
        base_center: Vec3 = (0.0, 0.0, 0.0),
        scale_xz: Tuple[float, float] = (1.0, 1.0),
        xform: Optional[Mat4] = None,
    ) -> None:
        """Low-poly upright pill/capsule resting with bottom pole at base_center."""
        cx, y0, cz = base_center
        sx, sz = scale_xz
        rings: List[List[Vec3]] = []

        # Bottom hemisphere rings (from -pi/2 + step to 0)
        for j in range(1, cap_rings + 1):
            phi = -0.5 * math.pi + (0.5 * math.pi * j) / cap_rings
            ry = y0 + radius + radius * math.sin(phi)
            rr = radius * math.cos(phi)
            ring = []
            for i in range(segments):
                ang = (2.0 * math.pi * i) / segments
                ring.append((cx + rr * sx * math.cos(ang), ry, cz - rr * sz * math.sin(ang)))
            rings.append(ring)

        # Top hemisphere rings (from 0 to +pi/2 - step)
        if cyl_height > 1e-5:
            for j in range(0, cap_rings):
                phi = (0.5 * math.pi * j) / cap_rings
                ry = y0 + radius + cyl_height + radius * math.sin(phi)
                rr = radius * math.cos(phi)
                ring = []
                for i in range(segments):
                    ang = (2.0 * math.pi * i) / segments
                    ring.append((cx + rr * sx * math.cos(ang), ry, cz - rr * sz * math.sin(ang)))
                rings.append(ring)
        else:
            for j in range(1, cap_rings):
                phi = (0.5 * math.pi * j) / cap_rings
                ry = y0 + radius + radius * math.sin(phi)
                rr = radius * math.cos(phi)
                ring = []
                for i in range(segments):
                    ang = (2.0 * math.pi * i) / segments
                    ring.append((cx + rr * sx * math.cos(ang), ry, cz - rr * sz * math.sin(ang)))
                rings.append(ring)

        self.add_loft(rings, mat, cap_bottom=False, cap_top=False, xform=xform)
        # Bottom pole fan (-Y) and Top pole fan (+Y)
        bot_pole = (cx, y0, cz)
        top_pole = (cx, y0 + 2.0 * radius + cyl_height, cz)
        r_first = rings[0]
        r_last = rings[-1]
        for i in range(segments):
            ni = (i + 1) % segments
            self.add_tri(bot_pole, r_first[ni], r_first[i], mat, xform)
            self.add_tri(top_pole, r_last[i], r_last[ni], mat, xform)

    def add_uv_sphere(
        self,
        radius: float,
        mat: str,
        center: Vec3 = (0.0, 0.0, 0.0),
        segments: int = 10,
        rings_count: int = 6,
        scale: Vec3 = (1.0, 1.0, 1.0),
        xform: Optional[Mat4] = None,
    ) -> None:
        cx, cy, cz = center
        sx, sy, sz = scale
        rings: List[List[Vec3]] = []
        for j in range(1, rings_count):
            phi = -0.5 * math.pi + (math.pi * j) / rings_count
            ry = cy + radius * sy * math.sin(phi)
            rr = radius * math.cos(phi)
            ring = []
            for i in range(segments):
                ang = (2.0 * math.pi * i) / segments
                ring.append((cx + rr * sx * math.cos(ang), ry, cz - rr * sz * math.sin(ang)))
            rings.append(ring)
        self.add_loft(rings, mat, cap_bottom=False, cap_top=False, xform=xform)
        bot_pole = (cx, cy - radius * sy, cz)
        top_pole = (cx, cy + radius * sy, cz)
        for i in range(segments):
            ni = (i + 1) % segments
            self.add_tri(bot_pole, rings[0][ni], rings[0][i], mat, xform)
            self.add_tri(top_pole, rings[-1][i], rings[-1][ni], mat, xform)

    def add_torus(
        self,
        major_r: float,
        minor_r: float,
        mat: str,
        center: Vec3 = (0.0, 0.0, 0.0),
        major_segs: int = 12,
        minor_segs: int = 6,
        arc_rad: float = 2.0 * math.pi,
        xform: Optional[Mat4] = None,
    ) -> None:
        """Torus lying in the XZ plane around +Y axis."""
        cx, cy, cz = center
        closed = abs(arc_rad - 2.0 * math.pi) < 1e-5
        steps = major_segs if closed else major_segs + 1
        tube_rings: List[List[Vec3]] = []
        for i in range(steps):
            u = (arc_rad * i) / major_segs
            cu, su = math.cos(u), math.sin(u)
            ring = []
            for j in range(minor_segs):
                v = (2.0 * math.pi * j) / minor_segs
                cv, sv = math.cos(v), math.sin(v)
                rr = major_r + minor_r * cv
                ring.append((cx + rr * cu, cy + minor_r * sv, cz - rr * su))
            tube_rings.append(ring)

        ring_count = len(tube_rings)
        limit = ring_count if closed else ring_count - 1
        for i in range(limit):
            ni = (i + 1) % ring_count
            ra = tube_rings[i]
            rb = tube_rings[ni]
            for j in range(minor_segs):
                nj = (j + 1) % minor_segs
                # Check outward normal: along u (+tangent is (-su, 0, -cu)) and v (+sv is +Y)
                self.add_quad(ra[j], rb[j], rb[nj], ra[nj], mat, xform)


class GLTFSceneBuilder:
    """Builds a hierarchical glTF 2.0 scene and writes binary .glb files."""

    def __init__(self, scene_name: str) -> None:
        self.scene_name = scene_name
        self.nodes: List[Dict[str, object]] = []
        self.node_meshes: List[Optional[MeshBuilder]] = []
        self.root_indices: List[int] = []
        self._used_names: set[str] = set()

    def add_node(
        self,
        name: str,
        mesh: Optional[MeshBuilder] = None,
        parent: Optional[int] = None,
        translation: Optional[Vec3] = None,
        rotation_deg: Optional[Vec3] = None,
        scale: Optional[Vec3] = None,
    ) -> int:
        if name in self._used_names:
            raise ValueError(f"Duplicate node name '{name}' in scene '{self.scene_name}'")
        self._used_names.add(name)

        idx = len(self.nodes)
        nd: Dict[str, object] = {"name": name}
        if translation is not None and translation != (0.0, 0.0, 0.0):
            nd["translation"] = [f32(translation[0]), f32(translation[1]), f32(translation[2])]
        if rotation_deg is not None and rotation_deg != (0.0, 0.0, 0.0):
            nd["rotation"] = quat_from_euler_deg(rotation_deg[0], rotation_deg[1], rotation_deg[2])
        if scale is not None and scale != (1.0, 1.0, 1.0):
            nd["scale"] = [f32(scale[0]), f32(scale[1]), f32(scale[2])]

        self.nodes.append(nd)
        self.node_meshes.append(mesh)

        if parent is None:
            self.root_indices.append(idx)
        else:
            children = self.nodes[parent].setdefault("children", [])
            assert isinstance(children, list)
            children.append(idx)
        return idx

    def to_glb_bytes(self) -> bytes:
        bin_buffer = bytearray()
        buffer_views: List[Dict[str, object]] = []
        accessors: List[Dict[str, object]] = []
        materials: List[Dict[str, object]] = []
        mat_index_map: Dict[str, int] = {}
        meshes_json: List[Dict[str, object]] = []
        uses_emissive_strength = False

        def get_material_index(mat_name: str) -> int:
            nonlocal uses_emissive_strength
            if mat_name in mat_index_map:
                return mat_index_map[mat_name]
            spec = MATERIAL_PALETTE[mat_name]
            mat_entry: Dict[str, object] = {
                "name": mat_name,
                "pbrMetallicRoughness": {
                    "baseColorFactor": [float(c) for c in spec["baseColor"]],  # type: ignore[index]
                    "metallicFactor": float(spec["metallic"]),  # type: ignore[arg-type]
                    "roughnessFactor": float(spec["roughness"]),  # type: ignore[arg-type]
                },
            }
            if "emissive" in spec:
                mat_entry["emissiveFactor"] = [float(c) for c in spec["emissive"]]  # type: ignore[index]
                strength = float(spec.get("emissiveStrength", 1.0))  # type: ignore[arg-type]
                if strength > 1.0:
                    uses_emissive_strength = True
                    mat_entry["extensions"] = {
                        "KHR_materials_emissive_strength": {
                            "emissiveStrength": strength
                        }
                    }
            idx = len(materials)
            materials.append(mat_entry)
            mat_index_map[mat_name] = idx
            return idx

        def append_vec3_accessor(vecs: List[Vec3], name: str) -> int:
            assert len(vecs) > 0
            # Pad to 4-byte alignment
            while len(bin_buffer) % 4 != 0:
                bin_buffer.append(0)
            byte_offset = len(bin_buffer)

            min_x = min_y = min_z = float("inf")
            max_x = max_y = max_z = float("-inf")

            for vx, vy, vz in vecs:
                fx, fy, fz = f32(vx), f32(vy), f32(vz)
                if fx < min_x:
                    min_x = fx
                if fy < min_y:
                    min_y = fy
                if fz < min_z:
                    min_z = fz
                if fx > max_x:
                    max_x = fx
                if fy > max_y:
                    max_y = fy
                if fz > max_z:
                    max_z = fz
                bin_buffer.extend(struct.pack("<fff", fx, fy, fz))

            byte_length = len(bin_buffer) - byte_offset
            bv_idx = len(buffer_views)
            buffer_views.append(
                {
                    "buffer": 0,
                    "byteOffset": byte_offset,
                    "byteLength": byte_length,
                    "target": TARGET_ARRAY_BUFFER,
                }
            )
            acc_idx = len(accessors)
            accessors.append(
                {
                    "name": name,
                    "bufferView": bv_idx,
                    "byteOffset": 0,
                    "componentType": COMPONENT_FLOAT,
                    "count": len(vecs),
                    "type": "VEC3",
                    "min": [min_x, min_y, min_z],
                    "max": [max_x, max_y, max_z],
                }
            )
            return acc_idx

        nodes_out: List[Dict[str, object]] = []
        for idx, nd in enumerate(self.nodes):
            nd_copy = dict(nd)
            mb = self.node_meshes[idx]
            if mb is not None and not mb.is_empty():
                primitives: List[Dict[str, object]] = []
                for mat_name, tris in mb.tris_by_mat.items():
                    if not tris:
                        continue
                    positions: List[Vec3] = []
                    normals: List[Vec3] = []
                    for p0, p1, p2 in tris:
                        q0 = (f32(p0[0]), f32(p0[1]), f32(p0[2]))
                        q1 = (f32(p1[0]), f32(p1[1]), f32(p1[2]))
                        q2 = (f32(p2[0]), f32(p2[1]), f32(p2[2]))
                        n = v_norm(v_cross(v_sub(q1, q0), v_sub(q2, q0)))
                        if n is None:
                            continue
                        positions.extend((q0, q1, q2))
                        normals.extend((n, n, n))
                    if not positions:
                        continue
                    pos_acc = append_vec3_accessor(positions, f"{mb.name}_{mat_name}_POS")
                    nrm_acc = append_vec3_accessor(normals, f"{mb.name}_{mat_name}_NRM")
                    mat_idx = get_material_index(mat_name)
                    primitives.append(
                        {
                            "attributes": {"POSITION": pos_acc, "NORMAL": nrm_acc},
                            "material": mat_idx,
                            "mode": 4,
                        }
                    )
                if primitives:
                    mesh_idx = len(meshes_json)
                    meshes_json.append({"name": mb.name, "primitives": primitives})
                    nd_copy["mesh"] = mesh_idx
            nodes_out.append(nd_copy)

        if len(bin_buffer) == 0:
            raise ValueError(f"Scene '{self.scene_name}' produced empty binary geometry")

        unpadded_bin_len = len(bin_buffer)
        while len(bin_buffer) % 4 != 0:
            bin_buffer.append(0x00)

        gltf_dict: Dict[str, object] = {
            "asset": {
                "version": "2.0",
                "generator": "rob-and-thief gen_glb_assets.py",
            },
            "scene": 0,
            "scenes": [{"name": self.scene_name, "nodes": self.root_indices}],
            "nodes": nodes_out,
            "meshes": meshes_json,
            "materials": materials,
            "accessors": accessors,
            "bufferViews": buffer_views,
            "buffers": [{"byteLength": unpadded_bin_len}],
        }
        if uses_emissive_strength:
            gltf_dict["extensionsUsed"] = ["KHR_materials_emissive_strength"]

        json_raw = json.dumps(gltf_dict, separators=(",", ":")).encode("utf-8")
        json_pad = (4 - (len(json_raw) % 4)) % 4
        json_chunk = json_raw + (b" " * json_pad)
        bin_chunk = bytes(bin_buffer)

        total_length = 12 + 8 + len(json_chunk) + 8 + len(bin_chunk)
        header = struct.pack("<III", GLB_MAGIC, GLB_VERSION, total_length)
        chunk0 = struct.pack("<II", len(json_chunk), CHUNK_JSON) + json_chunk
        chunk1 = struct.pack("<II", len(bin_chunk), CHUNK_BIN) + bin_chunk
        return header + chunk0 + chunk1

    def save(self, out_path: Path) -> int:
        out_path.parent.mkdir(parents=True, exist_ok=True)
        data = self.to_glb_bytes()
        out_path.write_bytes(data)
        return len(data)


# =============================================================================
# 4. Character & First-Person Hand Procedural Generators (6 Models)
# =============================================================================

def _add_five_finger_hand(
    mb: MeshBuilder,
    skin_mat: str,
    side: int,
    palm_origin: Vec3 = (0.0, 0.0, 0.0),
    fp_pose: bool = False,
) -> None:
    """
    Build a crisp low-poly 5-fingered hand (palm + thumb + index/middle/ring/pinky).
    side: -1 for Left hand, +1 for Right hand.
    If fp_pose=True, palm faces inward/down extending fingers forward along -Z.
    If fp_pose=False, hangs naturally downward (-Y) from wrist at palm_origin.
    """
    hand_local = MeshBuilder("hand_local")
    # Faceted palm block (slightly wider at knuckles)
    hand_local.add_tapered_box(
        bot_size=(0.088, 0.040),
        top_size=(0.074, 0.044),
        height=0.082,
        mat=skin_mat,
        base_center=(0.0, -0.082, 0.0),
    )
    # Four fingers hanging along -Y with slight curl toward -Z
    finger_specs = [
        # (x_offset_for_right_hand, len1, len2, width)
        (-0.031, 0.036, 0.028, 0.017),  # Index (inner)
        (-0.010, 0.042, 0.031, 0.018),  # Middle
        (+0.011, 0.038, 0.028, 0.017),  # Ring
        (+0.031, 0.030, 0.023, 0.015),  # Pinky (outer)
    ]
    for fx, l1, l2, fw in finger_specs:
        px = fx * float(side)
        # Proximal phalanx
        hand_local.add_tapered_box(
            bot_size=(fw * 0.88, fw * 0.88),
            top_size=(fw, fw),
            height=l1,
            mat=skin_mat,
            base_center=(px, -0.082 - l1, -0.004),
        )
        # Distal phalanx curled slightly forward (-Z)
        hand_local.add_tapered_box(
            bot_size=(fw * 0.72, fw * 0.72),
            top_size=(fw * 0.86, fw * 0.86),
            height=l2,
            mat=skin_mat,
            base_center=(px, -0.082 - l1 - l2, -0.012),
            top_offset=(0.0, 0.008),
        )

    # Opposable 2-segment thumb jutting inward & forward (-Z)
    thumb_x = -0.046 * float(side)
    thumb_xf = mat4_trs(
        pos=(thumb_x, -0.038, -0.012),
        rot_deg=(28.0, 0.0, -32.0 * float(side)),
    )
    hand_local.add_tapered_box(
        bot_size=(0.019, 0.019),
        top_size=(0.023, 0.022),
        height=0.036,
        mat=skin_mat,
        base_center=(0.0, -0.036, 0.0),
        xform=thumb_xf,
    )
    thumb_tip_xf = mat4_mul(thumb_xf, mat4_trs(pos=(0.0, -0.036, 0.0), rot_deg=(18.0, 0.0, 0.0)))
    hand_local.add_tapered_box(
        bot_size=(0.015, 0.015),
        top_size=(0.019, 0.019),
        height=0.028,
        mat=skin_mat,
        base_center=(0.0, -0.028, 0.0),
        xform=thumb_tip_xf,
    )

    if fp_pose:
        # Grip-ready FP hand: palm/grip pocket centered around (0, 0, 0), fingers curled naturally forward (-Z)
        pose = mat4_trs(
            pos=(palm_origin[0] - 0.012 * float(side), palm_origin[1] + 0.018, palm_origin[2] + 0.055),
            rot_deg=(62.0, -14.0 * float(side), -26.0 * float(side)),
            scale=(1.12, 1.12, 1.12),
        )
    else:
        pose = mat4_trs(pos=palm_origin, rot_deg=(8.0, 0.0, 0.0))

    mb.merge(hand_local, pose)


def _build_chunky_leg(pant_mat: str, boot_mat: str, knee_pad_mat: Optional[str] = None) -> MeshBuilder:
    """Hip-pivoted leg (y=0 down to y=-0.72, resting cleanly at world Y=0 when hip=0.72)."""
    mb = MeshBuilder("Leg")
    # Thigh
    mb.add_tapered_box(
        bot_size=(0.135, 0.145),
        top_size=(0.165, 0.175),
        height=0.28,
        mat=pant_mat,
        base_center=(0.0, -0.28, 0.0),
    )
    # Shin
    mb.add_tapered_box(
        bot_size=(0.125, 0.130),
        top_size=(0.138, 0.145),
        height=0.24,
        mat=pant_mat,
        base_center=(0.0, -0.52, 0.0),
    )
    if knee_pad_mat is not None:
        mb.add_box((0.148, 0.095, 0.045), knee_pad_mat, center=(0.0, -0.30, -0.072))
    # Chunky boot cuff + vamp + thick lugged sole (facing -Z)
    mb.add_tapered_box(
        bot_size=(0.155, 0.250),
        top_size=(0.140, 0.155),
        height=0.14,
        mat=boot_mat,
        base_center=(0.0, -0.66, -0.038),
        top_offset=(0.0, 0.038),
    )
    mb.add_box((0.168, 0.060, 0.275), "rubber_black", center=(0.0, -0.69, -0.042))
    return mb


def _build_character_arm(
    sleeve_mat: str,
    skin_mat: str,
    side: int,
    pauldron_mat: Optional[str] = None,
) -> MeshBuilder:
    """Shoulder-pivoted arm with sleeve cuff and 5-fingered low-poly hand."""
    mb = MeshBuilder("LeftArm" if side < 0 else "RightArm")
    # Shoulder cap + upper arm
    mb.add_tapered_box(
        bot_size=(0.115, 0.118),
        top_size=(0.138, 0.142),
        height=0.23,
        mat=sleeve_mat,
        base_center=(0.0, -0.21, 0.0),
    )
    if pauldron_mat is not None:
        mb.add_tapered_box(
            bot_size=(0.155, 0.158),
            top_size=(0.135, 0.140),
            height=0.12,
            mat=pauldron_mat,
            base_center=(0.015 * side, -0.10, 0.0),
        )
    # Forearm angled slightly forward
    mb.add_tapered_box(
        bot_size=(0.098, 0.102),
        top_size=(0.116, 0.118),
        height=0.22,
        mat=sleeve_mat,
        base_center=(0.0, -0.43, -0.018),
        top_offset=(0.0, 0.018),
    )
    _add_five_finger_hand(mb, skin_mat=skin_mat, side=side, palm_origin=(0.0, -0.43, -0.018), fp_pose=False)
    return mb


def gen_burglar_player(out_path: Path) -> int:
    """
    characters/burglar_player.glb
    Nodes: PillHead, MaskMesh, LeftGooglyEye, RightGooglyEye,
           Torso (with children Armor_Lv1, Armor_Lv2, Armor_Lv3),
           LeftArm, RightArm, LeftLeg, RightLeg.
    """
    scene = GLTFSceneBuilder("BurglarPlayer")

    # 1. Torso (center at Y=0.96, spans Y=0.72..1.30)
    torso_mb = MeshBuilder("TorsoMesh")
    torso_mb.add_tapered_box(
        bot_size=(0.36, 0.22),
        top_size=(0.46, 0.27),
        height=0.52,
        mat="cloth_dark",
        base_center=(0.0, -0.22, 0.0),
    )
    # Hoodie front pocket & collar rim
    torso_mb.add_tapered_box(
        bot_size=(0.26, 0.04),
        top_size=(0.22, 0.03),
        height=0.16,
        mat="cloth_pants",
        base_center=(0.0, -0.16, -0.13),
    )
    # Utility belt + shiny gold buckle
    torso_mb.add_box((0.38, 0.06, 0.24), "rubber_black", center=(0.0, -0.21, 0.0))
    torso_mb.add_box((0.08, 0.068, 0.03), "gold_shiny", center=(0.0, -0.21, -0.125))
    torso_idx = scene.add_node("Torso", mesh=torso_mb, translation=(0.0, 0.96, 0.0))

    # Child Armor_Lv1: Light Kevlar Vest (15% DR)
    armor1 = MeshBuilder("ArmorLv1Mesh")
    armor1.add_tapered_box(
        bot_size=(0.39, 0.25),
        top_size=(0.48, 0.29),
        height=0.38,
        mat="kevlar_olive",
        base_center=(0.0, -0.12, 0.0),
    )
    armor1.add_box((0.10, 0.14, 0.30), "rubber_black", center=(-0.14, 0.24, 0.0))
    armor1.add_box((0.10, 0.14, 0.30), "rubber_black", center=(+0.14, 0.24, 0.0))
    scene.add_node("Armor_Lv1", mesh=armor1, parent=torso_idx)

    # Child Armor_Lv2: Medium Ceramic Plate Carrier + Pouches (30% DR)
    armor2 = MeshBuilder("ArmorLv2Mesh")
    armor2.add_tapered_box(
        bot_size=(0.42, 0.28),
        top_size=(0.51, 0.32),
        height=0.42,
        mat="ceramic_tan",
        base_center=(0.0, -0.14, 0.0),
    )
    armor2.add_box((0.28, 0.24, 0.045), "gunmetal", center=(0.0, 0.06, -0.165))
    armor2.add_box((0.28, 0.24, 0.045), "gunmetal", center=(0.0, 0.06, +0.165))
    for px in (-0.11, 0.0, +0.11):
        armor2.add_box((0.075, 0.11, 0.05), "kevlar_olive", center=(px, -0.05, -0.175))
    scene.add_node("Armor_Lv2", mesh=armor2, parent=torso_idx)

    # Child Armor_Lv3: Heavy Juggernaut Steel/Gold Ballistic Rig (45% DR)
    armor3 = MeshBuilder("ArmorLv3Mesh")
    armor3.add_tapered_box(
        bot_size=(0.46, 0.31),
        top_size=(0.55, 0.35),
        height=0.46,
        mat="gunmetal",
        base_center=(0.0, -0.16, 0.0),
    )
    # Armored ballistic gorget collar + shoulder pauldrons + gold trim
    armor3.add_cylinder(
        r_bot=0.19,
        r_top=0.21,
        height=0.10,
        mat="gunmetal",
        segments=10,
        base_center=(0.0, 0.28, 0.0),
    )
    armor3.add_box((0.32, 0.26, 0.055), "steel_bright", center=(0.0, 0.06, -0.185))
    armor3.add_box((0.14, 0.05, 0.062), "gold_shiny", center=(0.0, 0.16, -0.19))
    armor3.add_box((0.15, 0.14, 0.26), "gunmetal", center=(-0.31, 0.22, 0.0))
    armor3.add_box((0.15, 0.14, 0.26), "gunmetal", center=(+0.31, 0.22, 0.0))
    scene.add_node("Armor_Lv3", mesh=armor3, parent=torso_idx)

    # 2. PillHead (thumb/pill-shaped head+neck at Y=1.30)
    pill_mb = MeshBuilder("PillHeadMesh")
    # Integrated neck + thumb/pill head silhouette
    pill_mb.add_cylinder(
        r_bot=0.115,
        r_top=0.135,
        height=0.10,
        mat="skin_pill",
        segments=10,
        base_center=(0.0, -0.02, 0.0),
    )
    pill_mb.add_pill_capsule(
        radius=0.155,
        cyl_height=0.15,
        mat="skin_pill",
        segments=12,
        cap_rings=4,
        base_center=(0.0, 0.03, 0.0),
        scale_xz=(0.96, 1.02),
    )
    head_idx = scene.add_node("PillHead", mesh=pill_mb, translation=(0.0, 1.30, 0.0))

    # Separate MaskMesh (balaclava ski-mask wrapping PillHead, leaving eye band exposed)
    mask_mb = MeshBuilder("MaskMesh")
    # Lower jaw/neck mask wrap
    mask_mb.add_cylinder(
        r_bot=0.145,
        r_top=0.166,
        height=0.15,
        mat="mask_tintable",
        segments=12,
        base_center=(0.0, 0.02, 0.0),
        scale_xz=(0.98, 1.04),
    )
    # Back-of-head panel bridging behind eye band
    mask_mb.add_tapered_box(
        bot_size=(0.30, 0.18),
        top_size=(0.30, 0.18),
        height=0.11,
        mat="mask_tintable",
        base_center=(0.0, 0.16, 0.075),
    )
    # Upper beanie dome + rolled ski-mask cuff + top nubbin
    mask_mb.add_pill_capsule(
        radius=0.166,
        cyl_height=0.05,
        mat="mask_tintable",
        segments=12,
        cap_rings=4,
        base_center=(0.0, 0.22, 0.0),
        scale_xz=(0.98, 1.04),
    )
    mask_mb.add_torus(
        major_r=0.158,
        minor_r=0.024,
        mat="mask_tintable",
        center=(0.0, 0.27, 0.0),
        major_segs=12,
        minor_segs=6,
    )
    mask_mb.add_uv_sphere(0.036, "mask_tintable", center=(0.0, 0.56, 0.01), segments=8, rings_count=5)
    scene.add_node("MaskMesh", mesh=mask_mb, parent=head_idx)

    # Asymmetric Googly Eyes (protruding white eyeballs + wacky off-axis black pupils)
    left_eye_mb = MeshBuilder("LeftGooglyEyeMesh")
    left_eye_mb.add_uv_sphere(0.056, "eye_white", center=(0.0, 0.0, 0.0), segments=10, rings_count=6)
    left_eye_mb.add_uv_sphere(
        0.026,
        "eye_pupil",
        center=(0.010, 0.008, -0.046),
        segments=8,
        rings_count=5,
        scale=(1.0, 1.0, 0.55),
    )
    scene.add_node("LeftGooglyEye", mesh=left_eye_mb, parent=head_idx, translation=(-0.068, 0.225, -0.152))

    right_eye_mb = MeshBuilder("RightGooglyEyeMesh")
    right_eye_mb.add_uv_sphere(0.044, "eye_white", center=(0.0, 0.0, 0.0), segments=10, rings_count=6)
    right_eye_mb.add_uv_sphere(
        0.021,
        "eye_pupil",
        center=(0.009, -0.009, -0.036),
        segments=8,
        rings_count=5,
        scale=(1.0, 1.0, 0.55),
    )
    scene.add_node("RightGooglyEye", mesh=right_eye_mb, parent=head_idx, translation=(+0.068, 0.205, -0.148))

    # 3. Articulated Limbs (5-fingered hands + chunky boots)
    scene.add_node("LeftArm", mesh=_build_character_arm("cloth_dark", "skin_pill", side=-1), translation=(-0.31, 1.24, 0.0))
    scene.add_node("RightArm", mesh=_build_character_arm("cloth_dark", "skin_pill", side=+1), translation=(+0.31, 1.24, 0.0))
    scene.add_node("LeftLeg", mesh=_build_chunky_leg("cloth_pants", "rubber_black"), translation=(-0.13, 0.72, 0.0))
    scene.add_node("RightLeg", mesh=_build_chunky_leg("cloth_pants", "rubber_black"), translation=(+0.13, 0.72, 0.0))

    return scene.save(out_path)


def gen_fp_hands(out_path: Path) -> int:
    """
    characters/fp_hands.glb
    Nodes: LeftHand (-0.16, -0.04, 0.0), RightHand (+0.16, -0.04, 0.0).
    Clean local origins with grip pocket right at (0, 0, 0) (no double-offsetting!).
    """
    scene = GLTFSceneBuilder("FirstPersonHands")
    for side, node_name in ((-1, "LeftHand"), (+1, "RightHand")):
        mb = MeshBuilder(f"{node_name}Mesh")
        # Forearm sleeve cuff extending back/down toward camera (+Z / -Y) from wrist
        cuff_xf = mat4_trs(pos=(0.015 * side, -0.045, 0.145), rot_deg=(68.0, -10.0 * side, 0.0))
        mb.add_tapered_box(
            bot_size=(0.098, 0.090),
            top_size=(0.118, 0.108),
            height=0.20,
            mat="cloth_dark",
            base_center=(0.0, -0.10, 0.0),
            xform=cuff_xf,
        )
        _add_five_finger_hand(mb, skin_mat="skin_pill", side=side, palm_origin=(0.0, 0.0, 0.0), fp_pose=True)
        scene.add_node(node_name, mesh=mb, translation=(0.16 * side, -0.04, 0.0))
    return scene.save(out_path)


def _gen_npc_variant(out_path: Path, variant: str) -> int:
    """
    Shared articulated NPC generator with distinct silhouettes & headwear.
    Nodes: Head, Torso, LeftArm, RightArm, LeftLeg, RightLeg.
    """
    scene = GLTFSceneBuilder(f"NPC_{variant.capitalize()}")
    head_mb = MeshBuilder("HeadMesh")
    torso_mb = MeshBuilder("TorsoMesh")

    # Base pill head + neck
    head_mb.add_cylinder(0.11, 0.13, 0.09, "skin_pill", segments=10, base_center=(0.0, -0.02, 0.0))
    head_mb.add_pill_capsule(0.15, 0.13, "skin_pill", segments=12, cap_rings=4, base_center=(0.0, 0.03, 0.0))

    if variant == "civilian":
        # Cozy teal pajama sweater + cream pants + sleepy nightcap + surprised eyes
        torso_mb.add_tapered_box((0.38, 0.24), (0.44, 0.26), 0.52, "cloth_civ_teal", base_center=(0.0, -0.22, 0.0))
        torso_mb.add_box((0.18, 0.44, 0.02), "cloth_civ_cream", center=(0.0, 0.05, -0.132))
        # Droopy nightcap / hair tuft
        head_mb.add_cylinder(0.16, 0.03, 0.22, "cloth_civ_teal", segments=10, base_center=(0.0, 0.34, 0.02))
        head_mb.add_uv_sphere(0.038, "cloth_civ_cream", center=(0.0, 0.57, 0.04), segments=8, rings_count=5)
        for sx in (-1, +1):
            head_mb.add_uv_sphere(0.036, "eye_white", center=(0.06 * sx, 0.21, -0.145), segments=8, rings_count=5)
            head_mb.add_uv_sphere(0.017, "eye_pupil", center=(0.06 * sx, 0.21, -0.175), segments=6, rings_count=4)
        sleeve_mat, pant_mat, boot_mat, hand_mat, pad_mat, pauldron_mat = (
            "cloth_civ_teal",
            "cloth_civ_cream",
            "cloth_dark",
            "skin_pill",
            None,
            None,
        )

    elif variant == "guard":
        # Rich-house Private Security Guard: dark blazer, crimson tie, gold badge, glowing amber visor!
        torso_mb.add_tapered_box((0.39, 0.24), (0.48, 0.28), 0.53, "cloth_guard_suit", base_center=(0.0, -0.22, 0.0))
        torso_mb.add_tapered_box((0.06, 0.02), (0.04, 0.02), 0.30, "cloth_crimson", base_center=(0.0, -0.04, -0.142))
        torso_mb.add_cylinder(0.035, 0.035, 0.018, "gold_shiny", segments=6, base_center=(-0.11, 0.16, -0.142),
                              xform=mat4_trs(pos=(-0.11, 0.16, -0.145), rot_deg=(90.0, 0.0, 0.0)))
        torso_mb.add_box((0.40, 0.06, 0.26), "rubber_black", center=(0.0, -0.21, 0.0))
        # Security cap + glowing amber wrap-around alert visor + earpiece
        head_mb.add_cylinder(0.162, 0.155, 0.11, "cloth_guard_suit", segments=10, base_center=(0.0, 0.31, 0.0))
        head_mb.add_box((0.24, 0.025, 0.14), "rubber_black", center=(0.0, 0.31, -0.14))
        head_mb.add_box((0.25, 0.065, 0.08), "emissive_amber", center=(0.0, 0.22, -0.135))
        head_mb.add_box((0.03, 0.08, 0.05), "gunmetal", center=(0.155, 0.20, 0.0))
        sleeve_mat, pant_mat, boot_mat, hand_mat, pad_mat, pauldron_mat = (
            "cloth_guard_suit",
            "cloth_guard_suit",
            "rubber_black",
            "skin_pill",
            None,
            None,
        )

    elif variant == "police":
        # Patrol Police Officer: navy shirt, duty belt w/ holsters, peaked octagonal police cap & badge
        torso_mb.add_tapered_box((0.38, 0.24), (0.47, 0.28), 0.52, "cloth_police_navy", base_center=(0.0, -0.22, 0.0))
        torso_mb.add_box((0.055, 0.075, 0.025), "steel_bright", center=(-0.11, 0.16, -0.145))
        torso_mb.add_box((0.41, 0.075, 0.27), "rubber_black", center=(0.0, -0.20, 0.0))
        torso_mb.add_box((0.07, 0.12, 0.08), "rubber_black", center=(+0.21, -0.22, 0.0))  # Holster
        # Octagonal peaked police cap
        head_mb.add_cylinder(0.155, 0.195, 0.11, "cloth_police_navy", segments=8, base_center=(0.0, 0.32, 0.0))
        head_mb.add_box((0.25, 0.025, 0.13), "rubber_black", center=(0.0, 0.32, -0.145))
        head_mb.add_box((0.05, 0.055, 0.025), "gold_shiny", center=(0.0, 0.38, -0.175))
        for sx in (-1, +1):
            head_mb.add_uv_sphere(0.035, "eye_white", center=(0.062 * sx, 0.21, -0.145), segments=8, rings_count=5)
            head_mb.add_uv_sphere(0.017, "eye_pupil", center=(0.062 * sx, 0.21, -0.175), segments=6, rings_count=4)
        sleeve_mat, pant_mat, boot_mat, hand_mat, pad_mat, pauldron_mat = (
            "cloth_police_navy",
            "cloth_pants",
            "rubber_black",
            "skin_pill",
            None,
            None,
        )

    elif variant == "swat":
        # Heavy 3-Star SWAT Operator: bulky plate carrier, shoulder pauldrons, ballistic helmet & glowing RED visor!
        torso_mb.add_tapered_box((0.44, 0.29), (0.54, 0.34), 0.54, "cloth_swat_olive", base_center=(0.0, -0.22, 0.0))
        torso_mb.add_box((0.34, 0.28, 0.06), "gunmetal", center=(0.0, 0.06, -0.17))
        torso_mb.add_box((0.34, 0.28, 0.06), "gunmetal", center=(0.0, 0.06, +0.17))
        for px in (-0.11, 0.0, +0.11):
            torso_mb.add_box((0.08, 0.12, 0.05), "rubber_black", center=(px, -0.05, -0.195))
        # Heavy ballistic helmet + balaclava + NVG mount + intense emissive red tactical visor
        head_mb.add_pill_capsule(0.162, 0.14, "cloth_dark", segments=12, cap_rings=4, base_center=(0.0, 0.02, 0.0))
        head_mb.add_pill_capsule(0.185, 0.08, "gunmetal", segments=10, cap_rings=3, base_center=(0.0, 0.20, 0.01))
        head_mb.add_box((0.29, 0.085, 0.10), "emissive_red", center=(0.0, 0.22, -0.145))
        head_mb.add_box((0.08, 0.06, 0.07), "steel_bright", center=(0.0, 0.35, -0.165))  # NVG shroud
        sleeve_mat, pant_mat, boot_mat, hand_mat, pad_mat, pauldron_mat = (
            "cloth_swat_olive",
            "cloth_swat_olive",
            "rubber_black",
            "rubber_black",
            "gunmetal",
            "gunmetal",
        )
    else:
        raise ValueError(f"Unknown NPC variant '{variant}'")

    scene.add_node("Torso", mesh=torso_mb, translation=(0.0, 0.96, 0.0))
    scene.add_node("Head", mesh=head_mb, translation=(0.0, 1.30, 0.0))
    arm_x = 0.33 if variant == "swat" else 0.31
    scene.add_node(
        "LeftArm",
        mesh=_build_character_arm(sleeve_mat, hand_mat, side=-1, pauldron_mat=pauldron_mat),
        translation=(-arm_x, 1.24, 0.0),
    )
    scene.add_node(
        "RightArm",
        mesh=_build_character_arm(sleeve_mat, hand_mat, side=+1, pauldron_mat=pauldron_mat),
        translation=(+arm_x, 1.24, 0.0),
    )
    scene.add_node("LeftLeg", mesh=_build_chunky_leg(pant_mat, boot_mat, knee_pad_mat=pad_mat), translation=(-0.13, 0.72, 0.0))
    scene.add_node("RightLeg", mesh=_build_chunky_leg(pant_mat, boot_mat, knee_pad_mat=pad_mat), translation=(+0.13, 0.72, 0.0))
    return scene.save(out_path)


# =============================================================================
# 5. Arsenal Weapons (10 Models) & Utility/Tech Tools (6 Models)
#    All 10 weapons have Right-Hand Grip centered at (0, 0, 0) and point along -Z!
# =============================================================================

# Forward-angled melee stance: grip stays at (0, 0, 0), shaft/blade extends forward (-Z)
# and slightly up (+Y) (~32 deg above horizontal, rolled 16 deg to show broad blade facet).
MELEE_FP_POSE: Mat4 = mat4_trs(pos=(0.0, 0.0, 0.0), rot_deg=(-58.0, 7.0, 16.0))


def gen_weapon_bat(out_path: Path) -> int:
    scene = GLTFSceneBuilder("WeaponBat")
    raw = MeshBuilder("BatRaw")
    # Grip centered at y=0.0 (-0.09..+0.11), tapered ash barrel forward, gold collar & knob
    raw.add_cylinder(0.028, 0.024, 0.025, "gold_shiny", segments=10, base_center=(0.0, -0.115, 0.0))
    raw.add_cylinder(0.018, 0.020, 0.20, "rubber_black", segments=10, base_center=(0.0, -0.09, 0.0))
    raw.add_cylinder(0.022, 0.024, 0.028, "gold_shiny", segments=10, base_center=(0.0, 0.11, 0.0))
    raw.add_cylinder(0.022, 0.044, 0.44, "wood_light", segments=10, base_center=(0.0, 0.138, 0.0))
    raw.add_cylinder(0.044, 0.028, 0.036, "gunmetal", segments=10, base_center=(0.0, 0.578, 0.0))
    mb = MeshBuilder("BatMesh")
    mb.merge(raw, MELEE_FP_POSE)
    scene.add_node("BatMesh", mesh=mb)
    return scene.save(out_path)


def gen_weapon_pan(out_path: Path) -> int:
    scene = GLTFSceneBuilder("WeaponPan")
    raw = MeshBuilder("PanRaw")
    # Rubberized handle centered at y=0.0 (-0.09..+0.10), heavy octagonal skillet ahead
    raw.add_tapered_box((0.034, 0.022), (0.028, 0.020), 0.19, "rubber_black", base_center=(0.0, -0.09, 0.0))
    raw.add_box((0.048, 0.045, 0.026), "gold_shiny", center=(0.0, 0.12, -0.004))
    pan_xf = mat4_trs(pos=(0.0, 0.275, -0.018), rot_deg=(90.0, 0.0, 0.0))
    raw.add_cylinder(0.135, 0.162, 0.048, "cast_iron", segments=10, base_center=(0.0, -0.024, 0.0), xform=pan_xf)
    raw.add_cylinder(0.126, 0.126, 0.010, "gunmetal", segments=10, base_center=(0.0, 0.020, 0.0), xform=pan_xf)
    mb = MeshBuilder("PanMesh")
    mb.merge(raw, mat4_trs(pos=(0.0, 0.0, 0.0), rot_deg=(-54.0, 10.0, 24.0)))
    scene.add_node("PanMesh", mesh=mb)
    return scene.save(out_path)


def gen_weapon_crowbar(out_path: Path) -> int:
    scene = GLTFSceneBuilder("WeaponCrowbar")
    raw = MeshBuilder("CrowbarRaw")
    # Grip wrap centered right at y=0.0 (-0.08..+0.08), crimson hex bar + gooseneck pry claw
    raw.add_cylinder(0.017, 0.017, 0.52, "crowbar_red", segments=6, base_center=(0.0, -0.14, 0.0))
    raw.add_cylinder(0.020, 0.020, 0.16, "rubber_black", segments=6, base_center=(0.0, -0.08, 0.0))
    raw.add_tapered_box((0.030, 0.006), (0.024, 0.024), 0.065, "steel_bright", base_center=(0.0, -0.205, 0.0))
    neck_xf = mat4_trs(pos=(0.0, 0.38, -0.018), rot_deg=(42.0, 0.0, 0.0))
    raw.add_cylinder(0.017, 0.016, 0.10, "crowbar_red", segments=6, base_center=(0.0, 0.0, 0.0), xform=neck_xf)
    claw_xf = mat4_trs(pos=(0.0, 0.44, -0.085), rot_deg=(112.0, 0.0, 0.0))
    for sx in (-1, +1):
        raw.add_tapered_box(
            (0.014, 0.019),
            (0.010, 0.005),
            0.09,
            "steel_bright",
            base_center=(0.011 * sx, 0.0, 0.0),
            xform=claw_xf,
        )
    mb = MeshBuilder("CrowbarMesh")
    mb.merge(raw, MELEE_FP_POSE)
    scene.add_node("CrowbarMesh", mesh=mb)
    return scene.save(out_path)


def gen_weapon_hammer(out_path: Path) -> int:
    scene = GLTFSceneBuilder("WeaponHammer")
    raw = MeshBuilder("HammerRaw")
    # Rubber grip centered at y=0.0 (-0.09..+0.08), hickory shaft, gold collar, heavy steel head
    raw.add_cylinder(0.022, 0.019, 0.17, "rubber_black", segments=8, base_center=(0.0, -0.09, 0.0))
    raw.add_cylinder(0.019, 0.017, 0.23, "wood_warm", segments=8, base_center=(0.0, 0.08, 0.0))
    raw.add_cylinder(0.023, 0.025, 0.035, "gold_shiny", segments=8, base_center=(0.0, 0.31, 0.0))
    raw.add_box((0.064, 0.070, 0.115), "gunmetal", center=(0.0, 0.368, -0.01))
    face_xf = mat4_trs(pos=(0.0, 0.368, -0.068), rot_deg=(-90.0, 0.0, 0.0))
    raw.add_cylinder(0.034, 0.044, 0.056, "steel_bright", segments=8, base_center=(0.0, 0.0, 0.0), xform=face_xf)
    claw_xf = mat4_trs(pos=(0.0, 0.368, 0.048), rot_deg=(68.0, 0.0, 0.0))
    for sx in (-1, +1):
        raw.add_tapered_box((0.022, 0.026), (0.016, 0.006), 0.085, "steel_bright", base_center=(0.015 * sx, 0.0, 0.0), xform=claw_xf)
    mb = MeshBuilder("HammerMesh")
    mb.merge(raw, MELEE_FP_POSE)
    scene.add_node("HammerMesh", mesh=mb)
    return scene.save(out_path)


def gen_weapon_knife(out_path: Path) -> int:
    scene = GLTFSceneBuilder("WeaponKnife")
    raw = MeshBuilder("KnifeRaw")
    # Tactical grip centered at y=0.0 (-0.065..+0.055), gold crossguard, wide combat blade
    raw.add_box((0.030, 0.018, 0.038), "gold_shiny", center=(0.0, -0.074, 0.0))
    raw.add_tapered_box((0.026, 0.034), (0.028, 0.038), 0.12, "rubber_black", base_center=(0.0, -0.065, 0.0))
    raw.add_box((0.036, 0.016, 0.090), "gold_shiny", center=(0.0, 0.062, -0.004))
    raw.add_tapered_box((0.014, 0.046), (0.010, 0.038), 0.16, "steel_bright", base_center=(0.0, 0.070, -0.006))
    raw.add_tapered_box((0.010, 0.038), (0.002, 0.004), 0.075, "steel_bright", base_center=(0.0, 0.230, -0.006), top_offset=(0.0, -0.010))
    mb = MeshBuilder("KnifeMesh")
    mb.merge(raw, mat4_trs(pos=(0.0, 0.0, 0.0), rot_deg=(-64.0, 8.0, 22.0)))
    scene.add_node("KnifeMesh", mesh=mb)
    return scene.save(out_path)


def gen_weapon_axe(out_path: Path) -> int:
    scene = GLTFSceneBuilder("WeaponAxe")
    raw = MeshBuilder("AxeRaw")
    # Grip centered at y=0.0 (-0.11..+0.11), hickory shaft, crimson fire-axe head & bright blade
    raw.add_tapered_box((0.030, 0.044), (0.026, 0.038), 0.22, "rubber_black", base_center=(0.0, -0.11, 0.0))
    raw.add_tapered_box((0.026, 0.038), (0.024, 0.036), 0.38, "wood_warm", base_center=(0.0, 0.11, 0.0))
    raw.add_box((0.036, 0.032, 0.050), "gold_shiny", center=(0.0, 0.44, 0.0))
    raw.add_box((0.038, 0.115, 0.115), "cloth_crimson", center=(0.0, 0.505, -0.03))
    bit_xf = mat4_trs(pos=(0.0, 0.505, -0.088), rot_deg=(-90.0, 0.0, 0.0))
    raw.add_tapered_box((0.034, 0.115), (0.005, 0.195), 0.090, "steel_bright", base_center=(0.0, 0.0, 0.0), xform=bit_xf)
    spike_xf = mat4_trs(pos=(0.0, 0.515, 0.028), rot_deg=(90.0, 0.0, 0.0))
    raw.add_tapered_box((0.028, 0.048), (0.004, 0.008), 0.088, "steel_bright", base_center=(0.0, 0.0, 0.0), xform=spike_xf)
    mb = MeshBuilder("AxeMesh")
    mb.merge(raw, MELEE_FP_POSE)
    scene.add_node("AxeMesh", mesh=mb)
    return scene.save(out_path)


def gen_weapon_katana(out_path: Path) -> int:
    scene = GLTFSceneBuilder("WeaponKatana")
    raw = MeshBuilder("KatanaRaw")
    # Tsuka grip centered right at y=0.0 (-0.14..+0.08), ornate gold tsuba, curved gleaming blade
    raw.add_cylinder(0.019, 0.019, 0.022, "gold_shiny", segments=8, base_center=(0.0, -0.16, 0.0), scale_xz=(0.78, 1.18))
    raw.add_cylinder(0.018, 0.019, 0.22, "rubber_black", segments=8, base_center=(0.0, -0.14, 0.0), scale_xz=(0.75, 1.15))
    for ky in (-0.10, -0.03, +0.04):
        raw.add_box((0.030, 0.024, 0.035), "cloth_crimson", center=(0.0, ky, 0.0))
    raw.add_cylinder(0.052, 0.052, 0.014, "gold_shiny", segments=8, base_center=(0.0, 0.08, 0.0))
    raw.add_box((0.020, 0.028, 0.036), "gold_shiny", center=(0.0, 0.106, -0.002))
    segs = [
        ((0.0, 0.12, -0.002), (0.0, 0.32, -0.010), (0.013, 0.038), (0.011, 0.035)),
        ((0.0, 0.32, -0.010), (0.0, 0.52, -0.024), (0.011, 0.035), (0.009, 0.030)),
        ((0.0, 0.52, -0.024), (0.0, 0.68, -0.042), (0.009, 0.030), (0.003, 0.006)),
    ]
    for b0, b1, s0, s1 in segs:
        raw.add_tapered_box(
            s0,
            s1,
            b1[1] - b0[1],
            "steel_bright",
            base_center=b0,
            top_offset=(0.0, b1[2] - b0[2]),
        )
    mb = MeshBuilder("KatanaMesh")
    # Forward-angled diagonal samurai stance (-Z/+Y, rolled 24 deg so broad silver flat catches light!)
    mb.merge(raw, mat4_trs(pos=(0.0, 0.0, 0.0), rot_deg=(-56.0, 10.0, 24.0)))
    scene.add_node("KatanaMesh", mesh=mb)
    return scene.save(out_path)


def gen_weapon_silenced_pistol(out_path: Path) -> int:
    scene = GLTFSceneBuilder("WeaponSilencedPistol")
    body = MeshBuilder("PistolBodyMesh")
    # Grip palm centered right at (0, 0, 0); slide & suppressor point straight forward along -Z
    grip_xf = mat4_trs(pos=(0.0, 0.0, 0.0), rot_deg=(-16.0, 0.0, 0.0))
    body.add_box((0.032, 0.115, 0.048), "rubber_black", center=(0.0, 0.0, 0.0), xform=grip_xf)
    body.add_box((0.034, 0.014, 0.052), "gold_shiny", center=(0.0, -0.062, 0.0), xform=grip_xf)
    body.add_box((0.034, 0.032, 0.19), "gunmetal", center=(0.0, 0.072, -0.065))
    body.add_box((0.038, 0.036, 0.20), "gunmetal", center=(0.0, 0.098, -0.065))
    body.add_box((0.026, 0.016, 0.045), "gold_shiny", center=(0.007, 0.104, -0.040))
    body.add_box((0.008, 0.024, 0.050), "gunmetal", center=(0.0, 0.046, -0.055))
    body.add_box((0.006, 0.018, 0.010), "gold_shiny", center=(0.0, 0.050, -0.048))
    body.add_box((0.014, 0.010, 0.012), "emissive_green", center=(0.0, 0.119, 0.022))
    body.add_box((0.007, 0.010, 0.010), "emissive_green", center=(0.0, 0.119, -0.155))
    pistol_idx = scene.add_node("PistolBody", mesh=body)

    sup = MeshBuilder("SuppressorMesh")
    sup_xf = mat4_trs(pos=(0.0, 0.096, -0.165), rot_deg=(-90.0, 0.0, 0.0))
    sup.add_cylinder(0.019, 0.019, 0.165, "cast_iron", segments=10, base_center=(0.0, 0.0, 0.0), xform=sup_xf)
    sup.add_cylinder(0.020, 0.020, 0.016, "gold_shiny", segments=10, base_center=(0.0, 0.010, 0.0), xform=sup_xf)
    scene.add_node("Suppressor", mesh=sup, parent=pistol_idx)
    return scene.save(out_path)


def gen_weapon_ak47(out_path: Path) -> int:
    scene = GLTFSceneBuilder("WeaponAK47")
    body = MeshBuilder("AK47BodyMesh")
    # Pistol grip centered right at (0, 0, 0); receiver & barrel point straight forward along -Z
    grip_xf = mat4_trs(pos=(0.0, 0.0, 0.0), rot_deg=(-18.0, 0.0, 0.0))
    body.add_box((0.032, 0.115, 0.044), "wood_warm", center=(0.0, 0.0, 0.0), xform=grip_xf)
    stock_xf = mat4_trs(pos=(0.0, 0.070, 0.165), rot_deg=(10.0, 0.0, 0.0))
    body.add_tapered_box((0.036, 0.095), (0.032, 0.055), 0.24, "wood_warm", base_center=(0.0, -0.12, 0.0),
                         xform=mat4_mul(stock_xf, mat4_rot_x(math.radians(-90.0))))
    body.add_box((0.042, 0.068, 0.24), "gunmetal", center=(0.0, 0.092, -0.080))
    body.add_box((0.018, 0.022, 0.075), "gold_shiny", center=(0.022, 0.106, -0.090))
    body.add_box((0.044, 0.044, 0.19), "wood_warm", center=(0.0, 0.082, -0.295))
    body.add_box((0.036, 0.026, 0.17), "wood_warm", center=(0.0, 0.118, -0.285))
    brl_xf = mat4_trs(pos=(0.0, 0.088, -0.390), rot_deg=(-90.0, 0.0, 0.0))
    body.add_cylinder(0.011, 0.011, 0.23, "gunmetal", segments=8, base_center=(0.0, 0.0, 0.0), xform=brl_xf)
    body.add_cylinder(0.009, 0.009, 0.12, "gunmetal", segments=8, base_center=(0.0, 0.0, -0.030), xform=brl_xf)
    body.add_tapered_box((0.014, 0.034), (0.010, 0.014), 0.058, "gunmetal", base_center=(0.0, 0.094, -0.565))
    body.add_cylinder(0.014, 0.014, 0.035, "gold_shiny", segments=8, base_center=(0.0, 0.22, 0.0), xform=brl_xf)
    ak_idx = scene.add_node("RifleBody", mesh=body)

    mag = MeshBuilder("AKMagazineMesh")
    mag_xf1 = mat4_trs(pos=(0.0, 0.010, -0.140), rot_deg=(16.0, 0.0, 0.0))
    mag.add_box((0.030, 0.11, 0.062), "cast_iron", center=(0.0, 0.0, 0.0), xform=mag_xf1)
    mag_xf2 = mat4_trs(pos=(0.0, -0.080, -0.175), rot_deg=(34.0, 0.0, 0.0))
    mag.add_box((0.030, 0.11, 0.060), "cast_iron", center=(0.0, 0.0, 0.0), xform=mag_xf2)
    scene.add_node("Magazine", mesh=mag, parent=ak_idx)
    return scene.save(out_path)


def gen_weapon_barrett_50cal(out_path: Path) -> int:
    scene = GLTFSceneBuilder("WeaponBarrett50Cal")
    body = MeshBuilder("BarrettBodyMesh")
    # Pistol grip centered right at (0, 0, 0); anti-materiel barrel & muzzle brake aim along -Z
    grip_xf = mat4_trs(pos=(0.0, 0.0, 0.0), rot_deg=(-16.0, 0.0, 0.0))
    body.add_box((0.034, 0.12, 0.048), "rubber_black", center=(0.0, 0.0, 0.0), xform=grip_xf)
    body.add_box((0.008, 0.022, 0.012), "gold_shiny", center=(0.0, 0.050, -0.040))
    body.add_tapered_box((0.044, 0.125), (0.040, 0.085), 0.28, "gunmetal", base_center=(0.0, -0.14, 0.0),
                         xform=mat4_trs(pos=(0.0, 0.090, 0.195), rot_deg=(-90.0, 0.0, 0.0)))
    body.add_box((0.048, 0.135, 0.028), "rubber_black", center=(0.0, 0.090, 0.345))
    body.add_box((0.056, 0.088, 0.34), "gunmetal", center=(0.0, 0.108, -0.115))
    body.add_box((0.020, 0.026, 0.095), "gold_shiny", center=(0.026, 0.118, -0.095))
    mag_xf = mat4_trs(pos=(0.0, 0.005, -0.175), rot_deg=(10.0, 0.0, 0.0))
    body.add_box((0.038, 0.135, 0.115), "cast_iron", center=(0.0, 0.0, 0.0), xform=mag_xf)
    body.add_box((0.054, 0.072, 0.36), "gunmetal", center=(0.0, 0.110, -0.465))
    for sx in (-1, +1):
        bipod_xf = mat4_trs(pos=(0.032 * sx, 0.040, -0.595), rot_deg=(65.0, 0.0, -18.0 * sx))
        body.add_cylinder(0.008, 0.008, 0.22, "cast_iron", segments=6, base_center=(0.0, -0.22, 0.0), xform=bipod_xf)
    brl_xf = mat4_trs(pos=(0.0, 0.112, -0.645), rot_deg=(-90.0, 0.0, 0.0))
    body.add_cylinder(0.017, 0.015, 0.32, "steel_bright", segments=8, base_center=(0.0, 0.0, 0.0), xform=brl_xf)
    b_idx = scene.add_node("BarrettBody", mesh=body)

    brake = MeshBuilder("MuzzleBrakeMesh")
    brake.add_tapered_box(
        (0.078, 0.042),
        (0.038, 0.038),
        0.105,
        "gold_shiny",
        base_center=(0.0, 0.0, 0.0),
        xform=mat4_trs(pos=(0.0, 0.112, -0.965), rot_deg=(-90.0, 0.0, 0.0)),
    )
    scene.add_node("MuzzleBrake", mesh=brake, parent=b_idx)

    scope = MeshBuilder("ScopeMesh")
    scope.add_box((0.026, 0.030, 0.032), "gunmetal", center=(0.0, 0.165, -0.075))
    scope.add_box((0.026, 0.030, 0.032), "gunmetal", center=(0.0, 0.165, -0.215))
    sc_xf = mat4_trs(pos=(0.0, 0.192, 0.005), rot_deg=(-90.0, 0.0, 0.0))
    scope.add_cylinder(0.022, 0.018, 0.08, "gunmetal", segments=10, base_center=(0.0, 0.0, 0.0), xform=sc_xf)
    scope.add_cylinder(0.018, 0.018, 0.14, "gunmetal", segments=10, base_center=(0.0, 0.08, 0.0), xform=sc_xf)
    scope.add_cylinder(0.018, 0.030, 0.09, "gunmetal", segments=10, base_center=(0.0, 0.22, 0.0), xform=sc_xf)
    scope.add_cylinder(0.026, 0.026, 0.006, "emissive_red", segments=10, base_center=(0.0, 0.308, 0.0), xform=sc_xf)
    scene.add_node("Scope", mesh=scope, parent=b_idx)
    return scene.save(out_path)


def gen_tool_lockpick(out_path: Path) -> int:
    scene = GLTFSceneBuilder("ToolLockpick")
    mb = MeshBuilder("LockpickSetMesh")
    mb.add_box((0.095, 0.020, 0.13), "cloth_dark", center=(0.0, -0.006, 0.03))
    mb.add_box((0.016, 0.006, 0.09), "rubber_black", center=(-0.022, 0.007, 0.04))
    mb.add_box((0.005, 0.004, 0.11), "steel_bright", center=(-0.022, 0.007, -0.055))
    mb.add_box((0.005, 0.014, 0.012), "steel_bright", center=(-0.022, 0.012, -0.108))
    mb.add_box((0.008, 0.005, 0.16), "gold_shiny", center=(+0.022, 0.007, -0.015))
    mb.add_box((0.038, 0.005, 0.008), "gold_shiny", center=(+0.038, 0.007, 0.062))
    scene.add_node("LockpickSet", mesh=mb)
    return scene.save(out_path)


def gen_tool_ziptie(out_path: Path) -> int:
    scene = GLTFSceneBuilder("ToolZiptie")
    mb = MeshBuilder("ZiptieMesh")
    mb.add_torus(0.062, 0.009, "ziptie_yellow", center=(-0.062, 0.0, 0.0), major_segs=12, minor_segs=6)
    mb.add_torus(0.062, 0.009, "ziptie_yellow", center=(+0.062, 0.0, 0.0), major_segs=12, minor_segs=6)
    mb.add_box((0.036, 0.026, 0.032), "rubber_black", center=(0.0, 0.0, 0.0))
    mb.add_box((0.014, 0.006, 0.18), "ziptie_yellow", center=(0.0, 0.0, 0.10))
    scene.add_node("ZiptieMesh", mesh=mb)
    return scene.save(out_path)


def gen_tool_glass_cutter(out_path: Path) -> int:
    scene = GLTFSceneBuilder("ToolGlassCutter")
    mb = MeshBuilder("GlassCutterMesh")
    mb.add_cylinder(0.048, 0.036, 0.020, "rubber_black", segments=12, base_center=(0.0, -0.075, 0.0))
    mb.add_cylinder(0.018, 0.018, 0.045, "gold_shiny", segments=8, base_center=(0.0, -0.055, 0.0))
    mb.add_box((0.018, 0.014, 0.13), "steel_bright", center=(0.0, -0.027, -0.045))
    mb.add_cylinder(0.014, 0.014, 0.008, "emissive_cyan", segments=10,
                    xform=mat4_trs(pos=(0.0, -0.049, -0.105), rot_deg=(0.0, 0.0, 90.0)))
    mb.add_pill_capsule(0.020, 0.08, "cloth_crimson", segments=10, cap_rings=3, base_center=(0.0, -0.020, 0.0))
    scene.add_node("GlassCutterMesh", mesh=mb)
    return scene.save(out_path)


def gen_tool_medkit(out_path: Path) -> int:
    scene = GLTFSceneBuilder("ToolMedkit")
    box = MeshBuilder("MedkitBoxMesh")
    # Centered around (0, 0, 0) for flush WorldItem3D & hand framing
    box.add_box((0.34, 0.22, 0.14), "paper_white", center=(0.0, -0.01, 0.0))
    box.add_box((0.35, 0.035, 0.15), "cloth_crimson", center=(0.0, -0.01, 0.0))
    for lx in (-0.09, +0.09):
        box.add_box((0.032, 0.045, 0.018), "gold_shiny", center=(lx, 0.07, -0.074))
    box.add_box((0.022, 0.040, 0.024), "rubber_black", center=(-0.06, 0.12, 0.0))
    box.add_box((0.022, 0.040, 0.024), "rubber_black", center=(+0.06, 0.12, 0.0))
    box.add_box((0.145, 0.020, 0.026), "rubber_black", center=(0.0, 0.14, 0.0))
    mk_idx = scene.add_node("MedkitBox", mesh=box)

    cross = MeshBuilder("CrossEmblemMesh")
    for sz in (-0.074, +0.074):
        cross.add_box((0.11, 0.036, 0.012), "cloth_crimson", center=(0.0, -0.01, sz))
        cross.add_box((0.036, 0.11, 0.012), "cloth_crimson", center=(0.0, -0.01, sz))
    scene.add_node("CrossEmblem", mesh=cross, parent=mk_idx)
    return scene.save(out_path)


def gen_tool_walkie_talkie(out_path: Path) -> int:
    scene = GLTFSceneBuilder("ToolWalkieTalkie")
    body = MeshBuilder("RadioBodyMesh")
    body.add_box((0.092, 0.19, 0.048), "rubber_black", center=(0.0, -0.025, 0.0))
    body.add_box((0.074, 0.068, 0.008), "gunmetal", center=(0.0, -0.065, -0.026))
    body.add_cylinder(0.012, 0.012, 0.026, "gold_shiny", segments=8, base_center=(+0.022, 0.070, 0.0))
    body.add_box((0.012, 0.046, 0.022), "cloth_crimson", center=(-0.050, 0.010, 0.0))
    r_idx = scene.add_node("RadioBody", mesh=body)

    ant = MeshBuilder("AntennaMesh")
    ant.add_cylinder(0.009, 0.005, 0.16, "rubber_black", segments=8, base_center=(-0.026, 0.070, 0.0))
    scene.add_node("Antenna", mesh=ant, parent=r_idx)

    scr = MeshBuilder("ScreenMesh")
    scr.add_box((0.066, 0.042, 0.006), "emissive_green", center=(0.0, 0.022, -0.025))
    scene.add_node("Screen", mesh=scr, parent=r_idx)
    return scene.save(out_path)


def gen_tool_hacker_deck(out_path: Path) -> int:
    scene = GLTFSceneBuilder("ToolHackerDeck")
    base = MeshBuilder("DeckBaseMesh")
    base.add_box((0.30, 0.032, 0.21), "gunmetal", center=(0.0, -0.065, 0.0))
    base.add_box((0.25, 0.008, 0.115), "rubber_black", center=(0.0, -0.047, 0.02))
    base.add_box((0.085, 0.012, 0.018), "gold_shiny", center=(0.085, -0.045, -0.082))
    for kx in (-0.09, -0.03, +0.03, +0.09):
        base.add_box((0.040, 0.006, 0.022), "emissive_green", center=(kx, -0.042, 0.01))
    d_idx = scene.add_node("DeckBase", mesh=base)

    lid_xf = mat4_trs(pos=(0.0, -0.049, -0.10), rot_deg=(-22.0, 0.0, 0.0))
    scr = MeshBuilder("DeckScreenMesh")
    scr.add_box((0.30, 0.18, 0.020), "gunmetal", center=(0.0, 0.09, 0.0), xform=lid_xf)
    scr.add_box((0.26, 0.14, 0.006), "emissive_cyan", center=(0.0, 0.092, 0.011), xform=lid_xf)
    scene.add_node("DeckScreen", mesh=scr, parent=d_idx)

    for side, aname in ((-1, "AntennaLeft"), (+1, "AntennaRight")):
        ant = MeshBuilder(f"{aname}Mesh")
        axf = mat4_trs(pos=(0.158 * side, -0.05, -0.075), rot_deg=(0.0, 0.0, -14.0 * side))
        ant.add_cylinder(0.008, 0.005, 0.16, "rubber_black", segments=6, base_center=(0.0, 0.0, 0.0), xform=axf)
        ant.add_uv_sphere(0.011, "emissive_amber", center=(0.0, 0.165, 0.0), segments=6, rings_count=4, xform=axf)
        scene.add_node(aname, mesh=ant, parent=d_idx)
    return scene.save(out_path)


# =============================================================================
# 6. Stolen Loot (9 Models, Centered Around Origin) & Props / Vehicles (9 Models)
# =============================================================================

def gen_loot_gold_ring(out_path: Path) -> int:
    scene = GLTFSceneBuilder("LootGoldRing")
    band = MeshBuilder("GoldBandMesh")
    ring_xf = mat4_trs(pos=(0.0, -0.012, 0.0), rot_deg=(90.0, 0.0, 0.0))
    band.add_torus(0.042, 0.010, "gold_shiny", center=(0.0, 0.0, 0.0), major_segs=14, minor_segs=8, xform=ring_xf)
    band.add_cylinder(0.012, 0.020, 0.018, "gold_shiny", segments=8, base_center=(0.0, 0.026, 0.0))
    b_idx = scene.add_node("GoldBand", mesh=band)

    gem = MeshBuilder("DiamondGemMesh")
    gem.add_cylinder(0.022, 0.012, 0.016, "emissive_cyan", segments=8, base_center=(0.0, 0.042, 0.0))
    gem.add_cylinder(0.022, 0.002, 0.014, "emissive_cyan", segments=8, base_center=(0.0, 0.042, 0.0),
                     xform=mat4_trs(pos=(0.0, 0.084, 0.0), rot_deg=(180.0, 0.0, 0.0)))
    scene.add_node("DiamondGem", mesh=gem, parent=b_idx)
    return scene.save(out_path)


def gen_loot_gold_watch(out_path: Path) -> int:
    scene = GLTFSceneBuilder("LootGoldWatch")
    strap = MeshBuilder("WatchStrapMesh")
    strap.add_torus(0.048, 0.012, "gold_shiny", center=(0.0, -0.004, 0.0), major_segs=14, minor_segs=6,
                    xform=mat4_scale(0.88, 1.0, 1.15))
    s_idx = scene.add_node("WatchStrap", mesh=strap)

    case = MeshBuilder("WatchCaseMesh")
    case.add_cylinder(0.036, 0.036, 0.016, "gold_shiny", segments=10, base_center=(0.0, 0.0, -0.048),
                      xform=mat4_trs(pos=(0.0, 0.004, -0.048), rot_deg=(-72.0, 0.0, 0.0)))
    dial_xf = mat4_trs(pos=(0.0, 0.009, -0.062), rot_deg=(-72.0, 0.0, 0.0))
    case.add_cylinder(0.028, 0.028, 0.005, "glass_dark", segments=10, base_center=(0.0, 0.0, 0.0), xform=dial_xf)
    case.add_box((0.004, 0.004, 0.020), "gold_shiny", center=(0.0, 0.004, -0.006), xform=dial_xf)
    case.add_box((0.016, 0.004, 0.004), "gold_shiny", center=(0.006, 0.004, 0.0), xform=dial_xf)
    scene.add_node("WatchCase", mesh=case, parent=s_idx)
    return scene.save(out_path)


def gen_loot_bank_card(out_path: Path) -> int:
    scene = GLTFSceneBuilder("LootBankCard")
    card = MeshBuilder("CardBodyMesh")
    card.add_box((0.15, 0.008, 0.095), "card_vip_blue", center=(0.0, 0.0, 0.0))
    card.add_box((0.15, 0.002, 0.018), "rubber_black", center=(0.0, 0.0045, -0.026))
    card.add_box((0.09, 0.002, 0.010), "paper_white", center=(-0.015, 0.0045, +0.024))
    c_idx = scene.add_node("CardBody", mesh=card)

    chip = MeshBuilder("GoldChipMesh")
    chip.add_box((0.026, 0.003, 0.022), "gold_shiny", center=(-0.044, 0.0048, -0.002))
    scene.add_node("GoldChip", mesh=chip, parent=c_idx)
    return scene.save(out_path)


def gen_loot_crypto_wallet(out_path: Path) -> int:
    scene = GLTFSceneBuilder("LootCryptoWallet")
    body = MeshBuilder("WalletCasingMesh")
    body.add_box((0.056, 0.022, 0.145), "gunmetal", center=(0.0, 0.0, 0.0))
    body.add_box((0.032, 0.012, 0.028), "gold_shiny", center=(0.0, 0.0, -0.085))
    body.add_box((0.064, 0.026, 0.068), "steel_bright", center=(0.0, 0.002, +0.038))
    w_idx = scene.add_node("WalletCasing", mesh=body)

    scr = MeshBuilder("CryptoScreenMesh")
    scr.add_box((0.040, 0.004, 0.052), "emissive_cyan", center=(0.0, 0.0115, -0.026))
    scr.add_box((0.012, 0.005, 0.012), "emissive_amber", center=(0.0, 0.0115, -0.060))
    scene.add_node("CryptoScreen", mesh=scr, parent=w_idx)
    return scene.save(out_path)


def gen_loot_secret_dossier(out_path: Path) -> int:
    scene = GLTFSceneBuilder("LootSecretDossier")
    folder = MeshBuilder("FolderCoverMesh")
    folder.add_box((0.30, 0.026, 0.22), "folder_manila", center=(0.0, 0.0, 0.0))
    folder.add_box((0.09, 0.008, 0.026), "folder_manila", center=(-0.09, 0.009, -0.118))
    f_idx = scene.add_node("FolderCover", mesh=folder)

    papers = MeshBuilder("PaperStackMesh")
    papers.add_box((0.285, 0.016, 0.205), "paper_white", center=(0.008, 0.001, -0.006))
    scene.add_node("PaperStack", mesh=papers, parent=f_idx)

    stamp = MeshBuilder("RedStampMesh")
    stamp.add_box((0.305, 0.030, 0.022), "cloth_crimson", center=(0.0, 0.001, 0.0))
    stamp.add_box((0.12, 0.004, 0.042), "cloth_crimson", center=(0.02, 0.015, -0.045))
    stamp.add_cylinder(0.022, 0.022, 0.006, "gold_shiny", segments=10, base_center=(-0.08, 0.013, 0.0))
    scene.add_node("RedStamp", mesh=stamp, parent=f_idx)
    return scene.save(out_path)


def gen_loot_flat_tv(out_path: Path) -> int:
    """Compact ~0.48m tall widescreen TV centered around (0,0,0) so 2-hand carry never blinds view."""
    scene = GLTFSceneBuilder("LootFlatTV")
    stand = MeshBuilder("TVStandMesh")
    for sx in (-1, +1):
        leg_xf = mat4_trs(pos=(0.20 * sx, -0.225, 0.0), rot_deg=(0.0, 28.0 * sx, 0.0))
        stand.add_box((0.26, 0.024, 0.040), "gunmetal", center=(0.0, 0.0, 0.0), xform=leg_xf)
    stand.add_box((0.10, 0.10, 0.045), "gunmetal", center=(0.0, -0.185, 0.018))
    st_idx = scene.add_node("TVStand", mesh=stand)

    frame = MeshBuilder("TVFrameMesh")
    frame.add_box((0.88, 0.42, 0.042), "rubber_black", center=(0.0, 0.03, 0.0))
    frame.add_box((0.38, 0.20, 0.030), "gunmetal", center=(0.0, 0.01, 0.032))
    frame.add_box((0.018, 0.010, 0.008), "emissive_red", center=(0.39, -0.165, -0.022))
    fr_idx = scene.add_node("TVFrame", mesh=frame, parent=st_idx)

    scr = MeshBuilder("TVScreenMesh")
    scr.add_box((0.83, 0.37, 0.008), "glass_dark", center=(0.0, 0.03, -0.021))
    scene.add_node("TVScreen", mesh=scr, parent=fr_idx)
    return scene.save(out_path)


def gen_loot_microwave(out_path: Path) -> int:
    """Compact ~0.30m tall microwave centered around (0,0,0)."""
    scene = GLTFSceneBuilder("LootMicrowave")
    body = MeshBuilder("MicrowaveBodyMesh")
    body.add_box((0.50, 0.28, 0.35), "appliance_white", center=(0.0, 0.005, 0.0))
    for fx in (-0.20, +0.20):
        for fz in (-0.13, +0.13):
            body.add_cylinder(0.020, 0.020, 0.014, "rubber_black", segments=8, base_center=(fx, -0.148, fz))
    m_idx = scene.add_node("MicrowaveBody", mesh=body)

    door = MeshBuilder("DoorGlassMesh")
    door.add_box((0.35, 0.23, 0.020), "rubber_black", center=(-0.06, 0.005, -0.178))
    door.add_box((0.27, 0.17, 0.010), "glass_dark", center=(-0.07, 0.005, -0.186))
    door.add_box((0.020, 0.19, 0.028), "steel_bright", center=(+0.092, 0.005, -0.198))
    scene.add_node("DoorGlass", mesh=door, parent=m_idx)

    panel = MeshBuilder("ControlPanelMesh")
    panel.add_box((0.10, 0.23, 0.015), "gunmetal", center=(+0.182, 0.005, -0.176))
    panel.add_box((0.074, 0.036, 0.008), "emissive_green", center=(+0.182, 0.082, -0.184))
    panel.add_cylinder(0.020, 0.020, 0.014, "gold_shiny", segments=10,
                       xform=mat4_trs(pos=(+0.182, -0.065, -0.182), rot_deg=(-90.0, 0.0, 0.0)))
    scene.add_node("ControlPanel", mesh=panel, parent=m_idx)
    return scene.save(out_path)


def gen_loot_heavy_safe(out_path: Path) -> int:
    """
    Compact ~0.50m height (y = -0.25 .. +0.25) centered heavy safe with brushed steel_safe
    finish, bright trim bezel, shiny 4-spoke gold vault wheel & glowing amber keypad!
    """
    scene = GLTFSceneBuilder("LootHeavySafe")
    body = MeshBuilder("SafeBodyMesh")
    for fx in (-0.19, +0.19):
        for fz in (-0.17, +0.17):
            body.add_box((0.075, 0.030, 0.075), "cast_iron", center=(fx, -0.235, fz))
    body.add_box((0.50, 0.45, 0.44), "safe_steel", center=(0.0, 0.0, 0.0))
    body.add_box((0.52, 0.032, 0.46), "steel_bright", center=(0.0, 0.234, 0.0))
    body.add_box((0.52, 0.028, 0.46), "steel_bright", center=(0.0, -0.215, 0.0))
    s_idx = scene.add_node("SafeBody", mesh=body)

    door = MeshBuilder("SafeDoorMesh")
    door.add_box((0.40, 0.36, 0.036), "gunmetal", center=(0.0, 0.005, -0.225))
    for hy in (-0.11, +0.12):
        door.add_cylinder(0.020, 0.020, 0.068, "steel_bright", segments=8, base_center=(+0.205, hy - 0.034, -0.228))
    door.add_box((0.095, 0.115, 0.020), "rubber_black", center=(+0.105, 0.045, -0.246))
    door.add_box((0.068, 0.022, 0.008), "emissive_amber", center=(+0.105, 0.082, -0.256))
    d_idx = scene.add_node("SafeDoor", mesh=door, parent=s_idx)

    wheel = MeshBuilder("SpinWheelMesh")
    w_xf = mat4_trs(pos=(-0.068, 0.0, -0.248), rot_deg=(-90.0, 0.0, 0.0))
    wheel.add_cylinder(0.028, 0.028, 0.036, "gold_shiny", segments=10, base_center=(0.0, 0.0, 0.0), xform=w_xf)
    wheel.add_torus(0.080, 0.012, "gold_shiny", center=(0.0, 0.032, 0.0), major_segs=12, minor_segs=6, xform=w_xf)
    for ang_deg in (0.0, 90.0, 180.0, 270.0):
        sp_xf = mat4_mul(w_xf, mat4_trs(pos=(0.0, 0.032, 0.0), rot_deg=(0.0, ang_deg, 90.0)))
        wheel.add_cylinder(0.009, 0.009, 0.085, "gold_shiny", segments=6, base_center=(0.0, 0.0, 0.0), xform=sp_xf)
    scene.add_node("SpinWheel", mesh=wheel, parent=d_idx)
    return scene.save(out_path)


def gen_loot_gold_statue(out_path: Path) -> int:
    """Compact ~0.52m tall solid-gold idol centered around (0,0,0) (y = -0.26 .. +0.26)."""
    scene = GLTFSceneBuilder("LootGoldStatue")
    ped = MeshBuilder("PedestalMesh")
    ped.add_tapered_box((0.30, 0.30), (0.26, 0.26), 0.055, "marble_dark", base_center=(0.0, -0.26, 0.0))
    ped.add_tapered_box((0.24, 0.24), (0.21, 0.21), 0.075, "marble_dark", base_center=(0.0, -0.205, 0.0))
    ped.add_box((0.14, 0.042, 0.014), "gold_shiny", center=(0.0, -0.168, -0.118))
    p_idx = scene.add_node("Pedestal", mesh=ped)

    idol = MeshBuilder("GoldIdolMesh")
    idol.add_cylinder(0.095, 0.095, 0.022, "gold_shiny", segments=10, base_center=(0.0, -0.130, 0.0))
    idol.add_tapered_box((0.115, 0.095), (0.155, 0.115), 0.165, "gold_shiny", base_center=(0.0, -0.108, 0.0))
    idol.add_pill_capsule(0.058, 0.045, "gold_shiny", segments=10, cap_rings=3, base_center=(0.0, 0.057, 0.0))
    for sx in (-1, +1):
        arm_xf = mat4_trs(pos=(0.078 * sx, 0.042, 0.0), rot_deg=(0.0, 0.0, -30.0 * sx))
        idol.add_cylinder(0.022, 0.018, 0.145, "gold_shiny", segments=8, base_center=(0.0, 0.0, 0.0), xform=arm_xf)
    idol.add_cylinder(0.052, 0.018, 0.050, "emissive_cyan", segments=8, base_center=(0.0, 0.210, 0.0))
    idol.add_cylinder(0.052, 0.004, 0.042, "emissive_cyan", segments=8, base_center=(0.0, 0.210, 0.0),
                      xform=mat4_trs(pos=(0.0, 0.420, 0.0), rot_deg=(180.0, 0.0, 0.0)))
    scene.add_node("GoldIdol", mesh=idol, parent=p_idx)
    return scene.save(out_path)


def _build_vehicle_wheel(radius: float, width: float, rim_mat: str = "steel_bright") -> MeshBuilder:
    """Wheel centered at (0,0,0) with rotation axis along X."""
    mb = MeshBuilder("WheelMesh")
    w_xf = mat4_trs(pos=(-width * 0.5, 0.0, 0.0), rot_deg=(0.0, 0.0, -90.0))
    mb.add_cylinder(radius, radius, width, "rubber_black", segments=12, base_center=(0.0, 0.0, 0.0), xform=w_xf)
    mb.add_cylinder(radius * 0.58, radius * 0.58, width + 0.016, rim_mat, segments=8,
                    base_center=(0.0, -0.008, 0.0), xform=w_xf)
    return mb


def gen_prop_team_van(out_path: Path) -> int:
    """
    props/team_van.glb
    Full-scale heist cargo van (front cab -Z, open rear cargo bay +Z, wheels touching Y=0).
    Nodes: VanChassis, RearDoorLeft, RearDoorRight, WheelFL, WheelFR, WheelRL, WheelRR,
           RetreatButtonBox -> RetreatButton.
    """
    scene = GLTFSceneBuilder("TeamVan")
    chassis = MeshBuilder("VanChassisMesh")

    # Lower frame & cargo floor bed (y=0.36..0.48, z=-2.35..+2.35)
    chassis.add_box((2.02, 0.14, 4.70), "cast_iron", center=(0.0, 0.42, 0.0))
    chassis.add_box((2.10, 0.16, 0.16), "rubber_black", center=(0.0, 0.38, -2.38))  # Front bumper
    chassis.add_box((2.10, 0.16, 0.16), "rubber_black", center=(0.0, 0.38, +2.38))  # Rear step bumper

    # Front Cab (-Z: z=-2.35..-0.85)
    chassis.add_tapered_box((2.00, 0.85), (1.94, 0.75), 0.72, "van_navy", base_center=(0.0, 0.48, -1.92), top_offset=(0.0, 0.08))
    chassis.add_tapered_box((1.98, 0.90), (1.88, 0.82), 1.66, "van_navy", base_center=(0.0, 0.48, -1.10))
    # Windshield & cab side windows
    ws_xf = mat4_trs(pos=(0.0, 1.56, -1.52), rot_deg=(24.0, 0.0, 0.0))
    chassis.add_box((1.72, 0.62, 0.04), "glass_dark", center=(0.0, 0.0, 0.0), xform=ws_xf)
    chassis.add_box((1.96, 0.48, 0.56), "glass_dark", center=(0.0, 1.56, -1.08))
    # Grille + Glowing Headlights + Turn signals
    chassis.add_box((1.10, 0.34, 0.05), "gunmetal", center=(0.0, 0.78, -2.36))
    for sx in (-1, +1):
        chassis.add_box((0.28, 0.18, 0.05), "emissive_headlight", center=(0.74 * sx, 0.84, -2.36))
        chassis.add_box((0.16, 0.10, 0.05), "emissive_amber", center=(0.82 * sx, 0.62, -2.36))
        chassis.add_box((0.12, 0.22, 0.08), "rubber_black", center=(1.04 * sx, 1.42, -1.35))  # Mirrors

    # Hollow Open Rear Cargo Bay (z=-0.65..+2.35, open at +Z!)
    chassis.add_box((1.94, 1.66, 0.10), "van_navy", center=(0.0, 1.31, -0.68))  # Cab bulkhead wall
    chassis.add_box((0.10, 1.66, 3.05), "van_navy", center=(-0.96, 1.31, +0.82))  # Left cargo wall
    chassis.add_box((0.10, 1.66, 3.05), "van_navy", center=(+0.96, 1.31, +0.82))  # Right cargo wall
    chassis.add_box((2.02, 0.10, 3.12), "van_navy", center=(0.0, 2.16, +0.80))  # Cargo roof
    # Interior cargo ceiling lamp + Rear red brake lights
    chassis.add_box((0.36, 0.04, 0.18), "emissive_headlight", center=(0.0, 2.09, +0.85))
    for sx in (-1, +1):
        chassis.add_box((0.10, 0.34, 0.05), "emissive_red", center=(0.96 * sx, 0.92, +2.36))

    van_idx = scene.add_node("VanChassis", mesh=chassis)

    # Wide-open rear cargo doors (+Z)
    for side, dname in ((-1, "RearDoorLeft"), (+1, "RearDoorRight")):
        door_mb = MeshBuilder(f"{dname}Mesh")
        door_mb.add_box((0.92, 1.58, 0.07), "van_navy", center=(0.46 * (-side), 0.0, 0.0))
        door_mb.add_box((0.64, 0.52, 0.09), "glass_dark", center=(0.46 * (-side), 0.36, 0.0))
        scene.add_node(
            dname,
            mesh=door_mb,
            parent=van_idx,
            translation=(1.00 * side, 1.32, +2.35),
            rotation_deg=(0.0, -108.0 * side, 0.0),
        )

    # 4 Wheels (r=0.38 -> center at Y=0.38 so tires kiss Y=0.0)
    wheel_specs = [
        ("WheelFL", (-0.98, 0.38, -1.55)),
        ("WheelFR", (+0.98, 0.38, -1.55)),
        ("WheelRL", (-0.98, 0.38, +1.42)),
        ("WheelRR", (+0.98, 0.38, +1.42)),
    ]
    for wname, wpos in wheel_specs:
        scene.add_node(wname, mesh=_build_vehicle_wheel(0.38, 0.26, "steel_bright"), parent=van_idx, translation=wpos)

    # Prominent Side/Rear Early Retreat Special Button Box!
    box_mb = MeshBuilder("RetreatButtonBoxMesh")
    box_mb.add_box((0.14, 0.28, 0.22), "ziptie_yellow", center=(0.0, 0.0, 0.0))
    box_mb.add_box((0.15, 0.05, 0.23), "rubber_black", center=(0.0, 0.11, 0.0))
    btn_box_idx = scene.add_node("RetreatButtonBox", mesh=box_mb, parent=van_idx, translation=(+1.06, 1.28, +2.02))

    btn_mb = MeshBuilder("RetreatButtonMesh")
    btn_xf = mat4_trs(pos=(0.07, -0.02, 0.0), rot_deg=(0.0, 0.0, -90.0))
    btn_mb.add_cylinder(0.058, 0.058, 0.022, "gunmetal", segments=10, base_center=(0.0, 0.0, 0.0), xform=btn_xf)
    btn_mb.add_cylinder(0.046, 0.042, 0.042, "emissive_red", segments=10, base_center=(0.0, 0.020, 0.0), xform=btn_xf)
    scene.add_node("RetreatButton", mesh=btn_mb, parent=btn_box_idx)

    return scene.save(out_path)


def gen_prop_stealable_sedan(out_path: Path) -> int:
    """
    props/stealable_sedan.glb
    Low-poly rich-house stealable sedan (front -Z, wheels touching Y=0).
    Nodes: SedanBody, WheelFL, WheelFR, WheelRL, WheelRR.
    """
    scene = GLTFSceneBuilder("StealableSedan")
    body = MeshBuilder("SedanBodyMesh")
    # Sleek crimson metallic lower chassis + tapered greenhouse cabin
    body.add_tapered_box((1.84, 4.30), (1.80, 4.18), 0.54, "crowbar_red", base_center=(0.0, 0.30, 0.0))
    body.add_tapered_box((1.68, 2.15), (1.42, 1.55), 0.54, "crowbar_red", base_center=(0.0, 0.84, +0.08))
    # Tinted cabin windows (front/rear/sides)
    body.add_tapered_box((1.52, 2.18), (1.30, 1.58), 0.44, "glass_dark", base_center=(0.0, 0.86, +0.08))
    body.add_tapered_box((1.70, 2.02), (1.44, 1.48), 0.44, "glass_dark", base_center=(0.0, 0.86, +0.08))
    # Bumpers + gold grille trim + glowing headlights & brake lights
    body.add_box((1.88, 0.16, 0.14), "rubber_black", center=(0.0, 0.34, -2.18))
    body.add_box((1.88, 0.16, 0.14), "rubber_black", center=(0.0, 0.34, +2.18))
    body.add_box((0.88, 0.22, 0.05), "gold_shiny", center=(0.0, 0.56, -2.15))
    for sx in (-1, +1):
        body.add_box((0.30, 0.14, 0.05), "emissive_headlight", center=(0.66 * sx, 0.62, -2.15))
        body.add_box((0.34, 0.14, 0.05), "emissive_red", center=(0.64 * sx, 0.64, +2.15))
    s_idx = scene.add_node("SedanBody", mesh=body)

    for wname, wpos in [
        ("WheelFL", (-0.90, 0.33, -1.34)),
        ("WheelFR", (+0.90, 0.33, -1.34)),
        ("WheelRL", (-0.90, 0.33, +1.34)),
        ("WheelRR", (+0.90, 0.33, +1.34)),
    ]:
        scene.add_node(wname, mesh=_build_vehicle_wheel(0.33, 0.23, "gold_shiny"), parent=s_idx, translation=wpos)
    return scene.save(out_path)


def gen_prop_sell_lever(out_path: Path) -> int:
    """
    props/sell_lever.glb
    Hideout Sell Zone mechanical lever pedestal (base at Y=0).
    Nodes: LeverBase, StatusLight, LeverPivot -> LeverArm.
    """
    scene = GLTFSceneBuilder("SellZoneLever")
    base = MeshBuilder("LeverBaseMesh")
    base.add_box((0.56, 0.08, 0.48), "cast_iron", center=(0.0, 0.04, 0.0))
    base.add_tapered_box((0.46, 0.38), (0.36, 0.30), 0.46, "gunmetal", base_center=(0.0, 0.08, 0.0))
    base.add_box((0.38, 0.06, 0.32), "ziptie_yellow", center=(0.0, 0.52, 0.0))
    base.add_box((0.08, 0.04, 0.22), "rubber_black", center=(0.0, 0.555, 0.0))  # Lever slot
    b_idx = scene.add_node("LeverBase", mesh=base)

    lamp = MeshBuilder("StatusLightMesh")
    lamp.add_cylinder(0.042, 0.042, 0.025, "gunmetal", segments=10, base_center=(0.12, 0.55, -0.09))
    lamp.add_uv_sphere(0.036, "emissive_green", center=(0.12, 0.59, -0.09), segments=10, rings_count=6)
    scene.add_node("StatusLight", mesh=lamp, parent=b_idx)

    piv_idx = scene.add_node("LeverPivot", parent=b_idx, translation=(0.0, 0.52, 0.0), rotation_deg=(-24.0, 0.0, 0.0))
    arm = MeshBuilder("LeverArmMesh")
    arm.add_cylinder(0.022, 0.018, 0.48, "steel_bright", segments=8, base_center=(0.0, 0.0, 0.0))
    arm.add_box((0.18, 0.055, 0.055), "cloth_crimson", center=(0.0, 0.49, 0.0))
    arm.add_cylinder(0.032, 0.032, 0.024, "gold_shiny", segments=8,
                     xform=mat4_trs(pos=(-0.10, 0.49, 0.0), rot_deg=(0.0, 0.0, 90.0)))
    arm.add_cylinder(0.032, 0.032, 0.024, "gold_shiny", segments=8,
                     xform=mat4_trs(pos=(+0.076, 0.49, 0.0), rot_deg=(0.0, 0.0, 90.0)))
    scene.add_node("LeverArm", mesh=arm, parent=piv_idx)
    return scene.save(out_path)


def gen_prop_security_camera(out_path: Path) -> int:
    """
    props/security_camera.glb
    Mount at (0,0,0) (+Z wall side), camera lens & laser emitter aiming forward along -Z.
    Nodes: MountBracket, CameraHead -> StatusLED.
    """
    scene = GLTFSceneBuilder("SecurityCamera")
    mount = MeshBuilder("MountBracketMesh")
    mount.add_box((0.14, 0.18, 0.025), "gunmetal", center=(0.0, 0.0, +0.16))
    arm_xf = mat4_trs(pos=(0.0, -0.04, +0.15), rot_deg=(-75.0, 0.0, 0.0))
    mount.add_cylinder(0.020, 0.018, 0.16, "steel_bright", segments=8, base_center=(0.0, 0.0, 0.0), xform=arm_xf)
    m_idx = scene.add_node("MountBracket", mesh=mount)

    cam = MeshBuilder("CameraHeadMesh")
    cam.add_box((0.15, 0.13, 0.28), "appliance_white", center=(0.0, 0.04, -0.04))
    cam.add_box((0.165, 0.025, 0.31), "gunmetal", center=(0.0, 0.11, -0.055))  # Top sun hood
    lens_xf = mat4_trs(pos=(0.0, 0.035, -0.18), rot_deg=(-90.0, 0.0, 0.0))
    cam.add_cylinder(0.048, 0.044, 0.035, "rubber_black", segments=10, base_center=(0.0, 0.0, 0.0), xform=lens_xf)
    cam.add_cylinder(0.038, 0.038, 0.008, "glass_dark", segments=10, base_center=(0.0, 0.032, 0.0), xform=lens_xf)
    c_idx = scene.add_node("CameraHead", mesh=cam, parent=m_idx)

    led = MeshBuilder("StatusLEDMesh")
    led.add_uv_sphere(0.016, "emissive_red", center=(0.048, 0.080, -0.182), segments=8, rings_count=5)
    scene.add_node("StatusLED", mesh=led, parent=c_idx)
    return scene.save(out_path)


def gen_prop_evidence_table(out_path: Path) -> int:
    """
    props/evidence_table.glb
    Police station confiscated-gear evidence table outside JailCell (base at Y=0).
    Nodes: TableFrame, EvidenceTray.
    """
    scene = GLTFSceneBuilder("EvidenceTable")
    frame = MeshBuilder("TableFrameMesh")
    # 4 sturdy gunmetal legs + lower shelf + warm wood/metal tabletop (1.80 x 0.80 x 0.90m)
    for lx in (-0.82, +0.82):
        for lz in (-0.38, +0.38):
            frame.add_box((0.06, 0.76, 0.06), "gunmetal", center=(lx, 0.38, lz))
    frame.add_box((1.68, 0.03, 0.78), "gunmetal", center=(0.0, 0.22, 0.0))  # Lower shelf
    frame.add_box((1.82, 0.05, 0.92), "steel_bright", center=(0.0, 0.775, 0.0))
    frame.add_box((1.78, 0.04, 0.88), "wood_warm", center=(0.0, 0.79, 0.0))
    t_idx = scene.add_node("TableFrame", mesh=frame)

    tray = MeshBuilder("EvidenceTrayMesh")
    # Open yellow/dark evidence bin + upright placard marker on top of table
    tray.add_box((0.68, 0.02, 0.48), "cast_iron", center=(-0.25, 0.82, 0.0))
    tray.add_box((0.68, 0.09, 0.03), "ziptie_yellow", center=(-0.25, 0.855, -0.23))
    tray.add_box((0.68, 0.09, 0.03), "ziptie_yellow", center=(-0.25, 0.855, +0.23))
    tray.add_box((0.03, 0.09, 0.44), "ziptie_yellow", center=(-0.58, 0.855, 0.0))
    tray.add_box((0.03, 0.09, 0.44), "ziptie_yellow", center=(+0.08, 0.855, 0.0))
    # Yellow A-frame evidence number tent marker
    tray.add_tapered_box((0.14, 0.10), (0.14, 0.01), 0.13, "ziptie_yellow", base_center=(+0.48, 0.81, -0.12))
    scene.add_node("EvidenceTray", mesh=tray, parent=t_idx)
    return scene.save(out_path)


def gen_prop_bed_single(out_path: Path) -> int:
    """
    props/bed_single.glb
    Cozy suburban/mansion single bed (base at Y=0, ~1.12m W x 0.80m H x 2.06m L).
    Nodes: BedFrame, Mattress, Pillow, Blanket.
    """
    scene = GLTFSceneBuilder("BedSingle")
    frame = MeshBuilder("BedFrameMesh")
    for lx in (-0.51, +0.51):
        for lz, lh in ((-0.98, 0.80), (+0.98, 0.56)):
            frame.add_box((0.08, lh, 0.08), "wood_walnut", center=(lx, lh * 0.5, lz))
    frame.add_box((1.10, 0.14, 2.02), "wood_warm", center=(0.0, 0.25, 0.0))
    frame.add_box((1.10, 0.44, 0.06), "wood_walnut", center=(0.0, 0.56, -0.98))  # Headboard (-Z)
    frame.add_box((1.10, 0.24, 0.06), "wood_walnut", center=(0.0, 0.44, +0.98))  # Footboard (+Z)
    f_idx = scene.add_node("BedFrame", mesh=frame)

    matt = MeshBuilder("MattressMesh")
    matt.add_tapered_box((1.02, 1.88), (0.98, 1.84), 0.16, "cloth_civ_cream", base_center=(0.0, 0.32, 0.0))
    m_idx = scene.add_node("Mattress", mesh=matt, parent=f_idx)

    pil = MeshBuilder("PillowMesh")
    pil.add_tapered_box((0.68, 0.34), (0.58, 0.26), 0.11, "paper_white", base_center=(0.0, 0.47, -0.68))
    scene.add_node("Pillow", mesh=pil, parent=m_idx)

    blk = MeshBuilder("BlanketMesh")
    blk.add_tapered_box((1.05, 1.28), (1.00, 1.24), 0.18, "cloth_civ_teal", base_center=(0.0, 0.325, +0.28))
    blk.add_box((1.06, 0.04, 0.18), "paper_white", center=(0.0, 0.495, -0.27))  # Folded sheet cuff
    scene.add_node("Blanket", mesh=blk, parent=m_idx)
    return scene.save(out_path)


def gen_prop_wood_desk(out_path: Path) -> int:
    """
    props/wood_desk.glb
    Interior wooden desk / loot table (base at Y=0, flat top at Y=0.75m, 1.40m W x 0.72m D).
    Nodes: DeskFrame, DeskTop, DrawerUnit.
    """
    scene = GLTFSceneBuilder("WoodDesk")
    frame = MeshBuilder("DeskFrameMesh")
    for lx in (-0.64, +0.64):
        for lz in (-0.30, +0.30):
            frame.add_tapered_box((0.055, 0.055), (0.070, 0.070), 0.71, "wood_walnut", base_center=(lx, 0.0, lz))
    frame.add_box((1.28, 0.08, 0.04), "wood_walnut", center=(0.0, 0.66, +0.28))  # Back modesty rail
    f_idx = scene.add_node("DeskFrame", mesh=frame)

    top = MeshBuilder("DeskTopMesh")
    top.add_box((1.40, 0.045, 0.72), "wood_warm", center=(0.0, 0.7275, 0.0))
    scene.add_node("DeskTop", mesh=top, parent=f_idx)

    drw = MeshBuilder("DrawerUnitMesh")
    drw.add_box((0.42, 0.46, 0.60), "wood_walnut", center=(+0.42, 0.46, 0.0))
    for dy in (0.34, 0.50, 0.63):
        drw.add_box((0.36, 0.11, 0.02), "wood_light", center=(+0.42, dy, -0.305))
        drw.add_box((0.08, 0.02, 0.025), "gold_shiny", center=(+0.42, dy, -0.320))
    scene.add_node("DrawerUnit", mesh=drw, parent=f_idx)
    return scene.save(out_path)


def gen_prop_closet_wardrobe(out_path: Path) -> int:
    """
    props/closet_wardrobe.glb
    Tall wooden double-door closet / wardrobe for indoor HidingSpot3D (base at Y=0, 1.22m x 2.00m x 0.86m).
    Nodes: WardrobeBody, DoorLeft, DoorRight.
    """
    scene = GLTFSceneBuilder("ClosetWardrobe")
    body = MeshBuilder("WardrobeBodyMesh")
    body.add_box((1.22, 0.08, 0.86), "wood_walnut", center=(0.0, 0.04, 0.0))
    body.add_box((1.18, 1.84, 0.80), "wood_warm", center=(0.0, 1.00, +0.02))
    body.add_tapered_box((1.26, 0.90), (1.20, 0.84), 0.08, "wood_walnut", base_center=(0.0, 1.92, 0.0))  # Crown molding
    w_idx = scene.add_node("WardrobeBody", mesh=body)

    for side, dname in ((-1, "DoorLeft"), (+1, "DoorRight")):
        door = MeshBuilder(f"{dname}Mesh")
        door.add_box((0.55, 1.76, 0.04), "wood_walnut", center=(0.285 * side, 1.00, -0.395))
        door.add_box((0.43, 0.72, 0.02), "wood_light", center=(0.285 * side, 1.42, -0.415))
        door.add_box((0.43, 0.72, 0.02), "wood_light", center=(0.285 * side, 0.58, -0.415))
        door.add_cylinder(0.018, 0.018, 0.12, "gold_shiny", segments=8, base_center=(0.055 * side, 0.96, -0.435))
        scene.add_node(dname, mesh=door, parent=w_idx)
    return scene.save(out_path)


def gen_prop_bush_foliage(out_path: Path) -> int:
    """
    props/bush_foliage.glb
    Lush multi-clustered faceted green shrub for yard corpse HidingSpot3D (base at Y=0, ~1.76m W x 1.24m H).
    Nodes: BushStems, FoliageCluster.
    """
    scene = GLTFSceneBuilder("BushFoliage")
    stems = MeshBuilder("BushStemsMesh")
    for sx, sz, rot_z in ((-0.22, -0.10, 16.0), (+0.24, +0.12, -18.0), (0.0, -0.05, 5.0)):
        st_xf = mat4_trs(pos=(sx, 0.0, sz), rot_deg=(0.0, 0.0, rot_z))
        stems.add_cylinder(0.065, 0.040, 0.42, "wood_walnut", segments=6, base_center=(0.0, 0.0, 0.0), xform=st_xf)
    st_idx = scene.add_node("BushStems", mesh=stems)

    leaves = MeshBuilder("FoliageClusterMesh")
    lobe_specs = [
        ((0.0, 0.62, 0.0), 0.62, (1.22, 0.92, 1.15), "foliage_mid"),
        ((-0.46, 0.48, -0.18), 0.46, (1.05, 0.88, 1.00), "foliage_dark"),
        ((+0.48, 0.50, -0.14), 0.45, (1.05, 0.90, 1.02), "foliage_bright"),
        ((-0.34, 0.46, +0.34), 0.44, (1.08, 0.85, 0.98), "foliage_mid"),
        ((+0.36, 0.44, +0.32), 0.43, (1.04, 0.85, 1.00), "foliage_dark"),
        ((0.04, 0.88, -0.06), 0.38, (1.12, 0.82, 1.06), "foliage_bright"),
    ]
    for lpos, lrad, lscale, lmat in lobe_specs:
        leaves.add_uv_sphere(lrad, lmat, center=lpos, segments=7, rings_count=4, scale=lscale)
    scene.add_node("FoliageCluster", mesh=leaves, parent=st_idx)
    return scene.save(out_path)


# =============================================================================
# 7. Asset Manifest (40 Models), Strict glTF 2.0 Binary Validator (--verify) & CLI
# =============================================================================

ASSET_MANIFEST: List[Tuple[str, object, List[str]]] = [
    # Characters (6)
    (
        "characters/burglar_player.glb",
        gen_burglar_player,
        [
            "PillHead",
            "MaskMesh",
            "LeftGooglyEye",
            "RightGooglyEye",
            "Torso",
            "LeftArm",
            "RightArm",
            "LeftLeg",
            "RightLeg",
            "Armor_Lv1",
            "Armor_Lv2",
            "Armor_Lv3",
        ],
    ),
    ("characters/fp_hands.glb", gen_fp_hands, ["LeftHand", "RightHand"]),
    (
        "characters/npc_civilian.glb",
        lambda p: _gen_npc_variant(p, "civilian"),
        ["Head", "Torso", "LeftArm", "RightArm", "LeftLeg", "RightLeg"],
    ),
    (
        "characters/npc_guard.glb",
        lambda p: _gen_npc_variant(p, "guard"),
        ["Head", "Torso", "LeftArm", "RightArm", "LeftLeg", "RightLeg"],
    ),
    (
        "characters/npc_police.glb",
        lambda p: _gen_npc_variant(p, "police"),
        ["Head", "Torso", "LeftArm", "RightArm", "LeftLeg", "RightLeg"],
    ),
    (
        "characters/npc_swat.glb",
        lambda p: _gen_npc_variant(p, "swat"),
        ["Head", "Torso", "LeftArm", "RightArm", "LeftLeg", "RightLeg"],
    ),
    # Weapons (10)
    ("weapons/bat.glb", gen_weapon_bat, ["BatMesh"]),
    ("weapons/pan.glb", gen_weapon_pan, ["PanMesh"]),
    ("weapons/crowbar.glb", gen_weapon_crowbar, ["CrowbarMesh"]),
    ("weapons/hammer.glb", gen_weapon_hammer, ["HammerMesh"]),
    ("weapons/knife.glb", gen_weapon_knife, ["KnifeMesh"]),
    ("weapons/axe.glb", gen_weapon_axe, ["AxeMesh"]),
    ("weapons/katana.glb", gen_weapon_katana, ["KatanaMesh"]),
    ("weapons/silenced_pistol.glb", gen_weapon_silenced_pistol, ["PistolBody", "Suppressor"]),
    ("weapons/ak47.glb", gen_weapon_ak47, ["RifleBody", "Magazine"]),
    ("weapons/barrett_50cal.glb", gen_weapon_barrett_50cal, ["BarrettBody", "MuzzleBrake", "Scope"]),
    # Tools (6)
    ("tools/lockpick.glb", gen_tool_lockpick, ["LockpickSet"]),
    ("tools/ziptie.glb", gen_tool_ziptie, ["ZiptieMesh"]),
    ("tools/glass_cutter.glb", gen_tool_glass_cutter, ["GlassCutterMesh"]),
    ("tools/medkit.glb", gen_tool_medkit, ["MedkitBox", "CrossEmblem"]),
    ("tools/walkie_talkie.glb", gen_tool_walkie_talkie, ["RadioBody", "Antenna", "Screen"]),
    ("tools/hacker_deck.glb", gen_tool_hacker_deck, ["DeckBase", "DeckScreen", "AntennaLeft", "AntennaRight"]),
    # Loot (9)
    ("loot/gold_ring.glb", gen_loot_gold_ring, ["GoldBand", "DiamondGem"]),
    ("loot/gold_watch.glb", gen_loot_gold_watch, ["WatchStrap", "WatchCase"]),
    ("loot/bank_card.glb", gen_loot_bank_card, ["CardBody", "GoldChip"]),
    ("loot/crypto_wallet.glb", gen_loot_crypto_wallet, ["WalletCasing", "CryptoScreen"]),
    ("loot/secret_dossier.glb", gen_loot_secret_dossier, ["FolderCover", "PaperStack", "RedStamp"]),
    ("loot/flat_tv.glb", gen_loot_flat_tv, ["TVStand", "TVFrame", "TVScreen"]),
    ("loot/microwave.glb", gen_loot_microwave, ["MicrowaveBody", "DoorGlass", "ControlPanel"]),
    ("loot/heavy_safe.glb", gen_loot_heavy_safe, ["SafeBody", "SafeDoor", "SpinWheel"]),
    ("loot/gold_statue.glb", gen_loot_gold_statue, ["Pedestal", "GoldIdol"]),
    # Props & Vehicles (9)
    (
        "props/team_van.glb",
        gen_prop_team_van,
        [
            "VanChassis",
            "RearDoorLeft",
            "RearDoorRight",
            "WheelFL",
            "WheelFR",
            "WheelRL",
            "WheelRR",
            "RetreatButtonBox",
            "RetreatButton",
        ],
    ),
    ("props/stealable_sedan.glb", gen_prop_stealable_sedan, ["SedanBody", "WheelFL", "WheelFR", "WheelRL", "WheelRR"]),
    ("props/sell_lever.glb", gen_prop_sell_lever, ["LeverBase", "StatusLight", "LeverPivot", "LeverArm"]),
    ("props/security_camera.glb", gen_prop_security_camera, ["MountBracket", "CameraHead", "StatusLED"]),
    ("props/evidence_table.glb", gen_prop_evidence_table, ["TableFrame", "EvidenceTray"]),
    ("props/bed_single.glb", gen_prop_bed_single, ["BedFrame", "Mattress", "Pillow", "Blanket"]),
    ("props/wood_desk.glb", gen_prop_wood_desk, ["DeskFrame", "DeskTop", "DrawerUnit"]),
    ("props/closet_wardrobe.glb", gen_prop_closet_wardrobe, ["WardrobeBody", "DoorLeft", "DoorRight"]),
    ("props/bush_foliage.glb", gen_prop_bush_foliage, ["BushStems", "FoliageCluster"]),
]


def verify_glb_file(glb_path: Path, expected_nodes: Sequence[str]) -> Tuple[int, int]:
    """
    Strictly validate a binary glTF 2.0 (.glb) file against glTF 2.0 & Godot 4.6 rules.
    Returns (node_count, triangle_count) or raises AssertionError / ValueError.
    """
    if not glb_path.is_file():
        raise FileNotFoundError(f"Missing GLB file: {glb_path}")
    raw = glb_path.read_bytes()
    if len(raw) < 28:
        raise ValueError(f"{glb_path.name}: file too small ({len(raw)} bytes)")

    magic, version, total_len = struct.unpack_from("<III", raw, 0)
    if magic != GLB_MAGIC:
        raise ValueError(f"{glb_path.name}: invalid magic 0x{magic:08X} != 0x{GLB_MAGIC:08X}")
    if version != GLB_VERSION:
        raise ValueError(f"{glb_path.name}: invalid glTF version {version} != 2")
    if total_len != len(raw):
        raise ValueError(f"{glb_path.name}: header length {total_len} != actual {len(raw)}")

    json_len, json_type = struct.unpack_from("<II", raw, 12)
    if json_type != CHUNK_JSON or json_len % 4 != 0:
        raise ValueError(f"{glb_path.name}: malformed JSON chunk header")
    json_end = 20 + json_len
    gltf = json.loads(raw[20:json_end].decode("utf-8"))

    bin_len, bin_type = struct.unpack_from("<II", raw, json_end)
    if bin_type != CHUNK_BIN or bin_len % 4 != 0:
        raise ValueError(f"{glb_path.name}: malformed BIN chunk header")
    if json_end + 8 + bin_len != total_len:
        raise ValueError(f"{glb_path.name}: chunk lengths do not sum to total_len")
    bin_data = raw[json_end + 8 : total_len]

    if gltf.get("asset", {}).get("version") != "2.0":
        raise ValueError(f"{glb_path.name}: asset.version != '2.0'")

    buffers = gltf.get("buffers", [])
    if len(buffers) != 1 or buffers[0]["byteLength"] <= 0 or buffers[0]["byteLength"] > len(bin_data):
        raise ValueError(f"{glb_path.name}: invalid buffers[0] byteLength")

    nodes = gltf.get("nodes", [])
    node_names = [n.get("name", "") for n in nodes]
    if len(set(node_names)) != len(node_names):
        raise ValueError(f"{glb_path.name}: duplicate node names in {node_names}")
    for req_name in expected_nodes:
        if req_name not in node_names:
            raise ValueError(f"{glb_path.name}: missing expected node '{req_name}' (have {node_names})")

    # Validate materials
    materials = gltf.get("materials", [])
    if not materials:
        raise ValueError(f"{glb_path.name}: no PBR materials defined")
    for m in materials:
        pbr = m.get("pbrMetallicRoughness", {})
        bc = pbr.get("baseColorFactor", [])
        if len(bc) != 4 or any(c < 0.0 or c > 1.0 for c in bc):
            raise ValueError(f"{glb_path.name}: invalid baseColorFactor in material {m.get('name')}")
        if not (0.0 <= pbr.get("metallicFactor", -1.0) <= 1.0):
            raise ValueError(f"{glb_path.name}: invalid metallicFactor")
        if not (0.0 <= pbr.get("roughnessFactor", -1.0) <= 1.0):
            raise ValueError(f"{glb_path.name}: invalid roughnessFactor")
        if "emissiveFactor" in m:
            ef = m["emissiveFactor"]
            if len(ef) != 3 or any(c < 0.0 or c > 1.0 for c in ef):
                raise ValueError(f"{glb_path.name}: emissiveFactor out of [0,1] in {m.get('name')}")

    # Validate meshes, accessors, bufferViews & exact float32 min/max + unit normals
    buffer_views = gltf["bufferViews"]
    accessors = gltf["accessors"]
    meshes = gltf.get("meshes", [])
    if not meshes:
        raise ValueError(f"{glb_path.name}: contains 0 meshes")

    def unpack_vec3_accessor(acc_idx: int) -> Tuple[List[Vec3], Dict[str, object]]:
        acc = accessors[acc_idx]
        if acc["type"] != "VEC3" or acc["componentType"] != COMPONENT_FLOAT:
            raise ValueError(f"{glb_path.name}: accessor {acc_idx} not float32 VEC3")
        count = int(acc["count"])
        bv = buffer_views[acc["bufferView"]]
        offset = int(bv.get("byteOffset", 0)) + int(acc.get("byteOffset", 0))
        byte_needed = count * 12
        if offset % 4 != 0 or offset + byte_needed > len(bin_data):
            raise ValueError(f"{glb_path.name}: accessor {acc_idx} out-of-bounds or unaligned")
        out: List[Vec3] = []
        actual_min = [float("inf"), float("inf"), float("inf")]
        actual_max = [float("-inf"), float("-inf"), float("-inf")]
        for i in range(count):
            vx, vy, vz = struct.unpack_from("<fff", bin_data, offset + i * 12)
            if not (math.isfinite(vx) and math.isfinite(vy) and math.isfinite(vz)):
                raise ValueError(f"{glb_path.name}: NaN/Inf in accessor {acc_idx}")
            out.append((vx, vy, vz))
            for k, val in enumerate((vx, vy, vz)):
                if val < actual_min[k]:
                    actual_min[k] = val
                if val > actual_max[k]:
                    actual_max[k] = val
        json_min = acc.get("min")
        json_max = acc.get("max")
        if json_min is None or json_max is None or len(json_min) != 3 or len(json_max) != 3:
            raise ValueError(f"{glb_path.name}: accessor {acc_idx} missing min/max bounds")
        for k in range(3):
            if abs(json_min[k] - actual_min[k]) > 1e-5 or abs(json_max[k] - actual_max[k]) > 1e-5:
                raise ValueError(
                    f"{glb_path.name}: accessor {acc_idx} bounds mismatch "
                    f"json=({json_min},{json_max}) vs bin=({actual_min},{actual_max})"
                )
        return out, acc

    total_tris = 0
    scene_min = [float("inf"), float("inf"), float("inf")]
    scene_max = [float("-inf"), float("-inf"), float("-inf")]
    for mesh in meshes:
        prims = mesh.get("primitives", [])
        if not prims:
            raise ValueError(f"{glb_path.name}: empty mesh '{mesh.get('name')}'")
        for prim in prims:
            attrs = prim.get("attributes", {})
            if "POSITION" not in attrs or "NORMAL" not in attrs:
                raise ValueError(f"{glb_path.name}: primitive missing POSITION or NORMAL")
            pos_list, pos_acc = unpack_vec3_accessor(attrs["POSITION"])
            nrm_list, _ = unpack_vec3_accessor(attrs["NORMAL"])
            pmin = pos_acc["min"]  # type: ignore[index]
            pmax = pos_acc["max"]  # type: ignore[index]
            for k in range(3):
                scene_min[k] = min(scene_min[k], float(pmin[k]))  # type: ignore[index]
                scene_max[k] = max(scene_max[k], float(pmax[k]))  # type: ignore[index]
            if len(pos_list) != len(nrm_list) or len(pos_list) < 3 or len(pos_list) % 3 != 0:
                raise ValueError(f"{glb_path.name}: invalid split-vertex count {len(pos_list)}")
            for t in range(0, len(pos_list), 3):
                for v_i in range(3):
                    nx, ny, nz = nrm_list[t + v_i]
                    nlen = math.sqrt(nx * nx + ny * ny + nz * nz)
                    if abs(nlen - 1.0) > 2e-3:
                        raise ValueError(f"{glb_path.name}: non-unit normal length {nlen}")
                # Flat shading check: all 3 vertices of triangle share identical face normal
                if nrm_list[t] != nrm_list[t + 1] or nrm_list[t] != nrm_list[t + 2]:
                    raise ValueError(f"{glb_path.name}: non-flat triangle normals at tri {t // 3}")
            total_tris += len(pos_list) // 3

    if total_tris == 0:
        raise ValueError(f"{glb_path.name}: 0 triangles")

    # Wave 1 framing & orientation guardrails
    if glb_path.parent.name == "weapons":
        if not (scene_min[0] <= 0.04 and scene_max[0] >= -0.04 and scene_min[1] <= 0.04 and scene_max[1] >= -0.04):
            raise ValueError(f"{glb_path.name}: grip handle not centered near (0,0,0): min={scene_min}, max={scene_max}")
        if scene_min[2] > -0.20:
            raise ValueError(f"{glb_path.name}: barrel/blade does not extend forward along -Z (min_z={scene_min[2]:.3f})")
        if scene_max[1] > 0.50:
            raise ValueError(f"{glb_path.name}: vertical flagpole detected (max_y={scene_max[1]:.3f} > 0.50)")
    if glb_path.name == "fp_hands.glb":
        by_name = {n["name"]: n.get("translation", [0.0, 0.0, 0.0]) for n in nodes}
        lh = by_name["LeftHand"]
        rh = by_name["RightHand"]
        if abs(lh[0] - (-0.16)) > 1e-4 or abs(lh[1] - (-0.04)) > 1e-4 or abs(lh[2]) > 1e-4:
            raise ValueError(f"fp_hands.glb LeftHand unexpected translation {lh}")
        if abs(rh[0] - 0.16) > 1e-4 or abs(rh[1] - (-0.04)) > 1e-4 or abs(rh[2]) > 1e-4:
            raise ValueError(f"fp_hands.glb RightHand unexpected translation {rh}")
    if glb_path.name == "heavy_safe.glb":
        safe_h = scene_max[1] - scene_min[1]
        if safe_h > 0.55 or abs((scene_max[1] + scene_min[1]) * 0.5) > 0.04:
            raise ValueError(f"heavy_safe.glb out of compact centered spec: y=[{scene_min[1]:.3f}, {scene_max[1]:.3f}]")

    return len(nodes), total_tris


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate & verify Rob and thief .glb 3D assets.")
    parser.add_argument(
        "--verify",
        action="store_true",
        help="Generate (if missing/always) and strictly verify all 36 glTF 2.0 .glb assets.",
    )
    parser.add_argument(
        "--verify-only",
        action="store_true",
        help="Verify existing .glb files without regenerating.",
    )
    args = parser.parse_args()

    project_root = Path(__file__).resolve().parent.parent
    models_root = project_root / "assets" / "models"

    if not args.verify_only:
        total_bytes = 0
        for rel_path, builder_fn, _ in ASSET_MANIFEST:
            target = models_root / rel_path
            written = builder_fn(target)  # type: ignore[operator]
            total_bytes += written
        print(
            f"[gen_glb_assets] Generated {len(ASSET_MANIFEST)} .glb files "
            f"under '{models_root}' ({total_bytes:,} bytes total)."
        )

    if args.verify or args.verify_only:
        grand_tris = 0
        for rel_path, _, expected_nodes in ASSET_MANIFEST:
            target = models_root / rel_path
            node_cnt, tri_cnt = verify_glb_file(target, expected_nodes)
            grand_tris += tri_cnt
            print(
                f"  [OK] {rel_path:<34} | size={target.stat().st_size:>6} B "
                f"| nodes={node_cnt:>2} | tris={tri_cnt:>4}"
            )
        print(
            f"[gen_glb_assets] VERIFY PASSED: {len(ASSET_MANIFEST)}/{len(ASSET_MANIFEST)} "
            f"glTF 2.0 binary models valid ({grand_tris:,} flat-shaded triangles total)."
        )

    return 0


if __name__ == "__main__":
    sys.exit(main())
