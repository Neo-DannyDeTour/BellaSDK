"""Wave 6B procedural Blender generator for Medieval Towers, Gatehouse, Interior & Timber prefabs.

Run headless via:
    python3 tools/blender/run.py tools/blender/prefabs/wave6b_towers_timber.py

Outputs (20 specific files in medieval/ only — never touches other files):
- assets/models/prefabs/medieval/<slug>.glb (20 pieces)
- prefabs/medieval/<slug>.tscn (20 StaticBody3D wrappers)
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
    extrude_profile,
    lathe_profile,
    sample_arc,
)
from generate_tscns import (  # noqa: E402
    BoxCollider,
    ColliderSpec,
    ConvexCollider,
    CylinderCollider,
    PrefabTscnSpec,
    REPO_ROOT,
    blender_to_godot,
    write_prefab_tscn,
)

GLB_DIR: Path = REPO_ROOT / "assets" / "models" / "prefabs" / "medieval"


def _convex_from_blender(name: str, pts_blender: list[tuple[float, float, float]]) -> ConvexCollider:
    return ConvexCollider(name=name, points=tuple(blender_to_godot(*p) for p in pts_blender))


def _box_from_blender(
    name: str,
    size_xyz_blender: tuple[float, float, float],
    center_xyz_blender: tuple[float, float, float],
    rot_z_deg: float = 0.0,
) -> BoxCollider:
    sx, sy, sz = size_xyz_blender
    gx, gy, gz = blender_to_godot(*center_xyz_blender)
    return BoxCollider(name=name, size=(sx, sz, sy), pos=(gx, gy, gz), rot_y_deg=rot_z_deg)


def _triangulate_ngons(bm: bmesh.types.BMesh) -> None:
    ngons = [f for f in bm.faces if len(f.verts) > 4]
    if ngons:
        bmesh.ops.triangulate(bm, faces=ngons)


def _add_prism_quad(
    bm: bmesh.types.BMesh,
    quad_xy: list[tuple[float, float]],
    z0: float,
    z1: float,
) -> list[tuple[float, float, float]]:
    """Create a 6-face hexahedron from a CCW XY quad extruded from z0 to z1; return 8 vertices."""
    bot = [bm.verts.new((x, y, z0)) for (x, y) in quad_xy]
    top = [bm.verts.new((x, y, z1)) for (x, y) in quad_xy]
    bm.faces.new((bot[0], bot[3], bot[2], bot[1]))
    bm.faces.new((top[0], top[1], top[2], top[3]))
    for i in range(4):
        j = (i + 1) % 4
        bm.faces.new((bot[i], bot[j], top[j], top[i]))
    return [(x, y, z0) for (x, y) in quad_xy] + [(x, y, z1) for (x, y) in quad_xy]


def _add_beam_xz(
    bm: bmesh.types.BMesh,
    p0_xz: tuple[float, float],
    p1_xz: tuple[float, float],
    thickness_xz: float,
    depth_y: float,
    y_center: float = 0.0,
) -> list[tuple[float, float, float]]:
    """Add an angled rectangular timber beam in the XZ plane extruded along Y."""
    x0, z0 = p0_xz
    x1, z1 = p1_xz
    dx, dz = x1 - x0, z1 - z0
    length = math.hypot(dx, dz)
    if length < 1e-6:
        return []
    nx, nz = (-dz / length) * (0.5 * thickness_xz), (dx / length) * (0.5 * thickness_xz)
    hy = 0.5 * depth_y
    profile = [(x0 - nx, z0 - nz), (x1 - nx, z1 - nz), (x1 + nx, z1 + nz), (x0 + nx, z0 + nz)]
    front = [bm.verts.new((x, y_center - hy, z)) for (x, z) in profile]
    back = [bm.verts.new((x, y_center + hy, z)) for (x, z) in profile]
    bm.faces.new((front[0], front[1], front[2], front[3]))
    bm.faces.new((back[0], back[3], back[2], back[1]))
    for i in range(4):
        j = (i + 1) % 4
        bm.faces.new((front[i], back[i], back[j], front[j]))
    return [(x, y_center - hy, z) for (x, z) in profile] + [(x, y_center + hy, z) for (x, z) in profile]


# ---------------------------------------------------------------------------
# 1. Towers & Gatehouse (9 pieces)
# ---------------------------------------------------------------------------


def build_med_tower_round_6m_seg() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """6m OD hollow 12-gon stackable tower drum, 4m H, 0.5m wall, front doorway cutout."""
    bm = bmesh.new()
    r_out, r_in, h = 3.0, 2.5, 4.0
    door_h = 2.4
    segs = 12
    step = 2.0 * math.pi / segs
    # Offset by half-step so segment 9 is centered at -pi/2 (-Y / Godot +Z doorway).
    start = -0.5 * math.pi - 0.5 * step
    colliders: list[ColliderSpec] = []

    for i in range(segs):
        a0 = start + i * step
        a1 = start + (i + 1) * step
        quad = [
            (r_in * math.cos(a0), r_in * math.sin(a0)),
            (r_out * math.cos(a0), r_out * math.sin(a0)),
            (r_out * math.cos(a1), r_out * math.sin(a1)),
            (r_in * math.cos(a1), r_in * math.sin(a1)),
        ]
        z0 = door_h if i == 0 else 0.0
        pts = _add_prism_quad(bm, quad, z0, h)
        colliders.append(_convex_from_blender(f"Wall{i + 1:02d}", pts))

    return bm, 35.0, "gothic_stone", colliders, False


def build_med_tower_square_6m_seg() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """6m sq hollow stackable tower segment, 4m H, 0.5m wall, 1.6m x 2.4m doorway cutout."""
    bm = bmesh.new()
    w, h, t = 6.0, 4.0, 0.5
    door_w, door_h = 1.6, 2.4
    hw = 0.5 * w
    jamb_w = 0.5 * (w - door_w)
    jamb_xc = hw - 0.5 * jamb_w
    lintel_h = h - door_h

    add_box(bm, (w, t, h), (0.0, hw - 0.5 * t, 0.5 * h))
    add_box(bm, (t, w - 2.0 * t, h), (-hw + 0.5 * t, 0.0, 0.5 * h))
    add_box(bm, (t, w - 2.0 * t, h), (hw - 0.5 * t, 0.0, 0.5 * h))
    add_box(bm, (jamb_w, t, h), (-jamb_xc, -hw + 0.5 * t, 0.5 * h))
    add_box(bm, (jamb_w, t, h), (jamb_xc, -hw + 0.5 * t, 0.5 * h))
    add_box(bm, (door_w, t, lintel_h), (0.0, -hw + 0.5 * t, door_h + 0.5 * lintel_h))

    colliders: list[ColliderSpec] = [
        _box_from_blender("WallBack", (w, t, h), (0.0, hw - 0.5 * t, 0.5 * h)),
        _box_from_blender("WallLeft", (t, w, h), (-hw + 0.5 * t, 0.0, 0.5 * h)),
        _box_from_blender("WallRight", (t, w, h), (hw - 0.5 * t, 0.0, 0.5 * h)),
        _box_from_blender("FrontJambL", (jamb_w, t, h), (-jamb_xc, -hw + 0.5 * t, 0.5 * h)),
        _box_from_blender("FrontJambR", (jamb_w, t, h), (jamb_xc, -hw + 0.5 * t, 0.5 * h)),
        _box_from_blender("FrontLintel", (door_w, t, lintel_h), (0.0, -hw + 0.5 * t, door_h + 0.5 * lintel_h)),
    ]
    return bm, 0.0, "gothic_stone", colliders, True


def build_med_tower_cap_conical() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """6.4m OD conical roof cap, 4m H (timber shingles -> accent_orange)."""
    bm = bmesh.new()
    r, h = 3.2, 4.0
    profile_rz = [(0.0, 0.0), (r, 0.0), (r, 0.25), (0.0, h)]
    lathe_profile(bm, profile_rz, segments=12, closed_profile=False)

    col_pts: list[tuple[float, float, float]] = [(0.0, 0.0, h)]
    for i in range(12):
        ang = 2.0 * math.pi * (i / 12.0)
        col_pts.append((r * math.cos(ang), r * math.sin(ang), 0.0))
    return bm, 40.0, "accent_orange", [_convex_from_blender("ConeCap", col_pts)], False


def build_med_tower_cap_battlement() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """6.4m OD crenellated circular parapet roof deck, 1.5m H."""
    bm = bmesh.new()
    r_out, r_in = 3.2, 2.75
    deck_h, wall_h, merlon_h = 0.35, 1.05, 1.50
    segs = 12
    step = 2.0 * math.pi / segs

    # Solid circular roof deck.
    lathe_profile(bm, [(0.0, 0.0), (r_out, 0.0), (r_out, deck_h), (0.0, deck_h)], segments=segs)

    colliders: list[ColliderSpec] = [
        CylinderCollider("Deck", radius=r_out, height=deck_h, pos=(0.0, 0.5 * deck_h, 0.0))
    ]
    for i in range(segs):
        a0 = i * step
        a1 = (i + 1) * step
        quad = [
            (r_in * math.cos(a0), r_in * math.sin(a0)),
            (r_out * math.cos(a0), r_out * math.sin(a0)),
            (r_out * math.cos(a1), r_out * math.sin(a1)),
            (r_in * math.cos(a1), r_in * math.sin(a1)),
        ]
        top_z = merlon_h if (i % 2 == 0) else wall_h
        pts = _add_prism_quad(bm, quad, deck_h, top_z)
        colliders.append(_convex_from_blender(f"Parapet{i + 1:02d}", pts))

    return bm, 35.0, "gothic_stone", colliders, False


def build_med_turret_corbelled_2m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """2m dia corbelled corner bartizan turret shell, 3m H."""
    bm = bmesh.new()
    r_out, r_in = 1.0, 0.78
    segs = 12
    # Stepped corbel cone base (z in [0, 0.9]).
    corbel_rz = [
        (0.0, 0.0),
        (0.25, 0.0),
        (0.45, 0.25),
        (0.65, 0.50),
        (0.85, 0.72),
        (r_out, 0.90),
        (0.0, 0.90),
    ]
    lathe_profile(bm, corbel_rz, segments=segs)

    # Hollow upper turret drum with back entry gap (z in [0.9, 3.0]).
    step = 2.0 * math.pi / segs
    start = 0.5 * math.pi - 0.5 * step  # segment 0 faces +Y (castle interior entry)
    colliders: list[ColliderSpec] = [
        CylinderCollider("CorbelBase", radius=0.95, height=0.90, pos=(0.0, 0.45, 0.0))
    ]
    for i in range(segs):
        a0 = start + i * step
        a1 = start + (i + 1) * step
        quad = [
            (r_in * math.cos(a0), r_in * math.sin(a0)),
            (r_out * math.cos(a0), r_out * math.sin(a0)),
            (r_out * math.cos(a1), r_out * math.sin(a1)),
            (r_in * math.cos(a1), r_in * math.sin(a1)),
        ]
        if i == 0:
            pts = _add_prism_quad(bm, quad, 2.55, 3.0)
        else:
            top_z = 3.0 if (i % 2 == 1) else 2.75
            pts = _add_prism_quad(bm, quad, 0.90, top_z)
        colliders.append(_convex_from_blender(f"Drum{i + 1:02d}", pts))

    return bm, 35.0, "gothic_stone", colliders, False


def build_med_gatehouse_arch_6x6() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """6m W x 6m H x 2m D fortified gatehouse bay w/ 3.2m x 3.6m pass-through arch."""
    bm = bmesh.new()
    w, h, d = 6.0, 6.0, 2.0
    arch_r = 1.6
    spring_z = 2.0  # apex = 2.0 + 1.6 = 3.6m
    arch_arc = sample_arc(0.0, spring_z, arch_r, math.pi, 0.0, segments=12)
    profile = [(-3.0, 0.0), (-arch_r, 0.0)] + arch_arc + [(arch_r, 0.0), (3.0, 0.0), (3.0, h), (-3.0, h)]
    extrude_profile(bm, profile, depth=d, axis="Y", center_axis=True, cap=True)
    _triangulate_ngons(bm)

    # Projecting top machicolation/parapet cornice trim.
    add_box(bm, (6.2, 2.2, 0.30), (0.0, 0.0, h - 0.15))

    colliders: list[ColliderSpec] = [
        _box_from_blender("PierLeft", (1.4, d, h), (-2.3, 0.0, 0.5 * h)),
        _box_from_blender("PierRight", (1.4, d, h), (2.3, 0.0, 0.5 * h)),
        _box_from_blender("Lintel", (3.2, d, h - 3.6), (0.0, 0.0, 3.6 + 0.5 * (h - 3.6))),
    ]
    return bm, 40.0, "gothic_stone", colliders, True


def build_med_portcullis_slot_frame() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """3.6m W x 4.0m H heavy stone frame w/ vertical portcullis groove and 2.4x3.2m opening."""
    bm = bmesh.new()
    w, h, d = 3.6, 4.0, 0.80
    open_w, open_h = 2.4, 3.2
    jamb_w = 0.5 * (w - open_w)  # 0.6m
    lintel_h = h - open_h        # 0.8m
    slot_d = 0.16
    half_d = 0.5 * (d - slot_d)  # 0.32m front & back stone cheeks

    # Front & back cheeks flanking the central 0.16m vertical portcullis groove.
    for sy in (-1.0, 1.0):
        yc = sy * (0.5 * slot_d + 0.5 * half_d)
        add_box(bm, (jamb_w, half_d, h), (-(0.5 * open_w + 0.5 * jamb_w), yc, 0.5 * h))
        add_box(bm, (jamb_w, half_d, h), (0.5 * open_w + 0.5 * jamb_w, yc, 0.5 * h))
        add_box(bm, (open_w, half_d, lintel_h), (0.0, yc, open_h + 0.5 * lintel_h))

    # Solid outer backing along the groove sides (leaves 0.14m deep inner vertical slot).
    outer_w = jamb_w - 0.14
    for sx in (-1.0, 1.0):
        add_box(bm, (outer_w, slot_d, h), (sx * (0.5 * w - 0.5 * outer_w), 0.0, 0.5 * h))

    colliders: list[ColliderSpec] = [
        _box_from_blender("JambL", (jamb_w, d, h), (-(0.5 * open_w + 0.5 * jamb_w), 0.0, 0.5 * h)),
        _box_from_blender("JambR", (jamb_w, d, h), (0.5 * open_w + 0.5 * jamb_w, 0.0, 0.5 * h)),
        _box_from_blender("Lintel", (open_w, d, lintel_h), (0.0, 0.0, open_h + 0.5 * lintel_h)),
    ]
    return bm, 0.0, "gothic_stone", colliders, True


def build_med_drawbridge_deck_4x8() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """4m W x 8m L x 0.25m thick timber plank bridge deck w/ side beams (accent_orange)."""
    bm = bmesh.new()
    w, length, h = 4.0, 8.0, 0.25
    beam_w = 0.22

    # Main planked deck + heavy side curb beams + underside cross-beams + chain anchor blocks.
    add_box(bm, (w - 2.0 * beam_w, length, 0.16), (0.0, 0.0, 0.14))
    for sx in (-1.0, 1.0):
        add_box(bm, (beam_w, length, h), (sx * (0.5 * w - 0.5 * beam_w), 0.0, 0.5 * h))
        add_box(bm, (0.18, 0.24, 0.16), (sx * (0.5 * w - 0.14), 3.4, h + 0.08))
    for y in (-3.2, -1.6, 0.0, 1.6, 3.2):
        add_box(bm, (w - 2.0 * beam_w, 0.20, 0.08), (0.0, y, 0.04))

    colliders: list[ColliderSpec] = [
        _box_from_blender("Deck", (w, length, h), (0.0, 0.0, 0.5 * h))
    ]
    return bm, 0.0, "accent_orange", colliders, True


def build_med_barbican_wall_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """4m W x 4m H sloped-base talus/battered defense wall."""
    bm = bmesh.new()
    # YZ profile: battered front slope at -Y from -0.80 at base to -0.45 at z=1.8, vertical back at +0.45.
    profile = [(-0.80, 0.0), (0.45, 0.0), (0.45, 4.0), (-0.45, 4.0), (-0.45, 1.8)]
    extrude_profile(bm, profile, depth=4.0, axis="X", center_axis=True, cap=True)
    _triangulate_ngons(bm)

    # Shift collider points to match center_xy=True (centroid of y in [-0.80, 0.45] is -0.175 -> shift +0.175).
    dy = 0.175
    pts = [(-2.0, y + dy, z) for (y, z) in profile] + [(2.0, y + dy, z) for (y, z) in profile]
    return bm, 0.0, "gothic_stone", [_convex_from_blender("BarbicanWall", pts)], True


# ---------------------------------------------------------------------------
# 2. Stairs & Interior (7 pieces)
# ---------------------------------------------------------------------------


def build_med_spiral_newel_stair_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """Clockwise defensive stone spiral stair around 0.4m newel post, 3m dia, 4m H, 20 steps."""
    bm = bmesh.new()
    steps = 20
    rise = 0.20
    height = steps * rise
    r_pole = 0.20  # 0.4m diameter newel post
    r_in = 0.18
    r_out = 1.50   # 3.0m outer diameter
    step_ang = (2.0 * math.pi) / steps

    lathe_profile(bm, [(0.0, 0.0), (r_pole, 0.0), (r_pole, height), (0.0, height)], segments=12)

    colliders: list[ColliderSpec] = [
        CylinderCollider("Newel", radius=r_pole, height=height, pos=(0.0, 0.5 * height, 0.0))
    ]
    for i in range(steps):
        # Clockwise ascent in Blender Z-up -> angle decreases with height.
        a0 = -i * step_ang
        a1 = -(i + 1) * step_ang
        z0 = i * rise
        z1 = (i + 1) * rise
        # CCW quad order in XY when a1 < a0: (in, a1) -> (out, a1) -> (out, a0) -> (in, a0).
        quad = [
            (r_in * math.cos(a1), r_in * math.sin(a1)),
            (r_out * math.cos(a1), r_out * math.sin(a1)),
            (r_out * math.cos(a0), r_out * math.sin(a0)),
            (r_in * math.cos(a0), r_in * math.sin(a0)),
        ]
        pts = _add_prism_quad(bm, quad, z0, z1)
        colliders.append(_convex_from_blender(f"Step{i + 1:02d}", pts))

    return bm, 35.0, "gothic_stone", colliders, False


def build_med_stone_stair_straight_2m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """2m W x 2m H x 3m L heavy stone steps w/ side cheek walls."""
    bm = bmesh.new()
    steps = 10
    rise, tread = 0.20, 0.30
    length = steps * tread  # 3.0m
    height = steps * rise   # 2.0m
    hl = 0.5 * length
    cheek_w = 0.22
    step_w = 2.0 - 2.0 * cheek_w  # 1.56m

    # Stepped core extruded along X.
    step_profile: list[tuple[float, float]] = [(-hl, 0.0)]
    for i in range(steps):
        step_profile.append((-hl + i * tread, (i + 1) * rise))
        step_profile.append((-hl + (i + 1) * tread, (i + 1) * rise))
    step_profile.append((hl, 0.0))
    extrude_profile(bm, step_profile, depth=step_w, axis="X", center_axis=True, cap=True)

    # Sloped stone cheek walls on left & right.
    cheek_profile = [(-hl, 0.0), (hl, 0.0), (hl, height + 0.45), (-hl, 0.45)]
    colliders: list[ColliderSpec] = []
    for sx, label in ((-1.0, "CheekL"), (1.0, "CheekR")):
        xc = sx * (0.5 * step_w + 0.5 * cheek_w)
        x0, x1 = xc - 0.5 * cheek_w, xc + 0.5 * cheek_w
        front = [bm.verts.new((x0, y, z)) for (y, z) in cheek_profile]
        back = [bm.verts.new((x1, y, z)) for (y, z) in cheek_profile]
        bm.faces.new(front)
        bm.faces.new(list(reversed(back)))
        for k in range(4):
            kn = (k + 1) % 4
            bm.faces.new((front[k], front[kn], back[kn], back[k]))
        pts = [(x0, y, z) for (y, z) in cheek_profile] + [(x1, y, z) for (y, z) in cheek_profile]
        colliders.append(_convex_from_blender(label, pts))

    _triangulate_ngons(bm)
    for i in range(steps):
        sh = (i + 1) * rise
        yc = -hl + (i + 0.5) * tread
        colliders.append(_box_from_blender(f"Step{i + 1:02d}", (step_w, tread, sh), (0.0, yc, 0.5 * sh)))

    return bm, 0.0, "gothic_stone", colliders, True


def build_med_fireplace_hooded() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """2.4m W x 3.0m H x 1.0m D medieval hearth w/ recessed firebox & sloped hood."""
    bm = bmesh.new()
    w, h, d = 2.4, 3.0, 1.0
    hearth_h = 0.16
    fire_w, fire_h = 1.5, 1.24
    jamb_w = 0.5 * (w - fire_w)  # 0.45
    back_t = 0.20
    mantel_z0, mantel_z1 = 1.40, 1.58

    # Hearth slab, back wall, left/right jambs, mantel shelf.
    add_box(bm, (w, d, hearth_h), (0.0, 0.0, 0.5 * hearth_h))
    add_box(bm, (w, back_t, fire_h), (0.0, 0.5 * d - 0.5 * back_t, hearth_h + 0.5 * fire_h))
    jamb_xc = 0.5 * w - 0.5 * jamb_w
    add_box(bm, (jamb_w, d - back_t, fire_h), (-jamb_xc, -0.5 * back_t, hearth_h + 0.5 * fire_h))
    add_box(bm, (jamb_w, d - back_t, fire_h), (jamb_xc, -0.5 * back_t, hearth_h + 0.5 * fire_h))
    add_box(bm, (w, d, mantel_z1 - mantel_z0), (0.0, 0.0, 0.5 * (mantel_z0 + mantel_z1)))

    # Sloped trapezoidal chimney hood (z in [1.58, 3.0], flush with back +Y = 0.5).
    hood_pts = [
        (-1.15, -0.46, mantel_z1),
        (1.15, -0.46, mantel_z1),
        (1.15, 0.50, mantel_z1),
        (-1.15, 0.50, mantel_z1),
        (-0.55, -0.10, h),
        (0.55, -0.10, h),
        (0.55, 0.50, h),
        (-0.55, 0.50, h),
    ]
    hv = [bm.verts.new(p) for p in hood_pts]
    bm.faces.new((hv[0], hv[3], hv[2], hv[1]))
    bm.faces.new((hv[4], hv[5], hv[6], hv[7]))
    for k in range(4):
        kn = (k + 1) % 4
        bm.faces.new((hv[k], hv[kn], hv[4 + kn], hv[4 + k]))

    colliders: list[ColliderSpec] = [
        _box_from_blender("Hearth", (w, d, hearth_h), (0.0, 0.0, 0.5 * hearth_h)),
        _box_from_blender("Back", (w, back_t, fire_h), (0.0, 0.5 * d - 0.5 * back_t, hearth_h + 0.5 * fire_h)),
        _box_from_blender("JambL", (jamb_w, d - back_t, fire_h), (-jamb_xc, -0.5 * back_t, hearth_h + 0.5 * fire_h)),
        _box_from_blender("JambR", (jamb_w, d - back_t, fire_h), (jamb_xc, -0.5 * back_t, hearth_h + 0.5 * fire_h)),
        _convex_from_blender("Hood", hood_pts),
    ]
    return bm, 0.0, "gothic_stone", colliders, True


def build_med_chimney_stack_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """1.0m x 1.0m x 4.0m H masonry chimney flue stack w/ cap."""
    bm = bmesh.new()
    add_box(bm, (1.0, 1.0, 0.35), (0.0, 0.0, 0.175))
    add_box(bm, (0.88, 0.88, 3.15), (0.0, 0.0, 0.35 + 1.575))
    add_box(bm, (1.0, 1.0, 0.14), (0.0, 0.0, 3.57))
    for sx in (-0.36, 0.36):
        for sy in (-0.36, 0.36):
            add_box(bm, (0.16, 0.16, 0.24), (sx, sy, 3.76))
    add_box(bm, (1.0, 1.0, 0.12), (0.0, 0.0, 3.94))

    colliders: list[ColliderSpec] = [
        _box_from_blender("Chimney", (1.0, 1.0, 4.0), (0.0, 0.0, 2.0))
    ]
    return bm, 0.0, "gothic_stone", colliders, True


def build_med_garderobe_corbel() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """1.4m W x 2.4m H x 1.0m D cantilevered latrine chamber on twin corbels."""
    bm = bmesh.new()
    w, h, d = 1.4, 2.4, 1.0
    corbel_h, floor_h, wall_t = 0.65, 0.15, 0.16
    hw, hd = 0.5 * w, 0.5 * d

    # Twin stepped corbel brackets under floor (projecting from back +Y toward -Y).
    for sx in (-0.50, 0.50):
        add_box(bm, (0.24, 0.45, 0.32), (sx, hd - 0.225, 0.16))
        add_box(bm, (0.24, 0.85, 0.33), (sx, hd - 0.425, 0.485))

    # Floor slab + front/left/right walls (open back at +Y to attach to wall).
    z_floor = corbel_h
    add_box(bm, (w, d, floor_h), (0.0, 0.0, z_floor + 0.5 * floor_h))
    z_wall0 = z_floor + floor_h
    wall_h = 1.25
    add_box(bm, (w, wall_t, wall_h), (0.0, -hd + 0.5 * wall_t, z_wall0 + 0.5 * wall_h))
    add_box(bm, (wall_t, d - wall_t, wall_h), (-hw + 0.5 * wall_t, 0.5 * wall_t, z_wall0 + 0.5 * wall_h))
    add_box(bm, (wall_t, d - wall_t, wall_h), (hw - 0.5 * wall_t, 0.5 * wall_t, z_wall0 + 0.5 * wall_h))

    # Sloped lean-to stone roof cap (z = 2.05 at front to 2.40 at back).
    roof_prof = [(-hd, 2.05), (hd, 2.05), (hd, h), (-hd, 2.15)]
    extrude_profile(bm, roof_prof, depth=w, axis="X", center_axis=True, cap=True)
    _triangulate_ngons(bm)

    colliders: list[ColliderSpec] = [
        _box_from_blender("Corbels", (w, 0.85, corbel_h), (0.0, hd - 0.425, 0.5 * corbel_h)),
        _box_from_blender("Floor", (w, d, floor_h), (0.0, 0.0, z_floor + 0.5 * floor_h)),
        _box_from_blender("WallFront", (w, wall_t, wall_h), (0.0, -hd + 0.5 * wall_t, z_wall0 + 0.5 * wall_h)),
        _box_from_blender("WallLeft", (wall_t, d, wall_h), (-hw + 0.5 * wall_t, 0.0, z_wall0 + 0.5 * wall_h)),
        _box_from_blender("WallRight", (wall_t, d, wall_h), (hw - 0.5 * wall_t, 0.0, z_wall0 + 0.5 * wall_h)),
        _box_from_blender("Roof", (w, d, h - 2.05), (0.0, 0.0, 0.5 * (2.05 + h))),
    ]
    return bm, 0.0, "gothic_stone", colliders, True


def build_med_window_seat_embrasure() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """2.4m W x 3.0m H x 1.0m D deep splayed wall bay w/ stone side benches."""
    bm = bmesh.new()
    w, h, d = 2.4, 3.0, 1.0
    hw, hd = 0.5 * w, 0.5 * d
    cheek_t = 0.28
    bench_w, bench_h = 0.36, 0.48
    sill_h, lintel_z0 = 1.0, 2.35

    # Side walls, upper lintel, back window sill (leaving open window above sill + open front bay).
    add_box(bm, (cheek_t, d, h), (-hw + 0.5 * cheek_t, 0.0, 0.5 * h))
    add_box(bm, (cheek_t, d, h), (hw - 0.5 * cheek_t, 0.0, 0.5 * h))
    add_box(bm, (w - 2.0 * cheek_t, d, h - lintel_z0), (0.0, 0.0, 0.5 * (lintel_z0 + h)))
    add_box(bm, (w - 2.0 * cheek_t, 0.24, sill_h), (0.0, hd - 0.12, 0.5 * sill_h))

    # Left & right stone window-seat benches inside the embrasure.
    bench_xc = hw - cheek_t - 0.5 * bench_w
    add_box(bm, (bench_w, d - 0.24, bench_h), (-bench_xc, -0.12, 0.5 * bench_h))
    add_box(bm, (bench_w, d - 0.24, bench_h), (bench_xc, -0.12, 0.5 * bench_h))

    colliders: list[ColliderSpec] = [
        _box_from_blender("CheekL", (cheek_t, d, h), (-hw + 0.5 * cheek_t, 0.0, 0.5 * h)),
        _box_from_blender("CheekR", (cheek_t, d, h), (hw - 0.5 * cheek_t, 0.0, 0.5 * h)),
        _box_from_blender("Lintel", (w - 2.0 * cheek_t, d, h - lintel_z0), (0.0, 0.0, 0.5 * (lintel_z0 + h))),
        _box_from_blender("Sill", (w - 2.0 * cheek_t, 0.24, sill_h), (0.0, hd - 0.12, 0.5 * sill_h)),
        _box_from_blender("BenchL", (bench_w, d - 0.24, bench_h), (-bench_xc, -0.12, 0.5 * bench_h)),
        _box_from_blender("BenchR", (bench_w, d - 0.24, bench_h), (bench_xc, -0.12, 0.5 * bench_h)),
    ]
    return bm, 0.0, "gothic_stone", colliders, True


def build_med_well_round() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """1.6m OD x 0.9m H circular stone well curb w/ hollow center."""
    bm = bmesh.new()
    r_in, r_out, h = 0.55, 0.80, 0.90
    profile_rz = [
        (r_in, 0.0),
        (r_out, 0.0),
        (r_out, 0.78),
        (r_out + 0.05, 0.78),
        (r_out + 0.05, h),
        (r_in, h),
    ]
    lathe_profile(bm, profile_rz, segments=12, closed_profile=True)

    ring_boxes = 8
    r_mid = 0.5 * (r_in + r_out)
    thick = r_out - r_in
    chord = 2.0 * r_out * math.sin(math.pi / ring_boxes)
    colliders: list[ColliderSpec] = []
    for i in range(ring_boxes):
        ang_deg = i * (360.0 / ring_boxes)
        rad = math.radians(ang_deg)
        colliders.append(
            BoxCollider(
                name=f"Wall{i + 1}",
                size=(thick, h, chord),
                pos=(r_mid * math.cos(rad), 0.5 * h, -r_mid * math.sin(rad)),
                rot_y_deg=ang_deg,
            )
        )
    return bm, 35.0, "gothic_stone", colliders, False


# ---------------------------------------------------------------------------
# 3. Timber & Vernacular (4 pieces — accent_orange)
# ---------------------------------------------------------------------------


def build_med_timber_frame_wall_4x3() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """4m W x 3m H half-timber wall w/ proud timber posts, beams & X-braces."""
    bm = bmesh.new()
    w, h = 4.0, 3.0
    core_t, timber_t = 0.20, 0.26

    # Plaster/infill core.
    add_box(bm, (w, core_t, h), (0.0, 0.0, 0.5 * h))

    # Proud horizontal sill, mid-rail, top plate.
    add_box(bm, (w, timber_t, 0.18), (0.0, 0.0, 0.09))
    add_box(bm, (w, timber_t, 0.16), (0.0, 0.0, 1.50))
    add_box(bm, (w, timber_t, 0.18), (0.0, 0.0, h - 0.09))

    # 4 vertical timber posts.
    for x in (-1.91, -0.64, 0.64, 1.91):
        add_box(bm, (0.18, timber_t, h), (x, 0.0, 0.5 * h))

    # Diagonal X-braces in outer bays.
    _add_beam_xz(bm, (-1.85, 0.18), (-0.70, 1.42), 0.12, timber_t)
    _add_beam_xz(bm, (-1.85, 1.42), (-0.70, 0.18), 0.12, timber_t)
    _add_beam_xz(bm, (0.70, 0.18), (1.85, 1.42), 0.12, timber_t)
    _add_beam_xz(bm, (0.70, 1.42), (1.85, 0.18), 0.12, timber_t)

    colliders: list[ColliderSpec] = [
        _box_from_blender("Wall", (w, timber_t, h), (0.0, 0.0, 0.5 * h))
    ]
    return bm, 0.0, "accent_orange", colliders, True


def build_med_jettied_upper_floor_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """4m W x 0.6m H cantilevered jettied floor overhang on joist brackets."""
    bm = bmesh.new()
    w, d, h = 4.0, 1.4, 0.60
    deck_h = 0.24

    # Upper jettied floor deck + front fascia beam.
    add_box(bm, (w, d, deck_h), (0.0, 0.0, h - 0.5 * deck_h))
    # 5 cantilevered floor joists + stepped knee brackets underneath.
    for i in range(5):
        x = -1.70 + i * 0.85
        add_box(bm, (0.16, d - 0.08, 0.18), (x, 0.0, h - deck_h - 0.09))
        add_box(bm, (0.14, 0.65, 0.18), (x, 0.5 * d - 0.325, 0.09))

    colliders: list[ColliderSpec] = [
        _box_from_blender("Deck", (w, d, deck_h + 0.18), (0.0, 0.0, h - 0.5 * (deck_h + 0.18))),
        _box_from_blender("Brackets", (w, 0.65, 0.18), (0.0, 0.5 * d - 0.325, 0.09)),
    ]
    return bm, 0.0, "accent_orange", colliders, True


def build_med_crown_post_truss_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """4m span pitched roof timber truss w/ tie-beam, crown post & struts."""
    bm = bmesh.new()
    depth = 0.22
    apex_z = 2.20

    # Tie-beam, crown post, collar beam, 2 principal rafters, 2 struts.
    add_box(bm, (4.0, depth, 0.22), (0.0, 0.0, 0.11))
    add_box(bm, (0.18, depth, 1.15), (0.0, 0.0, 0.22 + 0.575))
    add_box(bm, (1.65, depth, 0.16), (0.0, 0.0, 1.38))

    r_l = _add_beam_xz(bm, (-2.0, 0.22), (0.0, apex_z), 0.18, depth)
    r_r = _add_beam_xz(bm, (2.0, 0.22), (0.0, apex_z), 0.18, depth)
    _add_beam_xz(bm, (0.0, 0.45), (-0.75, 1.35), 0.12, depth)
    _add_beam_xz(bm, (0.0, 0.45), (0.75, 1.35), 0.12, depth)

    colliders: list[ColliderSpec] = [
        _box_from_blender("TieBeam", (4.0, depth, 0.22), (0.0, 0.0, 0.11)),
        _convex_from_blender("RafterL", r_l),
        _convex_from_blender("RafterR", r_r),
    ]
    return bm, 0.0, "accent_orange", colliders, True


def build_med_hammerbeam_truss_6m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """6m span grand medieval hammerbeam roof truss w/ curved braces."""
    bm = bmesh.new()
    depth = 0.26
    apex_z = 3.60

    colliders: list[ColliderSpec] = []
    for sx, tag in ((-1.0, "L"), (1.0, "R")):
        # Wall post, horizontal hammerbeam, vertical hammer-post.
        add_box(bm, (0.24, depth, 1.40), (sx * 2.88, 0.0, 0.70))
        add_box(bm, (1.50, depth, 0.24), (sx * 2.25, 0.0, 1.40))
        add_box(bm, (0.20, depth, 1.10), (sx * 1.60, 0.0, 1.52 + 0.55))

        # 3-segment curved lower brace (wall post -> hammerbeam) + upper arch brace (hammer-post -> collar).
        lb0 = (sx * 2.76, 0.30)
        lb1 = (sx * 2.40, 0.90)
        lb2 = (sx * 1.75, 1.32)
        _add_beam_xz(bm, lb0, lb1, 0.14, depth * 0.8)
        _add_beam_xz(bm, lb1, lb2, 0.14, depth * 0.8)

        ub0 = (sx * 1.52, 1.70)
        ub1 = (sx * 1.00, 2.25)
        ub2 = (sx * 0.05, 2.52)
        _add_beam_xz(bm, ub0, ub1, 0.14, depth * 0.8)
        _add_beam_xz(bm, ub1, ub2, 0.14, depth * 0.8)

        rafter_pts = _add_beam_xz(bm, (sx * 3.0, 1.45), (0.0, apex_z), 0.22, depth)
        colliders.extend(
            [
                _box_from_blender(f"WallPost{tag}", (0.24, depth, 1.40), (sx * 2.88, 0.0, 0.70)),
                _box_from_blender(f"Hammer{tag}", (1.50, depth, 0.24), (sx * 2.25, 0.0, 1.40)),
                _convex_from_blender(f"Rafter{tag}", rafter_pts),
            ]
        )

    # Central collar beam + king post.
    add_box(bm, (3.40, depth, 0.22), (0.0, 0.0, 2.55))
    add_box(bm, (0.18, depth, 0.95), (0.0, 0.0, 2.66 + 0.475))
    colliders.append(_box_from_blender("Collar", (3.40, depth, 0.22), (0.0, 0.0, 2.55)))

    return bm, 0.0, "accent_orange", colliders, True


PIECES = [
    ("med_tower_round_6m_seg", build_med_tower_round_6m_seg),
    ("med_tower_square_6m_seg", build_med_tower_square_6m_seg),
    ("med_tower_cap_conical", build_med_tower_cap_conical),
    ("med_tower_cap_battlement", build_med_tower_cap_battlement),
    ("med_turret_corbelled_2m", build_med_turret_corbelled_2m),
    ("med_gatehouse_arch_6x6", build_med_gatehouse_arch_6x6),
    ("med_portcullis_slot_frame", build_med_portcullis_slot_frame),
    ("med_drawbridge_deck_4x8", build_med_drawbridge_deck_4x8),
    ("med_barbican_wall_4m", build_med_barbican_wall_4m),
    ("med_spiral_newel_stair_4m", build_med_spiral_newel_stair_4m),
    ("med_stone_stair_straight_2m", build_med_stone_stair_straight_2m),
    ("med_fireplace_hooded", build_med_fireplace_hooded),
    ("med_chimney_stack_4m", build_med_chimney_stack_4m),
    ("med_garderobe_corbel", build_med_garderobe_corbel),
    ("med_window_seat_embrasure", build_med_window_seat_embrasure),
    ("med_well_round", build_med_well_round),
    ("med_timber_frame_wall_4x3", build_med_timber_frame_wall_4x3),
    ("med_jettied_upper_floor_4m", build_med_jettied_upper_floor_4m),
    ("med_crown_post_truss_4m", build_med_crown_post_truss_4m),
    ("med_hammerbeam_truss_6m", build_med_hammerbeam_truss_6m),
]


def main() -> None:
    GLB_DIR.mkdir(parents=True, exist_ok=True)
    results: list[tuple[str, int, int]] = []

    for slug, builder in PIECES:
        clean_scene()
        bm, smooth_deg, mat_key, colliders, center_xy = builder()
        obj = create_mesh_object(bm, name="Mesh", smooth_angle_deg=smooth_deg, center_xy=center_xy)
        glb_path, tris = export_prefab_glb(obj, GLB_DIR / f"{slug}.glb", center_xy=center_xy)
        tscn_path = write_prefab_tscn(
            PrefabTscnSpec(
                slug=slug,
                category="medieval",
                material=mat_key,
                colliders=colliders,
                mesh_name="Mesh",
            )
        )
        size_bytes = glb_path.stat().st_size
        results.append((slug, tris, size_bytes))
        print(f"[PREFAB] {slug:28s} tris={tris:4d} glb={size_bytes:5d}B -> {tscn_path.name}")

    total_bytes = sum(b for _, _, b in results)
    max_tris = max(t for _, t, _ in results)
    print(f"\n[SUMMARY] Built {len(results)} prefabs | max_tris={max_tris} | total_glb={total_bytes}B")


if __name__ == "__main__":
    main()
