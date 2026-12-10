"""Procedural Blender 5.3 builder for Subway Tunnels kit rolling stock, doors, and benches."""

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
    RAIL_GAUGE,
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


def _add_rot_box(
    bm: bmesh.types.BMesh,
    cx: float,
    cy: float,
    cz: float,
    sx: float,
    sy: float,
    sz: float,
    rx: float = 0.0,
    ry: float = 0.0,
    rz: float = 0.0,
    mat_idx: int = 0,
) -> list[bmesh.types.BMFace]:
    """Create a rotated box in bm centered at (cx, cy, cz) with Euler XYZ angles."""
    rot = (
        Matrix.Rotation(rz, 4, "Z")
        @ Matrix.Rotation(ry, 4, "Y")
        @ Matrix.Rotation(rx, 4, "X")
    )
    mat = Matrix.Translation((cx, cy, cz)) @ rot @ Matrix.Diagonal((sx, sy, sz, 1.0))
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
    segments: int = 12,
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


def _add_wheelset(
    bm: bmesh.types.BMesh,
    cy: float,
    wheel_r: float = 0.34,
    tread_w: float = 0.11,
    flange_r: float = 0.37,
    flange_w: float = 0.025,
    axle_r: float = 0.06,
    segments: int = 16,
    mat_wheel: int = 0,
    mat_axle: int = 0,
) -> None:
    """Create a 1.52m broad-gauge rail wheelset centered at y=cy, resting at z=0."""
    cz = wheel_r
    half_gauge = RAIL_GAUGE * 0.5
    tread_cx = half_gauge + tread_w * 0.5
    flange_cx = half_gauge - flange_w * 0.4

    # Axle shaft spanning both wheels and protruding for axle boxes
    _add_cyl(bm, 0.0, cy, cz, axle_r, RAIL_GAUGE + 0.42, segments=10, axis="X", mat_idx=mat_axle)

    for sign in (-1.0, 1.0):
        # Main wheel tread
        _add_cyl(
            bm,
            sign * tread_cx,
            cy,
            cz,
            wheel_r,
            tread_w,
            segments=segments,
            axis="X",
            mat_idx=mat_wheel,
        )
        # Inner wheel flange
        _add_cyl(
            bm,
            sign * flange_cx,
            cy,
            cz,
            flange_r,
            flange_w,
            segments=segments,
            axis="X",
            mat_idx=mat_wheel,
        )
        # Outer hub boss
        _add_cyl(
            bm,
            sign * (tread_cx + tread_w * 0.5 + 0.02),
            cy,
            cz,
            wheel_r * 0.36,
            0.04,
            segments=10,
            axis="X",
            mat_idx=mat_axle,
        )


def _add_coupler(
    bm: bmesh.types.BMesh,
    cy: float,
    cz: float,
    dir_y: float,
    mat_idx: int = 0,
) -> None:
    """Create a Soviet SA-3 style rail coupler at y=cy, z=cz pointing along dir_y (+1/-1)."""
    # Draft gear pocket
    _add_box(bm, 0.0, cy + dir_y * 0.08, cz, 0.24, 0.16, 0.20, mat_idx)
    # Coupler shank
    _add_box(bm, 0.0, cy + dir_y * 0.24, cz, 0.14, 0.20, 0.12, mat_idx)
    # Coupler head block
    _add_box(bm, 0.0, cy + dir_y * 0.37, cz, 0.28, 0.12, 0.22, mat_idx)
    # Locking jaw
    _add_box(bm, 0.06, cy + dir_y * 0.42, cz, 0.09, 0.08, 0.18, mat_idx)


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


def build_rail_flatbed_trolley() -> None:
    """Build and export rail_flatbed_trolley (2.20x6.00x1.45m broad-gauge service flatbed)."""
    reset_scene()
    mats = [
        get_mat("rail_steel"),
        get_mat("rusted_steel"),
        get_mat("painted_metal"),
        get_mat("table_wood"),
    ]

    bm_frame = bmesh.new()
    # Main longitudinal steel I-beam sills (chassis at z=0.68..0.90)
    for sx in (-0.82, 0.82):
        _add_box(bm_frame, sx, 0.0, 0.76, 0.12, 5.16, 0.22, 1)
    # Center spine beam
    _add_box(bm_frame, 0.0, 0.0, 0.74, 0.18, 5.16, 0.18, 1)
    # End buffer beams (painted metal)
    for sy in (-2.56, 2.56):
        _add_box(bm_frame, 0.0, sy, 0.78, 2.16, 0.12, 0.26, 2)
        # Side deck edge channels
    for sx in (-1.04, 1.04):
        _add_box(bm_frame, sx, 0.0, 0.86, 0.08, 5.20, 0.12, 2)
    # Crossmembers
    for cy in (-2.0, -1.0, 0.0, 1.0, 2.0):
        _add_box(bm_frame, 0.0, cy, 0.78, 2.04, 0.09, 0.14, 1)

    # 4 corner stakes + 4 mid-side stakes up to z=1.45m
    for sx in (-1.04, 1.04):
        for sy in (-2.48, -0.85, 0.85, 2.48):
            # Stake socket
            _add_box(bm_frame, sx, sy, 0.87, 0.11, 0.11, 0.14, 1)
            # Vertical steel stake post (top at 1.45m)
            _add_box(bm_frame, sx, sy, 1.16, 0.07, 0.07, 0.58, 2)

    # Top horizontal side safety rails between stakes
    for sx in (-1.04, 1.04):
        _add_box(bm_frame, sx, 0.0, 1.38, 0.04, 5.02, 0.05, 1)
        _add_box(bm_frame, sx, 0.0, 1.14, 0.04, 5.02, 0.04, 1)

    bm_wood = bmesh.new()
    # Timber deck planks (9 longitudinal boards spanning y=-2.50..2.50, z=0.87..0.93)
    plank_w = 0.205
    for i in range(9):
        px = -0.88 + i * 0.22
        _add_box(bm_wood, px, 0.0, 0.90, plank_w, 5.02, 0.06, 3)

    bm_run = bmesh.new()
    # 2 wheelsets (4 flanged wheels) on 1.52m gauge, wheel radius 0.34m -> axle z=0.34m
    for wy in (-1.75, 1.75):
        _add_wheelset(
            bm_run,
            cy=wy,
            wheel_r=0.34,
            tread_w=0.11,
            flange_r=0.37,
            segments=16,
            mat_wheel=0,
            mat_axle=0,
        )
        # Axle boxes & leaf spring hangers on both sides
        for sx in (-0.98, 0.98):
            _add_box(bm_run, sx, wy, 0.36, 0.18, 0.24, 0.22, 1)
            _add_box(bm_run, sx, wy, 0.54, 0.14, 0.38, 0.14, 1)
            # Journal cap
            _add_cyl(bm_run, sx + (0.09 if sx > 0 else -0.09), wy, 0.34, 0.065, 0.05, 8, "X", 0)

    # Couplers at both ends (reaching y = +-3.00m for 6.00m total length)
    _add_coupler(bm_run, cy=-2.56, cz=0.76, dir_y=-1.0, mat_idx=0)
    _add_coupler(bm_run, cy=2.56, cz=0.76, dir_y=1.0, mat_idx=0)

    obj_frame = _finalize_bm_obj("flatbed_frame", bm_frame, mats, bevel_offset=0.006)
    obj_wood = _finalize_bm_obj("flatbed_deck", bm_wood, mats, bevel_offset=0.004)
    obj_run = _finalize_bm_obj("flatbed_running_gear", bm_run, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_frame, obj_wood, obj_run],
        category="train",
        slug="rail_flatbed_trolley",
        tri_budget=3200,
        collision_hint="ConcavePolygonShape3D",
        layer="Layer 1 Environment",
    )


def build_metro_draisine_mk2() -> None:
    """Build and export metro_draisine_mk2 (2.40x6.20x3.25m Soviet MK2-15 motor car)."""
    reset_scene()
    mats = [
        get_mat("olive_metal"),
        get_mat("painted_metal"),
        get_mat("red_enamel"),
        get_mat("rail_steel"),
        get_mat("rusted_steel"),
        get_mat("charcoal_plastic"),
    ]

    bm_body = bmesh.new()
    # Lower chassis skirt & main deck (2.36 x 5.40 x 0.30 at z=0.80)
    _add_box(bm_body, 0.0, 0.0, 0.80, 2.36, 5.40, 0.30, 1)
    # Red warning buffer beams at front/rear (2.40m wide)
    for sy in (-2.72, 2.72):
        _add_box(bm_body, 0.0, sy, 0.80, 2.40, 0.16, 0.32, 2)

    # Rear engine hood / equipment compartment (y=0.60..2.50, z=0.95..2.05)
    _add_box(bm_body, 0.0, 1.55, 1.50, 2.00, 1.90, 1.10, 0)
    # Engine hood louvers / side access doors
    for sx in (-1.01, 1.01):
        _add_box(bm_body, sx, 1.55, 1.50, 0.04, 1.50, 0.82, 4)
        for ly in (1.05, 1.30, 1.55, 1.80, 2.05):
            _add_box(bm_body, sx + (0.025 if sx > 0 else -0.025), ly, 1.62, 0.02, 0.14, 0.38, 1)

    # Armored main cab (y=-2.45..0.55, z=0.95..2.92)
    # Lower cab hull
    _add_box(bm_body, 0.0, -0.95, 1.48, 2.32, 3.00, 1.06, 0)
    # Upper cab pillars & walls (leaving front/rear/side window recesses)
    # Front corner pillars
    for sx in (-1.06, 1.06):
        _add_box(bm_body, sx, -2.35, 2.42, 0.20, 0.20, 0.86, 0)
        _add_box(bm_body, sx, 0.45, 2.42, 0.20, 0.20, 0.86, 0)
        # Mid-side pillars
        _add_box(bm_body, sx, -0.95, 2.42, 0.18, 0.24, 0.86, 0)
    # Front windshield center mullion & header
    _add_box(bm_body, 0.0, -2.35, 2.42, 0.16, 0.16, 0.86, 0)
    _add_box(bm_body, 0.0, -2.35, 2.86, 2.32, 0.22, 0.18, 0)
    # Rear cab header & side headers
    _add_box(bm_body, 0.0, 0.45, 2.86, 2.32, 0.22, 0.18, 0)
    for sx in (-1.06, 1.06):
        _add_box(bm_body, sx, -0.95, 2.86, 0.20, 3.00, 0.18, 0)

    # Arched / beveled cab roof (top at z=3.08)
    _add_box(bm_body, 0.0, -0.95, 3.00, 2.36, 3.10, 0.16, 1)
    _add_box(bm_body, 0.0, -0.95, 3.12, 1.90, 2.90, 0.10, 1)

    bm_det = bmesh.new()
    # Windshield frames & recessed dark glass panels
    for sx in (-0.54, 0.54):
        _add_box(bm_det, sx, -2.34, 2.42, 0.86, 0.12, 0.72, 5)
        # Side cab windows
        _add_box(bm_det, sx * 2.02, -1.65, 2.42, 0.08, 1.06, 0.68, 5)
        _add_box(bm_det, sx * 2.02, -0.25, 2.42, 0.08, 1.06, 0.68, 5)
    # Rear cab window
    _add_box(bm_det, 0.0, 0.44, 2.48, 1.60, 0.10, 0.56, 5)

    # Roof exhaust stack & muffler (reaching z=3.25m)
    _add_cyl(bm_det, 0.45, 1.05, 2.55, 0.09, 1.15, segments=10, axis="Z", mat_idx=4)
    _add_cyl(bm_det, 0.45, 1.05, 2.45, 0.16, 0.55, segments=10, axis="Z", mat_idx=4)
    _add_rot_box(bm_det, 0.45, 1.08, 3.18, 0.14, 0.20, 0.14, rx=0.35, mat_idx=4)
    # Roof warning beacon / vent cowl at z=3.20..3.25
    _add_cyl(bm_det, -0.55, -1.85, 3.21, 0.10, 0.08, segments=10, axis="Z", mat_idx=2)
    _add_box(bm_det, 0.0, -0.85, 3.20, 0.65, 0.70, 0.09, 4)

    # Twin front headlamps + upper cyclops headlamp
    for sx in (-0.75, 0.75):
        _add_cyl(bm_det, sx, -2.79, 1.12, 0.13, 0.14, segments=12, axis="Y", mat_idx=5)
        _add_cyl(bm_det, sx, -2.85, 1.12, 0.10, 0.04, segments=12, axis="Y", mat_idx=3)
    _add_cyl(bm_det, 0.0, -2.46, 2.86, 0.14, 0.16, segments=12, axis="Y", mat_idx=5)
    # Rear red tail lamps
    for sx in (-0.82, 0.82):
        _add_cyl(bm_det, sx, 2.79, 1.08, 0.09, 0.08, segments=10, axis="Y", mat_idx=2)

    # Side boarding steps & handrails (flush within 2.40m width)
    for sx in (-1.12, 1.12):
        _add_box(bm_det, sx, -0.95, 0.48, 0.16, 0.60, 0.04, 4)
        _add_box(bm_det, sx, -0.95, 0.65, 0.16, 0.60, 0.04, 4)

    bm_run = bmesh.new()
    # 2 wheelsets on 1.52m gauge
    for wy in (-1.70, 1.70):
        _add_wheelset(
            bm_run,
            cy=wy,
            wheel_r=0.36,
            tread_w=0.11,
            flange_r=0.39,
            segments=16,
            mat_wheel=3,
            mat_axle=3,
        )
        for sx in (-0.98, 0.98):
            _add_box(bm_run, sx, wy, 0.40, 0.20, 0.28, 0.26, 4)
            _add_box(bm_run, sx, wy, 0.58, 0.16, 0.42, 0.14, 4)

    # Underbody fuel tank & air reservoirs
    _add_box(bm_run, 0.0, 0.0, 0.48, 1.35, 1.50, 0.34, 4)
    # Heavy front/rear bumpers & SA-3 couplers (total length 6.20m -> y = +-3.10m)
    _add_coupler(bm_run, cy=-2.64, cz=0.76, dir_y=-1.0, mat_idx=3)
    _add_coupler(bm_run, cy=2.64, cz=0.76, dir_y=1.0, mat_idx=3)

    obj_body = _finalize_bm_obj("draisine_body", bm_body, mats, bevel_offset=0.008)
    obj_det = _finalize_bm_obj("draisine_details", bm_det, mats, bevel_offset=0.0)
    obj_run = _finalize_bm_obj("draisine_running_gear", bm_run, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_body, obj_det, obj_run],
        category="train",
        slug="metro_draisine_mk2",
        tri_budget=5500,
        collision_hint="ConcavePolygonShape3D",
        layer="Layer 1 Environment",
    )


def build_metro_car_shell_6m() -> None:
    """Build and export metro_car_shell_6m (2.60x6.00x3.40m modular Soviet metro carriage)."""
    reset_scene()
    mats = [
        get_mat("painted_metal"),
        get_mat("olive_metal"),
        get_mat("red_enamel"),
        get_mat("rail_steel"),
        get_mat("rusted_steel"),
        get_mat("charcoal_plastic"),
    ]

    bm_hull = bmesh.new()
    # Interior floor deck (z=0.88..0.98, 2.52 x 5.96)
    _add_box(bm_hull, 0.0, 0.0, 0.93, 2.52, 5.96, 0.10, 4)

    # Side walls with central 1.44m x 1.96m doorway cutout (y = -0.72..+0.72, z = 0.98..2.94)
    # Plus two recessed window bays per side (y in [-2.45..-1.15] and [1.15..2.45])
    for sx in (-1.24, 1.24):
        # Lower skirt & waist panels left & right of doorway
        for y0, y1 in ((-2.98, -0.72), (0.72, 2.98)):
            cy = (y0 + y1) * 0.5
            ly = y1 - y0
            # Lower wall up to window sill (z=0.98..1.86)
            _add_box(bm_hull, sx, cy, 1.42, 0.12, ly, 0.88, 0)
            # Soviet beltline stripe (z=1.82..1.94)
            _add_box(bm_hull, sx + (0.015 if sx > 0 else -0.015), cy, 1.88, 0.10, ly, 0.12, 2)
            # Upper header above windows (z=2.76..3.04)
            _add_box(bm_hull, sx, cy, 2.90, 0.12, ly, 0.28, 0)

        # Vertical pillars framing windows & doorway
        for py, pw in ((-2.78, 0.40), (-0.94, 0.44), (0.94, 0.44), (2.78, 0.40)):
            _add_box(bm_hull, sx, py, 2.31, 0.12, pw, 0.90, 0)

        # Doorway header above 1.96m cutout (z=2.94..3.04)
        _add_box(bm_hull, sx, 0.0, 2.99, 0.12, 1.44, 0.10, 0)

    # Corrugated lower skirt ribs along side panels (4 horizontal ribs each side)
    for sx in (-1.30, 1.30):
        for y0, y1 in ((-2.96, -0.74), (0.74, 2.96)):
            cy = (y0 + y1) * 0.5
            ly = y1 - y0
            for rz in (1.10, 1.26, 1.42, 1.58):
                _add_box(bm_hull, sx, cy, rz, 0.03, ly, 0.04, 4)

    # Arched metro roof (3-tier chamfered vault from z=3.04 to z=3.34)
    _add_box(bm_hull, 0.0, 0.0, 3.09, 2.54, 6.00, 0.12, 0)
    _add_box(bm_hull, 0.0, 0.0, 3.20, 2.12, 5.98, 0.12, 0)
    _add_box(bm_hull, 0.0, 0.0, 3.29, 1.48, 5.96, 0.08, 1)

    bm_det = bmesh.new()
    # Recessed window frames (charcoal rubber gaskets around 4 side windows)
    for sx in (-1.22, 1.22):
        for wy in (-1.86, 1.86):
            # Bottom, top, left, right frame bars
            _add_box(bm_det, sx, wy, 1.91, 0.14, 1.40, 0.06, 5)
            _add_box(bm_det, sx, wy, 2.73, 0.14, 1.40, 0.06, 5)
            _add_box(bm_det, sx, wy - 0.67, 2.32, 0.14, 0.06, 0.78, 5)
            _add_box(bm_det, sx, wy + 0.67, 2.32, 0.14, 0.06, 0.78, 5)
        # Doorway jambs & sill
        _add_box(bm_det, sx, -0.72, 1.96, 0.14, 0.05, 1.96, 5)
        _add_box(bm_det, sx, 0.72, 1.96, 0.14, 0.05, 1.96, 5)
        _add_box(bm_det, sx, 0.0, 0.99, 0.15, 1.44, 0.04, 3)

    # 3 Arched roof ventilation scoops ("chernopak" metro roof vents, top at z=3.40m)
    for vy in (-1.90, 0.0, 1.90):
        _add_box(bm_det, 0.0, vy, 3.35, 0.76, 0.90, 0.10, 1)
        _add_box(bm_det, 0.0, vy, 3.36, 0.84, 0.72, 0.06, 4)

    bm_bogie = bmesh.new()
    # 1.52m bogie frame + 2 wheelsets + underbody equipment boxes
    for wy in (-1.80, 1.80):
        _add_wheelset(
            bm_bogie,
            cy=wy,
            wheel_r=0.38,
            tread_w=0.11,
            flange_r=0.41,
            segments=16,
            mat_wheel=3,
            mat_axle=3,
        )
    # Bogie side frames & bolster beam
    for sx in (-1.02, 1.02):
        _add_box(bm_bogie, sx, -1.80, 0.48, 0.18, 1.05, 0.24, 4)
        _add_box(bm_bogie, sx, 1.80, 0.48, 0.18, 1.05, 0.24, 4)
        # Coil spring clusters
        for wy in (-1.80, 1.80):
            _add_cyl(bm_bogie, sx, wy - 0.18, 0.64, 0.08, 0.18, 8, "Z", 4)
            _add_cyl(bm_bogie, sx, wy + 0.18, 0.64, 0.08, 0.18, 8, "Z", 4)
    # Underbody resistor & compressor boxes
    _add_box(bm_bogie, -0.55, 0.0, 0.62, 0.72, 1.65, 0.42, 4)
    _add_box(bm_bogie, 0.55, 0.0, 0.64, 0.68, 1.40, 0.36, 4)

    obj_hull = _finalize_bm_obj("metro_car_hull", bm_hull, mats, bevel_offset=0.008)
    obj_det = _finalize_bm_obj("metro_car_details", bm_det, mats, bevel_offset=0.0)
    obj_bogie = _finalize_bm_obj("metro_car_bogie", bm_bogie, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_hull, obj_det, obj_bogie],
        category="train",
        slug="metro_car_shell_6m",
        tri_budget=5500,
        collision_hint="ConcavePolygonShape3D",
        layer="Layer 1 Environment",
    )


def build_metro_car_door_leaf() -> None:
    """Build and export metro_car_door_leaf (0.72x0.08x1.96m sliding metro door leaf)."""
    reset_scene()
    mats = [
        get_mat("painted_metal"),
        get_mat("charcoal_plastic"),
        get_mat("rail_steel"),
    ]

    bm_door = bmesh.new()
    # Door leaf: X = 0.72m wide, Y = 0.08m thick, Z = 1.96m tall (z=0.0..1.96)
    # Lower solid panel (z=0.02..1.04)
    _add_box(bm_door, 0.0, 0.0, 0.53, 0.67, 0.064, 1.02, 0)
    # Left & right stiles around upper window (z=1.04..1.84)
    _add_box(bm_door, -0.275, 0.0, 1.44, 0.12, 0.064, 0.80, 0)
    _add_box(bm_door, 0.275, 0.0, 1.44, 0.12, 0.064, 0.80, 0)
    # Top rail (z=1.84..1.94)
    _add_box(bm_door, 0.0, 0.0, 1.89, 0.67, 0.064, 0.10, 0)

    # Rounded upper window corner gussets (chamfered corners for classic metro look)
    for sx in (-0.19, 0.19):
        for sz in (1.07, 1.81):
            _add_rot_box(
                bm_door,
                sx,
                0.0,
                sz,
                0.09,
                0.064,
                0.09,
                ry=math.pi * 0.25,
                mat_idx=0,
            )

    bm_trim = bmesh.new()
    # Rubber edge bumper strip (leading edge + trailing edge + top/bottom) -> X=0.72m, Y=0.08m
    _add_box(bm_trim, -0.345, 0.0, 0.98, 0.03, 0.080, 1.96, 1)
    _add_box(bm_trim, 0.345, 0.0, 0.98, 0.03, 0.072, 1.96, 1)
    _add_box(bm_trim, 0.0, 0.0, 0.01, 0.68, 0.072, 0.02, 1)
    _add_box(bm_trim, 0.0, 0.0, 1.95, 0.68, 0.072, 0.02, 2)

    # Upper window rubber gasket frame
    _add_box(bm_trim, 0.0, 0.0, 1.055, 0.44, 0.074, 0.035, 1)
    _add_box(bm_trim, 0.0, 0.0, 1.825, 0.44, 0.074, 0.035, 1)
    _add_box(bm_trim, -0.205, 0.0, 1.44, 0.035, 0.074, 0.77, 1)
    _add_box(bm_trim, 0.205, 0.0, 1.44, 0.035, 0.074, 0.77, 1)

    # Stainless grab handle bar recessed on inner face (within 0.08m thickness)
    _add_cyl(bm_trim, -0.24, 0.030, 1.02, 0.010, 0.32, 8, "Z", 2)

    obj_door = _finalize_bm_obj("metro_door_leaf", bm_door, mats, bevel_offset=0.004)
    obj_trim = _finalize_bm_obj("metro_door_trim", bm_trim, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_door, obj_trim],
        category="train",
        slug="metro_car_door_leaf",
        tri_budget=700,
        collision_hint="BoxShape3D",
        layer="Layer 3 Interactive",
    )


def build_metro_bench_seat() -> None:
    """Build and export metro_bench_seat (1.80x0.50x0.90m slatted wooden & steel bench)."""
    reset_scene()
    mats = [
        get_mat("dark_wood"),
        get_mat("rusted_steel"),
        get_mat("painted_metal"),
    ]

    bm_wood = bmesh.new()
    # 5 horizontal seat slats (width 1.80m along X, depth ~0.46m along Y, z ~ 0.44m)
    for i in range(5):
        sy = -0.17 + i * 0.085
        _add_box(bm_wood, 0.0, sy, 0.44, 1.80, 0.068, 0.032, 0)

    # 4 angled backrest slats (top reaching z = 0.90m, back at y = 0.22..0.25m)
    for i in range(4):
        sz = 0.56 + i * 0.105
        sy = 0.175 + i * 0.018
        _add_rot_box(bm_wood, 0.0, sy, sz, 1.80, 0.032, 0.078, rx=-0.16, mat_idx=0)

    bm_metal = bmesh.new()
    # 3 cast-steel leg/support frames (left, center, right)
    for sx in (-0.76, 0.0, 0.76):
        # Foot pads at z=0.0..0.03
        _add_box(bm_metal, sx, -0.18, 0.015, 0.06, 0.10, 0.03, 1)
        _add_box(bm_metal, sx, 0.18, 0.015, 0.06, 0.10, 0.03, 1)
        # Front & rear legs
        _add_box(bm_metal, sx, -0.17, 0.22, 0.04, 0.05, 0.41, 2)
        _add_box(bm_metal, sx, 0.17, 0.22, 0.04, 0.05, 0.41, 2)
        # Seat cradle bar
        _add_box(bm_metal, sx, 0.0, 0.41, 0.045, 0.44, 0.04, 2)
        # Backrest upright spine
        _add_rot_box(bm_metal, sx, 0.21, 0.65, 0.04, 0.04, 0.48, rx=-0.16, mat_idx=2)

    # End armrests (y = -0.20..+0.20, z = 0.60)
    for sx in (-0.86, 0.86):
        _add_box(bm_metal, sx, 0.0, 0.61, 0.045, 0.42, 0.04, 1)
        _add_box(bm_metal, sx, -0.16, 0.51, 0.04, 0.04, 0.18, 1)

    # Longitudinal under-seat tie bar
    _add_box(bm_metal, 0.0, 0.0, 0.22, 1.54, 0.04, 0.04, 1)

    obj_wood = _finalize_bm_obj("bench_wood_slats", bm_wood, mats, bevel_offset=0.003)
    obj_metal = _finalize_bm_obj("bench_steel_frames", bm_metal, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_wood, obj_metal],
        category="train",
        slug="metro_bench_seat",
        tri_budget=900,
        collision_hint="BoxShape3D",
        layer="Layer 1 Environment",
    )


def main() -> None:
    """Build and export all 5 Subway Kit train, door leaf, and bench assets."""
    build_rail_flatbed_trolley()
    build_metro_draisine_mk2()
    build_metro_car_shell_6m()
    build_metro_car_door_leaf()
    build_metro_bench_seat()
    print("[SubwayKit] All 5 train assets built and exported successfully.")


if __name__ == "__main__":
    main()
