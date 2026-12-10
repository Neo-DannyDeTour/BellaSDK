"""Clean-room procedural Blender 5.3 builder for Subway Tunnels pipes, vents, and cisterns."""

from __future__ import annotations

import math
from pathlib import Path
import sys
import bmesh
import bpy
from mathutils import Matrix, Vector

KIT_DIR: Path = Path(__file__).resolve().parent
if str(KIT_DIR) not in sys.path:
    sys.path.insert(0, str(KIT_DIR))

from subway_common import (  # noqa: E402
    bevel_sharp_edges,
    finalize_and_export,
    get_mat,
    reset_scene,
    set_smooth_by_angle,
)

CATEGORY: str = "pipes_vent"
LAYER_ENV: str = "Layer 1 Environment"
LAYER_INTERACTIVE: str = "Layer 3 Interactive"
COLL_BOX: str = "BoxShape3D"
COLL_CONCAVE: str = "ConcavePolygonShape3D"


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
    center: tuple[float, float, float],
    size: tuple[float, float, float],
    rot_euler: tuple[float, float, float],
    mat_idx: int = 0,
) -> list[bmesh.types.BMFace]:
    """Create an oriented box in bm at center with Euler rotation (radians)."""
    rot = (
        Matrix.Rotation(rot_euler[2], 4, "Z")
        @ Matrix.Rotation(rot_euler[1], 4, "Y")
        @ Matrix.Rotation(rot_euler[0], 4, "X")
    )
    mat = Matrix.Translation(center) @ rot @ Matrix.Diagonal((size[0], size[1], size[2], 1.0))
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


def _add_hollow_cyl(
    bm: bmesh.types.BMesh,
    cx: float,
    cy: float,
    cz: float,
    r_outer: float,
    r_inner: float,
    depth: float,
    segments: int = 24,
    axis: str = "Y",
    mat_idx: int = 0,
) -> None:
    """Create a hollow cylindrical ring/shroud aligned to X, Y, or Z."""
    if axis == "X":
        rot = Matrix.Rotation(math.pi * 0.5, 4, "Y")
    elif axis == "Y":
        rot = Matrix.Rotation(math.pi * 0.5, 4, "X")
    else:
        rot = Matrix.Identity(4)
    xform = Matrix.Translation((cx, cy, cz)) @ rot
    hz = depth * 0.5

    outer_bot: list[bmesh.types.BMVert] = []
    outer_top: list[bmesh.types.BMVert] = []
    inner_bot: list[bmesh.types.BMVert] = []
    inner_top: list[bmesh.types.BMVert] = []

    for i in range(segments):
        ang = 2.0 * math.pi * i / segments
        ca, sa = math.cos(ang), math.sin(ang)
        outer_bot.append(bm.verts.new(xform @ Vector((r_outer * ca, r_outer * sa, -hz))))
        outer_top.append(bm.verts.new(xform @ Vector((r_outer * ca, r_outer * sa, hz))))
        inner_bot.append(bm.verts.new(xform @ Vector((r_inner * ca, r_inner * sa, -hz))))
        inner_top.append(bm.verts.new(xform @ Vector((r_inner * ca, r_inner * sa, hz))))

    for i in range(segments):
        ni = (i + 1) % segments
        for quad in (
            (outer_bot[i], outer_bot[ni], outer_top[ni], outer_top[i]),
            (inner_top[i], inner_top[ni], inner_bot[ni], inner_bot[i]),
            (outer_top[i], outer_top[ni], inner_top[ni], inner_top[i]),
            (inner_bot[i], inner_bot[ni], outer_bot[ni], outer_bot[i]),
        ):
            f = bm.faces.new(quad)
            f.material_index = mat_idx


def _add_torus_ring(
    bm: bmesh.types.BMesh,
    cx: float,
    cy: float,
    cz: float,
    major_r: float,
    minor_r: float,
    major_segs: int = 16,
    minor_segs: int = 6,
    axis: str = "Z",
    mat_idx: int = 0,
) -> None:
    """Create a low-poly torus ring (e.g. handwheel rim) aligned to X, Y, or Z."""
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
        ni = (i + 1) % major_segs
        for j in range(minor_segs):
            nj = (j + 1) % minor_segs
            f = bm.faces.new((rings[i][j], rings[ni][j], rings[ni][nj], rings[i][nj]))
            f.material_index = mat_idx


def _add_flange_bolts(
    bm: bmesh.types.BMesh,
    cx: float,
    cy: float,
    cz: float,
    bolt_ring_r: float,
    bolt_r: float,
    bolt_depth: float,
    count: int = 4,
    axis: str = "Y",
    mat_idx: int = 1,
) -> None:
    """Place hex bolts evenly around a circular pipe flange."""
    for i in range(count):
        ang = 2.0 * math.pi * (i + 0.5) / count
        u = bolt_ring_r * math.cos(ang)
        v = bolt_ring_r * math.sin(ang)
        if axis == "Y":
            bx, by, bz = cx + u, cy, cz + v
        elif axis == "X":
            bx, by, bz = cx, cy + u, cz + v
        else:
            bx, by, bz = cx + u, cy + v, cz
        _add_cyl(bm, bx, by, bz, bolt_r, bolt_depth, segments=6, axis=axis, mat_idx=mat_idx)


def _add_swept_arc_tube(
    bm: bmesh.types.BMesh,
    center_xy: tuple[float, float],
    bend_radius: float,
    tube_radius: float,
    theta_start: float,
    theta_end: float,
    arc_segs: int = 8,
    radial_segs: int = 12,
    mat_idx: int = 0,
) -> None:
    """Sweep a circular cross-section along a horizontal XY arc at Z=0."""
    ox, oy = center_xy
    rings: list[list[bmesh.types.BMVert]] = []
    for i in range(arc_segs + 1):
        t = float(i) / float(arc_segs)
        theta = theta_start + (theta_end - theta_start) * t
        ct, st = math.cos(theta), math.sin(theta)
        px = ox + bend_radius * ct
        py = oy + bend_radius * st
        ring: list[bmesh.types.BMVert] = []
        for j in range(radial_segs):
            phi = 2.0 * math.pi * j / radial_segs
            cp, sp = math.cos(phi), math.sin(phi)
            vx = px + tube_radius * cp * ct
            vy = py + tube_radius * cp * st
            vz = tube_radius * sp
            ring.append(bm.verts.new((vx, vy, vz)))
        rings.append(ring)

    for i in range(arc_segs):
        for j in range(radial_segs):
            nj = (j + 1) % radial_segs
            f = bm.faces.new((rings[i][j], rings[i + 1][j], rings[i + 1][nj], rings[i][nj]))
            f.material_index = mat_idx


def _add_swept_arc_rect(
    bm: bmesh.types.BMesh,
    center_xy: tuple[float, float],
    bend_radius: float,
    half_w: float,
    half_h: float,
    theta_start: float,
    theta_end: float,
    arc_segs: int = 6,
    mat_idx: int = 0,
) -> None:
    """Sweep a rectangular duct profile along a horizontal XY arc at Z=0."""
    ox, oy = center_xy
    profile = [
        (-half_w, -half_h),
        (half_w, -half_h),
        (half_w, half_h),
        (-half_w, half_h),
    ]
    rings: list[list[bmesh.types.BMVert]] = []
    for i in range(arc_segs + 1):
        t = float(i) / float(arc_segs)
        theta = theta_start + (theta_end - theta_start) * t
        ct, st = math.cos(theta), math.sin(theta)
        px = ox + bend_radius * ct
        py = oy + bend_radius * st
        ring: list[bmesh.types.BMVert] = []
        for rw, rz in profile:
            ring.append(bm.verts.new((px + rw * ct, py + rw * st, rz)))
        rings.append(ring)

    for i in range(arc_segs):
        for j in range(4):
            nj = (j + 1) % 4
            f = bm.faces.new((rings[i][j], rings[i + 1][j], rings[i + 1][nj], rings[i][nj]))
            f.material_index = mat_idx


def _finalize_bm_obj(
    name: str,
    bm: bmesh.types.BMesh,
    mats: list[bpy.types.Material],
    bevel_offset: float = 0.0,
    smooth_angle: float = 38.0,
) -> bpy.types.Object:
    """Convert BMesh into a Blender object with materials, bevel, normals, and EdgeSplit."""
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if bevel_offset > 0.0:
        bevel_sharp_edges(bm, offset=bevel_offset, angle_deg=35.0)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    for m in mats:
        obj.data.materials.append(m)
    set_smooth_by_angle(obj, angle_deg=smooth_angle)
    return obj


# ---------------------------------------------------------------------------
# 1. pipe_straight_2m (0.24 x 2.00 x 0.24 m, cap 600 tris)
# ---------------------------------------------------------------------------
def build_pipe_straight_2m() -> None:
    """Build and export pipe_straight_2m (0.24x2.00x0.24m flanged industrial pipe)."""
    reset_scene()
    mats = [get_mat("painted_metal"), get_mat("rusted_steel")]
    bm = bmesh.new()

    _add_cyl(bm, 0.0, 0.0, 0.0, radius=0.085, depth=1.96, segments=12, axis="Y", mat_idx=0)
    _add_cyl(bm, 0.0, 0.0, 0.0, radius=0.095, depth=0.04, segments=12, axis="Y", mat_idx=1)
    for sy in (-0.985, 0.985):
        _add_cyl(bm, 0.0, sy, 0.0, radius=0.12, depth=0.03, segments=12, axis="Y", mat_idx=1)
        _add_flange_bolts(bm, 0.0, sy, 0.0, 0.102, 0.011, 0.030, count=4, axis="Y", mat_idx=1)

    obj = _finalize_bm_obj("pipe_straight_2m", bm, mats)
    finalize_and_export(
        [obj],
        category=CATEGORY,
        slug="pipe_straight_2m",
        tri_budget=600,
        collision_hint=COLL_BOX,
        layer=LAYER_ENV,
    )


# ---------------------------------------------------------------------------
# 2. pipe_elbow_90 (0.60 x 0.60 x 0.24 m, cap 800 tris)
# ---------------------------------------------------------------------------
def build_pipe_elbow_90() -> None:
    """Build and export pipe_elbow_90 (0.60x0.60x0.24m 90-degree flanged bend)."""
    reset_scene()
    mats = [get_mat("painted_metal"), get_mat("rusted_steel")]
    bm = bmesh.new()

    # Arc from (0.0, -0.465, 0.0) turning +Y -> +X to (0.465, 0.0, 0.0)
    _add_swept_arc_tube(
        bm,
        center_xy=(0.465, -0.465),
        bend_radius=0.465,
        tube_radius=0.085,
        theta_start=math.pi,
        theta_end=math.pi * 0.5,
        arc_segs=8,
        radial_segs=12,
        mat_idx=0,
    )
    # Center weld collar at 45 deg
    ang45 = 0.75 * math.pi
    cx45 = 0.465 + 0.465 * math.cos(ang45)
    cy45 = -0.465 + 0.465 * math.sin(ang45)
    _add_rot_box(bm, (cx45, cy45, 0.0), (0.19, 0.035, 0.19), (0.0, 0.0, -math.pi * 0.25), mat_idx=1)

    # Port 1 flange at Y = -0.465 (outer face -0.48)
    _add_cyl(bm, 0.0, -0.465, 0.0, radius=0.12, depth=0.03, segments=12, axis="Y", mat_idx=1)
    _add_flange_bolts(bm, 0.0, -0.465, 0.0, 0.102, 0.011, 0.030, count=4, axis="Y", mat_idx=1)

    # Port 2 flange at X = +0.465 (outer face +0.48)
    _add_cyl(bm, 0.465, 0.0, 0.0, radius=0.12, depth=0.03, segments=12, axis="X", mat_idx=1)
    _add_flange_bolts(bm, 0.465, 0.0, 0.0, 0.102, 0.011, 0.030, count=4, axis="X", mat_idx=1)

    obj = _finalize_bm_obj("pipe_elbow_90", bm, mats)
    finalize_and_export(
        [obj],
        category=CATEGORY,
        slug="pipe_elbow_90",
        tri_budget=800,
        collision_hint=COLL_BOX,
        layer=LAYER_ENV,
    )


# ---------------------------------------------------------------------------
# 3. pipe_t_junction (0.80 x 0.60 x 0.24 m, cap 900 tris)
# ---------------------------------------------------------------------------
def build_pipe_t_junction() -> None:
    """Build and export pipe_t_junction (0.80x0.60x0.24m flanged 3-way T-junction)."""
    reset_scene()
    mats = [get_mat("painted_metal"), get_mat("rusted_steel")]
    bm = bmesh.new()

    # Main run along X: [-0.40, +0.40]
    _add_cyl(bm, 0.0, 0.0, 0.0, radius=0.085, depth=0.76, segments=12, axis="X", mat_idx=0)
    # Branch along +Y: [0.0, +0.48]
    _add_cyl(bm, 0.0, 0.23, 0.0, radius=0.085, depth=0.46, segments=12, axis="Y", mat_idx=0)
    # Reinforced T-casting collar at origin
    _add_cyl(bm, 0.0, 0.0, 0.0, radius=0.105, depth=0.22, segments=12, axis="X", mat_idx=1)

    for sx in (-0.385, 0.385):
        _add_cyl(bm, sx, 0.0, 0.0, radius=0.12, depth=0.03, segments=12, axis="X", mat_idx=1)
        _add_flange_bolts(bm, sx, 0.0, 0.0, 0.102, 0.011, 0.030, count=4, axis="X", mat_idx=1)

    _add_cyl(bm, 0.0, 0.465, 0.0, radius=0.12, depth=0.03, segments=12, axis="Y", mat_idx=1)
    _add_flange_bolts(bm, 0.0, 0.465, 0.0, 0.102, 0.011, 0.030, count=4, axis="Y", mat_idx=1)

    obj = _finalize_bm_obj("pipe_t_junction", bm, mats)
    finalize_and_export(
        [obj],
        category=CATEGORY,
        slug="pipe_t_junction",
        tri_budget=900,
        collision_hint=COLL_BOX,
        layer=LAYER_ENV,
    )


# ---------------------------------------------------------------------------
# 4. pipe_valve_gate (0.42 x 0.50 x 0.52 m, cap 1400 tris, Layer 3 Interactive)
# ---------------------------------------------------------------------------
def build_pipe_valve_gate() -> None:
    """Build and export pipe_valve_gate (0.42x0.50x0.52m cast-iron gate valve + red handwheel)."""
    reset_scene()
    mats = [get_mat("rusted_steel"), get_mat("painted_metal"), get_mat("red_enamel")]
    bm = bmesh.new()

    # Pipe spool along Y: [-0.25, +0.25]
    _add_cyl(bm, 0.0, 0.0, 0.0, radius=0.085, depth=0.46, segments=12, axis="Y", mat_idx=1)
    for sy in (-0.235, 0.235):
        _add_cyl(bm, 0.0, sy, 0.0, radius=0.12, depth=0.03, segments=12, axis="Y", mat_idx=0)
        _add_flange_bolts(bm, 0.0, sy, 0.0, 0.102, 0.011, 0.030, count=4, axis="Y", mat_idx=0)

    # Central cast-iron gate housing + bottom drain boss (Z min = -0.14)
    _add_cyl(bm, 0.0, 0.0, 0.04, radius=0.108, depth=0.28, segments=12, axis="Z", mat_idx=0)
    _add_cyl(bm, 0.0, 0.0, -0.12, radius=0.045, depth=0.04, segments=8, axis="Z", mat_idx=0)
    _add_box(bm, 0.0, 0.0, 0.19, 0.18, 0.18, 0.03, mat_idx=0)
    # Bonnet neck + packing gland
    _add_cyl(bm, 0.0, 0.0, 0.265, radius=0.042, depth=0.12, segments=10, axis="Z", mat_idx=0)
    _add_cyl(bm, 0.0, 0.0, 0.34, radius=0.022, depth=0.06, segments=8, axis="Z", mat_idx=1)

    # Red spoked handwheel at Z = 0.36, outer radius 0.21 (X = 0.42m), top nut Z = 0.38
    _add_torus_ring(
        bm,
        0.0,
        0.0,
        0.355,
        major_r=0.194,
        minor_r=0.016,
        major_segs=16,
        minor_segs=6,
        axis="Z",
        mat_idx=2,
    )
    _add_box(bm, 0.0, 0.0, 0.355, 0.38, 0.022, 0.022, mat_idx=2)
    _add_box(bm, 0.0, 0.0, 0.355, 0.022, 0.38, 0.022, mat_idx=2)
    _add_cyl(bm, 0.0, 0.0, 0.365, radius=0.036, depth=0.03, segments=8, axis="Z", mat_idx=2)

    obj = _finalize_bm_obj("pipe_valve_gate", bm, mats)
    finalize_and_export(
        [obj],
        category=CATEGORY,
        slug="pipe_valve_gate",
        tri_budget=1400,
        collision_hint=COLL_BOX,
        layer=LAYER_INTERACTIVE,
    )


# ---------------------------------------------------------------------------
# 5. pipe_main_duct_6m (0.50 x 6.00 x 0.50 m, cap 1200 tris)
# ---------------------------------------------------------------------------
def build_pipe_main_duct_6m() -> None:
    """Build and export pipe_main_duct_6m (0.50x6.00x0.50m heavy tunnel main conduit)."""
    reset_scene()
    mats = [get_mat("painted_metal"), get_mat("rusted_steel"), get_mat("conduit_metal")]
    bm = bmesh.new()

    _add_cyl(bm, 0.0, 0.0, 0.0, radius=0.19, depth=5.94, segments=16, axis="Y", mat_idx=0)

    # End flanges (radius 0.25 -> 0.50m)
    for sy in (-2.975, 2.975):
        _add_cyl(bm, 0.0, sy, 0.0, radius=0.25, depth=0.05, segments=16, axis="Y", mat_idx=1)
        _add_flange_bolts(bm, 0.0, sy, 0.0, 0.22, 0.015, 0.050, count=6, axis="Y", mat_idx=1)

    # Intermediate flanged couplings
    for sy in (-1.0, 1.0):
        _add_cyl(bm, 0.0, sy, 0.0, radius=0.235, depth=0.05, segments=16, axis="Y", mat_idx=1)

    # 3 heavy saddle clamp brackets (top/bottom span [-0.25, +0.25])
    for sy in (-2.0, 0.0, 2.0):
        _add_cyl(bm, 0.0, sy, 0.0, radius=0.215, depth=0.08, segments=16, axis="Y", mat_idx=2)
        _add_box(bm, 0.0, sy, -0.225, 0.46, 0.12, 0.05, mat_idx=2)
        _add_box(bm, -0.21, sy, -0.11, 0.04, 0.10, 0.22, mat_idx=2)
        _add_box(bm, 0.21, sy, -0.11, 0.04, 0.10, 0.22, mat_idx=2)

    obj = _finalize_bm_obj("pipe_main_duct_6m", bm, mats)
    finalize_and_export(
        [obj],
        category=CATEGORY,
        slug="pipe_main_duct_6m",
        tri_budget=1200,
        collision_hint=COLL_BOX,
        layer=LAYER_ENV,
    )


# ---------------------------------------------------------------------------
# 6. vent_duct_straight_2m (0.80 x 2.00 x 0.60 m, cap 600 tris)
# ---------------------------------------------------------------------------
def build_vent_duct_straight_2m() -> None:
    """Build and export vent_duct_straight_2m (0.80x2.00x0.60m galvanized rectangular HVAC duct)."""
    reset_scene()
    mats = [get_mat("galvanized_steel"), get_mat("conduit_metal")]
    bm = bmesh.new()

    # Main rectangular body (0.74 x 1.94 x 0.54)
    _add_box(bm, 0.0, 0.0, 0.0, 0.74, 1.94, 0.54, mat_idx=0)
    # Center stiffening seam rib
    _add_box(bm, 0.0, 0.0, 0.0, 0.77, 0.03, 0.57, mat_idx=1)

    # Folded seam end flanges (0.80 x 0.03 x 0.60)
    for sy in (-0.985, 0.985):
        _add_box(bm, 0.0, sy, 0.0, 0.80, 0.03, 0.60, mat_idx=1)
        for sx in (-0.37, 0.37):
            for sz in (-0.27, 0.27):
                _add_cyl(bm, sx, sy, sz, 0.012, 0.030, segments=6, axis="Y", mat_idx=1)

    obj = _finalize_bm_obj("vent_duct_straight_2m", bm, mats)
    finalize_and_export(
        [obj],
        category=CATEGORY,
        slug="vent_duct_straight_2m",
        tri_budget=600,
        collision_hint=COLL_BOX,
        layer=LAYER_ENV,
    )


# ---------------------------------------------------------------------------
# 7. vent_duct_elbow_90 (1.20 x 1.20 x 0.60 m, cap 800 tris)
# ---------------------------------------------------------------------------
def build_vent_duct_elbow_90() -> None:
    """Build and export vent_duct_elbow_90 (1.20x1.20x0.60m 90-degree sheet-metal duct elbow)."""
    reset_scene()
    mats = [get_mat("galvanized_steel"), get_mat("conduit_metal")]
    bm = bmesh.new()

    # Swept elbow from (0.0, -0.785, 0.0) to (0.785, 0.0, 0.0)
    _add_swept_arc_rect(
        bm,
        center_xy=(0.785, -0.785),
        bend_radius=0.785,
        half_w=0.37,
        half_h=0.27,
        theta_start=math.pi,
        theta_end=math.pi * 0.5,
        arc_segs=6,
        mat_idx=0,
    )

    # Mid-elbow diagonal standing seam rib at 45 deg
    ang45 = 0.75 * math.pi
    cx45 = 0.785 + 0.785 * math.cos(ang45)
    cy45 = -0.785 + 0.785 * math.sin(ang45)
    _add_rot_box(bm, (cx45, cy45, 0.0), (0.77, 0.03, 0.57), (0.0, 0.0, -math.pi * 0.25), mat_idx=1)

    # Port 1 flange at Y = -0.785 (outer face -0.80, X in [-0.40, +0.40])
    _add_box(bm, 0.0, -0.785, 0.0, 0.80, 0.03, 0.60, mat_idx=1)
    # Port 2 flange at X = +0.785 (outer face +0.80, Y in [-0.40, +0.40])
    _add_box(bm, 0.785, 0.0, 0.0, 0.03, 0.80, 0.60, mat_idx=1)

    obj = _finalize_bm_obj("vent_duct_elbow_90", bm, mats)
    finalize_and_export(
        [obj],
        category=CATEGORY,
        slug="vent_duct_elbow_90",
        tri_budget=800,
        collision_hint=COLL_BOX,
        layer=LAYER_ENV,
    )


# ---------------------------------------------------------------------------
# 8. vent_tunnel_fan_unit (2.40 x 1.60 x 2.40 m, cap 3000 tris)
# ---------------------------------------------------------------------------
def build_vent_tunnel_fan_unit() -> None:
    """Build and export vent_tunnel_fan_unit (2.40x1.60x2.40m circular exhaust fan + grate)."""
    reset_scene()
    mats = [
        get_mat("painted_metal"),
        get_mat("rusted_steel"),
        get_mat("red_enamel"),
        get_mat("lattice_grate"),
    ]
    bm = bmesh.new()

    # Cylindrical outer shroud along Y: [-0.80, +0.80]
    _add_hollow_cyl(bm, 0.0, 0.0, 0.0, r_outer=1.12, r_inner=1.02, depth=1.50, segments=24, axis="Y", mat_idx=0)

    # Front & rear bolted flange rings (r_outer = 1.20 -> 2.40m)
    for sy in (-0.775, 0.775):
        _add_hollow_cyl(bm, 0.0, sy, 0.0, r_outer=1.20, r_inner=1.02, depth=0.05, segments=24, axis="Y", mat_idx=1)
        _add_flange_bolts(bm, 0.0, sy, 0.0, 1.15, 0.018, 0.050, count=12, axis="Y", mat_idx=1)

    # Bottom mounting skid feet (Z bottom = -1.20)
    for sx in (-0.75, 0.75):
        _add_box(bm, sx, 0.0, -1.14, 0.22, 1.48, 0.12, mat_idx=1)
        _add_box(bm, sx, 0.0, -1.02, 0.14, 1.30, 0.14, mat_idx=1)

    # Central motor nacelle & 4 stator struts
    _add_cyl(bm, 0.0, 0.10, 0.0, radius=0.28, depth=0.72, segments=14, axis="Y", mat_idx=1)
    _add_cyl(bm, 0.0, -0.32, 0.0, radius=0.22, depth=0.14, segments=12, axis="Y", mat_idx=2)
    for i in range(4):
        ang = i * math.pi * 0.5 + math.pi * 0.25
        cx = 0.65 * math.cos(ang)
        cz = 0.65 * math.sin(ang)
        _add_rot_box(bm, (cx, 0.18, cz), (0.76, 0.10, 0.05), (0.0, -ang, 0.0), mat_idx=1)

    # 6-blade pitched impeller
    for i in range(6):
        ang = 2.0 * math.pi * i / 6.0
        cx = 0.62 * math.cos(ang)
        cz = 0.62 * math.sin(ang)
        _add_rot_box(
            bm,
            (cx, -0.18, cz),
            (0.68, 0.22, 0.025),
            (0.52, -ang, 0.0),
            mat_idx=2,
        )

    # Intake protective lattice grate at Y = -0.74
    for ring_r in (0.42, 0.76):
        _add_hollow_cyl(bm, 0.0, -0.74, 0.0, r_outer=ring_r + 0.015, r_inner=ring_r - 0.015, depth=0.025, segments=16, axis="Y", mat_idx=3)
    for i in range(6):
        ang = 2.0 * math.pi * i / 6.0
        cx = 0.51 * math.cos(ang)
        cz = 0.51 * math.sin(ang)
        _add_rot_box(bm, (cx, -0.74, cz), (1.02, 0.02, 0.02), (0.0, -ang, 0.0), mat_idx=3)

    obj = _finalize_bm_obj("vent_tunnel_fan_unit", bm, mats)
    finalize_and_export(
        [obj],
        category=CATEGORY,
        slug="vent_tunnel_fan_unit",
        tri_budget=3000,
        collision_hint=COLL_BOX,
        layer=LAYER_ENV,
    )


# ---------------------------------------------------------------------------
# 9. cistern_tank_industrial (3.00 x 6.00 x 3.20 m, cap 3500 tris, Concave)
# ---------------------------------------------------------------------------
def build_cistern_tank_industrial() -> None:
    """Build and export cistern_tank_industrial (3.00x6.00x3.20m riveted cistern + cradles + ladder)."""
    reset_scene()
    mats = [
        get_mat("rusted_steel"),
        get_mat("painted_metal"),
        get_mat("red_enamel"),
        get_mat("conduit_metal"),
    ]
    bm = bmesh.new()

    # Tank barrel along Y: radius 1.42 (dia 2.84), center Z = 1.62 (top 3.04, bottom 0.20)
    tank_z = 1.62
    tank_r = 1.42
    _add_cyl(bm, 0.0, 0.0, tank_z, radius=tank_r, depth=5.20, segments=20, axis="Y", mat_idx=0)

    # Tapered/stepped end caps reaching Y = -3.00 and +3.00
    for sign in (-1.0, 1.0):
        _add_cyl(bm, 0.0, sign * 2.72, tank_z, radius=1.28, depth=0.24, segments=20, axis="Y", mat_idx=0)
        _add_cyl(bm, 0.0, sign * 2.92, tank_z, radius=1.02, depth=0.16, segments=18, axis="Y", mat_idx=0)
        # End inspection port flange
        _add_cyl(bm, 0.0, sign * 2.98, tank_z, radius=0.24, depth=0.04, segments=12, axis="Y", mat_idx=1)

    # Circumferential riveted seam bands
    for sy in (-1.75, 0.0, 1.75):
        _add_cyl(bm, 0.0, sy, tank_z, radius=1.445, depth=0.09, segments=20, axis="Y", mat_idx=1)
        _add_flange_bolts(bm, 0.0, sy, tank_z, 1.445, 0.018, 0.04, count=12, axis="Y", mat_idx=0)

    # 3 heavy steel saddle cradles (base X = 3.00m, Z = 0.0)
    for sy in (-2.0, 0.0, 2.0):
        _add_box(bm, 0.0, sy, 0.06, 3.00, 0.36, 0.12, mat_idx=1)
        _add_box(bm, 0.0, sy, 0.42, 2.68, 0.28, 0.60, mat_idx=1)
        for sx in (-1.18, 1.18):
            _add_box(bm, sx, sy, 0.90, 0.32, 0.28, 0.56, mat_idx=1)

    # Top manway hatch at Y = 0.80, top reaching Z = 3.20
    _add_cyl(bm, 0.0, 0.80, 3.06, radius=0.38, depth=0.14, segments=14, axis="Z", mat_idx=1)
    _add_cyl(bm, 0.0, 0.80, 3.15, radius=0.41, depth=0.04, segments=14, axis="Z", mat_idx=1)
    _add_torus_ring(bm, 0.0, 0.80, 3.185, major_r=0.14, minor_r=0.015, major_segs=12, minor_segs=6, axis="Z", mat_idx=2)
    _add_box(bm, 0.0, 0.80, 3.185, 0.26, 0.02, 0.02, mat_idx=2)

    # Top vent pipe nozzle at Y = -1.00
    _add_cyl(bm, 0.0, -1.00, 3.08, radius=0.09, depth=0.16, segments=10, axis="Z", mat_idx=1)
    _add_cyl(bm, 0.0, -1.00, 3.16, radius=0.14, depth=0.03, segments=10, axis="Z", mat_idx=1)

    # Side access ladder on +X side (X = 1.46, Y = 0.80)
    for ly in (0.58, 1.02):
        _add_box(bm, 1.47, ly, 1.56, 0.04, 0.04, 3.00, mat_idx=3)
    for idx in range(9):
        lz = 0.28 + idx * 0.32
        _add_cyl(bm, 1.47, 0.80, lz, radius=0.015, depth=0.44, segments=6, axis="Y", mat_idx=3)

    obj = _finalize_bm_obj("cistern_tank_industrial", bm, mats)
    finalize_and_export(
        [obj],
        category=CATEGORY,
        slug="cistern_tank_industrial",
        tri_budget=3500,
        collision_hint=COLL_CONCAVE,
        layer=LAYER_ENV,
    )


def main() -> None:
    """Build and export all 9 Subway Kit pipes, vents, and cistern assets."""
    build_pipe_straight_2m()
    build_pipe_elbow_90()
    build_pipe_t_junction()
    build_pipe_valve_gate()
    build_pipe_main_duct_6m()
    build_vent_duct_straight_2m()
    build_vent_duct_elbow_90()
    build_vent_tunnel_fan_unit()
    build_cistern_tank_industrial()
    print("[SubwayKit] All 9 pipes_vent assets built and exported successfully.")


if __name__ == "__main__":
    main()
