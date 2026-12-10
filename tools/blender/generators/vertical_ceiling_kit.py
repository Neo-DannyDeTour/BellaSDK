"""Headless Blender generator for Multi-Level Ceiling Kit (4 modular pieces).

Exports to assets/models/vertical_ceiling_kit/:
  - ceiling_grate_panel_4x4.glb   (4.0 x 4.0 x 0.08m)
  - ceiling_grate_broken_4x4.glb  (4.0 x 4.0 x 0.60m)
  - ceiling_steel_bracing_4m.glb  (4.0 x 4.0 x 0.45m)
  - ceiling_pipe_cluster_4m.glb   (4.0m length overhead pipe run)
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
OUT_DIR: str = os.path.join(REPO_ROOT, "assets", "models", "vertical_ceiling_kit")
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
    if sx < 1e-4 or sy < 1e-4 or sz < 1e-4:
        return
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
    segments: int = 12,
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


def export_mesh(name: str, bm: bmesh.types.BMesh, mats: list[bpy.types.Material], filename: str) -> None:
    os.makedirs(OUT_DIR, exist_ok=True)
    bevel_sharp_edges(bm, offset=0.0025, angle_deg=35.0)
    mesh = bpy.data.meshes.new(name)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = False
    thresh = math.radians(38.0)
    for e in bm.edges:
        if len(e.link_faces) == 2 and e.calc_face_angle(0.0) <= thresh:
            e.smooth = True
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    for m in mats:
        obj.data.materials.append(m)
    apply_metric_box_uv(obj, tiles_per_m=0.8)

    out_path = os.path.join(OUT_DIR, filename)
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
    print(f"[vertical_ceiling_kit] Exported: {out_path}")


def load_kit_mats() -> tuple[bpy.types.Material, bpy.types.Material]:
    m_rust = load_project_pbr(
        "rusted_steel",
        "M_Ceiling_RustedSteel",
        metallic_fallback=0.75,
        roughness_fallback=0.78,
        normal_strength=0.20,
    )
    m_galv = load_project_pbr(
        "weathered_galvanized_steel",
        "M_Ceiling_GalvSteel",
        metallic_fallback=0.70,
        roughness_fallback=0.65,
        normal_strength=0.20,
    )
    return m_rust, m_galv


def build_grate_panel() -> None:
    clear_scene()
    m_rust, m_galv = load_kit_mats()
    bm = bmesh.new()

    # 4.0 x 4.0 x 0.08m
    hw, hd, hh = 2.0, 2.0, 0.04
    frame_w = 0.09
    # Outer perimeter frame
    add_box(bm, (-hw, -hd, -hh), (-hw + frame_w, hd, hh), 0)
    add_box(bm, (hw - frame_w, -hd, -hh), (hw, hd, hh), 0)
    add_box(bm, (-hw + frame_w + GAP, -hd, -hh), (hw - frame_w - GAP, -hd + frame_w, hh), 0)
    add_box(bm, (-hw + frame_w + GAP, hd - frame_w, -hh), (hw - frame_w - GAP, hd, hh), 0)

    # Interior sub-beams at x = -0.68, +0.68
    for bx in (-0.68, 0.68):
        add_box(bm, (bx - 0.03, -hd + frame_w + GAP, -hh + 0.005), (bx + 0.03, hd - frame_w - GAP, hh - 0.005), 0)

    # Open grid slats: 15 bars along X (upper half of grate) and 15 bars along Y (lower half, zero overlap)
    n_bars = 15
    span = 2.0 - frame_w - GAP
    for i in range(n_bars):
        pos = -span + (i + 0.5) * (2.0 * span / float(n_bars))
        add_box(bm, (-span, pos - 0.012, 0.002), (span, pos + 0.012, hh - 0.008), 1)
        add_box(bm, (pos - 0.012, -span, -hh + 0.008), (pos + 0.012, span, -0.002), 1)

    export_mesh("CeilingGratePanel4x4", bm, [m_rust, m_galv], "ceiling_grate_panel_4x4.glb")


def build_grate_broken() -> None:
    clear_scene()
    m_rust, m_galv = load_kit_mats()
    bm = bmesh.new()
    rng = random.Random(9012)

    # 4.0 x 4.0 x 0.60m (z in [-0.52, +0.08], top rim at z = +0.04)
    hw, hd, hh = 2.0, 2.0, 0.04
    frame_w = 0.09
    add_box(bm, (-hw, -hd, -hh), (-hw + frame_w, hd, hh), 0)
    add_box(bm, (hw - frame_w, -hd, -hh), (hw, hd, hh), 0)
    add_box(bm, (-hw + frame_w + GAP, -hd, -hh), (hw - frame_w - GAP, -hd + frame_w, hh), 0)
    add_box(bm, (-hw + frame_w + GAP, hd - frame_w, -hh), (hw - frame_w - GAP, hd, hh), 0)

    # Broken/caved-in hole in center (radius ~ 1.05m): intact perimeter bars + snapped dangling stubs
    n_bars = 15
    span = 2.0 - frame_w - GAP
    hole_r = 1.05
    for i in range(n_bars):
        pos = -span + (i + 0.5) * (2.0 * span / float(n_bars))
        if abs(pos) >= hole_r:
            add_box(bm, (-span, pos - 0.012, 0.002), (span, pos + 0.012, hh - 0.008), 1)
            add_box(bm, (pos - 0.012, -span, -hh + 0.008), (pos + 0.012, span, -0.002), 1)
        else:
            # Snapped dangling bar stubs around the caved-in hole
            cut = math.sqrt(max(0.05, hole_r * hole_r - pos * pos)) * 0.85
            # Left stub bending downward
            add_segment(bm, (-span, pos, 0.01), (-cut - 0.15, pos, 0.0), radius=0.014, segments=6, mat_idx=1)
            add_segment(
                bm,
                (-cut - 0.15, pos, 0.0),
                (-cut + rng.uniform(0.05, 0.18), pos + rng.uniform(-0.08, 0.08), -rng.uniform(0.28, 0.50)),
                radius=0.014,
                segments=6,
                mat_idx=1,
            )
            # Right stub bending downward
            add_segment(bm, (span, pos, 0.01), (cut + 0.15, pos, 0.0), radius=0.014, segments=6, mat_idx=1)
            add_segment(
                bm,
                (cut + 0.15, pos, 0.0),
                (cut - rng.uniform(0.05, 0.18), pos + rng.uniform(-0.08, 0.08), -rng.uniform(0.25, 0.48)),
                radius=0.014,
                segments=6,
                mat_idx=1,
            )

    export_mesh("CeilingGrateBroken4x4", bm, [m_rust, m_galv], "ceiling_grate_broken_4x4.glb")


def build_steel_bracing() -> None:
    clear_scene()
    m_rust, m_galv = load_kit_mats()
    bm = bmesh.new()

    # 4.0 x 4.0 x 0.45m (z in [-0.225, +0.225])
    hw, hd, hz = 2.0, 2.0, 0.225
    flange_t = 0.028
    flange_w = 0.22
    web_t = 0.024

    # Two main steel I-beams along X at y = -1.85 and y = +1.85
    for sy in (-1.0, 1.0):
        by = sy * (hd - flange_w * 0.5)
        add_box(bm, (-hw, by - flange_w * 0.5, hz - flange_t), (hw, by + flange_w * 0.5, hz), 0)
        add_box(bm, (-hw, by - flange_w * 0.5, -hz), (hw, by + flange_w * 0.5, -hz + flange_t), 0)
        add_box(bm, (-hw, by - web_t * 0.5, -hz + flange_t + GAP), (hw, by + web_t * 0.5, hz - flange_t - GAP), 0)

    # Transverse cross-beams at x = -1.85, 0.0, +1.85
    inner_y = hd - flange_w - GAP
    for bx in (-1.85, 0.0, 1.85):
        add_box(bm, (bx - 0.07, -inner_y, hz - 0.03), (bx + 0.07, inner_y, hz - 0.005), 1)
        add_box(bm, (bx - 0.07, -inner_y, -hz + 0.005), (bx + 0.07, inner_y, -hz + 0.03), 1)
        add_box(bm, (bx - 0.015, -inner_y, -hz + 0.032), (bx + 0.015, inner_y, hz - 0.032), 1)

    # Diagonal X-bracing struts across both sub-bays
    for x0, x1 in ((-1.80, -0.05), (0.05, 1.80)):
        add_segment(bm, (x0, -inner_y, 0.0), (x1, inner_y, 0.0), radius=0.032, segments=8, mat_idx=0)
        add_segment(bm, (x0, inner_y, 0.0), (x1, -inner_y, 0.0), radius=0.032, segments=8, mat_idx=0)

    export_mesh("CeilingSteelBracing4m", bm, [m_rust, m_galv], "ceiling_steel_bracing_4m.glb")


def build_pipe_cluster() -> None:
    clear_scene()
    m_rust, m_galv = load_kit_mats()
    bm = bmesh.new()

    # 4.0m length along X (-2.0 to +2.0)
    hl = 2.0
    # 1. Thick 0.35m diameter insulated duct pipe (radius 0.175m) at y = -0.15, z = 0.0
    add_segment(bm, (-hl, -0.15, 0.0), (hl, -0.15, 0.0), radius=0.175, segments=16, mat_idx=1)
    # Flanged seam rings every 1.0m
    for fx in (-1.5, -0.5, 0.5, 1.5):
        add_segment(bm, (fx - 0.025, -0.15, 0.0), (fx + 0.025, -0.15, 0.0), radius=0.192, segments=16, mat_idx=0)

    # 2. Two 0.14m diameter steel pipes (radius 0.07m) at y = +0.18 and y = +0.36
    for py, pz in ((0.18, 0.04), (0.36, -0.04)):
        add_segment(bm, (-hl, py, pz), (hl, py, pz), radius=0.07, segments=12, mat_idx=0)
        for fx in (-1.95, 0.0, 1.95):
            add_segment(bm, (fx - 0.02, py, pz), (fx + 0.02, py, pz), radius=0.085, segments=12, mat_idx=1)

    # 3. Small 0.06m diameter conduit bundle (radius 0.03m)
    for py, pz in ((-0.38, -0.08), (-0.38, 0.04)):
        add_segment(bm, (-hl, py, pz), (hl, py, pz), radius=0.03, segments=10, mat_idx=1)

    # 4. Three heavy flanged saddle hangers / Unistrut trapeze brackets
    for hx in (-1.5, 0.0, 1.5):
        add_box(bm, (hx - 0.035, -0.46, 0.19), (hx + 0.035, 0.46, 0.24), 0)
        add_box(bm, (hx - 0.03, -0.46, -0.22), (hx + 0.03, -0.41, 0.19), 0)
        add_box(bm, (hx - 0.03, 0.41, -0.22), (hx + 0.03, 0.46, 0.19), 0)
        add_box(bm, (hx - 0.03, -0.41 + GAP, -0.22), (hx + 0.03, 0.41 - GAP, -0.18), 0)

    export_mesh("CeilingPipeCluster4m", bm, [m_rust, m_galv], "ceiling_pipe_cluster_4m.glb")


def main() -> None:
    build_grate_panel()
    build_grate_broken()
    build_steel_bracing()
    build_pipe_cluster()


if __name__ == "__main__":
    main()
