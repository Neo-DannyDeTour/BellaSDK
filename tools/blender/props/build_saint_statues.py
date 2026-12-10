"""Headless Blender 5.3 generator for BellaSDK Gothic Saint Statues (3 variants).

Generates:
  - assets/models/saint_statues/saint_weathered.glb
  - assets/models/saint_statues/saint_decapitated.glb
  - assets/models/saint_statues/saint_destroyed.glb
  - assets/models/saint_statues/asset_manifest.json

Usage:
  /snap/bin/blender --background --python tools/blender/props/build_saint_statues.py
"""

from __future__ import annotations

import json
import math
import os
import random
import bpy
import bmesh
from mathutils import Euler, Matrix, Vector

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
OUT_DIR = os.path.join(REPO_ROOT, "assets", "models", "saint_statues")

STONE_STATUE_TEX = os.path.join(
    REPO_ROOT, "assets", "materials", "stone_wall_masonry", "textures"
)
STONE_PLINTH_TEX = os.path.join(
    REPO_ROOT, "assets", "materials", "rustic_fieldstone_wall", "textures"
)

TRI_BUDGET = 3500
TARGET_DECIMATE_TRIS = 3100


def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def deterministic_noise(x: float, y: float, z: float, seed: float = 0.0) -> float:
    """Deterministic multi-octave trig noise in [-1, 1] for stone weathering."""
    s1 = math.sin(x * 7.3 + y * 5.1 + z * 6.7 + seed) * math.cos(
        y * 8.9 - z * 4.3 + x * 3.7
    )
    s2 = math.sin(x * 19.1 - z * 15.7 + seed * 1.7) * math.cos(
        y * 17.3 + x * 13.1
    )
    s3 = math.sin((x + y + z) * 31.4 + seed * 2.3)
    return 0.55 * s1 + 0.30 * s2 + 0.15 * s3


def create_stone_material(
    name: str, tex_dir: str, prefix: str, tint: tuple[float, float, float]
) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = 0.88
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.25
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    albedo_path = os.path.join(tex_dir, f"{prefix}_albedo.png")
    rough_path = os.path.join(tex_dir, f"{prefix}_roughness.png")
    normal_path = os.path.join(tex_dir, f"{prefix}_normal.png")

    tex_coord = nt.nodes.new("ShaderNodeTexCoord")
    mapping = nt.nodes.new("ShaderNodeMapping")
    mapping.inputs["Scale"].default_value = (0.55, 0.55, 0.55)
    nt.links.new(tex_coord.outputs["UV"], mapping.inputs["Vector"])

    if os.path.isfile(albedo_path):
        img = bpy.data.images.load(albedo_path, check_existing=True)
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = img
        mix = nt.nodes.new("ShaderNodeMix")
        mix.data_type = "RGBA"
        mix.blend_type = "MULTIPLY"
        mix.inputs["Factor"].default_value = 0.45
        mix.inputs[7].default_value = (tint[0], tint[1], tint[2], 1.0)
        nt.links.new(mapping.outputs["Vector"], tex.inputs["Vector"])
        nt.links.new(tex.outputs["Color"], mix.inputs[6])
        nt.links.new(mix.outputs[2], bsdf.inputs["Base Color"])
    else:
        bsdf.inputs["Base Color"].default_value = (tint[0], tint[1], tint[2], 1.0)

    if os.path.isfile(rough_path):
        img_r = bpy.data.images.load(rough_path, check_existing=True)
        img_r.colorspace_settings.name = "Non-Color"
        tex_r = nt.nodes.new("ShaderNodeTexImage")
        tex_r.image = img_r
        nt.links.new(mapping.outputs["Vector"], tex_r.inputs["Vector"])
        nt.links.new(tex_r.outputs["Color"], bsdf.inputs["Roughness"])

    if os.path.isfile(normal_path):
        img_n = bpy.data.images.load(normal_path, check_existing=True)
        img_n.colorspace_settings.name = "Non-Color"
        tex_n = nt.nodes.new("ShaderNodeTexImage")
        tex_n.image = img_n
        nrm = nt.nodes.new("ShaderNodeNormalMap")
        nrm.inputs["Strength"].default_value = 0.55
        nt.links.new(mapping.outputs["Vector"], tex_n.inputs["Vector"])
        nt.links.new(tex_n.outputs["Color"], nrm.inputs["Color"])
        nt.links.new(nrm.outputs["Normal"], bsdf.inputs["Normal"])

    return mat


def add_chamfered_box_tier(
    bm: bmesh.types.BMesh,
    w: float,
    d: float,
    z0: float,
    z1: float,
    chamfer: float = 0.05,
    top_inset: float = 0.0,
    mat_idx: int = 1,
) -> list[bmesh.types.BMVert]:
    """Creates an octagonal chamfered stone tier between z0 and z1."""
    hw, hd = w * 0.5, d * 0.5
    c = min(chamfer, hw * 0.45, hd * 0.45)

    def ring_pts(rx: float, ry: float, rc: float) -> list[tuple[float, float]]:
        return [
            (rx - rc, -ry),
            (rx, -ry + rc),
            (rx, ry - rc),
            (rx - rc, ry),
            (-rx + rc, ry),
            (-rx, ry - rc),
            (-rx, -ry + rc),
            (-rx + rc, -ry),
        ]

    bot_pts = ring_pts(hw, hd, c)
    top_pts = ring_pts(hw - top_inset, hd - top_inset, max(0.01, c - top_inset * 0.5))

    bot_v = [bm.verts.new((x, y, z0)) for x, y in bot_pts]
    top_v = [bm.verts.new((x, y, z1)) for x, y in top_pts]

    n = len(bot_v)
    for i in range(n):
        nxt = (i + 1) % n
        f = bm.faces.new((bot_v[i], bot_v[nxt], top_v[nxt], top_v[i]))
        f.material_index = mat_idx

    f_bot = bm.faces.new(tuple(reversed(bot_v)))
    f_bot.material_index = mat_idx
    f_top = bm.faces.new(tuple(top_v))
    f_top.material_index = mat_idx
    return bot_v + top_v


def build_plinth(mat_idx: int = 1, damaged: bool = False) -> bpy.types.Object:
    """Builds a 0.58m tall carved gothic stone plinth."""
    bm = bmesh.new()

    # Base foot
    add_chamfered_box_tier(bm, 0.84, 0.84, 0.00, 0.11, chamfer=0.07, top_inset=0.02, mat_idx=mat_idx)
    # Lower molding step
    add_chamfered_box_tier(bm, 0.74, 0.74, 0.11, 0.18, chamfer=0.06, top_inset=0.04, mat_idx=mat_idx)
    # Central shaft
    add_chamfered_box_tier(bm, 0.62, 0.62, 0.18, 0.48, chamfer=0.05, top_inset=0.01, mat_idx=mat_idx)
    # Upper cornice flare
    add_chamfered_box_tier(bm, 0.72, 0.72, 0.48, 0.53, chamfer=0.06, top_inset=-0.02, mat_idx=mat_idx)
    # Top cap slab
    add_chamfered_box_tier(bm, 0.76, 0.76, 0.53, 0.58, chamfer=0.06, top_inset=0.015, mat_idx=mat_idx)

    # Subdivide shaft slightly for weathering/cracks
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for v in bm.verts:
        if v.co.z > 0.005:
            n = deterministic_noise(v.co.x, v.co.y, v.co.z, seed=1.3)
            v.co.x += n * 0.006
            v.co.y += n * 0.006
            if damaged and v.co.z > 0.42 and v.co.x > 0.12 and v.co.y < -0.05:
                # Chipped front-right corner on destroyed variant
                v.co.z -= 0.09 + abs(n) * 0.04
                v.co.x -= 0.08
                v.co.y += 0.07

    mesh = bpy.data.meshes.new("PlinthMesh")
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new("Plinth", mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def build_lofted_tube(
    bm: bmesh.types.BMesh,
    rings: list[list[Vector]],
    cap_bottom: bool = True,
    cap_top: bool = True,
    mat_idx: int = 0,
) -> None:
    """Lofts a closed tube through concentric vertex rings of equal length."""
    bm_rings: list[list[bmesh.types.BMVert]] = []
    for ring in rings:
        bm_rings.append([bm.verts.new(p) for p in ring])

    n_seg = len(bm_rings[0])
    for r_i in range(len(bm_rings) - 1):
        r0 = bm_rings[r_i]
        r1 = bm_rings[r_i + 1]
        for s in range(n_seg):
            sn = (s + 1) % n_seg
            f = bm.faces.new((r0[s], r0[sn], r1[sn], r1[s]))
            f.material_index = mat_idx

    if cap_bottom:
        f = bm.faces.new(tuple(reversed(bm_rings[0])))
        f.material_index = mat_idx
    if cap_top:
        f = bm.faces.new(tuple(bm_rings[-1]))
        f.material_index = mat_idx


def build_robe_body_mesh(
    z_base: float = 0.575,
    z_top: float = 1.97,
    stump_mode: bool = False,
    mat_idx: int = 0,
) -> bpy.types.Object:
    """Builds the sculpted monastic robed torso, drapery folds, mantle, sleeves, and staff."""
    bm = bmesh.new()

    # 1. Main monastic robe from hem (z_base) up to neck collar (z_top)
    n_seg = 24
    z_levels = (
        [0.575, 0.64, 0.74, 0.86, 0.98, 1.08]
        if stump_mode
        else [
            0.575, 0.65, 0.78, 0.92, 1.06, 1.20, 1.34, 1.42, 1.48,
            1.58, 1.70, 1.82, 1.90, 1.96,
        ]
    )

    rings: list[list[Vector]] = []
    for zi, z in enumerate(z_levels):
        t = (z - 0.575) / (1.96 - 0.575)  # 0 at hem, 1 at neck
        # Width (rx) and depth (ry) profile of a robed monastic figure
        if t < 0.60:
            # Hem flares out, tapering gently toward waist
            u = t / 0.60
            rx = 0.275 * (1.0 - 0.26 * u)
            ry = 0.235 * (1.0 - 0.25 * u)
        elif t < 0.88:
            # Waist to broad shoulders
            u = (t - 0.60) / 0.28
            rx = 0.203 + 0.048 * math.sin(u * math.pi * 0.72)
            ry = 0.176 + 0.015 * math.sin(u * math.pi * 0.7)
        else:
            # Shoulders curving sharply into neck collar
            u = (t - 0.88) / 0.12
            rx = 0.245 * (1.0 - 0.62 * (u ** 1.3))
            ry = 0.185 * (1.0 - 0.52 * (u ** 1.3))

        # Slight waist cincture pinch around z=1.42
        waist_pinch = 1.0 - 0.09 * math.exp(-((z - 1.42) / 0.045) ** 2)
        rx *= waist_pinch
        ry *= waist_pinch

        ring: list[Vector] = []
        for s in range(n_seg):
            ang = (2.0 * math.pi * s) / n_seg
            # Deep vertical drapery folds strongest below waist, softer near shoulders
            fold_amp = 0.022 * (1.0 - 0.55 * t) * waist_pinch
            fold = (
                math.sin(ang * 5.0 + 0.4 * math.sin(t * 3.0)) * 0.55
                + math.cos(ang * 8.0 - t * 1.4) * 0.30
                + math.sin(ang * 3.0 + 0.8) * 0.15
            )
            # Slight back hunch / gothic contrapposto posture
            y_shift = -0.02 * math.sin(t * math.pi)
            r_mod = 1.0 + (fold_amp / max(rx, 0.08)) * fold
            px = math.cos(ang) * rx * r_mod
            py = math.sin(ang) * ry * r_mod + y_shift
            pz = z
            # Weathering micro-chisel
            if zi > 0:
                w_noise = deterministic_noise(px, py, pz, seed=4.2)
                px += w_noise * 0.005
                py += w_noise * 0.005
            # If stump_mode, create jagged diagonal fracture at top ring
            if stump_mode and zi == len(z_levels) - 1:
                fracture_slope = 0.11 * math.cos(ang - 0.5) + 0.04 * math.sin(ang * 3.0)
                pz += fracture_slope + deterministic_noise(px * 2, py * 2, pz, seed=9.1) * 0.03
            ring.append(Vector((px, py, pz)))
        rings.append(ring)

    build_lofted_tube(bm, rings, cap_bottom=True, cap_top=True, mat_idx=mat_idx)

    # 2. Grounded stone boots/feet peeking out from front hem (-Y is front)
    for side in (-1.0, 1.0):
        boot_mat = Matrix.Translation((side * 0.105, -0.195, z_base + 0.038)) @ Matrix.Diagonal(
            (0.055, 0.095, 0.040, 1.0)
        )
        ret = bmesh.ops.create_icosphere(bm, subdivisions=2, radius=1.0, matrix=boot_mat)
        for v in ret["verts"]:
            if v.co.z < z_base:
                v.co.z = z_base
            for f in v.link_faces:
                f.material_index = mat_idx

    if not stump_mode:
        # 3. Shoulder mantle / cowl drape over upper chest & back
        mantle_rings: list[list[Vector]] = []
        m_levels = [1.66, 1.75, 1.84, 1.91, 1.96]
        for mi, mz in enumerate(m_levels):
            mt = mi / (len(m_levels) - 1)
            mrx = 0.245 * (1.0 - 0.52 * (mt ** 1.7))
            mry = 0.195 * (1.0 - 0.48 * (mt ** 1.7))
            mring: list[Vector] = []
            for s in range(18):
                ang = (2.0 * math.pi * s) / 18
                # Gentle scalloped lower hem of mantle
                dip = -0.028 * abs(math.sin(ang)) * (1.0 - mt)
                fold = 0.010 * math.sin(ang * 6.0) * (1.0 - mt * 0.5)
                px = math.cos(ang) * (mrx + fold)
                py = math.sin(ang) * (mry + fold) - 0.015
                pz = mz + dip
                mring.append(Vector((px, py, pz)))
            mantle_rings.append(mring)
        build_lofted_tube(bm, mantle_rings, cap_bottom=True, cap_top=True, mat_idx=mat_idx)

        # 4. Monastic sleeves & folded forearms across chest (-Y front)
        for side in (-1.0, 1.0):
            arm_pts = [
                (Vector((side * 0.22, -0.02, 1.80)), 0.082),
                (Vector((side * 0.24, -0.06, 1.65)), 0.088),
                (Vector((side * 0.20, -0.15, 1.54)), 0.080),
                (Vector((side * 0.11, -0.21, 1.57)), 0.064),
                (Vector((side * 0.03, -0.22, 1.60)), 0.052),
            ]
            arm_rings: list[list[Vector]] = []
            for idx, (center, rad) in enumerate(arm_pts):
                if idx < len(arm_pts) - 1:
                    tangent = (arm_pts[idx + 1][0] - center).normalized()
                else:
                    tangent = (center - arm_pts[idx - 1][0]).normalized()
                up = Vector((0, 0, 1)) if abs(tangent.z) < 0.9 else Vector((1, 0, 0))
                right = tangent.cross(up).normalized()
                normal = right.cross(tangent).normalized()
                aring: list[Vector] = []
                for s in range(10):
                    a = (2.0 * math.pi * s) / 10
                    # Hanging sleeve drape on lower side
                    drape = 1.35 if (math.sin(a) < 0 and idx in (1, 2)) else 1.0
                    p = center + right * (math.cos(a) * rad) + normal * (math.sin(a) * rad * drape)
                    aring.append(p)
                arm_rings.append(aring)
            build_lofted_tube(bm, arm_rings, cap_bottom=True, cap_top=True, mat_idx=mat_idx)

        # Clasped stone hands at chest center
        hand_mat = Matrix.Translation((0.0, -0.23, 1.60)) @ Matrix.Diagonal((0.075, 0.055, 0.065, 1.0))
        ret_h = bmesh.ops.create_icosphere(bm, subdivisions=2, radius=1.0, matrix=hand_mat)
        for v in ret_h["verts"]:
            for f in v.link_faces:
                f.material_index = mat_idx

        # 5. Rope cincture / belt around waist
        belt_rings: list[list[Vector]] = []
        for bz, brad in [(1.40, 0.212), (1.425, 0.222), (1.45, 0.212)]:
            bring: list[Vector] = []
            for s in range(18):
                a = (2.0 * math.pi * s) / 18
                bring.append(Vector((math.cos(a) * brad, math.sin(a) * brad * 0.88 - 0.015, bz)))
            belt_rings.append(bring)
        build_lofted_tube(bm, belt_rings, cap_bottom=True, cap_top=True, mat_idx=mat_idx)

        # 6. Chunky carved stone pastoral cross-staff held on right side
        staff_base = Vector((0.23, -0.17, z_base + 0.02))
        staff_top = Vector((0.18, -0.20, 2.24))
        staff_rings: list[list[Vector]] = []
        for i in range(6):
            ft = i / 5.0
            sc = staff_base.lerp(staff_top, ft)
            sr = 0.024 - 0.003 * ft
            sring = [
                sc + Vector((math.cos(2 * math.pi * s / 8) * sr, math.sin(2 * math.pi * s / 8) * sr, 0.0))
                for s in range(8)
            ]
            staff_rings.append(sring)
        build_lofted_tube(bm, staff_rings, cap_bottom=True, cap_top=True, mat_idx=mat_idx)

        # Gothic cross-bar near staff finial
        cbar_mat = Matrix.Translation((0.185, -0.20, 2.13)) @ Matrix.Diagonal((0.11, 0.024, 0.026, 1.0))
        ret_cb = bmesh.ops.create_cube(bm, size=2.0, matrix=cbar_mat)
        for v in ret_cb["verts"]:
            for f in v.link_faces:
                f.material_index = mat_idx

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new("RobeBodyMesh")
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new("RobeBody", mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def build_hooded_head_mesh(
    origin_z: float = 1.94,
    ragged_neck: bool = False,
    mat_idx: int = 0,
) -> bpy.types.Object:
    """Builds a sculpted gothic hooded saint head with facial structure & deep cowl.

    Local origin is at (0, 0, origin_z) so rotating/placing the severed head is clean.
    """
    bm = bmesh.new()

    # 1. Sculpted stone skull & face (facing -Y)
    head_center = Vector((0.0, -0.02, 0.21))
    ret_head = bmesh.ops.create_uvsphere(
        bm,
        u_segments=16,
        v_segments=12,
        radius=1.0,
        matrix=Matrix.Translation(head_center) @ Matrix.Diagonal((0.105, 0.120, 0.145, 1.0)),
    )
    for v in ret_head["verts"]:
        local = v.co - head_center
        # Sculpt brow ridge, nose bridge, recessed eyes, beard/jaw on -Y face
        if local.y < -0.02:
            # Nose bridge protruding at center front
            nose_mask = math.exp(-((local.x / 0.024) ** 2) - (((local.z - 0.005) / 0.040) ** 2))
            v.co.y -= 0.032 * nose_mask
            # Brow ridge
            brow_mask = math.exp(-((local.x / 0.075) ** 2) - (((local.z - 0.045) / 0.022) ** 2))
            v.co.y -= 0.018 * brow_mask
            # Recessed eye sockets
            for ex in (-0.038, 0.038):
                eye_mask = math.exp(-(((local.x - ex) / 0.022) ** 2) - (((local.z - 0.022) / 0.018) ** 2))
                v.co.y += 0.016 * eye_mask
            # Sculpted monastic beard tapering down chin
            if local.z < -0.035:
                beard_mask = math.exp(-((local.x / 0.065) ** 2))
                v.co.z -= 0.038 * beard_mask * ((-local.z - 0.035) / 0.11)
                v.co.y -= 0.015 * beard_mask
        # Subtle stone chisel weathering
        wn = deterministic_noise(v.co.x, v.co.y, v.co.z, seed=7.7)
        v.co += Vector((wn * 0.004, wn * 0.004, wn * 0.004))
        for f in v.link_faces:
            f.material_index = mat_idx

    # 2. Neck column / collar (ragged if severed)
    neck_rings: list[list[Vector]] = []
    for ni, (nz, nr) in enumerate([(0.0, 0.078), (0.045, 0.070), (0.10, 0.072)]):
        nring: list[Vector] = []
        for s in range(14):
            a = (2.0 * math.pi * s) / 14
            pz = nz
            rad = nr
            if ragged_neck and ni == 0:
                pz += 0.022 * math.sin(a * 3.0 + 0.7) + 0.014 * math.cos(a * 5.0)
                rad *= 1.0 + 0.08 * math.sin(a * 4.0)
            nring.append(Vector((math.cos(a) * rad, math.sin(a) * rad - 0.01, pz)))
        neck_rings.append(nring)
    build_lofted_tube(bm, neck_rings, cap_bottom=True, cap_top=True, mat_idx=mat_idx)

    # 3. Heavy Gothic Monastic Hood (open C-arch cowl framing the sculpted face)
    hood_rings: list[list[Vector]] = []
    # Profiles from neck collar up to pointed gothic apex at z=0.455
    h_specs = [
        (0.02, 0.145, 0.155, 0.020),
        (0.11, 0.162, 0.172, 0.025),
        (0.22, 0.160, 0.176, 0.022),
        (0.32, 0.138, 0.165, 0.028),
        (0.40, 0.085, 0.120, 0.048),
        (0.455, 0.018, 0.032, 0.075),
    ]
    for hi, (hz, hrx, hry, y_off) in enumerate(h_specs):
        hring: list[Vector] = []
        for s in range(18):
            a = (2.0 * math.pi * s) / 18
            px = math.cos(a) * hrx
            py = math.sin(a) * hry + y_off
            # Recess the front face opening (-Y) so the sculpted face & beard sit clearly visible
            if math.sin(a) < -0.25 and 0.06 < hz < 0.34:
                py = max(py, -0.045)
                px *= 1.06
            fold = 0.008 * math.sin(a * 5.0 + hi * 0.4)
            px += math.cos(a) * fold
            py += math.sin(a) * fold
            pz = hz
            if ragged_neck and hi == 0:
                pz += 0.024 * math.cos(a * 3.0 - 0.4)
            hring.append(Vector((px, py, pz)))
        hood_rings.append(hring)
    build_lofted_tube(bm, hood_rings, cap_bottom=True, cap_top=True, mat_idx=mat_idx)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new("HoodedHeadMesh")
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new("HoodedHead", mesh)
    obj.location = (0.0, 0.0, origin_z)
    bpy.context.collection.objects.link(obj)
    return obj


def build_ragged_neck_collar_cap(z_break: float = 1.96, mat_idx: int = 0) -> bpy.types.Object:
    """Adds a jagged fractured stone collar plug at the decapitated neck."""
    bm = bmesh.new()
    rings: list[list[Vector]] = []
    for i, (dz, rad) in enumerate([(-0.04, 0.135), (0.0, 0.115), (0.045, 0.078)]):
        ring: list[Vector] = []
        for s in range(14):
            a = (2.0 * math.pi * s) / 14
            jag = 0.025 * math.sin(a * 3.0 + 0.7) + 0.014 * math.cos(a * 5.0) if i == 2 else 0.0
            ring.append(Vector((math.cos(a) * rad, math.sin(a) * rad - 0.01, z_break + dz + jag)))
        rings.append(ring)
    build_lofted_tube(bm, rings, cap_bottom=True, cap_top=True, mat_idx=mat_idx)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new("RaggedCollarMesh")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new("RaggedCollar", mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def build_rubble_chunk(
    name: str,
    location: tuple[float, float, float],
    scale: tuple[float, float, float],
    rot_deg: tuple[float, float, float],
    seed: int,
    mat_idx: int = 0,
    subdiv: int = 2,
) -> bpy.types.Object:
    """Creates an angular fractured stone rubble chunk grounded at z=0."""
    rng = random.Random(seed)
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=1.0)

    # Angular fracture deformation
    for v in bm.verts:
        nx, ny, nz = v.co.x, v.co.y, v.co.z
        f = 0.78 + 0.42 * abs(deterministic_noise(nx * 1.4, ny * 1.4, nz * 1.4, seed=float(seed)))
        # Flatten occasional planes for chiseled stone facets
        if rng.random() < 0.25:
            f *= 0.85
        v.co.x *= scale[0] * f
        v.co.y *= scale[1] * f
        v.co.z *= scale[2] * f

    rot_mat = Euler([math.radians(a) for a in rot_deg], "XYZ").to_matrix().to_4x4()
    bmesh.ops.transform(bm, matrix=rot_mat, verts=bm.verts)

    # Ground minimum z to 0.0
    min_z = min(v.co.z for v in bm.verts)
    for v in bm.verts:
        v.co.z -= min_z
        v.co.x += location[0]
        v.co.y += location[1]
        v.co.z += location[2]

    for f in bm.faces:
        f.material_index = mat_idx

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name + "Mesh")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def build_broken_torso_chunk(
    location: tuple[float, float, float],
    rot_deg: tuple[float, float, float],
    mat_idx: int = 0,
) -> bpy.types.Object:
    """Builds a recognizable fractured draped torso/mantle chunk lying in rubble."""
    bm = bmesh.new()
    n_seg = 16
    rings: list[list[Vector]] = []
    for zi, (z, rx, ry) in enumerate([
        (0.0, 0.19, 0.15),
        (0.14, 0.21, 0.17),
        (0.28, 0.23, 0.18),
        (0.42, 0.20, 0.16),
        (0.52, 0.14, 0.12),
    ]):
        ring: list[Vector] = []
        for s in range(n_seg):
            a = (2.0 * math.pi * s) / n_seg
            fold = 0.018 * math.sin(a * 5.0)
            jag = 0.045 * math.sin(a * 2.0 + 0.6) if zi in (0, 4) else 0.0
            ring.append(Vector((math.cos(a) * (rx + fold), math.sin(a) * (ry + fold), z + jag)))
        rings.append(ring)
    build_lofted_tube(bm, rings, cap_bottom=True, cap_top=True, mat_idx=mat_idx)

    rot_mat = Euler([math.radians(a) for a in rot_deg], "XYZ").to_matrix().to_4x4()
    bmesh.ops.transform(bm, matrix=rot_mat, verts=bm.verts)
    min_z = min(v.co.z for v in bm.verts)
    for v in bm.verts:
        v.co.z -= min_z
        v.co.x += location[0]
        v.co.y += location[1]

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new("BrokenTorsoChunkMesh")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new("BrokenTorsoChunk", mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def box_project_uvs(obj: bpy.types.Object, scale: float = 0.9) -> None:
    """Applies clean triplanar box UV projection to every loop."""
    mesh = obj.data
    if not mesh.uv_layers:
        mesh.uv_layers.new(name="UVMap")
    uv_layer = mesh.uv_layers.active.data

    for poly in mesh.polygons:
        nx, ny, nz = abs(poly.normal.x), abs(poly.normal.y), abs(poly.normal.z)
        for loop_idx in poly.loop_indices:
            co = mesh.vertices[mesh.loops[loop_idx].vertex_index].co
            if nz >= nx and nz >= ny:
                u, v = co.x * scale, co.y * scale
            elif nx >= ny and nx >= nz:
                u, v = co.y * scale, co.z * scale
            else:
                u, v = co.x * scale, co.z * scale
            uv_layer[loop_idx].uv = (u, v)


def count_tris(obj: bpy.types.Object) -> int:
    mesh = obj.data
    mesh.calc_loop_triangles()
    return len(mesh.loop_triangles)


def join_and_finalize(
    objs: list[bpy.types.Object],
    final_name: str,
    mat_statue: bpy.types.Material,
    mat_plinth: bpy.types.Material,
) -> bpy.types.Object:
    """Joins parts, assigns materials, enforces <= TRI_BUDGET, and generates clean UVs."""
    for o in objs:
        o.data.materials.clear()
        o.data.materials.append(mat_statue)
        o.data.materials.append(mat_plinth)
        if o.name == "Plinth" or o.name in ("Rubble2", "Rubble4", "Rubble6"):
            for poly in o.data.polygons:
                poly.material_index = 1
        else:
            for poly in o.data.polygons:
                poly.material_index = 0

    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]

    # Apply transforms before join
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    if len(objs) > 1:
        bpy.ops.object.join()

    merged = bpy.context.view_layer.objects.active
    merged.name = final_name
    merged.data.name = final_name + "_Mesh"

    # Decimate if above target tri budget
    tris = count_tris(merged)
    if tris > TARGET_DECIMATE_TRIS:
        ratio = TARGET_DECIMATE_TRIS / float(tris)
        mod = merged.modifiers.new(name="Decimate", type="DECIMATE")
        mod.decimate_type = "COLLAPSE"
        mod.ratio = ratio
        mod.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=mod.name)

    # Flat/weighted shading: auto-smooth look via sharp edges > 48 deg or smooth on robe
    for poly in merged.data.polygons:
        poly.use_smooth = poly.material_index == 0

    box_project_uvs(merged, scale=0.85)

    # Ground check so min Z == 0.0
    min_z = min((merged.matrix_world @ v.co).z for v in merged.data.vertices)
    if abs(min_z) > 1e-4:
        for v in merged.data.vertices:
            v.co.z -= min_z

    return merged


def get_dimensions_m(obj: bpy.types.Object) -> list[float]:
    xs = [v.co.x for v in obj.data.vertices]
    ys = [v.co.y for v in obj.data.vertices]
    zs = [v.co.z for v in obj.data.vertices]
    # Godot Y-up mapping: (X, Z_blender, Y_blender) -> width, height, depth
    return [
        round(max(xs) - min(xs), 4),
        round(max(zs) - min(zs), 4),
        round(max(ys) - min(ys), 4),
    ]


def export_variant(
    slug: str,
    build_fn,
) -> dict:
    clear_scene()
    mat_statue = create_stone_material(
        "SaintStone", STONE_STATUE_TEX, "stone_wall_masonry", (0.78, 0.76, 0.72)
    )
    mat_plinth = create_stone_material(
        "PlinthStone", STONE_PLINTH_TEX, "rustic_fieldstone_wall", (0.68, 0.66, 0.62)
    )

    parts = build_fn()
    obj = join_and_finalize(parts, slug, mat_statue, mat_plinth)
    tris = count_tris(obj)
    dims = get_dimensions_m(obj)
    uv_count = len(obj.data.uv_layers)

    os.makedirs(OUT_DIR, exist_ok=True)
    glb_path = os.path.join(OUT_DIR, f"{slug}.glb")
    bpy.ops.export_scene.gltf(
        filepath=glb_path,
        export_format="GLB",
        export_apply=True,
        export_yup=True,
        export_texcoords=True,
        export_normals=True,
        export_materials="EXPORT",
    )

    print(
        f"[{slug}] exported -> {glb_path} | tris={tris} (budget {TRI_BUDGET}) "
        f"| uv_layers={uv_count} | dims_m(W,H,D)={dims}"
    )
    assert tris <= TRI_BUDGET, f"{slug} exceeded tri budget: {tris} > {TRI_BUDGET}"
    assert uv_count >= 1, f"{slug} missing UV layer"

    return {
        "prop_slug": slug,
        "tri_count": tris,
        "tri_budget": TRI_BUDGET,
        "uv_layers": uv_count,
        "dimensions_m": dims,
        "target_layer": "Layer 1 Environment",
        "collision_hint": "BoxShape3D",
        "generator": "procedural_bpy",
        "materials": [
            "res://assets/materials/stone_wall_masonry/stone_wall_masonry.tres",
            "res://assets/materials/rustic_fieldstone_wall/rustic_fieldstone_wall.tres",
        ],
        "mesh": f"res://assets/models/saint_statues/{slug}.glb",
        "scene": f"res://assets/models/saint_statues/{slug}.tscn",
    }


def variant_weathered() -> list[bpy.types.Object]:
    plinth = build_plinth(mat_idx=1, damaged=False)
    body = build_robe_body_mesh(z_base=0.575, z_top=1.96, stump_mode=False, mat_idx=0)
    head = build_hooded_head_mesh(origin_z=1.945, ragged_neck=False, mat_idx=0)
    return [plinth, body, head]


def variant_decapitated() -> list[bpy.types.Object]:
    plinth = build_plinth(mat_idx=1, damaged=False)
    body = build_robe_body_mesh(z_base=0.575, z_top=1.96, stump_mode=False, mat_idx=0)
    collar = build_ragged_neck_collar_cap(z_break=1.955, mat_idx=0)

    # Severed weathered head resting on ground beside plinth
    head = build_hooded_head_mesh(origin_z=0.0, ragged_neck=True, mat_idx=0)
    head.rotation_euler = Euler((math.radians(78.0), math.radians(18.0), math.radians(-38.0)), "XYZ")
    head.location = (0.64, -0.32, 0.135)
    # Apply rotation and snap bottom to z=0.0
    bpy.context.view_layer.update()
    min_z = min((head.matrix_world @ v.co).z for v in head.data.vertices)
    head.location.z -= min_z

    # Small broken stone collar chips around the fallen head
    chip1 = build_rubble_chunk("NeckChip1", (0.48, -0.44, 0.0), (0.07, 0.05, 0.04), (12, 35, 20), 101, mat_idx=0, subdiv=1)
    chip2 = build_rubble_chunk("NeckChip2", (0.76, -0.18, 0.0), (0.055, 0.045, 0.035), (40, 15, 65), 102, mat_idx=0, subdiv=1)
    return [plinth, body, collar, head, chip1, chip2]


def variant_destroyed() -> list[bpy.types.Object]:
    plinth = build_plinth(mat_idx=1, damaged=True)
    stump = build_robe_body_mesh(z_base=0.575, z_top=1.08, stump_mode=True, mat_idx=0)

    # Fractured upper torso lying on the left-front ground
    torso_chunk = build_broken_torso_chunk(location=(-0.62, -0.42, 0.0), rot_deg=(82.0, 15.0, 42.0), mat_idx=0)

    # Severed head chunk lying face-tilted on right-front ground
    head = build_hooded_head_mesh(origin_z=0.0, ragged_neck=True, mat_idx=0)
    head.rotation_euler = Euler((math.radians(108.0), math.radians(-24.0), math.radians(52.0)), "XYZ")
    head.location = (0.68, -0.34, 0.15)
    bpy.context.view_layer.update()
    min_z = min((head.matrix_world @ v.co).z for v in head.data.vertices)
    head.location.z -= min_z

    # Broken arm/staff rubble fragment in front
    arm_chunk = build_rubble_chunk("BrokenArmChunk", (0.20, -0.66, 0.0), (0.24, 0.09, 0.08), (8, 12, -25), 201, mat_idx=0, subdiv=2)

    # Scattered angular stone rubble chunks around the pedestal
    rubble_specs = [
        ("Rubble1", (-0.34, -0.64, 0.0), (0.14, 0.11, 0.08), (15, 22, 40), 202, 0),
        ("Rubble2", (0.54, -0.58, 0.0), (0.11, 0.09, 0.07), (30, -18, 70), 203, 1),
        ("Rubble3", (-0.72, 0.14, 0.0), (0.13, 0.10, 0.09), (12, 45, 110), 204, 0),
        ("Rubble4", (0.58, 0.36, 0.0), (0.12, 0.08, 0.06), (25, 10, -50), 205, 1),
        ("Rubble5", (-0.12, -0.78, 0.0), (0.09, 0.07, 0.05), (50, 30, 15), 206, 0),
        ("Rubble6", (0.38, -0.44, 0.0), (0.08, 0.06, 0.05), (18, -32, 85), 207, 1),
    ]
    rubble_objs = [
        build_rubble_chunk(n, loc, sc, rot, sd, mat_idx=mi, subdiv=1)
        for n, loc, sc, rot, sd, mi in rubble_specs
    ]
    return [plinth, stump, torso_chunk, head, arm_chunk] + rubble_objs


def main() -> None:
    variants = [
        export_variant("saint_weathered", variant_weathered),
        export_variant("saint_decapitated", variant_decapitated),
        export_variant("saint_destroyed", variant_destroyed),
    ]

    manifest = {
        "asset_pack": "saint_statues",
        "generator": "tools/blender/props/build_saint_statues.py",
        "target_layer": "Layer 1 Environment",
        "tri_budget": TRI_BUDGET,
        "uv_layers": 1,
        "collision_hint": "BoxShape3D",
        "variants": variants,
    }
    manifest_path = os.path.join(OUT_DIR, "asset_manifest.json")
    with open(manifest_path, "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)
        f.write("\n")
    print(f"Wrote manifest: {manifest_path}")


if __name__ == "__main__":
    main()
