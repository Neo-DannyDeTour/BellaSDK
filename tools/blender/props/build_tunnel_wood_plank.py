"""Headless Blender generator for heavy weathered timber scaffold plank (`tunnel_wood_plank`).

Exports to `assets/models/tunnel_wood_plank/`:
- `tunnel_wood_plank.glb`: 0.62m W x 0.09m H x 2.30m L beveled heavy weathered timber scaffold plank
  with lengthwise wood grain UV (`V` along 2.30m length) + rusted iron end bands & carriage bolts.
- `asset_manifest.json`

Usage:
    /snap/bin/blender --background --python tools/blender/props/build_tunnel_wood_plank.py
"""

from __future__ import annotations

import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

BLENDER_TOOLS_DIR: Path = Path(__file__).resolve().parents[1]
if str(BLENDER_TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(BLENDER_TOOLS_DIR))

from common.exporter import clean_scene, export_godot_glb  # noqa: E402
from common.garage_pbr import bevel_sharp_edges, load_project_pbr  # noqa: E402

REPO_ROOT: Path = Path(__file__).resolve().parents[3]
OUT_DIR: Path = REPO_ROOT / "assets" / "models" / "tunnel_wood_plank"

PLANK_W: float = 0.62
PLANK_H: float = 0.09
PLANK_L: float = 2.30


def _add_box(
    bm: bmesh.types.BMesh,
    center: tuple[float, float, float],
    size: tuple[float, float, float],
    mat_idx: int,
) -> None:
    xform = Matrix.Translation(Vector(center)) @ Matrix.Diagonal((size[0], size[1], size[2], 1.0))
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
    segments: int = 8,
    mat_idx: int = 1,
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


def _apply_lengthwise_wood_uv(obj: bpy.types.Object, tiles_per_m: float = 0.8) -> None:
    """Map UVs so vertical wood grain (V) runs strictly along the 2.30m plank length (Y)."""
    mesh = obj.data
    bm = bmesh.new()
    bm.from_mesh(mesh)
    uv = bm.loops.layers.uv.verify()
    for f in bm.faces:
        n = f.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in f.loops:
            co = loop.vert.co * tiles_per_m
            if az >= ax and az >= ay:
                # Top/bottom: U across X, V along Y (grain lengthwise)
                loop[uv].uv = (co.x, co.y)
            elif ax >= ay and ax >= az:
                # Left/right long edges: U across Z, V along Y (grain lengthwise)
                loop[uv].uv = (co.z, co.y)
            else:
                # End-cuts: X vs Z
                loop[uv].uv = (co.x, co.z)
    bm.to_mesh(mesh)
    bm.free()


def build_tunnel_wood_plank() -> dict[str, object]:
    """Build and export tunnel_wood_plank.glb and asset_manifest.json."""
    clean_scene()
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    m_wood = load_project_pbr(
        "dark_weathered_wood",
        mat_name="M_ScaffoldTimber",
        metallic_fallback=0.0,
        roughness_fallback=0.84,
        normal_strength=0.22,
    )
    m_iron = load_project_pbr(
        "rusted_steel",
        mat_name="M_PlankIronBands",
        metallic_fallback=0.72,
        roughness_fallback=0.74,
        normal_strength=0.22,
    )

    bm = bmesh.new()

    # 3 laminated heavy scaffold timber battens spanning full 2.30m length (0.62m total width)
    # Center timber slightly proud by 0.0mm (all 0.084m thick, wrapped by 3mm iron bands = 0.090m total H)
    wood_h = PLANK_H - 0.006  # 0.084m timber so iron bands reach exact 0.090m total height
    batten_gap = 0.004
    batten_w = (PLANK_W - 0.008 - 2.0 * batten_gap) / 3.0  # ~0.2013m
    for idx in (-1, 0, 1):
        bx = idx * (batten_w + batten_gap)
        _add_box(bm, (bx, 0.0, 0.0), (batten_w, PLANK_L, wood_h), mat_idx=0)

    # Inner recessed core spline holding the 3 battens cleanly together (zero gaps)
    _add_box(bm, (0.0, 0.0, 0.0), (PLANK_W - 0.020, PLANK_L - 0.010, wood_h * 0.72), mat_idx=0)

    # Rusted iron end bands wrapping top, bottom, and sides near both ends (+-1.085m)
    band_w = 0.068
    band_t = 0.003
    for sy in (-1.0, 1.0):
        by = sy * (PLANK_L * 0.5 - 0.065)
        # Top & bottom straps
        _add_box(bm, (0.0, by, (wood_h + band_t) * 0.5), (PLANK_W, band_w, band_t), mat_idx=1)
        _add_box(bm, (0.0, by, -(wood_h + band_t) * 0.5), (PLANK_W, band_w, band_t), mat_idx=1)
        # Left & right side return straps
        side_x = (PLANK_W - 0.008 + band_t) * 0.5
        _add_box(bm, (-side_x, by, 0.0), (band_t, band_w, wood_h + band_t * 2.0), mat_idx=1)
        _add_box(bm, (side_x, by, 0.0), (band_t, band_w, wood_h + band_t * 2.0), mat_idx=1)

        # Carriage bolt heads across each end band (3 battens top & bottom)
        for idx in (-1, 0, 1):
            bx = idx * (batten_w + batten_gap)
            for sz in (-1.0, 1.0):
                bz0 = sz * (wood_h * 0.5 + band_t - 0.001)
                bz1 = bz0 + sz * 0.007
                _add_cyl(bm, (bx, by, bz0), (bx, by, bz1), r=0.011, segments=8, mat_idx=1)

    bevel_sharp_edges(bm, offset=0.003, angle_deg=35.0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = False
    for e in bm.edges:
        if len(e.link_faces) == 2 and e.calc_face_angle(0.0) <= math.radians(38.0):
            e.smooth = True

    mesh = bpy.data.meshes.new("TunnelWoodPlank")
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(m_wood)
    mesh.materials.append(m_iron)

    obj = bpy.data.objects.new("TunnelWoodPlank", mesh)
    bpy.context.scene.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)

    _apply_lengthwise_wood_uv(obj, tiles_per_m=0.8)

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

    glb_path = OUT_DIR / "tunnel_wood_plank.glb"
    export_godot_glb(glb_path, export_animations=False, only_selected=True)

    manifest = {
        "name": "tunnel_wood_plank",
        "glb": "assets/models/tunnel_wood_plank/tunnel_wood_plank.glb",
        "tri_count": tri_count,
        "uv_layers": len(mesh.uv_layers),
        "dimensions_m": dims_godot,
        "collision_hint": "box_primitives",
    }
    (OUT_DIR / "asset_manifest.json").write_text(
        json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    print(f"[tunnel_wood_plank] tris={tri_count}, dims_m={dims_godot}, exported={glb_path}")
    return manifest


if __name__ == "__main__":
    build_tunnel_wood_plank()
