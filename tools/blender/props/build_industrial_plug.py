#!/usr/bin/env python3
"""Procedural Industrial Plug & Cable Rubber Material Generator (BellaSDK / Godot 4.8).

Builds:
  1. assets/models/industrial_plug/industrial_plug.blend
  2. assets/models/industrial_plug/textures/industrial_plug_{albedo,normal,orm}.png (2K)
  3. assets/models/industrial_plug/industrial_plug_body.tres (normal_scale=0.42)
  4. assets/models/industrial_plug/industrial_plug.glb (PlugBody + PlugLume)
  5. assets/models/industrial_plug/asset_manifest.json
  6. assets/materials/industrial_cable/industrial_cable_{albedo,normal,orm}.png (2K seamless)
  7. assets/materials/industrial_cable/industrial_cable.tres (normal_scale=0.40)

Coordinate Contract (Blender export_yup=True -> Godot (X, Z, -Y)):
  - Dimensions: ~0.14 m (X) x 0.14 m (Z) x 0.24 m (Y)
  - Prong tips at Blender +Y = +0.120 m  (Godot Z = -0.120 m)
  - Bakelite nose shoulder at Y = +0.075 m (Godot Z = -0.075 m)
  - Grip body at Y in [-0.060, +0.035]
  - Steel clamp collar at Y = -0.040 m     (Godot Z = +0.040 m)
  - Cable boot tip at Blender -Y = -0.120 m (Godot Z = +0.120 m, R = 0.021 m)
  - Top alignment key rib at (x=0, z=+0.056..+0.068)
  - 3 Brass prongs (R = 0.0085 m, Y in [+0.075, +0.120]):
      Top-left:     (-0.024, +0.016)
      Top-right:    (+0.024, +0.016)
      Bottom-center:( 0.000, -0.024)

Usage:
    /snap/bin/blender --background --python tools/blender/props/build_industrial_plug.py
"""

from __future__ import annotations

import json
import math
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

import bmesh
import bpy
import numpy as np
from mathutils import Euler, Matrix, Vector

REPO_ROOT = Path(__file__).resolve().parents[3]
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))
sys.path.insert(0, str(REPO_ROOT / "tools" / "blender"))

from common.exporter import clean_scene, export_godot_glb  # noqa: E402
from tools.blender.common.paths import get_process_pbr_path  # noqa: E402

PLUG_DIR = REPO_ROOT / "assets" / "models" / "industrial_plug"
PLUG_TEX_DIR = PLUG_DIR / "textures"
CABLE_DIR = REPO_ROOT / "assets" / "materials" / "industrial_cable"
PROCESS_PBR = get_process_pbr_path()

# Material slot indices on PlugBody
MAT_IDX_RUBBER = 0
MAT_IDX_BAKELITE = 1
MAT_IDX_STEEL = 2
MAT_IDX_BRASS = 3

# Exact prong coordinates in Blender (X, Z)
PRONG_POSITIONS: Tuple[Tuple[float, float], ...] = (
    (-0.024, +0.016),  # Top-left
    (+0.024, +0.016),  # Top-right
    (0.000, -0.024),   # Bottom-center ground
)
PRONG_RADIUS = 0.0085
PRONG_Y_BASE = 0.075
PRONG_Y_TIP = 0.120


# ---------------------------------------------------------------------------
# Shader Node Helpers (3 spatial frequencies + AO + Pointiness edge wear)
# ---------------------------------------------------------------------------

def _new_material(name: str) -> Tuple[bpy.types.Material, bpy.types.NodeTree, bpy.types.Node]:
    existing = bpy.data.materials.get(name)
    if existing is not None:
        bpy.data.materials.remove(existing)
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    tree = mat.node_tree
    tree.nodes.clear()
    out = tree.nodes.new("ShaderNodeOutputMaterial")
    out.location = (900, 0)
    bsdf = tree.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (560, 0)
    tree.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat, tree, bsdf


def _add_noise_tri(
    tree: bpy.types.NodeTree,
    vec_socket: bpy.types.NodeSocket,
    scales: Tuple[float, float, float],
    details: Tuple[float, float, float],
    y_offset: float = 0.0,
) -> Tuple[bpy.types.NodeSocket, bpy.types.NodeSocket, bpy.types.NodeSocket]:
    outputs: List[bpy.types.NodeSocket] = []
    for i, (sc, dt) in enumerate(zip(scales, details)):
        n = tree.nodes.new("ShaderNodeTexNoise")
        n.location = (-520, y_offset + 220 - i * 220)
        n.inputs["Scale"].default_value = sc
        n.inputs["Detail"].default_value = dt
        n.inputs["Roughness"].default_value = 0.58
        tree.links.new(vec_socket, n.inputs["Vector"])
        outputs.append(n.outputs["Fac"])
    return outputs[0], outputs[1], outputs[2]


def build_rubber_grip_material() -> bpy.types.Material:
    """Matte scuffed vulcanized black rubber (roughness 0.72-0.88, metallic 0.0)."""
    mat, tree, bsdf = _new_material("Mat_RubberGrip")
    tc = tree.nodes.new("ShaderNodeTexCoord")
    tc.location = (-900, 0)
    obj_vec = tc.outputs["Object"]

    n_macro, n_med, n_micro = _add_noise_tri(tree, obj_vec, (18.0, 95.0, 420.0), (4.0, 6.0, 8.0))

    # Mix macro + med grime
    mix_f = tree.nodes.new("ShaderNodeMix")
    mix_f.data_type = "FLOAT"
    mix_f.location = (-260, 180)
    mix_f.inputs["Factor"].default_value = 0.45
    tree.links.new(n_macro, mix_f.inputs["A"])
    tree.links.new(n_med, mix_f.inputs["B"])

    ramp_col = tree.nodes.new("ShaderNodeValToRGB")
    ramp_col.location = (-40, 260)
    # Physical weathered charcoal vulcanized rubber (matches approved ref contrast)
    ramp_col.color_ramp.elements[0].position = 0.22
    ramp_col.color_ramp.elements[0].color = (0.026, 0.027, 0.028, 1.0)
    e_mid = ramp_col.color_ramp.elements.new(0.58)
    e_mid.color = (0.048, 0.050, 0.051, 1.0)
    ramp_col.color_ramp.elements[1].position = 0.86
    ramp_col.color_ramp.elements[1].color = (0.088, 0.086, 0.080, 1.0)
    tree.links.new(mix_f.outputs["Result"], ramp_col.inputs["Fac"])

    # Pointiness matte scuff lighten on exposed rubber edges & boot ribs
    geom = tree.nodes.new("ShaderNodeNewGeometry")
    geom.location = (-520, -320)
    pt_ramp = tree.nodes.new("ShaderNodeMapRange")
    pt_ramp.location = (-260, -320)
    pt_ramp.inputs["From Min"].default_value = 0.505
    pt_ramp.inputs["From Max"].default_value = 0.555
    pt_ramp.inputs["To Min"].default_value = 0.0
    pt_ramp.inputs["To Max"].default_value = 0.55
    tree.links.new(geom.outputs["Pointiness"], pt_ramp.inputs["Value"])

    mix_scuff = tree.nodes.new("ShaderNodeMix")
    mix_scuff.data_type = "RGBA"
    mix_scuff.location = (110, 260)
    mix_scuff.inputs["B"].default_value = (0.115, 0.112, 0.104, 1.0)
    tree.links.new(pt_ramp.outputs["Result"], mix_scuff.inputs["Factor"])
    tree.links.new(ramp_col.outputs["Color"], mix_scuff.inputs["A"])

    # AO crevice dust/darkening
    ao = tree.nodes.new("ShaderNodeAmbientOcclusion")
    ao.samples = 8
    ao.inputs["Distance"].default_value = 0.025
    ao.location = (-260, 420)
    mix_ao = tree.nodes.new("ShaderNodeMix")
    mix_ao.data_type = "RGBA"
    mix_ao.blend_type = "MULTIPLY"
    mix_ao.location = (280, 260)
    mix_ao.inputs["Factor"].default_value = 0.50
    tree.links.new(mix_scuff.outputs["Result"], mix_ao.inputs["A"])
    tree.links.new(ao.outputs["AO"], mix_ao.inputs["B"])
    tree.links.new(mix_ao.outputs["Result"], bsdf.inputs["Base Color"])

    # Roughness 0.72-0.88 driven by micro pores + macro scuff
    r_map = tree.nodes.new("ShaderNodeMapRange")
    r_map.location = (200, -40)
    r_map.inputs["From Min"].default_value = 0.25
    r_map.inputs["From Max"].default_value = 0.80
    r_map.inputs["To Min"].default_value = 0.72
    r_map.inputs["To Max"].default_value = 0.88
    tree.links.new(n_micro, r_map.inputs["Value"])
    tree.links.new(r_map.outputs["Result"], bsdf.inputs["Roughness"])

    bsdf.inputs["Metallic"].default_value = 0.0

    # Controlled bump (calibrates cleanly to Godot normal_scale=0.42)
    bump_mix = tree.nodes.new("ShaderNodeMix")
    bump_mix.data_type = "FLOAT"
    bump_mix.location = (-40, -220)
    bump_mix.inputs["Factor"].default_value = 0.65
    tree.links.new(n_med, bump_mix.inputs["A"])
    tree.links.new(n_micro, bump_mix.inputs["B"])

    bump = tree.nodes.new("ShaderNodeBump")
    bump.location = (280, -240)
    bump.inputs["Strength"].default_value = 0.22
    bump.inputs["Distance"].default_value = 0.0015
    tree.links.new(bump_mix.outputs["Result"], bump.inputs["Height"])
    tree.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def build_bakelite_nose_material() -> bpy.types.Material:
    """Weathered slate bakelite (roughness 0.56-0.74, metallic 0.0)."""
    mat, tree, bsdf = _new_material("Mat_BakeliteNose")
    tc = tree.nodes.new("ShaderNodeTexCoord")
    tc.location = (-900, 0)
    n_macro, n_med, n_micro = _add_noise_tri(tree, tc.outputs["Object"], (22.0, 110.0, 380.0), (4.0, 5.0, 6.0))

    ramp = tree.nodes.new("ShaderNodeValToRGB")
    ramp.location = (-40, 220)
    ramp.color_ramp.elements[0].position = 0.22
    ramp.color_ramp.elements[0].color = (0.032, 0.036, 0.042, 1.0)
    e_mid = ramp.color_ramp.elements.new(0.58)
    e_mid.color = (0.058, 0.064, 0.072, 1.0)
    ramp.color_ramp.elements[1].position = 0.85
    ramp.color_ramp.elements[1].color = (0.105, 0.104, 0.096, 1.0)
    tree.links.new(n_macro, ramp.inputs["Fac"])

    geom = tree.nodes.new("ShaderNodeNewGeometry")
    geom.location = (-520, 420)
    pt_ramp = tree.nodes.new("ShaderNodeMapRange")
    pt_ramp.location = (-280, 420)
    pt_ramp.inputs["From Min"].default_value = 0.505
    pt_ramp.inputs["From Max"].default_value = 0.555
    pt_ramp.inputs["To Min"].default_value = 0.0
    pt_ramp.inputs["To Max"].default_value = 0.50
    tree.links.new(geom.outputs["Pointiness"], pt_ramp.inputs["Value"])

    mix_edge = tree.nodes.new("ShaderNodeMix")
    mix_edge.data_type = "RGBA"
    mix_edge.location = (110, 220)
    mix_edge.inputs["B"].default_value = (0.125, 0.128, 0.130, 1.0)
    tree.links.new(pt_ramp.outputs["Result"], mix_edge.inputs["Factor"])
    tree.links.new(ramp.outputs["Color"], mix_edge.inputs["A"])

    ao = tree.nodes.new("ShaderNodeAmbientOcclusion")
    ao.samples = 8
    ao.inputs["Distance"].default_value = 0.020
    ao.location = (-80, 440)
    mix_ao = tree.nodes.new("ShaderNodeMix")
    mix_ao.data_type = "RGBA"
    mix_ao.blend_type = "MULTIPLY"
    mix_ao.location = (280, 220)
    mix_ao.inputs["Factor"].default_value = 0.55
    tree.links.new(mix_edge.outputs["Result"], mix_ao.inputs["A"])
    tree.links.new(ao.outputs["AO"], mix_ao.inputs["B"])
    tree.links.new(mix_ao.outputs["Result"], bsdf.inputs["Base Color"])

    r_map = tree.nodes.new("ShaderNodeMapRange")
    r_map.location = (200, -40)
    r_map.inputs["From Min"].default_value = 0.22
    r_map.inputs["From Max"].default_value = 0.78
    r_map.inputs["To Min"].default_value = 0.56
    r_map.inputs["To Max"].default_value = 0.74
    tree.links.new(n_med, r_map.inputs["Value"])
    tree.links.new(r_map.outputs["Result"], bsdf.inputs["Roughness"])

    bsdf.inputs["Metallic"].default_value = 0.0

    bump = tree.nodes.new("ShaderNodeBump")
    bump.location = (280, -240)
    bump.inputs["Strength"].default_value = 0.16
    bump.inputs["Distance"].default_value = 0.0012
    tree.links.new(n_micro, bump.inputs["Height"])
    tree.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def build_steel_clamp_material() -> bpy.types.Material:
    """Brushed/scuffed dark stamped steel with AO crevice grime and Pointiness edge wear."""
    mat, tree, bsdf = _new_material("Mat_SteelClamp")
    tc = tree.nodes.new("ShaderNodeTexCoord")
    tc.location = (-1000, 0)

    mapping = tree.nodes.new("ShaderNodeMapping")
    mapping.location = (-800, 80)
    mapping.inputs["Scale"].default_value = (1.0, 6.0, 1.0)
    tree.links.new(tc.outputs["Object"], mapping.inputs["Vector"])

    n_macro, n_brush, n_micro = _add_noise_tri(tree, mapping.outputs["Vector"], (18.0, 120.0, 420.0), (4.0, 6.0, 6.0))

    ramp_base = tree.nodes.new("ShaderNodeValToRGB")
    ramp_base.location = (-80, 260)
    ramp_base.color_ramp.elements[0].position = 0.20
    ramp_base.color_ramp.elements[0].color = (0.055, 0.058, 0.062, 1.0)
    e_mid = ramp_base.color_ramp.elements.new(0.58)
    e_mid.color = (0.115, 0.120, 0.125, 1.0)
    ramp_base.color_ramp.elements[1].position = 0.88
    ramp_base.color_ramp.elements[1].color = (0.210, 0.215, 0.220, 1.0)
    tree.links.new(n_brush, ramp_base.inputs["Fac"])

    # Pointiness bare-metal edge wear
    geom = tree.nodes.new("ShaderNodeNewGeometry")
    geom.location = (-540, 480)
    edge_mask = tree.nodes.new("ShaderNodeMapRange")
    edge_mask.location = (-280, 480)
    edge_mask.inputs["From Min"].default_value = 0.505
    edge_mask.inputs["From Max"].default_value = 0.555
    edge_mask.inputs["To Min"].default_value = 0.0
    edge_mask.inputs["To Max"].default_value = 1.0
    tree.links.new(geom.outputs["Pointiness"], edge_mask.inputs["Value"])

    mix_edge = tree.nodes.new("ShaderNodeMix")
    mix_edge.data_type = "RGBA"
    mix_edge.location = (180, 280)
    mix_edge.inputs["B"].default_value = (0.36, 0.37, 0.38, 1.0)
    tree.links.new(edge_mask.outputs["Result"], mix_edge.inputs["Factor"])
    tree.links.new(ramp_base.outputs["Color"], mix_edge.inputs["A"])

    # AO crevice darkening
    ao = tree.nodes.new("ShaderNodeAmbientOcclusion")
    ao.samples = 8
    ao.inputs["Distance"].default_value = 0.018
    ao.location = (-80, 480)
    mix_ao = tree.nodes.new("ShaderNodeMix")
    mix_ao.data_type = "RGBA"
    mix_ao.blend_type = "MULTIPLY"
    mix_ao.location = (360, 260)
    mix_ao.inputs["Factor"].default_value = 0.65
    tree.links.new(mix_edge.outputs["Result"], mix_ao.inputs["A"])
    tree.links.new(ao.outputs["AO"], mix_ao.inputs["B"])
    tree.links.new(mix_ao.outputs["Result"], bsdf.inputs["Base Color"])

    # Roughness 0.34-0.58 (edges shinier)
    r_map = tree.nodes.new("ShaderNodeMapRange")
    r_map.location = (180, -40)
    r_map.inputs["From Min"].default_value = 0.25
    r_map.inputs["From Max"].default_value = 0.80
    r_map.inputs["To Min"].default_value = 0.34
    r_map.inputs["To Max"].default_value = 0.58
    tree.links.new(n_macro, r_map.inputs["Value"])
    tree.links.new(r_map.outputs["Result"], bsdf.inputs["Roughness"])

    # Metallic 0.82-0.96 (reduced slightly in dark grime)
    m_map = tree.nodes.new("ShaderNodeMapRange")
    m_map.location = (180, -220)
    m_map.inputs["From Min"].default_value = 0.20
    m_map.inputs["From Max"].default_value = 0.80
    m_map.inputs["To Min"].default_value = 0.78
    m_map.inputs["To Max"].default_value = 0.96
    tree.links.new(ao.outputs["AO"], m_map.inputs["Value"])
    tree.links.new(m_map.outputs["Result"], bsdf.inputs["Metallic"])

    bump = tree.nodes.new("ShaderNodeBump")
    bump.location = (320, -340)
    bump.inputs["Strength"].default_value = 0.18
    bump.inputs["Distance"].default_value = 0.0010
    tree.links.new(n_micro, bump.inputs["Height"])
    tree.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def build_tarnished_brass_material() -> bpy.types.Material:
    """Tarnished industrial brass prongs (roughness 0.26-0.48, metallic 0.90-0.96)."""
    mat, tree, bsdf = _new_material("Mat_TarnishedBrass")
    tc = tree.nodes.new("ShaderNodeTexCoord")
    tc.location = (-1000, 0)
    mapping = tree.nodes.new("ShaderNodeMapping")
    mapping.location = (-800, 80)
    mapping.inputs["Scale"].default_value = (4.0, 1.0, 4.0)
    tree.links.new(tc.outputs["Object"], mapping.inputs["Vector"])

    n_macro, n_scrape, n_micro = _add_noise_tri(tree, mapping.outputs["Vector"], (30.0, 180.0, 460.0), (4.0, 5.0, 6.0))

    ramp = tree.nodes.new("ShaderNodeValToRGB")
    ramp.location = (-40, 220)
    ramp.color_ramp.elements[0].position = 0.22
    ramp.color_ramp.elements[0].color = (0.28, 0.20, 0.085, 1.0)
    e_mid = ramp.color_ramp.elements.new(0.55)
    e_mid.color = (0.56, 0.43, 0.19, 1.0)
    ramp.color_ramp.elements[1].position = 0.85
    ramp.color_ramp.elements[1].color = (0.74, 0.59, 0.28, 1.0)
    tree.links.new(n_macro, ramp.inputs["Fac"])

    ao = tree.nodes.new("ShaderNodeAmbientOcclusion")
    ao.samples = 8
    ao.inputs["Distance"].default_value = 0.015
    ao.location = (-260, 420)
    mix_ao = tree.nodes.new("ShaderNodeMix")
    mix_ao.data_type = "RGBA"
    mix_ao.blend_type = "MULTIPLY"
    mix_ao.location = (240, 220)
    mix_ao.inputs["Factor"].default_value = 0.45
    tree.links.new(ramp.outputs["Color"], mix_ao.inputs["A"])
    tree.links.new(ao.outputs["AO"], mix_ao.inputs["B"])
    tree.links.new(mix_ao.outputs["Result"], bsdf.inputs["Base Color"])

    r_map = tree.nodes.new("ShaderNodeMapRange")
    r_map.location = (200, -40)
    r_map.inputs["From Min"].default_value = 0.25
    r_map.inputs["From Max"].default_value = 0.80
    r_map.inputs["To Min"].default_value = 0.26
    r_map.inputs["To Max"].default_value = 0.48
    tree.links.new(n_scrape, r_map.inputs["Value"])
    tree.links.new(r_map.outputs["Result"], bsdf.inputs["Roughness"])

    bsdf.inputs["Metallic"].default_value = 0.94

    bump = tree.nodes.new("ShaderNodeBump")
    bump.location = (280, -240)
    bump.inputs["Strength"].default_value = 0.12
    bump.inputs["Distance"].default_value = 0.0008
    tree.links.new(n_micro, bump.inputs["Height"])
    tree.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def build_lume_placeholder_material() -> bpy.types.Material:
    """Neutral placeholder phosphor-mint lume material for PlugLume."""
    mat, _, bsdf = _new_material("Mat_PlugLumePlaceholder")
    bsdf.inputs["Base Color"].default_value = (0.42, 0.92, 0.62, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.35
    bsdf.inputs["Metallic"].default_value = 0.0
    if "Emission Color" in bsdf.inputs:
        bsdf.inputs["Emission Color"].default_value = (0.35, 0.95, 0.58, 1.0)
    if "Emission Strength" in bsdf.inputs:
        bsdf.inputs["Emission Strength"].default_value = 1.6
    return mat


# ---------------------------------------------------------------------------
# Procedural BMesh Geometry Builders (exact Locked Coordinate Contract)
# ---------------------------------------------------------------------------

def _add_lathe_rings(
    bm: bmesh.types.BMesh,
    profile: Sequence[Tuple[float, float, int]],
    segments: int = 24,
    cap_start: bool = True,
    cap_end: bool = True,
) -> List[List[bmesh.types.BMVert]]:
    """Build a revolved shell around Blender +Y from (y, radius, mat_idx) tuples."""
    rings: List[List[bmesh.types.BMVert]] = []
    for y, r, _ in profile:
        ring: List[bmesh.types.BMVert] = []
        for s in range(segments):
            ang = (2.0 * math.pi * s) / segments
            vx = r * math.cos(ang)
            vz = r * math.sin(ang)
            ring.append(bm.verts.new((vx, y, vz)))
        rings.append(ring)

    for i in range(len(rings) - 1):
        r0 = rings[i]
        r1 = rings[i + 1]
        mat_idx = profile[i][2]
        for s in range(segments):
            sn = (s + 1) % segments
            f = bm.faces.new((r0[s], r0[sn], r1[sn], r1[s]))
            f.material_index = mat_idx
            f.smooth = True

    if cap_start:
        f_start = bm.faces.new(list(reversed(rings[0])))
        f_start.material_index = profile[0][2]
        f_start.smooth = False
    if cap_end:
        f_end = bm.faces.new(rings[-1])
        f_end.material_index = profile[-1][2]
        f_end.smooth = False

    return rings


def _add_box_with_mat(
    bm: bmesh.types.BMesh,
    center: Tuple[float, float, float],
    size: Tuple[float, float, float],
    mat_idx: int,
    bevel_width: float = 0.0,
    bevel_segments: int = 1,
    rot_euler: Optional[Tuple[float, float, float]] = None,
) -> None:
    mat_t = Matrix.Translation(Vector(center))
    mat_s = Matrix.Diagonal((size[0], size[1], size[2], 1.0))
    xform = mat_t @ mat_s
    if rot_euler is not None:
        rot_m = Euler(rot_euler, "XYZ").to_matrix().to_4x4()
        xform = mat_t @ rot_m @ mat_s
    res = bmesh.ops.create_cube(bm, size=1.0, matrix=xform)
    verts = res["verts"]
    faces = list({f for v in verts for f in v.link_faces})
    edges = list({e for v in verts for e in v.link_edges})
    for f in faces:
        f.material_index = mat_idx
        f.smooth = False
    if bevel_width > 0.0:
        b_res = bmesh.ops.bevel(
            bm,
            geom=edges,
            offset=bevel_width,
            segments=bevel_segments,
            affect="EDGES",
            clamp_overlap=True,
        )
        for f in b_res.get("faces", []):
            f.material_index = mat_idx
            f.smooth = True


def _add_cylinder_along_y(
    bm: bmesh.types.BMesh,
    x: float,
    z: float,
    profile_yr: Sequence[Tuple[float, float]],
    segments: int,
    mat_idx: int,
    cap_end: bool = True,
) -> None:
    rings: List[List[bmesh.types.BMVert]] = []
    for y, r in profile_yr:
        ring: List[bmesh.types.BMVert] = []
        for s in range(segments):
            ang = (2.0 * math.pi * s) / segments
            ring.append(bm.verts.new((x + r * math.cos(ang), y, z + r * math.sin(ang))))
        rings.append(ring)

    for i in range(len(rings) - 1):
        r0 = rings[i]
        r1 = rings[i + 1]
        for s in range(segments):
            sn = (s + 1) % segments
            f = bm.faces.new((r0[s], r0[sn], r1[sn], r1[s]))
            f.material_index = mat_idx
            f.smooth = True

    if cap_end:
        f_end = bm.faces.new(rings[-1])
        f_end.material_index = mat_idx
        f_end.smooth = False


def build_plug_body_mesh() -> bpy.types.Object:
    """Build PlugBody mesh with bakelite nose, brass prongs, rubber grip, steel clamp, cable boot."""
    bm = bmesh.new()

    # Main revolved body from rear boot tip (-0.120) to front bakelite face (+0.075).
    # Each tuple is (y, radius, mat_idx_for_segment_leading_to_next_ring).
    body_profile: List[Tuple[float, float, int]] = [
        # Corrugated tapered rubber strain-relief boot (Y in [-0.120, -0.060])
        (-0.120, 0.0210, MAT_IDX_RUBBER),
        (-0.114, 0.0210, MAT_IDX_RUBBER),
        (-0.111, 0.0275, MAT_IDX_RUBBER),  # rib 1 peak
        (-0.105, 0.0285, MAT_IDX_RUBBER),
        (-0.102, 0.0245, MAT_IDX_RUBBER),  # valley
        (-0.097, 0.0320, MAT_IDX_RUBBER),  # rib 2 peak
        (-0.091, 0.0335, MAT_IDX_RUBBER),
        (-0.088, 0.0290, MAT_IDX_RUBBER),  # valley
        (-0.083, 0.0375, MAT_IDX_RUBBER),  # rib 3 peak
        (-0.077, 0.0390, MAT_IDX_RUBBER),
        (-0.074, 0.0345, MAT_IDX_RUBBER),  # valley
        (-0.069, 0.0450, MAT_IDX_RUBBER),  # rib 4 peak
        (-0.063, 0.0495, MAT_IDX_RUBBER),
        (-0.059, 0.0590, MAT_IDX_RUBBER),  # flare into grip collar
        # Rear collar band & recessed rear lume groove (Y in [-0.059, -0.049])
        (-0.057, 0.0630, MAT_IDX_RUBBER),
        (-0.056, 0.0602, MAT_IDX_RUBBER),  # rear lume groove floor (2.8mm recessed)
        (-0.051, 0.0602, MAT_IDX_RUBBER),
        (-0.050, 0.0635, MAT_IDX_RUBBER),
        # Steel clamp seat (Y in [-0.050, -0.028])
        (-0.048, 0.0630, MAT_IDX_RUBBER),
        (-0.028, 0.0630, MAT_IDX_RUBBER),
        # Main rubber grip barrel (Y in [-0.028, +0.018])
        (-0.026, 0.0650, MAT_IDX_RUBBER),
        (+0.018, 0.0650, MAT_IDX_RUBBER),
        # Front collar lume groove (Y in [+0.018, +0.026])
        (+0.019, 0.0622, MAT_IDX_RUBBER),  # front lume groove floor (2.8mm recessed)
        (+0.025, 0.0622, MAT_IDX_RUBBER),
        (+0.026, 0.0660, MAT_IDX_RUBBER),  # front lip
        # Front rubber collar shoulder (Y in [+0.026, +0.035])
        (+0.034, 0.0660, MAT_IDX_RUBBER),
        (+0.035, 0.0645, MAT_IDX_BAKELITE),
        # Bakelite nose (Y in [+0.035, +0.075], outer dia ~0.128 m fits inside 0.145 m socket bore)
        (+0.043, 0.0645, MAT_IDX_BAKELITE),  # stepped collar flange
        (+0.045, 0.0595, MAT_IDX_BAKELITE),  # main cylindrical nose barrel
        (+0.073, 0.0595, MAT_IDX_BAKELITE),
        (+0.075, 0.0565, MAT_IDX_BAKELITE),  # 3mm front chamfer
    ]
    _add_lathe_rings(bm, body_profile, segments=20, cap_start=True, cap_end=True)

    # Top alignment key rib at (x=0, z=+0.056..+0.0665) along bakelite nose
    _add_box_with_mat(
        bm,
        center=(0.0, 0.058, 0.0610),
        size=(0.014, 0.030, 0.011),
        mat_idx=MAT_IDX_BAKELITE,
        bevel_width=0.0018,
        bevel_segments=1,
    )

    # Flanking rubber channel walls along +X, -X, and +Z so longitudinal lume strips
    # sit physically recessed inside real 3D rubber channels with zero Z-fighting.
    for cx, cz, rot_y, offset_axis in (
        (+0.0644, 0.0, 0.0, "z"),
        (-0.0644, 0.0, 0.0, "z"),
        (0.0, +0.0644, math.pi * 0.5, "x"),
    ):
        for side in (-1.0, 1.0):
            dx = side * 0.0052 if offset_axis == "x" else 0.0
            dz = side * 0.0052 if offset_axis == "z" else 0.0
            _add_box_with_mat(
                bm,
                center=(cx + dx, -0.0040, cz + dz),
                size=(0.0038, 0.0445, 0.0034),
                mat_idx=MAT_IDX_RUBBER,
                bevel_width=0.0,
                bevel_segments=1,
                rot_euler=(0.0, rot_y, 0.0),
            )

    # Sculpted ergonomic thumb grip pads (4 diagonal positions: ±45°, ±135°)
    # Leaves +X, -X, and +Z clear for recessed longitudinal lume strips.
    grip_angles_deg = (45.0, 135.0, 225.0, 315.0)
    for ang_d in grip_angles_deg:
        ang = math.radians(ang_d)
        for rib_idx in (-1, 0, 1):
            y_pos = -0.004 + rib_idx * 0.011
            r_mid = 0.0648
            cx = r_mid * math.cos(ang)
            cz = r_mid * math.sin(ang)
            _add_box_with_mat(
                bm,
                center=(cx, y_pos, cz),
                size=(0.022, 0.0062, 0.0052),
                mat_idx=MAT_IDX_RUBBER,
                bevel_width=0.0,
                bevel_segments=1,
                rot_euler=(0.0, -ang + math.pi * 0.5, 0.0),
            )

    # Stamped dark steel clamping collar around Y = -0.040 (Y in [-0.049, -0.031])
    clamp_profile = [
        (-0.049, 0.0632, MAT_IDX_STEEL),
        (-0.047, 0.0660, MAT_IDX_STEEL),
        (-0.033, 0.0660, MAT_IDX_STEEL),
        (-0.031, 0.0632, MAT_IDX_STEEL),
    ]
    _add_lathe_rings(bm, clamp_profile, segments=20, cap_start=False, cap_end=False)

    # 2 side clamp lugs (+X and -X, keeping total width <= 0.140 m) + recessed flat-head screws
    for side in (-1.0, 1.0):
        # Upper and lower split flange ears leaving a tiny 2 mm clamp slit
        _add_box_with_mat(
            bm,
            center=(side * 0.0662, -0.040, 0.0065),
            size=(0.0076, 0.0175, 0.0095),
            mat_idx=MAT_IDX_STEEL,
            bevel_width=0.0012,
            bevel_segments=1,
        )
        _add_box_with_mat(
            bm,
            center=(side * 0.0662, -0.040, -0.0065),
            size=(0.0076, 0.0175, 0.0095),
            mat_idx=MAT_IDX_STEEL,
            bevel_width=0.0012,
            bevel_segments=1,
        )
        # Screw head seated into the outer face of the upper flange (slotted detail via groove bar)
        _add_cylinder_along_y(
            bm,
            x=side * 0.0668,
            z=0.0065,
            profile_yr=[
                (-0.0315, 0.0036),
                (-0.0308, 0.0036),
                (-0.0302, 0.0028),
            ],
            segments=10,
            mat_idx=MAT_IDX_STEEL,
            cap_end=True,
        )
        _add_cylinder_along_y(
            bm,
            x=side * 0.0668,
            z=-0.0065,
            profile_yr=[
                (-0.0315, 0.0036),
                (-0.0308, 0.0036),
                (-0.0302, 0.0028),
            ],
            segments=10,
            mat_idx=MAT_IDX_STEEL,
            cap_end=True,
        )

    # 3 chamfered tarnished brass prongs (radius 0.0085 m, Y in [+0.075, +0.120])
    for px, pz in PRONG_POSITIONS:
        # Base bakelite boss ring around each prong
        _add_cylinder_along_y(
            bm,
            x=px,
            z=pz,
            profile_yr=[
                (PRONG_Y_BASE - 0.001, PRONG_RADIUS + 0.0032),
                (PRONG_Y_BASE + 0.002, PRONG_RADIUS + 0.0022),
                (PRONG_Y_BASE + 0.003, PRONG_RADIUS + 0.0002),
            ],
            segments=12,
            mat_idx=MAT_IDX_BAKELITE,
            cap_end=False,
        )
        # Brass prong shaft + rounded chamfer tip
        _add_cylinder_along_y(
            bm,
            x=px,
            z=pz,
            profile_yr=[
                (PRONG_Y_BASE, PRONG_RADIUS),
                (PRONG_Y_TIP - 0.0065, PRONG_RADIUS),
                (PRONG_Y_TIP - 0.0025, PRONG_RADIUS * 0.80),
                (PRONG_Y_TIP - 0.0005, PRONG_RADIUS * 0.42),
                (PRONG_Y_TIP, PRONG_RADIUS * 0.14),
            ],
            segments=12,
            mat_idx=MAT_IDX_BRASS,
            cap_end=True,
        )

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new("PlugBodyMesh")
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new("PlugBody", mesh)
    bpy.context.scene.collection.objects.link(obj)

    obj.data.materials.append(build_rubber_grip_material())
    obj.data.materials.append(build_bakelite_nose_material())
    obj.data.materials.append(build_steel_clamp_material())
    obj.data.materials.append(build_tarnished_brass_material())

    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    return obj


def build_plug_lume_mesh() -> bpy.types.Object:
    """Separate PlugLume object seated inside recessed grooves (0.5mm proud of floor, zero Z-fight)."""
    bm = bmesh.new()

    # 1. Front collar lume band (groove floor at R=0.0622 -> lume outer at R=0.0634, grip surface R=0.0650)
    front_band = [
        (+0.0195, 0.0634, 0),
        (+0.0245, 0.0634, 0),
    ]
    _add_lathe_rings(bm, front_band, segments=20, cap_start=False, cap_end=False)

    # 2. Rear collar lume band (groove floor at R=0.0602 -> lume outer at R=0.0614, collar lip R=0.0630)
    rear_band = [
        (-0.0555, 0.0614, 0),
        (-0.0515, 0.0614, 0),
    ]
    _add_lathe_rings(bm, rear_band, segments=20, cap_start=False, cap_end=False)

    # 3. Longitudinal side (+X, -X) and top (+Z) lume strips connecting front collar to steel clamp
    # Seated inside the rubber flanking walls (walls reach ~0.0663, groove floor at ~0.0630,
    # lume strip outer surface at ~0.0652 -> recessed below channel walls, zero Z-fighting).
    for cx, cz, rot_y in (
        (+0.0642, 0.0, 0.0),
        (-0.0642, 0.0, 0.0),
        (0.0, +0.0642, math.pi * 0.5),
    ):
        _add_box_with_mat(
            bm,
            center=(cx, -0.0040, cz),
            size=(0.0020, 0.0440, 0.0062),
            mat_idx=0,
            bevel_width=0.0004,
            bevel_segments=1,
            rot_euler=(0.0, rot_y, 0.0),
        )

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new("PlugLumeMesh")
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new("PlugLume", mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.data.materials.append(build_lume_placeholder_material())

    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    return obj


def smart_uv_unwrap(obj: bpy.types.Object) -> None:
    """Clean non-overlapping Smart UV Project on PlugBody."""
    mesh = obj.data
    if not mesh.uv_layers:
        mesh.uv_layers.new(name="UVMap")
    mesh.uv_layers.active_index = 0

    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(
        angle_limit=math.radians(66.0),
        island_margin=0.015,
        area_weight=0.0,
        correct_aspect=True,
        scale_to_bounds=False,
    )
    bpy.ops.uv.pack_islands(margin=0.008, rotate=True)
    bpy.ops.object.mode_set(mode="OBJECT")


# ---------------------------------------------------------------------------
# Multi-Material Cycles 2K ORM Baker (for PlugBody)
# ---------------------------------------------------------------------------

def _make_image(name: str, size: int, colorspace: str) -> bpy.types.Image:
    existing = bpy.data.images.get(name)
    if existing is not None:
        bpy.data.images.remove(existing)
    img = bpy.data.images.new(name=name, width=size, height=size, alpha=False, float_buffer=False)
    img.colorspace_settings.name = colorspace
    return img


def _save_png(img: bpy.types.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    img.filepath_raw = str(path)
    img.file_format = "PNG"
    img.save()


def _set_bake_target_all(mats: Sequence[bpy.types.Material], img: bpy.types.Image) -> None:
    for mat in mats:
        tree = mat.node_tree
        node = tree.nodes.get("__BAKE_TARGET__")
        if node is None:
            node = tree.nodes.new("ShaderNodeTexImage")
            node.name = "__BAKE_TARGET__"
            node.location = (860, -360)
        node.image = img
        for n in tree.nodes:
            n.select = False
        node.select = True
        tree.nodes.active = node


def _remove_bake_targets(mats: Sequence[bpy.types.Material]) -> None:
    for mat in mats:
        tree = mat.node_tree
        node = tree.nodes.get("__BAKE_TARGET__")
        if node is not None:
            tree.nodes.remove(node)


def _find_output_and_bsdf(tree: bpy.types.NodeTree) -> Tuple[bpy.types.Node, bpy.types.Node]:
    out = next(n for n in tree.nodes if n.type == "OUTPUT_MATERIAL")
    bsdf = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
    return out, bsdf


def _read_luma(img: bpy.types.Image, size: int) -> np.ndarray:
    buf = np.empty(size * size * 4, dtype=np.float32)
    img.pixels.foreach_get(buf)
    return np.clip(buf.reshape((size, size, 4))[..., 0], 0.0, 1.0)


def bake_multimat_object(
    obj: bpy.types.Object,
    out_dir: Path,
    slug: str,
    size: int = 2048,
    samples: int = 16,
    margin: int = 12,
) -> Dict[str, Path]:
    """Bake multi-material UV-mapped object into Albedo, OpenGL +Y Normal, and packed ORM."""
    out_dir.mkdir(parents=True, exist_ok=True)
    mats = [slot.material for slot in obj.material_slots if slot.material is not None]

    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = samples
    scene.cycles.use_adaptive_sampling = False
    scene.cycles.use_denoising = False
    scene.render.bake.margin = margin
    scene.render.bake.use_clear = True
    scene.render.bake.use_selected_to_active = False

    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj

    # Hide other objects so AO doesn't darken under PlugLume placeholder unexpectedly
    hidden_prev: List[Tuple[bpy.types.Object, bool]] = []
    for o in scene.objects:
        if o != obj and o.type == "MESH" and not o.hide_render:
            hidden_prev.append((o, o.hide_render))
            o.hide_render = True

    albedo_path = out_dir / f"{slug}_albedo.png"
    normal_path = out_dir / f"{slug}_normal.png"
    orm_path = out_dir / f"{slug}_orm.png"

    try:
        # 1. Albedo (zero Metallic so metals retain Base Color)
        saved_metal: List[Tuple[bpy.types.NodeTree, bpy.types.NodeSocket, float, Optional[bpy.types.NodeSocket]]] = []
        for mat in mats:
            _, bsdf = _find_output_and_bsdf(mat.node_tree)
            ms = bsdf.inputs["Metallic"]
            from_sock = ms.links[0].from_socket if ms.is_linked else None
            saved_metal.append((mat.node_tree, ms, float(ms.default_value), from_sock))
            for lk in list(ms.links):
                mat.node_tree.links.remove(lk)
            ms.default_value = 0.0

        alb_img = _make_image("__ALB__", size, "sRGB")
        _set_bake_target_all(mats, alb_img)
        bpy.ops.object.bake(type="DIFFUSE", pass_filter={"COLOR"})
        _save_png(alb_img, albedo_path)
        bpy.data.images.remove(alb_img)

        for tree, ms, val, from_sock in saved_metal:
            if from_sock is not None:
                tree.links.new(from_sock, ms)
            ms.default_value = val

        # 2. Normal (OpenGL +Y tangent)
        nrm_img = _make_image("__NRM__", size, "Non-Color")
        _set_bake_target_all(mats, nrm_img)
        bpy.ops.object.bake(
            type="NORMAL",
            normal_space="TANGENT",
            normal_r="POS_X",
            normal_g="POS_Y",
            normal_b="POS_Z",
        )
        _save_png(nrm_img, normal_path)
        bpy.data.images.remove(nrm_img)

        # 3. AO
        ao_img = _make_image("__AO__", size, "Non-Color")
        _set_bake_target_all(mats, ao_img)
        bpy.ops.object.bake(type="AO")
        ao_ch = _read_luma(ao_img, size)
        bpy.data.images.remove(ao_img)

        # 4. Roughness & Metallic via temporary Emit nodes
        def bake_socket(socket_name: str, img_name: str) -> np.ndarray:
            saved_links: List[Tuple[bpy.types.NodeTree, bpy.types.Node, Optional[bpy.types.NodeSocket], bpy.types.Node]] = []
            for mat in mats:
                tree = mat.node_tree
                out, bsdf = _find_output_and_bsdf(tree)
                surf_in = out.inputs["Surface"]
                orig_from = surf_in.links[0].from_socket if surf_in.is_linked else None
                sock = bsdf.inputs[socket_name]
                emit = tree.nodes.new("ShaderNodeEmission")
                emit.inputs["Strength"].default_value = 1.0
                if sock.is_linked:
                    tree.links.new(sock.links[0].from_socket, emit.inputs["Color"])
                else:
                    v = float(sock.default_value)
                    emit.inputs["Color"].default_value = (v, v, v, 1.0)
                for lk in list(surf_in.links):
                    tree.links.remove(lk)
                tree.links.new(emit.outputs["Emission"], surf_in)
                saved_links.append((tree, out, orig_from, emit))

            img = _make_image(img_name, size, "Non-Color")
            _set_bake_target_all(mats, img)
            bpy.ops.object.bake(type="EMIT")
            ch = _read_luma(img, size)
            bpy.data.images.remove(img)

            for tree, out, orig_from, emit in saved_links:
                surf_in = out.inputs["Surface"]
                for lk in list(surf_in.links):
                    tree.links.remove(lk)
                if orig_from is not None:
                    tree.links.new(orig_from, surf_in)
                tree.nodes.remove(emit)
            return ch

        rough_ch = bake_socket("Roughness", "__ROUGH__")
        metal_ch = bake_socket("Metallic", "__METAL__")

        orm_rgba = np.ones((size, size, 4), dtype=np.float32)
        orm_rgba[..., 0] = ao_ch
        orm_rgba[..., 1] = rough_ch
        orm_rgba[..., 2] = metal_ch
        orm_img = _make_image("__ORM__", size, "Non-Color")
        orm_img.pixels.foreach_set(orm_rgba.ravel())
        _save_png(orm_img, orm_path)
        bpy.data.images.remove(orm_img)
    finally:
        _remove_bake_targets(mats)
        for o, prev in hidden_prev:
            o.hide_render = prev

    return {"albedo": albedo_path, "normal": normal_path, "orm": orm_path}


def rebind_baked_material(
    obj: bpy.types.Object,
    name: str,
    albedo_path: Path,
    normal_path: Path,
    orm_path: Path,
    normal_scale: float = 0.42,
) -> bpy.types.Material:
    """Replace multi-slot procedural mats on PlugBody with one clean baked glTF PBR material."""
    mat, tree, bsdf = _new_material(name)
    tc = tree.nodes.new("ShaderNodeTexCoord")
    tc.location = (-600, 0)

    alb = tree.nodes.new("ShaderNodeTexImage")
    alb.location = (-260, 260)
    alb.image = bpy.data.images.load(str(albedo_path), check_existing=False)
    alb.image.colorspace_settings.name = "sRGB"
    tree.links.new(tc.outputs["UV"], alb.inputs["Vector"])
    tree.links.new(alb.outputs["Color"], bsdf.inputs["Base Color"])

    orm = tree.nodes.new("ShaderNodeTexImage")
    orm.location = (-260, 0)
    orm.image = bpy.data.images.load(str(orm_path), check_existing=False)
    orm.image.colorspace_settings.name = "Non-Color"
    sep = tree.nodes.new("ShaderNodeSeparateColor")
    sep.location = (60, 0)
    tree.links.new(tc.outputs["UV"], orm.inputs["Vector"])
    tree.links.new(orm.outputs["Color"], sep.inputs["Color"])
    tree.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
    tree.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])

    nrm = tree.nodes.new("ShaderNodeTexImage")
    nrm.location = (-260, -260)
    nrm.image = bpy.data.images.load(str(normal_path), check_existing=False)
    nrm.image.colorspace_settings.name = "Non-Color"
    nmap = tree.nodes.new("ShaderNodeNormalMap")
    nmap.location = (120, -260)
    nmap.inputs["Strength"].default_value = normal_scale
    tree.links.new(tc.outputs["UV"], nrm.inputs["Vector"])
    tree.links.new(nrm.outputs["Color"], nmap.inputs["Color"])
    tree.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])

    obj.data.materials.clear()
    obj.data.materials.append(mat)
    for poly in obj.data.polygons:
        poly.material_index = 0
    return mat


def run_build_tres(
    name: str,
    albedo: Path,
    normal: Path,
    orm: Path,
    output: Path,
    normal_scale: float,
    triplanar: bool = False,
) -> None:
    py = shutil.which("python3") or sys.executable
    cmd = [
        py,
        str(PROCESS_PBR),
        "build-tres",
        "--name",
        name,
        "--albedo",
        str(albedo),
        "--normal",
        str(normal),
        "--orm",
        str(orm),
        "--normal-scale",
        f"{normal_scale:.4g}",
        "--output",
        str(output),
    ]
    if triplanar:
        cmd.append("--triplanar")
    res = subprocess.run(cmd, check=False, capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"build-tres failed:\n{res.stdout}\n{res.stderr}")
    if res.stdout.strip():
        print(res.stdout.strip())


def count_tris(obj: bpy.types.Object) -> int:
    return sum(max(0, len(p.vertices) - 2) for p in obj.data.polygons)


# ---------------------------------------------------------------------------
# Tileable 2K Matte Ribbed Vulcanized Black Rubber Cable Material
# ---------------------------------------------------------------------------

def build_and_bake_cable_material(size: int = 2048) -> None:
    """Create mathematically seamless 4D-torus ribbed rubber shader and bake 2K ORM + .tres."""
    clean_scene()
    CABLE_DIR.mkdir(parents=True, exist_ok=True)

    mat, tree, bsdf = _new_material("IndustrialCableRubber")
    tc = tree.nodes.new("ShaderNodeTexCoord")
    tc.location = (-1300, 0)
    sep_uv = tree.nodes.new("ShaderNodeSeparateXYZ")
    sep_uv.location = (-1100, 0)
    tree.links.new(tc.outputs["UV"], sep_uv.inputs["Vector"])

    # Build 4D torus mapping (cos(2pi u), sin(2pi u), cos(2pi v), sin(2pi v)) -> 100% seamless!
    def trig_pair(sock: bpy.types.NodeSocket, y_loc: float) -> Tuple[bpy.types.NodeSocket, bpy.types.NodeSocket]:
        mul = tree.nodes.new("ShaderNodeMath")
        mul.operation = "MULTIPLY"
        mul.location = (-900, y_loc)
        mul.inputs[1].default_value = 2.0 * math.pi
        tree.links.new(sock, mul.inputs[0])

        c = tree.nodes.new("ShaderNodeMath")
        c.operation = "COSINE"
        c.location = (-720, y_loc + 60)
        tree.links.new(mul.outputs["Value"], c.inputs[0])

        s = tree.nodes.new("ShaderNodeMath")
        s.operation = "SINE"
        s.location = (-720, y_loc - 60)
        tree.links.new(mul.outputs["Value"], s.inputs[0])
        return c.outputs["Value"], s.outputs["Value"]

    cu, su = trig_pair(sep_uv.outputs["X"], 180)
    cv, sv = trig_pair(sep_uv.outputs["Y"], -120)

    comb_xyz = tree.nodes.new("ShaderNodeCombineXYZ")
    comb_xyz.location = (-520, 80)
    tree.links.new(cu, comb_xyz.inputs["X"])
    tree.links.new(su, comb_xyz.inputs["Y"])
    tree.links.new(cv, comb_xyz.inputs["Z"])

    # Seamless macro noise (scuff/dust)
    n_macro = tree.nodes.new("ShaderNodeTexNoise")
    n_macro.location = (-320, 280)
    n_macro.inputs["Scale"].default_value = 2.6
    n_macro.inputs["Detail"].default_value = 4.0
    n_macro.inputs["Roughness"].default_value = 0.55
    tree.links.new(comb_xyz.outputs["Vector"], n_macro.inputs["Vector"])

    # Seamless micro grain noise
    n_micro = tree.nodes.new("ShaderNodeTexNoise")
    n_micro.location = (-320, 40)
    n_micro.inputs["Scale"].default_value = 24.0
    n_micro.inputs["Detail"].default_value = 8.0
    n_micro.inputs["Roughness"].default_value = 0.65
    tree.links.new(comb_xyz.outputs["Vector"], n_micro.inputs["Vector"])

    # Seamless periodic ribbed rubber ridge pattern along U (12 ribs per tile)
    mul_rib = tree.nodes.new("ShaderNodeMath")
    mul_rib.operation = "MULTIPLY"
    mul_rib.location = (-520, -240)
    mul_rib.inputs[1].default_value = 2.0 * math.pi * 12.0
    tree.links.new(sep_uv.outputs["X"], mul_rib.inputs[0])

    sin_rib = tree.nodes.new("ShaderNodeMath")
    sin_rib.operation = "SINE"
    sin_rib.location = (-320, -240)
    tree.links.new(mul_rib.outputs["Value"], sin_rib.inputs[0])

    rib_map = tree.nodes.new("ShaderNodeMapRange")
    rib_map.location = (-120, -240)
    rib_map.inputs["From Min"].default_value = -1.0
    rib_map.inputs["From Max"].default_value = 1.0
    rib_map.inputs["To Min"].default_value = 0.0
    rib_map.inputs["To Max"].default_value = 1.0
    tree.links.new(sin_rib.outputs["Value"], rib_map.inputs["Value"])

    # Albedo (matte vulcanized black rubber with subtle dust & groove darkening)
    mix_col_f = tree.nodes.new("ShaderNodeMix")
    mix_col_f.data_type = "FLOAT"
    mix_col_f.location = (-40, 240)
    mix_col_f.inputs["Factor"].default_value = 0.35
    tree.links.new(n_macro.outputs["Fac"], mix_col_f.inputs["A"])
    tree.links.new(rib_map.outputs["Result"], mix_col_f.inputs["B"])

    ramp_col = tree.nodes.new("ShaderNodeValToRGB")
    ramp_col.location = (160, 260)
    # Physical matte weathered vulcanized rubber with readable rib/scuff contrast
    ramp_col.color_ramp.elements[0].position = 0.18
    ramp_col.color_ramp.elements[0].color = (0.022, 0.023, 0.024, 1.0)
    e_mid = ramp_col.color_ramp.elements.new(0.55)
    e_mid.color = (0.042, 0.043, 0.044, 1.0)
    ramp_col.color_ramp.elements[1].position = 0.85
    ramp_col.color_ramp.elements[1].color = (0.080, 0.078, 0.072, 1.0)
    tree.links.new(mix_col_f.outputs["Result"], ramp_col.inputs["Fac"])
    tree.links.new(ramp_col.outputs["Color"], bsdf.inputs["Base Color"])

    # Roughness 0.76-0.90
    r_map = tree.nodes.new("ShaderNodeMapRange")
    r_map.location = (220, -20)
    r_map.inputs["From Min"].default_value = 0.25
    r_map.inputs["From Max"].default_value = 0.80
    r_map.inputs["To Min"].default_value = 0.76
    r_map.inputs["To Max"].default_value = 0.90
    tree.links.new(n_micro.outputs["Fac"], r_map.inputs["Value"])
    tree.links.new(r_map.outputs["Result"], bsdf.inputs["Roughness"])

    bsdf.inputs["Metallic"].default_value = 0.0

    # Combine ribs + micro grain into calibrated Bump
    bump_mix = tree.nodes.new("ShaderNodeMix")
    bump_mix.data_type = "FLOAT"
    bump_mix.location = (80, -260)
    bump_mix.inputs["Factor"].default_value = 0.22
    tree.links.new(rib_map.outputs["Result"], bump_mix.inputs["A"])
    tree.links.new(n_micro.outputs["Fac"], bump_mix.inputs["B"])

    bump = tree.nodes.new("ShaderNodeBump")
    bump.location = (300, -260)
    bump.inputs["Strength"].default_value = 0.34
    bump.inputs["Distance"].default_value = 0.004
    tree.links.new(bump_mix.outputs["Result"], bump.inputs["Height"])
    tree.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])

    # Bake on a flat 2m x 2m plane using exact seamless UV [0, 1]
    bpy.ops.mesh.primitive_plane_add(size=2.0, location=(0.0, 0.0, 0.0))
    plane = bpy.context.active_object
    plane.name = "CableBakePlane"
    if not plane.data.uv_layers:
        plane.data.uv_layers.new(name="UVMap")
    plane.data.materials.append(mat)

    baked = bake_multimat_object(plane, CABLE_DIR, "industrial_cable", size=size, samples=16, margin=0)
    tres_path = CABLE_DIR / "industrial_cable.tres"
    run_build_tres(
        name="industrial_cable",
        albedo=baked["albedo"],
        normal=baked["normal"],
        orm=baked["orm"],
        output=tres_path,
        normal_scale=0.40,
        triplanar=False,
    )
    print(f"[cable] Baked 2K seamless cable material -> {tres_path}")


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

def main() -> None:
    clean_scene()
    PLUG_DIR.mkdir(parents=True, exist_ok=True)
    PLUG_TEX_DIR.mkdir(parents=True, exist_ok=True)

    plug_body = build_plug_body_mesh()
    plug_lume = build_plug_lume_mesh()
    smart_uv_unwrap(plug_body)

    # Save source procedural .blend before replacing shaders with baked atlas
    blend_path = PLUG_DIR / "industrial_plug.blend"
    bpy.ops.wm.save_as_mainfile(filepath=str(blend_path))
    print(f"[plug] Saved source .blend: {blend_path}")

    body_tris = count_tris(plug_body)
    lume_tris = count_tris(plug_lume)
    bbox_world = [plug_body.matrix_world @ Vector(c) for c in plug_body.bound_box]
    dx = max(v.x for v in bbox_world) - min(v.x for v in bbox_world)
    dy = max(v.y for v in bbox_world) - min(v.y for v in bbox_world)
    dz = max(v.z for v in bbox_world) - min(v.z for v in bbox_world)
    print(f"[plug] PlugBody tris={body_tris}, PlugLume tris={lume_tris}, dims=({dx:.4f}, {dy:.4f}, {dz:.4f}) m")

    # Bake 2K Albedo/Normal/ORM for PlugBody
    baked = bake_multimat_object(plug_body, PLUG_TEX_DIR, "industrial_plug", size=2048, samples=16, margin=12)

    # Emit Godot 4.8 ORMMaterial3D .tres as industrial_plug_body.tres (normal_scale=0.42)
    body_tres = PLUG_DIR / "industrial_plug_body.tres"
    run_build_tres(
        name="industrial_plug_body",
        albedo=baked["albedo"],
        normal=baked["normal"],
        orm=baked["orm"],
        output=body_tres,
        normal_scale=0.42,
        triplanar=False,
    )

    # Rebind baked textures onto PlugBody for GLB export
    rebind_baked_material(
        plug_body,
        "Mat_IndustrialPlugBody",
        baked["albedo"],
        baked["normal"],
        baked["orm"],
        normal_scale=0.42,
    )

    # Export industrial_plug.glb (PlugBody + PlugLume)
    glb_path = PLUG_DIR / "industrial_plug.glb"
    export_godot_glb(glb_path, export_animations=False, apply_modifiers=True, only_selected=False)

    # Write asset_manifest.json (Godot coords: X, Z, -Y => width=dx, height=dz, length=dy)
    manifest = {
        "name": "industrial_plug",
        "glb": "assets/models/industrial_plug/industrial_plug.glb",
        "blend": "assets/models/industrial_plug/industrial_plug.blend",
        "material": "assets/models/industrial_plug/industrial_plug_body.tres",
        "objects": ["PlugBody", "PlugLume"],
        "uv_layers": len(plug_body.data.uv_layers),
        "tri_count": body_tris,
        "tri_count_total": body_tris + lume_tris,
        "dimensions_m": {
            "x": round(dx, 4),
            "y": round(dz, 4),
            "z": round(dy, 4),
        },
        "collision_hint": "BoxShape3D(0.14, 0.14, 0.24)",
        "normal_scale": 0.42,
    }
    manifest_path = PLUG_DIR / "asset_manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"[plug] Wrote manifest: {manifest_path}")

    # Build & bake tileable 2K matte ribbed vulcanized black rubber cable material
    build_and_bake_cable_material(size=2048)


if __name__ == "__main__":
    main()
