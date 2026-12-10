"""Wave 2B procedural Blender generator for modular HL2-style stair prefabs.

Run headless via:
    python3 tools/blender/run.py tools/blender/prefabs/wave2_stairs.py

Outputs:
- assets/models/prefabs/stairs/<slug>.glb (10 pieces)
- prefabs/stairs/<slug>.tscn (10 StaticBody3D wrappers)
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
    lathe_profile,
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

GLB_DIR: Path = REPO_ROOT / "assets" / "models" / "prefabs" / "stairs"

STEP_RISE: float = 0.20
STEP_TREAD: float = 0.30
STRAIGHT_WIDTH: float = 1.50
SPIRAL_OUTER_R: float = 1.50
SPIRAL_POLE_R: float = 0.25


def _convex_from_blender(name: str, pts_blender: list[tuple[float, float, float]]) -> ConvexCollider:
    return ConvexCollider(name=name, points=tuple(blender_to_godot(*p) for p in pts_blender))


def _triangulate_ngons(bm: bmesh.types.BMesh) -> None:
    """Triangulate faces with > 4 vertices to avoid concave n-gon shading artifacts."""
    ngons = [f for f in bm.faces if len(f.verts) > 4]
    if ngons:
        bmesh.ops.triangulate(bm, faces=ngons)


def _build_straight_mesh(steps: int, width: float = STRAIGHT_WIDTH) -> bmesh.types.BMesh:
    """Build a solid straight staircase climbing along +Y (Godot -Z), centered in XY."""
    bm = bmesh.new()
    length = steps * STEP_TREAD
    hl = 0.5 * length
    profile: list[tuple[float, float]] = [(-hl, 0.0)]
    for i in range(steps):
        y0 = -hl + i * STEP_TREAD
        y1 = -hl + (i + 1) * STEP_TREAD
        z_top = (i + 1) * STEP_RISE
        profile.append((y0, z_top))
        profile.append((y1, z_top))
    profile.append((hl, 0.0))
    extrude_profile(bm, profile, depth=width, axis="X", center_axis=True, cap=True)
    _triangulate_ngons(bm)
    return bm


def build_stair_straight(
    steps: int,
    clip_ramp: bool = False,
) -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """Straight staircase with either per-step BoxColliders or a smooth sloped clip ramp."""
    bm = _build_straight_mesh(steps)
    length = steps * STEP_TREAD
    height = steps * STEP_RISE
    hl = 0.5 * length
    hw = 0.5 * STRAIGHT_WIDTH

    colliders: list[ColliderSpec] = []
    if clip_ramp:
        pts = [
            (-hw, -hl, 0.0),
            (hw, -hl, 0.0),
            (-hw, hl, 0.0),
            (hw, hl, 0.0),
            (-hw, hl, height),
            (hw, hl, height),
        ]
        colliders.append(_convex_from_blender("ClipRamp", pts))
    else:
        for i in range(steps):
            step_h = (i + 1) * STEP_RISE
            y_center = -hl + (i + 0.5) * STEP_TREAD
            gx, gy, gz = blender_to_godot(0.0, y_center, 0.5 * step_h)
            colliders.append(
                BoxCollider(
                    name=f"Step{i + 1:02d}",
                    size=(STRAIGHT_WIDTH, step_h, STEP_TREAD),
                    pos=(gx, gy, gz),
                )
            )
    return bm, 0.0, "accent_orange", colliders, True


def build_stair_spiral(
    steps: int,
    total_angle_deg: float,
) -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """Spiral staircase around central column at origin (center_xy=False for modular stacking)."""
    bm = bmesh.new()
    height = steps * STEP_RISE

    # Central pole (12-segment cylinder, r = 0.25m, z in [0, height]).
    pole_profile = [
        (0.0, 0.0),
        (SPIRAL_POLE_R, 0.0),
        (SPIRAL_POLE_R, height),
        (0.0, height),
    ]
    lathe_profile(bm, pole_profile, segments=12, closed_profile=False)

    colliders: list[ColliderSpec] = [
        CylinderCollider(
            name="Pole",
            radius=SPIRAL_POLE_R,
            height=height,
            pos=(0.0, 0.5 * height, 0.0),
        )
    ]

    r_in = SPIRAL_POLE_R * 0.90  # Slight embed into pole to avoid visual seam.
    r_out = SPIRAL_OUTER_R
    step_ang = math.radians(total_angle_deg) / steps

    for i in range(steps):
        a0 = i * step_ang
        a1 = (i + 1) * step_ang
        z0 = i * STEP_RISE
        z1 = (i + 1) * STEP_RISE

        quad_xy = [
            (r_in * math.cos(a0), r_in * math.sin(a0)),
            (r_out * math.cos(a0), r_out * math.sin(a0)),
            (r_out * math.cos(a1), r_out * math.sin(a1)),
            (r_in * math.cos(a1), r_in * math.sin(a1)),
        ]
        bot_v = [bm.verts.new((x, y, z0)) for (x, y) in quad_xy]
        top_v = [bm.verts.new((x, y, z1)) for (x, y) in quad_xy]
        bm.faces.new((bot_v[0], bot_v[3], bot_v[2], bot_v[1]))
        bm.faces.new((top_v[0], top_v[1], top_v[2], top_v[3]))
        for e in range(4):
            en = (e + 1) % 4
            bm.faces.new((bot_v[e], bot_v[en], top_v[en], top_v[e]))

        pts = [(x, y, z0) for (x, y) in quad_xy] + [(x, y, z1) for (x, y) in quad_xy]
        colliders.append(_convex_from_blender(f"Step{i + 1:02d}", pts))

    return bm, 35.0, "accent_orange", colliders, False


def build_stair_landing_2x2() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec], bool]:
    """2.0m x 0.25m x 2.0m modular stair landing slab."""
    bm = bmesh.new()
    add_box(bm, size_xyz=(2.0, 2.0, 0.25), center_xyz=(0.0, 0.0, 0.125))
    colliders: list[ColliderSpec] = [
        BoxCollider("Landing", (2.0, 0.25, 2.0), (0.0, 0.125, 0.0))
    ]
    return bm, 0.0, "grid_grey", colliders, True


PIECES = [
    ("stair_straight_1m_h", lambda: build_stair_straight(5, clip_ramp=False)),
    ("stair_straight_2m_h", lambda: build_stair_straight(10, clip_ramp=False)),
    ("stair_straight_3m_h", lambda: build_stair_straight(15, clip_ramp=False)),
    ("stair_straight_4m_h", lambda: build_stair_straight(20, clip_ramp=False)),
    ("stair_straight_2m_h_clip", lambda: build_stair_straight(10, clip_ramp=True)),
    ("stair_straight_4m_h_clip", lambda: build_stair_straight(20, clip_ramp=True)),
    ("stair_spiral_90_1m_h", lambda: build_stair_spiral(5, 90.0)),
    ("stair_spiral_180_2m_h", lambda: build_stair_spiral(10, 180.0)),
    ("stair_spiral_360_4m_h", lambda: build_stair_spiral(20, 360.0)),
    ("stair_landing_2x2", build_stair_landing_2x2),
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
                category="stairs",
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
