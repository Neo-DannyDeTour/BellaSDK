"""Build and export the 6 straight modular vent GLBs for the HL2-style 1.25m vent kit.

Outputs in `assets/models/vent_kit/`:
1. vent_straight_clean.glb
2. vent_straight_side_pipes.glb
3. vent_straight_floor_cables.glb
4. vent_straight_ceiling_tubes.glb
5. vent_straight_lookout_side.glb
6. vent_straight_lookout_floor.glb
"""

from __future__ import annotations

import math
import sys
from pathlib import Path
from typing import Any

import bmesh

VENT_KIT_DIR: Path = Path(__file__).resolve().parent
BLENDER_TOOLS_DIR: Path = VENT_KIT_DIR.parent
if str(BLENDER_TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(BLENDER_TOOLS_DIR))

from vent_kit.common_vent import (  # noqa: E402
    BAY_RECESS_DEPTH,
    INNER_H,
    INNER_HALF_W,
    MAT_CABLE,
    MAT_CONDUIT,
    MAT_GALV,
    MAT_GRATE,
    MAT_RUST,
    MODULE_LEN,
    OUT_DIR,
    OUTER_HALF_W,
    OUTER_Z_MAX,
    OUTER_Z_MIN,
    WALL_THICK,
    add_box,
    add_cable_bundle,
    add_corner_angle_irons,
    add_flange_ring,
    add_open_bar_grate,
    add_pipe_with_clamps,
    add_recessed_bay_wall,
    finalize_and_export,
    load_vent_materials,
    new_vent_bmesh,
    update_manifest,
)


def _add_floor_slab(bm: bmesh.types.BMesh, y0: float = 0.0, y1: float = MODULE_LEN) -> None:
    """Add solid outer floor slab spanning Y in [y0, y1]."""
    add_box(
        bm,
        (0.0, (y0 + y1) * 0.5, -WALL_THICK * 0.5),
        (OUTER_HALF_W * 2.0, y1 - y0, WALL_THICK),
        MAT_GALV,
    )


def _add_ceiling_slab(bm: bmesh.types.BMesh, y0: float = 0.0, y1: float = MODULE_LEN) -> None:
    """Add solid outer ceiling slab spanning Y in [y0, y1]."""
    add_box(
        bm,
        (0.0, (y0 + y1) * 0.5, INNER_H + WALL_THICK * 0.5),
        (OUTER_HALF_W * 2.0, y1 - y0, WALL_THICK),
        MAT_GALV,
    )


def _add_side_walls(bm: bmesh.types.BMesh, y0: float = 0.0, y1: float = MODULE_LEN) -> None:
    """Add solid left and right walls spanning Y in [y0, y1]."""
    cy = (y0 + y1) * 0.5
    dy = y1 - y0
    cz = INNER_H * 0.5
    for sign in (-1.0, 1.0):
        add_box(
            bm,
            (sign * (INNER_HALF_W + WALL_THICK * 0.5), cy, cz),
            (WALL_THICK, dy, INNER_H),
            MAT_GALV,
        )


def _add_light_flange_ring(
    bm: bmesh.types.BMesh,
    y_pos: float,
    align: str,
    bolts_per_ring: int = 8,
) -> None:
    """Add exterior flange ring with 4 or 8 bolts derived from kit dimensions."""
    add_flange_ring(bm, y_pos, align=align, add_bolts=False)
    cy = y_pos + 0.04 if align == "min" else (y_pos - 0.04 if align == "max" else y_pos)
    bolt_size = (0.018, 0.094, 0.018)
    if bolts_per_ring <= 4:
        add_box(bm, (0.0, cy, OUTER_Z_MAX + 0.025), bolt_size, MAT_RUST)
        add_box(bm, (0.0, cy, OUTER_Z_MIN - 0.025), bolt_size, MAT_RUST)
        add_box(bm, (-OUTER_HALF_W - 0.025, cy, INNER_H * 0.5), bolt_size, MAT_RUST)
        add_box(bm, (OUTER_HALF_W + 0.025, cy, INNER_H * 0.5), bolt_size, MAT_RUST)
        return
    bx_off = OUTER_HALF_W * 0.72
    for bx in (-bx_off, bx_off):
        add_box(bm, (bx, cy, OUTER_Z_MAX + 0.025), bolt_size, MAT_RUST)
        add_box(bm, (bx, cy, OUTER_Z_MIN - 0.025), bolt_size, MAT_RUST)
    for bz in (INNER_H * 0.24, INNER_H * 0.76):
        add_box(bm, (-OUTER_HALF_W - 0.025, cy, bz), bolt_size, MAT_RUST)
        add_box(bm, (OUTER_HALF_W + 0.025, cy, bz), bolt_size, MAT_RUST)


def _add_end_flanges(
    bm: bmesh.types.BMesh,
    include_mid: bool = True,
    light_bolts: int = 0,
) -> None:
    """Add exterior bolted seam flanges at Y=0.0, Y=MODULE_LEN, and optionally midpoint."""
    if light_bolts > 0:
        _add_light_flange_ring(bm, 0.0, "min", bolts_per_ring=light_bolts)
        if include_mid:
            _add_light_flange_ring(bm, MODULE_LEN * 0.5, "center", bolts_per_ring=light_bolts)
        _add_light_flange_ring(bm, MODULE_LEN, "max", bolts_per_ring=light_bolts)
        return
    add_flange_ring(bm, 0.0, align="min", add_bolts=True)
    if include_mid:
        add_flange_ring(bm, MODULE_LEN * 0.5, align="center", add_bolts=True)
    add_flange_ring(bm, MODULE_LEN, align="max", add_bolts=True)


def build_straight_clean(mats: list[Any]) -> dict[str, Any]:
    """Build 2.5m clean duct with stamped X-crease wall panels, flanges/bolts, and corner trim."""
    bm = new_vent_bmesh()
    _add_floor_slab(bm)
    _add_ceiling_slab(bm)
    _add_side_walls(bm)
    _add_end_flanges(bm, include_mid=True)
    add_corner_angle_irons(bm, 0.0, MODULE_LEN)

    # Stamped X-crease ribs on left/right wall panels across two 1.25m bays.
    bay_centers_y = (MODULE_LEN * 0.25, MODULE_LEN * 0.75)
    bay_len_y = MODULE_LEN * 0.5 - 0.24
    bay_h_z = INNER_H - 0.24
    diag_len = math.hypot(bay_len_y, bay_h_z)
    diag_angle = math.atan2(bay_h_z, bay_len_y)
    rib_thick_x = WALL_THICK + 0.012
    rib_w = 0.022
    for sign_x in (-1.0, 1.0):
        cx = sign_x * (INNER_HALF_W + WALL_THICK * 0.5)
        for cy in bay_centers_y:
            for sign_a in (-1.0, 1.0):
                add_box(
                    bm,
                    (cx, cy, INNER_H * 0.5),
                    (rib_thick_x, diag_len, rib_w),
                    MAT_GALV,
                    rot_euler=(sign_a * diag_angle, 0.0, 0.0),
                )

    return finalize_and_export(
        bm,
        "vent_straight_clean",
        OUT_DIR / "vent_straight_clean.glb",
        mats,
        collision_hint="primitive_boxes",
    )


def build_straight_side_pipes(mats: list[Any]) -> dict[str, Any]:
    """Build 2.5m duct with left & right recessed wall bays behind open 3D flat-bar grates."""
    bm = new_vent_bmesh()
    _add_floor_slab(bm)
    _add_ceiling_slab(bm)

    bay_y0 = 0.20
    bay_y1 = MODULE_LEN - 0.20
    bay_z0 = 0.20
    bay_z1 = INNER_H - 0.20
    bay_span_z = bay_z1 - bay_z0

    # Solid wall framing around the left & right recessed bays
    for sign_x in (-1.0, 1.0):
        wx = sign_x * (INNER_HALF_W + WALL_THICK * 0.5)
        add_box(bm, (wx, bay_y0 * 0.5, INNER_H * 0.5), (WALL_THICK, bay_y0, INNER_H), MAT_GALV)
        add_box(
            bm,
            (wx, (bay_y1 + MODULE_LEN) * 0.5, INNER_H * 0.5),
            (WALL_THICK, MODULE_LEN - bay_y1, INNER_H),
            MAT_GALV,
        )
        bay_cy = (bay_y0 + bay_y1) * 0.5
        bay_dy = bay_y1 - bay_y0
        add_box(bm, (wx, bay_cy, bay_z0 * 0.5), (WALL_THICK, bay_dy, bay_z0), MAT_GALV)
        add_box(
            bm,
            (wx, bay_cy, (bay_z1 + INNER_H) * 0.5),
            (WALL_THICK, bay_dy, INNER_H - bay_z1),
            MAT_GALV,
        )

    z_steam = bay_z0 + bay_span_z * 0.22
    z_lower = bay_z0 + bay_span_z * 0.50
    z_upper_hi = bay_z0 + bay_span_z * 0.82
    z_upper_lo = bay_z0 + bay_span_z * 0.66
    y_mid = MODULE_LEN * 0.5

    for side, sign_x in (("left", -1.0), ("right", 1.0)):
        add_recessed_bay_wall(bm, side, bay_y0, bay_y1, bay_z0, bay_z1, bay_depth=BAY_RECESS_DEPTH)
        add_open_bar_grate(
            bm,
            side,
            bay_y0,
            bay_y1,
            bay_z0,
            bay_z1,
            bar_count=4,
            bar_width=0.018,
            bar_thick=0.012,
            cross_bars=2,
        )

        px = sign_x * (INNER_HALF_W + 0.095)
        add_pipe_with_clamps(
            bm,
            (px, bay_y0 + 0.02, z_steam),
            (px, bay_y1 - 0.02, z_steam),
            radius=0.038,
            clamp_count=2,
            segments=6,
            mat_pipe=MAT_RUST,
            mat_clamp=MAT_RUST,
        )
        add_pipe_with_clamps(
            bm,
            (px - sign_x * 0.01, bay_y0 + 0.02, z_lower),
            (px - sign_x * 0.01, bay_y1 - 0.02, z_lower),
            radius=0.022,
            clamp_count=1,
            segments=5,
            mat_pipe=MAT_CONDUIT,
            mat_clamp=MAT_RUST,
        )
        add_pipe_with_clamps(
            bm,
            (px, bay_y0 + 0.02, z_upper_hi),
            (px, y_mid, z_upper_hi),
            radius=0.024,
            clamp_count=1,
            segments=5,
            mat_pipe=MAT_CONDUIT,
            mat_clamp=MAT_RUST,
        )
        add_pipe_with_clamps(
            bm,
            (px, y_mid, z_upper_hi),
            (px, bay_y1 - 0.02, z_upper_lo),
            radius=0.024,
            clamp_count=0,
            segments=5,
            mat_pipe=MAT_CONDUIT,
            mat_clamp=MAT_RUST,
        )

    _add_end_flanges(bm, include_mid=False, light_bolts=4)
    add_corner_angle_irons(bm, 0.0, MODULE_LEN)

    return finalize_and_export(
        bm,
        "vent_straight_side_pipes",
        OUT_DIR / "vent_straight_side_pipes.glb",
        mats,
        collision_hint="primitive_boxes",
    )


def build_straight_floor_cables(mats: list[Any]) -> dict[str, Any]:
    """Build 2.5m duct with recessed sub-floor trough under open walkable 3D steel bar-grating."""
    bm = new_vent_bmesh()
    _add_ceiling_slab(bm)
    _add_side_walls(bm)

    bay_y0 = 0.20
    bay_y1 = MODULE_LEN - 0.20
    bay_x1 = INNER_HALF_W - 0.16
    bay_x0 = -bay_x1

    # Solid floor framing around the sub-floor trough
    fz = -WALL_THICK * 0.5
    add_box(bm, (0.0, bay_y0 * 0.5, fz), (OUTER_HALF_W * 2.0, bay_y0, WALL_THICK), MAT_GALV)
    add_box(
        bm,
        (0.0, (bay_y1 + MODULE_LEN) * 0.5, fz),
        (OUTER_HALF_W * 2.0, MODULE_LEN - bay_y1, WALL_THICK),
        MAT_GALV,
    )
    bay_cy = (bay_y0 + bay_y1) * 0.5
    bay_dy = bay_y1 - bay_y0
    ledge_w = OUTER_HALF_W - bay_x1
    add_box(bm, (-OUTER_HALF_W + ledge_w * 0.5, bay_cy, fz), (ledge_w, bay_dy, WALL_THICK), MAT_GALV)
    add_box(bm, (OUTER_HALF_W - ledge_w * 0.5, bay_cy, fz), (ledge_w, bay_dy, WALL_THICK), MAT_GALV)

    add_recessed_bay_wall(bm, "floor", bay_y0, bay_y1, bay_x0, bay_x1, bay_depth=BAY_RECESS_DEPTH)
    add_open_bar_grate(
        bm,
        "floor",
        bay_y0,
        bay_y1,
        bay_x0,
        bay_x1,
        bar_count=7,
        bar_width=0.018,
        bar_thick=0.016,
        cross_bars=3,
    )

    add_cable_bundle(
        bm,
        (-bay_x1 * 0.55, bay_y0 + 0.03, -0.10),
        (-bay_x1 * 0.55, bay_y1 - 0.03, -0.10),
        count=3,
        cable_radius=0.016,
        spread=0.022,
        tie_count=2,
        segments=5,
    )
    add_cable_bundle(
        bm,
        (0.03, bay_y0 + 0.03, -0.11),
        (0.03, bay_y1 - 0.03, -0.11),
        count=3,
        cable_radius=0.015,
        spread=0.020,
        tie_count=2,
        segments=5,
    )
    add_pipe_with_clamps(
        bm,
        (bay_x1 * 0.65, bay_y0 + 0.03, -0.10),
        (bay_x1 * 0.65, bay_y1 - 0.03, -0.10),
        radius=0.030,
        clamp_count=2,
        segments=6,
        mat_pipe=MAT_CONDUIT,
        mat_clamp=MAT_RUST,
    )

    _add_end_flanges(bm, include_mid=False, light_bolts=4)
    add_corner_angle_irons(bm, 0.0, MODULE_LEN)

    return finalize_and_export(
        bm,
        "vent_straight_floor_cables",
        OUT_DIR / "vent_straight_floor_cables.glb",
        mats,
        collision_hint="primitive_boxes",
    )


def build_straight_ceiling_tubes(mats: list[Any]) -> dict[str, Any]:
    """Build 2.5m duct with recessed overhead chase behind protective 3D cage bars."""
    bm = new_vent_bmesh()
    _add_floor_slab(bm)
    _add_side_walls(bm)

    bay_y0 = 0.20
    bay_y1 = MODULE_LEN - 0.20
    bay_x1 = INNER_HALF_W - 0.16
    bay_x0 = -bay_x1

    # Solid ceiling framing around the overhead chase
    cz = INNER_H + WALL_THICK * 0.5
    add_box(bm, (0.0, bay_y0 * 0.5, cz), (OUTER_HALF_W * 2.0, bay_y0, WALL_THICK), MAT_GALV)
    add_box(
        bm,
        (0.0, (bay_y1 + MODULE_LEN) * 0.5, cz),
        (OUTER_HALF_W * 2.0, MODULE_LEN - bay_y1, WALL_THICK),
        MAT_GALV,
    )
    bay_cy = (bay_y0 + bay_y1) * 0.5
    bay_dy = bay_y1 - bay_y0
    ledge_w = OUTER_HALF_W - bay_x1
    add_box(bm, (-OUTER_HALF_W + ledge_w * 0.5, bay_cy, cz), (ledge_w, bay_dy, WALL_THICK), MAT_GALV)
    add_box(bm, (OUTER_HALF_W - ledge_w * 0.5, bay_cy, cz), (ledge_w, bay_dy, WALL_THICK), MAT_GALV)

    add_recessed_bay_wall(bm, "ceiling", bay_y0, bay_y1, bay_x0, bay_x1, bay_depth=BAY_RECESS_DEPTH)
    add_open_bar_grate(
        bm,
        "ceiling",
        bay_y0,
        bay_y1,
        bay_x0,
        bay_x1,
        bar_count=6,
        bar_width=0.016,
        bar_thick=0.014,
        cross_bars=2,
    )

    add_pipe_with_clamps(
        bm,
        (-bay_x1 * 0.62, bay_y0 + 0.03, INNER_H + 0.095),
        (-bay_x1 * 0.62, bay_y1 - 0.03, INNER_H + 0.095),
        radius=0.034,
        clamp_count=2,
        segments=6,
        mat_pipe=MAT_RUST,
        mat_clamp=MAT_RUST,
    )
    add_pipe_with_clamps(
        bm,
        (-bay_x1 * 0.20, bay_y0 + 0.03, INNER_H + 0.095),
        (-bay_x1 * 0.20, bay_y1 - 0.03, INNER_H + 0.095),
        radius=0.030,
        clamp_count=2,
        segments=6,
        mat_pipe=MAT_CONDUIT,
        mat_clamp=MAT_RUST,
    )
    add_cable_bundle(
        bm,
        (bay_x1 * 0.45, bay_y0 + 0.03, INNER_H + 0.095),
        (bay_x1 * 0.45, bay_y1 - 0.03, INNER_H + 0.095),
        count=3,
        cable_radius=0.015,
        spread=0.020,
        tie_count=2,
        segments=5,
    )

    chase_top = INNER_H + BAY_RECESS_DEPTH
    hanger_z_mid = INNER_H + 0.115
    hanger_h = chase_top - (INNER_H + 0.05)
    hanger_w = (bay_x1 - bay_x0) * 0.88
    hanger_x = hanger_w * 0.48
    for hy in (MODULE_LEN * 0.30, MODULE_LEN * 0.70):
        add_box(bm, (0.0, hy, INNER_H + 0.055), (hanger_w, 0.024, 0.014), MAT_RUST)
        for hx in (-hanger_x, hanger_x):
            add_box(bm, (hx, hy, hanger_z_mid), (0.016, 0.024, hanger_h), MAT_RUST)

    _add_end_flanges(bm, include_mid=False, light_bolts=4)
    add_corner_angle_irons(bm, 0.0, MODULE_LEN)

    return finalize_and_export(
        bm,
        "vent_straight_ceiling_tubes",
        OUT_DIR / "vent_straight_ceiling_tubes.glb",
        mats,
        collision_hint="primitive_boxes",
    )


def build_straight_lookout_side(mats: list[Any]) -> dict[str, Any]:
    """Build 2.5m duct with an open see-through +X wall cutout and spaced louver bars."""
    bm = new_vent_bmesh()
    _add_floor_slab(bm)
    _add_ceiling_slab(bm)

    # Solid -X wall
    add_box(
        bm,
        (-(INNER_HALF_W + WALL_THICK * 0.5), MODULE_LEN * 0.5, INNER_H * 0.5),
        (WALL_THICK, MODULE_LEN, INNER_H),
        MAT_GALV,
    )

    # +X wall with open viewing cutout (NO outer backing)
    cut_y0 = 0.35
    cut_y1 = MODULE_LEN - 0.35
    cut_z0 = 0.22
    cut_z1 = INNER_H - 0.20
    wx = INNER_HALF_W + WALL_THICK * 0.5

    add_box(bm, (wx, cut_y0 * 0.5, INNER_H * 0.5), (WALL_THICK, cut_y0, INNER_H), MAT_GALV)
    add_box(
        bm,
        (wx, (cut_y1 + MODULE_LEN) * 0.5, INNER_H * 0.5),
        (WALL_THICK, MODULE_LEN - cut_y1, INNER_H),
        MAT_GALV,
    )
    cut_cy = (cut_y0 + cut_y1) * 0.5
    cut_dy = cut_y1 - cut_y0
    add_box(bm, (wx, cut_cy, cut_z0 * 0.5), (WALL_THICK, cut_dy, cut_z0), MAT_GALV)
    add_box(
        bm,
        (wx, cut_cy, (cut_z1 + INNER_H) * 0.5),
        (WALL_THICK, cut_dy, INNER_H - cut_z1),
        MAT_GALV,
    )

    # Open 3D horizontal protective bars + vertical rusted tie-bars across cutout
    add_open_bar_grate(
        bm,
        "right",
        cut_y0,
        cut_y1,
        cut_z0,
        cut_z1,
        bar_count=5,
        bar_width=0.018,
        bar_thick=0.014,
        cross_bars=0,
        mat_idx=MAT_GRATE,
    )
    cut_cz = (cut_z0 + cut_z1) * 0.5
    cut_dz = cut_z1 - cut_z0
    for j in range(2):
        frac_y = (j + 1) / 3.0
        y_bar = cut_y0 + frac_y * cut_dy
        add_box(bm, (INNER_HALF_W + 0.010, y_bar, cut_cz), (0.018, 0.022, cut_dz), MAT_RUST)

    _add_end_flanges(bm, include_mid=False, light_bolts=8)
    add_corner_angle_irons(bm, 0.0, MODULE_LEN)

    return finalize_and_export(
        bm,
        "vent_straight_lookout_side",
        OUT_DIR / "vent_straight_lookout_side.glb",
        mats,
        collision_hint="primitive_boxes",
    )


def build_straight_lookout_floor(mats: list[Any]) -> dict[str, Any]:
    """Build 2.5m duct with an open see-through floor cutout bridged by walkable bar-grating."""
    bm = new_vent_bmesh()
    _add_ceiling_slab(bm)
    _add_side_walls(bm)

    cut_y0 = 0.35
    cut_y1 = MODULE_LEN - 0.35
    cut_x1 = 0.48
    cut_x0 = -cut_x1
    fz = -WALL_THICK * 0.5

    # Solid floor framing around open cutout (NO outer backing)
    add_box(bm, (0.0, cut_y0 * 0.5, fz), (OUTER_HALF_W * 2.0, cut_y0, WALL_THICK), MAT_GALV)
    add_box(
        bm,
        (0.0, (cut_y1 + MODULE_LEN) * 0.5, fz),
        (OUTER_HALF_W * 2.0, MODULE_LEN - cut_y1, WALL_THICK),
        MAT_GALV,
    )
    cut_cy = (cut_y0 + cut_y1) * 0.5
    cut_dy = cut_y1 - cut_y0
    ledge_w = OUTER_HALF_W - cut_x1
    add_box(bm, (-OUTER_HALF_W + ledge_w * 0.5, cut_cy, fz), (ledge_w, cut_dy, WALL_THICK), MAT_GALV)
    add_box(bm, (OUTER_HALF_W - ledge_w * 0.5, cut_cy, fz), (ledge_w, cut_dy, WALL_THICK), MAT_GALV)

    # Walkable open steel bar-grating + heavy rusted cross-bearers
    add_open_bar_grate(
        bm,
        "floor",
        cut_y0,
        cut_y1,
        cut_x0,
        cut_x1,
        bar_count=7,
        bar_width=0.018,
        bar_thick=0.016,
        cross_bars=0,
        mat_idx=MAT_GRATE,
    )
    cut_dx = cut_x1 - cut_x0
    for j in range(3):
        frac_y = (j + 1) / 4.0
        y_bar = cut_y0 + frac_y * cut_dy
        add_box(bm, (0.0, y_bar, -0.022), (cut_dx, 0.024, 0.040), MAT_RUST)

    _add_end_flanges(bm, include_mid=False, light_bolts=8)
    add_corner_angle_irons(bm, 0.0, MODULE_LEN)

    return finalize_and_export(
        bm,
        "vent_straight_lookout_floor",
        OUT_DIR / "vent_straight_lookout_floor.glb",
        mats,
        collision_hint="primitive_boxes",
    )


def main() -> None:
    """Export all 6 straight vent GLBs and merge entries into asset_manifest.json."""
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    mats = load_vent_materials()
    entries = [
        build_straight_clean(mats),
        build_straight_side_pipes(mats),
        build_straight_floor_cables(mats),
        build_straight_ceiling_tubes(mats),
        build_straight_lookout_side(mats),
        build_straight_lookout_floor(mats),
    ]
    manifest_path = update_manifest(entries)
    print(f"[build_straights] Updated manifest: {manifest_path}")
    for entry in entries:
        print(
            f"  - {entry['name']}: tris={entry['tri_count']}, "
            f"uv={entry['uv_layers']}, dims={entry['dimensions_m']}"
        )


if __name__ == "__main__":
    main()
