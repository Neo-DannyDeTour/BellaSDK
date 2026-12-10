"""Procedural Blender generator for Industrial Gothic Architectural Kit.

Generates 12 modular Layer-1 architectural assets matching reference sheets:
1. Arches (open + closed blind-arch niche)
2. Industrial 3m welded-grid fence (panel, chamfered gate, heavy post)
3. Detailed flanged industrial tubes + piggyback conduit (2m, 4m, 90° elbow, T-junction, hanger)
4. Ceiling circular oculus skylight shaft + removable ribbed wrought-iron glass dome
"""

from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

BLENDER_TOOLS_DIR: Path = Path(__file__).resolve().parents[1]
if str(BLENDER_TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(BLENDER_TOOLS_DIR))

from common.exporter import clean_scene, export_godot_glb  # noqa: E402
from common.garage_pbr import (  # noqa: E402
    apply_metric_box_uv,
    load_project_pbr,
)
from common.materials import create_pbr_material  # noqa: E402

REPO_ROOT: Path = Path(__file__).resolve().parents[3]
OUTPUT_ROOT: Path = REPO_ROOT / "assets" / "models" / "industrial_gothic_kit"

# Role -> (slug, metallic_fb, roughness_fb)
KIT_MATERIALS: dict[str, tuple[str, float, float]] = {
    "stone_wall": ("stone_wall_masonry", 0.0, 0.88),
    "stone_trim": ("rustic_fieldstone_wall", 0.0, 0.85),
    "rusted_steel": ("rusted_steel", 0.82, 0.58),
    "wrought_iron": ("gothic_wrought_metal", 0.88, 0.45),
    "fence_metal": ("fence_door_metal", 0.85, 0.48),
    "conduit_metal": ("painted_industrial_metal", 0.72, 0.52),
}


def get_mat(role: str) -> bpy.types.Material:
    """Return a cached BellaSDK PBR material for the given role."""
    mat_name = f"M_igk_{role}"
    existing = bpy.data.materials.get(mat_name)
    if existing is not None:
        return existing
    if role == "grimy_glass":
        mat = create_pbr_material(
            name=mat_name,
            base_color=(0.46, 0.54, 0.60, 0.40),
            metallic=0.05,
            roughness=0.24,
        )
        if mat.use_nodes:
            bsdf = mat.node_tree.nodes.get("Principled BSDF")
            if bsdf is not None and "Alpha" in bsdf.inputs:
                bsdf.inputs["Alpha"].default_value = 0.40
        mat.blend_method = "BLEND" if hasattr(mat, "blend_method") else "OPAQUE"
        return mat
    slug, met_fb, rough_fb = KIT_MATERIALS[role]
    return load_project_pbr(
        slug=slug,
        mat_name=mat_name,
        metallic_fallback=met_fb,
        roughness_fallback=rough_fb,
    )


def set_smooth_by_angle(obj: bpy.types.Object, angle_deg: float = 38.0) -> None:
    """Smooth shallow angles and add EdgeSplit for crisp hard-surface shading."""
    if obj.type != "MESH" or obj.data is None:
        return
    for poly in obj.data.polygons:
        poly.use_smooth = True
    mod = obj.modifiers.new(name="EdgeSplit", type="EDGE_SPLIT")
    mod.split_angle = math.radians(angle_deg)
    mod.use_edge_angle = True


def _bm_to_obj(
    bm: bmesh.types.BMesh,
    name: str,
    mat: bpy.types.Material,
    smooth_angle: float | None = 38.0,
) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(mat)
    if smooth_angle is not None:
        set_smooth_by_angle(obj, smooth_angle)
    return obj


def _add_box(
    bm: bmesh.types.BMesh,
    size: tuple[float, float, float],
    center: tuple[float, float, float] = (0.0, 0.0, 0.0),
    rot_euler: tuple[float, float, float] = (0.0, 0.0, 0.0),
    bevel: float = 0.0,
) -> list[bmesh.types.BMVert]:
    sx, sy, sz = size
    mat = (
        Matrix.Translation(center)
        @ Matrix.Rotation(rot_euler[2], 4, "Z")
        @ Matrix.Rotation(rot_euler[1], 4, "Y")
        @ Matrix.Rotation(rot_euler[0], 4, "X")
        @ Matrix.Diagonal((sx, sy, sz, 1.0))
    )
    res = bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
    verts = res["verts"]
    if bevel > 0.0:
        edges = list({e for v in verts for e in v.link_edges})
        bmesh.ops.bevel(
            bm,
            geom=edges,
            offset=bevel,
            offset_type="OFFSET",
            segments=1,
            profile=0.5,
            affect="EDGES",
            clamp_overlap=True,
        )
    return verts


def _add_cylinder(
    bm: bmesh.types.BMesh,
    radius: float,
    depth: float,
    segments: int = 16,
    center: tuple[float, float, float] = (0.0, 0.0, 0.0),
    rot_euler: tuple[float, float, float] = (0.0, 0.0, 0.0),
    cap_ends: bool = True,
) -> list[bmesh.types.BMVert]:
    mat = (
        Matrix.Translation(center)
        @ Matrix.Rotation(rot_euler[2], 4, "Z")
        @ Matrix.Rotation(rot_euler[1], 4, "Y")
        @ Matrix.Rotation(rot_euler[0], 4, "X")
    )
    res = bmesh.ops.create_cone(
        bm,
        cap_ends=cap_ends,
        cap_tris=False,
        segments=segments,
        radius1=radius,
        radius2=radius,
        depth=depth,
        matrix=mat,
    )
    return res["verts"]


def _add_ring_tube(
    bm: bmesh.types.BMesh,
    r_inner: float,
    r_outer: float,
    depth: float,
    segments: int = 24,
    center: tuple[float, float, float] = (0.0, 0.0, 0.0),
    rot_euler: tuple[float, float, float] = (0.0, 0.0, 0.0),
) -> None:
    """Create a hollow cylindrical ring centered at `center` along local Z."""
    xf = (
        Matrix.Translation(center)
        @ Matrix.Rotation(rot_euler[2], 4, "Z")
        @ Matrix.Rotation(rot_euler[1], 4, "Y")
        @ Matrix.Rotation(rot_euler[0], 4, "X")
    )
    hz = depth * 0.5
    ring_bot_in: list[bmesh.types.BMVert] = []
    ring_bot_out: list[bmesh.types.BMVert] = []
    ring_top_in: list[bmesh.types.BMVert] = []
    ring_top_out: list[bmesh.types.BMVert] = []
    for i in range(segments):
        a = 2.0 * math.pi * i / segments
        ca, sa = math.cos(a), math.sin(a)
        ring_bot_in.append(bm.verts.new(xf @ Vector((r_inner * ca, r_inner * sa, -hz))))
        ring_bot_out.append(bm.verts.new(xf @ Vector((r_outer * ca, r_outer * sa, -hz))))
        ring_top_in.append(bm.verts.new(xf @ Vector((r_inner * ca, r_inner * sa, hz))))
        ring_top_out.append(bm.verts.new(xf @ Vector((r_outer * ca, r_outer * sa, hz))))
    for i in range(segments):
        j = (i + 1) % segments
        bm.faces.new((ring_bot_out[i], ring_bot_out[j], ring_top_out[j], ring_top_out[i]))
        bm.faces.new((ring_top_in[i], ring_top_in[j], ring_bot_in[j], ring_bot_in[i]))
        bm.faces.new((ring_top_out[i], ring_top_out[j], ring_top_in[j], ring_top_in[i]))
        bm.faces.new((ring_bot_in[i], ring_bot_in[j], ring_bot_out[j], ring_bot_out[i]))


def _add_flange_x(
    bm: bmesh.types.BMesh,
    x_pos: float,
    pipe_r: float = 0.25,
    flange_r: float = 0.32,
    thickness: float = 0.042,
    bolt_count: int = 12,
) -> None:
    """Add a bolted circular flange perpendicular to the X axis."""
    _add_ring_tube(
        bm,
        r_inner=pipe_r - 0.01,
        r_outer=flange_r,
        depth=thickness,
        segments=24,
        center=(x_pos, 0.0, 0.0),
        rot_euler=(0.0, math.pi * 0.5, 0.0),
    )
    bolt_r = (pipe_r + flange_r) * 0.5 + 0.006
    for i in range(bolt_count):
        a = 2.0 * math.pi * i / bolt_count
        by = bolt_r * math.cos(a)
        bz = bolt_r * math.sin(a)
        _add_cylinder(
            bm,
            radius=0.014,
            depth=thickness + 0.032,
            segments=6,
            center=(x_pos, by, bz),
            rot_euler=(0.0, math.pi * 0.5, 0.0),
        )


def _add_flange_at(
    bm: bmesh.types.BMesh,
    center: tuple[float, float, float],
    rot_euler: tuple[float, float, float],
    pipe_r: float = 0.25,
    flange_r: float = 0.32,
    thickness: float = 0.042,
    bolt_count: int = 12,
) -> None:
    """Add a bolted circular flange oriented with local Z along pipe axis."""
    xf = (
        Matrix.Translation(center)
        @ Matrix.Rotation(rot_euler[2], 4, "Z")
        @ Matrix.Rotation(rot_euler[1], 4, "Y")
        @ Matrix.Rotation(rot_euler[0], 4, "X")
    )
    _add_ring_tube(
        bm,
        r_inner=pipe_r - 0.01,
        r_outer=flange_r,
        depth=thickness,
        segments=24,
        center=center,
        rot_euler=rot_euler,
    )
    bolt_r = (pipe_r + flange_r) * 0.5 + 0.006
    for i in range(bolt_count):
        a = 2.0 * math.pi * i / bolt_count
        local_pos = Vector((bolt_r * math.cos(a), bolt_r * math.sin(a), 0.0))
        world_pos = xf @ local_pos
        _add_cylinder(
            bm,
            radius=0.014,
            depth=thickness + 0.032,
            segments=6,
            center=(world_pos.x, world_pos.y, world_pos.z),
            rot_euler=rot_euler,
        )


# =============================================================================
# 1. STONE ARCHES (OPEN & CLOSED — PIC 1)
# =============================================================================


def build_arch(closed: bool) -> list[bpy.types.Object]:
    """Build 4.0m W x 4.0m H x 0.6m D stone wall arch (open or blind-arch recessed)."""
    wall_w = 4.0
    wall_h = 4.0
    wall_d = 0.60
    hy = wall_d * 0.5

    arch_r = 1.10
    spring_z = 1.90
    segs = 18

    bm_wall = bmesh.new()

    # Left and right solid piers below spring_z
    pier_w = (wall_w * 0.5) - arch_r  # 0.90m
    _add_box(
        bm_wall,
        (pier_w, wall_d, spring_z),
        (-(arch_r + pier_w * 0.5), 0.0, spring_z * 0.5),
    )
    _add_box(
        bm_wall,
        (pier_w, wall_d, spring_z),
        ((arch_r + pier_w * 0.5), 0.0, spring_z * 0.5),
    )

    # Upper spandrel wall above spring_z with clean radial-to-rect quad topology
    # Inner semicircle points: angle 0 (+X) -> pi (-X)
    inner_pts: list[tuple[float, float]] = []
    outer_pts: list[tuple[float, float]] = []
    hw = wall_w * 0.5
    for i in range(segs + 1):
        t = i / segs
        ang = math.pi * t  # 0 (+X) to pi (-X)
        ix = arch_r * math.cos(ang)
        iz = spring_z + arch_r * math.sin(ang)
        inner_pts.append((ix, iz))

        # Project ray from (0, spring_z) to outer rectangle [-hw, hw] x [spring_z, wall_h - 0.02]
        dx = math.cos(ang)
        dz = math.sin(ang)
        t_x = hw / abs(dx) if abs(dx) > 1e-6 else 1e9
        t_z = (wall_h - 0.02 - spring_z) / dz if dz > 1e-6 else 1e9
        t_hit = min(t_x, t_z)
        ox = dx * t_hit
        oz = spring_z + dz * t_hit
        outer_pts.append((ox, oz))

    front_in = [bm_wall.verts.new((x, -hy, z)) for (x, z) in inner_pts]
    front_out = [bm_wall.verts.new((x, -hy, z)) for (x, z) in outer_pts]
    back_in = [bm_wall.verts.new((x, hy, z)) for (x, z) in inner_pts]
    back_out = [bm_wall.verts.new((x, hy, z)) for (x, z) in outer_pts]

    for i in range(segs):
        # Front spandrel face (-Y)
        bm_wall.faces.new((front_in[i], front_out[i], front_out[i + 1], front_in[i + 1]))
        # Back spandrel face (+Y)
        bm_wall.faces.new((back_in[i + 1], back_out[i + 1], back_out[i], back_in[i]))
        # Inner arch barrel (intrados)
        bm_wall.faces.new((front_in[i], front_in[i + 1], back_in[i + 1], back_in[i]))
        # Outer wall perimeter (left, top, right)
        bm_wall.faces.new((front_out[i + 1], front_out[i], back_out[i], back_out[i + 1]))

    if closed:
        # Recessed blind-arch stone backing (0.20m thick center core -> 0.20m deep niche each side)
        core_hy = 0.10
        _add_box(bm_wall, (arch_r * 2.0 + 0.04, core_hy * 2.0, spring_z), (0.0, 0.0, spring_z * 0.5))
        # Semicircular infill above spring_z
        c_front = bm_wall.verts.new((0.0, -core_hy, spring_z))
        c_back = bm_wall.verts.new((0.0, core_hy, spring_z))
        arc_f = [bm_wall.verts.new((x, -core_hy, z)) for (x, z) in inner_pts]
        arc_b = [bm_wall.verts.new((x, core_hy, z)) for (x, z) in inner_pts]
        for i in range(segs):
            bm_wall.faces.new((c_front, arc_f[i], arc_f[i + 1]))
            bm_wall.faces.new((c_back, arc_b[i + 1], arc_b[i]))
        # Bottom recessed sill block
        _add_box(bm_wall, (arch_r * 2.0, wall_d * 0.92, 0.14), (0.0, 0.0, 0.07), bevel=0.012)

    # Carved rusticated stone trim (pilasters, plinths, imposts, voussoirs, keystone)
    bm_trim = bmesh.new()
    trim_d = wall_d + 0.12  # Proud by 0.06m on front and back
    pilaster_w = 0.22

    for side in (-1.0, 1.0):
        px = side * (arch_r + pilaster_w * 0.5 - 0.02)
        # Base plinth
        _add_box(bm_trim, (pilaster_w + 0.08, trim_d + 0.05, 0.24), (px, 0.0, 0.12), bevel=0.015)
        # Pilaster shaft (5 stacked rusticated courses for pic 1 look)
        courses = 5
        course_h = (spring_z - 0.24 - 0.16) / courses
        for c in range(courses):
            cz = 0.24 + (c + 0.5) * course_h
            cw = pilaster_w + (0.03 if c % 2 == 0 else 0.0)
            _add_box(bm_trim, (cw, trim_d, course_h - 0.012), (px, 0.0, cz), bevel=0.014)
        # Impost capital at springing line
        _add_box(
            bm_trim,
            (pilaster_w + 0.10, trim_d + 0.06, 0.16),
            (px, 0.0, spring_z - 0.08),
            bevel=0.015,
        )

    # 11 Radial voussoir stone blocks + larger projecting keystone at crown
    voussoir_count = 11
    d_ang = math.pi / voussoir_count
    for i in range(voussoir_count):
        mid_ang = (i + 0.5) * d_ang
        is_keystone = i == voussoir_count // 2
        v_r_mid = arch_r + (0.14 if is_keystone else 0.11)
        v_radial = 0.30 if is_keystone else 0.23
        v_arc_len = v_r_mid * d_ang * (0.94 if is_keystone else 0.90)
        v_depth = trim_d + (0.06 if is_keystone else 0.0)
        vx = v_r_mid * math.cos(mid_ang)
        vz = spring_z + v_r_mid * math.sin(mid_ang)
        # Rotate around Y so local X aligns radially, local Z tangentially
        rot_y = -mid_ang
        _add_box(
            bm_trim,
            (v_radial, v_depth, v_arc_len),
            (vx, 0.0, vz),
            rot_euler=(0.0, rot_y, 0.0),
            bevel=0.014,
        )

    # Subtle stone cornice header cap at top of wall
    _add_box(bm_trim, (wall_w, wall_d + 0.06, 0.14), (0.0, 0.0, wall_h - 0.07), bevel=0.012)

    slug = "arch_closed" if closed else "arch_open"
    obj_wall = _bm_to_obj(bm_wall, f"{slug}_wall", get_mat("stone_wall"), smooth_angle=35.0)
    obj_trim = _bm_to_obj(bm_trim, f"{slug}_trim", get_mat("stone_trim"), smooth_angle=35.0)
    return [obj_wall, obj_trim]


def build_arch_closed_deep() -> list[bpy.types.Object]:
    """Build 4.0m W x 1.80m D x 4.0m H deep apse niche arch with stepped statue plinth."""
    wall_w = 4.0
    wall_h = 4.0
    front_y = -0.30  # Aligns flush with arch_closed front face
    niche_back_y = 1.05  # 1.35m interior apse depth
    outer_back_y = 1.44  # Total Y span [-0.36, 1.44] = 1.80m
    arch_r = 1.10
    spring_z = 1.90
    segs = 18

    bm_wall = bmesh.new()
    bm_trim = bmesh.new()

    pier_w = (wall_w * 0.5) - arch_r  # 0.90m
    total_d = outer_back_y - front_y  # 1.74m wall depth
    mid_y = (front_y + outer_back_y) * 0.5

    # Left & right deep piers below spring_z
    _add_box(bm_wall, (pier_w, total_d, spring_z), (-(arch_r + pier_w * 0.5), mid_y, spring_z * 0.5))
    _add_box(bm_wall, (pier_w, total_d, spring_z), ((arch_r + pier_w * 0.5), mid_y, spring_z * 0.5))

    # Upper spandrel + deep barrel-vaulted intrados from front_y to niche_back_y
    inner_pts: list[tuple[float, float]] = []
    outer_pts: list[tuple[float, float]] = []
    hw = wall_w * 0.5
    for i in range(segs + 1):
        ang = math.pi * (i / segs)
        ix = arch_r * math.cos(ang)
        iz = spring_z + arch_r * math.sin(ang)
        inner_pts.append((ix, iz))
        dx, dz = math.cos(ang), math.sin(ang)
        t_x = hw / abs(dx) if abs(dx) > 1e-6 else 1e9
        t_z = (wall_h - 0.02 - spring_z) / dz if dz > 1e-6 else 1e9
        t_hit = min(t_x, t_z)
        outer_pts.append((dx * t_hit, spring_z + dz * t_hit))

    front_in = [bm_wall.verts.new((x, front_y, z)) for (x, z) in inner_pts]
    front_out = [bm_wall.verts.new((x, front_y, z)) for (x, z) in outer_pts]
    niche_in = [bm_wall.verts.new((x, niche_back_y, z)) for (x, z) in inner_pts]
    back_out = [bm_wall.verts.new((x, outer_back_y, z)) for (x, z) in outer_pts]

    for i in range(segs):
        bm_wall.faces.new((front_in[i], front_out[i], front_out[i + 1], front_in[i + 1]))
        bm_wall.faces.new((front_in[i], front_in[i + 1], niche_in[i + 1], niche_in[i]))
        bm_wall.faces.new((front_out[i + 1], front_out[i], back_out[i], back_out[i + 1]))

    # Solid back closure behind niche_back_y .. outer_back_y
    back_thick = outer_back_y - niche_back_y
    back_mid_y = (niche_back_y + outer_back_y) * 0.5
    _add_box(bm_wall, (arch_r * 2.0 + 0.04, back_thick, spring_z), (0.0, back_mid_y, spring_z * 0.5))

    # Semicircular apse back wall above spring_z + exterior back face
    c_niche = bm_wall.verts.new((0.0, niche_back_y, spring_z))
    c_back = bm_wall.verts.new((0.0, outer_back_y, spring_z))
    for i in range(segs):
        bm_wall.faces.new((c_niche, niche_in[i], niche_in[i + 1]))
        bm_wall.faces.new((c_back, back_out[i + 1], back_out[i]))

    # Deep niche floor slab
    _add_box(
        bm_wall,
        (arch_r * 2.0, niche_back_y - front_y, 0.06),
        (0.0, (front_y + niche_back_y) * 0.5, 0.03),
    )

    # Interior apse rib molding at mid-depth for gothic depth read
    for i in range(segs):
        mid_ang = math.pi * ((i + 0.5) / segs)
        rx = (arch_r - 0.025) * math.cos(mid_ang)
        rz = spring_z + (arch_r - 0.025) * math.sin(mid_ang)
        arc_len = arch_r * (math.pi / segs) * 1.04
        _add_box(
            bm_trim,
            (0.06, 0.09, arc_len),
            (rx, 0.38, rz),
            rot_euler=(0.0, -mid_ang, 0.0),
        )

    # Stepped stone statue plinth inside the apse niche (top surface at z = 0.40m)
    _add_box(bm_trim, (1.84, 1.16, 0.18), (0.0, 0.42, 0.09), bevel=0.015)
    _add_box(bm_trim, (1.42, 0.94, 0.22), (0.0, 0.44, 0.29), bevel=0.015)

    # Front carved rusticated stone trim matching arch_closed exactly
    trim_d = 0.72  # Front face proud by 0.06m (y = -0.36 .. +0.36)
    pilaster_w = 0.22
    for side in (-1.0, 1.0):
        px = side * (arch_r + pilaster_w * 0.5 - 0.02)
        _add_box(bm_trim, (pilaster_w + 0.08, 0.22, 0.24), (px, front_y + 0.05, 0.12), bevel=0.014)
        courses = 5
        course_h = (spring_z - 0.24 - 0.16) / courses
        for c in range(courses):
            cz = 0.24 + (c + 0.5) * course_h
            cw = pilaster_w + (0.03 if c % 2 == 0 else 0.0)
            _add_box(bm_trim, (cw, 0.18, course_h - 0.012), (px, front_y + 0.03, cz), bevel=0.012)
        _add_box(
            bm_trim,
            (pilaster_w + 0.10, 0.24, 0.16),
            (px, front_y + 0.05, spring_z - 0.08),
            bevel=0.014,
        )

    # 11 Radial voussoir stone blocks + projecting keystone on front face
    voussoir_count = 11
    d_ang = math.pi / voussoir_count
    for i in range(voussoir_count):
        mid_ang = (i + 0.5) * d_ang
        is_keystone = i == voussoir_count // 2
        v_r_mid = arch_r + (0.14 if is_keystone else 0.11)
        v_radial = 0.30 if is_keystone else 0.23
        v_arc_len = v_r_mid * d_ang * (0.94 if is_keystone else 0.90)
        v_depth = 0.22 if is_keystone else 0.16
        vx = v_r_mid * math.cos(mid_ang)
        vz = spring_z + v_r_mid * math.sin(mid_ang)
        _add_box(
            bm_trim,
            (v_radial, v_depth, v_arc_len),
            (vx, front_y + 0.03, vz),
            rot_euler=(0.0, -mid_ang, 0.0),
            bevel=0.012,
        )

    # Full-depth cornice header cap at top of wall
    _add_box(
        bm_trim,
        (wall_w, total_d + 0.06, 0.14),
        (0.0, mid_y - 0.03, wall_h - 0.07),
        bevel=0.012,
    )

    obj_wall = _bm_to_obj(bm_wall, "arch_closed_deep_wall", get_mat("stone_wall"), smooth_angle=35.0)
    obj_trim = _bm_to_obj(bm_trim, "arch_closed_deep_trim", get_mat("stone_trim"), smooth_angle=35.0)
    return [obj_wall, obj_trim]


# =============================================================================
# 1B. MODULAR RIBBED WALLS & PILLAR (4.0m MODULES)
# =============================================================================


def _add_ribbed_wall_shell(
    bm_trim: bmesh.types.BMesh,
    wall_w: float = 4.0,
    wall_h: float = 4.0,
    rib_d: float = 0.72,
    rib_xs: tuple[float, ...] = (-1.86, -0.62, 0.62, 1.86),
) -> None:
    """Add shared base plinth, upper cornice, and vertical gothic/concrete ribs."""
    # Stepped base plinth
    _add_box(bm_trim, (wall_w, rib_d, 0.28), (0.0, 0.0, 0.14), bevel=0.012)
    _add_box(bm_trim, (wall_w, rib_d - 0.08, 0.10), (0.0, 0.0, 0.33), bevel=0.008)
    # Upper molded cornice & frieze
    _add_box(bm_trim, (wall_w, rib_d, 0.20), (0.0, 0.0, wall_h - 0.10), bevel=0.012)
    _add_box(bm_trim, (wall_w, rib_d - 0.10, 0.14), (0.0, 0.0, wall_h - 0.27), bevel=0.008)
    # Vertical structural ribs with mid-band collar
    rib_h = wall_h - 0.62
    rib_z = 0.35 + rib_h * 0.5
    for rx in rib_xs:
        _add_box(bm_trim, (0.24, rib_d - 0.04, rib_h), (rx, 0.0, rib_z), bevel=0.010)
        _add_box(bm_trim, (0.30, rib_d, 0.12), (rx, 0.0, 2.05), bevel=0.008)


def build_wall_ribbed_4m() -> list[bpy.types.Object]:
    """Build 4.0m W x 0.72m D x 4.0m H modular ribbed masonry wall."""
    bm_wall = bmesh.new()
    bm_trim = bmesh.new()

    # Core masonry wall slab
    _add_box(bm_wall, (4.0, 0.52, 3.60), (0.0, 0.0, 2.00))
    # Subtle horizontal dado & upper panel bands
    _add_box(bm_trim, (3.88, 0.58, 0.10), (0.0, 0.0, 1.15), bevel=0.006)
    _add_ribbed_wall_shell(bm_trim)

    return [
        _bm_to_obj(bm_wall, "wall_ribbed_4m_wall", get_mat("stone_wall"), smooth_angle=35.0),
        _bm_to_obj(bm_trim, "wall_ribbed_4m_trim", get_mat("stone_trim"), smooth_angle=35.0),
    ]


def build_wall_ribbed_hole_4m() -> list[bpy.types.Object]:
    """Build 4.0m x 0.72m x 4.0m ribbed wall with damaged cavity, rebar & chipped trim."""
    bm_wall = bmesh.new()
    bm_trim = bmesh.new()
    bm_rebar = bmesh.new()

    # Wall surrounding central damaged cavity: X in [-0.52, 0.52], Z in [0.95, 2.75]
    # Left & right solid wall bays
    _add_box(bm_wall, (1.48, 0.52, 3.60), (-1.26, 0.0, 2.00))
    _add_box(bm_wall, (1.48, 0.52, 3.60), (1.26, 0.0, 2.00))
    # Lower & upper wall spandrels framing the through-hole
    _add_box(bm_wall, (1.04, 0.52, 0.75), (0.0, 0.0, 0.575))
    _add_box(bm_wall, (1.04, 0.52, 1.05), (0.0, 0.0, 3.275))

    _add_ribbed_wall_shell(bm_trim)

    # Chipped / irregular fractured concrete chunks lining the cavity perimeter
    chip_blocks = [
        ((-0.44, 0.0, 2.66), (0.22, 0.54, 0.18), (0.0, 0.18, 0.0)),
        ((0.40, 0.0, 2.68), (0.26, 0.54, 0.16), (0.0, -0.14, 0.0)),
        ((-0.46, 0.0, 1.04), (0.20, 0.54, 0.18), (0.0, -0.22, 0.0)),
        ((0.42, 0.0, 1.02), (0.24, 0.54, 0.16), (0.0, 0.16, 0.0)),
        ((-0.50, 0.0, 1.85), (0.14, 0.54, 0.36), (0.0, 0.08, 0.0)),
        ((0.49, 0.0, 2.02), (0.16, 0.54, 0.32), (0.0, -0.10, 0.0)),
    ]
    for pos, sz, rot in chip_blocks:
        _add_box(bm_trim, sz, pos, rot_euler=rot, bevel=0.014)

    # Exposed rusted rebar / steel grate bars spanning the cavity
    for bx in (-0.30, -0.10, 0.10, 0.30):
        bend = 0.06 if bx in (-0.10, 0.10) else 0.0
        _add_cylinder(
            bm_rebar,
            radius=0.015,
            depth=1.84,
            segments=8,
            center=(bx, 0.04 * (1.0 if bx > 0 else -1.0), 1.85),
            rot_euler=(bend, 0.04 if bx == 0.10 else 0.0, 0.0),
        )
    for bz in (1.35, 1.85, 2.35):
        _add_cylinder(
            bm_rebar,
            radius=0.013,
            depth=1.08,
            segments=8,
            center=(0.0, -0.02, bz),
            rot_euler=(0.0, math.pi * 0.5 + (0.03 if bz == 1.85 else 0.0), 0.0),
        )

    return [
        _bm_to_obj(bm_wall, "wall_ribbed_hole_4m_wall", get_mat("stone_wall"), smooth_angle=35.0),
        _bm_to_obj(bm_trim, "wall_ribbed_hole_4m_trim", get_mat("stone_trim"), smooth_angle=35.0),
        _bm_to_obj(bm_rebar, "wall_ribbed_hole_4m_rebar", get_mat("rusted_steel"), smooth_angle=38.0),
    ]


def build_wall_ribbed_alcove_4m() -> list[bpy.types.Object]:
    """Build 4.0m x 0.72m x 4.0m ribbed wall with twin narrow vertical recesses/vent slits."""
    bm_wall = bmesh.new()
    bm_trim = bmesh.new()
    bm_iron = bmesh.new()

    # Recessed center core behind the twin narrow vertical slits (0.24m thick)
    _add_box(bm_wall, (4.0, 0.24, 3.60), (0.0, 0.0, 2.00))

    # Full-thickness piers between and outside the twin slits (slits at x = -1.24 and x = +1.24)
    # Wait: central bay [-0.62, +0.62] has twin narrow slits at x = -0.32 and +0.32, or flanking bays
    # Let's place twin narrow vertical recesses at x = -0.96 and x = +0.96 (width 0.42m, z = 0.85..3.15)
    for px, pw in ((-1.59, 0.82), (0.0, 1.50), (1.59, 0.82)):
        _add_box(bm_wall, (pw, 0.52, 3.60), (px, 0.0, 2.00))
    # Sill & lintel wall segments above/below each slit
    for sx in (-0.96, 0.96):
        _add_box(bm_wall, (0.44, 0.52, 0.65), (sx, 0.0, 0.525))
        _add_box(bm_wall, (0.44, 0.52, 0.65), (sx, 0.0, 3.475))
        # Molded stone sill & lintel trim
        _add_box(bm_trim, (0.56, 0.62, 0.12), (sx, 0.0, 0.86), bevel=0.010)
        _add_box(bm_trim, (0.56, 0.62, 0.14), (sx, 0.0, 3.16), bevel=0.010)
        # Wrought-iron vent louver slats inside each narrow vertical slit
        for k in range(6):
            lz = 1.15 + k * 0.34
            _add_box(
                bm_iron,
                (0.40, 0.09, 0.024),
                (sx, 0.0, lz),
                rot_euler=(math.radians(28.0), 0.0, 0.0),
            )
        _add_box(bm_iron, (0.025, 0.06, 2.24), (sx, 0.0, 2.01))

    _add_ribbed_wall_shell(bm_trim, rib_xs=(-1.86, -0.54, 0.54, 1.86))

    return [
        _bm_to_obj(bm_wall, "wall_ribbed_alcove_4m_wall", get_mat("stone_wall"), smooth_angle=35.0),
        _bm_to_obj(bm_trim, "wall_ribbed_alcove_4m_trim", get_mat("stone_trim"), smooth_angle=35.0),
        _bm_to_obj(bm_iron, "wall_ribbed_alcove_4m_louvers", get_mat("wrought_iron"), smooth_angle=38.0),
    ]


def build_pillar_ribbed_4m() -> list[bpy.types.Object]:
    """Build 1.0m x 1.0m x 4.0m stackable modular ribbed structural column."""
    bm_core = bmesh.new()
    bm_trim = bmesh.new()

    # Core masonry column shaft
    _add_box(bm_core, (0.76, 0.76, 3.44), (0.0, 0.0, 2.00))

    # Stepped base plinth (1.0 x 1.0m footprint)
    _add_box(bm_trim, (1.00, 1.00, 0.24), (0.0, 0.0, 0.12), bevel=0.014)
    _add_box(bm_trim, (0.90, 0.90, 0.12), (0.0, 0.0, 0.30), bevel=0.010)

    # Molded top capital (1.0 x 1.0m stackable top)
    _add_box(bm_trim, (1.00, 1.00, 0.22), (0.0, 0.0, 3.89), bevel=0.014)
    _add_box(bm_trim, (0.90, 0.90, 0.12), (0.0, 0.0, 3.72), bevel=0.010)

    # Mid-height gothic stone collar ring
    _add_box(bm_trim, (0.94, 0.94, 0.14), (0.0, 0.0, 2.00), bevel=0.010)

    # 4 corner pilasters + 4 face center ribs
    shaft_h = 3.32
    shaft_z = 2.00
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            _add_box(bm_trim, (0.20, 0.20, shaft_h), (sx * 0.36, sy * 0.36, shaft_z), bevel=0.010)
    for side in (-1.0, 1.0):
        _add_box(bm_trim, (0.16, 0.10, shaft_h), (0.0, side * 0.41, shaft_z), bevel=0.008)
        _add_box(bm_trim, (0.10, 0.16, shaft_h), (side * 0.41, 0.0, shaft_z), bevel=0.008)

    return [
        _bm_to_obj(bm_core, "pillar_ribbed_4m_core", get_mat("stone_wall"), smooth_angle=35.0),
        _bm_to_obj(bm_trim, "pillar_ribbed_4m_trim", get_mat("stone_trim"), smooth_angle=35.0),
    ]


def build_fence_transom_3m() -> list[bpy.types.Object]:
    """Build 3.20m W x 0.14m D x 1.60m H overhead wrought-iron transom gate with spikes."""
    w = 3.20
    frame_h = 1.32  # Main welded frame height
    spike_h = 0.28  # Anti-climb vertical spikes -> total H = 1.60m
    frame_t = 0.065

    bm_frame = bmesh.new()
    bm_bars = bmesh.new()

    # Outer heavy welded steel box frame
    _add_box(bm_frame, (w, frame_t, frame_t), (0.0, 0.0, frame_t * 0.5), bevel=0.004)
    _add_box(bm_frame, (w, frame_t, frame_t), (0.0, 0.0, frame_h - frame_t * 0.5), bevel=0.004)
    for sx in (-1.0, 1.0):
        _add_box(
            bm_frame,
            (frame_t, frame_t, frame_h),
            (sx * (w * 0.5 - frame_t * 0.5), 0.0, frame_h * 0.5),
            bevel=0.004,
        )
        # Side mounting flange plates (gives 0.14m total depth for bolting to adjacent gates)
        for mz in (0.28, frame_h - 0.28):
            _add_box(bm_frame, (0.05, 0.14, 0.22), (sx * (w * 0.5 - 0.025), 0.0, mz), bevel=0.003)

    # Center vertical stiffener & mid horizontal rail
    _add_box(bm_frame, (0.05, frame_t, frame_h - frame_t * 2.0), (0.0, 0.0, frame_h * 0.5), bevel=0.003)
    _add_box(bm_frame, (w - frame_t * 2.0, frame_t * 0.85, 0.045), (0.0, 0.0, frame_h * 0.5), bevel=0.003)

    # Welded vertical bars (15 interior bars)
    inner_w = w - frame_t * 2.0
    inner_h = frame_h - frame_t * 2.0
    v_cols = 16
    for i in range(1, v_cols):
        if i == v_cols // 2:
            continue
        bx = -inner_w * 0.5 + inner_w * (i / v_cols)
        _add_box(bm_bars, (0.020, 0.020, inner_h), (bx, 0.0, frame_h * 0.5))

    # Welded horizontal cross-bars
    for bz in (0.34, 0.98):
        _add_box(bm_bars, (inner_w, 0.016, 0.016), (0.0, 0.0, bz))

    # Row of 17 vertical anti-climb spear spikes along top rail (z = 1.32 .. 1.60)
    spike_count = 17
    for i in range(spike_count):
        sx = -w * 0.5 + 0.10 + (w - 0.20) * (i / (spike_count - 1))
        # Tapered 4-sided iron spike
        bmesh.ops.create_cone(
            bm_frame,
            cap_ends=True,
            cap_tris=False,
            segments=4,
            radius1=0.018,
            radius2=0.002,
            depth=spike_h,
            matrix=Matrix.Translation((sx, 0.0, frame_h + spike_h * 0.5)),
        )

    return [
        _bm_to_obj(bm_frame, "fence_transom_3m_frame", get_mat("wrought_iron")),
        _bm_to_obj(bm_bars, "fence_transom_3m_bars", get_mat("fence_metal")),
    ]


# =============================================================================
# 2. INDUSTRIAL 3M FENCE (PANEL, CHAMFERED GATE, HEAVY POST — PIC 2)
# =============================================================================


def build_fence_panel_3m() -> list[bpy.types.Object]:
    """Build 3.0m H x 2.0m W heavy welded-grid industrial fence panel."""
    w = 2.0
    h = 3.0
    frame_t = 0.06
    z_bot = 0.08  # Slight ground clearance like pic 2

    bm_frame = bmesh.new()
    bm_bars = bmesh.new()

    # Outer welded steel box frame
    _add_box(bm_frame, (w, frame_t, frame_t), (0.0, 0.0, z_bot + frame_t * 0.5), bevel=0.004)
    _add_box(bm_frame, (w, frame_t, frame_t), (0.0, 0.0, h - frame_t * 0.5), bevel=0.004)
    _add_box(
        bm_frame,
        (frame_t, frame_t, h - z_bot),
        (-w * 0.5 + frame_t * 0.5, 0.0, z_bot + (h - z_bot) * 0.5),
        bevel=0.004,
    )
    _add_box(
        bm_frame,
        (frame_t, frame_t, h - z_bot),
        (w * 0.5 - frame_t * 0.5, 0.0, z_bot + (h - z_bot) * 0.5),
        bevel=0.004,
    )
    # Mid horizontal stiffener rail
    _add_box(bm_frame, (w - frame_t * 2.0, frame_t * 0.85, 0.045), (0.0, 0.0, 1.52), bevel=0.003)

    # Corner gusset plates + side mounting lugs
    for sx in (-1.0, 1.0):
        for gz in (0.45, 1.52, 2.65):
            _add_box(bm_frame, (0.04, 0.02, 0.12), (sx * (w * 0.5 + 0.015), 0.0, gz), bevel=0.002)

    # Vertical steel bars (7 interior bars)
    inner_w = w - frame_t * 2.0
    inner_h = h - z_bot - frame_t * 2.0
    z_mid = z_bot + frame_t + inner_h * 0.5
    v_cols = 8
    for i in range(1, v_cols):
        bx = -inner_w * 0.5 + inner_w * (i / v_cols)
        _add_box(bm_bars, (0.020, 0.020, inner_h), (bx, 0.0, z_mid))

    # Horizontal steel cross-bars (10 interior bars)
    h_rows = 11
    for i in range(1, h_rows):
        bz = z_bot + frame_t + inner_h * (i / h_rows)
        if abs(bz - 1.52) < 0.08:
            continue
        _add_box(bm_bars, (inner_w, 0.016, 0.016), (0.0, 0.0, bz))

    obj_frame = _bm_to_obj(bm_frame, "fence_panel_3m_frame", get_mat("wrought_iron"))
    obj_bars = _bm_to_obj(bm_bars, "fence_panel_3m_bars", get_mat("fence_metal"))
    return [obj_frame, obj_bars]


def build_fence_gate_3m() -> list[bpy.types.Object]:
    """Build 3.0m H x 2.0m W angled-top chamfered industrial gate leaf (pic 2)."""
    w = 2.0
    h = 3.0
    frame_t = 0.065
    z_bot = 0.08
    chamfer = 0.45  # Top-right 45-degree chamfer matching pic 2

    bm_frame = bmesh.new()
    bm_bars = bmesh.new()

    # Bottom rail
    _add_box(bm_frame, (w, frame_t, frame_t), (0.0, 0.0, z_bot + frame_t * 0.5), bevel=0.004)
    # Left full-height stile
    _add_box(
        bm_frame,
        (frame_t, frame_t, h - z_bot),
        (-w * 0.5 + frame_t * 0.5, 0.0, z_bot + (h - z_bot) * 0.5),
        bevel=0.004,
    )
    # Right shortened stile (stops at h - chamfer)
    right_h = (h - chamfer) - z_bot
    _add_box(
        bm_frame,
        (frame_t, frame_t, right_h),
        (w * 0.5 - frame_t * 0.5, 0.0, z_bot + right_h * 0.5),
        bevel=0.004,
    )
    # Top horizontal rail (stops at w/2 - chamfer)
    top_w = w - chamfer
    _add_box(
        bm_frame,
        (top_w, frame_t, frame_t),
        (-w * 0.5 + top_w * 0.5, 0.0, h - frame_t * 0.5),
        bevel=0.004,
    )
    # 45-degree chamfered top-right diagonal frame bar
    diag_len = math.hypot(chamfer, chamfer) - frame_t * 0.15
    _add_box(
        bm_frame,
        (diag_len, frame_t, frame_t),
        (w * 0.5 - chamfer * 0.5 - frame_t * 0.25, 0.0, h - chamfer * 0.5 - frame_t * 0.25),
        rot_euler=(0.0, math.radians(45.0), 0.0),
        bevel=0.004,
    )
    # Secondary upper transom bar (like pic 2)
    _add_box(bm_frame, (w - frame_t * 2.0, frame_t * 0.85, 0.045), (0.0, 0.0, 2.38), bevel=0.003)

    # Vertical bars trimmed to chamfer profile
    inner_left = -w * 0.5 + frame_t
    inner_right = w * 0.5 - frame_t
    v_cols = 8
    for i in range(1, v_cols):
        bx = inner_left + (inner_right - inner_left) * (i / v_cols)
        # Top z under chamfer line: z <= h - (bx - (w/2 - chamfer))
        chamfer_x = w * 0.5 - chamfer
        top_z = h - frame_t if bx <= chamfer_x else (h - frame_t - (bx - chamfer_x))
        bar_h = top_z - (z_bot + frame_t)
        if bar_h > 0.1:
            _add_box(bm_bars, (0.020, 0.020, bar_h), (bx, 0.0, z_bot + frame_t + bar_h * 0.5))

    # Horizontal bars trimmed to chamfer profile
    h_rows = 11
    inner_h = h - z_bot - frame_t * 2.0
    for i in range(1, h_rows):
        bz = z_bot + frame_t + inner_h * (i / h_rows)
        if abs(bz - 2.38) < 0.07:
            continue
        chamfer_z = h - chamfer
        right_x = inner_right if bz <= chamfer_z else (inner_right - (bz - chamfer_z))
        bar_w = right_x - inner_left
        if bar_w > 0.15:
            _add_box(bm_bars, (bar_w, 0.016, 0.016), (inner_left + bar_w * 0.5, 0.0, bz))

    # Heavy cylindrical hinge knuckles on left stile
    for hz in (0.45, 1.50, 2.55):
        _add_cylinder(
            bm_frame,
            radius=0.026,
            depth=0.12,
            segments=12,
            center=(-w * 0.5 - 0.015, 0.0, hz),
        )
    # Heavy industrial latch/lock plate + vertical handle on right stile
    _add_box(bm_frame, (0.14, 0.08, 0.24), (w * 0.5 - 0.11, 0.0, 1.15), bevel=0.005)
    _add_cylinder(
        bm_frame,
        radius=0.012,
        depth=0.22,
        segments=10,
        center=(w * 0.5 - 0.11, -0.075, 1.15),
    )

    obj_frame = _bm_to_obj(bm_frame, "fence_gate_3m_frame", get_mat("wrought_iron"))
    obj_bars = _bm_to_obj(bm_bars, "fence_gate_3m_bars", get_mat("fence_metal"))
    return [obj_frame, obj_bars]


def build_fence_post_3m() -> list[bpy.types.Object]:
    """Build 3.05m H heavy steel H-beam fence post with bolted baseplate."""
    h = 3.05
    bm = bmesh.new()

    # H-beam web + front/back flanges (0.14m x 0.14m profile)
    _add_box(bm, (0.04, 0.12, h - 0.03), (0.0, 0.0, 0.025 + (h - 0.03) * 0.5), bevel=0.003)
    _add_box(bm, (0.14, 0.028, h - 0.03), (0.0, -0.056, 0.025 + (h - 0.03) * 0.5), bevel=0.004)
    _add_box(bm, (0.14, 0.028, h - 0.03), (0.0, 0.056, 0.025 + (h - 0.03) * 0.5), bevel=0.004)

    # Top cap plate
    _add_box(bm, (0.16, 0.16, 0.028), (0.0, 0.0, h - 0.014), bevel=0.005)

    # Base anchor plate + 4 hex anchor bolts
    _add_box(bm, (0.28, 0.28, 0.025), (0.0, 0.0, 0.0125), bevel=0.004)
    for bx in (-0.10, 0.10):
        for by in (-0.10, 0.10):
            _add_cylinder(bm, radius=0.016, depth=0.032, segments=6, center=(bx, by, 0.035))

    obj = _bm_to_obj(bm, "fence_post_3m", get_mat("wrought_iron"))
    return [obj]


# =============================================================================
# 3. DETAILED INDUSTRIAL TUBES + PIGGYBACK CONDUIT (PIC 2 & PIC 3)
# =============================================================================

PIPE_R: float = 0.25  # 0.50m OD
CONDUIT_R: float = 0.04  # 0.08m OD
CONDUIT_Y: float = 0.36
CONDUIT_Z: float = -0.16


def _add_saddle_bracket_x(bm: bmesh.types.BMesh, x_pos: float) -> None:
    """Add wrap-around bolted collar + standoff arm holding the piggyback conduit."""
    # Main pipe strap band
    _add_ring_tube(
        bm,
        r_inner=PIPE_R - 0.004,
        r_outer=PIPE_R + 0.022,
        depth=0.07,
        segments=24,
        center=(x_pos, 0.0, 0.0),
        rot_euler=(0.0, math.pi * 0.5, 0.0),
    )
    # Standoff gusset bar from main pipe to conduit
    dy = CONDUIT_Y - PIPE_R * 0.72
    dz = CONDUIT_Z - (-PIPE_R * 0.35)
    length = math.hypot(dy, dz)
    ang = math.atan2(dz, dy)
    mid_y = PIPE_R * 0.72 + dy * 0.5
    mid_z = -PIPE_R * 0.35 + dz * 0.5
    _add_box(
        bm,
        (0.055, length, 0.028),
        (x_pos, mid_y, mid_z),
        rot_euler=(ang, 0.0, 0.0),
        bevel=0.003,
    )
    # Conduit clamp ring + bolt ear
    _add_ring_tube(
        bm,
        r_inner=CONDUIT_R - 0.003,
        r_outer=CONDUIT_R + 0.016,
        depth=0.055,
        segments=14,
        center=(x_pos, CONDUIT_Y, CONDUIT_Z),
        rot_euler=(0.0, math.pi * 0.5, 0.0),
    )
    _add_cylinder(
        bm,
        radius=0.010,
        depth=0.05,
        segments=6,
        center=(x_pos, CONDUIT_Y + CONDUIT_R + 0.018, CONDUIT_Z),
    )


def build_tube_straight(length: float) -> list[bpy.types.Object]:
    """Build detailed flanged straight tube (2m or 4m) + piggyback conduit."""
    hl = length * 0.5
    bm_body = bmesh.new()
    bm_hw = bmesh.new()
    bm_cond = bmesh.new()

    # Main pipe barrel along X
    _add_cylinder(
        bm_body,
        radius=PIPE_R,
        depth=length,
        segments=24,
        center=(0.0, 0.0, 0.0),
        rot_euler=(0.0, math.pi * 0.5, 0.0),
        cap_ends=False,
    )
    # Longitudinal riveted seam strip along top
    _add_box(bm_body, (length - 0.08, 0.045, 0.014), (0.0, 0.0, PIPE_R + 0.004), bevel=0.002)

    # Bolted end flanges
    _add_flange_x(bm_hw, -hl + 0.021)
    _add_flange_x(bm_hw, hl - 0.021)

    # Circumferential weld/stiffener rings
    ring_xs = [-0.45, 0.45] if length <= 2.1 else [-1.25, 1.25]
    for rx in ring_xs:
        _add_ring_tube(
            bm_body,
            r_inner=PIPE_R - 0.003,
            r_outer=PIPE_R + 0.016,
            depth=0.036,
            segments=24,
            center=(rx, 0.0, 0.0),
            rot_euler=(0.0, math.pi * 0.5, 0.0),
        )

    if length > 2.5:
        # Heavy mid-span bolted coupling sleeve + side pressure boss
        _add_ring_tube(
            bm_hw,
            r_inner=PIPE_R - 0.005,
            r_outer=PIPE_R + 0.038,
            depth=0.22,
            segments=24,
            center=(0.0, 0.0, 0.0),
            rot_euler=(0.0, math.pi * 0.5, 0.0),
        )
        for i in range(8):
            a = 2.0 * math.pi * i / 8
            _add_cylinder(
                bm_hw,
                radius=0.013,
                depth=0.26,
                segments=6,
                center=(0.0, (PIPE_R + 0.024) * math.cos(a), (PIPE_R + 0.024) * math.sin(a)),
                rot_euler=(0.0, math.pi * 0.5, 0.0),
            )
        # Inspection / gauge boss on -Y side
        _add_cylinder(
            bm_hw,
            radius=0.075,
            depth=0.14,
            segments=14,
            center=(0.65, -(PIPE_R + 0.04), 0.0),
            rot_euler=(math.pi * 0.5, 0.0, 0.0),
        )
        _add_cylinder(
            bm_hw,
            radius=0.095,
            depth=0.028,
            segments=14,
            center=(0.65, -(PIPE_R + 0.11), 0.0),
            rot_euler=(math.pi * 0.5, 0.0, 0.0),
        )
    else:
        # Compact inspection port boss on 2m section
        _add_cylinder(
            bm_hw,
            radius=0.065,
            depth=0.12,
            segments=12,
            center=(0.0, -(PIPE_R + 0.035), 0.0),
            rot_euler=(math.pi * 0.5, 0.0, 0.0),
        )
        _add_cylinder(
            bm_hw,
            radius=0.085,
            depth=0.024,
            segments=12,
            center=(0.0, -(PIPE_R + 0.095), 0.0),
            rot_euler=(math.pi * 0.5, 0.0, 0.0),
        )

    # Piggyback secondary conduit pipe + couplings + saddle brackets
    _add_cylinder(
        bm_cond,
        radius=CONDUIT_R,
        depth=length,
        segments=14,
        center=(0.0, CONDUIT_Y, CONDUIT_Z),
        rot_euler=(0.0, math.pi * 0.5, 0.0),
        cap_ends=False,
    )
    for cx in (-hl + 0.02, hl - 0.02):
        _add_ring_tube(
            bm_hw,
            r_inner=CONDUIT_R - 0.002,
            r_outer=CONDUIT_R + 0.018,
            depth=0.04,
            segments=14,
            center=(cx, CONDUIT_Y, CONDUIT_Z),
            rot_euler=(0.0, math.pi * 0.5, 0.0),
        )
    bracket_xs = [-0.65, 0.65] if length <= 2.1 else [-1.45, 0.0, 1.45]
    for bx in bracket_xs:
        _add_saddle_bracket_x(bm_hw, bx)

    slug = f"tube_straight_{int(round(length))}m"
    return [
        _bm_to_obj(bm_body, f"{slug}_body", get_mat("rusted_steel")),
        _bm_to_obj(bm_hw, f"{slug}_hardware", get_mat("wrought_iron")),
        _bm_to_obj(bm_cond, f"{slug}_conduit", get_mat("conduit_metal")),
    ]


def _sweep_elbow_90(
    bm: bmesh.types.BMesh,
    radius: float,
    turn_r: float,
    z_offset: float,
    arc_steps: int,
    ring_segs: int,
    center_xy: tuple[float, float],
) -> None:
    """Sweep a 90-degree tube in XY from (-1, 0) entering +X to (0, +1) exiting +Y."""
    cx, cy = center_xy
    rings: list[list[bmesh.types.BMVert]] = []
    # Sweep angle theta from -pi/2 (bottom, pointing +X) to 0 (right, pointing +Y)
    for step in range(arc_steps + 1):
        theta = -math.pi * 0.5 + (math.pi * 0.5) * (step / arc_steps)
        p = Vector((cx + turn_r * math.cos(theta), cy + turn_r * math.sin(theta), z_offset))
        radial = Vector((math.cos(theta), math.sin(theta), 0.0))
        up = Vector((0.0, 0.0, 1.0))
        ring: list[bmesh.types.BMVert] = []
        for s in range(ring_segs):
            phi = 2.0 * math.pi * s / ring_segs
            vpos = p + radial * (radius * math.cos(phi)) + up * (radius * math.sin(phi))
            ring.append(bm.verts.new(vpos))
        rings.append(ring)
    for step in range(arc_steps):
        r0 = rings[step]
        r1 = rings[step + 1]
        for s in range(ring_segs):
            sn = (s + 1) % ring_segs
            bm.faces.new((r0[s], r0[sn], r1[sn], r1[s]))


def build_tube_elbow_90() -> list[bpy.types.Object]:
    """Build 90-degree flanged industrial elbow + matching piggyback conduit (pic 3)."""
    turn_r = 1.0
    # Center of curvature at (-1.0, +1.0):
    # theta = -pi/2 -> (-1.0, 0.0) tangent +X
    # theta = 0     -> (0.0, +1.0) tangent +Y
    center_xy = (-1.0, 1.0)

    bm_body = bmesh.new()
    bm_hw = bmesh.new()
    bm_cond = bmesh.new()

    arc_steps = 6
    _sweep_elbow_90(bm_body, PIPE_R, turn_r, 0.0, arc_steps, 24, center_xy)

    # Miter weld collar rings at intermediate joints
    for step in range(1, arc_steps):
        theta = -math.pi * 0.5 + (math.pi * 0.5) * (step / arc_steps)
        px = center_xy[0] + turn_r * math.cos(theta)
        py = center_xy[1] + turn_r * math.sin(theta)
        # Tangent is (-sin(theta), cos(theta), 0); align local Z to tangent
        rot_z = theta + math.pi * 0.5
        _add_ring_tube(
            bm_body,
            r_inner=PIPE_R - 0.003,
            r_outer=PIPE_R + 0.017,
            depth=0.036,
            segments=24,
            center=(px, py, 0.0),
            rot_euler=(math.pi * 0.5, 0.0, rot_z + math.pi * 0.5),
        )

    # Bolted end flanges at (-1.0, 0.0, 0.0) facing X, and (0.0, 1.0, 0.0) facing Y
    _add_flange_at(bm_hw, (-1.0 + 0.021, 0.0, 0.0), (0.0, math.pi * 0.5, 0.0))
    _add_flange_at(bm_hw, (0.0, 1.0 - 0.021, 0.0), (math.pi * 0.5, 0.0, 0.0))

    # Piggyback conduit following inner/outer offset radius (turn_r - CONDUIT_Y)
    cond_turn_r = turn_r - CONDUIT_Y
    _sweep_elbow_90(bm_cond, CONDUIT_R, cond_turn_r, CONDUIT_Z, arc_steps, 14, center_xy)

    # Corner shared saddle bracket at 45-degree midpoint
    mid_theta = -math.pi * 0.25
    mp = Vector(
        (center_xy[0] + turn_r * math.cos(mid_theta), center_xy[1] + turn_r * math.sin(mid_theta), 0.0)
    )
    cp = Vector(
        (
            center_xy[0] + cond_turn_r * math.cos(mid_theta),
            center_xy[1] + cond_turn_r * math.sin(mid_theta),
            CONDUIT_Z,
        )
    )
    diff = cp - mp
    mid_strut = (mp + cp) * 0.5
    _add_box(
        bm_hw,
        (0.06, diff.length, 0.035),
        (mid_strut.x, mid_strut.y, mid_strut.z),
        rot_euler=(math.atan2(diff.z, math.hypot(diff.x, diff.y)), 0.0, mid_theta + math.pi * 0.5),
        bevel=0.003,
    )

    return [
        _bm_to_obj(bm_body, "tube_elbow_90_body", get_mat("rusted_steel")),
        _bm_to_obj(bm_hw, "tube_elbow_90_hardware", get_mat("wrought_iron")),
        _bm_to_obj(bm_cond, "tube_elbow_90_conduit", get_mat("conduit_metal")),
    ]


def build_tube_t_junction() -> list[bpy.types.Object]:
    """Build 2.0m flanged T-junction with branch along +Y, saddle collar & conduit."""
    bm_body = bmesh.new()
    bm_hw = bmesh.new()
    bm_cond = bmesh.new()

    # Main run along X (-1.0 to +1.0)
    _add_cylinder(
        bm_body,
        radius=PIPE_R,
        depth=2.0,
        segments=24,
        center=(0.0, 0.0, 0.0),
        rot_euler=(0.0, math.pi * 0.5, 0.0),
        cap_ends=False,
    )
    # Branch along +Y (0.0 to +1.0)
    _add_cylinder(
        bm_body,
        radius=PIPE_R,
        depth=1.0,
        segments=24,
        center=(0.0, 0.5, 0.0),
        rot_euler=(math.pi * 0.5, 0.0, 0.0),
        cap_ends=False,
    )
    # Reinforced saddle weld collar around intersection
    _add_ring_tube(
        bm_hw,
        r_inner=PIPE_R - 0.005,
        r_outer=PIPE_R + 0.035,
        depth=0.14,
        segments=24,
        center=(0.0, 0.28, 0.0),
        rot_euler=(math.pi * 0.5, 0.0, 0.0),
    )
    # 3 Bolted end flanges
    _add_flange_x(bm_hw, -1.0 + 0.021)
    _add_flange_x(bm_hw, 1.0 - 0.021)
    _add_flange_at(bm_hw, (0.0, 1.0 - 0.021, 0.0), (math.pi * 0.5, 0.0, 0.0))

    # Top pressure relief valve cap
    _add_cylinder(bm_hw, radius=0.07, depth=0.14, segments=14, center=(0.0, 0.0, PIPE_R + 0.05))
    _add_ring_tube(
        bm_hw,
        r_inner=0.07,
        r_outer=0.12,
        depth=0.026,
        segments=16,
        center=(0.0, 0.0, PIPE_R + 0.14),
    )

    # Piggyback conduit running on -Y side (to clear +Y branch) + brackets
    _add_cylinder(
        bm_cond,
        radius=CONDUIT_R,
        depth=2.0,
        segments=14,
        center=(0.0, -CONDUIT_Y, CONDUIT_Z),
        rot_euler=(0.0, math.pi * 0.5, 0.0),
        cap_ends=False,
    )
    for bx in (-0.65, 0.65):
        _add_ring_tube(
            bm_hw,
            r_inner=PIPE_R - 0.004,
            r_outer=PIPE_R + 0.022,
            depth=0.065,
            segments=24,
            center=(bx, 0.0, 0.0),
            rot_euler=(0.0, math.pi * 0.5, 0.0),
        )
        _add_box(bm_hw, (0.05, 0.18, 0.028), (bx, -0.29, -0.11), rot_euler=(-0.55, 0.0, 0.0))
        _add_ring_tube(
            bm_hw,
            r_inner=CONDUIT_R - 0.002,
            r_outer=CONDUIT_R + 0.015,
            depth=0.05,
            segments=12,
            center=(bx, -CONDUIT_Y, CONDUIT_Z),
            rot_euler=(0.0, math.pi * 0.5, 0.0),
        )

    return [
        _bm_to_obj(bm_body, "tube_t_junction_body", get_mat("rusted_steel")),
        _bm_to_obj(bm_hw, "tube_t_junction_hardware", get_mat("wrought_iron")),
        _bm_to_obj(bm_cond, "tube_t_junction_conduit", get_mat("conduit_metal")),
    ]


def build_tube_ceiling_hanger() -> list[bpy.types.Object]:
    """Build heavy ceiling suspension hanger bracket for 0.50m tube + conduit."""
    bm = bmesh.new()
    ceil_z = 0.80

    # Two-piece heavy steel pipe collar
    _add_ring_tube(
        bm,
        r_inner=PIPE_R,
        r_outer=PIPE_R + 0.030,
        depth=0.10,
        segments=24,
        center=(0.0, 0.0, 0.0),
        rot_euler=(0.0, math.pi * 0.5, 0.0),
    )
    # Bolted clamping ears on +/-Y
    for sy in (-1.0, 1.0):
        _add_box(bm, (0.10, 0.09, 0.05), (0.0, sy * (PIPE_R + 0.055), 0.0), bevel=0.004)
        _add_cylinder(
            bm,
            radius=0.014,
            depth=0.09,
            segments=6,
            center=(0.0, sy * (PIPE_R + 0.072), 0.0),
        )

    # Twin vertical threaded suspension rods up to ceiling plate
    rod_y = PIPE_R + 0.072
    rod_h = ceil_z - 0.025
    for sy in (-1.0, 1.0):
        _add_cylinder(
            bm,
            radius=0.014,
            depth=rod_h,
            segments=10,
            center=(0.0, sy * rod_y, rod_h * 0.5),
        )
        # Lock nut at ceiling
        _add_cylinder(bm, radius=0.024, depth=0.025, segments=6, center=(0.0, sy * rod_y, ceil_z - 0.04))

    # Heavy ceiling anchor plate + 4 lag bolts
    _add_box(bm, (0.20, rod_y * 2.0 + 0.16, 0.028), (0.0, 0.0, ceil_z - 0.014), bevel=0.004)
    for bx in (-0.065, 0.065):
        for by in (-rod_y - 0.04, rod_y + 0.04):
            _add_cylinder(bm, radius=0.013, depth=0.036, segments=6, center=(bx, by, ceil_z - 0.03))

    # Side clamp for piggyback conduit
    _add_saddle_bracket_x(bm, 0.0)

    return [_bm_to_obj(bm, "tube_ceiling_hanger", get_mat("wrought_iron"))]


# =============================================================================
# 4. CEILING CIRCLE HOLE (OCULUS) + RIBBED GLASS DOME (PIC 3)
# =============================================================================


def build_ceiling_oculus() -> list[bpy.types.Object]:
    """Build 4.0m x 4.0m stone ceiling slab with 2.4m Ø circular hole + 1.5m shaft."""
    slab_w = 4.0
    slab_h = 0.40
    shaft_h = 1.50
    hole_r = 1.20  # 2.40m diameter
    shaft_outer_r = 1.38
    segs = 32

    bm_slab = bmesh.new()
    bm_shaft = bmesh.new()
    bm_curb = bmesh.new()

    # Clean polar-to-square ceiling slab with circular hole (zero booleans)
    hw = slab_w * 0.5
    bot_in: list[bmesh.types.BMVert] = []
    bot_out: list[bmesh.types.BMVert] = []
    top_in: list[bmesh.types.BMVert] = []
    top_out: list[bmesh.types.BMVert] = []

    for i in range(segs):
        a = 2.0 * math.pi * i / segs
        ca, sa = math.cos(a), math.sin(a)
        ix, iy = hole_r * ca, hole_r * sa
        # Project ray to square boundary [-hw, hw] x [-hw, hw]
        scale = hw / max(abs(ca), abs(sa))
        ox, oy = ca * scale, sa * scale
        bot_in.append(bm_slab.verts.new((ix, iy, 0.0)))
        bot_out.append(bm_slab.verts.new((ox, oy, 0.0)))
        top_in.append(bm_slab.verts.new((ix, iy, slab_h)))
        top_out.append(bm_slab.verts.new((ox, oy, slab_h)))

    for i in range(segs):
        j = (i + 1) % segs
        # Underside face (-Z)
        bm_slab.faces.new((bot_out[i], bot_in[i], bot_in[j], bot_out[j]))
        # Topside face (+Z)
        bm_slab.faces.new((top_in[i], top_out[i], top_out[j], top_in[j]))
        # Outer perimeter walls
        bm_slab.faces.new((bot_out[i], bot_out[j], top_out[j], top_out[i]))
        # Inner hole wall through slab
        bm_slab.faces.new((top_in[i], top_in[j], bot_in[j], bot_in[i]))

    # Molded lower stone lip ring around ceiling opening
    _add_ring_tube(
        bm_shaft,
        r_inner=hole_r - 0.02,
        r_outer=hole_r + 0.14,
        depth=0.08,
        segments=segs,
        center=(0.0, 0.0, 0.02),
    )

    # 1.50m tall cylindrical brick/stone-lined skylight shaft above slab
    _add_ring_tube(
        bm_shaft,
        r_inner=hole_r,
        r_outer=shaft_outer_r,
        depth=shaft_h,
        segments=segs,
        center=(0.0, 0.0, slab_h + shaft_h * 0.5),
    )

    # Top wrought-iron mounting curb ring (z = slab_h + shaft_h = 1.90m)
    top_z = slab_h + shaft_h
    _add_ring_tube(
        bm_curb,
        r_inner=hole_r - 0.03,
        r_outer=shaft_outer_r + 0.05,
        depth=0.07,
        segments=segs,
        center=(0.0, 0.0, top_z + 0.035),
    )

    return [
        _bm_to_obj(bm_slab, "ceiling_oculus_slab", get_mat("stone_wall"), smooth_angle=35.0),
        _bm_to_obj(bm_shaft, "ceiling_oculus_shaft", get_mat("stone_trim"), smooth_angle=35.0),
        _bm_to_obj(bm_curb, "ceiling_oculus_curb", get_mat("wrought_iron"), smooth_angle=38.0),
    ]


def build_glass_dome() -> list[bpy.types.Object]:
    """Build 2.5m Ø hemispherical ribbed wrought-iron & grimy-glass skylight dome."""
    dome_r = 1.25  # 2.50m diameter, seats directly on ceiling_oculus top curb
    rib_count = 12
    lat_rings = 6
    crown_r = 0.26

    bm_iron = bmesh.new()
    bm_glass = bmesh.new()

    # Heavy circular bolted base curb ring
    _add_ring_tube(
        bm_iron,
        r_inner=dome_r - 0.07,
        r_outer=dome_r + 0.05,
        depth=0.08,
        segments=36,
        center=(0.0, 0.0, 0.04),
    )
    # 24 perimeter anchor bolts on base ring
    for i in range(24):
        a = 2.0 * math.pi * i / 24
        _add_cylinder(
            bm_iron,
            radius=0.013,
            depth=0.04,
            segments=6,
            center=((dome_r + 0.01) * math.cos(a), (dome_r + 0.01) * math.sin(a), 0.09),
        )

    # Elevation angles from base (0 deg) to crown (~78 deg where r = crown_r)
    max_elev = math.acos(crown_r / dome_r)
    elevs = [max_elev * (k / lat_rings) for k in range(lat_rings + 1)]

    # 12 Curved meridian structural ribs
    rib_w = 0.045
    rib_d = 0.065
    for i in range(rib_count):
        az = 2.0 * math.pi * i / rib_count
        ca, sa = math.cos(az), math.sin(az)
        for k in range(lat_rings):
            e0, e1 = elevs[k], elevs[k + 1]
            em = 0.5 * (e0 + e1)
            p0 = Vector((dome_r * math.cos(e0) * ca, dome_r * math.cos(e0) * sa, 0.06 + dome_r * math.sin(e0)))
            p1 = Vector((dome_r * math.cos(e1) * ca, dome_r * math.cos(e1) * sa, 0.06 + dome_r * math.sin(e1)))
            seg_len = (p1 - p0).length + 0.012
            mid = (p0 + p1) * 0.5
            # Orient box along tangent of meridian at elevation em
            # Local X = radial outward, Y = tangential horizontal, Z = meridian tangent
            rot = Matrix.Rotation(az, 4, "Z") @ Matrix.Rotation(-em, 4, "Y")
            mat = Matrix.Translation(mid) @ rot @ Matrix.Diagonal((rib_d, rib_w, seg_len, 1.0))
            bmesh.ops.create_cube(bm_iron, size=1.0, matrix=mat)

    # Horizontal purlin/transom rings at k = 2 and k = 4
    for k in (2, 4):
        e = elevs[k]
        pr = dome_r * math.cos(e)
        pz = 0.06 + dome_r * math.sin(e)
        _add_ring_tube(
            bm_iron,
            r_inner=pr - 0.028,
            r_outer=pr + 0.025,
            depth=0.038,
            segments=rib_count * 2,
            center=(0.0, 0.0, pz),
        )

    # Central lantern crown ring + vented finial cap
    crown_z = 0.06 + dome_r * math.sin(max_elev)
    _add_ring_tube(
        bm_iron,
        r_inner=crown_r - 0.05,
        r_outer=crown_r + 0.04,
        depth=0.07,
        segments=24,
        center=(0.0, 0.0, crown_z),
    )
    # Conical lantern cap + finial spike
    bmesh.ops.create_cone(
        bm_iron,
        cap_ends=True,
        cap_tris=False,
        segments=16,
        radius1=crown_r + 0.06,
        radius2=0.04,
        depth=0.14,
        matrix=Matrix.Translation((0.0, 0.0, crown_z + 0.10)),
    )
    _add_cylinder(bm_iron, radius=0.018, depth=0.16, segments=10, center=(0.0, 0.0, crown_z + 0.22))

    # Curved glass shell nested cleanly inside the iron ribs
    glass_r = dome_r - 0.012
    glass_rings: list[list[bmesh.types.BMVert]] = []
    glass_segs = rib_count * 2  # 24 smooth segments matching ribs
    for k in range(lat_rings + 1):
        e = elevs[k]
        gr = glass_r * math.cos(e)
        gz = 0.06 + glass_r * math.sin(e)
        ring: list[bmesh.types.BMVert] = []
        for s in range(glass_segs):
            a = 2.0 * math.pi * s / glass_segs
            ring.append(bm_glass.verts.new((gr * math.cos(a), gr * math.sin(a), gz)))
        glass_rings.append(ring)

    for k in range(lat_rings):
        r0 = glass_rings[k]
        r1 = glass_rings[k + 1]
        for s in range(glass_segs):
            sn = (s + 1) % glass_segs
            bm_glass.faces.new((r0[s], r0[sn], r1[sn], r1[s]))

    return [
        _bm_to_obj(bm_iron, "glass_dome_frame", get_mat("wrought_iron"), smooth_angle=38.0),
        _bm_to_obj(bm_glass, "glass_dome_panes", get_mat("grimy_glass"), smooth_angle=60.0),
    ]


# =============================================================================
# EXPORT & MANIFEST PIPELINE
# =============================================================================


def _tri_count(objs: list[bpy.types.Object]) -> int:
    depsgraph = bpy.context.evaluated_depsgraph_get()
    total = 0
    for obj in objs:
        if obj.type != "MESH" or obj.data is None:
            continue
        eval_obj = obj.evaluated_get(depsgraph)
        mesh = eval_obj.to_mesh()
        mesh.calc_loop_triangles()
        total += len(mesh.loop_triangles)
        eval_obj.to_mesh_clear()
    return total


def _world_bounds(objs: list[bpy.types.Object]) -> list[float]:
    mins = Vector((1e9, 1e9, 1e9))
    maxs = Vector((-1e9, -1e9, -1e9))
    for obj in objs:
        if obj.type != "MESH":
            continue
        for corner in obj.bound_box:
            w = obj.matrix_world @ Vector(corner)
            mins.x = min(mins.x, w.x)
            mins.y = min(mins.y, w.y)
            mins.z = min(mins.z, w.z)
            maxs.x = max(maxs.x, w.x)
            maxs.y = max(maxs.y, w.y)
            maxs.z = max(maxs.z, w.z)
    size = maxs - mins
    return [round(size.x, 4), round(size.y, 4), round(size.z, 4)]


ASSETS: dict[str, tuple[callable, int, str, float]] = {
    "arch_open": (lambda: build_arch(closed=False), 4500, "compound_box", 0.5),
    "arch_closed": (lambda: build_arch(closed=True), 4500, "box", 0.5),
    "arch_closed_deep": (build_arch_closed_deep, 3500, "compound_box", 0.5),
    "wall_ribbed_4m": (build_wall_ribbed_4m, 1500, "box", 0.5),
    "wall_ribbed_hole_4m": (build_wall_ribbed_hole_4m, 1500, "compound_box", 0.5),
    "wall_ribbed_alcove_4m": (build_wall_ribbed_alcove_4m, 1500, "box", 0.5),
    "pillar_ribbed_4m": (build_pillar_ribbed_4m, 1200, "box", 0.5),
    "fence_panel_3m": (build_fence_panel_3m, 2500, "box", 1.0),
    "fence_gate_3m": (build_fence_gate_3m, 3000, "box", 1.0),
    "fence_post_3m": (build_fence_post_3m, 1200, "box", 1.0),
    "fence_transom_3m": (build_fence_transom_3m, 1500, "box", 1.0),
    "tube_straight_2m": (lambda: build_tube_straight(2.0), 5000, "box", 1.0),
    "tube_straight_4m": (lambda: build_tube_straight(4.0), 6500, "box", 1.0),
    "tube_elbow_90": (build_tube_elbow_90, 5500, "convex", 1.0),
    "tube_t_junction": (build_tube_t_junction, 6000, "compound_box", 1.0),
    "tube_ceiling_hanger": (build_tube_ceiling_hanger, 2500, "box", 1.0),
    "ceiling_oculus": (build_ceiling_oculus, 3000, "compound_box", 0.5),
    "glass_dome": (build_glass_dome, 4500, "convex", 1.0),
}


def main() -> None:
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    parser = argparse.ArgumentParser()
    parser.add_argument("--only", type=str, default="", help="Comma-separated slugs to build")
    args = parser.parse_args(argv)

    targets = [s.strip() for s in args.only.split(",") if s.strip()] if args.only else list(ASSETS.keys())
    OUTPUT_ROOT.mkdir(parents=True, exist_ok=True)
    manifest_path = OUTPUT_ROOT / "asset_manifest.json"
    manifest: dict[str, dict[str, object]] = {}
    if manifest_path.is_file():
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))

    for slug in targets:
        if slug not in ASSETS:
            raise ValueError(f"Unknown slug: {slug}")
        builder, budget, collision_hint, tiles_per_m = ASSETS[slug]
        clean_scene()
        objs = builder()
        mesh_objs = [o for o in objs if o.type == "MESH" and o.data is not None]

        bpy.ops.object.select_all(action="DESELECT")
        for o in mesh_objs:
            o.select_set(True)
        bpy.context.view_layer.objects.active = mesh_objs[0]
        bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)

        for o in mesh_objs:
            if len(o.data.uv_layers) == 0:
                apply_metric_box_uv(o, tiles_per_m=tiles_per_m)

        tris = _tri_count(mesh_objs)
        dims = _world_bounds(mesh_objs)
        uv_layers = min(len(o.data.uv_layers) for o in mesh_objs)
        mats = sorted({m.name for o in mesh_objs for m in o.data.materials if m is not None})

        glb_path = OUTPUT_ROOT / f"{slug}.glb"
        export_godot_glb(str(glb_path), only_selected=False)

        status = "OK" if tris <= budget else f"OVER_BUDGET({tris}>{budget})"
        print(f"[IGK] {slug}: tris={tris}/{budget} dims={dims} uv={uv_layers} mats={mats} [{status}]")

        manifest[slug] = {
            "glb": f"res://assets/models/industrial_gothic_kit/{slug}.glb",
            "tri_count": tris,
            "tri_budget": budget,
            "uv_layers": uv_layers,
            "dimensions_m": dims,
            "collision_hint": collision_hint,
            "layer": "Layer 1 Environment",
            "materials": mats,
        }

    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"[IGK] Wrote manifest -> {manifest_path}")


if __name__ == "__main__":
    main()
