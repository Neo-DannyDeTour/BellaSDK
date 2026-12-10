"""Procedural Blender 5.3 builder for Subway Tunnels kit wood crates & workshop props."""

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
    width: float,
    thickness: float,
    normal_axis: str = "X",
    mat_idx: int = 0,
) -> list[bmesh.types.BMFace]:
    """Create a beam box spanning from p0 to p1 with thickness along normal_axis."""
    delta = p1 - p0
    length = delta.length
    mid = (p0 + p1) * 0.5
    if normal_axis == "X":
        angle = math.atan2(delta.z, delta.y)
        rot = Matrix.Rotation(angle, 4, "X")
        scale = (thickness, length, width, 1.0)
    elif normal_axis == "Y":
        angle = math.atan2(delta.z, delta.x)
        rot = Matrix.Rotation(-angle, 4, "Y")
        scale = (length, thickness, width, 1.0)
    else:
        angle = math.atan2(delta.y, delta.x)
        rot = Matrix.Rotation(angle, 4, "Z")
        scale = (length, width, thickness, 1.0)
    mat = Matrix.Translation(mid) @ rot @ Matrix.Diagonal(scale)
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


def _add_torus_ring(
    bm: bmesh.types.BMesh,
    cx: float,
    cy: float,
    cz: float,
    major_r: float,
    minor_r: float,
    major_segs: int = 12,
    minor_segs: int = 6,
    axis: str = "Z",
    mat_idx: int = 0,
) -> None:
    """Create a low-poly torus ring aligned to X, Y, or Z."""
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
            f = bm.faces.new(
                (
                    rings[i][j],
                    rings[i_next][j],
                    rings[i_next][j_next],
                    rings[i][j_next],
                )
            )
            f.material_index = mat_idx


def _add_frustum_box(
    bm: bmesh.types.BMesh,
    cx: float,
    cy: float,
    z0: float,
    z1: float,
    sx0: float,
    sy0: float,
    sx1: float,
    sy1: float,
    mat_idx: int = 0,
) -> list[bmesh.types.BMFace]:
    """Create a tapered rectangular frustum from z0 (sx0, sy0) to z1 (sx1, sy1)."""
    hx0, hy0 = sx0 * 0.5, sy0 * 0.5
    hx1, hy1 = sx1 * 0.5, sy1 * 0.5
    b0 = bm.verts.new((cx - hx0, cy - hy0, z0))
    b1 = bm.verts.new((cx + hx0, cy - hy0, z0))
    b2 = bm.verts.new((cx + hx0, cy + hy0, z0))
    b3 = bm.verts.new((cx - hx0, cy + hy0, z0))
    t0 = bm.verts.new((cx - hx1, cy - hy1, z1))
    t1 = bm.verts.new((cx + hx1, cy - hy1, z1))
    t2 = bm.verts.new((cx + hx1, cy + hy1, z1))
    t3 = bm.verts.new((cx - hx1, cy + hy1, z1))
    faces = [
        bm.faces.new((b0, b3, b2, b1)),
        bm.faces.new((t0, t1, t2, t3)),
        bm.faces.new((b0, b1, t1, t0)),
        bm.faces.new((b1, b2, t2, t1)),
        bm.faces.new((b2, b3, t3, t2)),
        bm.faces.new((b3, b0, t0, t3)),
    ]
    for f in faces:
        f.material_index = mat_idx
    return faces


def _add_revolved_profile(
    bm: bmesh.types.BMesh,
    profile: list[tuple[float, float]],
    segments: int = 16,
    cap_bottom: bool = True,
    cap_top: bool = True,
    mat_idx: int = 0,
) -> None:
    """Revolve a list of (radius, z) points around the Z axis."""
    rings: list[list[bmesh.types.BMVert]] = []
    for r, z in profile:
        ring: list[bmesh.types.BMVert] = []
        for i in range(segments):
            ang = 2.0 * math.pi * i / segments
            ring.append(bm.verts.new((r * math.cos(ang), r * math.sin(ang), z)))
        rings.append(ring)

    for k in range(len(rings) - 1):
        r0 = rings[k]
        r1 = rings[k + 1]
        for i in range(segments):
            inext = (i + 1) % segments
            f = bm.faces.new((r0[i], r0[inext], r1[inext], r1[i]))
            f.material_index = mat_idx

    if cap_bottom and rings:
        f_bot = bm.faces.new(list(reversed(rings[0])))
        f_bot.material_index = mat_idx
    if cap_top and rings:
        f_top = bm.faces.new(rings[-1])
        f_top.material_index = mat_idx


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
# 1. wood_crate_large (0.80 x 0.80 x 0.80 m, cap 600 tris)
# ---------------------------------------------------------------------------
def build_wood_crate_large() -> None:
    """Build braced industrial slatted shipping crate with corner battens."""
    reset_scene()
    bm = bmesh.new()
    # Materials: 0=crate_wood, 1=dark_wood, 2=rusted_steel
    mats = [get_mat("crate_wood"), get_mat("dark_wood"), get_mat("rusted_steel")]

    w = 0.80
    hw = w * 0.5  # 0.40
    skid_h = 0.03
    batten_t = 0.035
    batten_w = 0.075
    slat_t = 0.018

    # Inner recessed core box (inset by batten_t)
    core_w = w - 2.0 * batten_t
    core_h = w - skid_h - 2.0 * batten_t
    _add_box(bm, 0.0, 0.0, skid_h + batten_t + core_h * 0.5, core_w, core_w, core_h, mat_idx=0)

    # Bottom forklift skids (2 runners along Y)
    for sx in (-1.0, 1.0):
        _add_box(bm, sx * (hw - 0.09), 0.0, skid_h * 0.5, 0.09, w, skid_h, mat_idx=1)

    # 4 vertical corner battens (defining outer X/Y = +/- 0.40)
    post_h = w - skid_h
    post_cz = skid_h + post_h * 0.5
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            _add_box(
                bm,
                sx * (hw - batten_w * 0.5),
                sy * (hw - batten_w * 0.5),
                post_cz,
                batten_w,
                batten_w,
                post_h,
                mat_idx=1,
            )

    # Horizontal top & bottom perimeter frame rails on all 4 sides
    rail_span = w - 2.0 * batten_w
    z_bot_rail = skid_h + batten_w * 0.5
    z_top_rail = w - batten_w * 0.5
    for z_rail in (z_bot_rail, z_top_rail):
        for sy in (-1.0, 1.0):
            _add_box(
                bm,
                0.0,
                sy * (hw - batten_t * 0.5),
                z_rail,
                rail_span,
                batten_t,
                batten_w,
                mat_idx=1,
            )
        for sx in (-1.0, 1.0):
            _add_box(
                bm,
                sx * (hw - batten_t * 0.5),
                0.0,
                z_rail,
                batten_t,
                rail_span,
                batten_w,
                mat_idx=1,
            )

    # 3 horizontal slats per side face (between bottom & top rails)
    inner_z0 = skid_h + batten_w
    inner_z1 = w - batten_w
    for idx in range(3):
        frac = (idx + 0.5) / 3.0
        zc = inner_z0 + frac * (inner_z1 - inner_z0)
        for sy in (-1.0, 1.0):
            _add_box(bm, 0.0, sy * (hw - slat_t * 0.5), zc, rail_span, slat_t, 0.12, mat_idx=0)
        for sx in (-1.0, 1.0):
            _add_box(bm, sx * (hw - slat_t * 0.5), 0.0, zc, slat_t, rail_span, 0.12, mat_idx=0)

    # Diagonal braces on all 4 sides
    diag_y = hw - batten_t * 0.55
    _add_oriented_box(
        bm,
        Vector((-hw + batten_w, -diag_y, inner_z0)),
        Vector((hw - batten_w, -diag_y, inner_z1)),
        0.055,
        batten_t * 0.85,
        normal_axis="Y",
        mat_idx=1,
    )
    _add_oriented_box(
        bm,
        Vector((hw - batten_w, diag_y, inner_z0)),
        Vector((-hw + batten_w, diag_y, inner_z1)),
        0.055,
        batten_t * 0.85,
        normal_axis="Y",
        mat_idx=1,
    )
    _add_oriented_box(
        bm,
        Vector((-diag_y, -hw + batten_w, inner_z0)),
        Vector((-diag_y, hw - batten_w, inner_z1)),
        0.055,
        batten_t * 0.85,
        normal_axis="X",
        mat_idx=1,
    )
    _add_oriented_box(
        bm,
        Vector((diag_y, hw - batten_w, inner_z0)),
        Vector((diag_y, -hw + batten_w, inner_z1)),
        0.055,
        batten_t * 0.85,
        normal_axis="X",
        mat_idx=1,
    )

    # Top lid slats (4 boards across X)
    top_z = w - slat_t * 0.5
    for idx in range(4):
        xc = -0.24 + idx * 0.16
        _add_box(bm, xc, 0.0, top_z, 0.135, rail_span, slat_t, mat_idx=0)

    # 2 rusted steel strapping bands around crate
    for sx in (-0.22, 0.22):
        _add_box(bm, sx, 0.0, w - 0.002, 0.022, w - 0.01, 0.004, mat_idx=2)

    obj = _finalize_bm_obj("wood_crate_large", bm, mats, smooth_angle=38.0)
    finalize_and_export(
        objs=[obj],
        category="wood_box_workshop",
        slug="wood_crate_large",
        tri_budget=600,
        collision_hint="BoxShape3D",
        layer="Layer 3 Interactive",
    )


# ---------------------------------------------------------------------------
# 2. wood_crate_long (1.20 x 0.50 x 0.42 m, cap 700 tris)
# ---------------------------------------------------------------------------
def build_wood_crate_long() -> None:
    """Build Soviet military/equipment long wooden chest with iron corner brackets + lid clasp."""
    reset_scene()
    bm = bmesh.new()
    # Materials: 0=crate_wood, 1=dark_wood, 2=olive_metal, 3=rusted_steel
    mats = [
        get_mat("crate_wood"),
        get_mat("dark_wood"),
        get_mat("olive_metal"),
        get_mat("rusted_steel"),
    ]

    lx, ly, lz = 1.20, 0.50, 0.42
    hx, hy = lx * 0.5, ly * 0.5  # 0.60, 0.25
    skid_h = 0.025
    lid_h = 0.085
    body_h = lz - skid_h - lid_h  # 0.31

    # Bottom runner skids
    for sx in (-0.42, 0.42):
        _add_box(bm, sx, 0.0, skid_h * 0.5, 0.08, ly - 0.02, skid_h, mat_idx=1)

    # Main chest body
    body_w = lx - 0.03
    body_d = ly - 0.03
    _add_box(bm, 0.0, 0.0, skid_h + body_h * 0.5, body_w, body_d, body_h, mat_idx=0)

    # Overhanging lid (exact 1.20 x 0.50 outer footprint, top at Z=0.42)
    lid_cz = skid_h + body_h + (lid_h - 0.015) * 0.5
    _add_box(bm, 0.0, 0.0, lid_cz, lx - 0.008, ly - 0.008, lid_h - 0.015, mat_idx=0)
    # 3 top lid battens reaching Z=0.42
    for bx in (-0.46, 0.0, 0.46):
        _add_box(bm, bx, 0.0, lz - 0.0075, 0.07, ly - 0.012, 0.015, mat_idx=1)

    # 4 vertical iron corner angle brackets on chest body
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            cx = sx * (body_w * 0.5 - 0.015)
            cy = sy * (body_d * 0.5 + 0.003)
            _add_box(bm, cx, cy, skid_h + body_h * 0.5, 0.045, 0.008, body_h, mat_idx=2)
            cx2 = sx * (body_w * 0.5 + 0.003)
            cy2 = sy * (body_d * 0.5 - 0.015)
            _add_box(bm, cx2, cy2, skid_h + body_h * 0.5, 0.008, 0.045, body_h, mat_idx=2)

    # 4 lid corner iron brackets (defining exact 1.20 x 0.50 corner bounds)
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            _add_box(
                bm,
                sx * (hx - 0.024),
                sy * (hy - 0.004),
                lid_cz,
                0.048,
                0.008,
                lid_h - 0.015,
                mat_idx=2,
            )
            _add_box(
                bm,
                sx * (hx - 0.004),
                sy * (hy - 0.024),
                lid_cz,
                0.008,
                0.048,
                lid_h - 0.015,
                mat_idx=2,
            )

    # Twin front lid clasps on -Y face (within hy = 0.25)
    seam_z = skid_h + body_h
    for cx in (-0.34, 0.34):
        # Upper clasp strap on lid
        _add_box(bm, cx, -(hy - 0.004), seam_z + 0.025, 0.045, 0.008, 0.055, mat_idx=3)
        # Lower catch plate on body
        _add_box(bm, cx, -(body_d * 0.5 + 0.004), seam_z - 0.028, 0.045, 0.008, 0.052, mat_idx=3)
        # Padlock hasp loop
        _add_box(bm, cx, -(hy - 0.004), seam_z - 0.005, 0.018, 0.008, 0.024, mat_idx=3)

    # Twin rear hinges on +Y face (within hy = 0.25)
    for cx in (-0.38, 0.38):
        _add_box(bm, cx, body_d * 0.5 + 0.004, seam_z, 0.055, 0.008, 0.065, mat_idx=3)

    # Side metal drop-handles on +/-X ends (within hx = 0.60)
    for sx in (-1.0, 1.0):
        ex = sx * (body_w * 0.5 + 0.004)
        _add_box(bm, ex, 0.0, skid_h + body_h * 0.58, 0.008, 0.14, 0.045, mat_idx=3)
        _add_cyl(bm, ex + sx * 0.005, 0.0, skid_h + body_h * 0.50, 0.006, 0.11, segments=6, axis="Y", mat_idx=3)

    obj = _finalize_bm_obj("wood_crate_long", bm, mats, smooth_angle=38.0)
    finalize_and_export(
        objs=[obj],
        category="wood_box_workshop",
        slug="wood_crate_long",
        tri_budget=700,
        collision_hint="BoxShape3D",
        layer="Layer 3 Interactive",
    )


# ---------------------------------------------------------------------------
# 3. workshop_toolbox (0.46 x 0.24 x 0.24 m, cap 700 tris)
# ---------------------------------------------------------------------------
def build_workshop_toolbox() -> None:
    """Build pitched-lid steel mechanic toolbox with top carry handle + twin latches."""
    reset_scene()
    bm = bmesh.new()
    # Materials: 0=red_enamel, 1=rusted_steel, 2=painted_metal
    mats = [get_mat("red_enamel"), get_mat("rusted_steel"), get_mat("painted_metal")]

    lx, ly, lz = 0.46, 0.24, 0.24
    hx, hy = lx * 0.5, ly * 0.5  # 0.23, 0.12
    foot_h = 0.006
    tub_h = 0.135
    seam_z = foot_h + tub_h  # 0.141
    lid_top_z = 0.202

    # 4 corner bottom feet
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            _add_box(bm, sx * (hx - 0.025), sy * (hy - 0.025), foot_h * 0.5, 0.04, 0.04, foot_h, mat_idx=2)

    # Lower steel tub
    _add_box(bm, 0.0, 0.0, foot_h + tub_h * 0.5, lx - 0.012, ly - 0.012, tub_h, mat_idx=0)
    # Rolled seam lip around top of tub (exact 0.46 x 0.24 outer footprint)
    _add_box(bm, 0.0, 0.0, seam_z - 0.005, lx, ly, 0.012, mat_idx=0)

    # Pitched trapezoidal lid
    _add_frustum_box(
        bm,
        0.0,
        0.0,
        seam_z,
        lid_top_z,
        lx - 0.006,
        ly - 0.006,
        lx - 0.048,
        0.105,
        mat_idx=0,
    )
    # Top ridge trim strip
    _add_box(bm, 0.0, 0.0, lid_top_z + 0.003, lx - 0.056, 0.045, 0.006, mat_idx=2)

    # Top carry handle brackets + grip bar (max Z = 0.24)
    handle_z = 0.228
    grip_r = 0.012
    for sx in (-0.11, 0.11):
        _add_box(bm, sx, 0.0, (lid_top_z + handle_z) * 0.5, 0.014, 0.026, handle_z - lid_top_z + 0.01, mat_idx=1)
    _add_cyl(bm, 0.0, 0.0, handle_z, grip_r, 0.22, segments=10, axis="X", mat_idx=1)

    # Twin front draw-latches on -Y face (within hy = 0.12)
    for cx in (-0.135, 0.135):
        _add_box(bm, cx, -(hy - 0.004), seam_z - 0.018, 0.032, 0.008, 0.036, mat_idx=1)
        _add_box(bm, cx, -(hy - 0.004), seam_z + 0.006, 0.022, 0.008, 0.022, mat_idx=1)

    # Rear piano hinge strip on +Y face (within hy = 0.12)
    _add_box(bm, 0.0, hy - 0.004, seam_z, lx - 0.06, 0.008, 0.016, mat_idx=1)

    # Side stamped grab handles on +/-X ends (within hx = 0.23)
    for sx in (-1.0, 1.0):
        _add_box(bm, sx * (hx - 0.004), 0.0, foot_h + tub_h * 0.62, 0.008, 0.085, 0.022, mat_idx=2)

    obj = _finalize_bm_obj("workshop_toolbox", bm, mats, bevel_offset=0.0, smooth_angle=38.0)
    finalize_and_export(
        objs=[obj],
        category="wood_box_workshop",
        slug="workshop_toolbox",
        tri_budget=700,
        collision_hint="BoxShape3D",
        layer="Layer 3 Interactive",
    )


# ---------------------------------------------------------------------------
# 4. gas_cylinder_tall (0.26 x 0.26 x 1.35 m, cap 800 tris)
# ---------------------------------------------------------------------------
def build_gas_cylinder_tall() -> None:
    """Build high-pressure steel gas cylinder with neck collar + brass valve."""
    reset_scene()
    bm = bmesh.new()
    # Materials: 0=olive_metal, 1=rusted_steel, 2=brass
    mats = [get_mat("olive_metal"), get_mat("rusted_steel"), get_mat("brass")]

    r_body = 0.13  # 0.26m diameter

    # Main pressure vessel revolved profile (Z: 0.02 to 1.17)
    body_profile: list[tuple[float, float]] = [
        (0.105, 0.020),
        (r_body, 0.045),
        (r_body, 0.960),
        (0.122, 1.020),
        (0.102, 1.075),
        (0.072, 1.125),
        (0.036, 1.165),
        (0.036, 1.205),
    ]
    _add_revolved_profile(bm, body_profile, segments=16, cap_bottom=True, cap_top=True, mat_idx=0)

    # Base foot ring skirt (Z: 0.00 to 0.085, outer radius 0.13)
    foot_profile: list[tuple[float, float]] = [
        (r_body, 0.000),
        (r_body, 0.085),
        (0.124, 0.085),
        (0.124, 0.000),
    ]
    _add_revolved_profile(bm, foot_profile, segments=16, cap_bottom=False, cap_top=False, mat_idx=1)

    # Threaded steel neck collar (Z: 1.160 to 1.215)
    _add_cyl(bm, 0.0, 0.0, 1.1875, 0.045, 0.055, segments=14, axis="Z", mat_idx=1)

    # Brass valve body + hex nut + stem (Z: 1.215 to 1.315)
    _add_cyl(bm, 0.0, 0.0, 1.230, 0.024, 0.030, segments=6, axis="Z", mat_idx=2)
    _add_cyl(bm, 0.0, 0.0, 1.275, 0.018, 0.060, segments=10, axis="Z", mat_idx=2)
    _add_cyl(bm, 0.0, 0.0, 1.318, 0.008, 0.030, segments=8, axis="Z", mat_idx=2)

    # Brass side outlet nozzle (-Y forward)
    _add_cyl(bm, 0.0, -0.030, 1.275, 0.012, 0.036, segments=8, axis="Y", mat_idx=2)
    _add_cyl(bm, 0.0, -0.048, 1.275, 0.015, 0.012, segments=6, axis="Y", mat_idx=2)

    # Top valve handwheel (Z = 1.338, top at 1.350)
    _add_torus_ring(bm, 0.0, 0.0, 1.338, 0.044, 0.008, major_segs=12, minor_segs=6, axis="Z", mat_idx=2)
    _add_box(bm, 0.0, 0.0, 1.338, 0.084, 0.010, 0.010, mat_idx=2)
    _add_box(bm, 0.0, 0.0, 1.338, 0.010, 0.084, 0.010, mat_idx=2)
    _add_cyl(bm, 0.0, 0.0, 1.341, 0.012, 0.018, segments=8, axis="Z", mat_idx=2)

    obj = _finalize_bm_obj("gas_cylinder_tall", bm, mats, smooth_angle=42.0)
    finalize_and_export(
        objs=[obj],
        category="wood_box_workshop",
        slug="gas_cylinder_tall",
        tri_budget=800,
        collision_hint="BoxShape3D",
        layer="Layer 3 Interactive",
    )


# ---------------------------------------------------------------------------
# 5. workshop_axe (0.16 x 0.68 x 0.04 m, cap 500 tris)
# ---------------------------------------------------------------------------
def build_workshop_axe() -> None:
    """Build curved wooden handle + forged steel wedge axe head."""
    reset_scene()
    bm = bmesh.new()
    # Materials: 0=table_wood, 1=rusted_steel
    mats = [get_mat("table_wood"), get_mat("rusted_steel")]

    # Curved handle along Y from -0.34 to +0.34, lying flat in XY (Z centered at 0.02)
    zc = 0.020
    stations: list[tuple[float, float, float, float]] = [
        # (y, x_center, half_width_x, half_thick_z)
        (-0.340, 0.038, 0.024, 0.015),
        (-0.280, 0.024, 0.018, 0.014),
        (-0.140, 0.012, 0.015, 0.013),
        (0.020, 0.022, 0.016, 0.013),
        (0.180, 0.032, 0.017, 0.014),
        (0.280, 0.035, 0.019, 0.015),
        (0.340, 0.035, 0.018, 0.015),
    ]
    rings: list[list[bmesh.types.BMVert]] = []
    for y, xc, rx, rz in stations:
        # 6-sided chamfered handle cross-section
        pts = [
            (xc - rx, y, zc - rz * 0.55),
            (xc - rx, y, zc + rz * 0.55),
            (xc, y, zc + rz),
            (xc + rx, y, zc + rz * 0.55),
            (xc + rx, y, zc - rz * 0.55),
            (xc, y, zc - rz),
        ]
        rings.append([bm.verts.new(p) for p in pts])

    n_pts = 6
    for k in range(len(rings) - 1):
        r0, r1 = rings[k], rings[k + 1]
        for i in range(n_pts):
            inext = (i + 1) % n_pts
            f = bm.faces.new((r0[i], r0[inext], r1[inext], r1[i]))
            f.material_index = 0
    bm.faces.new(list(reversed(rings[0]))).material_index = 0
    bm.faces.new(rings[-1]).material_index = 0

    # Forged steel wedge axe head (X from -0.095 to +0.065 -> 0.16m span, Y around 0.21..0.33, Z 0.00..0.04)
    # Built as 3 X-stations extruded in Z: poll (+X), eye (center), bit (-X)
    head_profiles: list[tuple[float, float, float, float]] = [
        # (x, y_back, y_front, half_z)
        (0.065, 0.252, 0.312, 0.017),   # Poll
        (0.020, 0.246, 0.318, 0.020),   # Eye cheek
        (-0.045, 0.222, 0.324, 0.012),  # Wedge taper
        (-0.095, 0.198, 0.332, 0.002),  # Sharp cutting edge
    ]
    h_rings: list[list[bmesh.types.BMVert]] = []
    for x, yb, yf, hz in head_profiles:
        pts = [
            (x, yb, zc - hz),
            (x, yb, zc + hz),
            (x, yf, zc + hz),
            (x, yf, zc - hz),
        ]
        h_rings.append([bm.verts.new(p) for p in pts])

    for k in range(len(h_rings) - 1):
        r0, r1 = h_rings[k], h_rings[k + 1]
        for i in range(4):
            inext = (i + 1) % 4
            f = bm.faces.new((r0[i], r0[inext], r1[inext], r1[i]))
            f.material_index = 1
    bm.faces.new(list(reversed(h_rings[0]))).material_index = 1
    bm.faces.new(h_rings[-1]).material_index = 1

    obj = _finalize_bm_obj("workshop_axe", bm, mats, smooth_angle=35.0)
    finalize_and_export(
        objs=[obj],
        category="wood_box_workshop",
        slug="workshop_axe",
        tri_budget=500,
        collision_hint="BoxShape3D",
        layer="Layer 3 Interactive",
    )


# ---------------------------------------------------------------------------
# 6. workshop_hammer (0.13 x 0.36 x 0.04 m, cap 450 tris)
# ---------------------------------------------------------------------------
def build_workshop_hammer() -> None:
    """Build timber handle + forged machinist cross-peen hammer head."""
    reset_scene()
    bm = bmesh.new()
    # Materials: 0=table_wood, 1=rusted_steel
    mats = [get_mat("table_wood"), get_mat("rusted_steel")]

    zc = 0.020
    # Timber handle along Y from -0.18 to +0.18 (0.36m total)
    stations: list[tuple[float, float, float]] = [
        (-0.180, 0.015, 0.012),
        (-0.120, 0.017, 0.013),
        (-0.020, 0.013, 0.011),
        (0.080, 0.012, 0.011),
        (0.180, 0.014, 0.012),
    ]
    rings: list[list[bmesh.types.BMVert]] = []
    for y, rx, rz in stations:
        pts = [
            (-rx, y, zc - rz * 0.6),
            (-rx, y, zc + rz * 0.6),
            (0.0, y, zc + rz),
            (rx, y, zc + rz * 0.6),
            (rx, y, zc - rz * 0.6),
            (0.0, y, zc - rz),
        ]
        rings.append([bm.verts.new(p) for p in pts])

    n_pts = 6
    for k in range(len(rings) - 1):
        r0, r1 = rings[k], rings[k + 1]
        for i in range(n_pts):
            inext = (i + 1) % n_pts
            f = bm.faces.new((r0[i], r0[inext], r1[inext], r1[i]))
            f.material_index = 0
    bm.faces.new(list(reversed(rings[0]))).material_index = 0
    bm.faces.new(rings[-1]).material_index = 0

    # Forged machinist cross-peen head (X from -0.065 to +0.065 -> 0.13m span, Y around 0.115..0.155)
    head_profiles: list[tuple[float, float, float, float]] = [
        # (x, y_back, y_front, half_z)
        (-0.065, 0.118, 0.152, 0.017),  # Striking face
        (-0.048, 0.115, 0.155, 0.020),  # Chamfered shoulder
        (0.018, 0.115, 0.155, 0.020),   # Eye body
        (0.065, 0.132, 0.138, 0.018),   # Cross-peen wedge tip
    ]
    h_rings: list[list[bmesh.types.BMVert]] = []
    for x, yb, yf, hz in head_profiles:
        pts = [
            (x, yb, zc - hz),
            (x, yb, zc + hz),
            (x, yf, zc + hz),
            (x, yf, zc - hz),
        ]
        h_rings.append([bm.verts.new(p) for p in pts])

    for k in range(len(h_rings) - 1):
        r0, r1 = h_rings[k], h_rings[k + 1]
        for i in range(4):
            inext = (i + 1) % 4
            f = bm.faces.new((r0[i], r0[inext], r1[inext], r1[i]))
            f.material_index = 1
    bm.faces.new(list(reversed(h_rings[0]))).material_index = 1
    bm.faces.new(h_rings[-1]).material_index = 1

    obj = _finalize_bm_obj("workshop_hammer", bm, mats, smooth_angle=35.0)
    finalize_and_export(
        objs=[obj],
        category="wood_box_workshop",
        slug="workshop_hammer",
        tri_budget=450,
        collision_hint="BoxShape3D",
        layer="Layer 3 Interactive",
    )


def main() -> None:
    """Build and export all 6 wood_box_workshop Subway Kit pieces."""
    build_wood_crate_large()
    build_wood_crate_long()
    build_workshop_toolbox()
    build_gas_cylinder_tall()
    build_workshop_axe()
    build_workshop_hammer()


if __name__ == "__main__":
    main()
