#!/usr/bin/env python3
"""Procedural Blender 5.3 builder for the Post-Soviet Industrial Puzzle Socket.

Coordinate contract (Blender export_yup=True -> Godot (X, Z, -Y)):
- Wall plate: 0.28 m x 0.28 m (X in [-0.14, 0.14], Z in [-0.14, 0.14])
- Backplate flush against wall at Blender Y = 0.0 (Godot Z = 0.0)
- Housing protrudes toward Blender -Y (Y in [-0.11, 0.0] -> Godot Z in [0.0, 0.11])
- Short sealed bottom conduit gland collar: Z in [-0.17, -0.14] (0.03 m)

Two named mesh objects exported in puzzle_socket.glb:
1. SocketBody (~2,400-2,700 tris): cast-iron plate, recessed panel, 4 corner hex
   bolts in bosses, 6 side reinforcement ribs, bottom conduit gland collar,
   stepped circular shroud, Ø 0.145 m / depth 0.045 m bakelite bore, top key
   notch at (0.0, +0.056), and 3 tarnished brass contact sleeves.
2. BorderRingMesh (384 tris): beveled annular frosted lens ring with clockwise
   UV.x in [0, 1] (12 -> 3 -> 6 -> 9 -> 12 o'clock viewed from Godot +Z).

Usage:
    # Stage 1: build geometry, UVs, procedural material, save .blend
    blender --background --python tools/blender/props/build_puzzle_socket.py -- --stage build

    # Stage 2: bake 2K ORM textures via tools/blender/bake_pbr_orm.py

    # Stage 3: rebind baked textures onto SocketBody, export GLB + asset_manifest.json
    blender --background assets/models/puzzle_socket/puzzle_socket.blend \
        --python tools/blender/props/build_puzzle_socket.py -- --stage export
"""

from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path
from typing import List, Tuple

import bmesh
import bpy
from mathutils import Matrix, Vector

REPO_ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO_ROOT / "tools" / "blender"))

from common.exporter import clean_scene, export_godot_glb  # noqa: E402

OUT_DIR = REPO_ROOT / "assets" / "models" / "puzzle_socket"
BLEND_PATH = OUT_DIR / "puzzle_socket.blend"
GLB_PATH = OUT_DIR / "puzzle_socket.glb"
TEX_DIR = OUT_DIR / "textures"
MANIFEST_PATH = OUT_DIR / "asset_manifest.json"
TRES_PATH = OUT_DIR / "puzzle_socket_body.tres"

# Material mask encoding stored in SocketBody color attribute "mat_mask":
# R = cast iron gunmetal, G = dark bakelite bore, B = tarnished brass sleeves
MASK_IRON = (1.0, 0.0, 0.0, 1.0)
MASK_BAKELITE = (0.0, 1.0, 0.0, 1.0)
MASK_BRASS = (0.0, 0.0, 1.0, 1.0)

# Exact contact sleeve offsets in (X, Z) meters
SLEEVE_OFFSETS: List[Tuple[float, float]] = [
    (-0.024, 0.016),  # top-left
    (0.024, 0.016),   # top-right
    (0.0, -0.024),    # bottom-center ground
]

# Corner bolt offsets in (X, Z) meters
CORNER_OFFSETS: List[Tuple[float, float]] = [
    (-0.106, 0.106),
    (0.106, 0.106),
    (0.106, -0.106),
    (-0.106, -0.106),
]


def parse_args() -> argparse.Namespace:
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    parser = argparse.ArgumentParser(description="Build puzzle_socket Blender asset.")
    parser.add_argument(
        "--stage",
        choices=("build", "export"),
        default="build",
        help="build: generate geometry & save .blend; export: rebind baked textures & export GLB.",
    )
    parser.add_argument(
        "--normal-scale",
        type=float,
        default=0.42,
        help="Normal map strength recorded in baked GLB material (default: 0.42).",
    )
    return parser.parse_args(argv)


def _rounded_rect_loop(
    half_w: float,
    half_h: float,
    radius: float,
    corner_segs: int = 4,
) -> List[Tuple[float, float]]:
    """Return CCW 2D points (x, z) of a rounded rectangle."""
    r = min(radius, half_w * 0.9, half_h * 0.9)
    centers = [
        (half_w - r, half_h - r, 0.0),
        (-half_w + r, half_h - r, math.pi * 0.5),
        (-half_w + r, -half_h + r, math.pi),
        (half_w - r, -half_h + r, math.pi * 1.5),
    ]
    pts: List[Tuple[float, float]] = []
    for cx, cz, start_ang in centers:
        for i in range(corner_segs + 1):
            ang = start_ang + (math.pi * 0.5) * (i / corner_segs)
            pts.append((cx + r * math.cos(ang), cz + r * math.sin(ang)))
    return pts


def _tag_faces(faces: List[bmesh.types.BMFace], mask_layer, color: Tuple[float, float, float, float]) -> None:
    for f in faces:
        if f.is_valid:
            for loop in f.loops:
                loop[mask_layer] = color


def _add_extruded_rounded_plate(
    bm: bmesh.types.BMesh,
    mask_layer,
    half_w: float,
    half_h: float,
    radius: float,
    y_back: float,
    y_front: float,
    chamfer: float,
    corner_segs: int = 4,
    recess_half_w: float = 0.0,
    recess_half_h: float = 0.0,
    recess_radius: float = 0.0,
    recess_y: float = 0.0,
) -> None:
    """Build chamfered square backplate with optional recessed inner panel."""
    outer_pts = _rounded_rect_loop(half_w, half_h, radius, corner_segs=corner_segs)
    chamf_pts = _rounded_rect_loop(half_w - chamfer, half_h - chamfer, max(radius - chamfer, 0.002), corner_segs=corner_segs)
    n = len(outer_pts)

    ring_back = [bm.verts.new((x, y_back, z)) for x, z in outer_pts]
    ring_side_f = [bm.verts.new((x, y_front + chamfer, z)) for x, z in outer_pts]
    ring_front = [bm.verts.new((x, y_front, z)) for x, z in chamf_pts]

    created_faces: List[bmesh.types.BMFace] = []
    # Back cap (solid flush face at Y = 0.0)
    created_faces.append(bm.faces.new(ring_back))
    # Outer perimeter walls and front chamfer
    for i in range(n):
        j = (i + 1) % n
        created_faces.append(bm.faces.new((ring_back[j], ring_back[i], ring_side_f[i], ring_side_f[j])))
        created_faces.append(bm.faces.new((ring_side_f[j], ring_side_f[i], ring_front[i], ring_front[j])))

    if recess_half_w > 0.0:
        inner_top_pts = _rounded_rect_loop(recess_half_w, recess_half_h, recess_radius, corner_segs=corner_segs)
        inner_bot_pts = _rounded_rect_loop(
            recess_half_w - chamfer * 0.85,
            recess_half_h - chamfer * 0.85,
            max(recess_radius - chamfer * 0.85, 0.002),
            corner_segs=corner_segs,
        )
        ring_in_top = [bm.verts.new((x, y_front, z)) for x, z in inner_top_pts]
        ring_in_bot = [bm.verts.new((x, recess_y, z)) for x, z in inner_bot_pts]
        for i in range(n):
            j = (i + 1) % n
            created_faces.append(bm.faces.new((ring_front[j], ring_front[i], ring_in_top[i], ring_in_top[j])))
            created_faces.append(bm.faces.new((ring_in_top[j], ring_in_top[i], ring_in_bot[i], ring_in_bot[j])))
        created_faces.append(bm.faces.new(list(reversed(ring_in_bot))))
    else:
        created_faces.append(bm.faces.new(list(reversed(ring_front))))

    _tag_faces(created_faces, mask_layer, MASK_IRON)


def _add_lathe_y(
    bm: bmesh.types.BMesh,
    mask_layer,
    profile_ry: List[Tuple[float, float, Tuple[float, float, float, float]]],
    cx: float = 0.0,
    cz: float = 0.0,
    segs: int = 36,
    close_start_cap: bool = False,
    close_end_cap: bool = False,
    start_cap_color: Tuple[float, float, float, float] = MASK_IRON,
    end_cap_color: Tuple[float, float, float, float] = MASK_IRON,
) -> None:
    """Revolve a (radius, y, face_color) profile around the Y axis centered at (cx, cz)."""
    rings: List[List[bmesh.types.BMFace]] = []
    vert_rings: List[List[bpy.types.BMVert]] = []

    for r, y, _ in profile_ry:
        vring = []
        for s in range(segs):
            ang = 2.0 * math.pi * (s / segs)
            x = cx + r * math.sin(ang)
            z = cz + r * math.cos(ang)
            vring.append(bm.verts.new((x, y, z)))
        vert_rings.append(vring)

    for p_idx in range(len(profile_ry) - 1):
        r0 = vert_rings[p_idx]
        r1 = vert_rings[p_idx + 1]
        col = profile_ry[p_idx][2]
        seg_faces: List[bmesh.types.BMFace] = []
        for s in range(segs):
            sn = (s + 1) % segs
            f = bm.faces.new((r0[s], r0[sn], r1[sn], r1[s]))
            seg_faces.append(f)
        _tag_faces(seg_faces, mask_layer, col)
        rings.append(seg_faces)

    if close_start_cap:
        f_start = bm.faces.new(list(reversed(vert_rings[0])))
        _tag_faces([f_start], mask_layer, start_cap_color)
    if close_end_cap:
        f_end = bm.faces.new(vert_rings[-1])
        _tag_faces([f_end], mask_layer, end_cap_color)


def _add_beveled_box(
    bm: bmesh.types.BMesh,
    mask_layer,
    center: Tuple[float, float, float],
    size: Tuple[float, float, float],
    bevel_width: float,
    color: Tuple[float, float, float, float],
    bevel_segments: int = 2,
) -> None:
    """Create a chamfered rectangular block centered at center with extents size."""
    sx, sy, sz = size
    mat = Matrix.Translation(center) @ Matrix.Diagonal((sx, sy, sz, 1.0))
    ret = bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
    verts = ret["verts"]
    edges = list({e for v in verts for e in v.link_edges})
    bev = bmesh.ops.bevel(
        bm,
        geom=edges,
        offset=bevel_width,
        segments=bevel_segments,
        affect="EDGES",
        clamp_overlap=True,
    )
    faces = list({f for v in bev["verts"] for f in v.link_faces} | {f for v in verts if v.is_valid for f in v.link_faces})
    _tag_faces(faces, mask_layer, color)


def _add_lathe_z(
    bm: bmesh.types.BMesh,
    mask_layer,
    profile_rz: List[Tuple[float, float]],
    cx: float,
    cy: float,
    segs: int,
    color: Tuple[float, float, float, float],
    cap_bottom: bool = False,
    cap_top: bool = False,
    rot_offset: float = 0.0,
) -> None:
    """Revolve a (radius, z) profile around the Z axis centered at (cx, cy)."""
    vert_rings: List[List[bpy.types.BMVert]] = []
    for r, z in profile_rz:
        ring = []
        for s in range(segs):
            ang = rot_offset + 2.0 * math.pi * (s / segs)
            ring.append(bm.verts.new((cx + r * math.cos(ang), cy + r * math.sin(ang), z)))
        vert_rings.append(ring)

    faces: List[bmesh.types.BMFace] = []
    for i in range(len(vert_rings) - 1):
        r0 = vert_rings[i]
        r1 = vert_rings[i + 1]
        for s in range(segs):
            sn = (s + 1) % segs
            faces.append(bm.faces.new((r0[s], r0[sn], r1[sn], r1[s])))
    if cap_bottom:
        faces.append(bm.faces.new(list(reversed(vert_rings[0]))))
    if cap_top:
        faces.append(bm.faces.new(vert_rings[-1]))
    _tag_faces(faces, mask_layer, color)


def build_socket_body() -> bpy.types.Object:
    """Construct SocketBody mesh strictly within [-0.14, 0.14] x [-0.11, 0.0] x [-0.17, 0.14]."""
    bm = bmesh.new()
    mask_layer = bm.loops.layers.color.new("mat_mask")

    # 1. Chamfered square backplate (flush at Y=0.0, outer lip Y=-0.036, recessed panel Y=-0.028)
    _add_extruded_rounded_plate(
        bm,
        mask_layer,
        half_w=0.140,
        half_h=0.140,
        radius=0.028,
        y_back=0.0,
        y_front=-0.036,
        chamfer=0.004,
        corner_segs=4,
        recess_half_w=0.123,
        recess_half_h=0.123,
        recess_radius=0.020,
        recess_y=-0.028,
    )

    # 2. Four corner bosses + washers + chamfered hex bolts
    for cx, cz in CORNER_OFFSETS:
        # Boss collar rising from recessed corner floor
        boss_prof = [
            (0.020, -0.026, MASK_IRON),
            (0.019, -0.035, MASK_IRON),
            (0.016, -0.037, MASK_IRON),
            (0.012, -0.037, MASK_IRON),
            (0.011, -0.033, MASK_IRON),
        ]
        _add_lathe_y(bm, mask_layer, boss_prof, cx=cx, cz=cz, segs=12, close_end_cap=True, end_cap_color=MASK_IRON)
        # Hex bolt head + chamfered top
        bolt_prof = [
            (0.0096, -0.034, MASK_IRON),
            (0.0096, -0.0425, MASK_IRON),
            (0.0074, -0.0445, MASK_IRON),
        ]
        _add_lathe_y(bm, mask_layer, bolt_prof, cx=cx, cz=cz, segs=6, close_end_cap=True, end_cap_color=MASK_IRON)

    # 3. Side reinforcement ribs (3 horizontal ribs on left & right)
    for side in (-1.0, 1.0):
        for rz in (-0.022, 0.0, 0.022):
            _add_beveled_box(
                bm,
                mask_layer,
                center=(side * 0.118, -0.0335, rz),
                size=(0.030, 0.011, 0.010),
                bevel_width=0.0022,
                color=MASK_IRON,
                bevel_segments=1,
            )

    # 4. Short sealed bottom conduit gland collar (~0.030 m below Z=-0.14, capped)
    # Keep strictly in front of wall (Blender Y <= -0.001 -> Godot Z >= +0.001)
    gland_cx, gland_cy = 0.0, -0.0215
    # Upper cylindrical flange seated into bottom plate
    _add_lathe_z(
        bm,
        mask_layer,
        profile_rz=[(0.0205, -0.138), (0.0205, -0.146), (0.0185, -0.149)],
        cx=gland_cx,
        cy=gland_cy,
        segs=16,
        color=MASK_IRON,
        cap_bottom=False,
        cap_top=False,
    )
    # Hex gland nut
    _add_lathe_z(
        bm,
        mask_layer,
        profile_rz=[(0.0195, -0.148), (0.0195, -0.160), (0.0165, -0.162)],
        cx=gland_cx,
        cy=gland_cy,
        segs=6,
        color=MASK_IRON,
        cap_bottom=False,
        cap_top=False,
        rot_offset=math.pi / 6.0,
    )
    # Sealed capped bottom collar terminating at Z = -0.170
    _add_lathe_z(
        bm,
        mask_layer,
        profile_rz=[(0.0155, -0.161), (0.0155, -0.168), (0.0125, -0.170)],
        cx=gland_cx,
        cy=gland_cy,
        segs=16,
        color=MASK_IRON,
        cap_bottom=True,
        cap_top=False,
    )

    # 5. Stepped circular outer shroud + annular lens recess + deep receptacle bore
    # Exact bore spec: Ø 0.145 m (R=0.0725 m), depth 0.045 m (front Y=-0.110 -> floor Y=-0.065)
    # Lens ring seat: R_in=0.091, R_out=0.104, recessed floor at Y=-0.089
    shroud_profile: List[Tuple[float, float, Tuple[float, float, float, float]]] = [
        # Base mounting flange onto recessed panel
        (0.117, -0.026, MASK_IRON),
        (0.117, -0.036, MASK_IRON),
        (0.114, -0.040, MASK_IRON),
        # Outer cylindrical housing barrel (subtle draft taper)
        (0.112, -0.043, MASK_IRON),
        (0.109, -0.088, MASK_IRON),
        # Outer bezel lip framing the frosted lens ring
        (0.109, -0.098, MASK_IRON),
        (0.1065, -0.1025, MASK_IRON),
        (0.1045, -0.1025, MASK_IRON),
        # Outer wall of annular lens recess groove
        (0.1042, -0.0895, MASK_IRON),
        (0.0908, -0.0895, MASK_IRON),
        # Inner wall rising to front shroud rim (Y=-0.110 exact max protrusion)
        (0.0905, -0.1065, MASK_IRON),
        (0.0885, -0.1100, MASK_IRON),
        # Front face rim lip
        (0.0760, -0.1100, MASK_IRON),
        # Chamfered mouth into Ø 0.145 m bore (R = 0.0725 m)
        (0.0725, -0.1065, MASK_BAKELITE),
        # Deep bakelite cylindrical bore wall (0.045 m depth: -0.110 -> -0.065)
        (0.0725, -0.0650, MASK_BAKELITE),
    ]
    _add_lathe_y(
        bm,
        mask_layer,
        shroud_profile,
        cx=0.0,
        cz=0.0,
        segs=32,
        close_start_cap=False,
        close_end_cap=True,
        end_cap_color=MASK_BAKELITE,
    )

    # 6. Top alignment key notch/boss at exact (x=0.0, z=+0.056) + subtle top index pin
    _add_beveled_box(
        bm,
        mask_layer,
        center=(0.0, -0.076, 0.063),
        size=(0.014, 0.022, 0.014),
        bevel_width=0.0018,
        color=MASK_BAKELITE,
        bevel_segments=1,
    )
    # Recessed keyway guide slot visible on inner upper bore rim
    _add_beveled_box(
        bm,
        mask_layer,
        center=(0.0, -0.098, 0.0725),
        size=(0.010, 0.018, 0.006),
        bevel_width=0.001,
        color=MASK_BAKELITE,
        bevel_segments=1,
    )
    # Subtle alignment index dot above bore rim (capped flush at Y=-0.110 exact max protrusion)
    index_prof = [
        (0.0036, -0.1085, MASK_IRON),
        (0.0036, -0.1098, MASK_IRON),
        (0.0022, -0.1100, MASK_IRON),
    ]
    _add_lathe_y(bm, mask_layer, index_prof, cx=0.0, cz=0.0825, segs=8, close_end_cap=True, end_cap_color=MASK_IRON)

    # 7. Three recessed tarnished brass cylindrical contact sleeves
    # Exact (x, z): (-0.024, +0.016), (+0.024, +0.016), (0.0, -0.024)
    sleeve_prof: List[Tuple[float, float, Tuple[float, float, float, float]]] = [
        # Base mounting collar on bakelite floor (Y=-0.065)
        (0.0102, -0.064, MASK_BRASS),
        (0.0102, -0.069, MASK_BRASS),
        # Outer brass sleeve barrel protruding to Y=-0.093
        (0.0084, -0.070, MASK_BRASS),
        (0.0084, -0.0915, MASK_BRASS),
        # Rounded chamfered rim lip
        (0.0074, -0.0932, MASK_BRASS),
        (0.0058, -0.0932, MASK_BRASS),
        # Hollow inner contact bore
        (0.0049, -0.0915, MASK_BRASS),
        (0.0049, -0.068, MASK_BAKELITE),
    ]
    for sx, sz in SLEEVE_OFFSETS:
        _add_lathe_y(
            bm,
            mask_layer,
            sleeve_prof,
            cx=sx,
            cz=sz,
            segs=16,
            close_start_cap=False,
            close_end_cap=True,
            end_cap_color=MASK_BAKELITE,
        )

    # 1. Recalculate outward normals on CONNECTED manifold mesh FIRST,
    #    BEFORE split_edges turns flat faces into disconnected islands.
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    # 2. Split sharp creases (>42°) while preserving verified outward normals
    #    so flat backplate, hex bolt faces, and shroud rims never pillow-shade.
    sharp_edges = [
        e for e in bm.edges
        if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > math.radians(42.0)
    ]
    if sharp_edges:
        bmesh.ops.split_edges(bm, edges=sharp_edges)

    mesh = bpy.data.meshes.new("SocketBodyMesh")
    bm.to_mesh(mesh)
    bm.free()

    for poly in mesh.polygons:
        poly.use_smooth = True

    obj = bpy.data.objects.new("SocketBody", mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.location = (0.0, 0.0, 0.0)
    obj.rotation_euler = (0.0, 0.0, 0.0)
    obj.scale = (1.0, 1.0, 1.0)

    # Smart UV unwrap cleanly with zero overlaps
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66.0), island_margin=0.008, scale_to_bounds=True)
    bpy.ops.object.mode_set(mode="OBJECT")

    return obj


def build_border_ring_mesh() -> bpy.types.Object:
    """Build beveled annular frosted lens ring with CRITICAL clockwise UV.x in [0, 1].

    Viewing socket head-on from Godot +Z toward 0:
      - Godot +Y (Blender +Z) is 12 o'clock (theta = 0, UV.x = 0.0)
      - Godot +X (Blender +X) is 3 o'clock (theta = pi/2, UV.x = 0.25)
      - Godot -Y (Blender -Z) is 6 o'clock (theta = pi, UV.x = 0.50)
      - Godot -X (Blender -X) is 9 o'clock (theta = 3pi/2, UV.x = 0.75)
    Param: x = R * sin(theta), z = R * cos(theta).
    Radial UV.y: inner R=0.091 (0.0) -> outer R=0.104 (1.0).
    """
    radial_segs = 48
    # Profile (radius, y, uv_y) seated around Blender Y = -0.094 m
    profile: List[Tuple[float, float, float]] = [
        (0.0910, -0.0898, 0.00),
        (0.0926, -0.0956, 0.16),
        (0.0975, -0.0970, 0.50),
        (0.1024, -0.0956, 0.84),
        (0.1040, -0.0898, 1.00),
    ]

    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")

    # Duplicate seam vertices at theta = 2*pi so UV.x reaches 1.0 cleanly without wrapping back
    vert_cols: List[List[bpy.types.BMVert]] = []
    for i in range(radial_segs + 1):
        theta = 2.0 * math.pi * (i / radial_segs)
        st = math.sin(theta)
        ct = math.cos(theta)
        col = [bm.verts.new((r * st, y, r * ct)) for r, y, _ in profile]
        vert_cols.append(col)

    for i in range(radial_segs):
        u0 = i / radial_segs
        u1 = (i + 1) / radial_segs
        c0 = vert_cols[i]
        c1 = vert_cols[i + 1]
        for j in range(len(profile) - 1):
            v0 = profile[j][2]
            v1 = profile[j + 1][2]
            # Winding: (c0[j], c1[j], c1[j+1], c0[j+1]) -> normal points toward -Y (Godot +Z)
            face = bm.faces.new((c0[j], c1[j], c1[j + 1], c0[j + 1]))
            face.loops[0][uv_layer].uv = (u0, v0)
            face.loops[1][uv_layer].uv = (u1, v0)
            face.loops[2][uv_layer].uv = (u1, v1)
            face.loops[3][uv_layer].uv = (u0, v1)

    mesh = bpy.data.meshes.new("BorderRingMeshData")
    bm.to_mesh(mesh)
    bm.free()

    for poly in mesh.polygons:
        poly.use_smooth = True

    obj = bpy.data.objects.new("BorderRingMesh", mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.location = (0.0, 0.0, 0.0)
    obj.rotation_euler = (0.0, 0.0, 0.0)
    obj.scale = (1.0, 1.0, 1.0)
    return obj


def build_procedural_body_material() -> bpy.types.Material:
    """Author multi-frequency procedural Cycles shader for SocketBody.

    Blends 3 material classes using the mesh color attribute 'mat_mask':
      - R: Chipped weathered cast gunmetal iron (AO grime + Pointiness bare-steel edges)
      - G: Oxidized dark bakelite inner bore
      - B: Tarnished brass contact sleeves
    """
    mat = bpy.data.materials.new("PuzzleSocketBody_Proc")
    mat.use_nodes = True
    tree = mat.node_tree
    nodes = tree.nodes
    links = tree.links
    nodes.clear()

    out_node = nodes.new("ShaderNodeOutputMaterial")
    out_node.location = (1200, 0)
    bsdf = nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (880, 0)
    links.new(bsdf.outputs["BSDF"], out_node.inputs["Surface"])

    # Coordinates & mask attribute
    tex_coord = nodes.new("ShaderNodeTexCoord")
    tex_coord.location = (-1200, 0)

    attr = nodes.new("ShaderNodeAttribute")
    attr.attribute_name = "mat_mask"
    attr.location = (-1000, -480)
    sep_mask = nodes.new("ShaderNodeSeparateColor")
    sep_mask.location = (-780, -480)
    links.new(attr.outputs["Color"], sep_mask.inputs["Color"])

    # Geometry Pointiness & Ambient Occlusion for wear & crevice grime
    geom = nodes.new("ShaderNodeNewGeometry")
    geom.location = (-1000, 480)

    ao = nodes.new("ShaderNodeAmbientOcclusion")
    ao.samples = 8
    ao.inputs["Distance"].default_value = 0.035
    ao.location = (-1000, 260)

    # 3 spatial frequencies: macro grime, medium cast-iron pitting, micro brush/pores
    noise_macro = nodes.new("ShaderNodeTexNoise")
    noise_macro.location = (-950, 20)
    noise_macro.inputs["Scale"].default_value = 18.0
    noise_macro.inputs["Detail"].default_value = 4.0
    noise_macro.inputs["Roughness"].default_value = 0.6
    links.new(tex_coord.outputs["Object"], noise_macro.inputs["Vector"])

    noise_med = nodes.new("ShaderNodeTexNoise")
    noise_med.location = (-950, -180)
    noise_med.inputs["Scale"].default_value = 110.0
    noise_med.inputs["Detail"].default_value = 8.0
    noise_med.inputs["Roughness"].default_value = 0.68
    links.new(tex_coord.outputs["Object"], noise_med.inputs["Vector"])

    noise_micro = nodes.new("ShaderNodeTexNoise")
    noise_micro.location = (-950, -340)
    noise_micro.inputs["Scale"].default_value = 380.0
    noise_micro.inputs["Detail"].default_value = 6.0
    noise_micro.inputs["Roughness"].default_value = 0.72
    links.new(tex_coord.outputs["Object"], noise_micro.inputs["Vector"])

    # --- Cast Iron Gunmetal ---
    iron_ramp = nodes.new("ShaderNodeValToRGB")
    iron_ramp.location = (-600, 140)
    iron_ramp.color_ramp.elements[0].position = 0.25
    iron_ramp.color_ramp.elements[0].color = (0.090, 0.108, 0.128, 1.0)  # dark slate blue-gray
    iron_ramp.color_ramp.elements[1].position = 0.78
    iron_ramp.color_ramp.elements[1].color = (0.205, 0.228, 0.250, 1.0)  # weathered gunmetal
    links.new(noise_macro.outputs["Fac"], iron_ramp.inputs["Fac"])

    # Subtle bare-steel edge wear mask from Pointiness * medium noise
    point_ramp = nodes.new("ShaderNodeValToRGB")
    point_ramp.location = (-600, 480)
    point_ramp.color_ramp.elements[0].position = 0.506
    point_ramp.color_ramp.elements[0].color = (0.0, 0.0, 0.0, 1.0)
    point_ramp.color_ramp.elements[1].position = 0.548
    point_ramp.color_ramp.elements[1].color = (1.0, 1.0, 1.0, 1.0)
    links.new(geom.outputs["Pointiness"], point_ramp.inputs["Fac"])

    wear_mult = nodes.new("ShaderNodeMath")
    wear_mult.operation = "MULTIPLY"
    wear_mult.location = (-360, 420)
    links.new(point_ramp.outputs["Color"], wear_mult.inputs[0])
    links.new(noise_med.outputs["Fac"], wear_mult.inputs[1])

    iron_wear_mix = nodes.new("ShaderNodeMix")
    iron_wear_mix.data_type = "RGBA"
    iron_wear_mix.location = (-120, 260)
    iron_wear_mix.inputs["B"].default_value = (0.44, 0.46, 0.48, 1.0)  # bare steel edge chip
    links.new(wear_mult.outputs["Value"], iron_wear_mix.inputs["Factor"])
    links.new(iron_ramp.outputs["Color"], iron_wear_mix.inputs["A"])

    # Crevice grime darkening from AO
    iron_ao_mix = nodes.new("ShaderNodeMix")
    iron_ao_mix.data_type = "RGBA"
    iron_ao_mix.location = (120, 260)
    iron_ao_mix.inputs["A"].default_value = (0.065, 0.060, 0.056, 1.0)  # oily soot crevice
    links.new(ao.outputs["AO"], iron_ao_mix.inputs["Factor"])
    links.new(iron_wear_mix.outputs["Result"], iron_ao_mix.inputs["B"])

    iron_rough = nodes.new("ShaderNodeMapRange")
    iron_rough.location = (-120, -20)
    iron_rough.inputs["From Min"].default_value = 0.25
    iron_rough.inputs["From Max"].default_value = 0.78
    iron_rough.inputs["To Min"].default_value = 0.56
    iron_rough.inputs["To Max"].default_value = 0.78
    links.new(noise_micro.outputs["Fac"], iron_rough.inputs["Value"])

    iron_rough_wear = nodes.new("ShaderNodeMix")
    iron_rough_wear.data_type = "FLOAT"
    iron_rough_wear.location = (120, -20)
    iron_rough_wear.inputs["B"].default_value = 0.40
    links.new(wear_mult.outputs["Value"], iron_rough_wear.inputs["Factor"])
    links.new(iron_rough.outputs["Result"], iron_rough_wear.inputs["A"])

    iron_metal = nodes.new("ShaderNodeMapRange")
    iron_metal.location = (120, -220)
    iron_metal.inputs["From Min"].default_value = 0.0
    iron_metal.inputs["From Max"].default_value = 1.0
    iron_metal.inputs["To Min"].default_value = 0.72
    iron_metal.inputs["To Max"].default_value = 0.96
    links.new(wear_mult.outputs["Value"], iron_metal.inputs["Value"])

    # --- Dark Bakelite Bore ---
    bake_ramp = nodes.new("ShaderNodeValToRGB")
    bake_ramp.location = (-120, -400)
    bake_ramp.color_ramp.elements[0].position = 0.25
    bake_ramp.color_ramp.elements[0].color = (0.048, 0.046, 0.044, 1.0)
    bake_ramp.color_ramp.elements[1].position = 0.78
    bake_ramp.color_ramp.elements[1].color = (0.095, 0.090, 0.086, 1.0)
    links.new(noise_macro.outputs["Fac"], bake_ramp.inputs["Fac"])

    # --- Tarnished Brass Sleeves ---
    brass_ramp = nodes.new("ShaderNodeValToRGB")
    brass_ramp.location = (-120, -640)
    brass_ramp.color_ramp.elements[0].position = 0.25
    brass_ramp.color_ramp.elements[0].color = (0.42, 0.30, 0.12, 1.0)
    brass_ramp.color_ramp.elements[1].position = 0.78
    brass_ramp.color_ramp.elements[1].color = (0.76, 0.59, 0.24, 1.0)
    links.new(noise_med.outputs["Fac"], brass_ramp.inputs["Fac"])

    brass_rough = nodes.new("ShaderNodeMapRange")
    brass_rough.location = (-120, -860)
    brass_rough.inputs["From Min"].default_value = 0.25
    brass_rough.inputs["From Max"].default_value = 0.78
    brass_rough.inputs["To Min"].default_value = 0.34
    brass_rough.inputs["To Max"].default_value = 0.48
    links.new(noise_micro.outputs["Fac"], brass_rough.inputs["Value"])

    # --- Blend Iron -> Bakelite (G) -> Brass (B) ---
    col_ib = nodes.new("ShaderNodeMix")
    col_ib.data_type = "RGBA"
    col_ib.location = (420, 220)
    links.new(sep_mask.outputs["Green"], col_ib.inputs["Factor"])
    links.new(iron_ao_mix.outputs["Result"], col_ib.inputs["A"])
    links.new(bake_ramp.outputs["Color"], col_ib.inputs["B"])

    col_all = nodes.new("ShaderNodeMix")
    col_all.data_type = "RGBA"
    col_all.location = (640, 220)
    links.new(sep_mask.outputs["Blue"], col_all.inputs["Factor"])
    links.new(col_ib.outputs["Result"], col_all.inputs["A"])
    links.new(brass_ramp.outputs["Color"], col_all.inputs["B"])
    links.new(col_all.outputs["Result"], bsdf.inputs["Base Color"])

    rgh_ib = nodes.new("ShaderNodeMix")
    rgh_ib.data_type = "FLOAT"
    rgh_ib.location = (420, -40)
    rgh_ib.inputs["B"].default_value = 0.68
    links.new(sep_mask.outputs["Green"], rgh_ib.inputs["Factor"])
    links.new(iron_rough_wear.outputs["Result"], rgh_ib.inputs["A"])

    rgh_all = nodes.new("ShaderNodeMix")
    rgh_all.data_type = "FLOAT"
    rgh_all.location = (640, -40)
    links.new(sep_mask.outputs["Blue"], rgh_all.inputs["Factor"])
    links.new(rgh_ib.outputs["Result"], rgh_all.inputs["A"])
    links.new(brass_rough.outputs["Result"], rgh_all.inputs["B"])
    links.new(rgh_all.outputs["Result"], bsdf.inputs["Roughness"])

    met_ib = nodes.new("ShaderNodeMix")
    met_ib.data_type = "FLOAT"
    met_ib.location = (420, -240)
    met_ib.inputs["B"].default_value = 0.0
    links.new(sep_mask.outputs["Green"], met_ib.inputs["Factor"])
    links.new(iron_metal.outputs["Result"], met_ib.inputs["A"])

    met_all = nodes.new("ShaderNodeMix")
    met_all.data_type = "FLOAT"
    met_all.location = (640, -240)
    met_all.inputs["B"].default_value = 0.94
    links.new(sep_mask.outputs["Blue"], met_all.inputs["Factor"])
    links.new(met_ib.outputs["Result"], met_all.inputs["A"])
    links.new(met_all.outputs["Result"], bsdf.inputs["Metallic"])

    # Calibrated multi-scale bump (subtle cast-iron pitting, zero fried crunch)
    bump_mix = nodes.new("ShaderNodeMix")
    bump_mix.data_type = "FLOAT"
    bump_mix.location = (420, -460)
    bump_mix.inputs["Factor"].default_value = 0.35
    links.new(noise_med.outputs["Fac"], bump_mix.inputs["A"])
    links.new(noise_micro.outputs["Fac"], bump_mix.inputs["B"])

    bump = nodes.new("ShaderNodeBump")
    bump.location = (640, -460)
    bump.inputs["Strength"].default_value = 0.24
    bump.inputs["Distance"].default_value = 0.0025
    links.new(bump_mix.outputs["Result"], bump.inputs["Height"])
    links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])

    return mat


def build_border_ring_material() -> bpy.types.Material:
    """Neutral frosted lens placeholder material for BorderRingMesh (overridden in Godot)."""
    mat = bpy.data.materials.new("BorderRing_Frosted")
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (0.78, 0.80, 0.82, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.36
    bsdf.inputs["Metallic"].default_value = 0.0
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.55
    return mat


def build_baked_body_material(normal_scale: float) -> bpy.types.Material:
    """Create glTF-exportable PBR material bound to baked 2K Albedo/Normal/ORM maps."""
    albedo_path = TEX_DIR / "puzzle_socket_albedo.png"
    normal_path = TEX_DIR / "puzzle_socket_normal.png"
    orm_path = TEX_DIR / "puzzle_socket_orm.png"
    for p in (albedo_path, normal_path, orm_path):
        if not p.is_file():
            raise FileNotFoundError(f"Missing baked texture: {p}")

    mat = bpy.data.materials.new("PuzzleSocketBody_Baked")
    mat.use_nodes = True
    tree = mat.node_tree
    nodes = tree.nodes
    links = tree.links
    nodes.clear()

    out_node = nodes.new("ShaderNodeOutputMaterial")
    out_node.location = (600, 0)
    bsdf = nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (260, 0)
    links.new(bsdf.outputs["BSDF"], out_node.inputs["Surface"])

    tex_alb = nodes.new("ShaderNodeTexImage")
    tex_alb.location = (-280, 260)
    tex_alb.image = bpy.data.images.load(str(albedo_path), check_existing=False)
    tex_alb.image.colorspace_settings.name = "sRGB"
    links.new(tex_alb.outputs["Color"], bsdf.inputs["Base Color"])

    tex_orm = nodes.new("ShaderNodeTexImage")
    tex_orm.location = (-280, -20)
    tex_orm.image = bpy.data.images.load(str(orm_path), check_existing=False)
    tex_orm.image.colorspace_settings.name = "Non-Color"
    sep = nodes.new("ShaderNodeSeparateColor")
    sep.location = (0, -20)
    links.new(tex_orm.outputs["Color"], sep.inputs["Color"])
    links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
    links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])

    tex_nrm = nodes.new("ShaderNodeTexImage")
    tex_nrm.location = (-280, -320)
    tex_nrm.image = bpy.data.images.load(str(normal_path), check_existing=False)
    tex_nrm.image.colorspace_settings.name = "Non-Color"
    nrm_map = nodes.new("ShaderNodeNormalMap")
    nrm_map.location = (0, -320)
    nrm_map.inputs["Strength"].default_value = normal_scale
    links.new(tex_nrm.outputs["Color"], nrm_map.inputs["Color"])
    links.new(nrm_map.outputs["Normal"], bsdf.inputs["Normal"])

    return mat


def _mesh_tri_count(obj: bpy.types.Object) -> int:
    obj.data.calc_loop_triangles()
    return len(obj.data.loop_triangles)


def _godot_bounds(objs: List[bpy.types.Object]) -> Tuple[List[float], List[float], List[float]]:
    """Return (min_xyz, max_xyz, dimensions_xyz) in Godot Y-up coordinates (X, Z, -Y)."""
    gmin = [float("inf"), float("inf"), float("inf")]
    gmax = [float("-inf"), float("-inf"), float("-inf")]
    for obj in objs:
        for corner in obj.bound_box:
            bw = obj.matrix_world @ Vector(corner)
            gx, gy, gz = bw.x, bw.z, -bw.y
            gmin = [min(gmin[0], gx), min(gmin[1], gy), min(gmin[2], gz)]
            gmax = [max(gmax[0], gx), max(gmax[1], gy), max(gmax[2], gz)]
    dims = [round(gmax[i] - gmin[i], 4) for i in range(3)]
    return [round(v, 4) for v in gmin], [round(v, 4) for v in gmax], dims


def stage_build() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    TEX_DIR.mkdir(parents=True, exist_ok=True)
    clean_scene()

    body = build_socket_body()
    ring = build_border_ring_mesh()

    body_mat = build_procedural_body_material()
    ring_mat = build_border_ring_material()
    body.data.materials.append(body_mat)
    ring.data.materials.append(ring_mat)
    # Hide BorderRingMesh during Cycles bake so it does not occlude the shroud groove
    ring.hide_render = True

    body_tris = _mesh_tri_count(body)
    ring_tris = _mesh_tri_count(ring)
    gmin, gmax, gdims = _godot_bounds([body, ring])

    # Verify BorderRingMesh clockwise UV.x at 12, 3, 6, 9 o'clock (in Godot coords)
    uv_layer = ring.data.uv_layers.active.data
    ring_samples = {}
    for poly in ring.data.polygons:
        for li in poly.loop_indices:
            v = ring.data.vertices[ring.data.loops[li].vertex_index].co
            uv = uv_layer[li].uv
            if abs(uv.y - 0.5) < 0.05:
                ang_deg = round((math.degrees(math.atan2(v.x, v.z)) + 360.0) % 360.0)
                if ang_deg in (0, 90, 180, 270):
                    ring_samples.setdefault(ang_deg, []).append(round(uv.x, 3))
    print(f"[build_puzzle_socket] BorderRingMesh UV.x check (deg -> u): {dict(sorted(ring_samples.items()))}")

    print(f"[build_puzzle_socket] SocketBody tris: {body_tris}")
    print(f"[build_puzzle_socket] BorderRingMesh tris: {ring_tris}")
    print(f"[build_puzzle_socket] Godot bounds min={gmin}, max={gmax}, dims={gdims}")

    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND_PATH))
    print(f"[build_puzzle_socket] Saved: {BLEND_PATH}")


def stage_export(normal_scale: float) -> None:
    body = bpy.data.objects.get("SocketBody")
    ring = bpy.data.objects.get("BorderRingMesh")
    if body is None or ring is None:
        raise RuntimeError("Expected SocketBody and BorderRingMesh in .blend file.")
    # Restore BorderRingMesh visibility for GLB export
    ring.hide_render = False
    ring.hide_viewport = False

    baked_mat = build_baked_body_material(normal_scale=normal_scale)
    body.data.materials.clear()
    body.data.materials.append(baked_mat)

    # Save exported GLB with zero animations
    export_godot_glb(GLB_PATH, export_animations=False, apply_modifiers=True, only_selected=False, save_blend=False)

    body_tris = _mesh_tri_count(body)
    ring_tris = _mesh_tri_count(ring)
    _, _, gdims = _godot_bounds([body, ring])

    manifest = {
        "slug": "puzzle_socket",
        "glb_path": "res://assets/models/puzzle_socket/puzzle_socket.glb",
        "material_tres": "res://assets/models/puzzle_socket/puzzle_socket_body.tres",
        "textures": {
            "albedo": "res://assets/models/puzzle_socket/textures/puzzle_socket_albedo.png",
            "normal": "res://assets/models/puzzle_socket/textures/puzzle_socket_normal.png",
            "orm": "res://assets/models/puzzle_socket/textures/puzzle_socket_orm.png",
        },
        "uv_layers": max(len(body.data.uv_layers), 1),
        "meshes": {
            "SocketBody": {"tri_count": body_tris, "uv_layers": len(body.data.uv_layers)},
            "BorderRingMesh": {"tri_count": ring_tris, "uv_layers": len(ring.data.uv_layers)},
        },
        "tri_count": body_tris + ring_tris,
        "dimensions_m": gdims,
        "collision_hint": "BoxShape3D(0.28, 0.28, 0.11)",
        "normal_scale": normal_scale,
        "facing_godot": "+Z",
        "wall_flush_z": 0.0,
    }
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"[build_puzzle_socket] Wrote manifest: {MANIFEST_PATH}")
    print(f"[build_puzzle_socket] Export complete: SocketBody={body_tris} tris, BorderRingMesh={ring_tris} tris, dims={gdims}")


def main() -> None:
    args = parse_args()
    if args.stage == "build":
        stage_build()
    else:
        stage_export(normal_scale=args.normal_scale)


if __name__ == "__main__":
    main()
