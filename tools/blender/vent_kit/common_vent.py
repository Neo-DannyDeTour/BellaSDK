"""Shared Blender 5.x bpy/bmesh library for the HL2-style 1.25m x 1.25m modular vent kit.

Coordinate convention (Blender -> Godot with export_yup=True):
- Blender X -> Godot X
- Blender Z -> Godot Y (up)
- Blender +Y -> Godot -Z (forward)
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

from common.exporter import export_godot_glb  # noqa: E402
from common.garage_pbr import (  # noqa: E402
    REPO_ROOT,
    apply_metric_box_uv,
    bevel_sharp_edges,
    load_project_pbr,
)

# ---------------------------------------------------------------------------
# Modular Vent Kit Dimensions (meters, Blender space)
# ---------------------------------------------------------------------------
INNER_HALF_W: float = 0.625  # Interior X in [-0.625, +0.625] (1.25m clear width)
INNER_H: float = 1.25        # Interior Z in [0.00, 1.25] (1.25m clear height)
WALL_THICK: float = 0.06     # Double-walled solid shell thickness
OUTER_HALF_W: float = INNER_HALF_W + WALL_THICK  # 0.685m
OUTER_Z_MIN: float = -WALL_THICK                 # -0.06m
OUTER_Z_MAX: float = INNER_H + WALL_THICK        # 1.31m
MODULE_LEN: float = 2.50     # Standard straight/junction module length along Y (2 x 1.25m)

FLANGE_PROUD: float = 0.05  # Exterior flange protrusion beyond outer shell
FLANGE_DEPTH: float = 0.08  # Exterior flange thickness along Y
ANGLE_IRON_SIZE: float = 0.03  # Interior corner angle-iron strip width
BAY_RECESS_DEPTH: float = 0.18  # Outward pocket step beyond interior plane

OUT_DIR: Path = REPO_ROOT / "assets" / "models" / "vent_kit"
MANIFEST_PATH: Path = OUT_DIR / "asset_manifest.json"

# Material slot indices matching load_vent_materials()
MAT_GALV: int = 0
MAT_CONDUIT: int = 1
MAT_RUST: int = 2
MAT_CABLE: int = 3
MAT_GRATE: int = 4

VENT_MATERIAL_SPECS: tuple[tuple[str, float, float], ...] = (
    ("weathered_galvanized_steel", 0.85, 0.45),
    ("conduit_ribbed_metal", 0.75, 0.50),
    ("rusted_steel", 0.65, 0.70),
    ("ribbed_black_cable_rubber", 0.0, 0.65),
    ("galvanized_lattice_steel", 0.85, 0.40),
)


def load_vent_materials() -> list[bpy.types.Material]:
    """Load the 5 shared project PBR materials in canonical slot order."""
    mats: list[bpy.types.Material] = []
    for slug, metallic_fb, rough_fb in VENT_MATERIAL_SPECS:
        mat = load_project_pbr(
            slug=slug,
            mat_name=f"M_{slug}",
            metallic_fallback=metallic_fb,
            roughness_fallback=rough_fb,
        )
        mats.append(mat)
    return mats


def new_vent_bmesh() -> bmesh.types.BMesh:
    """Create a fresh BMesh for building a vent module."""
    bm = bmesh.new()
    bm.loops.layers.uv.verify()
    return bm


def _assign_faces_material(
    verts: list[bmesh.types.BMVert],
    mat_idx: int,
) -> list[bmesh.types.BMFace]:
    """Collect unique faces linked to verts and assign material_index."""
    faces: list[bmesh.types.BMFace] = []
    seen: set[bmesh.types.BMFace] = set()
    for v in verts:
        for f in v.link_faces:
            if f not in seen:
                seen.add(f)
                f.material_index = mat_idx
                faces.append(f)
    return faces


def add_box(
    bm: bmesh.types.BMesh,
    center: tuple[float, float, float],
    size: tuple[float, float, float],
    mat_idx: int = MAT_GALV,
    rot_euler: tuple[float, float, float] = (0.0, 0.0, 0.0),
) -> list[bmesh.types.BMFace]:
    """Add an oriented box centered at `center` with dimensions `size`."""
    sx, sy, sz = abs(size[0]), abs(size[1]), abs(size[2])
    if sx < 1e-6 or sy < 1e-6 or sz < 1e-6:
        return []
    scale_mat = Matrix.Diagonal((sx, sy, sz, 1.0))
    rot_mat = Euler(rot_euler, "XYZ").to_matrix().to_4x4()
    trans_mat = Matrix.Translation(Vector(center))
    xform = trans_mat @ rot_mat @ scale_mat
    res = bmesh.ops.create_cube(bm, size=1.0, matrix=xform)
    return _assign_faces_material(res["verts"], mat_idx)


def add_cylinder_along(
    bm: bmesh.types.BMesh,
    p0: tuple[float, float, float],
    p1: tuple[float, float, float],
    radius: float,
    segments: int = 10,
    mat_idx: int = MAT_RUST,
    cap_ends: bool = True,
) -> list[bmesh.types.BMFace]:
    """Add a cylinder spanning from `p0` to `p1` with the given radius."""
    v0 = Vector(p0)
    v1 = Vector(p1)
    delta = v1 - v0
    length = delta.length
    if length < 1e-6 or radius <= 0.0:
        return []
    mid = (v0 + v1) * 0.5
    quat = Vector((0.0, 0.0, 1.0)).rotation_difference(delta.normalized())
    xform = Matrix.Translation(mid) @ quat.to_matrix().to_4x4()
    res = bmesh.ops.create_cone(
        bm,
        cap_ends=cap_ends,
        cap_tris=False,
        segments=segments,
        radius1=radius,
        radius2=radius,
        depth=length,
        matrix=xform,
    )
    return _assign_faces_material(res["verts"], mat_idx)


def add_flange_ring(
    bm: bmesh.types.BMesh,
    y_pos: float,
    align: str = "center",
    half_w: float = OUTER_HALF_W,
    z_min: float = OUTER_Z_MIN,
    z_max: float = OUTER_Z_MAX,
    proud: float = FLANGE_PROUD,
    depth: float = FLANGE_DEPTH,
    add_bolts: bool = True,
    mat_flange: int = MAT_GALV,
    mat_bolt: int = MAT_RUST,
) -> None:
    """Add an exterior bolted seam flange ring around the duct at `y_pos`.

    `align` controls Y placement: "center", "min" ([y_pos, y_pos+depth]), or "max" ([y_pos-depth, y_pos]).
    """
    if align == "min":
        cy = y_pos + depth * 0.5
    elif align == "max":
        cy = y_pos - depth * 0.5
    else:
        cy = y_pos

    total_w = (half_w + proud) * 2.0
    h = z_max - z_min

    # Top and bottom bars
    add_box(bm, (0.0, cy, z_max + proud * 0.5), (total_w, depth, proud), mat_flange)
    add_box(bm, (0.0, cy, z_min - proud * 0.5), (total_w, depth, proud), mat_flange)
    # Left and right bars
    cz = (z_min + z_max) * 0.5
    add_box(bm, (-half_w - proud * 0.5, cy, cz), (proud, depth, h), mat_flange)
    add_box(bm, (half_w + proud * 0.5, cy, cz), (proud, depth, h), mat_flange)

    if not add_bolts:
        return

    bolt_size = (0.018, depth + 0.014, 0.018)
    for frac_x in (-0.75, -0.25, 0.25, 0.75):
        bx = frac_x * half_w
        add_box(bm, (bx, cy, z_max + proud * 0.5), bolt_size, mat_bolt)
        add_box(bm, (bx, cy, z_min - proud * 0.5), bolt_size, mat_bolt)
    for frac_z in (0.18, 0.50, 0.82):
        bz = z_min + frac_z * h
        add_box(bm, (-half_w - proud * 0.5, cy, bz), bolt_size, mat_bolt)
        add_box(bm, (half_w + proud * 0.5, cy, bz), bolt_size, mat_bolt)


def add_corner_angle_irons(
    bm: bmesh.types.BMesh,
    y0: float,
    y1: float,
    half_w: float = INNER_HALF_W,
    z_min: float = 0.0,
    z_max: float = INNER_H,
    size: float = ANGLE_IRON_SIZE,
    thick: float = 0.008,
    mat_idx: int = MAT_RUST,
) -> None:
    """Add 4 interior corner angle-iron strips along Y in [y0, y1]."""
    length = abs(y1 - y0)
    if length < 1e-6:
        return
    cy = (y0 + y1) * 0.5
    corners = (
        (-1.0, -1.0, z_min),
        (1.0, -1.0, z_min),
        (-1.0, 1.0, z_max),
        (1.0, 1.0, z_max),
    )
    for sx, sz, z_corner in corners:
        x_corner = sx * half_w
        # Horizontal leg
        add_box(
            bm,
            (x_corner - sx * size * 0.5, cy, z_corner - sz * thick * 0.5),
            (size, length, thick),
            mat_idx,
        )
        # Vertical leg
        add_box(
            bm,
            (x_corner - sx * thick * 0.5, cy, z_corner - sz * size * 0.5),
            (thick, length, size),
            mat_idx,
        )


def add_recessed_bay_wall(
    bm: bmesh.types.BMesh,
    side: str,
    y0: float,
    y1: float,
    t0: float,
    t1: float,
    bay_depth: float = BAY_RECESS_DEPTH,
    wall_thick: float = WALL_THICK,
    mat_idx: int = MAT_GALV,
) -> None:
    """Step the outer casing outward by `bay_depth` to form a recessed utility pocket.

    For `side` in ("left", "right"), `t0, t1` are Z bounds.
    For `side` in ("floor", "ceiling"), `t0, t1` are X bounds.
    """
    cy = (y0 + y1) * 0.5
    ct = (t0 + t1) * 0.5
    dy = abs(y1 - y0)
    dt = abs(t1 - t0)
    total_depth = bay_depth + wall_thick

    if side in ("left", "right"):
        sign = -1.0 if side == "left" else 1.0
        plane_x = sign * INNER_HALF_W
        # Back wall of pocket
        back_x = plane_x + sign * (bay_depth + wall_thick * 0.5)
        add_box(bm, (back_x, cy, ct), (wall_thick, dy + 2.0 * wall_thick, dt + 2.0 * wall_thick), mat_idx)
        # Cheek walls at y0, y1 and z0, z1
        cheek_x = plane_x + sign * (total_depth * 0.5)
        add_box(bm, (cheek_x, y0 - wall_thick * 0.5, ct), (total_depth, wall_thick, dt), mat_idx)
        add_box(bm, (cheek_x, y1 + wall_thick * 0.5, ct), (total_depth, wall_thick, dt), mat_idx)
        add_box(bm, (cheek_x, cy, t0 - wall_thick * 0.5), (total_depth, dy + 2.0 * wall_thick, wall_thick), mat_idx)
        add_box(bm, (cheek_x, cy, t1 + wall_thick * 0.5), (total_depth, dy + 2.0 * wall_thick, wall_thick), mat_idx)
    elif side in ("floor", "ceiling"):
        sign = -1.0 if side == "floor" else 1.0
        plane_z = 0.0 if side == "floor" else INNER_H
        back_z = plane_z + sign * (bay_depth + wall_thick * 0.5)
        add_box(bm, (ct, cy, back_z), (dt + 2.0 * wall_thick, dy + 2.0 * wall_thick, wall_thick), mat_idx)
        cheek_z = plane_z + sign * (total_depth * 0.5)
        add_box(bm, (ct, y0 - wall_thick * 0.5, cheek_z), (dt, wall_thick, total_depth), mat_idx)
        add_box(bm, (ct, y1 + wall_thick * 0.5, cheek_z), (dt, wall_thick, total_depth), mat_idx)
        add_box(bm, (t0 - wall_thick * 0.5, cy, cheek_z), (wall_thick, dy + 2.0 * wall_thick, total_depth), mat_idx)
        add_box(bm, (t1 + wall_thick * 0.5, cy, cheek_z), (wall_thick, dy + 2.0 * wall_thick, total_depth), mat_idx)
    else:
        raise ValueError(f"Unknown bay side: {side!r}")


def add_open_bar_grate(
    bm: bmesh.types.BMesh,
    side: str,
    y0: float,
    y1: float,
    t0: float,
    t1: float,
    bar_count: int = 8,
    bar_width: float = 0.016,
    bar_thick: float = 0.012,
    cross_bars: int = 2,
    mat_idx: int = MAT_GRATE,
) -> None:
    """Cover a recessed bay flush with the 1.25m interior plane using modeled 3D open bars.

    For `side` in ("left", "right"), `t0, t1` are Z bounds.
    For `side` in ("floor", "ceiling"), `t0, t1` are X bounds.
    """
    cy = (y0 + y1) * 0.5
    ct = (t0 + t1) * 0.5
    dy = abs(y1 - y0)
    dt = abs(t1 - t0)
    if dy < 1e-6 or dt < 1e-6 or bar_count < 1:
        return

    # Place bars flush inside the interior plane (inset by half bar_thick into the bay)
    if side == "left":
        plane_coord = -INNER_HALF_W - bar_thick * 0.5
    elif side == "right":
        plane_coord = INNER_HALF_W + bar_thick * 0.5
    elif side == "floor":
        plane_coord = -bar_thick * 0.5
    elif side == "ceiling":
        plane_coord = INNER_H + bar_thick * 0.5
    else:
        raise ValueError(f"Unknown grate side: {side!r}")

    # Longitudinal bars running along Y
    for i in range(bar_count):
        frac = (i + 0.5) / float(bar_count)
        t_pos = t0 + frac * (t1 - t0)
        if side in ("left", "right"):
            add_box(bm, (plane_coord, cy, t_pos), (bar_thick, dy, bar_width), mat_idx)
        else:
            add_box(bm, (t_pos, cy, plane_coord), (bar_width, dy, bar_thick), mat_idx)

    # Transverse cross-bearers
    for j in range(cross_bars):
        frac_y = (j + 1) / float(cross_bars + 1)
        y_pos = y0 + frac_y * (y1 - y0)
        if side in ("left", "right"):
            add_box(bm, (plane_coord, y_pos, ct), (bar_thick * 1.15, bar_width * 1.2, dt), mat_idx)
        else:
            add_box(bm, (ct, y_pos, plane_coord), (dt, bar_width * 1.2, bar_thick * 1.15), mat_idx)


def add_pipe_with_clamps(
    bm: bmesh.types.BMesh,
    p0: tuple[float, float, float],
    p1: tuple[float, float, float],
    radius: float = 0.04,
    clamp_count: int = 3,
    segments: int = 10,
    mat_pipe: int = MAT_RUST,
    mat_clamp: int = MAT_RUST,
) -> None:
    """Add a pipe cylinder from `p0` to `p1` with evenly spaced clamp collars."""
    add_cylinder_along(bm, p0, p1, radius=radius, segments=segments, mat_idx=mat_pipe)
    v0 = Vector(p0)
    v1 = Vector(p1)
    delta = v1 - v0
    if delta.length < 1e-6 or clamp_count < 1:
        return
    axis_dir = delta.normalized()
    collar_half = 0.018
    for i in range(clamp_count):
        frac = (i + 1) / float(clamp_count + 1)
        center = v0 + delta * frac
        c0 = center - axis_dir * collar_half
        c1 = center + axis_dir * collar_half
        add_cylinder_along(
            bm,
            (c0.x, c0.y, c0.z),
            (c1.x, c1.y, c1.z),
            radius=radius * 1.28,
            segments=segments,
            mat_idx=mat_clamp,
        )


def add_cable_bundle(
    bm: bmesh.types.BMesh,
    p0: tuple[float, float, float],
    p1: tuple[float, float, float],
    count: int = 3,
    cable_radius: float = 0.016,
    spread: float = 0.022,
    tie_count: int = 3,
    segments: int = 8,
    mat_cable: int = MAT_CABLE,
    mat_tie: int = MAT_RUST,
) -> None:
    """Add a bundle of parallel cables from `p0` to `p1` with periodic tie collars."""
    v0 = Vector(p0)
    v1 = Vector(p1)
    delta = v1 - v0
    if delta.length < 1e-6 or count < 1:
        return
    axis = delta.normalized()
    up_ref = Vector((0.0, 0.0, 1.0)) if abs(axis.z) < 0.9 else Vector((1.0, 0.0, 0.0))
    u = axis.cross(up_ref).normalized()
    v = axis.cross(u).normalized()

    for i in range(count):
        if count == 1:
            offset = Vector((0.0, 0.0, 0.0))
        else:
            angle = (2.0 * math.pi * i) / float(count)
            offset = (u * math.cos(angle) + v * math.sin(angle)) * spread
        q0 = v0 + offset
        q1 = v1 + offset
        add_cylinder_along(
            bm,
            (q0.x, q0.y, q0.z),
            (q1.x, q1.y, q1.z),
            radius=cable_radius,
            segments=segments,
            mat_idx=mat_cable,
        )

    tie_half = 0.012
    tie_radius = spread + cable_radius * 1.15 if count > 1 else cable_radius * 1.25
    for j in range(tie_count):
        frac = (j + 1) / float(tie_count + 1)
        center = v0 + delta * frac
        c0 = center - axis * tie_half
        c1 = center + axis * tie_half
        add_cylinder_along(
            bm,
            (c0.x, c0.y, c0.z),
            (c1.x, c1.y, c1.z),
            radius=tie_radius,
            segments=segments,
            mat_idx=mat_tie,
        )


def finalize_and_export(
    bm: bmesh.types.BMesh,
    name: str,
    out_glb: Path | str,
    mats: list[bpy.types.Material],
    bevel_offset: float = 0.0025,
    uv_tiles_per_m: float = 1.0,
    collision_hint: str = "primitive_boxes",
) -> dict[str, Any]:
    """Bevel, UV-map, export `bm` to Godot GLB, and return a manifest entry dict."""
    # Clear existing scene objects without purging cached materials
    for existing in list(bpy.context.scene.objects):
        bpy.data.objects.remove(existing, do_unlink=True)

    bevel_sharp_edges(bm, offset=bevel_offset, angle_deg=35.0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()

    for mat in mats:
        mesh.materials.append(mat)

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)

    apply_metric_box_uv(obj, tiles_per_m=uv_tiles_per_m)

    tri_count = sum(max(0, len(p.vertices) - 2) for p in mesh.polygons)
    uv_layers = len(mesh.uv_layers)

    coords = [v.co for v in mesh.vertices]
    if coords:
        xs = [c.x for c in coords]
        ys = [c.y for c in coords]
        zs = [c.z for c in coords]
        # Godot dims: X=X, Y=Z(up), Z=Y(forward/back)
        dims_godot = [
            round(max(xs) - min(xs), 4),
            round(max(zs) - min(zs), 4),
            round(max(ys) - min(ys), 4),
        ]
    else:
        dims_godot = [0.0, 0.0, 0.0]

    glb_path = Path(out_glb).resolve()
    export_godot_glb(glb_path, export_animations=False, only_selected=True)

    bpy.data.objects.remove(obj, do_unlink=True)
    bpy.data.meshes.remove(mesh)

    try:
        rel_glb = str(glb_path.relative_to(REPO_ROOT))
    except ValueError:
        rel_glb = str(glb_path)

    return {
        "name": name,
        "glb": rel_glb,
        "tri_count": tri_count,
        "uv_layers": uv_layers,
        "dimensions_m": dims_godot,
        "collision_hint": collision_hint,
    }


def update_manifest(
    entries: list[dict[str, Any]] | dict[str, dict[str, Any]],
    manifest_path: Path = MANIFEST_PATH,
) -> Path:
    """Merge `entries` by asset name into `assets/models/vent_kit/asset_manifest.json`."""
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    data: dict[str, Any] = {"kit": "vent_kit", "assets": {}}
    if manifest_path.is_file():
        try:
            loaded = json.loads(manifest_path.read_text(encoding="utf-8"))
            if isinstance(loaded, dict) and isinstance(loaded.get("assets"), dict):
                data = loaded
        except (json.JSONDecodeError, OSError):
            pass

    assets_map: dict[str, dict[str, Any]] = data.setdefault("assets", {})
    if isinstance(entries, dict):
        for key, val in entries.items():
            assets_map[key] = val
    else:
        for entry in entries:
            key = str(entry["name"])
            assets_map[key] = entry

    manifest_path.write_text(json.dumps(data, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    return manifest_path
