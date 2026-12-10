"""Headless Blender generator for Concrete Industrial Stairs (3.5m rise, 5.0m run, 1.5m wide, 20 steps).

Matches player/procedural_stairs_csg.gd local axes:
  - Origin (0, 0, 0) at bottom-start of stairs
  - Climbs along +X (0..5.0m) and +Z in Blender (+Y in Godot, 0..3.5m)
  - Centered along Y in Blender (Z in Godot, -0.75..+0.75m)

Exports to assets/models/concrete_stairs_3m5/concrete_stairs_3m5.glb.
"""

from __future__ import annotations

import math
import os
import sys
import bpy
import bmesh
from mathutils import Euler, Matrix

_BLENDER_DIR: str = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
if _BLENDER_DIR not in sys.path:
    sys.path.insert(0, _BLENDER_DIR)

from common.garage_pbr import apply_metric_box_uv, bevel_sharp_edges, load_project_pbr  # noqa: E402

REPO_ROOT: str = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
OUT_DIR: str = os.path.join(REPO_ROOT, "assets", "models", "concrete_stairs_3m5")

TOTAL_LENGTH: float = 5.0
TOTAL_HEIGHT: float = 3.5
WIDTH: float = 1.5
STEPS: int = 20
GAP: float = 0.0025


def clear_scene() -> None:
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for col in (bpy.data.meshes, bpy.data.materials, bpy.data.images):
        for blk in list(col):
            if blk.users == 0:
                col.remove(blk)


def add_oriented_box(
    bm: bmesh.types.BMesh,
    center: tuple[float, float, float],
    size: tuple[float, float, float],
    rot_euler: tuple[float, float, float] = (0.0, 0.0, 0.0),
    mat_idx: int = 0,
) -> None:
    m = (
        Matrix.Translation(center)
        @ Euler(rot_euler, "XYZ").to_matrix().to_4x4()
        @ Matrix.Diagonal((size[0], size[1], size[2], 1.0))
    )
    res = bmesh.ops.create_cube(bm, size=1.0, matrix=m)
    vset = set(res["verts"])
    for f in bm.faces:
        if all(v in vset for v in f.verts):
            f.material_index = mat_idx


def add_box(
    bm: bmesh.types.BMesh,
    p0: tuple[float, float, float],
    p1: tuple[float, float, float],
    mat_idx: int = 0,
) -> None:
    x0, y0, z0 = p0
    x1, y1, z1 = p1
    cx, cy, cz = (x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5
    sx, sy, sz = abs(x1 - x0), abs(y1 - y0), abs(z1 - z0)
    if sx < 1e-4 or sy < 1e-4 or sz < 1e-4:
        return
    add_oriented_box(bm, (cx, cy, cz), (sx, sy, sz), (0.0, 0.0, 0.0), mat_idx)


def add_cylinder(
    bm: bmesh.types.BMesh,
    p_start: tuple[float, float, float],
    p_end: tuple[float, float, float],
    radius: float,
    segments: int = 10,
    mat_idx: int = 1,
) -> None:
    import mathutils

    v0 = mathutils.Vector(p_start)
    v1 = mathutils.Vector(p_end)
    delta = v1 - v0
    length = delta.length
    if length < 1e-4:
        return
    mid = (v0 + v1) * 0.5
    rot = delta.normalized().to_track_quat("Z", "Y").to_matrix().to_4x4()
    m = Matrix.Translation(mid) @ rot
    res = bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segments,
        radius1=radius,
        radius2=radius,
        depth=length,
        matrix=m,
    )
    vset = set(res["verts"])
    for f in bm.faces:
        if all(v in vset for v in f.verts):
            f.material_index = mat_idx


def build_stairs() -> None:
    clear_scene()
    m_concrete = load_project_pbr(
        "vertical_weathered_concrete",
        "M_Stairs_Concrete",
        metallic_fallback=0.0,
        roughness_fallback=0.88,
        normal_strength=0.20,
    )
    m_steel = load_project_pbr(
        "rusted_steel",
        "M_Stairs_Steel",
        metallic_fallback=0.75,
        roughness_fallback=0.78,
        normal_strength=0.20,
    )

    bm = bmesh.new()
    hw = WIDTH * 0.5
    inner_hw = hw - 0.065  # Leave 65mm on each side for steel stringers
    step_h = TOTAL_LENGTH / float(STEPS)
    step_v = TOTAL_HEIGHT / float(STEPS)

    slope_angle = math.atan2(TOTAL_HEIGHT, TOTAL_LENGTH)  # ~34.99 deg
    slope_len = math.hypot(TOTAL_LENGTH, TOTAL_HEIGHT)
    sin_a = math.sin(slope_angle)
    cos_a = math.cos(slope_angle)

    # 1. Angled underside concrete soffit slab (from (0,0) to (5.0, 3.5), thickness 0.22m below step roots)
    soffit_thick = 0.22
    soffit_offset = soffit_thick * 0.5 + 0.04
    soffit_cx = TOTAL_LENGTH * 0.5 + soffit_offset * sin_a
    soffit_cz = TOTAL_HEIGHT * 0.5 - soffit_offset * cos_a
    add_oriented_box(
        bm,
        (soffit_cx, 0.0, soffit_cz),
        (slope_len, inner_hw * 2.0, soffit_thick),
        (0.0, -slope_angle, 0.0),
        mat_idx=0,
    )

    # 2. 20 poured concrete steps + rusted steel nosings
    for i in range(STEPS):
        x0 = i * step_h
        x1 = (i + 1) * step_h
        z_top = (i + 1) * step_v
        z_bot = max(0.0, i * step_v - 0.14)
        # Concrete step block (with 2.5mm gap from adjacent stringers)
        add_box(bm, (x0 + GAP * 0.5, -inner_hw + GAP, z_bot), (x1 - GAP * 0.5, inner_hw - GAP, z_top), mat_idx=0)
        # Rusted steel anti-slip nosing strip on front lip of each step
        add_box(
            bm,
            (x0 - 0.008, -inner_hw + 0.01, z_top - 0.018),
            (x0 + 0.028, inner_hw - 0.01, z_top + 0.003),
            mat_idx=1,
        )

    # 3. Left & Right heavy steel channel stringers
    str_thick = 0.055
    str_height = 0.28
    str_cx = TOTAL_LENGTH * 0.5 + 0.05 * sin_a
    str_cz = TOTAL_HEIGHT * 0.5 - 0.05 * cos_a
    for sy in (-1.0, 1.0):
        cy = sy * (hw - str_thick * 0.5)
        add_oriented_box(
            bm,
            (str_cx, cy, str_cz),
            (slope_len + 0.08, str_thick, str_height),
            (0.0, -slope_angle, 0.0),
            mat_idx=1,
        )

    # 4. Industrial pipe handrails on both sides
    rail_h = 0.95
    mid_rail_h = 0.50
    for sy in (-1.0, 1.0):
        ry = sy * (hw - str_thick * 0.5)
        # Stanchion posts at steps 0, 5, 10, 15, 19
        for idx in (0, 5, 10, 15, STEPS - 1):
            px = (idx + 0.5) * step_h
            pz_base = (idx + 0.5) * step_v
            add_cylinder(bm, (px, ry, pz_base), (px, ry, pz_base + rail_h), radius=0.019, segments=10, mat_idx=1)

        # Top handrail pipe + mid-rail pipe
        x_start, x_end = 0.5 * step_h, (STEPS - 0.5) * step_h
        z_start, z_end = 0.5 * step_v, (STEPS - 0.5) * step_v
        add_cylinder(bm, (x_start, ry, z_start + rail_h), (x_end, ry, z_end + rail_h), radius=0.022, segments=12, mat_idx=1)
        add_cylinder(bm, (x_start, ry, z_start + mid_rail_h), (x_end, ry, z_end + mid_rail_h), radius=0.015, segments=10, mat_idx=1)

    os.makedirs(OUT_DIR, exist_ok=True)
    bevel_sharp_edges(bm, offset=0.0025, angle_deg=35.0)
    mesh = bpy.data.meshes.new("ConcreteStairs3m5")
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = False
    thresh = math.radians(38.0)
    for e in bm.edges:
        if len(e.link_faces) == 2 and e.calc_face_angle(0.0) <= thresh:
            e.smooth = True
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new("ConcreteStairs3m5", mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(m_concrete)
    obj.data.materials.append(m_steel)
    apply_metric_box_uv(obj, tiles_per_m=0.6)

    out_path = os.path.join(OUT_DIR, "concrete_stairs_3m5.glb")
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format="GLB",
        use_selection=False,
        export_apply=True,
        export_yup=True,
        export_materials="EXPORT",
        export_normals=True,
        export_texcoords=True,
    )
    print(f"[concrete_stairs_3m5] Exported: {out_path}")


if __name__ == "__main__":
    build_stairs()
