"""Wave 5 procedural Blender generator for Gothic architectural prefabs (33 pieces).

Run headless via:
    python3 tools/blender/run.py tools/blender/prefabs/wave5_gothic.py

Exact lancet math matches tools/blender/props/gothic_iron_door.py
(HALF_W=0.60, SPRING_Z=1.60, APEX_Z=2.40) with +0.02m clearance tolerance.

Outputs:
- assets/models/prefabs/gothic/<slug>.glb (33 pieces)
- prefabs/gothic/<slug>.tscn (33 StaticBody3D wrappers)
"""

from __future__ import annotations

import math
from pathlib import Path
import sys

import bmesh
from mathutils import Matrix, Vector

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
    CylinderCollider,
    PrefabTscnSpec,
    REPO_ROOT,
    blender_to_godot,
    write_prefab_tscn,
)

GLB_DIR: Path = REPO_ROOT / "assets" / "models" / "prefabs" / "gothic"


def _convex_from_blender(name: str, pts_blender: list[tuple[float, float, float]]) -> ConvexCollider:
    return ConvexCollider(name=name, points=tuple(blender_to_godot(*p) for p in pts_blender))


def _triangulate_ngons(bm: bmesh.types.BMesh) -> None:
    ngons = [f for f in bm.faces if len(f.verts) > 4]
    if ngons:
        bmesh.ops.triangulate(bm, faces=ngons)


def _translate_faces(bm: bmesh.types.BMesh, faces: list[bmesh.types.BMFace], vec: tuple[float, float, float]) -> None:
    verts = list({v for f in faces for v in f.verts})
    if verts:
        bmesh.ops.translate(bm, verts=verts, vec=Vector(vec))


def _add_prism_z(
    bm: bmesh.types.BMesh,
    sides: int,
    radius: float,
    z0: float,
    z1: float,
    cx: float = 0.0,
    cy: float = 0.0,
    phase: float = 0.0,
) -> None:
    ring = [
        (
            cx + radius * math.cos(phase + 2.0 * math.pi * i / sides),
            cy + radius * math.sin(phase + 2.0 * math.pi * i / sides),
        )
        for i in range(sides)
    ]
    faces = extrude_profile(bm, ring, depth=z1 - z0, axis="Z", center_axis=False, cap=True)
    if abs(z0) > 1e-6:
        _translate_faces(bm, faces, (0.0, 0.0, z0))


def _add_frustum_z(
    bm: bmesh.types.BMesh,
    sides: int,
    r0: float,
    r1: float,
    z0: float,
    z1: float,
    phase: float = 0.0,
) -> None:
    bot = [
        bm.verts.new(
            (r0 * math.cos(phase + 2.0 * math.pi * i / sides), r0 * math.sin(phase + 2.0 * math.pi * i / sides), z0)
        )
        for i in range(sides)
    ]
    top = [
        bm.verts.new(
            (r1 * math.cos(phase + 2.0 * math.pi * i / sides), r1 * math.sin(phase + 2.0 * math.pi * i / sides), z1)
        )
        for i in range(sides)
    ]
    created: list[bmesh.types.BMFace] = []
    for i in range(sides):
        j = (i + 1) % sides
        created.append(bm.faces.new((bot[i], bot[j], top[j], top[i])))
    created.append(bm.faces.new(list(reversed(bot))))
    created.append(bm.faces.new(top))
    bmesh.ops.recalc_face_normals(bm, faces=created)


def _add_swept_rib(
    bm: bmesh.types.BMesh,
    points_3d: list[tuple[float, float, float]],
    half_w: float,
    half_h: float,
) -> None:
    """Sweep a rectangular rib section along a 3D polyline."""
    rings: list[list[bmesh.types.BMVert]] = []
    n = len(points_3d)
    for i, p in enumerate(points_3d):
        pv = Vector(p)
        if i == 0:
            tangent = (Vector(points_3d[1]) - pv).normalized()
        elif i == n - 1:
            tangent = (pv - Vector(points_3d[i - 1])).normalized()
        else:
            tangent = (Vector(points_3d[i + 1]) - Vector(points_3d[i - 1])).normalized()
        up_ref = Vector((0.0, 0.0, 1.0)) if abs(tangent.z) < 0.95 else Vector((1.0, 0.0, 0.0))
        side = tangent.cross(up_ref).normalized()
        up = side.cross(tangent).normalized()
        ring = [
            bm.verts.new(pv - side * half_w - up * half_h),
            bm.verts.new(pv + side * half_w - up * half_h),
            bm.verts.new(pv + side * half_w + up * half_h),
            bm.verts.new(pv - side * half_w + up * half_h),
        ]
        rings.append(ring)

    created: list[bmesh.types.BMFace] = []
    for i in range(n - 1):
        r0, r1 = rings[i], rings[i + 1]
        for k in range(4):
            kn = (k + 1) % 4
            created.append(bm.faces.new((r0[k], r0[kn], r1[kn], r1[k])))
    created.append(bm.faces.new(list(reversed(rings[0]))))
    created.append(bm.faces.new(rings[-1]))
    bmesh.ops.recalc_face_normals(bm, faces=created)


# ---------------------------------------------------------------------------
# Exact Lancet & Arch Curve Samplers (matching gothic_iron_door.py)
# ---------------------------------------------------------------------------


def get_lancet_arc_point(
    half_w: float, spring_z: float, apex_z: float, side: float, t: float
) -> tuple[float, float]:
    """Exact pointed lancet curve from tools/blender/props/gothic_iron_door.py."""
    c_x = half_w * 0.65
    term1 = (half_w + c_x) ** 2 - c_x**2 + spring_z**2 - apex_z**2
    c_z = term1 / (2.0 * (spring_z - apex_z))
    radius = math.sqrt(c_x**2 + (apex_z - c_z) ** 2)

    if side < 0.0:
        center_x = c_x
        ang_start = math.atan2(spring_z - c_z, -half_w - center_x)
        ang_end = math.atan2(apex_z - c_z, 0.0 - center_x)
    else:
        center_x = -c_x
        ang_start = math.atan2(spring_z - c_z, half_w - center_x)
        ang_end = math.atan2(apex_z - c_z, 0.0 - center_x)

    ang = ang_start + t * (ang_end - ang_start)
    return (center_x + radius * math.cos(ang), c_z + radius * math.sin(ang))


def sample_lancet_arch(half_w: float, spring_z: float, apex_z: float, half_segs: int = 8) -> list[tuple[float, float]]:
    """Sample full pointed lancet arch from (-half_w, spring_z) -> (0, apex_z) -> (+half_w, spring_z)."""
    pts: list[tuple[float, float]] = []
    for i in range(half_segs):
        pts.append(get_lancet_arc_point(half_w, spring_z, apex_z, -1.0, i / half_segs))
    pts.append((0.0, apex_z))
    for i in range(1, half_segs + 1):
        pts.append(get_lancet_arc_point(half_w, spring_z, apex_z, 1.0, 1.0 - i / half_segs))
    return pts


def sample_equilateral_arch(half_w: float, spring_z: float, half_segs: int = 8) -> tuple[list[tuple[float, float]], float]:
    """Equilateral pointed arch: radius = 2 * half_w, centers at opposite springings."""
    r = 2.0 * half_w
    apex_z = spring_z + half_w * math.sqrt(3.0)
    pts: list[tuple[float, float]] = []
    # Left arc: center at (+half_w, spring_z), angle pi -> 2*pi/3
    for i in range(half_segs):
        ang = math.pi - (math.pi / 3.0) * (i / half_segs)
        pts.append((half_w + r * math.cos(ang), spring_z + r * math.sin(ang)))
    pts.append((0.0, apex_z))
    # Right arc: center at (-half_w, spring_z), angle pi/3 -> 0
    for i in range(1, half_segs + 1):
        ang = (math.pi / 3.0) * (1.0 - i / half_segs)
        pts.append((-half_w + r * math.cos(ang), spring_z + r * math.sin(ang)))
    return pts, apex_z


def sample_tudor_arch(half_w: float, spring_z: float, apex_z: float, half_segs: int = 8) -> list[tuple[float, float]]:
    """Four-centered depressed Tudor arch from (-half_w, spring_z) to (+half_w, spring_z)."""
    rise = apex_z - spring_z
    pts_left: list[tuple[float, float]] = []
    for i in range(half_segs + 1):
        t = i / half_segs
        # Smooth four-centered approximation: steep haunch, shallow pointed crown
        x = -half_w * (1.0 - t) ** 1.35
        z = spring_z + rise * (1.0 - (1.0 - t) ** 2.2)
        pts_left.append((x, z))
    pts_left[-1] = (0.0, apex_z)
    pts_right = [(-x, z) for (x, z) in reversed(pts_left[:-1])]
    return pts_left + pts_right


def sample_ogee_arch(half_w: float, spring_z: float, apex_z: float, half_segs: int = 10) -> list[tuple[float, float]]:
    """S-curve ogee arch (concave lower haunch + convex upper reverse curve)."""
    rise = apex_z - spring_z
    pts_left: list[tuple[float, float]] = []
    for i in range(half_segs + 1):
        t = i / half_segs
        # Cubic S-curve from (-half_w, spring_z) to (0, apex_z)
        x = -half_w * (1.0 - (3.0 * t * t - 2.0 * t * t * t))
        z = spring_z + rise * t
        pts_left.append((x, z))
    pts_left[0] = (-half_w, spring_z)
    pts_left[-1] = (0.0, apex_z)
    pts_right = [(-x, z) for (x, z) in reversed(pts_left[:-1])]
    return pts_left + pts_right


def _build_arch_wall(
    width: float,
    height: float,
    depth: float,
    arch_pts: list[tuple[float, float]],
    add_hood_mold: bool = False,
) -> tuple[bmesh.types.BMesh, list[ColliderSpec]]:
    """Build a solid wall bay with an open arch cutout defined by `arch_pts` (left to right)."""
    bm = bmesh.new()
    hw = 0.5 * width
    open_hw = abs(arch_pts[0][0])
    apex_z = max(z for _, z in arch_pts)

    profile = [(-hw, 0.0), (-open_hw, 0.0)] + list(arch_pts) + [(open_hw, 0.0), (hw, 0.0), (hw, height), (-hw, height)]
    extrude_profile(bm, profile, depth=depth, axis="Y", center_axis=True, cap=True)

    if add_hood_mold:
        # Projecting chamfered surround molding around the arch opening
        mold_w = 0.14
        mold_d = depth + 0.08
        outer_arc = []
        for x, z in arch_pts:
            if abs(x) < 1e-4:
                outer_arc.append((0.0, z + mold_w * 1.15))
            else:
                sx = -1.0 if x < 0.0 else 1.0
                outer_arc.append((x + sx * mold_w, z + mold_w * 0.5))
        mold_prof = (
            [(-open_hw - mold_w, 0.0), (-open_hw, 0.0)]
            + list(arch_pts)
            + [(open_hw, 0.0), (open_hw + mold_w, 0.0)]
            + list(reversed(outer_arc))
        )
        extrude_profile(bm, mold_prof, depth=mold_d, axis="Y", center_axis=True, cap=True)

    _triangulate_ngons(bm)

    pier_w = hw - open_hw
    lintel_h = max(0.20, height - apex_z)
    colliders: list[ColliderSpec] = [
        BoxCollider("PierLeft", (pier_w, height, depth), (-hw + 0.5 * pier_w, 0.5 * height, 0.0)),
        BoxCollider("PierRight", (pier_w, height, depth), (hw - 0.5 * pier_w, 0.5 * height, 0.0)),
        BoxCollider("LintelTop", (2.0 * open_hw, lintel_h, depth), (0.0, height - 0.5 * lintel_h, 0.0)),
    ]
    return bm, colliders


# ---------------------------------------------------------------------------
# Group 1: Door Frames (2 pcs) — exact lancet fit for gothic_iron_door.tscn
# ---------------------------------------------------------------------------


def build_door_frame_lancet() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Standalone chamfered lancet stone surround: inner 1.22m W x 2.42m H, depth 0.35m."""
    bm = bmesh.new()
    inner_hw = 0.61   # 1.22m W (door 1.20m + 0.02m clearance)
    spring_z = 1.60
    inner_apex = 2.42  # 2.42m H (door 2.40m + 0.02m clearance)
    frame_w = 0.24
    depth = 0.35

    inner_arc = sample_lancet_arch(inner_hw, spring_z, inner_apex, half_segs=8)
    outer_arc = sample_lancet_arch(inner_hw + frame_w, spring_z, inner_apex + frame_w * 1.15, half_segs=8)
    profile = (
        [(-inner_hw - frame_w, 0.0), (-inner_hw, 0.0)]
        + inner_arc
        + [(inner_hw, 0.0), (inner_hw + frame_w, 0.0)]
        + list(reversed(outer_arc))
    )
    extrude_profile(bm, profile, depth=depth, axis="Y", center_axis=True, cap=True)

    # Stepped base plinth blocks on left & right jambs
    add_box(bm, (frame_w + 0.06, depth + 0.06, 0.22), (-inner_hw - 0.5 * frame_w - 0.03, 0.0, 0.11))
    add_box(bm, (frame_w + 0.06, depth + 0.06, 0.22), (inner_hw + 0.5 * frame_w + 0.03, 0.0, 0.11))
    _triangulate_ngons(bm)

    outer_apex = inner_apex + frame_w * 1.15
    lintel_h = outer_apex - inner_apex
    colliders: list[ColliderSpec] = [
        BoxCollider("JambLeft", (frame_w, inner_apex, depth), (-inner_hw - 0.5 * frame_w, 0.5 * inner_apex, 0.0)),
        BoxCollider("JambRight", (frame_w, inner_apex, depth), (inner_hw + 0.5 * frame_w, 0.5 * inner_apex, 0.0)),
        BoxCollider("LintelTop", (2.0 * (inner_hw + frame_w), lintel_h, depth), (0.0, inner_apex + 0.5 * lintel_h, 0.0)),
    ]
    return bm, 35.0, "gothic_stone", colliders


def build_door_wall_lancet_4x4() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m W x 4m H x 0.40m D stone wall bay with centered exact lancet doorway (1.22x2.42m)."""
    inner_arc = sample_lancet_arch(0.61, 1.60, 2.42, half_segs=8)
    bm, colliders = _build_arch_wall(4.0, 4.0, 0.40, inner_arc, add_hood_mold=True)
    return bm, 35.0, "gothic_stone", colliders


# ---------------------------------------------------------------------------
# Group 2: Voussoirs & Arches (8 pcs)
# ---------------------------------------------------------------------------


def build_voussoir_block() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Single radial tapered wedge stone: ~0.35m W x 0.45m H x 0.40m D."""
    bm = bmesh.new()
    profile = [(-0.125, 0.0), (0.125, 0.0), (0.175, 0.45), (-0.175, 0.45)]
    extrude_profile(bm, profile, depth=0.40, axis="Y", center_axis=True, cap=True)
    bmesh.ops.bevel(bm, geom=list(bm.edges), offset=0.02, segments=1, affect="EDGES", clamp_overlap=True)
    pts = [
        (-0.125, -0.20, 0.0), (0.125, -0.20, 0.0), (-0.125, 0.20, 0.0), (0.125, 0.20, 0.0),
        (-0.175, -0.20, 0.45), (0.175, -0.20, 0.45), (-0.175, 0.20, 0.45), (0.175, 0.20, 0.45),
    ]
    return bm, 0.0, "gothic_stone", [_convex_from_blender("Voussoir", pts)]


def build_keystone_pointed() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Pointed apex locking stone with V-soffit and stepped crest (0.50m x 0.70m x 0.46m)."""
    bm = bmesh.new()
    profile = [(-0.16, 0.0), (0.0, 0.14), (0.16, 0.0), (0.25, 0.56), (-0.25, 0.56)]
    extrude_profile(bm, profile, depth=0.46, axis="Y", center_axis=True, cap=True)
    add_box(bm, (0.54, 0.50, 0.14), (0.0, 0.0, 0.63))
    _triangulate_ngons(bm)
    pts = [
        (-0.16, -0.23, 0.0), (0.16, -0.23, 0.0), (-0.16, 0.23, 0.0), (0.16, 0.23, 0.0),
        (-0.27, -0.25, 0.70), (0.27, -0.25, 0.70), (-0.27, 0.25, 0.70), (0.27, 0.25, 0.70),
    ]
    return bm, 0.0, "gothic_stone", [_convex_from_blender("Keystone", pts)]


def build_arch_lancet_2m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    arc = sample_lancet_arch(0.60, 1.60, 2.80, half_segs=7)
    bm, cols = _build_arch_wall(2.0, 3.5, 0.45, arc, add_hood_mold=True)
    return bm, 35.0, "gothic_stone", cols


def build_arch_lancet_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    arc = sample_lancet_arch(1.20, 2.00, 3.80, half_segs=8)
    bm, cols = _build_arch_wall(4.0, 4.5, 0.50, arc, add_hood_mold=True)
    return bm, 35.0, "gothic_stone", cols


def build_arch_equilateral_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    arc, _ = sample_equilateral_arch(1.20, 1.25, half_segs=8)
    bm, cols = _build_arch_wall(4.0, 4.0, 0.50, arc, add_hood_mold=True)
    return bm, 35.0, "gothic_stone", cols


def build_arch_tudor_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    arc = sample_tudor_arch(1.30, 1.60, 2.75, half_segs=8)
    bm, cols = _build_arch_wall(4.0, 3.5, 0.50, arc, add_hood_mold=True)
    return bm, 35.0, "gothic_stone", cols


def build_arch_ogee_2m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    arc = sample_ogee_arch(0.60, 1.50, 2.85, half_segs=8)
    bm, cols = _build_arch_wall(2.0, 3.5, 0.45, arc, add_hood_mold=True)
    return bm, 35.0, "gothic_stone", cols


def build_blind_arcade_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m W x 4m H x 0.45m D solid wall with twin recessed pointed lancet blind arches."""
    bm = bmesh.new()
    # Rear solid backing wall (0.25m thick)
    add_box(bm, (4.0, 0.25, 4.0), (0.0, 0.10, 2.0))
    # Front blind-arcade facade layer (0.20m thick) with twin recessed arch bays
    for cx in (-1.0, 1.0):
        arc = sample_lancet_arch(0.65, 1.40, 3.10, half_segs=6)
        shifted = [(x + cx, z) for (x, z) in arc]
        prof = (
            [(cx - 1.0, 0.0), (cx - 0.65, 0.0)]
            + shifted
            + [(cx + 0.65, 0.0), (cx + 1.0, 0.0), (cx + 1.0, 4.0), (cx - 1.0, 4.0)]
        )
        faces = extrude_profile(bm, prof, depth=0.20, axis="Y", center_axis=True, cap=True)
        _translate_faces(bm, faces, (0.0, -0.125, 0.0))
    _triangulate_ngons(bm)
    return bm, 35.0, "gothic_stone", [BoxCollider("Wall", (4.0, 4.0, 0.45), (0.0, 2.0, 0.0))]


# ---------------------------------------------------------------------------
# Group 3: Vaults, Ribs & Pendentives (8 pcs)
# ---------------------------------------------------------------------------


def _vault_arch_pts_3d(
    p0: tuple[float, float, float], p1: tuple[float, float, float], apex_z: float, segs: int = 8
) -> list[tuple[float, float, float]]:
    """Pointed rib curve between p0 and p1 peaking at `apex_z` at midpoint."""
    pts: list[tuple[float, float, float]] = []
    for i in range(segs + 1):
        t = i / segs
        x = p0[0] + (p1[0] - p0[0]) * t
        y = p0[1] + (p1[1] - p0[1]) * t
        u = 1.0 - abs(2.0 * t - 1.0)  # 0 at ends, 1 at center
        z = p0[2] + (apex_z - p0[2]) * math.sin(0.5 * math.pi * u) ** 0.85
        pts.append((x, y, z))
    return pts


def _add_vault_shell_and_corners(
    bm: bmesh.types.BMesh, spring_z: float, crown_z: float, extra_transverse: bool = False
) -> list[ColliderSpec]:
    """Build 4 corner responds, pointed perimeter arches, diagonal ribs, roof web, and boss."""
    corners = [(-1.82, -1.82), (1.82, -1.82), (1.82, 1.82), (-1.82, 1.82)]
    for cx, cy in corners:
        add_box(bm, (0.36, 0.36, spring_z), (cx, cy, 0.5 * spring_z))

    # 4 perimeter wall ribs
    edge_pairs = [
        ((-1.82, -1.82, spring_z), (1.82, -1.82, spring_z)),
        ((1.82, -1.82, spring_z), (1.82, 1.82, spring_z)),
        ((1.82, 1.82, spring_z), (-1.82, 1.82, spring_z)),
        ((-1.82, 1.82, spring_z), (-1.82, -1.82, spring_z)),
    ]
    for p0, p1 in edge_pairs:
        _add_swept_rib(bm, _vault_arch_pts_3d(p0, p1, crown_z - 0.15, segs=6), 0.11, 0.12)

    # 2 crossing diagonal ribs
    _add_swept_rib(bm, _vault_arch_pts_3d((-1.82, -1.82, spring_z), (1.82, 1.82, spring_z), crown_z, segs=8), 0.10, 0.12)
    _add_swept_rib(bm, _vault_arch_pts_3d((-1.82, 1.82, spring_z), (1.82, -1.82, spring_z), crown_z, segs=8), 0.10, 0.12)

    if extra_transverse:
        # Mid-side responds + extra central transverse rib (sexpartite)
        for sx in (-1.82, 1.82):
            add_box(bm, (0.32, 0.32, spring_z), (sx, 0.0, 0.5 * spring_z))
        _add_swept_rib(bm, _vault_arch_pts_3d((-1.82, 0.0, spring_z), (1.82, 0.0, spring_z), crown_z, segs=8), 0.10, 0.12)

    # Central boss medallion + vault ceiling roof slab
    _add_prism_z(bm, 8, 0.28, crown_z - 0.18, crown_z + 0.08)
    add_box(bm, (4.0, 4.0, 0.26), (0.0, 0.0, crown_z + 0.13))

    colliders: list[ColliderSpec] = [
        BoxCollider("CornerNW", (0.36, spring_z, 0.36), (-1.82, 0.5 * spring_z, -1.82)),
        BoxCollider("CornerNE", (0.36, spring_z, 0.36), (1.82, 0.5 * spring_z, -1.82)),
        BoxCollider("CornerSW", (0.36, spring_z, 0.36), (-1.82, 0.5 * spring_z, 1.82)),
        BoxCollider("CornerSE", (0.36, spring_z, 0.36), (1.82, 0.5 * spring_z, 1.82)),
        BoxCollider("VaultCap", (4.0, 0.30, 4.0), (0.0, crown_z + 0.11, 0.0)),
    ]
    if extra_transverse:
        colliders.append(BoxCollider("MidW", (0.32, spring_z, 0.32), (-1.82, 0.5 * spring_z, 0.0)))
        colliders.append(BoxCollider("MidE", (0.32, spring_z, 0.32), (1.82, 0.5 * spring_z, 0.0)))
    return colliders


def build_rib_vault_quad_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    bm = bmesh.new()
    cols = _add_vault_shell_and_corners(bm, spring_z=1.50, crown_z=3.34, extra_transverse=False)
    _triangulate_ngons(bm)
    return bm, 35.0, "gothic_stone", cols


def build_rib_vault_sexpartite_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    bm = bmesh.new()
    cols = _add_vault_shell_and_corners(bm, spring_z=1.50, crown_z=3.34, extra_transverse=True)
    _triangulate_ngons(bm)
    return bm, 35.0, "gothic_stone", cols


def build_rib_vault_fan_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m x 4m fan vault bay with 4 corner radiating conoid rib fans + central spandrel cap."""
    bm = bmesh.new()
    spring_z = 1.50
    crown_z = 3.34
    corners = [(-1.82, -1.82, 0.0), (1.82, -1.82, 0.5 * math.pi), (1.82, 1.82, math.pi), (-1.82, 1.82, 1.5 * math.pi)]
    for cx, cy, start_ang in corners:
        add_box(bm, (0.36, 0.36, spring_z), (cx, cy, 0.5 * spring_z))
        # 5 radiating fan ribs per corner sweeping 90 degrees inward
        for k in range(5):
            ang = start_ang + (0.5 * math.pi) * (k / 4.0)
            pts: list[tuple[float, float, float]] = []
            for s in range(6):
                t = s / 5.0
                rad = 1.85 * math.sin(0.5 * math.pi * t)
                z = spring_z + (crown_z - spring_z) * (1.0 - math.cos(0.5 * math.pi * t))
                pts.append((cx + rad * math.cos(ang), cy + rad * math.sin(ang), z))
            _add_swept_rib(bm, pts, 0.06, 0.07)

    # Central boss ring + vault cap slab
    _add_prism_z(bm, 8, 0.40, crown_z - 0.14, crown_z + 0.08)
    add_box(bm, (4.0, 4.0, 0.26), (0.0, 0.0, crown_z + 0.13))
    _triangulate_ngons(bm)

    colliders: list[ColliderSpec] = [
        BoxCollider("CornerNW", (0.36, spring_z, 0.36), (-1.82, 0.5 * spring_z, -1.82)),
        BoxCollider("CornerNE", (0.36, spring_z, 0.36), (1.82, 0.5 * spring_z, -1.82)),
        BoxCollider("CornerSW", (0.36, spring_z, 0.36), (-1.82, 0.5 * spring_z, 1.82)),
        BoxCollider("CornerSE", (0.36, spring_z, 0.36), (1.82, 0.5 * spring_z, 1.82)),
        BoxCollider("VaultCap", (4.0, 0.30, 4.0), (0.0, crown_z + 0.11, 0.0)),
    ]
    return bm, 35.0, "gothic_stone", colliders


def build_barrel_vault_pointed_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m W x 4m L x 3.5m H pointed-arch barrel vault tunnel bay with 3 transverse ribs."""
    bm = bmesh.new()
    inner_arc = sample_lancet_arch(1.68, 1.50, 3.18, half_segs=6)
    outer_arc = sample_lancet_arch(2.00, 1.50, 3.50, half_segs=6)
    profile = [(-2.0, 0.0), (-1.68, 0.0)] + inner_arc + [(1.68, 0.0), (2.0, 0.0)] + list(reversed(outer_arc))
    extrude_profile(bm, profile, depth=4.0, axis="Y", center_axis=True, cap=True)

    # 3 interior transverse ribs at y = -1.85, 0.0, +1.85
    for ry in (-1.85, 0.0, 1.85):
        rib_pts = [(x, ry, z) for (x, z) in inner_arc]
        _add_swept_rib(bm, rib_pts, 0.10, 0.11)
    _triangulate_ngons(bm)

    # Pass-through tunnel colliders: 2 side walls + 2 sloped pointed roof halves
    colliders: list[ColliderSpec] = [
        BoxCollider("WallLeft", (0.32, 1.60, 4.0), (-1.84, 0.80, 0.0)),
        BoxCollider("WallRight", (0.32, 1.60, 4.0), (1.84, 0.80, 0.0)),
        _convex_from_blender(
            "RoofLeft",
            [
                (-2.0, -2.0, 1.50), (-1.68, -2.0, 1.50), (0.0, -2.0, 3.18), (0.0, -2.0, 3.50),
                (-2.0, 2.0, 1.50), (-1.68, 2.0, 1.50), (0.0, 2.0, 3.18), (0.0, 2.0, 3.50),
            ],
        ),
        _convex_from_blender(
            "RoofRight",
            [
                (1.68, -2.0, 1.50), (2.0, -2.0, 1.50), (0.0, -2.0, 3.50), (0.0, -2.0, 3.18),
                (1.68, 2.0, 1.50), (2.0, 2.0, 1.50), (0.0, 2.0, 3.50), (0.0, 2.0, 3.18),
            ],
        ),
    ]
    return bm, 35.0, "gothic_stone", colliders


def build_vault_rib_diagonal_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Standalone arched diagonal stone rib: 4m span x 2.0m H x 0.24m W."""
    bm = bmesh.new()
    pts = _vault_arch_pts_3d((-2.0, 0.0, 0.12), (2.0, 0.0, 0.12), 1.88, segs=10)
    _add_swept_rib(bm, pts, 0.12, 0.12)
    colliders: list[ColliderSpec] = [
        _convex_from_blender(
            "RibLeft",
            [
                (-2.0, -0.12, 0.0), (-1.75, -0.12, 0.0), (0.0, -0.12, 1.76), (0.0, -0.12, 2.0),
                (-2.0, 0.12, 0.0), (-1.75, 0.12, 0.0), (0.0, 0.12, 1.76), (0.0, 0.12, 2.0),
            ],
        ),
        _convex_from_blender(
            "RibRight",
            [
                (1.75, -0.12, 0.0), (2.0, -0.12, 0.0), (0.0, -0.12, 2.0), (0.0, -0.12, 1.76),
                (1.75, 0.12, 0.0), (2.0, 0.12, 0.0), (0.0, 0.12, 2.0), (0.0, 0.12, 1.76),
            ],
        ),
    ]
    return bm, 35.0, "gothic_stone", colliders


def build_vault_boss() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Carved octagonal rib intersection keystone boss (0.60m dia x 0.35m H)."""
    bm = bmesh.new()
    _add_frustum_z(bm, 8, 0.20, 0.30, 0.0, 0.14)
    _add_prism_z(bm, 8, 0.30, 0.14, 0.28)
    _add_frustum_z(bm, 8, 0.30, 0.24, 0.28, 0.35)
    # 4 short rib-socket stubs
    add_box(bm, (0.64, 0.16, 0.14), (0.0, 0.0, 0.21))
    add_box(bm, (0.16, 0.64, 0.14), (0.0, 0.0, 0.21))
    _triangulate_ngons(bm)
    return bm, 0.0, "gothic_stone", [CylinderCollider("Boss", radius=0.30, height=0.35, pos=(0.0, 0.175, 0.0))]


def build_pendentive_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m x 4m x 2.0m H spherical-triangle dome transition bay (square -> 3.4m circular drum)."""
    bm = bmesh.new()
    h = 2.0
    r_drum = 1.70
    # 4 stepped corner pendentive tiers transitioning square corners to circular drum ring
    tiers = 5
    for t_idx in range(tiers):
        z0 = h * (t_idx / tiers)
        z1 = h * ((t_idx + 1) / tiers)
        frac = (t_idx + 1) / tiers
        # Inner cutout radius tightens from corner (2.45) to drum (1.70)
        r_cut = 2.40 - (2.40 - r_drum) * (frac ** 0.75)
        for sx, sy, start_a in [(-1, -1, 0.0), (1, -1, 0.5 * math.pi), (1, 1, math.pi), (-1, 1, 1.5 * math.pi)]:
            cx, cy = 2.0 * sx, 2.0 * sy
            # Corner wedge clipped by circle of radius r_cut centered at origin
            # Compute intersection of circle r_cut with box [-2, 2]^2 in this quadrant
            a0 = start_a + math.pi
            pts = []
            for s in range(5):
                ang = a0 + 0.5 * math.pi * (s / 4.0)
                px = max(-2.0, min(2.0, r_cut * math.cos(ang)))
                py = max(-2.0, min(2.0, r_cut * math.sin(ang)))
                pts.append((px, py))
            prof = [(cx, cy)] + pts
            # Filter near-duplicate consecutive vertices
            clean_prof = []
            for p in prof:
                if not clean_prof or (abs(p[0] - clean_prof[-1][0]) > 1e-3 or abs(p[1] - clean_prof[-1][1]) > 1e-3):
                    clean_prof.append(p)
            if len(clean_prof) >= 3:
                faces = extrude_profile(bm, clean_prof, depth=z1 - z0, axis="Z", center_axis=False, cap=True)
                _translate_faces(bm, faces, (0.0, 0.0, z0))
    _triangulate_ngons(bm)

    # 4 corner box colliders leaving central circular dome opening completely pass-through
    colliders: list[ColliderSpec] = [
        BoxCollider("PendNW", (0.75, h, 0.75), (-1.625, 0.5 * h, -1.625)),
        BoxCollider("PendNE", (0.75, h, 0.75), (1.625, 0.5 * h, -1.625)),
        BoxCollider("PendSW", (0.75, h, 0.75), (-1.625, 0.5 * h, 1.625)),
        BoxCollider("PendSE", (0.75, h, 0.75), (1.625, 0.5 * h, 1.625)),
    ]
    return bm, 35.0, "gothic_stone", colliders


def build_squinch_corner_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m x 4m x 2.0m H corner diagonal stepped squinch transition (square -> octagon)."""
    bm = bmesh.new()
    h = 2.0
    # 3 stepped diagonal corner corbel courses bridging each corner
    steps = [(0.55, 0.0, 0.65), (0.95, 0.65, 1.32), (1.35, 1.32, 2.0)]
    for span, z0, z1 in steps:
        for sx, sy in [(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)]:
            prof = [(2.0 * sx, 2.0 * sy), (2.0 * sx - span * sx, 2.0 * sy), (2.0 * sx, 2.0 * sy - span * sy)]
            faces = extrude_profile(bm, prof, depth=z1 - z0, axis="Z", center_axis=False, cap=True)
            _translate_faces(bm, faces, (0.0, 0.0, z0))
    _triangulate_ngons(bm)

    colliders: list[ColliderSpec] = [
        BoxCollider("SquinchNW", (0.85, h, 0.85), (-1.575, 0.5 * h, -1.575)),
        BoxCollider("SquinchNE", (0.85, h, 0.85), (1.575, 0.5 * h, -1.575)),
        BoxCollider("SquinchSW", (0.85, h, 0.85), (-1.575, 0.5 * h, 1.575)),
        BoxCollider("SquinchSE", (0.85, h, 0.85), (1.575, 0.5 * h, 1.575)),
    ]
    return bm, 0.0, "gothic_stone", colliders


# ---------------------------------------------------------------------------
# Group 4: Tracery Windows (5 pcs)
# ---------------------------------------------------------------------------


def build_window_lancet_1x3() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """2m W x 4m H x 0.40m D wall w/ narrow 0.80m x 2.60m lancet window opening."""
    bm = bmesh.new()
    sill_z = 0.70
    spring_z = 2.30
    apex_z = 3.30
    open_hw = 0.40
    depth = 0.40

    # Sill slab (0..0.70m) + projecting sill ledge
    add_box(bm, (2.0, depth, sill_z), (0.0, 0.0, 0.5 * sill_z))
    add_box(bm, (1.10, depth + 0.12, 0.12), (0.0, 0.0, sill_z - 0.06))
    # Upper wall with lancet arch cutout from sill_z..4.0m
    arc = sample_lancet_arch(open_hw, spring_z, apex_z, half_segs=6)
    prof = [(-1.0, sill_z), (-open_hw, sill_z)] + arc + [(open_hw, sill_z), (1.0, sill_z), (1.0, 4.0), (-1.0, 4.0)]
    extrude_profile(bm, prof, depth=depth, axis="Y", center_axis=True, cap=True)
    _triangulate_ngons(bm)

    colliders: list[ColliderSpec] = [
        BoxCollider("WallLeft", (0.60, 4.0, depth), (-0.70, 2.0, 0.0)),
        BoxCollider("WallRight", (0.60, 4.0, depth), (0.70, 2.0, 0.0)),
        BoxCollider("Sill", (0.80, sill_z, depth), (0.0, 0.5 * sill_z, 0.0)),
        BoxCollider("Lintel", (0.80, 4.0 - apex_z, depth), (0.0, apex_z + 0.5 * (4.0 - apex_z), 0.0)),
    ]
    return bm, 35.0, "gothic_stone", colliders


def build_window_lancet_twin_2x3() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m W x 4m H x 0.40m D wall w/ twin 0.90x2.40m lancets + central mullion."""
    bm = bmesh.new()
    sill_z = 0.80
    spring_z = 2.30
    apex_z = 3.20
    depth = 0.40
    # Left lancet center x=-0.60 (hw=0.45 -> -1.05..-0.15), right center x=+0.60 (+0.15..+1.05), mullion 0.30m
    add_box(bm, (4.0, depth, sill_z), (0.0, 0.0, 0.5 * sill_z))
    add_box(bm, (2.40, depth + 0.12, 0.12), (0.0, 0.0, sill_z - 0.06))

    # Build two 2m half-bays meeting at x=0
    for cx in (-1.0, 1.0):
        # Lancet offset toward center mullion
        lcx = -0.60 if cx < 0.0 else 0.60
        arc = [(x + lcx, z) for (x, z) in sample_lancet_arch(0.45, spring_z, apex_z, half_segs=5)]
        x_min, x_max = (-2.0, 0.0) if cx < 0.0 else (0.0, 2.0)
        prof = [(x_min, sill_z), (lcx - 0.45, sill_z)] + arc + [(lcx + 0.45, sill_z), (x_max, sill_z), (x_max, 4.0), (x_min, 4.0)]
        extrude_profile(bm, prof, depth=depth, axis="Y", center_axis=True, cap=True)
    _triangulate_ngons(bm)

    colliders: list[ColliderSpec] = [
        BoxCollider("WallLeft", (0.95, 4.0, depth), (-1.525, 2.0, 0.0)),
        BoxCollider("WallRight", (0.95, 4.0, depth), (1.525, 2.0, 0.0)),
        BoxCollider("Mullion", (0.30, apex_z - sill_z, depth), (0.0, 0.5 * (sill_z + apex_z), 0.0)),
        BoxCollider("Sill", (2.10, sill_z, depth), (0.0, 0.5 * sill_z, 0.0)),
        BoxCollider("Lintel", (2.10, 4.0 - apex_z, depth), (0.0, apex_z + 0.5 * (4.0 - apex_z), 0.0)),
    ]
    return bm, 35.0, "gothic_stone", colliders


def _build_pierced_circle_wall(
    bm: bmesh.types.BMesh,
    width: float,
    height: float,
    depth: float,
    radius: float,
    segments: int,
) -> None:
    """Build a rectangular wall of (width x height x depth) with a centered circular cutout."""
    hw = 0.5 * width
    hh = 0.5 * height
    cz = hh
    # Split into 4 quadrant frames so every polygon is simple (no holes)
    q_segs = max(2, segments // 4)
    quads = [
        (0.0, 0.5 * math.pi, (hw, cz), (hw, height), (0.0, height)),
        (0.5 * math.pi, math.pi, (0.0, height), (-hw, height), (-hw, cz)),
        (math.pi, 1.5 * math.pi, (-hw, cz), (-hw, 0.0), (0.0, 0.0)),
        (1.5 * math.pi, 2.0 * math.pi, (0.0, 0.0), (hw, 0.0), (hw, cz)),
    ]
    for a0, a1, p_start, p_corner, p_end in quads:
        arc = sample_arc(0.0, cz, radius, a0, a1, segments=q_segs)
        prof = [p_start, p_corner, p_end] + list(reversed(arc))
        extrude_profile(bm, prof, depth=depth, axis="Y", center_axis=True, cap=True)


def build_window_rose_3m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m W x 4m H x 0.40m D wall w/ 2.6m dia rose window cutout + 8 radial mullions."""
    bm = bmesh.new()
    r = 1.30
    cz = 2.0
    depth = 0.40
    _build_pierced_circle_wall(bm, 4.0, 4.0, depth, r, segments=24)

    # Central oculus hub + 8 radial stone spokes
    for i in range(8):
        ang = i * (math.pi / 4.0)
        p0 = (0.28 * math.cos(ang), 0.0, cz + 0.28 * math.sin(ang))
        p1 = (r * math.cos(ang), 0.0, cz + r * math.sin(ang))
        _add_swept_rib(bm, [p0, p1], 0.05, 0.09)
    # Hub cylinder along Y
    hub_ring = [(0.30 * math.cos(2.0 * math.pi * i / 8), cz + 0.30 * math.sin(2.0 * math.pi * i / 8)) for i in range(8)]
    extrude_profile(bm, hub_ring, depth=0.22, axis="Y", center_axis=True, cap=True)
    _triangulate_ngons(bm)

    margin = 2.0 - r
    colliders: list[ColliderSpec] = [
        BoxCollider("WallLeft", (margin, 4.0, depth), (-2.0 + 0.5 * margin, 2.0, 0.0)),
        BoxCollider("WallRight", (margin, 4.0, depth), (2.0 - 0.5 * margin, 2.0, 0.0)),
        BoxCollider("Sill", (2.0 * r, margin, depth), (0.0, 0.5 * margin, 0.0)),
        BoxCollider("Lintel", (2.0 * r, margin, depth), (0.0, 4.0 - 0.5 * margin, 0.0)),
    ]
    return bm, 35.0, "gothic_stone", colliders


def _build_foil_window(lobes: int) -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """2m x 2m x 0.30m stone frame with N-lobed foil cutout (3=trefoil, 4=quatrefoil)."""
    bm = bmesh.new()
    depth = 0.30
    r_cut = 0.72
    _build_pierced_circle_wall(bm, 2.0, 2.0, depth, r_cut, segments=16)

    # Add N cusped foil spandrel teeth projecting inward between lobes
    for i in range(lobes):
        ang = (0.5 * math.pi) + (2.0 * math.pi * (i + 0.5) / lobes)
        cx = (r_cut - 0.10) * math.cos(ang)
        cz = 1.0 + (r_cut - 0.10) * math.sin(ang)
        # Small triangular cusp pointing toward center
        ux, uz = -math.cos(ang), -math.sin(ang)
        tx, tz = -uz, ux
        prof = [
            (cx + tx * 0.14 - ux * 0.14, cz + tz * 0.14 - uz * 0.14),
            (cx - tx * 0.14 - ux * 0.14, cz - tz * 0.14 - uz * 0.14),
            (cx + ux * 0.18, cz + uz * 0.18),
        ]
        extrude_profile(bm, prof, depth=depth * 0.85, axis="Y", center_axis=True, cap=True)
    _triangulate_ngons(bm)

    margin = 1.0 - r_cut
    colliders: list[ColliderSpec] = [
        BoxCollider("FrameLeft", (margin, 2.0, depth), (-1.0 + 0.5 * margin, 1.0, 0.0)),
        BoxCollider("FrameRight", (margin, 2.0, depth), (1.0 - 0.5 * margin, 1.0, 0.0)),
        BoxCollider("FrameBot", (2.0 * r_cut, margin, depth), (0.0, 0.5 * margin, 0.0)),
        BoxCollider("FrameTop", (2.0 * r_cut, margin, depth), (0.0, 2.0 - 0.5 * margin, 0.0)),
    ]
    return bm, 35.0, "gothic_stone", colliders


# ---------------------------------------------------------------------------
# Group 5: Piers & Buttresses (5 pcs)
# ---------------------------------------------------------------------------


def build_clustered_pier_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Compound pier: central octagonal core + 4 engaged shafts, ~0.9m dia x 4m H."""
    bm = bmesh.new()
    _add_prism_z(bm, 8, 0.34, 0.0, 4.0)
    for sx, sy in [(-0.32, 0.0), (0.32, 0.0), (0.0, -0.32), (0.0, 0.32)]:
        _add_prism_z(bm, 8, 0.14, 0.0, 4.0, cx=sx, cy=sy)
    # Base collar & top necking ring
    _add_prism_z(bm, 8, 0.48, 0.0, 0.24)
    _add_prism_z(bm, 8, 0.48, 3.76, 4.0)
    _triangulate_ngons(bm)
    return bm, 35.0, "gothic_stone", [CylinderCollider("Pier", radius=0.45, height=4.0, pos=(0.0, 2.0, 0.0))]


def build_pier_base_plinth() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """1.2m stepped octagonal plinth base, 0.6m H."""
    bm = bmesh.new()
    _add_prism_z(bm, 8, 0.60, 0.0, 0.22)
    _add_frustum_z(bm, 8, 0.60, 0.52, 0.22, 0.42)
    _add_frustum_z(bm, 8, 0.52, 0.45, 0.42, 0.60)
    _triangulate_ngons(bm)
    return bm, 0.0, "gothic_stone", [CylinderCollider("Plinth", radius=0.60, height=0.60, pos=(0.0, 0.30, 0.0))]


def build_pier_capital() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Flared octagonal foliate-block capital, 0.6m H."""
    bm = bmesh.new()
    _add_prism_z(bm, 8, 0.44, 0.0, 0.12)
    _add_frustum_z(bm, 8, 0.44, 0.58, 0.12, 0.44)
    _add_prism_z(bm, 8, 0.60, 0.44, 0.60)
    _triangulate_ngons(bm)
    return bm, 0.0, "gothic_stone", [CylinderCollider("Capital", radius=0.60, height=0.60, pos=(0.0, 0.30, 0.0))]


def build_buttress_wall_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Stepped exterior wall buttress: 1.0m W x 1.2m D x 4.0m H with weatherings."""
    bm = bmesh.new()
    # Profile in YZ (extruded along X by 1.0m): back flush at y=-0.60, front steps inward
    profile = [
        (-0.60, 0.0), (0.60, 0.0), (0.60, 1.35), (0.35, 1.55),
        (0.35, 2.65), (0.10, 2.85), (0.10, 3.80), (-0.60, 4.0),
    ]
    extrude_profile(bm, profile, depth=1.0, axis="X", center_axis=True, cap=True)
    _triangulate_ngons(bm)
    colliders: list[ColliderSpec] = [
        BoxCollider("Tier0", (1.0, 1.45, 1.20), (0.0, 0.725, 0.0)),
        BoxCollider("Tier1", (1.0, 1.30, 0.95), (0.0, 2.10, 0.125)),
        BoxCollider("Tier2", (1.0, 1.25, 0.70), (0.0, 3.375, 0.25)),
    ]
    return bm, 0.0, "gothic_stone", colliders


def build_flying_buttress_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m span arched flyer + outer pinnacle pier (4.0m H, open underneath)."""
    bm = bmesh.new()
    # Outer pier at x in [+1.2, +2.0] (0.8m sq x 4.0m H) + small spire cap
    add_box(bm, (0.80, 0.80, 3.40), (1.60, 0.0, 1.70))
    _add_frustum_z(bm, 4, 0.56, 0.06, 3.40, 4.0, phase=0.25 * math.pi)
    for v in bm.verts:
        if v.co.z > 3.39 and abs(v.co.x) < 0.7:
            v.co.x += 1.60

    # Arched flyer from outer pier (x=1.2, z=1.9) to wall abutment (x=-2.0, z=3.6)
    flyer_pts: list[tuple[float, float, float]] = []
    for i in range(9):
        t = i / 8.0
        x = 1.20 - 3.20 * t
        z = 1.90 + 1.70 * math.sin(0.5 * math.pi * t) ** 0.85
        flyer_pts.append((x, 0.0, z))
    _add_swept_rib(bm, flyer_pts, 0.24, 0.26)
    # Straight sloped coping beam over flyer
    _add_swept_rib(bm, [(1.20, 0.0, 2.40), (-2.0, 0.0, 3.85)], 0.26, 0.12)
    _triangulate_ngons(bm)

    colliders: list[ColliderSpec] = [
        BoxCollider("OuterPier", (0.80, 4.0, 0.80), (1.60, 2.0, 0.0)),
        _convex_from_blender(
            "Flyer",
            [
                (1.20, -0.26, 1.65), (1.20, -0.26, 2.52), (-2.0, -0.26, 3.35), (-2.0, -0.26, 3.97),
                (1.20, 0.26, 1.65), (1.20, 0.26, 2.52), (-2.0, 0.26, 3.35), (-2.0, 0.26, 3.97),
            ],
        ),
    ]
    return bm, 35.0, "gothic_stone", colliders


# ---------------------------------------------------------------------------
# Group 6: Upper Trim & Balustrades (5 pcs)
# ---------------------------------------------------------------------------


def build_pinnacle_spire() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """0.7m sq base tapering to 3.0m tall finial spire."""
    bm = bmesh.new()
    add_box(bm, (0.70, 0.70, 0.55), (0.0, 0.0, 0.275))
    add_box(bm, (0.56, 0.56, 0.75), (0.0, 0.0, 0.925))
    _add_frustum_z(bm, 8, 0.32, 0.05, 1.30, 2.82)
    _add_frustum_z(bm, 8, 0.10, 0.02, 2.82, 3.00)
    _triangulate_ngons(bm)
    colliders: list[ColliderSpec] = [
        BoxCollider("Base", (0.70, 1.30, 0.70), (0.0, 0.65, 0.0)),
        CylinderCollider("Spire", radius=0.25, height=1.70, pos=(0.0, 2.15, 0.0)),
    ]
    return bm, 0.0, "gothic_stone", colliders


def build_corbel_bracket() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Stepped cantilevered stone bracket: 0.5m W x 0.7m D x 0.6m H."""
    bm = bmesh.new()
    profile = [
        (-0.35, 0.0), (-0.15, 0.0), (-0.10, 0.16), (0.08, 0.22),
        (0.14, 0.38), (0.35, 0.44), (0.35, 0.60), (-0.35, 0.60),
    ]
    extrude_profile(bm, profile, depth=0.50, axis="X", center_axis=True, cap=True)
    _triangulate_ngons(bm)
    pts = [
        (-0.25, -0.35, 0.0), (0.25, -0.35, 0.0), (-0.25, -0.15, 0.0), (0.25, -0.15, 0.0),
        (-0.25, -0.35, 0.60), (0.25, -0.35, 0.60), (-0.25, 0.35, 0.60), (0.25, 0.35, 0.60),
    ]
    return bm, 0.0, "gothic_stone", [_convex_from_blender("Corbel", pts)]


def build_battlement_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m W parapet wall w/ 3 merlons & 2 crenels, 1.4m H, 0.45m D."""
    bm = bmesh.new()
    add_box(bm, (4.0, 0.45, 0.80), (0.0, 0.0, 0.40))
    merlon_xs = (-1.60, 0.0, 1.60)
    colliders: list[ColliderSpec] = [BoxCollider("Parapet", (4.0, 0.80, 0.45), (0.0, 0.40, 0.0))]
    for idx, mx in enumerate(merlon_xs):
        add_box(bm, (0.80, 0.45, 0.50), (mx, 0.0, 1.05))
        add_box(bm, (0.86, 0.51, 0.10), (mx, 0.0, 1.35))
        colliders.append(BoxCollider(f"Merlon{idx}", (0.80, 0.60, 0.45), (mx, 1.10, 0.0)))
    return bm, 0.0, "gothic_stone", colliders


def build_balustrade_quatrefoil_2m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """2m W x 1.1m H x 0.25m D stone railing w/ twin pierced quatrefoil panels."""
    bm = bmesh.new()
    # Bottom plinth, top rail, end piers, central pier
    add_box(bm, (2.0, 0.25, 0.16), (0.0, 0.0, 0.08))
    add_box(bm, (2.0, 0.28, 0.14), (0.0, 0.0, 1.03))
    for px in (-0.92, 0.0, 0.92):
        add_box(bm, (0.16, 0.24, 0.80), (px, 0.0, 0.56))
    # Two pierced quatrefoil panel frames in X=[-0.84..-0.08] and [+0.08..+0.84], Z=[0.16..0.96]
    for cx in (-0.46, 0.46):
        # 4 corner spandrel blocks forming diamond/quatrefoil pierced opening
        for sx in (-1.0, 1.0):
            for sz in (-1.0, 1.0):
                add_box(bm, (0.18, 0.16, 0.18), (cx + sx * 0.29, 0.0, 0.56 + sz * 0.31))
        # Inner cusped diamond ring
        _add_swept_rib(
            bm,
            [(cx, 0.0, 0.24), (cx + 0.26, 0.0, 0.56), (cx, 0.0, 0.88), (cx - 0.26, 0.0, 0.56), (cx, 0.0, 0.24)],
            0.04,
            0.06,
        )
    _triangulate_ngons(bm)
    return bm, 0.0, "gothic_stone", [BoxCollider("Balustrade", (2.0, 1.10, 0.28), (0.0, 0.55, 0.0))]


def build_cornice_molding_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m W profiled horizontal stringcourse/cornice, 0.40m H x 0.45m D."""
    bm = bmesh.new()
    profile = [
        (-0.225, 0.0), (-0.02, 0.0), (0.02, 0.10), (0.12, 0.14),
        (0.18, 0.26), (0.225, 0.30), (0.225, 0.40), (-0.225, 0.40),
    ]
    extrude_profile(bm, profile, depth=4.0, axis="X", center_axis=True, cap=True)
    _triangulate_ngons(bm)
    return bm, 0.0, "gothic_stone", [BoxCollider("Cornice", (4.0, 0.40, 0.45), (0.0, 0.20, 0.0))]


PIECES = [
    # 1. Door Frames (2)
    ("gothic_door_frame_lancet", build_door_frame_lancet),
    ("gothic_door_wall_lancet_4x4", build_door_wall_lancet_4x4),
    # 2. Voussoirs & Arches (8)
    ("gothic_voussoir_block", build_voussoir_block),
    ("gothic_keystone_pointed", build_keystone_pointed),
    ("gothic_arch_lancet_2m", build_arch_lancet_2m),
    ("gothic_arch_lancet_4m", build_arch_lancet_4m),
    ("gothic_arch_equilateral_4m", build_arch_equilateral_4m),
    ("gothic_arch_tudor_4m", build_arch_tudor_4m),
    ("gothic_arch_ogee_2m", build_arch_ogee_2m),
    ("gothic_blind_arcade_4m", build_blind_arcade_4m),
    # 3. Vaults, Ribs & Pendentives (8)
    ("gothic_rib_vault_quad_4m", build_rib_vault_quad_4m),
    ("gothic_rib_vault_sexpartite_4m", build_rib_vault_sexpartite_4m),
    ("gothic_rib_vault_fan_4m", build_rib_vault_fan_4m),
    ("gothic_barrel_vault_pointed_4m", build_barrel_vault_pointed_4m),
    ("gothic_vault_rib_diagonal_4m", build_vault_rib_diagonal_4m),
    ("gothic_vault_boss", build_vault_boss),
    ("gothic_pendentive_4m", build_pendentive_4m),
    ("gothic_squinch_corner_4m", build_squinch_corner_4m),
    # 4. Tracery Windows (5)
    ("gothic_window_lancet_1x3", build_window_lancet_1x3),
    ("gothic_window_lancet_twin_2x3", build_window_lancet_twin_2x3),
    ("gothic_window_rose_3m", build_window_rose_3m),
    ("gothic_window_quatrefoil_2m", lambda: _build_foil_window(4)),
    ("gothic_window_trefoil_2m", lambda: _build_foil_window(3)),
    # 5. Piers & Buttresses (5)
    ("gothic_clustered_pier_4m", build_clustered_pier_4m),
    ("gothic_pier_base_plinth", build_pier_base_plinth),
    ("gothic_pier_capital", build_pier_capital),
    ("gothic_buttress_wall_4m", build_buttress_wall_4m),
    ("gothic_flying_buttress_4m", build_flying_buttress_4m),
    # 6. Upper Trim & Balustrades (5)
    ("gothic_pinnacle_spire", build_pinnacle_spire),
    ("gothic_corbel_bracket", build_corbel_bracket),
    ("gothic_battlement_4m", build_battlement_4m),
    ("gothic_balustrade_quatrefoil_2m", build_balustrade_quatrefoil_2m),
    ("gothic_cornice_molding_4m", build_cornice_molding_4m),
]


def main() -> None:
    GLB_DIR.mkdir(parents=True, exist_ok=True)
    results: list[tuple[str, int, int]] = []

    for slug, builder in PIECES:
        clean_scene()
        bm, smooth_deg, mat_key, colliders = builder()
        obj = create_mesh_object(bm, name="Mesh", smooth_angle_deg=smooth_deg, center_xy=True)
        glb_path, tris = export_prefab_glb(obj, GLB_DIR / f"{slug}.glb", center_xy=True)
        tscn_path = write_prefab_tscn(
            PrefabTscnSpec(
                slug=slug,
                category="gothic",
                material=mat_key,
                colliders=colliders,
                mesh_name="Mesh",
            )
        )
        size_bytes = glb_path.stat().st_size
        results.append((slug, tris, size_bytes))
        print(f"[GOTHIC] {slug:34s} tris={tris:4d} glb={size_bytes:5d}B -> {tscn_path.name}")

    total_bytes = sum(b for _, _, b in results)
    max_tris = max(t for _, t, _ in results)
    print(f"\n[SUMMARY] Built {len(results)} gothic prefabs | max_tris={max_tris} | total_glb={total_bytes}B")


if __name__ == "__main__":
    main()
