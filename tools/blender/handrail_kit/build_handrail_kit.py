"""Build modular Post-Soviet weathered white-painted rusty handrail kit (Blender 5.x).

Generates 4 game-ready GLBs + asset_manifest.json under assets/models/handrail_kit/:
1. handrail_straight_2m.glb  (2.0m straight span, 1.0m height)
2. handrail_corner_90.glb    (1.0m x 1.0m 90-degree welded L-corner, 1.0m height)
3. handrail_broken_2m.glb    (2.0m span, sheared/snapped rails + hanging mid-rail)
4. handrail_crooked_2m.glb   (2.0m span, buckled leaning posts, sagging rails, ripped baseplate)

Coordinate convention (Blender -> Godot export_yup=True):
- Blender +X -> Godot +X (span axis)
- Blender +Z -> Godot +Y (vertical up, floor at Z=0.0, top at Z=1.0)
- Blender +Y -> Godot -Z (depth/turn axis)

Run:
    /snap/bin/blender --background --python tools/blender/handrail_kit/build_handrail_kit.py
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

from common.exporter import clean_scene, export_godot_glb  # noqa: E402
from common.garage_pbr import (  # noqa: E402
    REPO_ROOT,
    apply_metric_box_uv,
    load_project_pbr,
)

# ---------------------------------------------------------------------------
# Handrail Profile Constants (meters, Blender space)
# ---------------------------------------------------------------------------
RAIL_HEIGHT: float = 1.00
TOP_RADIUS: float = 0.021        # 42mm OD steel pipe
MID_RADIUS: float = 0.017        # 34mm OD steel pipe
POST_RADIUS: float = 0.021       # 42mm OD vertical post
TOP_RAIL_Z: float = RAIL_HEIGHT - TOP_RADIUS  # 0.979m centerline -> top at 1.00m
MID_RAIL_Z: float = 0.50         # mid-rail centerline

BASEPLATE_SIZE: float = 0.13     # 130mm x 130mm square flange
BASEPLATE_THICK: float = 0.012   # 12mm steel plate
BOLT_OFFSET: float = 0.044       # 4-bolt pattern offset from center
BOLT_RADIUS: float = 0.0085
BOLT_HEIGHT: float = 0.014

COLLAR_RADIUS: float = 0.028     # welded sleeve collar around post/joints
COLLAR_HEIGHT: float = 0.024

PIPE_SEGS: int = 10              # keeps each module comfortably in 800-2,000 tris
BOLT_SEGS: int = 6               # hexagonal anchor bolt heads

MAT_PAINT: int = 0               # chipped_white_rusty_metal
MAT_RUST: int = 1                # rusted_steel (bolts, torn metal ends, heavy welds)

OUT_DIR: Path = REPO_ROOT / "assets" / "models" / "handrail_kit"
MANIFEST_PATH: Path = OUT_DIR / "asset_manifest.json"


def _load_materials() -> list[bpy.types.Material]:
    mat_paint = load_project_pbr(
        slug="chipped_white_rusty_metal",
        mat_name="M_chipped_white_rusty_metal",
        metallic_fallback=0.12,
        roughness_fallback=0.70,
        normal_strength=0.1,
    )
    mat_rust = load_project_pbr(
        slug="rusted_steel",
        mat_name="M_rusted_steel",
        metallic_fallback=0.55,
        roughness_fallback=0.78,
        normal_strength=0.9,
    )
    return [mat_paint, mat_rust]


def _assign_mat(verts: list[bmesh.types.BMVert], mat_idx: int, smooth: bool = True) -> None:
    seen: set[bmesh.types.BMFace] = set()
    for v in verts:
        for f in v.link_faces:
            if f not in seen:
                seen.add(f)
                f.material_index = mat_idx
                f.smooth = smooth


def _add_box(
    bm: bmesh.types.BMesh,
    center: Vector,
    size: tuple[float, float, float],
    mat_idx: int = MAT_PAINT,
    rot_mat: Matrix | None = None,
) -> None:
    sx, sy, sz = size
    scale_m = Matrix.Diagonal((sx, sy, sz, 1.0))
    rm = rot_mat if rot_mat is not None else Matrix.Identity(4)
    xform = Matrix.Translation(center) @ rm @ scale_m
    res = bmesh.ops.create_cube(bm, size=1.0, matrix=xform)
    _assign_mat(res["verts"], mat_idx, smooth=False)


def _add_cylinder(
    bm: bmesh.types.BMesh,
    p0: Vector,
    p1: Vector,
    radius: float,
    segments: int = PIPE_SEGS,
    mat_idx: int = MAT_PAINT,
    cap_ends: bool = True,
    smooth: bool = True,
) -> None:
    delta = p1 - p0
    length = delta.length
    if length < 1e-6:
        return
    mid = (p0 + p1) * 0.5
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
    _assign_mat(res["verts"], mat_idx, smooth=smooth)


def _add_tube_path(
    bm: bmesh.types.BMesh,
    points: list[Vector],
    radius: float,
    segments: int = PIPE_SEGS,
    mat_idx: int = MAT_PAINT,
    cap_start: bool = True,
    cap_end: bool = True,
    jagged_end: bool = False,
    jagged_start: bool = False,
) -> None:
    """Loft a smooth multi-segment pipe along a 3D polyline using parallel transport."""
    if len(points) < 2:
        return

    # Auto-insert a collar ring 3.5cm before jagged ends so only the torn tip is raw rust
    work_pts = list(points)
    if jagged_end and len(work_pts) >= 2:
        d = work_pts[-1] - work_pts[-2]
        if d.length > 0.045:
            work_pts.insert(-1, work_pts[-1] - d.normalized() * 0.032)
    if jagged_start and len(work_pts) >= 2:
        d = work_pts[1] - work_pts[0]
        if d.length > 0.045:
            work_pts.insert(1, work_pts[0] + d.normalized() * 0.032)
    points = work_pts

    tangents: list[Vector] = []
    for i in range(len(points)):
        if i == 0:
            t = (points[1] - points[0]).normalized()
        elif i == len(points) - 1:
            t = (points[-1] - points[-2]).normalized()
        else:
            t0 = (points[i] - points[i - 1]).normalized()
            t1 = (points[i + 1] - points[i]).normalized()
            t = (t0 + t1)
            t = t.normalized() if t.length > 1e-6 else t0
        tangents.append(t)

    # Initial frame
    up_ref = Vector((0.0, 0.0, 1.0))
    if abs(tangents[0].dot(up_ref)) > 0.95:
        up_ref = Vector((1.0, 0.0, 0.0))
    normal = tangents[0].cross(up_ref).normalized()
    binormal = tangents[0].cross(normal).normalized()

    rings: list[list[bmesh.types.BMVert]] = []
    for i, pt in enumerate(points):
        if i > 0:
            rot_q = tangents[i - 1].rotation_difference(tangents[i])
            normal = (rot_q @ normal).normalized()
            binormal = tangents[i].cross(normal).normalized()

        ring: list[bmesh.types.BMVert] = []
        is_jag_end = jagged_end and (i == len(points) - 1)
        is_jag_start = jagged_start and (i == 0)
        for s in range(segments):
            ang = (2.0 * math.pi * s) / segments
            ca, sa = math.cos(ang), math.sin(ang)
            r_local = radius
            axial_off = 0.0
            if is_jag_end or is_jag_start:
                # Jagged torn pipe rim with slight radial pinch
                jag = math.sin(s * 2.7 + 0.5) * 0.018 + math.cos(s * 4.1) * 0.010
                axial_off = jag if is_jag_end else -jag
                r_local = radius * (0.86 + 0.16 * math.sin(s * 1.9))
            offset = (normal * ca + binormal * sa) * r_local + tangents[i] * axial_off
            ring.append(bm.verts.new(pt + offset))
        rings.append(ring)

    # Bridge rings
    for i in range(len(rings) - 1):
        r0 = rings[i]
        r1 = rings[i + 1]
        is_torn_tip = (jagged_end and i == len(rings) - 2) or (jagged_start and i == 0)
        face_mat = MAT_RUST if is_torn_tip else mat_idx
        for s in range(segments):
            sn = (s + 1) % segments
            f = bm.faces.new((r0[s], r0[sn], r1[sn], r1[s]))
            f.material_index = face_mat
            f.smooth = True

    if cap_start:
        f = bm.faces.new(list(reversed(rings[0])))
        f.material_index = MAT_RUST if jagged_start else mat_idx
        f.smooth = False
    if cap_end:
        f = bm.faces.new(rings[-1])
        f.material_index = MAT_RUST if jagged_end else mat_idx
        f.smooth = False


def _add_baseplate(
    bm: bmesh.types.BMesh,
    pos: Vector,
    tilt_euler: tuple[float, float, float] = (0.0, 0.0, 0.0),
    missing_bolts: set[int] | None = None,
    exposed_floor_bolts: set[int] | None = None,
) -> None:
    """Add square 4-bolt steel floor baseplate + welded base collar."""
    rm = Euler(tilt_euler, "XYZ").to_matrix().to_4x4()
    plate_center = pos + (rm @ Vector((0.0, 0.0, BASEPLATE_THICK * 0.5)))
    _add_box(bm, plate_center, (BASEPLATE_SIZE, BASEPLATE_SIZE, BASEPLATE_THICK), MAT_PAINT, rm)

    # Welded pipe collar sitting on baseplate
    c0 = pos + (rm @ Vector((0.0, 0.0, BASEPLATE_THICK)))
    c1 = pos + (rm @ Vector((0.0, 0.0, BASEPLATE_THICK + COLLAR_HEIGHT)))
    _add_cylinder(bm, c0, c1, COLLAR_RADIUS, segments=PIPE_SEGS, mat_idx=MAT_RUST)

    # 4 corner anchor bolts
    corners = [
        (-BOLT_OFFSET, -BOLT_OFFSET),
        (BOLT_OFFSET, -BOLT_OFFSET),
        (BOLT_OFFSET, BOLT_OFFSET),
        (-BOLT_OFFSET, BOLT_OFFSET),
    ]
    missing = missing_bolts or set()
    exposed = exposed_floor_bolts or set()
    for idx, (bx, by) in enumerate(corners):
        if idx in missing:
            continue
        if idx in exposed:
            # Bent anchor stud sticking up from floor where baseplate ripped away
            b0 = Vector((pos.x + bx, pos.y + by, 0.0))
            b1 = Vector((pos.x + bx + 0.010, pos.y + by + 0.008, 0.042))
            _add_cylinder(bm, b0, b1, BOLT_RADIUS * 0.72, segments=BOLT_SEGS, mat_idx=MAT_RUST, smooth=False)
        else:
            b0 = pos + (rm @ Vector((bx, by, BASEPLATE_THICK)))
            b1 = pos + (rm @ Vector((bx, by, BASEPLATE_THICK + BOLT_HEIGHT)))
            _add_cylinder(bm, b0, b1, BOLT_RADIUS, segments=BOLT_SEGS, mat_idx=MAT_RUST, smooth=False)


def _add_collar_at(
    bm: bmesh.types.BMesh,
    center: Vector,
    axis: Vector,
    radius: float = COLLAR_RADIUS,
    length: float = COLLAR_HEIGHT,
    mat_idx: int = MAT_RUST,
) -> None:
    a = axis.normalized()
    _add_cylinder(bm, center - a * (length * 0.5), center + a * (length * 0.5), radius, PIPE_SEGS, mat_idx)


def _add_post(
    bm: bmesh.types.BMesh,
    base_pos: Vector,
    top_pos: Vector,
    base_tilt: tuple[float, float, float] = (0.0, 0.0, 0.0),
    missing_bolts: set[int] | None = None,
    exposed_floor_bolts: set[int] | None = None,
    mid_kink: Vector | None = None,
) -> None:
    _add_baseplate(bm, base_pos, base_tilt, missing_bolts, exposed_floor_bolts)
    start = base_pos + Vector((0.0, 0.0, BASEPLATE_THICK))
    if mid_kink is not None:
        pts = [start, mid_kink, top_pos]
        _add_tube_path(bm, pts, POST_RADIUS, PIPE_SEGS, MAT_PAINT, cap_start=False, cap_end=True)
    else:
        _add_cylinder(bm, start, top_pos, POST_RADIUS, PIPE_SEGS, MAT_PAINT, cap_ends=True)

    # Top weld cap collar
    axis = (top_pos - (mid_kink if mid_kink is not None else start)).normalized()
    _add_collar_at(bm, top_pos - axis * 0.014, axis, COLLAR_RADIUS * 0.94, 0.022, MAT_PAINT)


# ---------------------------------------------------------------------------
# 1. Straight 2.0m Handrail
# ---------------------------------------------------------------------------
def build_straight_2m() -> bmesh.types.BMesh:
    bm = bmesh.new()
    span = 2.0

    # End posts at X=0.0 and X=2.0
    _add_post(bm, Vector((0.0, 0.0, 0.0)), Vector((0.0, 0.0, RAIL_HEIGHT)))
    _add_post(bm, Vector((span, 0.0, 0.0)), Vector((span, 0.0, RAIL_HEIGHT)))

    # Top rail & mid rail
    _add_cylinder(bm, Vector((0.0, 0.0, TOP_RAIL_Z)), Vector((span, 0.0, TOP_RAIL_Z)), TOP_RADIUS, PIPE_SEGS, MAT_PAINT)
    _add_cylinder(bm, Vector((0.0, 0.0, MID_RAIL_Z)), Vector((span, 0.0, MID_RAIL_Z)), MID_RADIUS, PIPE_SEGS, MAT_PAINT)

    # Weld collars at post junctions + center splice sleeve
    for x_c in (0.032, span - 0.032):
        _add_collar_at(bm, Vector((x_c, 0.0, TOP_RAIL_Z)), Vector((1.0, 0.0, 0.0)), TOP_RADIUS + 0.005, 0.020, MAT_RUST)
        _add_collar_at(bm, Vector((x_c, 0.0, MID_RAIL_Z)), Vector((1.0, 0.0, 0.0)), MID_RADIUS + 0.005, 0.018, MAT_RUST)
    _add_collar_at(bm, Vector((span * 0.5, 0.0, TOP_RAIL_Z)), Vector((1.0, 0.0, 0.0)), TOP_RADIUS + 0.004, 0.034, MAT_PAINT)
    return bm


# ---------------------------------------------------------------------------
# 2. 90-Degree Corner (1.0m x 1.0m L-Turn)
# ---------------------------------------------------------------------------
def _corner_arc_points(z_val: float, bend_r: float = 0.09, arc_steps: int = 4) -> list[Vector]:
    """Build smooth 90-deg path from (0,0,z) -> (1,0,z) -> (1,1,z)."""
    pts: list[Vector] = [Vector((0.0, 0.0, z_val))]
    cx, cy = 1.0 - bend_r, bend_r
    for i in range(arc_steps + 1):
        # Angle goes from -pi/2 (pointing -Y -> point (1-r, 0)) to 0 (pointing +X -> point (1, r))
        ang = -math.pi * 0.5 + (math.pi * 0.5) * (i / arc_steps)
        px = cx + math.cos(ang) * bend_r
        py = cy + math.sin(ang) * bend_r
        pts.append(Vector((px, py, z_val)))
    pts.append(Vector((1.0, 1.0, z_val)))
    return pts


def build_corner_90() -> bmesh.types.BMesh:
    bm = bmesh.new()

    # 3 posts: entry (0,0), corner (1,0), exit (1,1)
    _add_post(bm, Vector((0.0, 0.0, 0.0)), Vector((0.0, 0.0, RAIL_HEIGHT)))
    _add_post(bm, Vector((1.0, 0.0, 0.0)), Vector((1.0, 0.0, RAIL_HEIGHT)))
    _add_post(bm, Vector((1.0, 1.0, 0.0)), Vector((1.0, 1.0, RAIL_HEIGHT)))

    # Curved 90-deg top and mid rails
    _add_tube_path(bm, _corner_arc_points(TOP_RAIL_Z, 0.085, 4), TOP_RADIUS, PIPE_SEGS, MAT_PAINT)
    _add_tube_path(bm, _corner_arc_points(MID_RAIL_Z, 0.085, 4), MID_RADIUS, PIPE_SEGS, MAT_PAINT)

    # Weld collars at entry, corner, and exit
    _add_collar_at(bm, Vector((0.032, 0.0, TOP_RAIL_Z)), Vector((1.0, 0.0, 0.0)), TOP_RADIUS + 0.005, 0.020, MAT_RUST)
    _add_collar_at(bm, Vector((0.032, 0.0, MID_RAIL_Z)), Vector((1.0, 0.0, 0.0)), MID_RADIUS + 0.005, 0.018, MAT_RUST)
    _add_collar_at(bm, Vector((1.0, 0.968, TOP_RAIL_Z)), Vector((0.0, 1.0, 0.0)), TOP_RADIUS + 0.005, 0.020, MAT_RUST)
    _add_collar_at(bm, Vector((1.0, 0.968, MID_RAIL_Z)), Vector((0.0, 1.0, 0.0)), MID_RADIUS + 0.005, 0.018, MAT_RUST)
    return bm


# ---------------------------------------------------------------------------
# 3. Broken 2.0m Handrail (Sheared Rails + Gap + Hanging Mid-Rail)
# ---------------------------------------------------------------------------
def build_broken_2m() -> bmesh.types.BMesh:
    bm = bmesh.new()
    span = 2.0

    # Left post: slightly leaned outward (+Y ~4 deg)
    left_top = Vector((0.02, 0.07, RAIL_HEIGHT - 0.005))
    _add_post(bm, Vector((0.0, 0.0, 0.0)), left_top, missing_bolts={2})

    # Right post: buckled inward (-Y ~7 deg)
    right_top = Vector((span - 0.04, -0.11, RAIL_HEIGHT - 0.012))
    right_kink = Vector((span - 0.01, -0.02, 0.44))
    _add_post(bm, Vector((span, 0.0, 0.0)), right_top, mid_kink=right_kink, missing_bolts={0})

    # Left sheared top rail stub (bends down & forward, jagged torn end)
    left_top_pts = [
        Vector((0.02, 0.068, TOP_RAIL_Z - 0.005)),
        Vector((0.36, 0.085, TOP_RAIL_Z - 0.018)),
        Vector((0.58, 0.115, TOP_RAIL_Z - 0.095)),
        Vector((0.68, 0.135, TOP_RAIL_Z - 0.175)),
    ]
    _add_tube_path(bm, left_top_pts, TOP_RADIUS, PIPE_SEGS, MAT_PAINT, cap_start=True, cap_end=True, jagged_end=True)

    # Left sheared mid rail stub (snapped shorter, bent sharply down)
    left_mid_pts = [
        Vector((0.01, 0.035, MID_RAIL_Z)),
        Vector((0.28, 0.055, MID_RAIL_Z - 0.035)),
        Vector((0.46, 0.085, MID_RAIL_Z - 0.135)),
        Vector((0.52, 0.100, MID_RAIL_Z - 0.195)),
    ]
    _add_tube_path(bm, left_mid_pts, MID_RADIUS, PIPE_SEGS, MAT_PAINT, cap_start=True, cap_end=True, jagged_end=True)

    # Right sheared top rail stub (bent down toward breach gap)
    right_top_pts = [
        Vector((span - 0.038, -0.108, TOP_RAIL_Z - 0.012)),
        Vector((1.72, -0.095, TOP_RAIL_Z - 0.035)),
        Vector((1.52, -0.055, TOP_RAIL_Z - 0.145)),
        Vector((1.42, -0.030, TOP_RAIL_Z - 0.245)),
    ]
    _add_tube_path(bm, right_top_pts, TOP_RADIUS, PIPE_SEGS, MAT_PAINT, cap_start=True, cap_end=True, jagged_end=True)

    # Right mid rail detached & collapsed diagonally down to floor
    right_mid_hang = [
        Vector((span - 0.014, -0.028, MID_RAIL_Z)),
        Vector((1.76, 0.025, 0.36)),
        Vector((1.48, 0.095, 0.17)),
        Vector((1.22, 0.145, 0.035)),
    ]
    _add_tube_path(bm, right_mid_hang, MID_RADIUS, PIPE_SEGS, MAT_PAINT, cap_start=True, cap_end=True, jagged_end=True)

    # Corroded weld collars at intact joints
    _add_collar_at(bm, Vector((0.05, 0.070, TOP_RAIL_Z - 0.006)), Vector((1.0, 0.05, -0.04)), TOP_RADIUS + 0.005, 0.020, MAT_RUST)
    _add_collar_at(bm, Vector((span - 0.068, -0.105, TOP_RAIL_Z - 0.016)), Vector((-1.0, 0.05, -0.08)), TOP_RADIUS + 0.005, 0.020, MAT_RUST)
    return bm


# ---------------------------------------------------------------------------
# 4. Crooked 2.0m Handrail (Buckled Posts + Sagging Rails + Ripped Baseplate)
# ---------------------------------------------------------------------------
def build_crooked_2m() -> bmesh.types.BMesh:
    bm = bmesh.new()
    span = 2.0

    # Left post: baseplate ripped up on -Y side (tilted +15 deg around X),
    # 2 exposed bent anchor bolts left in floor, post leaning ~14 deg forward (+Y)
    left_base = Vector((0.0, 0.0, 0.016))
    left_top = Vector((0.06, 0.24, RAIL_HEIGHT - 0.045))
    left_kink = Vector((0.02, 0.10, 0.46))
    _add_post(
        bm,
        left_base,
        left_top,
        base_tilt=(math.radians(15.0), math.radians(3.5), 0.0),
        exposed_floor_bolts={0, 1},
        mid_kink=left_kink,
    )

    # Right post: anchored (1 bolt missing), buckled at Z=0.40m, leaning ~11 deg
    right_base = Vector((span, 0.0, 0.0))
    right_top = Vector((span - 0.05, 0.19, RAIL_HEIGHT - 0.032))
    right_kink = Vector((span - 0.01, 0.04, 0.40))
    _add_post(
        bm,
        right_base,
        right_top,
        base_tilt=(math.radians(4.0), math.radians(-2.0), 0.0),
        missing_bolts={3},
        mid_kink=right_kink,
    )

    # Continuous smoothly bent & sagging top rail (7-point curve, anchored inside posts)
    p0_top = left_top - Vector((0.0, 0.0, TOP_RADIUS))
    p1_top = right_top - Vector((0.0, 0.0, TOP_RADIUS))
    top_pts: list[Vector] = []
    for i in range(7):
        t = i / 6.0
        base_p = p0_top.lerp(p1_top, t)
        bend = math.sin(math.pi * t)
        # Smooth parabolic sag + forward bow from side impact
        top_pts.append(base_p + Vector((0.0, 0.095 * bend, -0.115 * bend)))
    _add_tube_path(bm, top_pts, TOP_RADIUS, PIPE_SEGS, MAT_PAINT)

    # Continuous smoothly bent & sagging mid rail
    p0_mid = left_kink + Vector((0.0, 0.0, 0.04))
    p1_mid = right_kink + Vector((0.0, 0.0, 0.08))
    mid_pts: list[Vector] = []
    for i in range(7):
        t = i / 6.0
        base_p = p0_mid.lerp(p1_mid, t)
        bend = math.sin(math.pi * t)
        mid_pts.append(base_p + Vector((0.0, 0.070 * bend, -0.072 * bend)))
    _add_tube_path(bm, mid_pts, MID_RADIUS, PIPE_SEGS, MAT_PAINT)

    # Twisted center splice collar on sagging top rail
    _add_collar_at(bm, top_pts[3], (top_pts[4] - top_pts[2]).normalized(), TOP_RADIUS + 0.004, 0.034, MAT_RUST)
    return bm


# ---------------------------------------------------------------------------
# Export & Manifest Pipeline
# ---------------------------------------------------------------------------
PIECES = [
    ("handrail_straight_2m", build_straight_2m, "2.0m straight weathered white rusty industrial handrail"),
    ("handrail_corner_90", build_corner_90, "1.0m x 1.0m 90-degree welded elbow corner handrail"),
    ("handrail_broken_2m", build_broken_2m, "2.0m broken handrail with sheared rails and collapsed mid-rail"),
    ("handrail_crooked_2m", build_crooked_2m, "2.0m crooked handrail with buckled posts, sagging rails, and ripped baseplate"),
]


def _apply_de_correlated_box_uv(obj: bpy.types.Object, tiles_per_m: float = 1.6) -> None:
    """Continuous metric box UVs with axis-cross shift so parallel posts never repeat rust bands."""
    mesh = obj.data
    bm = bmesh.new()
    bm.from_mesh(mesh)
    uv = bm.loops.layers.uv.verify()
    for f in bm.faces:
        n = f.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in f.loops:
            p = loop.vert.co
            co = p * tiles_per_m
            if az >= ax and az >= ay:
                loop[uv].uv = (co.x, co.y)
            elif ay >= ax and ay >= az:
                loop[uv].uv = (co.x + p.y * 0.41, co.z + p.y * 0.29)
            else:
                loop[uv].uv = (co.y + p.x * 0.43, co.z + p.x * 0.27)
    bm.to_mesh(mesh)
    bm.free()


def _finalize_and_export(
    name: str,
    bm: bmesh.types.BMesh,
    mats: list[bpy.types.Material],
) -> dict[str, Any]:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    for m in mats:
        obj.data.materials.append(m)

    # Clean de-correlated metric box UVs
    _apply_de_correlated_box_uv(obj, tiles_per_m=1.6)

    # Compute tri count & Godot-space bounding box (X, Z->Y, Y->Z)
    mesh.calc_loop_triangles()
    tri_count = len(mesh.loop_triangles)
    uv_layers = len(mesh.uv_layers)

    coords = [v.co for v in mesh.vertices]
    min_x = min(c.x for c in coords)
    max_x = max(c.x for c in coords)
    min_y = min(c.y for c in coords)
    max_y = max(c.y for c in coords)
    min_z = min(c.z for c in coords)
    max_z = max(c.z for c in coords)

    glb_path = OUT_DIR / f"{name}.glb"
    export_godot_glb(glb_path, export_animations=False, apply_modifiers=True)

    return {
        "name": name,
        "glb": f"assets/models/handrail_kit/{name}.glb",
        "tri_count": tri_count,
        "uv_layers": uv_layers,
        "dimensions_m": {
            "x": round(max_x - min_x, 4),
            "y": round(max_z - min_z, 4),  # Godot Y up
            "z": round(max_y - min_y, 4),  # Godot Z depth
        },
        "render_layer": 1,
        "physics_layer": 1,
        "collision_hint": "BoxShape3D",
        "materials": [
            "res://assets/materials/chipped_white_rusty_metal/chipped_white_rusty_metal.tres",
            "res://assets/materials/rusted_steel/rusted_steel.tres",
        ],
    }


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    manifest_assets: list[dict[str, Any]] = []

    for name, builder, desc in PIECES:
        clean_scene()
        mats = _load_materials()
        bm = builder()
        entry = _finalize_and_export(name, bm, mats)
        entry["description"] = desc
        manifest_assets.append(entry)
        print(
            f"[HandrailKit] {name}: {entry['tri_count']} tris | "
            f"dims={entry['dimensions_m']} | uv={entry['uv_layers']}"
        )

    manifest = {
        "kit": "handrail_kit",
        "style": "Post-Soviet Industrial Gothic (chipped white paint over rusted steel)",
        "snap_grid_m": {"height": RAIL_HEIGHT, "straight": 2.0, "corner": [1.0, 1.0]},
        "assets": manifest_assets,
    }
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"[HandrailKit] Wrote manifest -> {MANIFEST_PATH}")


if __name__ == "__main__":
    main()
