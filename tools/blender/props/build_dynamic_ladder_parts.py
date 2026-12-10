"""Headless Blender generator for Dynamic Metal Ladder modular parts (`dynamic_metal_ladder`).

Exports to `assets/models/dynamic_metal_ladder/`:
1. `ladder_rail_1m.glb`: 1.00m vertical C-channel steel rail centered Y in [-0.5, 0.5] (Blender Z in [-0.5, 0.5])
2. `ladder_rung.glb`: 0.60m anti-slip rung along X in [-0.30, 0.30] with end collars
3. `ladder_bracket.glb`: wall standoff U-bracket extending -Z in Godot (+Y in Blender)
4. `asset_manifest.json`

Usage:
    /snap/bin/blender --background --python tools/blender/props/build_dynamic_ladder_parts.py
"""

from __future__ import annotations

import json
import math
import sys
from pathlib import Path
from typing import Any

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

BLENDER_TOOLS_DIR: Path = Path(__file__).resolve().parents[1]
if str(BLENDER_TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(BLENDER_TOOLS_DIR))

from common.exporter import clean_scene, export_godot_glb  # noqa: E402
from common.garage_pbr import apply_metric_box_uv, bevel_sharp_edges, load_project_pbr  # noqa: E402

REPO_ROOT: Path = Path(__file__).resolve().parents[3]
OUT_DIR: Path = REPO_ROOT / "assets" / "models" / "dynamic_metal_ladder"


def _add_box(
    bm: bmesh.types.BMesh,
    center: tuple[float, float, float],
    size: tuple[float, float, float],
    mat_idx: int = 0,
    rot_euler: tuple[float, float, float] = (0.0, 0.0, 0.0),
) -> None:
    xform = (
        Matrix.Translation(Vector(center))
        @ Euler(rot_euler, "XYZ").to_matrix().to_4x4()
        @ Matrix.Diagonal((size[0], size[1], size[2], 1.0))
    )
    res = bmesh.ops.create_cube(bm, size=1.0, matrix=xform)
    vset = set(res["verts"])
    for f in bm.faces:
        if all(v in vset for v in f.verts):
            f.material_index = mat_idx


def _add_cyl(
    bm: bmesh.types.BMesh,
    p0: tuple[float, float, float],
    p1: tuple[float, float, float],
    r: float,
    segments: int = 10,
    mat_idx: int = 0,
) -> None:
    v0, v1 = Vector(p0), Vector(p1)
    delta = v1 - v0
    mid = (v0 + v1) * 0.5
    quat = Vector((0.0, 0.0, 1.0)).rotation_difference(delta.normalized())
    xform = Matrix.Translation(mid) @ quat.to_matrix().to_4x4()
    res = bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segments,
        radius1=r,
        radius2=r,
        depth=delta.length,
        matrix=xform,
    )
    vset = set(res["verts"])
    for f in bm.faces:
        if all(v in vset for v in f.verts):
            f.material_index = mat_idx


def _export_part(
    bm: bmesh.types.BMesh,
    name: str,
    mats: list[bpy.types.Material],
    bevel_offset: float = 0.002,
) -> dict[str, Any]:
    for obj in list(bpy.context.scene.objects):
        bpy.data.objects.remove(obj, do_unlink=True)

    bevel_sharp_edges(bm, offset=bevel_offset, angle_deg=35.0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = False
    for e in bm.edges:
        if len(e.link_faces) == 2 and e.calc_face_angle(0.0) <= math.radians(38.0):
            e.smooth = True

    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    for mat in mats:
        mesh.materials.append(mat)

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)

    apply_metric_box_uv(obj, tiles_per_m=1.2)

    tri_count = sum(max(0, len(p.vertices) - 2) for p in mesh.polygons)
    coords = [v.co for v in mesh.vertices]
    xs = [c.x for c in coords]
    ys = [c.y for c in coords]
    zs = [c.z for c in coords]
    dims_godot = [
        round(max(xs) - min(xs), 4),
        round(max(zs) - min(zs), 4),
        round(max(ys) - min(ys), 4),
    ]

    glb_path = OUT_DIR / f"{name}.glb"
    export_godot_glb(glb_path, export_animations=False, only_selected=True)

    bpy.data.objects.remove(obj, do_unlink=True)
    bpy.data.meshes.remove(mesh)

    return {
        "name": name,
        "glb": f"assets/models/dynamic_metal_ladder/{name}.glb",
        "tri_count": tri_count,
        "uv_layers": 1,
        "dimensions_m": dims_godot,
        "collision_hint": "box_primitives",
    }


def build_rail_1m(mats: list[bpy.types.Material]) -> dict[str, Any]:
    """1.00m vertical C-channel steel rail centered in Z in [-0.5, 0.5] (Godot Y in [-0.5, 0.5])."""
    bm = bmesh.new()
    # C-channel opening inward/outward: back web + front & back flanges
    web_t = 0.010
    w = 0.044
    d = 0.072
    h = 1.000
    # Outer vertical web along X = -w/2 + web_t/2
    _add_box(bm, (-w * 0.5 + web_t * 0.5, 0.0, 0.0), (web_t, d, h), mat_idx=0)
    # Front and rear return flanges
    flange_w = w - web_t
    _add_box(bm, (web_t * 0.5, -d * 0.5 + web_t * 0.5, 0.0), (flange_w, web_t, h), mat_idx=0)
    _add_box(bm, (web_t * 0.5, d * 0.5 - web_t * 0.5, 0.0), (flange_w, web_t, h), mat_idx=0)
    return _export_part(bm, "ladder_rail_1m", mats, bevel_offset=0.002)


def build_rung(mats: list[bpy.types.Material]) -> dict[str, Any]:
    """0.60m anti-slip rung along X in [-0.30, 0.30] with end collars."""
    bm = bmesh.new()
    # Core octagonal steel bar
    _add_cyl(bm, (-0.285, 0.0, 0.0), (0.285, 0.0, 0.0), r=0.016, segments=8, mat_idx=0)

    # Anti-slip raised tread cleats along top (+Z)
    num_cleats = 10
    for i in range(num_cleats):
        cx = -0.225 + (0.450 * i) / float(num_cleats - 1)
        _add_box(bm, (cx, 0.0, 0.015), (0.018, 0.022, 0.006), mat_idx=1)

    # End mounting collars & flange rings at X = +-0.292
    for sx in (-1.0, 1.0):
        _add_cyl(
            bm,
            (sx * 0.276, 0.0, 0.0),
            (sx * 0.300, 0.0, 0.0),
            r=0.024,
            segments=10,
            mat_idx=1,
        )

    return _export_part(bm, "ladder_rung", mats, bevel_offset=0.0015)


def build_bracket(mats: list[bpy.types.Material]) -> dict[str, Any]:
    """Wall standoff U-bracket wrapping rail at Y=0 and extending +Y in Blender (-Z in Godot)."""
    bm = bmesh.new()
    standoff = 0.18
    arm_h = 0.036
    arm_t = 0.010

    # U-bracket saddle around rail at Y=0 (X in [-0.032, +0.032], Y in [-0.038, +0.042])
    _add_box(bm, (-0.027, 0.002, 0.0), (arm_t, 0.080, arm_h), mat_idx=0)
    _add_box(bm, (0.027, 0.002, 0.0), (arm_t, 0.080, arm_h), mat_idx=0)
    _add_box(bm, (0.0, 0.042, 0.0), (0.064, arm_t, arm_h), mat_idx=0)

    # Standoff neck extending toward wall (+Y in Blender -> -Z in Godot)
    _add_box(bm, (-0.022, 0.042 + standoff * 0.5, 0.0), (arm_t, standoff, arm_h), mat_idx=0)
    _add_box(bm, (0.022, 0.042 + standoff * 0.5, 0.0), (arm_t, standoff, arm_h), mat_idx=0)

    # Wall anchor plate + 2 rusted mounting bolts at Y = 0.042 + standoff
    wall_y = 0.042 + standoff
    _add_box(bm, (0.0, wall_y + 0.006, 0.0), (0.095, 0.012, 0.115), mat_idx=1)
    for bz in (-0.036, 0.036):
        _add_cyl(bm, (0.0, wall_y - 0.004, bz), (0.0, wall_y + 0.014, bz), r=0.008, segments=6, mat_idx=1)

    return _export_part(bm, "ladder_bracket", mats, bevel_offset=0.002)


def main() -> None:
    """Build all 3 dynamic_metal_ladder GLBs and write asset_manifest.json."""
    clean_scene()
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    m_galv = load_project_pbr(
        "weathered_galvanized_steel",
        mat_name="M_LadderGalv",
        metallic_fallback=0.82,
        roughness_fallback=0.48,
        normal_strength=0.22,
    )
    m_rust = load_project_pbr(
        "rusted_steel",
        mat_name="M_LadderHardware",
        metallic_fallback=0.72,
        roughness_fallback=0.65,
        normal_strength=0.22,
    )
    mats = [m_galv, m_rust]
    entries = [
        build_rail_1m(mats),
        build_rung(mats),
        build_bracket(mats),
    ]
    manifest = {
        "kit": "dynamic_metal_ladder",
        "assets": {e["name"]: e for e in entries},
    }
    manifest_path = OUT_DIR / "asset_manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    for e in entries:
        print(
            f"[dynamic_metal_ladder] {e['name']}: tris={e['tri_count']}, "
            f"uvs={e['uv_layers']}, dims_m={e['dimensions_m']}"
        )


if __name__ == "__main__":
    main()
