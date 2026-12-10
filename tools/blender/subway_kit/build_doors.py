"""Procedural Blender 5.3 builder for Subway Tunnels kit doors, frames, blast gates, and plaques."""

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
    HERMETIC_DOOR_H,
    HERMETIC_DOOR_W,
    HERMETIC_GATE_H,
    HERMETIC_GATE_W,
    SERVICE_DOOR_H,
    SERVICE_DOOR_W,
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
    verts = ret["verts"]
    vert_set = set(verts)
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
    segments: int = 8,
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
    verts = ret["verts"]
    vert_set = set(verts)
    faces = [f for f in bm.faces if all(v in vert_set for v in f.verts)]
    for f in faces:
        f.material_index = mat_idx
    return faces


def _add_torus_ring(
    bm: bmesh.types.BMesh,
    cx: float,
    cy: float,
    cz: float,
    major_r: float,
    minor_r: float,
    major_segs: int = 16,
    minor_segs: int = 6,
    axis: str = "Y",
    mat_idx: int = 0,
) -> None:
    """Create a low-poly torus ring (e.g. handwheel rim) aligned to axis."""
    if axis == "Y":
        rot = Matrix.Rotation(math.pi * 0.5, 4, "X")
    elif axis == "X":
        rot = Matrix.Rotation(math.pi * 0.5, 4, "Y")
    else:
        rot = Matrix.Identity(4)
    xform = Matrix.Translation((cx, cy, cz)) @ rot

    rings: list[list[bmesh.types.BMVert]] = []
    for i in range(major_segs):
        theta = 2.0 * math.pi * i / major_segs
        ct, st = math.cos(theta), math.sin(theta)
        ring_verts: list[bmesh.types.BMVert] = []
        for j in range(minor_segs):
            phi = 2.0 * math.pi * j / minor_segs
            r = major_r + minor_r * math.cos(phi)
            local = Vector((r * ct, r * st, minor_r * math.sin(phi)))
            ring_verts.append(bm.verts.new(xform @ local))
        rings.append(ring_verts)

    for i in range(major_segs):
        i_next = (i + 1) % major_segs
        for j in range(minor_segs):
            j_next = (j + 1) % minor_segs
            v0 = rings[i][j]
            v1 = rings[i_next][j]
            v2 = rings[i_next][j_next]
            v3 = rings[i][j_next]
            f = bm.faces.new((v0, v1, v2, v3))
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


def _add_rivet_row_y(
    bm: bmesh.types.BMesh,
    xs: list[float],
    y_pos: float,
    zs: list[float],
    radius: float = 0.012,
    depth: float = 0.012,
    mat_idx: int = 1,
    segments: int = 4,
) -> None:
    """Place low-poly rivet heads at grid (xs x zs) on a Y-facing surface."""
    for x in xs:
        for z in zs:
            _add_cyl(bm, x, y_pos, z, radius, depth, segments=segments, axis="Y", mat_idx=mat_idx)


def build_service_door_frame() -> None:
    """Build and export service_door_frame (1.1x2.1m clear opening, riveted steel frame)."""
    reset_scene()
    mats = [get_mat("painted_metal"), get_mat("rusted_steel")]

    bm_main = bmesh.new()
    w = SERVICE_DOOR_W  # 1.1
    h = SERVICE_DOOR_H  # 2.1
    jamb_w = 0.08
    jamb_d = 0.24
    half_w = w * 0.5  # 0.55

    # Left and right jambs (X: +/-0.55..0.63, Z: 0..2.18)
    _add_box(bm_main, -half_w - jamb_w * 0.5, 0.0, (h + jamb_w) * 0.5, jamb_w, jamb_d, h + jamb_w, 0)
    _add_box(bm_main, half_w + jamb_w * 0.5, 0.0, (h + jamb_w) * 0.5, jamb_w, jamb_d, h + jamb_w, 0)
    # Header lintel (X: -0.55..0.55, Z: 2.10..2.18)
    _add_box(bm_main, 0.0, 0.0, h + jamb_w * 0.5, w, jamb_d, jamb_w, 0)
    # Door stop rabbet along inner perimeter
    stop_t = 0.025
    stop_d = 0.04
    _add_box(bm_main, -half_w + stop_t * 0.5, 0.04, h * 0.5, stop_t, stop_d, h, 1)
    _add_box(bm_main, half_w - stop_t * 0.5, 0.04, h * 0.5, stop_t, stop_d, h, 1)
    _add_box(bm_main, 0.0, 0.04, h - stop_t * 0.5, w - stop_t * 2.0, stop_d, stop_t, 1)
    # Low steel threshold strip
    _add_box(bm_main, 0.0, 0.0, 0.008, w, jamb_d * 0.9, 0.016, 1)

    bm_det = bmesh.new()
    # Corner gusset plates and rivets on front (-Y) and back (+Y)
    rivet_z = [0.30, 0.90, 1.50, 2.14]
    for side_y in (-jamb_d * 0.5 - 0.004, jamb_d * 0.5 + 0.004):
        _add_rivet_row_y(bm_det, [-half_w - jamb_w * 0.5, half_w + jamb_w * 0.5], side_y, rivet_z, 0.011, 0.01, 1)
        _add_rivet_row_y(bm_det, [-0.28, 0.0, 0.28], side_y, [2.14], 0.011, 0.01, 1)

    obj_main = _finalize_bm_obj("service_door_frame_body", bm_main, mats, bevel_offset=0.004)
    obj_det = _finalize_bm_obj("service_door_frame_rivets", bm_det, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_main, obj_det],
        category="doors",
        slug="service_door_frame",
        tri_budget=800,
        collision_hint="BoxShape3D",
        layer="Layer 1 Environment",
    )


def build_service_door_leaf() -> None:
    """Build and export service_door_leaf (1.08x0.08x2.08m, pivot on hinge edge X=0 Z=0)."""
    reset_scene()
    mats = [get_mat("painted_metal"), get_mat("rusted_steel")]

    w = 1.08
    d = 0.08
    h = 2.08
    cx = w * 0.5  # 0.54 (hinge edge at X=0)
    cz = h * 0.5  # 1.04 (bottom at Z=0)

    bm_main = bmesh.new()
    # Core steel slab
    _add_box(bm_main, cx, 0.0, cz, w, d * 0.75, h, 0)
    # Perimeter frame rails (front/back raised stiles and rails)
    stile_w = 0.10
    _add_box(bm_main, stile_w * 0.5, 0.0, cz, stile_w, d, h, 0)
    _add_box(bm_main, w - stile_w * 0.5, 0.0, cz, stile_w, d, h, 0)
    _add_box(bm_main, cx, 0.0, 0.12, w - stile_w * 2.0, d, 0.24, 1)  # kickplate
    _add_box(bm_main, cx, 0.0, 1.02, w - stile_w * 2.0, d, 0.10, 0)  # mid rail
    _add_box(bm_main, cx, 0.0, h - 0.06, w - stile_w * 2.0, d, 0.12, 0)  # top rail

    bm_det = bmesh.new()
    # 3 heavy barrel hinges along X=0
    for hz in (0.28, 1.04, 1.80):
        _add_cyl(bm_det, 0.0, -d * 0.5, hz, 0.018, 0.11, segments=8, axis="Z", mat_idx=1)
        _add_box(bm_det, 0.055, -d * 0.5 - 0.005, hz, 0.10, 0.012, 0.06, 1)

    # Lever handle on both sides at latch edge (X=0.96, Z=1.02)
    hx = 0.96
    hz = 1.02
    for sign in (-1.0, 1.0):
        _add_box(bm_det, hx, sign * (d * 0.5 + 0.005), hz, 0.05, 0.01, 0.16, 1)  # escutcheon
        _add_cyl(bm_det, hx, sign * (d * 0.5 + 0.03), hz, 0.012, 0.05, segments=6, axis="Y", mat_idx=1)
        _add_box(bm_det, hx - 0.055, sign * (d * 0.5 + 0.055), hz, 0.12, 0.018, 0.022, 1)  # lever

    # Rivets on kickplate
    _add_rivet_row_y(bm_det, [0.22, 0.54, 0.86], -d * 0.5 - 0.004, [0.06, 0.19], 0.01, 0.008, 1)
    _add_rivet_row_y(bm_det, [0.22, 0.54, 0.86], d * 0.5 + 0.004, [0.06, 0.19], 0.01, 0.008, 1)

    obj_main = _finalize_bm_obj("service_door_leaf_body", bm_main, mats, bevel_offset=0.003)
    obj_det = _finalize_bm_obj("service_door_leaf_hardware", bm_det, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_main, obj_det],
        category="doors",
        slug="service_door_leaf",
        tri_budget=1200,
        collision_hint="BoxShape3D",
        layer="Layer 3 Interactive",
    )


def build_hermetic_door_frame() -> None:
    """Build and export hermetic_door_frame (1.74x0.46x2.58m outer, 1.4x2.3m clear)."""
    reset_scene()
    mats = [get_mat("concrete_rough"), get_mat("painted_metal"), get_mat("rusted_steel"), get_mat("red_enamel")]

    clear_w = HERMETIC_DOOR_W  # 1.4
    clear_h = HERMETIC_DOOR_H  # 2.3
    outer_w = 1.74
    outer_d = 0.46
    outer_h = 2.58
    jamb_w = (outer_w - clear_w) * 0.5  # 0.17
    header_h = outer_h - clear_h  # 0.28
    half_cw = clear_w * 0.5  # 0.70

    bm_main = bmesh.new()
    # Outer concrete bulkhead surround (rear/outer collar)
    _add_box(bm_main, -half_cw - jamb_w * 0.5, 0.0, outer_h * 0.5, jamb_w, outer_d, outer_h, 0)
    _add_box(bm_main, half_cw + jamb_w * 0.5, 0.0, outer_h * 0.5, jamb_w, outer_d, outer_h, 0)
    _add_box(bm_main, 0.0, 0.0, clear_h + header_h * 0.5, clear_w, outer_d, header_h, 0)

    # Inner heavy steel bulkhead liner & flange (proud on front/back)
    liner_t = 0.04
    _add_box(bm_main, -half_cw - liner_t * 0.5 + 0.02, 0.0, clear_h * 0.5, liner_t, outer_d + 0.02, clear_h, 1)
    _add_box(bm_main, half_cw + liner_t * 0.5 - 0.02, 0.0, clear_h * 0.5, liner_t, outer_d + 0.02, clear_h, 1)
    _add_box(bm_main, 0.0, 0.0, clear_h + liner_t * 0.5 - 0.02, clear_w, outer_d + 0.02, liner_t, 1)

    # Heavy steel threshold plate
    _add_box(bm_main, 0.0, 0.0, 0.012, clear_w, outer_d * 0.85, 0.024, 2)

    bm_det = bmesh.new()
    # Gothic-industrial corner gusset brackets
    for sx in (-1.0, 1.0):
        _add_box(bm_det, sx * (half_cw - 0.03), -outer_d * 0.5 + 0.04, clear_h - 0.06, 0.10, 0.08, 0.14, 2)
        _add_box(bm_det, sx * (half_cw - 0.03), outer_d * 0.5 - 0.04, clear_h - 0.06, 0.10, 0.08, 0.14, 2)

    # 4 locking dog strike wedges on jambs (2 per side)
    for sx in (-1.0, 1.0):
        for sz in (0.65, 1.65):
            _add_box(bm_det, sx * (half_cw - 0.015), -0.10, sz, 0.03, 0.08, 0.10, 3)

    # Anchor bolts on front and back flanges
    bolt_zs = [0.35, 0.95, 1.55, 2.15, 2.46]
    for side_y in (-outer_d * 0.5 - 0.005, outer_d * 0.5 + 0.005):
        _add_rivet_row_y(bm_det, [-0.785, 0.785], side_y, bolt_zs, 0.016, 0.014, 2)
        _add_rivet_row_y(bm_det, [-0.40, 0.0, 0.40], side_y, [2.46], 0.016, 0.014, 2)

    obj_main = _finalize_bm_obj("hermetic_door_frame_body", bm_main, mats, bevel_offset=0.005)
    obj_det = _finalize_bm_obj("hermetic_door_frame_hardware", bm_det, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_main, obj_det],
        category="doors",
        slug="hermetic_door_frame",
        tri_budget=1200,
        collision_hint="BoxShape3D",
        layer="Layer 1 Environment",
    )


def build_hermetic_door_leaf() -> None:
    """Build and export hermetic_door_leaf (1.42x0.28x2.32m, blast door + red handwheel + dogs)."""
    reset_scene()
    mats = [get_mat("painted_metal"), get_mat("rusted_steel"), get_mat("red_enamel")]

    w = 1.42
    d = 0.28
    h = 2.32
    cx = w * 0.5  # 0.71 (hinge edge X=0)
    cz = h * 0.5  # 1.16 (bottom Z=0)

    bm_main = bmesh.new()
    # Main armored core slab
    _add_box(bm_main, cx, 0.0, cz, w, d * 0.72, h, 0)
    # Heavy perimeter armor flange
    rim = 0.12
    _add_box(bm_main, rim * 0.5, 0.0, cz, rim, d, h, 1)
    _add_box(bm_main, w - rim * 0.5, 0.0, cz, rim, d, h, 1)
    _add_box(bm_main, cx, 0.0, rim * 0.5, w - rim * 2.0, d, rim, 1)
    _add_box(bm_main, cx, 0.0, h - rim * 0.5, w - rim * 2.0, d, rim, 1)
    # Cross stiffening ribs (Gothic-industrial bulkhead pattern)
    _add_box(bm_main, cx, 0.0, cz, w - rim * 2.0, d * 0.90, 0.10, 0)
    _add_box(bm_main, cx, 0.0, cz, 0.10, d * 0.90, h - rim * 2.0, 0)
    # Central gearbox boss
    _add_box(bm_main, cx, 0.0, cz, 0.28, d * 1.02, 0.28, 1)

    bm_det = bmesh.new()
    # Central red handwheels on both faces (-Y and +Y)
    wheel_r = 0.24
    for sign in (-1.0, 1.0):
        wy = sign * (d * 0.5 + 0.055)
        # Hub & spindle
        _add_cyl(bm_det, cx, sign * (d * 0.5 + 0.025), cz, 0.05, 0.06, segments=10, axis="Y", mat_idx=1)
        _add_cyl(bm_det, cx, wy, cz, 0.055, 0.035, segments=10, axis="Y", mat_idx=2)
        # Torus wheel rim
        _add_torus_ring(bm_det, cx, wy, cz, wheel_r, 0.020, major_segs=16, minor_segs=6, axis="Y", mat_idx=2)
        # 6 radial spokes
        for i in range(6):
            ang = math.pi * i / 3.0
            sx_dir = math.cos(ang)
            sz_dir = math.sin(ang)
            spoke_len = wheel_r - 0.04
            mid_x = cx + sx_dir * (0.04 + spoke_len * 0.5)
            mid_z = cz + sz_dir * (0.04 + spoke_len * 0.5)
            rot = Matrix.Translation((mid_x, wy, mid_z)) @ Matrix.Rotation(-ang, 4, "Y")
            mat_m = rot @ Matrix.Diagonal((spoke_len, 0.018, 0.018, 1.0))
            ret = bmesh.ops.create_cube(bm_det, size=1.0, matrix=mat_m)
            vset = set(ret["verts"])
            for f in bm_det.faces:
                if all(v in vset for v in f.verts):
                    f.material_index = 2

    # 4 radial locking dog linkage rods + red dog wedges (top, bottom, left, right)
    # Top & bottom rods
    _add_cyl(bm_det, cx, -d * 0.5 + 0.02, cz + 0.55, 0.018, 0.85, segments=8, axis="Z", mat_idx=1)
    _add_cyl(bm_det, cx, -d * 0.5 + 0.02, cz - 0.55, 0.018, 0.85, segments=8, axis="Z", mat_idx=1)
    _add_box(bm_det, cx, -d * 0.5 + 0.02, h - 0.04, 0.09, 0.05, 0.08, 2)
    _add_box(bm_det, cx, -d * 0.5 + 0.02, 0.04, 0.09, 0.05, 0.08, 2)
    # Left & right rods
    _add_cyl(bm_det, cx - 0.36, -d * 0.5 + 0.02, cz, 0.018, 0.52, segments=8, axis="X", mat_idx=1)
    _add_cyl(bm_det, cx + 0.36, -d * 0.5 + 0.02, cz, 0.018, 0.52, segments=8, axis="X", mat_idx=1)
    _add_box(bm_det, 0.04, -d * 0.5 + 0.02, cz, 0.08, 0.05, 0.09, 2)
    _add_box(bm_det, w - 0.04, -d * 0.5 + 0.02, cz, 0.08, 0.05, 0.09, 2)

    # 3 heavy armored hinges along X=0
    for hz in (0.34, 1.16, 1.98):
        _add_cyl(bm_det, 0.0, -d * 0.5, hz, 0.045, 0.22, segments=10, axis="Z", mat_idx=1)
        _add_box(bm_det, 0.14, -d * 0.5 - 0.01, hz, 0.26, 0.03, 0.12, 1)

    # Perimeter rivets
    _add_rivet_row_y(bm_det, [0.22, 0.52, 0.90, 1.20], -d * 0.5 - 0.004, [0.06, h - 0.06], 0.014, 0.012, 1)
    _add_rivet_row_y(bm_det, [0.22, 0.52, 0.90, 1.20], d * 0.5 + 0.004, [0.06, h - 0.06], 0.014, 0.012, 1)

    obj_main = _finalize_bm_obj("hermetic_door_leaf_body", bm_main, mats, bevel_offset=0.005)
    obj_det = _finalize_bm_obj("hermetic_door_leaf_hardware", bm_det, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_main, obj_det],
        category="doors",
        slug="hermetic_door_leaf",
        tri_budget=3500,
        collision_hint="BoxShape3D",
        layer="Layer 3 Interactive",
    )


def build_hermetic_gate_frame() -> None:
    """Build and export hermetic_gate_frame (4.9x0.84x3.7m tunnel bulkhead frame)."""
    reset_scene()
    mats = [
        get_mat("concrete_rough"),
        get_mat("painted_metal"),
        get_mat("rusted_steel"),
        get_mat("hazard_concrete"),
        get_mat("red_enamel"),
    ]

    outer_w = 4.90
    outer_d = 0.84
    outer_h = 3.70
    clear_w = 4.30  # heavy 0.30m side piers within 4.90m outer width
    clear_h = 3.40  # 0.30m overhead bulkhead beam within 3.70m outer height
    pier_w = (outer_w - clear_w) * 0.5  # 0.30
    beam_h = outer_h - clear_h  # 0.30
    half_cw = clear_w * 0.5  # 2.15

    bm_main = bmesh.new()
    # Concrete side piers
    _add_box(bm_main, -half_cw - pier_w * 0.5, 0.0, outer_h * 0.5, pier_w, outer_d, outer_h, 0)
    _add_box(bm_main, half_cw + pier_w * 0.5, 0.0, outer_h * 0.5, pier_w, outer_d, outer_h, 0)
    # Overhead bulkhead lintel beam
    _add_box(bm_main, 0.0, 0.0, clear_h + beam_h * 0.5, clear_w, outer_d, beam_h, 0)

    # Inner steel guide channel liner
    _add_box(bm_main, -half_cw + 0.03, 0.0, clear_h * 0.5, 0.06, 0.44, clear_h, 1)
    _add_box(bm_main, half_cw - 0.03, 0.0, clear_h * 0.5, 0.06, 0.44, clear_h, 1)
    _add_box(bm_main, 0.0, 0.0, clear_h - 0.03, clear_w - 0.12, 0.44, 0.06, 1)

    # Hazard concrete floor curbs flanking the 0.38m floor track recess
    curb_w = clear_w - 0.12
    _add_box(bm_main, 0.0, -0.30, 0.03, curb_w, 0.22, 0.06, 3)
    _add_box(bm_main, 0.0, 0.30, 0.03, curb_w, 0.22, 0.06, 3)

    # Floor track recess bed + dual steel guide rails
    _add_box(bm_main, 0.0, 0.0, 0.005, curb_w, 0.38, 0.01, 2)
    _add_box(bm_main, 0.0, -0.12, 0.02, curb_w, 0.04, 0.03, 2)
    _add_box(bm_main, 0.0, 0.12, 0.02, curb_w, 0.04, 0.03, 2)

    bm_det = bmesh.new()
    # Gothic-industrial haunch brackets at top corners
    for sx in (-1.0, 1.0):
        for sy in (-0.32, 0.32):
            _add_box(bm_det, sx * (half_cw - 0.12), sy, clear_h - 0.14, 0.22, 0.14, 0.26, 2)

    # Motorized drive housing box on header
    _add_box(bm_det, -1.35, -0.34, clear_h + 0.12, 0.65, 0.18, 0.24, 1)
    _add_cyl(bm_det, -1.68, -0.34, clear_h + 0.12, 0.08, 0.18, segments=10, axis="X", mat_idx=2)
    # Red warning beacon housing
    _add_cyl(bm_det, 0.0, -outer_d * 0.5 - 0.02, outer_h - 0.14, 0.055, 0.08, segments=8, axis="Y", mat_idx=4)

    # Steel anchor plates & bolts along piers
    for sx in (-1.0, 1.0):
        for sz in (0.6, 1.6, 2.6):
            _add_box(bm_det, sx * (half_cw + pier_w * 0.5), -outer_d * 0.5 - 0.005, sz, 0.18, 0.012, 0.18, 2)
            _add_box(bm_det, sx * (half_cw + pier_w * 0.5), outer_d * 0.5 + 0.005, sz, 0.18, 0.012, 0.18, 2)

    obj_main = _finalize_bm_obj("hermetic_gate_frame_body", bm_main, mats, bevel_offset=0.006)
    obj_det = _finalize_bm_obj("hermetic_gate_frame_hardware", bm_det, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_main, obj_det],
        category="doors",
        slug="hermetic_gate_frame",
        tri_budget=2500,
        collision_hint="BoxShape3D",
        layer="Layer 1 Environment",
    )


def build_hermetic_gate_leaf() -> None:
    """Build and export hermetic_gate_leaf (4.8x0.36x3.6m ribbed blast gate leaf)."""
    reset_scene()
    mats = [
        get_mat("painted_metal"),
        get_mat("rusted_steel"),
        get_mat("hazard_concrete"),
        get_mat("red_enamel"),
    ]

    w = HERMETIC_GATE_W  # 4.8
    d = 0.36
    h = HERMETIC_GATE_H  # 3.6
    cx = w * 0.5  # 2.4 (lead edge X=0)
    cz = h * 0.5  # 1.8 (bottom Z=0)

    bm_main = bmesh.new()
    # Core armored blast plate
    _add_box(bm_main, cx, 0.0, cz, w, d * 0.68, h, 0)

    # Heavy perimeter I-beam flange
    flange = 0.16
    _add_box(bm_main, flange * 0.5, 0.0, cz, flange, d, h, 1)
    _add_box(bm_main, w - flange * 0.5, 0.0, cz, flange, d, h, 1)
    _add_box(bm_main, cx, 0.0, h - flange * 0.5, w - flange * 2.0, d, flange, 1)

    # Hazard bottom strip (Z: 0.0..0.28)
    _add_box(bm_main, cx, 0.0, 0.14, w - flange * 2.0, d, 0.28, 2)

    # Horizontal counterweight girder at mid-height
    _add_box(bm_main, cx, 0.0, 1.85, w - flange * 2.0, d * 0.94, 0.18, 1)

    # 5 vertical counterweight ribs
    for rx in (0.85, 1.62, 2.40, 3.18, 3.95):
        _add_box(bm_main, rx, 0.0, (0.28 + h - flange) * 0.5, 0.12, d * 0.96, h - flange - 0.28, 0)

    bm_det = bmesh.new()
    # Top drive rack teeth bar
    for i in range(18):
        tx = 0.35 + i * 0.24
        _add_box(bm_det, tx, 0.0, h + 0.02, 0.10, 0.10, 0.04, 1)

    # Side guide rollers (top and bottom on X=0 and X=w edges)
    for rx in (-0.02, w + 0.02):
        for rz in (0.45, 3.15):
            _add_cyl(bm_det, rx, 0.0, rz, 0.055, 0.12, segments=10, axis="Y", mat_idx=1)

    # Central manual override red handwheel (front -Y and back +Y)
    for sign in (-1.0, 1.0):
        wy = sign * (d * 0.5 + 0.05)
        _add_cyl(bm_det, cx, sign * (d * 0.5 + 0.02), 1.45, 0.05, 0.06, segments=8, axis="Y", mat_idx=1)
        _add_torus_ring(bm_det, cx, wy, 1.45, 0.20, 0.018, major_segs=14, minor_segs=6, axis="Y", mat_idx=3)
        _add_box(bm_det, cx, wy, 1.45, 0.36, 0.018, 0.022, 3)
        _add_box(bm_det, cx, wy, 1.45, 0.022, 0.018, 0.36, 3)

    # Diagonal truss gussets in top bays
    for bx in (1.23, 3.57):
        _add_box(bm_det, bx, -d * 0.38, 2.65, 0.55, 0.04, 0.08, 1)
        _add_box(bm_det, bx, d * 0.38, 2.65, 0.55, 0.04, 0.08, 1)

    obj_main = _finalize_bm_obj("hermetic_gate_leaf_body", bm_main, mats, bevel_offset=0.005)
    obj_det = _finalize_bm_obj("hermetic_gate_leaf_hardware", bm_det, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_main, obj_det],
        category="doors",
        slug="hermetic_gate_leaf",
        tri_budget=5000,
        collision_hint="BoxShape3D",
        layer="Layer 3 Interactive",
    )


def build_hazard_plaque() -> None:
    """Build and export hazard_plaque (0.38x0.015x0.24m beveled enamel plate + 4 corner rivets)."""
    reset_scene()
    mats = [get_mat("red_enamel"), get_mat("rusted_steel")]

    bm_main = bmesh.new()
    _add_box(bm_main, 0.0, 0.0, 0.0, 0.38, 0.015, 0.24, 0)

    bm_det = bmesh.new()
    for sx in (-0.165, 0.165):
        for sz in (-0.095, 0.095):
            _add_cyl(bm_det, sx, -0.008, sz, 0.007, 0.006, segments=6, axis="Y", mat_idx=1)

    obj_main = _finalize_bm_obj("hazard_plaque_plate", bm_main, mats, bevel_offset=0.0025)
    obj_det = _finalize_bm_obj("hazard_plaque_rivets", bm_det, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_main, obj_det],
        category="doors",
        slug="hazard_plaque",
        tri_budget=150,
        collision_hint="BoxShape3D",
        layer="Layer 1 Environment",
    )


def main() -> None:
    """Build and export all 7 Subway Kit door, frame, blast gate, and plaque assets."""
    build_service_door_frame()
    build_service_door_leaf()
    build_hermetic_door_frame()
    build_hermetic_door_leaf()
    build_hermetic_gate_frame()
    build_hermetic_gate_leaf()
    build_hazard_plaque()
    print("[SubwayKit] All 7 door assets built and exported successfully.")


if __name__ == "__main__":
    main()
