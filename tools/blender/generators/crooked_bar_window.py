"""Headless Blender generator for Crooked Metal Bar Window (5.0m x 2.4m x 0.24m).

Exports to assets/models/crooked_bar_window/crooked_bar_window.glb.
Centered at (0, 0, 0): X in [-2.5, 2.5], Y in [-0.12, 0.12], Z in [-1.2, 1.2].
"""

from __future__ import annotations

import math
import os
import random
import sys
import bpy
import bmesh
from mathutils import Matrix, Vector

_BLENDER_DIR: str = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
if _BLENDER_DIR not in sys.path:
    sys.path.insert(0, _BLENDER_DIR)

from common.garage_pbr import apply_metric_box_uv, bevel_sharp_edges, load_project_pbr  # noqa: E402

REPO_ROOT: str = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
OUT_DIR: str = os.path.join(REPO_ROOT, "assets", "models", "crooked_bar_window")

W: float = 5.0
H: float = 2.4
D: float = 0.24
FRAME_T: float = 0.10
GAP: float = 0.0025


def clear_scene() -> None:
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for col in (bpy.data.meshes, bpy.data.materials, bpy.data.images):
        for blk in list(col):
            if blk.users == 0:
                col.remove(blk)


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
    m = Matrix.Translation((cx, cy, cz)) @ Matrix.Diagonal((sx, sy, sz, 1.0))
    res = bmesh.ops.create_cube(bm, size=1.0, matrix=m)
    vset = set(res["verts"])
    for f in bm.faces:
        if all(v in vset for v in f.verts):
            f.material_index = mat_idx


def add_segment(
    bm: bmesh.types.BMesh,
    p0: tuple[float, float, float],
    p1: tuple[float, float, float],
    radius: float,
    segments: int = 8,
    mat_idx: int = 0,
) -> None:
    v0 = Vector(p0)
    v1 = Vector(p1)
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


def build_window() -> None:
    clear_scene()
    m_rust = load_project_pbr(
        "rusted_steel",
        "M_Window_RustedIron",
        metallic_fallback=0.75,
        roughness_fallback=0.80,
        normal_strength=0.20,
    )
    m_frame = load_project_pbr(
        "rail_weathered_steel",
        "M_Window_Frame",
        metallic_fallback=0.70,
        roughness_fallback=0.75,
        normal_strength=0.20,
    )

    bm = bmesh.new()
    hw, hh, hd = W * 0.5, H * 0.5, D * 0.5
    rng = random.Random(4207)

    # 1. Weathered bolted steel perimeter frame (left/right jambs + top/bottom sills)
    add_box(bm, (-hw, -hd, -hh), (-hw + FRAME_T, hd, hh), mat_idx=1)
    add_box(bm, (hw - FRAME_T, -hd, -hh), (hw, hd, hh), mat_idx=1)
    add_box(bm, (-hw + FRAME_T + GAP, -hd, -hh), (hw - FRAME_T - GAP, hd, -hh + FRAME_T), mat_idx=1)
    add_box(bm, (-hw + FRAME_T + GAP, -hd, hh - FRAME_T), (hw - FRAME_T - GAP, hd, hh), mat_idx=1)

    # Bolted anchor plates / hex bolt heads on front & back of frame
    for bx in (-hw + 0.05, -1.25, 0.0, 1.25, hw - 0.05):
        for bz in (-hh + 0.05, hh - 0.05):
            add_box(bm, (bx - 0.025, -hd - 0.008, bz - 0.025), (bx + 0.025, -hd + 0.001, bz + 0.025), mat_idx=0)
            add_box(bm, (bx - 0.025, hd - 0.001, bz - 0.025), (bx + 0.025, hd + 0.008, bz + 0.025), mat_idx=0)

    # 2. Two warped horizontal tie bars (segmented so they visibly bow/warp)
    tie_x_pts = [-hw + FRAME_T - 0.01, -1.2, 0.0, 1.2, hw - FRAME_T + 0.01]
    for tz_base, y_off in ((-0.40, 0.028), (0.40, -0.028)):
        pts: list[tuple[float, float, float]] = []
        for idx, tx in enumerate(tie_x_pts):
            if idx in (0, len(tie_x_pts) - 1):
                pts.append((tx, y_off, tz_base))
            else:
                pts.append((tx, y_off + rng.uniform(-0.022, 0.022), tz_base + rng.uniform(-0.025, 0.025)))
        for i in range(len(pts) - 1):
            add_segment(bm, pts[i], pts[i + 1], radius=0.016, segments=8, mat_idx=0)

    # 3. 19 visibly crooked, bent, unevenly tilted/spaced vertical iron bars
    num_bars = 19
    inner_w = W - 2.0 * FRAME_T
    z_bot = -hh + FRAME_T - 0.01
    z_top = hh - FRAME_T + 0.01
    for i in range(num_bars):
        t = (i + 0.5) / float(num_bars)
        base_x = -inner_w * 0.5 + t * inner_w + rng.uniform(-0.032, 0.032)
        tilt_x = rng.uniform(-0.045, 0.045)
        y_base = rng.uniform(-0.025, 0.025)
        bend_x1 = rng.uniform(-0.040, 0.040)
        bend_y1 = rng.uniform(-0.045, 0.045)
        bend_x2 = rng.uniform(-0.035, 0.035)
        bend_y2 = rng.uniform(-0.045, 0.045)
        rad = rng.uniform(0.015, 0.020)

        p0 = (base_x - tilt_x, y_base, z_bot)
        p1 = (base_x + bend_x1, y_base + bend_y1, -0.38 + rng.uniform(-0.08, 0.08))
        p2 = (base_x + bend_x2, y_base + bend_y2, 0.38 + rng.uniform(-0.08, 0.08))
        p3 = (base_x + tilt_x, y_base + rng.uniform(-0.02, 0.02), z_top)

        add_segment(bm, p0, p1, radius=rad, segments=8, mat_idx=0)
        add_segment(bm, p1, p2, radius=rad, segments=8, mat_idx=0)
        add_segment(bm, p2, p3, radius=rad, segments=8, mat_idx=0)

    os.makedirs(OUT_DIR, exist_ok=True)
    bevel_sharp_edges(bm, offset=0.0025, angle_deg=35.0)
    mesh = bpy.data.meshes.new("CrookedBarWindow")
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = False
    thresh = math.radians(38.0)
    for e in bm.edges:
        if len(e.link_faces) == 2 and e.calc_face_angle(0.0) <= thresh:
            e.smooth = True
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new("CrookedBarWindow", mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(m_rust)
    obj.data.materials.append(m_frame)
    apply_metric_box_uv(obj, tiles_per_m=0.8)

    out_path = os.path.join(OUT_DIR, "crooked_bar_window.glb")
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
    print(f"[crooked_bar_window] Exported: {out_path}")


if __name__ == "__main__":
    build_window()
