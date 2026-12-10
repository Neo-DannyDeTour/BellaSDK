"""Procedural Blender 5.3 builder for Subway Tunnels kit cable trays, conduits, brackets, and wire spans."""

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

CATEGORY: str = "wire"
LAYER: str = "Layer 1 Environment"
COLLISION_HINT: str = "BoxShape3D"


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


def _add_swept_tube(
    bm: bmesh.types.BMesh,
    points: list[Vector],
    radius: float,
    segments: int = 8,
    mat_idx: int = 0,
) -> None:
    """Sweep a circular cross-section along a polyline of 3D points."""
    if len(points) < 2:
        return
    rings: list[list[bmesh.types.BMVert]] = []
    for idx, pt in enumerate(points):
        if idx == 0:
            tangent = (points[1] - points[0]).normalized()
        elif idx == len(points) - 1:
            tangent = (points[-1] - points[-2]).normalized()
        else:
            tangent = (points[idx + 1] - points[idx - 1]).normalized()
        up = Vector((0.0, 0.0, 1.0))
        if abs(tangent.dot(up)) > 0.95:
            up = Vector((1.0, 0.0, 0.0))
        side = tangent.cross(up).normalized()
        binorm = side.cross(tangent).normalized()

        ring: list[bmesh.types.BMVert] = []
        for s in range(segments):
            ang = 2.0 * math.pi * float(s) / float(segments)
            offset = (side * math.cos(ang) + binorm * math.sin(ang)) * radius
            ring.append(bm.verts.new(pt + offset))
        rings.append(ring)

    for i in range(len(rings) - 1):
        r0 = rings[i]
        r1 = rings[i + 1]
        for s in range(segments):
            sn = (s + 1) % segments
            face = bm.faces.new((r0[s], r0[sn], r1[sn], r1[s]))
            face.material_index = mat_idx

    cap_start = bm.faces.new(list(reversed(rings[0])))
    cap_start.material_index = mat_idx
    cap_end = bm.faces.new(rings[-1])
    cap_end.material_index = mat_idx


def _add_curved_channel_rail(
    bm: bmesh.types.BMesh,
    pivot: Vector,
    radius: float,
    height: float,
    wall_t: float,
    flange_w: float,
    flange_sign: float,
    segments: int = 7,
    mat_idx: int = 0,
) -> None:
    """Build a 90-degree C-channel rail curving from angle pi (entry -Y) to pi/2 (exit +X)."""
    # Angles from pi (left of pivot, at y=pivot.y) to pi/2 (above pivot, at x=pivot.x)
    half_h = height * 0.5
    r_in = radius - wall_t * 0.5
    r_out = radius + wall_t * 0.5
    r_fl = radius + flange_sign * flange_w

    # Build extruded quad strips per segment for the vertical web + top/bottom flanges
    ring_pts: list[tuple[Vector, Vector, Vector, Vector]] = []
    for i in range(segments + 1):
        t = float(i) / float(segments)
        ang = math.pi - t * (math.pi * 0.5)
        ca = math.cos(ang)
        sa = math.sin(ang)
        radial = Vector((ca, sa, 0.0))
        p_in = pivot + radial * r_in
        p_out = pivot + radial * r_out
        p_fl = pivot + radial * r_fl
        ring_pts.append((p_in, p_out, p_fl, radial))

    def _strip(pts_a: list[Vector], pts_b: list[Vector], z0: float, z1: float) -> None:
        verts_a0 = [bm.verts.new((p.x, p.y, z0)) for p in pts_a]
        verts_a1 = [bm.verts.new((p.x, p.y, z1)) for p in pts_a]
        verts_b0 = [bm.verts.new((p.x, p.y, z0)) for p in pts_b]
        verts_b1 = [bm.verts.new((p.x, p.y, z1)) for p in pts_b]
        for i in range(len(pts_a) - 1):
            quads = [
                (verts_a0[i], verts_a0[i + 1], verts_a1[i + 1], verts_a1[i]),
                (verts_b0[i + 1], verts_b0[i], verts_b1[i], verts_b1[i + 1]),
                (verts_a1[i], verts_a1[i + 1], verts_b1[i + 1], verts_b1[i]),
                (verts_b0[i], verts_b0[i + 1], verts_a0[i + 1], verts_a0[i]),
            ]
            for q in quads:
                f = bm.faces.new(q)
                f.material_index = mat_idx
        f_start = bm.faces.new((verts_b0[0], verts_a0[0], verts_a1[0], verts_b1[0]))
        f_start.material_index = mat_idx
        f_end = bm.faces.new((verts_a0[-1], verts_b0[-1], verts_b1[-1], verts_a1[-1]))
        f_end.material_index = mat_idx

    pts_in = [p[0] for p in ring_pts]
    pts_out = [p[1] for p in ring_pts]
    pts_fl = [p[2] for p in ring_pts]

    # Vertical web
    _strip(pts_in, pts_out, -half_h, half_h)
    # Top and bottom inward flanges
    if flange_sign > 0.0:
        _strip(pts_out, pts_fl, half_h - wall_t, half_h)
        _strip(pts_out, pts_fl, -half_h, -half_h + wall_t)
    else:
        _strip(pts_fl, pts_in, half_h - wall_t, half_h)
        _strip(pts_fl, pts_in, -half_h, -half_h + wall_t)


def _finalize_bmesh_obj(
    name: str,
    bm: bmesh.types.BMesh,
    materials: list[bpy.types.Material],
    bevel_width: float = 0.0,
    smooth_angle: float = 38.0,
) -> bpy.types.Object:
    """Convert bmesh to a linked Blender mesh object with materials, optional bevel, and EdgeSplit."""
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    for mat in materials:
        obj.data.materials.append(mat)

    if bevel_width > 0.0:
        bevel_sharp_edges(obj, width=bevel_width, angle_deg=35.0)
    set_smooth_by_angle(obj, angle_deg=smooth_angle)
    return obj


def build_cable_tray_straight_2m() -> None:
    """Build 0.40x2.00x0.12m galvanized cable ladder tray."""
    reset_scene()
    bm = bmesh.new()
    mat_galv = get_mat("galvanized_steel")
    mat_rust = get_mat("rusted_steel")

    tray_w = 0.40
    tray_l = 2.00
    tray_h = 0.12
    rail_t = 0.018
    flange_w = 0.042

    # Two C-channel side rails along Y
    for side in (-1.0, 1.0):
        rx = side * (tray_w * 0.5 - rail_t * 0.5)
        _add_box(bm, rx, 0.0, 0.0, rail_t, tray_l, tray_h, mat_idx=0)
        fx = side * (tray_w * 0.5 - flange_w * 0.5)
        _add_box(bm, fx, 0.0, tray_h * 0.5 - rail_t * 0.5, flange_w, tray_l, rail_t, mat_idx=0)
        _add_box(bm, fx, 0.0, -tray_h * 0.5 + rail_t * 0.5, flange_w, tray_l, rail_t, mat_idx=0)

    # 8 perforated/ribbed cross rungs spaced evenly along 2.0m
    rung_w = tray_w - rail_t * 2.0
    for i in range(8):
        ry = -0.875 + float(i) * 0.25
        _add_box(bm, 0.0, ry, -tray_h * 0.5 + 0.022, rung_w, 0.032, 0.024, mat_idx=0)

    # End splice plates & bolts
    for end_y in (-0.97, 0.97):
        for side in (-1.0, 1.0):
            sx = side * (tray_w * 0.5 - rail_t - 0.005)
            _add_box(bm, sx, end_y, 0.0, 0.010, 0.06, 0.075, mat_idx=1)

    obj = _finalize_bmesh_obj(
        "cable_tray_straight_2m",
        bm,
        [mat_galv, mat_rust],
        bevel_width=0.0,
    )
    finalize_and_export(
        [obj],
        category=CATEGORY,
        slug="cable_tray_straight_2m",
        tri_budget=600,
        collision_hint=COLLISION_HINT,
        layer=LAYER,
    )


def build_cable_tray_elbow_90() -> None:
    """Build 0.70x0.70x0.12m 90-degree horizontal cable tray turn."""
    reset_scene()
    bm = bmesh.new()
    mat_galv = get_mat("galvanized_steel")
    mat_rust = get_mat("rusted_steel")

    # Pivot at (+0.35, -0.35, 0.0):
    # Inner rail R=0.30 (x=+0.05 at y=-0.35, y=-0.05 at x=+0.35)
    # Outer rail R=0.70 (x=-0.35 at y=-0.35, y=+0.35 at x=+0.35)
    pivot = Vector((0.35, -0.35, 0.0))
    tray_h = 0.12
    wall_t = 0.018
    flange_w = 0.042

    _add_curved_channel_rail(
        bm, pivot, radius=0.30 + wall_t * 0.5, height=tray_h, wall_t=wall_t,
        flange_w=flange_w, flange_sign=1.0, segments=7, mat_idx=0,
    )
    _add_curved_channel_rail(
        bm, pivot, radius=0.70 - wall_t * 0.5, height=tray_h, wall_t=wall_t,
        flange_w=flange_w, flange_sign=-1.0, segments=7, mat_idx=0,
    )

    # 5 radial cross rungs spanning from inner to outer rail
    rung_len = 0.40 - wall_t * 2.0
    for i in range(5):
        t = (float(i) + 0.5) / 5.0
        ang = math.pi - t * (math.pi * 0.5)
        mid = pivot + Vector((math.cos(ang), math.sin(ang), 0.0)) * 0.50
        rot = Matrix.Rotation(ang, 4, "Z")
        xform = (
            Matrix.Translation((mid.x, mid.y, -tray_h * 0.5 + 0.022))
            @ rot
            @ Matrix.Diagonal((rung_len, 0.032, 0.024, 1.0))
        )
        ret = bmesh.ops.create_cube(bm, size=1.0, matrix=xform)
        vset = set(ret["verts"])
        for f in bm.faces:
            if all(v in vset for v in f.verts):
                f.material_index = 0

    # Corner splice plates at entry (y=-0.34) and exit (x=+0.34)
    for rx in (-0.325, 0.025):
        _add_box(bm, rx, -0.33, 0.0, 0.012, 0.04, 0.075, mat_idx=1)
    for ry in (-0.025, 0.325):
        _add_box(bm, 0.33, ry, 0.0, 0.04, 0.012, 0.075, mat_idx=1)

    obj = _finalize_bmesh_obj(
        "cable_tray_elbow_90",
        bm,
        [mat_galv, mat_rust],
        bevel_width=0.0,
    )
    finalize_and_export(
        [obj],
        category=CATEGORY,
        slug="cable_tray_elbow_90",
        tri_budget=800,
        collision_hint=COLLISION_HINT,
        layer=LAYER,
    )


def _add_wall_bracket_geometry(
    bm: bmesh.types.BMesh,
    cy: float,
    x_wall: float,
    arm_depth: float,
    spine_h: float,
    tier_zs: list[float],
    mat_spine: int,
    mat_arm: int,
    mat_insul: int,
) -> None:
    """Append a 5-tier vertical wall cable bracket at Y=cy into bm."""
    spine_w = 0.06
    spine_d = 0.035
    _add_box(bm, x_wall + spine_d * 0.5, cy, 0.0, spine_d, spine_w, spine_h, mat_idx=mat_spine)

    # Top and bottom wall anchor plates
    for az in (-spine_h * 0.5 + 0.04, spine_h * 0.5 - 0.04):
        _add_box(bm, x_wall + 0.008, cy, az, 0.016, 0.10, 0.08, mat_idx=mat_spine)

    # 5 horizontal cantilever arms + insulator saddles
    for tz in tier_zs:
        _add_box(
            bm,
            x_wall + spine_d + (arm_depth - spine_d) * 0.5,
            cy,
            tz - 0.032,
            arm_depth - spine_d,
            0.036,
            0.026,
            mat_idx=mat_arm,
        )
        # Diagonal under-gusset
        _add_box(bm, x_wall + spine_d + 0.028, cy, tz - 0.056, 0.045, 0.024, 0.024, mat_idx=mat_spine)
        # Orange PVC insulator pad on top of arm
        _add_box(
            bm,
            x_wall + spine_d + (arm_depth - spine_d) * 0.52,
            cy,
            tz - 0.014,
            arm_depth - spine_d - 0.02,
            0.046,
            0.014,
            mat_idx=mat_insul,
        )


def build_cable_bundle_straight_6m() -> None:
    """Build 0.35x6.00x1.80m 5-tier tunnel wall high-voltage cable bundle array with wall brackets."""
    reset_scene()
    bm = bmesh.new()
    mat_cable = get_mat("cable_rubber")
    mat_rust = get_mat("rusted_steel")
    mat_painted = get_mat("painted_metal")
    mat_orange = get_mat("safety_orange")

    x_wall = -0.175
    arm_depth = 0.35
    spine_h = 1.80
    tier_zs = [-0.72, -0.36, 0.0, 0.36, 0.72]
    bracket_ys = [-2.25, -0.75, 0.75, 2.25]

    for by in bracket_ys:
        _add_wall_bracket_geometry(
            bm,
            cy=by,
            x_wall=x_wall,
            arm_depth=arm_depth,
            spine_h=spine_h,
            tier_zs=tier_zs,
            mat_spine=1,
            mat_arm=2,
            mat_insul=3,
        )

    # 5 tiers x 2 heavy HV rubber cables spanning full 6.00m with subtle sag between brackets
    y_samples = [-3.0, -2.25, -1.5, -0.75, 0.0, 0.75, 1.5, 2.25, 3.0]
    sag_at_sample = [0.008, 0.0, 0.014, 0.0, 0.014, 0.0, 0.014, 0.0, 0.008]
    cable_xs = [x_wall + 0.14, x_wall + 0.25]
    cable_r = 0.028

    for tz in tier_zs:
        for cx in cable_xs:
            pts = [
                Vector((cx, y_samples[i], tz + cable_r * 0.7 - sag_at_sample[i]))
                for i in range(len(y_samples))
            ]
            _add_swept_tube(bm, pts, radius=cable_r, segments=6, mat_idx=0)

        # Orange high-voltage clamp straps at the 4 brackets
        for by in bracket_ys:
            _add_box(bm, x_wall + 0.195, by, tz + 0.042, 0.18, 0.036, 0.014, mat_idx=3)

    obj = _finalize_bmesh_obj(
        "cable_bundle_straight_6m",
        bm,
        [mat_cable, mat_rust, mat_painted, mat_orange],
        bevel_width=0.0,
    )
    finalize_and_export(
        [obj],
        category=CATEGORY,
        slug="cable_bundle_straight_6m",
        tri_budget=2400,
        collision_hint=COLLISION_HINT,
        layer=LAYER,
    )


def build_cable_wall_bracket() -> None:
    """Build 0.22x0.10x1.90m vertical steel rack spine with 5 horizontal insulator arms."""
    reset_scene()
    bm = bmesh.new()
    mat_rust = get_mat("rusted_steel")
    mat_galv = get_mat("galvanized_steel")
    mat_orange = get_mat("safety_orange")

    tier_zs = [-0.76, -0.38, 0.0, 0.38, 0.76]
    _add_wall_bracket_geometry(
        bm,
        cy=0.0,
        x_wall=-0.11,
        arm_depth=0.22,
        spine_h=1.90,
        tier_zs=tier_zs,
        mat_spine=0,
        mat_arm=1,
        mat_insul=2,
    )

    # 4 hex anchor bolts on top/bottom plates
    for az in (-0.91, 0.91):
        for ay in (-0.032, 0.032):
            _add_cyl(bm, -0.092, ay, az, radius=0.009, depth=0.018, segments=6, axis="X", mat_idx=0)

    obj = _finalize_bmesh_obj(
        "cable_wall_bracket",
        bm,
        [mat_rust, mat_galv, mat_orange],
        bevel_width=0.0,
    )
    finalize_and_export(
        [obj],
        category=CATEGORY,
        slug="cable_wall_bracket",
        tri_budget=800,
        collision_hint=COLLISION_HINT,
        layer=LAYER,
    )


def build_conduit_run_2m() -> None:
    """Build 0.18x2.00x0.08m twin ribbed steel electrical conduits with wall saddle straps."""
    reset_scene()
    bm = bmesh.new()
    mat_conduit = get_mat("conduit_metal")
    mat_galv = get_mat("galvanized_steel")
    mat_rust = get_mat("rusted_steel")

    pipe_xs = [-0.042, 0.042]
    pipe_r = 0.022
    pipe_z = 0.008

    for px in pipe_xs:
        _add_cyl(bm, px, 0.0, pipe_z, radius=pipe_r, depth=2.00, segments=8, axis="Y", mat_idx=0)
        # Ribbed coupling collars along each conduit
        for cy in (-0.80, -0.30, 0.30, 0.80):
            _add_cyl(bm, px, cy, pipe_z, radius=pipe_r + 0.006, depth=0.045, segments=8, axis="Y", mat_idx=1)

    # 3 twin-pipe wall saddle straps spanning X=0.18m, Z=0.08m
    for sy in (-0.70, 0.0, 0.70):
        # Back mounting bar
        _add_box(bm, 0.0, sy, -0.032, 0.18, 0.032, 0.016, mat_idx=2)
        # Over-pipe U-strap bridge
        _add_box(bm, 0.0, sy, pipe_z + pipe_r + 0.008, 0.125, 0.026, 0.012, mat_idx=1)
        for sx in (-0.072, 0.0, 0.072):
            _add_box(bm, sx, sy, -0.002, 0.012, 0.026, 0.056, mat_idx=1)

    obj = _finalize_bmesh_obj(
        "conduit_run_2m",
        bm,
        [mat_conduit, mat_galv, mat_rust],
        bevel_width=0.0,
    )
    finalize_and_export(
        [obj],
        category=CATEGORY,
        slug="conduit_run_2m",
        tri_budget=600,
        collision_hint=COLLISION_HINT,
        layer=LAYER,
    )


def build_junction_box_wall() -> None:
    """Build 0.36x0.18x0.44m cast metal wall junction box with bolted lid and conduit glands."""
    reset_scene()
    bm = bmesh.new()
    mat_painted = get_mat("painted_metal")
    mat_rust = get_mat("rusted_steel")
    mat_galv = get_mat("galvanized_steel")
    mat_rubber = get_mat("cable_rubber")
    mat_orange = get_mat("safety_orange")

    # Main cast enclosure body (back at y=-0.09, front lid at y=+0.09)
    _add_box(bm, 0.0, -0.025, 0.0, 0.30, 0.13, 0.36, mat_idx=0)
    # Rubber gasket seam
    _add_box(bm, 0.0, 0.044, 0.0, 0.31, 0.012, 0.37, mat_idx=3)
    # Bolted front lid
    _add_box(bm, 0.0, 0.068, 0.0, 0.32, 0.036, 0.38, mat_idx=0)
    # Front hazard warning plate
    _add_box(bm, 0.0, 0.088, 0.03, 0.14, 0.004, 0.10, mat_idx=4)

    # 4 side wall-mounting lugs (reaching X=0.36m total)
    for lx in (-0.16, 0.16):
        for lz in (-0.13, 0.13):
            _add_box(bm, lx, -0.075, lz, 0.04, 0.03, 0.05, mat_idx=1)

    # 6 hex bolts on front lid
    for bx in (-0.13, 0.13):
        for bz in (-0.15, 0.0, 0.15):
            _add_cyl(bm, bx, 0.085, bz, radius=0.009, depth=0.010, segments=6, axis="Y", mat_idx=1)

    # Top and bottom threaded conduit glands (reaching Z=0.44m total: -0.22 to +0.22)
    for gx in (-0.08, 0.08):
        for gz_sign in (-1.0, 1.0):
            _add_cyl(bm, gx, -0.02, gz_sign * 0.195, radius=0.024, depth=0.035, segments=8, axis="Z", mat_idx=2)
            _add_cyl(bm, gx, -0.02, gz_sign * 0.212, radius=0.017, depth=0.016, segments=8, axis="Z", mat_idx=1)

    obj = _finalize_bmesh_obj(
        "junction_box_wall",
        bm,
        [mat_painted, mat_rust, mat_galv, mat_rubber, mat_orange],
        bevel_width=0.0,
    )
    finalize_and_export(
        [obj],
        category=CATEGORY,
        slug="junction_box_wall",
        tri_budget=800,
        collision_hint=COLLISION_HINT,
        layer=LAYER,
    )


def build_cable_sag_span_4m() -> None:
    """Build 0.24x4.00x0.55m catenary-draped twin thick black rubber power cables between two cleats."""
    reset_scene()
    bm = bmesh.new()
    mat_cable = get_mat("cable_rubber")
    mat_rust = get_mat("rusted_steel")
    mat_galv = get_mat("galvanized_steel")
    mat_orange = get_mat("safety_orange")

    # Z bounds: [-0.275, +0.275] -> 0.55m; Y bounds: [-2.00, +2.00] -> 4.00m; X bounds: [-0.12, +0.12] -> 0.24m
    z_top = 0.275
    z_sag_low = -0.247  # minus cable radius 0.028 => -0.275
    cable_r = 0.028
    cable_xs = [-0.055, 0.055]

    # Two wall/ceiling mounting cleats at Y = -1.94 and +1.94
    for end_sign in (-1.0, 1.0):
        cy = end_sign * 1.94
        _add_box(bm, 0.0, cy, z_top - 0.035, 0.24, 0.12, 0.07, mat_idx=1)
        _add_box(bm, 0.0, cy - end_sign * 0.02, z_top - 0.075, 0.18, 0.08, 0.04, mat_idx=2)
        for cx in cable_xs:
            _add_cyl(bm, cx, cy - end_sign * 0.05, z_top - 0.075, radius=0.036, depth=0.045, segments=8, axis="Y", mat_idx=3)

    # Twin catenary-draped cables (13 points = 12 segments)
    num_pts = 13
    y_start = -1.92
    y_end = 1.92
    z_anchor = z_top - 0.075
    sag_drop = z_anchor - z_sag_low

    for cx in cable_xs:
        pts: list[Vector] = []
        for i in range(num_pts):
            t = float(i) / float(num_pts - 1)
            u = 2.0 * t - 1.0  # -1 .. +1
            py = y_start + t * (y_end - y_start)
            # Parabolic catenary approximation
            pz = z_anchor - sag_drop * (1.0 - u * u)
            pts.append(Vector((cx, py, pz)))
        _add_swept_tube(bm, pts, radius=cable_r, segments=8, mat_idx=0)

    obj = _finalize_bmesh_obj(
        "cable_sag_span_4m",
        bm,
        [mat_cable, mat_rust, mat_galv, mat_orange],
        bevel_width=0.0,
    )
    finalize_and_export(
        [obj],
        category=CATEGORY,
        slug="cable_sag_span_4m",
        tri_budget=1200,
        collision_hint=COLLISION_HINT,
        layer=LAYER,
    )


def main() -> None:
    """Build and export all 7 Subway Kit wire, cable tray, conduit, and junction box assets."""
    build_cable_tray_straight_2m()
    build_cable_tray_elbow_90()
    build_cable_bundle_straight_6m()
    build_cable_wall_bracket()
    build_conduit_run_2m()
    build_junction_box_wall()
    build_cable_sag_span_4m()
    print("[SubwayKit] All 7 wire assets built and exported successfully.")


if __name__ == "__main__":
    main()
