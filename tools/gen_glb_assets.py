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
    # Wave G2 Matte Galvanized Steel & Interactive World Physics Clutter Palette
    "galvanized_matte": {
        "baseColor": [0.46, 0.49, 0.53, 1.0],
        "metallic": 0.48,
        "roughness": 0.58,
    },
    "galvanized_rib": {
        "baseColor": [0.34, 0.37, 0.41, 1.0],
        "metallic": 0.52,
        "roughness": 0.58,
    },
    "safety_orange": {
        "baseColor": [0.96, 0.36, 0.05, 1.0],
        "metallic": 0.0,
        "roughness": 0.56,
    },
    "retroreflective_white": {
        "baseColor": [0.95, 0.96, 0.98, 1.0],
        "metallic": 0.08,
        "roughness": 0.32,
    },
    "cardboard_kraft": {
        "baseColor": [0.67, 0.49, 0.30, 1.0],
        "metallic": 0.0,
        "roughness": 0.88,
    },
    "cardboard_dark": {
        "baseColor": [0.52, 0.37, 0.21, 1.0],
        "metallic": 0.0,
        "roughness": 0.90,
    },
    "packing_tape": {
        "baseColor": [0.80, 0.66, 0.42, 1.0],
        "metallic": 0.04,
        "roughness": 0.36,
    },
    "bottle_emerald": {
        "baseColor": [0.07, 0.26, 0.14, 1.0],
        "metallic": 0.14,
        "roughness": 0.14,
    },
    "cork_tan": {
        "baseColor": [0.72, 0.55, 0.34, 1.0],
        "metallic": 0.0,
        "roughness": 0.86,
    },
    "ceramic_glaze": {
        "baseColor": [0.92, 0.90, 0.85, 1.0],
        "metallic": 0.04,
        "roughness": 0.24,
    },
    "coffee_dark": {
        "baseColor": [0.16, 0.09, 0.05, 1.0],
        "metallic": 0.06,
        "roughness": 0.16,
    },
    # Wave Q2 Anti-Glare Rooftop HVAC, Soft Ceiling LEDs & Metallic Luxury GT Sedan Palette
    "hvac_slate_grey": {
        "baseColor": [0.74, 0.77, 0.80, 1.0],
        "metallic": 0.22,
        "roughness": 0.62,
    },
    "led_warm_soft": {
        "baseColor": [0.96, 0.92, 0.82, 1.0],
        "metallic": 0.05,
        "roughness": 0.35,
        "emissive": [0.92, 0.86, 0.74],
        "emissiveStrength": 1.15,
    },
    "car_crimson_metallic": {
        "baseColor": [0.68, 0.09, 0.12, 1.0],
        "metallic": 0.72,
        "roughness": 0.24,
    },
    "chrome_trim": {
        "baseColor": [0.86, 0.89, 0.93, 1.0],
        "metallic": 0.94,
        "roughness": 0.18,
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

    # Sculpted tactical/casual boot (laced ankle collar + tongue + heel counter + toe bumper + lugged sole at y=-0.72)
    mb.add_cylinder(0.068, 0.064, 0.09, boot_mat, segments=10, base_center=(0.0, -0.62, 0.0))
    mb.add_torus(0.065, 0.011, "rubber_black", center=(0.0, -0.535, 0.0), major_segs=10, minor_segs=5)
    for ly in (-0.56, -0.585, -0.61):
        mb.add_box((0.056, 0.008, 0.014), "steel_bright", center=(0.0, ly, -0.064))
    mb.add_pill_capsule(
        radius=0.072,
        cyl_height=0.09,
        mat=boot_mat,
        segments=12,
        cap_rings=3,
        base_center=(0.0, 0.0, 0.0),
        scale_xz=(1.04, 0.72),
        xform=mat4_trs(pos=(0.0, -0.655, +0.055), rot_deg=(-90.0, 0.0, 0.0)),
    )
    # Reinforced toe cap & heel guard + lugged tread sole resting flush at y=-0.72
    mb.add_cylinder(0.076, 0.070, 0.032, "cast_iron", segments=10, base_center=(0.0, -0.695, -0.095), scale_xz=(0.94, 0.78))
    mb.add_cylinder(
        0.083,
        0.080,
        0.042,
        "rubber_black",
        segments=12,
        base_center=(0.0, -0.72, -0.042),
        scale_xz=(0.98, 1.64),
    )
    return mb


def _build_character_arm(
    sleeve_mat: str,
    skin_mat: str,
    side: int,
    pauldron_mat: Optional[str] = None,
    glove_mat: Optional[str] = None,
) -> MeshBuilder:
    """Sculpted shoulder-pivoted 8-sided arm with inward-tucked deltoid (zero armpit gap), cuff, and 5-fingered hand."""
    mb = MeshBuilder("LeftArm" if side < 0 else "RightArm")
    # Rounded deltoid shoulder cap tucked slightly inward toward torso + 8-sided tapered upper arm
    mb.add_uv_sphere(0.082, sleeve_mat, center=(-0.018 * side, -0.012, 0.0), segments=8, rings_count=5, scale=(1.14, 1.0, 1.0))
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
    # Rolled hoodie collar + draped hood + front zipper seam + kangaroo pouch + tactical belt, radio & carabiner
    torso_mb.add_torus(0.128, 0.028, "cloth_pants", center=(0.0, 0.31, 0.01), major_segs=12, minor_segs=6)
    torso_mb.add_tapered_box((0.21, 0.08), (0.15, 0.06), 0.14, "cloth_pants", base_center=(0.0, 0.17, +0.115))
    torso_mb.add_box((0.016, 0.34, 0.012), "gunmetal", center=(0.0, 0.12, -0.128))  # Front hoodie zipper track
    for sx in (-1, +1):
        torso_mb.add_cylinder(0.006, 0.006, 0.11, "paper_white", segments=6, base_center=(0.042 * sx, 0.19, -0.130))
        torso_mb.add_tapered_box((0.065, 0.22), (0.055, 0.20), 0.018, "cloth_pants", base_center=(0.145 * sx, 0.285, 0.0))
    torso_mb.add_cylinder(0.118, 0.098, 0.14, "cloth_pants", segments=10, base_center=(0.0, -0.15, -0.055), scale_xz=(1.16, 0.68))
    torso_mb.add_cylinder(0.176, 0.176, 0.064, "rubber_black", segments=12, base_center=(0.0, -0.22, 0.0), scale_xz=(1.03, 0.69))
    torso_mb.add_box((0.078, 0.068, 0.030), "gold_shiny", center=(0.0, -0.19, -0.124))
    # Belt-clipped walkie radio (-X), lockpick roll (+X), and rear climbing carabiner (+Z)
    torso_mb.add_box((0.048, 0.092, 0.036), "gunmetal", center=(-0.168, -0.18, -0.045))
    torso_mb.add_cylinder(0.004, 0.003, 0.075, "rubber_black", segments=6, base_center=(-0.175, -0.135, -0.045))
    for sx in (-1, +1):
        torso_mb.add_box((0.058, 0.088, 0.050), "kevlar_olive", center=(0.155 * sx, -0.19, -0.068))
    torso_mb.add_torus(0.026, 0.006, "steel_bright", center=(+0.09, -0.19, +0.122), major_segs=8, minor_segs=5,
                       xform=mat4_trs(pos=(+0.09, -0.19, +0.122), rot_deg=(90.0, 0.0, 0.0)))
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


def _add_fp_tactical_grip_hand(mb: MeshBuilder, side: int) -> None:
    """
    True 1st-person vertical weapon/tool grip pose centered around grip pocket (0, 0, 0):
    Palm hugs the outer +/-X flank of the handle, and the 4 fingerless-glove fingers stack
    vertically along Y and curl HORIZONTALLY across -Z around the grip (0 upright pink fingers!).
    """
    s = float(side)
    # Upright palm hugging outer flank of (0,0,0) handle (x = +0.024*s, y = -0.036..+0.036, z = -0.018..+0.036)
    palm_xf = mat4_trs(pos=(0.024 * s, -0.036, +0.008), rot_deg=(8.0, -6.0 * s, 0.0))
    mb.add_cylinder(
        r_bot=0.030,
        r_top=0.032,
        height=0.072,
        mat="rubber_black",
        segments=8,
        base_center=(0.0, 0.0, 0.0),
        scale_xz=(0.42, 1.05),
        xform=palm_xf,
    )
    # Olive kevlar inner palm grip pad + vertical carbon-gunmetal outer knuckle armor bar
    mb.add_box((0.008, 0.058, 0.044), "kevlar_olive", center=(0.014 * s, 0.0, +0.004))
    mb.add_box((0.010, 0.062, 0.018), "gunmetal", center=(0.036 * s, 0.002, -0.018))

    # 4 fingers stacked vertically along Y (Index -> Pinky), wrapping horizontally from +X*s around -Z to -X*s!
    # (y_pos, r_prox, len_prox, len_mid, len_tip, is_trigger)
    f_rows = [
        (+0.024, 0.0082, 0.034, 0.026, 0.018, True),   # Index finger curving onto trigger / upper grip
        (+0.006, 0.0088, 0.032, 0.028, 0.020, False),  # Middle finger wrapped snugly around frontstrap
        (-0.012, 0.0084, 0.030, 0.026, 0.019, False),  # Ring finger wrapped snugly around frontstrap
        (-0.029, 0.0074, 0.026, 0.022, 0.016, False),  # Pinky finger wrapped around lower grip
    ]
    for fy, fr, l1, l2, l3, is_trig in f_rows:
        # Proximal gloved phalanx: advances along -Z & slightly inward from outer knuckle ridge
        z_knuckle = -0.020 if not is_trig else -0.024
        yaw1 = 18.0 * s if not is_trig else 10.0 * s
        p1_xf = mat4_trs(pos=(0.028 * s, fy, z_knuckle), rot_deg=(-90.0, yaw1, 0.0))
        mb.add_cylinder(fr, fr * 0.90, l1, "rubber_black", segments=6, base_center=(0.0, 0.0, 0.0), xform=p1_xf)
        p1_end = mat4_apply(p1_xf, (0.0, l1, 0.0))

        # Middle bare-skin phalanx: bends horizontally ~78 deg inward across -Z frontstrap toward -X*s!
        yaw2 = (84.0 if not is_trig else 64.0) * s
        p2_xf = mat4_trs(pos=p1_end, rot_deg=(-90.0, yaw2, 0.0))
        mb.add_cylinder(fr * 0.88, fr * 0.78, l2, "skin_pill", segments=6, base_center=(0.0, 0.0, 0.0), xform=p2_xf)
        p2_end = mat4_apply(p2_xf, (0.0, l2, 0.0))

        # Distal fingertip: tucks back (+Z) onto the inner -X*s side of the pistol grip!
        yaw3 = (146.0 if not is_trig else 118.0) * s
        p3_xf = mat4_trs(pos=p2_end, rot_deg=(-90.0, yaw3, 0.0))
        mb.add_cylinder(fr * 0.76, fr * 0.62, l3, "skin_pill", segments=6, base_center=(0.0, 0.0, 0.0), xform=p3_xf)

    # Opposable thumb wrapping over the top/backstrap toward inner -X*s flank (never sticking straight up!)
    th1_xf = mat4_trs(pos=(0.018 * s, +0.032, +0.020), rot_deg=(-78.0, 36.0 * s, 0.0))
    mb.add_cylinder(0.0105, 0.0092, 0.032, "rubber_black", segments=6, base_center=(0.0, 0.0, 0.0), xform=th1_xf)
    th1_end = mat4_apply(th1_xf, (0.0, 0.032, 0.0))
    th2_xf = mat4_trs(pos=th1_end, rot_deg=(-84.0, 74.0 * s, 0.0))
    mb.add_cylinder(0.0090, 0.0074, 0.024, "skin_pill", segments=6, base_center=(0.0, 0.0, 0.0), xform=th2_xf)


def gen_fp_hands(out_path: Path) -> int:
    """
    characters/fp_hands.glb
    Nodes: LeftHand (-0.16, -0.04, 0.0), RightHand (+0.16, -0.04, 0.0).
    Tapered 10-sided dark burglar jacket forearms, ribbed cuffs, left-wrist digital heist chronometer,
    and true horizontal-wrapped pistol/tool grip fingers around (0,0,0) (zero upright pink fingers!).
    """
    scene = GLTFSceneBuilder("FirstPersonHands")
    for side, node_name in ((-1, "LeftHand"), (+1, "RightHand")):
        mb = MeshBuilder(f"{node_name}Mesh")
        cuff_xf = mat4_trs(pos=(0.026 * side, -0.032, 0.155), rot_deg=(76.0, -8.0 * side, 0.0))
        mb.add_cylinder(
            r_bot=0.042,
            r_top=0.056,
            height=0.23,
            mat="cloth_dark",
            segments=10,
            base_center=(0.0, -0.115, 0.0),
            scale_xz=(0.96, 1.04),
            xform=cuff_xf,
        )
        # Ribbed tactical wrist cuff + velcro wrist strap
        mb.add_cylinder(
            r_bot=0.045,
            r_top=0.045,
            height=0.034,
            mat="cloth_pants",
            segments=10,
            base_center=(0.0, -0.122, 0.0),
            scale_xz=(0.98, 1.06),
            xform=cuff_xf,
        )
        if side < 0:
            # Left-wrist tactical digital heist chronometer angled toward 1st-person camera
            mb.add_cylinder(0.048, 0.048, 0.020, "rubber_black", segments=10, base_center=(0.0, -0.098, 0.0), scale_xz=(1.00, 1.06), xform=cuff_xf)
            w_xf = mat4_trs(pos=(-0.004, 0.018, 0.058), rot_deg=(14.0, 0.0, -24.0))
            mb.add_box((0.034, 0.012, 0.028), "gunmetal", center=(0.0, 0.0, 0.0), xform=w_xf)
            mb.add_box((0.025, 0.005, 0.019), "phosphor_cyan_soft", center=(0.0, 0.006, 0.0), xform=w_xf)
        else:
            mb.add_box((0.018, 0.038, 0.022), "gunmetal", center=(+0.034, 0.002, +0.038))
        _add_fp_tactical_grip_hand(mb, side=side)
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
        # Striped curved nightcap + fluffy pom-pom (12-seg base strictly proud of 0.150 skin_pill dome!)
        head_mb.add_cylinder(0.164, 0.146, 0.09, "cloth_civ_cream", segments=12, base_center=(0.0, 0.305, 0.008))
        head_mb.add_cylinder(0.146, 0.092, 0.09, "cloth_civ_teal", segments=12, base_center=(0.0, 0.395, 0.018))
        head_mb.add_cylinder(0.092, 0.028, 0.09, "cloth_civ_cream", segments=10, base_center=(0.0, 0.485, 0.038))
        head_mb.add_uv_sphere(0.040, "paper_white", center=(0.0, 0.585, 0.048), segments=8, rings_count=5)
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
        # Tailored dark security blazer, lapels, white collar shirt, crimson tie, shoulder mic, holster & amber visor
        _add_sculpted_torso(torso_mb, "cloth_guard_suit", width_scale=1.05, depth_scale=1.03)
        torso_mb.add_tapered_box((0.08, 0.02), (0.15, 0.02), 0.18, "paper_white", base_center=(0.0, 0.12, -0.128))
        for sx in (-1, +1):
            lap_xf = mat4_trs(pos=(0.068 * sx, 0.18, -0.128), rot_deg=(0.0, 0.0, -16.0 * sx))
            torso_mb.add_box((0.042, 0.16, 0.018), "cloth_dark", center=(0.0, 0.0, 0.0), xform=lap_xf)
            torso_mb.add_box((0.085, 0.020, 0.058), "cloth_dark", center=(0.155 * sx, 0.295, 0.0))
        torso_mb.add_tapered_box((0.055, 0.025), (0.035, 0.025), 0.28, "cloth_crimson", base_center=(0.0, -0.02, -0.134))
        torso_mb.add_box((0.038, 0.008, 0.028), "gold_shiny", center=(0.0, 0.09, -0.136))  # Gold tie clip
        torso_mb.add_cylinder(0.038, 0.038, 0.018, "gold_shiny", segments=6,
                              xform=mat4_trs(pos=(-0.108, 0.17, -0.132), rot_deg=(90.0, 0.0, 0.0)))
        torso_mb.add_box((0.036, 0.052, 0.026), "rubber_black", center=(+0.125, 0.23, -0.122))  # Shoulder PTT radio mic
        torso_mb.add_cylinder(0.180, 0.180, 0.064, "rubber_black", segments=12, base_center=(0.0, -0.22, 0.0), scale_xz=(1.03, 0.69))
        torso_mb.add_box((0.062, 0.048, 0.026), "steel_bright", center=(0.0, -0.19, -0.126))
        torso_mb.add_box((0.058, 0.105, 0.052), "rubber_black", center=(-0.178, -0.19, -0.03))  # Radio pouch
        torso_mb.add_box((0.052, 0.125, 0.072), "rubber_black", center=(+0.185, -0.21, +0.01))  # Baton/sidearm holster
        # Sculpted security cap + patent curved brim + gold cap emblem + wrap-around glowing amber visor + comms earpiece
        head_mb.add_cylinder(0.166, 0.158, 0.11, "cloth_guard_suit", segments=12, base_center=(0.0, 0.298, 0.0))
        head_mb.add_cylinder(0.158, 0.122, 0.060, "cloth_guard_suit", segments=12, base_center=(0.0, 0.408, 0.0))
        g_visor_xf = mat4_trs(pos=(0.0, 0.292, -0.094), rot_deg=(8.0, 0.0, 0.0))
        head_mb.add_cylinder(0.150, 0.148, 0.020, "rubber_black", segments=12, base_center=(0.0, 0.0, 0.0), scale_xz=(0.94, 0.86), xform=g_visor_xf)
        head_mb.add_box((0.038, 0.036, 0.014), "gold_shiny", center=(0.0, 0.358, -0.166))
        head_mb.add_cylinder(0.160, 0.160, 0.068, "emissive_amber", segments=12, base_center=(0.0, 0.19, -0.028), scale_xz=(0.96, 0.96))
        head_mb.add_box((0.034, 0.085, 0.055), "gunmetal", center=(0.156, 0.20, 0.0))
        sleeve_mat, pant_mat, boot_mat, hand_mat, pad_mat, pauldron_mat = (
            "cloth_guard_suit",
            "cloth_guard_suit",
            "rubber_black",
            "skin_pill",
            None,
            "cloth_dark",
        )
        glove_mat = "rubber_black"

    elif variant == "police":
        # Sculpted Navy Officer uniform + patrol vest + shoulder epaulets + duty belt/holster/cuffs + octagonal police cap!
        _add_sculpted_torso(torso_mb, "cloth_police_navy", width_scale=1.04, depth_scale=1.03)
        # Lightweight dark patrol vest over navy uniform shirt + tie + shoulder radio mic
        torso_mb.add_cylinder(0.202, 0.218, 0.28, "cloth_dark", segments=10, base_center=(0.0, -0.04, 0.0), scale_xz=(1.03, 0.67))
        for sx in (-1, +1):
            torso_mb.add_box((0.098, 0.024, 0.068), "gold_shiny", center=(0.156 * sx, 0.296, 0.0))
            torso_mb.add_box((0.072, 0.088, 0.032), "cloth_police_navy", center=(0.092 * sx, 0.12, -0.132))
        torso_mb.add_cylinder(0.040, 0.040, 0.020, "gold_shiny", segments=6,
                              xform=mat4_trs(pos=(-0.105, 0.18, -0.138), rot_deg=(90.0, 0.0, 0.0)))
        torso_mb.add_box((0.056, 0.018, 0.016), "steel_bright", center=(+0.102, 0.18, -0.138))  # Nameplate bar
        torso_mb.add_box((0.036, 0.055, 0.028), "rubber_black", center=(+0.138, 0.24, -0.118))  # Shoulder radio clip
        torso_mb.add_cylinder(0.182, 0.182, 0.074, "rubber_black", segments=12, base_center=(0.0, -0.22, 0.0), scale_xz=(1.04, 0.70))
        torso_mb.add_box((0.068, 0.052, 0.028), "steel_bright", center=(0.0, -0.19, -0.130))
        torso_mb.add_box((0.070, 0.13, 0.082), "rubber_black", center=(+0.192, -0.22, 0.0))  # Sidearm holster
        torso_mb.add_box((0.064, 0.095, 0.058), "ziptie_yellow", center=(-0.184, -0.20, -0.04))  # Taser holster
        torso_mb.add_torus(0.034, 0.007, "steel_bright", center=(+0.095, -0.20, +0.122), major_segs=10, minor_segs=5,
                           xform=mat4_trs(pos=(+0.095, -0.20, +0.122), rot_deg=(90.0, 0.0, 0.0)))  # Handcuffs on rear belt
        # Iconic flared peaked police cap (12-seg 0.164..0.166 band + crown strictly clear of 0.150 skin_pill forehead!)
        head_mb.add_cylinder(0.164, 0.166, 0.048, "rubber_black", segments=12, base_center=(0.0, 0.298, 0.0))
        head_mb.add_cylinder(0.166, 0.212, 0.098, "cloth_police_navy", segments=12, base_center=(0.0, 0.346, -0.008), scale_xz=(0.99, 1.06))
        head_mb.add_cylinder(0.212, 0.084, 0.026, "cloth_police_navy", segments=12, base_center=(0.0, 0.444, -0.008), scale_xz=(0.99, 1.06))
        p_visor_xf = mat4_trs(pos=(0.0, 0.292, -0.095), rot_deg=(8.0, 0.0, 0.0))
        head_mb.add_cylinder(0.154, 0.152, 0.020, "rubber_black", segments=12, base_center=(0.0, 0.0, 0.0), scale_xz=(0.94, 0.86), xform=p_visor_xf)
        head_mb.add_cylinder(0.036, 0.036, 0.020, "gold_shiny", segments=6,
                             xform=mat4_trs(pos=(0.0, 0.392, -0.208), rot_deg=(95.0, 0.0, 0.0)))
        for sx in (-1, +1):
            head_mb.add_uv_sphere(0.036, "eye_white", center=(0.062 * sx, 0.21, -0.145), segments=8, rings_count=5)
            head_mb.add_uv_sphere(0.017, "eye_pupil", center=(0.062 * sx, 0.21, -0.176), segments=6, rings_count=4)
        sleeve_mat, pant_mat, boot_mat, hand_mat, pad_mat, pauldron_mat = (
            "cloth_police_navy",
            "cloth_pants",
            "rubber_black",
            "skin_pill",
            "rubber_black",
            "cloth_police_navy",
        )
        glove_mat = "rubber_black"

    elif variant == "swat":
        # Heavy 3-Star Armored SWAT Operator: sculpted ballistic rig, throat collar, dual flashbangs, FAST helmet & quad-tube NVG!
        _add_sculpted_torso(torso_mb, "cloth_swat_olive", width_scale=1.15, depth_scale=1.13)
        torso_mb.add_cylinder(0.218, 0.238, 0.37, "gunmetal", segments=12, base_center=(0.0, -0.08, 0.0), scale_xz=(1.05, 0.69))
        torso_mb.add_cylinder(0.178, 0.198, 0.090, "gunmetal", segments=12, base_center=(0.0, 0.26, 0.0), scale_xz=(1.02, 0.84))
        torso_mb.add_box((0.16, 0.048, 0.024), "ziptie_yellow", center=(0.0, 0.15, +0.166))  # Rear SWAT ID placard
        for px in (-0.11, 0.0, +0.11):
            torso_mb.add_box((0.075, 0.125, 0.054), "rubber_black", center=(px, -0.02, -0.180))
        for fx in (-0.155, +0.155):
            torso_mb.add_cylinder(0.022, 0.022, 0.078, "steel_bright", segments=8, base_center=(fx, 0.11, -0.155))
        torso_mb.add_cylinder(0.192, 0.192, 0.070, "rubber_black", segments=12, base_center=(0.0, -0.23, 0.0), scale_xz=(1.05, 0.72))
        torso_mb.add_box((0.072, 0.135, 0.085), "rubber_black", center=(+0.21, -0.22, 0.0))
        # Rounded tactical FAST/PASGT SWAT helmet + side ARC rails + twin NVG tubes + blazing emissive red visor
        head_mb.add_pill_capsule(0.162, 0.14, "cloth_dark", segments=12, cap_rings=4, base_center=(0.0, 0.02, 0.0))
        head_mb.add_pill_capsule(0.188, 0.085, "gunmetal", segments=12, cap_rings=4, base_center=(0.0, 0.19, 0.012), scale_xz=(1.03, 1.06))
        head_mb.add_cylinder(0.170, 0.170, 0.084, "emissive_red", segments=12, base_center=(0.0, 0.185, -0.032), scale_xz=(0.98, 0.96))
        head_mb.add_box((0.082, 0.060, 0.068), "steel_bright", center=(0.0, 0.345, -0.174))
        for sx in (-1, +1):
            head_mb.add_box((0.028, 0.038, 0.15), "rubber_black", center=(0.184 * sx, 0.28, 0.0))
            nvg_xf = mat4_trs(pos=(0.042 * sx, 0.335, -0.205), rot_deg=(-76.0, 0.0, 0.0))
            head_mb.add_cylinder(0.018, 0.020, 0.055, "cast_iron", segments=8, base_center=(0.0, 0.0, 0.0), xform=nvg_xf)
            head_mb.add_cylinder(0.015, 0.015, 0.006, "phosphor_green_soft", segments=8, base_center=(0.0, 0.054, 0.0), xform=nvg_xf)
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
    # Forged octagonal crimson steel bar + ribbed tactical rubber grip centered at y=0.0 + chisel pommel + split nail-puller claw
    raw.add_cylinder(0.017, 0.017, 0.52, "crowbar_red", segments=8, base_center=(0.0, -0.14, 0.0))
    raw.add_cylinder(0.0205, 0.0205, 0.16, "rubber_black", segments=8, base_center=(0.0, -0.08, 0.0))
    for gy in (-0.055, -0.020, +0.015, +0.050):
        raw.add_torus(0.0205, 0.0028, "cast_iron", center=(0.0, gy, 0.0), major_segs=8, minor_segs=4)
    raw.add_tapered_box((0.032, 0.005), (0.024, 0.024), 0.070, "steel_bright", base_center=(0.0, -0.210, 0.0))
    neck1_xf = mat4_trs(pos=(0.0, 0.38, -0.012), rot_deg=(36.0, 0.0, 0.0))
    raw.add_cylinder(0.017, 0.016, 0.075, "crowbar_red", segments=8, base_center=(0.0, 0.0, 0.0), xform=neck1_xf)
    neck2_xf = mat4_trs(pos=(0.0, 0.436, -0.054), rot_deg=(76.0, 0.0, 0.0))
    raw.add_cylinder(0.016, 0.015, 0.055, "crowbar_red", segments=8, base_center=(0.0, 0.0, 0.0), xform=neck2_xf)
    claw_xf = mat4_trs(pos=(0.0, 0.448, -0.104), rot_deg=(116.0, 0.0, 0.0))
    for sx in (-1, +1):
        raw.add_tapered_box(
            (0.015, 0.020),
            (0.010, 0.004),
            0.096,
            "steel_bright",
            base_center=(0.0115 * sx, 0.0, 0.0),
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
    # Ergonomic stippled grip centered at (0,0,0), beveled slide, underbarrel Picatinny tac-laser, 3-dot tritium sights
    grip_xf = mat4_trs(pos=(0.0, 0.0, 0.0), rot_deg=(-16.0, 0.0, 0.0))
    body.add_tapered_box((0.033, 0.050), (0.031, 0.046), 0.116, "rubber_black", base_center=(0.0, -0.058, 0.0), xform=grip_xf)
    body.add_box((0.035, 0.082, 0.034), "cast_iron", center=(0.0, -0.002, 0.002), xform=grip_xf)  # Grip panels
    body.add_box((0.036, 0.014, 0.054), "gold_shiny", center=(0.0, -0.064, 0.0), xform=grip_xf)  # Flared magwell baseplate
    body.add_box((0.034, 0.030, 0.195), "gunmetal", center=(0.0, 0.072, -0.066))  # Lower frame & rail
    # Chamfered upper slide + rear serration ribs + gold TiN match barrel hood + external hammer
    body.add_tapered_box((0.038, 0.204), (0.031, 0.198), 0.036, "gunmetal", base_center=(0.0, 0.084, -0.066))
    for sz in (+0.012, +0.002, -0.008, -0.018):
        body.add_box((0.0395, 0.024, 0.004), "cast_iron", center=(0.0, 0.100, sz))
    body.add_box((0.026, 0.017, 0.048), "gold_shiny", center=(0.007, 0.106, -0.042))
    body.add_box((0.010, 0.018, 0.016), "steel_bright", center=(0.0, 0.098, +0.040))  # Cocked hammer
    # Trigger guard + curved gold match trigger + underbarrel tactical micro-light/laser module
    body.add_box((0.008, 0.006, 0.056), "gunmetal", center=(0.0, 0.034, -0.056))
    body.add_box((0.008, 0.024, 0.007), "gunmetal", center=(0.0, 0.046, -0.082))
    body.add_box((0.006, 0.018, 0.010), "gold_shiny", center=(0.0, 0.050, -0.048))
    body.add_box((0.028, 0.022, 0.064), "cast_iron", center=(0.0, 0.052, -0.124))
    body.add_cylinder(0.007, 0.007, 0.006, "emissive_red", segments=8,
                      xform=mat4_trs(pos=(0.0, 0.050, -0.157), rot_deg=(-90.0, 0.0, 0.0)))
    # Suppressor-height 3-dot tritium night sights
    for sx in (-0.007, +0.007):
        body.add_box((0.005, 0.011, 0.012), "gunmetal", center=(sx, 0.124, +0.022))
        body.add_box((0.0035, 0.004, 0.003), "phosphor_green_soft", center=(sx, 0.125, +0.028))
    body.add_box((0.005, 0.012, 0.012), "phosphor_green_soft", center=(0.0, 0.124, -0.156))
    pistol_idx = scene.add_node("PistolBody", mesh=body)

    sup = MeshBuilder("SuppressorMesh")
    sup_xf = mat4_trs(pos=(0.0, 0.099, -0.168), rot_deg=(-90.0, 0.0, 0.0))
    sup.add_cylinder(0.020, 0.020, 0.018, "gold_shiny", segments=12, base_center=(0.0, 0.0, 0.0), xform=sup_xf)
    sup.add_cylinder(0.0195, 0.0195, 0.162, "cast_iron", segments=12, base_center=(0.0, 0.018, 0.0), xform=sup_xf)
    for fy in (0.048, 0.088, 0.128):
        sup.add_torus(0.0198, 0.0022, "gunmetal", center=(0.0, fy, 0.0), major_segs=12, minor_segs=4, xform=sup_xf)
    sup.add_cylinder(0.012, 0.008, 0.008, "rubber_black", segments=10, base_center=(0.0, 0.176, 0.0), xform=sup_xf)
    scene.add_node("Suppressor", mesh=sup, parent=pistol_idx)
    return scene.save(out_path)


def gen_weapon_ak47(out_path: Path) -> int:
    scene = GLTFSceneBuilder("WeaponAK47")
    body = MeshBuilder("AK47BodyMesh")
    # Sculpted walnut grip at (0,0,0), ribbed dust cover, charging handle, vented handguard, gas block, hooded front sight & slant brake
    grip_xf = mat4_trs(pos=(0.0, 0.0, 0.0), rot_deg=(-18.0, 0.0, 0.0))
    body.add_tapered_box((0.032, 0.046), (0.030, 0.042), 0.116, "wood_warm", base_center=(0.0, -0.058, 0.0), xform=grip_xf)
    stock_xf = mat4_trs(pos=(0.0, 0.070, 0.165), rot_deg=(10.0, 0.0, 0.0))
    body.add_tapered_box((0.038, 0.098), (0.033, 0.056), 0.24, "wood_warm", base_center=(0.0, -0.12, 0.0),
                         xform=mat4_mul(stock_xf, mat4_rot_x(math.radians(-90.0))))
    body.add_box((0.040, 0.102, 0.016), "cast_iron", center=(0.0, 0.048, +0.285))  # Steel buttplate
    # Stamped steel lower receiver + chamfered ribbed top dust cover + gold bolt carrier & charging knob
    body.add_box((0.043, 0.050, 0.245), "gunmetal", center=(0.0, 0.082, -0.080))
    body.add_tapered_box((0.042, 0.238), (0.030, 0.230), 0.026, "cast_iron", base_center=(0.0, 0.106, -0.080))
    body.add_box((0.018, 0.022, 0.080), "gold_shiny", center=(0.022, 0.106, -0.090))
    body.add_cylinder(0.007, 0.007, 0.026, "gold_shiny", segments=8,
                      xform=mat4_trs(pos=(0.024, 0.106, -0.115), rot_deg=(0.0, 0.0, -90.0)))
    # Trigger guard + rear tangent leaf sight + sculpted walnut lower/upper handguards with cooling vents
    body.add_box((0.008, 0.024, 0.048), "gunmetal", center=(0.0, 0.046, -0.045))
    body.add_box((0.024, 0.018, 0.055), "steel_bright", center=(0.0, 0.136, -0.175))
    body.add_tapered_box((0.046, 0.195), (0.042, 0.188), 0.044, "wood_warm", base_center=(0.0, 0.060, -0.298))
    body.add_tapered_box((0.038, 0.172), (0.030, 0.168), 0.028, "wood_walnut", base_center=(0.0, 0.105, -0.288))
    for vz in (-0.245, -0.285, -0.325):
        body.add_box((0.048, 0.010, 0.018), "rubber_black", center=(0.0, 0.104, vz))
    # Barrel, angled gas block, cleaning rod, protective front sight ears, and slant compensator (-Z)
    brl_xf = mat4_trs(pos=(0.0, 0.088, -0.392), rot_deg=(-90.0, 0.0, 0.0))
    body.add_cylinder(0.0115, 0.0115, 0.235, "gunmetal", segments=10, base_center=(0.0, 0.0, 0.0), xform=brl_xf)
    body.add_cylinder(0.0095, 0.0095, 0.125, "cast_iron", segments=8, base_center=(0.0, 0.0, -0.028), xform=brl_xf)
    body.add_cylinder(0.004, 0.004, 0.19, "steel_bright", segments=6, base_center=(0.0, 0.01, +0.016), xform=brl_xf)
    body.add_tapered_box((0.016, 0.032), (0.012, 0.018), 0.038, "cast_iron", base_center=(0.0, 0.092, -0.495))
    body.add_tapered_box((0.016, 0.034), (0.012, 0.016), 0.056, "gunmetal", base_center=(0.0, 0.094, -0.575))
    body.add_torus(0.013, 0.003, "gunmetal", center=(0.0, 0.148, -0.575), major_segs=10, minor_segs=4,
                   xform=mat4_trs(pos=(0.0, 0.148, -0.575), rot_deg=(0.0, 90.0, 0.0)))
    body.add_cylinder(0.014, 0.013, 0.038, "gold_shiny", segments=10, base_center=(0.0, 0.225, 0.0), xform=brl_xf)
    ak_idx = scene.add_node("RifleBody", mesh=body)

    mag = MeshBuilder("AKMagazineMesh")
    # 3-segment curved stamped-ribbed banana magazine
    for m_pos, m_pitch, m_len in (
        ((0.0, 0.016, -0.138), 14.0, 0.085),
        ((0.0, -0.056, -0.160), 26.0, 0.085),
        ((0.0, -0.122, -0.196), 38.0, 0.075),
    ):
        m_xf = mat4_trs(pos=m_pos, rot_deg=(m_pitch, 0.0, 0.0))
        mag.add_box((0.030, m_len, 0.062), "cast_iron", center=(0.0, 0.0, 0.0), xform=m_xf)
        mag.add_box((0.033, m_len * 0.72, 0.010), "gunmetal", center=(0.0, 0.0, -0.012), xform=m_xf)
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
    # Ruggedized cyberdeck field case with corner bumpers, trackball, copper RF heatsink & backlit key rows
    base.add_tapered_box((0.30, 0.21), (0.31, 0.22), 0.032, "gunmetal", base_center=(0.0, -0.081, 0.0))
    for cx in (-0.150, +0.150):
        for cz in (-0.104, +0.104):
            base.add_box((0.028, 0.036, 0.028), "rubber_black", center=(cx, -0.064, cz))
    base.add_box((0.25, 0.008, 0.115), "rubber_black", center=(0.0, -0.047, +0.022))
    base.add_box((0.085, 0.012, 0.020), "gold_shiny", center=(0.085, -0.044, -0.082))
    base.add_box((0.072, 0.010, 0.018), "copper_metallic", center=(-0.085, -0.044, -0.082))
    base.add_uv_sphere(0.012, "phosphor_amber_soft", center=(+0.112, -0.042, +0.062), segments=8, rings_count=5)
    for rz in (-0.018, +0.018, +0.052):
        for kx in (-0.09, -0.035, +0.02, +0.075):
            base.add_box((0.038, 0.006, 0.020), "phosphor_green_soft", center=(kx, -0.042, rz))
    d_idx = scene.add_node("DeckBase", mesh=base)

    lid_xf = mat4_trs(pos=(0.0, -0.049, -0.10), rot_deg=(-22.0, 0.0, 0.0))
    scr = MeshBuilder("DeckScreenMesh")
    scr.add_tapered_box((0.305, 0.022), (0.298, 0.018), 0.184, "gunmetal", base_center=(0.0, 0.0, 0.0), xform=lid_xf)
    scr.add_box((0.274, 0.152, 0.005), "glass_dark", center=(0.0, 0.092, 0.010), xform=lid_xf)
    # Controlled non-blooming cyan phosphor screen + dark terminal code bands
    scr.add_box((0.252, 0.134, 0.005), "phosphor_cyan_soft", center=(0.0, 0.092, 0.0115), xform=lid_xf)
    for row_y, row_w in ((0.132, 0.21), (0.108, 0.19), (0.084, 0.22), (0.060, 0.15)):
        scr.add_box((row_w, 0.010, 0.003), "glass_dark", center=(-0.01, row_y, 0.0135), xform=lid_xf)
    scene.add_node("DeckScreen", mesh=scr, parent=d_idx)

    for side, aname in ((-1, "AntennaLeft"), (+1, "AntennaRight")):
        ant = MeshBuilder(f"{aname}Mesh")
        axf = mat4_trs(pos=(0.158 * side, -0.05, -0.075), rot_deg=(0.0, 0.0, -14.0 * side))
        ant.add_cylinder(0.011, 0.010, 0.026, "gold_shiny", segments=8, base_center=(0.0, 0.0, 0.0), xform=axf)
        ant.add_cylinder(0.008, 0.005, 0.145, "rubber_black", segments=8, base_center=(0.0, 0.024, 0.0), xform=axf)
        ant.add_uv_sphere(0.011, "phosphor_amber_soft", center=(0.0, 0.172, 0.0), segments=8, rings_count=5, xform=axf)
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
    """Compact ~0.48m tall ultra-thin OLED widescreen TV centered around (0,0,0) so 2-hand carry never blinds view."""
    scene = GLTFSceneBuilder("LootFlatTV")
    stand = MeshBuilder("TVStandMesh")
    for sx in (-1, +1):
        leg_xf = mat4_trs(pos=(0.22 * sx, -0.226, 0.0), rot_deg=(0.0, 28.0 * sx, 0.0))
        stand.add_tapered_box((0.28, 0.042), (0.24, 0.028), 0.022, "aluminum_sleek", base_center=(0.0, -0.011, 0.0), xform=leg_xf)
    stand.add_tapered_box((0.12, 0.052), (0.09, 0.040), 0.11, "gunmetal", base_center=(0.0, -0.225, 0.018))
    st_idx = scene.add_node("TVStand", mesh=stand)

    frame = MeshBuilder("TVFrameMesh")
    # Chamfered razor-slim aluminum outer bezel + brushed gunmetal electronics soundbar spine + HDMI/vents
    frame.add_tapered_box((0.89, 0.036), (0.88, 0.024), 0.425, "aluminum_sleek", base_center=(0.0, -0.182, +0.004))
    frame.add_box((0.875, 0.415, 0.024), "rubber_black", center=(0.0, 0.03, -0.006))
    frame.add_tapered_box((0.46, 0.032), (0.42, 0.022), 0.22, "gunmetal", base_center=(0.0, -0.11, +0.030))
    frame.add_box((0.76, 0.028, 0.036), "cast_iron", center=(0.0, -0.174, -0.008))  # Under-bezel soundbar grille
    frame.add_box((0.022, 0.008, 0.008), "emissive_red", center=(0.39, -0.174, -0.027))
    frame.add_box((0.055, 0.010, 0.006), "gold_shiny", center=(0.0, -0.174, -0.027))
    fr_idx = scene.add_node("TVFrame", mesh=frame, parent=st_idx)

    scr = MeshBuilder("TVScreenMesh")
    scr.add_box((0.845, 0.382, 0.008), "glass_dark", center=(0.0, 0.034, -0.020))
    # Subtle diagonal ambient screen sheen bar
    sheen_xf = mat4_trs(pos=(-0.14, 0.034, -0.0245), rot_deg=(0.0, 0.0, -24.0))
    scr.add_box((0.055, 0.34, 0.002), "safe_steel", center=(0.0, 0.0, 0.0), xform=sheen_xf)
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
    Compact ~0.50m height (y = -0.25 .. +0.25) centered heavy safe with chamfered armored steel
    corner ribs, 3 chrome locking bolts, 5-spoke gold vault wheel & detailed digital keypad!
    """
    scene = GLTFSceneBuilder("LootHeavySafe")
    body = MeshBuilder("SafeBodyMesh")
    for fx in (-0.19, +0.19):
        for fz in (-0.17, +0.17):
            body.add_box((0.080, 0.030, 0.080), "cast_iron", center=(fx, -0.235, fz))
    body.add_box((0.50, 0.44, 0.44), "safe_steel", center=(0.0, 0.0, 0.0))
    # Chamfered top/bottom armored crowns + corner reinforcement bands & rivets
    body.add_tapered_box((0.525, 0.465), (0.495, 0.435), 0.030, "steel_bright", base_center=(0.0, +0.220, 0.0))
    body.add_tapered_box((0.495, 0.435), (0.525, 0.465), 0.028, "steel_bright", base_center=(0.0, -0.230, 0.0))
    for sx in (-1, +1):
        for sz in (-1, +1):
            body.add_box((0.036, 0.44, 0.036), "gunmetal", center=(0.242 * sx, 0.0, 0.212 * sz))
    s_idx = scene.add_node("SafeBody", mesh=body)

    door = MeshBuilder("SafeDoorMesh")
    door.add_box((0.41, 0.365, 0.036), "gunmetal", center=(0.0, 0.005, -0.224))
    door.add_box((0.37, 0.325, 0.016), "safe_steel", center=(0.0, 0.005, -0.244))
    # Heavy external barrel hinges (+X) + 3 exposed chrome locking deadbolts (-X)
    for hy in (-0.115, +0.120):
        door.add_cylinder(0.022, 0.022, 0.072, "steel_bright", segments=10, base_center=(+0.208, hy - 0.036, -0.230))
    for by in (-0.11, 0.005, +0.12):
        b_xf = mat4_trs(pos=(-0.208, by, -0.232), rot_deg=(0.0, 0.0, -90.0))
        door.add_cylinder(0.014, 0.014, 0.032, "steel_bright", segments=8, base_center=(0.0, 0.0, 0.0), xform=b_xf)
    # Digital keypad housing + amber OLED + 6 tactile mini keys + brass manufacturer plaque
    door.add_box((0.102, 0.128, 0.022), "rubber_black", center=(+0.108, 0.042, -0.256))
    door.add_box((0.076, 0.024, 0.008), "phosphor_amber_soft", center=(+0.108, 0.084, -0.268))
    for ky in (0.048, 0.024, 0.000):
        for kx in (+0.088, +0.128):
            door.add_box((0.022, 0.014, 0.008), "aluminum_sleek", center=(kx, ky, -0.268))
    door.add_box((0.11, 0.026, 0.008), "gold_shiny", center=(-0.068, -0.125, -0.254))
    d_idx = scene.add_node("SafeDoor", mesh=door, parent=s_idx)

    wheel = MeshBuilder("SpinWheelMesh")
    w_xf = mat4_trs(pos=(-0.070, 0.012, -0.254), rot_deg=(-90.0, 0.0, 0.0))
    wheel.add_cylinder(0.042, 0.034, 0.018, "gunmetal", segments=14, base_center=(0.0, 0.0, 0.0), xform=w_xf)
    wheel.add_cylinder(0.028, 0.024, 0.040, "gold_shiny", segments=12, base_center=(0.0, 0.008, 0.0), xform=w_xf)
    wheel.add_torus(0.084, 0.013, "gold_shiny", center=(0.0, 0.038, 0.0), major_segs=16, minor_segs=6, xform=w_xf)
    for ang_deg in (0.0, 72.0, 144.0, 216.0, 288.0):
        sp_xf = mat4_mul(w_xf, mat4_trs(pos=(0.0, 0.038, 0.0), rot_deg=(0.0, ang_deg, 90.0)))
        wheel.add_cylinder(0.0085, 0.0075, 0.084, "gold_shiny", segments=8, base_center=(0.0, 0.0, 0.0), xform=sp_xf)
    scene.add_node("SpinWheel", mesh=wheel, parent=d_idx)
    return scene.save(out_path)


def gen_loot_gold_statue(out_path: Path) -> int:
    """Compact ~0.52m tall solid-gold classical winged idol centered around (0,0,0) (y = -0.26 .. +0.26)."""
    scene = GLTFSceneBuilder("LootGoldStatue")
    ped = MeshBuilder("PedestalMesh")
    ped.add_cylinder(0.168, 0.152, 0.048, "marble_dark", segments=10, base_center=(0.0, -0.26, 0.0))
    ped.add_torus(0.148, 0.010, "gold_shiny", center=(0.0, -0.212, 0.0), major_segs=10, minor_segs=5)
    ped.add_cylinder(0.132, 0.116, 0.074, "marble_dark", segments=10, base_center=(0.0, -0.208, 0.0))
    ped.add_box((0.145, 0.040, 0.016), "gold_shiny", center=(0.0, -0.172, -0.122))
    p_idx = scene.add_node("Pedestal", mesh=ped)

    idol = MeshBuilder("GoldIdolMesh")
    # Sculpted 10-sided classical plinth, draped waist->chest torso, winged shoulders, crowned head & emerald-cyan diamond!
    idol.add_cylinder(0.105, 0.092, 0.026, "gold_shiny", segments=12, base_center=(0.0, -0.134, 0.0))
    idol.add_cylinder(0.062, 0.052, 0.075, "gold_shiny", segments=10, base_center=(0.0, -0.108, 0.0), scale_xz=(1.05, 0.85))
    idol.add_cylinder(0.052, 0.088, 0.115, "gold_shiny", segments=10, base_center=(0.0, -0.035, 0.0), scale_xz=(1.12, 0.82))
    idol.add_pill_capsule(0.050, 0.038, "gold_shiny", segments=12, cap_rings=4, base_center=(0.0, 0.078, 0.0))
    # Sunburst crown halo behind idol head
    halo_xf = mat4_trs(pos=(0.0, 0.135, +0.025), rot_deg=(90.0, 0.0, 0.0))
    idol.add_torus(0.068, 0.008, "gold_shiny", center=(0.0, 0.0, 0.0), major_segs=12, minor_segs=5, xform=halo_xf)
    # Upheld arms + swept faceted golden wings cradling the levitating diamond gem
    for sx in (-1, +1):
        arm_xf = mat4_trs(pos=(0.076 * sx, 0.055, 0.0), rot_deg=(0.0, 0.0, -28.0 * sx))
        idol.add_cylinder(0.022, 0.016, 0.145, "gold_shiny", segments=8, base_center=(0.0, 0.0, 0.0), xform=arm_xf)
        wing_xf = mat4_trs(pos=(0.068 * sx, 0.035, +0.028), rot_deg=(-12.0, -18.0 * sx, -44.0 * sx))
        idol.add_tapered_box((0.026, 0.055), (0.010, 0.022), 0.165, "gold_shiny", base_center=(0.0, 0.0, 0.0), xform=wing_xf)
    # Double-pyramid 8-faceted cut cyan diamond (top at y=+0.258 within compact [-0.26..+0.26])
    idol.add_cylinder(0.054, 0.014, 0.048, "emissive_cyan", segments=8, base_center=(0.0, 0.210, 0.0))
    idol.add_cylinder(0.054, 0.004, 0.044, "emissive_cyan", segments=8, base_center=(0.0, 0.0, 0.0),
                      xform=mat4_trs(pos=(0.0, 0.210, 0.0), rot_deg=(180.0, 0.0, 0.0)))
    scene.add_node("GoldIdol", mesh=idol, parent=p_idx)
    return scene.save(out_path)


def _build_vehicle_wheel(radius: float, width: float, rim_mat: str = "steel_bright") -> MeshBuilder:
    """
    16-segment sculpted vehicle tire & recessed 5-spoke alloy wheel centered at (0,0,0) with rotation axis along X.
    Exact bottom point stays at y = -radius so wheel translations at y = +radius kiss world Y = 0.000!
    """
    mb = MeshBuilder("WheelMesh")
    w_xf = mat4_trs(pos=(-width * 0.5, 0.0, 0.0), rot_deg=(0.0, 0.0, -90.0))
    # Chamfered sidewall shoulders + 16-segment rubber tire carcass (no penetrates below -radius!)
    chamfer = min(0.024, width * 0.12)
    mb.add_cylinder(radius * 0.94, radius, chamfer, "rubber_black", segments=16, base_center=(0.0, 0.0, 0.0), xform=w_xf)
    mb.add_cylinder(radius, radius, width - 2.0 * chamfer, "rubber_black", segments=16, base_center=(0.0, chamfer, 0.0), xform=w_xf)
    mb.add_cylinder(radius, radius * 0.94, chamfer, "rubber_black", segments=16, base_center=(0.0, width - chamfer, 0.0), xform=w_xf)
    # Dark recessed inner brake drum/rotor well
    mb.add_cylinder(radius * 0.66, radius * 0.66, width + 0.004, "cast_iron", segments=16, base_center=(0.0, -0.002, 0.0), xform=w_xf)
    # Outer & inner sculpted alloy rim lip rings + center hubcap + 5 radial alloy spokes on both faces
    for face_y, dir_s in ((0.004, -1.0), (width - 0.004, +1.0)):
        mb.add_torus(radius * 0.63, radius * 0.062, rim_mat, center=(0.0, face_y, 0.0), major_segs=16, minor_segs=6, xform=w_xf)
        mb.add_cylinder(
            radius * 0.22,
            radius * 0.19,
            0.020,
            rim_mat,
            segments=10,
            base_center=(0.0, face_y - (0.018 if dir_s < 0 else 0.002), 0.0),
            xform=w_xf,
        )
        for sp_i in range(5):
            ang = sp_i * 72.0
            sp_xf = mat4_mul(w_xf, mat4_trs(pos=(0.0, face_y, 0.0), rot_deg=(0.0, ang, 0.0)))
            mb.add_box((radius * 0.56, 0.016, radius * 0.13), rim_mat, center=(radius * 0.30, 0.0, 0.0), xform=sp_xf)
    return mb


def gen_prop_team_van(out_path: Path) -> int:
    """
    props/team_van.glb
    Season 3 Hero Giant Walk-In Mobile Command Box Truck (3.40m W x 7.40m L x 3.45m H, Y=0.0 grounded,
    front driver cab -Z, hollow walk-in ops bay +Z with y=0.50m ribbed deck & y=3.08m ceiling = 2.58m headroom,
    17.88-deg hydraulic walk-up rear ramp to z=+5.25m, 115-deg open barn doors, roof AC/satcom/LED bars).
    Nodes: VanChassis, RearRamp, RearDoorLeft, RearDoorRight, WheelFL, WheelFR, WheelRL, WheelRR,
           RetreatButtonBox -> RetreatButton.
    """
    scene = GLTFSceneBuilder("TeamVan")
    chassis = MeshBuilder("VanChassisMesh")

    # 1. Heavy-Duty Box-Truck Undercarriage & Ribbed Walk-In Cargo Deck Floor (top strictly at y = 0.500m!)
    chassis.add_box((2.56, 0.20, 7.08), "cast_iron", center=(0.0, 0.32, 0.0))
    chassis.add_box((3.36, 0.14, 5.45), "gunmetal", center=(0.0, 0.43, +0.975))  # Walk-in cargo floor slab (y=0.36..0.50)
    # 11 anti-slip diamond/extruded steel floor ribs across the walkable cargo deck (z=-1.45..+3.45)
    for rz_i in range(11):
        fz = -1.42 + rz_i * 0.48
        chassis.add_box((3.04, 0.008, 0.055), "galvanized_rib", center=(0.0, 0.504, fz))
    # Rear doorway sill hazard chevron bar at z=+3.63, y=0.502
    chassis.add_box((2.88, 0.010, 0.13), "ziptie_yellow", center=(0.0, 0.503, +3.63))
    for hx_i in range(-5, 6, 2):
        chassis.add_box((0.14, 0.012, 0.132), "rubber_black", center=(hx_i * 0.24, 0.504, +3.63))
    # Side saddle diesel fuel tanks & heavy steel underrun side skirts between axles
    for sx in (-1, +1):
        tank_xf = mat4_trs(pos=(1.36 * sx, 0.36, -0.55), rot_deg=(-90.0, 0.0, 0.0))
        chassis.add_cylinder(0.18, 0.18, 1.15, "safe_steel", segments=12, base_center=(0.0, 0.0, 0.0), xform=tank_xf)
        chassis.add_box((0.10, 0.16, 2.35), "gunmetal", center=(1.60 * sx, 0.38, +0.20))

    # 2. Detailed Walk-Around Front Driver Cab (z = -3.70..-1.75, x = -1.62..+1.62)
    # Heavy front steel push-bumper (z=-3.70..-3.52), tow shackles & front license plate
    chassis.add_tapered_box((3.32, 0.22), (3.24, 0.18), 0.28, "rubber_black", base_center=(0.0, 0.32, -3.60))
    chassis.add_box((2.10, 0.22, 0.08), "cast_iron", center=(0.0, 0.46, -3.69))
    chassis.add_box((0.42, 0.13, 0.03), "appliance_white", center=(0.0, 0.45, -3.72))
    chassis.add_box((0.38, 0.034, 0.034), "cloth_police_navy", center=(0.0, 0.49, -3.722))
    # Sloped armored engine nose & turbo hood scoop (z=-3.62..-2.82, y=0.50..1.46)
    chassis.add_tapered_box((3.16, 0.84), (3.04, 0.78), 0.92, "van_navy", base_center=(0.0, 0.50, -3.22), top_offset=(0.0, +0.06))
    chassis.add_tapered_box((1.95, 0.66), (1.72, 0.56), 0.08, "gunmetal", base_center=(0.0, 1.42, -3.18))
    # Louvered armored radiator grille + dual LED projector headlights & amber fog/turn lamps
    chassis.add_box((1.76, 0.52, 0.07), "rubber_black", center=(0.0, 0.98, -3.63))
    for gy in (0.80, 0.92, 1.04, 1.16):
        chassis.add_box((1.62, 0.038, 0.085), "steel_bright", center=(0.0, gy, -3.64))
    for sx in (-1, +1):
        chassis.add_box((0.48, 0.28, 0.07), "gunmetal", center=(1.18 * sx, 1.04, -3.62))
        chassis.add_box((0.40, 0.20, 0.08), "emissive_headlight", center=(1.18 * sx, 1.04, -3.63))
        chassis.add_box((0.26, 0.12, 0.08), "emissive_amber", center=(1.26 * sx, 0.74, -3.63))

    # Driver Cabin Lower Body, Doors, Framed Panoramic Windshield, Interior Seats/Dash/Wheel & Roof Fairing
    chassis.add_box((3.20, 0.98, 1.08), "van_navy", center=(0.0, 0.99, -2.29))  # Lower cab doors & floor (z=-2.83..-1.75)
    # Interior Cab Dashboard, Steering Wheel & Twin Tactical Bucket Seats (visible through windshield/side glass!)
    chassis.add_box((2.92, 0.42, 0.34), "cast_iron", center=(0.0, 1.42, -2.62))  # Dashboard console
    chassis.add_box((0.68, 0.16, 0.04), "phosphor_cyan_soft", center=(-0.74, 1.54, -2.44))  # Driver telemetry cluster
    chassis.add_box((0.52, 0.14, 0.04), "phosphor_amber_soft", center=(+0.04, 1.52, -2.44))  # Center GPS screen
    st_col_xf = mat4_trs(pos=(-0.74, 1.48, -2.46), rot_deg=(54.0, 0.0, 0.0))
    chassis.add_cylinder(0.028, 0.024, 0.28, "gunmetal", segments=8, base_center=(0.0, 0.0, 0.0), xform=st_col_xf)
    chassis.add_torus(0.18, 0.022, "rubber_black", center=(0.0, 0.28, 0.0), major_segs=12, minor_segs=6, xform=st_col_xf)
    for sx in (-1, +1):
        # Bucket seat cushion + reclined backrest + headrest
        chassis.add_box((0.62, 0.16, 0.56), "cloth_dark", center=(0.74 * sx, 1.08, -2.14))
        chassis.add_box((0.58, 0.68, 0.14), "cloth_dark", center=(0.74 * sx, 1.48, -1.90))
        chassis.add_box((0.34, 0.20, 0.12), "rubber_black", center=(0.74 * sx, 1.90, -1.89))

    # Cab A-pillars, B-pillars, Tinted Windshield + Wipers, Side Windows, West-Coast Mirrors & Aero Wind Fairing
    ws_xf = mat4_trs(pos=(0.0, 1.94, -2.68), rot_deg=(21.0, 0.0, 0.0))
    chassis.add_box((3.04, 0.96, 0.05), "rubber_black", center=(0.0, 0.0, 0.0), xform=ws_xf)
    for wx in (-0.74, +0.74):
        chassis.add_box((1.36, 0.82, 0.06), "glass_dark", center=(wx, 0.0, -0.006), xform=ws_xf)
        wpr_xf = mat4_mul(ws_xf, mat4_trs(pos=(wx - 0.12, -0.28, -0.04), rot_deg=(0.0, 0.0, -28.0)))
        chassis.add_box((0.56, 0.024, 0.02), "cast_iron", center=(0.0, 0.0, 0.0), xform=wpr_xf)
    for sx in (-1, +1):
        chassis.add_box((0.12, 1.02, 0.14), "van_navy", center=(1.54 * sx, 1.96, -1.84))  # Cab B-pillar
        chassis.add_box((0.06, 0.82, 0.72), "glass_dark", center=(1.57 * sx, 1.92, -2.26))  # Cab side window
        chassis.add_box((0.05, 0.05, 0.18), "steel_bright", center=(1.62 * sx, 1.32, -2.02))  # Cab door handle
        chassis.add_box((0.18, 0.06, 0.74), "galvanized_rib", center=(1.66 * sx, 0.44, -2.24))  # Cab entry step
        # West-Coast dual tubular steel side mirrors
        chassis.add_box((0.20, 0.035, 0.035), "steel_bright", center=(1.68 * sx, 2.18, -2.54))
        chassis.add_box((0.20, 0.035, 0.035), "steel_bright", center=(1.68 * sx, 1.66, -2.54))
        chassis.add_box((0.10, 0.48, 0.14), "rubber_black", center=(1.78 * sx, 1.92, -2.54))
        chassis.add_box((0.08, 0.42, 0.02), "safe_steel", center=(1.78 * sx, 1.92, -2.465))
    # Cab roof + streamlined upper wind deflector fairing rising smoothly to box roof y=3.28 + 5 amber DOT lights
    chassis.add_tapered_box((3.16, 1.06), (3.06, 0.96), 0.22, "van_navy", base_center=(0.0, 2.42, -2.26))
    chassis.add_tapered_box((3.24, 0.98), (3.34, 0.62), 0.64, "van_navy", base_center=(0.0, 2.64, -2.18), top_offset=(0.0, +0.16))
    for mx in (-1.10, -0.55, 0.0, +0.55, +1.10):
        chassis.add_box((0.11, 0.055, 0.07), "emissive_amber", center=(mx, 2.74, -2.58))

    # 3. Giant 6-Sided Walk-In Armored Operations Box (x=[-1.70..+1.70], z=[-1.75..+3.70], y=[0.50..3.30])
    # 3A. Cab Bulkhead Wall (z=-1.75..-1.60, y=0.50..3.10) with framed observation window & mounted fire extinguisher
    chassis.add_box((3.36, 1.15, 0.15), "van_navy", center=(0.0, 1.075, -1.675))
    chassis.add_box((3.36, 0.95, 0.15), "van_navy", center=(0.0, 2.625, -1.675))
    for sx in (-1, +1):
        chassis.add_box((1.12, 0.50, 0.15), "van_navy", center=(1.12 * sx, 1.90, -1.675))
    chassis.add_box((1.16, 0.54, 0.06), "rubber_black", center=(0.0, 1.90, -1.65))
    chassis.add_box((1.08, 0.46, 0.08), "glass_dark", center=(0.0, 1.90, -1.65))
    # Interior galvanized bulkhead cladding + mounted red fire extinguisher & med-pouch
    chassis.add_box((3.10, 1.10, 0.02), "galvanized_matte", center=(0.0, 1.06, -1.59))
    chassis.add_cylinder(0.075, 0.075, 0.42, "cloth_crimson", segments=10, base_center=(-1.34, 0.96, -1.51))
    chassis.add_cylinder(0.028, 0.022, 0.07, "gold_shiny", segments=8, base_center=(-1.34, 1.38, -1.51))

    # 3B. Solid Left & Right Armored Side Walls (outer x=+/-1.70, inner x=+/-1.56 -> clear 3.12m interior!)
    for sx in (-1, +1):
        chassis.add_box((0.09, 2.62, 5.45), "van_navy", center=(1.655 * sx, 1.81, +0.975))  # Outer armor skin
        chassis.add_box((0.05, 2.58, 5.38), "galvanized_matte", center=(1.585 * sx, 1.79, +0.96))  # Inner liner
        # Exterior armored rub-rails, tactical gold/navy trim stripe & flared wheel-well arches
        chassis.add_box((0.03, 0.14, 5.42), "gunmetal", center=(1.708 * sx, 0.62, +0.975))
        chassis.add_box((0.03, 0.11, 5.42), "gunmetal", center=(1.708 * sx, 1.88, +0.975))
        chassis.add_box((0.025, 0.09, 5.36), "ziptie_yellow", center=(1.710 * sx, 1.24, +0.975))
        for wz in (-2.48, +2.05):
            chassis.add_tapered_box((0.16, 1.16), (0.13, 0.92), 0.34, "rubber_black", base_center=(1.64 * sx, 0.56, wz))
        # Interior vertical steel structural ribs along cargo walls
        for rz in (-1.10, +0.10, +1.30, +2.50):
            chassis.add_box((0.035, 2.54, 0.065), "gunmetal", center=(1.545 * sx, 1.78, rz))

    # 3C. Solid Walk-On Box Roof (y=3.08..3.30 -> 2.58m interior standing/jumping headroom!)
    chassis.add_tapered_box((3.42, 5.48), (3.34, 5.42), 0.22, "van_navy", base_center=(0.0, 3.08, +0.975))
    # Interior Ceiling Steel Trusses & 3 Recessed Warm/Cyan Industrial LED Light Troffers (y=3.04..3.08)
    for tz in (-1.35, -0.20, +0.95, +2.10, +3.20):
        chassis.add_box((3.10, 0.045, 0.075), "gunmetal", center=(0.0, 3.06, tz))
    for lz in (-0.78, +0.95, +2.62):
        chassis.add_box((1.68, 0.042, 0.24), "gunmetal", center=(0.0, 3.065, lz))
        chassis.add_box((1.52, 0.018, 0.14), "led_warm_soft", center=(0.0, 3.042, lz))
        chassis.add_box((1.52, 0.014, 0.032), "phosphor_cyan_soft", center=(0.0, 3.043, lz + 0.08))
    # Exterior Rooftop Equipment (y=3.30..3.45): Matte Slate-Grey HVAC AC Unit (0 skylight burnout!), Satcom & Roof Rack
    chassis.add_tapered_box((1.12, 1.24), (0.98, 1.10), 0.14, "hvac_slate_grey", base_center=(-0.22, 3.30, -0.45))
    for l_z in (-0.75, -0.55, -0.35, -0.15):
        chassis.add_box((0.76, 0.016, 0.045), "gunmetal", center=(-0.22, 3.442, l_z))
    chassis.add_cylinder(0.28, 0.25, 0.024, "gunmetal", segments=12, base_center=(-0.22, 3.435, -0.45))
    chassis.add_cylinder(0.40, 0.16, 0.13, "safe_steel", segments=14, base_center=(+0.68, 3.30, +1.05))  # Satcom radome
    for sx in (-1, +1):
        chassis.add_box((0.06, 0.06, 5.10), "gunmetal", center=(1.48 * sx, 3.33, +0.98))
        chassis.add_cylinder(0.012, 0.006, 0.15, "steel_bright", segments=6, base_center=(1.32 * sx, 3.30, -1.35))

    # 3D. Rear Doorway Pillars & RearHeader Lintel (z=+3.54..+3.70, clear doorway = 2.88m W x 2.32m H!)
    chassis.add_box((3.40, 0.48, 0.18), "van_navy", center=(0.0, 3.06, +3.62))  # RearHeader lintel (y=2.82..3.30)
    chassis.add_box((0.92, 0.08, 0.06), "gunmetal", center=(0.0, 2.90, +3.72))  # Rear work floodlight housing
    chassis.add_box((0.82, 0.045, 0.04), "emissive_headlight", center=(0.0, 2.89, +3.74))
    for rx_m in (-0.36, 0.0, +0.36):
        chassis.add_box((0.10, 0.045, 0.04), "emissive_red", center=(rx_m, 3.20, +3.72))
    for sx in (-1, +1):
        chassis.add_box((0.26, 2.34, 0.18), "van_navy", center=(1.57 * sx, 1.66, +3.62))  # Rear corner pillars
        chassis.add_box((0.28, 0.24, 0.22), "rubber_black", center=(1.56 * sx, 0.40, +3.66))  # Rear bumper pods
        # Recessed vertical brake / amber turn / white reverse taillight towers
        chassis.add_box((0.14, 0.64, 0.05), "rubber_black", center=(1.57 * sx, 1.24, +3.70))
        chassis.add_box((0.10, 0.28, 0.06), "emissive_red", center=(1.57 * sx, 1.38, +3.71))
        chassis.add_box((0.10, 0.14, 0.06), "emissive_amber", center=(1.57 * sx, 1.12, +3.71))
        chassis.add_box((0.10, 0.10, 0.06), "emissive_headlight", center=(1.57 * sx, 0.98, +3.71))

    van_idx = scene.add_node("VanChassis", mesh=chassis)

    # 4. Walk-Up Hydraulic Rear Tailgate Ramp (17.88-deg slope from (0, 0.50, +3.70) to (0, 0.00, +5.25), width 2.84m!)
    ramp_mb = MeshBuilder("RearRampMesh")
    yz_ramp = [
        (0.395, 3.70),  # Hinge bottom
        (0.500, 3.70),  # Hinge top flush with y=0.500 cargo deck!
        (0.008, 5.25),  # Ground toe top feather edge
        (0.000, 5.25),  # Ground toe tip (exact Y=0.000!)
        (0.000, 4.96),  # Flat ground contact heel (exact Y=0.000!)
    ]
    ring_l = [(-1.42, py, pz) for py, pz in yz_ramp]
    ring_r = [(+1.42, py, pz) for py, pz in yz_ramp]
    ramp_mb.add_loft([ring_l, ring_r], "galvanized_matte", cap_bottom=True, cap_top=True)
    # Sloped ramp coordinate frame (+17.88 deg around X maps +Z downward along the 1.55m / 0.50m ramp slope!)
    ramp_slope_xf = mat4_trs(pos=(0.0, 0.500, +3.70), rot_deg=(+17.88, 0.0, 0.0))
    for cl_i in range(8):
        cz_local = 0.18 + cl_i * 0.185
        ramp_mb.add_box((2.60, 0.010, 0.042), "galvanized_rib", center=(0.0, 0.005, cz_local), xform=ramp_slope_xf)
    for sx in (-1, +1):
        ramp_mb.add_box((0.08, 0.055, 1.56), "ziptie_yellow", center=(1.38 * sx, 0.026, 0.80), xform=ramp_slope_xf)
        for st_i in range(4):
            ramp_mb.add_box((0.084, 0.058, 0.16), "rubber_black", center=(1.38 * sx, 0.026, 0.22 + st_i * 0.38), xform=ramp_slope_xf)
        # Hydraulic actuator strut under ramp corners
        hyd_xf = mat4_trs(pos=(1.32 * sx, 0.34, +3.66), rot_deg=(+11.0, 0.0, 0.0))
        ramp_mb.add_cylinder(0.032, 0.028, 0.62, "steel_bright", segments=8,
                             base_center=(0.0, 0.0, 0.0),
                             xform=mat4_mul(hyd_xf, mat4_rot_x(math.radians(90.0))))
    scene.add_node("RearRamp", mesh=ramp_mb, parent=van_idx)

    # 5. Wide-Open 115-Degree Rear Armored Barn Doors (+Z hinges at x=+/-1.62, y=1.66, z=+3.70)
    for side, dname in ((-1, "RearDoorLeft"), (+1, "RearDoorRight")):
        door_mb = MeshBuilder(f"{dname}Mesh")
        cx = -0.71 * side
        door_mb.add_box((1.42, 2.26, 0.085), "van_navy", center=(cx, 0.0, 0.0))
        door_mb.add_box((1.30, 2.12, 0.018), "galvanized_matte", center=(cx, 0.0, -0.045))
        door_mb.add_box((1.24, 0.14, 0.022), "ziptie_yellow", center=(cx, -0.78, -0.048))
        # Upper armored viewport glass + vertical chrome locking cam-rod
        door_mb.add_box((0.92, 0.66, 0.098), "rubber_black", center=(cx, +0.48, 0.0))
        door_mb.add_box((0.84, 0.58, 0.110), "glass_dark", center=(cx, +0.48, 0.0))
        door_mb.add_cylinder(0.016, 0.016, 2.16, "steel_bright", segments=8, base_center=(-1.24 * side, -1.08, +0.056))
        door_mb.add_box((0.05, 0.22, 0.11), "steel_bright", center=(-1.16 * side, -0.14, +0.04))
        scene.add_node(
            dname,
            mesh=door_mb,
            parent=van_idx,
            translation=(1.62 * side, 1.66, +3.70),
            rotation_deg=(0.0, +115.0 * side, 0.0),
        )

    # 6. 4 Heavy-Duty 16-Segment Box-Truck Alloy Wheels (r=0.45 -> center at Y=0.45 so tires kiss Y=0.000!)
    wheel_specs = [
        ("WheelFL", (-1.55, 0.45, -2.48)),
        ("WheelFR", (+1.55, 0.45, -2.48)),
        ("WheelRL", (-1.55, 0.45, +2.05)),
        ("WheelRR", (+1.55, 0.45, +2.05)),
    ]
    for wname, wpos in wheel_specs:
        scene.add_node(wname, mesh=_build_vehicle_wheel(0.45, 0.28, "steel_bright"), parent=van_idx, translation=wpos)

    # 6B. Armored Diamond-Plate Interior Rear Wheel-Well Housings (WheelWellArchL/R: 0 bare tire inside cargo bay!)
    for sx, arch_name in ((-1, "WheelWellArchL"), (+1, "WheelWellArchR")):
        arch_mb = MeshBuilder(f"{arch_name}Mesh")
        arch_mb.add_tapered_box(
            (0.22, 1.16),
            (0.20, 0.88),
            0.45,
            "gunmetal",
            base_center=(1.46 * sx, 0.500, +2.05),
        )
        arch_mb.add_box((0.18, 0.014, 0.84), "galvanized_rib", center=(1.46 * sx, 0.956, +2.05))
        arch_mb.add_box((0.024, 0.032, 0.88), "ziptie_yellow", center=(1.36 * sx, 0.942, +2.05))
        scene.add_node(arch_name, mesh=arch_mb, parent=van_idx)

    # 7. Interior Right-Rear Early Retreat Console (RetreatButtonBox -> RetreatButton facing inward -X!)
    box_mb = MeshBuilder("RetreatButtonBoxMesh")
    box_mb.add_box((0.14, 0.34, 0.26), "ziptie_yellow", center=(0.0, 0.0, 0.0))
    box_mb.add_box((0.15, 0.06, 0.27), "rubber_black", center=(0.0, 0.13, 0.0))
    box_mb.add_box((0.02, 0.045, 0.18), "phosphor_green_soft", center=(-0.072, 0.08, 0.0))
    btn_box_idx = scene.add_node("RetreatButtonBox", mesh=box_mb, parent=van_idx, translation=(+1.46, 1.52, +3.36))

    btn_mb = MeshBuilder("RetreatButtonMesh")
    btn_xf = mat4_trs(pos=(-0.07, -0.03, 0.0), rot_deg=(0.0, 0.0, +90.0))
    btn_mb.add_cylinder(0.064, 0.064, 0.024, "gunmetal", segments=12, base_center=(0.0, 0.0, 0.0), xform=btn_xf)
    btn_mb.add_cylinder(0.050, 0.045, 0.046, "emissive_red", segments=12, base_center=(0.0, 0.022, 0.0), xform=btn_xf)
    scene.add_node("RetreatButton", mesh=btn_mb, parent=btn_box_idx)

    return scene.save(out_path)


def gen_prop_stealable_sedan(out_path: Path) -> int:
    """
    props/stealable_sedan.glb (& props/stealable_car.glb)
    Hero Neo-Noir Metallic Crimson & Brushed-Chrome Luxury GT Fastback Coupe-Sedan
    (1.94m W x 1.41m H x 4.36m L, grounded Y=0.0, front -Z, visible cockpit seats/steering/dash,
    chrome waterfall grille, dual cyan-halo LED headlights, recessed full-width red LED taillight bar,
    ducktail rear spoiler, quad chrome exhausts & 16-seg gold 5-spoke GT alloy wheels).
    Nodes: SedanBody, WheelFL, WheelFR, WheelRL, WheelRR.
    """
    scene = GLTFSceneBuilder("StealableSedan")
    body = MeshBuilder("SedanBodyMesh")

    # 1. Aerodynamic Undertray, Front Chin Splitter (-Z), Carbon Side Skirts & Rear Diffuser (+Z)
    body.add_box((1.74, 0.09, 4.02), "cast_iron", center=(0.0, 0.25, 0.0))
    body.add_tapered_box((1.92, 0.26), (1.86, 0.20), 0.14, "rubber_black", base_center=(0.0, 0.20, -2.08))
    body.add_box((1.94, 0.032, 0.12), "gunmetal", center=(0.0, 0.205, -2.16))  # Front aero splitter lip
    body.add_tapered_box((1.90, 0.24), (1.84, 0.18), 0.15, "rubber_black", base_center=(0.0, 0.21, +2.07))
    for df_x in (-0.34, -0.11, +0.11, +0.34):
        body.add_box((0.026, 0.11, 0.12), "gunmetal", center=(df_x, 0.25, +2.15))  # Rear aero diffuser strakes

    # 2. Low-Slung Sculpted Metallic-Crimson GT Fastback Body (Hood -Z -> Wide-Body Waist -> Muscular Haunches +Z)
    body.add_tapered_box(
        (1.88, 1.44),
        (1.76, 1.36),
        0.48,
        "car_crimson_metallic",
        base_center=(0.0, 0.30, -1.42),
        top_offset=(0.0, +0.08),
    )
    # Beveled hood power dome, twin gunmetal hood aero vents & chrome hood crest
    body.add_tapered_box((1.38, 1.16), (1.16, 1.04), 0.062, "car_crimson_metallic", base_center=(0.0, 0.77, -1.34))
    for sx in (-1, +1):
        v_xf = mat4_trs(pos=(0.38 * sx, 0.805, -1.38), rot_deg=(3.0, -8.0 * sx, 0.0))
        body.add_box((0.16, 0.022, 0.34), "gunmetal", center=(0.0, 0.0, 0.0), xform=v_xf)
    body.add_box((0.045, 0.032, 0.09), "chrome_trim", center=(0.0, 0.825, -1.96))

    # Central cabin lower doors & sculpted beltline shoulders
    body.add_tapered_box((1.92, 1.60), (1.86, 1.56), 0.56, "car_crimson_metallic", base_center=(0.0, 0.29, +0.04))
    # Muscular rear fastback haunches + sculpted trunk deck + integrated carbon ducktail spoiler
    body.add_tapered_box(
        (1.90, 1.38),
        (1.78, 1.28),
        0.55,
        "car_crimson_metallic",
        base_center=(0.0, 0.30, +1.46),
        top_offset=(0.0, -0.04),
    )
    sp_xf = mat4_trs(pos=(0.0, 0.885, +2.06), rot_deg=(-14.0, 0.0, 0.0))
    body.add_tapered_box((1.68, 0.15), (1.58, 0.11), 0.055, "gunmetal", base_center=(0.0, 0.0, 0.0), xform=sp_xf)

    # 3. Open-Pillared Tinted Greenhouse Cabin + Visible Interior Seats, Steering Wheel & Glowing Dash!
    # Interior cockpit tub, 2 leather sport bucket seats, steering wheel & glowing telemetry dash
    body.add_box((1.48, 0.18, 1.68), "cloth_dark", center=(0.0, 0.78, +0.04))
    body.add_box((1.46, 0.20, 0.28), "cast_iron", center=(0.0, 0.92, -0.62))  # Interior dashboard
    body.add_box((0.36, 0.085, 0.03), "phosphor_cyan_soft", center=(-0.40, 0.98, -0.48))  # Digital gauge cluster
    body.add_box((0.26, 0.080, 0.03), "phosphor_amber_soft", center=(+0.02, 0.96, -0.48))  # Center nav screen
    sw_xf = mat4_trs(pos=(-0.40, 0.96, -0.45), rot_deg=(68.0, 0.0, 0.0))
    body.add_torus(0.115, 0.016, "rubber_black", center=(0.0, 0.0, 0.0), major_segs=10, minor_segs=5, xform=sw_xf)
    for sx in (-1, +1):
        st_xf = mat4_trs(pos=(0.40 * sx, 0.98, +0.16), rot_deg=(-14.0, 0.0, 0.0))
        body.add_tapered_box((0.40, 0.14), (0.32, 0.10), 0.36, "cloth_dark", base_center=(0.0, -0.14, 0.0), xform=st_xf)
        body.add_box((0.20, 0.13, 0.09), "cloth_crimson", center=(0.40 * sx, 1.18, +0.22))  # Sport headrest

    # Raked front windshield (-Z -> +Z roof), fastback rear glass (+Z -> -Z roof), sloped side windows & flush A/B/C pillars
    # Single clean tapered glass greenhouse (y=0.79..1.34): front raked back (-1.00 -> -0.46), rear raked forward (+1.10 -> +0.58, clear of z=+1.14 TrunkLidPivot!)
    body.add_tapered_box(
        (1.66, 2.10),
        (1.36, 1.04),
        0.55,
        "glass_dark",
        base_center=(0.0, 0.79, +0.05),
        top_offset=(0.0, +0.01),
    )
    # Solid walkable crimson coupe roof cap (y=1.335..1.403, z=-0.51..+0.63) + shark-fin GPS antenna
    body.add_tapered_box((1.42, 1.14), (1.34, 1.06), 0.068, "car_crimson_metallic", base_center=(0.0, 1.335, +0.06))
    body.add_tapered_box((0.05, 0.15), (0.015, 0.055), 0.062, "gunmetal", base_center=(0.0, 1.40, +0.44))
    for sx in (-1, +1):
        # Backward-raked A-pillar (-Z cowl -> roof, 0 snowplow!), flush tumbled B-pillar & forward-raked fastback C-pillar (+Z haunch -> roof, 0 horns!)
        body.add_tapered_box(
            (0.085, 0.11),
            (0.075, 0.10),
            0.535,
            "car_crimson_metallic",
            base_center=(0.80 * sx, 0.81, -0.96),
            top_offset=(-0.12 * sx, +0.49),
        )
        body.add_tapered_box(
            (0.040, 0.090),
            (0.036, 0.082),
            0.51,
            "rubber_black",
            base_center=(0.815 * sx, 0.83, +0.06),
            top_offset=(-0.135 * sx, 0.0),
        )
        body.add_tapered_box(
            (0.12, 0.16),
            (0.090, 0.13),
            0.515,
            "car_crimson_metallic",
            base_center=(0.80 * sx, 0.83, +1.05),
            top_offset=(-0.12 * sx, -0.47),
        )
        body.add_box((0.022, 0.024, 1.14), "chrome_trim", center=(0.705 * sx, 1.345, +0.06))
        # Lower carbon side-skirt blade, chrome rocker spear, flush chrome door handles, aero mirrors & wheel arches
        body.add_box((0.06, 0.07, 1.72), "rubber_black", center=(0.94 * sx, 0.28, +0.04))
        body.add_box((0.026, 0.034, 1.58), "chrome_trim", center=(0.955 * sx, 0.48, +0.04))
        body.add_box((0.028, 0.028, 0.14), "chrome_trim", center=(0.945 * sx, 0.74, -0.14))
        body.add_box((0.028, 0.028, 0.14), "chrome_trim", center=(0.945 * sx, 0.74, +0.48))
        # Twin-stalk aero wing mirror
        body.add_box((0.09, 0.026, 0.04), "gunmetal", center=(0.88 * sx, 0.90, -0.68))
        body.add_tapered_box((0.15, 0.10), (0.12, 0.08), 0.075, "car_crimson_metallic", base_center=(0.95 * sx, 0.90, -0.68))
        body.add_box((0.11, 0.058, 0.018), "safe_steel", center=(0.96 * sx, 0.938, -0.632))
        for wz in (-1.34, +1.34):
            body.add_tapered_box((0.12, 0.84), (0.09, 0.64), 0.23, "rubber_black", base_center=(0.92 * sx, 0.48, wz))
        # Quad chrome exhaust pipes (twin tips per side!)
        for ex_off in (-0.055, +0.055):
            ex_xf = mat4_trs(pos=((0.58 + ex_off) * sx, 0.255, +2.19), rot_deg=(90.0, 0.0, 0.0))
            body.add_cylinder(0.030, 0.030, 0.12, "chrome_trim", segments=10, base_center=(0.0, 0.0, 0.0), xform=ex_xf)

    # 4. Chrome Waterfall Grille, Dual Halo LED Headlights (-Z), License Plates & Recessed Red LED Taillight Bar (+Z)
    body.add_tapered_box((0.98, 0.06), (0.88, 0.06), 0.28, "chrome_trim", base_center=(0.0, 0.41, -2.13))
    body.add_tapered_box((0.90, 0.066), (0.80, 0.066), 0.23, "rubber_black", base_center=(0.0, 0.435, -2.135))
    for gx in (-0.32, -0.19, -0.06, +0.06, +0.19, +0.32):
        body.add_box((0.022, 0.21, 0.072), "chrome_trim", center=(gx, 0.54, -2.14))
    body.add_box((0.38, 0.105, 0.026), "appliance_white", center=(0.0, 0.32, -2.18))
    body.add_box((0.38, 0.105, 0.026), "ziptie_yellow", center=(0.0, 0.48, +2.15))
    for sx in (-1, +1):
        hl_xf = mat4_trs(pos=(0.68 * sx, 0.61, -2.11), rot_deg=(0.0, -8.0 * sx, -5.0 * sx))
        body.add_box((0.38, 0.14, 0.06), "gunmetal", center=(0.0, 0.0, 0.0), xform=hl_xf)
        body.add_box((0.32, 0.085, 0.068), "emissive_headlight", center=(0.0, -0.01, -0.004), xform=hl_xf)
        body.add_box((0.34, 0.024, 0.072), "phosphor_cyan_soft", center=(0.0, +0.048, -0.006), xform=hl_xf)  # Halo DRL brow
        body.add_box((0.14, 0.048, 0.065), "emissive_amber", center=(0.79 * sx, 0.44, -2.12))
    # Full-width smoked rear taillight channel + glowing ruby-red LED blade & twin brake blocks
    body.add_box((1.72, 0.14, 0.055), "rubber_black", center=(0.0, 0.68, +2.12))
    body.add_box((1.64, 0.042, 0.064), "emissive_red", center=(0.0, 0.70, +2.13))
    for sx in (-1, +1):
        body.add_box((0.36, 0.095, 0.066), "emissive_red", center=(0.64 * sx, 0.67, +2.132))
        body.add_box((0.14, 0.032, 0.066), "led_warm_soft", center=(0.64 * sx, 0.61, +2.132))  # Reverse lamp strip

    s_idx = scene.add_node("SedanBody", mesh=body)

    for wname, wpos in [
        ("WheelFL", (-0.90, 0.34, -1.34)),
        ("WheelFR", (+0.90, 0.34, -1.34)),
        ("WheelRL", (-0.90, 0.34, +1.34)),
        ("WheelRR", (+0.90, 0.34, +1.34)),
    ]:
        scene.add_node(wname, mesh=_build_vehicle_wheel(0.34, 0.24, "gold_shiny"), parent=s_idx, translation=wpos)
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
    Hero cozy suburban/mansion single bed with slatted walnut headboard, turned finial posts,
    piped mattress, twin fluffed pillows & draped quilted duvet (base at Y=0, ~1.14m W x 0.86m H x 2.06m L).
    Nodes: BedFrame, Mattress, Pillow, Blanket.
    """
    scene = GLTFSceneBuilder("BedSingle")
    frame = MeshBuilder("BedFrameMesh")
    # 4 chamfered walnut corner posts grounded at Y=0.000 + decorative turned top finials
    for lx in (-0.52, +0.52):
        for lz, lh in ((-0.98, 0.80), (+0.98, 0.54)):
            frame.add_tapered_box((0.082, 0.082), (0.072, 0.072), lh, "wood_walnut", base_center=(lx, 0.0, lz))
            frame.add_cylinder(0.044, 0.032, 0.024, "wood_warm", segments=10, base_center=(lx, lh, lz))
            frame.add_uv_sphere(0.034, "wood_walnut", center=(lx, lh + 0.042, lz), segments=10, rings_count=5)
    # Beveled side apron rails & recessed slat deck
    frame.add_box((1.08, 0.14, 1.98), "wood_warm", center=(0.0, 0.24, 0.0))
    for sx in (-1, +1):
        frame.add_box((0.036, 0.16, 1.92), "wood_walnut", center=(0.53 * sx, 0.245, 0.0))
    # Architectural slatted headboard (-Z, z=-0.98): lower rail, crowned arch top rail & 7 vertical slats
    frame.add_box((0.98, 0.10, 0.056), "wood_walnut", center=(0.0, 0.37, -0.98))
    frame.add_tapered_box((1.06, 0.068), (1.02, 0.056), 0.065, "wood_walnut", base_center=(0.0, 0.755, -0.98))
    for sx_i in range(-3, 4):
        frame.add_box((0.068, 0.34, 0.032), "wood_warm", center=(sx_i * 0.135, 0.59, -0.98))
    # Recessed-panel footboard (+Z, z=+0.98)
    frame.add_box((0.98, 0.065, 0.056), "wood_walnut", center=(0.0, 0.34, +0.98))
    frame.add_box((1.02, 0.058, 0.062), "wood_walnut", center=(0.0, 0.51, +0.98))
    frame.add_box((0.88, 0.12, 0.034), "wood_warm", center=(0.0, 0.425, +0.98))
    f_idx = scene.add_node("BedFrame", mesh=frame)

    matt = MeshBuilder("MattressMesh")
    matt.add_tapered_box((1.02, 1.88), (1.00, 1.86), 0.14, "cloth_civ_cream", base_center=(0.0, 0.31, 0.0))
    matt.add_tapered_box((1.00, 1.86), (0.95, 1.81), 0.032, "paper_white", base_center=(0.0, 0.45, 0.0))
    m_idx = scene.add_node("Mattress", mesh=matt, parent=f_idx)

    # Layered fluffed bolster & angled sleeping pillow with rounded capsule lofting
    pil = MeshBuilder("PillowMesh")
    pil.add_tapered_box((0.76, 0.32), (0.68, 0.25), 0.075, "cloth_civ_cream", base_center=(0.0, 0.478, -0.73))
    up_pil_xf = mat4_trs(pos=(0.0, 0.545, -0.66), rot_deg=(11.0, 0.0, 0.0))
    pil.add_tapered_box((0.68, 0.34), (0.56, 0.24), 0.088, "paper_white", base_center=(0.0, -0.02, 0.0), xform=up_pil_xf)
    pil_cap_xf = mat4_mul(up_pil_xf, mat4_trs(pos=(-0.24, 0.025, 0.0), rot_deg=(0.0, 0.0, -90.0)))
    pil.add_pill_capsule(0.052, 0.48, "paper_white", segments=10, cap_rings=3, base_center=(0.0, 0.0, 0.0), scale_xz=(1.0, 2.3), xform=pil_cap_xf)
    scene.add_node("Pillow", mesh=pil, parent=m_idx)

    # Draped quilted duvet blanket with overhanging side skirts, baffle quilting & crisp folded sheet cuff
    blk = MeshBuilder("BlanketMesh")
    blk.add_tapered_box((1.07, 1.28), (1.02, 1.24), 0.185, "cloth_civ_teal", base_center=(0.0, 0.315, +0.28))
    for sx in (-1, +1):
        drape_xf = mat4_trs(pos=(0.532 * sx, 0.37, +0.28), rot_deg=(0.0, 0.0, -7.0 * sx))
        blk.add_box((0.036, 0.21, 1.24), "cloth_civ_teal", center=(0.0, 0.0, 0.0), xform=drape_xf)
    # Soft quilted top baffle puffs
    for qz in (-0.06, +0.22, +0.50, +0.76):
        blk.add_tapered_box((0.96, 0.22), (0.90, 0.18), 0.024, "cloth_civ_teal", base_center=(0.0, 0.498, qz))
    # Folded white sheet turn-down cuff at head of blanket
    blk.add_tapered_box((1.08, 0.20), (1.04, 0.17), 0.044, "paper_white", base_center=(0.0, 0.488, -0.26))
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
    Lush multi-clustered 10-lobed faceted green shrub for yard corpse HidingSpot3D (base at Y=0, ~1.78m W x 1.26m H).
    Nodes: BushStems, FoliageCluster.
    """
    scene = GLTFSceneBuilder("BushFoliage")
    stems = MeshBuilder("BushStemsMesh")
    for sx, sz, rx, rz in (
        (-0.22, -0.10, 8.0, 16.0),
        (+0.24, +0.12, -10.0, -18.0),
        (0.0, -0.05, 12.0, 5.0),
        (-0.12, +0.18, -14.0, 12.0),
        (+0.14, -0.16, 14.0, -11.0),
    ):
        st_xf = mat4_trs(pos=(sx, 0.0, sz), rot_deg=(rx, 0.0, rz))
        stems.add_cylinder(0.068, 0.036, 0.46, "wood_walnut", segments=8, base_center=(0.0, 0.0, 0.0), xform=st_xf)
    st_idx = scene.add_node("BushStems", mesh=stems)

    leaves = MeshBuilder("FoliageClusterMesh")
    lobe_specs = [
        ((0.0, 0.62, 0.0), 0.62, (1.22, 0.92, 1.15), "foliage_mid"),
        ((-0.48, 0.48, -0.18), 0.46, (1.06, 0.88, 1.02), "foliage_dark"),
        ((+0.50, 0.50, -0.14), 0.45, (1.06, 0.90, 1.02), "foliage_bright"),
        ((-0.36, 0.45, +0.36), 0.44, (1.08, 0.85, 0.98), "foliage_mid"),
        ((+0.38, 0.44, +0.34), 0.43, (1.04, 0.85, 1.00), "foliage_dark"),
        ((0.02, 0.42, -0.44), 0.40, (1.10, 0.84, 0.96), "foliage_mid"),
        ((-0.24, 0.80, +0.08), 0.36, (1.08, 0.84, 1.02), "foliage_bright"),
        ((+0.26, 0.78, -0.06), 0.35, (1.04, 0.84, 1.04), "foliage_mid"),
        ((0.04, 0.92, -0.04), 0.38, (1.12, 0.82, 1.06), "foliage_bright"),
    ]
    for lpos, lrad, lscale, lmat in lobe_specs:
        leaves.add_uv_sphere(lrad, lmat, center=lpos, segments=9, rings_count=5, scale=lscale)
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
    """Lush 6-tier sculpted faceted conifer pine tree with root buttresses & boughs (~4.60m tall, base at Y=0)."""
    scene = GLTFSceneBuilder("PineTree")
    trunk = MeshBuilder("TreeTrunkMesh")
    trunk.add_cylinder(0.30, 0.19, 0.42, "wood_walnut", segments=10, base_center=(0.0, 0.0, 0.0))
    for r_ang in (0.0, 90.0, 180.0, 270.0):
        rt_xf = mat4_trs(pos=(0.0, 0.0, 0.0), rot_deg=(0.0, r_ang, 28.0))
        trunk.add_tapered_box((0.12, 0.10), (0.06, 0.05), 0.38, "wood_walnut", base_center=(0.14, 0.0, 0.0), xform=rt_xf)
    trunk.add_cylinder(0.19, 0.11, 1.48, "wood_walnut", segments=10, base_center=(0.0, 0.42, 0.0))
    for by, b_ang in ((0.95, 25.0), (1.32, 145.0), (1.65, 265.0)):
        b_xf = mat4_trs(pos=(0.0, by, 0.0), rot_deg=(0.0, b_ang, -56.0))
        trunk.add_cylinder(0.065, 0.032, 0.55, "wood_walnut", segments=6, base_center=(0.0, 0.0, 0.0), xform=b_xf)
    t_idx = scene.add_node("TreeTrunk", mesh=trunk)

    canopy = MeshBuilder("PineCanopyMesh")
    tiers = [
        (0.92, 1.45, 0.34, 1.02, "foliage_dark", 0.0),
        (1.54, 1.26, 0.28, 0.96, "foliage_dark", 18.0),
        (2.14, 1.06, 0.22, 0.92, "foliage_mid", 36.0),
        (2.70, 0.86, 0.16, 0.88, "foliage_mid", 54.0),
        (3.24, 0.64, 0.10, 0.82, "foliage_bright", 72.0),
        (3.78, 0.42, 0.015, 0.82, "foliage_bright", 90.0),
    ]
    for y0, r_bot, r_top, h, mat, yaw in tiers:
        canopy.add_cylinder(
            r_bot,
            r_top,
            h,
            mat,
            segments=9,
            base_center=(0.0, 0.0, 0.0),
            xform=mat4_trs(pos=(0.0, y0, 0.0), rot_deg=(0.0, yaw, 0.0)),
        )
    scene.add_node("PineCanopy", mesh=canopy, parent=t_idx)
    return scene.save(out_path)


def gen_prop_oak_tree(out_path: Path) -> int:
    """Broad sculpted deciduous yard oak tree with flared roots, 4 boughs & 8 canopy crowns (~4.20m tall, base at Y=0)."""
    scene = GLTFSceneBuilder("OakTree")
    trunk = MeshBuilder("TreeTrunkMesh")
    trunk.add_cylinder(0.34, 0.22, 0.48, "wood_walnut", segments=10, base_center=(0.0, 0.0, 0.0))
    trunk.add_cylinder(0.22, 0.16, 1.38, "wood_walnut", segments=10, base_center=(0.0, 0.48, 0.0))
    for bx, bz, rx, rz in (
        (-0.04, 0.0, 14.0, 28.0),
        (+0.04, -0.03, -18.0, -26.0),
        (0.0, +0.04, 26.0, -8.0),
        (-0.03, -0.04, -22.0, 16.0),
    ):
        b_xf = mat4_trs(pos=(bx, 1.62, bz), rot_deg=(rx, 0.0, rz))
        trunk.add_cylinder(0.115, 0.055, 0.92, "wood_walnut", segments=8, base_center=(0.0, 0.0, 0.0), xform=b_xf)
    t_idx = scene.add_node("TreeTrunk", mesh=trunk)

    canopy = MeshBuilder("OakCanopyMesh")
    crowns = [
        ((0.0, 2.86, 0.0), 1.06, (1.16, 0.95, 1.12), "foliage_mid"),
        ((-0.74, 2.48, -0.26), 0.78, (1.06, 0.88, 1.00), "foliage_dark"),
        ((+0.76, 2.55, -0.22), 0.76, (1.04, 0.90, 1.04), "foliage_bright"),
        ((-0.46, 2.52, +0.60), 0.74, (1.06, 0.86, 0.98), "foliage_mid"),
        ((+0.50, 2.45, +0.54), 0.72, (1.02, 0.86, 1.02), "foliage_dark"),
        ((0.02, 2.46, -0.72), 0.68, (1.04, 0.85, 1.00), "foliage_mid"),
        ((-0.32, 3.25, -0.18), 0.62, (1.06, 0.84, 1.02), "foliage_bright"),
        ((0.06, 3.58, -0.06), 0.68, (1.10, 0.85, 1.05), "foliage_bright"),
    ]
    for cpos, crad, cscale, cmat in crowns:
        canopy.add_uv_sphere(crad, cmat, center=cpos, segments=9, rings_count=5, scale=cscale)
    scene.add_node("OakCanopy", mesh=canopy, parent=t_idx)
    return scene.save(out_path)


def gen_prop_street_mailbox(out_path: Path) -> int:
    """
    props/street_mailbox.glb
    Hero suburban curbside rural mailbox with chamfered cedar post, 45-deg timber corbel bracket,
    14-seg curved dome vault, address plaque, door latch & red signal flag (~1.20m tall, base at Y=0).
    Nodes: MailboxPost, MailboxVault, SignalFlag.
    """
    scene = GLTFSceneBuilder("StreetMailbox")
    post = MeshBuilder("MailboxPostMesh")
    # Grounded walnut curb plinth at Y=0.000 + vertical cedar post (z=+0.11) + pyramid cap
    post.add_tapered_box((0.16, 0.16), (0.13, 0.13), 0.075, "wood_walnut", base_center=(0.0, 0.0, +0.11))
    post.add_box((0.105, 0.91, 0.105), "wood_warm", center=(0.0, 0.525, +0.11))
    post.add_tapered_box((0.125, 0.125), (0.035, 0.035), 0.048, "wood_walnut", base_center=(0.0, 0.98, +0.11))
    # Horizontal cantilever cross-arm + 45-deg diagonal timber support bracket + carriage bolts
    post.add_box((0.11, 0.062, 0.48), "wood_walnut", center=(0.0, 0.895, -0.04))
    post.add_tapered_box((0.20, 0.46), (0.22, 0.48), 0.022, "wood_warm", base_center=(0.0, 0.926, -0.02))
    brace_xf = mat4_trs(pos=(0.0, 0.755, -0.02), rot_deg=(44.0, 0.0, 0.0))
    post.add_box((0.078, 0.28, 0.062), "wood_walnut", center=(0.0, 0.0, 0.0), xform=brace_xf)
    for sx in (-1, +1):
        for by, bz in ((0.895, +0.11), (0.675, +0.11)):
            b_xf = mat4_trs(pos=(0.056 * sx, by, bz), rot_deg=(0.0, 0.0, -90.0 * sx))
            post.add_cylinder(0.011, 0.011, 0.010, "cast_iron", segments=6, base_center=(0.0, 0.0, 0.0), xform=b_xf)
    p_idx = scene.add_node("MailboxPost", mesh=post)

    vault = MeshBuilder("MailboxVaultMesh")
    # Classic curved-dome steel vault (z=-0.27..+0.23) + rolled front/rear arch ribs
    vault.add_box((0.24, 0.125, 0.50), "van_navy", center=(0.0, 1.01, -0.02))
    arch_xf = mat4_trs(pos=(0.0, 1.07, +0.23), rot_deg=(-90.0, 0.0, 0.0))
    vault.add_cylinder(0.12, 0.12, 0.50, "van_navy", segments=14, base_center=(0.0, 0.0, 0.0), xform=arch_xf)
    for rz in (+0.005, +0.482):
        vault.add_cylinder(0.125, 0.125, 0.016, "galvanized_matte", segments=14, base_center=(0.0, rz, 0.0), xform=arch_xf)
    # Front (-Z) recessed mail door seam, brass address plaque, bottom hinge & arched pull handle latch
    door_xf = mat4_trs(pos=(0.0, 1.07, -0.268), rot_deg=(-90.0, 0.0, 0.0))
    vault.add_cylinder(0.112, 0.112, 0.010, "galvanized_rib", segments=14, base_center=(0.0, 0.0, 0.0), xform=door_xf)
    vault.add_box((0.225, 0.115, 0.010), "galvanized_rib", center=(0.0, 1.01, -0.273))
    vault.add_box((0.15, 0.042, 0.010), "appliance_white", center=(0.0, 1.03, -0.281))
    vault.add_box((0.13, 0.014, 0.012), "gold_shiny", center=(0.0, 1.03, -0.283))
    vault.add_box((0.16, 0.016, 0.016), "cast_iron", center=(0.0, 0.952, -0.278))  # Bottom door hinge bar
    vault.add_box((0.068, 0.018, 0.028), "steel_bright", center=(0.0, 1.158, -0.288))  # Top pull latch
    # Side embossed address strip
    for sx in (-1, +1):
        vault.add_box((0.008, 0.036, 0.24), "appliance_white", center=(0.123 * sx, 1.01, +0.04))
    v_idx = scene.add_node("MailboxVault", mesh=vault, parent=p_idx)

    flag = MeshBuilder("SignalFlagMesh")
    piv_xf = mat4_trs(pos=(+0.125, 1.005, -0.14), rot_deg=(0.0, 0.0, -90.0))
    flag.add_cylinder(0.018, 0.018, 0.014, "steel_bright", segments=8, base_center=(0.0, 0.0, 0.0), xform=piv_xf)
    flag.add_box((0.014, 0.195, 0.022), "cloth_crimson", center=(+0.134, 1.092, -0.14))
    flag.add_box((0.015, 0.058, 0.088), "cloth_crimson", center=(+0.134, 1.162, -0.105))
    scene.add_node("SignalFlag", mesh=flag, parent=v_idx)
    return scene.save(out_path)


def gen_prop_trash_bin(out_path: Path) -> int:
    """
    props/trash_bin.glb
    Matte-galvanized fluted cylindrical street/alley trash can (roughness=0.58 — zero white headlight blowout!,
    16-seg drum, 12 vertical fluted ribs, rolled hoop beads & stepped beveled lid; ~0.96m tall, base at Y=0).
    Nodes: BinBody, BinLid.
    """
    scene = GLTFSceneBuilder("TrashBin")
    body = MeshBuilder("BinBodyMesh")
    # Heavy rolled bottom chime skirt grounded at Y=0.000 + 16-seg tapered matte-galvanized barrel
    body.add_cylinder(0.254, 0.258, 0.044, "galvanized_rib", segments=16, base_center=(0.0, 0.0, 0.0))
    body.add_cylinder(0.248, 0.284, 0.80, "galvanized_matte", segments=16, base_center=(0.0, 0.040, 0.0))
    # 12 vertical fluted stiffening ribs radiating around the tapered drum
    for ri in range(12):
        yaw = ri * 30.0
        rib_xf = mat4_mul(
            mat4_rot_y(math.radians(yaw)),
            mat4_trs(pos=(0.0, 0.44, -0.266), rot_deg=(2.6, 0.0, 0.0)),
        )
        body.add_tapered_box((0.026, 0.018), (0.022, 0.016), 0.64, "galvanized_rib", base_center=(0.0, -0.32, 0.0), xform=rib_xf)
    # 2 horizontal rolled hoop beads + rolled top lip torus
    for ry, rr in ((0.27, 0.264), (0.61, 0.279), (0.84, 0.288)):
        body.add_torus(rr, 0.011, "galvanized_rib", center=(0.0, ry, 0.0), major_segs=16, minor_segs=5)
    # Twin sculpted D-loop side carry handles
    for sx in (-1, +1):
        body.add_box((0.028, 0.026, 0.10), "galvanized_rib", center=(0.286 * sx, 0.725, 0.0))
        body.add_box((0.028, 0.026, 0.10), "galvanized_rib", center=(0.280 * sx, 0.635, 0.0))
        body.add_cylinder(0.011, 0.011, 0.115, "galvanized_rib", segments=8, base_center=(0.304 * sx, 0.622, 0.0))
    b_idx = scene.add_node("BinBody", mesh=body)

    lid = MeshBuilder("BinLidMesh")
    lid_xf = mat4_trs(pos=(0.0, 0.846, 0.0), rot_deg=(2.5, 0.0, -3.0))
    # Overhanging beveled skirt lip + 2-tier stepped conical dome + molded ergonomic grab handle
    lid.add_cylinder(0.306, 0.296, 0.036, "galvanized_rib", segments=16, base_center=(0.0, 0.0, 0.0), xform=lid_xf)
    lid.add_cylinder(0.294, 0.195, 0.036, "galvanized_matte", segments=16, base_center=(0.0, 0.036, 0.0), xform=lid_xf)
    lid.add_cylinder(0.195, 0.082, 0.026, "galvanized_rib", segments=16, base_center=(0.0, 0.072, 0.0), xform=lid_xf)
    for hx in (-0.058, +0.058):
        lid.add_box((0.020, 0.034, 0.024), "galvanized_rib", center=(hx, 0.112, 0.0), xform=lid_xf)
    lid.add_box((0.145, 0.022, 0.028), "rubber_black", center=(0.0, 0.128, 0.0), xform=lid_xf)
    scene.add_node("BinLid", mesh=lid, parent=b_idx)
    return scene.save(out_path)


def gen_prop_sofa_couch(out_path: Path) -> int:
    """
    props/sofa_couch.glb
    Hero 3-seater tufted Chesterfield/club sofa with tapered walnut legs & brass ferrules,
    rolled armrests, crowned button-tufted cushions & throw pillows (2.06m W x 0.88m H x 0.90m D, Y=0, facing -Z).
    Nodes: SofaBase, SofaCushions, SofaBackrest.
    """
    scene = GLTFSceneBuilder("SofaCouch")
    base = MeshBuilder("SofaBaseMesh")
    # 4 splayed tapered walnut legs grounded at Y=0.000 with brushed-brass toe ferrules + walnut plinth rail
    for lx in (-0.90, +0.90):
        for lz in (-0.35, +0.35):
            base.add_cylinder(0.021, 0.026, 0.036, "gold_shiny", segments=8, base_center=(lx, 0.0, lz))
            base.add_cylinder(0.026, 0.038, 0.090, "wood_walnut", segments=8, base_center=(lx, 0.036, lz))
    base.add_box((1.94, 0.042, 0.80), "wood_walnut", center=(0.0, 0.135, 0.0))
    base.add_tapered_box((1.98, 0.84), (1.96, 0.82), 0.165, "cloth_crimson", base_center=(0.0, 0.155, 0.0))
    # Sculpted rolled club armrests (-X and +X) with 12-seg upper scrolls & brass front nailhead rosettes
    for sx in (-1, +1):
        base.add_tapered_box((0.17, 0.84), (0.19, 0.84), 0.34, "cloth_crimson", base_center=(0.91 * sx, 0.28, 0.0))
        arm_xf = mat4_trs(pos=(0.945 * sx, 0.62, +0.425), rot_deg=(-90.0, 0.0, 0.0))
        base.add_cylinder(0.108, 0.108, 0.85, "cloth_crimson", segments=12, base_center=(0.0, 0.0, 0.0), xform=arm_xf)
        rosette_xf = mat4_trs(pos=(0.945 * sx, 0.62, -0.428), rot_deg=(-90.0, 0.0, 0.0))
        base.add_cylinder(0.072, 0.064, 0.012, "wood_walnut", segments=10, base_center=(0.0, 0.0, 0.0), xform=rosette_xf)
        base.add_uv_sphere(0.018, "gold_shiny", center=(0.945 * sx, 0.62, -0.438), segments=8, rings_count=4)
    b_idx = scene.add_node("SofaBase", mesh=base)

    cush = MeshBuilder("SofaCushionsMesh")
    for cx in (-0.55, 0.0, +0.55):
        cush.add_tapered_box((0.535, 0.67), (0.52, 0.65), 0.11, "cloth_crimson", base_center=(cx, 0.315, -0.05))
        cush.add_tapered_box((0.52, 0.65), (0.46, 0.59), 0.036, "cloth_crimson", base_center=(cx, 0.425, -0.05))
        # Twin button-tuft dimples per seat cushion
        for tz in (-0.17, +0.07):
            cush.add_cylinder(0.016, 0.014, 0.008, "cloth_dark", segments=8, base_center=(cx, 0.458, tz))
    # Two plush accent throw pillows (cream & teal) nestled against armrests
    for sx, pmat in ((-1, "cloth_civ_cream"), (+1, "cloth_civ_teal")):
        pil_xf = mat4_trs(pos=(0.72 * sx, 0.56, +0.05), rot_deg=(-15.0, -18.0 * sx, 16.0 * sx))
        cush.add_tapered_box((0.28, 0.12), (0.23, 0.085), 0.27, pmat, base_center=(0.0, -0.135, 0.0), xform=pil_xf)
    scene.add_node("SofaCushions", mesh=cush, parent=b_idx)

    back = MeshBuilder("SofaBackrestMesh")
    back_xf = mat4_trs(pos=(0.0, 0.32, +0.30), rot_deg=(-10.0, 0.0, 0.0))
    back.add_tapered_box((1.84, 0.16), (1.80, 0.13), 0.52, "cloth_crimson", base_center=(0.0, 0.0, +0.02), xform=back_xf)
    # 3 distinct crowned back cushions + diamond upholstery button tufts + rolled top crest rail
    for cx in (-0.55, 0.0, +0.55):
        back.add_tapered_box((0.54, 0.08), (0.50, 0.06), 0.46, "cloth_crimson", base_center=(cx, 0.04, -0.055), xform=back_xf)
        for bx_off, by_off in ((-0.12, 0.22), (+0.12, 0.22), (0.0, 0.34)):
            btn_xf = mat4_mul(back_xf, mat4_trs(pos=(cx + bx_off, by_off, -0.092), rot_deg=(-90.0, 0.0, 0.0)))
            back.add_cylinder(0.016, 0.014, 0.010, "cloth_dark", segments=8, base_center=(0.0, 0.0, 0.0), xform=btn_xf)
    crest_xf = mat4_mul(back_xf, mat4_trs(pos=(-0.91, 0.52, +0.01), rot_deg=(0.0, 0.0, -90.0)))
    back.add_cylinder(0.068, 0.068, 1.82, "cloth_crimson", segments=10, base_center=(0.0, 0.0, 0.0), xform=crest_xf)
    scene.add_node("SofaBackrest", mesh=back, parent=b_idx)
    return scene.save(out_path)


def gen_prop_kitchen_fridge(out_path: Path) -> int:
    """
    props/kitchen_fridge.glb
    Retro-modern brushed stainless-steel two-door refrigerator with tubular chrome bar handles,
    chilled-water & ice dispenser alcove, non-blooming cyan OLED readout & pinned fridge-magnet notes
    (0.86m W x 1.88m H x 0.78m D, base at Y=0, facing -Z).
    Nodes: FridgeBody, FreezerDoor, MainDoor.
    """
    scene = GLTFSceneBuilder("KitchenFridge")
    body = MeshBuilder("FridgeBodyMesh")
    # Recessed dark kickplate + leveling feet grounded at Y=0.000 + brushed-steel cabinet & top hinge housing
    body.add_box((0.80, 0.06, 0.70), "rubber_black", center=(0.0, 0.03, +0.01))
    body.add_box((0.86, 1.79, 0.71), "galvanized_matte", center=(0.0, 0.955, +0.035))
    body.add_tapered_box((0.84, 0.68), (0.80, 0.64), 0.032, "gunmetal", base_center=(0.0, 1.85, +0.03))
    # Center gasket mullion seam between freezer & main refrigerator compartment
    body.add_box((0.84, 0.026, 0.045), "rubber_black", center=(0.0, 1.305, -0.325))
    f_idx = scene.add_node("FridgeBody", mesh=body)

    f_door = MeshBuilder("FreezerDoorMesh")
    fd_xf = mat4_trs(pos=(0.0, 1.58, -0.32), rot_deg=(-90.0, 0.0, 0.0))
    f_door.add_tapered_box((0.84, 0.52), (0.81, 0.49), 0.058, "aluminum_sleek", base_center=(0.0, 0.0, 0.0), xform=fd_xf)
    # Brushed chrome brand script bar + tubular handle + pinned yellow/crimson magnet sticky notes
    f_door.add_box((0.20, 0.022, 0.010), "chrome_trim", center=(0.0, 1.74, -0.382))
    for sy in (1.40, 1.74):
        st_xf = mat4_trs(pos=(-0.34, sy, -0.376), rot_deg=(-90.0, 0.0, 0.0))
        f_door.add_cylinder(0.011, 0.011, 0.036, "gunmetal", segments=8, base_center=(0.0, 0.0, 0.0), xform=st_xf)
    f_door.add_cylinder(0.015, 0.015, 0.40, "chrome_trim", segments=10, base_center=(-0.34, 1.37, -0.415))
    note_xf = mat4_trs(pos=(+0.20, 1.56, -0.380), rot_deg=(0.0, 0.0, -7.0))
    f_door.add_box((0.11, 0.11, 0.006), "ziptie_yellow", center=(0.0, 0.0, 0.0), xform=note_xf)
    f_door.add_uv_sphere(0.013, "cloth_crimson", center=(+0.20, 1.60, -0.385), segments=8, rings_count=4)
    scene.add_node("FreezerDoor", mesh=f_door, parent=f_idx)

    m_door = MeshBuilder("MainDoorMesh")
    md_xf = mat4_trs(pos=(0.0, 0.675, -0.32), rot_deg=(-90.0, 0.0, 0.0))
    m_door.add_tapered_box((0.84, 1.22), (0.81, 1.19), 0.058, "aluminum_sleek", base_center=(0.0, 0.0, 0.0), xform=md_xf)
    for sy in (0.46, 1.14):
        st_xf = mat4_trs(pos=(-0.34, sy, -0.376), rot_deg=(-90.0, 0.0, 0.0))
        m_door.add_cylinder(0.011, 0.011, 0.036, "gunmetal", segments=8, base_center=(0.0, 0.0, 0.0), xform=st_xf)
    m_door.add_cylinder(0.015, 0.015, 0.76, "chrome_trim", segments=10, base_center=(-0.34, 0.42, -0.415))
    # Sculpted ice & chilled-water dispenser recess + drip tray + paddle + soft cyan OLED bar
    m_door.add_box((0.23, 0.31, 0.024), "gunmetal", center=(+0.19, 0.98, -0.376))
    m_door.add_box((0.19, 0.21, 0.018), "rubber_black", center=(+0.19, 0.95, -0.384))
    m_door.add_box((0.21, 0.016, 0.034), "chrome_trim", center=(+0.19, 0.84, -0.388))  # Stainless drip grate
    m_door.add_box((0.06, 0.11, 0.014), "safe_steel", center=(+0.19, 0.95, -0.390))  # Dispenser paddle
    m_door.add_box((0.16, 0.028, 0.010), "phosphor_cyan_soft", center=(+0.19, 1.095, -0.388))
    scene.add_node("MainDoor", mesh=m_door, parent=f_idx)
    return scene.save(out_path)


def gen_prop_floor_lamp(out_path: Path) -> int:
    """Ornate standing brass & walnut floor lamp with finial, pull-chain & pleated shade (~1.76m tall, base at Y=0)."""
    scene = GLTFSceneBuilder("FloorLamp")
    base = MeshBuilder("LampBaseMesh")
    base.add_cylinder(0.23, 0.20, 0.028, "marble_dark", segments=14, base_center=(0.0, 0.0, 0.0))
    base.add_cylinder(0.18, 0.12, 0.036, "gold_shiny", segments=14, base_center=(0.0, 0.028, 0.0))
    base.add_torus(0.12, 0.012, "gold_shiny", center=(0.0, 0.064, 0.0), major_segs=14, minor_segs=5)
    b_idx = scene.add_node("LampBase", mesh=base)

    pole = MeshBuilder("LampPoleMesh")
    pole.add_cylinder(0.026, 0.020, 1.40, "wood_walnut", segments=10, base_center=(0.0, 0.064, 0.0))
    for ky in (0.48, 0.92, 1.32):
        pole.add_torus(0.028, 0.009, "gold_shiny", center=(0.0, ky, 0.0), major_segs=10, minor_segs=5)
    # Brass pull-chain acorn switch hanging under shade
    pole.add_cylinder(0.003, 0.003, 0.16, "gold_shiny", segments=6, base_center=(+0.075, 1.24, 0.0))
    pole.add_uv_sphere(0.010, "gold_shiny", center=(+0.075, 1.235, 0.0), segments=8, rings_count=4)
    p_idx = scene.add_node("LampPole", mesh=pole, parent=b_idx)

    shade = MeshBuilder("LampShadeMesh")
    shade.add_cylinder(0.27, 0.16, 0.35, "cloth_civ_cream", segments=16, base_center=(0.0, 1.36, 0.0))
    shade.add_torus(0.27, 0.008, "gold_shiny", center=(0.0, 1.36, 0.0), major_segs=16, minor_segs=5)
    shade.add_torus(0.16, 0.008, "gold_shiny", center=(0.0, 1.71, 0.0), major_segs=16, minor_segs=5)
    shade.add_cylinder(0.012, 0.004, 0.045, "gold_shiny", segments=8, base_center=(0.0, 1.71, 0.0))  # Top finial spire
    shade.add_uv_sphere(0.072, "emissive_headlight", center=(0.0, 1.48, 0.0), segments=10, rings_count=6)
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

def _build_hollow_drawer_tray(name: str, w: float, h: float, d: float, has_keyhole: bool = False) -> MeshBuilder:
    """Hollow 5-sided open-top wooden drawer tray + beveled frame, recessed walnut panel & brass bail pull (+Z)."""
    mb = MeshBuilder(name)
    wall = 0.018
    mb.add_box((w - 2 * wall, wall, d - 2 * wall), "wood_light", center=(0.0, -h * 0.5 + wall * 0.5, 0.0))
    mb.add_box((wall, h - 0.01, d - 0.01), "wood_light", center=(-w * 0.5 + wall * 0.5, 0.0, 0.0))
    mb.add_box((wall, h - 0.01, d - 0.01), "wood_light", center=(+w * 0.5 - wall * 0.5, 0.0, 0.0))
    mb.add_box((w, h - 0.01, wall), "wood_light", center=(0.0, 0.0, -d * 0.5 + wall * 0.5))
    # True recessed drawer face at +Z: 4 beveled walnut stiles/rails framing a recessed warm-wood panel
    fw = w + 0.032
    fh = h + 0.022
    stile = 0.034
    rail = 0.026
    zf = +d * 0.5
    mb.add_box((fw - 2 * stile + 0.004, fh - 2 * rail + 0.004, 0.014), "wood_warm", center=(0.0, 0.0, zf + 0.007))
    for sx in (-1, +1):
        mb.add_box((stile, fh, 0.026), "wood_walnut", center=((fw * 0.5 - stile * 0.5) * sx, 0.0, zf + 0.013))
    for sy in (-1, +1):
        mb.add_box((fw - 2 * stile, rail, 0.026), "wood_walnut", center=(0.0, (fh * 0.5 - rail * 0.5) * sy, zf + 0.013))
    # Sculpted brass rosette escutcheons, twin standoffs & cylindrical bail pull bar (+ optional top keyhole)
    for sx in (-1, +1):
        esc_xf = mat4_trs(pos=(0.052 * sx, -0.006, zf + 0.014), rot_deg=(90.0, 0.0, 0.0))
        mb.add_cylinder(0.015, 0.014, 0.006, "gold_shiny", segments=8, base_center=(0.0, 0.0, 0.0), xform=esc_xf)
        mb.add_cylinder(0.007, 0.007, 0.020, "gold_shiny", segments=8, base_center=(0.0, 0.006, 0.0), xform=esc_xf)
    pull_xf = mat4_trs(pos=(-0.062, -0.006, zf + 0.038), rot_deg=(0.0, 0.0, -90.0))
    mb.add_cylinder(0.0085, 0.0085, 0.124, "gold_shiny", segments=8, base_center=(0.0, 0.0, 0.0), xform=pull_xf)
    if has_keyhole:
        mb.add_box((0.020, 0.024, 0.006), "gold_shiny", center=(0.0, +fh * 0.5 - rail * 0.5, zf + 0.028))
        mb.add_box((0.005, 0.012, 0.008), "rubber_black", center=(0.0, +fh * 0.5 - rail * 0.5, zf + 0.029))
    return mb


def gen_prop_drawer_desk(out_path: Path) -> int:
    """
    props/drawer_desk.glb
    Hero executive walnut desk with brass leg ferrules, multi-tier beveled desktop, inlaid leather blotter,
    and hollow sliding children DrawerTop & DrawerBottom (+Z slide preserved 100%).
    Nodes: DeskBody, DrawerTop, DrawerBottom.
    """
    scene = GLTFSceneBuilder("DrawerDesk")
    body = MeshBuilder("DeskBodyMesh")
    # 4 tapered walnut legs grounded at Y=0.000 with brushed-brass ferrules
    for lx in (-0.62, +0.62):
        for lz in (-0.30, +0.30):
            body.add_tapered_box((0.048, 0.048), (0.054, 0.054), 0.052, "gold_shiny", base_center=(lx, 0.0, lz))
            body.add_tapered_box((0.054, 0.054), (0.074, 0.074), 0.658, "wood_walnut", base_center=(lx, 0.052, lz))
    # Multi-tier beveled executive desktop (Y=0.708..0.758) + inlaid dark leather blotter pad on writing bay
    body.add_tapered_box((1.38, 0.72), (1.42, 0.76), 0.022, "wood_walnut", base_center=(0.0, 0.708, 0.0))
    body.add_tapered_box((1.42, 0.76), (1.38, 0.72), 0.028, "wood_warm", base_center=(0.0, 0.730, 0.0))
    body.add_tapered_box((0.64, 0.44), (0.62, 0.42), 0.005, "cloth_dark", base_center=(-0.24, 0.758, +0.02))
    # Framed kneehole modesty panel & side apron rails
    body.add_box((0.76, 0.14, 0.030), "wood_walnut", center=(-0.23, 0.64, -0.295))
    body.add_box((0.72, 0.045, 0.036), "wood_warm", center=(-0.23, 0.685, +0.295))
    body.add_box((0.032, 0.11, 0.56), "wood_walnut", center=(-0.62, 0.655, 0.0))
    # Hollow right-side cabinet shell (x = +0.16..+0.64, y = 0.24..0.71, open on +Z!) + center drawer divider rail
    body.add_box((0.026, 0.47, 0.62), "wood_walnut", center=(+0.16, 0.475, -0.01))
    body.add_box((0.026, 0.47, 0.62), "wood_walnut", center=(+0.64, 0.475, -0.01))
    body.add_box((0.50, 0.47, 0.026), "wood_walnut", center=(+0.40, 0.475, -0.31))
    body.add_box((0.50, 0.026, 0.62), "wood_walnut", center=(+0.40, 0.248, -0.01))
    body.add_box((0.46, 0.022, 0.030), "wood_walnut", center=(+0.40, 0.478, +0.285))
    d_idx = scene.add_node("DeskBody", mesh=body)

    scene.add_node(
        "DrawerTop",
        mesh=_build_hollow_drawer_tray("DrawerTopMesh", 0.42, 0.16, 0.56, has_keyhole=True),
        parent=d_idx,
        translation=(+0.40, 0.58, +0.02),
    )
    scene.add_node(
        "DrawerBottom",
        mesh=_build_hollow_drawer_tray("DrawerBottomMesh", 0.42, 0.18, 0.56, has_keyhole=False),
        parent=d_idx,
        translation=(+0.40, 0.37, +0.02),
    )
    return scene.save(out_path)


def gen_prop_kitchen_cabinet(out_path: Path) -> int:
    """
    props/kitchen_cabinet.glb
    Hero Shaker countertop cabinet with bullnose marble countertop, rear backsplash, face-frame stiles,
    and hinged DoorLeft & DoorRight featuring beveled stiles/rails, recessed panels & brass pulls (+Z front).
    Nodes: CabinetBody, DoorLeft, DoorRight.
    """
    scene = GLTFSceneBuilder("KitchenCabinet")
    cab = MeshBuilder("CabinetBodyMesh")
    # Hollow cabinet box (1.24m W x 0.90m H x 0.60m D, base at Y=0, open on +Z)
    cab.add_box((1.18, 0.072, 0.53), "rubber_black", center=(0.0, 0.036, -0.02))  # Recessed toe-kick plinth
    cab.add_box((1.22, 0.030, 0.58), "wood_warm", center=(0.0, 0.082, 0.0))       # Bottom floor
    cab.add_box((0.032, 0.77, 0.58), "wood_walnut", center=(-0.594, 0.465, 0.0))  # Left wall + stile
    cab.add_box((0.032, 0.77, 0.58), "wood_walnut", center=(+0.594, 0.465, 0.0))  # Right wall + stile
    cab.add_box((1.22, 0.77, 0.030), "wood_walnut", center=(0.0, 0.465, -0.275))  # Back wall
    cab.add_box((1.22, 0.032, 0.036), "wood_walnut", center=(0.0, 0.836, +0.272)) # Top front face rail
    cab.add_box((1.16, 0.025, 0.52), "wood_light", center=(0.0, 0.46, -0.02))     # Inner middle shelf (top at 0.4725)
    # Two-tier chamfered bullnose dark-marble countertop (y = 0.848..0.900) + rear (-Z) marble backsplash lip
    cab.add_tapered_box((1.26, 0.62), (1.29, 0.65), 0.024, "marble_dark", base_center=(0.0, 0.848, +0.01))
    cab.add_tapered_box((1.29, 0.65), (1.27, 0.63), 0.028, "marble_dark", base_center=(0.0, 0.872, +0.01))
    cab.add_tapered_box((1.27, 0.042), (1.26, 0.032), 0.056, "marble_dark", base_center=(0.0, 0.900, -0.282))
    c_idx = scene.add_node("CabinetBody", mesh=cab)

    # Hinged left/right Shaker doors at outer edges (-0.58 and +0.58) facing +Z
    for side, dname in ((-1, "DoorLeft"), (+1, "DoorRight")):
        door = MeshBuilder(f"{dname}Mesh")
        cx = -0.285 * side  # Extends from outer hinge (x=0) inward toward center seam!
        dw, dh = 0.56, 0.74
        stile, rail = 0.068, 0.072
        # Recessed inner chamfered maple panel (z=-0.012..+0.008 — zero coplanar overlap with stiles!)
        door.add_box((dw - 2 * stile + 0.006, dh - 2 * rail + 0.006, 0.020), "wood_light", center=(cx, 0.0, -0.002))
        p_xf = mat4_trs(pos=(cx, 0.0, +0.008), rot_deg=(90.0, 0.0, 0.0))
        door.add_tapered_box((0.36, 0.52), (0.31, 0.47), 0.008, "wood_warm", base_center=(0.0, 0.0, 0.0), xform=p_xf)
        # 4 beveled Shaker stiles & rails framing the recessed panel
        for sx_s in (-1, +1):
            door.add_box((stile, dh, 0.034), "wood_warm", center=(cx + (dw * 0.5 - stile * 0.5) * sx_s, 0.0, +0.002))
        for sy_r in (-1, +1):
            door.add_box((dw - 2 * stile, rail, 0.034), "wood_warm", center=(cx, (dh * 0.5 - rail * 0.5) * sy_r, +0.002))
        # External brass barrel hinges at x=0 + sculpted brushed-brass architectural pull bar
        for hy in (-0.23, +0.23):
            door.add_cylinder(0.009, 0.009, 0.048, "gold_shiny", segments=8, base_center=(0.004 * side, hy - 0.024, +0.014))
        hx = -0.495 * side
        for py in (-0.075, +0.075):
            st_xf = mat4_trs(pos=(hx, py, +0.019), rot_deg=(90.0, 0.0, 0.0))
            door.add_cylinder(0.010, 0.010, 0.024, "gold_shiny", segments=8, base_center=(0.0, 0.0, 0.0), xform=st_xf)
        door.add_cylinder(0.011, 0.011, 0.21, "gold_shiny", segments=10, base_center=(hx, -0.105, +0.043))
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
    peg.add_torus(0.035, 0.010, "steel_bright", center=(0.0, 0.0, 0.0), major_segs=8, minor_segs=5,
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
        # Muscular haunch thigh (-14 deg backward to +Z hock) + hock sphere + rust-tan lower shank (+15.5 deg forward to paw!)
        thigh_xf = mat4_trs(pos=(0.0, 0.0, 0.0), rot_deg=(-14.0, 0.0, 0.0))
        mb.add_uv_sphere(0.064, "dog_coat_dark", center=(0.0, -0.02, 0.0), segments=8, rings_count=5, scale=(0.86, 1.12, 1.18))
        mb.add_cylinder(0.042, 0.058, 0.21, "dog_coat_dark", segments=8, base_center=(0.0, -0.21, 0.0), scale_xz=(0.88, 1.14), xform=thigh_xf)
        mb.add_uv_sphere(0.036, "dog_coat_dark", center=(0.0, -0.206, +0.050), segments=8, rings_count=4)
        shank_xf = mat4_trs(pos=(0.0, -0.206, +0.050), rot_deg=(+15.5, 0.0, 0.0))
        mb.add_cylinder(0.028, 0.035, 0.205, "dog_rust_tan", segments=8, base_center=(0.0, -0.205, 0.0), xform=shank_xf)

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

    # 1. Sculpted 12-sided muscular DogTorso (at Y=0.42: deep Doberman chest at -Z -> tucked waist -> haunches at +Z)
    torso = MeshBuilder("DogTorsoMesh")
    # Loft along Z by building rings in Y then rotating -90 deg around X (local +Y -> -Z forward!)
    spine_profile = [
        (-0.29, 0.098, 0.088, +0.038),  # Rump (+0.29 Z)
        (-0.20, 0.144, 0.122, +0.028),  # Muscular hindquarters (+0.20 Z)
        (-0.05, 0.114, 0.100, +0.040),  # Athletic tucked greyhound/Doberman waist (+0.05 Z)
        (+0.10, 0.162, 0.152, +0.004),  # Deep barrel ribcage (-0.10 Z)
        (+0.22, 0.150, 0.140, +0.018),  # Broad muscular chest (-0.22 Z)
        (+0.29, 0.104, 0.100, +0.044),  # Sternum / neck base (-0.29 Z)
    ]
    segs = 12
    rings: List[List[Vec3]] = []
    for z_fwd, rx, ry, cy_off in spine_profile:
        ring: List[Vec3] = []
        for i in range(segs):
            ang = (2.0 * math.pi * i) / segs
            ca, sa = math.cos(ang), math.sin(ang)
            ring.append((rx * ca, z_fwd, -(ry * sa) + cy_off))
        rings.append(ring)
    torso.add_loft(rings, "dog_coat_dark", cap_bottom=True, cap_top=True, xform=mat4_rot_x(math.radians(-90.0)))

    # Sculpted shoulder scapula & hip haunch muscle definition + rust-tan Doberman chest shield markings (-Z)
    for sx in (-1, +1):
        torso.add_uv_sphere(0.068, "dog_coat_dark", center=(0.118 * sx, 0.055, -0.175), segments=8, rings_count=5, scale=(0.65, 1.15, 1.15))
        torso.add_uv_sphere(0.072, "dog_coat_dark", center=(0.112 * sx, 0.048, +0.195), segments=8, rings_count=5, scale=(0.68, 1.15, 1.22))
        torso.add_uv_sphere(0.048, "dog_rust_tan", center=(0.056 * sx, 0.008, -0.262), segments=8, rings_count=4, scale=(1.05, 0.85, 0.55))
    # Muscular neck pillar rising from chest toward DogHead
    neck_xf = mat4_trs(pos=(0.0, 0.06, -0.22), rot_deg=(-36.0, 0.0, 0.0))
    torso.add_cylinder(0.110, 0.088, 0.195, "dog_coat_dark", segments=12, base_center=(0.0, 0.0, 0.0), scale_xz=(0.94, 1.06), xform=neck_xf)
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
    Sculpted black-and-white Police Pursuit Interceptor sedan (front -Z, 16-segment pursuit wheels touching Y=0.0):
    Nodes: InterceptorBody, LightbarRedBlue, PushBar, WheelFL, WheelFR, WheelRL, WheelRR.
    """
    scene = GLTFSceneBuilder("PoliceInterceptor")

    body = MeshBuilder("InterceptorBodyMesh")
    # High-contrast black-and-white 3-volume pursuit chassis with sloped vented hood, wheel arches & rear spoiler
    body.add_tapered_box(
        (1.86, 1.46),
        (1.76, 1.40),
        0.52,
        "dog_coat_dark",
        base_center=(0.0, 0.30, -1.46),
        top_offset=(0.0, +0.05),
    )
    body.add_tapered_box((1.42, 1.12), (1.26, 1.02), 0.06, "cast_iron", base_center=(0.0, 0.81, -1.40))  # Pursuit V8 hood scoop
    body.add_tapered_box((1.88, 1.52), (1.84, 1.50), 0.56, "appliance_white", base_center=(0.0, 0.30, +0.01))
    body.add_tapered_box((1.86, 1.44), (1.78, 1.36), 0.54, "dog_coat_dark", base_center=(0.0, 0.30, +1.47))
    body.add_box((1.64, 0.055, 0.12), "cast_iron", center=(0.0, 0.86, +2.06))  # Pursuit trunk lip wing
    # Crisp white cabin greenhouse + framed dark ballistic windows + B-pillars + twin rear UHF trunk antennas
    body.add_tapered_box((1.70, 2.18), (1.42, 1.54), 0.54, "appliance_white", base_center=(0.0, 0.85, +0.06))
    body.add_tapered_box((1.54, 2.22), (1.30, 1.58), 0.44, "glass_dark", base_center=(0.0, 0.87, +0.06))
    body.add_tapered_box((1.72, 2.04), (1.44, 1.46), 0.44, "glass_dark", base_center=(0.0, 0.87, +0.06))
    for sx in (-1, +1):
        body.add_box((0.03, 0.44, 0.09), "rubber_black", center=(0.83 * sx, 1.08, +0.06))  # B-pillar
        body.add_box((0.025, 0.12, 1.44), "cloth_police_navy", center=(0.935 * sx, 0.56, +0.01))
        sh_xf = mat4_trs(pos=(0.946 * sx, 0.60, -0.34), rot_deg=(0.0, 0.0, -90.0 * sx))
        body.add_cylinder(0.078, 0.078, 0.016, "gold_shiny", segments=6, base_center=(0.0, 0.0, 0.0), xform=sh_xf)
        body.add_box((0.03, 0.035, 0.12), "cast_iron", center=(0.936 * sx, 0.74, -0.14))  # Door handles
        body.add_box((0.03, 0.035, 0.12), "cast_iron", center=(0.936 * sx, 0.74, +0.48))
        # Side mirrors, wheel-well fender flares & rear trunk radio whip antennas
        body.add_box((0.14, 0.10, 0.09), "rubber_black", center=(0.96 * sx, 0.94, -0.78))
        body.add_box((0.10, 0.08, 0.02), "safe_steel", center=(0.97 * sx, 0.94, -0.732))
        for wz in (-1.35, +1.35):
            body.add_tapered_box((0.11, 0.82), (0.09, 0.64), 0.21, "rubber_black", base_center=(0.92 * sx, 0.49, wz))
        body.add_cylinder(0.008, 0.004, 0.42, "steel_bright", segments=6, base_center=(0.52 * sx, 0.84, +1.85))
    # Driver A-pillar searchlight
    spot_xf = mat4_trs(pos=(-0.86, 1.04, -0.84), rot_deg=(-90.0, 0.0, 0.0))
    body.add_cylinder(0.052, 0.046, 0.09, "gunmetal", segments=10, base_center=(0.0, 0.0, 0.0), xform=spot_xf)
    body.add_cylinder(0.040, 0.040, 0.012, "emissive_headlight", segments=10, base_center=(0.0, 0.088, 0.0), xform=spot_xf)
    # Molded bumpers, license plates, honeycomb grille, recessed headlights (-Z), & brake/reverse lights + exhausts (+Z)
    body.add_tapered_box((1.92, 0.18), (1.86, 0.14), 0.18, "rubber_black", base_center=(0.0, 0.26, -2.20))
    body.add_tapered_box((1.92, 0.18), (1.86, 0.14), 0.18, "rubber_black", base_center=(0.0, 0.26, +2.20))
    body.add_box((0.36, 0.11, 0.03), "appliance_white", center=(0.0, 0.48, +2.19))
    body.add_box((0.94, 0.25, 0.055), "gunmetal", center=(0.0, 0.56, -2.18))
    for gy in (0.48, 0.56, 0.64):
        body.add_box((0.86, 0.028, 0.065), "cast_iron", center=(0.0, gy, -2.185))
    for sx in (-1, +1):
        body.add_box((0.36, 0.15, 0.05), "gunmetal", center=(0.66 * sx, 0.62, -2.175))
        body.add_box((0.31, 0.12, 0.058), "emissive_headlight", center=(0.66 * sx, 0.62, -2.185))
        body.add_box((0.14, 0.08, 0.058), "emissive_amber", center=(0.82 * sx, 0.48, -2.185))
        body.add_box((0.42, 0.16, 0.05), "rubber_black", center=(0.64 * sx, 0.64, +2.175))
        body.add_box((0.36, 0.13, 0.058), "emissive_red", center=(0.64 * sx, 0.64, +2.185))
        ex_xf = mat4_trs(pos=(0.54 * sx, 0.25, +2.22), rot_deg=(90.0, 0.0, 0.0))
        body.add_cylinder(0.036, 0.036, 0.12, "steel_bright", segments=10, base_center=(0.0, 0.0, 0.0), xform=ex_xf)
    i_idx = scene.add_node("InterceptorBody", mesh=body)

    # Roof-mounted V-profile red/blue Police emergency lightbar with sculpted mounting pods & center takedown housing
    lbar = MeshBuilder("LightbarRedBlueMesh")
    for sx in (-1, +1):
        lbar.add_tapered_box((0.10, 0.18), (0.08, 0.15), 0.055, "rubber_black", base_center=(0.58 * sx, 1.385, -0.02))
    lbar.add_box((0.24, 0.080, 0.23), "gunmetal", center=(0.0, 1.455, -0.04))
    lbar.add_box((0.17, 0.052, 0.24), "emissive_headlight", center=(0.0, 1.458, -0.046))
    red_xf = mat4_trs(pos=(-0.38, 1.458, -0.02), rot_deg=(0.0, +7.0, 0.0))
    blue_xf = mat4_trs(pos=(+0.38, 1.458, -0.02), rot_deg=(0.0, -7.0, 0.0))
    lbar.add_box((0.54, 0.074, 0.195), "emissive_red", center=(0.0, 0.0, 0.0), xform=red_xf)
    lbar.add_box((0.54, 0.074, 0.195), "emissive_police_blue", center=(0.0, 0.0, 0.0), xform=blue_xf)
    scene.add_node("LightbarRedBlue", mesh=lbar, parent=i_idx)

    # Heavy tubular PIT-maneuver ram PushBar mounted across -Z front bumper + twin pursuit grille strobes
    push = MeshBuilder("PushBarMesh")
    for sx in (-1, +1):
        push.add_box((0.072, 0.52, 0.15), "rubber_black", center=(0.44 * sx, 0.50, -2.29))
        push.add_box((0.054, 0.48, 0.045), "cast_iron", center=(0.44 * sx, 0.50, -2.355))
    for by in (0.38, 0.64):
        bar_xf = mat4_trs(pos=(-0.54, by, -2.335), rot_deg=(0.0, 0.0, -90.0))
        push.add_cylinder(0.028, 0.028, 1.08, "cast_iron", segments=10, base_center=(0.0, 0.0, 0.0), xform=bar_xf)
    push.add_box((0.12, 0.045, 0.035), "emissive_red", center=(-0.22, 0.64, -2.365))
    push.add_box((0.12, 0.045, 0.035), "emissive_police_blue", center=(+0.22, 0.64, -2.365))
    for sx in (-1, +1):
        guard_xf = mat4_trs(pos=(0.44 * sx, 0.58, -2.31), rot_deg=(0.0, 0.0, -90.0 * sx))
        push.add_cylinder(0.019, 0.019, 0.36, "cast_iron", segments=10, base_center=(0.0, 0.0, 0.0), xform=guard_xf)
    scene.add_node("PushBar", mesh=push, parent=i_idx)

    # 4 16-segment pursuit alloy/steelie wheels resting cleanly on Y=0.000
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
    # Gold bank bullion stripe + circular firing ports + armored wheel-well fender flares + side steps + roof AC turret
    chassis.add_tapered_box((1.24, 0.92), (1.06, 0.78), 0.14, "safe_steel", base_center=(0.0, 2.58, +0.62))
    for sx in (-1, +1):
        chassis.add_box((0.040, 0.20, 2.88), "gold_shiny", center=(1.125 * sx, 1.54, +1.10))
        chassis.add_box((0.14, 0.06, 1.78), "cast_iron", center=(1.12 * sx, 0.42, -0.10))  # Armored side running board
        for wz in (-1.72, +1.58):
            chassis.add_tapered_box((0.14, 1.02), (0.11, 0.80), 0.28, "cast_iron", base_center=(1.08 * sx, 0.62, wz))
        for pz in (+0.25, +1.15, +2.05):
            p_xf = mat4_trs(pos=(1.13 * sx, 1.88, pz), rot_deg=(0.0, 0.0, -90.0 * sx))
            chassis.add_cylinder(0.075, 0.075, 0.032, "gunmetal", segments=10, base_center=(0.0, 0.0, 0.0), xform=p_xf)
        chassis.add_box((0.18, 0.34, 0.065), "rubber_black", center=(1.04 * sx, 0.96, +2.625))
        chassis.add_box((0.14, 0.22, 0.072), "emissive_red", center=(1.04 * sx, 1.01, +2.635))
        chassis.add_box((0.14, 0.08, 0.072), "phosphor_amber_soft", center=(1.04 * sx, 0.85, +2.635))
    chassis.add_tapered_box((2.28, 0.22), (2.22, 0.18), 0.20, "rubber_black", base_center=(0.0, 0.38, +2.68))
    chassis.add_box((0.38, 0.12, 0.03), "ziptie_yellow", center=(-0.58, 0.48, +2.78))  # Rear convoy license plate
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
# 6H. Wave G2 Interactive World Physics Clutter Models (4 Models, Y=0.0, Front -Z)
# =============================================================================

def gen_prop_traffic_cone(out_path: Path) -> int:
    """
    props/traffic_cone.glb
    Weighted octagonal/chamfered black rubber base + tapered safety-orange cone +
    2 crisp retroreflective white collar bands (~0.72m tall, 0.38m base, Y=0.0, front -Z):
    Nodes: ConeBase, ConeBody.
    """
    scene = GLTFSceneBuilder("TrafficCone")

    base = MeshBuilder("ConeBaseMesh")
    # 4 corner stability cleat pads resting flush at Y=0.000 + heavy chamfered rubber base slab
    for fx in (-0.145, +0.145):
        for fz in (-0.145, +0.145):
            base.add_box((0.072, 0.008, 0.072), "rubber_black", center=(fx, 0.004, fz))
    base.add_tapered_box((0.38, 0.38), (0.35, 0.35), 0.036, "rubber_black", base_center=(0.0, 0.006, 0.0))
    base.add_cylinder(0.158, 0.146, 0.018, "safety_orange", segments=14, base_center=(0.0, 0.042, 0.0))
    b_idx = scene.add_node("ConeBase", mesh=base)

    cone = MeshBuilder("ConeBodyMesh")
    # Main tapered safety-orange frustum from y=0.058 (r=0.140) to y=0.710 (r=0.038)
    y0, y1 = 0.058, 0.710
    r0, r1 = 0.140, 0.038
    cone.add_cylinder(r0, r1, y1 - y0, "safety_orange", segments=14, base_center=(0.0, y0, 0.0))
    # 2 proud retroreflective white collar bands interpolated cleanly along the cone slope (0 Z-fighting!)
    for by0, by1 in ((0.255, 0.375), (0.445, 0.545)):
        t_bot = (by0 - y0) / (y1 - y0)
        t_top = (by1 - y0) / (y1 - y0)
        rb = r0 + (r1 - r0) * t_bot + 0.0032
        rt = r0 + (r1 - r0) * t_top + 0.0032
        cone.add_cylinder(rb, rt, by1 - by0, "retroreflective_white", segments=14, base_center=(0.0, by0, 0.0))
    # Molded top grab-ring lip
    cone.add_torus(0.036, 0.007, "safety_orange", center=(0.0, 0.712, 0.0), major_segs=14, minor_segs=5)
    scene.add_node("ConeBody", mesh=cone, parent=b_idx)

    return scene.save(out_path)


def gen_prop_cardboard_box(out_path: Path) -> int:
    """
    props/cardboard_box.glb
    Corrugated kraft shipping carton with side hand-grip slots, front (-Z) shipping barcode label,
    folded overlapping top flaps & glossy tan BOPP packing-tape seam (~0.48m x 0.36m x 0.40m, Y=0.0):
    Nodes: BoxCarton, TopFlaps.
    """
    scene = GLTFSceneBuilder("CardboardBox")

    carton = MeshBuilder("BoxCartonMesh")
    # Grounded corrugated kraft box body (y=0.000..0.344) + subtle bottom tape strip
    carton.add_tapered_box((0.476, 0.396), (0.482, 0.402), 0.344, "cardboard_kraft", base_center=(0.0, 0.0, 0.0))
    # Die-cut dark hand-grip cutouts on -X/+X sides
    for sx in (-1, +1):
        carton.add_box((0.008, 0.034, 0.11), "cardboard_dark", center=(0.241 * sx, 0.255, 0.0))
    # Front (-Z) shipping manifest label + crimson FRAGILE header + barcode bars
    carton.add_box((0.16, 0.125, 0.005), "paper_white", center=(-0.10, 0.19, -0.201))
    carton.add_box((0.145, 0.024, 0.006), "cloth_crimson", center=(-0.10, 0.232, -0.202))
    for bx in (-0.145, -0.122, -0.102, -0.080, -0.058):
        carton.add_box((0.010, 0.036, 0.006), "rubber_black", center=(bx, 0.156, -0.202))
    # "THIS SIDE UP" crimson double-arrow badge on front-right (-Z)
    carton.add_box((0.058, 0.006, 0.005), "cloth_crimson", center=(+0.135, 0.105, -0.201))
    for ax in (+0.118, +0.152):
        carton.add_box((0.010, 0.042, 0.005), "cloth_crimson", center=(ax, 0.132, -0.201))
    c_idx = scene.add_node("BoxCarton", mesh=carton)

    flaps = MeshBuilder("TopFlapsMesh")
    # Dark inner flap seam shadow bed + left/right folded corrugated top flaps (y=0.344..0.356)
    flaps.add_box((0.46, 0.006, 0.38), "cardboard_dark", center=(0.0, 0.345, 0.0))
    for sx in (-1, +1):
        f_xf = mat4_trs(pos=(0.122 * sx, 0.350, 0.0), rot_deg=(0.0, 0.0, -1.2 * sx))
        flaps.add_box((0.234, 0.011, 0.398), "cardboard_kraft", center=(0.0, 0.0, 0.0), xform=f_xf)
    # Glossy tan BOPP packing tape sealing the center seam along Z and folding down -Z / +Z ends
    flaps.add_box((0.064, 0.005, 0.408), "packing_tape", center=(0.0, 0.358, 0.0))
    for sz in (-1, +1):
        flaps.add_box((0.064, 0.095, 0.005), "packing_tape", center=(0.0, 0.308, 0.203 * sz))
    scene.add_node("TopFlaps", mesh=flaps, parent=c_idx)

    return scene.save(out_path)


def gen_prop_glass_bottle(out_path: Path) -> int:
    """
    props/glass_bottle.glb
    Sculpted 14-segment emerald-tinted Bordeaux wine bottle with curved shoulder loft,
    crimson/gold neck foil capsule, wrap-around front (-Z) vintage parchment label & natural cork (~0.31m tall, Y=0.0):
    Nodes: BottleGlass, BottleCork.
    """
    scene = GLTFSceneBuilder("GlassBottle")

    glass = MeshBuilder("BottleGlassMesh")
    # 14-segment lathe profile from grounded base (Y=0.000) through curved shoulder to pouring lip
    profile = [
        (0.000, 0.036),
        (0.008, 0.041),
        (0.165, 0.041),
        (0.188, 0.037),
        (0.208, 0.026),
        (0.226, 0.0155),
        (0.262, 0.0150),
    ]
    segs = 14
    rings: List[List[Vec3]] = []
    for py, pr in profile:
        ring: List[Vec3] = []
        for i in range(segs):
            ang = (2.0 * math.pi * i) / segs
            ring.append((pr * math.cos(ang), py, -pr * math.sin(ang)))
        rings.append(ring)
    glass.add_loft(rings, "bottle_emerald", cap_bottom=True, cap_top=True)

    # Crimson & gold foil neck capsule + emerald pouring lip collar
    glass.add_cylinder(0.0156, 0.0156, 0.026, "cloth_crimson", segments=14, base_center=(0.0, 0.262, 0.0))
    glass.add_cylinder(0.0160, 0.0160, 0.005, "gold_shiny", segments=14, base_center=(0.0, 0.260, 0.0))
    glass.add_cylinder(0.0178, 0.0175, 0.010, "bottle_emerald", segments=14, base_center=(0.0, 0.288, 0.0))

    # Watertight 6-facet curved parchment vintage wine label hugging front (-Z) barrel (ang 36..144 deg)
    arc_steps = 6
    r_in, r_out = 0.0412, 0.0428
    ly0, ly1 = 0.048, 0.146
    for k in range(arc_steps):
        a0 = math.radians(36.0 + (108.0 * k) / arc_steps)
        a1 = math.radians(36.0 + (108.0 * (k + 1)) / arc_steps)
        c0, s0 = math.cos(a0), math.sin(a0)
        c1, s1 = math.cos(a1), math.sin(a1)
        # Outer curved parchment face (-Z outward) + top/bottom caps
        ob0 = (r_out * c0, ly0, -r_out * s0)
        ob1 = (r_out * c1, ly0, -r_out * s1)
        ot1 = (r_out * c1, ly1, -r_out * s1)
        ot0 = (r_out * c0, ly1, -r_out * s0)
        ib0 = (r_in * c0, ly0, -r_in * s0)
        ib1 = (r_in * c1, ly0, -r_in * s1)
        it1 = (r_in * c1, ly1, -r_in * s1)
        it0 = (r_in * c0, ly1, -r_in * s0)
        glass.add_quad(ob0, ob1, ot1, ot0, "cloth_civ_cream")
        glass.add_quad(it0, it1, ot1, ot0, "cloth_civ_cream")
        glass.add_quad(ob0, ib0, ib1, ob1, "cloth_civ_cream")
        if k == 0:
            glass.add_quad(ib0, ob0, ot0, it0, "cloth_civ_cream")
        if k == arc_steps - 1:
            glass.add_quad(ob1, ib1, it1, ot1, "cloth_civ_cream")
    # Crimson & gold crest medallion centered on front (-Z) label
    glass.add_box((0.034, 0.022, 0.004), "cloth_crimson", center=(0.0, 0.112, -0.0432))
    glass.add_box((0.022, 0.012, 0.004), "gold_shiny", center=(0.0, 0.082, -0.0432))
    b_idx = scene.add_node("BottleGlass", mesh=glass)

    cork = MeshBuilder("BottleCorkMesh")
    cork.add_cylinder(0.0132, 0.0144, 0.018, "cork_tan", segments=12, base_center=(0.0, 0.298, 0.0))
    scene.add_node("BottleCork", mesh=cork, parent=b_idx)

    return scene.save(out_path)


def gen_prop_ceramic_mug(out_path: Path) -> int:
    """
    props/ceramic_mug.glb
    Hefty glazed stoneware coffee mug with unglazed foot ring, crimson/teal Neo-Noir stripe,
    rolled top rim, hollow interior wall + dark espresso fill, and sculpted D-handle (~0.114m tall, Y=0.0):
    Nodes: MugCup, MugHandle.
    """
    scene = GLTFSceneBuilder("CeramicMug")

    cup = MeshBuilder("MugCupMesh")
    segs = 14
    # Unglazed stoneware foot ring grounded at Y=0.000 + outer glazed barrel + crimson accent band
    cup.add_cylinder(0.042, 0.045, 0.008, "cloth_civ_cream", segments=segs, base_center=(0.0, 0.0, 0.0))
    cup.add_cylinder(0.045, 0.048, 0.100, "ceramic_glaze", segments=segs, base_center=(0.0, 0.008, 0.0), cap_top=False)
    cup.add_cylinder(0.0472, 0.0478, 0.024, "cloth_crimson", segments=segs, base_center=(0.0, 0.044, 0.0))
    cup.add_cylinder(0.0479, 0.0481, 0.006, "gold_shiny", segments=segs, base_center=(0.0, 0.068, 0.0))
    # Rolled ceramic lip torus + true inward-facing hollow interior wall down to glossy dark espresso surface!
    cup.add_torus(0.0442, 0.0044, "ceramic_glaze", center=(0.0, 0.108, 0.0), major_segs=segs, minor_segs=6)
    ring_in_top = [(0.0405 * math.cos((2.0 * math.pi * i) / segs), 0.108, -0.0405 * math.sin((2.0 * math.pi * i) / segs)) for i in range(segs)]
    ring_in_bot = [(0.0395 * math.cos((2.0 * math.pi * i) / segs), 0.080, -0.0395 * math.sin((2.0 * math.pi * i) / segs)) for i in range(segs)]
    cup.add_loft([ring_in_top, ring_in_bot], "ceramic_glaze", cap_bottom=False, cap_top=False)
    cup.add_cylinder(0.0398, 0.0398, 0.004, "coffee_dark", segments=segs, base_center=(0.0, 0.078, 0.0))
    m_idx = scene.add_node("MugCup", mesh=cup)

    # Sculpted 7-segment D-loop mug handle on +X side
    handle = MeshBuilder("MugHandleMesh")
    h_pts = [
        (+0.044, 0.086),
        (+0.068, 0.088),
        (+0.079, 0.072),
        (+0.080, 0.054),
        (+0.076, 0.036),
        (+0.064, 0.024),
        (+0.043, 0.026),
    ]
    h_rings: List[List[Vec3]] = []
    p_segs = 8
    rx_t, rz_t = 0.0055, 0.0085
    for idx_p, (hx, hy) in enumerate(h_pts):
        if idx_p == 0:
            tx, ty = h_pts[1][0] - hx, h_pts[1][1] - hy
        elif idx_p == len(h_pts) - 1:
            tx, ty = hx - h_pts[-2][0], hy - h_pts[-2][1]
        else:
            tx, ty = h_pts[idx_p + 1][0] - h_pts[idx_p - 1][0], h_pts[idx_p + 1][1] - h_pts[idx_p - 1][1]
        tlen = max(math.hypot(tx, ty), 1e-6)
        # Outward radial basis in XY plane: (-Z) x (tx, ty, 0) = (+ty, -tx, 0)
        nx_p, ny_p = ty / tlen, -tx / tlen
        ring_h: List[Vec3] = []
        for j in range(p_segs):
            ang = (2.0 * math.pi * j) / p_segs
            ca, sa = math.cos(ang), math.sin(ang)
            ring_h.append((hx + rx_t * ca * nx_p, hy + rx_t * ca * ny_p, -rz_t * sa))
        h_rings.append(ring_h)
    handle.add_loft(h_rings, "ceramic_glaze", cap_bottom=True, cap_top=True)
    scene.add_node("MugHandle", mesh=handle, parent=m_idx)

    return scene.save(out_path)


# =============================================================================
# 6I. Season 3 Wave Q1 Mobile Command Van Stations & Lived-In World Props (9 Models, Y=0.0, Front -Z)
# =============================================================================

def gen_prop_van_command_desk(out_path: Path) -> int:
    """
    props/van_command_desk.glb
    Mobile Command Van Tactical Shop & Skill/Van Upgrade Workbench (1.90m W x 0.70m D x 0.82m H desk,
    triple non-blooming telemetry monitors up to 1.36m, mechanical keyboard, UHF radio & SupplyDropTray;
    grounded Y=0.0, front -Z):
    Nodes: CommandDeskFrame, TelemetryMonitors, SupplyDropTray.
    """
    scene = GLTFSceneBuilder("VanCommandDesk")

    desk = MeshBuilder("CommandDeskFrameMesh")
    # 4 bolted heavy steel floor flanges grounded at Y=0.000 + reinforced tubular legs
    for lx in (-0.88, +0.88):
        for lz in (-0.28, +0.28):
            desk.add_box((0.11, 0.022, 0.11), "cast_iron", center=(lx, 0.011, lz))
            desk.add_box((0.068, 0.76, 0.068), "gunmetal", center=(lx, 0.391, lz))
    # Under-desk rackmount UPS battery & encrypted telemetry server + copper conduit
    desk.add_box((1.78, 0.032, 0.56), "galvanized_rib", center=(0.0, 0.18, +0.02))
    desk.add_box((0.68, 0.22, 0.44), "cloth_dark", center=(-0.44, 0.306, +0.04))
    desk.add_box((0.60, 0.020, 0.012), "phosphor_cyan_soft", center=(-0.44, 0.35, -0.182))
    desk.add_box((0.48, 0.18, 0.40), "kevlar_olive", center=(+0.26, 0.286, +0.04))
    # Left under-desk tactical drawer pod (-X)
    desk.add_box((0.44, 0.26, 0.54), "gunmetal", center=(-0.62, 0.63, 0.0))
    for dy in (0.57, 0.69):
        desk.add_box((0.38, 0.095, 0.020), "safe_steel", center=(-0.62, dy, -0.275))
        desk.add_box((0.12, 0.016, 0.024), "gold_shiny", center=(-0.62, dy, -0.290))
    # Armored ESD dark tabletop (y=0.77..0.82) with brushed steel bumper lip & hazard corner guards
    desk.add_box((1.90, 0.048, 0.70), "cloth_dark", center=(0.0, 0.796, 0.0))
    desk.add_box((1.92, 0.028, 0.72), "steel_bright", center=(0.0, 0.778, 0.0))
    # Illuminated mechanical keyboard & UHF field tactical radio on left/center desktop
    kb_xf = mat4_trs(pos=(-0.26, 0.832, -0.16), rot_deg=(6.0, 0.0, 0.0))
    desk.add_box((0.42, 0.020, 0.14), "gunmetal", center=(0.0, 0.0, 0.0), xform=kb_xf)
    desk.add_box((0.38, 0.008, 0.10), "phosphor_cyan_soft", center=(0.0, 0.012, 0.0), xform=kb_xf)
    desk.add_box((0.20, 0.095, 0.16), "kevlar_olive", center=(-0.74, 0.868, +0.08))  # Tactical UHF radio
    desk.add_box((0.13, 0.036, 0.010), "phosphor_amber_soft", center=(-0.74, 0.88, -0.002))
    desk.add_cylinder(0.008, 0.004, 0.28, "steel_bright", segments=6, base_center=(-0.81, 0.915, +0.12))
    d_idx = scene.add_node("CommandDeskFrame", mesh=desk)

    # Triple angled non-blooming tactical monitors (left radar, center shop/skills, right van upgrades)
    mons = MeshBuilder("TelemetryMonitorsMesh")
    mons.add_box((1.24, 0.045, 0.055), "gunmetal", center=(-0.24, 0.98, +0.24))
    for mx in (-0.64, -0.24, +0.16):
        mons.add_cylinder(0.022, 0.026, 0.22, "gunmetal", segments=8, base_center=(mx, 0.82, +0.24))
    mon_specs = [
        ((-0.68, 1.12, +0.15), +16.0, "phosphor_cyan_soft"),
        ((-0.24, 1.14, +0.19), 0.0, "phosphor_green_soft"),
        ((+0.20, 1.12, +0.15), -16.0, "phosphor_amber_soft"),
    ]
    for mpos, myaw, mscr in mon_specs:
        m_xf = mat4_trs(pos=mpos, rot_deg=(5.0, myaw, 0.0))
        mons.add_box((0.42, 0.28, 0.032), "gunmetal", center=(0.0, 0.0, 0.0), xform=m_xf)
        mons.add_box((0.38, 0.24, 0.010), "glass_dark", center=(0.0, 0.0, -0.016), xform=m_xf)
        mons.add_box((0.35, 0.21, 0.008), mscr, center=(0.0, 0.0, -0.020), xform=m_xf)
        mons.add_box((0.31, 0.022, 0.006), "glass_dark", center=(0.0, +0.055, -0.024), xform=m_xf)
        mons.add_box((0.31, 0.022, 0.006), "glass_dark", center=(0.0, -0.035, -0.024), xform=m_xf)
    scene.add_node("TelemetryMonitors", mesh=mons, parent=d_idx)

    # Dedicated SupplyDropTray on right tabletop (+0.58, 0.82, -0.04) where field-purchased gear materializes!
    tray = MeshBuilder("SupplyDropTrayMesh")
    tray.add_tapered_box((0.56, 0.48), (0.52, 0.44), 0.024, "galvanized_rib", base_center=(0.0, 0.0, 0.0))
    tray.add_box((0.46, 0.008, 0.38), "cloth_civ_teal", center=(0.0, 0.024, 0.0))
    for cx in (-0.24, +0.24):
        for cz in (-0.20, +0.20):
            tray.add_box((0.055, 0.036, 0.055), "ziptie_yellow", center=(cx, 0.018, cz))
    tray.add_box((0.38, 0.010, 0.022), "phosphor_amber_soft", center=(0.0, 0.026, -0.21))
    scene.add_node("SupplyDropTray", mesh=tray, parent=d_idx, translation=(+0.58, 0.82, -0.04))

    return scene.save(out_path)


def gen_prop_van_loot_rack(out_path: Path) -> int:
    """
    props/van_loot_rack.glb
    Heavy-duty 3-tier padded Mobile Command Van loot shelving & gear locker (2.20m W x 0.66m D x 1.88m H,
    grounded Y=0.0, open front -Z):
    Nodes: RackStructure, PaddedShelves.
    """
    scene = GLTFSceneBuilder("VanLootRack")

    rack = MeshBuilder("RackStructureMesh")
    for lx in (-1.06, -0.32, +1.06):
        for lz in (-0.29, +0.29):
            rack.add_box((0.09, 0.020, 0.09), "cast_iron", center=(lx, 0.010, lz))
            rack.add_box((0.058, 1.86, 0.058), "gunmetal", center=(lx, 0.94, lz))
    # Left enclosed armored tactical locker cubby (x=-1.06..-0.32) with mesh vent & yellow latch
    rack.add_box((0.72, 1.72, 0.58), "safe_steel", center=(-0.69, 0.94, +0.01))
    rack.add_box((0.62, 1.58, 0.022), "galvanized_matte", center=(-0.69, 0.94, -0.285))
    for vy in (1.32, 1.40, 1.48):
        rack.add_box((0.42, 0.025, 0.028), "gunmetal", center=(-0.69, vy, -0.292))
    rack.add_box((0.04, 0.16, 0.036), "ziptie_yellow", center=(-0.44, 0.96, -0.302))
    # Side X-brace retaining bars on right open shelving bay
    for sy in (0.44, 1.06, 1.62):
        rack.add_box((0.035, 0.035, 0.56), "gunmetal", center=(+1.06, sy, 0.0))
    r_idx = scene.add_node("RackStructure", mesh=rack)

    shelves = MeshBuilder("PaddedShelvesMesh")
    # 3 wide open padded kevlar-olive cargo shelves (x=-0.30..+1.06 -> cx=+0.38, w=1.34m) + anti-roll front lips
    for sy in (0.12, 0.72, 1.32, 1.84):
        shelves.add_box((1.36, 0.042, 0.60), "gunmetal", center=(+0.38, sy, 0.0))
        shelves.add_box((1.30, 0.018, 0.54), "kevlar_olive", center=(+0.38, sy + 0.028, 0.0))
        shelves.add_box((1.36, 0.055, 0.026), "ziptie_yellow", center=(+0.38, sy + 0.035, -0.295))
    # Pre-staged tactical ammo canister & coiled ratchet tie-down strap on top shelf for lived-in craft
    shelves.add_box((0.36, 0.20, 0.24), "kevlar_olive", center=(+0.74, 1.45, +0.06))
    shelves.add_box((0.32, 0.03, 0.02), "ziptie_yellow", center=(+0.74, 1.48, -0.062))
    shelves.add_cylinder(0.09, 0.09, 0.06, "cloth_crimson", segments=10, base_center=(+0.02, 1.36, +0.08))
    scene.add_node("PaddedShelves", mesh=shelves, parent=r_idx)

    return scene.save(out_path)


def gen_prop_wall_tool_pegboard(out_path: Path) -> int:
    """
    props/wall_tool_pegboard.glb
    Mounted tactical tool pegboard (1.60m W x 0.86m H x 0.09m D, grounded Y=0.0, back Z=0, front -Z):
    Nodes: PegboardFrame, MountedTools.
    """
    scene = GLTFSceneBuilder("WallToolPegboard")

    frame = MeshBuilder("PegboardFrameMesh")
    frame.add_box((1.60, 0.86, 0.032), "gunmetal", center=(0.0, 0.43, -0.016))
    frame.add_box((1.50, 0.76, 0.016), "cloth_dark", center=(0.0, 0.43, -0.036))
    frame.add_box((1.52, 0.042, 0.075), "safe_steel", center=(0.0, 0.835, -0.045))
    frame.add_box((1.38, 0.016, 0.035), "emissive_headlight", center=(0.0, 0.812, -0.056))
    f_idx = scene.add_node("PegboardFrame", mesh=frame)

    tools = MeshBuilder("MountedToolsMesh")
    # Mounted crimson crowbar (-X), brass blowtorch, coiled yellow zipties, chrome wrench & pinned villa blueprint (+X)
    cb_xf = mat4_trs(pos=(-0.54, 0.46, -0.058), rot_deg=(0.0, 0.0, -14.0))
    tools.add_cylinder(0.015, 0.015, 0.48, "crowbar_red", segments=8, base_center=(0.0, -0.24, 0.0), xform=cb_xf)
    tools.add_box((0.075, 0.022, 0.022), "steel_bright", center=(+0.03, +0.23, 0.0), xform=cb_xf)
    tools.add_cylinder(0.034, 0.034, 0.16, "card_vip_blue", segments=10, base_center=(-0.24, 0.28, -0.068))
    tools.add_cylinder(0.014, 0.010, 0.11, "gold_shiny", segments=8, base_center=(-0.24, 0.44, -0.068))
    tools.add_torus(0.075, 0.014, "ziptie_yellow", center=(0.0, 0.0, 0.0), major_segs=12, minor_segs=5,
                    xform=mat4_trs(pos=(+0.04, 0.52, -0.058), rot_deg=(90.0, 0.0, 0.0)))
    tools.add_box((0.036, 0.28, 0.016), "steel_bright", center=(+0.04, 0.26, -0.056))
    # Pinned blue schematic blueprint on right side of pegboard
    tools.add_box((0.42, 0.50, 0.008), "card_vip_blue", center=(+0.46, 0.44, -0.048))
    tools.add_box((0.34, 0.38, 0.004), "paper_white", center=(+0.46, 0.44, -0.053))
    tools.add_box((0.30, 0.34, 0.004), "card_vip_blue", center=(+0.46, 0.44, -0.055))
    scene.add_node("MountedTools", mesh=tools, parent=f_idx)

    return scene.save(out_path)


def gen_prop_heist_corkboard(out_path: Path) -> int:
    """
    props/heist_corkboard.glb
    Wall-mounted heist planning & surveillance corkboard (1.44m W x 0.94m H x 0.07m D, Y=0.0, front -Z):
    Nodes: BoardFrame, PinnedIntel.
    """
    scene = GLTFSceneBuilder("HeistCorkboard")

    frame = MeshBuilder("BoardFrameMesh")
    frame.add_box((1.44, 0.94, 0.042), "wood_walnut", center=(0.0, 0.47, -0.021))
    frame.add_box((1.34, 0.84, 0.018), "folder_manila", center=(0.0, 0.47, -0.042))
    frame.add_box((1.44, 0.036, 0.082), "wood_walnut", center=(0.0, 0.018, -0.041))  # Marker tray at Y=0
    b_idx = scene.add_node("BoardFrame", mesh=frame)

    intel = MeshBuilder("PinnedIntelMesh")
    intel.add_box((0.46, 0.52, 0.008), "card_vip_blue", center=(-0.38, 0.50, -0.054))
    intel.add_box((0.34, 0.40, 0.008), "paper_white", center=(+0.08, 0.54, -0.054))
    intel.add_box((0.28, 0.22, 0.008), "cloth_civ_cream", center=(+0.45, 0.60, -0.054))
    intel.add_box((0.22, 0.14, 0.006), "glass_dark", center=(+0.45, 0.62, -0.058))
    intel.add_box((0.16, 0.16, 0.008), "ziptie_yellow", center=(+0.42, 0.30, -0.054))
    for px, py in ((-0.38, 0.72), (+0.08, 0.71), (+0.45, 0.69), (+0.42, 0.36)):
        intel.add_uv_sphere(0.016, "cloth_crimson", center=(px, py, -0.062), segments=8, rings_count=4)
    # Red conspiracy yarn connecting pinned intel photos
    intel.add_box((0.46, 0.008, 0.006), "cloth_crimson", center=(-0.15, 0.715, -0.059))
    yarn2_xf = mat4_trs(pos=(+0.26, 0.53, -0.059), rot_deg=(0.0, 0.0, -44.0))
    intel.add_box((0.48, 0.008, 0.006), "cloth_crimson", center=(0.0, 0.0, 0.0), xform=yarn2_xf)
    scene.add_node("PinnedIntel", mesh=intel, parent=b_idx)

    return scene.save(out_path)


def gen_prop_bookshelf_tall(out_path: Path) -> int:
    """
    props/bookshelf_tall.glb
    Hero mansion/house walnut bookcase with crown molding, base plinth, 5 shelves & 26 colorful book spines
    (1.16m W x 2.02m H x 0.40m D, grounded Y=0.0, open front -Z):
    Nodes: BookshelfFrame, BookRows.
    """
    scene = GLTFSceneBuilder("BookshelfTall")

    frame = MeshBuilder("BookshelfFrameMesh")
    frame.add_tapered_box((1.18, 0.42), (1.14, 0.39), 0.08, "wood_walnut", base_center=(0.0, 0.0, 0.0))
    frame.add_box((0.042, 1.86, 0.38), "wood_walnut", center=(-0.549, 1.01, 0.0))
    frame.add_box((0.042, 1.86, 0.38), "wood_walnut", center=(+0.549, 1.01, 0.0))
    frame.add_box((1.14, 1.86, 0.028), "wood_warm", center=(0.0, 1.01, +0.176))  # Rear panel (+Z)
    for sy in (0.44, 0.82, 1.20, 1.58):
        frame.add_box((1.06, 0.028, 0.35), "wood_walnut", center=(0.0, sy, -0.005))
    frame.add_tapered_box((1.14, 0.39), (1.22, 0.44), 0.08, "wood_walnut", base_center=(0.0, 1.94, 0.0))
    f_idx = scene.add_node("BookshelfFrame", mesh=frame)

    books = MeshBuilder("BookRowsMesh")
    palette_cycle = [
        "cloth_crimson",
        "card_vip_blue",
        "kevlar_olive",
        "cloth_civ_teal",
        "folder_manila",
        "van_navy",
        "wood_light",
        "cloth_civ_cream",
    ]
    shelf_tops = (0.08, 0.454, 0.834, 1.214, 1.594)
    b_seq = 0
    for s_idx, y_base in enumerate(shelf_tops):
        cur_x = -0.49 + (0.03 if s_idx % 2 == 1 else 0.0)
        for k in range(6):
            bw = 0.052 + 0.012 * ((k + s_idx) % 3)
            bh = 0.24 + 0.024 * ((k * 2 + s_idx) % 4)
            bd = 0.23 + 0.015 * (k % 2)
            bmat = palette_cycle[b_seq % len(palette_cycle)]
            b_seq += 1
            books.add_box((bw, bh, bd), bmat, center=(cur_x + bw * 0.5, y_base + bh * 0.5, +0.02))
            books.add_box((bw * 0.82, 0.016, bd + 0.004), "gold_shiny", center=(cur_x + bw * 0.5, y_base + bh * 0.78, +0.02))
            cur_x += bw + 0.008
        # Leaning end-book or brass decorative sphere bookend on alternate shelves
        if s_idx % 2 == 0:
            lean_xf = mat4_trs(pos=(cur_x + 0.06, y_base + 0.13, +0.02), rot_deg=(0.0, 0.0, 18.0))
            books.add_box((0.048, 0.26, 0.23), "cloth_crimson", center=(0.0, 0.0, 0.0), xform=lean_xf)
        else:
            books.add_box((0.12, 0.022, 0.14), "wood_walnut", center=(+0.36, y_base + 0.011, +0.01))
            books.add_uv_sphere(0.068, "gold_shiny", center=(+0.36, y_base + 0.095, +0.01), segments=10, rings_count=6)
    scene.add_node("BookRows", mesh=books, parent=f_idx)

    return scene.save(out_path)


def gen_prop_dining_table_set(out_path: Path) -> int:
    """
    props/dining_table_set.glb
    Lived-in walnut dining table with beveled apron & centerpiece runner + 4 tucked slatted chairs
    (1.62m W x 0.76m H x 0.98m D table, grounded Y=0.0, front -Z):
    Nodes: DiningTable, DiningChairs.
    """
    scene = GLTFSceneBuilder("DiningTableSet")

    tbl = MeshBuilder("DiningTableMesh")
    for lx in (-0.70, +0.70):
        for lz in (-0.39, +0.39):
            tbl.add_tapered_box((0.048, 0.048), (0.072, 0.072), 0.71, "wood_walnut", base_center=(lx, 0.0, lz))
    tbl.add_box((1.38, 0.075, 0.76), "wood_walnut", center=(0.0, 0.69, 0.0))
    tbl.add_tapered_box((1.62, 0.98), (1.58, 0.94), 0.046, "wood_warm", base_center=(0.0, 0.714, 0.0))
    # Cream linen table runner across center
    tbl.add_box((1.32, 0.006, 0.28), "cloth_civ_cream", center=(0.0, 0.763, 0.0))
    t_idx = scene.add_node("DiningTable", mesh=tbl)

    chairs = MeshBuilder("DiningChairsMesh")
    chair_spots = [
        ((-0.42, -0.54), 0.0),
        ((+0.42, -0.54), 0.0),
        ((-0.42, +0.54), 180.0),
        ((+0.42, +0.54), 180.0),
    ]
    for (cx, cz), cyaw in chair_spots:
        c_xf = mat4_trs(pos=(cx, 0.0, cz), rot_deg=(0.0, cyaw, 0.0))
        for clx in (-0.19, +0.19):
            for clz in (-0.18, +0.18):
                chairs.add_box((0.038, 0.44, 0.038), "wood_walnut", center=(clx, 0.22, clz), xform=c_xf)
        chairs.add_box((0.44, 0.038, 0.42), "wood_walnut", center=(0.0, 0.44, 0.0), xform=c_xf)
        chairs.add_tapered_box((0.40, 0.38), (0.37, 0.35), 0.036, "cloth_crimson", base_center=(0.0, 0.458, +0.01), xform=c_xf)
        # Slatted chair backrest on outer -Z edge of local chair frame (facing +Z into table when cyaw=0!)
        for slx in (-0.19, +0.19):
            chairs.add_box((0.038, 0.46, 0.038), "wood_walnut", center=(slx, 0.68, -0.18), xform=c_xf)
        chairs.add_box((0.44, 0.055, 0.036), "wood_walnut", center=(0.0, 0.89, -0.18), xform=c_xf)
        for spx in (-0.09, 0.0, +0.09):
            chairs.add_box((0.032, 0.36, 0.020), "wood_warm", center=(spx, 0.66, -0.18), xform=c_xf)
    scene.add_node("DiningChairs", mesh=chairs, parent=t_idx)

    return scene.save(out_path)


def gen_prop_server_rack(out_path: Path) -> int:
    """
    props/server_rack.glb
    High-security Mansion / SecretVault 42U enterprise server cabinet with smoked glass door frame,
    8 rackmount blade servers & controlled non-blooming telemetry LEDs (0.72m W x 1.98m H x 0.78m D, Y=0.0, front -Z):
    Nodes: RackCabinet, BladeUnits.
    """
    scene = GLTFSceneBuilder("ServerRack")

    cab = MeshBuilder("RackCabinetMesh")
    for fx in (-0.30, +0.30):
        for fz in (-0.33, +0.33):
            cab.add_box((0.08, 0.04, 0.08), "rubber_black", center=(fx, 0.02, fz))
    cab.add_box((0.72, 1.90, 0.74), "cloth_dark", center=(0.0, 0.99, +0.02))
    cab.add_tapered_box((0.74, 0.78), (0.70, 0.74), 0.045, "gunmetal", base_center=(0.0, 1.94, 0.0))
    # Front (-Z) beveled steel door stiles & smoked dark glass window surround
    for sx in (-1, +1):
        cab.add_box((0.065, 1.88, 0.045), "gunmetal", center=(0.325 * sx, 0.99, -0.365))
    for sy in (0.08, 1.90):
        cab.add_box((0.59, 0.065, 0.045), "gunmetal", center=(0.0, sy, -0.365))
    cab.add_box((0.024, 0.16, 0.026), "steel_bright", center=(+0.31, 1.02, -0.395))  # Swing handle
    c_idx = scene.add_node("RackCabinet", mesh=cab)

    blades = MeshBuilder("BladeUnitsMesh")
    led_mats = ["phosphor_cyan_soft", "phosphor_green_soft", "phosphor_cyan_soft", "phosphor_amber_soft"]
    for bi in range(8):
        by = 0.24 + bi * 0.205
        blades.add_box((0.56, 0.165, 0.036), "gunmetal", center=(0.0, by, -0.345))
        blades.add_box((0.36, 0.095, 0.014), "cast_iron", center=(-0.06, by, -0.366))
        blades.add_box((0.14, 0.022, 0.016), led_mats[bi % len(led_mats)], center=(+0.18, by + 0.035, -0.368))
        blades.add_box((0.055, 0.018, 0.016), "phosphor_green_soft", center=(+0.21, by - 0.035, -0.368))
    # Copper vertical cable trunk visible along inner right rail
    blades.add_cylinder(0.016, 0.016, 1.62, "copper_metallic", segments=8, base_center=(+0.26, 0.16, -0.335))
    scene.add_node("BladeUnits", mesh=blades, parent=c_idx)

    return scene.save(out_path)


def gen_prop_potted_plant(out_path: Path) -> int:
    """
    props/potted_plant.glb
    Architectural glazed ceramic indoor planter with rich dark soil & lush multi-tiered indoor ficus/monstera fronds
    (~0.58m W x 1.18m H, grounded Y=0.0):
    Nodes: PlanterPot, FoliageFronds.
    """
    scene = GLTFSceneBuilder("PottedPlant")

    pot = MeshBuilder("PlanterPotMesh")
    pot.add_cylinder(0.155, 0.205, 0.36, "ceramic_glaze", segments=14, base_center=(0.0, 0.0, 0.0))
    pot.add_torus(0.206, 0.018, "ceramic_glaze", center=(0.0, 0.36, 0.0), major_segs=14, minor_segs=6)
    pot.add_cylinder(0.185, 0.185, 0.022, "wood_walnut", segments=14, base_center=(0.0, 0.335, 0.0))  # Soil bed
    pot.add_cylinder(0.168, 0.172, 0.018, "gold_shiny", segments=14, base_center=(0.0, 0.16, 0.0))  # Brass accent band
    p_idx = scene.add_node("PlanterPot", mesh=pot)

    fronds = MeshBuilder("FoliageFrondsMesh")
    for sx, sz, rx, rz, sh in (
        (0.0, 0.0, 4.0, -3.0, 0.62),
        (-0.04, -0.03, 14.0, 16.0, 0.48),
        (+0.04, +0.03, -12.0, -15.0, 0.52),
    ):
        st_xf = mat4_trs(pos=(sx, 0.34, sz), rot_deg=(rx, 0.0, rz))
        fronds.add_cylinder(0.022, 0.012, sh, "wood_warm", segments=7, base_center=(0.0, 0.0, 0.0), xform=st_xf)
    leaf_specs = [
        (0.0, 0.56, 26.0, 0.26, "foliage_dark"),
        (72.0, 0.58, 28.0, 0.27, "foliage_mid"),
        (144.0, 0.55, 25.0, 0.26, "foliage_dark"),
        (216.0, 0.59, 27.0, 0.27, "foliage_mid"),
        (288.0, 0.57, 26.0, 0.26, "foliage_dark"),
        (36.0, 0.78, 36.0, 0.24, "foliage_mid"),
        (126.0, 0.80, 34.0, 0.24, "foliage_bright"),
        (216.0, 0.77, 35.0, 0.23, "foliage_mid"),
        (306.0, 0.81, 33.0, 0.24, "foliage_bright"),
        (15.0, 0.98, 52.0, 0.20, "foliage_bright"),
        (135.0, 1.00, 50.0, 0.20, "foliage_bright"),
        (255.0, 0.99, 54.0, 0.20, "foliage_mid"),
    ]
    for lyaw, ly, pitch_out, l_len, lmat in leaf_specs:
        l_xf = mat4_trs(pos=(0.0, ly, 0.0), rot_deg=(pitch_out, lyaw, 0.0))
        fronds.add_tapered_box((0.06, 0.012), (0.14, 0.010), l_len * 0.62, lmat, base_center=(0.0, 0.0, 0.0), xform=l_xf)
        fronds.add_tapered_box((0.14, 0.010), (0.02, 0.006), l_len * 0.38, lmat, base_center=(0.0, l_len * 0.62, 0.0), xform=l_xf)
    scene.add_node("FoliageFronds", mesh=fronds, parent=p_idx)

    return scene.save(out_path)


def gen_prop_street_hydrant(out_path: Path) -> int:
    """
    props/street_hydrant.glb
    Classic cast-iron crimson curbside fire hydrant with bolted base flange, fluted column,
    domed bonnet, pentagon wrench nut & 3 brass/steel hose nozzle caps (~0.44m W x 0.78m H, Y=0.0, front -Z):
    Nodes: HydrantBody, NozzleCaps.
    """
    scene = GLTFSceneBuilder("StreetHydrant")

    body = MeshBuilder("HydrantBodyMesh")
    # Octagonal base flange grounded at Y=0.000 + 8 flange bolts + fluted crimson standpipe barrel
    body.add_cylinder(0.185, 0.175, 0.045, "cast_iron", segments=8, base_center=(0.0, 0.0, 0.0))
    body.add_cylinder(0.155, 0.140, 0.065, "crowbar_red", segments=12, base_center=(0.0, 0.045, 0.0))
    body.add_cylinder(0.128, 0.134, 0.44, "crowbar_red", segments=12, base_center=(0.0, 0.11, 0.0))
    for ri in range(6):
        r_xf = mat4_rot_y(math.radians(ri * 60.0))
        body.add_box((0.024, 0.38, 0.022), "cloth_crimson", center=(0.0, 0.33, -0.132), xform=r_xf)
    # Upper collar ring, domed bonnet & top pentagon wrench operating nut
    body.add_torus(0.142, 0.020, "crowbar_red", center=(0.0, 0.555, 0.0), major_segs=12, minor_segs=6)
    body.add_cylinder(0.136, 0.092, 0.11, "crowbar_red", segments=12, base_center=(0.0, 0.57, 0.0))
    body.add_uv_sphere(0.094, "crowbar_red", center=(0.0, 0.675, 0.0), segments=12, rings_count=5, scale=(1.0, 0.68, 1.0))
    body.add_cylinder(0.028, 0.026, 0.045, "gold_shiny", segments=5, base_center=(0.0, 0.735, 0.0))
    h_idx = scene.add_node("HydrantBody", mesh=body)

    caps = MeshBuilder("NozzleCapsMesh")
    # Large front (-Z) pumper steamer nozzle + left/right 2.5-inch hose outlet nozzles & retention chains
    p_xf = mat4_trs(pos=(0.0, 0.39, -0.125), rot_deg=(-90.0, 0.0, 0.0))
    caps.add_cylinder(0.068, 0.064, 0.065, "crowbar_red", segments=10, base_center=(0.0, 0.0, 0.0), xform=p_xf)
    caps.add_cylinder(0.074, 0.072, 0.026, "steel_bright", segments=8, base_center=(0.0, 0.065, 0.0), xform=p_xf)
    caps.add_cylinder(0.024, 0.022, 0.024, "gold_shiny", segments=5, base_center=(0.0, 0.091, 0.0), xform=p_xf)
    for sx in (-1, +1):
        s_xf = mat4_trs(pos=(0.122 * sx, 0.42, 0.0), rot_deg=(0.0, 0.0, -90.0 * sx))
        caps.add_cylinder(0.048, 0.046, 0.058, "crowbar_red", segments=10, base_center=(0.0, 0.0, 0.0), xform=s_xf)
        caps.add_cylinder(0.054, 0.052, 0.022, "steel_bright", segments=8, base_center=(0.0, 0.058, 0.0), xform=s_xf)
        caps.add_cylinder(0.018, 0.016, 0.020, "gold_shiny", segments=5, base_center=(0.0, 0.080, 0.0), xform=s_xf)
    scene.add_node("NozzleCaps", mesh=caps, parent=h_idx)

    return scene.save(out_path)


# =============================================================================
# 6J. Season 3 Wave Q2 Environmental Storytelling & Luxury Lair/Villa Props (5 New Models, Y=0.0, Front -Z)
# =============================================================================

def gen_prop_war_table_heist(out_path: Path) -> int:
    """
    props/war_table_heist.glb
    Master-Thief Hideout Tactical War-Table (2.10m W x 1.24m D x 0.84m H table + lamp to 1.26m, Y=0.0, front -Z):
    illuminated raised city blueprint map, 3D miniature villa/mansion/vault/van diorama, red route pins,
    brass banker's desk lamp & stacked classified intel folders.
    Nodes: WarTableBase, CityDioramaMap, TacticalProps.
    """
    scene = GLTFSceneBuilder("WarTableHeist")

    base = MeshBuilder("WarTableBaseMesh")
    for lx in (-0.94, +0.94):
        for lz in (-0.52, +0.52):
            base.add_box((0.12, 0.024, 0.12), "cast_iron", center=(lx, 0.012, lz))
            base.add_tapered_box((0.085, 0.085), (0.098, 0.098), 0.76, "gunmetal", base_center=(lx, 0.024, lz))
    # Lower storage stretcher shelf with rolled white/blue architectural blueprint tubes
    base.add_box((1.88, 0.034, 0.96), "safe_steel", center=(0.0, 0.24, 0.0))
    for tz, tmat in ((-0.16, "paper_white"), (+0.02, "card_vip_blue"), (+0.18, "folder_manila")):
        tube_xf = mat4_trs(pos=(-0.56, 0.295, tz), rot_deg=(0.0, 0.0, -90.0))
        base.add_cylinder(0.036, 0.036, 0.78, tmat, segments=10, base_center=(0.0, 0.0, 0.0), xform=tube_xf)
    # Heavy walnut & riveted-gunmetal war-table rim framing a recessed illuminated map well (y=0.78..0.84)
    base.add_tapered_box((2.06, 1.20), (2.10, 1.24), 0.055, "wood_walnut", base_center=(0.0, 0.775, 0.0))
    for sx in (-1, +1):
        base.add_box((0.16, 0.032, 1.24), "wood_warm", center=(0.97 * sx, 0.842, 0.0))
        for sz in (-1, +1):
            base.add_box((0.14, 0.05, 0.14), "gunmetal", center=(0.99 * sx, 0.835, 0.56 * sz))
    for sz in (-1, +1):
        base.add_box((1.78, 0.032, 0.15), "wood_warm", center=(0.0, 0.842, 0.545 * sz))
    w_idx = scene.add_node("WarTableBase", mesh=base)

    # Raised illuminated blueprint grid + 3D scale diorama of Suburb, Mansion, Police HQ, Vault & Command Van!
    diorama = MeshBuilder("CityDioramaMapMesh")
    diorama.add_box((1.76, 0.016, 0.94), "card_vip_blue", center=(0.0, 0.836, 0.0))
    diorama.add_box((1.70, 0.006, 0.88), "phosphor_cyan_soft", center=(0.0, 0.845, 0.0))
    diorama.add_box((1.64, 0.006, 0.82), "card_vip_blue", center=(0.0, 0.849, 0.0))
    # Miniature central asphalt avenue + scale 3D architectural target blocks
    diorama.add_box((0.18, 0.006, 0.78), "cloth_dark", center=(0.0, 0.854, 0.0))
    mini_blocks = [
        ((-0.44, 0.895, -0.20), (0.28, 0.085, 0.22), "cloth_civ_cream"),  # Villa scale model
        ((+0.44, 0.915, -0.18), (0.34, 0.125, 0.26), "wood_light"),       # Mansion estate model
        ((-0.42, 0.885, +0.22), (0.24, 0.065, 0.20), "cloth_police_navy"),# Police precinct model
        ((+0.42, 0.905, +0.22), (0.26, 0.105, 0.22), "safe_steel"),       # Secret Vault bunker model
        ((0.0, 0.875, +0.31), (0.075, 0.045, 0.15), "van_navy"),          # Miniature Command Van!
    ]
    for bpos, bsize, bmat in mini_blocks:
        diorama.add_box(bsize, bmat, center=bpos)
    # 4 glowing red tactical route pins + crimson infiltration route vectors
    pin_pts = [(-0.02, +0.22), (-0.30, -0.14), (+0.28, -0.12), (+0.32, +0.16)]
    for px, pz in pin_pts:
        diorama.add_cylinder(0.005, 0.004, 0.055, "steel_bright", segments=6, base_center=(px, 0.855, pz))
        diorama.add_uv_sphere(0.016, "emissive_red", center=(px, 0.915, pz), segments=8, rings_count=4)
    rt1_xf = mat4_trs(pos=(-0.16, 0.858, +0.04), rot_deg=(0.0, -38.0, 0.0))
    diorama.add_box((0.012, 0.006, 0.44), "cloth_crimson", center=(0.0, 0.0, 0.0), xform=rt1_xf)
    diorama.add_box((0.56, 0.006, 0.012), "cloth_crimson", center=(0.0, 0.858, -0.13))
    scene.add_node("CityDioramaMap", mesh=diorama, parent=w_idx)

    # Articulated brass banker's lamp, stacked classified intel dossiers, crimson folder & tactical radio
    props = MeshBuilder("TacticalPropsMesh")
    props.add_cylinder(0.095, 0.082, 0.026, "gold_shiny", segments=12, base_center=(-0.86, 0.858, +0.42))
    arm_xf = mat4_trs(pos=(-0.86, 0.884, +0.42), rot_deg=(-16.0, +32.0, 0.0))
    props.add_cylinder(0.014, 0.012, 0.36, "gold_shiny", segments=8, base_center=(0.0, 0.0, 0.0), xform=arm_xf)
    sh_xf = mat4_trs(pos=(-0.79, 1.21, +0.32), rot_deg=(24.0, +32.0, -90.0))
    props.add_cylinder(0.055, 0.055, 0.22, "foliage_mid", segments=10, base_center=(0.0, -0.11, 0.0), xform=sh_xf)
    props.add_uv_sphere(0.032, "led_warm_soft", center=(-0.78, 1.18, +0.30), segments=8, rings_count=4)
    # Stacked manila & crimson secret dossiers on front-right border
    f1_xf = mat4_trs(pos=(+0.78, 0.866, -0.44), rot_deg=(0.0, 14.0, 0.0))
    props.add_box((0.26, 0.020, 0.19), "folder_manila", center=(0.0, 0.0, 0.0), xform=f1_xf)
    f2_xf = mat4_trs(pos=(+0.80, 0.885, -0.43), rot_deg=(0.0, -9.0, 0.0))
    props.add_box((0.24, 0.016, 0.18), "cloth_crimson", center=(0.0, 0.0, 0.0), xform=f2_xf)
    props.add_box((0.14, 0.004, 0.05), "paper_white", center=(0.0, 0.010, 0.0), xform=f2_xf)
    scene.add_node("TacticalProps", mesh=props, parent=w_idx)

    return scene.save(out_path)


def gen_prop_crystal_chandelier(out_path: Path) -> int:
    """
    props/crystal_chandelier.glb
    Opulent Mansion / Rich Villa 8-arm 24k gold & cut-crystal hanging chandelier
    (~0.86m diameter x 0.92m tall, bottom crystal drop at exact Y=0.000, ceiling canopy at Y=0.920):
    Nodes: ChandelierFrame, CrystalTiers.
    """
    scene = GLTFSceneBuilder("CrystalChandelier")

    frame = MeshBuilder("ChandelierFrameMesh")
    # Ceiling canopy medallion (y=0.86..0.92) + suspension rod/chain + central turned brass urn spindle
    frame.add_cylinder(0.11, 0.14, 0.045, "gold_shiny", segments=14, base_center=(0.0, 0.875, 0.0))
    frame.add_torus(0.11, 0.012, "gold_shiny", center=(0.0, 0.875, 0.0), major_segs=14, minor_segs=5)
    frame.add_cylinder(0.016, 0.016, 0.44, "gold_shiny", segments=8, base_center=(0.0, 0.44, 0.0))
    frame.add_uv_sphere(0.068, "gold_shiny", center=(0.0, 0.38, 0.0), segments=12, rings_count=6, scale=(1.0, 1.35, 1.0))
    frame.add_torus(0.28, 0.014, "gold_shiny", center=(0.0, 0.36, 0.0), major_segs=16, minor_segs=5)
    frame.add_torus(0.17, 0.011, "gold_shiny", center=(0.0, 0.20, 0.0), major_segs=14, minor_segs=5)
    # 8 sweeping radial golden candelabra arms + bobeche drip cups
    for ai in range(8):
        ang_deg = ai * 45.0
        rad = math.radians(ang_deg)
        ca, sa = math.cos(rad), math.sin(rad)
        arm_xf = mat4_trs(pos=(0.05 * ca, 0.33, -0.05 * sa), rot_deg=(0.0, ang_deg, -72.0))
        frame.add_cylinder(0.012, 0.010, 0.36, "gold_shiny", segments=7, base_center=(0.0, 0.0, 0.0), xform=arm_xf)
        cx, cz = 0.39 * ca, -0.39 * sa
        frame.add_cylinder(0.044, 0.026, 0.022, "gold_shiny", segments=10, base_center=(cx, 0.41, cz))
        frame.add_cylinder(0.016, 0.016, 0.072, "paper_white", segments=8, base_center=(cx, 0.432, cz))  # Candle sleeve
    c_idx = scene.add_node("ChandelierFrame", mesh=frame)

    crystals = MeshBuilder("CrystalTiersMesh")
    # Bottom cut-crystal finial drop pyramid touching exact Y=0.000!
    crystals.add_cylinder(0.042, 0.002, 0.085, "retroreflective_white", segments=8,
                          base_center=(0.0, 0.0, 0.0),
                          xform=mat4_trs(pos=(0.0, 0.085, 0.0), rot_deg=(180.0, 0.0, 0.0)))
    crystals.add_cylinder(0.042, 0.018, 0.055, "retroreflective_white", segments=8, base_center=(0.0, 0.085, 0.0))
    # 8 warm non-blooming candle flame bulbs + 2 concentric rings of hanging faceted crystal prisms
    for ai in range(8):
        rad = math.radians(ai * 45.0)
        cx, cz = 0.39 * math.cos(rad), -0.39 * math.sin(rad)
        crystals.add_uv_sphere(0.024, "led_warm_soft", center=(cx, 0.525, cz), segments=8, rings_count=5, scale=(0.8, 1.45, 0.8))
        # Droplet crystal under each candle bobeche
        crystals.add_cylinder(0.016, 0.003, 0.065, "retroreflective_white", segments=6,
                              base_center=(0.0, 0.0, 0.0),
                              xform=mat4_trs(pos=(cx, 0.405, cz), rot_deg=(180.0, 0.0, 0.0)))
    for tier_r, tier_y, tier_n, tier_h in ((0.28, 0.35, 12, 0.11), (0.17, 0.19, 8, 0.10)):
        for pi in range(tier_n):
            prad = (2.0 * math.pi * pi) / tier_n
            px, pz = tier_r * math.cos(prad), -tier_r * math.sin(prad)
            crystals.add_cylinder(0.015, 0.004, tier_h, "retroreflective_white", segments=6,
                                  base_center=(0.0, 0.0, 0.0),
                                  xform=mat4_trs(pos=(px, tier_y, pz), rot_deg=(180.0, 0.0, 0.0)))
    scene.add_node("CrystalTiers", mesh=crystals, parent=c_idx)

    return scene.save(out_path)


def gen_prop_bedside_lamp(out_path: Path) -> int:
    """
    props/bedside_lamp.glb
    Warm walnut bedroom nightstand (0.52m W x 0.56m H x 0.44m D) with brass ferrules, drawer & book cubby,
    topped by a glazed ceramic & pleated-linen shaded bedside lamp (~0.98m total height, Y=0.0, front -Z):
    Nodes: NightstandBody, BedsideLamp.
    """
    scene = GLTFSceneBuilder("BedsideLampProp")

    stand = MeshBuilder("NightstandBodyMesh")
    for lx in (-0.21, +0.21):
        for lz in (-0.17, +0.17):
            stand.add_cylinder(0.018, 0.022, 0.04, "gold_shiny", segments=8, base_center=(lx, 0.0, lz))
            stand.add_cylinder(0.022, 0.028, 0.12, "wood_walnut", segments=8, base_center=(lx, 0.04, lz))
    # Carcass box (y=0.16..0.53) with open lower book cubby & upper recessed drawer (-Z front)
    stand.add_box((0.50, 0.026, 0.42), "wood_walnut", center=(0.0, 0.173, 0.0))
    stand.add_box((0.026, 0.37, 0.42), "wood_walnut", center=(-0.237, 0.345, 0.0))
    stand.add_box((0.026, 0.37, 0.42), "wood_walnut", center=(+0.237, 0.345, 0.0))
    stand.add_box((0.50, 0.37, 0.024), "wood_walnut", center=(0.0, 0.345, +0.198))
    stand.add_box((0.45, 0.024, 0.40), "wood_walnut", center=(0.0, 0.355, 0.0))
    # Two stacked bedtime books inside lower cubby
    stand.add_box((0.24, 0.036, 0.18), "cloth_crimson", center=(-0.03, 0.204, -0.02))
    stand.add_box((0.22, 0.032, 0.17), "card_vip_blue", center=(-0.01, 0.238, -0.02))
    # Upper drawer face (-Z) + round brass knob + beveled tabletop (y=0.53..0.56)
    stand.add_box((0.43, 0.135, 0.022), "wood_warm", center=(0.0, 0.445, -0.202))
    stand.add_uv_sphere(0.016, "gold_shiny", center=(0.0, 0.445, -0.222), segments=8, rings_count=5)
    stand.add_tapered_box((0.53, 0.45), (0.51, 0.43), 0.030, "wood_warm", base_center=(0.0, 0.530, 0.0))
    n_idx = scene.add_node("NightstandBody", mesh=stand)

    lamp = MeshBuilder("BedsideLampMesh")
    lamp.add_cylinder(0.088, 0.076, 0.024, "gold_shiny", segments=12, base_center=(0.0, 0.560, 0.0))
    lamp.add_uv_sphere(0.082, "ceramic_glaze", center=(0.0, 0.655, 0.0), segments=12, rings_count=6, scale=(1.0, 1.22, 1.0))
    lamp.add_cylinder(0.016, 0.014, 0.12, "gold_shiny", segments=8, base_center=(0.0, 0.73, 0.0))
    # Pleated cream linen empire shade (y=0.77..0.96) + brass trim rings + warm glowing bulb
    lamp.add_cylinder(0.165, 0.105, 0.19, "cloth_civ_cream", segments=14, base_center=(0.0, 0.77, 0.0))
    lamp.add_torus(0.165, 0.006, "gold_shiny", center=(0.0, 0.77, 0.0), major_segs=14, minor_segs=5)
    lamp.add_torus(0.105, 0.006, "gold_shiny", center=(0.0, 0.96, 0.0), major_segs=14, minor_segs=5)
    lamp.add_uv_sphere(0.045, "led_warm_soft", center=(0.0, 0.835, 0.0), segments=10, rings_count=5)
    scene.add_node("BedsideLamp", mesh=lamp, parent=n_idx)

    return scene.save(out_path)


def gen_prop_tool_chest_red(out_path: Path) -> int:
    """
    props/tool_chest_red.glb
    Rolling red mechanic garage tool cabinet with 4 grounded rubber casters, chrome side push-bar,
    5 aluminum-pull drawers & open upper machinist lid revealing organized wrenches
    (0.96m W x 1.18m H x 0.50m D, grounded Y=0.0, front -Z):
    Nodes: ToolCabinet, DrawerStack.
    """
    scene = GLTFSceneBuilder("ToolChestRed")

    cab = MeshBuilder("ToolCabinetMesh")
    # 4 heavy industrial swivel casters grounded at exact Y=0.000 (r=0.055 at y=0.055)
    for cx in (-0.38, +0.38):
        for cz in (-0.18, +0.18):
            w_xf = mat4_trs(pos=(cx - 0.018, 0.055, cz), rot_deg=(0.0, 0.0, -90.0))
            cab.add_cylinder(0.055, 0.055, 0.036, "rubber_black", segments=12, base_center=(0.0, 0.0, 0.0), xform=w_xf)
            cab.add_cylinder(0.028, 0.028, 0.040, "steel_bright", segments=8, base_center=(0.0, -0.002, 0.0), xform=w_xf)
            cab.add_box((0.065, 0.055, 0.065), "gunmetal", center=(cx, 0.095, cz))
    # Main red powder-coated steel chest carcass (y=0.12..0.86) + dark rubberized worktop mat
    cab.add_box((0.92, 0.74, 0.48), "crowbar_red", center=(0.0, 0.49, +0.01))
    for sx in (-1, +1):
        cab.add_box((0.026, 0.74, 0.026), "chrome_trim", center=(0.455 * sx, 0.49, -0.225))
    cab.add_box((0.90, 0.014, 0.46), "rubber_black", center=(0.0, 0.867, +0.01))
    # Tubular chrome side push-handle on +X
    for hz in (-0.15, +0.15):
        cab.add_box((0.065, 0.024, 0.024), "gunmetal", center=(+0.49, 0.78, hz))
    h_xf = mat4_trs(pos=(+0.52, 0.78, -0.17), rot_deg=(+90.0, 0.0, 0.0))
    cab.add_cylinder(0.015, 0.015, 0.34, "chrome_trim", segments=8, base_center=(0.0, 0.0, 0.0), xform=h_xf)
    # Upper machinist top-chest tray (y=0.87..0.98) + open hinged red lid tilted back (+Z)
    cab.add_box((0.86, 0.11, 0.42), "crowbar_red", center=(0.0, 0.925, +0.02))
    cab.add_box((0.80, 0.016, 0.36), "cloth_dark", center=(0.0, 0.975, +0.02))
    for wx, wlen in ((-0.28, 0.26), (-0.16, 0.22), (-0.04, 0.19)):
        cab.add_box((0.026, 0.012, wlen), "chrome_trim", center=(wx, 0.986, +0.02))
    cab.add_box((0.032, 0.024, 0.16), "ziptie_yellow", center=(+0.18, 0.99, +0.04))
    cab.add_box((0.032, 0.024, 0.16), "cloth_crimson", center=(+0.28, 0.99, +0.04))
    lid_xf = mat4_trs(pos=(0.0, 0.98, +0.22), rot_deg=(+76.0, 0.0, 0.0))
    cab.add_tapered_box((0.86, 0.42), (0.84, 0.40), 0.036, "crowbar_red", base_center=(0.0, 0.0, -0.21), xform=lid_xf)
    t_idx = scene.add_node("ToolCabinet", mesh=cab)

    drawers = MeshBuilder("DrawerStackMesh")
    drawer_specs = [
        (0.785, 0.085),
        (0.680, 0.095),
        (0.565, 0.105),
        (0.430, 0.130),
        (0.255, 0.180),
    ]
    for dy, dh in drawer_specs:
        drawers.add_box((0.82, dh, 0.024), "cloth_crimson", center=(0.0, dy, -0.236))
        drawers.add_box((0.78, 0.018, 0.022), "aluminum_sleek", center=(0.0, dy + dh * 0.32, -0.252))
    drawers.add_cylinder(0.012, 0.012, 0.010, "chrome_trim", segments=8,
                         base_center=(0.0, 0.0, 0.0),
                         xform=mat4_trs(pos=(+0.36, 0.82, -0.248), rot_deg=(-90.0, 0.0, 0.0)))
    scene.add_node("DrawerStack", mesh=drawers, parent=t_idx)

    return scene.save(out_path)


def gen_prop_street_sign_post(out_path: Path) -> int:
    """
    props/street_sign_post.glb
    Municipal street-corner iron signpost (~2.46m H) with crossed orthogonal green/white street-name blades,
    diamond yellow/black hazard sign, AND companion reflective safety curb bollard (x=+0.26, 0.78m H),
    both grounded flush at Y=0.0, front -Z:
    Nodes: SignPost, StreetBlades.
    """
    scene = GLTFSceneBuilder("StreetSignPost")

    post = MeshBuilder("SignPostMesh")
    # Fluted cast-iron streetpole grounded at Y=0.000
    post.add_cylinder(0.125, 0.105, 0.055, "cast_iron", segments=8, base_center=(0.0, 0.0, 0.0))
    post.add_cylinder(0.058, 0.046, 0.28, "cast_iron", segments=10, base_center=(0.0, 0.055, 0.0))
    post.add_cylinder(0.032, 0.028, 2.08, "gunmetal", segments=10, base_center=(0.0, 0.335, 0.0))
    post.add_uv_sphere(0.044, "cast_iron", center=(0.0, 2.435, 0.0), segments=10, rings_count=5)
    # Companion reflective safety curb bollard grounded at Y=0.000 (x=+0.26, z=+0.08)
    post.add_cylinder(0.115, 0.105, 0.032, "cast_iron", segments=10, base_center=(+0.26, 0.0, +0.08))
    post.add_cylinder(0.072, 0.070, 0.72, "gunmetal", segments=12, base_center=(+0.26, 0.032, +0.08))
    post.add_uv_sphere(0.070, "gunmetal", center=(+0.26, 0.752, +0.08), segments=12, rings_count=5, scale=(1.0, 0.65, 1.0))
    post.add_cylinder(0.074, 0.074, 0.13, "ziptie_yellow", segments=12, base_center=(+0.26, 0.54, +0.08))
    post.add_cylinder(0.075, 0.075, 0.055, "retroreflective_white", segments=12, base_center=(+0.26, 0.39, +0.08))
    p_idx = scene.add_node("SignPost", mesh=post)

    blades = MeshBuilder("StreetBladesMesh")
    # Lower blade along X (y=2.18, facing -Z/+Z) + Upper orthogonal blade along Z (y=2.31, facing -X/+X)
    blades.add_box((0.76, 0.135, 0.016), "retroreflective_white", center=(+0.12, 2.18, 0.0))
    blades.add_box((0.72, 0.105, 0.020), "cash_green", center=(+0.12, 2.18, 0.0))
    blades.add_box((0.52, 0.026, 0.024), "retroreflective_white", center=(+0.12, 2.18, 0.0))

    blades.add_box((0.016, 0.135, 0.74), "retroreflective_white", center=(0.0, 2.315, -0.12))
    blades.add_box((0.020, 0.105, 0.70), "cash_green", center=(0.0, 2.315, -0.12))
    blades.add_box((0.024, 0.026, 0.50), "retroreflective_white", center=(0.0, 2.315, -0.12))

    # Diamond yellow/black reflective street-corner caution sign at y=1.68 facing -Z
    dia_xf = mat4_trs(pos=(0.0, 1.68, -0.036), rot_deg=(0.0, 0.0, 45.0))
    blades.add_box((0.30, 0.30, 0.012), "ziptie_yellow", center=(0.0, 0.0, 0.0), xform=dia_xf)
    blades.add_box((0.25, 0.25, 0.015), "rubber_black", center=(0.0, 0.0, -0.002), xform=dia_xf)
    blades.add_box((0.21, 0.21, 0.018), "ziptie_yellow", center=(0.0, 0.0, -0.004), xform=dia_xf)
    scene.add_node("StreetBlades", mesh=blades, parent=p_idx)

    return scene.save(out_path)


# =============================================================================
# 6K. Season 6 Wave T1 — Thief Simulator 2 x Crime Simulator (10 New Models)
# =============================================================================

def gen_tool_recon_drone(out_path: Path) -> int:
    """
    tools/recon_drone.glb
    Compact tactical "Neon Bot" quadcopter recon drone (~0.34m W x 0.11m H x 0.34m L,
    landing skids touching Y=0.0, front -Z):
    Nodes: DroneBody, CameraGimbal, RotorFL, RotorFR, RotorRL, RotorRR.
    """
    scene = GLTFSceneBuilder("ReconDrone")

    body = MeshBuilder("DroneBodyMesh")
    # Twin rubberized landing skids grounded at exact Y=0.000
    for sx in (-1, +1):
        body.add_box((0.016, 0.010, 0.19), "rubber_black", center=(0.072 * sx, 0.005, 0.0))
        for sz in (-0.06, +0.06):
            body.add_box((0.012, 0.036, 0.014), "gunmetal", center=(0.070 * sx, 0.024, sz))
    # Faceted stealth carbon-gunmetal central fuselage + battery pack + cyan neon telemetry strips
    body.add_tapered_box((0.11, 0.19), (0.095, 0.16), 0.032, "cast_iron", base_center=(0.0, 0.036, 0.0))
    body.add_tapered_box((0.095, 0.16), (0.072, 0.12), 0.022, "gunmetal", base_center=(0.0, 0.068, -0.005))
    body.add_box((0.056, 0.020, 0.088), "kevlar_olive", center=(0.0, 0.088, +0.018))  # Swappable LiPo battery
    body.add_box((0.044, 0.006, 0.014), "phosphor_green_soft", center=(0.0, 0.099, +0.036))  # Battery LED bar
    body.add_box((0.076, 0.008, 0.008), "emissive_cyan", center=(0.0, 0.062, -0.084))  # Front neon visor bar
    body.add_box((0.052, 0.008, 0.008), "emissive_red", center=(0.0, 0.058, +0.086))  # Rear tail marker
    # 4 X-frame carbon folding rotor arms + brushless motor pods + ducted prop guards
    rotor_coords = [
        ("RotorFL", (-0.115, 0.074, -0.115), +45.0),
        ("RotorFR", (+0.115, 0.074, -0.115), -45.0),
        ("RotorRL", (-0.115, 0.074, +0.115), -45.0),
        ("RotorRR", (+0.115, 0.074, +0.115), +45.0),
    ]
    for _, (rx, ry, rz), yaw_deg in rotor_coords:
        arm_xf = mat4_trs(pos=(rx * 0.55, 0.058, rz * 0.55), rot_deg=(0.0, yaw_deg, 0.0))
        body.add_box((0.018, 0.012, 0.145), "gunmetal", center=(0.0, 0.0, 0.0), xform=arm_xf)
        body.add_cylinder(0.018, 0.016, 0.022, "cast_iron", segments=10, base_center=(rx, 0.052, rz))
        body.add_torus(0.062, 0.0045, "rubber_black", center=(rx, 0.070, rz), major_segs=12, minor_segs=5)
    d_idx = scene.add_node("DroneBody", mesh=body)

    # Under-nose stabilized micro optical gimbal facing -Z + Sonic Chirp piezo horn
    gimbal = MeshBuilder("CameraGimbalMesh")
    gimbal.add_box((0.036, 0.022, 0.024), "gunmetal", center=(0.0, -0.006, 0.0))
    gimbal.add_uv_sphere(0.018, "cast_iron", center=(0.0, -0.016, -0.006), segments=10, rings_count=5)
    lens_xf = mat4_trs(pos=(0.0, -0.016, -0.020), rot_deg=(-90.0, 0.0, 0.0))
    gimbal.add_cylinder(0.011, 0.010, 0.008, "chrome_trim", segments=10, base_center=(0.0, 0.0, 0.0), xform=lens_xf)
    gimbal.add_cylinder(0.008, 0.008, 0.009, "emissive_cyan", segments=10, base_center=(0.0, 0.001, 0.0), xform=lens_xf)
    scene.add_node("CameraGimbal", mesh=gimbal, parent=d_idx, translation=(0.0, 0.042, -0.074))

    # 4 individually animatable twin-blade rotors
    for rname, rpos, _ in rotor_coords:
        rot = MeshBuilder(f"{rname}Mesh")
        rot.add_cylinder(0.008, 0.006, 0.010, "chrome_trim", segments=8, base_center=(0.0, 0.0, 0.0))
        rot.add_box((0.108, 0.003, 0.014), "appliance_white", center=(0.0, 0.005, 0.0))
        rot.add_box((0.014, 0.003, 0.108), "phosphor_cyan_soft", center=(0.0, 0.006, 0.0))
        scene.add_node(rname, mesh=rot, parent=d_idx, translation=rpos)

    return scene.save(out_path)


def gen_tool_signal_cloner(out_path: Path) -> int:
    """
    tools/signal_cloner.glb
    Handheld rolling-code RF Key-Fob Signal Relay Cloner (~0.14m W x 0.07m H x 0.28m L,
    grounded Y=0.0, directional Yagi antenna forward -Z):
    Nodes: ClonerBody, SignalScreen, YagiAntenna.
    """
    scene = GLTFSceneBuilder("SignalCloner")

    body = MeshBuilder("ClonerBodyMesh")
    # Ruggedized pistol-grip / palm RF scanner chassis resting at Y=0.000
    body.add_tapered_box((0.092, 0.155), (0.086, 0.148), 0.036, "gunmetal", base_center=(0.0, 0.0, +0.02))
    body.add_box((0.098, 0.026, 0.115), "rubber_black", center=(0.0, 0.018, +0.035))  # Side rubber grip bumpers
    body.add_box((0.032, 0.008, 0.022), "cloth_crimson", center=(-0.022, 0.038, +0.065))  # CLONE trigger button
    body.add_box((0.024, 0.008, 0.022), "ziptie_yellow", center=(+0.020, 0.038, +0.065))  # FREQ scan button
    # SMA brass RF coaxial bulkhead connectors on front nose (-Z)
    sma_xf = mat4_trs(pos=(0.0, 0.020, -0.058), rot_deg=(-90.0, 0.0, 0.0))
    body.add_cylinder(0.010, 0.010, 0.018, "gold_shiny", segments=8, base_center=(0.0, 0.0, 0.0), xform=sma_xf)
    c_idx = scene.add_node("ClonerBody", mesh=body)

    scr = MeshBuilder("SignalScreenMesh")
    scr.add_box((0.072, 0.006, 0.064), "glass_dark", center=(0.0, 0.038, +0.004))
    scr.add_box((0.064, 0.007, 0.054), "phosphor_cyan_soft", center=(0.0, 0.039, +0.004))
    for wx, wh in ((-0.020, 0.016), (-0.007, 0.034), (+0.006, 0.026), (+0.019, 0.040)):
        scr.add_box((0.006, 0.008, wh), "emissive_green", center=(wx, 0.040, +0.004))
    scene.add_node("SignalScreen", mesh=scr, parent=c_idx)

    ant = MeshBuilder("YagiAntennaMesh")
    # Forward-pointing (-Z) planar PCB directional Yagi-Uda dipole array for window RF capture
    ant.add_box((0.026, 0.006, 0.135), "card_vip_blue", center=(0.0, 0.020, -0.135))
    for az, aw in ((-0.088, 0.136), (-0.122, 0.114), (-0.156, 0.094), (-0.188, 0.076)):
        ant.add_box((aw, 0.007, 0.010), "copper_metallic", center=(0.0, 0.021, az))
    ant.add_uv_sphere(0.008, "emissive_cyan", center=(0.0, 0.022, -0.200), segments=8, rings_count=4)
    scene.add_node("YagiAntenna", mesh=ant, parent=c_idx)

    return scene.save(out_path)


def gen_tool_micro_camera(out_path: Path) -> int:
    """
    tools/micro_camera.glb
    Plantable magnetic spy Micro-Camera for mailboxes/porch posts (~0.085m W x 0.072m H x 0.095m L,
    grounded Y=0.0, wide-angle pinhole lens facing -Z):
    Nodes: CamHousing, MagneticMount, PinholeLens.
    """
    scene = GLTFSceneBuilder("MicroCamera")

    mount = MeshBuilder("MagneticMountMesh")
    # Neodymium dual-magnet base disc grounded at Y=0.000 + articulated mini ball-joint neck
    mount.add_cylinder(0.036, 0.034, 0.010, "cast_iron", segments=12, base_center=(0.0, 0.0, +0.006))
    mount.add_torus(0.034, 0.003, "chrome_trim", center=(0.0, 0.005, +0.006), major_segs=12, minor_segs=5)
    mount.add_cylinder(0.010, 0.009, 0.016, "gunmetal", segments=8, base_center=(0.0, 0.010, +0.006))
    mount.add_uv_sphere(0.011, "steel_bright", center=(0.0, 0.027, +0.006), segments=8, rings_count=4)
    m_idx = scene.add_node("MagneticMount", mesh=mount)

    cam = MeshBuilder("CamHousingMesh")
    # Matte-black stealth cube housing + stubby 2.4GHz whip antenna + status micro-LED
    cam.add_tapered_box((0.056, 0.062), (0.050, 0.056), 0.040, "rubber_black", base_center=(0.0, 0.030, 0.0))
    cam.add_box((0.046, 0.006, 0.038), "gunmetal", center=(0.0, 0.071, +0.002))
    cam.add_cylinder(0.0035, 0.0025, 0.034, "rubber_black", segments=6, base_center=(+0.018, 0.070, +0.018))
    cam.add_uv_sphere(0.0045, "emissive_green", center=(-0.016, 0.058, -0.031), segments=6, rings_count=4)
    c_idx = scene.add_node("CamHousing", mesh=cam, parent=m_idx)

    lens = MeshBuilder("PinholeLensMesh")
    l_xf = mat4_trs(pos=(0.0, 0.049, -0.030), rot_deg=(-90.0, 0.0, 0.0))
    lens.add_cylinder(0.017, 0.015, 0.012, "gunmetal", segments=12, base_center=(0.0, 0.0, 0.0), xform=l_xf)
    lens.add_cylinder(0.013, 0.013, 0.014, "glass_dark", segments=12, base_center=(0.0, 0.001, 0.0), xform=l_xf)
    lens.add_uv_sphere(0.006, "phosphor_cyan_soft", center=(0.0, 0.049, -0.043), segments=8, rings_count=4)
    scene.add_node("PinholeLens", mesh=lens, parent=c_idx)

    return scene.save(out_path)


def gen_loot_car_v8_engine(out_path: Path) -> int:
    """
    loot/car_v8_engine.glb
    Stripped Luxury GT Twin-Cam V8 Engine Block (Heavy 2-Hand Loot, ~0.56m W x 0.48m H x 0.58m L,
    oil-pan skid grounded at Y=0.0, pulley belt front -Z):
    Nodes: EngineBlock, IntakeBlower, ExhaustHeaders.
    """
    scene = GLTFSceneBuilder("CarV8Engine")

    blk = MeshBuilder("EngineBlockMesh")
    # Deep cast-iron oil sump pan grounded at Y=0.000 + lower crankcase + front serpentine pulleys (-Z)
    blk.add_tapered_box((0.28, 0.46), (0.34, 0.50), 0.11, "cast_iron", base_center=(0.0, 0.0, 0.0))
    blk.add_box((0.32, 0.14, 0.48), "gunmetal", center=(0.0, 0.18, 0.0))
    # Left & Right 45-degree V8 cylinder banks + crimson anodized valve covers!
    for sx in (-1, +1):
        bank_xf = mat4_trs(pos=(0.11 * sx, 0.24, 0.0), rot_deg=(0.0, 0.0, -36.0 * sx))
        blk.add_box((0.15, 0.16, 0.46), "aluminum_sleek", center=(0.0, 0.04, 0.0), xform=bank_xf)
        blk.add_tapered_box((0.14, 0.44), (0.12, 0.42), 0.055, "car_crimson_metallic", base_center=(0.0, 0.12, 0.0), xform=bank_xf)
        blk.add_cylinder(0.020, 0.020, 0.022, "chrome_trim", segments=8, base_center=(0.0, 0.175, -0.14), xform=bank_xf)
    # Front (-Z) crankshaft harmonic damper, alternator & belt pulleys + Rear (+Z) flywheel bellhousing
    p_xf = mat4_trs(pos=(0.0, 0.15, -0.25), rot_deg=(-90.0, 0.0, 0.0))
    blk.add_cylinder(0.078, 0.078, 0.032, "cast_iron", segments=12, base_center=(0.0, 0.0, 0.0), xform=p_xf)
    blk.add_cylinder(0.042, 0.042, 0.038, "chrome_trim", segments=10, base_center=(0.0, 0.002, 0.0), xform=p_xf)
    for px, py in ((-0.11, 0.27), (+0.11, 0.27)):
        ap_xf = mat4_trs(pos=(px, py, -0.248), rot_deg=(-90.0, 0.0, 0.0))
        blk.add_cylinder(0.046, 0.046, 0.028, "aluminum_sleek", segments=10, base_center=(0.0, 0.0, 0.0), xform=ap_xf)
    blk.add_box((0.24, 0.024, 0.022), "rubber_black", center=(0.0, 0.27, -0.26))
    bell_xf = mat4_trs(pos=(0.0, 0.17, +0.24), rot_deg=(+90.0, 0.0, 0.0))
    blk.add_cylinder(0.145, 0.125, 0.055, "gunmetal", segments=12, base_center=(0.0, 0.0, 0.0), xform=bell_xf)
    e_idx = scene.add_node("EngineBlock", mesh=blk)

    # Top supercharger / twin-plenum intake manifold + triple butterfly throttle scoop (-Z)
    blower = MeshBuilder("IntakeBlowerMesh")
    blower.add_tapered_box((0.22, 0.42), (0.19, 0.38), 0.075, "aluminum_sleek", base_center=(0.0, 0.32, -0.01))
    for rx in (-0.065, -0.022, +0.022, +0.065):
        blower.add_box((0.014, 0.018, 0.36), "chrome_trim", center=(rx, 0.402, -0.01))
    blower.add_tapered_box((0.18, 0.16), (0.20, 0.14), 0.058, "chrome_trim", base_center=(0.0, 0.40, -0.10))
    for bx in (-0.052, 0.0, +0.052):
        th_xf = mat4_trs(pos=(bx, 0.43, -0.172), rot_deg=(-90.0, 0.0, 0.0))
        blower.add_cylinder(0.022, 0.020, 0.016, "crowbar_red", segments=10, base_center=(0.0, 0.0, 0.0), xform=th_xf)
    scene.add_node("IntakeBlower", mesh=blower, parent=e_idx)

    # 8 copper-bronze tubular exhaust header runners (4 per side) sweeping into dual collector pipes
    hdr = MeshBuilder("ExhaustHeadersMesh")
    for sx in (-1, +1):
        for hz in (-0.15, -0.05, +0.05, +0.15):
            r_xf = mat4_trs(pos=(0.235 * sx, 0.24, hz), rot_deg=(0.0, 0.0, -65.0 * sx))
            hdr.add_cylinder(0.019, 0.018, 0.095, "copper_metallic", segments=8, base_center=(0.0, 0.0, 0.0), xform=r_xf)
        c_xf = mat4_trs(pos=(0.265 * sx, 0.19, -0.18), rot_deg=(+90.0, 0.0, 0.0))
        hdr.add_cylinder(0.028, 0.028, 0.38, "copper_metallic", segments=10, base_center=(0.0, 0.0, 0.0), xform=c_xf)
    scene.add_node("ExhaustHeaders", mesh=hdr, parent=e_idx)

    return scene.save(out_path)


def gen_loot_car_turbo_kit(out_path: Path) -> int:
    """
    loot/car_turbo_kit.glb
    Stripped Twin-Scroll Turbocharger & Anodized Wastegate Kit (~0.30m W x 0.22m H x 0.26m L,
    mounting flange grounded at Y=0.0, intake turbine mouth facing -Z):
    Nodes: TurbineSnail, CompressorWheel, IntercoolerPipe.
    """
    scene = GLTFSceneBuilder("CarTurboKit")

    snail = MeshBuilder("TurbineSnailMesh")
    # T4 steel manifold mounting flange grounded at Y=0.000
    snail.add_box((0.14, 0.018, 0.11), "cast_iron", center=(-0.03, 0.009, +0.04))
    snail.add_box((0.10, 0.045, 0.075), "cast_iron", center=(-0.03, 0.040, +0.04))
    # Cold-side polished aluminum compressor snail (-Z) + Hot-side bronze-iron exhaust volute (+Z)
    cold_xf = mat4_trs(pos=(-0.03, 0.115, -0.025), rot_deg=(+90.0, 0.0, 0.0))
    snail.add_torus(0.068, 0.032, "aluminum_sleek", center=(0.0, 0.0, 0.0), major_segs=14, minor_segs=8, xform=cold_xf)
    snail.add_cylinder(0.056, 0.050, 0.048, "chrome_trim", segments=12, base_center=(0.0, -0.042, 0.0), xform=cold_xf)
    hot_xf = mat4_trs(pos=(-0.03, 0.115, +0.055), rot_deg=(+90.0, 0.0, 0.0))
    snail.add_torus(0.062, 0.028, "copper_metallic", center=(0.0, 0.0, 0.0), major_segs=14, minor_segs=7, xform=hot_xf)
    snail.add_cylinder(0.038, 0.038, 0.060, "gunmetal", segments=10, base_center=(0.0, -0.030, 0.0), xform=hot_xf)
    t_idx = scene.add_node("TurbineSnail", mesh=snail)

    # Visible anodized crimson/gold impeller blades inside the front (-Z) intake bellmouth!
    wheel = MeshBuilder("CompressorWheelMesh")
    w_xf = mat4_trs(pos=(-0.03, 0.115, -0.064), rot_deg=(-90.0, 0.0, 0.0))
    wheel.add_cylinder(0.044, 0.044, 0.008, "rubber_black", segments=12, base_center=(0.0, 0.0, 0.0), xform=w_xf)
    wheel.add_cylinder(0.014, 0.008, 0.022, "gold_shiny", segments=8, base_center=(0.0, 0.004, 0.0), xform=w_xf)
    for bi in range(8):
        b_xf = mat4_mul(w_xf, mat4_rot_y(math.radians(bi * 45.0)))
        wheel.add_box((0.005, 0.014, 0.038), "chrome_trim", center=(0.0, 0.008, -0.019), xform=b_xf)
    scene.add_node("CompressorWheel", mesh=wheel, parent=t_idx)

    # Side boost charge pipe, blue silicone coupler & crimson billet blow-off wastegate actuator
    pipe = MeshBuilder("IntercoolerPipeMesh")
    pipe.add_cylinder(0.028, 0.028, 0.115, "chrome_trim", segments=10, base_center=(+0.052, 0.095, -0.025))
    pipe.add_cylinder(0.031, 0.031, 0.038, "card_vip_blue", segments=10, base_center=(+0.052, 0.175, -0.025))
    pipe.add_cylinder(0.030, 0.026, 0.054, "car_crimson_metallic", segments=10, base_center=(+0.105, 0.065, +0.035))
    pipe.add_cylinder(0.006, 0.006, 0.065, "steel_bright", segments=6, base_center=(+0.105, 0.119, +0.035))
    scene.add_node("IntercoolerPipe", mesh=pipe, parent=t_idx)

    return scene.save(out_path)


def gen_loot_car_ecu_module(out_path: Path) -> int:
    """
    loot/car_ecu_module.glb
    Encrypted GT Performance Engine Control Unit (ECU, ~0.24m W x 0.068m H x 0.20m L,
    grounded Y=0.0, multi-pin harness plugs facing -Z):
    Nodes: EcuCasing, ConnectorPins, TelemetryLED.
    """
    scene = GLTFSceneBuilder("CarEcuModule")

    case = MeshBuilder("EcuCasingMesh")
    # CNC-milled finned aluminum heatsink housing grounded at Y=0.000 + 4 mounting tabs
    case.add_box((0.236, 0.012, 0.176), "cast_iron", center=(0.0, 0.006, +0.008))
    case.add_tapered_box((0.212, 0.168), (0.204, 0.160), 0.044, "aluminum_sleek", base_center=(0.0, 0.012, +0.008))
    for fx in (-0.080, -0.054, -0.028, -0.002, +0.024, +0.050, +0.076):
        case.add_box((0.010, 0.010, 0.146), "gunmetal", center=(fx, 0.060, +0.010))
    # Carbon-crimson performance badge plate on top
    case.add_box((0.092, 0.006, 0.048), "car_crimson_metallic", center=(0.0, 0.065, +0.010))
    case.add_box((0.072, 0.007, 0.016), "gold_shiny", center=(0.0, 0.066, +0.010))
    e_idx = scene.add_node("EcuCasing", mesh=case)

    pins = MeshBuilder("ConnectorPinsMesh")
    # Twin multi-pin automotive waterproof harness sockets facing -Z with gold pins
    for sx, pcol in ((-0.052, "rubber_black"), (+0.052, "card_vip_blue")):
        pins.add_box((0.078, 0.034, 0.028), pcol, center=(sx, 0.030, -0.086))
        for px in (-0.022, -0.008, +0.008, +0.022):
            for py in (0.024, 0.036):
                pins.add_box((0.004, 0.004, 0.016), "gold_shiny", center=(sx + px, py, -0.098))
    scene.add_node("ConnectorPins", mesh=pins, parent=e_idx)

    led = MeshBuilder("TelemetryLEDMesh")
    led.add_box((0.046, 0.008, 0.018), "glass_dark", center=(+0.064, 0.059, -0.052))
    led.add_uv_sphere(0.006, "emissive_cyan", center=(+0.054, 0.062, -0.052), segments=8, rings_count=4)
    led.add_uv_sphere(0.006, "emissive_amber", center=(+0.074, 0.062, -0.052), segments=8, rings_count=4)
    scene.add_node("TelemetryLED", mesh=led, parent=e_idx)

    return scene.save(out_path)


def gen_loot_spare_key(out_path: Path) -> int:
    """
    loot/spare_key.glb
    Hidden outdoor House/Villa Spare Master Key on split brass ring with crimson hotel/address tag fob
    (~0.14m W x 0.028m H x 0.19m L, grounded Y=0.0, key blade pointing -Z):
    Nodes: KeyRing, BrassKeyBlade, HouseTagFob.
    """
    scene = GLTFSceneBuilder("SpareKey")

    ring = MeshBuilder("KeyRingMesh")
    ring.add_torus(0.024, 0.0045, "chrome_trim", center=(0.0, 0.005, +0.005), major_segs=14, minor_segs=6)
    k_idx = scene.add_node("KeyRing", mesh=ring)

    blade = MeshBuilder("BrassKeyBladeMesh")
    # Ornate brass bow + grooved master-key shaft + precision bitting teeth pointing -Z
    blade.add_cylinder(0.022, 0.022, 0.008, "gold_shiny", segments=12, base_center=(-0.012, 0.004, -0.020))
    blade.add_cylinder(0.009, 0.009, 0.010, "rubber_black", segments=10, base_center=(-0.012, 0.003, -0.020))
    blade.add_box((0.010, 0.007, 0.072), "gold_shiny", center=(-0.012, 0.0075, -0.072))
    for tz, tw in ((-0.062, 0.011), (-0.076, 0.016), (-0.090, 0.009), (-0.102, 0.015)):
        blade.add_box((tw, 0.006, 0.008), "gold_shiny", center=(-0.012 + tw * 0.5, 0.0075, tz))
    scene.add_node("BrassKeyBlade", mesh=blade, parent=k_idx)

    fob = MeshBuilder("HouseTagFobMesh")
    f_xf = mat4_trs(pos=(+0.020, 0.0, +0.048), rot_deg=(0.0, +18.0, 0.0))
    fob.add_tapered_box((0.044, 0.078), (0.040, 0.074), 0.012, "car_crimson_metallic", base_center=(0.0, 0.0, 0.0), xform=f_xf)
    fob.add_box((0.030, 0.004, 0.048), "paper_white", center=(0.0, 0.013, +0.004), xform=f_xf)
    fob.add_box((0.022, 0.005, 0.008), "cloth_dark", center=(0.0, 0.014, -0.006), xform=f_xf)
    fob.add_box((0.018, 0.005, 0.006), "emissive_amber", center=(0.0, 0.014, +0.012), xform=f_xf)
    scene.add_node("HouseTagFob", mesh=fob, parent=k_idx)

    return scene.save(out_path)


def gen_prop_street_atm(out_path: Path) -> int:
    """
    props/street_atm.glb
    Roadside 24/7 Bank ATM Kiosk (0.84m W x 1.72m H x 0.62m D, grounded flush at Y=0.0,
    illuminated screen, PIN pad, card skimmer slot & cash cassette shutter facing -Z):
    Nodes: AtmCabinet, AtmScreen, CardReaderSlot, CashDispenser.
    """
    scene = GLTFSceneBuilder("StreetAtm")

    cab = MeshBuilder("AtmCabinetMesh")
    # Heavy bolted concrete/steel plinth grounded at Y=0.000 + armored lower vault + recessed customer alcove
    cab.add_box((0.84, 0.08, 0.62), "cast_iron", center=(0.0, 0.04, 0.0))
    cab.add_box((0.80, 0.88, 0.58), "safe_steel", center=(0.0, 0.52, +0.01))
    # Lower cash-vault armored seam & dual security keyholes (-Z)
    cab.add_box((0.68, 0.66, 0.024), "gunmetal", center=(0.0, 0.46, -0.285))
    cab.add_box((0.08, 0.08, 0.030), "chrome_trim", center=(+0.22, 0.48, -0.292))
    # Side privacy wings & upper marquee canopy (y=0.96..1.72)
    for sx in (-1, +1):
        cab.add_box((0.08, 0.72, 0.58), "safe_steel", center=(0.36 * sx, 1.32, +0.01))
    cab.add_box((0.64, 0.72, 0.36), "safe_steel", center=(0.0, 1.32, +0.12))
    # Angled PIN keypad shelf (y=0.96) + brushed steel tactile PIN keypad
    cab.add_box((0.64, 0.05, 0.24), "gunmetal", center=(0.0, 0.96, -0.17))
    kp_xf = mat4_trs(pos=(-0.06, 0.992, -0.16), rot_deg=(10.0, 0.0, 0.0))
    cab.add_box((0.24, 0.018, 0.16), "aluminum_sleek", center=(0.0, 0.0, 0.0), xform=kp_xf)
    for kx in (-0.06, -0.02, +0.02):
        for kz in (-0.045, 0.0, +0.045):
            cab.add_box((0.026, 0.008, 0.026), "cast_iron", center=(kx, 0.012, kz), xform=kp_xf)
    cab.add_box((0.036, 0.009, 0.026), "emissive_green", center=(+0.072, 0.012, -0.040), xform=kp_xf)
    cab.add_box((0.036, 0.009, 0.026), "emissive_red", center=(+0.072, 0.012, +0.040), xform=kp_xf)
    # Top glowing "24H ATM" bank header sign facing -Z
    cab.add_tapered_box((0.82, 0.60), (0.78, 0.54), 0.16, "cloth_police_navy", base_center=(0.0, 1.56, 0.0))
    cab.add_box((0.72, 0.10, 0.024), "phosphor_cyan_soft", center=(0.0, 1.63, -0.292))
    cab.add_box((0.18, 0.04, 0.028), "emissive_green", center=(-0.22, 1.63, -0.296))
    a_idx = scene.add_node("AtmCabinet", mesh=cab)

    # Recessed anti-glare banking LCD monitor facing -Z
    scr = MeshBuilder("AtmScreenMesh")
    s_xf = mat4_trs(pos=(-0.05, 1.28, -0.065), rot_deg=(-12.0, 0.0, 0.0))
    scr.add_box((0.44, 0.32, 0.028), "gunmetal", center=(0.0, 0.0, 0.0), xform=s_xf)
    scr.add_box((0.39, 0.27, 0.012), "card_vip_blue", center=(0.0, 0.0, -0.014), xform=s_xf)
    scr.add_box((0.35, 0.045, 0.008), "phosphor_cyan_soft", center=(0.0, +0.08, -0.019), xform=s_xf)
    scr.add_box((0.28, 0.028, 0.008), "phosphor_green_soft", center=(0.0, -0.01, -0.019), xform=s_xf)
    scr.add_box((0.28, 0.028, 0.008), "phosphor_amber_soft", center=(0.0, -0.07, -0.019), xform=s_xf)
    scene.add_node("AtmScreen", mesh=scr, parent=a_idx)

    # Glowing emerald motorized card-reader / skimmer bezel on right fascia
    slot = MeshBuilder("CardReaderSlotMesh")
    slot.add_box((0.13, 0.085, 0.055), "gunmetal", center=(+0.23, 1.24, -0.08))
    slot.add_box((0.10, 0.032, 0.064), "emissive_green", center=(+0.23, 1.24, -0.095))
    slot.add_box((0.082, 0.008, 0.072), "rubber_black", center=(+0.23, 1.24, -0.102))
    scene.add_node("CardReaderSlot", mesh=slot, parent=a_idx)

    # Armored cash cassette dispenser shutter below keypad shelf (-Z)
    disp = MeshBuilder("CashDispenserMesh")
    disp.add_box((0.38, 0.095, 0.042), "cast_iron", center=(-0.05, 0.85, -0.278))
    disp.add_box((0.32, 0.044, 0.048), "chrome_trim", center=(-0.05, 0.85, -0.285))
    disp.add_box((0.28, 0.012, 0.052), "ziptie_yellow", center=(-0.05, 0.882, -0.288))
    scene.add_node("CashDispenser", mesh=disp, parent=a_idx)

    return scene.save(out_path)


def gen_prop_hydraulic_car_lift(out_path: Path) -> int:
    """
    props/hydraulic_car_lift.glb
    Heavy-Duty 2-Post / Twin-Runway Chop-Shop Hydraulic Car Lift (3.20m W x 2.38m H x 4.56m L,
    grounded flush at Y=0.0, drive-on entry/exit along Z, front -Z):
    LiftPlatform child node rests at Y=0.0 so GDScript can smoothly elevate LiftPlatform.position.y -> 1.30m!
    Nodes: LiftBaseFrame, ColumnLeft, ColumnRight, LiftPlatform.
    """
    scene = GLTFSceneBuilder("HydraulicCarLift")

    base = MeshBuilder("LiftBaseFrameMesh")
    # Low-profile floor cross-channel & bolted H-base plates grounded at exact Y=0.000
    base.add_box((2.96, 0.028, 0.36), "cast_iron", center=(0.0, 0.014, 0.0))
    base.add_box((2.88, 0.010, 0.24), "ziptie_yellow", center=(0.0, 0.030, 0.0))
    for sx in (-1, +1):
        base.add_box((0.46, 0.036, 0.92), "cast_iron", center=(1.42 * sx, 0.018, 0.0))
    # Overhead hydraulic equalizer gantry beam at y=2.32..2.38m (clear above lifted GT coupe!)
    base.add_box((3.04, 0.085, 0.20), "gunmetal", center=(0.0, 2.34, 0.0))
    b_idx = scene.add_node("LiftBaseFrame", mesh=base)

    for sx, cname in ((-1, "ColumnLeft"), (+1, "ColumnRight")):
        col = MeshBuilder(f"{cname}Mesh")
        cx = 1.42 * sx
        # Industrial crimson/gunmetal vertical hydraulic mast + chrome ram piston rod
        col.add_box((0.24, 2.30, 0.28), "crowbar_red", center=(cx, 1.18, 0.0))
        col.add_box((0.12, 2.20, 0.16), "cast_iron", center=(cx - 0.08 * sx, 1.18, 0.0))
        col.add_cylinder(0.038, 0.038, 2.12, "chrome_trim", segments=10, base_center=(cx - 0.06 * sx, 0.08, 0.0))
        if sx > 0:
            # Hydraulic power-pack motor, oil reservoir & green/red UP/DOWN control box on Right column!
            col.add_box((0.20, 0.42, 0.24), "gunmetal", center=(cx + 0.20, 1.24, -0.18))
            col.add_cylinder(0.075, 0.075, 0.44, "safe_steel", segments=10, base_center=(cx + 0.20, 0.56, +0.16))
            col.add_uv_sphere(0.022, "emissive_green", center=(cx + 0.305, 1.32, -0.22), segments=8, rings_count=4)
            col.add_uv_sphere(0.022, "emissive_red", center=(cx + 0.305, 1.22, -0.22), segments=8, rings_count=4)
        scene.add_node(cname, mesh=col, parent=b_idx)

    # Elevatable LiftPlatform (local origin (0,0,0) -> lowest point at Y=0.020, elevates cleanly with position.y!)
    plat = MeshBuilder("LiftPlatformMesh")
    for sx in (-1, +1):
        # Sliding mast carriage + twin diamond-plate wheel runways (centered at x = +/-0.86 matching GT coupe 1.80m track!)
        plat.add_box((0.22, 0.28, 0.36), "gunmetal", center=(1.26 * sx, 0.18, 0.0))
        plat.add_box((0.42, 0.055, 3.84), "galvanized_rib", center=(0.86 * sx, 0.065, 0.0))
        plat.add_box((0.045, 0.085, 3.84), "ziptie_yellow", center=(1.07 * sx, 0.085, 0.0))
        # Tapered front (-Z) & rear (+Z) drive-on approach ramps + yellow rubber jacking pads
        for sz in (-1, +1):
            r_xf = mat4_trs(pos=(0.86 * sx, 0.048, 2.12 * sz), rot_deg=(-8.0 * sz, 0.0, 0.0))
            plat.add_box((0.42, 0.032, 0.44), "ziptie_yellow", center=(0.0, 0.0, 0.0), xform=r_xf)
            plat.add_box((0.48, 0.045, 0.16), "gunmetal", center=(1.08 * sx, 0.065, 0.88 * sz))
            plat.add_cylinder(0.075, 0.075, 0.032, "rubber_black", segments=10, base_center=(0.86 * sx, 0.092, 0.88 * sz))
    plat.add_box((2.36, 0.050, 0.26), "gunmetal", center=(0.0, 0.058, 0.0))  # Cross-tie carriage bridge
    scene.add_node("LiftPlatform", mesh=plat, parent=b_idx)

    return scene.save(out_path)


def gen_prop_hideout_stash_locker(out_path: Path) -> int:
    """
    props/hideout_stash_locker.glb
    Wipe-Safe 8-Slot Armored Hideout BlackBay Stash Vault Locker (1.36m W x 1.96m H x 0.58m D,
    grounded flush at Y=0.0, emerald BlackBay terminal & 8 numbered padded cubbies facing -Z):
    Nodes: LockerCabinet, SecurityGrilleDoor, StashShelves.
    """
    scene = GLTFSceneBuilder("HideoutStashLocker")

    cab = MeshBuilder("LockerCabinetMesh")
    # Heavy bolted vault plinth grounded at Y=0.000 + thick safe-steel outer shell (open -Z front)
    cab.add_box((1.36, 0.08, 0.58), "cast_iron", center=(0.0, 0.04, 0.0))
    cab.add_box((1.34, 1.80, 0.045), "safe_steel", center=(0.0, 0.98, +0.265))  # Back wall
    for sx in (-1, +1):
        cab.add_box((0.055, 1.80, 0.54), "safe_steel", center=(0.642 * sx, 0.98, +0.01))
    cab.add_box((1.36, 0.10, 0.60), "gunmetal", center=(0.0, 1.91, 0.0))  # Armored top header
    # Emerald "BLACKBAY STASH VAULT" LED header strip & digital keypad bezel on top/right frame (-Z)
    cab.add_box((0.92, 0.044, 0.024), "phosphor_green_soft", center=(-0.12, 1.91, -0.296))
    cab.add_box((0.18, 0.24, 0.032), "cast_iron", center=(+0.54, 1.16, -0.276))
    cab.add_box((0.12, 0.06, 0.038), "emissive_green", center=(+0.54, 1.22, -0.282))
    l_idx = scene.add_node("LockerCabinet", mesh=cab)

    # 8 Distinct Padded Wipe-Safe Cubbies (4 horizontal shelves x 2 vertical columns = 8 slots!)
    shelves = MeshBuilder("StashShelvesMesh")
    shelves.add_box((0.032, 1.74, 0.50), "gunmetal", center=(-0.04, 0.95, +0.02))  # Center divider
    for sy in (0.10, 0.52, 0.94, 1.36, 1.78):
        shelves.add_box((1.22, 0.034, 0.52), "gunmetal", center=(0.0, sy, +0.01))
        if sy < 1.70:
            for cx in (-0.33, +0.25):
                shelves.add_box((0.52, 0.016, 0.44), "kevlar_olive", center=(cx, sy + 0.025, +0.02))
                shelves.add_box((0.12, 0.026, 0.018), "ziptie_yellow", center=(cx, sy + 0.022, -0.248))
    # Pre-staged emerald BlackBay parcel & gold bullion bar inside top cubby for visual storytelling
    shelves.add_box((0.24, 0.12, 0.18), "cash_green", center=(-0.33, 1.44, +0.04))
    shelves.add_box((0.20, 0.022, 0.022), "emissive_green", center=(-0.33, 1.46, -0.052))
    shelves.add_tapered_box((0.18, 0.09), (0.15, 0.07), 0.055, "gold_shiny", base_center=(+0.25, 1.39, +0.04))
    scene.add_node("StashShelves", mesh=shelves, parent=l_idx)

    # Left swung-open armored mesh grille door (-110 deg) so all 8 stash slots are clearly visible & accessible!
    door = MeshBuilder("SecurityGrilleDoorMesh")
    door.add_box((0.045, 1.74, 0.036), "gunmetal", center=(+0.022, 0.0, 0.0))
    door.add_box((0.045, 1.74, 0.036), "gunmetal", center=(+0.58, 0.0, 0.0))
    for dy in (-0.84, -0.28, +0.28, +0.84):
        door.add_box((0.58, 0.042, 0.036), "gunmetal", center=(+0.30, dy, 0.0))
    for gx in (+0.14, +0.26, +0.38, +0.48):
        door.add_cylinder(0.008, 0.008, 1.66, "steel_bright", segments=6, base_center=(gx, -0.83, 0.0))
    door.add_box((0.036, 0.18, 0.058), "ziptie_yellow", center=(+0.54, +0.04, -0.025))
    scene.add_node(
        "SecurityGrilleDoor",
        mesh=door,
        parent=l_idx,
        translation=(-0.64, 0.96, -0.265),
        rotation_deg=(0.0, -108.0, 0.0),
    )

    return scene.save(out_path)


# =============================================================================
# 7. Asset Manifest (111 Models), Strict glTF 2.0 Binary Validator (--verify) & CLI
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
    ("props/traffic_cone.glb", gen_prop_traffic_cone, ["ConeBase", "ConeBody"]),
    ("props/cardboard_box.glb", gen_prop_cardboard_box, ["BoxCarton", "TopFlaps"]),
    ("props/glass_bottle.glb", gen_prop_glass_bottle, ["BottleGlass", "BottleCork"]),
    ("props/ceramic_mug.glb", gen_prop_ceramic_mug, ["MugCup", "MugHandle"]),
    ("props/van_command_desk.glb", gen_prop_van_command_desk, ["CommandDeskFrame", "TelemetryMonitors", "SupplyDropTray"]),
    ("props/van_loot_rack.glb", gen_prop_van_loot_rack, ["RackStructure", "PaddedShelves"]),
    ("props/wall_tool_pegboard.glb", gen_prop_wall_tool_pegboard, ["PegboardFrame", "MountedTools"]),
    ("props/heist_corkboard.glb", gen_prop_heist_corkboard, ["BoardFrame", "PinnedIntel"]),
    ("props/bookshelf_tall.glb", gen_prop_bookshelf_tall, ["BookshelfFrame", "BookRows"]),
    ("props/dining_table_set.glb", gen_prop_dining_table_set, ["DiningTable", "DiningChairs"]),
    ("props/server_rack.glb", gen_prop_server_rack, ["RackCabinet", "BladeUnits"]),
    ("props/potted_plant.glb", gen_prop_potted_plant, ["PlanterPot", "FoliageFronds"]),
    ("props/street_hydrant.glb", gen_prop_street_hydrant, ["HydrantBody", "NozzleCaps"]),
    ("props/stealable_car.glb", gen_prop_stealable_sedan, ["SedanBody", "WheelFL", "WheelFR", "WheelRL", "WheelRR"]),
    ("props/war_table_heist.glb", gen_prop_war_table_heist, ["WarTableBase", "CityDioramaMap", "TacticalProps"]),
    ("props/crystal_chandelier.glb", gen_prop_crystal_chandelier, ["ChandelierFrame", "CrystalTiers"]),
    ("props/bedside_lamp.glb", gen_prop_bedside_lamp, ["NightstandBody", "BedsideLamp"]),
    ("props/tool_chest_red.glb", gen_prop_tool_chest_red, ["ToolCabinet", "DrawerStack"]),
    ("props/street_sign_post.glb", gen_prop_street_sign_post, ["SignPost", "StreetBlades"]),
    # Season 6 Wave T1 — Thief Simulator 2 x Crime Simulator (10 New Models -> 111 Total)
    ("tools/recon_drone.glb", gen_tool_recon_drone, ["DroneBody", "CameraGimbal", "RotorFL", "RotorFR", "RotorRL", "RotorRR"]),
    ("tools/signal_cloner.glb", gen_tool_signal_cloner, ["ClonerBody", "SignalScreen", "YagiAntenna"]),
    ("tools/micro_camera.glb", gen_tool_micro_camera, ["MagneticMount", "CamHousing", "PinholeLens"]),
    ("loot/car_v8_engine.glb", gen_loot_car_v8_engine, ["EngineBlock", "IntakeBlower", "ExhaustHeaders"]),
    ("loot/car_turbo_kit.glb", gen_loot_car_turbo_kit, ["TurbineSnail", "CompressorWheel", "IntercoolerPipe"]),
    ("loot/car_ecu_module.glb", gen_loot_car_ecu_module, ["EcuCasing", "ConnectorPins", "TelemetryLED"]),
    ("loot/spare_key.glb", gen_loot_spare_key, ["KeyRing", "BrassKeyBlade", "HouseTagFob"]),
    ("props/street_atm.glb", gen_prop_street_atm, ["AtmCabinet", "AtmScreen", "CardReaderSlot", "CashDispenser"]),
    ("props/hydraulic_car_lift.glb", gen_prop_hydraulic_car_lift, ["LiftBaseFrame", "ColumnLeft", "ColumnRight", "LiftPlatform"]),
    ("props/hideout_stash_locker.glb", gen_prop_hideout_stash_locker, ["LockerCabinet", "StashShelves", "SecurityGrilleDoor"]),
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
    total_prims = 0
    scene_min = [float("inf"), float("inf"), float("inf")]
    scene_max = [float("-inf"), float("-inf"), float("-inf")]
    for mesh in meshes:
        prims = mesh.get("primitives", [])
        if not prims:
            raise ValueError(f"{glb_path.name}: empty mesh '{mesh.get('name')}'")
        prim_mats = [p.get("material") for p in prims]
        if len(set(prim_mats)) != len(prim_mats):
            raise ValueError(f"{glb_path.name}: unmerged duplicate material primitives in mesh '{mesh.get('name')}'")
        total_prims += len(prims)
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
