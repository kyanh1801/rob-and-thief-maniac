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
Vec4 = Tuple[float, float, float, float]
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
    "copper_metallic": {
        "baseColor": [0.86, 0.48, 0.24, 1.0],
        "metallic": 0.88,
        "roughness": 0.25,
    },
    "cash_green": {
        "baseColor": [0.24, 0.56, 0.28, 1.0],
        "metallic": 0.0,
        "roughness": 0.84,
    },
    "grass_vertex_white": {
        "baseColor": [1.00, 1.00, 1.00, 1.0],
        "metallic": 0.0,
        "roughness": 0.88,
    },
    "dog_coat_dark": {
        "baseColor": [0.09, 0.09, 0.12, 1.0],
        "metallic": 0.02,
        "roughness": 0.85,
    },
    "dog_rust_tan": {
        "baseColor": [0.68, 0.35, 0.14, 1.0],
        "metallic": 0.0,
        "roughness": 0.84,
    },
    "steak_crimson": {
        "baseColor": [0.66, 0.13, 0.12, 1.0],
        "metallic": 0.02,
        "roughness": 0.58,
    },
    "steak_sear": {
        "baseColor": [0.34, 0.15, 0.09, 1.0],
        "metallic": 0.0,
        "roughness": 0.74,
    },
    "phosphor_cyan_soft": {
        "baseColor": [0.09, 0.56, 0.68, 1.0],
        "metallic": 0.08,
        "roughness": 0.34,
        "emissive": [0.10, 0.54, 0.64],
        "emissiveStrength": 1.15,
    },
    "phosphor_green_soft": {
        "baseColor": [0.10, 0.62, 0.28, 1.0],
        "metallic": 0.08,
        "roughness": 0.34,
        "emissive": [0.10, 0.58, 0.24],
        "emissiveStrength": 1.12,
    },
    "phosphor_amber_soft": {
        "baseColor": [0.86, 0.52, 0.12, 1.0],
        "metallic": 0.08,
        "roughness": 0.34,
        "emissive": [0.74, 0.42, 0.08],
        "emissiveStrength": 1.10,
    },
    "aluminum_sleek": {
        "baseColor": [0.74, 0.78, 0.83, 1.0],
        "metallic": 0.88,
        "roughness": 0.24,
    },
    "emissive_police_blue": {
        "baseColor": [0.14, 0.46, 1.00, 1.0],
        "metallic": 0.12,
        "roughness": 0.18,
        "emissive": [0.12, 0.42, 1.00],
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
        self.tri_colors_by_mat: Dict[str, List[Tuple[Vec4, Vec4, Vec4]]] = {}

    def is_empty(self) -> bool:
        return not any(self.tris_by_mat.values())

    def add_tri(
        self,
        p0: Vec3,
        p1: Vec3,
        p2: Vec3,
        mat: str,
        xform: Optional[Mat4] = None,
        colors: Optional[Tuple[Vec4, Vec4, Vec4]] = None,
    ) -> None:
        if mat not in MATERIAL_PALETTE:
            raise KeyError(f"Unknown material '{mat}'")
        c_tri = colors
        if xform is not None:
            tp0 = mat4_apply(xform, p0)
            tp1 = mat4_apply(xform, p1)
            tp2 = mat4_apply(xform, p2)
            if mat4_det3(xform) < 0.0:
                tp1, tp2 = tp2, tp1
                if c_tri is not None:
                    c_tri = (c_tri[0], c_tri[2], c_tri[1])
        else:
            tp0, tp1, tp2 = p0, p1, p2

        n = v_norm(v_cross(v_sub(tp1, tp0), v_sub(tp2, tp0)))
        if n is None:
            return  # Skip zero-area degenerate triangles
        self.tris_by_mat.setdefault(mat, []).append((tp0, tp1, tp2))
        if c_tri is not None:
            self.tri_colors_by_mat.setdefault(mat, []).append(c_tri)

    def add_quad(
        self,
        p0: Vec3,
        p1: Vec3,
        p2: Vec3,
        p3: Vec3,
        mat: str,
        xform: Optional[Mat4] = None,
        colors: Optional[Tuple[Vec4, Vec4, Vec4, Vec4]] = None,
    ) -> None:
        """Emit 2 triangles for CCW outward quad (p0 -> p1 -> p2 -> p3)."""
        if colors is not None:
            self.add_tri(p0, p1, p2, mat, xform, (colors[0], colors[1], colors[2]))
            self.add_tri(p0, p2, p3, mat, xform, (colors[0], colors[2], colors[3]))
        else:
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

        def append_vec4_accessor(vecs4: List[Vec4], name: str) -> int:
            assert len(vecs4) > 0
            while len(bin_buffer) % 4 != 0:
                bin_buffer.append(0)
            byte_offset = len(bin_buffer)
            mins = [float("inf")] * 4
            maxs = [float("-inf")] * 4
            for cr, cg, cb, ca in vecs4:
                fc = (f32(cr), f32(cg), f32(cb), f32(ca))
                for k in range(4):
                    if fc[k] < mins[k]:
                        mins[k] = fc[k]
                    if fc[k] > maxs[k]:
                        maxs[k] = fc[k]
                bin_buffer.extend(struct.pack("<ffff", fc[0], fc[1], fc[2], fc[3]))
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
                    "count": len(vecs4),
                    "type": "VEC4",
                    "min": mins,
                    "max": maxs,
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
                    tri_cols = mb.tri_colors_by_mat.get(mat_name)
                    has_cols = tri_cols is not None and len(tri_cols) == len(tris)
                    positions: List[Vec3] = []
                    normals: List[Vec3] = []
                    colors4: List[Vec4] = []
                    for t_idx, (p0, p1, p2) in enumerate(tris):
                        q0 = (f32(p0[0]), f32(p0[1]), f32(p0[2]))
                        q1 = (f32(p1[0]), f32(p1[1]), f32(p1[2]))
                        q2 = (f32(p2[0]), f32(p2[1]), f32(p2[2]))
                        n = v_norm(v_cross(v_sub(q1, q0), v_sub(q2, q0)))
                        if n is None:
                            continue
                        positions.extend((q0, q1, q2))
                        normals.extend((n, n, n))
                        if has_cols and tri_cols is not None:
                            colors4.extend(tri_cols[t_idx])
                    if not positions:
                        continue
                    pos_acc = append_vec3_accessor(positions, f"{mb.name}_{mat_name}_POS")
                    nrm_acc = append_vec3_accessor(normals, f"{mb.name}_{mat_name}_NRM")
                    attrs_dict: Dict[str, int] = {"POSITION": pos_acc, "NORMAL": nrm_acc}
                    if colors4 and len(colors4) == len(positions):
                        attrs_dict["COLOR_0"] = append_vec4_accessor(colors4, f"{mb.name}_{mat_name}_COL")
                    mat_idx = get_material_index(mat_name)
                    primitives.append(
                        {
                            "attributes": attrs_dict,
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
# 4. Sculpted Character & Gloved First-Person Hand Generators (6 Models)
# =============================================================================

def _add_sculpted_torso(
    mb: MeshBuilder,
    mat: str,
    width_scale: float = 1.0,
    depth_scale: float = 1.0,
    stripe_mats: Optional[Sequence[str]] = None,
) -> None:
    """
    10-sided sculpted stylized torso (pelvis -> waist taper -> chest swell -> rounded shoulders)
    from y=-0.24 up to y=+0.32 so characters look like crafted 3D figures, never flat boxes.
    """
    # (y, half_width_x, half_depth_z)
    profile = [
        (-0.24, 0.165 * width_scale, 0.105 * depth_scale),
        (-0.12, 0.158 * width_scale, 0.102 * depth_scale),
        (0.04, 0.195 * width_scale, 0.122 * depth_scale),
        (0.20, 0.225 * width_scale, 0.132 * depth_scale),
        (0.29, 0.195 * width_scale, 0.112 * depth_scale),
        (0.33, 0.130 * width_scale, 0.088 * depth_scale),
    ]
    segs = 10
    rings: List[List[Vec3]] = []
    for y, rx, rz in profile:
        ring: List[Vec3] = []
        for i in range(segs):
            ang = (2.0 * math.pi * i) / segs
            ca, sa = math.cos(ang), math.sin(ang)
            # Subtle super-ellipse shaping for heroic low-poly chest/back planes
            sx = math.copysign(abs(ca) ** 0.85, ca)
            sz = math.copysign(abs(sa) ** 0.85, sa)
            ring.append((rx * sx, y, -rz * sz))
        rings.append(ring)

    if stripe_mats is not None and len(stripe_mats) >= len(rings) - 1:
        for k in range(len(rings) - 1):
            mb.add_loft(
                [rings[k], rings[k + 1]],
                stripe_mats[k],
                cap_bottom=(k == 0),
                cap_top=(k == len(rings) - 2),
            )
    else:
        mb.add_loft(rings, mat, cap_bottom=True, cap_top=True)


def _add_five_finger_hand(
    mb: MeshBuilder,
    skin_mat: str,
    side: int,
    palm_origin: Vec3 = (0.0, 0.0, 0.0),
    fp_pose: bool = False,
    glove_mat: Optional[str] = None,
) -> None:
    """
    Sculpted 5-fingered hand with optional fingerless tactical burglar glove palm,
    rounded 6-sided fingers, and low tucked opposable thumb (never blocky pale mittens!).
    """
    hand_local = MeshBuilder("hand_local")
    palm_m = glove_mat if glove_mat is not None else skin_mat

    # Sculpted 8-sided palm + knuckle guard band
    hand_local.add_cylinder(
        r_bot=0.038,
        r_top=0.034,
        height=0.072,
        mat=palm_m,
        segments=8,
        base_center=(0.0, -0.072, 0.0),
        scale_xz=(1.12, 0.54),
    )
    if glove_mat is not None:
        hand_local.add_cylinder(
            r_bot=0.040,
            r_top=0.039,
            height=0.018,
            mat="kevlar_olive",
            segments=8,
            base_center=(0.0, -0.068, -0.002),
            scale_xz=(1.14, 0.58),
        )

    # Four sculpted 6-sided fingers with natural progressive curl toward -Z
    finger_specs = [
        (-0.028, 0.032, 0.024, 0.0085, 18.0),  # Index
        (-0.009, 0.036, 0.026, 0.0090, 22.0),  # Middle
        (+0.010, 0.033, 0.024, 0.0085, 25.0),  # Ring
        (+0.028, 0.027, 0.020, 0.0075, 28.0),  # Pinky
    ]
    curl_boost = 1.35 if fp_pose else 1.0
    for fx, l1, l2, fr, curl_deg in finger_specs:
        px = fx * float(side)
        f1_xf = mat4_trs(pos=(px, -0.068, -0.003), rot_deg=(curl_deg * curl_boost, 0.0, 0.0))
        hand_local.add_cylinder(
            r_bot=fr * 0.88,
            r_top=fr,
            height=l1,
            mat=palm_m if glove_mat is not None else skin_mat,
            segments=6,
            base_center=(0.0, -l1, 0.0),
            xform=f1_xf,
        )
        f2_xf = mat4_mul(f1_xf, mat4_trs(pos=(0.0, -l1, 0.0), rot_deg=(24.0 * curl_boost, 0.0, 0.0)))
        hand_local.add_cylinder(
            r_bot=fr * 0.72,
            r_top=fr * 0.88,
            height=l2,
            mat=skin_mat,
            segments=6,
            base_center=(0.0, -l2, 0.0),
            xform=f2_xf,
        )

    # Compact tucked opposable thumb (angled forward/inward, never sticking straight up!)
    thumb_x = -0.039 * float(side)
    thumb_xf = mat4_trs(
        pos=(thumb_x, -0.034, -0.008),
        rot_deg=(36.0 if fp_pose else 24.0, 12.0 * float(side), -22.0 * float(side)),
    )
    hand_local.add_cylinder(
        r_bot=0.0095,
        r_top=0.011,
        height=0.032,
        mat=palm_m,
        segments=6,
        base_center=(0.0, -0.032, 0.0),
        xform=thumb_xf,
    )
    thumb_tip_xf = mat4_mul(thumb_xf, mat4_trs(pos=(0.0, -0.032, 0.0), rot_deg=(22.0, 0.0, 10.0 * float(side))))
    hand_local.add_cylinder(
        r_bot=0.0078,
        r_top=0.0095,
        height=0.024,
        mat=skin_mat,
        segments=6,
        base_center=(0.0, -0.024, 0.0),
        xform=thumb_tip_xf,
    )

    if fp_pose:
        # Sleek compact gloved viewmodel pose with grip pocket right at (0, 0, 0)
        pose = mat4_trs(
            pos=(palm_origin[0] - 0.008 * float(side), palm_origin[1] + 0.012, palm_origin[2] + 0.048),
            rot_deg=(74.0, -12.0 * float(side), -16.0 * float(side)),
            scale=(0.94, 0.94, 0.94),
        )
    else:
        pose = mat4_trs(pos=palm_origin, rot_deg=(10.0, 0.0, 0.0))

    mb.merge(hand_local, pose)


def _build_chunky_leg(
    pant_mat: str,
    boot_mat: str,
    knee_pad_mat: Optional[str] = None,
    stripe_mat: Optional[str] = None,
) -> MeshBuilder:
    """Sculpted 8-sided tapered leg + rounded chunky boot resting cleanly at world Y=0."""
    mb = MeshBuilder("Leg")
    # Rounded hip joint + 8-sided tapered thigh
    mb.add_uv_sphere(0.082, pant_mat, center=(0.0, -0.02, 0.0), segments=8, rings_count=5)
    if stripe_mat is not None:
        mb.add_cylinder(0.074, 0.084, 0.14, pant_mat, segments=8, base_center=(0.0, -0.14, 0.0))
        mb.add_cylinder(0.068, 0.074, 0.14, stripe_mat, segments=8, base_center=(0.0, -0.28, 0.0))
        mb.add_cylinder(0.064, 0.068, 0.12, pant_mat, segments=8, base_center=(0.0, -0.40, 0.0))
        mb.add_cylinder(0.060, 0.064, 0.13, stripe_mat, segments=8, base_center=(0.0, -0.53, 0.0))
    else:
        mb.add_cylinder(0.068, 0.084, 0.28, pant_mat, segments=8, base_center=(0.0, -0.28, 0.0), scale_xz=(0.96, 1.04))
        mb.add_cylinder(0.060, 0.069, 0.25, pant_mat, segments=8, base_center=(0.0, -0.53, 0.0), scale_xz=(0.96, 1.02))

    if knee_pad_mat is not None:
        mb.add_cylinder(
            0.058,
            0.058,
            0.095,
            knee_pad_mat,
            segments=8,
            base_center=(0.0, -0.34, -0.028),
            scale_xz=(1.05, 0.85),
        )

    # Sculpted rounded chunky boot (ankle collar + rounded toe dome + lugged sole at y=-0.72)
    mb.add_cylinder(0.068, 0.064, 0.09, boot_mat, segments=8, base_center=(0.0, -0.62, 0.0))
    mb.add_pill_capsule(
        radius=0.072,
        cyl_height=0.09,
        mat=boot_mat,
        segments=10,
        cap_rings=3,
        base_center=(0.0, 0.0, 0.0),
        scale_xz=(1.04, 0.72),
        xform=mat4_trs(pos=(0.0, -0.655, +0.055), rot_deg=(-90.0, 0.0, 0.0)),
    )
    mb.add_cylinder(
        0.082,
        0.080,
        0.042,
        "rubber_black",
        segments=10,
        base_center=(0.0, -0.72, -0.042),
        scale_xz=(0.98, 1.62),
    )
    return mb


def _build_character_arm(
    sleeve_mat: str,
    skin_mat: str,
    side: int,
    pauldron_mat: Optional[str] = None,
    glove_mat: Optional[str] = None,
) -> MeshBuilder:
    """Sculpted shoulder-pivoted 8-sided arm with rounded deltoid, cuff, and 5-fingered hand."""
    mb = MeshBuilder("LeftArm" if side < 0 else "RightArm")
    # Rounded deltoid shoulder cap + 8-sided tapered upper arm
    mb.add_uv_sphere(0.072, sleeve_mat, center=(0.0, -0.015, 0.0), segments=8, rings_count=5)
    mb.add_cylinder(0.056, 0.068, 0.22, sleeve_mat, segments=8, base_center=(0.0, -0.22, 0.0))
    if pauldron_mat is not None:
        mb.add_cylinder(
            0.082,
            0.068,
            0.13,
            pauldron_mat,
            segments=8,
            base_center=(0.016 * side, -0.11, 0.0),
            scale_xz=(1.02, 1.06),
        )
    # Elbow sphere + 8-sided tapered forearm + ribbed cuff
    mb.add_uv_sphere(0.054, sleeve_mat, center=(0.0, -0.22, 0.0), segments=8, rings_count=4)
    fore_xf = mat4_trs(pos=(0.0, -0.22, 0.0), rot_deg=(7.0, 0.0, 0.0))
    mb.add_cylinder(0.046, 0.055, 0.20, sleeve_mat, segments=8, base_center=(0.0, -0.20, 0.0), xform=fore_xf)
    mb.add_cylinder(0.049, 0.049, 0.028, "cloth_pants", segments=8, base_center=(0.0, -0.21, 0.0), xform=fore_xf)
    _add_five_finger_hand(
        mb,
        skin_mat=skin_mat,
        side=side,
        palm_origin=(0.0, -0.43, -0.024),
        fp_pose=False,
        glove_mat=glove_mat,
    )
    return mb


def gen_burglar_player(out_path: Path) -> int:
    """
    characters/burglar_player.glb
    Sculpted 10-sided burglar hoodie + utility belt + gloved hands + googly eyes + Armor_Lv1..3.
    """
    scene = GLTFSceneBuilder("BurglarPlayer")

    # 1. Sculpted 10-sided Torso (center at Y=0.96, spans Y=0.72..1.30)
    torso_mb = MeshBuilder("TorsoMesh")
    _add_sculpted_torso(torso_mb, "cloth_dark", width_scale=1.0, depth_scale=1.0)
    # Rolled hoodie collar + front kangaroo pouch + sculpted utility belt & pouches
    torso_mb.add_torus(0.125, 0.026, "cloth_pants", center=(0.0, 0.31, 0.01), major_segs=10, minor_segs=6)
    torso_mb.add_cylinder(0.115, 0.095, 0.14, "cloth_pants", segments=8, base_center=(0.0, -0.15, -0.055), scale_xz=(1.15, 0.68))
    torso_mb.add_cylinder(0.174, 0.174, 0.062, "rubber_black", segments=10, base_center=(0.0, -0.22, 0.0), scale_xz=(1.02, 0.68))
    torso_mb.add_box((0.075, 0.068, 0.028), "gold_shiny", center=(0.0, -0.19, -0.122))
    for sx in (-1, +1):
        torso_mb.add_box((0.055, 0.085, 0.048), "kevlar_olive", center=(0.155 * sx, -0.19, -0.065))
    torso_idx = scene.add_node("Torso", mesh=torso_mb, translation=(0.0, 0.96, 0.0))

    # Child Armor_Lv1: Sculpted Wrap-Around Kevlar Vest (15% DR)
    armor1 = MeshBuilder("ArmorLv1Mesh")
    armor1.add_cylinder(0.205, 0.228, 0.36, "kevlar_olive", segments=10, base_center=(0.0, -0.10, 0.0), scale_xz=(1.04, 0.66))
    for sx in (-1, +1):
        armor1.add_box((0.085, 0.12, 0.24), "rubber_black", center=(0.135 * sx, 0.26, 0.0))
    scene.add_node("Armor_Lv1", mesh=armor1, parent=torso_idx)

    # Child Armor_Lv2: Curved Ceramic Plate Carrier + Mag Pouches (30% DR)
    armor2 = MeshBuilder("ArmorLv2Mesh")
    armor2.add_cylinder(0.218, 0.242, 0.40, "ceramic_tan", segments=10, base_center=(0.0, -0.12, 0.0), scale_xz=(1.05, 0.68))
    armor2.add_cylinder(0.145, 0.135, 0.24, "gunmetal", segments=8, base_center=(0.0, 0.0, -0.095), scale_xz=(1.05, 0.62))
    armor2.add_cylinder(0.145, 0.135, 0.24, "gunmetal", segments=8, base_center=(0.0, 0.0, +0.095), scale_xz=(1.05, 0.62))
    for px in (-0.10, 0.0, +0.10):
        armor2.add_box((0.068, 0.105, 0.045), "kevlar_olive", center=(px, -0.05, -0.172))
    scene.add_node("Armor_Lv2", mesh=armor2, parent=torso_idx)

    # Child Armor_Lv3: Heavy Sculpted Juggernaut Ballistic Rig (45% DR)
    armor3 = MeshBuilder("ArmorLv3Mesh")
    armor3.add_cylinder(0.235, 0.260, 0.44, "gunmetal", segments=10, base_center=(0.0, -0.14, 0.0), scale_xz=(1.06, 0.70))
    armor3.add_cylinder(0.185, 0.205, 0.10, "gunmetal", segments=10, base_center=(0.0, 0.28, 0.0), scale_xz=(1.0, 0.85))
    armor3.add_cylinder(0.165, 0.150, 0.26, "steel_bright", segments=8, base_center=(0.0, 0.0, -0.108), scale_xz=(1.05, 0.62))
    armor3.add_box((0.13, 0.048, 0.032), "gold_shiny", center=(0.0, 0.16, -0.202))
    for sx in (-1, +1):
        armor3.add_cylinder(0.095, 0.075, 0.14, "gunmetal", segments=8, base_center=(0.30 * sx, 0.18, 0.0))
    scene.add_node("Armor_Lv3", mesh=armor3, parent=torso_idx)

    # 2. PillHead + Tintable Balaclava MaskMesh + Expressive Asymmetric Googly Eyes
    pill_mb = MeshBuilder("PillHeadMesh")
    pill_mb.add_cylinder(0.112, 0.132, 0.10, "skin_pill", segments=10, base_center=(0.0, -0.02, 0.0))
    pill_mb.add_pill_capsule(0.152, 0.15, "skin_pill", segments=12, cap_rings=4, base_center=(0.0, 0.03, 0.0), scale_xz=(0.96, 1.02))
    head_idx = scene.add_node("PillHead", mesh=pill_mb, translation=(0.0, 1.30, 0.0))

    mask_mb = MeshBuilder("MaskMesh")
    mask_mb.add_cylinder(0.144, 0.164, 0.15, "mask_tintable", segments=12, base_center=(0.0, 0.02, 0.0), scale_xz=(0.98, 1.04))
    mask_mb.add_cylinder(0.158, 0.158, 0.11, "mask_tintable", segments=10, base_center=(0.0, 0.16, 0.042), scale_xz=(0.95, 0.82))
    mask_mb.add_pill_capsule(0.164, 0.05, "mask_tintable", segments=12, cap_rings=4, base_center=(0.0, 0.22, 0.0), scale_xz=(0.98, 1.04))
    mask_mb.add_torus(0.156, 0.024, "mask_tintable", center=(0.0, 0.27, 0.0), major_segs=12, minor_segs=6)
    mask_mb.add_uv_sphere(0.038, "mask_tintable", center=(0.0, 0.56, 0.01), segments=8, rings_count=5)
    scene.add_node("MaskMesh", mesh=mask_mb, parent=head_idx)

    left_eye_mb = MeshBuilder("LeftGooglyEyeMesh")
    left_eye_mb.add_uv_sphere(0.058, "eye_white", center=(0.0, 0.0, 0.0), segments=10, rings_count=6)
    left_eye_mb.add_uv_sphere(0.027, "eye_pupil", center=(0.010, 0.008, -0.048), segments=8, rings_count=5, scale=(1.0, 1.0, 0.55))
    scene.add_node("LeftGooglyEye", mesh=left_eye_mb, parent=head_idx, translation=(-0.068, 0.225, -0.152))

    right_eye_mb = MeshBuilder("RightGooglyEyeMesh")
    right_eye_mb.add_uv_sphere(0.045, "eye_white", center=(0.0, 0.0, 0.0), segments=10, rings_count=6)
    right_eye_mb.add_uv_sphere(0.022, "eye_pupil", center=(0.009, -0.009, -0.037), segments=8, rings_count=5, scale=(1.0, 1.0, 0.55))
    scene.add_node("RightGooglyEye", mesh=right_eye_mb, parent=head_idx, translation=(+0.068, 0.205, -0.148))

    # 3. Sculpted Limbs with Fingerless Burglar Gloves & Rounded Boots
    scene.add_node("LeftArm", mesh=_build_character_arm("cloth_dark", "skin_pill", side=-1, glove_mat="rubber_black"), translation=(-0.29, 1.24, 0.0))
    scene.add_node("RightArm", mesh=_build_character_arm("cloth_dark", "skin_pill", side=+1, glove_mat="rubber_black"), translation=(+0.29, 1.24, 0.0))
    scene.add_node("LeftLeg", mesh=_build_chunky_leg("cloth_pants", "rubber_black"), translation=(-0.125, 0.72, 0.0))
    scene.add_node("RightLeg", mesh=_build_chunky_leg("cloth_pants", "rubber_black"), translation=(+0.125, 0.72, 0.0))

    return scene.save(out_path)


def gen_fp_hands(out_path: Path) -> int:
    """
    characters/fp_hands.glb
    Nodes: LeftHand (-0.16, -0.04, 0.0), RightHand (+0.16, -0.04, 0.0).
    Tapered 8-sided dark burglar jacket forearms, ribbed cuffs, fingerless tactical gloves,
    and compact natural curled fingers (zero pale blocky mittens!).
    """
    scene = GLTFSceneBuilder("FirstPersonHands")
    for side, node_name in ((-1, "LeftHand"), (+1, "RightHand")):
        mb = MeshBuilder(f"{node_name}Mesh")
        cuff_xf = mat4_trs(pos=(0.018 * side, -0.042, 0.155), rot_deg=(70.0, -10.0 * side, 0.0))
        mb.add_cylinder(
            r_bot=0.044,
            r_top=0.056,
            height=0.21,
            mat="cloth_dark",
            segments=8,
            base_center=(0.0, -0.105, 0.0),
            scale_xz=(1.04, 0.92),
            xform=cuff_xf,
        )
        mb.add_cylinder(
            r_bot=0.046,
            r_top=0.046,
            height=0.032,
            mat="cloth_pants",
            segments=8,
            base_center=(0.0, -0.112, 0.0),
            scale_xz=(1.06, 0.94),
            xform=cuff_xf,
        )
        _add_five_finger_hand(
            mb,
            skin_mat="skin_pill",
            side=side,
            palm_origin=(0.0, 0.0, 0.0),
            fp_pose=True,
            glove_mat="rubber_black",
        )
        scene.add_node(node_name, mesh=mb, translation=(0.16 * side, -0.04, 0.0))
    return scene.save(out_path)


def _gen_npc_variant(out_path: Path, variant: str) -> int:
    """
    Sculpted 10-sided NPC generator with unmistakable role silhouettes & uniforms.
    Nodes: Head, Torso, LeftArm, RightArm, LeftLeg, RightLeg.
    """
    scene = GLTFSceneBuilder(f"NPC_{variant.capitalize()}")
    head_mb = MeshBuilder("HeadMesh")
    torso_mb = MeshBuilder("TorsoMesh")

    head_mb.add_cylinder(0.11, 0.13, 0.09, "skin_pill", segments=10, base_center=(0.0, -0.02, 0.0))
    head_mb.add_pill_capsule(0.15, 0.13, "skin_pill", segments=12, cap_rings=4, base_center=(0.0, 0.03, 0.0))
    leg_stripe: Optional[str] = None
    glove_mat: Optional[str] = None

    if variant == "civilian":
        # Striped cozy pajama top + striped pajama pants + droopy striped nightcap + expressive eyes
        _add_sculpted_torso(
            torso_mb,
            "cloth_civ_teal",
            stripe_mats=["cloth_civ_teal", "cloth_civ_cream", "cloth_civ_teal", "cloth_civ_cream", "cloth_civ_teal"],
        )
        for by in (-0.06, 0.06, 0.18):
            torso_mb.add_uv_sphere(0.016, "wood_warm", center=(0.0, by, -0.128), segments=6, rings_count=4)
        # Striped curved nightcap + fluffy pom-pom
        head_mb.add_cylinder(0.158, 0.125, 0.08, "cloth_civ_cream", segments=10, base_center=(0.0, 0.31, 0.01))
        head_mb.add_cylinder(0.125, 0.075, 0.09, "cloth_civ_teal", segments=10, base_center=(0.0, 0.39, 0.02))
        head_mb.add_cylinder(0.075, 0.025, 0.09, "cloth_civ_cream", segments=8, base_center=(0.0, 0.48, 0.04))
        head_mb.add_uv_sphere(0.040, "paper_white", center=(0.0, 0.58, 0.05), segments=8, rings_count=5)
        for sx in (-1, +1):
            head_mb.add_uv_sphere(0.038, "eye_white", center=(0.060 * sx, 0.21, -0.145), segments=8, rings_count=5)
            head_mb.add_uv_sphere(0.018, "eye_pupil", center=(0.060 * sx, 0.21, -0.176), segments=6, rings_count=4)
        sleeve_mat, pant_mat, boot_mat, hand_mat, pad_mat, pauldron_mat = (
            "cloth_civ_teal",
            "cloth_civ_cream",
            "cloth_crimson",
            "skin_pill",
            None,
            None,
        )
        leg_stripe = "cloth_civ_teal"

    elif variant == "guard":
        # Tailored dark security blazer, white collar shirt, crimson tie, gold shield badge & glowing amber visor
        _add_sculpted_torso(torso_mb, "cloth_guard_suit", width_scale=1.04, depth_scale=1.02)
        torso_mb.add_tapered_box((0.08, 0.02), (0.15, 0.02), 0.18, "paper_white", base_center=(0.0, 0.12, -0.128))
        torso_mb.add_tapered_box((0.055, 0.025), (0.035, 0.025), 0.28, "cloth_crimson", base_center=(0.0, -0.02, -0.134))
        torso_mb.add_cylinder(0.036, 0.036, 0.018, "gold_shiny", segments=6,
                              xform=mat4_trs(pos=(-0.105, 0.17, -0.132), rot_deg=(90.0, 0.0, 0.0)))
        torso_mb.add_cylinder(0.178, 0.178, 0.06, "rubber_black", segments=10, base_center=(0.0, -0.22, 0.0), scale_xz=(1.02, 0.68))
        torso_mb.add_box((0.055, 0.095, 0.048), "rubber_black", center=(-0.175, -0.19, -0.03))
        # Rounded security cap + curved brim + wrap-around glowing amber visor
        head_mb.add_cylinder(0.162, 0.154, 0.10, "cloth_guard_suit", segments=10, base_center=(0.0, 0.30, 0.0))
        head_mb.add_cylinder(0.145, 0.145, 0.022, "rubber_black", segments=10, base_center=(0.0, 0.30, -0.075), scale_xz=(0.95, 0.85))
        head_mb.add_cylinder(0.158, 0.158, 0.068, "emissive_amber", segments=10, base_center=(0.0, 0.19, -0.028), scale_xz=(0.96, 0.96))
        head_mb.add_box((0.032, 0.08, 0.05), "gunmetal", center=(0.155, 0.20, 0.0))
        sleeve_mat, pant_mat, boot_mat, hand_mat, pad_mat, pauldron_mat = (
            "cloth_guard_suit",
            "cloth_guard_suit",
            "rubber_black",
            "skin_pill",
            None,
            None,
        )
        glove_mat = "rubber_black"

    elif variant == "police":
        # Sculpted Navy Officer uniform + shoulder epaulets + utility belt + peaked octagonal police cap!
        _add_sculpted_torso(torso_mb, "cloth_police_navy", width_scale=1.03, depth_scale=1.02)
        for sx in (-1, +1):
            torso_mb.add_box((0.095, 0.022, 0.065), "gold_shiny", center=(0.155 * sx, 0.295, 0.0))
        torso_mb.add_cylinder(0.038, 0.038, 0.018, "steel_bright", segments=6,
                              xform=mat4_trs(pos=(-0.105, 0.17, -0.132), rot_deg=(90.0, 0.0, 0.0)))
        torso_mb.add_cylinder(0.180, 0.180, 0.072, "rubber_black", segments=10, base_center=(0.0, -0.22, 0.0), scale_xz=(1.03, 0.70))
        torso_mb.add_box((0.068, 0.12, 0.078), "rubber_black", center=(+0.19, -0.22, 0.0))
        torso_mb.add_box((0.062, 0.09, 0.055), "rubber_black", center=(-0.18, -0.20, -0.04))
        # Iconic flared octagonal peaked police cap + patent visor + gold badge
        head_mb.add_cylinder(0.156, 0.158, 0.045, "rubber_black", segments=8, base_center=(0.0, 0.30, 0.0))
        head_mb.add_cylinder(0.158, 0.205, 0.095, "cloth_police_navy", segments=8, base_center=(0.0, 0.345, -0.01), scale_xz=(0.98, 1.06))
        head_mb.add_cylinder(0.152, 0.152, 0.022, "rubber_black", segments=8, base_center=(0.0, 0.305, -0.082), scale_xz=(0.92, 0.85))
        head_mb.add_cylinder(0.034, 0.034, 0.018, "gold_shiny", segments=6,
                             xform=mat4_trs(pos=(0.0, 0.385, -0.195), rot_deg=(90.0, 0.0, 0.0)))
        for sx in (-1, +1):
            head_mb.add_uv_sphere(0.036, "eye_white", center=(0.062 * sx, 0.21, -0.145), segments=8, rings_count=5)
            head_mb.add_uv_sphere(0.017, "eye_pupil", center=(0.062 * sx, 0.21, -0.176), segments=6, rings_count=4)
        sleeve_mat, pant_mat, boot_mat, hand_mat, pad_mat, pauldron_mat = (
            "cloth_police_navy",
            "cloth_pants",
            "rubber_black",
            "skin_pill",
            None,
            None,
        )

    elif variant == "swat":
        # Heavy 3-Star Armored SWAT Operator: sculpted tactical suit, curved chest rig, rounded helmet & blazing red visor!
        _add_sculpted_torso(torso_mb, "cloth_swat_olive", width_scale=1.14, depth_scale=1.12)
        torso_mb.add_cylinder(0.215, 0.235, 0.36, "gunmetal", segments=10, base_center=(0.0, -0.08, 0.0), scale_xz=(1.04, 0.68))
        torso_mb.add_cylinder(0.175, 0.195, 0.085, "gunmetal", segments=10, base_center=(0.0, 0.26, 0.0), scale_xz=(1.0, 0.82))
        for px in (-0.11, 0.0, +0.11):
            torso_mb.add_box((0.075, 0.125, 0.052), "rubber_black", center=(px, -0.02, -0.178))
        # Rounded tactical FAST/PASGT SWAT helmet + side rails + NVG shroud + blazing emissive red visor
        head_mb.add_pill_capsule(0.162, 0.14, "cloth_dark", segments=12, cap_rings=4, base_center=(0.0, 0.02, 0.0))
        head_mb.add_pill_capsule(0.186, 0.08, "gunmetal", segments=12, cap_rings=4, base_center=(0.0, 0.19, 0.012), scale_xz=(1.02, 1.05))
        head_mb.add_cylinder(0.168, 0.168, 0.082, "emissive_red", segments=10, base_center=(0.0, 0.185, -0.032), scale_xz=(0.98, 0.96))
        head_mb.add_box((0.078, 0.058, 0.065), "steel_bright", center=(0.0, 0.345, -0.172))
        for sx in (-1, +1):
            head_mb.add_box((0.028, 0.036, 0.14), "rubber_black", center=(0.182 * sx, 0.28, 0.0))
        sleeve_mat, pant_mat, boot_mat, hand_mat, pad_mat, pauldron_mat = (
            "cloth_swat_olive",
            "cloth_swat_olive",
            "rubber_black",
            "rubber_black",
            "gunmetal",
            "gunmetal",
        )
        glove_mat = "rubber_black"
    else:
        raise ValueError(f"Unknown NPC variant '{variant}'")

    scene.add_node("Torso", mesh=torso_mb, translation=(0.0, 0.96, 0.0))
    scene.add_node("Head", mesh=head_mb, translation=(0.0, 1.30, 0.0))
    arm_x = 0.32 if variant == "swat" else 0.295
    scene.add_node(
        "LeftArm",
        mesh=_build_character_arm(sleeve_mat, hand_mat, side=-1, pauldron_mat=pauldron_mat, glove_mat=glove_mat),
        translation=(-arm_x, 1.24, 0.0),
    )
    scene.add_node(
        "RightArm",
        mesh=_build_character_arm(sleeve_mat, hand_mat, side=+1, pauldron_mat=pauldron_mat, glove_mat=glove_mat),
        translation=(+arm_x, 1.24, 0.0),
    )
    scene.add_node(
        "LeftLeg",
        mesh=_build_chunky_leg(pant_mat, boot_mat, knee_pad_mat=pad_mat, stripe_mat=leg_stripe),
        translation=(-0.125, 0.72, 0.0),
    )
    scene.add_node(
        "RightLeg",
        mesh=_build_chunky_leg(pant_mat, boot_mat, knee_pad_mat=pad_mat, stripe_mat=leg_stripe),
        translation=(+0.125, 0.72, 0.0),
    )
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
        base.add_box((0.040, 0.006, 0.022), "phosphor_green_soft", center=(kx, -0.042, 0.01))
    d_idx = scene.add_node("DeckBase", mesh=base)

    lid_xf = mat4_trs(pos=(0.0, -0.049, -0.10), rot_deg=(-22.0, 0.0, 0.0))
    scr = MeshBuilder("DeckScreenMesh")
    scr.add_box((0.30, 0.18, 0.020), "gunmetal", center=(0.0, 0.09, 0.0), xform=lid_xf)
    scr.add_box((0.27, 0.15, 0.005), "glass_dark", center=(0.0, 0.091, 0.010), xform=lid_xf)
    # Controlled non-blooming cyan phosphor screen (~38% lower emission + dark terminal code bands)
    scr.add_box((0.252, 0.134, 0.005), "phosphor_cyan_soft", center=(0.0, 0.092, 0.0115), xform=lid_xf)
    for row_y, row_w in ((0.122, 0.19), (0.094, 0.22), (0.066, 0.16)):
        scr.add_box((row_w, 0.011, 0.003), "glass_dark", center=(-0.01, row_y, 0.0135), xform=lid_xf)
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
# 6B. Wave 3 NPC Handheld Gear (4 Weapons) & Indie-Craft World/Hideout Props (10 Props)
# =============================================================================

def gen_weapon_npc_baton(out_path: Path) -> int:
    """Guard / Police side-handle nightstick: grip at (0,0,0), shaft forward along -Z."""
    scene = GLTFSceneBuilder("NPCWeaponBaton")
    mb = MeshBuilder("BatonMesh")
    axis_xf = mat4_trs(pos=(0.0, 0.0, +0.10), rot_deg=(-90.0, 0.0, 0.0))
    mb.add_cylinder(0.024, 0.024, 0.018, "gold_shiny", segments=8, base_center=(0.0, -0.018, 0.0), xform=axis_xf)
    mb.add_cylinder(0.020, 0.020, 0.16, "rubber_black", segments=8, base_center=(0.0, 0.0, 0.0), xform=axis_xf)
    mb.add_cylinder(0.032, 0.032, 0.016, "gunmetal", segments=8, base_center=(0.0, 0.16, 0.0), xform=axis_xf)
    mb.add_cylinder(0.019, 0.017, 0.36, "gunmetal", segments=8, base_center=(0.0, 0.176, 0.0), xform=axis_xf)
    mb.add_uv_sphere(0.020, "steel_bright", center=(0.0, 0.0, -0.44), segments=8, rings_count=5)
    # Side tonfa grip
    side_xf = mat4_trs(pos=(0.0, 0.0, -0.04), rot_deg=(0.0, 0.0, -90.0))
    mb.add_cylinder(0.016, 0.016, 0.11, "rubber_black", segments=8, base_center=(0.0, 0.0, 0.0), xform=side_xf)
    scene.add_node("BatonMesh", mesh=mb)
    return scene.save(out_path)


def gen_weapon_npc_taser(out_path: Path) -> int:
    """Police high-visibility yellow/black Taser with glowing cyan electric prongs aiming -Z."""
    scene = GLTFSceneBuilder("NPCWeaponTaser")
    body = MeshBuilder("TaserBodyMesh")
    grip_xf = mat4_trs(pos=(0.0, 0.0, 0.0), rot_deg=(-18.0, 0.0, 0.0))
    body.add_box((0.036, 0.11, 0.048), "rubber_black", center=(0.0, 0.0, 0.0), xform=grip_xf)
    body.add_box((0.044, 0.056, 0.21), "ziptie_yellow", center=(0.0, 0.072, -0.075))
    body.add_box((0.046, 0.018, 0.15), "rubber_black", center=(0.0, 0.052, -0.075))
    body.add_box((0.048, 0.060, 0.048), "rubber_black", center=(0.0, 0.072, -0.195))
    t_idx = scene.add_node("TaserBody", mesh=body)

    prongs = MeshBuilder("TaserProngsMesh")
    for sx in (-1, +1):
        p_xf = mat4_trs(pos=(0.014 * sx, 0.074, -0.220), rot_deg=(-90.0, 0.0, 0.0))
        prongs.add_cylinder(0.006, 0.004, 0.035, "emissive_cyan", segments=6, base_center=(0.0, 0.0, 0.0), xform=p_xf)
    prongs.add_box((0.028, 0.008, 0.008), "emissive_cyan", center=(0.0, 0.074, -0.248))
    scene.add_node("TaserProngs", mesh=prongs, parent=t_idx)
    return scene.save(out_path)


def gen_weapon_npc_flashlight(out_path: Path) -> int:
    """Guard / Police patrol flashlight: grip at (0,0,0), glowing lens forward along -Z."""
    scene = GLTFSceneBuilder("NPCWeaponFlashlight")
    body = MeshBuilder("FlashlightBodyMesh")
    axis_xf = mat4_trs(pos=(0.0, 0.0, +0.11), rot_deg=(-90.0, 0.0, 0.0))
    body.add_cylinder(0.022, 0.022, 0.24, "rubber_black", segments=10, base_center=(0.0, 0.0, 0.0), xform=axis_xf)
    body.add_cylinder(0.024, 0.024, 0.025, "gold_shiny", segments=10, base_center=(0.0, 0.18, 0.0), xform=axis_xf)
    body.add_cylinder(0.024, 0.044, 0.075, "gunmetal", segments=10, base_center=(0.0, 0.24, 0.0), xform=axis_xf)
    f_idx = scene.add_node("FlashlightBody", mesh=body)

    lens = MeshBuilder("FlashlightLensMesh")
    lens.add_cylinder(0.038, 0.038, 0.010, "emissive_headlight", segments=10, base_center=(0.0, 0.312, 0.0), xform=axis_xf)
    scene.add_node("FlashlightLens", mesh=lens, parent=f_idx)
    return scene.save(out_path)


def gen_weapon_npc_swat_rifle(out_path: Path) -> int:
    """SWAT tactical carbine with holographic sight & red PEQ laser module aiming -Z."""
    scene = GLTFSceneBuilder("NPCWeaponSwatRifle")
    body = MeshBuilder("SwatRifleBodyMesh")
    grip_xf = mat4_trs(pos=(0.0, 0.0, 0.0), rot_deg=(-16.0, 0.0, 0.0))
    body.add_box((0.034, 0.11, 0.045), "rubber_black", center=(0.0, 0.0, 0.0), xform=grip_xf)
    # Collapsible tactical buttstock (+Z)
    body.add_cylinder(0.018, 0.018, 0.20, "gunmetal", segments=8,
                      xform=mat4_trs(pos=(0.0, 0.088, +0.05), rot_deg=(90.0, 0.0, 0.0)))
    body.add_box((0.042, 0.115, 0.045), "rubber_black", center=(0.0, 0.068, +0.24))
    # Upper/lower receiver + curved magazine + quad-rail shroud + barrel (-Z)
    body.add_box((0.046, 0.074, 0.23), "gunmetal", center=(0.0, 0.086, -0.065))
    mag_xf = mat4_trs(pos=(0.0, -0.005, -0.135), rot_deg=(14.0, 0.0, 0.0))
    body.add_box((0.030, 0.13, 0.058), "cast_iron", center=(0.0, 0.0, 0.0), xform=mag_xf)
    body.add_box((0.048, 0.058, 0.21), "rubber_black", center=(0.0, 0.088, -0.285))
    brl_xf = mat4_trs(pos=(0.0, 0.088, -0.39), rot_deg=(-90.0, 0.0, 0.0))
    body.add_cylinder(0.013, 0.013, 0.14, "steel_bright", segments=8, base_center=(0.0, 0.0, 0.0), xform=brl_xf)
    body.add_cylinder(0.020, 0.020, 0.08, "cast_iron", segments=8, base_center=(0.0, 0.13, 0.0), xform=brl_xf)
    r_idx = scene.add_node("SwatRifleBody", mesh=body)

    optic = MeshBuilder("SwatOpticMesh")
    optic.add_box((0.040, 0.042, 0.068), "gunmetal", center=(0.0, 0.142, -0.065))
    optic.add_box((0.028, 0.026, 0.006), "emissive_red", center=(0.0, 0.145, -0.098))
    # Side-mounted PEQ red laser pointer box
    optic.add_box((0.032, 0.026, 0.075), "kevlar_olive", center=(+0.032, 0.098, -0.32))
    optic.add_uv_sphere(0.009, "emissive_red", center=(+0.032, 0.098, -0.360), segments=6, rings_count=4)
    scene.add_node("SwatOptic", mesh=optic, parent=r_idx)
    return scene.save(out_path)


def gen_prop_pine_tree(out_path: Path) -> int:
    """Muck-style stacked faceted conifer tree (~4.45m tall, base at Y=0)."""
    scene = GLTFSceneBuilder("PineTree")
    trunk = MeshBuilder("TreeTrunkMesh")
    trunk.add_cylinder(0.26, 0.18, 0.35, "wood_walnut", segments=8, base_center=(0.0, 0.0, 0.0))
    trunk.add_cylinder(0.18, 0.11, 1.35, "wood_walnut", segments=8, base_center=(0.0, 0.35, 0.0))
    t_idx = scene.add_node("TreeTrunk", mesh=trunk)

    canopy = MeshBuilder("PineCanopyMesh")
    tiers = [
        (0.95, 1.38, 0.22, 1.25, "foliage_dark", 0.0),
        (1.75, 1.15, 0.18, 1.15, "foliage_mid", 16.0),
        (2.50, 0.90, 0.12, 1.08, "foliage_mid", 32.0),
        (3.22, 0.64, 0.02, 1.18, "foliage_bright", 48.0),
    ]
    for y0, r_bot, r_top, h, mat, yaw in tiers:
        canopy.add_cylinder(
            r_bot,
            r_top,
            h,
            mat,
            segments=7,
            base_center=(0.0, 0.0, 0.0),
            xform=mat4_trs(pos=(0.0, y0, 0.0), rot_deg=(0.0, yaw, 0.0)),
        )
    scene.add_node("PineCanopy", mesh=canopy, parent=t_idx)
    return scene.save(out_path)


def gen_prop_oak_tree(out_path: Path) -> int:
    """Muck / How-to-Fish broad faceted deciduous yard tree (~4.15m tall, base at Y=0)."""
    scene = GLTFSceneBuilder("OakTree")
    trunk = MeshBuilder("TreeTrunkMesh")
    trunk.add_cylinder(0.30, 0.21, 0.45, "wood_walnut", segments=8, base_center=(0.0, 0.0, 0.0))
    trunk.add_cylinder(0.21, 0.16, 1.35, "wood_walnut", segments=8, base_center=(0.0, 0.45, 0.0))
    for bx, bz, rx, rz in ((-0.04, 0.0, 12.0, 26.0), (+0.04, -0.03, -18.0, -24.0), (0.0, +0.04, 24.0, -8.0)):
        b_xf = mat4_trs(pos=(bx, 1.60, bz), rot_deg=(rx, 0.0, rz))
        trunk.add_cylinder(0.11, 0.06, 0.85, "wood_walnut", segments=6, base_center=(0.0, 0.0, 0.0), xform=b_xf)
    t_idx = scene.add_node("TreeTrunk", mesh=trunk)

    canopy = MeshBuilder("OakCanopyMesh")
    crowns = [
        ((0.0, 2.85, 0.0), 1.05, (1.15, 0.95, 1.12), "foliage_mid"),
        ((-0.72, 2.48, -0.25), 0.76, (1.05, 0.88, 1.00), "foliage_dark"),
        ((+0.74, 2.55, -0.20), 0.74, (1.02, 0.90, 1.04), "foliage_bright"),
        ((-0.45, 2.52, +0.58), 0.72, (1.06, 0.86, 0.98), "foliage_mid"),
        ((+0.48, 2.45, +0.52), 0.70, (1.00, 0.86, 1.02), "foliage_dark"),
        ((0.05, 3.55, -0.08), 0.66, (1.10, 0.85, 1.05), "foliage_bright"),
    ]
    for cpos, crad, cscale, cmat in crowns:
        canopy.add_uv_sphere(crad, cmat, center=cpos, segments=7, rings_count=4, scale=cscale)
    scene.add_node("OakCanopy", mesh=canopy, parent=t_idx)
    return scene.save(out_path)


def gen_prop_street_mailbox(out_path: Path) -> int:
    """Suburban curbside mailbox (~1.18m tall, base at Y=0)."""
    scene = GLTFSceneBuilder("StreetMailbox")
    post = MeshBuilder("MailboxPostMesh")
    post.add_box((0.10, 0.92, 0.10), "wood_warm", center=(0.0, 0.46, 0.0))
    post.add_box((0.12, 0.06, 0.44), "wood_walnut", center=(0.0, 0.90, -0.02))
    p_idx = scene.add_node("MailboxPost", mesh=post)

    vault = MeshBuilder("MailboxVaultMesh")
    vault.add_box((0.24, 0.13, 0.50), "van_navy", center=(0.0, 0.995, -0.02))
    arch_xf = mat4_trs(pos=(0.0, 1.06, +0.23), rot_deg=(-90.0, 0.0, 0.0))
    vault.add_cylinder(0.12, 0.12, 0.50, "van_navy", segments=10, base_center=(0.0, 0.0, 0.0), xform=arch_xf)
    vault.add_box((0.18, 0.03, 0.02), "steel_bright", center=(0.0, 1.03, -0.275))
    v_idx = scene.add_node("MailboxVault", mesh=vault, parent=p_idx)

    flag = MeshBuilder("SignalFlagMesh")
    flag.add_box((0.015, 0.18, 0.022), "cloth_crimson", center=(+0.132, 1.07, -0.12))
    flag.add_box((0.016, 0.055, 0.075), "cloth_crimson", center=(+0.132, 1.145, -0.095))
    scene.add_node("SignalFlag", mesh=flag, parent=v_idx)
    return scene.save(out_path)


def gen_prop_trash_bin(out_path: Path) -> int:
    """Ribbed cylindrical street/alley trash bin (~0.96m tall, base at Y=0)."""
    scene = GLTFSceneBuilder("TrashBin")
    body = MeshBuilder("BinBodyMesh")
    body.add_cylinder(0.25, 0.29, 0.84, "safe_steel", segments=10, base_center=(0.0, 0.0, 0.0))
    for ry in (0.22, 0.46, 0.70):
        body.add_torus(0.275, 0.014, "gunmetal", center=(0.0, ry, 0.0), major_segs=10, minor_segs=5)
    for sx in (-1, +1):
        body.add_box((0.04, 0.12, 0.08), "gunmetal", center=(0.295 * sx, 0.68, 0.0))
    b_idx = scene.add_node("BinBody", mesh=body)

    lid = MeshBuilder("BinLidMesh")
    lid_xf = mat4_trs(pos=(0.0, 0.85, 0.0), rot_deg=(3.0, 0.0, -4.0))
    lid.add_cylinder(0.31, 0.27, 0.055, "gunmetal", segments=10, base_center=(0.0, 0.0, 0.0), xform=lid_xf)
    lid.add_cylinder(0.27, 0.08, 0.045, "safe_steel", segments=10, base_center=(0.0, 0.055, 0.0), xform=lid_xf)
    lid.add_box((0.14, 0.035, 0.035), "rubber_black", center=(0.0, 0.112, 0.0), xform=lid_xf)
    scene.add_node("BinLid", mesh=lid, parent=b_idx)
    return scene.save(out_path)


def gen_prop_sofa_couch(out_path: Path) -> int:
    """Plush 3-seater living-room sofa (2.06m W x 0.86m H x 0.90m D, base at Y=0, facing -Z)."""
    scene = GLTFSceneBuilder("SofaCouch")
    base = MeshBuilder("SofaBaseMesh")
    for lx in (-0.92, +0.92):
        for lz in (-0.36, +0.36):
            base.add_cylinder(0.028, 0.038, 0.10, "wood_walnut", segments=8, base_center=(lx, 0.0, lz))
    base.add_box((2.00, 0.22, 0.84), "cloth_crimson", center=(0.0, 0.21, 0.0))
    # Rolled armrests (-X and +X)
    for sx in (-1, +1):
        base.add_box((0.18, 0.42, 0.84), "cloth_crimson", center=(0.93 * sx, 0.42, 0.0))
        arm_xf = mat4_trs(pos=(0.93 * sx, 0.62, +0.42), rot_deg=(-90.0, 0.0, 0.0))
        base.add_cylinder(0.10, 0.10, 0.84, "cloth_crimson", segments=8, base_center=(0.0, 0.0, 0.0), xform=arm_xf)
    b_idx = scene.add_node("SofaBase", mesh=base)

    cush = MeshBuilder("SofaCushionsMesh")
    for cx in (-0.56, 0.0, +0.56):
        cush.add_tapered_box((0.54, 0.66), (0.51, 0.62), 0.14, "cloth_crimson", base_center=(cx, 0.32, -0.05))
    # Two cream accent throw pillows
    for sx in (-1, +1):
        pil_xf = mat4_trs(pos=(0.72 * sx, 0.54, +0.06), rot_deg=(-15.0, -18.0 * sx, 16.0 * sx))
        cush.add_tapered_box((0.28, 0.12), (0.24, 0.09), 0.26, "cloth_civ_cream", base_center=(0.0, -0.13, 0.0), xform=pil_xf)
    scene.add_node("SofaCushions", mesh=cush, parent=b_idx)

    back = MeshBuilder("SofaBackrestMesh")
    back_xf = mat4_trs(pos=(0.0, 0.32, +0.30), rot_deg=(-10.0, 0.0, 0.0))
    back.add_tapered_box((1.82, 0.20), (1.78, 0.15), 0.54, "cloth_crimson", base_center=(0.0, 0.0, 0.0), xform=back_xf)
    scene.add_node("SofaBackrest", mesh=back, parent=b_idx)
    return scene.save(out_path)


def gen_prop_kitchen_fridge(out_path: Path) -> int:
    """Suburban two-door refrigerator (0.84m W x 1.86m H x 0.78m D, base at Y=0, facing -Z)."""
    scene = GLTFSceneBuilder("KitchenFridge")
    body = MeshBuilder("FridgeBodyMesh")
    body.add_box((0.82, 0.05, 0.74), "rubber_black", center=(0.0, 0.025, 0.0))
    body.add_box((0.84, 1.80, 0.72), "appliance_white", center=(0.0, 0.95, +0.02))
    f_idx = scene.add_node("FridgeBody", mesh=body)

    f_door = MeshBuilder("FreezerDoorMesh")
    f_door.add_tapered_box((0.82, 0.06), (0.80, 0.05), 0.52, "appliance_white", base_center=(0.0, 1.32, -0.36))
    f_door.add_cylinder(0.015, 0.015, 0.38, "steel_bright", segments=8, base_center=(-0.33, 1.38, -0.415))
    scene.add_node("FreezerDoor", mesh=f_door, parent=f_idx)

    m_door = MeshBuilder("MainDoorMesh")
    m_door.add_tapered_box((0.82, 0.06), (0.80, 0.05), 1.22, "appliance_white", base_center=(0.0, 0.06, -0.36))
    m_door.add_cylinder(0.015, 0.015, 0.68, "steel_bright", segments=8, base_center=(-0.33, 0.48, -0.415))
    # Ice & water dispenser recess with cool cyan status bar
    m_door.add_box((0.20, 0.26, 0.025), "gunmetal", center=(+0.18, 0.96, -0.385))
    m_door.add_box((0.14, 0.025, 0.010), "emissive_cyan", center=(+0.18, 1.055, -0.398))
    scene.add_node("MainDoor", mesh=m_door, parent=f_idx)
    return scene.save(out_path)


def gen_prop_floor_lamp(out_path: Path) -> int:
    """Warm interior standing floor lamp (~1.72m tall, base at Y=0)."""
    scene = GLTFSceneBuilder("FloorLamp")
    base = MeshBuilder("LampBaseMesh")
    base.add_cylinder(0.22, 0.18, 0.045, "gold_shiny", segments=12, base_center=(0.0, 0.0, 0.0))
    b_idx = scene.add_node("LampBase", mesh=base)

    pole = MeshBuilder("LampPoleMesh")
    pole.add_cylinder(0.024, 0.018, 1.42, "wood_walnut", segments=8, base_center=(0.0, 0.045, 0.0))
    pole.add_cylinder(0.030, 0.030, 0.04, "gold_shiny", segments=8, base_center=(0.0, 0.85, 0.0))
    p_idx = scene.add_node("LampPole", mesh=pole, parent=b_idx)

    shade = MeshBuilder("LampShadeMesh")
    shade.add_cylinder(0.26, 0.15, 0.34, "cloth_civ_cream", segments=12, base_center=(0.0, 1.36, 0.0))
    shade.add_uv_sphere(0.068, "emissive_headlight", center=(0.0, 1.46, 0.0), segments=8, rings_count=5)
    scene.add_node("LampShade", mesh=shade, parent=p_idx)
    return scene.save(out_path)


def gen_prop_shop_computer_desk(out_path: Path) -> int:
    """Diegetic Hideout Shop Terminal: industrial desk + glowing CRT monitor + keyboard + mouse + PC tower."""
    scene = GLTFSceneBuilder("ShopComputerDesk")
    desk = MeshBuilder("StationDeskMesh")
    for lx in (-0.72, +0.72):
        for lz in (-0.34, +0.34):
            desk.add_box((0.06, 0.74, 0.06), "gunmetal", center=(lx, 0.37, lz))
    desk.add_box((1.44, 0.05, 0.05), "gunmetal", center=(0.0, 0.18, +0.32))
    desk.add_box((1.58, 0.055, 0.82), "wood_warm", center=(0.0, 0.755, 0.0))
    desk.add_box((1.60, 0.025, 0.84), "steel_bright", center=(0.0, 0.735, 0.0))
    d_idx = scene.add_node("StationDesk", mesh=desk)

    mon = MeshBuilder("CRTMonitorMesh")
    mon.add_cylinder(0.14, 0.11, 0.06, "gunmetal", segments=10, base_center=(-0.10, 0.78, +0.10))
    mon_xf = mat4_trs(pos=(-0.10, 1.04, +0.08), rot_deg=(6.0, 0.0, 0.0))
    mon.add_tapered_box((0.56, 0.18), (0.52, 0.36), 0.42, "appliance_white",
                        base_center=(0.0, -0.21, 0.0),
                        xform=mat4_mul(mon_xf, mat4_rot_x(math.radians(-90.0))))
    mon.add_box((0.58, 0.44, 0.08), "gunmetal", center=(0.0, 0.0, -0.14), xform=mon_xf)
    mon.add_box((0.48, 0.34, 0.015), "emissive_amber", center=(0.0, 0.01, -0.182), xform=mon_xf)
    mon.add_box((0.024, 0.014, 0.012), "emissive_green", center=(+0.22, -0.18, -0.182), xform=mon_xf)
    scene.add_node("CRTMonitor", mesh=mon, parent=d_idx)

    kb = MeshBuilder("KeyboardMouseMesh")
    kb_xf = mat4_trs(pos=(-0.10, 0.795, -0.20), rot_deg=(7.0, 0.0, 0.0))
    kb.add_box((0.46, 0.026, 0.16), "gunmetal", center=(0.0, 0.0, 0.0), xform=kb_xf)
    kb.add_box((0.42, 0.010, 0.11), "appliance_white", center=(0.0, 0.015, 0.0), xform=kb_xf)
    # Mousepad + ergonomic mouse
    kb.add_box((0.22, 0.006, 0.20), "cloth_dark", center=(+0.32, 0.785, -0.18))
    kb.add_pill_capsule(0.032, 0.045, "appliance_white", segments=8, cap_rings=3,
                        xform=mat4_trs(pos=(+0.32, 0.795, -0.15), rot_deg=(-90.0, 0.0, 0.0)))
    scene.add_node("KeyboardMouse", mesh=kb, parent=d_idx)

    pc = MeshBuilder("PCChassisMesh")
    pc.add_box((0.24, 0.48, 0.46), "gunmetal", center=(+0.56, 1.02, +0.06))
    pc.add_box((0.18, 0.04, 0.02), "steel_bright", center=(+0.56, 1.18, -0.172))
    pc.add_box((0.022, 0.022, 0.012), "emissive_green", center=(+0.62, 1.10, -0.174))
    scene.add_node("PCChassis", mesh=pc, parent=d_idx)
    return scene.save(out_path)


def gen_prop_skill_locker_rack(out_path: Path) -> int:
    """Diegetic Hideout 8-Skill Upgrade Rack: steel locker frame + pegboard + training gear."""
    scene = GLTFSceneBuilder("SkillLockerRack")
    frame = MeshBuilder("RackFrameMesh")
    for lx in (-0.78, +0.78):
        frame.add_box((0.07, 1.94, 0.07), "gunmetal", center=(lx, 0.97, +0.18))
        frame.add_box((0.07, 0.62, 0.56), "gunmetal", center=(lx, 0.31, 0.0))
    frame.add_box((1.64, 0.52, 0.52), "safe_steel", center=(0.0, 0.28, 0.0))  # Lower gear locker chest
    frame.add_box((1.66, 0.05, 0.56), "wood_walnut", center=(0.0, 0.56, 0.0))  # Bench top
    frame.add_box((1.64, 0.09, 0.12), "gunmetal", center=(0.0, 1.90, +0.15))
    frame.add_box((1.42, 0.038, 0.02), "emissive_cyan", center=(0.0, 1.90, +0.085))
    r_idx = scene.add_node("RackFrame", mesh=frame)

    peg = MeshBuilder("PegboardMesh")
    peg.add_box((1.50, 1.22, 0.04), "cloth_dark", center=(0.0, 1.24, +0.18))
    # Hung training badges, crowbar, tactical vest plate & hacker module on pegboard!
    peg.add_cylinder(0.016, 0.016, 0.52, "crowbar_red", segments=6,
                     xform=mat4_trs(pos=(-0.52, 1.48, +0.13), rot_deg=(0.0, 0.0, -90.0)))
    peg.add_cylinder(0.14, 0.14, 0.04, "kevlar_olive", segments=8,
                     xform=mat4_trs(pos=(0.0, 1.32, +0.13), rot_deg=(-90.0, 0.0, 0.0)))
    peg.add_box((0.24, 0.16, 0.03), "emissive_green", center=(+0.46, 1.36, +0.14))
    scene.add_node("Pegboard", mesh=peg, parent=r_idx)

    shelf = MeshBuilder("GearShelfMesh")
    # Heavy training dumbbell resting on bench for Heavy Lift visual storytelling
    db_xf = mat4_trs(pos=(-0.38, 0.67, -0.04), rot_deg=(0.0, 14.0, -90.0))
    shelf.add_cylinder(0.020, 0.020, 0.34, "steel_bright", segments=8, base_center=(0.0, 0.0, 0.0), xform=db_xf)
    for dy in (0.02, 0.30):
        shelf.add_cylinder(0.085, 0.085, 0.045, "cast_iron", segments=10, base_center=(0.0, dy, 0.0), xform=db_xf)
    shelf.add_box((0.32, 0.18, 0.22), "ziptie_yellow", center=(+0.38, 0.67, -0.02))
    scene.add_node("GearShelf", mesh=shelf, parent=r_idx)
    return scene.save(out_path)


def gen_prop_heist_plan_board(out_path: Path) -> int:
    """Diegetic Hideout Heist Map Selection Board: A-frame easel + corkboard + blueprints & red yarn."""
    scene = GLTFSceneBuilder("HeistPlanBoard")
    easel = MeshBuilder("BoardEaselMesh")
    for sx in (-1, +1):
        f_leg = mat4_trs(pos=(0.68 * sx, 0.0, -0.14), rot_deg=(-8.0, 0.0, -3.0 * sx))
        easel.add_box((0.065, 1.88, 0.065), "wood_walnut", center=(0.0, 0.94, 0.0), xform=f_leg)
        b_leg = mat4_trs(pos=(0.56 * sx, 0.0, +0.34), rot_deg=(+16.0, 0.0, -3.0 * sx))
        easel.add_box((0.060, 1.75, 0.060), "wood_walnut", center=(0.0, 0.875, 0.0), xform=b_leg)
    easel.add_box((1.56, 0.06, 0.12), "wood_walnut", center=(0.0, 0.76, -0.11))  # Chalk/marker ledge
    e_idx = scene.add_node("BoardEasel", mesh=easel)

    board_xf = mat4_trs(pos=(0.0, 1.28, -0.02), rot_deg=(-8.0, 0.0, 0.0))
    cork = MeshBuilder("CorkBoardMesh")
    cork.add_box((1.68, 1.04, 0.06), "wood_walnut", center=(0.0, 0.0, 0.0), xform=board_xf)
    cork.add_box((1.56, 0.92, 0.02), "folder_manila", center=(0.0, 0.0, -0.028), xform=board_xf)
    # Overhead hooded briefing lamp
    cork.add_box((0.52, 0.045, 0.14), "gunmetal", center=(0.0, 0.56, -0.08), xform=board_xf)
    cork.add_box((0.44, 0.020, 0.08), "emissive_headlight", center=(0.0, 0.535, -0.09), xform=board_xf)
    c_idx = scene.add_node("CorkBoard", mesh=cork, parent=e_idx)

    maps = MeshBuilder("PinnedMapsMesh")
    # 3 Pinned map cards (Suburb blue blueprint, Mansion gold plan, Secret Vault red dossier) + red yarn!
    maps.add_box((0.46, 0.54, 0.012), "card_vip_blue", center=(-0.46, 0.04, -0.040), xform=board_xf)
    maps.add_box((0.42, 0.48, 0.012), "paper_white", center=(+0.04, 0.08, -0.040), xform=board_xf)
    maps.add_box((0.36, 0.44, 0.012), "cloth_crimson", center=(+0.50, -0.04, -0.040), xform=board_xf)
    for px, py in ((-0.46, 0.28), (+0.04, 0.29), (+0.50, 0.15)):
        maps.add_uv_sphere(0.020, "gold_shiny", center=(px, py, -0.052), segments=8, rings_count=4, xform=board_xf)
    # Red conspiracy string connecting pins
    maps.add_box((0.52, 0.012, 0.008), "emissive_red", center=(-0.21, 0.285, -0.048), xform=board_xf)
    maps.add_box((0.48, 0.012, 0.008), "emissive_red", center=(+0.27, 0.22, -0.048),
                 xform=mat4_mul(board_xf, mat4_trs(pos=(+0.27, 0.22, -0.048), rot_deg=(0.0, 0.0, -16.0))))
    scene.add_node("PinnedMaps", mesh=maps, parent=c_idx)
    return scene.save(out_path)


# =============================================================================
# 6C. Wave 5 Deep Simulation Articulated Props, Gadgets, Swaying Grass & Cash (12 Models)
# =============================================================================

def _build_hollow_drawer_tray(name: str, w: float, h: float, d: float) -> MeshBuilder:
    """Hollow 5-sided open-top wooden drawer tray + chamfered walnut front & brass pull (+Z)."""
    mb = MeshBuilder(name)
    wall = 0.018
    mb.add_box((w - 2 * wall, wall, d - 2 * wall), "wood_light", center=(0.0, -h * 0.5 + wall * 0.5, 0.0))
    mb.add_box((wall, h - 0.01, d - 0.01), "wood_light", center=(-w * 0.5 + wall * 0.5, 0.0, 0.0))
    mb.add_box((wall, h - 0.01, d - 0.01), "wood_light", center=(+w * 0.5 - wall * 0.5, 0.0, 0.0))
    mb.add_box((w, h - 0.01, wall), "wood_light", center=(0.0, 0.0, -d * 0.5 + wall * 0.5))
    # Chamfered walnut drawer face at +Z + shiny brass pull bar
    face_xf = mat4_trs(pos=(0.0, 0.0, +d * 0.5), rot_deg=(90.0, 0.0, 0.0))
    mb.add_tapered_box((w + 0.03, h + 0.02), (w + 0.01, h), 0.025, "wood_walnut", base_center=(0.0, 0.0, 0.0), xform=face_xf)
    mb.add_box((0.11, 0.018, 0.024), "gold_shiny", center=(0.0, 0.0, +d * 0.5 + 0.032))
    for sx in (-1, +1):
        mb.add_box((0.016, 0.016, 0.020), "gold_shiny", center=(0.042 * sx, 0.0, +d * 0.5 + 0.024))
    return mb


def gen_prop_drawer_desk(out_path: Path) -> int:
    """
    props/drawer_desk.glb
    Chamfered walnut desk (DeskBody) + separate hollow sliding children DrawerTop & DrawerBottom
    positioned so translating +Z (+0.36..0.38m) slides each drawer cleanly forward!
    """
    scene = GLTFSceneBuilder("DrawerDesk")
    body = MeshBuilder("DeskBodyMesh")
    # 4 tapered walnut legs (base at Y=0) + chamfered desktop (Y=0.75m) + hollow right drawer bay (open at +Z)
    for lx in (-0.62, +0.62):
        for lz in (-0.30, +0.30):
            body.add_tapered_box((0.055, 0.055), (0.072, 0.072), 0.71, "wood_walnut", base_center=(lx, 0.0, lz))
    body.add_tapered_box((1.40, 0.74), (1.36, 0.70), 0.048, "wood_warm", base_center=(0.0, 0.712, 0.0))
    body.add_box((0.76, 0.10, 0.03), "wood_walnut", center=(-0.22, 0.65, -0.29))  # Knee-bay modesty rail
    # Hollow right-side cabinet shell (x = +0.16..+0.64, y = 0.24..0.71, open on +Z!)
    body.add_box((0.025, 0.47, 0.62), "wood_walnut", center=(+0.16, 0.475, -0.01))
    body.add_box((0.025, 0.47, 0.62), "wood_walnut", center=(+0.64, 0.475, -0.01))
    body.add_box((0.50, 0.47, 0.025), "wood_walnut", center=(+0.40, 0.475, -0.31))
    body.add_box((0.50, 0.025, 0.62), "wood_walnut", center=(+0.40, 0.25, -0.01))
    d_idx = scene.add_node("DeskBody", mesh=body)

    scene.add_node("DrawerTop", mesh=_build_hollow_drawer_tray("DrawerTopMesh", 0.42, 0.16, 0.56), parent=d_idx, translation=(+0.40, 0.58, +0.02))
    scene.add_node("DrawerBottom", mesh=_build_hollow_drawer_tray("DrawerBottomMesh", 0.42, 0.18, 0.56), parent=d_idx, translation=(+0.40, 0.37, +0.02))
    return scene.save(out_path)


def gen_prop_kitchen_cabinet(out_path: Path) -> int:
    """
    props/kitchen_cabinet.glb
    Countertop cabinet (CabinetBody) + hinged DoorLeft & DoorRight (+Z front, inner shelf).
    """
    scene = GLTFSceneBuilder("KitchenCabinet")
    cab = MeshBuilder("CabinetBodyMesh")
    # Hollow cabinet box (1.24m W x 0.90m H x 0.60m D, base at Y=0, open on +Z)
    cab.add_box((1.20, 0.06, 0.56), "rubber_black", center=(0.0, 0.03, -0.01))  # Kickboard
    cab.add_box((1.22, 0.03, 0.58), "wood_warm", center=(0.0, 0.075, 0.0))      # Bottom floor
    cab.add_box((0.03, 0.78, 0.58), "wood_walnut", center=(-0.595, 0.465, 0.0))  # Left wall
    cab.add_box((0.03, 0.78, 0.58), "wood_walnut", center=(+0.595, 0.465, 0.0))  # Right wall
    cab.add_box((1.22, 0.78, 0.03), "wood_walnut", center=(0.0, 0.465, -0.275))  # Back wall
    cab.add_box((1.16, 0.025, 0.52), "wood_light", center=(0.0, 0.46, -0.02))    # Inner middle shelf!
    # Marble/granite overhanging countertop (y = 0.855..0.90)
    cab.add_tapered_box((1.28, 0.64), (1.26, 0.62), 0.048, "marble_dark", base_center=(0.0, 0.852, +0.01))
    c_idx = scene.add_node("CabinetBody", mesh=cab)

    # Hinged left/right doors at outer edges (-0.58 and +0.58) facing +Z
    for side, dname in ((-1, "DoorLeft"), (+1, "DoorRight")):
        door = MeshBuilder(f"{dname}Mesh")
        cx = -0.285 * side  # Extends from outer hinge (x=0) inward toward center seam!
        door.add_box((0.56, 0.75, 0.032), "wood_warm", center=(cx, 0.0, 0.0))
        door.add_box((0.44, 0.58, 0.018), "wood_light", center=(cx, 0.0, +0.016))
        hx = -0.50 * side
        door.add_cylinder(0.012, 0.012, 0.18, "steel_bright", segments=8, base_center=(hx, -0.06, +0.034))
        scene.add_node(dname, mesh=door, parent=c_idx, translation=(0.58 * side, 0.465, +0.29))
    return scene.save(out_path)


def gen_prop_wall_safe(out_path: Path) -> int:
    """
    props/wall_safe.glb
    Heavy beveled dark-steel safe (SafeHousing w/ recessed hollow chamber) + hinged SafeDoor
    + rotatable DialWheel child node with brass ring!
    """
    scene = GLTFSceneBuilder("WallSafe")
    housing = MeshBuilder("SafeHousingMesh")
    # Hollow armored steel vault (0.64m W x 0.64m H x 0.48m D, base at Y=0, open on +Z)
    housing.add_tapered_box((0.66, 0.50), (0.62, 0.46), 0.06, "gunmetal", base_center=(0.0, 0.0, 0.0))
    housing.add_box((0.62, 0.06, 0.46), "gunmetal", center=(0.0, 0.61, 0.0))
    housing.add_box((0.065, 0.52, 0.46), "gunmetal", center=(-0.2775, 0.32, 0.0))
    housing.add_box((0.065, 0.52, 0.46), "gunmetal", center=(+0.2775, 0.32, 0.0))
    housing.add_box((0.50, 0.52, 0.06), "safe_steel", center=(0.0, 0.32, -0.20))
    # Velvet crimson floor & middle divider shelf inside recessed chamber
    housing.add_box((0.48, 0.018, 0.36), "cloth_crimson", center=(0.0, 0.068, -0.01))
    housing.add_box((0.48, 0.020, 0.32), "safe_steel", center=(0.0, 0.31, -0.03))
    h_idx = scene.add_node("SafeHousing", mesh=housing)

    # Hinged SafeDoor at right outer hinge (+0.25, 0.32, +0.22)
    door = MeshBuilder("SafeDoorMesh")
    door.add_box((0.50, 0.50, 0.048), "safe_steel", center=(-0.25, 0.0, 0.0))
    door.add_box((0.44, 0.44, 0.020), "gunmetal", center=(-0.25, 0.0, +0.026))
    for hy in (-0.16, +0.16):
        door.add_cylinder(0.022, 0.022, 0.08, "steel_bright", segments=8, base_center=(0.0, hy - 0.04, +0.015))
    # 3 heavy chrome locking bolts on left edge + L-lever handle
    for by in (-0.14, 0.0, +0.14):
        bolt_xf = mat4_trs(pos=(-0.50, by, -0.005), rot_deg=(0.0, 0.0, 90.0))
        door.add_cylinder(0.018, 0.018, 0.045, "steel_bright", segments=8, base_center=(0.0, 0.0, 0.0), xform=bolt_xf)
    door.add_box((0.026, 0.13, 0.035), "gold_shiny", center=(-0.40, -0.04, +0.048))
    sd_idx = scene.add_node("SafeDoor", mesh=door, parent=h_idx, translation=(+0.25, 0.32, +0.22))

    # Rotatable DialWheel centered at (-0.23, 0.02, +0.042) relative to SafeDoor (rotates around Z!)
    dial = MeshBuilder("DialWheelMesh")
    d_xf = mat4_rot_x(math.radians(90.0))
    dial.add_cylinder(0.088, 0.082, 0.018, "gold_shiny", segments=16, base_center=(0.0, 0.0, 0.0), xform=d_xf)
    dial.add_cylinder(0.064, 0.056, 0.034, "gunmetal", segments=14, base_center=(0.0, 0.012, 0.0), xform=d_xf)
    dial.add_cylinder(0.032, 0.028, 0.048, "steel_bright", segments=10, base_center=(0.0, 0.020, 0.0), xform=d_xf)
    dial.add_box((0.010, 0.036, 0.016), "emissive_amber", center=(0.0, +0.056, +0.028))  # Zero index tick!
    scene.add_node("DialWheel", mesh=dial, parent=sd_idx, translation=(-0.23, 0.02, +0.040))
    return scene.save(out_path)


def gen_prop_light_switch(out_path: Path) -> int:
    """props/light_switch.glb: Beveled faceplate (SwitchPlate) + RockerToggle + subtle indicator pip."""
    scene = GLTFSceneBuilder("LightSwitch")
    plate = MeshBuilder("SwitchPlateMesh")
    p_xf = mat4_rot_x(math.radians(90.0))
    plate.add_tapered_box((0.125, 0.190), (0.108, 0.172), 0.020, "appliance_white", base_center=(0.0, 0.0, 0.0), xform=p_xf)
    for sy in (-0.068, +0.068):
        plate.add_uv_sphere(0.006, "gold_shiny", center=(0.0, sy, +0.020), segments=6, rings_count=4)
    plate.add_uv_sphere(0.007, "emissive_green", center=(0.0, +0.048, +0.021), segments=6, rings_count=4)
    p_idx = scene.add_node("SwitchPlate", mesh=plate)

    rocker = MeshBuilder("RockerToggleMesh")
    rocker.add_box((0.042, 0.072, 0.022), "paper_white", center=(0.0, 0.0, +0.008))
    scene.add_node("RockerToggle", mesh=rocker, parent=p_idx, translation=(0.0, -0.005, +0.018), rotation_deg=(-12.0, 0.0, 0.0))
    return scene.save(out_path)


def gen_prop_breaker_box(out_path: Path) -> int:
    """props/breaker_box.glb: Industrial steel electrical box (BoxBody) + separate BreakerHandle lever."""
    scene = GLTFSceneBuilder("BreakerBox")
    box = MeshBuilder("BoxBodyMesh")
    box.add_box((0.46, 0.62, 0.16), "safe_steel", center=(0.0, 0.0, +0.08))
    box.add_box((0.42, 0.56, 0.025), "gunmetal", center=(-0.01, 0.0, +0.165))
    # Conduit pipes top/bottom + yellow/black hazard warning plaque + power LED
    box.add_cylinder(0.028, 0.028, 0.16, "steel_bright", segments=8, base_center=(-0.10, +0.31, +0.07))
    box.add_cylinder(0.028, 0.028, 0.14, "steel_bright", segments=8, base_center=(+0.08, -0.45, +0.07))
    box.add_box((0.24, 0.14, 0.012), "ziptie_yellow", center=(-0.03, +0.08, +0.180))
    box.add_box((0.20, 0.028, 0.014), "rubber_black", center=(-0.03, +0.11, +0.182))
    box.add_box((0.20, 0.028, 0.014), "rubber_black", center=(-0.03, +0.05, +0.182))
    box.add_uv_sphere(0.018, "emissive_red", center=(-0.14, +0.22, +0.182), segments=8, rings_count=5)
    b_idx = scene.add_node("BoxBody", mesh=box)

    handle = MeshBuilder("BreakerHandleMesh")
    handle.add_box((0.036, 0.048, 0.048), "gunmetal", center=(0.0, 0.0, 0.0))
    handle.add_cylinder(0.012, 0.012, 0.16, "steel_bright", segments=8, base_center=(+0.022, 0.0, 0.0))
    handle.add_box((0.065, 0.042, 0.042), "cloth_crimson", center=(+0.022, 0.165, 0.0))
    scene.add_node("BreakerHandle", mesh=handle, parent=b_idx, translation=(+0.235, +0.04, +0.10))
    return scene.save(out_path)


def gen_prop_alarm_keypad(out_path: Path) -> int:
    """props/alarm_keypad.glb: Sleek security panel (KeypadCase) + 12 beveled key buttons + LED status strip."""
    scene = GLTFSceneBuilder("AlarmKeypad")
    case = MeshBuilder("KeypadCaseMesh")
    c_xf = mat4_rot_x(math.radians(90.0))
    case.add_tapered_box((0.26, 0.35), (0.23, 0.32), 0.048, "gunmetal", base_center=(0.0, 0.0, 0.0), xform=c_xf)
    case.add_box((0.18, 0.065, 0.010), "glass_dark", center=(0.0, +0.085, +0.048))  # OLED readout window
    case.add_box((0.18, 0.018, 0.012), "emissive_red", center=(0.0, +0.135, +0.049))  # Armed LED status strip
    # 12 individual beveled key buttons (3 cols x 4 rows)
    for r_i, ky in enumerate((+0.020, -0.025, -0.070, -0.115)):
        for c_i, kx in enumerate((-0.055, 0.0, +0.055)):
            kmat = "appliance_white"
            if r_i == 3 and c_i == 0:
                kmat = "cloth_crimson"
            elif r_i == 3 and c_i == 2:
                kmat = "emissive_green"
            case.add_tapered_box(
                (0.038, 0.032),
                (0.030, 0.025),
                0.014,
                kmat,
                base_center=(kx, +0.046, -ky),
                xform=c_xf,
            )
    scene.add_node("KeypadCase", mesh=case)
    return scene.save(out_path)


def gen_prop_ac_outdoor_unit(out_path: Path) -> int:
    """props/ac_outdoor_unit.glb: Backyard HVAC condenser (ACBody) + centered rotatable FanBlades!"""
    scene = GLTFSceneBuilder("ACOutdoorUnit")
    body = MeshBuilder("ACBodyMesh")
    for fx in (-0.38, +0.38):
        for fz in (-0.16, +0.16):
            body.add_box((0.10, 0.05, 0.10), "rubber_black", center=(fx, 0.025, fz))
    body.add_box((0.92, 0.66, 0.40), "appliance_white", center=(0.0, 0.38, 0.0))
    body.add_box((0.94, 0.035, 0.42), "safe_steel", center=(0.0, 0.715, 0.0))
    # Louvered side vents + copper refrigerant pipe stubs (+X side)
    for ly in (0.18, 0.30, 0.42, 0.54):
        body.add_box((0.02, 0.04, 0.30), "gunmetal", center=(-0.465, ly, 0.0))
    body.add_box((0.08, 0.18, 0.14), "gunmetal", center=(+0.48, 0.24, -0.04))
    pipe_xf = mat4_trs(pos=(+0.48, 0.34, -0.04), rot_deg=(0.0, 0.0, -45.0))
    body.add_cylinder(0.022, 0.022, 0.20, "copper_metallic", segments=8, base_center=(0.0, 0.0, 0.0), xform=pipe_xf)
    body.add_cylinder(0.016, 0.016, 0.16, "gold_shiny", segments=8, base_center=(0.0, 0.0, +0.05), xform=pipe_xf)
    # Circular fan shroud ring on front (+Z) + dark fan well
    shroud_xf = mat4_trs(pos=(-0.12, 0.38, +0.195), rot_deg=(90.0, 0.0, 0.0))
    body.add_cylinder(0.24, 0.24, 0.015, "rubber_black", segments=14, base_center=(0.0, 0.0, 0.0), xform=shroud_xf)
    body.add_torus(0.245, 0.020, "gunmetal", center=(0.0, 0.015, 0.0), major_segs=14, minor_segs=6, xform=shroud_xf)
    ac_idx = scene.add_node("ACBody", mesh=body)

    # Centered FanBlades child node at (-0.12, 0.38, +0.208) so rotating Z spins cleanly!
    fan = MeshBuilder("FanBladesMesh")
    hub_xf = mat4_rot_x(math.radians(90.0))
    fan.add_cylinder(0.048, 0.042, 0.032, "steel_bright", segments=10, base_center=(0.0, 0.0, 0.0), xform=hub_xf)
    for ang_deg in (0.0, 90.0, 180.0, 270.0):
        bl_xf = mat4_trs(pos=(0.0, 0.0, +0.014), rot_deg=(0.0, 22.0, ang_deg))
        fan.add_tapered_box((0.055, 0.010), (0.095, 0.008), 0.19, "gunmetal", base_center=(0.0, 0.035, 0.0), xform=bl_xf)
    scene.add_node("FanBlades", mesh=fan, parent=ac_idx, translation=(-0.12, 0.38, +0.208))
    return scene.save(out_path)


def gen_tool_ac_sleep_gas(out_path: Path) -> int:
    """tools/ac_sleep_gas.glb: Pressurized cyan-striped tactical gas canister + brass valve & gauge."""
    scene = GLTFSceneBuilder("ToolACSleepGas")
    tank = MeshBuilder("CanisterBodyMesh")
    tank.add_pill_capsule(0.068, 0.16, "safe_steel", segments=12, cap_rings=3, base_center=(0.0, -0.15, 0.0))
    tank.add_cylinder(0.070, 0.070, 0.045, "emissive_cyan", segments=12, base_center=(0.0, -0.03, 0.0))
    tank.add_cylinder(0.070, 0.070, 0.025, "ziptie_yellow", segments=12, base_center=(0.0, +0.03, 0.0))
    c_idx = scene.add_node("CanisterBody", mesh=tank)

    valve = MeshBuilder("ValveGaugeMesh")
    valve.add_cylinder(0.024, 0.020, 0.045, "gold_shiny", segments=8, base_center=(0.0, +0.135, 0.0))
    valve.add_torus(0.038, 0.008, "cloth_crimson", center=(0.0, +0.185, 0.0), major_segs=10, minor_segs=5)
    g_xf = mat4_trs(pos=(0.0, +0.155, -0.032), rot_deg=(-90.0, 0.0, 0.0))
    valve.add_cylinder(0.024, 0.024, 0.016, "gold_shiny", segments=10, base_center=(0.0, 0.0, 0.0), xform=g_xf)
    valve.add_cylinder(0.019, 0.019, 0.005, "paper_white", segments=10, base_center=(0.0, 0.015, 0.0), xform=g_xf)
    scene.add_node("ValveGauge", mesh=valve, parent=c_idx)
    return scene.save(out_path)


def gen_tool_stethoscope(out_path: Path) -> int:
    """tools/stethoscope.glb: Chrome acoustic safe-cracking stethoscope (chestpiece + tubing + earpieces)."""
    scene = GLTFSceneBuilder("ToolStethoscope")
    bell = MeshBuilder("ChestpieceMesh")
    bell.add_cylinder(0.042, 0.034, 0.016, "steel_bright", segments=12, base_center=(0.0, -0.018, -0.095))
    bell.add_cylinder(0.022, 0.014, 0.018, "gold_shiny", segments=10, base_center=(0.0, -0.002, -0.095))
    c_idx = scene.add_node("Chestpiece", mesh=bell)

    tube = MeshBuilder("TubingEarpiecesMesh")
    tube.add_torus(0.088, 0.010, "rubber_black", center=(0.0, 0.0, 0.0), major_segs=14, minor_segs=6)
    for sx in (-1, +1):
        ear_xf = mat4_trs(pos=(0.055 * sx, +0.005, +0.078), rot_deg=(0.0, -25.0 * sx, -90.0 * sx))
        tube.add_cylinder(0.007, 0.006, 0.075, "steel_bright", segments=6, base_center=(0.0, 0.0, 0.0), xform=ear_xf)
        tube.add_uv_sphere(0.012, "appliance_white", center=(0.0, 0.080, 0.0), segments=6, rings_count=4, xform=ear_xf)
    scene.add_node("TubingEarpieces", mesh=tube, parent=c_idx)
    return scene.save(out_path)


def gen_tool_blowtorch(out_path: Path) -> int:
    """
    tools/blowtorch.glb
    Grounded high-pressure butane/oxy-acetylene breaching blowtorch (base at Y=0.0, nozzle aiming -Z):
    Nodes: TorchTank, BrassNozzle.
    """
    scene = GLTFSceneBuilder("ToolBlowtorch")
    tank = MeshBuilder("TorchTankMesh")
    # Heavy rubberized stabilizer base grounded at Y=0.000 + pressurized blue cylinder + regulator collar
    tank.add_cylinder(0.054, 0.050, 0.022, "rubber_black", segments=12, base_center=(0.0, 0.0, 0.0))
    tank.add_cylinder(0.048, 0.048, 0.155, "card_vip_blue", segments=12, base_center=(0.0, 0.022, 0.0))
    tank.add_box((0.062, 0.042, 0.008), "ziptie_yellow", center=(0.0, 0.105, -0.046))
    tank.add_cylinder(0.048, 0.026, 0.034, "steel_bright", segments=12, base_center=(0.0, 0.177, 0.0))
    tank.add_box((0.042, 0.054, 0.062), "rubber_black", center=(0.0, 0.228, +0.010))
    tank.add_box((0.018, 0.032, 0.022), "cloth_crimson", center=(0.0, 0.218, -0.026))  # Piezo igniter trigger (-Z)
    # Rear brass gas flow thumbwheel (+Z)
    valve_xf = mat4_trs(pos=(0.0, 0.236, +0.042), rot_deg=(90.0, 0.0, 0.0))
    tank.add_cylinder(0.016, 0.016, 0.018, "gold_shiny", segments=10, base_center=(0.0, 0.0, 0.0), xform=valve_xf)
    t_idx = scene.add_node("TorchTank", mesh=tank)

    noz = MeshBuilder("BrassNozzleMesh")
    n_xf = mat4_trs(pos=(0.0, 0.242, -0.016), rot_deg=(-82.0, 0.0, 0.0))  # Aims forward along -Z!
    noz.add_cylinder(0.018, 0.016, 0.058, "gold_shiny", segments=10, base_center=(0.0, 0.0, 0.0), xform=n_xf)
    noz.add_cylinder(0.015, 0.012, 0.078, "copper_metallic", segments=10, base_center=(0.0, 0.058, 0.0), xform=n_xf)
    noz.add_cylinder(0.014, 0.013, 0.022, "gunmetal", segments=10, base_center=(0.0, 0.126, 0.0), xform=n_xf)
    noz.add_cylinder(0.008, 0.003, 0.032, "phosphor_cyan_soft", segments=8, base_center=(0.0, 0.148, 0.0), xform=n_xf)
    scene.add_node("BrassNozzle", mesh=noz, parent=t_idx)
    return scene.save(out_path)


def gen_prop_grass_tuft(out_path: Path) -> int:
    """
    props/grass_tuft.glb
    Clump of 6 tapered faceted low-poly grass blades rooted strictly at Y=0.0 (height ~0.32m),
    vertex-colored (COLOR_0) from dark moss at Y=0.0 to vibrant sunlit emerald at tips!
    Single mesh primitive so MultiMeshInstance3D + wind_grass.gdshader renders 100s in 1 draw call.
    """
    scene = GLTFSceneBuilder("GrassTuftScene")
    mb = MeshBuilder("GrassTuftMesh")

    c_root: Vec4 = (0.11, 0.27, 0.09, 1.0)
    c_mid: Vec4 = (0.20, 0.50, 0.16, 1.0)
    c_tip: Vec4 = (0.38, 0.78, 0.26, 1.0)

    blade_defs = [
        (0.0, 0.33, 0.075, (0.0, 0.0)),
        (60.0, 0.29, 0.095, (0.045, -0.02)),
        (120.0, 0.34, 0.085, (-0.03, -0.045)),
        (180.0, 0.27, 0.105, (-0.05, 0.025)),
        (240.0, 0.31, 0.090, (0.02, 0.05)),
        (300.0, 0.26, 0.100, (0.04, 0.035)),
    ]
    for yaw_deg, h, bend_z, (ox, oz) in blade_defs:
        xf = mat4_trs(pos=(ox, 0.0, oz), rot_deg=(0.0, yaw_deg, 0.0))
        w0 = 0.026
        w1 = 0.017
        ym = h * 0.52
        zm = bend_z * 0.42
        # Lower blade segment (Y=0 -> ym) + Upper tapered tip triangle (ym -> h)
        p_bl = (-w0, 0.0, 0.0)
        p_br = (+w0, 0.0, 0.0)
        p_ml = (-w1, ym, zm)
        p_mr = (+w1, ym, zm)
        p_tp = (0.0, h, bend_z)
        mb.add_quad(p_bl, p_br, p_mr, p_ml, "grass_vertex_white", xform=xf, colors=(c_root, c_root, c_mid, c_mid))
        mb.add_tri(p_ml, p_mr, p_tp, "grass_vertex_white", xform=xf, colors=(c_mid, c_mid, c_tip))

    scene.add_node("GrassTuft", mesh=mb)
    return scene.save(out_path)


def gen_loot_cash_bundle(out_path: Path) -> int:
    """loot/cash_bundle.glb: Crisp stack of green $100 bills with paper currency strap."""
    scene = GLTFSceneBuilder("LootCashBundle")
    bills = MeshBuilder("BillStackMesh")
    bills.add_tapered_box((0.18, 0.09), (0.175, 0.086), 0.042, "cash_green", base_center=(0.0, -0.021, 0.0))
    bills.add_box((0.162, 0.004, 0.074), "foliage_bright", center=(0.0, +0.0215, 0.0))
    b_idx = scene.add_node("BillStack", mesh=bills)

    strap = MeshBuilder("CurrencyStrapMesh")
    strap.add_box((0.044, 0.046, 0.094), "paper_white", center=(0.0, 0.0, 0.0))
    strap.add_box((0.036, 0.003, 0.050), "gold_shiny", center=(0.0, +0.0235, 0.0))
    scene.add_node("CurrencyStrap", mesh=strap, parent=b_idx)
    return scene.save(out_path)


# =============================================================================
# 6D. Studio Championship Round 1 Hideout Meta, Arcade, Furniture & Stealth Gadgets (6 Models)
# =============================================================================

def gen_prop_repair_workbench(out_path: Path) -> int:
    """
    props/repair_workbench.glb
    Hideout loot restoration & soldering bench (base at Y=0, front -Z):
    Nodes: BenchFrame, PegboardTools, SolderingLamp, ItemCradlePad.
    """
    scene = GLTFSceneBuilder("RepairWorkbench")
    frame = MeshBuilder("BenchFrameMesh")
    for lx in (-0.74, +0.74):
        for lz in (-0.34, +0.34):
            frame.add_box((0.065, 0.80, 0.065), "gunmetal", center=(lx, 0.40, lz))
    frame.add_box((1.50, 0.035, 0.68), "safe_steel", center=(0.0, 0.22, 0.0))  # Lower shelf
    frame.add_box((0.38, 0.16, 0.30), "cloth_crimson", center=(-0.44, 0.32, -0.04))  # Red toolbox under bench
    frame.add_box((1.62, 0.06, 0.78), "wood_warm", center=(0.0, 0.81, 0.0))
    frame.add_box((1.64, 0.026, 0.80), "steel_bright", center=(0.0, 0.79, 0.0))
    # Rear pegboard uprights (+Z back)
    for lx in (-0.74, +0.74):
        frame.add_box((0.055, 0.76, 0.055), "gunmetal", center=(lx, 1.20, +0.35))
    b_idx = scene.add_node("BenchFrame", mesh=frame)

    peg = MeshBuilder("PegboardToolsMesh")
    peg.add_box((1.48, 0.68, 0.035), "cloth_dark", center=(0.0, 1.22, +0.35))
    # Mounted wrench, copper soldering iron, multimeter & vice on pegboard
    peg.add_box((0.04, 0.28, 0.02), "steel_bright", center=(-0.46, 1.26, +0.32))
    peg.add_torus(0.035, 0.010, "steel_bright", center=(-0.46, 1.41, +0.32), major_segs=8, minor_segs=5,
                  xform=mat4_trs(pos=(-0.46, 1.41, +0.32), rot_deg=(90.0, 0.0, 0.0)))
    peg.add_cylinder(0.016, 0.012, 0.24, "copper_metallic", segments=8,
                     xform=mat4_trs(pos=(-0.18, 1.14, +0.32), rot_deg=(0.0, 0.0, -18.0)))
    peg.add_box((0.16, 0.22, 0.045), "ziptie_yellow", center=(+0.26, 1.24, +0.31))
    peg.add_box((0.11, 0.07, 0.012), "emissive_green", center=(+0.26, 1.29, +0.285))
    scene.add_node("PegboardTools", mesh=peg, parent=b_idx)

    lamp = MeshBuilder("SolderingLampMesh")
    arm1 = mat4_trs(pos=(+0.56, 0.84, +0.20), rot_deg=(-24.0, 0.0, 18.0))
    lamp.add_cylinder(0.018, 0.015, 0.36, "steel_bright", segments=8, base_center=(0.0, 0.0, 0.0), xform=arm1)
    head_xf = mat4_trs(pos=(+0.44, 1.16, +0.02), rot_deg=(28.0, 0.0, 0.0))
    lamp.add_cylinder(0.11, 0.08, 0.045, "gunmetal", segments=12, base_center=(0.0, 0.0, 0.0), xform=head_xf)
    lamp.add_torus(0.085, 0.016, "emissive_headlight", center=(0.0, -0.005, 0.0), major_segs=12, minor_segs=6, xform=head_xf)
    scene.add_node("SolderingLamp", mesh=lamp, parent=b_idx)

    pad = MeshBuilder("ItemCradlePadMesh")
    pad.add_tapered_box((0.86, 0.50), (0.82, 0.46), 0.024, "cloth_civ_teal", base_center=(0.0, 0.0, 0.0))
    pad.add_box((0.74, 0.010, 0.032), "emissive_amber", center=(0.0, 0.022, -0.19))
    for cx in (-0.38, +0.38):
        for cz in (-0.20, +0.20):
            pad.add_box((0.055, 0.038, 0.055), "gold_shiny", center=(cx, 0.019, cz))
    scene.add_node("ItemCradlePad", mesh=pad, parent=b_idx, translation=(0.0, 0.84, -0.05))
    return scene.save(out_path)


def gen_prop_voucher_arcade(out_path: Path) -> int:
    """
    props/voucher_arcade.glb
    Retro Hideout Voucher Arcade Cabinet (base at Y=0, front -Z so at rot_y_deg=-90 on West wall
    its open recessed CRTGlass, glowing marquee, ControlDeck, and coin door face +X into warehouse!):
    Nodes: ArcadeCabinet, CRTGlass, ControlDeck.
    """
    scene = GLTFSceneBuilder("VoucherArcade")
    cab = MeshBuilder("ArcadeCabinetMesh")
    # Lower pedestal base (y=0.00..0.90, z=-0.32..+0.40) + recessed upper CRT spine (z=+0.00..+0.40)
    cab.add_box((0.84, 0.90, 0.72), "van_navy", center=(0.0, 0.45, +0.04))
    cab.add_box((0.84, 0.70, 0.40), "van_navy", center=(0.0, 1.25, +0.20))
    # Sculpted arcade side-panel cheeks framing an open recessed CRT bay (never occluding CRTGlass!)
    for sx in (-1, +1):
        cab.add_tapered_box(
            (0.075, 0.34),
            (0.075, 0.38),
            0.70,
            "van_navy",
            base_center=(0.3825 * sx, 0.90, -0.14),
            top_offset=(0.0, -0.02),
        )
        cab.add_box((0.026, 1.82, 0.055), "gold_shiny", center=(0.422 * sx, 0.91, -0.30))
    # Recessed dark CRT monitor bezel backing behind CRTGlass (at z=-0.055, tilted +18 deg)
    bezel_xf = mat4_trs(pos=(0.0, 1.26, -0.055), rot_deg=(18.0, 0.0, 0.0))
    cab.add_box((0.68, 0.54, 0.036), "rubber_black", center=(0.0, 0.0, 0.0), xform=bezel_xf)
    # Overhanging crimson marquee hood (z=-0.32..+0.40) + controlled non-blooming amber marquee sign (-Z)
    cab.add_tapered_box((0.84, 0.66), (0.84, 0.74), 0.26, "cloth_crimson", base_center=(0.0, 1.60, +0.04), top_offset=(0.0, -0.04))
    marquee_xf = mat4_trs(pos=(0.0, 1.73, -0.345), rot_deg=(-8.0, 0.0, 0.0))
    cab.add_box((0.76, 0.20, 0.028), "phosphor_amber_soft", center=(0.0, 0.0, 0.0), xform=marquee_xf)
    cab.add_box((0.64, 0.036, 0.034), "cloth_crimson", center=(0.0, +0.045, -0.004), xform=marquee_xf)
    cab.add_box((0.52, 0.032, 0.034), "cloth_crimson", center=(0.0, -0.045, -0.004), xform=marquee_xf)
    # Front gunmetal coin & voucher dispenser door on -Z (z=-0.335)
    cab.add_box((0.48, 0.50, 0.030), "gunmetal", center=(0.0, 0.44, -0.335))
    cab.add_box((0.17, 0.034, 0.022), "phosphor_amber_soft", center=(-0.10, 0.56, -0.354))
    cab.add_box((0.085, 0.105, 0.022), "cloth_crimson", center=(+0.12, 0.54, -0.354))
    a_idx = scene.add_node("ArcadeCabinet", mesh=cab)

    # Proud unoccluded CRT screen glass with controlled rich cyan phosphor (zero white blowout!)
    crt = MeshBuilder("CRTGlassMesh")
    crt_xf = mat4_trs(pos=(0.0, 1.27, -0.105), rot_deg=(18.0, 0.0, 0.0))
    crt.add_tapered_box(
        (0.62, 0.46),
        (0.57, 0.42),
        0.032,
        "phosphor_cyan_soft",
        base_center=(0.0, 0.0, 0.0),
        xform=mat4_mul(crt_xf, mat4_rot_x(math.radians(-90.0))),
    )
    scene.add_node("CRTGlass", mesh=crt, parent=a_idx)

    # Jutting arcade joystick & glowing 4-button ControlDeck on -Z (z=-0.28, front lip -0.44)
    ctrl = MeshBuilder("ControlDeckMesh")
    deck_xf = mat4_trs(pos=(0.0, 0.93, -0.29), rot_deg=(10.0, 0.0, 0.0))
    ctrl.add_box((0.78, 0.068, 0.32), "gunmetal", center=(0.0, 0.0, 0.0), xform=deck_xf)
    ctrl.add_box((0.80, 0.024, 0.032), "gold_shiny", center=(0.0, +0.024, -0.155), xform=deck_xf)
    # Dust washer + chrome joystick shaft + bold glowing red ball-top
    ctrl.add_cylinder(0.034, 0.032, 0.008, "rubber_black", segments=10, base_center=(-0.20, 0.034, -0.01), xform=deck_xf)
    ctrl.add_cylinder(0.012, 0.012, 0.092, "steel_bright", segments=8, base_center=(-0.20, 0.038, -0.01), xform=deck_xf)
    ctrl.add_uv_sphere(0.035, "emissive_red", center=(-0.20, 0.142, -0.01), segments=10, rings_count=6, xform=deck_xf)
    btn_specs = [
        ((+0.05, 0.034, +0.03), "emissive_red"),
        ((+0.13, 0.034, -0.02), "emissive_green"),
        ((+0.21, 0.034, +0.02), "emissive_cyan"),
        ((+0.13, 0.034, +0.07), "ziptie_yellow"),
    ]
    for bpos, bmat in btn_specs:
        ctrl.add_cylinder(0.025, 0.022, 0.022, bmat, segments=10, base_center=bpos, xform=deck_xf)
    scene.add_node("ControlDeck", mesh=ctrl, parent=a_idx)
    return scene.save(out_path)


def gen_prop_hideout_bunk_bed(out_path: Path) -> int:
    """
    props/hideout_bunk_bed.glb
    Two-tier crew bunk bed for Hideout +Max HP upgrade (base at Y=0, 1.16m W x 1.84m H x 2.08m L):
    Nodes: BedFrame, LowerMattress, UpperMattress.
    """
    scene = GLTFSceneBuilder("HideoutBunkBed")
    frame = MeshBuilder("BedFrameMesh")
    for lx in (-0.54, +0.54):
        for lz in (-1.00, +1.00):
            frame.add_cylinder(0.036, 0.036, 1.84, "gunmetal", segments=8, base_center=(lx, 0.0, lz))
    for by in (0.34, 1.24):
        frame.add_box((1.12, 0.08, 2.04), "safe_steel", center=(0.0, by, 0.0))
    # Upper safety guardrails + 4-rung steel side ladder (+X) + under-bed gear chest
    frame.add_box((0.04, 0.04, 1.96), "gunmetal", center=(-0.54, 1.56, 0.0))
    frame.add_box((0.04, 0.04, 1.36), "gunmetal", center=(+0.54, 1.56, -0.30))
    for lz in (+0.42, +0.86):
        frame.add_cylinder(0.020, 0.020, 1.52, "steel_bright", segments=8, base_center=(+0.57, 0.08, lz))
    for ry in (0.38, 0.68, 0.98, 1.28):
        rung_xf = mat4_trs(pos=(+0.57, ry, +0.42), rot_deg=(90.0, 0.0, 0.0))
        frame.add_cylinder(0.015, 0.015, 0.44, "steel_bright", segments=8, base_center=(0.0, 0.0, 0.0), xform=rung_xf)
    frame.add_box((0.76, 0.24, 0.56), "kevlar_olive", center=(0.0, 0.12, -0.35))
    f_idx = scene.add_node("BedFrame", mesh=frame)

    for bname, base_y, blanket_mat in (
        ("LowerMattress", 0.38, "cloth_crimson"),
        ("UpperMattress", 1.28, "kevlar_olive"),
    ):
        matt = MeshBuilder(f"{bname}Mesh")
        matt.add_tapered_box((1.02, 1.92), (0.98, 1.88), 0.14, "cloth_civ_cream", base_center=(0.0, base_y, 0.0))
        matt.add_tapered_box((1.04, 1.28), (1.00, 1.24), 0.15, blanket_mat, base_center=(0.0, base_y + 0.01, +0.28))
        matt.add_tapered_box((0.66, 0.34), (0.58, 0.26), 0.10, "paper_white", base_center=(0.0, base_y + 0.14, -0.70))
        scene.add_node(bname, mesh=matt, parent=f_idx)
    return scene.save(out_path)


def gen_prop_hideout_ac_trainer(out_path: Path) -> int:
    """
    props/hideout_ac_trainer.glb
    Hideout Conditioning Gym & Chilled-Air Rig (+Stamina / +MoveSpeed upgrade, base at Y=0):
    Nodes: GymRackBody, CoolingUnit.
    """
    scene = GLTFSceneBuilder("HideoutACTrainer")
    gym = MeshBuilder("GymRackBodyMesh")
    # Power-rack steel uprights + pull-up bar + motorized sprint treadmill deck + kettlebells
    for lx in (-0.68, +0.68):
        gym.add_box((0.07, 1.90, 0.07), "gunmetal", center=(lx, 0.95, +0.32))
        gym.add_box((0.07, 0.07, 0.82), "gunmetal", center=(lx, 0.035, -0.04))
    gym.add_cylinder(0.022, 0.022, 1.36, "steel_bright", segments=8,
                     xform=mat4_trs(pos=(-0.68, 1.84, +0.32), rot_deg=(0.0, 0.0, -90.0)))
    # Sprint treadmill base & digital console (-Z front)
    gym.add_tapered_box((0.78, 1.26), (0.74, 1.22), 0.12, "safe_steel", base_center=(-0.12, 0.04, -0.18))
    gym.add_box((0.62, 0.02, 1.10), "rubber_black", center=(-0.12, 0.165, -0.18))
    for sx in (-1, +1):
        gym.add_cylinder(0.022, 0.022, 0.92, "gunmetal", segments=8, base_center=(-0.12 + 0.34 * sx, 0.14, -0.68))
    cons_xf = mat4_trs(pos=(-0.12, 1.08, -0.68), rot_deg=(-26.0, 0.0, 0.0))
    gym.add_box((0.72, 0.24, 0.06), "gunmetal", center=(0.0, 0.0, 0.0), xform=cons_xf)
    gym.add_box((0.52, 0.13, 0.015), "emissive_green", center=(0.0, 0.02, +0.032), xform=cons_xf)
    # Side weight plate tree (+X)
    gym.add_cylinder(0.028, 0.028, 0.82, "gunmetal", segments=8, base_center=(+0.52, 0.07, -0.10))
    for wy, wr in ((0.26, 0.16), (0.48, 0.13), (0.68, 0.10)):
        gym.add_cylinder(wr, wr, 0.045, "cast_iron", segments=10, base_center=(+0.52, wy, -0.10))
    g_idx = scene.add_node("GymRackBody", mesh=gym)

    cool = MeshBuilder("CoolingUnitMesh")
    cool.add_box((1.24, 0.34, 0.32), "appliance_white", center=(0.0, 1.56, +0.28))
    cool.add_box((1.12, 0.08, 0.04), "gunmetal", center=(0.0, 1.45, +0.11))
    cool.add_box((1.06, 0.032, 0.018), "emissive_cyan", center=(0.0, 1.66, +0.115))
    cool.add_cylinder(0.020, 0.020, 0.95, "copper_metallic", segments=8, base_center=(+0.64, 0.50, +0.32))
    scene.add_node("CoolingUnit", mesh=cool, parent=g_idx)
    return scene.save(out_path)


def gen_prop_smoke_detector(out_path: Path) -> int:
    """
    props/smoke_detector.glb
    Ceiling-mounted villa smoke & sleep-gas detector:
    Nodes: DetectorDisc, StatusLED.
    """
    scene = GLTFSceneBuilder("SmokeDetector")
    disc = MeshBuilder("DetectorDiscMesh")
    disc.add_cylinder(0.115, 0.125, 0.024, "gunmetal", segments=12, base_center=(0.0, -0.024, 0.0))
    disc.add_cylinder(0.092, 0.115, 0.042, "appliance_white", segments=12, base_center=(0.0, -0.066, 0.0))
    disc.add_torus(0.068, 0.007, "safe_steel", center=(0.0, -0.066, 0.0), major_segs=12, minor_segs=5)
    d_idx = scene.add_node("DetectorDisc", mesh=disc)

    led = MeshBuilder("StatusLEDMesh")
    led.add_uv_sphere(0.015, "emissive_red", center=(0.042, -0.068, 0.0), segments=8, rings_count=5)
    scene.add_node("StatusLED", mesh=led, parent=d_idx)
    return scene.save(out_path)


def gen_tool_decoy_alarm_clock(out_path: Path) -> int:
    """
    tools/decoy_alarm_clock.glb
    Wind-up twin-bell brass & crimson decoy alarm clock (centered around origin):
    Nodes: ClockBody, TwinBells.
    """
    scene = GLTFSceneBuilder("ToolDecoyAlarmClock")
    body = MeshBuilder("ClockBodyMesh")
    c_xf = mat4_rot_x(math.radians(90.0))
    body.add_cylinder(0.072, 0.072, 0.046, "cloth_crimson", segments=14, base_center=(0.0, -0.023, 0.0), xform=c_xf)
    body.add_torus(0.072, 0.008, "gold_shiny", center=(0.0, +0.023, 0.0), major_segs=14, minor_segs=6, xform=c_xf)
    body.add_cylinder(0.062, 0.062, 0.006, "paper_white", segments=14, base_center=(0.0, -0.027, 0.0), xform=c_xf)
    # Clock hands + electronic fuse LED + 2 brass feet
    body.add_box((0.006, 0.042, 0.006), "rubber_black", center=(0.0, +0.016, -0.029))
    body.add_box((0.032, 0.006, 0.006), "rubber_black", center=(+0.014, 0.0, -0.029))
    body.add_box((0.036, 0.012, 0.006), "emissive_amber", center=(0.0, -0.026, -0.029))
    for sx in (-1, +1):
        leg_xf = mat4_trs(pos=(0.042 * sx, -0.068, 0.0), rot_deg=(0.0, 0.0, 24.0 * sx))
        body.add_cylinder(0.007, 0.009, 0.026, "gold_shiny", segments=6, base_center=(0.0, -0.020, 0.0), xform=leg_xf)
    c_idx = scene.add_node("ClockBody", mesh=body)

    bells = MeshBuilder("TwinBellsMesh")
    for sx in (-1, +1):
        b_xf = mat4_trs(pos=(0.052 * sx, +0.068, 0.0), rot_deg=(0.0, 0.0, -34.0 * sx))
        bells.add_cylinder(0.034, 0.016, 0.024, "gold_shiny", segments=10, base_center=(0.0, 0.0, 0.0), xform=b_xf)
    bells.add_cylinder(0.006, 0.006, 0.034, "steel_bright", segments=6, base_center=(0.0, +0.070, 0.0))
    bells.add_uv_sphere(0.012, "gold_shiny", center=(0.0, +0.106, 0.0), segments=8, rings_count=4)
    bells.add_torus(0.034, 0.005, "steel_bright", center=(0.0, +0.095, 0.0), major_segs=10, minor_segs=5,
                    xform=mat4_trs(pos=(0.0, +0.095, 0.0), rot_deg=(90.0, 0.0, 0.0)))
    scene.add_node("TwinBells", mesh=bells, parent=c_idx)
    return scene.save(out_path)


# =============================================================================
# 6E. Wave C1 All-Out Championship Models: Guard Dog, Sleep Meat & Laser Emitter (3 Models)
# =============================================================================

def _build_dog_leg(is_front: bool) -> MeshBuilder:
    """
    Sculpted shoulder/hip-pivoted Doberman leg extending from local Y=0.0 down to paw sole
    (Y=-0.43 for front legs, Y=-0.44 for rear legs) so rotating X animates 4-leg trot cleanly!
    """
    mb = MeshBuilder("DogFrontLegMesh" if is_front else "DogRearLegMesh")
    sole_y = -0.43 if is_front else -0.44
    if is_front:
        # Muscular dark shoulder cap + tapered upper forelimb + rust-tan lower foreleg
        mb.add_uv_sphere(0.056, "dog_coat_dark", center=(0.0, -0.015, 0.0), segments=8, rings_count=5, scale=(0.88, 1.05, 1.08))
        mb.add_cylinder(0.038, 0.050, 0.20, "dog_coat_dark", segments=8, base_center=(0.0, -0.21, 0.0))
        mb.add_uv_sphere(0.036, "dog_coat_dark", center=(0.0, -0.21, +0.006), segments=8, rings_count=4)
        mb.add_cylinder(0.028, 0.036, 0.18, "dog_rust_tan", segments=8, base_center=(0.0, -0.39, -0.008))
    else:
        # Muscular haunch thigh + angled hock joint (+Z) + rust-tan lower shank
        thigh_xf = mat4_trs(pos=(0.0, 0.0, 0.0), rot_deg=(14.0, 0.0, 0.0))
        mb.add_uv_sphere(0.064, "dog_coat_dark", center=(0.0, -0.02, 0.0), segments=8, rings_count=5, scale=(0.86, 1.12, 1.18))
        mb.add_cylinder(0.042, 0.058, 0.21, "dog_coat_dark", segments=8, base_center=(0.0, -0.21, 0.0), scale_xz=(0.88, 1.14), xform=thigh_xf)
        mb.add_uv_sphere(0.036, "dog_coat_dark", center=(0.0, -0.215, +0.048), segments=8, rings_count=4)
        shank_xf = mat4_trs(pos=(0.0, -0.215, +0.048), rot_deg=(-14.0, 0.0, 0.0))
        mb.add_cylinder(0.028, 0.035, 0.19, "dog_rust_tan", segments=8, base_center=(0.0, -0.185, 0.0), xform=shank_xf)

    # Faceted rust-tan 3-toed canine paw + dark claws resting flat on sole_y (facing -Z)
    mb.add_tapered_box((0.068, 0.094), (0.058, 0.078), 0.042, "dog_rust_tan", base_center=(0.0, sole_y, -0.022))
    for tx in (-0.019, 0.0, +0.019):
        mb.add_box((0.011, 0.014, 0.022), "rubber_black", center=(tx, sole_y + 0.008, -0.072))
    return mb


def gen_char_guard_dog(out_path: Path) -> int:
    """
    characters/guard_dog.glb
    Faceted Muck-style Doberman / Rottweiler guard dog standing on Y=0.0 facing -Z:
    Nodes: DogTorso, DogHead, Jaw, LegFL, LegFR, LegRL, LegRR, Tail, Collar.
    """
    scene = GLTFSceneBuilder("GuardDog")

    # 1. Sculpted 10-sided muscular DogTorso (at Y=0.42: deep Doberman chest at -Z -> tucked waist -> haunches at +Z)
    torso = MeshBuilder("DogTorsoMesh")
    # Loft along Z by building rings in Y then rotating -90 deg around X (local +Y -> -Z forward!)
    # (y_along_spine -> becomes -Z, half_w_x, half_h_y, center_offset_y)
    spine_profile = [
        (-0.28, 0.105, 0.092, +0.035),  # Rump (+0.28 Z)
        (-0.20, 0.138, 0.118, +0.030),  # Hindquarters (+0.20 Z)
        (-0.06, 0.116, 0.102, +0.038),  # Athletic tucked waist (+0.06 Z)
        (+0.10, 0.156, 0.148, +0.005),  # Deep barrel ribcage (-0.10 Z)
        (+0.22, 0.146, 0.136, +0.018),  # Broad muscular chest (-0.22 Z)
        (+0.28, 0.102, 0.098, +0.042),  # Sternum / neck base (-0.28 Z)
    ]
    segs = 10
    rings: List[List[Vec3]] = []
    for z_fwd, rx, ry, cy_off in spine_profile:
        ring: List[Vec3] = []
        # Viewed from -Z looking +Z or lofted along -Z: build in standard (x, y_loft, z_local) then rotate -90 X
        for i in range(segs):
            ang = (2.0 * math.pi * i) / segs
            ca, sa = math.cos(ang), math.sin(ang)
            ring.append((rx * ca, z_fwd, -(ry * sa) + cy_off))
        rings.append(ring)
    torso.add_loft(rings, "dog_coat_dark", cap_bottom=True, cap_top=True, xform=mat4_rot_x(math.radians(-90.0)))

    # Proud Doberman rust-tan chest shield markings (-Z sternum) & under-tail patch
    chest_xf = mat4_trs(pos=(0.0, 0.015, -0.255), rot_deg=(22.0, 0.0, 0.0))
    torso.add_cylinder(0.088, 0.072, 0.055, "dog_rust_tan", segments=8, base_center=(0.0, -0.025, 0.0), scale_xz=(1.18, 0.55), xform=chest_xf)
    # Muscular neck pillar rising from chest toward DogHead
    neck_xf = mat4_trs(pos=(0.0, 0.06, -0.22), rot_deg=(-36.0, 0.0, 0.0))
    torso.add_cylinder(0.108, 0.086, 0.19, "dog_coat_dark", segments=10, base_center=(0.0, 0.0, 0.0), scale_xz=(0.94, 1.06), xform=neck_xf)
    t_idx = scene.add_node("DogTorso", mesh=torso, translation=(0.0, 0.42, 0.0))

    # 2. Spiked Collar around neck (child of DogTorso)
    collar = MeshBuilder("CollarMesh")
    col_xf = mat4_rot_x(math.radians(-36.0))
    collar.add_cylinder(0.104, 0.098, 0.048, "cloth_crimson", segments=10, base_center=(0.0, -0.024, 0.0), scale_xz=(0.98, 1.06), xform=col_xf)
    collar.add_torus(0.102, 0.010, "rubber_black", center=(0.0, 0.0, 0.0), major_segs=10, minor_segs=5, xform=col_xf)
    # 7 gleaming chrome spikes radiating outward + gold ID tag under throat
    for s_ang in (-135.0, -90.0, -45.0, 0.0, +45.0, +90.0, +135.0):
        rad = math.radians(s_ang)
        sx_p = 0.098 * math.sin(rad)
        sz_p = 0.104 * math.cos(rad)
        # Point spike outward in neck plane (avoid pointing straight into throat at 180 deg; put gold tag at 180)
        sp_local = mat4_mul(
            col_xf,
            mat4_trs(pos=(sx_p, 0.0, sz_p), rot_deg=(90.0, s_ang, 0.0)),
        )
        collar.add_cylinder(0.015, 0.002, 0.046, "steel_bright", segments=6, base_center=(0.0, 0.0, 0.0), xform=sp_local)
    tag_xf = mat4_mul(col_xf, mat4_trs(pos=(0.0, -0.020, -0.112), rot_deg=(18.0, 0.0, 0.0)))
    collar.add_box((0.032, 0.036, 0.010), "gold_shiny", center=(0.0, 0.0, 0.0), xform=tag_xf)
    scene.add_node("Collar", mesh=collar, parent=t_idx, translation=(0.0, 0.15, -0.265))

    # 3. Sculpted DogHead with upper snout, cropped alert ears, rust-tan brows, and glowing amber eyes
    head = MeshBuilder("DogHeadMesh")
    # Faceted cranium skull
    head.add_tapered_box((0.155, 0.165), (0.132, 0.145), 0.125, "dog_coat_dark", base_center=(0.0, -0.035, -0.035))
    # Sculpted tapered upper muzzle / snout extending along -Z + rust-tan cheek trim + wet black nose
    snout_xf = mat4_trs(pos=(0.0, 0.012, -0.105), rot_deg=(-90.0, 0.0, 0.0))
    head.add_tapered_box((0.104, 0.076), (0.074, 0.058), 0.145, "dog_coat_dark", base_center=(0.0, 0.0, 0.0), xform=snout_xf)
    head.add_box((0.082, 0.026, 0.135), "dog_rust_tan", center=(0.0, -0.016, -0.170))
    head.add_tapered_box((0.048, 0.036), (0.038, 0.028), 0.024, "eye_pupil", base_center=(0.0, 0.022, -0.254))
    # Upper white canine fangs tucked under upper lip
    for sx in (-1, +1):
        u_fang_xf = mat4_trs(pos=(0.030 * sx, -0.022, -0.215), rot_deg=(180.0, 0.0, 0.0))
        head.add_cylinder(0.008, 0.0015, 0.026, "paper_white", segments=5, base_center=(0.0, 0.0, 0.0), xform=u_fang_xf)
    # Cropped pointed Doberman ears + rust-tan inner ear hollows + fierce glowing amber eyes + rust eyebrow pips
    for sx in (-1, +1):
        ear_xf = mat4_trs(pos=(0.056 * sx, 0.082, +0.005), rot_deg=(-8.0, 0.0, -11.0 * sx))
        head.add_tapered_box((0.044, 0.052), (0.010, 0.014), 0.125, "dog_coat_dark", base_center=(0.0, 0.0, 0.0), xform=ear_xf)
        head.add_tapered_box((0.024, 0.012), (0.006, 0.005), 0.088, "dog_rust_tan", base_center=(0.0, 0.012, -0.022), xform=ear_xf)
        # Fierce slanted glowing amber eye + rust-tan Doberman brow mark above eye
        eye_xf = mat4_trs(pos=(0.048 * sx, 0.046, -0.112), rot_deg=(0.0, -14.0 * sx, -16.0 * sx))
        head.add_box((0.030, 0.016, 0.016), "emissive_amber", center=(0.0, 0.0, 0.0), xform=eye_xf)
        head.add_box((0.024, 0.012, 0.014), "dog_rust_tan", center=(0.044 * sx, 0.066, -0.108))
    h_idx = scene.add_node("DogHead", mesh=head, parent=t_idx, translation=(0.0, 0.215, -0.305))

    # 4. Hinged Jaw (child of DogHead at jaw hinge so rotating Jaw.rotation.x negative opens mouth!)
    jaw = MeshBuilder("DogJawMesh")
    jaw_xf = mat4_trs(pos=(0.0, 0.0, 0.0), rot_deg=(-90.0, 0.0, 0.0))
    jaw.add_tapered_box((0.086, 0.040), (0.062, 0.028), 0.145, "dog_coat_dark", base_center=(0.0, 0.0, 0.0), xform=jaw_xf)
    jaw.add_box((0.068, 0.018, 0.125), "dog_rust_tan", center=(0.0, -0.012, -0.072))
    jaw.add_box((0.042, 0.010, 0.105), "cloth_crimson", center=(0.0, +0.012, -0.075))
    for sx in (-1, +1):
        jaw.add_cylinder(0.0075, 0.0015, 0.024, "paper_white", segments=5, base_center=(0.024 * sx, +0.012, -0.122))
    scene.add_node("Jaw", mesh=jaw, parent=h_idx, translation=(0.0, -0.036, -0.092))

    # 5. Articulated 4 Legs (reaching exact world Y=0.00 from DogTorso Y=0.42) & wagging Tail
    scene.add_node("LegFL", mesh=_build_dog_leg(is_front=True), parent=t_idx, translation=(-0.115, +0.01, -0.185))
    scene.add_node("LegFR", mesh=_build_dog_leg(is_front=True), parent=t_idx, translation=(+0.115, +0.01, -0.185))
    scene.add_node("LegRL", mesh=_build_dog_leg(is_front=False), parent=t_idx, translation=(-0.120, +0.02, +0.205))
    scene.add_node("LegRR", mesh=_build_dog_leg(is_front=False), parent=t_idx, translation=(+0.120, +0.02, +0.205))

    tail = MeshBuilder("DogTailMesh")
    t1_xf = mat4_trs(pos=(0.0, 0.0, 0.0), rot_deg=(48.0, 0.0, 0.0))
    tail.add_cylinder(0.026, 0.018, 0.14, "dog_coat_dark", segments=7, base_center=(0.0, 0.0, 0.0), xform=t1_xf)
    t2_xf = mat4_trs(pos=(0.0, 0.092, +0.102), rot_deg=(28.0, 0.0, 0.0))
    tail.add_cylinder(0.018, 0.008, 0.10, "dog_coat_dark", segments=7, base_center=(0.0, 0.0, 0.0), xform=t2_xf)
    scene.add_node("Tail", mesh=tail, parent=t_idx, translation=(0.0, +0.095, +0.265))

    return scene.save(out_path)


def gen_tool_sleep_meat(out_path: Path) -> int:
    """
    tools/sleep_meat.glb
    Juicy faceted T-bone steak bait with seared crust, fat cap, ivory T-bone,
    and subtle green sedative herb flecks:
    Nodes: SteakMeat, BoneT.
    """
    scene = GLTFSceneBuilder("ToolSleepMeat")

    meat = MeshBuilder("SteakMeatMesh")
    # Outer seared brown crust + creamy fat rim + juicy crimson strip-loin (-X) & tenderloin (+X) lobes
    meat.add_cylinder(
        0.132,
        0.126,
        0.046,
        "steak_sear",
        segments=12,
        base_center=(-0.012, -0.023, 0.0),
        scale_xz=(1.08, 0.76),
    )
    # Creamy marbled fat cap crescent along outer -X/-Z curve
    meat.add_cylinder(
        0.068,
        0.064,
        0.044,
        "cloth_civ_cream",
        segments=10,
        base_center=(-0.082, -0.022, -0.022),
        scale_xz=(0.95, 0.88),
    )
    # Main crimson strip-loin meat cut (-X side of T-bone) & tenderloin filet lobe (+X side of T-bone)
    meat.add_cylinder(
        0.088,
        0.084,
        0.050,
        "steak_crimson",
        segments=10,
        base_center=(-0.048, -0.025, +0.004),
        scale_xz=(0.98, 0.84),
    )
    meat.add_cylinder(
        0.064,
        0.060,
        0.050,
        "steak_crimson",
        segments=10,
        base_center=(+0.058, -0.025, +0.008),
        scale_xz=(0.92, 0.82),
    )
    # Diagonal sear grill marks across top face
    for gz in (-0.038, +0.018):
        g_xf = mat4_trs(pos=(-0.015, +0.0255, gz), rot_deg=(0.0, 28.0, 0.0))
        meat.add_box((0.165, 0.004, 0.012), "steak_sear", center=(0.0, 0.0, 0.0), xform=g_xf)
    # Subtle green sedative herb flecks dusted on both top & bottom faces
    herb_spots = [
        ((-0.062, +0.026, -0.018), 18.0, "foliage_bright"),
        ((-0.035, +0.026, +0.032), -32.0, "emissive_green"),
        ((+0.052, +0.026, -0.012), 41.0, "foliage_bright"),
        ((+0.068, +0.026, +0.026), -15.0, "emissive_green"),
        ((-0.082, +0.026, +0.014), 55.0, "foliage_mid"),
        ((-0.045, -0.026, +0.010), 22.0, "foliage_bright"),
        ((+0.055, -0.026, +0.005), -28.0, "emissive_green"),
    ]
    for hpos, hyaw, hmat in herb_spots:
        h_xf = mat4_trs(pos=hpos, rot_deg=(0.0, hyaw, 0.0))
        meat.add_box((0.020, 0.005, 0.011), hmat, center=(0.0, 0.0, 0.0), xform=h_xf)
    m_idx = scene.add_node("SteakMeat", mesh=meat)

    # Crisp ivory-white T-shaped bone bisecting the two meat lobes + marrow medallion
    bone = MeshBuilder("BoneTMesh")
    # T-crossbar along X near -Z top edge + central vertical bone spine along +Z
    bone.add_box((0.235, 0.054, 0.022), "paper_white", center=(0.005, 0.0, -0.068))
    bone.add_tapered_box(
        (0.024, 0.168),
        (0.020, 0.162),
        0.054,
        "paper_white",
        base_center=(+0.010, -0.027, +0.008),
    )
    # Round bone marrow knuckle medallion at the T-junction
    bone.add_cylinder(0.026, 0.026, 0.055, "paper_white", segments=10, base_center=(+0.010, -0.0275, -0.068))
    bone.add_cylinder(0.014, 0.014, 0.057, "steak_sear", segments=8, base_center=(+0.010, -0.0285, -0.068))
    scene.add_node("BoneT", mesh=bone, parent=m_idx)

    return scene.save(out_path)


def gen_prop_laser_emitter(out_path: Path) -> int:
    """
    props/laser_emitter.glb
    Brushed-gunmetal wall security laser projector (wall backplate at +Z/origin,
    armored projector barrel & glowing RedLens aiming forward along -Z):
    Nodes: EmitterHousing, RedLens.
    """
    scene = GLTFSceneBuilder("LaserEmitter")

    housing = MeshBuilder("EmitterHousingMesh")
    fwd_xf = mat4_rot_x(math.radians(-90.0))  # +Y in local cylinder -> -Z forward!
    # Beveled octagonal gunmetal wall mounting flange (z=+0.015..-0.015) + 4 chrome corner hex bolts
    housing.add_cylinder(0.096, 0.084, 0.030, "gunmetal", segments=8, base_center=(0.0, -0.015, 0.0), xform=fwd_xf)
    for bx in (-0.056, +0.056):
        for by in (-0.056, +0.056):
            b_xf = mat4_trs(pos=(bx, by, -0.012), rot_deg=(-90.0, 0.0, 0.0))
            housing.add_cylinder(0.009, 0.009, 0.012, "steel_bright", segments=6, base_center=(0.0, 0.0, 0.0), xform=b_xf)
    # Yellow/black laser hazard warning badge on top of flange + armored copper power conduit stub
    housing.add_box((0.068, 0.022, 0.010), "ziptie_yellow", center=(0.0, +0.056, -0.016))
    housing.add_box((0.052, 0.007, 0.012), "rubber_black", center=(0.0, +0.056, -0.017))
    housing.add_cylinder(0.014, 0.014, 0.075, "copper_metallic", segments=8, base_center=(0.0, -0.115, -0.002))
    # Finned brushed-gunmetal optical projector barrel extending along -Z (z=-0.015..-0.125)
    housing.add_cylinder(0.064, 0.058, 0.095, "safe_steel", segments=12, base_center=(0.0, 0.015, 0.0), xform=fwd_xf)
    for fin_y in (0.034, 0.058, 0.082):
        housing.add_cylinder(0.072, 0.072, 0.010, "gunmetal", segments=12, base_center=(0.0, fin_y, 0.0), xform=fwd_xf)
    # Front protective aperture hood shroud (z=-0.110..-0.132)
    housing.add_cylinder(0.058, 0.052, 0.022, "rubber_black", segments=12, base_center=(0.0, 0.110, 0.0), xform=fwd_xf)
    housing.add_torus(0.052, 0.007, "gunmetal", center=(0.0, 0.130, 0.0), major_segs=12, minor_segs=5, xform=fwd_xf)
    e_idx = scene.add_node("EmitterHousing", mesh=housing)

    # Glowing ruby-red collimating laser emitter lens at front aperture (z=-0.126..-0.142)
    lens = MeshBuilder("RedLensMesh")
    lens.add_cylinder(0.038, 0.034, 0.012, "emissive_red", segments=12, base_center=(0.0, 0.122, 0.0), xform=fwd_xf)
    lens.add_uv_sphere(0.026, "emissive_red", center=(0.0, 0.0, -0.134), segments=10, rings_count=6, scale=(1.0, 1.0, 0.55))
    scene.add_node("RedLens", mesh=lens, parent=e_idx)

    return scene.save(out_path)


# =============================================================================
# 6F. Wave C2 Championship Finale Models: Tactical Duffle, Cyber-Decoder & Police Interceptor (3 Models)
# =============================================================================

def gen_tool_tactical_duffle(out_path: Path) -> int:
    """
    tools/tactical_duffle.glb
    Heavy canvas 4-slot heist tactical duffle bag (grounded at Y=0.0, front pockets facing -Z):
    Nodes: BagBody, ZipperTrack, ShoulderStrap.
    """
    scene = GLTFSceneBuilder("ToolTacticalDuffle")

    body = MeshBuilder("BagBodyMesh")
    # 4 rubberized waterproof skid pads resting flush at Y=0.000 + reinforced bottom tub
    for fx in (-0.18, +0.18):
        for fz in (-0.085, +0.085):
            body.add_box((0.085, 0.014, 0.055), "rubber_black", center=(fx, 0.007, fz))
    body.add_tapered_box((0.48, 0.25), (0.52, 0.27), 0.055, "rubber_black", base_center=(0.0, 0.012, 0.0))
    # Sculpted 10-sided horizontal barrel canvas body along X (x=-0.25..+0.25, y=0.02..0.28)
    barrel_xf = mat4_trs(pos=(-0.25, 0.15, 0.0), rot_deg=(0.0, 0.0, -90.0))
    body.add_cylinder(
        0.135,
        0.135,
        0.50,
        "kevlar_olive",
        segments=10,
        base_center=(0.0, 0.0, 0.0),
        scale_xz=(0.96, 1.04),
        xform=barrel_xf,
    )
    # Reinforced dark-canvas domed end pockets at x=-0.25 and x=+0.25
    for sx in (-1, +1):
        cap_xf = mat4_trs(pos=(0.245 * sx, 0.15, 0.0), rot_deg=(0.0, 0.0, -90.0 * sx))
        body.add_cylinder(0.128, 0.098, 0.042, "cloth_dark", segments=10, base_center=(0.0, 0.0, 0.0), xform=cap_xf)
    # Twin front (-Z) tactical MOLLE loot pouches + brass quick-release buckles
    for px in (-0.115, +0.115):
        body.add_tapered_box(
            (0.155, 0.046),
            (0.145, 0.038),
            0.125,
            "cloth_dark",
            base_center=(px, 0.068, -0.142),
        )
        body.add_box((0.032, 0.038, 0.016), "gold_shiny", center=(px, 0.135, -0.165))
    b_idx = scene.add_node("BagBody", mesh=body)

    # Heavy dual-rail top zipper seam & twin brass/crimson pull-tab sliders along crown
    zip_mb = MeshBuilder("ZipperTrackMesh")
    zip_mb.add_box((0.46, 0.016, 0.036), "gunmetal", center=(0.0, 0.278, 0.0))
    zip_mb.add_box((0.44, 0.008, 0.012), "steel_bright", center=(0.0, 0.287, 0.0))
    for zx in (-0.038, +0.038):
        zip_mb.add_box((0.030, 0.018, 0.024), "gold_shiny", center=(zx, 0.292, 0.0))
        tab_xf = mat4_trs(pos=(zx, 0.292, -0.022), rot_deg=(24.0, 0.0, 0.0))
        zip_mb.add_box((0.014, 0.008, 0.036), "cloth_crimson", center=(0.0, 0.0, 0.0), xform=tab_xf)
    scene.add_node("ZipperTrack", mesh=zip_mb, parent=b_idx)

    # Wrap-around heavy nylon carry handles + Velcro top grip + brass D-rings & shoulder sling
    strap = MeshBuilder("ShoulderStrapMesh")
    for hx in (-0.115, +0.115):
        strap.add_box((0.038, 0.21, 0.286), "rubber_black", center=(hx, 0.155, 0.0))
    # Arched carry handle loops meeting at padded top grip (y=0.335)
    for sx in (-1, +1):
        arch_xf = mat4_trs(pos=(0.065 * sx, 0.295, 0.0), rot_deg=(0.0, 0.0, 32.0 * sx))
        strap.add_box((0.125, 0.014, 0.034), "rubber_black", center=(0.0, 0.0, 0.0), xform=arch_xf)
    strap.add_cylinder(
        0.024,
        0.024,
        0.13,
        "cloth_dark",
        segments=8,
        base_center=(0.0, 0.0, 0.0),
        xform=mat4_trs(pos=(-0.065, 0.332, 0.0), rot_deg=(0.0, 0.0, -90.0)),
    )
    # Brass D-rings at both ends + draped padded shoulder strap across -Z front flank
    for sx in (-1, +1):
        d_xf = mat4_trs(pos=(0.272 * sx, 0.185, 0.0), rot_deg=(90.0, 0.0, 0.0))
        strap.add_torus(0.024, 0.006, "gold_shiny", center=(0.0, 0.0, 0.0), major_segs=8, minor_segs=5, xform=d_xf)
        sl_xf = mat4_trs(pos=(0.165 * sx, 0.145, -0.105), rot_deg=(28.0, -18.0 * sx, -22.0 * sx))
        strap.add_box((0.22, 0.012, 0.038), "rubber_black", center=(0.0, 0.0, 0.0), xform=sl_xf)
    pad_xf = mat4_trs(pos=(0.0, 0.112, -0.152), rot_deg=(18.0, 0.0, 0.0))
    strap.add_box((0.18, 0.022, 0.052), "kevlar_olive", center=(0.0, 0.0, 0.0), xform=pad_xf)
    scene.add_node("ShoulderStrap", mesh=strap, parent=b_idx)

    return scene.save(out_path)


def gen_prop_cyber_decoder_station(out_path: Path) -> int:
    """
    props/cyber_decoder_station.glb
    Grounded Hideout Cyber-Decoder workbench (base at Y=0.0, operator front -Z matching repair_workbench.glb,
    controlled non-blooming phosphor CRT oscilloscope & NFC/RFID induction pad):
    Nodes: DecoderDesk, OscilloscopeRig, InductionPad, StatusArray.
    """
    scene = GLTFSceneBuilder("CyberDecoderStation")

    desk = MeshBuilder("DecoderDeskMesh")
    # 4 heavy industrial steel legs grounded at Y=0.000 + rubber leveling feet
    for lx in (-0.70, +0.70):
        for lz in (-0.33, +0.33):
            desk.add_box((0.085, 0.024, 0.085), "rubber_black", center=(lx, 0.012, lz))
            desk.add_box((0.065, 0.78, 0.065), "gunmetal", center=(lx, 0.402, lz))
    # Lower equipment rack shelf + rackmount crypto-decryptor server chassis & copper busbars
    desk.add_box((1.42, 0.035, 0.66), "safe_steel", center=(0.0, 0.22, 0.0))
    desk.add_box((0.66, 0.18, 0.46), "cloth_dark", center=(-0.30, 0.328, +0.02))
    desk.add_box((0.60, 0.022, 0.015), "phosphor_cyan_soft", center=(-0.30, 0.365, -0.215))
    desk.add_box((0.42, 0.15, 0.38), "gunmetal", center=(+0.36, 0.313, +0.04))
    desk.add_cylinder(
        0.014,
        0.014,
        0.52,
        "copper_metallic",
        segments=8,
        base_center=(0.0, 0.0, 0.0),
        xform=mat4_trs(pos=(+0.62, 0.24, +0.26), rot_deg=(0.0, 0.0, 0.0)),
    )
    # Anti-static dark ESD tabletop (y=0.79..0.84) with bright steel front bezel & rear (+Z) riser uprights
    desk.add_box((1.54, 0.052, 0.78), "cloth_dark", center=(0.0, 0.814, 0.0))
    desk.add_box((1.56, 0.028, 0.80), "steel_bright", center=(0.0, 0.795, 0.0))
    for lx in (-0.70, +0.70):
        desk.add_box((0.055, 0.62, 0.055), "gunmetal", center=(lx, 1.14, +0.34))
    desk.add_box((1.44, 0.46, 0.035), "safe_steel", center=(0.0, 1.14, +0.34))
    d_idx = scene.add_node("DecoderDesk", mesh=desk)

    # Angled CRT frequency/parity OscilloscopeRig on left-center (-X, facing -Z) with controlled phosphor!
    osc = MeshBuilder("OscilloscopeRigMesh")
    osc_xf = mat4_trs(pos=(-0.34, 1.02, +0.13), rot_deg=(8.0, 12.0, 0.0))
    osc.add_tapered_box((0.58, 0.36), (0.54, 0.32), 0.34, "gunmetal", base_center=(0.0, -0.17, 0.0), xform=osc_xf)
    # Deep anti-glare CRT hood + dark glass backing + controlled non-blooming phosphor waveform trace
    osc.add_box((0.36, 0.24, 0.032), "rubber_black", center=(-0.07, +0.02, -0.175), xform=osc_xf)
    osc.add_box((0.32, 0.20, 0.012), "glass_dark", center=(-0.07, +0.02, -0.188), xform=osc_xf)
    osc.add_box((0.29, 0.17, 0.008), "phosphor_cyan_soft", center=(-0.07, +0.02, -0.194), xform=osc_xf)
    # Crisp dark grid lines & soft phosphor-green sine steps across CRT face (zero white blowout!)
    osc.add_box((0.27, 0.010, 0.006), "glass_dark", center=(-0.07, +0.06, -0.198), xform=osc_xf)
    osc.add_box((0.27, 0.010, 0.006), "glass_dark", center=(-0.07, -0.02, -0.198), xform=osc_xf)
    osc.add_box((0.24, 0.018, 0.007), "phosphor_green_soft", center=(-0.07, +0.02, -0.199), xform=osc_xf)
    # 3 rotary frequency tuning dials on right side of oscilloscope front panel
    for dy, dmat in ((+0.08, "gold_shiny"), (0.00, "steel_bright"), (-0.08, "gold_shiny")):
        k_xf = mat4_mul(osc_xf, mat4_trs(pos=(+0.19, dy, -0.175), rot_deg=(-90.0, 0.0, 0.0)))
        osc.add_cylinder(0.026, 0.022, 0.026, dmat, segments=10, base_center=(0.0, 0.0, 0.0), xform=k_xf)
    scene.add_node("OscilloscopeRig", mesh=osc, parent=d_idx)

    # Contactless RFID/NFC card & laptop InductionPad on right-front tabletop (+X, -Z) + holo scanner arm
    pad = MeshBuilder("InductionPadMesh")
    pad.add_cylinder(0.32, 0.30, 0.028, "gunmetal", segments=8, base_center=(+0.30, 0.84, -0.06), scale_xz=(1.15, 0.88))
    pad.add_cylinder(0.27, 0.27, 0.010, "glass_dark", segments=8, base_center=(+0.30, 0.866, -0.06), scale_xz=(1.12, 0.85))
    pad.add_torus(0.19, 0.010, "copper_metallic", center=(+0.30, 0.874, -0.06), major_segs=12, minor_segs=5)
    pad.add_torus(0.11, 0.008, "phosphor_cyan_soft", center=(+0.30, 0.876, -0.06), major_segs=12, minor_segs=5)
    # Articulated laser/RFID reader arm arching over InductionPad
    arm_xf = mat4_trs(pos=(+0.56, 0.85, +0.16), rot_deg=(-26.0, -24.0, 12.0))
    pad.add_cylinder(0.018, 0.015, 0.34, "steel_bright", segments=8, base_center=(0.0, 0.0, 0.0), xform=arm_xf)
    head_xf = mat4_trs(pos=(+0.41, 1.13, +0.01), rot_deg=(24.0, 0.0, 0.0))
    pad.add_tapered_box((0.15, 0.11), (0.12, 0.08), 0.036, "gunmetal", base_center=(0.0, 0.0, 0.0), xform=head_xf)
    pad.add_box((0.11, 0.008, 0.055), "phosphor_cyan_soft", center=(0.0, -0.003, 0.0), xform=head_xf)
    scene.add_node("InductionPad", mesh=pad, parent=d_idx)

    # Rear StatusArray header bar (+Z riser facing -Z) with 3 parity lock stage modules & twin UHF antennas
    stat = MeshBuilder("StatusArrayMesh")
    stat.add_box((1.36, 0.14, 0.055), "gunmetal", center=(0.0, 1.38, +0.32))
    stage_specs = [
        (-0.38, "phosphor_cyan_soft"),
        (0.00, "phosphor_green_soft"),
        (+0.38, "ziptie_yellow"),
    ]
    for sx_pos, smat in stage_specs:
        stat.add_box((0.28, 0.068, 0.018), "rubber_black", center=(sx_pos, 1.38, +0.288))
        stat.add_box((0.24, 0.042, 0.014), smat, center=(sx_pos, 1.38, +0.280))
    for side in (-1, +1):
        ant_xf = mat4_trs(pos=(0.64 * side, 1.44, +0.32), rot_deg=(0.0, 0.0, -10.0 * side))
        stat.add_cylinder(0.010, 0.006, 0.24, "steel_bright", segments=6, base_center=(0.0, 0.0, 0.0), xform=ant_xf)
        stat.add_uv_sphere(0.014, "emissive_amber", center=(0.0, 0.245, 0.0), segments=6, rings_count=4, xform=ant_xf)
    scene.add_node("StatusArray", mesh=stat, parent=d_idx)

    return scene.save(out_path)


def gen_prop_police_interceptor(out_path: Path) -> int:
    """
    props/police_interceptor.glb
    Black-and-white low-poly Police Pursuit Interceptor sedan (front -Z, wheels touching Y=0.0):
    Nodes: InterceptorBody, LightbarRedBlue, PushBar, WheelFL, WheelFR, WheelRL, WheelRR.
    """
    scene = GLTFSceneBuilder("PoliceInterceptor")

    body = MeshBuilder("InterceptorBodyMesh")
    # High-contrast black-and-white 3-section pursuit chassis (black nose -Z, white doors center, black trunk +Z)
    body.add_tapered_box((1.86, 1.46), (1.80, 1.42), 0.54, "dog_coat_dark", base_center=(0.0, 0.30, -1.46))
    body.add_tapered_box((1.88, 1.50), (1.84, 1.48), 0.56, "appliance_white", base_center=(0.0, 0.30, +0.01))
    body.add_tapered_box((1.86, 1.44), (1.80, 1.38), 0.54, "dog_coat_dark", base_center=(0.0, 0.30, +1.47))
    # Crisp white cabin greenhouse + dark tinted ballistic windows
    body.add_tapered_box((1.70, 2.18), (1.44, 1.56), 0.54, "appliance_white", base_center=(0.0, 0.85, +0.06))
    body.add_tapered_box((1.54, 2.22), (1.32, 1.60), 0.44, "glass_dark", base_center=(0.0, 0.87, +0.06))
    body.add_tapered_box((1.72, 2.04), (1.46, 1.48), 0.44, "glass_dark", base_center=(0.0, 0.87, +0.06))
    # Navy police door stripe + gold sheriff shield badges on left/right front doors + A-pillar searchlight
    for sx in (-1, +1):
        body.add_box((0.024, 0.11, 1.42), "cloth_police_navy", center=(0.935 * sx, 0.56, +0.01))
        sh_xf = mat4_trs(pos=(0.945 * sx, 0.60, -0.34), rot_deg=(0.0, 0.0, -90.0 * sx))
        body.add_cylinder(0.075, 0.075, 0.014, "gold_shiny", segments=6, base_center=(0.0, 0.0, 0.0), xform=sh_xf)
        # Side mirrors & driver A-pillar pursuit spotlight
        body.add_box((0.13, 0.10, 0.08), "rubber_black", center=(0.96 * sx, 0.94, -0.78))
    spot_xf = mat4_trs(pos=(-0.86, 1.04, -0.84), rot_deg=(-90.0, 0.0, 0.0))
    body.add_cylinder(0.052, 0.046, 0.09, "gunmetal", segments=8, base_center=(0.0, 0.0, 0.0), xform=spot_xf)
    body.add_cylinder(0.040, 0.040, 0.012, "emissive_headlight", segments=8, base_center=(0.0, 0.088, 0.0), xform=spot_xf)
    # Front/rear heavy bumpers, honeycomb grille, fierce headlights (-Z), & crimson brake lights + exhausts (+Z)
    body.add_box((1.90, 0.17, 0.14), "rubber_black", center=(0.0, 0.34, -2.20))
    body.add_box((1.90, 0.17, 0.14), "rubber_black", center=(0.0, 0.34, +2.20))
    body.add_box((0.92, 0.24, 0.05), "gunmetal", center=(0.0, 0.56, -2.18))
    for sx in (-1, +1):
        body.add_box((0.32, 0.13, 0.05), "emissive_headlight", center=(0.66 * sx, 0.62, -2.18))
        body.add_box((0.14, 0.08, 0.05), "emissive_amber", center=(0.82 * sx, 0.48, -2.18))
        body.add_box((0.38, 0.14, 0.05), "emissive_red", center=(0.64 * sx, 0.64, +2.18))
        ex_xf = mat4_trs(pos=(0.54 * sx, 0.25, +2.22), rot_deg=(90.0, 0.0, 0.0))
        body.add_cylinder(0.036, 0.036, 0.12, "steel_bright", segments=8, base_center=(0.0, 0.0, 0.0), xform=ex_xf)
    i_idx = scene.add_node("InterceptorBody", mesh=body)

    # Roof-mounted V-profile red/blue Police emergency lightbar
    lbar = MeshBuilder("LightbarRedBlueMesh")
    for sx in (-1, +1):
        lbar.add_box((0.08, 0.055, 0.16), "rubber_black", center=(0.58 * sx, 1.41, -0.02))
    lbar.add_box((0.22, 0.075, 0.22), "gunmetal", center=(0.0, 1.455, -0.04))
    lbar.add_box((0.16, 0.050, 0.23), "emissive_headlight", center=(0.0, 1.458, -0.045))
    red_xf = mat4_trs(pos=(-0.38, 1.458, -0.02), rot_deg=(0.0, +7.0, 0.0))
    blue_xf = mat4_trs(pos=(+0.38, 1.458, -0.02), rot_deg=(0.0, -7.0, 0.0))
    lbar.add_box((0.54, 0.072, 0.19), "emissive_red", center=(0.0, 0.0, 0.0), xform=red_xf)
    lbar.add_box((0.54, 0.072, 0.19), "emissive_police_blue", center=(0.0, 0.0, 0.0), xform=blue_xf)
    scene.add_node("LightbarRedBlue", mesh=lbar, parent=i_idx)

    # Heavy tubular PIT-maneuver ram PushBar mounted across -Z front bumper
    push = MeshBuilder("PushBarMesh")
    for sx in (-1, +1):
        push.add_box((0.068, 0.50, 0.14), "rubber_black", center=(0.44 * sx, 0.50, -2.29))
        push.add_box((0.052, 0.46, 0.04), "cast_iron", center=(0.44 * sx, 0.50, -2.35))
    for by in (0.38, 0.64):
        bar_xf = mat4_trs(pos=(-0.54, by, -2.33), rot_deg=(0.0, 0.0, -90.0))
        push.add_cylinder(0.026, 0.026, 1.08, "cast_iron", segments=8, base_center=(0.0, 0.0, 0.0), xform=bar_xf)
    for sx in (-1, +1):
        guard_xf = mat4_trs(pos=(0.44 * sx, 0.58, -2.31), rot_deg=(0.0, 0.0, -90.0 * sx))
        push.add_cylinder(0.018, 0.018, 0.36, "cast_iron", segments=8, base_center=(0.0, 0.0, 0.0), xform=guard_xf)
    scene.add_node("PushBar", mesh=push, parent=i_idx)

    # 4 pursuit steelie wheels resting cleanly on Y=0.000
    for wname, wpos in [
        ("WheelFL", (-0.91, 0.33, -1.35)),
        ("WheelFR", (+0.91, 0.33, -1.35)),
        ("WheelRL", (-0.91, 0.33, +1.35)),
        ("WheelRR", (+0.91, 0.33, +1.35)),
    ]:
        scene.add_node(wname, mesh=_build_vehicle_wheel(0.33, 0.24, "steel_bright"), parent=i_idx, translation=wpos)

    return scene.save(out_path)


# =============================================================================
# 6G. Wave C3 Counterattack Models: Luxury Laptop, Armored Truck, Spike Strip & Bullion Crate (4 Models)
# =============================================================================

def gen_loot_luxury_laptop(out_path: Path) -> int:
    """
    loot/luxury_laptop.glb
    Sleek ultra-slim executive aluminum unibody laptop (grounded Y=0.0, open display facing -Z,
    ZERO radio antennas — distinct from hacker_deck.glb!):
    Nodes: LaptopChassis, LaptopScreen.
    """
    scene = GLTFSceneBuilder("LootLuxuryLaptop")

    chassis = MeshBuilder("LaptopChassisMesh")
    # 4 micro rubber desk pads resting flush at Y=0.000 + tapered CNC aluminum unibody palmrest
    for fx in (-0.135, +0.135):
        for fz in (-0.082, +0.082):
            chassis.add_cylinder(0.012, 0.012, 0.003, "rubber_black", segments=8, base_center=(fx, 0.0, fz))
    chassis.add_tapered_box((0.335, 0.225), (0.342, 0.232), 0.013, "aluminum_sleek", base_center=(0.0, 0.003, 0.0))
    # Recessed matte-black chiclet keyboard well (closer to +Z hinge) + glass force-touch trackpad (front -Z)
    chassis.add_box((0.285, 0.003, 0.105), "rubber_black", center=(0.0, 0.0165, +0.025))
    for rz in (-0.012, +0.012, +0.036, +0.060):
        chassis.add_box((0.268, 0.0025, 0.014), "cloth_dark", center=(0.0, 0.0185, rz))
    chassis.add_box((0.105, 0.002, 0.064), "safe_steel", center=(0.0, 0.0165, -0.068))
    # Subtle gold executive trim strip & central clutch barrel hinge at +Z
    chassis.add_box((0.052, 0.003, 0.008), "gold_shiny", center=(0.0, 0.016, -0.112))
    hinge_xf = mat4_trs(pos=(-0.12, 0.017, +0.108), rot_deg=(0.0, 0.0, -90.0))
    chassis.add_cylinder(0.006, 0.006, 0.24, "gunmetal", segments=8, base_center=(0.0, 0.0, 0.0), xform=hinge_xf)
    c_idx = scene.add_node("LaptopChassis", mesh=chassis)

    # Ultra-slim anodized aluminum lid angled open so crisp financial screen faces -Z (over keyboard!)
    scr = MeshBuilder("LaptopScreenMesh")
    lid_xf = mat4_trs(pos=(0.0, 0.018, +0.108), rot_deg=(18.0, 0.0, 0.0))
    scr.add_tapered_box((0.340, 0.009), (0.336, 0.007), 0.215, "aluminum_sleek", base_center=(0.0, 0.0, 0.0), xform=lid_xf)
    # Gold executive diamond emblem on outer +Z lid back
    scr.add_box((0.034, 0.034, 0.003), "gold_shiny", center=(0.0, 0.108, +0.005), xform=lid_xf)
    # Edge-to-edge dark glass bezel + controlled non-blooming encrypted portfolio screen facing -Z
    scr.add_box((0.318, 0.192, 0.003), "glass_dark", center=(0.0, 0.108, -0.0045), xform=lid_xf)
    scr.add_box((0.296, 0.170, 0.003), "phosphor_cyan_soft", center=(0.0, 0.108, -0.0062), xform=lid_xf)
    # Crisp dark encrypted ledger panels & gold VIP title bar (zero white blowout, zero antennas!)
    scr.add_box((0.275, 0.018, 0.0025), "gold_shiny", center=(0.0, 0.172, -0.0080), xform=lid_xf)
    scr.add_box((0.125, 0.115, 0.0025), "glass_dark", center=(-0.072, 0.095, -0.0080), xform=lid_xf)
    scr.add_box((0.125, 0.052, 0.0025), "glass_dark", center=(+0.072, 0.126, -0.0080), xform=lid_xf)
    scr.add_box((0.105, 0.016, 0.0028), "phosphor_green_soft", center=(+0.072, 0.062, -0.0082), xform=lid_xf)
    scene.add_node("LaptopScreen", mesh=scr, parent=c_idx)

    return scene.save(out_path)


def gen_prop_armored_truck(out_path: Path) -> int:
    """
    props/armored_truck.glb
    Heavy ballistic Bank Bullion Armored Convoy Truck (tires kissing Y=0.0, front cab & ram plow -Z,
    recessed rear bullion vault chamber & twin hinged bank doors at +Z):
    Nodes: TruckChassis, FrontRamBumper, RoofBeacon, VaultDoorLeft, VaultDoorRight,
           WheelFL, WheelFR, WheelRL, WheelRR.
    """
    scene = GLTFSceneBuilder("ArmoredTruck")

    chassis = MeshBuilder("TruckChassisMesh")
    # Heavy armored underframe & wheel-arch skirts (y=0.42..0.68, z=-2.65..+2.65)
    chassis.add_box((2.16, 0.24, 5.24), "cast_iron", center=(0.0, 0.54, 0.0))
    # Sloped ballistic front engine hood (-Z: z=-2.64..-1.52)
    chassis.add_tapered_box(
        (2.14, 1.12),
        (2.04, 1.04),
        0.74,
        "gunmetal",
        base_center=(0.0, 0.66, -2.08),
        top_offset=(0.0, +0.05),
    )
    # Armored forward crew cab (-Z: z=-1.56..-0.42, y=0.66..2.46) + sloped armored windshield visor
    chassis.add_tapered_box((2.20, 1.16), (2.08, 1.06), 1.78, "van_navy", base_center=(0.0, 0.66, -0.98))
    ws_xf = mat4_trs(pos=(0.0, 1.84, -1.53), rot_deg=(18.0, 0.0, 0.0))
    chassis.add_box((1.84, 0.52, 0.05), "gunmetal", center=(0.0, 0.0, 0.0), xform=ws_xf)
    for wx in (-0.46, +0.46):
        chassis.add_box((0.76, 0.36, 0.06), "glass_dark", center=(wx, 0.0, -0.01), xform=ws_xf)
    # Armored radiator louver grille + protected headlamps (-Z) & side gun-ports
    chassis.add_box((1.16, 0.44, 0.06), "cast_iron", center=(0.0, 1.02, -2.65))
    for gy in (0.88, 1.02, 1.16):
        chassis.add_box((1.04, 0.045, 0.08), "steel_bright", center=(0.0, gy, -2.66))
    for sx in (-1, +1):
        chassis.add_box((0.32, 0.18, 0.06), "emissive_headlight", center=(0.80 * sx, 1.06, -2.65))
        chassis.add_box((0.18, 0.10, 0.06), "phosphor_amber_soft", center=(0.86 * sx, 0.82, -2.65))
        chassis.add_box((0.08, 0.36, 0.54), "glass_dark", center=(1.08 * sx, 1.84, -0.98))
        chassis.add_box((0.14, 0.28, 0.10), "rubber_black", center=(1.16 * sx, 1.78, -1.36))

    # Hollow Recessed Rear Bullion Vault Box (z=-0.42..+2.62, open at +Z behind twin VaultDoors!)
    chassis.add_box((2.22, 1.88, 0.14), "van_navy", center=(0.0, 1.60, -0.36))  # Cab-to-vault steel bulkhead
    chassis.add_box((0.15, 1.88, 3.04), "van_navy", center=(-1.045, 1.60, +1.10))  # Left ballistic vault wall
    chassis.add_box((0.15, 1.88, 3.04), "van_navy", center=(+1.045, 1.60, +1.10))  # Right ballistic vault wall
    chassis.add_box((2.24, 0.16, 3.08), "gunmetal", center=(0.0, 2.50, +1.08))  # Sloped armored roof deck
    chassis.add_box((1.94, 0.06, 2.90), "safe_steel", center=(0.0, 0.69, +1.12))  # Diamond-plate vault floor
    # Gold bank bullion stripe + circular firing ports along both armored flanks + rear brake lights
    for sx in (-1, +1):
        chassis.add_box((0.035, 0.18, 2.86), "gold_shiny", center=(1.125 * sx, 1.54, +1.10))
        for pz in (+0.25, +1.15, +2.05):
            p_xf = mat4_trs(pos=(1.13 * sx, 1.88, pz), rot_deg=(0.0, 0.0, -90.0 * sx))
            chassis.add_cylinder(0.075, 0.075, 0.03, "gunmetal", segments=8, base_center=(0.0, 0.0, 0.0), xform=p_xf)
        chassis.add_box((0.16, 0.28, 0.06), "emissive_red", center=(1.04 * sx, 0.96, +2.63))
    chassis.add_box((2.26, 0.20, 0.18), "rubber_black", center=(0.0, 0.48, +2.68))  # Rear step bumper
    t_idx = scene.add_node("TruckChassis", mesh=chassis)

    # Heavy wedge-shaped cattle-catcher FrontRamBumper on -Z (z=-2.68..-2.94)
    ram = MeshBuilder("FrontRamBumperMesh")
    ram.add_tapered_box((2.24, 0.24), (2.10, 0.16), 0.52, "cast_iron", base_center=(0.0, 0.40, -2.78))
    ram.add_box((2.16, 0.10, 0.04), "ziptie_yellow", center=(0.0, 0.54, -2.90))
    for rx in (-0.72, 0.0, +0.72):
        ram.add_box((0.10, 0.62, 0.12), "rubber_black", center=(rx, 0.72, -2.84))
    scene.add_node("FrontRamBumper", mesh=ram, parent=t_idx)

    # Armored convoy RoofBeacon strobe bar on cab roof
    beacon = MeshBuilder("RoofBeaconMesh")
    beacon.add_box((1.16, 0.08, 0.24), "gunmetal", center=(0.0, 2.49, -0.96))
    for sx in (-1, +1):
        beacon.add_cylinder(0.11, 0.09, 0.12, "phosphor_amber_soft", segments=10, base_center=(0.42 * sx, 2.53, -0.96))
    scene.add_node("RoofBeacon", mesh=beacon, parent=t_idx)

    # Hinged Rear Bank Vault Doors (pivoted at outer edges x=+-0.97, y=1.56, z=+2.60)
    for side, dname in ((-1, "VaultDoorLeft"), (+1, "VaultDoorRight")):
        vdoor = MeshBuilder(f"{dname}Mesh")
        inward_x = -0.475 * side
        vdoor.add_box((0.94, 1.72, 0.08), "safe_steel", center=(inward_x, 0.0, 0.0))
        vdoor.add_box((0.82, 1.56, 0.03), "gunmetal", center=(inward_x, 0.0, +0.045))
        # Vertical chrome locking cam bar + heavy bank spin wheel on right door
        vdoor.add_cylinder(0.022, 0.022, 1.62, "steel_bright", segments=8, base_center=(inward_x * 1.65, -0.81, +0.065))
        if side > 0:
            whl_xf = mat4_trs(pos=(inward_x, +0.04, +0.075), rot_deg=(90.0, 0.0, 0.0))
            vdoor.add_torus(0.16, 0.020, "gold_shiny", center=(0.0, 0.0, 0.0), major_segs=12, minor_segs=6, xform=whl_xf)
            vdoor.add_cylinder(0.055, 0.050, 0.04, "gold_shiny", segments=10, base_center=(0.0, 0.0, 0.0), xform=whl_xf)
        scene.add_node(dname, mesh=vdoor, parent=t_idx, translation=(0.97 * side, 1.56, +2.60))

    # 4 heavy armored convoy wheels resting cleanly at Y=0.000 (radius=0.42 at y=0.42)
    for wname, wpos in [
        ("WheelFL", (-1.04, 0.42, -1.72)),
        ("WheelFR", (+1.04, 0.42, -1.72)),
        ("WheelRL", (-1.04, 0.42, +1.58)),
        ("WheelRR", (+1.04, 0.42, +1.58)),
    ]:
        scene.add_node(wname, mesh=_build_vehicle_wheel(0.42, 0.30, "gunmetal"), parent=t_idx, translation=wpos)

    return scene.save(out_path)


def gen_tool_spike_strip(out_path: Path) -> int:
    """
    tools/spike_strip.glb
    Deployable tactical accordion roadblock tire-shredder strip (grounded Y=0.0, spans X across lane, front -Z):
    Nodes: StripFrame, HollowSpikes.
    """
    scene = GLTFSceneBuilder("ToolSpikeStrip")

    frame = MeshBuilder("StripFrameMesh")
    # Rubber road-grip base strips grounded at Y=0.000 + scissor-lattice cast-iron & yellow hazard bars
    frame.add_box((1.66, 0.016, 0.22), "rubber_black", center=(0.0, 0.008, 0.0))
    for sx in (-0.82, +0.82):
        frame.add_box((0.08, 0.036, 0.24), "ziptie_yellow", center=(sx, 0.018, 0.0))
    # Criss-cross accordion scissor links along X
    for seg_i in range(8):
        cx = -0.70 + seg_i * 0.20
        for ang_y in (+26.0, -26.0):
            link_xf = mat4_trs(pos=(cx, 0.022, 0.0), rot_deg=(0.0, ang_y, 0.0))
            frame.add_box((0.23, 0.014, 0.028), "cast_iron", center=(0.0, 0.0, 0.0), xform=link_xf)
        if seg_i % 2 == 0:
            frame.add_box((0.12, 0.018, 0.036), "ziptie_yellow", center=(cx, 0.023, -0.095))
    # Tactical deployment pull-cord loop handle on -X end
    h_xf = mat4_trs(pos=(-0.91, 0.022, 0.0), rot_deg=(0.0, 0.0, 0.0))
    frame.add_torus(0.055, 0.010, "cloth_crimson", center=(0.0, 0.0, 0.0), major_segs=10, minor_segs=5, xform=h_xf)
    f_idx = scene.add_node("StripFrame", mesh=frame)

    # 16 hollow-fluted gleaming steel tire-puncture spikes in 2 staggered rows
    spikes = MeshBuilder("HollowSpikesMesh")
    for s_i in range(8):
        sx_a = -0.70 + s_i * 0.20
        for sz_off, tilt_x in ((-0.052, -8.0), (+0.052, +8.0)):
            sp_xf = mat4_trs(pos=(sx_a + (0.04 if sz_off > 0 else -0.04), 0.024, sz_off), rot_deg=(tilt_x, 0.0, 0.0))
            spikes.add_cylinder(0.013, 0.002, 0.068, "steel_bright", segments=6, base_center=(0.0, 0.0, 0.0), xform=sp_xf)
    scene.add_node("HollowSpikes", mesh=spikes, parent=f_idx)

    return scene.save(out_path)


def gen_loot_bullion_crate(out_path: Path) -> int:
    """
    loot/bullion_crate.glb
    Heavy two-handed $540 Federal Reserve Armored Bullion Crate (grounded Y=0.0, front clasps -Z,
    open armored display cradle revealing 6 gleaming 999.9 gold ingots):
    Nodes: CrateCase, GoldBars.
    """
    scene = GLTFSceneBuilder("LootBullionCrate")

    case = MeshBuilder("CrateCaseMesh")
    # 4 heavy corner steel skid bumpers resting at Y=0.000 + armored olive/gunmetal chest walls
    for cx in (-0.25, +0.25):
        for cz in (-0.17, +0.17):
            case.add_box((0.08, 0.24, 0.08), "gunmetal", center=(cx, 0.12, cz))
    case.add_tapered_box((0.56, 0.40), (0.58, 0.42), 0.18, "kevlar_olive", base_center=(0.0, 0.015, 0.0))
    # Raised armored perimeter rim + crimson velvet interior bullion liner bed (y=0.195)
    case.add_box((0.58, 0.055, 0.045), "gunmetal", center=(0.0, 0.215, -0.188))
    case.add_box((0.58, 0.055, 0.045), "gunmetal", center=(0.0, 0.215, +0.188))
    case.add_box((0.045, 0.055, 0.34), "gunmetal", center=(-0.268, 0.215, 0.0))
    case.add_box((0.045, 0.055, 0.34), "gunmetal", center=(+0.268, 0.215, 0.0))
    case.add_box((0.49, 0.016, 0.32), "cloth_crimson", center=(0.0, 0.196, 0.0))
    # Twin front (-Z) brass heavy clasps + crimson Federal Reserve seal + left/right folding carry handles
    for lx in (-0.15, +0.15):
        case.add_box((0.048, 0.068, 0.022), "gold_shiny", center=(lx, 0.155, -0.212))
    case.add_box((0.12, 0.048, 0.016), "cloth_crimson", center=(0.0, 0.125, -0.210))
    for sx in (-1, +1):
        h_xf = mat4_trs(pos=(0.295 * sx, 0.145, 0.0), rot_deg=(90.0, 0.0, 0.0))
        case.add_torus(0.052, 0.011, "steel_bright", center=(0.0, 0.0, 0.0), major_segs=8, minor_segs=5, xform=h_xf)
    c_idx = scene.add_node("CrateCase", mesh=case)

    # 6 gleaming trapezoidal 999.9 fine gold bullion ingots stacked 3x2 inside the crate
    bars = MeshBuilder("GoldBarsMesh")
    for gx in (-0.155, 0.0, +0.155):
        for gz in (-0.075, +0.075):
            bars.add_tapered_box(
                (0.128, 0.118),
                (0.102, 0.094),
                0.058,
                "gold_shiny",
                base_center=(gx, 0.202, gz),
            )
    scene.add_node("GoldBars", mesh=bars, parent=c_idx)

    return scene.save(out_path)


# =============================================================================
# 7. Asset Manifest (54 Models), Strict glTF 2.0 Binary Validator (--verify) & CLI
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
    (
        "characters/guard_dog.glb",
        gen_char_guard_dog,
        ["DogTorso", "DogHead", "Jaw", "LegFL", "LegFR", "LegRL", "LegRR", "Tail", "Collar"],
    ),
    # Player & NPC Weapons (14)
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
    ("weapons/npc_baton.glb", gen_weapon_npc_baton, ["BatonMesh"]),
    ("weapons/npc_taser.glb", gen_weapon_npc_taser, ["TaserBody", "TaserProngs"]),
    ("weapons/npc_flashlight.glb", gen_weapon_npc_flashlight, ["FlashlightBody", "FlashlightLens"]),
    ("weapons/npc_swat_rifle.glb", gen_weapon_npc_swat_rifle, ["SwatRifleBody", "SwatOptic"]),
    # Tools (10)
    ("tools/lockpick.glb", gen_tool_lockpick, ["LockpickSet"]),
    ("tools/ziptie.glb", gen_tool_ziptie, ["ZiptieMesh"]),
    ("tools/glass_cutter.glb", gen_tool_glass_cutter, ["GlassCutterMesh"]),
    ("tools/medkit.glb", gen_tool_medkit, ["MedkitBox", "CrossEmblem"]),
    ("tools/walkie_talkie.glb", gen_tool_walkie_talkie, ["RadioBody", "Antenna", "Screen"]),
    ("tools/hacker_deck.glb", gen_tool_hacker_deck, ["DeckBase", "DeckScreen", "AntennaLeft", "AntennaRight"]),
    ("tools/ac_sleep_gas.glb", gen_tool_ac_sleep_gas, ["CanisterBody", "ValveGauge"]),
    ("tools/stethoscope.glb", gen_tool_stethoscope, ["Chestpiece", "TubingEarpieces"]),
    ("tools/blowtorch.glb", gen_tool_blowtorch, ["TorchTank", "BrassNozzle"]),
    ("tools/decoy_alarm_clock.glb", gen_tool_decoy_alarm_clock, ["ClockBody", "TwinBells"]),
    ("tools/sleep_meat.glb", gen_tool_sleep_meat, ["SteakMeat", "BoneT"]),
    ("tools/tactical_duffle.glb", gen_tool_tactical_duffle, ["BagBody", "ZipperTrack", "ShoulderStrap"]),
    ("tools/spike_strip.glb", gen_tool_spike_strip, ["StripFrame", "HollowSpikes"]),
    # Loot (12)
    ("loot/gold_ring.glb", gen_loot_gold_ring, ["GoldBand", "DiamondGem"]),
    ("loot/gold_watch.glb", gen_loot_gold_watch, ["WatchStrap", "WatchCase"]),
    ("loot/bank_card.glb", gen_loot_bank_card, ["CardBody", "GoldChip"]),
    ("loot/crypto_wallet.glb", gen_loot_crypto_wallet, ["WalletCasing", "CryptoScreen"]),
    ("loot/secret_dossier.glb", gen_loot_secret_dossier, ["FolderCover", "PaperStack", "RedStamp"]),
    ("loot/flat_tv.glb", gen_loot_flat_tv, ["TVStand", "TVFrame", "TVScreen"]),
    ("loot/microwave.glb", gen_loot_microwave, ["MicrowaveBody", "DoorGlass", "ControlPanel"]),
    ("loot/heavy_safe.glb", gen_loot_heavy_safe, ["SafeBody", "SafeDoor", "SpinWheel"]),
    ("loot/gold_statue.glb", gen_loot_gold_statue, ["Pedestal", "GoldIdol"]),
    ("loot/cash_bundle.glb", gen_loot_cash_bundle, ["BillStack", "CurrencyStrap"]),
    ("loot/luxury_laptop.glb", gen_loot_luxury_laptop, ["LaptopChassis", "LaptopScreen"]),
    ("loot/bullion_crate.glb", gen_loot_bullion_crate, ["CrateCase", "GoldBars"]),
    # Props & Vehicles (27)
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
    ("props/pine_tree.glb", gen_prop_pine_tree, ["TreeTrunk", "PineCanopy"]),
    ("props/oak_tree.glb", gen_prop_oak_tree, ["TreeTrunk", "OakCanopy"]),
    ("props/street_mailbox.glb", gen_prop_street_mailbox, ["MailboxPost", "MailboxVault", "SignalFlag"]),
    ("props/trash_bin.glb", gen_prop_trash_bin, ["BinBody", "BinLid"]),
    ("props/sofa_couch.glb", gen_prop_sofa_couch, ["SofaBase", "SofaCushions", "SofaBackrest"]),
    ("props/kitchen_fridge.glb", gen_prop_kitchen_fridge, ["FridgeBody", "FreezerDoor", "MainDoor"]),
    ("props/floor_lamp.glb", gen_prop_floor_lamp, ["LampBase", "LampPole", "LampShade"]),
    ("props/shop_computer_desk.glb", gen_prop_shop_computer_desk, ["StationDesk", "CRTMonitor", "KeyboardMouse", "PCChassis"]),
    ("props/skill_locker_rack.glb", gen_prop_skill_locker_rack, ["RackFrame", "Pegboard", "GearShelf"]),
    ("props/heist_plan_board.glb", gen_prop_heist_plan_board, ["BoardEasel", "CorkBoard", "PinnedMaps"]),
    ("props/drawer_desk.glb", gen_prop_drawer_desk, ["DeskBody", "DrawerTop", "DrawerBottom"]),
    ("props/kitchen_cabinet.glb", gen_prop_kitchen_cabinet, ["CabinetBody", "DoorLeft", "DoorRight"]),
    ("props/wall_safe.glb", gen_prop_wall_safe, ["SafeHousing", "SafeDoor", "DialWheel"]),
    ("props/light_switch.glb", gen_prop_light_switch, ["SwitchPlate", "RockerToggle"]),
    ("props/breaker_box.glb", gen_prop_breaker_box, ["BoxBody", "BreakerHandle"]),
    ("props/alarm_keypad.glb", gen_prop_alarm_keypad, ["KeypadCase"]),
    ("props/ac_outdoor_unit.glb", gen_prop_ac_outdoor_unit, ["ACBody", "FanBlades"]),
    ("props/grass_tuft.glb", gen_prop_grass_tuft, ["GrassTuft"]),
    ("props/repair_workbench.glb", gen_prop_repair_workbench, ["BenchFrame", "PegboardTools", "SolderingLamp", "ItemCradlePad"]),
    ("props/voucher_arcade.glb", gen_prop_voucher_arcade, ["ArcadeCabinet", "CRTGlass", "ControlDeck"]),
    ("props/hideout_bunk_bed.glb", gen_prop_hideout_bunk_bed, ["BedFrame", "LowerMattress", "UpperMattress"]),
    ("props/hideout_ac_trainer.glb", gen_prop_hideout_ac_trainer, ["GymRackBody", "CoolingUnit"]),
    ("props/smoke_detector.glb", gen_prop_smoke_detector, ["DetectorDisc", "StatusLED"]),
    ("props/laser_emitter.glb", gen_prop_laser_emitter, ["EmitterHousing", "RedLens"]),
    (
        "props/cyber_decoder_station.glb",
        gen_prop_cyber_decoder_station,
        ["DecoderDesk", "OscilloscopeRig", "InductionPad", "StatusArray"],
    ),
    (
        "props/police_interceptor.glb",
        gen_prop_police_interceptor,
        ["InterceptorBody", "LightbarRedBlue", "PushBar", "WheelFL", "WheelFR", "WheelRL", "WheelRR"],
    ),
    (
        "props/armored_truck.glb",
        gen_prop_armored_truck,
        [
            "TruckChassis",
            "FrontRamBumper",
            "RoofBeacon",
            "VaultDoorLeft",
            "VaultDoorRight",
            "WheelFL",
            "WheelFR",
            "WheelRL",
            "WheelRR",
        ],
    ),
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
            if "COLOR_0" in attrs:
                c_acc = accessors[attrs["COLOR_0"]]
                if c_acc["type"] != "VEC4" or c_acc["componentType"] != COMPONENT_FLOAT or int(c_acc["count"]) != len(pos_list):
                    raise ValueError(f"{glb_path.name}: invalid COLOR_0 accessor")
            elif glb_path.name == "grass_tuft.glb":
                raise ValueError("grass_tuft.glb missing required COLOR_0 vertex color gradient")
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
