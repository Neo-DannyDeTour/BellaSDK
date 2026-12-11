#!/usr/bin/env python3
"""Headless Blender 5.3 builder for the BellaSDK Vent-Room Modular Kit.

Generates 10 lightweight GLBs under assets/models/vent_room_kit/,
writes assets/models/vent_room_kit/asset_manifest.json with exact Godot-space bounds,
and writes 10 StaticBody3D Godot 4 .tscn scenes under props/vent_room_kit/.

Run with:
  /snap/bin/blender --background --python tools/blender/vent_room_kit/build_vent_room_kit.py
"""

from __future__ import annotations

import json
import math
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Sequence

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

BLENDER_TOOLS_DIR: Path = Path(__file__).resolve().parents[1]
if str(BLENDER_TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(BLENDER_TOOLS_DIR))

from common.exporter import clean_scene, export_godot_glb  # noqa: E402
from common.garage_pbr import REPO_ROOT, apply_metric_box_uv  # noqa: E402

GLB_DIR: Path = REPO_ROOT / "assets" / "models" / "vent_room_kit"
TSCN_DIR: Path = REPO_ROOT / "props" / "vent_room_kit"
MANIFEST_PATH: Path = GLB_DIR / "asset_manifest.json"

MAT_PATHS: dict[str, str] = {
    "vent_x": "res://assets/materials/vent_metal_x_pattern/vent_metal_x_pattern.tres",
    "glass": "res://assets/materials/vent_metal_x_pattern/vent_reinforced_glass.tres",
    "rusted_steel": "res://assets/materials/rusted_steel/rusted_steel.tres",
    "satin_steel": "res://assets/materials/silo_satin_steel/silo_satin_steel.tres",
    "cast_iron": "res://assets/materials/industrial_enamel_iron/industrial_enamel_iron.tres",
    "concrete": "res://assets/materials/factory_stained_concrete/factory_stained_concrete.tres",
}

MAT_PREVIEW_COLORS: dict[str, tuple[float, float, float, float]] = {
    "vent_x": (0.56, 0.59, 0.62, 1.0),
    "glass": (0.45, 0.58, 0.64, 0.3),
    "rusted_steel": (0.28, 0.22, 0.19, 1.0),
    "satin_steel": (0.45, 0.47, 0.49, 1.0),
    "cast_iron": (0.22, 0.24, 0.26, 1.0),
    "concrete": (0.42, 0.41, 0.39, 1.0),
}


@dataclass(frozen=True)
class BoxCollider:
    """BoxShape3D collider specification in Godot coordinates."""

    name: str
    size: tuple[float, float, float]
    pos: tuple[float, float, float]
    rot_y_deg: float = 0.0


def _fmt(val: float) -> str:
    if abs(val) < 1e-6:
        return "0"
    rounded = round(val, 5)
    if abs(rounded - round(rounded)) < 1e-5:
        return str(int(round(rounded)))
    return f"{rounded:.5f}".rstrip("0").rstrip(".")


def _transform_str(pos: tuple[float, float, float], rot_y_deg: float = 0.0) -> str | None:
    px, py, pz = pos
    if abs(px) < 1e-6 and abs(py) < 1e-6 and abs(pz) < 1e-6 and abs(rot_y_deg) < 1e-6:
        return None
    rad = math.radians(rot_y_deg)
    c = math.cos(rad)
    s = math.sin(rad)
    vals = (c, 0.0, s, 0.0, 1.0, 0.0, -s, 0.0, c, px, py, pz)
    return "Transform3D(" + ", ".join(_fmt(v) for v in vals) + ")"


def _make_placeholder_mats(slot_keys: Sequence[str]) -> list[bpy.types.Material]:
    mats: list[bpy.types.Material] = []
    for idx, key in enumerate(slot_keys):
        mat = bpy.data.materials.new(name=f"M_{idx}_{key}")
        mat.use_nodes = False
        mat.diffuse_color = MAT_PREVIEW_COLORS[key]
        mats.append(mat)
    return mats


def _assign_faces_material(verts: Sequence[bmesh.types.BMVert], mat_idx: int) -> None:
    seen: set[bmesh.types.BMFace] = set()
    for v in verts:
        for f in v.link_faces:
            if f not in seen:
                seen.add(f)
                f.material_index = mat_idx


def _add_box(
    bm: bmesh.types.BMesh,
    center: tuple[float, float, float],
    size: tuple[float, float, float],
    mat_idx: int = 0,
    rot_euler: tuple[float, float, float] = (0.0, 0.0, 0.0),
) -> None:
    sx, sy, sz = abs(size[0]), abs(size[1]), abs(size[2])
    if sx < 1e-6 or sy < 1e-6 or sz < 1e-6:
        return
    scale_mat = Matrix.Diagonal((sx, sy, sz, 1.0))
    rot_mat = Euler(rot_euler, "XYZ").to_matrix().to_4x4()
    trans_mat = Matrix.Translation(Vector(center))
    xform = trans_mat @ rot_mat @ scale_mat
    res = bmesh.ops.create_cube(bm, size=1.0, matrix=xform)
    _assign_faces_material(res["verts"], mat_idx)


def _add_box_bounds(
    bm: bmesh.types.BMesh,
    x0: float,
    x1: float,
    y0: float,
    y1: float,
    z0: float,
    z1: float,
    mat_idx: int = 0,
) -> None:
    _add_box(
        bm,
        ((x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5),
        (x1 - x0, y1 - y0, z1 - z0),
        mat_idx=mat_idx,
    )


def _add_cylinder_along(
    bm: bmesh.types.BMesh,
    p0: tuple[float, float, float],
    p1: tuple[float, float, float],
    radius: float,
    segments: int = 16,
    mat_idx: int = 0,
) -> None:
    v0 = Vector(p0)
    v1 = Vector(p1)
    delta = v1 - v0
    length = delta.length
    if length < 1e-6 or radius <= 0.0:
        return
    mid = (v0 + v1) * 0.5
    quat = Vector((0.0, 0.0, 1.0)).rotation_difference(delta.normalized())
    xform = Matrix.Translation(mid) @ quat.to_matrix().to_4x4()
    res = bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segments,
        radius1=radius,
        radius2=radius,
        depth=length,
        matrix=xform,
    )
    _assign_faces_material(res["verts"], mat_idx)


def _add_rivet_row_y(
    bm: bmesh.types.BMesh,
    xs: Sequence[float],
    zs: Sequence[float],
    y_face: float,
    normal_sign: float,
    mat_idx: int,
    radius: float = 0.012,
    height: float = 0.008,
) -> None:
    for x in xs:
        for z in zs:
            _add_cylinder_along(
                bm,
                (x, y_face, z),
                (x, y_face + normal_sign * height, z),
                radius=radius,
                segments=8,
                mat_idx=mat_idx,
            )


def _add_wall_ribs_and_rivets(
    bm: bmesh.types.BMesh,
    x0: float,
    x1: float,
    z0: float,
    z1: float,
    rib_mat_idx: int,
    rivet_mat_idx: int,
    add_mid_v: bool = True,
    add_mid_h: bool = True,
) -> None:
    """Add perimeter steel seam channels, optional mid ribs, and corner rivets on both faces."""
    rib_w = 0.06
    # Outer vertical flange posts at x0 and x1 (flush within [x0, x1], full thickness [-0.10, +0.10])
    _add_box_bounds(bm, x0, x0 + rib_w, -0.10, 0.10, z0, z1, mat_idx=rib_mat_idx)
    _add_box_bounds(bm, x1 - rib_w, x1, -0.10, 0.10, z0, z1, mat_idx=rib_mat_idx)
    # Top and bottom base channels
    _add_box_bounds(bm, x0 + rib_w, x1 - rib_w, -0.10, 0.10, z0, z0 + rib_w, mat_idx=rib_mat_idx)
    _add_box_bounds(bm, x0 + rib_w, x1 - rib_w, -0.10, 0.10, z1 - rib_w, z1, mat_idx=rib_mat_idx)

    mid_x = (x0 + x1) * 0.5
    mid_z = (z0 + z1) * 0.5
    if add_mid_h and (z1 - z0) >= 3.0:
        _add_box_bounds(bm, x0 + rib_w, x1 - rib_w, -0.10, 0.10, mid_z - 0.03, mid_z + 0.03, mat_idx=rib_mat_idx)
        if add_mid_v and (x1 - x0) >= 3.0:
            _add_box_bounds(bm, mid_x - 0.03, mid_x + 0.03, -0.10, 0.10, z0 + rib_w, mid_z - 0.03, mat_idx=rib_mat_idx)
            _add_box_bounds(bm, mid_x - 0.03, mid_x + 0.03, -0.10, 0.10, mid_z + 0.03, z1 - rib_w, mat_idx=rib_mat_idx)
    elif add_mid_v and (x1 - x0) >= 3.0:
        _add_box_bounds(bm, mid_x - 0.03, mid_x + 0.03, -0.10, 0.10, z0 + rib_w, z1 - rib_w, mat_idx=rib_mat_idx)

    # Rivets along perimeter ribs (protruding 6mm cleanly inside/on face)
    xs_r = [x0 + 0.03, x1 - 0.03]
    if add_mid_v and (x1 - x0) >= 3.0:
        xs_r.append(mid_x)
    step_z = 0.5
    n_z = max(2, int(round((z1 - z0) / step_z)))
    zs_r = [z0 + 0.06 + i * ((z1 - z0 - 0.12) / n_z) for i in range(n_z + 1)]
    _add_rivet_row_y(bm, xs_r, zs_r, -0.10, -1.0, rivet_mat_idx, radius=0.011, height=0.006)
    _add_rivet_row_y(bm, xs_r, zs_r, +0.10, +1.0, rivet_mat_idx, radius=0.011, height=0.006)


def _finalize_and_export(
    slug: str,
    bm: bmesh.types.BMesh,
    slot_keys: Sequence[str],
    colliders: Sequence[BoxCollider],
    tiles_per_m: float = 0.5,
) -> dict:
    """Create object, assign UVs & materials, export GLB, write .tscn, return manifest entry."""
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    mesh = bpy.data.meshes.new(slug)
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(slug, mesh)
    bpy.context.scene.collection.objects.link(obj)
    for mat in _make_placeholder_mats(slot_keys):
        obj.data.materials.append(mat)

    apply_metric_box_uv(obj, tiles_per_m=tiles_per_m)

    # Compute exact Godot-space bounds: (x, z, -y) from Blender vertices
    xs = [v.co.x for v in obj.data.vertices]
    ys_godot = [v.co.z for v in obj.data.vertices]
    zs_godot = [-v.co.y for v in obj.data.vertices]
    bounds = {
        "min": [round(min(xs), 4), round(min(ys_godot), 4), round(min(zs_godot), 4)],
        "max": [round(max(xs), 4), round(max(ys_godot), 4), round(max(zs_godot), 4)],
        "size": [
            round(max(xs) - min(xs), 4),
            round(max(ys_godot) - min(ys_godot), 4),
            round(max(zs_godot) - min(zs_godot), 4),
        ],
    }

    glb_path = GLB_DIR / f"{slug}.glb"
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    export_godot_glb(glb_path, export_animations=False, only_selected=True)

    # Write Godot 4 .tscn
    tscn_path = TSCN_DIR / f"{slug}.tscn"
    _write_tscn(slug, tscn_path, slot_keys, colliders)

    tri_count = sum(max(1, len(p.vertices) - 2) for p in obj.data.polygons)
    return {
        "slug": slug,
        "glb": f"assets/models/vent_room_kit/{slug}.glb",
        "tscn": f"props/vent_room_kit/{slug}.tscn",
        "materials": [MAT_PATHS[k] for k in slot_keys],
        "bounds_godot": bounds,
        "tri_count": tri_count,
    }


def _write_tscn(
    slug: str,
    out_path: Path,
    slot_keys: Sequence[str],
    colliders: Sequence[BoxCollider],
) -> None:
    root_name = "".join(part.capitalize() for part in slug.split("_"))
    ext_lines = [
        f'[ext_resource type="PackedScene" path="res://assets/models/vent_room_kit/{slug}.glb" id="1_glb"]'
    ]
    mat_ids: list[str] = []
    for idx, key in enumerate(slot_keys):
        eid = f"{idx + 2}_mat_{key}"
        ext_lines.append(f'[ext_resource type="Material" path="{MAT_PATHS[key]}" id="{eid}"]')
        mat_ids.append(eid)

    sub_lines: list[str] = []
    shape_map: dict[tuple[float, float, float], str] = {}
    col_shape_ids: list[str] = []
    for col in colliders:
        key = tuple(round(v, 5) for v in col.size)
        if key not in shape_map:
            sid = f"BoxShape3D_{len(shape_map)}"
            shape_map[key] = sid
            sub_lines.append(f'[sub_resource type="BoxShape3D" id="{sid}"]')
            sub_lines.append(f"size = Vector3({_fmt(key[0])}, {_fmt(key[1])}, {_fmt(key[2])})")
            sub_lines.append("")
        col_shape_ids.append(shape_map[key])

    load_steps = 1 + len(ext_lines) + len(shape_map)
    lines: list[str] = [
        f"[gd_scene load_steps={load_steps} format=3]",
        "",
        *ext_lines,
        "",
        *sub_lines,
        f'[node name="{root_name}" type="StaticBody3D"]',
        "collision_layer = 1",
        "collision_mask = 0",
        "",
        '[node name="Model" parent="." instance=ExtResource("1_glb")]',
        "",
        f'[node name="{slug}" parent="Model" index="0"]',
        "layers = 1",
    ]
    for slot_idx, mid in enumerate(mat_ids):
        lines.append(f'surface_material_override/{slot_idx} = ExtResource("{mid}")')
    lines.append("")

    for col, sid in zip(colliders, col_shape_ids):
        lines.append(f'[node name="{col.name}" type="CollisionShape3D" parent="."]')
        xform = _transform_str(col.pos, col.rot_y_deg)
        if xform is not None:
            lines.append(f"transform = {xform}")
        lines.append(f'shape = SubResource("{sid}")')
        lines.append("")

    lines.append('[editable path="Model"]')
    lines.append("")
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text("\n".join(lines), encoding="utf-8")


# ---------------------------------------------------------------------------
# Piece Builders
# ---------------------------------------------------------------------------

def build_wall_4m() -> dict:
    clean_scene()
    bm = bmesh.new()
    # Main X-pattern sheet metal panel slightly recessed inside perimeter steel ribs
    _add_box_bounds(bm, -1.94, 1.94, -0.082, 0.082, 0.06, 3.94, mat_idx=0)
    _add_wall_ribs_and_rivets(bm, -2.0, 2.0, 0.0, 4.0, rib_mat_idx=1, rivet_mat_idx=2)
    return _finalize_and_export(
        "vent_room_wall_4m",
        bm,
        ["vent_x", "rusted_steel", "satin_steel"],
        [BoxCollider("CollisionShape3D", (4.0, 4.0, 0.20), (0.0, 2.0, 0.0))],
    )


def build_wall_2m() -> dict:
    clean_scene()
    bm = bmesh.new()
    _add_box_bounds(bm, -0.94, 0.94, -0.082, 0.082, 0.06, 3.94, mat_idx=0)
    _add_wall_ribs_and_rivets(bm, -1.0, 1.0, 0.0, 4.0, rib_mat_idx=1, rivet_mat_idx=2, add_mid_v=False)
    return _finalize_and_export(
        "vent_room_wall_2m",
        bm,
        ["vent_x", "rusted_steel", "satin_steel"],
        [BoxCollider("CollisionShape3D", (2.0, 4.0, 0.20), (0.0, 2.0, 0.0))],
    )


def build_wall_2x2() -> dict:
    clean_scene()
    bm = bmesh.new()
    _add_box_bounds(bm, -0.94, 0.94, -0.082, 0.082, 0.06, 1.94, mat_idx=0)
    _add_wall_ribs_and_rivets(
        bm, -1.0, 1.0, 0.0, 2.0, rib_mat_idx=1, rivet_mat_idx=2, add_mid_v=False, add_mid_h=False
    )
    return _finalize_and_export(
        "vent_room_wall_2x2",
        bm,
        ["vent_x", "rusted_steel", "satin_steel"],
        [BoxCollider("CollisionShape3D", (2.0, 2.0, 0.20), (0.0, 1.0, 0.0))],
    )


def build_wall_vent_cutout() -> dict:
    clean_scene()
    bm = bmesh.new()
    # Exact 1.54m x 1.54m opening: X in [-0.77, +0.77], Z_bl (Godot Y) in [0.0, 1.54]
    # Left & Right X-pattern wall wings
    _add_box_bounds(bm, -1.94, -0.77, -0.082, 0.082, 0.06, 3.94, mat_idx=0)
    _add_box_bounds(bm, 0.77, 1.94, -0.082, 0.082, 0.06, 3.94, mat_idx=0)
    # Header X-pattern panel above opening
    _add_box_bounds(bm, -0.77, 0.77, -0.082, 0.082, 1.54, 3.94, mat_idx=0)

    # Perimeter structural steel ribs (no center vertical rib crossing the hole; keep mid-horiz at Z=2.0)
    _add_wall_ribs_and_rivets(
        bm, -2.0, 2.0, 0.0, 4.0, rib_mat_idx=1, rivet_mat_idx=2, add_mid_v=False, add_mid_h=True
    )
    # Upper vertical seam rib above horizontal mid-rib (z=2.03..3.94, zero coplanar overlap)
    _add_box_bounds(bm, -0.03, 0.03, -0.10, 0.10, 2.03, 3.94, mat_idx=1)

    # Flanged steel duct collar surrounding the exact 1.54m x 1.54m opening (outside [-0.83, +0.83], [0, 1.60])
    collar_w = 0.06
    _add_box_bounds(bm, -0.77 - collar_w, -0.77, -0.125, 0.125, 0.0, 1.54 + collar_w, mat_idx=1)
    _add_box_bounds(bm, 0.77, 0.77 + collar_w, -0.125, 0.125, 0.0, 1.54 + collar_w, mat_idx=1)
    _add_box_bounds(bm, -0.77, 0.77, -0.125, 0.125, 1.54, 1.54 + collar_w, mat_idx=1)

    # Flange rivets around opening collar
    _add_rivet_row_y(bm, [-0.80, 0.80], [0.18, 0.62, 1.06, 1.50], -0.125, -1.0, 2, 0.011, 0.006)
    _add_rivet_row_y(bm, [-0.80, 0.80], [0.18, 0.62, 1.06, 1.50], +0.125, +1.0, 2, 0.011, 0.006)
    _add_rivet_row_y(bm, [-0.50, 0.0, 0.50], [1.57], -0.125, -1.0, 2, 0.011, 0.006)
    _add_rivet_row_y(bm, [-0.50, 0.0, 0.50], [1.57], +0.125, +1.0, 2, 0.011, 0.006)

    colliders = [
        BoxCollider("LeftWall", (1.23, 4.0, 0.20), (-1.385, 2.0, 0.0)),
        BoxCollider("RightWall", (1.23, 4.0, 0.20), (1.385, 2.0, 0.0)),
        BoxCollider("HeaderLower", (1.54, 0.46, 0.20), (0.0, 1.77, 0.0)),
        BoxCollider("HeaderUpper", (1.54, 2.0, 0.20), (0.0, 3.0, 0.0)),
    ]
    return _finalize_and_export(
        "vent_room_wall_vent_cutout",
        bm,
        ["vent_x", "rusted_steel", "satin_steel"],
        colliders,
    )


def build_wall_vent_cutout_mid() -> dict:
    clean_scene()
    bm = bmesh.new()
    # 4.0m wide x 4.0m tall x 0.20m thick X-pattern wall with 1.54m x 1.54m opening at Z_bl in [2.00, 3.54]
    _add_box_bounds(bm, -1.94, -0.77, -0.082, 0.082, 0.06, 3.94, mat_idx=0)
    _add_box_bounds(bm, 0.77, 1.94, -0.082, 0.082, 0.06, 3.94, mat_idx=0)
    # Sill panel below opening (Z in [0.06, 2.00]) and header panel above opening (Z in [3.54, 3.94])
    _add_box_bounds(bm, -0.77, 0.77, -0.082, 0.082, 0.06, 2.00, mat_idx=0)
    _add_box_bounds(bm, -0.77, 0.77, -0.082, 0.082, 3.54, 3.94, mat_idx=0)

    # Perimeter structural steel ribs
    _add_wall_ribs_and_rivets(
        bm, -2.0, 2.0, 0.0, 4.0, rib_mat_idx=1, rivet_mat_idx=2, add_mid_v=False, add_mid_h=False
    )
    # Mid-horizontal wing ribs at Z=2.00 outside collar and lower vertical seam rib (zero overlap)
    _add_box_bounds(bm, -1.94, -0.83, -0.10, 0.10, 1.97, 2.03, mat_idx=1)
    _add_box_bounds(bm, 0.83, 1.94, -0.10, 0.10, 1.97, 2.03, mat_idx=1)
    _add_box_bounds(bm, -0.03, 0.03, -0.10, 0.10, 0.06, 1.94, mat_idx=1)

    # Flanged steel duct collar surrounding X in [-0.77, +0.77], Z_bl in [2.00, 3.54]
    collar_w = 0.06
    _add_box_bounds(bm, -0.77 - collar_w, -0.77, -0.125, 0.125, 2.00 - collar_w, 3.54 + collar_w, mat_idx=1)
    _add_box_bounds(bm, 0.77, 0.77 + collar_w, -0.125, 0.125, 2.00 - collar_w, 3.54 + collar_w, mat_idx=1)
    _add_box_bounds(bm, -0.77, 0.77, -0.125, 0.125, 2.00 - collar_w, 2.00, mat_idx=1)
    _add_box_bounds(bm, -0.77, 0.77, -0.125, 0.125, 3.54, 3.54 + collar_w, mat_idx=1)

    # Flange rivets around opening collar
    _add_rivet_row_y(bm, [-0.80, 0.80], [2.14, 2.58, 3.02, 3.46], -0.125, -1.0, 2, 0.011, 0.006)
    _add_rivet_row_y(bm, [-0.80, 0.80], [2.14, 2.58, 3.02, 3.46], +0.125, +1.0, 2, 0.011, 0.006)
    _add_rivet_row_y(bm, [-0.50, 0.0, 0.50], [1.97, 3.57], -0.125, -1.0, 2, 0.011, 0.006)
    _add_rivet_row_y(bm, [-0.50, 0.0, 0.50], [1.97, 3.57], +0.125, +1.0, 2, 0.011, 0.006)

    colliders = [
        BoxCollider("LeftWall", (1.23, 4.0, 0.20), (-1.385, 2.0, 0.0)),
        BoxCollider("RightWall", (1.23, 4.0, 0.20), (1.385, 2.0, 0.0)),
        BoxCollider("SillWall", (1.54, 2.0, 0.20), (0.0, 1.0, 0.0)),
        BoxCollider("HeaderWall", (1.54, 0.46, 0.20), (0.0, 3.77, 0.0)),
    ]
    return _finalize_and_export(
        "vent_room_wall_vent_cutout_mid",
        bm,
        ["vent_x", "rusted_steel", "satin_steel"],
        colliders,
    )


def build_glass_wall_4m() -> dict:
    clean_scene()
    bm = bmesh.new()
    # Exact 4.0m x 4.0m x 0.20m (X in [-2.0, 2.0], Z_bl in [0.0, 4.0], Y_bl in [-0.10, +0.10])
    frame_w = 0.10
    _add_box_bounds(bm, -2.0, -2.0 + frame_w, -0.10, 0.10, 0.0, 4.0, mat_idx=0)
    _add_box_bounds(bm, 2.0 - frame_w, 2.0, -0.10, 0.10, 0.0, 4.0, mat_idx=0)
    _add_box_bounds(bm, -2.0 + frame_w, 2.0 - frame_w, -0.10, 0.10, 0.0, frame_w, mat_idx=0)
    _add_box_bounds(bm, -2.0 + frame_w, 2.0 - frame_w, -0.10, 0.10, 4.0 - frame_w, 4.0, mat_idx=0)

    # Vertical mullions at X = +/-0.65 and horizontal transom at Z_bl = 2.0 (2mm Y offset avoids Z-fighting)
    for mx in (-0.65, 0.65):
        _add_box_bounds(bm, mx - 0.03, mx + 0.03, -0.062, 0.062, frame_w, 4.0 - frame_w, mat_idx=0)
    _add_box_bounds(bm, -2.0 + frame_w, 2.0 - frame_w, -0.060, 0.060, 1.97, 2.03, mat_idx=0)

    # Reinforced glass pane (slot 1 -> vent_reinforced_glass.tres)
    _add_box_bounds(bm, -2.0 + frame_w, 2.0 - frame_w, -0.015, 0.015, frame_w, 4.0 - frame_w, mat_idx=1)

    return _finalize_and_export(
        "vent_room_glass_wall_4m",
        bm,
        ["rusted_steel", "glass"],
        [BoxCollider("CollisionShape3D", (4.0, 4.0, 0.20), (0.0, 2.0, 0.0))],
    )


def build_floor_4m() -> dict:
    clean_scene()
    bm = bmesh.new()
    # Top at Godot Y=0 -> Blender Z in [-0.20, 0.0]
    _add_box_bounds(bm, -1.94, 1.94, -1.94, 1.94, -0.20, 0.0, mat_idx=0)
    # Perimeter steel edge channels
    _add_box_bounds(bm, -2.0, -1.94, -2.0, 2.0, -0.20, 0.0, mat_idx=1)
    _add_box_bounds(bm, 1.94, 2.0, -2.0, 2.0, -0.20, 0.0, mat_idx=1)
    _add_box_bounds(bm, -1.94, 1.94, -2.0, -1.94, -0.20, 0.0, mat_idx=1)
    _add_box_bounds(bm, -1.94, 1.94, 1.94, 2.0, -0.20, 0.0, mat_idx=1)
    # Flush structural steel cross seam strips
    _add_box_bounds(bm, -0.025, 0.025, -1.94, 1.94, -0.20, 0.0, mat_idx=1)
    _add_box_bounds(bm, -1.94, 1.94, -0.025, 0.025, -0.20, 0.0, mat_idx=1)
    return _finalize_and_export(
        "vent_room_floor_4m",
        bm,
        ["vent_x", "rusted_steel"],
        [BoxCollider("CollisionShape3D", (4.0, 0.20, 4.0), (0.0, -0.10, 0.0))],
    )


def build_ceiling_4m() -> dict:
    clean_scene()
    bm = bmesh.new()
    # Bottom at Godot Y=0 -> Blender Z in [0.0, +0.20]
    _add_box_bounds(bm, -1.94, 1.94, -1.94, 1.94, 0.03, 0.20, mat_idx=0)
    # Perimeter + cross structural ceiling steel ribs flush down to Z=0.0
    _add_box_bounds(bm, -2.0, -1.94, -2.0, 2.0, 0.0, 0.20, mat_idx=1)
    _add_box_bounds(bm, 1.94, 2.0, -2.0, 2.0, 0.0, 0.20, mat_idx=1)
    _add_box_bounds(bm, -1.94, 1.94, -2.0, -1.94, 0.0, 0.20, mat_idx=1)
    _add_box_bounds(bm, -1.94, 1.94, 1.94, 2.0, 0.0, 0.20, mat_idx=1)
    _add_box_bounds(bm, -0.04, 0.04, -1.94, 1.94, 0.0, 0.20, mat_idx=1)
    _add_box_bounds(bm, -1.94, 1.94, -0.04, 0.04, 0.0, 0.20, mat_idx=1)
    return _finalize_and_export(
        "vent_room_ceiling_4m",
        bm,
        ["vent_x", "rusted_steel"],
        [BoxCollider("CollisionShape3D", (4.0, 0.20, 4.0), (0.0, 0.10, 0.0))],
    )


def build_window_wall_full() -> dict:
    clean_scene()
    bm = bmesh.new()
    # 4.0m wide x 6.5m tall x 0.20m thick, bottom at Z_bl=0
    # X-pattern side jambs (X in [-2.0, -1.78] and [+1.78, +2.0]) and top header (Z in [6.10, 6.50])
    _add_box_bounds(bm, -1.96, -1.78, -0.085, 0.085, 0.12, 6.10, mat_idx=0)
    _add_box_bounds(bm, 1.78, 1.96, -0.085, 0.085, 0.12, 6.10, mat_idx=0)
    _add_box_bounds(bm, -1.96, 1.96, -0.085, 0.085, 6.10, 6.44, mat_idx=0)

    # Outer steel perimeter framing + minimal 0.12m bottom steel sill
    _add_box_bounds(bm, -2.0, 2.0, -0.10, 0.10, 0.0, 0.12, mat_idx=1)
    _add_box_bounds(bm, -2.0, -1.96, -0.10, 0.10, 0.12, 6.50, mat_idx=1)
    _add_box_bounds(bm, 1.96, 2.0, -0.10, 0.10, 0.12, 6.50, mat_idx=1)
    _add_box_bounds(bm, -1.96, 1.96, -0.10, 0.10, 6.44, 6.50, mat_idx=1)
    # Inner window frame steel jamb channels & header lintel
    _add_box_bounds(bm, -1.78, -1.72, -0.09, 0.09, 0.12, 6.10, mat_idx=1)
    _add_box_bounds(bm, 1.72, 1.78, -0.09, 0.09, 0.12, 6.10, mat_idx=1)
    _add_box_bounds(bm, -1.72, 1.72, -0.09, 0.09, 6.04, 6.10, mat_idx=1)

    # Sleek industrial steel mullions (vertical mullions 2mm deeper than horizontal transoms to avoid Z-fighting)
    for mx in (-0.58, 0.58):
        _add_box_bounds(bm, mx - 0.025, mx + 0.025, -0.057, 0.057, 0.12, 6.04, mat_idx=1)
    for mz in (1.62, 3.12, 4.62):
        _add_box_bounds(bm, -1.72, 1.72, -0.054, 0.054, mz - 0.025, mz + 0.025, mat_idx=1)

    # Rivets along sill & jambs
    _add_rivet_row_y(bm, [-1.88, -1.0, 0.0, 1.0, 1.88], [0.06], -0.10, -1.0, 1, 0.011, 0.006)
    _add_rivet_row_y(bm, [-1.88, -1.0, 0.0, 1.0, 1.88], [0.06], +0.10, +1.0, 1, 0.011, 0.006)

    # Thick unbreakable transparent reinforced glass pane (slot 2)
    _add_box_bounds(bm, -1.72, 1.72, -0.015, 0.015, 0.12, 6.04, mat_idx=2)

    return _finalize_and_export(
        "vent_room_window_wall_full",
        bm,
        ["vent_x", "rusted_steel", "glass"],
        [BoxCollider("CollisionShape3D", (4.0, 6.5, 0.20), (0.0, 3.25, 0.0))],
    )


def build_fan_motor_assembly() -> dict:
    clean_scene()
    bm = bmesh.new()
    # Fan rotates around X axis; blades occupy X in [-0.035, +0.102], r <= 1.586.
    # Motor + struts sit behind/below blades at +X so blades spin freely and drop path (-X) stays clear.
    # Slot 0: cast_iron, Slot 1: rusted_steel (struts/flanges), Slot 2: satin_steel (shaft/bolts)

    # 1. Central drive shaft passing cleanly into blade center bore (r=0.072 < 0.080)
    _add_cylinder_along(bm, (-0.04, 0.0, 0.0), (0.20, 0.0, 0.0), radius=0.072, segments=18, mat_idx=2)
    # Front hub cap nut
    _add_cylinder_along(bm, (-0.06, 0.0, 0.0), (-0.035, 0.0, 0.0), radius=0.092, segments=6, mat_idx=2)
    # Bearing flange collar behind blades
    _add_cylinder_along(bm, (0.13, 0.0, 0.0), (0.20, 0.0, 0.0), radius=0.22, segments=20, mat_idx=2)

    # 2. Ribbed cast-iron motor cylinder (X in [0.20, 0.72])
    _add_cylinder_along(bm, (0.20, 0.0, 0.0), (0.72, 0.0, 0.0), radius=0.30, segments=24, mat_idx=0)
    # End bells
    _add_cylinder_along(bm, (0.18, 0.0, 0.0), (0.24, 0.0, 0.0), radius=0.325, segments=24, mat_idx=0)
    _add_cylinder_along(bm, (0.68, 0.0, 0.0), (0.73, 0.0, 0.0), radius=0.325, segments=24, mat_idx=0)
    # 12 radial cooling fins along motor barrel
    for i in range(12):
        ang = (2.0 * math.pi * i) / 12.0
        cy = math.cos(ang) * 0.315
        cz = math.sin(ang) * 0.315
        _add_box(bm, (0.46, cy, cz), (0.42, 0.02, 0.05), mat_idx=0, rot_euler=(ang, 0.0, 0.0))

    # 3. Rear cooling shroud (X in [0.73, 0.92])
    _add_cylinder_along(bm, (0.73, 0.0, 0.0), (0.88, 0.0, 0.0), radius=0.32, segments=24, mat_idx=0)
    _add_cylinder_along(bm, (0.88, 0.0, 0.0), (0.92, 0.0, 0.0), radius=0.26, segments=20, mat_idx=0)
    _add_cylinder_along(bm, (0.92, 0.0, 0.0), (0.94, 0.0, 0.0), radius=0.14, segments=16, mat_idx=2)

    # 4. Top electrical junction box + conduit gland (Blender +Z -> Godot +Y, or Blender +Y -> Godot -Z)
    # Place on Blender +Z (Godot +Y = side of horizontal motor, top of vertical motor)
    _add_box_bounds(bm, 0.36, 0.58, -0.11, 0.11, 0.29, 0.48, mat_idx=0)
    _add_box_bounds(bm, 0.35, 0.59, -0.12, 0.12, 0.45, 0.49, mat_idx=2)
    _add_cylinder_along(bm, (0.58, 0.0, 0.38), (0.68, 0.0, 0.38), radius=0.025, segments=10, mat_idx=2)

    # 5. 4 diagonal welded steel spider support struts spanning ~3.6m across shaft walls (±1.80m in Y & Z)
    # Note: keep axial X at +0.25 so struts have >12cm axial clearance behind blades (blades <= +0.102)
    strut_x = 0.25
    for sy in (-1.0, 1.0):
        for sz in (-1.0, 1.0):
            p_inner = Vector((strut_x, sy * 0.20, sz * 0.20))
            p_outer = Vector((strut_x, sy * 1.80, sz * 1.80))
            delta = p_outer - p_inner
            length = delta.length
            mid = (p_inner + p_outer) * 0.5
            # Orient strut box along diagonal in YZ plane
            ang_x = math.atan2(delta.z, delta.y)
            # Box length along Y, rotated around X by ang_x
            _add_box(bm, (mid.x, mid.y, mid.z), (0.09, length, 0.075), mat_idx=1, rot_euler=(ang_x, 0.0, 0.0))
            # Diagonal gusset brace at motor collar
            _add_box(
                bm,
                (0.32, sy * 0.36, sz * 0.36),
                (0.14, 0.26, 0.06),
                mat_idx=1,
                rot_euler=(ang_x, sy * 0.35, 0.0),
            )
            # Wall-anchor mounting foot plate at (±1.80, ±1.80)
            _add_box(
                bm,
                (strut_x, sy * 1.78, sz * 1.78),
                (0.18, 0.18, 0.18),
                mat_idx=1,
                rot_euler=(ang_x, 0.0, 0.0),
            )

    return _finalize_and_export(
        "vent_fan_motor_assembly",
        bm,
        ["cast_iron", "rusted_steel", "satin_steel"],
        [BoxCollider("MotorHousingCol", (0.74, 0.62, 0.62), (0.55, 0.0, 0.0))],
        tiles_per_m=1.0,
    )


def _add_ibeam_diag(
    bm: bmesh.types.BMesh,
    p0: tuple[float, float],
    p1: tuple[float, float],
    z_top: float,
    height: float,
    flange_w: float,
    mat_idx: int,
) -> None:
    """Add a horizontal steel I-beam in XY plane with top flush at z_top and bottom at z_top - height."""
    dx = p1[0] - p0[0]
    dy = p1[1] - p0[1]
    length = math.hypot(dx, dy)
    ang = math.atan2(dy, dx)
    cx = (p0[0] + p1[0]) * 0.5
    cy = (p0[1] + p1[1]) * 0.5
    flange_t = 0.025
    web_t = 0.04
    web_h = height - 2.0 * flange_t
    # Top flange
    _add_box(bm, (cx, cy, z_top - flange_t * 0.5), (length, flange_w, flange_t), mat_idx=mat_idx, rot_euler=(0, 0, ang))
    # Bottom flange
    _add_box(
        bm,
        (cx, cy, z_top - height + flange_t * 0.5),
        (length, flange_w, flange_t),
        mat_idx=mat_idx,
        rot_euler=(0, 0, ang),
    )
    # Central web
    _add_box(bm, (cx, cy, z_top - height * 0.5), (length, web_t, web_h), mat_idx=mat_idx, rot_euler=(0, 0, ang))


def build_shaft_x_cross() -> dict:
    clean_scene()
    bm = bmesh.new()
    # 4.0m x 4.0m span, 0.14m tall, origin at top center (Blender Z in [-0.14, 0.0] -> Godot Y in [-0.14, 0.0])
    # Two diagonal I-beams meeting cleanly at central gusset & corner anchors (zero coplanar Z-fighting)
    # Beam A continuous at z_top=-0.002; Beam B split around center gusset
    _add_ibeam_diag(bm, (-1.82, -1.82), (1.82, 1.82), z_top=-0.002, height=0.136, flange_w=0.20, mat_idx=0)
    _add_ibeam_diag(bm, (-1.82, 1.82), (-0.25, 0.25), z_top=-0.002, height=0.136, flange_w=0.20, mat_idx=0)
    _add_ibeam_diag(bm, (0.25, -0.25), (1.82, -1.82), z_top=-0.002, height=0.136, flange_w=0.20, mat_idx=0)

    # Central welded steel gusset plate (top flush at z=0.0 so plank rests level)
    _add_box_bounds(bm, -0.26, 0.26, -0.26, 0.26, -0.026, 0.0, mat_idx=1)
    _add_box_bounds(bm, -0.26, 0.26, -0.26, 0.26, -0.14, -0.114, mat_idx=1)
    _add_box_bounds(bm, -0.20, 0.20, -0.20, 0.20, -0.114, -0.026, mat_idx=1)

    # 4 corner wall-anchor mounting brackets reaching ±2.00m
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            _add_box_bounds(
                bm,
                sx * 1.90 - 0.10,
                sx * 1.90 + 0.10,
                sy * 1.90 - 0.10,
                sy * 1.90 + 0.10,
                -0.14,
                0.0,
                mat_idx=1,
            )

    colliders = [
        BoxCollider("DiagBeamA", (0.22, 0.14, 5.56), (0.0, -0.07, 0.0), rot_y_deg=45.0),
        BoxCollider("DiagBeamB", (0.22, 0.14, 5.56), (0.0, -0.07, 0.0), rot_y_deg=-45.0),
        BoxCollider("CenterGusset", (0.52, 0.14, 0.52), (0.0, -0.07, 0.0)),
    ]
    return _finalize_and_export(
        "vent_shaft_x_cross",
        bm,
        ["rusted_steel", "satin_steel"],
        colliders,
        tiles_per_m=0.5,
    )


def build_stair_landing_grate_cutout() -> dict:
    clean_scene()
    bm = bmesh.new()
    # Exact 4.0m x 4.0m x 0.25m (X in [-2.0, 2.0], Y_bl in [-2.0, +2.0], Z_bl in [-0.25, 0.0])
    # Central cutout: 2.0m x 2.0m (X in [-1.0, +1.0], Y_bl in [-1.0, +1.0])
    # 4 concrete slab wings around the cutout
    _add_box_bounds(bm, -1.96, -1.04, -1.96, 1.96, -0.25, 0.0, mat_idx=0)
    _add_box_bounds(bm, 1.04, 1.96, -1.96, 1.96, -0.25, 0.0, mat_idx=0)
    _add_box_bounds(bm, -1.04, 1.04, -1.96, -1.04, -0.25, 0.0, mat_idx=0)
    _add_box_bounds(bm, -1.04, 1.04, 1.04, 1.96, -0.25, 0.0, mat_idx=0)

    # Outer steel perimeter nosing/rim (keeps exact 4.0 x 4.0 x 0.25 bounds)
    _add_box_bounds(bm, -2.0, -1.96, -2.0, 2.0, -0.25, 0.0, mat_idx=1)
    _add_box_bounds(bm, 1.96, 2.0, -2.0, 2.0, -0.25, 0.0, mat_idx=1)
    _add_box_bounds(bm, -1.96, 1.96, -2.0, -1.96, -0.25, 0.0, mat_idx=1)
    _add_box_bounds(bm, -1.96, 1.96, 1.96, 2.0, -0.25, 0.0, mat_idx=1)

    # Heavy steel curb rim framing the 2.0m x 2.0m cutout
    _add_box_bounds(bm, -1.04, -1.00, -1.04, 1.04, -0.25, 0.0, mat_idx=1)
    _add_box_bounds(bm, 1.00, 1.04, -1.04, 1.04, -0.25, 0.0, mat_idx=1)
    _add_box_bounds(bm, -1.00, 1.00, -1.04, -1.00, -0.25, 0.0, mat_idx=1)
    _add_box_bounds(bm, -1.00, 1.00, 1.00, 1.04, -0.25, 0.0, mat_idx=1)

    # Thick walkable reinforced glass pane (slot 2 -> vent_reinforced_glass.tres)
    _add_box_bounds(bm, -1.00, 1.00, -1.00, 1.00, -0.04, -0.005, mat_idx=2)

    # Subtle steel cross-mullions underneath the glass (offset 2mm between bars for zero Z-fighting)
    _add_box_bounds(bm, -1.00, 1.00, -0.025, 0.025, -0.10, -0.045, mat_idx=1)
    _add_box_bounds(bm, -0.025, 0.025, -1.00, 1.00, -0.098, -0.047, mat_idx=1)

    return _finalize_and_export(
        "stair_landing_grate_cutout",
        bm,
        ["concrete", "rusted_steel", "glass"],
        [BoxCollider("CollisionShape3D", (4.0, 0.25, 4.0), (0.0, -0.125, 0.0))],
        tiles_per_m=0.5,
    )


def main() -> None:
    GLB_DIR.mkdir(parents=True, exist_ok=True)
    TSCN_DIR.mkdir(parents=True, exist_ok=True)

    builders = [
        build_wall_4m,
        build_wall_2m,
        build_wall_2x2,
        build_wall_vent_cutout,
        build_wall_vent_cutout_mid,
        build_glass_wall_4m,
        build_floor_4m,
        build_ceiling_4m,
        build_window_wall_full,
        build_fan_motor_assembly,
        build_shaft_x_cross,
        build_stair_landing_grate_cutout,
    ]
    manifest: dict[str, dict] = {}
    for fn in builders:
        entry = fn()
        manifest[entry["slug"]] = entry

    MANIFEST_PATH.write_text(json.dumps({"assets": manifest}, indent=2) + "\n", encoding="utf-8")
    print(f"[vent_room_kit] Exported {len(manifest)} GLBs + .tscns; manifest: {MANIFEST_PATH}")


if __name__ == "__main__":
    main()
