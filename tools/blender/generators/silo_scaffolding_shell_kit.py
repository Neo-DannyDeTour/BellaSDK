"""Procedural Blender generator for the scaffolding episode shell & sub-level kit.

Generates 7 modular GLBs in assets/models/silo_scaffolding_kit/:
1. silo_scaffolding_wall.glb        - Hollow concrete silo (r_in=5.1, r_out=6.0, h=6.842,
                                      y=-3.421..+3.421) with architectural band rings and -Z passage cutout
2. silo_scaffolding_floor.glb       - Concrete floor disk (r=6.0, h=0.25) with r=1.45 stairwell cutout
                                      at (-3.6, 0, -2.2) and 1.6x1.6 steel grate cutout at (1.2, 0, 1.0)
3. silo_destroyed_window_wall.glb   - 7.22x2.87x1.0 concrete wall with blown-out jagged 3.2x1.5 window,
                                      exposed bent rebar, twisted steel frame & glass shards
4. silo_window_wall_east.glb        - 7.22x2.87x1.0 concrete wall with 4.0x1.49 industrial window at
                                      local (1.5, 0.75) + steel mullion frame
5. silo_low_wall.glb                - 7.22x1.61x1.0 beveled concrete parapet wall + top steel coping
6. silo_sublevel_shell.glb          - Circular concrete sub-level (r_in=5.7, r_out=6.2, h=4.5,
                                      floor thickness 0.3) with partition wall, caged doorway, pilasters,
                                      overhead timber beams, and matching stairwell & grate ceiling cutouts
7. wooden_spiral_staircase_broken.glb - Weathered wooden spiral staircase (r=1.35, h=4.5) with upper 5
                                        treads collapsed into jagged stubs + locked steel barricade rim

Conventions:
- Blender Z-up exports to Godot Y-up via export_yup=True: Godot (x, y, z) = Blender (x, z, -y).
- Clean world-metric triplanar box UVs (2.0m tile).
- Each GLB includes a '-colonly' trimesh collision proxy for Godot Layer 1 Environment.
"""

from __future__ import annotations

import math
import sys
from pathlib import Path

_TOOL_DIR = Path(__file__).resolve().parent.parent
if str(_TOOL_DIR) not in sys.path:
    sys.path.insert(0, str(_TOOL_DIR))

import bmesh
import bpy
from common.exporter import clean_scene, export_godot_glb
from common.materials import create_pbr_material

_REPO_ROOT = _TOOL_DIR.parent.parent
_OUT_DIR = _REPO_ROOT / "assets" / "models" / "silo_scaffolding_kit"

SEGMENTS = 72


def _apply_box_uvs(bm: bmesh.types.BMesh, tile_meters: float = 2.0) -> None:
    """Assign world-metric triplanar box UVs to all faces in a BMesh."""
    uv_layer = bm.loops.layers.uv.verify()
    inv = 1.0 / tile_meters
    for face in bm.faces:
        n = face.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in face.loops:
            co = loop.vert.co
            if az >= ax and az >= ay:
                u, v = co.x * inv, co.y * inv
            elif ax >= ay and ax >= az:
                u, v = co.y * inv, co.z * inv
            else:
                u, v = co.x * inv, co.z * inv
            loop[uv_layer].uv = (u, v)


def _finalize_bm_to_object(
    bm: bmesh.types.BMesh,
    name: str,
    materials: list[bpy.types.Material],
    smooth_angle_deg: float = 35.0,
) -> bpy.types.Object:
    """Recalculate normals, apply box UVs, convert BMesh to Object, and add EdgeSplit."""
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    _apply_box_uvs(bm, tile_meters=2.0)

    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    for mat in materials:
        obj.data.materials.append(mat)

    for poly in obj.data.polygons:
        poly.use_smooth = True

    if smooth_angle_deg > 0.0:
        mod = obj.modifiers.new(name="EdgeSplit", type="EDGE_SPLIT")
        mod.split_angle = math.radians(smooth_angle_deg)
        mod.use_edge_angle = True

    return obj


def _refresh_object_uvs_and_smoothing(obj: bpy.types.Object, smooth_angle_deg: float = 35.0) -> None:
    """Recalculate normals, apply 2.0m box UVs, and attach EdgeSplit after booleans."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    _apply_box_uvs(bm, tile_meters=2.0)
    bm.to_mesh(obj.data)
    bm.free()

    for poly in obj.data.polygons:
        poly.use_smooth = True

    existing = [m for m in obj.modifiers if m.type == "EDGE_SPLIT"]
    for m in existing:
        obj.modifiers.remove(m)
    if smooth_angle_deg > 0.0:
        mod = obj.modifiers.new(name="EdgeSplit", type="EDGE_SPLIT")
        mod.split_angle = math.radians(smooth_angle_deg)
        mod.use_edge_angle = True


def _add_collision_proxy(source_obj: bpy.types.Object, suffix: str = "-colonly") -> bpy.types.Object:
    """Create a hidden trimesh collision proxy mesh for Godot '-colonly' import."""
    mesh_copy = source_obj.data.copy()
    mesh_copy.name = f"{source_obj.name}{suffix}_mesh"
    mesh_copy.materials.clear()

    col_obj = bpy.data.objects.new(f"{source_obj.name}{suffix}", mesh_copy)
    col_obj.matrix_world = source_obj.matrix_world.copy()
    col_obj.display_type = "WIRE"
    col_obj.hide_render = True
    bpy.context.collection.objects.link(col_obj)
    return col_obj


def _make_collision_object_from_bm(bm: bmesh.types.BMesh, name: str) -> bpy.types.Object:
    """Create a hidden '-colonly' collision object directly from a BMesh."""
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(f"{name}_mesh")
    bm.to_mesh(mesh)
    bm.free()

    col_obj = bpy.data.objects.new(name, mesh)
    col_obj.display_type = "WIRE"
    col_obj.hide_render = True
    bpy.context.collection.objects.link(col_obj)
    return col_obj


def _apply_boolean_difference(target: bpy.types.Object, cutter: bpy.types.Object, name: str = "Cut") -> None:
    """Apply an EXACT boolean difference modifier and remove the temporary cutter."""
    mod = target.modifiers.new(name=name, type="BOOLEAN")
    mod.operation = "DIFFERENCE"
    mod.solver = "EXACT"
    mod.object = cutter
    bpy.context.view_layer.objects.active = target
    bpy.ops.object.modifier_apply(modifier=name)
    bpy.data.objects.remove(cutter, do_unlink=True)


def _make_materials() -> tuple[bpy.types.Material, bpy.types.Material, bpy.types.Material, bpy.types.Material]:
    """Create concrete, steel, glass, and timber placeholder PBR materials."""
    concrete = create_pbr_material(
        "concrete",
        base_color=(0.46, 0.45, 0.42, 1.0),
        metallic=0.0,
        roughness=0.88,
    )
    steel = create_pbr_material(
        "steel",
        base_color=(0.24, 0.21, 0.19, 1.0),
        metallic=0.82,
        roughness=0.56,
    )
    glass = create_pbr_material(
        "glass",
        base_color=(0.55, 0.68, 0.72, 0.35),
        metallic=0.05,
        roughness=0.15,
    )
    glass.blend_method = "BLEND" if hasattr(glass, "blend_method") else "OPAQUE"
    timber = create_pbr_material(
        "timber",
        base_color=(0.32, 0.23, 0.16, 1.0),
        metallic=0.0,
        roughness=0.80,
    )
    return concrete, steel, glass, timber


def _add_box_bm(
    bm: bmesh.types.BMesh,
    p_min: tuple[float, float, float],
    p_max: tuple[float, float, float],
    mat_idx: int = 0,
) -> None:
    """Append an axis-aligned box to a BMesh."""
    x0, y0, z0 = p_min
    x1, y1, z1 = p_max
    if x1 <= x0 or y1 <= y0 or z1 <= z0:
        return
    coords = [
        (x0, y0, z0),
        (x1, y0, z0),
        (x1, y1, z0),
        (x0, y1, z0),
        (x0, y0, z1),
        (x1, y0, z1),
        (x1, y1, z1),
        (x0, y1, z1),
    ]
    verts = [bm.verts.new(c) for c in coords]
    quads = [
        (0, 3, 2, 1),
        (4, 5, 6, 7),
        (0, 1, 5, 4),
        (1, 2, 6, 5),
        (2, 3, 7, 6),
        (3, 0, 4, 7),
    ]
    for q in quads:
        f = bm.faces.new([verts[i] for i in q])
        f.material_index = mat_idx


def _add_oriented_beam_bm(
    bm: bmesh.types.BMesh,
    p0: tuple[float, float, float],
    p1: tuple[float, float, float],
    up_hint: tuple[float, float, float],
    half_h: float,
    half_w: float,
    mat_idx: int = 0,
) -> None:
    """Append a watertight rectangular beam from p0 to p1."""
    dx, dy, dz = p1[0] - p0[0], p1[1] - p0[1], p1[2] - p0[2]
    length = math.sqrt(dx * dx + dy * dy + dz * dz)
    if length < 1e-6:
        return
    ax, ay, az = dx / length, dy / length, dz / length

    rx, ry, rz = up_hint
    dot = rx * ax + ry * ay + rz * az
    rx, ry, rz = rx - dot * ax, ry - dot * ay, rz - dot * az
    rlen = math.sqrt(rx * rx + ry * ry + rz * rz)
    if rlen < 1e-6:
        rx, ry, rz = (1.0, 0.0, 0.0) if abs(ax) < 0.9 else (0.0, 1.0, 0.0)
        dot = rx * ax + ry * ay + rz * az
        rx, ry, rz = rx - dot * ax, ry - dot * ay, rz - dot * az
        rlen = math.sqrt(rx * rx + ry * ry + rz * rz)
    rx, ry, rz = rx / rlen, ry / rlen, rz / rlen

    wx = ay * rz - az * ry
    wy = az * rx - ax * rz
    wz = ax * ry - ay * rx

    offsets = [
        (-rx * half_h - wx * half_w, -ry * half_h - wy * half_w, -rz * half_h - wz * half_w),
        (rx * half_h - wx * half_w, ry * half_h - wy * half_w, rz * half_h - wz * half_w),
        (rx * half_h + wx * half_w, ry * half_h + wy * half_w, rz * half_h + wz * half_w),
        (-rx * half_h + wx * half_w, -ry * half_h + wy * half_w, -rz * half_h + wz * half_w),
    ]
    v0 = [bm.verts.new((p0[0] + ox, p0[1] + oy, p0[2] + oz)) for ox, oy, oz in offsets]
    v1 = [bm.verts.new((p1[0] + ox, p1[1] + oy, p1[2] + oz)) for ox, oy, oz in offsets]

    quads = [
        (v0[0], v0[3], v0[2], v0[1]),
        (v1[0], v1[1], v1[2], v1[3]),
        (v0[0], v0[1], v1[1], v1[0]),
        (v0[1], v0[2], v1[2], v1[1]),
        (v0[2], v0[3], v1[3], v1[2]),
        (v0[3], v0[0], v1[0], v1[3]),
    ]
    for q in quads:
        f = bm.faces.new(q)
        f.material_index = mat_idx


def _add_cylinder_bm(
    bm: bmesh.types.BMesh,
    center: tuple[float, float, float],
    radius: float,
    z0: float,
    z1: float,
    segments: int = 12,
    mat_idx: int = 0,
) -> None:
    """Append a vertical solid cylinder to a BMesh."""
    cx, cy, _ = center
    bot: list[bmesh.types.BMVert] = []
    top: list[bmesh.types.BMVert] = []
    for i in range(segments):
        ang = (2.0 * math.pi * i) / segments
        x = cx + radius * math.cos(ang)
        y = cy + radius * math.sin(ang)
        bot.append(bm.verts.new((x, y, z0)))
        top.append(bm.verts.new((x, y, z1)))
    f_top = bm.faces.new(top)
    f_top.material_index = mat_idx
    f_bot = bm.faces.new(list(reversed(bot)))
    f_bot.material_index = mat_idx
    for i in range(segments):
        ni = (i + 1) % segments
        f = bm.faces.new((bot[i], bot[ni], top[ni], top[i]))
        f.material_index = mat_idx


def _add_arc_ring_segment(
    bm: bmesh.types.BMesh,
    r_in: float,
    r_out: float,
    z0: float,
    z1: float,
    start_idx: int,
    end_idx: int,
    total_segments: int = SEGMENTS,
    mat_idx: int = 0,
    cap_ends: bool = False,
    center_xy: tuple[float, float] = (0.0, 0.0),
) -> None:
    """Append a hollow cylindrical arc segment between start_idx and end_idx."""
    count = end_idx - start_idx
    if count <= 0:
        return
    full_circle = count == total_segments
    cx, cy = center_xy

    inner_bot: list[bmesh.types.BMVert] = []
    inner_top: list[bmesh.types.BMVert] = []
    outer_bot: list[bmesh.types.BMVert] = []
    outer_top: list[bmesh.types.BMVert] = []

    steps = count if full_circle else count + 1
    for i in range(steps):
        ang = (2.0 * math.pi * (start_idx + i)) / total_segments
        ca, sa = math.cos(ang), math.sin(ang)
        inner_bot.append(bm.verts.new((cx + r_in * ca, cy + r_in * sa, z0)))
        inner_top.append(bm.verts.new((cx + r_in * ca, cy + r_in * sa, z1)))
        outer_bot.append(bm.verts.new((cx + r_out * ca, cy + r_out * sa, z0)))
        outer_top.append(bm.verts.new((cx + r_out * ca, cy + r_out * sa, z1)))

    for i in range(count):
        ni = (i + 1) % count if full_circle else i + 1
        quads = [
            (outer_bot[i], outer_bot[ni], outer_top[ni], outer_top[i]),
            (inner_bot[ni], inner_bot[i], inner_top[i], inner_top[ni]),
            (inner_top[i], outer_top[i], outer_top[ni], inner_top[ni]),
            (outer_bot[i], inner_bot[i], inner_bot[ni], outer_bot[ni]),
        ]
        for q in quads:
            f = bm.faces.new(q)
            f.material_index = mat_idx

    if cap_ends and not full_circle:
        bm.faces.new((inner_bot[0], outer_bot[0], outer_top[0], inner_top[0])).material_index = mat_idx
        bm.faces.new((outer_bot[-1], inner_bot[-1], inner_top[-1], outer_top[-1])).material_index = mat_idx


# ==============================================================================
# 1. silo_scaffolding_wall.glb
# ==============================================================================
def build_scaffolding_wall() -> Path:
    """Build half-open curved silo wall with integrated open East tube bay & caged NW destroyed window.

    Blender XY angles (export_yup=True: Godot +X=0 deg, -Z=90 deg, -X=180 deg, +Z=270 deg):
    - Top header ring (z=+1.85..+3.421): full 360 deg (clears rail2/rail3 at y=+1.16)
    - East open bay (+20..+60 deg, idx 4..12): completely open floor-to-lintel for TubeStraight4m
    - Pier (+60..+70 deg, idx 12..14): curved concrete column between tube bay & platform opening
    - North moving_platform opening (+70..+115 deg, idx 14..23): completely open towards moving_platform
    - NW destroyed caged window (+115..+165 deg, idx 23..33): curved sill/lintel + jagged blown-out
      window at +125..+155 deg (idx 25..31) facing handrail_crooked_2m2, heavily caged with steel
      bars, exposed rebar, and diamond wire grate (solid collision blocks walk-through)
    - South/Back solid curved silo wall (+165..+380 deg, idx 33..76): full-height concrete wall
    """
    clean_scene()
    concrete, steel, _, _ = _make_materials()
    grate = create_pbr_material(
        "grate_mesh",
        base_color=(0.20, 0.19, 0.18, 1.0),
        metallic=0.80,
        roughness=0.55,
    )

    r_in = 5.2
    r_out = 6.0
    z_bot = -3.421
    z_lintel = 1.85
    z_top = 3.421
    z_win_sill = -2.35
    z_win_top = -0.75

    bm = bmesh.new()
    bm_col = bmesh.new()

    def _add_wall_arc(i0: int, i1: int, za: float, zb: float, cap: bool = True) -> None:
        _add_arc_ring_segment(bm, r_in, r_out, za, zb, i0, i1, SEGMENTS, mat_idx=0, cap_ends=cap)
        _add_arc_ring_segment(bm_col, r_in, r_out, za, zb, i0, i1, SEGMENTS, mat_idx=0, cap_ends=cap)

    # 1. Continuous upper header ring (360 deg, clears moving platform rails) + exterior top band
    _add_wall_arc(0, SEGMENTS, z_lintel, z_top, cap=False)
    _add_arc_ring_segment(bm, r_out, r_out + 0.08, z_top - 0.25, z_top, 0, SEGMENTS, SEGMENTS, mat_idx=0)
    _add_arc_ring_segment(bm, r_out, r_out + 0.06, z_lintel, z_lintel + 0.22, 0, SEGMENTS, SEGMENTS, mat_idx=0)

    # 2. Curved concrete pier between East TubeStraight4m opening and North moving_platform opening
    _add_wall_arc(12, 14, z_bot, z_lintel, cap=True)
    _add_arc_ring_segment(bm, r_out, r_out + 0.08, z_bot, z_bot + 0.35, 12, 14, SEGMENTS, mat_idx=0, cap_ends=True)

    # 3. NW curved destroyed window bay (idx 23..33, window opening at idx 25..31)
    _add_wall_arc(23, 25, z_bot, z_lintel, cap=True)
    _add_wall_arc(31, 33, z_bot, z_lintel, cap=True)
    _add_wall_arc(25, 31, z_bot, z_win_sill, cap=True)
    _add_wall_arc(25, 31, z_win_top, z_lintel, cap=True)
    _add_arc_ring_segment(bm, r_out, r_out + 0.08, z_bot, z_bot + 0.35, 23, 33, SEGMENTS, mat_idx=0, cap_ends=True)
    # Solid collision across the caged window opening so players cannot walk/jump through
    _add_arc_ring_segment(bm_col, r_in + 0.30, r_out - 0.30, z_win_sill, z_win_top, 25, 31, SEGMENTS, mat_idx=0, cap_ends=True)

    # 4. Solid back/south curved silo wall (idx 33..76 -> wraps cleanly across 0 deg to idx 4)
    _add_wall_arc(33, 76, z_bot, z_lintel, cap=True)
    _add_arc_ring_segment(bm, r_out, r_out + 0.08, z_bot, z_bot + 0.35, 33, 76, SEGMENTS, mat_idx=0, cap_ends=True)
    _add_arc_ring_segment(bm, r_out, r_out + 0.06, -0.11, 0.11, 33, 76, SEGMENTS, mat_idx=0, cap_ends=True)

    # 5. Jagged blown-out concrete chunks, bent rebar, and heavy steel cage in NW destroyed window
    r_mid = 0.5 * (r_in + r_out)
    # Jagged concrete teeth along sill & lintel of destroyed window (idx 25..31)
    sill_teeth = [
        (25.2, 26.2, 0.14),
        (26.5, 27.6, 0.08),
        (27.9, 29.1, 0.18),
        (29.4, 30.8, 0.11),
    ]
    for a0, a1, h_tooth in sill_teeth:
        p0_ang = (2.0 * math.pi * a0) / SEGMENTS
        p1_ang = (2.0 * math.pi * a1) / SEGMENTS
        p0 = (r_mid * math.cos(p0_ang), r_mid * math.sin(p0_ang), z_win_sill + h_tooth * 0.5)
        p1 = (r_mid * math.cos(p1_ang), r_mid * math.sin(p1_ang), z_win_sill + h_tooth * 0.5)
        _add_oriented_beam_bm(bm, p0, p1, (0.0, 0.0, 1.0), h_tooth * 0.5, 0.34, mat_idx=0)

    lintel_teeth = [
        (25.1, 26.5, 0.16),
        (27.0, 28.4, 0.10),
        (28.9, 30.7, 0.19),
    ]
    for a0, a1, h_tooth in lintel_teeth:
        p0_ang = (2.0 * math.pi * a0) / SEGMENTS
        p1_ang = (2.0 * math.pi * a1) / SEGMENTS
        p0 = (r_mid * math.cos(p0_ang), r_mid * math.sin(p0_ang), z_win_top - h_tooth * 0.5)
        p1 = (r_mid * math.cos(p1_ang), r_mid * math.sin(p1_ang), z_win_top - h_tooth * 0.5)
        _add_oriented_beam_bm(bm, p0, p1, (0.0, 0.0, 1.0), h_tooth * 0.5, 0.34, mat_idx=0)

    # Heavy curved steel cage perimeter + horizontal bars across idx 25..31
    cage_z_levels = [z_win_sill + 0.04, z_win_sill + 0.54, z_win_sill + 1.06, z_win_top - 0.04]
    for i in range(25, 31):
        ang0 = (2.0 * math.pi * i) / SEGMENTS
        ang1 = (2.0 * math.pi * (i + 1)) / SEGMENTS
        for z_bar in cage_z_levels:
            p0 = (r_mid * math.cos(ang0), r_mid * math.sin(ang0), z_bar)
            p1 = (r_mid * math.cos(ang1), r_mid * math.sin(ang1), z_bar)
            thick = 0.032 if z_bar in (cage_z_levels[0], cage_z_levels[-1]) else 0.020
            _add_oriented_beam_bm(bm, p0, p1, (0.0, 0.0, 1.0), thick, thick, mat_idx=1)

    # Vertical rusted steel security cage bars (every 2.5 deg across +125..+155 deg -> ~0.24m spacing)
    num_vbars = 13
    for k in range(num_vbars):
        t = k / float(num_vbars - 1)
        ang = (2.0 * math.pi * (25.0 + t * 6.0)) / SEGMENTS
        cx, cy = r_mid * math.cos(ang), r_mid * math.sin(ang)
        bar_r = 0.026 if k in (0, num_vbars - 1) else 0.016
        _add_cylinder_bm(bm, (cx, cy, 0.0), bar_r, z_win_sill, z_win_top, segments=8, mat_idx=1)

    # Bent exposed rebar stubs jutting near damaged concrete edges
    rebar_specs = [
        (25.4, z_win_top, 25.8, z_win_top - 0.32, -0.14),
        (27.2, z_win_sill, 27.6, z_win_sill + 0.28, 0.16),
        (29.8, z_win_top, 29.4, z_win_top - 0.38, 0.12),
        (30.4, z_win_sill, 30.0, z_win_sill + 0.24, -0.15),
    ]
    for a0, z0_r, a1, z1_r, r_off in rebar_specs:
        ang0 = (2.0 * math.pi * a0) / SEGMENTS
        ang1 = (2.0 * math.pi * a1) / SEGMENTS
        p0 = ((r_mid + r_off * 0.3) * math.cos(ang0), (r_mid + r_off * 0.3) * math.sin(ang0), z0_r)
        p1 = ((r_mid + r_off) * math.cos(ang1), (r_mid + r_off) * math.sin(ang1), z1_r)
        _add_oriented_beam_bm(bm, p0, p1, (0.0, 0.0, 1.0), 0.011, 0.011, mat_idx=1)

    # Curved wire-mesh grate panel (mat_idx=2 -> scaffolding_grate.tres) behind the cage bars
    r_grate = r_mid + 0.05
    for i in range(25, 31):
        ang0 = (2.0 * math.pi * i) / SEGMENTS
        ang1 = (2.0 * math.pi * (i + 1)) / SEGMENTS
        v0 = bm.verts.new((r_grate * math.cos(ang0), r_grate * math.sin(ang0), z_win_sill))
        v1 = bm.verts.new((r_grate * math.cos(ang1), r_grate * math.sin(ang1), z_win_sill))
        v2 = bm.verts.new((r_grate * math.cos(ang1), r_grate * math.sin(ang1), z_win_top))
        v3 = bm.verts.new((r_grate * math.cos(ang0), r_grate * math.sin(ang0), z_win_top))
        f = bm.faces.new((v0, v1, v2, v3))
        f.material_index = 2

    wall = _finalize_bm_to_object(bm, "silo_scaffolding_wall", [concrete, steel, grate], smooth_angle_deg=35.0)
    _make_collision_object_from_bm(bm_col, "silo_scaffolding_wall-colonly")
    return export_godot_glb(_OUT_DIR / "silo_scaffolding_wall.glb", export_animations=False)


# ==============================================================================
# 2. silo_scaffolding_floor.glb
# ==============================================================================
def build_scaffolding_floor() -> Path:
    """Build concrete floor disk r=6.0, h=0.25 with stairwell cutout (-3.6,0,-2.2) & steel grate (1.2,0,1.0)."""
    clean_scene()
    concrete, steel, _, _ = _make_materials()

    # Concrete floor disk: r=6.0, h=0.25 (z=-0.125..+0.125)
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=SEGMENTS,
        radius=6.0,
        depth=0.25,
        location=(0.0, 0.0, 0.0),
    )
    slab = bpy.context.active_object
    slab.name = "silo_scaffolding_floor"
    slab.data.name = "silo_scaffolding_floor"
    slab.data.materials.append(concrete)
    slab.data.materials.append(steel)

    # Stairwell cutout: r=1.45 at Godot (-3.6, 0, -2.2) -> Blender (-3.6, +2.2, 0.0)
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=48,
        radius=1.45,
        depth=0.60,
        location=(-3.6, 2.2, 0.0),
    )
    stair_cutter = bpy.context.active_object
    stair_cutter.name = "StairCutoutTemp"
    _apply_boolean_difference(slab, stair_cutter, "StairCutout")

    # Floor grate cutout: 1.6m x 1.6m at Godot (1.2, 0, 1.0) -> Blender (1.2, -1.0, 0.0)
    bpy.ops.mesh.primitive_cube_add(
        size=1.0,
        location=(1.2, -1.0, 0.0),
    )
    grate_cutter = bpy.context.active_object
    grate_cutter.name = "GrateCutoutTemp"
    grate_cutter.scale = (1.60, 1.60, 0.60)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    _apply_boolean_difference(slab, grate_cutter, "GrateCutout")

    # Build clean collision proxy BEFORE adding thin grate bars:
    # Includes concrete disk (with stairwell open) + flat walkable grate collision plate over (1.2, -1.0)
    bm_col = bmesh.new()
    bm_col.from_mesh(slab.data)
    _add_box_bm(bm_col, (0.38, -1.82, 0.05), (2.02, -0.18, 0.125), mat_idx=0)
    _make_collision_object_from_bm(bm_col, "silo_scaffolding_floor-colonly")

    # Add rusted steel floor-grate frame & bars + stairwell curb collar into visual mesh
    bm = bmesh.new()
    bm.from_mesh(slab.data)

    gx0, gx1 = 0.40, 2.00
    gy0, gy1 = -1.80, -0.20
    frame_w = 0.06
    z_bot = 0.02
    z_top = 0.138  # 1.3cm proud lip on top of floor

    # Perimeter steel angle frame around 1.6x1.6 grate opening
    _add_box_bm(bm, (gx0 - 0.03, gy0 - 0.03, z_bot), (gx1 + 0.03, gy0 + frame_w, z_top), mat_idx=1)
    _add_box_bm(bm, (gx0 - 0.03, gy1 - frame_w, z_bot), (gx1 + 0.03, gy1 + 0.03, z_top), mat_idx=1)
    _add_box_bm(bm, (gx0 - 0.03, gy0 + frame_w, z_bot), (gx0 + frame_w, gy1 - frame_w, z_top), mat_idx=1)
    _add_box_bm(bm, (gx1 - frame_w, gy0 + frame_w, z_bot), (gx1 + 0.03, gy1 - frame_w, z_top), mat_idx=1)

    # 9 steel bearing bars spanning along X (wide open viewing gaps)
    bar_count = 9
    for i in range(bar_count):
        t = (i + 1) / (bar_count + 1)
        by = (gy0 + frame_w) + t * ((gy1 - frame_w) - (gy0 + frame_w))
        _add_box_bm(bm, (gx0 + frame_w, by - 0.012, 0.065), (gx1 - frame_w, by + 0.012, 0.124), mat_idx=1)

    # 5 cross tie-bars along Y
    cross_count = 5
    for i in range(cross_count):
        t = (i + 1) / (cross_count + 1)
        bx = (gx0 + frame_w) + t * ((gx1 - frame_w) - (gx0 + frame_w))
        _add_box_bm(bm, (bx - 0.010, gy0 + frame_w, 0.085), (bx + 0.010, gy1 - frame_w, 0.120), mat_idx=1)

    # Steel curb collar around the stairwell cutout (-3.6, +2.2)
    _add_arc_ring_segment(
        bm,
        1.445,
        1.52,
        0.04,
        0.135,
        0,
        48,
        total_segments=48,
        mat_idx=1,
        center_xy=(-3.6, 2.2),
    )

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    _apply_box_uvs(bm, tile_meters=2.0)
    bm.to_mesh(slab.data)
    bm.free()

    for poly in slab.data.polygons:
        poly.use_smooth = True
    edge_mod = slab.modifiers.new(name="EdgeSplit", type="EDGE_SPLIT")
    edge_mod.split_angle = math.radians(35.0)

    return export_godot_glb(_OUT_DIR / "silo_scaffolding_floor.glb", export_animations=False)


# ==============================================================================
# 3. silo_destroyed_window_wall.glb
# ==============================================================================
def build_destroyed_window_wall() -> Path:
    """Build 7.22x2.87x1.0 concrete wall with blown-out jagged 3.2x1.5 window, rebar & twisted steel frame."""
    clean_scene()
    concrete, steel, glass, _ = _make_materials()

    half_x = 3.61
    half_y = 0.50
    half_z = 1.435

    # Concrete wall body with subtle base plinth and top coping bevel
    bm_wall = bmesh.new()
    _add_box_bm(bm_wall, (-half_x, -half_y, -half_z), (half_x, half_y, half_z), mat_idx=0)
    # Subtle base plinth band
    _add_box_bm(bm_wall, (-half_x, -half_y - 0.04, -half_z), (half_x, half_y + 0.04, -half_z + 0.22), mat_idx=0)
    # Top concrete coping lip
    _add_box_bm(bm_wall, (-half_x, -half_y - 0.03, half_z - 0.14), (half_x, half_y + 0.03, half_z), mat_idx=0)

    wall = _finalize_bm_to_object(bm_wall, "silo_destroyed_window_wall", [concrete, steel], smooth_angle_deg=0.0)

    # Jagged blown-out window opening profile in XZ (~3.2m wide x 1.5m tall, sill at z=-0.4, lintel at z=+1.1)
    # Counter-clockwise polygon in XZ plane
    jagged_xz: list[tuple[float, float]] = [
        (-1.62, -0.38),
        (-1.18, -0.44),
        (-0.68, -0.36),
        (-0.15, -0.45),
        (0.42, -0.39),
        (0.96, -0.46),
        (1.48, -0.37),
        (1.66, -0.22),
        (1.54, 0.12),
        (1.72, 0.48),
        (1.58, 0.86),
        (1.42, 1.12),
        (0.95, 1.04),
        (0.45, 1.16),
        (-0.12, 1.06),
        (-0.66, 1.15),
        (-1.18, 1.02),
        (-1.58, 1.10),
        (-1.70, 0.78),
        (-1.55, 0.42),
        (-1.68, 0.05),
    ]

    bm_cut = bmesh.new()
    v_back = [bm_cut.verts.new((x, -0.80, z)) for x, z in jagged_xz]
    v_front = [bm_cut.verts.new((x, 0.80, z)) for x, z in jagged_xz]
    bm_cut.faces.new(list(reversed(v_back)))
    bm_cut.faces.new(v_front)
    n_pts = len(jagged_xz)
    for i in range(n_pts):
        ni = (i + 1) % n_pts
        bm_cut.faces.new((v_back[i], v_back[ni], v_front[ni], v_front[i]))
    bmesh.ops.recalc_face_normals(bm_cut, faces=bm_cut.faces)
    cut_mesh = bpy.data.meshes.new("JaggedCutoutMesh")
    bm_cut.to_mesh(cut_mesh)
    bm_cut.free()
    cutter = bpy.data.objects.new("JaggedCutoutTemp", cut_mesh)
    bpy.context.collection.objects.link(cutter)
    _apply_boolean_difference(wall, cutter, "JaggedWindowCut")

    # Outer face spall bevel cuts on both front (+Y) and back (-Y) faces for broken-concrete depth
    for side_sign in (-1.0, 1.0):
        bm_spall = bmesh.new()
        y_in = side_sign * 0.34
        y_out = side_sign * 0.72
        spall_in = [bm_spall.verts.new((x * 1.01, y_in, z)) for x, z in jagged_xz]
        spall_out = [bm_spall.verts.new((x * 1.09, y_out, z + (0.08 if z > 0.35 else -0.07))) for x, z in jagged_xz]
        if side_sign > 0:
            bm_spall.faces.new(list(reversed(spall_in)))
            bm_spall.faces.new(spall_out)
            for i in range(n_pts):
                ni = (i + 1) % n_pts
                bm_spall.faces.new((spall_in[i], spall_in[ni], spall_out[ni], spall_out[i]))
        else:
            bm_spall.faces.new(spall_in)
            bm_spall.faces.new(list(reversed(spall_out)))
            for i in range(n_pts):
                ni = (i + 1) % n_pts
                bm_spall.faces.new((spall_out[i], spall_out[ni], spall_in[ni], spall_in[i]))
        bmesh.ops.recalc_face_normals(bm_spall, faces=bm_spall.faces)
        sp_mesh = bpy.data.meshes.new("SpallCutMesh")
        bm_spall.to_mesh(sp_mesh)
        bm_spall.free()
        sp_obj = bpy.data.objects.new("SpallCutTemp", sp_mesh)
        bpy.context.collection.objects.link(sp_obj)
        _apply_boolean_difference(wall, sp_obj, "SpallCut")

    # Save clean concrete collision proxy BEFORE adding thin rebar / twisted frame
    _add_collision_proxy(wall, "-colonly")

    # Add concrete rubble chunks on sill, bent exposed rebar rods, and twisted steel frame
    bm = bmesh.new()
    bm.from_mesh(wall.data)

    # Concrete rubble chunks sitting on the broken sill (mat_idx=0)
    rubble_specs = [
        ((-1.42, -0.22, -0.44), (-1.12, 0.18, -0.28)),
        ((-0.52, -0.10, -0.44), (-0.28, 0.25, -0.31)),
        ((0.88, -0.28, -0.45), (1.22, 0.14, -0.29)),
        ((1.28, 0.05, -0.42), (1.52, 0.34, -0.26)),
    ]
    for p0, p1 in rubble_specs:
        _add_box_bm(bm, p0, p1, mat_idx=0)

    # Bent exposed rebar rods (mat_idx=1, steel) — kept near perimeter so center sightline is clear
    rebar_paths: list[tuple[tuple[float, float, float], tuple[float, float, float], tuple[float, float, float]]] = [
        # Left jamb rebar
        ((-1.75, -0.18, 0.85), (-1.38, -0.14, 0.82), (-1.16, -0.05, 0.68)),
        ((-1.75, 0.16, 0.55), (-1.42, 0.20, 0.50), (-1.22, 0.28, 0.38)),
        ((-1.75, -0.05, 0.18), (-1.35, -0.02, 0.16), (-1.18, 0.06, 0.04)),
        ((-1.72, 0.22, -0.16), (-1.38, 0.26, -0.12), (-1.20, 0.18, -0.22)),
        # Right jamb rebar
        ((1.75, 0.15, 0.88), (1.40, 0.12, 0.80), (1.18, 0.04, 0.66)),
        ((1.75, -0.18, 0.50), (1.38, -0.22, 0.44), (1.15, -0.12, 0.30)),
        ((1.75, 0.08, 0.10), (1.42, 0.14, 0.06), (1.24, 0.22, -0.06)),
        # Top lintel rebar hanging down slightly
        ((-0.92, -0.12, 1.22), (-0.88, -0.06, 0.96), (-0.76, 0.04, 0.80)),
        ((-0.24, 0.18, 1.20), (-0.20, 0.14, 0.94), (-0.08, 0.24, 0.82)),
        ((0.56, -0.15, 1.22), (0.60, -0.08, 0.95), (0.72, 0.02, 0.82)),
        ((1.10, 0.14, 1.20), (1.06, 0.20, 0.92), (0.94, 0.26, 0.78)),
        # Bottom sill rebar jutting up
        ((-0.85, 0.14, -0.52), (-0.82, 0.18, -0.26), (-0.70, 0.26, -0.14)),
        ((0.18, -0.16, -0.54), (0.22, -0.10, -0.28), (0.34, -0.02, -0.18)),
        ((0.76, 0.18, -0.54), (0.72, 0.22, -0.26), (0.60, 0.14, -0.12)),
    ]
    for p0, p1, p2 in rebar_paths:
        _add_oriented_beam_bm(bm, p0, p1, (0.0, 1.0, 0.0), 0.013, 0.013, mat_idx=1)
        _add_oriented_beam_bm(bm, p1, p2, (0.0, 1.0, 0.0), 0.012, 0.012, mat_idx=1)

    # Twisted / shattered steel window frame remnants (mat_idx=1, steel)
    # Bottom sill steel channel (broken in middle)
    _add_oriented_beam_bm(bm, (-1.62, 0.0, -0.36), (-0.45, 0.06, -0.38), (0.0, 0.0, 1.0), 0.032, 0.075, mat_idx=1)
    _add_oriented_beam_bm(bm, (0.35, -0.04, -0.40), (1.60, 0.02, -0.35), (0.0, 0.0, 1.0), 0.032, 0.075, mat_idx=1)
    # Left & right vertical steel jamb stubs
    _add_oriented_beam_bm(bm, (-1.58, 0.0, -0.38), (-1.54, 0.04, 1.08), (0.0, 1.0, 0.0), 0.075, 0.032, mat_idx=1)
    _add_oriented_beam_bm(bm, (1.56, 0.0, -0.36), (1.46, -0.06, 1.08), (0.0, 1.0, 0.0), 0.075, 0.032, mat_idx=1)
    # Top steel header bent downward on right
    _add_oriented_beam_bm(bm, (-1.56, 0.02, 1.06), (-0.30, 0.08, 1.02), (0.0, 0.0, 1.0), 0.032, 0.075, mat_idx=1)
    _add_oriented_beam_bm(bm, (0.55, -0.02, 1.08), (1.48, -0.05, 1.04), (0.0, 0.0, 1.0), 0.032, 0.075, mat_idx=1)
    # Twisted hanging mullion from top-left
    _add_oriented_beam_bm(bm, (-0.72, 0.05, 1.04), (-0.82, 0.24, 0.42), (0.0, 1.0, 0.0), 0.024, 0.028, mat_idx=1)
    # Bent stub mullion at bottom-right
    _add_oriented_beam_bm(bm, (0.86, 0.0, -0.36), (1.08, -0.22, 0.16), (0.0, 1.0, 0.0), 0.024, 0.028, mat_idx=1)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    _apply_box_uvs(bm, tile_meters=2.0)
    bm.to_mesh(wall.data)
    bm.free()

    for poly in wall.data.polygons:
        poly.use_smooth = True
    edge_mod = wall.modifiers.new(name="EdgeSplit", type="EDGE_SPLIT")
    edge_mod.split_angle = math.radians(35.0)

    # Separate child glass shard sub-mesh (4 jagged corner shards)
    bm_glass = bmesh.new()
    shards = [
        [(-1.54, 0.0, -0.34), (-1.12, 0.02, -0.35), (-1.48, 0.01, 0.08)],
        [(-1.52, 0.03, 1.04), (-1.08, 0.04, 1.02), (-1.48, 0.02, 0.62)],
        [(1.52, 0.01, -0.33), (1.16, 0.0, -0.35), (1.46, -0.02, 0.10)],
        [(1.44, -0.04, 1.02), (1.02, -0.03, 1.04), (1.48, -0.05, 0.66)],
    ]
    for tri in shards:
        t_back = [bm_glass.verts.new((p[0], p[1] - 0.008, p[2])) for p in tri]
        t_front = [bm_glass.verts.new((p[0], p[1] + 0.008, p[2])) for p in tri]
        bm_glass.faces.new(t_front).material_index = 0
        bm_glass.faces.new(list(reversed(t_back))).material_index = 0
        for i in range(3):
            ni = (i + 1) % 3
            bm_glass.faces.new((t_back[i], t_back[ni], t_front[ni], t_front[i])).material_index = 0
    glass_obj = _finalize_bm_to_object(bm_glass, "silo_destroyed_window_wall_glass", [glass])
    glass_obj.parent = wall

    return export_godot_glb(_OUT_DIR / "silo_destroyed_window_wall.glb", export_animations=False)


# ==============================================================================
# 4. silo_window_wall_east.glb
# ==============================================================================
def build_window_wall_east() -> Path:
    """Build 7.22x2.87x1.0 concrete wall with 4.0x1.49 industrial window at local (1.5, 0.75) + mullions."""
    clean_scene()
    concrete, steel, _, _ = _make_materials()

    half_x = 3.61
    half_y = 0.50
    half_z = 1.435

    # Window opening: 4.0m wide (x in [-0.5, +3.5]), 1.49m tall centered at z=+0.75 (z in [+0.005, +1.495])
    # Top of wall is +1.435, so cutout opens cleanly to top edge where steel header rail caps it.
    bm_wall = bmesh.new()
    _add_box_bm(bm_wall, (-half_x, -half_y, -half_z), (half_x, half_y, half_z), mat_idx=0)
    _add_box_bm(bm_wall, (-half_x, -half_y - 0.04, -half_z), (half_x, half_y + 0.04, -half_z + 0.22), mat_idx=0)

    wall = _finalize_bm_to_object(bm_wall, "silo_window_wall_east", [concrete, steel], smooth_angle_deg=0.0)

    bpy.ops.mesh.primitive_cube_add(size=1.0, location=(1.50, 0.0, 0.75))
    cutter = bpy.context.active_object
    cutter.name = "EastWindowCutTemp"
    cutter.scale = (4.00, 1.40, 1.49)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    _apply_boolean_difference(wall, cutter, "EastWindowCut")

    bm = bmesh.new()
    bm.from_mesh(wall.data)

    # Industrial steel window frame & mullions (mat_idx=1)
    wx0, wx1 = -0.50, 3.50
    wz0, wz1 = 0.005, half_z
    fy0, fy1 = -0.14, 0.14
    frame_t = 0.065

    # Bottom sill, top header, left & right jambs
    _add_box_bm(bm, (wx0, fy0, wz0), (wx1, fy1, wz0 + frame_t), mat_idx=1)
    _add_box_bm(bm, (wx0, fy0, wz1 - frame_t), (wx1, fy1, wz1), mat_idx=1)
    _add_box_bm(bm, (wx0, fy0, wz0 + frame_t), (wx0 + frame_t, fy1, wz1 - frame_t), mat_idx=1)
    _add_box_bm(bm, (wx1 - frame_t, fy0, wz0 + frame_t), (wx1, fy1, wz1 - frame_t), mat_idx=1)

    # 3 vertical intermediate mullions (4 equal bays of 1.0m)
    for mx in (0.50, 1.50, 2.50):
        _add_box_bm(bm, (mx - 0.025, -0.11, wz0 + frame_t), (mx + 0.025, 0.11, wz1 - frame_t), mat_idx=1)

    # Horizontal mid-transom bar
    z_mid = (wz0 + wz1) * 0.5
    _add_box_bm(bm, (wx0 + frame_t, -0.10, z_mid - 0.024), (wx1 - frame_t, 0.10, z_mid + 0.024), mat_idx=1)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    _apply_box_uvs(bm, tile_meters=2.0)
    bm.to_mesh(wall.data)
    bm.free()

    for poly in wall.data.polygons:
        poly.use_smooth = True
    edge_mod = wall.modifiers.new(name="EdgeSplit", type="EDGE_SPLIT")
    edge_mod.split_angle = math.radians(35.0)

    _add_collision_proxy(wall, "-colonly")
    return export_godot_glb(_OUT_DIR / "silo_window_wall_east.glb", export_animations=False)


# ==============================================================================
# 5. silo_low_wall.glb
# ==============================================================================
def build_low_wall() -> Path:
    """Build 7.22x1.61x1.0 beveled concrete parapet/retaining wall + top steel coping."""
    clean_scene()
    concrete, steel, _, _ = _make_materials()

    half_x = 3.61
    half_y = 0.50
    half_z = 0.805

    bm = bmesh.new()
    # Main concrete wall body with chamfered top & recessed plinth
    _add_box_bm(bm, (-half_x, -half_y, -half_z), (half_x, half_y, -half_z + 0.22), mat_idx=0)
    _add_box_bm(bm, (-half_x, -half_y + 0.03, -half_z + 0.22), (half_x, half_y - 0.03, half_z - 0.12), mat_idx=0)
    # Beveled top concrete shoulder
    _add_box_bm(bm, (-half_x, -half_y + 0.06, half_z - 0.12), (half_x, half_y - 0.06, half_z - 0.06), mat_idx=0)

    # 4 vertical concrete pilaster ribs on front & back faces
    for px in (-3.35, -1.12, 1.12, 3.35):
        _add_box_bm(bm, (px - 0.16, -half_y - 0.03, -half_z), (px + 0.16, half_y + 0.03, half_z - 0.06), mat_idx=0)

    # Top steel coping cap (mat_idx=1)
    _add_box_bm(bm, (-half_x - 0.01, -half_y - 0.03, half_z - 0.06), (half_x + 0.01, half_y + 0.03, half_z), mat_idx=1)
    # Steel bolted splice straps across coping every 1.8m
    for sx in (-2.70, -0.90, 0.90, 2.70):
        _add_box_bm(
            bm,
            (sx - 0.06, -half_y - 0.045, half_z - 0.08),
            (sx + 0.06, half_y + 0.045, half_z + 0.012),
            mat_idx=1,
        )

    wall = _finalize_bm_to_object(bm, "silo_low_wall", [concrete, steel], smooth_angle_deg=35.0)
    _add_collision_proxy(wall, "-colonly")
    return export_godot_glb(_OUT_DIR / "silo_low_wall.glb", export_animations=False)


# ==============================================================================
# 6. silo_sublevel_shell.glb
# ==============================================================================
def build_sublevel_shell() -> Path:
    """Build circular sub-level r_in=5.7, r_out=6.2, h=4.5, floor t=0.3, partition, beams & ceiling cutouts."""
    clean_scene()
    concrete, steel, _, timber = _make_materials()

    r_in = 5.7
    r_out = 6.2
    wall_h = 4.5
    floor_t = 0.30
    ceil_z0 = 4.30
    ceil_z1 = 4.50

    # 1. Build ceiling slab separately first so we can boolean-cut the exact stairwell & grate openings
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=SEGMENTS,
        radius=r_out,
        depth=ceil_z1 - ceil_z0,
        location=(0.0, 0.0, (ceil_z0 + ceil_z1) * 0.5),
    )
    ceil_obj = bpy.context.active_object
    ceil_obj.name = "CeilingTemp"
    bpy.ops.object.transform_apply(location=True, rotation=False, scale=False)

    # Stairwell ceiling cutout: r=1.45 at Godot (-3.6, 4.5, -2.2) -> Blender (-3.6, +2.2, 4.4)
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=48,
        radius=1.45,
        depth=0.60,
        location=(-3.6, 2.2, 4.4),
    )
    _apply_boolean_difference(ceil_obj, bpy.context.active_object, "CeilStairCut")

    # Floor-grate ceiling cutout: 1.6x1.6 at Godot (1.2, 4.5, 1.0) -> Blender (1.2, -1.0, 4.4)
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=(1.2, -1.0, 4.4))
    gcut = bpy.context.active_object
    gcut.scale = (1.60, 1.60, 0.60)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    _apply_boolean_difference(ceil_obj, gcut, "CeilGrateCut")

    # 2. Assemble full sub-level BMesh (ceiling + floor + outer wall + pilasters + partition + cage + timber beams)
    bm = bmesh.new()
    bm.from_mesh(ceil_obj.data)
    for f in bm.faces:
        f.material_index = 0
    bpy.data.objects.remove(ceil_obj, do_unlink=True)

    # Floor disk (z=-0.30..0.00, r=6.2)
    _add_cylinder_bm(bm, (0.0, 0.0, 0.0), r_out, -floor_t, 0.0, segments=SEGMENTS, mat_idx=0)

    # Outer cylindrical concrete wall (r_in=5.7, r_out=6.2, z=0.0..4.5)
    _add_arc_ring_segment(bm, r_in, r_out, 0.0, wall_h, 0, SEGMENTS, mat_idx=0)
    # Interior concrete base plinth ring (z=0.0..0.30)
    _add_arc_ring_segment(bm, r_in - 0.10, r_in + 0.02, 0.0, 0.30, 0, SEGMENTS, mat_idx=0)

    # Rectangular interior wall pilaster columns around perimeter (skip stairwell sector ~148 deg)
    for k in range(8):
        ang_deg = k * 45.0
        if 115.0 <= ang_deg <= 175.0:
            continue
        ang = math.radians(ang_deg)
        ca, sa = math.cos(ang), math.sin(ang)
        px = (r_in - 0.12) * ca
        py = (r_in - 0.12) * sa
        _add_oriented_beam_bm(
            bm,
            (px, py, 0.0),
            (px, py, ceil_z0),
            up_hint=(ca, sa, 0.0),
            half_h=0.18,
            half_w=0.22,
            mat_idx=0,
        )

    # Internal concrete partition wall dividing back alcove at Godot z=+2.4 -> Blender y=-2.4
    # Chord half-width inside r_in=5.7 at y=-2.4 is sqrt(5.7^2 - 2.4^2) = 5.17m -> extend to 5.25m into wall
    py0, py1 = -2.58, -2.22
    door_x0, door_x1 = -0.60, 1.80  # 2.4m wide caged doorway opening
    door_h = 2.95

    # Left partition wall segment
    _add_box_bm(bm, (-5.25, py0, 0.0), (door_x0, py1, ceil_z0), mat_idx=0)
    # Right partition wall segment
    _add_box_bm(bm, (door_x1, py0, 0.0), (5.25, py1, ceil_z0), mat_idx=0)
    # Doorway lintel header above z=2.95
    _add_box_bm(bm, (door_x0, py0, door_h), (door_x1, py1, ceil_z0), mat_idx=0)

    # Flanking rectangular concrete pilaster columns on partition doorway & mid-span
    for px in (-3.20, door_x0 - 0.16, door_x1 + 0.16, 3.60):
        _add_box_bm(bm, (px - 0.18, py0 - 0.12, 0.0), (px + 0.18, py1 + 0.12, ceil_z0), mat_idx=0)

    # Rusted steel caged doorway frame + transom grille + ajar barred steel cage gate (mat_idx=1)
    _add_box_bm(bm, (door_x0, py0 + 0.08, 0.0), (door_x0 + 0.08, py1 - 0.08, door_h), mat_idx=1)
    _add_box_bm(bm, (door_x1 - 0.08, py0 + 0.08, 0.0), (door_x1, py1 - 0.08, door_h), mat_idx=1)
    _add_box_bm(bm, (door_x0, py0 + 0.08, door_h - 0.08), (door_x1, py1 - 0.08, door_h), mat_idx=1)
    # Upper cage transom rail (z=2.35..2.95) with vertical steel security bars
    _add_box_bm(bm, (door_x0 + 0.08, py0 + 0.10, 2.35), (door_x1 - 0.08, py1 - 0.10, 2.41), mat_idx=1)
    for i in range(11):
        bx = (door_x0 + 0.22) + i * ((door_x1 - door_x0 - 0.44) / 10.0)
        _add_box_bm(bm, (bx - 0.012, -2.415, 2.41), (bx + 0.012, -2.385, door_h - 0.08), mat_idx=1)

    # Left fixed steel cage side-panel (x in [-0.52, +0.28], z in [0.0, 2.35])
    _add_box_bm(bm, (door_x0 + 0.08, -2.43, 0.0), (0.28, -2.37, 0.06), mat_idx=1)
    _add_box_bm(bm, (door_x0 + 0.08, -2.43, 1.15), (0.28, -2.37, 1.21), mat_idx=1)
    _add_box_bm(bm, (0.24, -2.44, 0.0), (0.30, -2.36, 2.35), mat_idx=1)
    for i in range(5):
        bx = (door_x0 + 0.20) + i * 0.15
        _add_box_bm(bm, (bx - 0.011, -2.412, 0.06), (bx + 0.011, -2.388, 2.35), mat_idx=1)

    # Right hinged steel cage gate leaf swung ajar 35 deg into the back alcove
    hinge_x, hinge_y = door_x1 - 0.08, -2.40
    gate_w = 1.35
    gate_ang = math.radians(-145.0)  # Swung into -Y alcove
    gx_end = hinge_x + gate_w * math.cos(gate_ang)
    gy_end = hinge_y + gate_w * math.sin(gate_ang)
    # Top, mid, bottom gate rails
    for gz in (0.06, 1.18, 2.30):
        _add_oriented_beam_bm(
            bm,
            (hinge_x, hinge_y, gz),
            (gx_end, gy_end, gz),
            up_hint=(0.0, 0.0, 1.0),
            half_h=0.028,
            half_w=0.024,
            mat_idx=1,
        )
    # Vertical stiles & bars on ajar gate leaf
    for i in range(8):
        t = i / 7.0
        bx = hinge_x + t * (gx_end - hinge_x)
        by = hinge_y + t * (gy_end - hinge_y)
        r_bar = 0.025 if i in (0, 7) else 0.011
        _add_oriented_beam_bm(
            bm,
            (bx, by, 0.04),
            (bx, by, 2.32),
            up_hint=(1.0, 0.0, 0.0),
            half_h=r_bar,
            half_w=r_bar,
            mat_idx=1,
        )

    # Heavy overhead wooden ceiling beams spanning main bay (mat_idx=2, timber)
    # 4 longitudinal beams along Blender Y at x=-1.75, +0.15, +2.30, +3.90 (frame 1.6x1.6 grate at x in [0.4, 2.0])
    beam_z0, beam_z1 = 3.90, ceil_z0
    for bx in (-1.75, 0.15, 2.30, 3.90):
        max_y = math.sqrt(max(0.1, (r_in + 0.08) ** 2 - bx * bx))
        _add_box_bm(bm, (bx - 0.13, py1 - 0.05, beam_z0), (bx + 0.13, max_y, beam_z1), mat_idx=2)
        # Steel hanger bracket at partition end
        _add_box_bm(bm, (bx - 0.15, py1 - 0.02, beam_z0 - 0.04), (bx + 0.15, py1 + 0.18, beam_z1), mat_idx=1)

    # Cross timber header joists framing front & back of the floor-grate opening (y in [-1.8, -0.2])
    for cy in (-1.94, -0.06):
        _add_box_bm(bm, (0.28, cy - 0.10, 3.98), (2.17, cy + 0.10, ceil_z0), mat_idx=2)

    shell = _finalize_bm_to_object(bm, "silo_sublevel_shell", [concrete, steel, timber], smooth_angle_deg=35.0)
    _add_collision_proxy(shell, "-colonly")
    return export_godot_glb(_OUT_DIR / "silo_sublevel_shell.glb", export_animations=False)


# ==============================================================================
# 7. wooden_spiral_staircase_broken.glb
# ==============================================================================
def build_broken_spiral_staircase() -> Path:
    """Build weathered wooden spiral staircase (r=1.35, h=4.5) with upper 5 treads shattered + locked barricade."""
    clean_scene()
    _, steel, _, timber = _make_materials()

    total_h = 4.50
    stair_r = 1.35
    post_r = 0.14
    tread_count = 20
    rise = total_h / tread_count  # 0.225m per tread
    angle_step_deg = 20.0

    bm = bmesh.new()

    # 1. Central octagonal/12-sided timber post (z=0.0..4.55, mat_idx=0)
    _add_cylinder_bm(bm, (0.0, 0.0, 0.0), post_r, 0.0, total_h + 0.05, segments=12, mat_idx=0)
    # Bolted steel collar bands on central post (mat_idx=1)
    for bz in (0.12, 1.50, 2.85, 4.35):
        _add_arc_ring_segment(bm, post_r - 0.005, post_r + 0.022, bz, bz + 0.10, 0, 16, total_segments=16, mat_idx=1)

    # 2. Radial wooden treads (0..14 intact, 15..19 shattered/collapsed into jagged splintered stubs)
    handrail_pts: list[tuple[float, float, float]] = []

    for i in range(tread_count):
        z_top = (i + 1) * rise
        z_bot = z_top - 0.065
        ang0 = math.radians(i * angle_step_deg)
        ang1 = math.radians(i * angle_step_deg + 23.0)
        ang_mid = (ang0 + ang1) * 0.5

        if i < 15:
            # Intact radial wooden wedge tread (mat_idx=0)
            r_outer = stair_r - 0.03
            p_in0 = (post_r * 0.92 * math.cos(ang0), post_r * 0.92 * math.sin(ang0))
            p_in1 = (post_r * 0.92 * math.cos(ang1), post_r * 0.92 * math.sin(ang1))
            p_out0 = (r_outer * math.cos(ang0), r_outer * math.sin(ang0))
            p_out1 = (r_outer * math.cos(ang1), r_outer * math.sin(ang1))

            vb = [
                bm.verts.new((p_in0[0], p_in0[1], z_bot)),
                bm.verts.new((p_out0[0], p_out0[1], z_bot)),
                bm.verts.new((p_out1[0], p_out1[1], z_bot)),
                bm.verts.new((p_in1[0], p_in1[1], z_bot)),
            ]
            vt = [
                bm.verts.new((p_in0[0], p_in0[1], z_top)),
                bm.verts.new((p_out0[0], p_out0[1], z_top)),
                bm.verts.new((p_out1[0], p_out1[1], z_top)),
                bm.verts.new((p_in1[0], p_in1[1], z_top)),
            ]
            bm.faces.new(vt).material_index = 0
            bm.faces.new(list(reversed(vb))).material_index = 0
            for side in range(4):
                ns = (side + 1) % 4
                bm.faces.new((vb[side], vb[ns], vt[ns], vt[side])).material_index = 0

            # Under-tread steel mounting bracket near central post (mat_idx=1)
            cm, sm = math.cos(ang_mid), math.sin(ang_mid)
            _add_oriented_beam_bm(
                bm,
                (post_r * cm, post_r * sm, z_bot - 0.025),
                (0.45 * cm, 0.45 * sm, z_bot - 0.015),
                up_hint=(0.0, 0.0, 1.0),
                half_h=0.022,
                half_w=0.028,
                mat_idx=1,
            )

            # Outer vertical wooden handrail baluster every tread + helical handrail point
            hr_r = stair_r - 0.08
            hx, hy = hr_r * cm, hr_r * sm
            post_top_z = z_top + 0.92
            _add_oriented_beam_bm(
                bm,
                (hx, hy, z_top - 0.02),
                (hx, hy, post_top_z),
                up_hint=(cm, sm, 0.0),
                half_h=0.028,
                half_w=0.028,
                mat_idx=0,
            )
            handrail_pts.append((hx, hy, post_top_z))
        else:
            # Upper 5 treads (i=15..19): shattered/collapsed into jagged splintered stubs
            stub_idx = i - 15
            stub_lengths = [0.62, 0.48, 0.56, 0.42, 0.52]
            droop = [0.06, 0.11, 0.08, 0.14, 0.09][stub_idx]
            r_stub0 = stub_lengths[stub_idx]
            r_stub1 = max(0.28, r_stub0 - (0.14 if stub_idx % 2 == 0 else -0.10))
            r_stub_mid = (r_stub0 + r_stub1) * 0.5 + 0.12  # Jagged splinter tip

            p_in0 = (post_r * 0.92 * math.cos(ang0), post_r * 0.92 * math.sin(ang0))
            p_in1 = (post_r * 0.92 * math.cos(ang1), post_r * 0.92 * math.sin(ang1))
            p_o0 = (r_stub0 * math.cos(ang0), r_stub0 * math.sin(ang0))
            p_om = (r_stub_mid * math.cos(ang_mid), r_stub_mid * math.sin(ang_mid))
            p_o1 = (r_stub1 * math.cos(ang1), r_stub1 * math.sin(ang1))

            vb = [
                bm.verts.new((p_in0[0], p_in0[1], z_bot)),
                bm.verts.new((p_o0[0], p_o0[1], z_bot - droop)),
                bm.verts.new((p_om[0], p_om[1], z_bot - droop * 1.15)),
                bm.verts.new((p_o1[0], p_o1[1], z_bot - droop * 0.85)),
                bm.verts.new((p_in1[0], p_in1[1], z_bot)),
            ]
            vt = [
                bm.verts.new((p_in0[0], p_in0[1], z_top)),
                bm.verts.new((p_o0[0], p_o0[1], z_top - droop)),
                bm.verts.new((p_om[0], p_om[1], z_top - droop * 1.15)),
                bm.verts.new((p_o1[0], p_o1[1], z_top - droop * 0.85)),
                bm.verts.new((p_in1[0], p_in1[1], z_top)),
            ]
            bm.faces.new(vt).material_index = 0
            bm.faces.new(list(reversed(vb))).material_index = 0
            for side in range(5):
                ns = (side + 1) % 5
                bm.faces.new((vb[side], vb[ns], vt[ns], vt[side])).material_index = 0

            # Bent broken steel support bracket still sticking out of post
            cm, sm = math.cos(ang_mid), math.sin(ang_mid)
            _add_oriented_beam_bm(
                bm,
                (post_r * cm, post_r * sm, z_bot - 0.02),
                (0.42 * cm, 0.42 * sm, z_bot - 0.09 - droop * 0.5),
                up_hint=(0.0, 0.0, 1.0),
                half_h=0.020,
                half_w=0.024,
                mat_idx=1,
            )

    # Helical wooden handrail connecting intact lower balusters
    for k in range(len(handrail_pts) - 1):
        p0 = handrail_pts[k]
        p1 = handrail_pts[k + 1]
        _add_oriented_beam_bm(bm, p0, p1, up_hint=(0.0, 0.0, 1.0), half_h=0.036, half_w=0.042, mat_idx=0)
    # Snapped/hanging handrail tail at the collapse point (tread 14 -> 15)
    if handrail_pts:
        last_p = handrail_pts[-1]
        _add_oriented_beam_bm(
            bm,
            last_p,
            (last_p[0] * 0.86 - 0.18, last_p[1] * 0.86 + 0.12, last_p[2] - 0.34),
            up_hint=(0.0, 0.0, 1.0),
            half_h=0.034,
            half_w=0.038,
            mat_idx=0,
        )

    # 3. Rusted steel barricade gate & locked collar at the top rim (z=4.50..5.65, mat_idx=1)
    rim_r_in = 1.35
    rim_r_out = 1.48
    barricade_h = 1.15
    z_rim = total_h
    z_top_bar = z_rim + barricade_h

    # Heavy bolted steel collar ring around stairwell rim
    _add_arc_ring_segment(bm, rim_r_in, rim_r_out, z_rim - 0.04, z_rim + 0.12, 0, 48, total_segments=48, mat_idx=1)

    # 10 vertical steel barricade posts + top/mid horizontal perimeter rails + diamond lattice bars
    post_count = 10
    post_r_ring = 1.41
    ring_pts: list[tuple[float, float]] = []
    for k in range(post_count):
        ang = (2.0 * math.pi * k) / post_count
        ca, sa = math.cos(ang), math.sin(ang)
        px, py = post_r_ring * ca, post_r_ring * sa
        ring_pts.append((px, py))
        _add_oriented_beam_bm(
            bm,
            (px, py, z_rim),
            (px, py, z_top_bar),
            up_hint=(ca, sa, 0.0),
            half_h=0.032,
            half_w=0.032,
            mat_idx=1,
        )

    for k in range(post_count):
        nk = (k + 1) % post_count
        x0, y0 = ring_pts[k]
        x1, y1 = ring_pts[nk]
        # Top, mid, and low perimeter rails
        for rz in (z_rim + 0.14, z_rim + 0.62, z_top_bar - 0.04):
            _add_oriented_beam_bm(
                bm,
                (x0, y0, rz),
                (x1, y1, rz),
                up_hint=(0.0, 0.0, 1.0),
                half_h=0.024,
                half_w=0.024,
                mat_idx=1,
            )
        # Criss-cross diamond chainlink/barricade bars in each bay (keeps full visibility down!)
        _add_oriented_beam_bm(
            bm,
            (x0, y0, z_rim + 0.16),
            (x1, y1, z_top_bar - 0.06),
            up_hint=(0.0, 0.0, 1.0),
            half_h=0.011,
            half_w=0.011,
            mat_idx=1,
        )
        _add_oriented_beam_bm(
            bm,
            (x1, y1, z_rim + 0.16),
            (x0, y0, z_top_bar - 0.06),
            up_hint=(0.0, 0.0, 1.0),
            half_h=0.011,
            half_w=0.011,
            mat_idx=1,
        )

    # Heavy locked padlock & hasp plate on the front gate bay (k=0)
    gx0, gy0 = ring_pts[0]
    gx1, gy1 = ring_pts[1]
    mx, my = (gx0 + gx1) * 0.5, (gy0 + gy1) * 0.5
    _add_box_bm(bm, (mx - 0.08, my - 0.08, z_rim + 0.54), (mx + 0.08, my + 0.08, z_rim + 0.72), mat_idx=1)

    # 2 crossed steel security lock-bars spanning across the top opening at z=4.55 (visually locks entry)
    _add_oriented_beam_bm(
        bm,
        (-1.38, 0.0, z_rim + 0.06),
        (1.38, 0.0, z_rim + 0.06),
        up_hint=(0.0, 0.0, 1.0),
        half_h=0.025,
        half_w=0.032,
        mat_idx=1,
    )
    _add_oriented_beam_bm(
        bm,
        (0.0, -1.38, z_rim + 0.06),
        (0.0, 1.38, z_rim + 0.06),
        up_hint=(0.0, 0.0, 1.0),
        half_h=0.025,
        half_w=0.032,
        mat_idx=1,
    )

    stair_obj = _finalize_bm_to_object(bm, "wooden_spiral_staircase_broken", [timber, steel], smooth_angle_deg=35.0)

    # Solid Layer 1 collision proxy:
    # 1) Solid capped barricade cylinder (r=1.46, z=4.45..5.75) completely blocking player entry from above
    # 2) Central post collision cylinder (r=0.16, z=0.0..4.55)
    bm_col = bmesh.new()
    _add_cylinder_bm(bm_col, (0.0, 0.0, 0.0), 1.46, z_rim - 0.05, z_top_bar + 0.10, segments=24, mat_idx=0)
    _add_cylinder_bm(bm_col, (0.0, 0.0, 0.0), post_r + 0.02, 0.0, total_h + 0.05, segments=12, mat_idx=0)
    _make_collision_object_from_bm(bm_col, "wooden_spiral_staircase_broken-colonly")

    return export_godot_glb(_OUT_DIR / "wooden_spiral_staircase_broken.glb", export_animations=False)


def main() -> None:
    """Generate all 7 modular silo scaffolding shell & sub-level GLBs."""
    _OUT_DIR.mkdir(parents=True, exist_ok=True)
    build_scaffolding_wall()
    build_scaffolding_floor()
    build_destroyed_window_wall()
    build_window_wall_east()
    build_low_wall()
    build_sublevel_shell()
    build_broken_spiral_staircase()
    print("[SiloScaffoldingShellKit] All 7 GLBs generated successfully.")


if __name__ == "__main__":
    main()
