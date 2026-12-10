"""Procedural Blender 5.3 builder for Subway Tunnels kit industrial furniture."""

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
    """Create a rotated box in bm centered at (cx, cy, cz)."""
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
    vert_set = set(ret["verts"])
    faces = [f for f in bm.faces if all(v in vert_set for v in f.verts)]
    for f in faces:
        f.material_index = mat_idx
    return faces


def _add_tube_span(
    bm: bmesh.types.BMesh,
    p0: Vector,
    p1: Vector,
    radius: float,
    segments: int = 6,
    mat_idx: int = 0,
) -> list[bmesh.types.BMFace]:
    """Create a capped cylinder spanning from p0 to p1."""
    delta = p1 - p0
    length = delta.length
    if length < 1e-6:
        return []
    mid = (p0 + p1) * 0.5
    quat = Vector((0.0, 0.0, 1.0)).rotation_difference(delta.normalized())
    xform = Matrix.Translation(mid) @ quat.to_matrix().to_4x4()
    ret = bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segments,
        radius1=radius,
        radius2=radius,
        depth=length,
        matrix=xform,
    )
    vert_set = set(ret["verts"])
    faces = [f for f in bm.faces if all(v in vert_set for v in f.verts)]
    for f in faces:
        f.material_index = mat_idx
    return faces


def _finalize_bm_obj(
    name: str,
    bm: bmesh.types.BMesh,
    mats: list[bpy.types.Material],
    bevel_offset: float = 0.003,
) -> bpy.types.Object:
    """Convert BMesh into a Blender Object with materials, shading, and optional bevel."""
    if bevel_offset > 0.0:
        bevel_sharp_edges(bm, offset=bevel_offset, angle_deg=35.0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    for m in mats:
        mesh.materials.append(m)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    set_smooth_by_angle(obj, 38.0)
    return obj


def build_metal_locker_double() -> None:
    """Build and export metal_locker_double (0.84x0.44x1.90m twin-door Soviet steel locker)."""
    reset_scene()
    mats = [
        get_mat("painted_metal"),
        get_mat("rusted_steel"),
        get_mat("galvanized_steel"),
        get_mat("charcoal_plastic"),
    ]

    w, d, h = 0.84, 0.44, 1.90
    plinth_h = 0.06
    wall_t = 0.02
    door_t = 0.022
    body_h = h - plinth_h
    body_cz = plinth_h + body_h * 0.5

    bm_body = bmesh.new()
    # Rusted steel base plinth slightly inset from outer shell
    _add_box(bm_body, 0.0, 0.006, plinth_h * 0.5, w - 0.012, d - 0.012, plinth_h, 1)

    # Outer cabinet shell: back, left, right, top, bottom, center divider
    _add_box(bm_body, 0.0, d * 0.5 - wall_t * 0.5, body_cz, w, wall_t, body_h, 0)
    _add_box(bm_body, -w * 0.5 + wall_t * 0.5, 0.0, body_cz, wall_t, d, body_h, 0)
    _add_box(bm_body, w * 0.5 - wall_t * 0.5, 0.0, body_cz, wall_t, d, body_h, 0)
    _add_box(bm_body, 0.0, 0.0, h - wall_t * 0.5, w - 2.0 * wall_t, d, wall_t, 0)
    _add_box(bm_body, 0.0, 0.0, plinth_h + wall_t * 0.5, w - 2.0 * wall_t, d, wall_t, 0)
    _add_box(bm_body, 0.0, 0.01, body_cz, 0.016, d - 0.02, body_h - 2.0 * wall_t, 0)

    # Twin recessed doors on -Y face
    door_w = (w - 2.0 * wall_t - 0.012) * 0.5
    door_h = body_h - 2.0 * wall_t - 0.01
    door_y = -d * 0.5 + door_t * 0.5 + 0.004
    for side in (-1.0, 1.0):
        dx = side * (door_w * 0.5 + 0.003)
        _add_box(bm_body, dx, door_y, body_cz, door_w, door_t, door_h, 0)

    bm_det = bmesh.new()
    front_y = door_y - door_t * 0.5
    # Louvered vent slats (upper and lower banks on each door), handles, and number plates
    for side in (-1.0, 1.0):
        dx = side * (door_w * 0.5 + 0.003)
        for bank_z in (h - 0.24, plinth_h + 0.20):
            for i in range(4):
                sz = bank_z - i * 0.024
                _add_rot_box(
                    bm_det,
                    dx,
                    front_y - 0.004,
                    sz,
                    door_w * 0.62,
                    0.012,
                    0.006,
                    rx=0.45,
                    mat_idx=1,
                )

        # Door handle / latch plate near center gap
        hx = side * 0.038
        _add_box(bm_det, hx, front_y - 0.003, 1.02, 0.026, 0.006, 0.11, 2)
        _add_box(bm_det, hx, front_y - 0.014, 1.02, 0.012, 0.018, 0.06, 2)
        # Padlock hasp loop
        _add_box(bm_det, hx - side * 0.014, front_y - 0.008, 0.99, 0.008, 0.016, 0.018, 1)

        # Stamped number / card frame on upper door
        _add_box(bm_det, dx, front_y - 0.003, 1.48, 0.09, 0.005, 0.045, 2)
        _add_box(bm_det, dx, front_y - 0.005, 1.48, 0.074, 0.003, 0.030, 3)

        # 2 door hinges on outer edge
        hinge_x = side * (w * 0.5 - 0.014)
        for hz in (0.36, 1.56):
            _add_cyl(bm_det, hinge_x, front_y - 0.002, hz, 0.007, 0.045, segments=6, axis="Z", mat_idx=1)

    obj_body = _finalize_bm_obj("metal_locker_double_body", bm_body, mats, bevel_offset=0.003)
    obj_det = _finalize_bm_obj("metal_locker_double_details", bm_det, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_body, obj_det],
        category="furniture",
        slug="metal_locker_double",
        tri_budget=1200,
        collision_hint="BoxShape3D",
        layer="Layer 1 Environment",
    )


def build_metal_shelving_rack() -> None:
    """Build and export metal_shelving_rack (1.40x0.46x1.85m 4-tier angle-iron storage rack)."""
    reset_scene()
    mats = [
        get_mat("painted_metal"),
        get_mat("rusted_steel"),
        get_mat("galvanized_steel"),
    ]

    w, d, h = 1.40, 0.46, 1.85
    leg_w = 0.036
    leg_t = 0.006
    hx = w * 0.5
    hy = d * 0.5

    bm_frame = bmesh.new()
    # 4 angle-iron corner posts (each made of 2 perpendicular flanges)
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            # Flange along X
            _add_box(
                bm_frame,
                sx * (hx - leg_w * 0.5),
                sy * (hy - leg_t * 0.5),
                h * 0.5,
                leg_w,
                leg_t,
                h,
                1,
            )
            # Flange along Y
            _add_box(
                bm_frame,
                sx * (hx - leg_t * 0.5),
                sy * (hy - leg_w * 0.5),
                h * 0.5,
                leg_t,
                leg_w,
                h,
                1,
            )
            # Footplate at Z=0
            _add_box(
                bm_frame,
                sx * (hx - 0.02),
                sy * (hy - 0.02),
                0.004,
                0.04,
                0.04,
                0.008,
                1,
            )

    # 4 shelf tiers
    shelf_zs = (0.10, 0.65, 1.20, 1.78)
    shelf_h = 0.032
    shelf_w = w - 0.012
    shelf_d = d - 0.012
    for sz in shelf_zs:
        # Painted steel perimeter apron lip
        _add_box(bm_frame, 0.0, -hy + 0.011, sz, shelf_w, 0.010, shelf_h, 0)
        _add_box(bm_frame, 0.0, hy - 0.011, sz, shelf_w, 0.010, shelf_h, 0)
        _add_box(bm_frame, -hx + 0.011, 0.0, sz, 0.010, shelf_d - 0.02, shelf_h, 0)
        _add_box(bm_frame, hx - 0.011, 0.0, sz, 0.010, shelf_d - 0.02, shelf_h, 0)
        # Galvanized steel shelf deck
        _add_box(bm_frame, 0.0, 0.0, sz + 0.008, shelf_w - 0.02, shelf_d - 0.02, 0.014, 2)

    bm_det = bmesh.new()
    # Rear X-brace straps on +Y face for industrial rigidity
    _add_tube_span(
        bm_det,
        Vector((-hx + 0.02, hy - 0.008, 0.14)),
        Vector((hx - 0.02, hy - 0.008, 1.74)),
        radius=0.007,
        segments=4,
        mat_idx=1,
    )
    _add_tube_span(
        bm_det,
        Vector((hx - 0.02, hy - 0.008, 0.14)),
        Vector((-hx + 0.02, hy - 0.008, 1.74)),
        radius=0.007,
        segments=4,
        mat_idx=1,
    )
    # Corner bolt heads on front posts at top & bottom shelf
    for sx in (-1.0, 1.0):
        for sz in (0.10, 1.78):
            _add_cyl(
                bm_det,
                sx * (hx - 0.018),
                -hy - 0.002,
                sz,
                0.006,
                0.006,
                segments=4,
                axis="Y",
                mat_idx=2,
            )

    obj_frame = _finalize_bm_obj("metal_shelving_rack_frame", bm_frame, mats, bevel_offset=0.0)
    obj_det = _finalize_bm_obj("metal_shelving_rack_braces", bm_det, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_frame, obj_det],
        category="furniture",
        slug="metal_shelving_rack",
        tri_budget=1000,
        collision_hint="BoxShape3D",
        layer="Layer 1 Environment",
    )


def build_industrial_workbench() -> None:
    """Build and export industrial_workbench (1.60x0.80x0.82m steel-frame workshop table)."""
    reset_scene()
    mats = [
        get_mat("painted_metal"),
        get_mat("table_wood"),
        get_mat("dark_wood"),
        get_mat("rusted_steel"),
        get_mat("galvanized_steel"),
    ]

    w, d, h = 1.60, 0.80, 0.80
    top_t = 0.056
    leg_s = 0.052
    leg_h = h - top_t
    leg_x = w * 0.5 - 0.06
    leg_y = d * 0.5 - 0.06

    bm_main = bmesh.new()
    # Thick timber tabletop (top at Z = 0.80m)
    _add_box(bm_main, 0.0, 0.0, h - top_t * 0.5, w - 0.008, d, top_t, 1)
    # Rear backstop lip on +Y edge (top at Z = 0.82m)
    _add_box(bm_main, 0.0, d * 0.5 - 0.012, h + 0.01, w - 0.008, 0.024, 0.02, 3)

    # 4 heavy square-tube steel legs + footpads
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            _add_box(bm_main, sx * leg_x, sy * leg_y, leg_h * 0.5, leg_s, leg_s, leg_h, 0)
            _add_box(bm_main, sx * leg_x, sy * leg_y, 0.005, 0.08, 0.08, 0.01, 3)

    # Upper apron rails under tabletop
    apron_z = h - top_t - 0.032
    _add_box(bm_main, 0.0, -leg_y, apron_z, w - 0.14, 0.034, 0.064, 0)
    _add_box(bm_main, 0.0, leg_y, apron_z, w - 0.14, 0.034, 0.064, 0)
    _add_box(bm_main, -leg_x, 0.0, apron_z, 0.034, d - 0.14, 0.064, 0)
    _add_box(bm_main, leg_x, 0.0, apron_z, 0.034, d - 0.14, 0.064, 0)

    # Lower shelf frame + dark wood deck at Z = 0.18m
    shelf_z = 0.18
    _add_box(bm_main, 0.0, -leg_y, shelf_z, w - 0.14, 0.032, 0.036, 0)
    _add_box(bm_main, 0.0, leg_y, shelf_z, w - 0.14, 0.032, 0.036, 0)
    _add_box(bm_main, -leg_x, 0.0, shelf_z, 0.032, d - 0.14, 0.036, 0)
    _add_box(bm_main, leg_x, 0.0, shelf_z, 0.032, d - 0.14, 0.036, 0)
    _add_box(bm_main, 0.0, 0.0, shelf_z + 0.016, w - 0.16, d - 0.16, 0.022, 2)

    bm_det = bmesh.new()
    # Under-bench tool drawer on right-front side
    drw_x = 0.36
    drw_z = h - top_t - 0.08
    _add_box(bm_det, drw_x, -leg_y + 0.22, drw_z, 0.54, 0.44, 0.12, 0)
    _add_box(bm_det, drw_x, -leg_y - 0.008, drw_z, 0.52, 0.016, 0.11, 3)
    # Drawer bar pull
    _add_box(bm_det, drw_x, -leg_y - 0.026, drw_z, 0.16, 0.016, 0.012, 4)

    # Steel corner C-channel edge guards on tabletop ends
    for sx in (-1.0, 1.0):
        _add_box(bm_det, sx * (w * 0.5 - 0.004), 0.0, h - top_t * 0.5, 0.008, d, top_t + 0.004, 3)

    obj_main = _finalize_bm_obj("industrial_workbench_main", bm_main, mats, bevel_offset=0.003)
    obj_det = _finalize_bm_obj("industrial_workbench_details", bm_det, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_main, obj_det],
        category="furniture",
        slug="industrial_workbench",
        tri_budget=900,
        collision_hint="BoxShape3D",
        layer="Layer 1 Environment",
    )


def build_bunker_cot_bed() -> None:
    """Build and export bunker_cot_bed (2.10x0.90x0.85m tubular steel bunker cot)."""
    reset_scene()
    mats = [
        get_mat("painted_metal"),
        get_mat("rusted_steel"),
        get_mat("table_wood"),
        get_mat("charcoal_plastic"),
    ]

    length, width, head_h = 2.10, 0.90, 0.85
    foot_h = 0.68
    deck_z = 0.38
    tube_r = 0.018
    hx = length * 0.5 - tube_r
    hy = width * 0.5 - tube_r

    bm_frame = bmesh.new()
    # 4 vertical corner posts (headboard taller than footboard)
    for sy in (-1.0, 1.0):
        _add_cyl(bm_frame, -hx, sy * hy, head_h * 0.5, tube_r, head_h, segments=8, axis="Z", mat_idx=0)
        _add_cyl(bm_frame, hx, sy * hy, foot_h * 0.5, tube_r, foot_h, segments=8, axis="Z", mat_idx=0)
        # Rubber foot caps at Z=0
        _add_cyl(bm_frame, -hx, sy * hy, 0.015, tube_r * 1.15, 0.03, segments=8, axis="Z", mat_idx=3)
        _add_cyl(bm_frame, hx, sy * hy, 0.015, tube_r * 1.15, 0.03, segments=8, axis="Z", mat_idx=3)

    # Headboard and footboard top rails + mid rails + vertical infill bars
    _add_cyl(bm_frame, -hx, 0.0, head_h - tube_r, tube_r, width - 2.0 * tube_r, segments=8, axis="Y", mat_idx=0)
    _add_cyl(bm_frame, -hx, 0.0, deck_z, tube_r * 0.9, width - 2.0 * tube_r, segments=8, axis="Y", mat_idx=0)
    _add_cyl(bm_frame, hx, 0.0, foot_h - tube_r, tube_r, width - 2.0 * tube_r, segments=8, axis="Y", mat_idx=0)
    _add_cyl(bm_frame, hx, 0.0, deck_z, tube_r * 0.9, width - 2.0 * tube_r, segments=8, axis="Y", mat_idx=0)

    for by in (-0.22, 0.0, 0.22):
        _add_cyl(
            bm_frame,
            -hx,
            by,
            (head_h + deck_z) * 0.5,
            0.010,
            head_h - deck_z - tube_r,
            segments=6,
            axis="Z",
            mat_idx=1,
        )
        _add_cyl(
            bm_frame,
            hx,
            by,
            (foot_h + deck_z) * 0.5,
            0.010,
            foot_h - deck_z - tube_r,
            segments=6,
            axis="Z",
            mat_idx=1,
        )

    # Longitudinal side angle-iron frame rails at deck height
    for sy in (-1.0, 1.0):
        _add_box(bm_frame, 0.0, sy * hy, deck_z, length - 2.0 * tube_r, 0.036, 0.042, 0)

    bm_slats = bmesh.new()
    # 2 longitudinal under-slat support straps
    for sy in (-0.22, 0.22):
        _add_box(bm_slats, 0.0, sy, deck_z - 0.012, length - 0.06, 0.030, 0.010, 1)

    # 11 transverse wooden bed slats
    num_slats = 11
    span = length - 0.16
    for i in range(num_slats):
        sx = -span * 0.5 + i * (span / float(num_slats - 1))
        _add_box(bm_slats, sx, 0.0, deck_z + 0.008, 0.095, width - 0.06, 0.016, 2)

    obj_frame = _finalize_bm_obj("bunker_cot_bed_frame", bm_frame, mats, bevel_offset=0.0)
    obj_slats = _finalize_bm_obj("bunker_cot_bed_slats", bm_slats, mats, bevel_offset=0.002)

    finalize_and_export(
        [obj_frame, obj_slats],
        category="furniture",
        slug="bunker_cot_bed",
        tri_budget=1200,
        collision_hint="BoxShape3D",
        layer="Layer 1 Environment",
    )


def build_industrial_stool() -> None:
    """Build and export industrial_stool (0.42x0.42x0.62m 4-legged tubular steel workshop stool)."""
    reset_scene()
    mats = [
        get_mat("painted_metal"),
        get_mat("table_wood"),
        get_mat("rusted_steel"),
        get_mat("charcoal_plastic"),
    ]

    footprint, h = 0.42, 0.62
    seat_r = 0.165
    seat_t = 0.036
    seat_cz = h - seat_t * 0.5
    top_r = 0.115
    bot_r = (footprint * 0.5 - 0.032) / math.cos(math.pi * 0.25)
    ring_z = 0.20

    bm_main = bmesh.new()
    # Circular wooden seat (16 segments, top at Z=0.62m)
    _add_cyl(bm_main, 0.0, 0.0, seat_cz, seat_r, seat_t, segments=16, axis="Z", mat_idx=1)

    # Under-seat steel mounting plate
    _add_cyl(bm_main, 0.0, 0.0, seat_cz - seat_t * 0.5 - 0.006, 0.125, 0.012, segments=12, axis="Z", mat_idx=0)

    # 4 splayed tubular steel legs + rubber foot caps
    ring_pts: list[Vector] = []
    for i in range(4):
        ang = (math.pi * 0.25) + i * (math.pi * 0.5)
        ca, sa = math.cos(ang), math.sin(ang)
        p_top = Vector((ca * top_r, sa * top_r, seat_cz - seat_t * 0.5))
        p_bot = Vector((ca * bot_r, sa * bot_r, 0.012))
        _add_tube_span(bm_main, p_bot, p_top, radius=0.013, segments=8, mat_idx=0)
        # Rubber foot ferrule
        _add_cyl(bm_main, p_bot.x, p_bot.y, 0.012, 0.015, 0.024, segments=8, axis="Z", mat_idx=3)
        # Point on leg at ring_z
        t = (ring_z - p_bot.z) / (p_top.z - p_bot.z)
        ring_pts.append(p_bot.lerp(p_top, t))

    # Foot ring connecting the 4 legs (8-segment octagonal loop for smooth look within budget)
    oct_pts: list[Vector] = []
    ring_r = ring_pts[0].xy.length
    for i in range(8):
        ang = (math.pi * 0.25) + i * (math.pi * 0.25)
        oct_pts.append(Vector((math.cos(ang) * ring_r, math.sin(ang) * ring_r, ring_z)))
    for i in range(8):
        _add_tube_span(bm_main, oct_pts[i], oct_pts[(i + 1) % 8], radius=0.010, segments=6, mat_idx=2)

    obj_main = _finalize_bm_obj("industrial_stool_main", bm_main, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_main],
        category="furniture",
        slug="industrial_stool",
        tri_budget=700,
        collision_hint="BoxShape3D",
        layer="Layer 3 Interactive",
    )


def build_metal_filing_cabinet() -> None:
    """Build and export metal_filing_cabinet (0.50x0.62x1.32m 4-drawer Soviet steel filing cabinet)."""
    reset_scene()
    mats = [
        get_mat("painted_metal"),
        get_mat("rusted_steel"),
        get_mat("galvanized_steel"),
        get_mat("charcoal_plastic"),
    ]

    w, d, h = 0.50, 0.62, 1.32
    plinth_h = 0.04
    body_h = h - plinth_h
    body_cz = plinth_h + body_h * 0.5

    bm_body = bmesh.new()
    # Rusted base plinth
    _add_box(bm_body, 0.0, 0.005, plinth_h * 0.5, w - 0.01, d - 0.01, plinth_h, 1)
    # Main cabinet shell (slightly recessed front so drawer faces sit flush at y = -d/2)
    _add_box(bm_body, 0.0, 0.009, body_cz, w, d - 0.018, body_h, 0)

    # 4 drawer fronts on -Y face
    drawer_h = (body_h - 0.05) / 4.0
    drawer_w = w - 0.036
    drawer_y = -d * 0.5 + 0.009
    front_y = drawer_y - 0.009

    bm_det = bmesh.new()
    for i in range(4):
        dz = plinth_h + 0.025 + drawer_h * 0.5 + i * (drawer_h + 0.006)
        _add_box(bm_body, 0.0, drawer_y, dz, drawer_w, 0.018, drawer_h - 0.006, 0)

        # Label frame + dark card insert on upper center of each drawer
        _add_box(bm_det, 0.0, front_y - 0.003, dz + 0.065, 0.11, 0.006, 0.045, 2)
        _add_box(bm_det, 0.0, front_y - 0.005, dz + 0.065, 0.092, 0.003, 0.030, 3)

        # Industrial bar pull handle below label
        _add_box(bm_det, 0.0, front_y - 0.014, dz - 0.015, 0.15, 0.012, 0.014, 2)
        for sx in (-0.065, 0.065):
            _add_box(bm_det, sx, front_y - 0.006, dz - 0.015, 0.016, 0.012, 0.018, 1)

    # Top-right keyed cylinder lock boss
    _add_cyl(
        bm_det,
        w * 0.5 - 0.045,
        front_y - 0.003,
        h - 0.035,
        0.012,
        0.008,
        segments=8,
        axis="Y",
        mat_idx=2,
    )

    obj_body = _finalize_bm_obj("metal_filing_cabinet_body", bm_body, mats, bevel_offset=0.003)
    obj_det = _finalize_bm_obj("metal_filing_cabinet_details", bm_det, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_body, obj_det],
        category="furniture",
        slug="metal_filing_cabinet",
        tri_budget=1000,
        collision_hint="BoxShape3D",
        layer="Layer 1 Environment",
    )


def main() -> None:
    """Build and export all 6 Subway Kit industrial furniture assets."""
    build_metal_locker_double()
    build_metal_shelving_rack()
    build_industrial_workbench()
    build_bunker_cot_bed()
    build_industrial_stool()
    build_metal_filing_cabinet()
    print("[SubwayKit] All 6 furniture assets built and exported successfully.")


if __name__ == "__main__":
    main()
