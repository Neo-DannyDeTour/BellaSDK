"""Wave 6A procedural Blender generator for Medieval Romanesque/Norman & Castle Defenses.

Run headless via:
    python3 tools/blender/run.py tools/blender/prefabs/wave6a_castle_romanesque.py

Outputs (ONLY the 17 Wave 6A files — never touches other files in medieval/):
- assets/models/prefabs/medieval/<slug>.glb (17 pieces)
- prefabs/medieval/<slug>.tscn (17 StaticBody3D wrappers)
"""

from __future__ import annotations

import math
from pathlib import Path
import sys

import bmesh

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

from common_prefab import (  # noqa: E402
    add_box,
    clean_scene,
    create_mesh_object,
    export_prefab_glb,
    extrude_profile,
    sample_arc,
)
from generate_tscns import (  # noqa: E402
    BoxCollider,
    ColliderSpec,
    ConvexCollider,
    PrefabTscnSpec,
    REPO_ROOT,
    blender_to_godot,
    write_prefab_tscn,
)

GLB_DIR: Path = REPO_ROOT / "assets" / "models" / "prefabs" / "medieval"


def _triangulate_ngons(bm: bmesh.types.BMesh) -> None:
    ngons = [f for f in bm.faces if len(f.verts) > 4]
    if ngons:
        bmesh.ops.triangulate(bm, faces=ngons)


def _add_rect_box(
    bm: bmesh.types.BMesh,
    x0: float,
    x1: float,
    y0: float,
    y1: float,
    z0: float,
    z1: float,
) -> None:
    add_box(bm, (x1 - x0, y1 - y0, z1 - z0), (0.5 * (x0 + x1), 0.5 * (y0 + y1), 0.5 * (z0 + z1)))


def _box_col(
    name: str,
    x0: float,
    x1: float,
    y0: float,
    y1: float,
    z0: float,
    z1: float,
) -> BoxCollider:
    sx, sy, sz = x1 - x0, y1 - y0, z1 - z0
    cx, cy, cz = 0.5 * (x0 + x1), 0.5 * (y0 + y1), 0.5 * (z0 + z1)
    return BoxCollider(name=name, size=(sx, sz, sy), pos=(cx, cz, -cy))


def _add_slab(
    bm: bmesh.types.BMesh,
    cols: list[ColliderSpec],
    name: str,
    x0: float,
    x1: float,
    y0: float,
    y1: float,
    z0: float,
    z1: float,
) -> None:
    _add_rect_box(bm, x0, x1, y0, y1, z0, z1)
    cols.append(_box_col(name, x0, x1, y0, y1, z0, z1))


def _convex_from_blender(name: str, pts: list[tuple[float, float, float]]) -> ConvexCollider:
    return ConvexCollider(name=name, points=tuple(blender_to_godot(*p) for p in pts))


def _add_prism_z(
    bm: bmesh.types.BMesh,
    cols: list[ColliderSpec],
    name: str,
    poly_xy: list[tuple[float, float]],
    z0: float,
    z1: float,
) -> None:
    """Extrude a convex 2D XY polygon from z0 to z1 and append a matching ConvexCollider."""
    n = len(poly_xy)
    bot = [bm.verts.new((x, y, z0)) for (x, y) in poly_xy]
    top = [bm.verts.new((x, y, z1)) for (x, y) in poly_xy]
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((bot[i], bot[j], top[j], top[i]))
    bm.faces.new(list(reversed(bot)))
    bm.faces.new(top)
    pts = [(x, y, z0) for (x, y) in poly_xy] + [(x, y, z1) for (x, y) in poly_xy]
    cols.append(_convex_from_blender(name, pts))


# ---------------------------------------------------------------------------
# Group 1: Romanesque / Norman (8 pieces)
# ---------------------------------------------------------------------------


def build_med_arch_round(
    wall_w: float,
    wall_h: float,
    depth: float,
    open_w: float,
    spring_z: float,
    segments: int = 12,
) -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Semicircular Romanesque arch opening with pass-through BoxColliders."""
    bm = bmesh.new()
    hw = 0.5 * wall_w
    r = 0.5 * open_w
    apex_z = spring_z + r
    arc = sample_arc(0.0, spring_z, r, math.pi, 0.0, segments=segments)
    profile = [(-hw, 0.0), (-r, 0.0)] + arc + [(r, 0.0), (hw, 0.0), (hw, wall_h), (-hw, wall_h)]
    extrude_profile(bm, profile, depth=depth, axis="Y", center_axis=True, cap=True)
    _triangulate_ngons(bm)

    # Subtle Romanesque impost blocks at springing line
    hd = 0.5 * depth
    _add_rect_box(bm, -hw, -r + 0.02, -hd - 0.03, hd + 0.03, spring_z - 0.12, spring_z)
    _add_rect_box(bm, r - 0.02, hw, -hd - 0.03, hd + 0.03, spring_z - 0.12, spring_z)

    cols: list[ColliderSpec] = [
        _box_col("PierLeft", -hw, -r, -hd, hd, 0.0, wall_h),
        _box_col("PierRight", r, hw, -hd, hd, 0.0, wall_h),
        _box_col("Lintel", -r, r, -hd, hd, apex_z, wall_h),
    ]
    return bm, 40.0, "gothic_stone", cols


def build_med_arch_horseshoe_2m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """2m W x 3.5m H horseshoe arch opening (widens past jambs before curving to apex)."""
    bm = bmesh.new()
    hw = 1.0
    wall_h = 3.5
    depth = 0.50
    hd = 0.25
    jamb_x = 0.50
    r = 0.62
    # Center above springing so sin(alpha) = dy/r, cos(alpha) = jamb_x/r
    alpha = math.acos(jamb_x / r)
    center_z = 1.80 + r * math.sin(alpha)
    apex_z = center_z + r
    arc = sample_arc(0.0, center_z, r, math.pi + alpha, -alpha, segments=14)
    profile = [(-hw, 0.0), (-jamb_x, 0.0)] + arc + [(jamb_x, 0.0), (hw, 0.0), (hw, wall_h), (-hw, wall_h)]
    extrude_profile(bm, profile, depth=depth, axis="Y", center_axis=True, cap=True)
    _triangulate_ngons(bm)

    cols: list[ColliderSpec] = [
        _box_col("PierLeft", -hw, -jamb_x, -hd, hd, 0.0, wall_h),
        _box_col("PierRight", jamb_x, hw, -hd, hd, 0.0, wall_h),
        _box_col("Lintel", -jamb_x, jamb_x, -hd, hd, apex_z, wall_h),
    ]
    return bm, 40.0, "gothic_stone", cols


def build_med_arch_segmental_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m W x 3.5m H shallow segmental arch opening (2.4m span, 0.5m rise)."""
    bm = bmesh.new()
    hw = 2.0
    wall_h = 3.5
    depth = 0.50
    hd = 0.25
    half_span = 1.20
    spring_z = 2.20
    rise = 0.50
    apex_z = spring_z + rise
    r = (half_span * half_span + rise * rise) / (2.0 * rise)
    cz = apex_z - r
    ang_left = math.atan2(spring_z - cz, -half_span)
    ang_right = math.atan2(spring_z - cz, half_span)
    arc = sample_arc(0.0, cz, r, ang_left, ang_right, segments=12)
    profile = [(-hw, 0.0), (-half_span, 0.0)] + arc + [(half_span, 0.0), (hw, 0.0), (hw, wall_h), (-hw, wall_h)]
    extrude_profile(bm, profile, depth=depth, axis="Y", center_axis=True, cap=True)
    _triangulate_ngons(bm)

    cols: list[ColliderSpec] = [
        _box_col("PierLeft", -hw, -half_span, -hd, hd, 0.0, wall_h),
        _box_col("PierRight", half_span, hw, -hd, hd, 0.0, wall_h),
        _box_col("Lintel", -half_span, half_span, -hd, hd, apex_z, wall_h),
    ]
    return bm, 40.0, "gothic_stone", cols


def build_med_barrel_vault_round_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m x 4m semicircular barrel vault tunnel bay (3.2m wide x 3.2m tall pass-through)."""
    bm = bmesh.new()
    hw = 2.0
    r = 1.60
    spring_z = 1.60
    apex_z = spring_z + r  # 3.20
    top_z = 3.60
    arc = sample_arc(0.0, spring_z, r, math.pi, 0.0, segments=14)
    profile = [(-hw, 0.0), (-r, 0.0)] + arc + [(r, 0.0), (hw, 0.0), (hw, top_z), (-hw, top_z)]
    extrude_profile(bm, profile, depth=4.0, axis="Y", center_axis=True, cap=True)
    _triangulate_ngons(bm)

    cols: list[ColliderSpec] = [
        _box_col("WallLeft", -hw, -r, -2.0, 2.0, 0.0, top_z),
        _box_col("WallRight", r, hw, -2.0, 2.0, 0.0, top_z),
        _box_col("Roof", -r, r, -2.0, 2.0, apex_z, top_z),
    ]
    return bm, 40.0, "gothic_stone", cols


def build_med_groin_vault_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m x 4m intersecting semicircular groin vault bay open on all 4 sides."""
    bm = bmesh.new()
    cols: list[ColliderSpec] = []
    hw = 2.0
    r = 1.60
    spring_z = 1.60
    apex_z = spring_z + r  # 3.20
    top_z = 3.60
    n = 10  # even number of segments across [-r, r]

    # 4 corner piers (0.40m x 0.40m x 3.60m)
    for name, x0, x1, y0, y1 in (
        ("PierSW", -hw, -r, -hw, -r),
        ("PierSE", r, hw, -hw, -r),
        ("PierNW", -hw, -r, r, hw),
        ("PierNE", r, hw, r, hw),
    ):
        _add_slab(bm, cols, name, x0, x1, y0, y1, 0.0, top_z)

    # 4 groin vault quadrants (rotated 0, 90, 180, 270 deg around Z)
    # In quadrant 0 (y >= |x|): u in [-r, r], z(u) = spring_z + sqrt(r^2 - u^2)
    us = [-r + (2.0 * r) * (i / n) for i in range(n + 1)]
    zs = [spring_z + math.sqrt(max(0.0, r * r - u * u)) for u in us]

    def rot_xy(x: float, y: float, q: int) -> tuple[float, float]:
        if q == 0:
            return (x, y)
        if q == 1:
            return (-y, x)
        if q == 2:
            return (-x, -y)
        return (y, -x)

    for q in range(4):
        inner_v = [bm.verts.new((*rot_xy(u, abs(u), q), z)) for u, z in zip(us, zs)]
        outer_v = [bm.verts.new((*rot_xy(u, r, q), z)) for u, z in zip(us, zs)]
        edge_v = [bm.verts.new((*rot_xy(u, hw, q), z)) for u, z in zip(us, zs)]
        top_v = [bm.verts.new((*rot_xy(u, hw, q), top_z)) for u in us]

        for i in range(n):
            # Vault underside from diagonal groin to inner arch face
            bm.faces.new((inner_v[i], inner_v[i + 1], outer_v[i + 1], outer_v[i]))
            # Arch soffit from r to hw (0.40m thick arch ring)
            bm.faces.new((outer_v[i], outer_v[i + 1], edge_v[i + 1], edge_v[i]))
            # Outer vertical spandrel face between arch extrados and flat roof
            bm.faces.new((edge_v[i], edge_v[i + 1], top_v[i + 1], top_v[i]))

    # Flat top roof deck
    rt = [
        bm.verts.new((-hw, -hw, top_z)),
        bm.verts.new((hw, -hw, top_z)),
        bm.verts.new((hw, hw, top_z)),
        bm.verts.new((-hw, hw, top_z)),
    ]
    bm.faces.new(rt)

    cols.append(_box_col("RoofDeck", -hw, hw, -hw, hw, apex_z, top_z))
    return bm, 40.0, "gothic_stone", cols


def build_med_cushion_capital() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Norman cubic cushion capital: 0.9m W x 0.9m D x 0.6m H."""
    bm = bmesh.new()
    # Bottom circular necking ring (r=0.28 -> square abacus 0.90)
    rings_z = [0.0, 0.08, 0.16, 0.28, 0.40, 0.48, 0.60]
    segs = 16
    ring_verts: list[list[bmesh.types.BMVert]] = []

    for idx, z in enumerate(rings_z):
        # Blend factor t from circle (0) to square (1)
        if idx <= 1:
            t, half = 0.0, 0.28
        elif idx == 2:
            t, half = 0.30, 0.33
        elif idx == 3:
            t, half = 0.65, 0.38
        elif idx == 4:
            t, half = 0.95, 0.41
        elif idx == 5:
            t, half = 1.00, 0.41
        else:
            t, half = 1.00, 0.45

        ring: list[bmesh.types.BMVert] = []
        for s in range(segs):
            ang = 2.0 * math.pi * (s / segs) + (math.pi / segs)
            ca, sa = math.cos(ang), math.sin(ang)
            cx, cy = half * ca, half * sa
            # Square projection of direction (ca, sa)
            m = max(abs(ca), abs(sa))
            sx, sy = (half / m) * ca, (half / m) * sa
            vx = cx * (1.0 - t) + sx * t
            vy = cy * (1.0 - t) + sy * t
            ring.append(bm.verts.new((vx, vy, z)))
        ring_verts.append(ring)

    for r_idx in range(len(ring_verts) - 1):
        r0, r1 = ring_verts[r_idx], ring_verts[r_idx + 1]
        for s in range(segs):
            sn = (s + 1) % segs
            bm.faces.new((r0[s], r0[sn], r1[sn], r1[s]))

    bm.faces.new(list(reversed(ring_verts[0])))
    bm.faces.new(ring_verts[-1])
    _triangulate_ngons(bm)
    return bm, 35.0, "gothic_stone", [_box_col("Capital", -0.45, 0.45, -0.45, 0.45, 0.0, 0.60)]


def build_med_dogtooth_molding_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m W profiled horizontal stone band with 16 repeating pyramid dogtooth dentils."""
    bm = bmesh.new()
    # Backing band + upper/lower projecting fillets
    _add_rect_box(bm, -2.0, 2.0, -0.05, 0.175, 0.0, 0.40)
    _add_rect_box(bm, -2.0, 2.0, -0.175, -0.05, 0.0, 0.08)
    _add_rect_box(bm, -2.0, 2.0, -0.175, -0.05, 0.32, 0.40)

    # 16 4-sided pyramid dogtooth dentils along -Y face (each 0.25m wide)
    count = 16
    step = 4.0 / count
    for i in range(count):
        x0 = -2.0 + i * step + 0.015
        x1 = -2.0 + (i + 1) * step - 0.015
        xm = 0.5 * (x0 + x1)
        z0, z1, zm = 0.09, 0.31, 0.20
        y_base, y_tip = -0.05, -0.175
        v0 = bm.verts.new((x0, y_base, z0))
        v1 = bm.verts.new((x1, y_base, z0))
        v2 = bm.verts.new((x1, y_base, z1))
        v3 = bm.verts.new((x0, y_base, z1))
        vt = bm.verts.new((xm, y_tip, zm))
        bm.faces.new((v0, v1, vt))
        bm.faces.new((v1, v2, vt))
        bm.faces.new((v2, v3, vt))
        bm.faces.new((v3, v0, vt))

    return bm, 0.0, "gothic_stone", [_box_col("Molding", -2.0, 2.0, -0.175, 0.175, 0.0, 0.40)]


# ---------------------------------------------------------------------------
# Group 2: Castle Walls & Defenses (9 pieces)
# ---------------------------------------------------------------------------


def build_med_curtain_wall_4x6() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m W x 6m H x 1.0m D heavy stone curtain wall with battered plinth & top stringcourse."""
    bm = bmesh.new()
    # Profile in (y, z) extruded along X by 4.0m
    profile = [
        (-0.56, 0.0),
        (0.56, 0.0),
        (0.50, 1.0),
        (0.50, 5.80),
        (0.54, 5.85),
        (0.54, 6.00),
        (-0.54, 6.00),
        (-0.54, 5.85),
        (-0.50, 5.80),
        (-0.50, 1.0),
    ]
    extrude_profile(bm, profile, depth=4.0, axis="X", center_axis=True, cap=True)
    _triangulate_ngons(bm)
    return bm, 0.0, "gothic_stone", [_box_col("CurtainWall", -2.0, 2.0, -0.50, 0.50, 0.0, 6.0)]


def build_med_wall_walk_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m W x 1.5m D walkable parapet top deck with inner curb + outer 1.2m battlement."""
    bm = bmesh.new()
    cols: list[ColliderSpec] = []
    # Deck: y in [-0.75, 0.75], z in [0.0, 0.25]
    _add_slab(bm, cols, "Deck", -2.0, 2.0, -0.75, 0.75, 0.0, 0.25)
    # Inner rear curb: y in [0.55, 0.75], z in [0.25, 0.55]
    _add_slab(bm, cols, "InnerCurb", -2.0, 2.0, 0.55, 0.75, 0.25, 0.55)
    # Outer breastwork: y in [-0.75, -0.40], z in [0.25, 0.95]
    _add_slab(bm, cols, "Breastwork", -2.0, 2.0, -0.75, -0.40, 0.25, 0.95)
    # Outer merlons: z in [0.95, 1.45] (1.20m total battlement height above deck)
    _add_slab(bm, cols, "MerlonL", -1.60, -0.40, -0.75, -0.40, 0.95, 1.45)
    _add_slab(bm, cols, "MerlonR", 0.40, 1.60, -0.75, -0.40, 0.95, 1.45)
    return bm, 0.0, "gothic_stone", cols


def build_med_crenellation_merlon() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Standalone 1.0m W x 1.2m H x 0.5m D merlon cap block with overhanging stone coping."""
    bm = bmesh.new()
    _add_rect_box(bm, -0.50, 0.50, -0.25, 0.25, 0.0, 1.05)
    _add_rect_box(bm, -0.54, 0.54, -0.29, 0.29, 1.05, 1.20)
    return bm, 0.0, "gothic_stone", [_box_col("Merlon", -0.50, 0.50, -0.25, 0.25, 0.0, 1.20)]


def build_med_crenel_gap_wall_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m W x 1.4m H x 0.5m D parapet wall with alternating merlons & open embrasures."""
    bm = bmesh.new()
    cols: list[ColliderSpec] = []
    _add_slab(bm, cols, "Breastwork", -2.0, 2.0, -0.25, 0.25, 0.0, 0.80)
    for name, x0, x1 in (("MerlonL", -1.60, -0.40), ("MerlonR", 0.40, 1.60)):
        _add_rect_box(bm, x0, x1, -0.25, 0.25, 0.80, 1.30)
        _add_rect_box(bm, x0 - 0.03, x1 + 0.03, -0.28, 0.28, 1.30, 1.40)
        cols.append(_box_col(name, x0, x1, -0.25, 0.25, 0.80, 1.40))
    return bm, 0.0, "gothic_stone", cols


def build_med_machicolation_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m W corbeled overhanging parapet with 3 open floor drop slots."""
    bm = bmesh.new()
    cols: list[ColliderSpec] = []

    # Rear supporting wall face
    _add_slab(bm, cols, "RearWall", -2.0, 2.0, -0.10, 0.30, 0.0, 0.80)

    # 4 stepped stone corbel brackets leaving 3 open drop slots (0.70m x 0.35m)
    for idx, cx in enumerate((-1.50, -0.50, 0.50, 1.50)):
        x0, x1 = cx - 0.15, cx + 0.15
        _add_rect_box(bm, x0, x1, -0.35, -0.10, 0.10, 0.35)
        _add_rect_box(bm, x0, x1, -0.55, -0.10, 0.35, 0.60)
        _add_rect_box(bm, x0, x1, -0.70, -0.10, 0.60, 0.80)
        cols.append(_box_col(f"Corbel{idx}", x0, x1, -0.70, -0.10, 0.10, 0.80))

    # Overhanging outer parapet wall above corbels (drop slots open below/behind it)
    _add_slab(bm, cols, "OuterParapet", -2.0, 2.0, -0.70, -0.45, 0.80, 1.80)
    return bm, 0.0, "gothic_stone", cols


def build_med_arrow_slit_wall_2x3() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """2m W x 3m H x 0.6m D stone wall with splayed vertical arrow-slit opening."""
    bm = bmesh.new()
    cols: list[ColliderSpec] = []

    _add_slab(bm, cols, "Sill", -1.0, 1.0, -0.30, 0.30, 0.0, 0.80)
    _add_slab(bm, cols, "Lintel", -1.0, 1.0, -0.30, 0.30, 2.30, 3.00)

    # Left & right splayed jambs: narrow 0.14m slit at y=-0.30 flaring to 0.90m at y=+0.30
    left_poly = [(-1.0, -0.30), (-0.07, -0.30), (-0.45, 0.30), (-1.0, 0.30)]
    right_poly = [(0.07, -0.30), (1.0, -0.30), (1.0, 0.30), (0.45, 0.30)]
    _add_prism_z(bm, cols, "JambLeft", left_poly, 0.80, 2.30)
    _add_prism_z(bm, cols, "JambRight", right_poly, 0.80, 2.30)
    return bm, 0.0, "gothic_stone", cols


def build_med_cross_slit_wall_2x3() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """2m W x 3m H x 0.6m D stone wall with splayed cruciform cross-slit opening."""
    bm = bmesh.new()
    cols: list[ColliderSpec] = []

    _add_slab(bm, cols, "Sill", -1.0, 1.0, -0.30, 0.30, 0.0, 0.80)
    _add_slab(bm, cols, "Lintel", -1.0, 1.0, -0.30, 0.30, 2.30, 3.00)

    narrow_l = [(-1.0, -0.30), (-0.07, -0.30), (-0.45, 0.30), (-1.0, 0.30)]
    narrow_r = [(0.07, -0.30), (1.0, -0.30), (1.0, 0.30), (0.45, 0.30)]
    wide_l = [(-1.0, -0.30), (-0.35, -0.30), (-0.55, 0.30), (-1.0, 0.30)]
    wide_r = [(0.35, -0.30), (1.0, -0.30), (1.0, 0.30), (0.55, 0.30)]

    _add_prism_z(bm, cols, "LowerLeft", narrow_l, 0.80, 1.56)
    _add_prism_z(bm, cols, "LowerRight", narrow_r, 0.80, 1.56)
    _add_prism_z(bm, cols, "CrossLeft", wide_l, 1.56, 1.72)
    _add_prism_z(bm, cols, "CrossRight", wide_r, 1.56, 1.72)
    _add_prism_z(bm, cols, "UpperLeft", narrow_l, 1.72, 2.30)
    _add_prism_z(bm, cols, "UpperRight", narrow_r, 1.72, 2.30)
    return bm, 0.0, "gothic_stone", cols


def build_med_murder_hole_slab_2x2() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """2m x 2m x 0.4m stone floor slab with centered 0.8m x 0.8m open murder-hole."""
    bm = bmesh.new()
    cols: list[ColliderSpec] = []
    # 4 slabs surrounding [-0.40, 0.40] x [-0.40, 0.40]
    _add_slab(bm, cols, "SlabLeft", -1.0, -0.40, -1.0, 1.0, 0.0, 0.40)
    _add_slab(bm, cols, "SlabRight", 0.40, 1.0, -1.0, 1.0, 0.0, 0.40)
    _add_slab(bm, cols, "SlabBack", -0.40, 0.40, -1.0, -0.40, 0.0, 0.40)
    _add_slab(bm, cols, "SlabFront", -0.40, 0.40, 0.40, 1.0, 0.0, 0.40)
    return bm, 0.0, "gothic_stone", cols


def build_med_hoarding_timber_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m W cantilevered timber siege gallery with sloped roof & open drop floor slots."""
    bm = bmesh.new()
    cols: list[ColliderSpec] = []

    # 4 cantilevered timber putlog beams (z in [0.0, 0.22], y in [-0.90, 0.40])
    for idx, cx in enumerate((-1.60, -0.55, 0.55, 1.60)):
        _add_rect_box(bm, cx - 0.10, cx + 0.10, -0.90, 0.40, 0.0, 0.22)
        # Vertical timber posts along front edge
        _add_rect_box(bm, cx - 0.08, cx + 0.08, -0.90, -0.74, 0.22, 2.25)

    # Walkable rear plank floor (leaving front drop slots open at y in [-0.82, -0.30])
    _add_slab(bm, cols, "WalkDeck", -2.0, 2.0, -0.30, 0.40, 0.0, 0.34)

    # Outer timber boarding wall with 2 arrow-slit cutouts (x in [-1.15,-0.95] & [0.95,1.15])
    _add_slab(bm, cols, "FrontWallLow", -2.0, 2.0, -0.90, -0.82, 0.22, 1.15)
    _add_slab(bm, cols, "FrontWallHigh", -2.0, 2.0, -0.90, -0.82, 1.75, 2.15)
    _add_slab(bm, cols, "FrontWallL", -2.0, -1.15, -0.90, -0.82, 1.15, 1.75)
    _add_slab(bm, cols, "FrontWallC", -0.95, 0.95, -0.90, -0.82, 1.15, 1.75)
    _add_slab(bm, cols, "FrontWallR", 1.15, 2.0, -0.90, -0.82, 1.15, 1.75)

    # Sloped timber shed roof (z=2.80 at y=+0.40 down to z=2.10 at y=-1.05)
    roof_pts = [
        (-2.0, -1.05, 2.10),
        (2.0, -1.05, 2.10),
        (2.0, 0.40, 2.68),
        (-2.0, 0.40, 2.68),
        (-2.0, -1.05, 2.22),
        (2.0, -1.05, 2.22),
        (2.0, 0.40, 2.80),
        (-2.0, 0.40, 2.80),
    ]
    rv = [bm.verts.new(p) for p in roof_pts]
    bm.faces.new((rv[0], rv[3], rv[2], rv[1]))
    bm.faces.new((rv[4], rv[5], rv[6], rv[7]))
    bm.faces.new((rv[0], rv[1], rv[5], rv[4]))
    bm.faces.new((rv[2], rv[3], rv[7], rv[6]))
    bm.faces.new((rv[0], rv[4], rv[7], rv[3]))
    bm.faces.new((rv[1], rv[2], rv[6], rv[5]))
    cols.append(_convex_from_blender("SlopedRoof", roof_pts))

    return bm, 0.0, "accent_orange", cols


PIECES = [
    # 1. Romanesque / Norman (8)
    ("med_arch_round_2m", lambda: build_med_arch_round(2.0, 3.5, 0.50, 1.20, 2.10, 12)),
    ("med_arch_round_4m", lambda: build_med_arch_round(4.0, 4.5, 0.60, 2.40, 2.30, 16)),
    ("med_arch_horseshoe_2m", build_med_arch_horseshoe_2m),
    ("med_arch_segmental_4m", build_med_arch_segmental_4m),
    ("med_barrel_vault_round_4m", build_med_barrel_vault_round_4m),
    ("med_groin_vault_4m", build_med_groin_vault_4m),
    ("med_cushion_capital", build_med_cushion_capital),
    ("med_dogtooth_molding_4m", build_med_dogtooth_molding_4m),
    # 2. Castle Walls & Defenses (9)
    ("med_curtain_wall_4x6", build_med_curtain_wall_4x6),
    ("med_wall_walk_4m", build_med_wall_walk_4m),
    ("med_crenellation_merlon", build_med_crenellation_merlon),
    ("med_crenel_gap_wall_4m", build_med_crenel_gap_wall_4m),
    ("med_machicolation_4m", build_med_machicolation_4m),
    ("med_arrow_slit_wall_2x3", build_med_arrow_slit_wall_2x3),
    ("med_cross_slit_wall_2x3", build_med_cross_slit_wall_2x3),
    ("med_murder_hole_slab_2x2", build_med_murder_hole_slab_2x2),
    ("med_hoarding_timber_4m", build_med_hoarding_timber_4m),
]


def main() -> None:
    GLB_DIR.mkdir(parents=True, exist_ok=True)
    results: list[tuple[str, int, int]] = []

    for slug, builder in PIECES:
        clean_scene()
        bm, smooth_deg, mat_key, colliders = builder()
        # Keep center_xy=False so asymmetric cantilevered pieces (machicolation, hoarding) match colliders.
        obj = create_mesh_object(bm, name="Mesh", smooth_angle_deg=smooth_deg, center_xy=False)
        glb_path, tris = export_prefab_glb(obj, GLB_DIR / f"{slug}.glb", center_xy=False)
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
