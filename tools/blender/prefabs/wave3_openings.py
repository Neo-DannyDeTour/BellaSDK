"""Wave 3 procedural Blender generator for HL2-style doorway and window opening prefabs.

Run headless via:
    python3 tools/blender/run.py tools/blender/prefabs/wave3_openings.py

Outputs:
- assets/models/prefabs/openings/<slug>.glb (20 pieces)
- prefabs/openings/<slug>.tscn (20 StaticBody3D wrappers)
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
    PrefabTscnSpec,
    REPO_ROOT,
    write_prefab_tscn,
)

GLB_DIR: Path = REPO_ROOT / "assets" / "models" / "prefabs" / "openings"


def _triangulate_ngons(bm: bmesh.types.BMesh) -> None:
    """Triangulate faces with > 4 vertices to avoid concave n-gon shading artifacts."""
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
    """Add an axis-aligned box spanning [x0, x1] x [y0, y1] x [z0, z1] in Blender space."""
    sx = x1 - x0
    sy = y1 - y0
    sz = z1 - z0
    cx = 0.5 * (x0 + x1)
    cy = 0.5 * (y0 + y1)
    cz = 0.5 * (z0 + z1)
    add_box(bm, (sx, sy, sz), (cx, cy, cz))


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
    sx = x1 - x0
    sy = y1 - y0
    sz = z1 - z0
    cx = 0.5 * (x0 + x1)
    cy = 0.5 * (y0 + y1)
    cz = 0.5 * (z0 + z1)
    # Blender (X, Y, Z) -> Godot (X, Z, -Y)
    return BoxCollider(name=name, size=(sx, sz, sy), pos=(cx, cz, -cy))


def _add_solid_part(
    bm: bmesh.types.BMesh,
    colliders: list[ColliderSpec],
    name: str,
    x0: float,
    x1: float,
    t: float,
    z0: float,
    z1: float,
) -> None:
    """Add a centered-thickness box to both bmesh and colliders."""
    ht = 0.5 * t
    _add_rect_box(bm, x0, x1, -ht, ht, z0, z1)
    colliders.append(_box_col(name, x0, x1, -ht, ht, z0, z1))


# ---------------------------------------------------------------------------
# Builders: each returns (bmesh, smooth_angle_deg, material_key, colliders)
# ---------------------------------------------------------------------------


def build_door_wall(
    wall_w: float,
    wall_h: float,
    door_w: float,
    door_h: float,
    thickness: float = 0.25,
) -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Wall module with a centered floor-level doorway cutout."""
    bm = bmesh.new()
    colliders: list[ColliderSpec] = []
    hw = 0.5 * wall_w
    hd = 0.5 * door_w

    _add_solid_part(bm, colliders, "JambLeft", -hw, -hd, thickness, 0.0, wall_h)
    _add_solid_part(bm, colliders, "JambRight", hd, hw, thickness, 0.0, wall_h)
    _add_solid_part(bm, colliders, "Lintel", -hd, hd, thickness, door_h, wall_h)
    return bm, 0.0, "grid_grey", colliders


def build_door_frame_ar(
    frame_w: float,
    frame_h: float,
    door_w: float,
    door_h: float,
    thickness: float = 0.25,
    transom_mullion: bool = False,
) -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Standalone doorway frame with open upper transom window."""
    bm = bmesh.new()
    colliders: list[ColliderSpec] = []
    hw = 0.5 * frame_w
    hd = 0.5 * door_w
    bar_h = 0.10

    _add_solid_part(bm, colliders, "JambLeft", -hw, -hd, thickness, 0.0, frame_h)
    _add_solid_part(bm, colliders, "JambRight", hd, hw, thickness, 0.0, frame_h)
    _add_solid_part(bm, colliders, "TransomBar", -hd, hd, thickness, door_h, door_h + bar_h)
    _add_solid_part(bm, colliders, "TopHeader", -hd, hd, thickness, frame_h - bar_h, frame_h)

    if transom_mullion:
        ht = 0.5 * (thickness * 0.6)
        _add_rect_box(bm, -0.04, 0.04, -ht, ht, door_h + bar_h, frame_h - bar_h)

    return bm, 0.0, "accent_orange", colliders


def build_door_frame_apartment() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Recessed 1.5m W x 2.6m H apartment door frame shell with 1.2m x 2.4m clear opening."""
    bm = bmesh.new()
    colliders: list[ColliderSpec] = []
    hw = 0.75
    hd = 0.60
    h = 2.60
    door_h = 2.40
    inner_t = 0.22
    outer_t = 0.30

    # Inner reveal jambs & lintel
    _add_rect_box(bm, -hw, -hd, -0.5 * inner_t, 0.5 * inner_t, 0.0, h)
    _add_rect_box(bm, hd, hw, -0.5 * inner_t, 0.5 * inner_t, 0.0, h)
    _add_rect_box(bm, -hd, hd, -0.5 * inner_t, 0.5 * inner_t, door_h, h)

    # Raised symmetric outer casing trim (keeps clear opening 1.2m x 2.4m)
    _add_rect_box(bm, -hw, -hd - 0.05, -0.5 * outer_t, 0.5 * outer_t, 0.0, h)
    _add_rect_box(bm, hd + 0.05, hw, -0.5 * outer_t, 0.5 * outer_t, 0.0, h)
    _add_rect_box(bm, -hd - 0.05, hd + 0.05, -0.5 * outer_t, 0.5 * outer_t, door_h + 0.05, h)

    colliders.extend(
        [
            _box_col("JambLeft", -hw, -hd, -0.5 * outer_t, 0.5 * outer_t, 0.0, h),
            _box_col("JambRight", hd, hw, -0.5 * outer_t, 0.5 * outer_t, 0.0, h),
            _box_col("Lintel", -hd, hd, -0.5 * outer_t, 0.5 * outer_t, door_h, h),
        ]
    )
    return bm, 0.0, "accent_orange", colliders


def build_door_frame_windows() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """3.0m W x 3.0m H door frame with side sidelight cutouts + upper transom."""
    bm = bmesh.new()
    colliders: list[ColliderSpec] = []
    t = 0.25
    post_w = 0.10
    hw = 1.50
    hd = 0.60
    door_h = 2.40
    sill_h = 0.90
    h = 3.00
    bar_h = 0.10

    # Vertical posts: outer left/right and inner door jambs
    _add_solid_part(bm, colliders, "PostOuterLeft", -hw, -hw + post_w, t, 0.0, h)
    _add_solid_part(bm, colliders, "PostOuterRight", hw - post_w, hw, t, 0.0, h)
    _add_solid_part(bm, colliders, "PostDoorLeft", -hd - post_w, -hd, t, 0.0, h)
    _add_solid_part(bm, colliders, "PostDoorRight", hd, hd + post_w, t, 0.0, h)

    # Sidelight knee walls / sills
    _add_solid_part(bm, colliders, "SillLeft", -hw + post_w, -hd - post_w, t, 0.0, sill_h)
    _add_solid_part(bm, colliders, "SillRight", hd + post_w, hw - post_w, t, 0.0, sill_h)

    # Full-width transom bar & top header (spanning between outer posts)
    _add_solid_part(bm, colliders, "TransomBar", -hw + post_w, hw - post_w, t, door_h, door_h + bar_h)
    _add_solid_part(bm, colliders, "TopHeader", -hw + post_w, hw - post_w, t, h - bar_h, h)

    return bm, 0.0, "accent_orange", colliders


def build_door_fence_exterior_2m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """2.0m W x 2.5m H exterior fence gate frame (1.70m x 2.30m clear opening)."""
    bm = bmesh.new()
    colliders: list[ColliderSpec] = []
    hw = 1.00
    post_w = 0.15
    t = 0.15
    h = 2.50
    clear_h = 2.30

    _add_solid_part(bm, colliders, "PostLeft", -hw, -hw + post_w, t, 0.0, h)
    _add_solid_part(bm, colliders, "PostRight", hw - post_w, hw, t, 0.0, h)
    _add_solid_part(bm, colliders, "TopBeam", -hw + post_w, hw - post_w, t, clear_h, h)

    # Subtle base plinth collars on posts (symmetric)
    _add_rect_box(bm, -hw, -hw + post_w, -0.5 * (t + 0.04), 0.5 * (t + 0.04), 0.0, 0.12)
    _add_rect_box(bm, hw - post_w, hw, -0.5 * (t + 0.04), 0.5 * (t + 0.04), 0.0, 0.12)
    return bm, 0.0, "accent_orange", colliders


def build_door_fence_interior_2m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """2.0m W x 2.5m H interior security fence frame (1.50m x 2.35m clear opening)."""
    bm = bmesh.new()
    colliders: list[ColliderSpec] = []
    hw = 1.00
    hd = 0.75
    post_w = 0.10
    t = 0.12
    h = 2.50
    clear_h = 2.35

    # Outer and inner jamb posts
    _add_rect_box(bm, -hw, -hw + post_w, -0.5 * t, 0.5 * t, 0.0, h)
    _add_rect_box(bm, hw - post_w, hw, -0.5 * t, 0.5 * t, 0.0, h)
    _add_rect_box(bm, -hd - 0.06, -hd, -0.5 * t, 0.5 * t, 0.0, h)
    _add_rect_box(bm, hd, hd + 0.06, -0.5 * t, 0.5 * t, 0.0, h)

    # Horizontal security crossbars inside side panels
    for z_bar in (0.0, 0.60, 1.20, 1.80, clear_h):
        bar_h = 0.06 if z_bar < clear_h else (h - clear_h)
        _add_rect_box(bm, -hw + post_w, -hd - 0.06, -0.5 * (t * 0.6), 0.5 * (t * 0.6), z_bar, z_bar + bar_h)
        _add_rect_box(bm, hd + 0.06, hw - post_w, -0.5 * (t * 0.6), 0.5 * (t * 0.6), z_bar, z_bar + bar_h)

    # Top header beam
    _add_rect_box(bm, -hd, hd, -0.5 * t, 0.5 * t, clear_h, h)

    colliders.extend(
        [
            _box_col("PanelLeft", -hw, -hd, -0.5 * t, 0.5 * t, 0.0, h),
            _box_col("PanelRight", hd, hw, -0.5 * t, 0.5 * t, 0.0, h),
            _box_col("TopHeader", -hd, hd, -0.5 * t, 0.5 * t, clear_h, h),
        ]
    )
    return bm, 0.0, "accent_orange", colliders


def build_window_wall(
    wall_w: float,
    wall_h: float,
    win_w: float,
    win_h: float,
    sill_h: float,
    thickness: float,
) -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """Wall module with a centered rectangular window cutout."""
    bm = bmesh.new()
    colliders: list[ColliderSpec] = []
    hw = 0.5 * wall_w
    ho = 0.5 * win_w
    top_z = sill_h + win_h

    _add_solid_part(bm, colliders, "JambLeft", -hw, -ho, thickness, 0.0, wall_h)
    _add_solid_part(bm, colliders, "JambRight", ho, hw, thickness, 0.0, wall_h)
    _add_solid_part(bm, colliders, "Sill", -ho, ho, thickness, 0.0, sill_h)
    _add_solid_part(bm, colliders, "Lintel", -ho, ho, thickness, top_z, wall_h)
    return bm, 0.0, "grid_grey", colliders


def build_window_wall_apartment_4x3() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m x 3m x 0.25m wall with twin 1.0m x 1.5m apartment windows + protruding sills."""
    bm = bmesh.new()
    colliders: list[ColliderSpec] = []
    t = 0.25
    wall_h = 3.0
    sill_h = 0.90
    top_z = 2.40  # 1.5m window height

    # Window bays: [-1.45, -0.45] and [0.45, 1.45] (1.0m wide each)
    _add_solid_part(bm, colliders, "PierLeft", -2.00, -1.45, t, 0.0, wall_h)
    _add_solid_part(bm, colliders, "PierCenter", -0.45, 0.45, t, 0.0, wall_h)
    _add_solid_part(bm, colliders, "PierRight", 1.45, 2.00, t, 0.0, wall_h)

    _add_solid_part(bm, colliders, "SillLeft", -1.45, -0.45, t, 0.0, sill_h)
    _add_solid_part(bm, colliders, "SillRight", 0.45, 1.45, t, 0.0, sill_h)

    _add_solid_part(bm, colliders, "LintelLeft", -1.45, -0.45, t, top_z, wall_h)
    _add_solid_part(bm, colliders, "LintelRight", 0.45, 1.45, t, top_z, wall_h)

    # Symmetric protruding window sills
    sill_t = t + 0.10
    _add_rect_box(bm, -1.50, -0.40, -0.5 * sill_t, 0.5 * sill_t, sill_h - 0.08, sill_h)
    _add_rect_box(bm, 0.40, 1.50, -0.5 * sill_t, 0.5 * sill_t, sill_h - 0.08, sill_h)
    return bm, 0.0, "grid_grey", colliders


def build_window_wall_courtyard_4x4() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m x 4m x 0.25m wall with tall arched-top 2.0m x 2.6m courtyard window cutout."""
    bm = bmesh.new()
    t = 0.25
    sill_h = 0.80
    arch_spring_z = 2.40  # radius 1.0m -> apex at 3.40m (total opening height 2.60m)
    apex_z = 3.40
    wall_h = 4.00

    # Lower solid sill wall
    _add_rect_box(bm, -2.0, 2.0, -0.5 * t, 0.5 * t, 0.0, sill_h)
    # Symmetric protruding sill ledge
    sill_t = t + 0.08
    _add_rect_box(bm, -1.10, 1.10, -0.5 * sill_t, 0.5 * sill_t, sill_h - 0.08, sill_h)

    # Upper wall with arched cutout (extruded along Y)
    arch_arc = sample_arc(0.0, arch_spring_z, 1.0, math.pi, 0.0, segments=12)
    profile = (
        [(-2.0, sill_h), (-1.0, sill_h)]
        + arch_arc
        + [(1.0, sill_h), (2.0, sill_h), (2.0, wall_h), (-2.0, wall_h)]
    )
    extrude_profile(bm, profile, depth=t, axis="Y", center_axis=True, cap=True)
    _triangulate_ngons(bm)

    colliders: list[ColliderSpec] = [
        _box_col("PierLeft", -2.0, -1.0, -0.5 * t, 0.5 * t, 0.0, wall_h),
        _box_col("PierRight", 1.0, 2.0, -0.5 * t, 0.5 * t, 0.0, wall_h),
        _box_col("Sill", -1.0, 1.0, -0.5 * t, 0.5 * t, 0.0, sill_h),
        _box_col("LintelTop", -1.0, 1.0, -0.5 * t, 0.5 * t, apex_z, wall_h),
    ]
    return bm, 40.0, "grid_grey", colliders


PIECES = [
    # 1. Doorways (10 pieces)
    ("door_wall_single_4x3", lambda: build_door_wall(4.0, 3.0, 1.20, 2.40, 0.25)),
    ("door_wall_single_4x4", lambda: build_door_wall(4.0, 4.0, 1.20, 2.40, 0.25)),
    ("door_wall_double_4x3", lambda: build_door_wall(4.0, 3.0, 2.40, 2.40, 0.25)),
    ("door_wall_double_4x4", lambda: build_door_wall(4.0, 4.0, 2.40, 2.40, 0.25)),
    ("door_frame_single_ar", lambda: build_door_frame_ar(1.40, 3.00, 1.20, 2.40, 0.25, False)),
    ("door_frame_double_ar", lambda: build_door_frame_ar(2.60, 3.00, 2.40, 2.40, 0.25, True)),
    ("door_frame_apartment", build_door_frame_apartment),
    ("door_frame_windows", build_door_frame_windows),
    ("door_fence_exterior_2m", build_door_fence_exterior_2m),
    ("door_fence_interior_2m", build_door_fence_interior_2m),
    # 2. Windows (10 pieces)
    ("window_wall_1x1_thin", lambda: build_window_wall(4.0, 3.0, 1.0, 1.0, 1.0, 0.25)),
    ("window_wall_1x1_thick", lambda: build_window_wall(4.0, 3.0, 1.0, 1.0, 1.0, 0.50)),
    ("window_wall_1x2_thin", lambda: build_window_wall(4.0, 3.0, 1.0, 2.0, 0.8, 0.25)),
    ("window_wall_1x2_thick", lambda: build_window_wall(4.0, 3.0, 1.0, 2.0, 0.8, 0.50)),
    ("window_wall_2x2_thin", lambda: build_window_wall(4.0, 3.0, 2.0, 1.5, 0.9, 0.25)),
    ("window_wall_2x2_thick", lambda: build_window_wall(4.0, 3.0, 2.0, 1.5, 0.9, 0.50)),
    ("window_wall_3x2_thin", lambda: build_window_wall(4.0, 3.0, 3.0, 1.5, 0.9, 0.25)),
    ("window_wall_3x2_thick", lambda: build_window_wall(4.0, 3.0, 3.0, 1.5, 0.9, 0.50)),
    ("window_wall_apartment_4x3", build_window_wall_apartment_4x3),
    ("window_wall_courtyard_4x4", build_window_wall_courtyard_4x4),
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
                category="openings",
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
