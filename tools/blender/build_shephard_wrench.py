#!/usr/bin/env python3
"""Procedural + orthographic-projected Shephard Wrench (ПАСТУХ МОДЕЛЬ 99) builder & animator.

Builds a game-ready 0.45 m Soviet pipe wrench in Blender 5.3 aligned 1:1 to the
orthographic side (`shephard_wrench_side_99.png`) and top (`shephard_wrench_top_raw.png`)
reference plates, bakes 2K Albedo + Normal + ORM textures, rigs a grip-pivoted
armature, authors 4 60 FPS Bezier combat animations (`idle`, `swing_light`,
`swing_heavy`, `hit_impact`), and exports a single Godot 4 GLB + manifest + `.tres`.
"""

from __future__ import annotations

import json
import math
import os
import sys
from pathlib import Path

import bmesh
import bpy
import mathutils
import numpy as np

REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO_ROOT / "tools" / "blender"))

from common.armature import (  # noqa: E402
    add_bone,
    create_action,
    create_armature,
    push_action_to_nla,
)
from common.exporter import clean_scene, export_godot_glb  # noqa: E402

ASSET_DIR = REPO_ROOT / "assets" / "models" / "shephard_wrench"
REF_DIR = ASSET_DIR / "references"
SIDE_REF_PATH = REF_DIR / "shephard_wrench_side_99.png"
TOP_REF_PATH = REF_DIR / "shephard_wrench_top_raw.png"

# Physical dimensions in meters (real heavy Soviet #2 pipe wrench)
WRENCH_LENGTH_M = 0.450
WRENCH_HEIGHT_M = 0.112  # Aspect 4.017 -> 0.450 / 4.017 = 0.112 m
GRIP_U_PIVOT = 0.79  # Normalized length fraction at wrapped grip center (0=jaw tip, 1=butt)
GRIP_V_PIVOT = 0.42  # Normalized height fraction at handle grip centerline (0=bottom, 1=top)

# Normalized side-plate bbox (measured from shephard_wrench_side_99.png, 943x257)
SIDE_W = 943.0
SIDE_H = 257.0
SIDE_X0, SIDE_X1 = 13.0, 937.0
SIDE_Y0, SIDE_Y1 = 19.0, 249.0  # PIL top-down y

# Normalized top-plate bbox (measured from shephard_wrench_top_raw.png, 943x148)
TOP_W = 943.0
TOP_H = 148.0
TOP_X0, TOP_X1 = 28.0, 925.0
TOP_Y0, TOP_Y1 = 32.0, 147.0


def uv_to_local(u: float, v: float, x_thick: float = 0.0) -> tuple[float, float, float]:
    """Convert normalized side-plate (u: 0=jaw..1=butt, v: 0=bottom..1=top) to Blender XYZ.

    Orientation for FPS viewmodel (export_yup=True -> Godot (X, Z, -Y)):
    - Grip pivot sits at (0, 0, 0)
    - Handle extends upward along +Z (u=0 jaw at +Z ~ +0.355m, u=1 butt at -Z ~ -0.095m)
    - Jaw hooks forward along +Y (Godot -Z forward; v=0 bottom jaw face -> +Y, v=1 spine -> -Y)
    - Broad stamped faces face -X (left, visible to player) and +X (right)
    """
    z = (GRIP_U_PIVOT - u) * WRENCH_LENGTH_M
    y = (GRIP_V_PIVOT - v) * WRENCH_HEIGHT_M
    return (x_thick, y, z)


def create_extruded_profile(
    name: str,
    uv_loop: list[tuple[float, float]],
    half_thickness: float,
    bevel_width: float = 0.0018,
    bevel_segments: int = 2,
) -> bpy.types.Object:
    """Create a solid beveled 3D part from a 2D (u, v) side profile loop."""
    mesh = bpy.data.meshes.new(f"{name}_Mesh")
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)

    bm = bmesh.new()
    front_verts = []
    back_verts = []
    for u, v in uv_loop:
        p_pos = uv_to_local(u, v, half_thickness)
        p_neg = uv_to_local(u, v, -half_thickness)
        front_verts.append(bm.verts.new(p_pos))
        back_verts.append(bm.verts.new(p_neg))

    bm.verts.ensure_lookup_table()
    # Cap faces (ensure outward normals via recalc)
    bm.faces.new(front_verts)
    bm.faces.new(list(reversed(back_verts)))

    n = len(uv_loop)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new([front_verts[i], front_verts[j], back_verts[j], back_verts[i]])

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    if bevel_width > 0.0:
        bmesh.ops.bevel(
            bm,
            geom=list(bm.edges),
            offset=bevel_width,
            segments=bevel_segments,
            profile=0.5,
            affect="EDGES",
            clamp_overlap=True,
        )

    bm.to_mesh(mesh)
    bm.free()
    return obj


def create_cylinder_between_uv(
    name: str,
    u0: float,
    v0: float,
    u1: float,
    v1: float,
    radius0: float,
    radius1: float | None = None,
    segments: int = 16,
    ribs: int = 0,
    rib_depth: float = 0.0014,
) -> bpy.types.Object:
    """Create a cylindrical or ribbed/threaded rod between two (u, v) points."""
    if radius1 is None:
        radius1 = radius0

    p0 = mathutils.Vector(uv_to_local(u0, v0, 0.0))
    p1 = mathutils.Vector(uv_to_local(u1, v1, 0.0))
    axis = p1 - p0
    length = axis.length
    direction = axis.normalized()

    mesh = bpy.data.meshes.new(f"{name}_Mesh")
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)

    bm = bmesh.new()
    rings = max(2, ribs * 2 + 2) if ribs > 0 else 2
    ring_verts: list[list[bmesh.types.BMVert]] = []

    # Build orthonormal frame around direction
    up_ref = mathutils.Vector((1.0, 0.0, 0.0))
    tangent = direction.cross(up_ref).normalized()
    bitangent = direction.cross(tangent).normalized()

    for r_idx in range(rings):
        t = r_idx / float(rings - 1)
        center = p0.lerp(p1, t)
        rad = radius0 * (1.0 - t) + radius1 * t
        if ribs > 0 and 0 < r_idx < rings - 1:
            if r_idx % 2 == 1:
                rad += rib_depth
            else:
                rad -= rib_depth * 0.45

        verts = []
        for s in range(segments):
            ang = 2.0 * math.pi * s / float(segments)
            offset = (tangent * math.cos(ang) + bitangent * math.sin(ang)) * rad
            verts.append(bm.verts.new(center + offset))
        ring_verts.append(verts)

    for r_idx in range(rings - 1):
        for s in range(segments):
            s_next = (s + 1) % segments
            bm.faces.new(
                [
                    ring_verts[r_idx][s],
                    ring_verts[r_idx][s_next],
                    ring_verts[r_idx + 1][s_next],
                    ring_verts[r_idx + 1][s],
                ]
            )

    bm.faces.new(list(reversed(ring_verts[0])))
    bm.faces.new(ring_verts[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    return obj


def create_x_cylinder(
    name: str,
    u: float,
    v: float,
    radius: float,
    half_width: float,
    segments: int = 14,
) -> bpy.types.Object:
    """Create a transverse pivot pin / rivet cylinder aligned along X."""
    center = mathutils.Vector(uv_to_local(u, v, 0.0))
    mesh = bpy.data.meshes.new(f"{name}_Mesh")
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)

    bm = bmesh.new()
    bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segments,
        radius1=radius,
        radius2=radius,
        depth=half_width * 2.0,
    )
    rot = mathutils.Matrix.Rotation(math.pi * 0.5, 4, "Y")
    bmesh.ops.transform(bm, matrix=rot, verts=bm.verts)
    bmesh.ops.translate(bm, vec=center, verts=bm.verts)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    return obj


def create_organic_wrap(
    name: str,
    u0: float,
    u1: float,
    v_center0: float,
    v_center1: float,
    rx0: float,
    ry0: float,
    rx1: float,
    ry1: float,
    rings: int = 12,
    segments: int = 16,
    wrinkle_amp: float = 0.0014,
    seed: float = 1.0,
) -> bpy.types.Object:
    """Create an organic cloth rag or layered electrical tape wrap around the handles."""
    mesh = bpy.data.meshes.new(f"{name}_Mesh")
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)

    bm = bmesh.new()
    ring_verts: list[list[bmesh.types.BMVert]] = []

    for r in range(rings):
        t = r / float(rings - 1)
        u = u0 * (1.0 - t) + u1 * t
        vc = v_center0 * (1.0 - t) + v_center1 * t
        rx = rx0 * (1.0 - t) + rx1 * t
        ry = ry0 * (1.0 - t) + ry1 * t
        # Soft end taper so wrap hugs handles cleanly
        edge_bulge = 1.0 - 0.12 * ((2.0 * t - 1.0) ** 4)
        base_pt = mathutils.Vector(uv_to_local(u, vc, 0.0))

        verts = []
        for s in range(segments):
            ang = 2.0 * math.pi * s / float(segments)
            wrinkle = wrinkle_amp * (
                math.sin(ang * 3.0 + t * 9.0 + seed) * 0.6
                + math.cos(ang * 5.0 - t * 14.0 + seed * 2.3) * 0.4
            )
            px = (rx * edge_bulge + wrinkle) * math.cos(ang)
            py = (ry * edge_bulge + wrinkle) * math.sin(ang)
            verts.append(bm.verts.new(base_pt + mathutils.Vector((px, py, 0.0))))
        ring_verts.append(verts)

    for r in range(rings - 1):
        for s in range(segments):
            sn = (s + 1) % segments
            bm.faces.new(
                [
                    ring_verts[r][s],
                    ring_verts[r][sn],
                    ring_verts[r + 1][sn],
                    ring_verts[r + 1][s],
                ]
            )

    bm.faces.new(list(reversed(ring_verts[0])))
    bm.faces.new(ring_verts[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    return obj


def create_wire_loop(
    name: str,
    u_start: float,
    u_end: float,
    v_center: float,
    rx: float,
    ry: float,
    wire_radius: float = 0.0012,
    segments: int = 18,
    cross_segs: int = 6,
) -> bpy.types.Object:
    """Create a diagonal thin iron wire strand wrapped tightly over the cloth grip."""
    mesh = bpy.data.meshes.new(f"{name}_Mesh")
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)

    bm = bmesh.new()
    pts: list[mathutils.Vector] = []
    for i in range(segments):
        t = i / float(segments)
        ang = 2.0 * math.pi * t
        u = u_start + (u_end - u_start) * (0.5 + 0.5 * math.sin(ang))
        base = mathutils.Vector(uv_to_local(u, v_center, 0.0))
        pts.append(base + mathutils.Vector((rx * math.cos(ang), ry * math.sin(ang), 0.0)))

    rings: list[list[bmesh.types.BMVert]] = []
    for i in range(segments):
        p_prev = pts[(i - 1) % segments]
        p_curr = pts[i]
        p_next = pts[(i + 1) % segments]
        tang = (p_next - p_prev).normalized()
        up = mathutils.Vector((0.0, 0.0, 1.0))
        if abs(tang.dot(up)) > 0.9:
            up = mathutils.Vector((1.0, 0.0, 0.0))
        n1 = tang.cross(up).normalized()
        n2 = tang.cross(n1).normalized()

        ring = []
        for c in range(cross_segs):
            a = 2.0 * math.pi * c / float(cross_segs)
            ring.append(bm.verts.new(p_curr + (n1 * math.cos(a) + n2 * math.sin(a)) * wire_radius))
        rings.append(ring)

    for i in range(segments):
        ni = (i + 1) % segments
        for c in range(cross_segs):
            nc = (c + 1) % cross_segs
            bm.faces.new([rings[i][c], rings[i][nc], rings[ni][nc], rings[ni][c]])

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    return obj


def build_wrench_geometry() -> bpy.types.Object:
    """Build all mechanical sub-parts aligned to the orthographic plates and join."""
    parts: list[bpy.types.Object] = []

    # 1. Upper curved hook jaw + main stamped medallion + tapered upper handle beam
    # Coordinates traced accurately in normalized (u: 0=left..1=right, v: 0=bottom..1=top)
    upper_jaw_handle_uv = [
        # Outer C-hook tip & curved back of jaw
        (0.055, 0.055),
        (0.025, 0.160),
        (0.005, 0.340),
        (0.008, 0.540),
        (0.028, 0.720),
        (0.062, 0.855),
        (0.110, 0.935),
        (0.165, 0.955),
        # Upper hinge hump & top spine of handle tapering toward butt
        (0.215, 0.990),
        (0.255, 0.975),
        (0.350, 0.920),
        (0.550, 0.820),
        (0.750, 0.700),
        (0.955, 0.560),
        (0.992, 0.515),
        (0.996, 0.445),
        (0.975, 0.395),
        # Bottom edge of upper handle returning to jaw cheek
        (0.750, 0.495),
        (0.550, 0.585),
        (0.380, 0.655),
        (0.355, 0.545),
        (0.320, 0.465),
        (0.240, 0.505),
        # Inner curved throat of upper hook jaw with serrated teeth steps
        (0.175, 0.560),
        (0.132, 0.540),
        (0.105, 0.465),
        (0.095, 0.380),
        (0.088, 0.340),
        (0.096, 0.305),
        (0.086, 0.265),
        (0.095, 0.225),
        (0.084, 0.185),
        (0.092, 0.145),
        (0.082, 0.105),
        (0.075, 0.060),
    ]
    parts.append(
        create_extruded_profile(
            "UpperJawHandle",
            upper_jaw_handle_uv,
            half_thickness=0.0115,
            bevel_width=0.0020,
            bevel_segments=2,
        )
    )

    # Raised cheek reinforcement around "ПАСТУХ МОДЕЛЬ 99" stamped oval
    jaw_medallion_uv = [
        (0.135, 0.655),
        (0.155, 0.855),
        (0.310, 0.775),
        (0.365, 0.530),
        (0.335, 0.475),
        (0.220, 0.545),
    ]
    parts.append(
        create_extruded_profile(
            "JawMedallion",
            jaw_medallion_uv,
            half_thickness=0.0142,
            bevel_width=0.0018,
            bevel_segments=2,
        )
    )

    # 2. Lower pivoting jaw + lower collar arm
    lower_jaw_uv = [
        (0.140, 0.015),
        (0.132, 0.085),
        (0.142, 0.125),
        (0.132, 0.165),
        (0.142, 0.205),
        (0.132, 0.245),
        (0.144, 0.295),
        (0.136, 0.350),
        (0.168, 0.435),
        (0.225, 0.465),
        (0.275, 0.380),
        (0.455, 0.370),
        (0.465, 0.155),
        (0.230, 0.145),
        (0.165, 0.025),
    ]
    parts.append(
        create_extruded_profile(
            "LowerJawBody",
            lower_jaw_uv,
            half_thickness=0.0128,
            bevel_width=0.0018,
            bevel_segments=2,
        )
    )

    # Lower jaw hinge pivot boss & rivet pin
    parts.append(
        create_x_cylinder(
            "PivotPin",
            u=0.214,
            v=0.335,
            radius=0.0125,
            half_width=0.0168,
            segments=14,
        )
    )
    parts.append(
        create_x_cylinder(
            "UpperLinkPin",
            u=0.228,
            v=0.925,
            radius=0.0085,
            half_width=0.0145,
            segments=12,
        )
    )

    # 3. Collar housing + Knurled adjustment nut (cylindrical with ribbed grip ring)
    parts.append(
        create_cylinder_between_uv(
            "NutCollar",
            u0=0.440,
            v0=0.265,
            u1=0.478,
            v1=0.265,
            radius0=0.0155,
            radius1=0.0165,
            segments=18,
            ribs=0,
        )
    )
    parts.append(
        create_cylinder_between_uv(
            "KnurledNut",
            u0=0.478,
            v0=0.265,
            u1=0.532,
            v1=0.265,
            radius0=0.0188,
            radius1=0.0188,
            segments=20,
            ribs=3,
            rib_depth=0.0012,
        )
    )

    # 4. Threaded adjustment screw rod (acme threads)
    parts.append(
        create_cylinder_between_uv(
            "ThreadedRod",
            u0=0.532,
            v0=0.265,
            u1=0.652,
            v1=0.265,
            radius0=0.0108,
            radius1=0.0105,
            segments=14,
            ribs=10,
            rib_depth=0.0018,
        )
    )

    # 5. Lower tail shaft continuing through grip to butt end
    lower_tail_uv = [
        (0.648, 0.215),
        (0.648, 0.315),
        (0.978, 0.345),
        (0.985, 0.260),
        (0.972, 0.225),
    ]
    parts.append(
        create_extruded_profile(
            "LowerTailBar",
            lower_tail_uv,
            half_thickness=0.0088,
            bevel_width=0.0014,
            bevel_segments=1,
        )
    )

    # 6. Organic cloth rag wrap around grip (station u=0.71..0.83)
    parts.append(
        create_organic_wrap(
            "ClothRagWrap",
            u0=0.708,
            u1=0.835,
            v_center0=0.435,
            v_center1=0.415,
            rx0=0.0165,
            ry0=0.0270,
            rx1=0.0158,
            ry1=0.0245,
            rings=10,
            segments=16,
            wrinkle_amp=0.0018,
            seed=1.7,
        )
    )

    # 7. Black electrical tape wrap around rear grip (station u=0.815..0.905)
    parts.append(
        create_organic_wrap(
            "BlackTapeWrap",
            u0=0.812,
            u1=0.905,
            v_center0=0.415,
            v_center1=0.400,
            rx0=0.0168,
            ry0=0.0248,
            rx1=0.0152,
            ry1=0.0222,
            rings=8,
            segments=16,
            wrinkle_amp=0.0009,
            seed=4.2,
        )
    )

    # 8. Four criss-crossed thin steel wire loops over cloth rag
    wire_specs = [
        (0.722, 0.768, 0.432, 0.0178, 0.0280),
        (0.768, 0.732, 0.428, 0.0176, 0.0276),
        (0.758, 0.808, 0.422, 0.0174, 0.0268),
        (0.802, 0.772, 0.418, 0.0172, 0.0262),
    ]
    for idx, (us, ue, vc, rx, ry) in enumerate(wire_specs):
        parts.append(
            create_wire_loop(
                f"GripWire_{idx}",
                u_start=us,
                u_end=ue,
                v_center=vc,
                rx=rx,
                ry=ry,
                wire_radius=0.0011,
                segments=16,
                cross_segs=5,
            )
        )

    # Join all parts into one clean mesh object
    bpy.ops.object.select_all(action="DESELECT")
    for p in parts:
        p.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()

    wrench = bpy.context.view_layer.objects.active
    wrench.name = "ShephardWrench"
    wrench.data.name = "ShephardWrench_Mesh"

    # Clean merge-by-distance + triangulate/decimate check to hit 2,500-3,500 tri budget
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=0.0004)
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")

    # Check tri count and decimate gently only if > 3,450 tris
    tri_count = sum(len(p.vertices) - 2 for p in wrench.data.polygons)
    print(f"[Wrench] Raw joined tri count: {tri_count}")
    if tri_count > 3450:
        ratio = 3200.0 / float(tri_count)
        dec = wrench.modifiers.new("DecimateBudget", "DECIMATE")
        dec.ratio = ratio
        bpy.ops.object.modifier_apply(modifier=dec.name)
        tri_count = sum(len(p.vertices) - 2 for p in wrench.data.polygons)
        print(f"[Wrench] Decimated tri count: {tri_count}")

    # Smooth shading with sharp edges preserved via angle
    bpy.ops.object.shade_smooth()
    if hasattr(wrench.data, "polygons"):
        for poly in wrench.data.polygons:
            poly.use_smooth = True

    return wrench


def unwrap_and_bake_textures(wrench: bpy.types.Object) -> tuple[Path, Path, Path]:
    """Smart-UV unwrap and bake 2K Albedo (dual-axis ortho projection), AO, Normal & ORM."""
    albedo_path = ASSET_DIR / "shephard_wrench_albedo.png"
    ao_path = ASSET_DIR / "shephard_wrench_ao_tmp.png"
    normal_path = ASSET_DIR / "shephard_wrench_normal.png"
    orm_path = ASSET_DIR / "shephard_wrench_orm.png"

    # Smart UV Project
    bpy.ops.object.select_all(action="DESELECT")
    wrench.select_set(True)
    bpy.context.view_layer.objects.active = wrench
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60.0), island_margin=0.008)
    bpy.ops.object.mode_set(mode="OBJECT")

    # Configure Cycles CPU bake (fast & deterministic in headless mode)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 16
    scene.cycles.use_denoising = False

    # Create temporary dual-axis orthographic projection shader for EMIT bake
    bake_mat = bpy.data.materials.new("WrenchBakeMat")
    bake_mat.use_nodes = True
    nt = bake_mat.node_tree
    nt.nodes.clear()

    out_node = nt.nodes.new("ShaderNodeOutputMaterial")
    emit_node = nt.nodes.new("ShaderNodeEmission")
    nt.links.new(emit_node.outputs["Emission"], out_node.inputs["Surface"])

    tex_coord = nt.nodes.new("ShaderNodeTexCoord")
    sep_xyz = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(tex_coord.outputs["Object"], sep_xyz.inputs["Vector"])

    # Compute normalized (u_wrench, v_wrench) from Object (Y, Z):
    # z = (GRIP_U_PIVOT - u) * WRENCH_LENGTH_M  => u = GRIP_U_PIVOT - z / WRENCH_LENGTH_M
    # y = (GRIP_V_PIVOT - v) * WRENCH_HEIGHT_M  => v = GRIP_V_PIVOT - y / WRENCH_HEIGHT_M
    # Map u in [0..1] -> side image X in [SIDE_X0/SIDE_W .. SIDE_X1/SIDE_W]
    # Map v in [0..1] -> side image Y (Blender bottom-up!) in [(SIDE_H-SIDE_Y1)/SIDE_H .. (SIDE_H-SIDE_Y0)/SIDE_H]
    side_u0 = SIDE_X0 / SIDE_W
    side_u1 = SIDE_X1 / SIDE_W
    side_v0 = (SIDE_H - SIDE_Y1) / SIDE_H
    side_v1 = (SIDE_H - SIDE_Y0) / SIDE_H

    # u_wrench
    z_div = nt.nodes.new("ShaderNodeMath")
    z_div.operation = "DIVIDE"
    z_div.inputs[1].default_value = WRENCH_LENGTH_M
    nt.links.new(sep_xyz.outputs["Z"], z_div.inputs[0])

    u_wr = nt.nodes.new("ShaderNodeMath")
    u_wr.operation = "SUBTRACT"
    u_wr.inputs[0].default_value = GRIP_U_PIVOT
    nt.links.new(z_div.outputs["Value"], u_wr.inputs[1])

    # v_wrench
    y_div = nt.nodes.new("ShaderNodeMath")
    y_div.operation = "DIVIDE"
    y_div.inputs[1].default_value = WRENCH_HEIGHT_M
    nt.links.new(sep_xyz.outputs["Y"], y_div.inputs[0])

    v_wr = nt.nodes.new("ShaderNodeMath")
    v_wr.operation = "SUBTRACT"
    v_wr.inputs[0].default_value = GRIP_V_PIVOT
    nt.links.new(y_div.outputs["Value"], v_wr.inputs[1])

    # Map u_wr -> side_img_u
    map_su = nt.nodes.new("ShaderNodeMapRange")
    map_su.clamp = True
    map_su.inputs["From Min"].default_value = 0.0
    map_su.inputs["From Max"].default_value = 1.0
    map_su.inputs["To Min"].default_value = side_u0
    map_su.inputs["To Max"].default_value = side_u1
    nt.links.new(u_wr.outputs["Value"], map_su.inputs["Value"])

    # Map v_wr -> side_img_v
    map_sv = nt.nodes.new("ShaderNodeMapRange")
    map_sv.clamp = True
    map_sv.inputs["From Min"].default_value = 0.0
    map_sv.inputs["From Max"].default_value = 1.0
    map_sv.inputs["To Min"].default_value = side_v0
    map_sv.inputs["To Max"].default_value = side_v1
    nt.links.new(v_wr.outputs["Value"], map_sv.inputs["Value"])

    comb_side = nt.nodes.new("ShaderNodeCombineXYZ")
    nt.links.new(map_su.outputs["Result"], comb_side.inputs["X"])
    nt.links.new(map_sv.outputs["Result"], comb_side.inputs["Y"])

    side_img = bpy.data.images.load(str(SIDE_REF_PATH))
    side_img.colorspace_settings.name = "sRGB"
    tex_side = nt.nodes.new("ShaderNodeTexImage")
    tex_side.image = side_img
    tex_side.extension = "EXTEND"
    nt.links.new(comb_side.outputs["Vector"], tex_side.inputs["Vector"])

    # Top/edge image mapping: u_wr -> top X, Object X in [-0.022..0.022] -> top Y
    top_u0 = TOP_X0 / TOP_W
    top_u1 = TOP_X1 / TOP_W
    top_v0 = (TOP_H - TOP_Y1) / TOP_H
    top_v1 = (TOP_H - TOP_Y0) / TOP_H

    map_tu = nt.nodes.new("ShaderNodeMapRange")
    map_tu.clamp = True
    map_tu.inputs["From Min"].default_value = 0.0
    map_tu.inputs["From Max"].default_value = 1.0
    map_tu.inputs["To Min"].default_value = top_u0
    map_tu.inputs["To Max"].default_value = top_u1
    nt.links.new(u_wr.outputs["Value"], map_tu.inputs["Value"])

    map_tv = nt.nodes.new("ShaderNodeMapRange")
    map_tv.clamp = True
    map_tv.inputs["From Min"].default_value = -0.020
    map_tv.inputs["From Max"].default_value = 0.020
    map_tv.inputs["To Min"].default_value = top_v0
    map_tv.inputs["To Max"].default_value = top_v1
    nt.links.new(sep_xyz.outputs["X"], map_tv.inputs["Value"])

    comb_top = nt.nodes.new("ShaderNodeCombineXYZ")
    nt.links.new(map_tu.outputs["Result"], comb_top.inputs["X"])
    nt.links.new(map_tv.outputs["Result"], comb_top.inputs["Y"])

    top_img = bpy.data.images.load(str(TOP_REF_PATH))
    top_img.colorspace_settings.name = "sRGB"
    tex_top = nt.nodes.new("ShaderNodeTexImage")
    tex_top.image = top_img
    tex_top.extension = "EXTEND"
    nt.links.new(comb_top.outputs["Vector"], tex_top.inputs["Vector"])

    # Blend side vs top by abs(Object Normal X)
    geom = nt.nodes.new("ShaderNodeNewGeometry")
    sep_n = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(geom.outputs["Normal"], sep_n.inputs["Vector"])

    abs_nx = nt.nodes.new("ShaderNodeMath")
    abs_nx.operation = "ABSOLUTE"
    nt.links.new(sep_n.outputs["X"], abs_nx.inputs[0])

    # Crisp transition around normal.x in [0.35..0.65]
    blend_fac = nt.nodes.new("ShaderNodeMapRange")
    blend_fac.clamp = True
    blend_fac.inputs["From Min"].default_value = 0.35
    blend_fac.inputs["From Max"].default_value = 0.65
    blend_fac.inputs["To Min"].default_value = 0.0
    blend_fac.inputs["To Max"].default_value = 1.0
    nt.links.new(abs_nx.outputs["Value"], blend_fac.inputs["Value"])

    mix_col = nt.nodes.new("ShaderNodeMix")
    mix_col.data_type = "RGBA"
    nt.links.new(blend_fac.outputs["Result"], mix_col.inputs["Factor"])
    nt.links.new(tex_top.outputs["Color"], mix_col.inputs[6])   # A = top/edge
    nt.links.new(tex_side.outputs["Color"], mix_col.inputs[7])  # B = side profile
    nt.links.new(mix_col.outputs[2], emit_node.inputs["Color"])

    # Bake target image (2048x2048)
    bake_img = bpy.data.images.new("BakeTargetAlbedo", width=2048, height=2048, alpha=False)
    bake_img.colorspace_settings.name = "sRGB"
    bake_target_node = nt.nodes.new("ShaderNodeTexImage")
    bake_target_node.image = bake_img
    nt.nodes.active = bake_target_node

    wrench.data.materials.clear()
    wrench.data.materials.append(bake_mat)

    # Bake Albedo (EMIT)
    print("[Wrench] Baking 2K Albedo (dual-axis ortho projection)...")
    bpy.ops.object.bake(type="EMIT", margin=8, use_clear=True)
    bake_img.filepath_raw = str(albedo_path)
    bake_img.file_format = "PNG"
    bake_img.save()

    # Bake Ambient Occlusion (2K)
    ao_img = bpy.data.images.new("BakeTargetAO", width=2048, height=2048, alpha=False)
    ao_img.colorspace_settings.name = "Non-Color"
    bake_target_node.image = ao_img
    nt.nodes.active = bake_target_node
    print("[Wrench] Baking 2K Ambient Occlusion...")
    bpy.ops.object.bake(type="AO", margin=8, use_clear=True)
    ao_img.filepath_raw = str(ao_path)
    ao_img.file_format = "PNG"
    ao_img.save()

    # Also bake an Object-Z mask (u_wrench in R channel) so ORM builder knows grip vs metal zones!
    zone_img = bpy.data.images.new("BakeTargetZone", width=2048, height=2048, alpha=False)
    zone_img.colorspace_settings.name = "Non-Color"
    bake_target_node.image = zone_img
    nt.nodes.active = bake_target_node
    nt.links.new(u_wr.outputs["Value"], emit_node.inputs["Color"])
    bpy.ops.object.bake(type="EMIT", margin=8, use_clear=True)
    zone_path = ASSET_DIR / "shephard_wrench_zone_tmp.png"
    zone_img.filepath_raw = str(zone_path)
    zone_img.file_format = "PNG"
    zone_img.save()

    # Post-process Albedo + AO + Zone into Normal + ORM in NumPy/PIL
    _build_normal_and_orm(albedo_path, ao_path, zone_path, normal_path, orm_path)

    # Clean temp files
    for tmp in (ao_path, zone_path):
        if tmp.exists():
            tmp.unlink()

    # Assign final clean Godot-ready PBR Principled material
    _assign_final_pbr_material(wrench, albedo_path, normal_path, orm_path)
    return albedo_path, normal_path, orm_path


def _load_image_np(path: Path) -> np.ndarray:
    """Load PNG via Blender API into (H, W, 3) float32 array in [0, 1]."""
    img = bpy.data.images.load(str(path), check_existing=False)
    w, h = img.size
    px = np.array(img.pixels[:], dtype=np.float32).reshape((h, w, 4))
    bpy.data.images.remove(img)
    return px[:, :, :3]


def _save_image_np(arr_rgb: np.ndarray, path: Path, is_srgb: bool = False) -> None:
    """Save (H, W, 3) float32 array in [0, 1] to PNG via Blender API."""
    h, w, _ = arr_rgb.shape
    rgba = np.ones((h, w, 4), dtype=np.float32)
    rgba[:, :, :3] = np.clip(arr_rgb, 0.0, 1.0)
    img = bpy.data.images.new(path.stem, width=w, height=h, alpha=False)
    img.colorspace_settings.name = "sRGB" if is_srgb else "Non-Color"
    img.pixels.foreach_set(rgba.ravel())
    img.filepath_raw = str(path)
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)


def _build_normal_and_orm(
    albedo_path: Path,
    ao_path: Path,
    zone_path: Path,
    normal_path: Path,
    orm_path: Path,
) -> None:
    """Derive micro-detail tangent Normal map and Godot ORM (R=AO, G=Rough, B=Metal)."""
    alb = _load_image_np(albedo_path)
    ao = _load_image_np(ao_path)[:, :, 0]
    u_zone = _load_image_np(zone_path)[:, :, 0]

    # Replace any leaked near-white background pixels (> 0.64 bright neutral) with dark rusty steel
    bright_neutral = (alb.mean(axis=2) > 0.64) & (
        (alb.max(axis=2) - alb.min(axis=2)) < 0.08
    )
    if np.any(bright_neutral):
        alb[bright_neutral] = np.array([0.16, 0.13, 0.11], dtype=np.float32)
        _save_image_np(alb, albedo_path, is_srgb=True)

    # Luminance for micro-detail normal map
    lum = 0.299 * alb[:, :, 0] + 0.587 * alb[:, :, 1] + 0.114 * alb[:, :, 2]
    gx = np.zeros_like(lum)
    gy = np.zeros_like(lum)
    gx[:, 1:-1] = (lum[:, 2:] - lum[:, :-2]) * 0.5
    gy[1:-1, :] = (lum[2:, :] - lum[:-2, :]) * 0.5

    strength = 2.6
    nx = -gx * strength
    ny = -gy * strength
    nz = np.ones_like(lum)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-8)
    n_rgb = np.stack(
        [(nx * inv_len) * 0.5 + 0.5, (ny * inv_len) * 0.5 + 0.5, (nz * inv_len) * 0.5 + 0.5],
        axis=2,
    )
    _save_image_np(n_rgb, normal_path, is_srgb=False)

    # Smart Roughness & Metallic from u_zone + warm rust heuristic
    rust_score = np.clip((alb[:, :, 0] - alb[:, :, 2] - 0.03) * 5.0, 0.0, 1.0)
    rag_mask = (u_zone >= 0.70) & (u_zone < 0.815)
    tape_mask = (u_zone >= 0.815) & (u_zone <= 0.91)

    rough = 0.46 + 0.36 * rust_score + (1.0 - lum) * 0.10
    metal = 0.82 - 0.55 * rust_score

    rough = np.where(rag_mask, 0.90, rough)
    metal = np.where(rag_mask, 0.0, metal)

    rough = np.where(tape_mask, 0.36, rough)
    metal = np.where(tape_mask, 0.0, metal)

    ao_clean = np.clip(0.35 + 0.65 * ao, 0.0, 1.0)
    orm_rgb = np.stack(
        [ao_clean, np.clip(rough, 0.18, 0.98), np.clip(metal, 0.0, 0.95)],
        axis=2,
    )
    _save_image_np(orm_rgb, orm_path, is_srgb=False)
    print(f"[Wrench] Saved 2K Albedo, Normal & ORM textures to {ASSET_DIR}")


def _assign_final_pbr_material(
    wrench: bpy.types.Object,
    albedo_path: Path,
    normal_path: Path,
    orm_path: Path,
) -> None:
    """Attach clean Principled BSDF wired to Albedo, ORM (R=AO, G=Rough, B=Metal), and Normal."""
    mat = bpy.data.materials.new("ShephardWrenchMat")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    # Albedo
    img_alb = bpy.data.images.load(str(albedo_path))
    img_alb.colorspace_settings.name = "sRGB"
    img_alb.pack()
    tex_alb = nt.nodes.new("ShaderNodeTexImage")
    tex_alb.image = img_alb
    nt.links.new(tex_alb.outputs["Color"], bsdf.inputs["Base Color"])

    # ORM
    img_orm = bpy.data.images.load(str(orm_path))
    img_orm.colorspace_settings.name = "Non-Color"
    img_orm.pack()
    tex_orm = nt.nodes.new("ShaderNodeTexImage")
    tex_orm.image = img_orm
    sep_orm = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(tex_orm.outputs["Color"], sep_orm.inputs["Color"])
    nt.links.new(sep_orm.outputs["Green"], bsdf.inputs["Roughness"])
    nt.links.new(sep_orm.outputs["Blue"], bsdf.inputs["Metallic"])

    # Normal
    img_nrm = bpy.data.images.load(str(normal_path))
    img_nrm.colorspace_settings.name = "Non-Color"
    img_nrm.pack()
    tex_nrm = nt.nodes.new("ShaderNodeTexImage")
    tex_nrm.image = img_nrm
    nrm_map = nt.nodes.new("ShaderNodeNormalMap")
    nrm_map.inputs["Strength"].default_value = 0.85
    nt.links.new(tex_nrm.outputs["Color"], nrm_map.inputs["Color"])
    nt.links.new(nrm_map.outputs["Normal"], bsdf.inputs["Normal"])

    wrench.data.materials.clear()
    wrench.data.materials.append(mat)


def _set_pose_key(
    pbone: bpy.types.PoseBone,
    frame: int,
    loc: tuple[float, float, float],
    rot_deg: tuple[float, float, float],
) -> None:
    """Insert location + Euler XYZ rotation keyframes on a pose bone."""
    pbone.rotation_mode = "XYZ"
    pbone.location = mathutils.Vector(loc)
    pbone.rotation_euler = mathutils.Euler(
        (math.radians(rot_deg[0]), math.radians(rot_deg[1]), math.radians(rot_deg[2])),
        "XYZ",
    )
    pbone.keyframe_insert(data_path="location", frame=frame)
    pbone.keyframe_insert(data_path="rotation_euler", frame=frame)


def _apply_bezier_ease(action: bpy.types.Action) -> None:
    """Force smooth BEZIER auto-clamped interpolation across all keyframes (Blender 5.x)."""
    # Blender 5.x layered actions expose fcurves via layers/strips/channelbags
    fcurves = []
    if hasattr(action, "fcurves") and action.fcurves:
        fcurves = list(action.fcurves)
    elif hasattr(action, "layers"):
        for layer in action.layers:
            for strip in layer.strips:
                if hasattr(strip, "channelbags"):
                    for bag in strip.channelbags:
                        fcurves.extend(bag.fcurves)
    for fc in fcurves:
        for kp in fc.keyframe_points:
            kp.interpolation = "BEZIER"
            kp.handle_left_type = "AUTO_CLAMPED"
            kp.handle_right_type = "AUTO_CLAMPED"


def rig_and_animate(wrench: bpy.types.Object) -> bpy.types.Object:
    """Rig wrench with single grip-pivot bone and author 4 60 FPS animations."""
    scene = bpy.context.scene
    scene.render.fps = 60

    arm_obj = create_armature("WrenchArmature")
    add_bone(
        arm_obj,
        bone_name="WrenchRoot",
        head=(0.0, 0.0, 0.0),
        tail=(0.0, 0.0, 0.22),
        use_deform=True,
    )
    bpy.ops.object.mode_set(mode="OBJECT")

    # Bind rigid 1.0 vertex group weights (zero rubbery bending)
    vg = wrench.vertex_groups.new(name="WrenchRoot")
    all_idx = [v.index for v in wrench.data.vertices]
    vg.add(all_idx, 1.0, "REPLACE")
    wrench.parent = arm_obj
    mod = wrench.modifiers.new("Armature", "ARMATURE")
    mod.object = arm_obj

    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="POSE")
    pbone = arm_obj.pose.bones["WrenchRoot"]

    # 1. idle (frames 0..119 loop, trimmed N-1 for zero seam hitch)
    act_idle = create_action(arm_obj, "idle")
    idle_keys = [
        (0, (0.0, 0.0, 0.0), (4.0, -6.0, 8.0)),
        (30, (0.004, 0.003, 0.007), (5.5, -4.5, 9.5)),
        (60, (0.0, 0.005, 0.002), (3.2, -7.2, 7.2)),
        (90, (-0.004, 0.002, -0.005), (4.8, -6.5, 6.8)),
        (119, (0.0, 0.0, 0.0), (4.0, -6.0, 8.0)),
    ]
    for f, loc, rot in idle_keys:
        _set_pose_key(pbone, f, loc, rot)
    _apply_bezier_ease(act_idle)
    push_action_to_nla(arm_obj, act_idle, "idle")

    # 2. swing_light (frames 0..28, ~0.47s diagonal right-to-left slash)
    act_light = create_action(arm_obj, "swing_light")
    light_keys = [
        (0, (0.0, 0.0, 0.0), (4.0, -6.0, 8.0)),
        # Windup right & back
        (5, (0.085, -0.065, 0.055), (-18.0, 26.0, -24.0)),
        # Explosive diagonal slash across center (impact apex at frame 11)
        (11, (-0.115, 0.140, -0.045), (58.0, -48.0, 42.0)),
        # Follow-through overshoot left & down
        (16, (-0.155, 0.095, -0.085), (72.0, -56.0, 52.0)),
        # Recovery settle back to guard
        (23, (-0.030, 0.015, -0.015), (14.0, -14.0, 14.0)),
        (28, (0.0, 0.0, 0.0), (4.0, -6.0, 8.0)),
    ]
    for f, loc, rot in light_keys:
        _set_pose_key(pbone, f, loc, rot)
    _apply_bezier_ease(act_light)
    push_action_to_nla(arm_obj, act_light, "swing_light")

    # 3. swing_heavy (frames 0..48, ~0.80s heavy overhead smash)
    act_heavy = create_action(arm_obj, "swing_heavy")
    heavy_keys = [
        (0, (0.0, 0.0, 0.0), (4.0, -6.0, 8.0)),
        # Heavy anticipation lift high overhead & cocked back
        (9, (0.040, -0.085, 0.125), (-48.0, 12.0, -14.0)),
        (14, (0.025, -0.115, 0.160), (-68.0, 16.0, -18.0)),
        # Explosive downward crush slam (impact apex at frame 20)
        (20, (-0.045, 0.185, -0.075), (78.0, -14.0, 16.0)),
        # Heavy momentum dip & slight rebound
        (26, (-0.055, 0.145, -0.135), (92.0, -18.0, 20.0)),
        (32, (-0.040, 0.095, -0.105), (68.0, -14.0, 15.0)),
        # Slow heavy lift back to ready
        (42, (-0.010, 0.020, -0.020), (14.0, -8.0, 10.0)),
        (48, (0.0, 0.0, 0.0), (4.0, -6.0, 8.0)),
    ]
    for f, loc, rot in heavy_keys:
        _set_pose_key(pbone, f, loc, rot)
    _apply_bezier_ease(act_heavy)
    push_action_to_nla(arm_obj, act_heavy, "swing_heavy")

    # 4. hit_impact (frames 0..18, ~0.30s solid hit recoil & wrist shock)
    act_hit = create_action(arm_obj, "hit_impact")
    hit_keys = [
        (0, (-0.060, 0.130, -0.040), (62.0, -28.0, 26.0)),
        # Instant sharp bounce backward off solid metal/enemy
        (3, (0.035, -0.065, 0.055), (-18.0, 14.0, -16.0)),
        # Secondary wrist shock tremor
        (7, (-0.012, 0.020, -0.010), (16.0, -12.0, 12.0)),
        (12, (0.008, -0.010, 0.008), (1.0, -4.0, 6.0)),
        (18, (0.0, 0.0, 0.0), (4.0, -6.0, 8.0)),
    ]
    for f, loc, rot in hit_keys:
        _set_pose_key(pbone, f, loc, rot)
    _apply_bezier_ease(act_hit)
    push_action_to_nla(arm_obj, act_hit, "hit_impact")

    # Reset active action so NLA strips export cleanly
    arm_obj.animation_data.action = None
    bpy.ops.object.mode_set(mode="OBJECT")
    return arm_obj


def write_manifest_and_tres(wrench: bpy.types.Object) -> None:
    """Write Godot 4 `asset_manifest.json` and `shephard_wrench.tres` material."""
    tri_count = sum(len(p.vertices) - 2 for p in wrench.data.polygons)
    dims = wrench.dimensions
    manifest = {
        "prop_slug": "shephard_wrench",
        "display_name": "Shephard Wrench (ПАСТУХ МОДЕЛЬ 99)",
        "generator": "blender_procedural_ortho_bake",
        "tri_count": tri_count,
        "uv_layers": len(wrench.data.uv_layers),
        "dimensions_m": {
            "x": round(float(dims.x), 4),
            "y": round(float(dims.z), 4),  # Godot Y = Blender Z
            "z": round(float(dims.y), 4),  # Godot Z = Blender Y
        },
        "target_layer": "Layer 2 Player (Viewmodel) / Layer 3 Interactive (Pickup)",
        "collision_hint": "BoxShape3D",
        "animations": ["idle", "swing_light", "swing_heavy", "hit_impact"],
        "textures": {
            "albedo": "shephard_wrench_albedo.png",
            "normal": "shephard_wrench_normal.png",
            "orm": "shephard_wrench_orm.png",
        },
    }
    manifest_path = ASSET_DIR / "asset_manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2), encoding="utf-8")

    tres_content = """[gd_resource type="ORMMaterial3D" load_steps=4 format=3]

[ext_resource type="Texture2D" path="res://assets/models/shephard_wrench/shephard_wrench_albedo.png" id="1_albedo"]
[ext_resource type="Texture2D" path="res://assets/models/shephard_wrench/shephard_wrench_orm.png" id="2_orm"]
[ext_resource type="Texture2D" path="res://assets/models/shephard_wrench/shephard_wrench_normal.png" id="3_normal"]

[resource]
resource_name = "ShephardWrenchMat"
albedo_texture = ExtResource("1_albedo")
orm_texture = ExtResource("2_orm")
normal_enabled = true
normal_scale = 0.85
normal_texture = ExtResource("3_normal")
"""
    (ASSET_DIR / "shephard_wrench.tres").write_text(tres_content, encoding="utf-8")
    print(f"[Wrench] Manifest & ORMMaterial3D written (tris={tri_count})")


def main() -> int:
    """Run full build, bake, rig, animate, and GLB export pipeline."""
    ASSET_DIR.mkdir(parents=True, exist_ok=True)
    clean_scene()

    wrench = build_wrench_geometry()
    unwrap_and_bake_textures(wrench)
    rig_and_animate(wrench)
    write_manifest_and_tres(wrench)

    glb_path = ASSET_DIR / "shephard_wrench.glb"
    export_godot_glb(
        glb_path,
        export_animations=True,
        apply_modifiers=False,  # Keep Armature modifier live for skinned GLB
        save_blend=True,
        export_morph=False,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
