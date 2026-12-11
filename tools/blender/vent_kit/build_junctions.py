"""Build and export the 5 junction/elbow/ramp GLB modules for the HL2 1.50m vent kit.

Owned by builder-junctions:
1. vent_t_section_pipes.glb — 2.00m main run + 1.50m x 1.50m +X branch at Y=1.00 (exit X=+1.00),
   corner gussets, and recessed utility pipe/cable bay on X=-0.75 behind 3D bar grates.
2. vent_z_section_clean.glb — 2.00m run with +0.50m rise (0.35m flat, 1.30m ramp,
   0.35m flat), entry/exit flanges, and anti-slip floor tread ribs.
3. vent_z_section_pipes.glb — Same 2.00m / +0.50m Z-section with angled side
   recessed pipe & cable bays following the ramp incline behind 3D bar grates.
4. vent_elbow_90.glb — Horizontal 90-deg turn on 2.00m grid (entry Y=0.0,
   bend center (0, 1.00), exit X=+1.00, Y in [0.25, 1.75]), chamfered 45-deg outer corner.
5. vent_elbow_vertical_90.glb — Vertical 90-deg turn on 2.00m grid (entry Y=0.0,
   vertical exit Z_top=2.00 centered at Y=1.00, Y in [0.25, 1.75]).
"""

from __future__ import annotations

import math
import sys
from pathlib import Path
from typing import Any

import bmesh
from mathutils import Euler, Vector

VENT_KIT_DIR: Path = Path(__file__).resolve().parent
if str(VENT_KIT_DIR) not in sys.path:
    sys.path.insert(0, str(VENT_KIT_DIR))

from common_vent import (  # noqa: E402
    BAY_RECESS_DEPTH,
    FLANGE_DEPTH,
    FLANGE_PROUD,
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
    add_cylinder_along,
    add_flange_ring,
    add_open_bar_grate,
    add_pipe_with_clamps,
    add_recessed_bay_wall,
    finalize_and_export,
    load_vent_materials,
    new_vent_bmesh,
    update_manifest,
)

Z_RISE: float = 0.50
Z_ENTRY_LEN: float = 0.35
Z_RAMP_LEN: float = 1.30
Z_EXIT_LEN: float = 0.35
Z_RAMP_PITCH: float = math.atan2(Z_RISE, Z_RAMP_LEN)

HALF_CELL: float = MODULE_LEN * 0.5  # 1.00m grid center/port offset
ELBOW_CHAMFER_LEG: float = 0.55      # 45-deg corner chamfer leg along inner bore walls


def _add_z_flange_ring(
    bm: bmesh.types.BMesh,
    y_pos: float,
    z_offset: float,
    align: str,
) -> None:
    """Add an exterior bolted flange ring shifted vertically by `z_offset`."""
    z_min = OUTER_Z_MIN + z_offset
    z_max = OUTER_Z_MAX + z_offset
    add_flange_ring(
        bm,
        y_pos=y_pos,
        align=align,
        half_w=OUTER_HALF_W,
        z_min=z_min,
        z_max=z_max,
        add_bolts=False,
    )
    if align == "min":
        cy = y_pos + FLANGE_DEPTH * 0.5
    elif align == "max":
        cy = y_pos - FLANGE_DEPTH * 0.5
    else:
        cy = y_pos

    bolt_size = (0.018, FLANGE_DEPTH + 0.014, 0.018)
    bolt_x = INNER_HALF_W * 0.65
    for bx in (-bolt_x, bolt_x):
        add_box(bm, (bx, cy, z_max + FLANGE_PROUD * 0.5), bolt_size, MAT_RUST)
        add_box(bm, (bx, cy, z_min - FLANGE_PROUD * 0.5), bolt_size, MAT_RUST)


def _add_y_flange_ring_compact(
    bm: bmesh.types.BMesh,
    y_pos: float,
    align: str,
) -> None:
    """Add an exterior bolted flange ring along Y with 4 bolts to keep tris lean."""
    _add_z_flange_ring(bm, y_pos=y_pos, z_offset=0.0, align=align)


def _add_x_flange_ring(
    bm: bmesh.types.BMesh,
    x_pos: float,
    y_center: float = HALF_CELL,
    align: str = "max",
) -> None:
    """Add an exterior bolted flange ring on the +X branch/exit port."""
    if align == "max":
        cx = x_pos - FLANGE_DEPTH * 0.5
    elif align == "min":
        cx = x_pos + FLANGE_DEPTH * 0.5
    else:
        cx = x_pos

    total_w = (OUTER_HALF_W + FLANGE_PROUD) * 2.0
    h = OUTER_Z_MAX - OUTER_Z_MIN
    cz = (OUTER_Z_MIN + OUTER_Z_MAX) * 0.5

    add_box(bm, (cx, y_center, OUTER_Z_MAX + FLANGE_PROUD * 0.5), (FLANGE_DEPTH, total_w, FLANGE_PROUD), MAT_GALV)
    add_box(bm, (cx, y_center, OUTER_Z_MIN - FLANGE_PROUD * 0.5), (FLANGE_DEPTH, total_w, FLANGE_PROUD), MAT_GALV)
    add_box(bm, (cx, y_center - OUTER_HALF_W - FLANGE_PROUD * 0.5, cz), (FLANGE_DEPTH, FLANGE_PROUD, h), MAT_GALV)
    add_box(bm, (cx, y_center + OUTER_HALF_W + FLANGE_PROUD * 0.5, cz), (FLANGE_DEPTH, FLANGE_PROUD, h), MAT_GALV)

    bolt_size = (FLANGE_DEPTH + 0.014, 0.018, 0.018)
    bolt_y = INNER_HALF_W * 0.65
    for by_off in (-bolt_y, bolt_y):
        add_box(bm, (cx, y_center + by_off, OUTER_Z_MAX + FLANGE_PROUD * 0.5), bolt_size, MAT_RUST)
        add_box(bm, (cx, y_center + by_off, OUTER_Z_MIN - FLANGE_PROUD * 0.5), bolt_size, MAT_RUST)


def _add_prism_quad_loop(
    bm: bmesh.types.BMesh,
    y_z_pairs: list[tuple[float, float]],
    x0: float,
    x1: float,
    mat_idx: int = MAT_GALV,
) -> None:
    """Create a closed 3D slab extruded along X in [x0, x1] from a (Y, Z) 4+ vertex loop."""
    front_verts = [bm.verts.new((x0, y, z)) for y, z in y_z_pairs]
    back_verts = [bm.verts.new((x1, y, z)) for y, z in y_z_pairs]
    faces: list[bmesh.types.BMFace] = []
    faces.append(bm.faces.new(front_verts))
    faces.append(bm.faces.new(list(reversed(back_verts))))
    n = len(y_z_pairs)
    for i in range(n):
        j = (i + 1) % n
        faces.append(bm.faces.new((front_verts[i], front_verts[j], back_verts[j], back_verts[i])))
    for f in faces:
        f.material_index = mat_idx


def _add_xy_extruded_poly(
    bm: bmesh.types.BMesh,
    xy_pairs: list[tuple[float, float]],
    z0: float,
    z1: float,
    mat_idx: int = MAT_GALV,
) -> None:
    """Create a closed 3D slab extruded along Z in [z0, z1] from an (X, Y) polygon."""
    bot_verts = [bm.verts.new((x, y, z0)) for x, y in xy_pairs]
    top_verts = [bm.verts.new((x, y, z1)) for x, y in xy_pairs]
    faces: list[bmesh.types.BMFace] = []
    faces.append(bm.faces.new(list(reversed(bot_verts))))
    faces.append(bm.faces.new(top_verts))
    n = len(xy_pairs)
    for i in range(n):
        j = (i + 1) % n
        faces.append(bm.faces.new((bot_verts[i], bot_verts[j], top_verts[j], top_verts[i])))
    for f in faces:
        f.material_index = mat_idx


def _z_floor_at(y: float) -> float:
    """Return Z floor height along the Z-section for any Y in [0.0, MODULE_LEN]."""
    if y <= Z_ENTRY_LEN:
        return 0.0
    if y >= Z_ENTRY_LEN + Z_RAMP_LEN:
        return Z_RISE
    return Z_RISE * ((y - Z_ENTRY_LEN) / Z_RAMP_LEN)


def _build_z_shell(bm: bmesh.types.BMesh, skip_ramp_side_bays: bool) -> None:
    """Build the watertight Z-section shell (floor, ceiling, and side walls)."""
    y0 = 0.0
    y1 = Z_ENTRY_LEN
    y2 = Z_ENTRY_LEN + Z_RAMP_LEN
    y3 = MODULE_LEN

    floor_loop = [
        (y0, 0.0),
        (y1, 0.0),
        (y2, Z_RISE),
        (y3, Z_RISE),
        (y3, Z_RISE - WALL_THICK),
        (y2, Z_RISE - WALL_THICK),
        (y1, -WALL_THICK),
        (y0, -WALL_THICK),
    ]
    _add_prism_quad_loop(bm, floor_loop, -OUTER_HALF_W, OUTER_HALF_W, MAT_GALV)

    ceil_loop = [
        (y0, INNER_H),
        (y1, INNER_H),
        (y2, INNER_H + Z_RISE),
        (y3, INNER_H + Z_RISE),
        (y3, INNER_H + Z_RISE + WALL_THICK),
        (y2, INNER_H + Z_RISE + WALL_THICK),
        (y1, INNER_H + WALL_THICK),
        (y0, INNER_H + WALL_THICK),
    ]
    _add_prism_quad_loop(bm, ceil_loop, -OUTER_HALF_W, OUTER_HALF_W, MAT_GALV)

    bay_z_low = 0.22
    bay_z_high = INNER_H - 0.22  # 1.28

    for x0, x1 in ((-OUTER_HALF_W, -INNER_HALF_W), (INNER_HALF_W, OUTER_HALF_W)):
        if not skip_ramp_side_bays:
            wall_loop = [
                (y0, 0.0),
                (y1, 0.0),
                (y2, Z_RISE),
                (y3, Z_RISE),
                (y3, INNER_H + Z_RISE),
                (y2, INNER_H + Z_RISE),
                (y1, INNER_H),
                (y0, INNER_H),
            ]
            _add_prism_quad_loop(bm, wall_loop, x0, x1, MAT_GALV)
        else:
            _add_prism_quad_loop(
                bm,
                [(y0, 0.0), (y1, 0.0), (y1, INNER_H), (y0, INNER_H)],
                x0,
                x1,
                MAT_GALV,
            )
            _add_prism_quad_loop(
                bm,
                [(y2, Z_RISE), (y3, Z_RISE), (y3, INNER_H + Z_RISE), (y2, INNER_H + Z_RISE)],
                x0,
                x1,
                MAT_GALV,
            )
            by0 = y1 + 0.10
            by1 = y2 - 0.10
            zf1 = _z_floor_at(y1)
            zf2 = _z_floor_at(y2)
            zfb0 = _z_floor_at(by0)
            zfb1 = _z_floor_at(by1)

            _add_prism_quad_loop(
                bm,
                [(y1, zf1), (y2, zf2), (y2, zf2 + bay_z_low), (y1, zf1 + bay_z_low)],
                x0,
                x1,
                MAT_GALV,
            )
            _add_prism_quad_loop(
                bm,
                [(y1, zf1 + bay_z_high), (y2, zf2 + bay_z_high), (y2, zf2 + INNER_H), (y1, zf1 + INNER_H)],
                x0,
                x1,
                MAT_GALV,
            )
            _add_prism_quad_loop(
                bm,
                [(y1, zf1 + bay_z_low), (by0, zfb0 + bay_z_low), (by0, zfb0 + bay_z_high), (y1, zf1 + bay_z_high)],
                x0,
                x1,
                MAT_GALV,
            )
            _add_prism_quad_loop(
                bm,
                [(by1, zfb1 + bay_z_low), (y2, zf2 + bay_z_low), (y2, zf2 + bay_z_high), (by1, zfb1 + bay_z_high)],
                x0,
                x1,
                MAT_GALV,
            )


def _add_ramp_treads(bm: bmesh.types.BMesh, tread_count: int = 6) -> None:
    """Add anti-slip floor tread ribs along the 1.30m ramp."""
    rot = (Z_RAMP_PITCH, 0.0, 0.0)
    for i in range(tread_count):
        frac = (i + 0.5) / float(tread_count)
        y = Z_ENTRY_LEN + 0.08 + frac * (Z_RAMP_LEN - 0.16)
        z = _z_floor_at(y) + 0.005
        add_box(bm, (0.0, y, z), (INNER_HALF_W * 1.90, 0.030, 0.010), MAT_GRATE, rot_euler=rot)


def _add_angled_ramp_bays(bm: bmesh.types.BMesh) -> None:
    """Add angled recessed pipe & cable bays on both sides of the Z-section ramp."""
    by0 = Z_ENTRY_LEN + 0.10  # 0.45
    by1 = Z_ENTRY_LEN + Z_RAMP_LEN - 0.10  # 1.55
    mid_y = (by0 + by1) * 0.5  # 1.00
    mid_z_floor = _z_floor_at(mid_y)
    slope_dy = by1 - by0
    slope_dz = _z_floor_at(by1) - _z_floor_at(by0)
    bay_len = math.hypot(slope_dy, slope_dz)
    bay_z_low = 0.22
    bay_z_high = INNER_H - 0.22
    bay_h = (bay_z_high - bay_z_low) * math.cos(Z_RAMP_PITCH)
    rot = (Z_RAMP_PITCH, 0.0, 0.0)
    rot_mat = Euler(rot, "XYZ").to_matrix()

    for side in ("left", "right"):
        sign = -1.0 if side == "left" else 1.0
        plane_x = sign * INNER_HALF_W

        back_x = plane_x + sign * (BAY_RECESS_DEPTH + WALL_THICK * 0.5)
        cheek_x = plane_x + sign * ((BAY_RECESS_DEPTH + WALL_THICK) * 0.5)
        bay_cz = mid_z_floor + INNER_H * 0.5

        add_box(
            bm,
            (back_x, mid_y, bay_cz),
            (WALL_THICK, bay_len + 2.0 * WALL_THICK, bay_h + 2.0 * WALL_THICK),
            MAT_GALV,
            rot_euler=rot,
        )
        for dz_local in (-(bay_h * 0.5 + WALL_THICK * 0.5), bay_h * 0.5 + WALL_THICK * 0.5):
            off = rot_mat @ Vector((0.0, 0.0, dz_local))
            add_box(
                bm,
                (cheek_x, mid_y + off.y, bay_cz + off.z),
                (BAY_RECESS_DEPTH + WALL_THICK, bay_len + 2.0 * WALL_THICK, WALL_THICK),
                MAT_GALV,
                rot_euler=rot,
            )
        for dy_local in (-(bay_len * 0.5 + WALL_THICK * 0.5), bay_len * 0.5 + WALL_THICK * 0.5):
            off = rot_mat @ Vector((0.0, dy_local, 0.0))
            add_box(
                bm,
                (cheek_x, mid_y + off.y, bay_cz + off.z),
                (BAY_RECESS_DEPTH + WALL_THICK, WALL_THICK, bay_h),
                MAT_GALV,
                rot_euler=rot,
            )

        px = plane_x + sign * 0.095
        p_y0 = by0 + 0.04
        p_y1 = by1 - 0.04
        add_pipe_with_clamps(
            bm,
            (px, p_y0, _z_floor_at(p_y0) + 1.04),
            (px, p_y1, _z_floor_at(p_y1) + 1.04),
            radius=0.034,
            clamp_count=1,
            segments=6,
            mat_pipe=MAT_RUST,
            mat_clamp=MAT_RUST,
        )
        add_cylinder_along(
            bm,
            (px, p_y0, _z_floor_at(p_y0) + 0.75),
            (px, p_y1, _z_floor_at(p_y1) + 0.75),
            radius=0.026,
            segments=6,
            mat_idx=MAT_CONDUIT,
        )
        add_cable_bundle(
            bm,
            (px, p_y0, _z_floor_at(p_y0) + 0.46),
            (px, p_y1, _z_floor_at(p_y1) + 0.46),
            count=2,
            cable_radius=0.015,
            spread=0.018,
            tie_count=1,
            segments=6,
            mat_cable=MAT_CABLE,
            mat_tie=MAT_RUST,
        )

        grate_x = plane_x + sign * 0.006
        bar_count = 4
        for i in range(bar_count):
            frac = (i + 0.5) / float(bar_count)
            dz_local = (frac - 0.5) * bay_h
            off = rot_mat @ Vector((0.0, 0.0, dz_local))
            add_box(
                bm,
                (grate_x, mid_y + off.y, bay_cz + off.z),
                (0.012, bay_len, 0.015),
                MAT_GRATE,
                rot_euler=rot,
            )
        add_box(
            bm,
            (grate_x, mid_y, bay_cz),
            (0.014, 0.018, bay_h),
            MAT_GRATE,
            rot_euler=rot,
        )


def build_t_section_pipes(mats: list[Any]) -> dict[str, Any]:
    """Build vent_t_section_pipes.glb at 1.50m x 1.50m x 2.00m with +X branch & bay."""
    bm = new_vent_bmesh()
    y_mid = HALF_CELL  # 1.00
    x_exit = HALF_CELL  # 1.00
    br_y0 = y_mid - INNER_HALF_W  # 0.25
    br_y1 = y_mid + INNER_HALF_W  # 1.75

    # Main run floor & ceiling (Y in [0.0, 2.00], X in [-0.81, +0.81])
    add_box(bm, (0.0, y_mid, -WALL_THICK * 0.5), (OUTER_HALF_W * 2.0, MODULE_LEN, WALL_THICK), MAT_GALV)
    add_box(bm, (0.0, y_mid, INNER_H + WALL_THICK * 0.5), (OUTER_HALF_W * 2.0, MODULE_LEN, WALL_THICK), MAT_GALV)

    # Main run +X wall split around the branch opening Y in [0.25, 1.75]
    rx = INNER_HALF_W + WALL_THICK * 0.5
    add_box(bm, (rx, br_y0 * 0.5, INNER_H * 0.5), (WALL_THICK, br_y0, INNER_H), MAT_GALV)
    add_box(bm, (rx, (br_y1 + MODULE_LEN) * 0.5, INNER_H * 0.5), (WALL_THICK, MODULE_LEN - br_y1, INNER_H), MAT_GALV)

    # Main run -X wall with opening for recessed bay Y in [0.35, 1.65], Z in [0.22, 1.28]
    bay_y0 = 0.35
    bay_y1 = MODULE_LEN - 0.35  # 1.65
    bay_z0 = 0.22
    bay_z1 = INNER_H - 0.22  # 1.28
    lx = -INNER_HALF_W - WALL_THICK * 0.5
    add_box(bm, (lx, y_mid, bay_z0 * 0.5), (WALL_THICK, MODULE_LEN, bay_z0), MAT_GALV)
    add_box(bm, (lx, y_mid, (bay_z1 + INNER_H) * 0.5), (WALL_THICK, MODULE_LEN, INNER_H - bay_z1), MAT_GALV)
    add_box(bm, (lx, bay_y0 * 0.5, INNER_H * 0.5), (WALL_THICK, bay_y0, bay_z1 - bay_z0), MAT_GALV)
    add_box(bm, (lx, (bay_y1 + MODULE_LEN) * 0.5, INNER_H * 0.5), (WALL_THICK, MODULE_LEN - bay_y1, bay_z1 - bay_z0), MAT_GALV)

    # Recessed bay on back wall (X = -0.75) opposite +X branch
    add_recessed_bay_wall(bm, "left", bay_y0, bay_y1, bay_z0, bay_z1)
    add_open_bar_grate(bm, "left", bay_y0, bay_y1, bay_z0, bay_z1, bar_count=5, cross_bars=1)

    px = -INNER_HALF_W - 0.095
    add_pipe_with_clamps(bm, (px, bay_y0 + 0.05, 1.04), (px, bay_y1 - 0.05, 1.04), radius=0.034, clamp_count=2, segments=6)
    add_cylinder_along(bm, (px, bay_y0 + 0.05, 0.75), (px, bay_y1 - 0.05, 0.75), radius=0.026, segments=6, mat_idx=MAT_CONDUIT)
    add_cable_bundle(bm, (px, bay_y0 + 0.05, 0.46), (px, bay_y1 - 0.05, 0.46), count=2, cable_radius=0.015, spread=0.018, tie_count=1, segments=6)

    # +X side branch (centered at Y=1.00, X from +0.75/+0.81 to +1.00)
    bx_len = x_exit - OUTER_HALF_W  # 1.00 - 0.81 = 0.19
    bx_mid = OUTER_HALF_W + bx_len * 0.5
    bf_len = x_exit - INNER_HALF_W  # 0.25
    bf_mid = INNER_HALF_W + bf_len * 0.5
    add_box(bm, (bf_mid, y_mid, -WALL_THICK * 0.5), (bf_len, OUTER_HALF_W * 2.0, WALL_THICK), MAT_GALV)
    add_box(bm, (bf_mid, y_mid, INNER_H + WALL_THICK * 0.5), (bf_len, OUTER_HALF_W * 2.0, WALL_THICK), MAT_GALV)
    add_box(bm, (bx_mid, br_y0 - WALL_THICK * 0.5, INNER_H * 0.5), (bx_len, WALL_THICK, INNER_H), MAT_GALV)
    add_box(bm, (bx_mid, br_y1 + WALL_THICK * 0.5, INNER_H * 0.5), (bx_len, WALL_THICK, INNER_H), MAT_GALV)

    # Corner gussets at T-junction exterior corners (kept inside flange X <= 0.92, Y in [0.08, 1.92])
    for y_corner, y_sign in ((br_y0 - WALL_THICK, -1.0), (br_y1 + WALL_THICK, 1.0)):
        for gz in (0.18, INNER_H - 0.18):
            add_box(
                bm,
                (OUTER_HALF_W + 0.055, y_corner + y_sign * 0.055, gz),
                (0.14, 0.020, 0.06),
                MAT_RUST,
                rot_euler=(0.0, 0.0, y_sign * (math.pi * 0.25)),
            )

    add_corner_angle_irons(bm, 0.08, MODULE_LEN - 0.08, mat_idx=MAT_RUST)

    # Port flanges: Y=0.0, Y=2.00, and X=+1.00
    _add_y_flange_ring_compact(bm, 0.0, align="min")
    _add_y_flange_ring_compact(bm, MODULE_LEN, align="max")
    _add_x_flange_ring(bm, x_exit, y_center=y_mid, align="max")

    return finalize_and_export(
        bm,
        name="vent_t_section_pipes",
        out_glb=OUT_DIR / "vent_t_section_pipes.glb",
        mats=mats,
        bevel_offset=0.0025,
    )


def build_z_section_clean(mats: list[Any]) -> dict[str, Any]:
    """Build vent_z_section_clean.glb at 1.50m x 1.50m x 2.00m (+0.50m rise)."""
    bm = new_vent_bmesh()
    _build_z_shell(bm, skip_ramp_side_bays=False)
    _add_ramp_treads(bm, tread_count=6)
    _add_z_flange_ring(bm, 0.0, 0.0, align="min")
    _add_z_flange_ring(bm, MODULE_LEN, Z_RISE, align="max")

    add_box(bm, (0.0, Z_ENTRY_LEN, INNER_H + WALL_THICK + 0.015), (OUTER_HALF_W * 2.04, 0.04, 0.03), MAT_GALV)
    add_box(bm, (0.0, Z_ENTRY_LEN + Z_RAMP_LEN, INNER_H + Z_RISE + WALL_THICK + 0.015), (OUTER_HALF_W * 2.04, 0.04, 0.03), MAT_GALV)

    return finalize_and_export(
        bm,
        name="vent_z_section_clean",
        out_glb=OUT_DIR / "vent_z_section_clean.glb",
        mats=mats,
        bevel_offset=0.0025,
        collision_hint="ramp_boxes",
    )


def build_z_section_pipes(mats: list[Any]) -> dict[str, Any]:
    """Build vent_z_section_pipes.glb at 1.50m x 1.50m x 2.00m with angled side bays."""
    bm = new_vent_bmesh()
    _build_z_shell(bm, skip_ramp_side_bays=True)
    _add_ramp_treads(bm, tread_count=5)
    _add_angled_ramp_bays(bm)
    _add_z_flange_ring(bm, 0.0, 0.0, align="min")
    _add_z_flange_ring(bm, MODULE_LEN, Z_RISE, align="max")

    return finalize_and_export(
        bm,
        name="vent_z_section_pipes",
        out_glb=OUT_DIR / "vent_z_section_pipes.glb",
        mats=mats,
        bevel_offset=0.0025,
        collision_hint="ramp_boxes",
    )


def build_elbow_90(mats: list[Any]) -> dict[str, Any]:
    """Build vent_elbow_90.glb: 90-deg horizontal turn on 2.00m grid with 45-deg chamfer."""
    bm = new_vent_bmesh()
    y_center = HALF_CELL  # 1.00
    x_exit = HALF_CELL    # 1.00
    y_inner_top = y_center + INNER_HALF_W  # 1.75
    y_outer_top = y_center + OUTER_HALF_W  # 1.81
    y_inner_bot = y_center - INNER_HALF_W  # 0.25
    y_outer_bot = y_center - OUTER_HALF_W  # 0.19

    # Inner 45-deg chamfer endpoints on -X and +Y bore walls (leg = ELBOW_CHAMFER_LEG)
    c_y_inner = y_inner_top - ELBOW_CHAMFER_LEG  # 1.20
    c_x_inner = -INNER_HALF_W + ELBOW_CHAMFER_LEG  # -0.20
    chamfer_c = c_y_inner - (-INNER_HALF_W)  # y - x = 1.95
    chamfer_off = WALL_THICK * math.sqrt(2.0)
    chamfer_y_x0 = -OUTER_HALF_W + chamfer_c + chamfer_off  # ~1.2249
    chamfer_x_y1 = y_outer_top - (chamfer_c + chamfer_off)  # ~-0.2249

    outer_xy = [
        (-OUTER_HALF_W, 0.0),
        (OUTER_HALF_W, 0.0),
        (OUTER_HALF_W, y_outer_bot),
        (x_exit, y_outer_bot),
        (x_exit, y_outer_top),
        (chamfer_x_y1, y_outer_top),
        (-OUTER_HALF_W, chamfer_y_x0),
    ]

    # Floor & ceiling slabs
    _add_xy_extruded_poly(bm, outer_xy, -WALL_THICK, 0.0, MAT_GALV)
    _add_xy_extruded_poly(bm, outer_xy, INNER_H, INNER_H + WALL_THICK, MAT_GALV)

    # Inner L-wall (X=+0.75..+0.81, Y=0.0..0.25 turning to X=0.75..1.00, Y=0.19..0.25)
    inner_wall_xy = [
        (INNER_HALF_W, 0.0),
        (OUTER_HALF_W, 0.0),
        (OUTER_HALF_W, y_outer_bot),
        (x_exit, y_outer_bot),
        (x_exit, y_inner_bot),
        (INNER_HALF_W, y_inner_bot),
    ]
    _add_xy_extruded_poly(bm, inner_wall_xy, 0.0, INNER_H, MAT_GALV)

    # Outer chamfered wall
    outer_wall_xy = [
        (-OUTER_HALF_W, 0.0),
        (-INNER_HALF_W, 0.0),
        (-INNER_HALF_W, c_y_inner),
        (c_x_inner, y_inner_top),
        (x_exit, y_inner_top),
        (x_exit, y_outer_top),
        (chamfer_x_y1, y_outer_top),
        (-OUTER_HALF_W, chamfer_y_x0),
    ]
    _add_xy_extruded_poly(bm, outer_wall_xy, 0.0, INNER_H, MAT_GALV)

    # Subtle corner conduit along interior upper chamfered wall
    c_z = INNER_H - 0.16
    c_p0 = (-INNER_HALF_W + 0.045, c_y_inner - 0.02, c_z)
    c_p1 = (c_x_inner + 0.02, y_inner_top - 0.045, c_z)
    add_pipe_with_clamps(bm, c_p0, c_p1, radius=0.026, clamp_count=2, segments=6, mat_pipe=MAT_CONDUIT, mat_clamp=MAT_RUST)

    # Port flanges at Y=0.0 and X=+1.00 (centered at Y=1.00)
    _add_y_flange_ring_compact(bm, 0.0, align="min")
    _add_x_flange_ring(bm, x_exit, y_center=y_center, align="max")

    return finalize_and_export(
        bm,
        name="vent_elbow_90",
        out_glb=OUT_DIR / "vent_elbow_90.glb",
        mats=mats,
        bevel_offset=0.0025,
        collision_hint="elbow_boxes",
    )


def _add_z_top_flange_ring(
    bm: bmesh.types.BMesh,
    z_pos: float,
    y_center: float,
    align: str = "max",
) -> None:
    """Add an exterior bolted flange ring around a vertical +Z port at `z_pos`."""
    if align == "max":
        cz = z_pos - FLANGE_DEPTH * 0.5
    elif align == "min":
        cz = z_pos + FLANGE_DEPTH * 0.5
    else:
        cz = z_pos

    total_w = (OUTER_HALF_W + FLANGE_PROUD) * 2.0
    add_box(
        bm,
        (0.0, y_center + OUTER_HALF_W + FLANGE_PROUD * 0.5, cz),
        (total_w, FLANGE_PROUD, FLANGE_DEPTH),
        MAT_GALV,
    )
    add_box(
        bm,
        (0.0, y_center - OUTER_HALF_W - FLANGE_PROUD * 0.5, cz),
        (total_w, FLANGE_PROUD, FLANGE_DEPTH),
        MAT_GALV,
    )
    add_box(
        bm,
        (-OUTER_HALF_W - FLANGE_PROUD * 0.5, y_center, cz),
        (FLANGE_PROUD, OUTER_HALF_W * 2.0, FLANGE_DEPTH),
        MAT_GALV,
    )
    add_box(
        bm,
        (OUTER_HALF_W + FLANGE_PROUD * 0.5, y_center, cz),
        (FLANGE_PROUD, OUTER_HALF_W * 2.0, FLANGE_DEPTH),
        MAT_GALV,
    )

    bolt_size = (0.018, 0.018, FLANGE_DEPTH + 0.014)
    bolt_x = INNER_HALF_W * 0.65
    for bx in (-bolt_x, bolt_x):
        add_box(bm, (bx, y_center + OUTER_HALF_W + FLANGE_PROUD * 0.5, cz), bolt_size, MAT_RUST)
        add_box(bm, (bx, y_center - OUTER_HALF_W - FLANGE_PROUD * 0.5, cz), bolt_size, MAT_RUST)


def build_elbow_vertical_90(mats: list[Any]) -> dict[str, Any]:
    """Build vent_elbow_vertical_90.glb: 90-deg turn from horizontal +Y (Godot -Z) to vertical +Z (Godot +Y)."""
    bm = new_vent_bmesh()
    y_center = HALF_CELL  # 1.00
    z_top = MODULE_LEN    # 2.00
    y_back_inner = y_center + INNER_HALF_W  # 1.75
    y_back_outer = y_center + OUTER_HALF_W  # 1.81
    y_front_inner = y_center - INNER_HALF_W  # 0.25
    y_front_outer = y_center - OUTER_HALF_W  # 0.19

    # 45-deg heel chamfer endpoints on floor (Z=0) and back wall (Y=1.75)
    y_chamfer_inner = y_back_inner - ELBOW_CHAMFER_LEG  # 1.20
    z_chamfer_inner = ELBOW_CHAMFER_LEG                 # 0.55
    chamfer_off = WALL_THICK * math.sqrt(2.0)
    chamfer_y_z0 = OUTER_Z_MIN + y_chamfer_inner + chamfer_off    # ~1.2249
    chamfer_z_back = y_back_outer - (y_chamfer_inner + chamfer_off)  # ~0.5251

    # Side walls (X in [-0.81, -0.75] and [0.75, 0.81])
    side_yz = [
        (0.0, OUTER_Z_MIN),
        (chamfer_y_z0, OUTER_Z_MIN),
        (y_back_outer, chamfer_z_back),
        (y_back_outer, z_top),
        (y_front_outer, z_top),
        (y_front_outer, OUTER_Z_MAX),
        (0.0, OUTER_Z_MAX),
    ]
    _add_prism_quad_loop(bm, side_yz, -OUTER_HALF_W, -INNER_HALF_W, MAT_GALV)
    _add_prism_quad_loop(bm, side_yz, INNER_HALF_W, OUTER_HALF_W, MAT_GALV)

    # Inner top/front L-wall (X in [-0.75, +0.75])
    inner_l_yz = [
        (0.0, INNER_H),
        (y_front_inner, INNER_H),
        (y_front_inner, z_top),
        (y_front_outer, z_top),
        (y_front_outer, OUTER_Z_MAX),
        (0.0, OUTER_Z_MAX),
    ]
    _add_prism_quad_loop(bm, inner_l_yz, -INNER_HALF_W, INNER_HALF_W, MAT_GALV)

    # Outer floor + 45-deg chamfered heel + far back wall (X in [-0.75, +0.75])
    outer_yz = [
        (0.0, OUTER_Z_MIN),
        (chamfer_y_z0, OUTER_Z_MIN),
        (y_back_outer, chamfer_z_back),
        (y_back_outer, z_top),
        (y_back_inner, z_top),
        (y_back_inner, z_chamfer_inner),
        (y_chamfer_inner, 0.0),
        (0.0, 0.0),
    ]
    _add_prism_quad_loop(bm, outer_yz, -INNER_HALF_W, INNER_HALF_W, MAT_GALV)

    # Subtle interior corner conduit along the 45-deg chamfered heel wall
    cx = INNER_HALF_W - 0.055
    add_pipe_with_clamps(
        bm,
        (cx, y_chamfer_inner - 0.02, 0.045),
        (cx, y_back_inner - 0.045, z_chamfer_inner + 0.02),
        radius=0.024,
        clamp_count=2,
        segments=6,
        mat_pipe=MAT_CONDUIT,
        mat_clamp=MAT_RUST,
    )

    # Exterior bolted flanges on horizontal entry (Y=0.0) and vertical top exit (Z=2.00)
    _add_y_flange_ring_compact(bm, 0.0, align="min")
    _add_z_top_flange_ring(bm, z_pos=z_top, y_center=y_center, align="max")

    return finalize_and_export(
        bm,
        name="vent_elbow_vertical_90",
        out_glb=OUT_DIR / "vent_elbow_vertical_90.glb",
        mats=mats,
        bevel_offset=0.0025,
        collision_hint="elbow_vertical_boxes",
    )


def main() -> None:
    """Load materials, build requested junction/elbow/ramp GLBs, and update asset_manifest.json."""
    only_target: str | None = None
    if "--only" in sys.argv:
        idx = sys.argv.index("--only")
        if idx + 1 < len(sys.argv):
            only_target = sys.argv[idx + 1]

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    mats = load_vent_materials()
    builders = {
        "t_section_pipes": build_t_section_pipes,
        "z_section_clean": build_z_section_clean,
        "z_section_pipes": build_z_section_pipes,
        "elbow_90": build_elbow_90,
        "elbow_vertical_90": build_elbow_vertical_90,
    }
    if only_target is not None:
        if only_target not in builders:
            raise ValueError(f"Unknown --only target {only_target!r}; choose from {list(builders)}")
        entries = [builders[only_target](mats)]
    else:
        entries = [fn(mats) for fn in builders.values()]

    manifest_path = update_manifest(entries)
    for entry in entries:
        print(
            f"[vent_kit] {entry['name']}: tris={entry['tri_count']}, "
            f"uvs={entry['uv_layers']}, dims_m={entry['dimensions_m']}"
        )
    print(f"[vent_kit] Manifest updated: {manifest_path}")


if __name__ == "__main__":
    main()
