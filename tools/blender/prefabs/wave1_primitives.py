"""Wave 1 procedural Blender generator for modular level primitive prefabs.

Run headless via:
    python3 tools/blender/run.py tools/blender/prefabs/wave1_primitives.py

Outputs:
- assets/models/prefabs/primitives/<slug>.glb (22 pieces)
- prefabs/primitives/<slug>.tscn (22 StaticBody3D wrappers)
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
    PrefabTscnSpec,
    REPO_ROOT,
    blender_to_godot,
    write_prefab_tscn,
)

GLB_DIR: Path = REPO_ROOT / "assets" / "models" / "prefabs" / "primitives"


def _convex_from_blender(name: str, pts_blender: list[tuple[float, float, float]]) -> ConvexCollider:
    return ConvexCollider(name=name, points=tuple(blender_to_godot(*p) for p in pts_blender))


def _triangulate_ngons(bm: bmesh.types.BMesh) -> None:
    """Triangulate faces with > 4 vertices to avoid concave n-gon shading artifacts."""
    ngons = [f for f in bm.faces if len(f.verts) > 4]
    if ngons:
        bmesh.ops.triangulate(bm, faces=ngons)


# ---------------------------------------------------------------------------
# Builders: each returns (bmesh, smooth_angle_deg, material_key, colliders)
# ---------------------------------------------------------------------------


def build_wedge(width: float, length: float, height: float) -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    bm = bmesh.new()
    hl = 0.5 * length
    hw = 0.5 * width
    profile = [(-hl, 0.0), (hl, 0.0), (hl, height)]
    extrude_profile(bm, profile, depth=width, axis="X", center_axis=True, cap=True)
    pts = [
        (-hw, -hl, 0.0),
        (hw, -hl, 0.0),
        (-hw, hl, 0.0),
        (hw, hl, 0.0),
        (-hw, hl, height),
        (hw, hl, height),
    ]
    return bm, 0.0, "accent_orange", [_convex_from_blender("Wedge", pts)]


def build_wedge_corner_out_2m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    bm = bmesh.new()
    pts = [
        (-1.0, -1.0, 0.0),
        (1.0, -1.0, 0.0),
        (1.0, 1.0, 0.0),
        (-1.0, 1.0, 0.0),
        (-1.0, 1.0, 1.0),
    ]
    v = [bm.verts.new(p) for p in pts]
    bm.faces.new((v[0], v[3], v[2], v[1]))  # bottom
    bm.faces.new((v[0], v[1], v[4]))  # front slope
    bm.faces.new((v[1], v[2], v[4]))  # right slope
    bm.faces.new((v[2], v[3], v[4]))  # back vertical
    bm.faces.new((v[3], v[0], v[4]))  # left vertical
    return bm, 0.0, "accent_orange", [_convex_from_blender("CornerOut", pts)]


def build_wedge_corner_in_2m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    bm = bmesh.new()
    pts = [
        (-1.0, -1.0, 0.0),  # 0
        (1.0, -1.0, 0.0),   # 1 (low inner corner)
        (1.0, 1.0, 0.0),    # 2
        (-1.0, 1.0, 0.0),   # 3
        (-1.0, -1.0, 1.0),  # 4
        (-1.0, 1.0, 1.0),   # 5
        (1.0, 1.0, 1.0),    # 6
    ]
    v = [bm.verts.new(p) for p in pts]
    bm.faces.new((v[0], v[3], v[2], v[1]))  # bottom
    bm.faces.new((v[3], v[2], v[6], v[5]))  # back +Y
    bm.faces.new((v[0], v[3], v[5], v[4]))  # left -X
    bm.faces.new((v[4], v[5], v[6]))        # top flat triangle
    bm.faces.new((v[1], v[6], v[4]))        # inner sloped face
    bm.faces.new((v[1], v[2], v[6]))        # right +X
    bm.faces.new((v[0], v[1], v[4]))        # front -Y
    return bm, 0.0, "accent_orange", [_convex_from_blender("CornerIn", pts)]


def _concave_ramp_colliders(
    arc_yz: list[tuple[float, float]],
    half_width: float,
    slices: int = 4,
) -> list[ColliderSpec]:
    """Decompose a concave YZ ramp profile into `slices` convex prism colliders."""
    n = len(arc_yz) - 1
    colliders: list[ColliderSpec] = []
    for s in range(slices):
        i0 = (s * n) // slices
        i1 = ((s + 1) * n) // slices
        y0, z0 = arc_yz[i0]
        y1, z1 = arc_yz[i1]
        pts = [
            (-half_width, y0, 0.0),
            (half_width, y0, 0.0),
            (-half_width, y1, 0.0),
            (half_width, y1, 0.0),
            (-half_width, y1, z1),
            (half_width, y1, z1),
        ]
        if z0 > 1e-4:
            pts.extend([(-half_width, y0, z0), (half_width, y0, z0)])
        colliders.append(_convex_from_blender(f"Slice{s}", pts))
    return colliders


def build_ramp_curved_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m long x 2m high x 2m wide concave circular ramp (R=5m, tangent to floor)."""
    bm = bmesh.new()
    end_ang = math.atan2(2.0 - 5.0, 2.0 - (-2.0))
    arc_yz = sample_arc(-2.0, 5.0, 5.0, -0.5 * math.pi, end_ang, segments=10)
    profile = list(arc_yz) + [(2.0, 0.0)]
    extrude_profile(bm, profile, depth=2.0, axis="X", center_axis=True, cap=True)
    _triangulate_ngons(bm)
    return bm, 40.0, "accent_orange", _concave_ramp_colliders(arc_yz, half_width=1.0, slices=4)


def build_quarter_pipe_2m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """2m wide x 2m long x 2m high skate-style concave quarter-pipe (R=2m)."""
    bm = bmesh.new()
    arc_yz = sample_arc(-1.0, 2.0, 2.0, -0.5 * math.pi, 0.0, segments=12)
    profile = list(arc_yz) + [(1.0, 0.0)]
    extrude_profile(bm, profile, depth=2.0, axis="X", center_axis=True, cap=True)
    _triangulate_ngons(bm)
    return bm, 40.0, "accent_orange", _concave_ramp_colliders(arc_yz, half_width=1.0, slices=4)


def build_pyramid_2m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    bm = bmesh.new()
    pts = [
        (-1.0, -1.0, 0.0),
        (1.0, -1.0, 0.0),
        (1.0, 1.0, 0.0),
        (-1.0, 1.0, 0.0),
        (0.0, 0.0, 2.0),
    ]
    v = [bm.verts.new(p) for p in pts]
    bm.faces.new((v[0], v[3], v[2], v[1]))
    for i in range(4):
        bm.faces.new((v[i], v[(i + 1) % 4], v[4]))
    return bm, 0.0, "grid_grey", [_convex_from_blender("Pyramid", pts)]


def build_frustum_2m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    bm = bmesh.new()
    pts = [
        (-1.0, -1.0, 0.0),
        (1.0, -1.0, 0.0),
        (1.0, 1.0, 0.0),
        (-1.0, 1.0, 0.0),
        (-0.5, -0.5, 2.0),
        (0.5, -0.5, 2.0),
        (0.5, 0.5, 2.0),
        (-0.5, 0.5, 2.0),
    ]
    v = [bm.verts.new(p) for p in pts]
    bm.faces.new((v[0], v[3], v[2], v[1]))
    bm.faces.new((v[4], v[5], v[6], v[7]))
    for i in range(4):
        j = (i + 1) % 4
        bm.faces.new((v[i], v[j], v[4 + j], v[4 + i]))
    return bm, 0.0, "grid_grey", [_convex_from_blender("Frustum", pts)]


def build_regular_prism(sides: int, diameter: float, height: float) -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    bm = bmesh.new()
    r = 0.5 * diameter
    ring = [
        (r * math.cos(2.0 * math.pi * i / sides), r * math.sin(2.0 * math.pi * i / sides))
        for i in range(sides)
    ]
    extrude_profile(bm, ring, depth=height, axis="Z", center_axis=False, cap=True)
    _triangulate_ngons(bm)
    pts = [(x, y, 0.0) for (x, y) in ring] + [(x, y, height) for (x, y) in ring]
    return bm, 0.0, "grid_grey", [_convex_from_blender("Prism", pts)]


def build_chamfer_box(
    sx: float, sy: float, sz: float, bevel_offset: float
) -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    bm = bmesh.new()
    from mathutils import Matrix

    mat = Matrix.Translation((0.0, 0.0, 0.5 * sz)) @ Matrix.Diagonal((sx, sy, sz, 1.0))
    bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
    bmesh.ops.bevel(
        bm,
        geom=list(bm.edges),
        offset=bevel_offset,
        offset_type="OFFSET",
        segments=1,
        profile=0.5,
        affect="EDGES",
        clamp_overlap=True,
    )
    return bm, 0.0, "grid_grey", [BoxCollider("Body", (sx, sz, sy), (0.0, 0.5 * sz, 0.0))]


def build_tube_hollow_2m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Hollow cylinder: OD=1.0m, ID=0.8m, H=2.0m, 16 segments; 8-box ring collider."""
    bm = bmesh.new()
    r_in, r_out, h = 0.4, 0.5, 2.0
    profile_rz = [(r_in, 0.0), (r_out, 0.0), (r_out, h), (r_in, h)]
    lathe_profile(bm, profile_rz, segments=16, closed_profile=True)

    ring_boxes = 8
    r_mid = 0.5 * (r_in + r_out)
    thickness = r_out - r_in
    chord = 2.0 * r_out * math.sin(math.pi / ring_boxes)
    colliders: list[ColliderSpec] = []
    for i in range(ring_boxes):
        ang_deg = i * (360.0 / ring_boxes)
        ang_rad = math.radians(ang_deg)
        # Box normal faces radially outward along (+X rotated by ang_deg around Y)
        px = r_mid * math.cos(ang_rad)
        pz = -r_mid * math.sin(ang_rad)
        colliders.append(
            BoxCollider(
                name=f"Wall{i}",
                size=(thickness, h, chord),
                pos=(px, 0.5 * h, pz),
                rot_y_deg=ang_deg,
            )
        )
    return bm, 40.0, "grid_grey", colliders


def build_half_cylinder_2m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Half-cylinder (D-shape): diameter 2m (R=1m), height 2m, 10 arc segments."""
    bm = bmesh.new()
    arc = sample_arc(0.0, 0.0, 1.0, 0.0, math.pi, segments=10)
    # Shift Y by -0.5 so XY bbox [-1, 1] x [-0.5, 0.5] matches bottom-center pivot.
    shifted = [(x, y - 0.5) for (x, y) in arc]
    extrude_profile(bm, shifted, depth=2.0, axis="Z", center_axis=False, cap=True)
    _triangulate_ngons(bm)
    pts = [(x, y, 0.0) for (x, y) in shifted] + [(x, y, 2.0) for (x, y) in shifted]
    return bm, 40.0, "grid_grey", [_convex_from_blender("HalfCyl", pts)]


def build_quarter_cylinder_2m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Quarter-cylinder (90 deg corner): radius 2m on 2m x 2m footprint, height 2m."""
    bm = bmesh.new()
    arc = sample_arc(-1.0, -1.0, 2.0, 0.0, 0.5 * math.pi, segments=6)
    profile = [(-1.0, -1.0)] + arc
    extrude_profile(bm, profile, depth=2.0, axis="Z", center_axis=False, cap=True)
    _triangulate_ngons(bm)
    pts = [(x, y, 0.0) for (x, y) in profile] + [(x, y, 2.0) for (x, y) in profile]
    return bm, 40.0, "grid_grey", [_convex_from_blender("QuarterCyl", pts)]


def build_dome_half_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Hemisphere dome: diameter 4m (R=2m), height 2m, 16 radial x 6 rings."""
    bm = bmesh.new()
    r = 2.0
    rings = 6
    profile_rz: list[tuple[float, float]] = [(0.0, 0.0)]
    for i in range(rings + 1):
        ang = 0.5 * math.pi * (i / rings)
        profile_rz.append((r * math.cos(ang), r * math.sin(ang)))
    lathe_profile(bm, profile_rz, segments=16, closed_profile=False)

    # Low-poly convex hull for Jolt (12 radial x 3 rings + apex = 37 pts).
    col_pts: list[tuple[float, float, float]] = [(0.0, 0.0, r)]
    for ring_idx in range(3):
        ang = 0.5 * math.pi * (ring_idx / 3.0)
        cr = r * math.cos(ang)
        cz = r * math.sin(ang)
        for s in range(12):
            th = 2.0 * math.pi * (s / 12.0)
            col_pts.append((cr * math.cos(th), cr * math.sin(th), cz))
    return bm, 45.0, "grid_grey", [_convex_from_blender("Dome", col_pts)]


def build_arch_semicircle_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m W x 3m H x 0.5m D wall with 2m-wide semicircular arch opening (apex 2.2m)."""
    bm = bmesh.new()
    jamb_h = 1.2
    arch_arc = sample_arc(0.0, jamb_h, 1.0, math.pi, 0.0, segments=12)
    profile = [(-2.0, 0.0), (-1.0, 0.0)] + arch_arc + [(1.0, 0.0), (2.0, 0.0), (2.0, 3.0), (-2.0, 3.0)]
    extrude_profile(bm, profile, depth=0.5, axis="Y", center_axis=True, cap=True)
    _triangulate_ngons(bm)
    colliders: list[ColliderSpec] = [
        BoxCollider("PierLeft", (1.0, 3.0, 0.5), (-1.5, 1.5, 0.0)),
        BoxCollider("PierRight", (1.0, 3.0, 0.5), (1.5, 1.5, 0.0)),
        BoxCollider("LintelTop", (2.0, 0.8, 0.5), (0.0, 2.6, 0.0)),
    ]
    return bm, 40.0, "grid_grey", colliders


def build_block_l_2m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    bm = bmesh.new()
    profile = [(-1.0, -1.0), (1.0, -1.0), (1.0, 0.0), (0.0, 0.0), (0.0, 1.0), (-1.0, 1.0)]
    extrude_profile(bm, profile, depth=2.0, axis="Z", center_axis=False, cap=True)
    _triangulate_ngons(bm)
    colliders: list[ColliderSpec] = [
        BoxCollider("ArmX", (2.0, 2.0, 1.0), (0.0, 1.0, 0.5)),
        BoxCollider("ArmZ", (1.0, 2.0, 1.0), (-0.5, 1.0, -0.5)),
    ]
    return bm, 0.0, "grid_grey", colliders


def build_block_t_2m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    bm = bmesh.new()
    profile = [
        (-1.0, -1.0),
        (1.0, -1.0),
        (1.0, 0.0),
        (0.5, 0.0),
        (0.5, 1.0),
        (-0.5, 1.0),
        (-0.5, 0.0),
        (-1.0, 0.0),
    ]
    extrude_profile(bm, profile, depth=2.0, axis="Z", center_axis=False, cap=True)
    _triangulate_ngons(bm)
    colliders: list[ColliderSpec] = [
        BoxCollider("Bar", (2.0, 2.0, 1.0), (0.0, 1.0, 0.5)),
        BoxCollider("Stem", (1.0, 2.0, 1.0), (0.0, 1.0, -0.5)),
    ]
    return bm, 0.0, "grid_grey", colliders


def build_block_u_2m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    bm = bmesh.new()
    profile = [
        (-1.0, -1.0),
        (1.0, -1.0),
        (1.0, 1.0),
        (0.5, 1.0),
        (0.5, -0.5),
        (-0.5, -0.5),
        (-0.5, 1.0),
        (-1.0, 1.0),
    ]
    extrude_profile(bm, profile, depth=2.0, axis="Z", center_axis=False, cap=True)
    _triangulate_ngons(bm)
    colliders: list[ColliderSpec] = [
        BoxCollider("Back", (2.0, 2.0, 0.5), (0.0, 1.0, 0.75)),
        BoxCollider("Left", (0.5, 2.0, 1.5), (-0.75, 1.0, -0.25)),
        BoxCollider("Right", (0.5, 2.0, 1.5), (0.75, 1.0, -0.25)),
    ]
    return bm, 0.0, "grid_grey", colliders


def build_block_x_2m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    bm = bmesh.new()
    profile = [
        (-0.5, -1.0),
        (0.5, -1.0),
        (0.5, -0.5),
        (1.0, -0.5),
        (1.0, 0.5),
        (0.5, 0.5),
        (0.5, 1.0),
        (-0.5, 1.0),
        (-0.5, 0.5),
        (-1.0, 0.5),
        (-1.0, -0.5),
        (-0.5, -0.5),
    ]
    extrude_profile(bm, profile, depth=2.0, axis="Z", center_axis=False, cap=True)
    _triangulate_ngons(bm)
    colliders: list[ColliderSpec] = [
        BoxCollider("BarX", (2.0, 2.0, 1.0), (0.0, 1.0, 0.0)),
        BoxCollider("BarZ", (1.0, 2.0, 2.0), (0.0, 1.0, 0.0)),
    ]
    return bm, 0.0, "grid_grey", colliders


PIECES = [
    ("prim_wedge_1x1", lambda: build_wedge(1.0, 1.0, 1.0)),
    ("prim_wedge_2x1", lambda: build_wedge(2.0, 2.0, 1.0)),
    ("prim_wedge_4x2", lambda: build_wedge(2.0, 4.0, 2.0)),
    ("prim_wedge_corner_out_2m", build_wedge_corner_out_2m),
    ("prim_wedge_corner_in_2m", build_wedge_corner_in_2m),
    ("prim_ramp_curved_4m", build_ramp_curved_4m),
    ("prim_pyramid_2m", build_pyramid_2m),
    ("prim_frustum_2m", build_frustum_2m),
    ("prim_oct_prism_4m", lambda: build_regular_prism(8, 1.0, 4.0)),
    ("prim_hex_prism_4m", lambda: build_regular_prism(6, 1.0, 4.0)),
    ("prim_chamfer_cube_2m", lambda: build_chamfer_box(2.0, 2.0, 2.0, 0.15)),
    ("prim_chamfer_pillar_4m", lambda: build_chamfer_box(0.5, 0.5, 4.0, 0.05)),
    ("prim_tube_hollow_2m", build_tube_hollow_2m),
    ("prim_half_cylinder_2m", build_half_cylinder_2m),
    ("prim_quarter_cylinder_2m", build_quarter_cylinder_2m),
    ("prim_quarter_pipe_2m", build_quarter_pipe_2m),
    ("prim_dome_half_4m", build_dome_half_4m),
    ("prim_arch_semicircle_4m", build_arch_semicircle_4m),
    ("prim_block_l_2m", build_block_l_2m),
    ("prim_block_t_2m", build_block_t_2m),
    ("prim_block_u_2m", build_block_u_2m),
    ("prim_block_x_2m", build_block_x_2m),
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
                category="primitives",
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
