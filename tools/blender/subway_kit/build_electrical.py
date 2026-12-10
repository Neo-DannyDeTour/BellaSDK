"""Procedural Blender 5.3 builder for Subway Tunnels kit electrical & machinery equipment."""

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

CATEGORY: str = "electrical_equipment"


# ---------------------------------------------------------------------------
# BMesh Geometry Primitives
# ---------------------------------------------------------------------------


def _add_box(
    bm: bmesh.types.BMesh,
    cx: float,
    cy: float,
    cz: float,
    sx: float,
    sy: float,
    sz: float,
    mat_idx: int = 0,
    rot: Matrix | None = None,
) -> list[bmesh.types.BMFace]:
    """Create a box in bm centered at (cx, cy, cz) with size (sx, sy, sz)."""
    scale = Matrix.Diagonal((sx, sy, sz, 1.0))
    xform = Matrix.Translation((cx, cy, cz)) @ (rot if rot is not None else Matrix.Identity(4)) @ scale
    ret = bmesh.ops.create_cube(bm, size=1.0, matrix=xform)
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
    cap_ends: bool = True,
) -> list[bmesh.types.BMFace]:
    """Create a cylinder in bm centered at (cx, cy, cz) aligned to X, Y, or Z."""
    if axis == "X":
        rot = Matrix.Rotation(math.pi * 0.5, 4, "Y")
    elif axis == "Y":
        rot = Matrix.Rotation(math.pi * 0.5, 4, "X")
    else:
        rot = Matrix.Identity(4)
    xform = Matrix.Translation((cx, cy, cz)) @ rot
    ret = bmesh.ops.create_cone(
        bm,
        cap_ends=cap_ends,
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


def _add_cone(
    bm: bmesh.types.BMesh,
    cx: float,
    cy: float,
    cz: float,
    r1: float,
    r2: float,
    depth: float,
    segments: int = 12,
    axis: str = "Z",
    mat_idx: int = 0,
    cap_ends: bool = True,
) -> list[bmesh.types.BMFace]:
    """Create a frustum/cone in bm centered at (cx, cy, cz) aligned to X, Y, or Z."""
    if axis == "X":
        rot = Matrix.Rotation(math.pi * 0.5, 4, "Y")
    elif axis == "Y":
        rot = Matrix.Rotation(math.pi * 0.5, 4, "X")
    else:
        rot = Matrix.Identity(4)
    xform = Matrix.Translation((cx, cy, cz)) @ rot
    ret = bmesh.ops.create_cone(
        bm,
        cap_ends=cap_ends,
        cap_tris=False,
        segments=segments,
        radius1=r1,
        radius2=r2,
        depth=depth,
        matrix=xform,
    )
    vert_set = set(ret["verts"])
    faces = [f for f in bm.faces if all(v in vert_set for v in f.verts)]
    for f in faces:
        f.material_index = mat_idx
    return faces


def _add_dome(
    bm: bmesh.types.BMesh,
    cx: float,
    cy: float,
    cz: float,
    rx: float,
    ry: float,
    rz: float,
    u_segs: int = 12,
    v_rings: int = 6,
    mat_idx: int = 0,
    flip_z: bool = False,
) -> None:
    """Create a half-ellipsoid dome with base at cz extending along +Z (or -Z if flip_z)."""
    sign = -1.0 if flip_z else 1.0
    rings: list[list[bmesh.types.BMVert]] = []
    for r_i in range(v_rings):
        phi = (math.pi * 0.5) * (r_i / float(v_rings))
        cos_p = math.cos(phi)
        sin_p = math.sin(phi)
        ring: list[bmesh.types.BMVert] = []
        for u_i in range(u_segs):
            theta = (2.0 * math.pi) * (u_i / float(u_segs))
            vx = cx + rx * cos_p * math.cos(theta)
            vy = cy + ry * cos_p * math.sin(theta)
            vz = cz + sign * rz * sin_p
            ring.append(bm.verts.new((vx, vy, vz)))
        rings.append(ring)

    apex = bm.verts.new((cx, cy, cz + sign * rz))

    for r_i in range(v_rings - 1):
        r0 = rings[r_i]
        r1 = rings[r_i + 1]
        for u_i in range(u_segs):
            u_next = (u_i + 1) % u_segs
            verts = (r0[u_i], r0[u_next], r1[u_next], r1[u_i])
            if flip_z:
                verts = (r0[u_next], r0[u_i], r1[u_i], r1[u_next])
            f = bm.faces.new(verts)
            f.material_index = mat_idx

    top_ring = rings[-1]
    for u_i in range(u_segs):
        u_next = (u_i + 1) % u_segs
        verts = (top_ring[u_i], top_ring[u_next], apex)
        if flip_z:
            verts = (top_ring[u_next], top_ring[u_i], apex)
        f = bm.faces.new(verts)
        f.material_index = mat_idx

    # Cap base ring
    base_verts = tuple(reversed(rings[0])) if not flip_z else tuple(rings[0])
    f_base = bm.faces.new(base_verts)
    f_base.material_index = mat_idx


def _add_tube_arc(
    bm: bmesh.types.BMesh,
    points: list[Vector],
    radius: float,
    sides: int = 6,
    mat_idx: int = 0,
    cap_ends: bool = True,
) -> None:
    """Sweep a polygonal tube along a 3D polyline."""
    if len(points) < 2:
        return
    rings: list[list[bmesh.types.BMVert]] = []
    prev_up = Vector((0.0, 0.0, 1.0))

    for idx, pt in enumerate(points):
        if idx == 0:
            tangent = (points[1] - points[0]).normalized()
        elif idx == len(points) - 1:
            tangent = (points[-1] - points[-2]).normalized()
        else:
            t0 = (pt - points[idx - 1]).normalized()
            t1 = (points[idx + 1] - pt).normalized()
            tangent = (t0 + t1)
            if tangent.length < 1e-5:
                tangent = t0
            else:
                tangent.normalize()

        if abs(tangent.dot(prev_up)) > 0.96:
            prev_up = Vector((1.0, 0.0, 0.0))
        side_x = tangent.cross(prev_up).normalized()
        side_y = side_x.cross(tangent).normalized()
        prev_up = side_y

        ring: list[bmesh.types.BMVert] = []
        for s_i in range(sides):
            ang = 2.0 * math.pi * (s_i / float(sides))
            offset = (side_x * math.cos(ang) + side_y * math.sin(ang)) * radius
            ring.append(bm.verts.new(pt + offset))
        rings.append(ring)

    for r_i in range(len(rings) - 1):
        r0 = rings[r_i]
        r1 = rings[r_i + 1]
        for s_i in range(sides):
            s_next = (s_i + 1) % sides
            f = bm.faces.new((r0[s_i], r0[s_next], r1[s_next], r1[s_i]))
            f.material_index = mat_idx

    if cap_ends:
        f0 = bm.faces.new(tuple(reversed(rings[0])))
        f0.material_index = mat_idx
        f1 = bm.faces.new(tuple(rings[-1]))
        f1.material_index = mat_idx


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


# ---------------------------------------------------------------------------
# 1. control_panel_tall (1.00 x 0.50 x 1.96 m, cap 1800 tris)
# ---------------------------------------------------------------------------


def build_control_panel_tall() -> None:
    """Build control_panel_tall: Soviet relay/control cabinet with gauge bays & desk lip."""
    reset_scene()
    mats = [
        get_mat("olive_metal"),       # 0: main cabinet body
        get_mat("rusted_steel"),      # 1: plinth, hinges, conduit stubs
        get_mat("charcoal_plastic"),  # 2: gauge faces, toggle bases, bezels
        get_mat("brass"),             # 3: gauge rims, toggle levers, nameplate
        get_mat("red_enamel"),        # 4: alarm/stop indicators
        get_mat("safety_orange"),     # 5: warning stripe / breaker tab
        get_mat("galvanized_steel"),  # 6: louvered vents
    ]

    bm_body = bmesh.new()
    bm_det = bmesh.new()

    # Plinth base (1.00 x 0.44 x 0.10 m)
    _add_box(bm_body, 0.0, 0.02, 0.05, 1.00, 0.42, 0.10, 1)

    # Lower cabinet section (0.98 x 0.42 x 0.90 m, Z: 0.10 -> 1.00)
    _add_box(bm_body, 0.0, 0.02, 0.55, 0.98, 0.40, 0.90, 0)

    # Upper cabinet section (0.98 x 0.40 x 0.88 m, Z: 1.00 -> 1.88)
    _add_box(bm_body, 0.0, 0.03, 1.44, 0.98, 0.38, 0.88, 0)

    # Top overhang cap + cable gland box (Z: 1.88 -> 1.96)
    _add_box(bm_body, 0.0, 0.02, 1.90, 1.00, 0.42, 0.04, 1)
    _add_box(bm_body, -0.25, 0.05, 1.94, 0.18, 0.14, 0.04, 1)
    _add_cyl(bm_det, 0.22, 0.05, 1.94, 0.03, 0.04, segments=8, axis="Z", mat_idx=1)
    _add_cyl(bm_det, 0.34, 0.05, 1.94, 0.025, 0.04, segments=8, axis="Z", mat_idx=1)

    # Sloped desk lip protruding on -Y front (Y reaches -0.27 -> total Y = 0.50m)
    # Main body back is at +0.23, front lip at -0.27 => 0.50m depth
    desk_rot = Matrix.Rotation(math.radians(24.0), 4, "X")
    _add_box(bm_det, 0.0, -0.19, 0.98, 0.96, 0.16, 0.05, 0, rot=desk_rot)
    # Desk support gussets
    for gx in (-0.43, 0.43):
        _add_box(bm_det, gx, -0.20, 0.92, 0.03, 0.12, 0.08, 1)

    # Lower double access doors & recessed latch bar
    for dx in (-0.235, 0.235):
        _add_box(bm_det, dx, -0.185, 0.50, 0.44, 0.02, 0.74, 0)
    # Vertical door handle + lock escutcheon
    _add_box(bm_det, -0.05, -0.205, 0.56, 0.02, 0.02, 0.12, 3)
    _add_box(bm_det, 0.05, -0.205, 0.56, 0.02, 0.02, 0.12, 3)

    # Upper recessed gauge bay frame (surround molding)
    _add_box(bm_det, 0.0, -0.165, 1.66, 0.88, 0.02, 0.32, 2)
    _add_box(bm_det, 0.0, -0.175, 1.81, 0.90, 0.03, 0.025, 1)
    _add_box(bm_det, 0.0, -0.175, 1.51, 0.90, 0.03, 0.025, 1)

    # 3 Analog circular gauges in upper bay
    for gx in (-0.28, 0.0, 0.28):
        _add_cyl(bm_det, gx, -0.175, 1.66, 0.095, 0.025, segments=14, axis="Y", mat_idx=3)
        _add_cyl(bm_det, gx, -0.185, 1.66, 0.08, 0.012, segments=14, axis="Y", mat_idx=2)
        # Needle
        _add_box(bm_det, gx + 0.018, -0.192, 1.675, 0.05, 0.004, 0.008, 4)

    # Indicator bezel row (5 lamps below gauges)
    for idx, ix in enumerate((-0.32, -0.16, 0.0, 0.16, 0.32)):
        lamp_mat = 4 if idx in (0, 3) else 5
        _add_cyl(bm_det, ix, -0.17, 1.41, 0.024, 0.02, segments=8, axis="Y", mat_idx=3)
        _add_cyl(bm_det, ix, -0.18, 1.41, 0.016, 0.015, segments=8, axis="Y", mat_idx=lamp_mat)

    # Toggle switch bank (2 rows of 6 toggles on middle panel)
    _add_box(bm_det, 0.0, -0.168, 1.24, 0.84, 0.016, 0.22, 2)
    for rz in (1.29, 1.19):
        for tx in (-0.30, -0.18, -0.06, 0.06, 0.18, 0.30):
            _add_box(bm_det, tx, -0.18, rz, 0.032, 0.014, 0.04, 1)
            _add_cyl(bm_det, tx, -0.195, rz + 0.005, 0.006, 0.028, segments=6, axis="Y", mat_idx=3)

    # Desk lip rotary selector + emergency stop mushroom button
    _add_cyl(bm_det, -0.32, -0.21, 1.00, 0.03, 0.025, segments=10, axis="Z", mat_idx=5)
    _add_cyl(bm_det, -0.32, -0.21, 1.02, 0.038, 0.02, segments=10, axis="Z", mat_idx=4)
    _add_cyl(bm_det, 0.30, -0.21, 1.00, 0.028, 0.022, segments=8, axis="Z", mat_idx=2)
    _add_box(bm_det, 0.0, -0.22, 1.00, 0.18, 0.04, 0.015, 3)

    # Louvered side vents (left and right sides)
    for sx in (-0.492, 0.492):
        for lz in (1.35, 1.43, 1.51, 1.59):
            _add_box(bm_det, sx, 0.03, lz, 0.014, 0.22, 0.025, 6)

    obj_body = _finalize_bm_obj("control_panel_tall_body", bm_body, mats, bevel_offset=0.004)
    obj_det = _finalize_bm_obj("control_panel_tall_details", bm_det, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_body, obj_det],
        category=CATEGORY,
        slug="control_panel_tall",
        tri_budget=1800,
        collision_hint="BoxShape3D",
        layer="Layer 1 Environment",
    )


# ---------------------------------------------------------------------------
# 2. electrical_panel_wall (0.60 x 0.22 x 1.20 m, cap 900 tris)
# ---------------------------------------------------------------------------


def build_electrical_panel_wall() -> None:
    """Build electrical_panel_wall: wall-mounted steel breaker cabinet with vents & badge."""
    reset_scene()
    mats = [
        get_mat("painted_metal"),     # 0: cabinet body
        get_mat("rusted_steel"),      # 1: hinges, mounting brackets, conduit
        get_mat("charcoal_plastic"),  # 2: handle base, vents
        get_mat("safety_orange"),     # 3: warning badge
        get_mat("brass"),             # 4: latch / nameplate
        get_mat("galvanized_steel"),  # 5: louver slats
    ]

    bm_body = bmesh.new()
    bm_det = bmesh.new()

    # Main enclosure box: X [-0.30, 0.30], Y [-0.20, 0.0], Z [-0.58, 0.58]
    _add_box(bm_body, 0.0, -0.10, 0.0, 0.60, 0.20, 1.16, 0)

    # Top/bottom mounting flange tabs (Z reaches -0.60 -> +0.60 = 1.20m)
    for mx in (-0.22, 0.22):
        _add_box(bm_det, mx, -0.012, 0.585, 0.07, 0.024, 0.03, 1)
        _add_box(bm_det, mx, -0.012, -0.585, 0.07, 0.024, 0.03, 1)

    # Recessed/raised door panel on -Y front (Y reaches -0.22)
    _add_box(bm_det, 0.0, -0.206, 0.0, 0.55, 0.014, 1.10, 0)

    # Hinges on left edge (-X)
    for hz in (-0.38, 0.0, 0.38):
        _add_cyl(bm_det, -0.285, -0.208, hz, 0.012, 0.06, segments=8, axis="Z", mat_idx=1)

    # Door handle + latch on right edge (+X)
    _add_box(bm_det, 0.23, -0.214, 0.0, 0.035, 0.010, 0.14, 2)
    _add_box(bm_det, 0.23, -0.216, -0.02, 0.018, 0.008, 0.08, 4)

    # Top and bottom louvered vent banks
    for vz in (0.40, 0.35, 0.30, -0.35, -0.40, -0.45):
        _add_box(bm_det, 0.0, -0.215, vz, 0.36, 0.008, 0.022, 5)

    # High-voltage warning badge + Soviet serial plate
    _add_box(bm_det, 0.0, -0.215, 0.12, 0.14, 0.006, 0.14, 3)
    _add_box(bm_det, 0.0, -0.218, 0.12, 0.09, 0.004, 0.09, 2)
    _add_box(bm_det, 0.0, -0.215, -0.10, 0.16, 0.006, 0.045, 4)

    # Top conduit knockouts
    _add_cyl(bm_det, -0.14, -0.10, 0.59, 0.024, 0.02, segments=8, axis="Z", mat_idx=1)
    _add_cyl(bm_det, 0.14, -0.10, 0.59, 0.024, 0.02, segments=8, axis="Z", mat_idx=1)

    obj_body = _finalize_bm_obj("electrical_panel_wall_body", bm_body, mats, bevel_offset=0.003)
    obj_det = _finalize_bm_obj("electrical_panel_wall_det", bm_det, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_body, obj_det],
        category=CATEGORY,
        slug="electrical_panel_wall",
        tri_budget=900,
        collision_hint="BoxShape3D",
        layer="Layer 1 Environment",
    )


# ---------------------------------------------------------------------------
# 3. electrical_panel_open (0.60 x 0.45 x 1.20 m, cap 1600 tris)
# ---------------------------------------------------------------------------


def build_electrical_panel_open() -> None:
    """Build electrical_panel_open: open breaker cabinet with busbars, breakers, swung door."""
    reset_scene()
    mats = [
        get_mat("painted_metal"),     # 0: cabinet shell & door
        get_mat("rusted_steel"),      # 1: mounting backplate, hinges
        get_mat("charcoal_plastic"),  # 2: breaker blocks & insulators
        get_mat("brass"),             # 3: copper/brass busbars
        get_mat("red_enamel"),        # 4: tripped/main breaker toggle
        get_mat("safety_orange"),     # 5: warning badge
        get_mat("conduit_metal"),     # 6: internal conduit stubs
    ]

    bm_body = bmesh.new()
    bm_det = bmesh.new()

    # Open cabinet shell (back at Y=0, front rim at Y=-0.20, X [-0.28, 0.28], Z [-0.58, 0.58])
    wall_t = 0.022
    # Back wall
    _add_box(bm_body, 0.0, -0.011, 0.0, 0.56, wall_t, 1.16, 0)
    # Left & right walls
    _add_box(bm_body, -0.269, -0.10, 0.0, wall_t, 0.20, 1.16, 0)
    _add_box(bm_body, 0.269, -0.10, 0.0, wall_t, 0.20, 1.16, 0)
    # Top & bottom walls
    _add_box(bm_body, 0.0, -0.10, 0.569, 0.56, 0.20, wall_t, 0)
    _add_box(bm_body, 0.0, -0.10, -0.569, 0.56, 0.20, wall_t, 0)

    # Top/bottom mounting lugs (Z reaches -0.60 .. +0.60 = 1.20m)
    for mx in (-0.20, 0.20):
        _add_box(bm_det, mx, -0.012, 0.585, 0.06, 0.024, 0.03, 1)
        _add_box(bm_det, mx, -0.012, -0.585, 0.06, 0.024, 0.03, 1)

    # Internal steel DIN backplate
    _add_box(bm_det, 0.0, -0.028, 0.0, 0.48, 0.012, 1.04, 1)

    # 3 vertical brass busbars + ceramic/plastic standoffs
    for bx in (-0.16, -0.09, -0.02):
        _add_box(bm_det, bx, -0.055, 0.05, 0.024, 0.010, 0.86, 3)
        for sz in (-0.34, 0.05, 0.42):
            _add_cyl(bm_det, bx, -0.042, sz, 0.014, 0.018, segments=6, axis="Y", mat_idx=2)

    # Breaker blocks on right side (2 columns x 4 rows)
    for cz in (0.34, 0.16, -0.02, -0.20):
        for cx in (0.09, 0.19):
            _add_box(bm_det, cx, -0.065, cz, 0.075, 0.06, 0.11, 2)
            # Toggle switch lever
            t_mat = 4 if (cz == 0.34 and cx == 0.09) else 5
            _add_box(bm_det, cx, -0.102, cz, 0.025, 0.02, 0.02, t_mat)

    # Bottom terminal block & conduit glands
    _add_box(bm_det, 0.04, -0.06, -0.40, 0.34, 0.05, 0.09, 2)
    for gx in (-0.12, 0.04, 0.16):
        _add_cyl(bm_det, gx, -0.08, -0.52, 0.018, 0.10, segments=8, axis="Z", mat_idx=6)

    # Hinges on left front edge (-0.28, -0.20)
    for hz in (-0.38, 0.0, 0.38):
        _add_cyl(bm_det, -0.28, -0.20, hz, 0.012, 0.05, segments=8, axis="Z", mat_idx=1)

    # Swung-open door pivoted around (-0.28, -0.20) at ~88 deg toward -Y
    # Width 0.52m rotated ~88 deg => tip reaches Y = -0.20 - 0.52*sin(88) -> wait!
    # Target Y depth is 0.45m, so door protrusion from Y=-0.20 is 0.25m.
    # If door is 0.52m wide, swung open at ~29 deg from -Y? No, 0.25/0.52 -> asin(0.25/0.52) = 28.7 deg from X,
    # Wait: if door is hinged at (-0.28, -0.20) and swings out 29 deg from closed, tip is at X=+0.17, Y=-0.45 (doesn't look very open).
    # Better: hinge at (-0.28, -0.20) and swing ~110 deg? No, that extends X to -0.46.
    # Or make door 0.25m? No, cabinet is 0.56m wide, double-leaf or single door 0.52m wide:
    # Actually, if door swings 28 deg from -Y (i.e. 62 deg open from closed face!), its tip is at:
    # dx = 0.52 * cos(62) = 0.244, dy = -0.52 * sin(62) = -0.459 -> wait: 0.20 + 0.25 = 0.45!
    # With angle = 29 deg from closed? cos(29)=0.87, sin(29)=0.48 -> dy = 0.52*0.48 = 0.25m, so Y = -0.20 - 0.25 = -0.45m!
    # Wait: what if we use a 2-leaf split door (0.26m each leaf) swung open 80 deg?
    # 0.26 * sin(80) = 0.256m -> Y = -0.20 - 0.25 = -0.45m! And X stays within [-0.30, +0.30] = 0.60m!
    # Let's check: single door swung ~30 deg OR double-leaf door swung ~75 deg?
    # Brief says: "showing internal busbars, breaker blocks, and swung-open door" (singular).
    # With single door swung open ~29 deg (so it's clearly ajar/open and shows the entire interior from front-right)
    # OR wait: if door is swung 90 deg at X=-0.28, Y=-0.20, a 0.52m door would be 0.72m deep.
    # Let's angle single door at 29 deg (0.506 rad) from X-axis, hinged at (-0.28, -0.20):
    # Tip X = -0.28 + 0.54 * cos(29°) = +0.19, Tip Y = -0.20 - 0.54 * sin(29°) = -0.45 -> total depth = 0.45m, width = 0.58m!
    # Wait, if we add a small side conduit boss on X=+0.29, total width = 0.60m!
    hinge = Vector((-0.28, -0.20, 0.0))
    open_angle = math.radians(-26.0)  # swings outward into -Y
    door_rot = Matrix.Rotation(open_angle, 4, "Z")
    door_local_center = Vector((0.27, 0.0, 0.0))
    door_world = hinge + (door_rot @ door_local_center)
    _add_box(bm_det, door_world.x, door_world.y, 0.0, 0.54, 0.018, 1.12, 0, rot=door_rot)

    # Door handle + warning badge on the swung door outer face
    badge_local = Vector((0.28, -0.014, 0.14))
    badge_w = hinge + (door_rot @ badge_local)
    _add_box(bm_det, badge_w.x, badge_w.y, badge_w.z, 0.12, 0.008, 0.12, 5, rot=door_rot)

    handle_local = Vector((0.48, -0.016, 0.0))
    handle_w = hinge + (door_rot @ handle_local)
    _add_box(bm_det, handle_w.x, handle_w.y, handle_w.z, 0.03, 0.014, 0.12, 2, rot=door_rot)

    # Side conduit boss on right wall (reaches X=+0.30)
    _add_cyl(bm_det, 0.29, -0.10, 0.30, 0.025, 0.02, segments=8, axis="X", mat_idx=6)

    obj_body = _finalize_bm_obj("electrical_panel_open_body", bm_body, mats, bevel_offset=0.003)
    obj_det = _finalize_bm_obj("electrical_panel_open_det", bm_det, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_body, obj_det],
        category=CATEGORY,
        slug="electrical_panel_open",
        tri_budget=1600,
        collision_hint="BoxShape3D",
        layer="Layer 1 Environment",
    )


# ---------------------------------------------------------------------------
# 4. diesel_generator_hero (2.40 x 5.20 x 2.10 m, cap 4500 tris)
# ---------------------------------------------------------------------------


def build_diesel_generator_hero() -> None:
    """Build diesel_generator_hero: heavy Soviet backup diesel generator on steel skid."""
    reset_scene()
    mats = [
        get_mat("olive_metal"),       # 0: engine block, alternator drum
        get_mat("rusted_steel"),      # 1: skid I-beams, exhaust stack, mounts
        get_mat("painted_metal"),     # 2: radiator cowl, control cabinet
        get_mat("lattice_grate"),     # 3: front radiator grille
        get_mat("charcoal_plastic"),  # 4: vibration pads, gauges, hoses
        get_mat("brass"),             # 5: fittings, gauge bezels, valves
        get_mat("red_enamel"),        # 6: emergency stop / valve wheel
        get_mat("conduit_metal"),     # 7: fuel & exhaust piping
    ]

    bm_main = bmesh.new()
    bm_det = bmesh.new()

    # 1. Steel Skid Base (2.40 x 5.20 x 0.24 m, Z: 0.0 -> 0.24)
    # Two longitudinal I-beam rails at X = +-0.96, Y [-2.60, +2.60]
    for sx in (-0.96, 0.96):
        _add_box(bm_main, sx, 0.0, 0.03, 0.24, 5.20, 0.06, 1)   # bottom flange
        _add_box(bm_main, sx, 0.0, 0.21, 0.24, 5.20, 0.06, 1)   # top flange
        _add_box(bm_main, sx, 0.0, 0.12, 0.06, 5.16, 0.14, 1)   # web

    # Cross-beams spanning X [-1.20, +1.20] (total X = 2.40m)
    for cy in (-2.45, -1.25, 0.0, 1.25, 2.45):
        _add_box(bm_main, 0.0, cy, 0.12, 2.40, 0.16, 0.16, 1)

    # Corner lifting eyes
    for sx in (-1.12, 1.12):
        for sy in (-2.50, 2.50):
            _add_cyl(bm_det, sx, sy, 0.23, 0.05, 0.04, segments=8, axis="X", mat_idx=1)

    # 2. Front Radiator Housing & Grille (Y: -2.40 -> -1.75, Z: 0.24 -> 1.72)
    _add_box(bm_main, 0.0, -2.08, 0.98, 1.66, 0.64, 1.48, 2)
    # Radiator grille recess / grate plate on -Y face
    _add_box(bm_det, 0.0, -2.41, 0.98, 1.38, 0.03, 1.22, 3)
    # Horizontal louver guard bars across radiator
    for gz in (0.52, 0.75, 0.98, 1.21, 1.44):
        _add_box(bm_det, 0.0, -2.43, gz, 1.44, 0.025, 0.035, 1)
    # Radiator top filler cap
    _add_cyl(bm_det, 0.0, -2.08, 1.75, 0.08, 0.06, segments=10, axis="Z", mat_idx=5)

    # 3. 6-Cylinder Diesel Engine Block (Y: -1.65 -> +0.55, Z: 0.34 -> 1.45)
    # Sump & crankcase
    _add_box(bm_main, 0.0, -0.55, 0.56, 0.96, 2.15, 0.44, 0)
    # Upper cylinder block
    _add_box(bm_main, 0.0, -0.55, 1.00, 0.84, 2.05, 0.50, 0)

    # Engine vibration mounts
    for mx in (-0.54, 0.54):
        for my in (-1.35, -0.55, 0.25):
            _add_box(bm_det, mx, my, 0.30, 0.16, 0.18, 0.12, 4)

    # 6 individual cylinder heads / valve covers along Y
    for idx in range(6):
        cy = -1.40 + idx * 0.34
        _add_box(bm_det, 0.0, cy, 1.33, 0.72, 0.27, 0.18, 0)
        # Injector / rocker boss
        _add_cyl(bm_det, 0.0, cy, 1.44, 0.055, 0.05, segments=8, axis="Z", mat_idx=5)

    # Intake & exhaust manifolds on left/right sides
    _add_cyl(bm_det, -0.50, -0.55, 1.15, 0.10, 1.95, segments=10, axis="Y", mat_idx=1)
    _add_cyl(bm_det, 0.50, -0.55, 1.12, 0.09, 1.95, segments=10, axis="Y", mat_idx=7)
    for idx in range(6):
        cy = -1.40 + idx * 0.34
        _add_cyl(bm_det, -0.43, cy, 1.20, 0.045, 0.14, segments=6, axis="X", mat_idx=1)
        _add_cyl(bm_det, 0.43, cy, 1.18, 0.042, 0.14, segments=6, axis="X", mat_idx=7)

    # Side oil/fuel filter canisters on +X side
    for fy in (-1.15, -0.92):
        _add_cyl(bm_det, 0.56, fy, 0.68, 0.09, 0.30, segments=10, axis="Z", mat_idx=6)

    # 4. Alternator Drum Assembly (Y: +0.65 -> +2.25, Z: 0.34 -> 1.48)
    _add_cyl(bm_main, 0.0, 1.45, 0.90, 0.58, 1.45, segments=16, axis="Y", mat_idx=0)
    # Alternator end bells & cooling ribs
    _add_cone(bm_det, 0.0, 0.68, 0.90, 0.48, 0.58, 0.18, segments=16, axis="Y", mat_idx=2)
    _add_cone(bm_det, 0.0, 2.22, 0.90, 0.58, 0.42, 0.22, segments=16, axis="Y", mat_idx=2)
    # Saddle feet under alternator
    for ay in (0.95, 1.95):
        _add_box(bm_det, 0.0, ay, 0.32, 0.92, 0.22, 0.16, 1)
    # Top terminal junction box on alternator
    _add_box(bm_det, 0.0, 1.45, 1.54, 0.42, 0.48, 0.24, 2)

    # 5. Overhead Exhaust Muffler Drum & Vertical Stack (Z reaches 2.10m)
    _add_cyl(bm_det, -0.22, -0.45, 1.72, 0.22, 1.40, segments=12, axis="Y", mat_idx=1)
    # Riser pipe from manifold to muffler
    _add_cyl(bm_det, -0.36, -0.90, 1.45, 0.075, 0.52, segments=8, axis="Z", mat_idx=1)
    # Vertical exhaust stack rising to Z = 2.10m
    _add_cyl(bm_det, -0.22, 0.05, 1.92, 0.095, 0.36, segments=10, axis="Z", mat_idx=1)
    # Rain flap collar
    _add_box(bm_det, -0.22, 0.05, 2.09, 0.22, 0.22, 0.02, 5)

    # 6. Side Control Box (mounted on -X side of alternator)
    _add_box(bm_det, -0.82, 1.45, 1.15, 0.36, 0.68, 0.82, 2)
    for gz in (1.35, 1.15):
        _add_cyl(bm_det, -1.005, 1.32, gz, 0.07, 0.02, segments=10, axis="X", mat_idx=5)
        _add_cyl(bm_det, -1.005, 1.56, gz, 0.07, 0.02, segments=10, axis="X", mat_idx=4)
    # Red emergency stop button
    _add_cyl(bm_det, -1.01, 1.44, 0.92, 0.045, 0.03, segments=10, axis="X", mat_idx=6)

    obj_main = _finalize_bm_obj("diesel_generator_hero_main", bm_main, mats, bevel_offset=0.008)
    obj_det = _finalize_bm_obj("diesel_generator_hero_det", bm_det, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_main, obj_det],
        category=CATEGORY,
        slug="diesel_generator_hero",
        tri_budget=4500,
        collision_hint="ConcavePolygonShape3D",
        layer="Layer 1 Environment",
    )


# ---------------------------------------------------------------------------
# 5. industrial_water_pump (2.60 x 4.80 x 2.40 m, cap 3500 tris)
# ---------------------------------------------------------------------------


def build_industrial_water_pump() -> None:
    """Build industrial_water_pump: heavy cast-iron centrifugal pump + electric motor."""
    reset_scene()
    mats = [
        get_mat("painted_metal"),     # 0: motor & pump housing
        get_mat("rusted_steel"),      # 1: plinth, flanges, bolts
        get_mat("olive_metal"),       # 2: pump volute & valve body
        get_mat("charcoal_plastic"),  # 3: coupling guard, terminal box
        get_mat("red_enamel"),        # 4: valve handwheel
        get_mat("brass"),             # 5: pressure gauge, drain fittings
        get_mat("conduit_metal"),     # 6: suction/discharge pipes
    ]

    bm_main = bmesh.new()
    bm_det = bmesh.new()

    # 1. Stepped Heavy Plinth Base (2.60 x 4.80 x 0.34 m, Z: 0.0 -> 0.34)
    _add_box(bm_main, 0.0, 0.0, 0.10, 2.60, 4.80, 0.20, 1)
    _add_box(bm_main, 0.0, 0.0, 0.27, 2.20, 4.40, 0.14, 1)

    # 2. Large Ribbed Electric Motor (Y: +0.35 -> +2.05, Z: 0.34 -> 1.72)
    _add_cyl(bm_main, 0.0, 1.20, 1.05, 0.66, 1.50, segments=16, axis="Y", mat_idx=0)
    # Motor cooling ribs (radial fins along length)
    for r_i in range(8):
        ang = r_i * (math.pi / 4.0)
        rx = math.cos(ang) * 0.68
        rz = 1.05 + math.sin(ang) * 0.68
        rot = Matrix.Rotation(ang, 4, "Y")
        _add_box(bm_det, rx, 1.20, rz, 0.06, 1.32, 0.03, 0, rot=rot)
    # Motor end bells
    _add_cone(bm_det, 0.0, 0.38, 1.05, 0.48, 0.66, 0.18, segments=16, axis="Y", mat_idx=1)
    _add_cone(bm_det, 0.0, 2.02, 1.05, 0.66, 0.52, 0.22, segments=16, axis="Y", mat_idx=1)
    # Motor mounting feet
    for my in (0.65, 1.75):
        _add_box(bm_det, 0.0, my, 0.42, 1.24, 0.28, 0.16, 1)
    # Top motor junction box
    _add_box(bm_det, 0.0, 1.20, 1.80, 0.42, 0.46, 0.22, 3)

    # 3. Drive Shaft & Coupling Guard (Y: -0.45 -> +0.35, Z: 0.90 -> 1.20)
    _add_cyl(bm_det, 0.0, -0.05, 1.05, 0.12, 0.72, segments=10, axis="Y", mat_idx=1)
    _add_cyl(bm_det, 0.0, -0.05, 1.05, 0.24, 0.42, segments=12, axis="Y", mat_idx=3)

    # 4. Cast-Iron Centrifugal Pump Volute Casing (Y: -1.15 -> -0.45, Z: 0.34 -> 1.65)
    _add_cyl(bm_main, 0.0, -0.80, 1.05, 0.64, 0.52, segments=16, axis="Y", mat_idx=2)
    # Bearing pedestal
    _add_box(bm_det, 0.0, -0.50, 0.62, 0.58, 0.36, 0.56, 1)
    _add_box(bm_det, 0.0, -0.80, 0.44, 1.08, 0.44, 0.20, 1)

    # 5. Suction Flanged Pipe & Elbow (axial -Y out to Y=-2.25)
    _add_cyl(bm_det, 0.0, -1.55, 1.05, 0.26, 0.95, segments=12, axis="Y", mat_idx=6)
    # Suction flange at -2.02
    _add_cyl(bm_det, 0.0, -2.02, 1.05, 0.36, 0.08, segments=12, axis="Y", mat_idx=1)
    # Elbow curving down to plinth suction manifold (stays within Y >= -2.40)
    _add_tube_arc(
        bm_det,
        [
            Vector((0.0, -1.96, 1.05)),
            Vector((0.0, -2.10, 0.98)),
            Vector((0.0, -2.14, 0.72)),
            Vector((0.0, -2.14, 0.36)),
        ],
        radius=0.20,
        sides=10,
        mat_idx=6,
    )
    _add_cyl(bm_det, 0.0, -2.14, 0.38, 0.26, 0.06, segments=12, axis="Z", mat_idx=1)

    # 6. Vertical Discharge Pipe, Gate Valve & Elbow (Z reaches 2.40m)
    _add_cyl(bm_det, 0.42, -0.80, 1.62, 0.22, 0.72, segments=12, axis="Z", mat_idx=6)
    # Discharge flanges
    _add_cyl(bm_det, 0.42, -0.80, 1.50, 0.32, 0.07, segments=12, axis="Z", mat_idx=1)
    _add_cyl(bm_det, 0.42, -0.80, 1.94, 0.32, 0.07, segments=12, axis="Z", mat_idx=1)

    # Gate valve body + red handwheel
    _add_box(bm_det, 0.42, -0.80, 1.72, 0.44, 0.44, 0.36, 2)
    _add_cyl(bm_det, 0.80, -0.80, 1.72, 0.04, 0.34, segments=8, axis="X", mat_idx=5)
    _add_cyl(bm_det, 0.98, -0.80, 1.72, 0.26, 0.04, segments=12, axis="X", mat_idx=4)

    # Top discharge elbow turning toward +X (top flange reaches Z = 2.40m)
    _add_tube_arc(
        bm_det,
        [
            Vector((0.42, -0.80, 1.94)),
            Vector((0.46, -0.80, 2.10)),
            Vector((0.72, -0.80, 2.12)),
            Vector((1.12, -0.80, 2.12)),
        ],
        radius=0.18,
        sides=10,
        mat_idx=6,
    )
    _add_cyl(bm_det, 1.12, -0.80, 2.12, 0.28, 0.07, segments=12, axis="X", mat_idx=1)

    # Pressure gauge on discharge riser
    _add_cyl(bm_det, 0.42, -1.08, 1.88, 0.08, 0.04, segments=10, axis="Y", mat_idx=5)

    obj_main = _finalize_bm_obj("industrial_water_pump_main", bm_main, mats, bevel_offset=0.008)
    obj_det = _finalize_bm_obj("industrial_water_pump_det", bm_det, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj_main, obj_det],
        category=CATEGORY,
        slug="industrial_water_pump",
        tri_budget=3500,
        collision_hint="ConcavePolygonShape3D",
        layer="Layer 1 Environment",
    )


# ---------------------------------------------------------------------------
# 6. ceiling_cage_lamp (0.30 x 0.30 x 0.26 m, cap 800 tris)
# ---------------------------------------------------------------------------


def build_ceiling_cage_lamp() -> None:
    """Build ceiling_cage_lamp: industrial bunker ceiling bulkhead light with wire cage."""
    reset_scene()
    mats = [
        get_mat("rusted_steel"),      # 0: cast-iron base, retaining collar, cage
        get_mat("galvanized_steel"),  # 1: dome glass/diffuser
        get_mat("brass"),             # 2: conduit gland & bolts
    ]

    bm = bmesh.new()

    # Ceiling mounting plate at Z=0 extending down to -0.04 (diameter 0.30m)
    _add_cyl(bm, 0.0, 0.0, -0.02, 0.15, 0.04, segments=14, axis="Z", mat_idx=0)
    # 4 mounting bolt heads
    for ang_deg in (45, 135, 225, 315):
        ang = math.radians(ang_deg)
        _add_cyl(
            bm,
            math.cos(ang) * 0.12,
            math.sin(ang) * 0.12,
            -0.042,
            0.012,
            0.012,
            segments=6,
            axis="Z",
            mat_idx=2,
        )

    # Retaining collar ring
    _add_cyl(bm, 0.0, 0.0, -0.06, 0.125, 0.04, segments=14, axis="Z", mat_idx=0)

    # Dome lens (Z: -0.08 -> -0.23)
    _add_dome(bm, 0.0, 0.0, -0.07, 0.105, 0.105, 0.16, u_segs=14, v_rings=5, mat_idx=1, flip_z=True)

    # Protective wire cage: 2 crossed U-ribs + equatorial ring (reaches Z = -0.26)
    for rot_deg in (0.0, 90.0):
        rot = Matrix.Rotation(math.radians(rot_deg), 4, "Z")
        arc_pts: list[Vector] = []
        for i in range(9):
            theta = math.pi * (i / 8.0)
            px = math.cos(theta) * 0.128
            pz = -0.06 - math.sin(theta) * 0.195
            arc_pts.append(rot @ Vector((px, 0.0, pz)))
        _add_tube_arc(bm, arc_pts, radius=0.006, sides=5, mat_idx=0, cap_ends=False)

    # Equatorial guard ring at Z = -0.15
    ring_pts: list[Vector] = []
    for i in range(13):
        theta = 2.0 * math.pi * (i / 12.0)
        ring_pts.append(Vector((math.cos(theta) * 0.126, math.sin(theta) * 0.126, -0.15)))
    _add_tube_arc(bm, ring_pts, radius=0.006, sides=5, mat_idx=0, cap_ends=False)

    # Side conduit boss
    _add_cyl(bm, 0.14, 0.0, -0.025, 0.018, 0.02, segments=8, axis="X", mat_idx=2)

    obj = _finalize_bm_obj("ceiling_cage_lamp", bm, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj],
        category=CATEGORY,
        slug="ceiling_cage_lamp",
        tri_budget=800,
        collision_hint="BoxShape3D",
        layer="Layer 1 Environment",
    )


# ---------------------------------------------------------------------------
# 7. wall_bulkhead_lamp (0.22 x 0.14 x 0.30 m, cap 600 tris)
# ---------------------------------------------------------------------------


def build_wall_bulkhead_lamp() -> None:
    """Build wall_bulkhead_lamp: oval cast-iron caged wall sconce lamp for tunnels."""
    reset_scene()
    mats = [
        get_mat("rusted_steel"),      # 0: cast-iron oval housing & cage
        get_mat("galvanized_steel"),  # 1: oval glass diffuser dome
        get_mat("brass"),             # 2: conduit gland & screws
    ]

    bm = bmesh.new()

    # Oval base flange at back Y=0 extending toward -Y (X=0.22, Z=0.30)
    # Build oval cylinder by scaling a Z-scaled X/Z cylinder along Y
    xform_base = Matrix.Translation((0.0, -0.018, 0.0)) @ Matrix.Diagonal((0.11, 0.036, 0.15, 1.0)) @ Matrix.Rotation(math.pi * 0.5, 4, "X")
    ret = bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=14,
        radius1=1.0,
        radius2=1.0,
        depth=1.0,
        matrix=xform_base,
    )
    vset = set(ret["verts"])
    for f in bm.faces:
        if all(v in vset for v in f.verts):
            f.material_index = 0

    # Oval retaining bezel ring
    xform_ring = Matrix.Translation((0.0, -0.042, 0.0)) @ Matrix.Diagonal((0.095, 0.025, 0.132, 1.0)) @ Matrix.Rotation(math.pi * 0.5, 4, "X")
    ret_r = bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=14,
        radius1=1.0,
        radius2=1.0,
        depth=1.0,
        matrix=xform_ring,
    )
    vset_r = set(ret_r["verts"])
    for f in bm.faces:
        if all(v in vset_r for v in f.verts):
            f.material_index = 0

    # Oval dome lens protruding toward -Y (to Y = -0.125)
    # Use _add_dome along +Z then rotate -90 deg around X -> wait: build directly with oval points
    u_segs = 12
    v_rings = 4
    rings: list[list[bmesh.types.BMVert]] = []
    for r_i in range(v_rings):
        phi = (math.pi * 0.5) * (r_i / float(v_rings))
        cp = math.cos(phi)
        sp = math.sin(phi)
        ring: list[bmesh.types.BMVert] = []
        for u_i in range(u_segs):
            th = (2.0 * math.pi) * (u_i / float(u_segs))
            vx = 0.082 * cp * math.cos(th)
            vz = 0.118 * cp * math.sin(th)
            vy = -0.052 - 0.074 * sp
            ring.append(bm.verts.new((vx, vy, vz)))
        rings.append(ring)
    apex = bm.verts.new((0.0, -0.126, 0.0))
    for r_i in range(v_rings - 1):
        r0, r1 = rings[r_i], rings[r_i + 1]
        for u_i in range(u_segs):
            un = (u_i + 1) % u_segs
            f = bm.faces.new((r0[un], r0[u_i], r1[u_i], r1[un]))
            f.material_index = 1
    top_r = rings[-1]
    for u_i in range(u_segs):
        un = (u_i + 1) % u_segs
        f = bm.faces.new((top_r[un], top_r[u_i], apex))
        f.material_index = 1

    # Protective wire cage: 1 vertical + 2 horizontal ribs reaching Y = -0.14
    v_arc: list[Vector] = []
    for i in range(9):
        th = math.pi * (i / 8.0)
        v_arc.append(Vector((0.0, -0.045 - math.sin(th) * 0.090, math.cos(th) * 0.135)))
    _add_tube_arc(bm, v_arc, radius=0.005, sides=5, mat_idx=0, cap_ends=False)

    for hz in (-0.05, 0.05):
        h_arc: list[Vector] = []
        for i in range(7):
            th = math.pi * (i / 6.0)
            h_arc.append(Vector((math.cos(th) * 0.095, -0.045 - math.sin(th) * 0.085, hz)))
        _add_tube_arc(bm, h_arc, radius=0.005, sides=5, mat_idx=0, cap_ends=False)

    # Bottom conduit gland
    _add_cyl(bm, 0.0, -0.025, -0.145, 0.015, 0.02, segments=6, axis="Z", mat_idx=2)

    obj = _finalize_bm_obj("wall_bulkhead_lamp", bm, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj],
        category=CATEGORY,
        slug="wall_bulkhead_lamp",
        tri_budget=600,
        collision_hint="BoxShape3D",
        layer="Layer 1 Environment",
    )


# ---------------------------------------------------------------------------
# 8. wall_switch_outlet (0.16 x 0.08 x 0.24 m, cap 400 tris)
# ---------------------------------------------------------------------------


def build_wall_switch_outlet() -> None:
    """Build wall_switch_outlet: heavy bakelite/steel toggle switch + twin socket box."""
    reset_scene()
    mats = [
        get_mat("charcoal_plastic"),  # 0: bakelite switch/socket faceplates
        get_mat("painted_metal"),     # 1: cast-steel junction box
        get_mat("brass"),             # 2: toggle lever & socket sleeves
        get_mat("rusted_steel"),      # 3: conduit gland & mounting tabs
    ]

    bm = bmesh.new()

    # Main cast-steel junction box: X [-0.08, 0.08], Y [-0.055, 0.0], Z [-0.11, 0.11]
    _add_box(bm, 0.0, -0.0275, 0.0, 0.16, 0.055, 0.22, 1)

    # Top & bottom conduit glands (Z reaches -0.12 .. +0.12 = 0.24m)
    _add_cyl(bm, 0.0, -0.025, 0.115, 0.016, 0.01, segments=8, axis="Z", mat_idx=3)
    _add_cyl(bm, 0.0, -0.025, -0.115, 0.016, 0.01, segments=8, axis="Z", mat_idx=3)

    # Upper bakelite toggle switch plate (Z = +0.055)
    _add_box(bm, 0.0, -0.060, 0.055, 0.11, 0.012, 0.075, 0)
    # Protective guard ears flanking toggle
    for gx in (-0.032, 0.032):
        _add_box(bm, gx, -0.070, 0.055, 0.010, 0.016, 0.045, 1)
    # Heavy brass toggle lever (Y reaches -0.08)
    _add_cyl(bm, 0.0, -0.072, 0.060, 0.008, 0.018, segments=6, axis="Y", mat_idx=2)

    # Lower twin industrial socket faceplate (Z = -0.050)
    _add_box(bm, 0.0, -0.060, -0.050, 0.12, 0.012, 0.082, 0)
    # Twin circular socket bosses
    for sx in (-0.028, 0.028):
        _add_cyl(bm, sx, -0.068, -0.050, 0.022, 0.012, segments=10, axis="Y", mat_idx=0)
        _add_cyl(bm, sx, -0.074, -0.050, 0.006, 0.004, segments=6, axis="Y", mat_idx=2)

    obj = _finalize_bm_obj("wall_switch_outlet", bm, mats, bevel_offset=0.0)

    finalize_and_export(
        [obj],
        category=CATEGORY,
        slug="wall_switch_outlet",
        tri_budget=400,
        collision_hint="BoxShape3D",
        layer="Layer 3 Interactive",
    )


def main() -> None:
    """Build and export all 8 Subway Kit electrical & machinery equipment assets."""
    build_control_panel_tall()
    build_electrical_panel_wall()
    build_electrical_panel_open()
    build_diesel_generator_hero()
    build_industrial_water_pump()
    build_ceiling_cage_lamp()
    build_wall_bulkhead_lamp()
    build_wall_switch_outlet()
    print("[SubwayKit] All 8 electrical_equipment assets built and exported successfully.")


if __name__ == "__main__":
    main()
