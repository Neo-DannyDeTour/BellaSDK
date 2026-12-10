"""Procedural Blender 5.3 builder for Subway Tunnels kit structural supports, grates, and fencing."""

from __future__ import annotations

import math
from pathlib import Path
import sys
import bmesh
import bpy
from mathutils import Matrix, Vector

SCRIPT_DIR: Path = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

from subway_common import (  # noqa: E402
    bevel_sharp_edges,
    finalize_and_export,
    get_mat,
    reset_scene,
    set_smooth_by_angle,
)


def _add_box(
    bm: bmesh.types.BMesh,
    cx: float,
    cy: float,
    cz: float,
    sx: float,
    sy: float,
    sz: float,
    mat_idx: int = 0,
) -> list[bmesh.types.BMFace]:
    """Create an axis-aligned box in bm centered at (cx, cy, cz) with size (sx, sy, sz)."""
    mat = Matrix.Translation((cx, cy, cz)) @ Matrix.Diagonal((sx, sy, sz, 1.0))
    ret = bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
    vert_set = set(ret["verts"])
    faces = [f for f in bm.faces if all(v in vert_set for v in f.verts)]
    for f in faces:
        f.material_index = mat_idx
    return faces


def _add_oriented_box(
    bm: bmesh.types.BMesh,
    p0: Vector,
    p1: Vector,
    width_x: float,
    thickness: float,
    mat_idx: int = 0,
) -> list[bmesh.types.BMFace]:
    """Create a beam box spanning from p0 to p1 in the YZ plane with given X width."""
    delta = p1 - p0
    length = delta.length
    mid = (p0 + p1) * 0.5
    angle = math.atan2(delta.z, delta.y)
    rot = Matrix.Rotation(angle, 4, "X")
    mat = Matrix.Translation(mid) @ rot @ Matrix.Diagonal((width_x, length, thickness, 1.0))
    ret = bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
    vert_set = set(ret["verts"])
    faces = [f for f in bm.faces if all(v in vert_set for v in f.verts)]
    for f in faces:
        f.material_index = mat_idx
    return faces


def _add_cyl(
    bm: bmesh.types.BMesh,
    cx: float,
    cy: float,
    cz: float,
    radius: float,
    depth: float,
    segments: int = 6,
    axis: str = "Z",
    mat_idx: int = 0,
) -> list[bmesh.types.BMFace]:
    """Create a capped cylinder in bm centered at (cx, cy, cz) aligned to X, Y, or Z."""
    if axis == "X":
        rot = Matrix.Rotation(math.pi * 0.5, 4, "Y")
    elif axis == "Y":
        rot = Matrix.Rotation(math.pi * 0.5, 4, "X")
    else:
        rot = Matrix.Identity(4)
    xform = Matrix.Translation((cx, cy, cz)) @ rot
    ret = bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segments,
        radius1=radius,
        radius2=radius,
        depth=depth,
        matrix=xform,
    )
    vert_set = set(ret["verts"])
    faces = [f for f in bm.faces if all(v in vert_set for v in f.verts)]
    for f in faces:
        f.material_index = mat_idx
    return faces


def _add_wedge_gusset_x(
    bm: bmesh.types.BMesh,
    cx: float,
    y0: float,
    z0: float,
    dy: float,
    dz: float,
    thickness_x: float,
    mat_idx: int = 0,
) -> None:
    """Create a right-triangle gusset plate in the YZ plane extruded along X."""
    hx = thickness_x * 0.5
    p_corner = Vector((0.0, y0, z0))
    p_y = Vector((0.0, y0 + dy, z0))
    p_z = Vector((0.0, y0, z0 + dz))
    v_back = [
        bm.verts.new((cx - hx, p_corner.y, p_corner.z)),
        bm.verts.new((cx - hx, p_y.y, p_y.z)),
        bm.verts.new((cx - hx, p_z.y, p_z.z)),
    ]
    v_front = [
        bm.verts.new((cx + hx, p_corner.y, p_corner.z)),
        bm.verts.new((cx + hx, p_y.y, p_y.z)),
        bm.verts.new((cx + hx, p_z.y, p_z.z)),
    ]
    faces = [
        bm.faces.new((v_back[0], v_back[2], v_back[1])),
        bm.faces.new((v_front[0], v_front[1], v_front[2])),
        bm.faces.new((v_back[0], v_back[1], v_front[1], v_front[0])),
        bm.faces.new((v_back[1], v_back[2], v_front[2], v_front[1])),
        bm.faces.new((v_back[2], v_back[0], v_front[0], v_front[2])),
    ]
    for f in faces:
        f.material_index = mat_idx


def _add_wedge_gusset_y(
    bm: bmesh.types.BMesh,
    cy: float,
    x0: float,
    z0: float,
    dx: float,
    dz: float,
    thickness_y: float,
    mat_idx: int = 0,
) -> None:
    """Create a right-triangle gusset plate in the XZ plane extruded along Y."""
    hy = thickness_y * 0.5
    v_back = [
        bm.verts.new((x0, cy - hy, z0)),
        bm.verts.new((x0 + dx, cy - hy, z0)),
        bm.verts.new((x0, cy - hy, z0 + dz)),
    ]
    v_front = [
        bm.verts.new((x0, cy + hy, z0)),
        bm.verts.new((x0 + dx, cy + hy, z0)),
        bm.verts.new((x0, cy + hy, z0 + dz)),
    ]
    faces = [
        bm.faces.new((v_back[0], v_back[1], v_back[2])),
        bm.faces.new((v_front[0], v_front[2], v_front[1])),
        bm.faces.new((v_back[0], v_front[0], v_front[1], v_back[1])),
        bm.faces.new((v_back[1], v_front[1], v_front[2], v_back[2])),
        bm.faces.new((v_back[2], v_front[2], v_front[0], v_back[0])),
    ]
    for f in faces:
        f.material_index = mat_idx


def _finalize_bm_obj(
    name: str,
    bm: bmesh.types.BMesh,
    materials: list[bpy.types.Material],
    bevel_offset: float = 0.0,
    bevel_angle: float = 35.0,
    smooth_angle: float = 38.0,
) -> bpy.types.Object:
    """Optionally bevel sharp edges, convert bmesh to Mesh Object, and apply EdgeSplit."""
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if bevel_offset > 0.0:
        bevel_sharp_edges(bm, offset=bevel_offset, angle_deg=bevel_angle)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    for mat in materials:
        obj.data.materials.append(mat)
    set_smooth_by_angle(obj, angle_deg=smooth_angle)
    return obj


def build_metal_support_column_3m5() -> None:
    """Build and export metal_support_column_3m5 (0.36x0.36x3.50m riveted H-beam column)."""
    reset_scene()
    mats = [get_mat("truss_steel"), get_mat("rusted_steel"), get_mat("painted_metal")]

    bm_main = bmesh.new()
    # Baseplate & cap plate (0.36 x 0.36 x 0.025m)
    _add_box(bm_main, 0.0, 0.0, 0.0125, 0.36, 0.36, 0.025, 1)
    _add_box(bm_main, 0.0, 0.0, 3.4875, 0.36, 0.36, 0.025, 1)

    # H-beam shaft (Z = 0.025 .. 3.475)
    shaft_h = 3.45
    shaft_cz = 1.75
    _add_box(bm_main, 0.0, -0.099, shaft_cz, 0.22, 0.022, shaft_h, 0)
    _add_box(bm_main, 0.0, 0.099, shaft_cz, 0.22, 0.022, shaft_h, 0)
    _add_box(bm_main, 0.0, 0.0, shaft_cz, 0.022, 0.176, shaft_h, 0)

    # Mid-height riveted splice collar
    _add_box(bm_main, 0.0, -0.114, 1.75, 0.23, 0.010, 0.22, 2)
    _add_box(bm_main, 0.0, 0.114, 1.75, 0.23, 0.010, 0.22, 2)

    bm_det = bmesh.new()
    # Baseplate & cap gussets (4 at bottom, 4 at top)
    for sign_y in (-1.0, 1.0):
        _add_wedge_gusset_x(bm_det, 0.0, sign_y * 0.11, 0.025, sign_y * 0.065, 0.18, 0.016, 1)
        _add_wedge_gusset_x(bm_det, 0.0, sign_y * 0.11, 3.475, sign_y * 0.065, -0.18, 0.016, 1)
    for sign_x in (-1.0, 1.0):
        _add_wedge_gusset_y(bm_det, 0.0, sign_x * 0.011, 0.025, sign_x * 0.15, 0.18, 0.016, 1)
        _add_wedge_gusset_y(bm_det, 0.0, sign_x * 0.011, 3.475, sign_x * 0.15, -0.18, 0.016, 1)

    # Anchor bolts at baseplate corners (4-sided low-poly bolts)
    for sx in (-0.14, 0.14):
        for sy in (-0.14, 0.14):
            _add_cyl(bm_det, sx, sy, 0.032, 0.012, 0.016, segments=4, axis="Z", mat_idx=1)

    # Rivets on splice collar
    for sy in (-0.121, 0.121):
        for sx in (-0.075, 0.075):
            for sz in (1.68, 1.82):
                _add_cyl(bm_det, sx, sy, sz, 0.008, 0.008, segments=4, axis="Y", mat_idx=1)

    obj_main = _finalize_bm_obj("metal_support_column_3m5_body", bm_main, mats, bevel_offset=0.003)
    obj_det = _finalize_bm_obj("metal_support_column_3m5_gussets", bm_det, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_main, obj_det],
        category="support_object",
        slug="metal_support_column_3m5",
        tri_budget=900,
        collision_hint="BoxShape3D",
        layer="Layer 1 Environment",
    )


def build_metal_support_brace() -> None:
    """Build and export metal_support_brace (0.30x1.60x1.60m diagonal steel truss knee-brace)."""
    reset_scene()
    mats = [get_mat("truss_steel"), get_mat("rusted_steel")]

    bm_main = bmesh.new()
    # Vertical wall-mount plate + flange at Y = 0..0.04, Z = 0..1.60
    _add_box(bm_main, 0.0, 0.012, 0.80, 0.30, 0.024, 1.60, 1)
    _add_box(bm_main, 0.0, 0.036, 0.80, 0.22, 0.024, 1.56, 0)

    # Horizontal ceiling/beam-mount plate + flange at Z = 1.56..1.60, Y = 0..1.60
    _add_box(bm_main, 0.0, 0.80, 1.588, 0.30, 1.60, 0.024, 1)
    _add_box(bm_main, 0.0, 0.80, 1.564, 0.22, 1.56, 0.024, 0)

    # Twin diagonal truss chords from (y=0.05, z=0.05) to (y=1.55, z=1.55)
    p0 = Vector((0.0, 0.05, 0.05))
    p1 = Vector((0.0, 1.55, 1.55))
    for sx in (-0.085, 0.085):
        _add_oriented_box(bm_main, p0 + Vector((sx, 0.0, 0.0)), p1 + Vector((sx, 0.0, 0.0)), 0.04, 0.065, 0)

    bm_det = bmesh.new()
    # Cross-batten plates connecting twin diagonal chords
    for t in (0.25, 0.50, 0.75):
        pt = p0.lerp(p1, t)
        _add_oriented_box(bm_det, pt - Vector((0.0, 0.05, 0.05)), pt + Vector((0.0, 0.05, 0.05)), 0.14, 0.018, 1)

    # Secondary internal truss struts from corner (y=0.04, z=1.56) to diagonal midpoint
    corner_top = Vector((0.0, 0.04, 1.56))
    mid_diag = p0.lerp(p1, 0.50)
    _add_oriented_box(bm_det, corner_top, mid_diag, 0.05, 0.04, 0)

    # Triangular corner gussets at bottom and top ends of diagonal chord
    for sx in (-0.085, 0.085):
        _add_wedge_gusset_x(bm_det, sx, 0.024, 0.024, 0.28, 0.28, 0.016, 1)
        _add_wedge_gusset_x(bm_det, sx, 1.576, 1.576, -0.28, -0.28, 0.016, 1)

    # Mounting bolts on vertical and horizontal plates
    for sx in (-0.11, 0.11):
        for sz in (0.14, 0.80, 1.46):
            _add_cyl(bm_det, sx, 0.028, sz, 0.010, 0.012, segments=4, axis="Y", mat_idx=1)
        for sy in (0.14, 0.80, 1.46):
            _add_cyl(bm_det, sx, sy, 1.572, 0.010, 0.012, segments=4, axis="Z", mat_idx=1)

    obj_main = _finalize_bm_obj("metal_support_brace_frame", bm_main, mats, bevel_offset=0.003)
    obj_det = _finalize_bm_obj("metal_support_brace_truss", bm_det, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_main, obj_det],
        category="support_object",
        slug="metal_support_brace",
        tri_budget=900,
        collision_hint="BoxShape3D",
        layer="Layer 1 Environment",
    )


def build_concrete_pillar_tall_6m() -> None:
    """Build and export concrete_pillar_tall_6m (0.64x0.64x6.00m chamfered concrete column)."""
    reset_scene()
    mats = [get_mat("concrete_stained"), get_mat("concrete_rough"), get_mat("rusted_steel")]

    bm_main = bmesh.new()
    # Stepped plinth base (0.64 x 0.64 x 0.36m) + transition collar (0.56 x 0.56 x 0.16m)
    _add_box(bm_main, 0.0, 0.0, 0.18, 0.64, 0.64, 0.36, 1)
    _add_box(bm_main, 0.0, 0.0, 0.44, 0.56, 0.56, 0.16, 1)

    # Main chamfered shaft (0.50 x 0.50 x 4.96m, Z = 0.52..5.48)
    _add_box(bm_main, 0.0, 0.0, 3.00, 0.50, 0.50, 4.96, 0)

    # Flared capital collar (0.56 x 0.56 x 0.16m) + top cap block (0.64 x 0.64 x 0.36m)
    _add_box(bm_main, 0.0, 0.0, 5.56, 0.56, 0.56, 0.16, 1)
    _add_box(bm_main, 0.0, 0.0, 5.82, 0.64, 0.64, 0.36, 1)

    bm_det = bmesh.new()
    # Rusted steel collar bands at plinth & capital transitions
    _add_box(bm_det, 0.0, 0.0, 0.53, 0.52, 0.52, 0.04, 2)
    _add_box(bm_det, 0.0, 0.0, 5.47, 0.52, 0.52, 0.04, 2)

    obj_main = _finalize_bm_obj("concrete_pillar_tall_6m_body", bm_main, mats, bevel_offset=0.022)
    obj_det = _finalize_bm_obj("concrete_pillar_tall_6m_bands", bm_det, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_main, obj_det],
        category="support_object",
        slug="concrete_pillar_tall_6m",
        tri_budget=600,
        collision_hint="BoxShape3D",
        layer="Layer 1 Environment",
    )


def build_concrete_support_block() -> None:
    """Build and export concrete_support_block (0.80x1.20x0.60m precast pipe/equipment cradle)."""
    reset_scene()
    mats = [get_mat("concrete_rough"), get_mat("concrete_stained"), get_mat("rusted_steel")]

    bm_main = bmesh.new()
    # Heavy precast base footing (0.80 x 1.20 x 0.22m)
    _add_box(bm_main, 0.0, 0.0, 0.11, 0.80, 1.20, 0.22, 1)

    # Lower cradle bed (0.72 x 1.12 x 0.20m, Z = 0.22..0.42)
    _add_box(bm_main, 0.0, 0.0, 0.32, 0.72, 1.12, 0.20, 0)

    # Two raised cradle shoulders along Y (Z = 0.42..0.592) leaving central saddle trough
    _add_box(bm_main, -0.25, 0.0, 0.506, 0.22, 1.12, 0.172, 0)
    _add_box(bm_main, 0.25, 0.0, 0.506, 0.22, 1.12, 0.172, 0)

    bm_det = bmesh.new()
    # Steel wear-pads / anchor plates on shoulder tops and saddle bed
    _add_box(bm_det, -0.25, 0.0, 0.596, 0.16, 0.96, 0.008, 2)
    _add_box(bm_det, 0.25, 0.0, 0.596, 0.16, 0.96, 0.008, 2)
    _add_box(bm_det, 0.0, -0.35, 0.425, 0.26, 0.10, 0.012, 2)
    _add_box(bm_det, 0.0, 0.35, 0.425, 0.26, 0.10, 0.012, 2)

    obj_main = _finalize_bm_obj("concrete_support_block_body", bm_main, mats, bevel_offset=0.015)
    obj_det = _finalize_bm_obj("concrete_support_block_plates", bm_det, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_main, obj_det],
        category="support_object",
        slug="concrete_support_block",
        tri_budget=300,
        collision_hint="BoxShape3D",
        layer="Layer 1 Environment",
    )


def build_floor_grate_lattice() -> None:
    """Build and export floor_grate_lattice (1.40x1.20x0.06m framed galvanized lattice grate)."""
    reset_scene()
    mats = [get_mat("galvanized_steel"), get_mat("lattice_grate"), get_mat("rusted_steel")]

    bm_main = bmesh.new()
    # Outer perimeter frame (1.40 x 1.20 x 0.06m)
    _add_box(bm_main, 0.0, -0.575, 0.03, 1.40, 0.05, 0.06, 0)
    _add_box(bm_main, 0.0, 0.575, 0.03, 1.40, 0.05, 0.06, 0)
    _add_box(bm_main, -0.675, 0.0, 0.03, 0.05, 1.10, 0.06, 0)
    _add_box(bm_main, 0.675, 0.0, 0.03, 0.05, 1.10, 0.06, 0)
    # Center stiffener bar
    _add_box(bm_main, 0.0, 0.0, 0.03, 0.03, 1.10, 0.056, 0)

    bm_det = bmesh.new()
    # 9 longitudinal load-bearing bars along X
    for i in range(9):
        y_pos = -0.44 + i * 0.11
        _add_box(bm_det, 0.0, y_pos, 0.032, 1.30, 0.012, 0.042, 1)

    # 10 cross-bars along Y (skipping x=0 center stiffener)
    for x_pos in (-0.55, -0.44, -0.33, -0.22, -0.11, 0.11, 0.22, 0.33, 0.44, 0.55):
        _add_box(bm_det, x_pos, 0.0, 0.038, 0.010, 1.10, 0.024, 1)

    # 4 corner hold-down clamp clips
    for sx in (-0.65, 0.65):
        for sy in (-0.55, 0.55):
            _add_box(bm_det, sx, sy, 0.058, 0.04, 0.04, 0.008, 2)

    obj_main = _finalize_bm_obj("floor_grate_lattice_frame", bm_main, mats, bevel_offset=0.003)
    obj_det = _finalize_bm_obj("floor_grate_lattice_bars", bm_det, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_main, obj_det],
        category="support_object",
        slug="floor_grate_lattice",
        tri_budget=800,
        collision_hint="BoxShape3D",
        layer="Layer 1 Environment",
    )


def build_metal_fencing_panel_2m() -> None:
    """Build and export metal_fencing_panel_2m (2.00x0.06x1.20m welded steel safety fence)."""
    reset_scene()
    mats = [get_mat("painted_metal"), get_mat("truss_steel"), get_mat("rusted_steel")]

    bm_main = bmesh.new()
    # Left & right end posts (0.06 x 0.06 x 1.20m)
    _add_box(bm_main, -0.97, 0.0, 0.60, 0.06, 0.06, 1.20, 1)
    _add_box(bm_main, 0.97, 0.0, 0.60, 0.06, 0.06, 1.20, 1)

    # Top, middle, and bottom horizontal rails
    _add_box(bm_main, 0.0, 0.0, 1.14, 1.88, 0.045, 0.045, 0)
    _add_box(bm_main, 0.0, 0.0, 0.62, 1.88, 0.035, 0.035, 0)
    _add_box(bm_main, 0.0, 0.0, 0.10, 1.88, 0.045, 0.045, 0)

    bm_det = bmesh.new()
    # 11 vertical pickets evenly spaced across panel interior
    for i in range(11):
        px = -0.80 + i * 0.16
        _add_box(bm_det, px, 0.0, 0.62, 0.020, 0.020, 1.00, 1)

    # 4 corner mounting/weld gusset tabs
    for sx in (-0.92, 0.92):
        for sz in (0.12, 1.12):
            _add_box(bm_det, sx, 0.0, sz, 0.04, 0.052, 0.05, 2)

    obj_main = _finalize_bm_obj("metal_fencing_panel_2m_frame", bm_main, mats, bevel_offset=0.003)
    obj_det = _finalize_bm_obj("metal_fencing_panel_2m_pickets", bm_det, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_main, obj_det],
        category="support_object",
        slug="metal_fencing_panel_2m",
        tri_budget=900,
        collision_hint="BoxShape3D",
        layer="Layer 1 Environment",
    )


def build_wood_plank_walkway() -> None:
    """Build and export wood_plank_walkway (0.24x2.00x0.04m timber board with iron end bands)."""
    reset_scene()
    mats = [get_mat("timber_sleeper"), get_mat("rusted_steel")]

    bm_main = bmesh.new()
    # Main weathered timber plank
    _add_box(bm_main, 0.0, 0.0, 0.02, 0.236, 1.98, 0.038, 0)

    bm_det = bmesh.new()
    # Iron end-clamp bands at both ends
    _add_box(bm_det, 0.0, -0.9725, 0.02, 0.24, 0.055, 0.04, 1)
    _add_box(bm_det, 0.0, 0.9725, 0.02, 0.24, 0.055, 0.04, 1)

    # 4 nail/rivet heads on top of end bands
    for sy in (-0.9725, 0.9725):
        for sx in (-0.075, 0.075):
            _add_cyl(bm_det, sx, sy, 0.041, 0.007, 0.004, segments=4, axis="Z", mat_idx=1)

    obj_main = _finalize_bm_obj("wood_plank_walkway_timber", bm_main, mats, bevel_offset=0.003)
    obj_det = _finalize_bm_obj("wood_plank_walkway_bands", bm_det, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_main, obj_det],
        category="support_object",
        slug="wood_plank_walkway",
        tri_budget=200,
        collision_hint="BoxShape3D",
        layer="Layer 3 Interactive",
    )


def main() -> None:
    """Build and export all 7 Subway Kit structural support, grate, and fence assets."""
    build_metal_support_column_3m5()
    build_metal_support_brace()
    build_concrete_pillar_tall_6m()
    build_concrete_support_block()
    build_floor_grate_lattice()
    build_metal_fencing_panel_2m()
    build_wood_plank_walkway()
    print("[SubwayKit] All 7 support_object assets built and exported successfully.")


if __name__ == "__main__":
    main()
