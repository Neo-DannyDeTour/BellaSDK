"""Wave 4B procedural Blender generator for HL2 Vertical (Ladders, Elevators) & Rails prefabs.

Run headless via:
    python3 tools/blender/run.py tools/blender/prefabs/wave4_vertical_rails.py

Outputs:
- assets/models/prefabs/vertical/*.glb + prefabs/vertical/*.tscn (9 pieces)
- assets/models/prefabs/rails/*.glb + prefabs/rails/*.tscn (4 pieces)
"""

from __future__ import annotations

import math
from pathlib import Path
import sys

import bmesh
from mathutils import Matrix

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

from common_prefab import (  # noqa: E402
    add_box,
    clean_scene,
    create_mesh_object,
    export_prefab_glb,
)
from generate_tscns import (  # noqa: E402
    BoxCollider,
    ColliderSpec,
    PrefabTscnSpec,
    REPO_ROOT,
    blender_to_godot,
    write_prefab_tscn,
)

VERTICAL_GLB_DIR: Path = REPO_ROOT / "assets" / "models" / "prefabs" / "vertical"
RAILS_GLB_DIR: Path = REPO_ROOT / "assets" / "models" / "prefabs" / "rails"

RAIL_GAUGE: float = 1.435
RAIL_HALF_GAUGE: float = 0.5 * RAIL_GAUGE
RAIL_W: float = 0.07
RAIL_H: float = 0.12
TIE_W: float = 2.40
TIE_L: float = 0.18
TIE_H: float = 0.08


def _add_rot_box(
    bm: bmesh.types.BMesh,
    size_xyz: tuple[float, float, float],
    center_xyz: tuple[float, float, float],
    rot_z_rad: float = 0.0,
) -> None:
    """Add a Z-rotated box into `bm`."""
    sx, sy, sz = size_xyz
    cx, cy, cz = center_xyz
    mat = (
        Matrix.Translation((cx, cy, cz))
        @ Matrix.Rotation(rot_z_rad, 4, "Z")
        @ Matrix.Diagonal((sx, sy, sz, 1.0))
    )
    bmesh.ops.create_cube(bm, size=1.0, matrix=mat)


def _add_swept_rail(
    bm: bmesh.types.BMesh,
    pts_xy: list[tuple[float, float]],
    width: float,
    z0: float,
    z1: float,
) -> None:
    """Sweep a rectangular rail cross-section along a 2D polyline in XY."""
    n = len(pts_xy)
    if n < 2:
        return
    hw = 0.5 * width
    rings: list[list[bmesh.types.BMVert]] = []
    for i, (px, py) in enumerate(pts_xy):
        if i == 0:
            dx, dy = pts_xy[1][0] - px, pts_xy[1][1] - py
        elif i == n - 1:
            dx, dy = px - pts_xy[i - 1][0], py - pts_xy[i - 1][1]
        else:
            dx, dy = pts_xy[i + 1][0] - pts_xy[i - 1][0], pts_xy[i + 1][1] - pts_xy[i - 1][1]
        length = math.hypot(dx, dy)
        if length < 1e-6:
            nx, ny = 1.0, 0.0
        else:
            nx, ny = -dy / length, dx / length
        v0 = bm.verts.new((px - nx * hw, py - ny * hw, z0))
        v1 = bm.verts.new((px + nx * hw, py + ny * hw, z0))
        v2 = bm.verts.new((px + nx * hw, py + ny * hw, z1))
        v3 = bm.verts.new((px - nx * hw, py - ny * hw, z1))
        rings.append([v0, v1, v2, v3])

    for i in range(n - 1):
        r0, r1 = rings[i], rings[i + 1]
        for k in range(4):
            kn = (k + 1) % 4
            bm.faces.new((r0[k], r0[kn], r1[kn], r1[k]))
    bm.faces.new((rings[0][0], rings[0][3], rings[0][2], rings[0][1]))
    bm.faces.new((rings[-1][0], rings[-1][1], rings[-1][2], rings[-1][3]))


def _box_from_blender(
    name: str,
    size_xyz_blender: tuple[float, float, float],
    center_xyz_blender: tuple[float, float, float],
    rot_z_deg: float = 0.0,
) -> BoxCollider:
    """Convert a Blender-space box (X, Y, Z) to Godot-space BoxCollider (X, Z, -Y)."""
    sx, sy, sz = size_xyz_blender
    gx, gy, gz = blender_to_godot(*center_xyz_blender)
    return BoxCollider(name=name, size=(sx, sz, sy), pos=(gx, gy, gz), rot_y_deg=rot_z_deg)


# ---------------------------------------------------------------------------
# 1. Ladders (res://prefabs/vertical/)
# ---------------------------------------------------------------------------


def build_ladder(
    height: float,
    material_key: str,
    rail_w: float = 0.04,
    rail_d: float = 0.06,
    rung_h: float = 0.03,
    rung_d: float = 0.03,
) -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """Standard side-rail ladder: width 0.55m, rung spacing 0.30m."""
    bm = bmesh.new()
    width = 0.55
    half_x = 0.5 * (width - rail_w)

    add_box(bm, (rail_w, rail_d, height), (-half_x, 0.0, 0.5 * height))
    add_box(bm, (rail_w, rail_d, height), (half_x, 0.0, 0.5 * height))

    rung_span = width - 2.0 * rail_w + 0.01
    z = 0.25
    while z <= height - 0.15:
        add_box(bm, (rung_span, rung_d, rung_h), (0.0, 0.0, z))
        z += 0.30

    colliders: list[ColliderSpec] = [
        _box_from_blender("Ladder", (width, rail_d, height), (0.0, 0.0, 0.5 * height))
    ]
    return bm, 0.0, material_key, colliders, True


def build_ladder_rung_2m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """Wall-mounted individual U-rungs (2.0m H, 0.55m W, 0.30m spacing, no side rails)."""
    bm = bmesh.new()
    height = 2.0
    width = 0.55
    depth = 0.14
    bar = 0.03
    half_x = 0.5 * (width - bar)

    z = 0.25
    while z <= height - 0.15:
        # Front horizontal rung bar + 2 standoff arms to wall (+Y back face).
        add_box(bm, (width, bar, bar), (0.0, -0.5 * (depth - bar), z))
        add_box(bm, (bar, depth - bar, bar), (-half_x, 0.5 * bar, z))
        add_box(bm, (bar, depth - bar, bar), (half_x, 0.5 * bar, z))
        z += 0.30

    # Anchor tiny base tabs at z=0 so min_z == 0.0 cleanly (matching 2.0m module height).
    add_box(bm, (bar, bar, 0.25), (-half_x, 0.5 * (depth - bar), 0.125))
    add_box(bm, (bar, bar, 0.25), (half_x, 0.5 * (depth - bar), 0.125))

    colliders: list[ColliderSpec] = [
        _box_from_blender("LadderRungs", (width, depth, height), (0.0, 0.0, 0.5 * height))
    ]
    return bm, 0.0, "mep_dark", colliders, True


# ---------------------------------------------------------------------------
# 2. Elevator Static Shells (res://prefabs/vertical/)
# ---------------------------------------------------------------------------


def _build_elevator_shell_colliders(
    w: float,
    d: float,
    h: float,
    wall_t: float,
    floor_h: float,
    roof_h: float,
    door_w: float,
    door_h: float,
) -> list[ColliderSpec]:
    """Hollow walkable interior colliders with open front doorway (at Blender -Y / Godot +Z)."""
    hw, hd = 0.5 * w, 0.5 * d
    inner_h = h - floor_h - roof_h
    inner_zc = floor_h + 0.5 * inner_h
    jamb_w = 0.5 * (w - door_w)
    header_z0 = floor_h + door_h
    header_h = (h - roof_h) - header_z0

    cols: list[ColliderSpec] = []
    if floor_h > 0.0:
        cols.append(_box_from_blender("Floor", (w, d, floor_h), (0.0, 0.0, 0.5 * floor_h)))
    if roof_h > 0.0:
        cols.append(_box_from_blender("Roof", (w, d, roof_h), (0.0, 0.0, h - 0.5 * roof_h)))

    cols.append(_box_from_blender("WallBack", (w, wall_t, inner_h), (0.0, hd - 0.5 * wall_t, inner_zc)))
    cols.append(_box_from_blender("WallLeft", (wall_t, d, inner_h), (-hw + 0.5 * wall_t, 0.0, inner_zc)))
    cols.append(_box_from_blender("WallRight", (wall_t, d, inner_h), (hw - 0.5 * wall_t, 0.0, inner_zc)))

    if jamb_w > 1e-4:
        jamb_xc = hw - 0.5 * jamb_w
        cols.append(_box_from_blender("FrontJambL", (jamb_w, wall_t, inner_h), (-jamb_xc, -hd + 0.5 * wall_t, inner_zc)))
        cols.append(_box_from_blender("FrontJambR", (jamb_w, wall_t, inner_h), (jamb_xc, -hd + 0.5 * wall_t, inner_zc)))
    if header_h > 1e-4:
        cols.append(
            _box_from_blender(
                "FrontHeader",
                (door_w, wall_t, header_h),
                (0.0, -hd + 0.5 * wall_t, header_z0 + 0.5 * header_h),
            )
        )
    return cols


def build_elevator_cage_2x2() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """2m x 2m x 2.6m industrial cage with corner posts, railings, and 1.2m x 2.2m front doorway."""
    bm = bmesh.new()
    w, d, h = 2.0, 2.0, 2.6
    floor_h, roof_h, post = 0.12, 0.10, 0.10
    door_w, door_h = 1.2, 2.2
    hw, hd = 0.5 * w, 0.5 * d
    inner_h = h - floor_h - roof_h
    inner_zc = floor_h + 0.5 * inner_h

    # Floor & roof frame.
    add_box(bm, (w, d, floor_h), (0.0, 0.0, 0.5 * floor_h))
    add_box(bm, (w, d, roof_h), (0.0, 0.0, h - 0.5 * roof_h))

    # 4 corner posts + 2 doorway posts.
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            add_box(bm, (post, post, inner_h), (sx * (hw - 0.5 * post), sy * (hd - 0.5 * post), inner_zc))
        add_box(bm, (0.08, post, inner_h), (sx * (0.5 * door_w + 0.04), -hd + 0.5 * post, inner_zc))

    # Front header over doorway.
    header_z0 = floor_h + door_h
    header_h = (h - roof_h) - header_z0
    add_box(bm, (door_w, post, header_h), (0.0, -hd + 0.5 * post, header_z0 + 0.5 * header_h))

    # Waist-high kickplate + mid/top horizontal rails on Back, Left, Right sides.
    kick_h = 0.45
    kick_z = floor_h + 0.5 * kick_h
    add_box(bm, (w - 2.0 * post, 0.05, kick_h), (0.0, hd - 0.5 * post, kick_z))
    add_box(bm, (0.05, d - 2.0 * post, kick_h), (-hw + 0.5 * post, 0.0, kick_z))
    add_box(bm, (0.05, d - 2.0 * post, kick_h), (hw - 0.5 * post, 0.0, kick_z))

    for rail_z in (1.10, 1.75):
        add_box(bm, (w - 2.0 * post, 0.04, 0.05), (0.0, hd - 0.5 * post, rail_z))
        add_box(bm, (0.04, d - 2.0 * post, 0.05), (-hw + 0.5 * post, 0.0, rail_z))
        add_box(bm, (0.04, d - 2.0 * post, 0.05), (hw - 0.5 * post, 0.0, rail_z))

    # Vertical cage bars (3 per closed side).
    bar_h = inner_h - kick_h
    bar_zc = floor_h + kick_h + 0.5 * bar_h
    for off in (-0.45, 0.0, 0.45):
        add_box(bm, (0.03, 0.03, bar_h), (off, hd - 0.5 * post, bar_zc))
        add_box(bm, (0.03, 0.03, bar_h), (-hw + 0.5 * post, off, bar_zc))
        add_box(bm, (0.03, 0.03, bar_h), (hw - 0.5 * post, off, bar_zc))

    colliders = _build_elevator_shell_colliders(w, d, h, post, floor_h, roof_h, door_w, door_h)
    return bm, 0.0, "mep_dark", colliders, True


def build_elevator_freight_3x3() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """3m x 3m x 3.0m heavy freight platform + side frames + overhead beam."""
    bm = bmesh.new()
    w, d, h = 3.0, 3.0, 3.0
    floor_h, roof_h, post = 0.16, 0.16, 0.14
    door_w, door_h = 2.0, 2.4
    hw, hd = 0.5 * w, 0.5 * d
    inner_h = h - floor_h - roof_h
    inner_zc = floor_h + 0.5 * inner_h

    # Heavy floor deck.
    add_box(bm, (w, d, floor_h), (0.0, 0.0, 0.5 * floor_h))

    # Overhead steel perimeter frame + central hoist crossbeam.
    roof_zc = h - 0.5 * roof_h
    add_box(bm, (w, post, roof_h), (0.0, -hd + 0.5 * post, roof_zc))
    add_box(bm, (w, post, roof_h), (0.0, hd - 0.5 * post, roof_zc))
    add_box(bm, (post, d - 2.0 * post, roof_h), (-hw + 0.5 * post, 0.0, roof_zc))
    add_box(bm, (post, d - 2.0 * post, roof_h), (hw - 0.5 * post, 0.0, roof_zc))
    add_box(bm, (w - 2.0 * post, 0.22, roof_h), (0.0, 0.0, roof_zc))

    # 4 heavy corner I-posts + front jamb posts.
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            add_box(bm, (post, post, inner_h), (sx * (hw - 0.5 * post), sy * (hd - 0.5 * post), inner_zc))
        add_box(bm, (0.10, post, inner_h), (sx * (0.5 * door_w + 0.05), -hd + 0.5 * post, inner_zc))

    # Side and back heavy safety barriers (solid base + 2 heavy rails + mid-post).
    kick_h = 0.90
    kick_zc = floor_h + 0.5 * kick_h
    add_box(bm, (w - 2.0 * post, 0.08, kick_h), (0.0, hd - 0.5 * post, kick_zc))
    add_box(bm, (0.08, d - 2.0 * post, kick_h), (-hw + 0.5 * post, 0.0, kick_zc))
    add_box(bm, (0.08, d - 2.0 * post, kick_h), (hw - 0.5 * post, 0.0, kick_zc))

    for rail_z in (1.55, 2.20):
        add_box(bm, (w - 2.0 * post, 0.07, 0.07), (0.0, hd - 0.5 * post, rail_z))
        add_box(bm, (0.07, d - 2.0 * post, 0.07), (-hw + 0.5 * post, 0.0, rail_z))
        add_box(bm, (0.07, d - 2.0 * post, 0.07), (hw - 0.5 * post, 0.0, rail_z))

    add_box(bm, (0.09, 0.09, inner_h), (0.0, hd - 0.5 * post, inner_zc))
    add_box(bm, (0.09, 0.09, inner_h), (-hw + 0.5 * post, 0.0, inner_zc))
    add_box(bm, (0.09, 0.09, inner_h), (hw - 0.5 * post, 0.0, inner_zc))

    colliders = _build_elevator_shell_colliders(w, d, h, post, floor_h, roof_h, door_w, door_h)
    return bm, 0.0, "mep_dark", colliders, True


def build_elevator_silo_2x2() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """2m x 2m x 2.6m enclosed steel elevator car with 1.2m x 2.2m front opening."""
    bm = bmesh.new()
    w, d, h = 2.0, 2.0, 2.6
    floor_h, roof_h, wall_t = 0.12, 0.12, 0.10
    door_w, door_h = 1.2, 2.2
    hw, hd = 0.5 * w, 0.5 * d
    inner_h = h - floor_h - roof_h
    inner_zc = floor_h + 0.5 * inner_h
    jamb_w = 0.5 * (w - door_w)
    header_z0 = floor_h + door_h
    header_h = (h - roof_h) - header_z0

    add_box(bm, (w, d, floor_h), (0.0, 0.0, 0.5 * floor_h))
    add_box(bm, (w, d, roof_h), (0.0, 0.0, h - 0.5 * roof_h))
    add_box(bm, (w, wall_t, inner_h), (0.0, hd - 0.5 * wall_t, inner_zc))
    add_box(bm, (wall_t, d - 2.0 * wall_t, inner_h), (-hw + 0.5 * wall_t, 0.0, inner_zc))
    add_box(bm, (wall_t, d - 2.0 * wall_t, inner_h), (hw - 0.5 * wall_t, 0.0, inner_zc))

    jamb_xc = hw - 0.5 * jamb_w
    add_box(bm, (jamb_w, wall_t, inner_h), (-jamb_xc, -hd + 0.5 * wall_t, inner_zc))
    add_box(bm, (jamb_w, wall_t, inner_h), (jamb_xc, -hd + 0.5 * wall_t, inner_zc))
    add_box(bm, (door_w, wall_t, header_h), (0.0, -hd + 0.5 * wall_t, header_z0 + 0.5 * header_h))

    # Exterior vertical stiffening ribs.
    for off in (-0.5, 0.5):
        add_box(bm, (0.06, 0.04, inner_h), (off, hd + 0.02, inner_zc))
        add_box(bm, (0.04, 0.06, inner_h), (-hw - 0.02, off, inner_zc))
        add_box(bm, (0.04, 0.06, inner_h), (hw + 0.02, off, inner_zc))

    colliders = _build_elevator_shell_colliders(w, d, h, wall_t, floor_h, roof_h, door_w, door_h)
    return bm, 0.0, "mep_dark", colliders, True


def build_elevator_shaft_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """2.5m x 2.5m x 4.0m stackable hollow shaft with 1.2m x 2.2m front doorway + guide rails."""
    bm = bmesh.new()
    w, d, h = 2.5, 2.5, 4.0
    wall_t = 0.15
    door_w, door_h = 1.2, 2.2
    hw, hd = 0.5 * w, 0.5 * d
    jamb_w = 0.5 * (w - door_w)
    header_h = h - door_h

    # Back, Left, Right full-height shaft walls (open top & bottom for stacking).
    add_box(bm, (w, wall_t, h), (0.0, hd - 0.5 * wall_t, 0.5 * h))
    add_box(bm, (wall_t, d - 2.0 * wall_t, h), (-hw + 0.5 * wall_t, 0.0, 0.5 * h))
    add_box(bm, (wall_t, d - 2.0 * wall_t, h), (hw - 0.5 * wall_t, 0.0, 0.5 * h))

    # Front wall with 1.2m x 2.2m doorway cutout.
    jamb_xc = hw - 0.5 * jamb_w
    add_box(bm, (jamb_w, wall_t, h), (-jamb_xc, -hd + 0.5 * wall_t, 0.5 * h))
    add_box(bm, (jamb_w, wall_t, h), (jamb_xc, -hd + 0.5 * wall_t, 0.5 * h))
    add_box(bm, (door_w, wall_t, header_h), (0.0, -hd + 0.5 * wall_t, door_h + 0.5 * header_h))

    # Inner left & right T-section steel guide rails.
    for sx in (-1.0, 1.0):
        inner_x = sx * (hw - wall_t)
        add_box(bm, (0.05, 0.16, h), (inner_x - sx * 0.025, 0.0, 0.5 * h))
        add_box(bm, (0.08, 0.05, h), (inner_x - sx * 0.08, 0.0, 0.5 * h))

    colliders = _build_elevator_shell_colliders(w, d, h, wall_t, 0.0, 0.0, door_w, door_h)
    return bm, 0.0, "mep_dark", colliders, True


# ---------------------------------------------------------------------------
# 3. Train Tracks (res://prefabs/rails/)
# ---------------------------------------------------------------------------


def build_train_track_i_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """4m straight standard-gauge (1.435m) track with timber ties and flat bed collider."""
    bm = bmesh.new()
    length = 4.0
    for sx in (-1.0, 1.0):
        add_box(bm, (RAIL_W, length, RAIL_H), (sx * RAIL_HALF_GAUGE, 0.0, TIE_H + 0.5 * RAIL_H))

    for i in range(8):
        y = -1.75 + i * 0.50
        add_box(bm, (TIE_W, TIE_L, TIE_H), (0.0, y, 0.5 * TIE_H))

    colliders: list[ColliderSpec] = [
        _box_from_blender("Bed", (TIE_W, length, 0.12), (0.0, 0.0, 0.06))
    ]
    return bm, 0.0, "mep_dark", colliders, True


def build_train_track_curve_90() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """4m-radius 90deg curved track (arc center at (-2, -2) so centerline enters +Y and exits -X)."""
    bm = bmesh.new()
    radius = 4.0
    cx, cy = -2.0, -2.0
    segs = 12

    for r in (radius - RAIL_HALF_GAUGE, radius + RAIL_HALF_GAUGE):
        pts = [
            (cx + r * math.cos(0.5 * math.pi * (i / segs)), cy + r * math.sin(0.5 * math.pi * (i / segs)))
            for i in range(segs + 1)
        ]
        _add_swept_rail(bm, pts, RAIL_W, TIE_H, TIE_H + RAIL_H)

    tie_count = 12
    for i in range(tie_count):
        ang = 0.5 * math.pi * ((i + 0.5) / tie_count)
        tx = cx + radius * math.cos(ang)
        ty = cy + radius * math.sin(ang)
        _add_rot_box(bm, (TIE_W, TIE_L, TIE_H), (tx, ty, 0.5 * TIE_H), rot_z_rad=ang)

    # 4 rotated BoxColliders forming a smooth flat walkable bed along the 90deg arc.
    col_segs = 4
    seg_ang = (0.5 * math.pi) / col_segs
    seg_len = 2.0 * (radius + 0.5 * TIE_W) * math.tan(0.5 * seg_ang)
    colliders: list[ColliderSpec] = []
    for i in range(col_segs):
        ang = (i + 0.5) * seg_ang
        px = cx + radius * math.cos(ang)
        py = cy + radius * math.sin(ang)
        colliders.append(
            _box_from_blender(
                f"Bed{i + 1}",
                (TIE_W, seg_len, 0.12),
                (px, py, 0.06),
                rot_z_deg=math.degrees(ang),
            )
        )
    return bm, 35.0, "mep_dark", colliders, False


def build_train_track_x() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """4m x 4m 90deg standard-gauge track crossing."""
    bm = bmesh.new()
    length = 4.0
    # North-South rails + East-West rails.
    for sx in (-1.0, 1.0):
        add_box(bm, (RAIL_W, length, RAIL_H), (sx * RAIL_HALF_GAUGE, 0.0, TIE_H + 0.5 * RAIL_H))
        add_box(bm, (length, RAIL_W, RAIL_H), (0.0, sx * RAIL_HALF_GAUGE, TIE_H + 0.5 * RAIL_H))

    # Central crossing timber pad + outer ties on all 4 arms (no overlap/z-fighting).
    add_box(bm, (2.2, 2.2, TIE_H), (0.0, 0.0, 0.5 * TIE_H))
    for off in (-1.75, -1.35, 1.35, 1.75):
        add_box(bm, (TIE_W, TIE_L, TIE_H), (0.0, off, 0.5 * TIE_H))
        add_box(bm, (TIE_L, TIE_W, TIE_H), (off, 0.0, 0.5 * TIE_H))

    colliders: list[ColliderSpec] = [
        _box_from_blender("BedY", (TIE_W, length, 0.12), (0.0, 0.0, 0.06)),
        _box_from_blender("BedX", (length, TIE_W, 0.12), (0.0, 0.0, 0.06)),
    ]
    return bm, 0.0, "mep_dark", colliders, True


def build_train_track_y() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """4m symmetric Y-switch turnout splitting from (0, -2) to (+/-0.65, +2)."""
    bm = bmesh.new()
    length = 4.0
    segs = 8
    split_x = 0.65

    # Two smooth S-diverging centerlines: x(t) = +/- split_x * t^2 for t in [0, 1], y in [-2, 2].
    for side in (-1.0, 1.0):
        for rail_off in (-RAIL_HALF_GAUGE, RAIL_HALF_GAUGE):
            pts: list[tuple[float, float]] = []
            for i in range(segs + 1):
                t = i / segs
                y = -0.5 * length + t * length
                cx = side * split_x * (t * t)
                # Slope dx/dy = side * 2 * split_x * t / length; normal offset along X approx rail_off.
                pts.append((cx + rail_off, y))
            _add_swept_rail(bm, pts, RAIL_W, TIE_H, TIE_H + RAIL_H)

    # 8 progressively wider timber ties across the switch.
    for i in range(8):
        y = -1.75 + i * 0.50
        t = (y + 2.0) / length
        tie_w = TIE_W + 2.0 * split_x * (t * t)
        add_box(bm, (tie_w, TIE_L, TIE_H), (0.0, y, 0.5 * TIE_H))

    colliders: list[ColliderSpec] = [
        _box_from_blender("Bed", (TIE_W + 2.0 * split_x, length, 0.12), (0.0, 0.0, 0.06))
    ]
    return bm, 35.0, "mep_dark", colliders, True


PIECES = [
    ("vertical", "ladder_metal_2m", lambda: build_ladder(2.0, "mep_dark")),
    ("vertical", "ladder_metal_4m", lambda: build_ladder(4.0, "mep_dark")),
    ("vertical", "ladder_metal_8m", lambda: build_ladder(8.0, "mep_dark")),
    ("vertical", "ladder_wood_3m", lambda: build_ladder(3.0, "accent_orange", 0.05, 0.08, 0.04, 0.03)),
    ("vertical", "ladder_rung_2m", build_ladder_rung_2m),
    ("vertical", "elevator_cage_2x2", build_elevator_cage_2x2),
    ("vertical", "elevator_freight_3x3", build_elevator_freight_3x3),
    ("vertical", "elevator_silo_2x2", build_elevator_silo_2x2),
    ("vertical", "elevator_shaft_4m", build_elevator_shaft_4m),
    ("rails", "train_track_i_4m", build_train_track_i_4m),
    ("rails", "train_track_curve_90", build_train_track_curve_90),
    ("rails", "train_track_x", build_train_track_x),
    ("rails", "train_track_y", build_train_track_y),
]


def main() -> None:
    VERTICAL_GLB_DIR.mkdir(parents=True, exist_ok=True)
    RAILS_GLB_DIR.mkdir(parents=True, exist_ok=True)
    results: list[tuple[str, str, int, int]] = []

    for category, slug, builder in PIECES:
        clean_scene()
        bm, smooth_deg, mat_key, colliders, center_xy = builder()
        obj = create_mesh_object(bm, name="Mesh", smooth_angle_deg=smooth_deg, center_xy=center_xy)
        glb_dir = VERTICAL_GLB_DIR if category == "vertical" else RAILS_GLB_DIR
        glb_path, tris = export_prefab_glb(obj, glb_dir / f"{slug}.glb", center_xy=center_xy)
        tscn_path = write_prefab_tscn(
            PrefabTscnSpec(
                slug=slug,
                category=category,
                material=mat_key,
                colliders=colliders,
                mesh_name="Mesh",
            )
        )
        size_bytes = glb_path.stat().st_size
        results.append((category, slug, tris, size_bytes))
        print(f"[PREFAB] {category}/{slug:24s} tris={tris:4d} glb={size_bytes:5d}B -> {tscn_path.name}")

    total_bytes = sum(b for _, _, _, b in results)
    max_tris = max(t for _, _, t, _ in results)
    print(f"\n[SUMMARY] Built {len(results)} prefabs | max_tris={max_tris} | total_glb={total_bytes}B")


if __name__ == "__main__":
    main()
