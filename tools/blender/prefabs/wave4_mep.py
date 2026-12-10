"""Wave 4A procedural Blender generator for HL2-style MEP pipes and crawlable vents.

Run headless via:
    python3 tools/blender/run.py tools/blender/prefabs/wave4_mep.py

Outputs:
- assets/models/prefabs/mep/<slug>.glb (22 pieces: 10 pipes + 12 crawlable vents)
- prefabs/mep/<slug>.tscn (22 StaticBody3D wrappers)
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

GLB_DIR: Path = REPO_ROOT / "assets" / "models" / "prefabs" / "mep"

# Vent dimensions: 1.20m x 1.20m interior, 0.08m wall thickness -> 1.36m outer.
VENT_HALF_IN: float = 0.60
VENT_T: float = 0.08
VENT_HALF_OUT: float = VENT_HALF_IN + VENT_T  # 0.68
VENT_Z_FLOOR: float = VENT_T  # 0.08
VENT_Z_CEIL_IN: float = VENT_T + 1.20  # 1.28
VENT_Z_TOP: float = VENT_Z_CEIL_IN + VENT_T  # 1.36


def _add_rect_box(
    bm: bmesh.types.BMesh,
    x0: float,
    x1: float,
    y0: float,
    y1: float,
    z0: float,
    z1: float,
) -> None:
    """Add an axis-aligned box spanning [x0, x1] x [y0, y1] x [z0, z1] in Blender space."""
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
    """Create a Godot-space BoxCollider matching Blender bounds [x0, x1] x [y0, y1] x [z0, z1]."""
    sx, sy, sz = x1 - x0, y1 - y0, z1 - z0
    cx, cy, cz = 0.5 * (x0 + x1), 0.5 * (y0 + y1), 0.5 * (z0 + z1)
    return BoxCollider(name=name, size=(sx, sz, sy), pos=(cx, cz, -cy))


def _add_slab(
    bm: bmesh.types.BMesh,
    colliders: list[ColliderSpec],
    name: str,
    x0: float,
    x1: float,
    y0: float,
    y1: float,
    z0: float,
    z1: float,
) -> None:
    """Add an axis-aligned slab to both bmesh and colliders."""
    _add_rect_box(bm, x0, x1, y0, y1, z0, z1)
    colliders.append(_box_col(name, x0, x1, y0, y1, z0, z1))


def _add_sheared_slab(
    bm: bmesh.types.BMesh,
    colliders: list[ColliderSpec],
    name: str,
    x0: float,
    x1: float,
    y0: float,
    y1: float,
    z0_a: float,
    z1_a: float,
    z0_b: float,
    z1_b: float,
) -> None:
    """Add a sloped 8-vertex hexahedron from x0 (z0_a..z1_a) to x1 (z0_b..z1_b) + ConvexCollider."""
    pts = [
        (x0, y0, z0_a),  # 0
        (x1, y0, z0_b),  # 1
        (x1, y1, z0_b),  # 2
        (x0, y1, z0_a),  # 3
        (x0, y0, z1_a),  # 4
        (x1, y0, z1_b),  # 5
        (x1, y1, z1_b),  # 6
        (x0, y1, z1_a),  # 7
    ]
    v = [bm.verts.new(p) for p in pts]
    bm.faces.new((v[0], v[3], v[2], v[1]))  # bottom
    bm.faces.new((v[4], v[5], v[6], v[7]))  # top
    bm.faces.new((v[0], v[1], v[5], v[4]))  # -Y
    bm.faces.new((v[2], v[3], v[7], v[6]))  # +Y
    bm.faces.new((v[0], v[4], v[7], v[3]))  # -X
    bm.faces.new((v[1], v[2], v[6], v[5]))  # +X
    colliders.append(ConvexCollider(name=name, points=tuple(blender_to_godot(*p) for p in pts)))


def _add_cylinder_along_axis(
    bm: bmesh.types.BMesh,
    radius: float,
    length: float,
    center: tuple[float, float, float],
    axis: str = "X",
    segments: int = 12,
    cap: bool = True,
) -> None:
    """Add a 12-gon cylinder aligned along X, Y, or Z centered at `center`."""
    if axis == "X":
        rot = Matrix.Rotation(0.5 * math.pi, 4, "Y")
    elif axis == "Y":
        rot = Matrix.Rotation(0.5 * math.pi, 4, "X")
    elif axis == "Z":
        rot = Matrix.Identity(4)
    else:
        raise ValueError(f"Unsupported axis: {axis}")
    mat = Matrix.Translation(center) @ rot
    bmesh.ops.create_cone(
        bm,
        cap_ends=cap,
        cap_tris=False,
        segments=segments,
        radius1=radius,
        radius2=radius,
        depth=length,
        matrix=mat,
    )


def _triangulate_ngons(bm: bmesh.types.BMesh) -> None:
    ngons = [f for f in bm.faces if len(f.verts) > 4]
    if ngons:
        bmesh.ops.triangulate(bm, faces=ngons)


# ---------------------------------------------------------------------------
# Group 1: Pipes (10 pieces)
# ---------------------------------------------------------------------------


def build_pipe_i_2m(od: float) -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Straight 2.0m horizontal pipe along X, floor-grounded (min_z=0)."""
    bm = bmesh.new()
    r = 0.5 * od
    _add_cylinder_along_axis(bm, r, 2.0, (0.0, 0.0, r), axis="X", segments=12, cap=True)
    _triangulate_ngons(bm)
    return bm, 40.0, "mep_dark", [_box_col("Pipe", -1.0, 1.0, -r, r, 0.0, od)]


def build_pipe_l(od: float) -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """90-degree horizontal pipe elbow from (-1, 0) along +X to (0, 1) along +Y."""
    bm = bmesh.new()
    r = 0.5 * od
    bend_r = 1.0
    arc_segs = 6
    ring_segs = 12

    # Arc center at (-1.0, 1.0, r); theta from -pi/2 (at -1, 0) to 0 (at 0, 1)
    rings: list[list[bmesh.types.BMVert]] = []
    for i in range(arc_segs + 1):
        theta = -0.5 * math.pi + (0.5 * math.pi) * (i / arc_segs)
        ct, st = math.cos(theta), math.sin(theta)
        cx = -1.0 + bend_r * ct
        cy = 1.0 + bend_r * st
        # Radial outward vector in XY is (ct, st, 0); vertical vector is (0, 0, 1)
        ring: list[bmesh.types.BMVert] = []
        for s in range(ring_segs):
            phi = 2.0 * math.pi * (s / ring_segs)
            cp, sp = math.cos(phi), math.sin(phi)
            vx = cx + (r * cp) * ct
            vy = cy + (r * cp) * st
            vz = r + r * sp
            ring.append(bm.verts.new((vx, vy, vz)))
        rings.append(ring)

    for i in range(arc_segs):
        r0, r1 = rings[i], rings[i + 1]
        for s in range(ring_segs):
            sn = (s + 1) % ring_segs
            bm.faces.new((r0[s], r1[s], r1[sn], r0[sn]))

    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])
    _triangulate_ngons(bm)

    # 3 rotated BoxColliders hugging the 90-deg sweep
    colliders: list[ColliderSpec] = []
    chord = 2.0 * bend_r * math.sin(math.pi / (2.0 * 3.0)) + 0.08
    for idx in range(3):
        mid_theta = -0.5 * math.pi + (0.5 * math.pi) * ((idx + 0.5) / 3.0)
        bx = -1.0 + bend_r * math.cos(mid_theta)
        by = 1.0 + bend_r * math.sin(mid_theta)
        # Tangent in Blender XY is (-sin(theta), cos(theta)); in Godot XZ is (-sin, -cos)
        rot_y_deg = math.degrees(mid_theta) + 90.0
        gx, gy, gz = blender_to_godot(bx, by, r)
        colliders.append(
            BoxCollider(
                name=f"Bend{idx}",
                size=(chord, od, od),
                pos=(gx, gy, gz),
                rot_y_deg=rot_y_deg,
            )
        )
    return bm, 40.0, "mep_dark", colliders


def build_pipe_t(od: float) -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """T-junction pipe: 2m run along X + 1m branch along +Y + central hub collar."""
    bm = bmesh.new()
    r = 0.5 * od
    _add_cylinder_along_axis(bm, r, 2.0, (0.0, 0.0, r), axis="X", segments=12, cap=True)
    _add_cylinder_along_axis(bm, r, 1.0, (0.0, 0.5, r), axis="Y", segments=12, cap=True)
    _add_cylinder_along_axis(bm, r * 1.08, od * 1.15, (0.0, 0.0, r), axis="X", segments=12, cap=True)
    _triangulate_ngons(bm)
    colliders: list[ColliderSpec] = [
        _box_col("RunX", -1.0, 1.0, -r, r, 0.0, od),
        _box_col("BranchY", -r, r, 0.0, 1.0, 0.0, od),
    ]
    return bm, 40.0, "mep_dark", colliders


def build_pipe_x(od: float) -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4-way cross pipe: 2m run along X + 2m run along Y + central hub collar."""
    bm = bmesh.new()
    r = 0.5 * od
    _add_cylinder_along_axis(bm, r, 2.0, (0.0, 0.0, r), axis="X", segments=12, cap=True)
    _add_cylinder_along_axis(bm, r, 2.0, (0.0, 0.0, r), axis="Y", segments=12, cap=True)
    _add_cylinder_along_axis(bm, r * 1.08, od * 1.15, (0.0, 0.0, r), axis="X", segments=12, cap=True)
    _triangulate_ngons(bm)
    colliders: list[ColliderSpec] = [
        _box_col("RunX", -1.0, 1.0, -r, r, 0.0, od),
        _box_col("RunY", -r, r, -1.0, 1.0, 0.0, od),
    ]
    return bm, 40.0, "mep_dark", colliders


def build_pipe_connector(od: float) -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Industrial double-flange pipe connector collar, floor-grounded."""
    bm = bmesh.new()
    r = 0.5 * od
    r_sleeve = r + 0.03
    r_flange = r + 0.07
    cz = r_flange

    _add_cylinder_along_axis(bm, r_sleeve, 0.36, (0.0, 0.0, cz), axis="X", segments=12, cap=True)
    _add_cylinder_along_axis(bm, r_flange, 0.06, (-0.08, 0.0, cz), axis="X", segments=12, cap=True)
    _add_cylinder_along_axis(bm, r_flange, 0.06, (0.08, 0.0, cz), axis="X", segments=12, cap=True)
    _triangulate_ngons(bm)
    return bm, 40.0, "mep_dark", [_box_col("Flange", -0.18, 0.18, -r_flange, r_flange, 0.0, 2.0 * r_flange)]


# ---------------------------------------------------------------------------
# Group 2: Crawlable Vents (12 pieces, 1.20m x 1.20m clear interior)
# ---------------------------------------------------------------------------


def build_vent_i_2m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Open straight 2.0m crawlable duct along X."""
    bm = bmesh.new()
    cols: list[ColliderSpec] = []
    ho, hi = VENT_HALF_OUT, VENT_HALF_IN
    _add_slab(bm, cols, "Floor", -1.0, 1.0, -ho, ho, 0.0, VENT_Z_FLOOR)
    _add_slab(bm, cols, "Ceiling", -1.0, 1.0, -ho, ho, VENT_Z_CEIL_IN, VENT_Z_TOP)
    _add_slab(bm, cols, "WallNegY", -1.0, 1.0, -ho, -hi, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    _add_slab(bm, cols, "WallPosY", -1.0, 1.0, hi, ho, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    return bm, 0.0, "mep_dark", cols


def build_vent_i_closed() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Straight 2.0m duct capped at +X end."""
    bm, smooth, mat, cols = build_vent_i_2m()
    hi = VENT_HALF_IN
    _add_slab(bm, cols, "EndCap", 1.0 - VENT_T, 1.0, -hi, hi, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    return bm, smooth, mat, cols


def build_vent_i_connectors() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Straight 2.0m duct with exterior flange ribs at ends and midpoint."""
    bm, smooth, mat, cols = build_vent_i_2m()
    ho = VENT_HALF_OUT
    rib_ext = 0.04
    for cx in (-0.97, 0.0, 0.97):
        x0, x1 = cx - 0.03, cx + 0.03
        # Top rib + left/right side ribs (keep bottom at z=0 for flush grounding)
        _add_rect_box(bm, x0, x1, -ho - rib_ext, ho + rib_ext, VENT_Z_TOP, VENT_Z_TOP + rib_ext)
        _add_rect_box(bm, x0, x1, -ho - rib_ext, -ho, 0.0, VENT_Z_TOP)
        _add_rect_box(bm, x0, x1, ho, ho + rib_ext, 0.0, VENT_Z_TOP)
    return bm, smooth, mat, cols


def build_vent_cube() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """2x2x2m hollow junction box open on all 4 horizontal sides (1.20m x 1.20m ports)."""
    bm = bmesh.new()
    cols: list[ColliderSpec] = []
    hi = VENT_HALF_IN  # 0.60
    t = VENT_T  # 0.08
    z_top = 2.00
    z_ceil = z_top - t  # 1.92

    _add_slab(bm, cols, "Floor", -1.0, 1.0, -1.0, 1.0, 0.0, VENT_Z_FLOOR)
    _add_slab(bm, cols, "Ceiling", -1.0, 1.0, -1.0, 1.0, z_ceil, z_top)

    # 4 corner columns (0.40m x 0.40m)
    _add_slab(bm, cols, "CornerNW", -1.0, -hi, hi, 1.0, VENT_Z_FLOOR, z_ceil)
    _add_slab(bm, cols, "CornerNE", hi, 1.0, hi, 1.0, VENT_Z_FLOOR, z_ceil)
    _add_slab(bm, cols, "CornerSW", -1.0, -hi, -1.0, -hi, VENT_Z_FLOOR, z_ceil)
    _add_slab(bm, cols, "CornerSE", hi, 1.0, -1.0, -hi, VENT_Z_FLOOR, z_ceil)

    # 4 upper port headers above 1.20m duct clearance
    _add_slab(bm, cols, "HeaderNegX", -1.0, -1.0 + t, -hi, hi, VENT_Z_CEIL_IN, z_ceil)
    _add_slab(bm, cols, "HeaderPosX", 1.0 - t, 1.0, -hi, hi, VENT_Z_CEIL_IN, z_ceil)
    _add_slab(bm, cols, "HeaderNegY", -hi, hi, -1.0, -1.0 + t, VENT_Z_CEIL_IN, z_ceil)
    _add_slab(bm, cols, "HeaderPosY", -hi, hi, 1.0 - t, 1.0, VENT_Z_CEIL_IN, z_ceil)
    return bm, 0.0, "mep_dark", cols


def _build_vent_elbow(arm: float) -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """90-degree crawlable elbow: -X port at x=-arm, +Y port at y=+arm."""
    bm = bmesh.new()
    cols: list[ColliderSpec] = []
    ho, hi = VENT_HALF_OUT, VENT_HALF_IN

    # Floor & Ceiling (L-shaped from 2 non-overlapping slabs)
    _add_slab(bm, cols, "FloorX", -arm, ho, -ho, ho, 0.0, VENT_Z_FLOOR)
    _add_slab(bm, cols, "FloorY", -ho, ho, ho, arm, 0.0, VENT_Z_FLOOR)
    _add_slab(bm, cols, "CeilX", -arm, ho, -ho, ho, VENT_Z_CEIL_IN, VENT_Z_TOP)
    _add_slab(bm, cols, "CeilY", -ho, ho, ho, arm, VENT_Z_CEIL_IN, VENT_Z_TOP)

    # Outer walls (-Y and +X)
    _add_slab(bm, cols, "WallOuterY", -arm, ho, -ho, -hi, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    _add_slab(bm, cols, "WallOuterX", hi, ho, -hi, arm, VENT_Z_FLOOR, VENT_Z_CEIL_IN)

    # Inner corner walls
    _add_slab(bm, cols, "WallInnerX", -arm, -hi, hi, ho, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    _add_slab(bm, cols, "WallInnerY", -ho, -hi, ho, arm, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    return bm, 0.0, "mep_dark", cols


def build_vent_t() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """T-junction crawlable duct: open on -X, +X, and +Y."""
    bm = bmesh.new()
    cols: list[ColliderSpec] = []
    ho, hi = VENT_HALF_OUT, VENT_HALF_IN

    # Floor & Ceiling
    _add_slab(bm, cols, "FloorMain", -1.0, 1.0, -ho, ho, 0.0, VENT_Z_FLOOR)
    _add_slab(bm, cols, "FloorBranch", -ho, ho, ho, 1.0, 0.0, VENT_Z_FLOOR)
    _add_slab(bm, cols, "CeilMain", -1.0, 1.0, -ho, ho, VENT_Z_CEIL_IN, VENT_Z_TOP)
    _add_slab(bm, cols, "CeilBranch", -ho, ho, ho, 1.0, VENT_Z_CEIL_IN, VENT_Z_TOP)

    # Walls
    _add_slab(bm, cols, "WallBack", -1.0, 1.0, -ho, -hi, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    _add_slab(bm, cols, "WallFrontL", -1.0, -hi, hi, ho, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    _add_slab(bm, cols, "WallFrontR", hi, 1.0, hi, ho, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    _add_slab(bm, cols, "WallBranchL", -ho, -hi, ho, 1.0, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    _add_slab(bm, cols, "WallBranchR", hi, ho, ho, 1.0, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    return bm, 0.0, "mep_dark", cols


def build_vent_x() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4-way cross crawlable duct: open on -X, +X, -Y, +Y."""
    bm = bmesh.new()
    cols: list[ColliderSpec] = []
    ho, hi = VENT_HALF_OUT, VENT_HALF_IN

    # Floor & Ceiling (3 slabs each)
    _add_slab(bm, cols, "FloorX", -1.0, 1.0, -ho, ho, 0.0, VENT_Z_FLOOR)
    _add_slab(bm, cols, "FloorPosY", -ho, ho, ho, 1.0, 0.0, VENT_Z_FLOOR)
    _add_slab(bm, cols, "FloorNegY", -ho, ho, -1.0, -ho, 0.0, VENT_Z_FLOOR)
    _add_slab(bm, cols, "CeilX", -1.0, 1.0, -ho, ho, VENT_Z_CEIL_IN, VENT_Z_TOP)
    _add_slab(bm, cols, "CeilPosY", -ho, ho, ho, 1.0, VENT_Z_CEIL_IN, VENT_Z_TOP)
    _add_slab(bm, cols, "CeilNegY", -ho, ho, -1.0, -ho, VENT_Z_CEIL_IN, VENT_Z_TOP)

    # 8 short corner walls
    _add_slab(bm, cols, "WallNW_X", -1.0, -hi, hi, ho, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    _add_slab(bm, cols, "WallNW_Y", -ho, -hi, ho, 1.0, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    _add_slab(bm, cols, "WallNE_X", hi, 1.0, hi, ho, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    _add_slab(bm, cols, "WallNE_Y", hi, ho, ho, 1.0, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    _add_slab(bm, cols, "WallSW_X", -1.0, -hi, -ho, -hi, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    _add_slab(bm, cols, "WallSW_Y", -ho, -hi, -1.0, -ho, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    _add_slab(bm, cols, "WallSE_X", hi, 1.0, -ho, -hi, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    _add_slab(bm, cols, "WallSE_Y", hi, ho, -1.0, -ho, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    return bm, 0.0, "mep_dark", cols


def build_vent_bend() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Vertical S-offset crawlable bend along X: rises 0.80m over 2.0m length."""
    bm = bmesh.new()
    cols: list[ColliderSpec] = []
    ho, hi = VENT_HALF_OUT, VENT_HALF_IN
    dz = 0.80

    # Low entry collar [-1.0, -0.6] at z=0
    _add_slab(bm, cols, "LowFloor", -1.0, -0.6, -ho, ho, 0.0, VENT_Z_FLOOR)
    _add_slab(bm, cols, "LowCeil", -1.0, -0.6, -ho, ho, VENT_Z_CEIL_IN, VENT_Z_TOP)
    _add_slab(bm, cols, "LowWallL", -1.0, -0.6, -ho, -hi, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    _add_slab(bm, cols, "LowWallR", -1.0, -0.6, hi, ho, VENT_Z_FLOOR, VENT_Z_CEIL_IN)

    # Sloped middle section [-0.6, 0.6] rising 0.80m (33.7 deg, >=1.0m perpendicular clearance)
    _add_sheared_slab(bm, cols, "RampFloor", -0.6, 0.6, -ho, ho, 0.0, VENT_Z_FLOOR, dz, dz + VENT_Z_FLOOR)
    _add_sheared_slab(
        bm, cols, "RampCeil", -0.6, 0.6, -ho, ho, VENT_Z_CEIL_IN, VENT_Z_TOP, dz + VENT_Z_CEIL_IN, dz + VENT_Z_TOP
    )
    _add_sheared_slab(
        bm, cols, "RampWallL", -0.6, 0.6, -ho, -hi, VENT_Z_FLOOR, VENT_Z_CEIL_IN, dz + VENT_Z_FLOOR, dz + VENT_Z_CEIL_IN
    )
    _add_sheared_slab(
        bm, cols, "RampWallR", -0.6, 0.6, hi, ho, VENT_Z_FLOOR, VENT_Z_CEIL_IN, dz + VENT_Z_FLOOR, dz + VENT_Z_CEIL_IN
    )

    # High exit collar [0.6, 1.0] at z=dz
    _add_slab(bm, cols, "HighFloor", 0.6, 1.0, -ho, ho, dz, dz + VENT_Z_FLOOR)
    _add_slab(bm, cols, "HighCeil", 0.6, 1.0, -ho, ho, dz + VENT_Z_CEIL_IN, dz + VENT_Z_TOP)
    _add_slab(bm, cols, "HighWallL", 0.6, 1.0, -ho, -hi, dz + VENT_Z_FLOOR, dz + VENT_Z_CEIL_IN)
    _add_slab(bm, cols, "HighWallR", 0.6, 1.0, hi, ho, dz + VENT_Z_FLOOR, dz + VENT_Z_CEIL_IN)
    return bm, 0.0, "mep_dark", cols


def build_vent_open_1() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Straight 2.0m duct with 1 centered 1.20m x 1.20m side cutout on +Y."""
    bm = bmesh.new()
    cols: list[ColliderSpec] = []
    ho, hi = VENT_HALF_OUT, VENT_HALF_IN

    _add_slab(bm, cols, "Floor", -1.0, 1.0, -ho, ho, 0.0, VENT_Z_FLOOR)
    _add_slab(bm, cols, "Ceiling", -1.0, 1.0, -ho, ho, VENT_Z_CEIL_IN, VENT_Z_TOP)
    _add_slab(bm, cols, "WallBack", -1.0, 1.0, -ho, -hi, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    _add_slab(bm, cols, "WallFrontL", -1.0, -hi, hi, ho, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    _add_slab(bm, cols, "WallFrontR", hi, 1.0, hi, ho, VENT_Z_FLOOR, VENT_Z_CEIL_IN)

    # Subtle exterior grille trim frame around the +Y cutout
    trim = 0.03
    _add_rect_box(bm, -hi - 0.04, hi + 0.04, ho, ho + trim, VENT_Z_TOP - 0.04, VENT_Z_TOP)
    _add_rect_box(bm, -hi - 0.04, hi + 0.04, ho, ho + trim, 0.0, 0.04)
    _add_rect_box(bm, -hi - 0.04, -hi, ho, ho + trim, 0.04, VENT_Z_TOP - 0.04)
    _add_rect_box(bm, hi, hi + 0.04, ho, ho + trim, 0.04, VENT_Z_TOP - 0.04)
    return bm, 0.0, "mep_dark", cols


def build_vent_open_2() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Straight 2.0m duct with 2 opposite 1.20m x 1.20m side cutouts on -Y and +Y."""
    bm = bmesh.new()
    cols: list[ColliderSpec] = []
    ho, hi = VENT_HALF_OUT, VENT_HALF_IN

    _add_slab(bm, cols, "Floor", -1.0, 1.0, -ho, ho, 0.0, VENT_Z_FLOOR)
    _add_slab(bm, cols, "Ceiling", -1.0, 1.0, -ho, ho, VENT_Z_CEIL_IN, VENT_Z_TOP)
    _add_slab(bm, cols, "WallPosYL", -1.0, -hi, hi, ho, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    _add_slab(bm, cols, "WallPosYR", hi, 1.0, hi, ho, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    _add_slab(bm, cols, "WallNegYL", -1.0, -hi, -ho, -hi, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    _add_slab(bm, cols, "WallNegYR", hi, 1.0, -ho, -hi, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    return bm, 0.0, "mep_dark", cols


def build_vent_open_end() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Capped end duct with a 1.20m x 1.20m bottom drop opening."""
    bm = bmesh.new()
    cols: list[ColliderSpec] = []
    ho, hi = VENT_HALF_OUT, VENT_HALF_IN
    drop_x0 = 1.0 - VENT_T - 1.20  # -0.28
    cap_x0 = 1.0 - VENT_T  # 0.92

    # Partial floor leaving [-0.28, 0.92] x [-0.60, 0.60] open for vertical drop
    _add_slab(bm, cols, "FloorEntry", -1.0, drop_x0, -ho, ho, 0.0, VENT_Z_FLOOR)
    _add_slab(bm, cols, "FloorRimNegY", drop_x0, 1.0, -ho, -hi, 0.0, VENT_Z_FLOOR)
    _add_slab(bm, cols, "FloorRimPosY", drop_x0, 1.0, hi, ho, 0.0, VENT_Z_FLOOR)
    _add_slab(bm, cols, "FloorEndLip", cap_x0, 1.0, -hi, hi, 0.0, VENT_Z_FLOOR)

    # Full ceiling, side walls, and +X end cap
    _add_slab(bm, cols, "Ceiling", -1.0, 1.0, -ho, ho, VENT_Z_CEIL_IN, VENT_Z_TOP)
    _add_slab(bm, cols, "WallNegY", -1.0, 1.0, -ho, -hi, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    _add_slab(bm, cols, "WallPosY", -1.0, 1.0, hi, ho, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    _add_slab(bm, cols, "EndCap", cap_x0, 1.0, -hi, hi, VENT_Z_FLOOR, VENT_Z_CEIL_IN)
    return bm, 0.0, "mep_dark", cols


PIECES = [
    # 1. Pipes (10 pieces)
    ("pipe_s_i_2m", lambda: build_pipe_i_2m(0.40)),
    ("pipe_s_l", lambda: build_pipe_l(0.40)),
    ("pipe_s_t", lambda: build_pipe_t(0.40)),
    ("pipe_s_x", lambda: build_pipe_x(0.40)),
    ("pipe_s_connector", lambda: build_pipe_connector(0.40)),
    ("pipe_l_i_2m", lambda: build_pipe_i_2m(0.60)),
    ("pipe_l_l", lambda: build_pipe_l(0.60)),
    ("pipe_l_t", lambda: build_pipe_t(0.60)),
    ("pipe_l_x", lambda: build_pipe_x(0.60)),
    ("pipe_l_connector", lambda: build_pipe_connector(0.60)),
    # 2. Crawlable Vents (12 pieces)
    ("vent_i_2m", build_vent_i_2m),
    ("vent_i_closed", build_vent_i_closed),
    ("vent_i_connectors", build_vent_i_connectors),
    ("vent_cube", build_vent_cube),
    ("vent_l", lambda: _build_vent_elbow(1.00)),
    ("vent_l_small", lambda: _build_vent_elbow(0.75)),
    ("vent_t", build_vent_t),
    ("vent_x", build_vent_x),
    ("vent_bend", build_vent_bend),
    ("vent_open_1", build_vent_open_1),
    ("vent_open_2", build_vent_open_2),
    ("vent_open_end", build_vent_open_end),
]


def main() -> None:
    GLB_DIR.mkdir(parents=True, exist_ok=True)
    results: list[tuple[str, int, int]] = []

    for slug, builder in PIECES:
        clean_scene()
        bm, smooth_deg, mat_key, colliders = builder()
        # Keep center_xy=False so asymmetric L/T junctions stay aligned to the 2m grid and colliders.
        obj = create_mesh_object(bm, name="Mesh", smooth_angle_deg=smooth_deg, center_xy=False)
        glb_path, tris = export_prefab_glb(obj, GLB_DIR / f"{slug}.glb", center_xy=False)
        tscn_path = write_prefab_tscn(
            PrefabTscnSpec(
                slug=slug,
                category="mep",
                material=mat_key,
                colliders=colliders,
                mesh_name="Mesh",
            )
        )
        size_bytes = glb_path.stat().st_size
        results.append((slug, tris, size_bytes))
        print(f"[PREFAB] {slug:24s} tris={tris:4d} glb={size_bytes:5d}B -> {tscn_path.name}")

    total_bytes = sum(b for _, _, b in results)
    max_tris = max(t for _, t, _ in results)
    print(f"\n[SUMMARY] Built {len(results)} prefabs | max_tris={max_tris} | total_glb={total_bytes}B")


if __name__ == "__main__":
    main()
