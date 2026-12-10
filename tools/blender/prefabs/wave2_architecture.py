"""Wave 2A procedural Blender generator for HL2 architecture prefabs.

Run headless via:
    python3 tools/blender/run.py tools/blender/prefabs/wave2_architecture.py

Outputs:
- assets/models/prefabs/architecture/<slug>.glb (15 pieces)
- prefabs/architecture/<slug>.tscn (15 StaticBody3D wrappers)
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
    CylinderCollider,
    PrefabTscnSpec,
    REPO_ROOT,
    blender_to_godot,
    write_prefab_tscn,
)

GLB_DIR: Path = REPO_ROOT / "assets" / "models" / "prefabs" / "architecture"


def _convex_from_blender(name: str, pts_blender: list[tuple[float, float, float]]) -> ConvexCollider:
    return ConvexCollider(name=name, points=tuple(blender_to_godot(*p) for p in pts_blender))


def _triangulate_ngons(bm: bmesh.types.BMesh) -> None:
    ngons = [f for f in bm.faces if len(f.verts) > 4]
    if ngons:
        bmesh.ops.triangulate(bm, faces=ngons)


# ---------------------------------------------------------------------------
# 1. Columns (3 pieces)
# ---------------------------------------------------------------------------


def build_column_cut_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """0.75m sq x 4m H column with recessed cut/chamfered shaft corners (HL2 ColumnCut)."""
    bm = bmesh.new()
    # Base plinth (0..0.35m) and top capital (3.65..4.0m)
    add_box(bm, (0.75, 0.75, 0.35), (0.0, 0.0, 0.175))
    add_box(bm, (0.75, 0.75, 0.35), (0.0, 0.0, 3.825))

    # Recessed chamfered-corner octagonal shaft (0.35..3.65m)
    hs = 0.34  # slight reveal inset from 0.375
    cut = 0.12
    shaft_profile = [
        (-hs + cut, -hs),
        (hs - cut, -hs),
        (hs, -hs + cut),
        (hs, hs - cut),
        (hs - cut, hs),
        (-hs + cut, hs),
        (-hs, hs - cut),
        (-hs, -hs + cut),
    ]
    faces = extrude_profile(bm, shaft_profile, depth=3.30, axis="Z", center_axis=False, cap=True)
    bmesh.ops.translate(bm, verts=list({v for f in faces for v in f.verts}), vec=(0.0, 0.0, 0.35))
    _triangulate_ngons(bm)
    return bm, 0.0, "grid_grey", [BoxCollider("Column", (0.75, 4.0, 0.75), (0.0, 2.0, 0.0))]


def build_column_edge_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """0.5m x 0.5m x 4m H corner edge pilaster with beveled outer edge (HL2 ColumnEdge)."""
    bm = bmesh.new()
    # Base and top square collars
    add_box(bm, (0.5, 0.5, 0.25), (0.0, 0.0, 0.125))
    add_box(bm, (0.5, 0.5, 0.25), (0.0, 0.0, 3.875))

    # Pilaster body with beveled outer corner (+X, +Y)
    h = 0.25
    b = 0.10
    profile = [
        (-h, -h),
        (h, -h),
        (h, h - b),
        (h - b, h),
        (-h, h),
    ]
    faces = extrude_profile(bm, profile, depth=3.50, axis="Z", center_axis=False, cap=True)
    bmesh.ops.translate(bm, verts=list({v for f in faces for v in f.verts}), vec=(0.0, 0.0, 0.25))
    _triangulate_ngons(bm)
    return bm, 0.0, "grid_grey", [BoxCollider("Pilaster", (0.5, 4.0, 0.5), (0.0, 2.0, 0.0))]


def build_column_capital_base_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """0.6m 12-sided shaft + 0.8m plinth base + 0.8m capital, total 4m H."""
    bm = bmesh.new()
    # Plinth base + stepped collar (0..0.45m)
    add_box(bm, (0.8, 0.8, 0.30), (0.0, 0.0, 0.15))
    add_box(bm, (0.68, 0.68, 0.15), (0.0, 0.0, 0.375))

    # 12-sided shaft (0.45..3.55m, radius 0.30m)
    sides = 12
    r = 0.30
    ring = [
        (r * math.cos(2.0 * math.pi * i / sides), r * math.sin(2.0 * math.pi * i / sides))
        for i in range(sides)
    ]
    faces = extrude_profile(bm, ring, depth=3.10, axis="Z", center_axis=False, cap=True)
    bmesh.ops.translate(bm, verts=list({v for f in faces for v in f.verts}), vec=(0.0, 0.0, 0.45))

    # Capital collar + abacus (3.55..4.0m)
    add_box(bm, (0.68, 0.68, 0.15), (0.0, 0.0, 3.625))
    add_box(bm, (0.8, 0.8, 0.30), (0.0, 0.0, 3.85))
    _triangulate_ngons(bm)

    colliders: list[ColliderSpec] = [
        BoxCollider("Base", (0.8, 0.45, 0.8), (0.0, 0.225, 0.0)),
        CylinderCollider("Shaft", radius=0.30, height=3.10, pos=(0.0, 2.0, 0.0)),
        BoxCollider("Capital", (0.8, 0.45, 0.8), (0.0, 3.775, 0.0)),
    ]
    return bm, 35.0, "grid_grey", colliders


# ---------------------------------------------------------------------------
# 2 & 3. Inner & Outer Corner Arches (10 pieces)
# ---------------------------------------------------------------------------


def build_corner_in(segments: int) -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """2m W x 2m D x 4m H concave inner corner wall (0.25m mating wall thickness)."""
    bm = bmesh.new()
    h = 4.0
    # Concave arc centered at (1.0, 1.0), radius 1.75m: sweeps from (-0.75, 1.0) to (1.0, -0.75)
    arc = sample_arc(1.0, 1.0, 1.75, math.pi, 1.5 * math.pi, segments=segments)
    profile = [(-1.0, -1.0), (1.0, -1.0), (1.0, -0.75)] + list(reversed(arc)) + [(-1.0, 1.0)]
    extrude_profile(bm, profile, depth=h, axis="Z", center_axis=False, cap=True)
    _triangulate_ngons(bm)

    # Convex decomposition: fan of prisms anchored at outer corner (-1, -1)
    # Every slice stays strictly inside the solid wall; concave interior is completely open.
    col_slices = min(segments, 4)
    colliders: list[ColliderSpec] = []
    # End stubs mating flush to 0.25m walls
    colliders.append(
        _convex_from_blender(
            "StubX",
            [(-1.0, -1.0, 0.0), (1.0, -1.0, 0.0), (1.0, -0.75, 0.0), (-1.0, -1.0, h), (1.0, -1.0, h), (1.0, -0.75, h)],
        )
    )
    colliders.append(
        _convex_from_blender(
            "StubY",
            [(-1.0, -1.0, 0.0), (-1.0, 1.0, 0.0), (-0.75, 1.0, 0.0), (-1.0, -1.0, h), (-1.0, 1.0, h), (-0.75, 1.0, h)],
        )
    )
    for s in range(col_slices):
        i0 = (s * segments) // col_slices
        i1 = ((s + 1) * segments) // col_slices
        x0, y0 = arc[i0]
        x1, y1 = arc[i1]
        pts = [
            (-1.0, -1.0, 0.0),
            (x0, y0, 0.0),
            (x1, y1, 0.0),
            (-1.0, -1.0, h),
            (x0, y0, h),
            (x1, y1, h),
        ]
        colliders.append(_convex_from_blender(f"Arc{s}", pts))

    return bm, 40.0, "grid_grey", colliders


def build_corner_out(segments: int) -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """2m W x 2m D x 4m H convex curved outer wall corner (0.25m thick)."""
    bm = bmesh.new()
    h = 4.0
    # Centered at (-1.0, -1.0): outer R=2.0, inner R=1.75, sweeping 0..pi/2
    outer_arc = sample_arc(-1.0, -1.0, 2.0, 0.0, 0.5 * math.pi, segments=segments)
    inner_arc = sample_arc(-1.0, -1.0, 1.75, 0.5 * math.pi, 0.0, segments=segments)
    profile = outer_arc + inner_arc
    extrude_profile(bm, profile, depth=h, axis="Z", center_axis=False, cap=True)
    _triangulate_ngons(bm)

    # Convex decomposition: annular quad prisms along the 90-degree arc
    col_slices = min(segments, 4)
    inner_fwd = list(reversed(inner_arc))
    colliders: list[ColliderSpec] = []
    for s in range(col_slices):
        i0 = (s * segments) // col_slices
        i1 = ((s + 1) * segments) // col_slices
        ox0, oy0 = outer_arc[i0]
        ox1, oy1 = outer_arc[i1]
        ix0, iy0 = inner_fwd[i0]
        ix1, iy1 = inner_fwd[i1]
        pts = [
            (ix0, iy0, 0.0),
            (ox0, oy0, 0.0),
            (ox1, oy1, 0.0),
            (ix1, iy1, 0.0),
            (ix0, iy0, h),
            (ox0, oy0, h),
            (ox1, oy1, h),
            (ix1, iy1, h),
        ]
        colliders.append(_convex_from_blender(f"Wall{s}", pts))

    return bm, 40.0, "grid_grey", colliders


# ---------------------------------------------------------------------------
# 4. Catwalks (2 pieces)
# ---------------------------------------------------------------------------


def _add_railing_run_y(bm: bmesh.types.BMesh, x_pos: float, length_y: float, deck_h: float, rail_h: float) -> None:
    """Add toe-kick, mid-rail, top-rail, and 3 vertical posts along Y at `x_pos`."""
    rail_w = 0.06
    post_w = 0.06
    # Toe kick
    add_box(bm, (rail_w, length_y, 0.12), (x_pos, 0.0, deck_h + 0.06))
    # Mid rail
    add_box(bm, (rail_w, length_y, 0.05), (x_pos, 0.0, deck_h + 0.52))
    # Top rail
    add_box(bm, (rail_w, length_y, 0.06), (x_pos, 0.0, deck_h + rail_h - 0.03))
    # Posts (start, mid, end)
    half_l = 0.5 * length_y - 0.05
    for py in (-half_l, 0.0, half_l):
        add_box(bm, (post_w, post_w, rail_h), (x_pos, py, deck_h + 0.5 * rail_h))


def _add_railing_run_x(bm: bmesh.types.BMesh, y_pos: float, length_x: float, deck_h: float, rail_h: float) -> None:
    """Add toe-kick, mid-rail, top-rail, and 3 vertical posts along X at `y_pos`."""
    rail_w = 0.06
    post_w = 0.06
    add_box(bm, (length_x, rail_w, 0.12), (0.0, y_pos, deck_h + 0.06))
    add_box(bm, (length_x, rail_w, 0.05), (0.0, y_pos, deck_h + 0.52))
    add_box(bm, (length_x, rail_w, 0.06), (0.0, y_pos, deck_h + rail_h - 0.03))
    half_l = 0.5 * length_x - 0.05
    for px in (-half_l, 0.0, half_l):
        add_box(bm, (post_w, post_w, rail_h), (px, y_pos, deck_h + 0.5 * rail_h))


def build_catwalk_straight_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """1.5m W x 4m L catwalk deck (0.15m thick) + 1.0m side guardrails."""
    bm = bmesh.new()
    deck_h = 0.15
    rail_h = 1.0
    add_box(bm, (1.5, 4.0, deck_h), (0.0, 0.0, 0.5 * deck_h))
    _add_railing_run_y(bm, -0.72, 4.0, deck_h, rail_h)
    _add_railing_run_y(bm, 0.72, 4.0, deck_h, rail_h)

    colliders: list[ColliderSpec] = [
        BoxCollider("Deck", (1.5, deck_h, 4.0), (0.0, 0.5 * deck_h, 0.0)),
        BoxCollider("RailLeft", (0.08, rail_h, 4.0), (-0.71, deck_h + 0.5 * rail_h, 0.0)),
        BoxCollider("RailRight", (0.08, rail_h, 4.0), (0.71, deck_h + 0.5 * rail_h, 0.0)),
    ]
    return bm, 0.0, "mep_dark", colliders


def build_catwalk_corner_2m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """2m x 2m L-turn catwalk deck (0.15m thick) + 1.0m outer guardrails."""
    bm = bmesh.new()
    deck_h = 0.15
    rail_h = 1.0
    add_box(bm, (2.0, 2.0, deck_h), (0.0, 0.0, 0.5 * deck_h))
    _add_railing_run_y(bm, -0.97, 2.0, deck_h, rail_h)
    _add_railing_run_x(bm, 0.97, 2.0, deck_h, rail_h)

    colliders: list[ColliderSpec] = [
        BoxCollider("Deck", (2.0, deck_h, 2.0), (0.0, 0.5 * deck_h, 0.0)),
        BoxCollider("RailLeft", (0.08, rail_h, 2.0), (-0.96, deck_h + 0.5 * rail_h, 0.0)),
        BoxCollider("RailBack", (2.0, rail_h, 0.08), (0.0, deck_h + 0.5 * rail_h, -0.96)),
    ]
    return bm, 0.0, "mep_dark", colliders


PIECES = [
    ("arch_column_cut_4m", build_column_cut_4m),
    ("arch_column_edge_4m", build_column_edge_4m),
    ("arch_column_capital_base_4m", build_column_capital_base_4m),
    ("arch_corner_in_4seg", lambda: build_corner_in(4)),
    ("arch_corner_in_6seg", lambda: build_corner_in(6)),
    ("arch_corner_in_8seg", lambda: build_corner_in(8)),
    ("arch_corner_in_10seg", lambda: build_corner_in(10)),
    ("arch_corner_in_12seg", lambda: build_corner_in(12)),
    ("arch_corner_out_4seg", lambda: build_corner_out(4)),
    ("arch_corner_out_6seg", lambda: build_corner_out(6)),
    ("arch_corner_out_8seg", lambda: build_corner_out(8)),
    ("arch_corner_out_10seg", lambda: build_corner_out(10)),
    ("arch_corner_out_12seg", lambda: build_corner_out(12)),
    ("arch_catwalk_straight_4m", build_catwalk_straight_4m),
    ("arch_catwalk_corner_2m", build_catwalk_corner_2m),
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
                category="architecture",
                material=mat_key,
                colliders=colliders,
                mesh_name="Mesh",
            )
        )
        size_bytes = glb_path.stat().st_size
        results.append((slug, tris, size_bytes))
        print(f"[ARCH] {slug:30s} tris={tris:4d} glb={size_bytes:5d}B -> {tscn_path.name}")

    total_bytes = sum(b for _, _, b in results)
    max_tris = max(t for _, t, _ in results)
    print(f"\n[SUMMARY] Built {len(results)} arch prefabs | max_tris={max_tris} | total_glb={total_bytes}B")


if __name__ == "__main__":
    main()
