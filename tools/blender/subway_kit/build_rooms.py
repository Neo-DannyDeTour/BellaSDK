"""Procedural Post-Soviet Industrial Gothic metro room & corridor kit builder (Blender 5.3)."""

from __future__ import annotations

from pathlib import Path
import sys
import bpy
import bmesh
from mathutils import Matrix, Vector

SCRIPT_DIR: Path = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

from subway_common import (  # noqa: E402
    CORRIDOR_W,
    FLOOR_H,
    SERVICE_DOOR_H,
    SERVICE_DOOR_W,
    bevel_sharp_edges,
    finalize_and_export,
    get_mat,
    reset_scene,
    set_smooth_by_angle,
)

CATEGORY: str = "rooms"
LAYER_ENV: str = "Layer 1 Environment"
COLLISION_CONCAVE: str = "ConcavePolygonShape3D"


def _add_box(
    bm: bmesh.types.BMesh,
    x0: float,
    x1: float,
    y0: float,
    y1: float,
    z0: float,
    z1: float,
    mat_idx: int = 0,
) -> None:
    """Append an axis-aligned box [x0,x1] x [y0,y1] x [z0,z1] to bm with material_index."""
    cx = 0.5 * (x0 + x1)
    cy = 0.5 * (y0 + y1)
    cz = 0.5 * (z0 + z1)
    sx = abs(x1 - x0)
    sy = abs(y1 - y0)
    sz = abs(z1 - z0)
    if sx <= 1e-6 or sy <= 1e-6 or sz <= 1e-6:
        return
    mat = Matrix.Translation((cx, cy, cz)) @ Matrix.Diagonal((sx, sy, sz, 1.0))
    ret = bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
    verts = ret["verts"]
    vert_set = set(verts)
    for face in bm.faces:
        if all(v in vert_set for v in face.verts):
            face.material_index = mat_idx


def _add_corbel(
    bm: bmesh.types.BMesh,
    x0: float,
    x1: float,
    y0: float,
    y1: float,
    z0: float,
    z1: float,
    taper_axis: str,
    taper_dir: int,
    mat_idx: int = 0,
) -> None:
    """Add a triangular/chamfered Gothic haunch bracket tapering toward z0."""
    # Start from a box and collapse the bottom inner edge to form a 45-deg haunch.
    cx = 0.5 * (x0 + x1)
    cy = 0.5 * (y0 + y1)
    cz = 0.5 * (z0 + z1)
    sx = abs(x1 - x0)
    sy = abs(y1 - y0)
    sz = abs(z1 - z0)
    mat = Matrix.Translation((cx, cy, cz)) @ Matrix.Diagonal((sx, sy, sz, 1.0))
    ret = bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
    verts = ret["verts"]
    vert_set = set(verts)

    # Move the bottom verts on the protruding side inward to the wall face to form a wedge.
    for v in verts:
        if v.co.z < cz:
            if taper_axis == "x":
                if (taper_dir > 0 and v.co.x > cx) or (taper_dir < 0 and v.co.x < cx):
                    v.co.x = x0 if taper_dir > 0 else x1
            elif taper_axis == "y":
                if (taper_dir > 0 and v.co.y > cy) or (taper_dir < 0 and v.co.y < cy):
                    v.co.y = y0 if taper_dir > 0 else y1

    bmesh.ops.remove_doubles(bm, verts=verts, dist=1e-4)
    for face in bm.faces:
        if all(v in vert_set for v in face.verts):
            face.material_index = mat_idx


def _bm_to_obj(
    name: str,
    bm: bmesh.types.BMesh,
    materials: list[bpy.types.Material],
    bevel_offset: float = 0.005,
    smooth_angle: float = 38.0,
) -> bpy.types.Object:
    """Finalize bmesh (recalc normals, optional bevel, smooth) into a scene Mesh object."""
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if bevel_offset > 0.0:
        bevel_sharp_edges(bm, offset=bevel_offset, angle_deg=35.0)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()

    for m in materials:
        mesh.materials.append(m)

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    set_smooth_by_angle(obj, angle_deg=smooth_angle)
    return obj


def _add_wall_segment_with_wainscot(
    bm: bmesh.types.BMesh,
    x0: float,
    x1: float,
    y0: float,
    y1: float,
    wainscot_h: float,
    ceil_z0: float,
    mat_tile: int,
    mat_upper: int,
    mat_trim: int,
) -> None:
    """Build a wall segment split into tiled wainscot, trim band, and upper stained concrete."""
    _add_box(bm, x0, x1, y0, y1, 0.0, wainscot_h, mat_idx=mat_tile)
    _add_box(bm, x0, x1, y0, y1, wainscot_h, wainscot_h + 0.05, mat_idx=mat_trim)
    _add_box(bm, x0, x1, y0, y1, wainscot_h + 0.05, ceil_z0, mat_idx=mat_upper)


def _add_doorway_wall_y(
    bm: bmesh.types.BMesh,
    x_min: float,
    x_max: float,
    y0: float,
    y1: float,
    door_cx: float,
    door_w: float,
    door_h: float,
    wainscot_h: float,
    ceil_z0: float,
    mat_tile: int,
    mat_upper: int,
    mat_trim: int,
    mat_steel: int,
) -> None:
    """Build a wall along X (thickness y0..y1) with a centered SERVICE_DOOR cutout and steel frame."""
    dx0 = door_cx - 0.5 * door_w
    dx1 = door_cx + 0.5 * door_w
    _add_wall_segment_with_wainscot(
        bm, x_min, dx0, y0, y1, wainscot_h, ceil_z0, mat_tile, mat_upper, mat_trim
    )
    _add_wall_segment_with_wainscot(
        bm, dx1, x_max, y0, y1, wainscot_h, ceil_z0, mat_tile, mat_upper, mat_trim
    )
    # Header above doorway
    _add_box(bm, dx0, dx1, y0, y1, door_h, ceil_z0, mat_idx=mat_upper)

    # Rusted steel doorframe jambs, lintel, and threshold plate (flush on outer y0)
    frame_t = 0.04
    _add_box(bm, dx0 - frame_t, dx0, y0, y1 + 0.015, 0.0, door_h + frame_t, mat_steel)
    _add_box(bm, dx1, dx1 + frame_t, y0, y1 + 0.015, 0.0, door_h + frame_t, mat_steel)
    _add_box(bm, dx0, dx1, y0, y1 + 0.015, door_h, door_h + frame_t, mat_steel)
    _add_box(bm, dx0, dx1, y0, y1 + 0.01, -0.01, 0.008, mat_steel)


# ---------------------------------------------------------------------------
# 1. corridor_straight_6m (2.4 x 6.0 x 3.5m, cap 1500 tris)
# ---------------------------------------------------------------------------
def build_corridor_straight_6m() -> Path:
    """Build 2.4x6.0x3.5m straight metro corridor with tiled wainscot & Gothic ceiling ribs."""
    reset_scene()
    mats = [
        get_mat("floor_slab"),       # 0
        get_mat("wall_tile"),        # 1
        get_mat("concrete_stained"), # 2
        get_mat("concrete_rough"),   # 3
    ]
    bm = bmesh.new()

    hw = 0.5 * CORRIDOR_W  # 1.2m
    wall_t = 0.20
    in_x = hw - wall_t     # 1.0m
    hl = 3.0               # 6.0m total Y
    slab_b = -0.15
    ceil_z0 = 3.20
    ceil_z1 = FLOOR_H - 0.15  # 3.35m -> total Z = 3.50m
    wain_h = 1.35

    # Floor & ceiling slabs
    _add_box(bm, -hw, hw, -hl, hl, slab_b, 0.0, mat_idx=0)
    _add_box(bm, -hw, hw, -hl, hl, ceil_z0, ceil_z1, mat_idx=3)

    # Side walls
    _add_wall_segment_with_wainscot(bm, -hw, -in_x, -hl, hl, wain_h, ceil_z0, 1, 2, 3)
    _add_wall_segment_with_wainscot(bm, in_x, hw, -hl, hl, wain_h, ceil_z0, 1, 2, 3)

    # Gothic pilasters + ceiling ribs + haunch brackets at Y = -2.0, 0.0, +2.0
    rib_ys = (-2.0, 0.0, 2.0)
    rib_half = 0.11
    pil_d = 0.07
    beam_drop = 0.24
    for ry in rib_ys:
        _add_box(bm, -in_x, in_x, ry - rib_half, ry + rib_half, ceil_z0 - beam_drop, ceil_z0, 3)
        # Left & right pilasters
        _add_box(bm, -in_x, -in_x + pil_d, ry - rib_half, ry + rib_half, 0.0, ceil_z0 - beam_drop, 3)
        _add_box(bm, in_x - pil_d, in_x, ry - rib_half, ry + rib_half, 0.0, ceil_z0 - beam_drop, 3)
        # Haunch brackets
        _add_corbel(
            bm, -in_x + pil_d, -in_x + pil_d + 0.22,
            ry - rib_half + 0.02, ry + rib_half - 0.02,
            ceil_z0 - beam_drop - 0.24, ceil_z0 - beam_drop,
            taper_axis="x", taper_dir=1, mat_idx=3,
        )
        _add_corbel(
            bm, in_x - pil_d - 0.22, in_x - pil_d,
            ry - rib_half + 0.02, ry + rib_half - 0.02,
            ceil_z0 - beam_drop - 0.24, ceil_z0 - beam_drop,
            taper_axis="x", taper_dir=-1, mat_idx=3,
        )

    obj = _bm_to_obj("corridor_straight_6m", bm, mats, bevel_offset=0.0)
    return finalize_and_export(
        [obj], CATEGORY, "corridor_straight_6m", 1500, COLLISION_CONCAVE, LAYER_ENV
    )


# ---------------------------------------------------------------------------
# 2. corridor_corner_90 (2.4 x 2.4 x 3.5m, cap 1500 tris)
# ---------------------------------------------------------------------------
def build_corridor_corner_90() -> Path:
    """Build 2.4x2.4x3.5m 90-degree corridor elbow (open -Y and +X) matching straight profile."""
    reset_scene()
    mats = [
        get_mat("floor_slab"),       # 0
        get_mat("wall_tile"),        # 1
        get_mat("concrete_stained"), # 2
        get_mat("concrete_rough"),   # 3
    ]
    bm = bmesh.new()

    hw = 0.5 * CORRIDOR_W  # 1.2m
    wall_t = 0.20
    in_c = hw - wall_t     # 1.0m
    slab_b = -0.15
    ceil_z0 = 3.20
    ceil_z1 = FLOOR_H - 0.15  # 3.35m
    wain_h = 1.35

    # Floor & ceiling slabs
    _add_box(bm, -hw, hw, -hw, hw, slab_b, 0.0, mat_idx=0)
    _add_box(bm, -hw, hw, -hw, hw, ceil_z0, ceil_z1, mat_idx=3)

    # Outer -X wall (full Y) and +Y wall (from -in_c to +hw)
    _add_wall_segment_with_wainscot(bm, -hw, -in_c, -hw, hw, wain_h, ceil_z0, 1, 2, 3)
    _add_wall_segment_with_wainscot(bm, -in_c, hw, in_c, hw, wain_h, ceil_z0, 1, 2, 3)

    # Inner corner pier at (+in_c..+hw, -hw..-in_c)
    _add_wall_segment_with_wainscot(bm, in_c, hw, -hw, -in_c, wain_h, ceil_z0, 1, 2, 3)

    # Corner pilaster at (-in_c, +in_c)
    _add_box(bm, -in_c, -in_c + 0.16, in_c - 0.16, in_c, 0.0, ceil_z0, 3)

    # Portal ceiling beams at -Y and +X openings + inner cross rib
    beam_drop = 0.24
    _add_box(bm, -in_c, in_c, -hw, -hw + 0.18, ceil_z0 - beam_drop, ceil_z0, 3)
    _add_box(bm, hw - 0.18, hw, -in_c, in_c, ceil_z0 - beam_drop, ceil_z0, 3)
    # Cross beams meeting at center
    _add_box(bm, -in_c, in_c, -0.10, 0.10, ceil_z0 - beam_drop, ceil_z0, 3)
    _add_box(bm, -0.10, 0.10, -in_c, in_c, ceil_z0 - beam_drop, ceil_z0, 3)

    # Haunch brackets at -X and +Y walls
    _add_corbel(
        bm, -in_c, -in_c + 0.22, -0.09, 0.09,
        ceil_z0 - beam_drop - 0.22, ceil_z0 - beam_drop,
        taper_axis="x", taper_dir=1, mat_idx=3,
    )
    _add_corbel(
        bm, -0.09, 0.09, in_c - 0.22, in_c,
        ceil_z0 - beam_drop - 0.22, ceil_z0 - beam_drop,
        taper_axis="y", taper_dir=-1, mat_idx=3,
    )

    obj = _bm_to_obj("corridor_corner_90", bm, mats, bevel_offset=0.0)
    return finalize_and_export(
        [obj], CATEGORY, "corridor_corner_90", 1500, COLLISION_CONCAVE, LAYER_ENV
    )


# ---------------------------------------------------------------------------
# 3. corridor_t_junction (6.0 x 4.2 x 3.5m, cap 2000 tris)
# ---------------------------------------------------------------------------
def build_corridor_t_junction() -> Path:
    """Build 6.0x4.2x3.5m T-junction (main run along X at Y in [-0.3, 2.1], stem to -Y)."""
    reset_scene()
    mats = [
        get_mat("floor_slab"),       # 0
        get_mat("wall_tile"),        # 1
        get_mat("concrete_stained"), # 2
        get_mat("concrete_rough"),   # 3
    ]
    bm = bmesh.new()

    hx = 3.0               # 6.0m X
    hy = 2.1               # 4.2m Y
    wall_t = 0.20
    main_y0 = -0.3         # 2.4m wide main X-corridor: Y in [-0.3, +2.1]
    main_y1 = hy
    stem_hw = 0.5 * CORRIDOR_W  # 1.2m -> stem X in [-1.2, +1.2], Y in [-2.1, -0.3]
    slab_b = -0.15
    ceil_z0 = 3.20
    ceil_z1 = FLOOR_H - 0.15  # 3.35m
    wain_h = 1.35
    beam_drop = 0.24

    # Floor slabs (T-shape: main bar + stem)
    _add_box(bm, -hx, hx, main_y0, main_y1, slab_b, 0.0, mat_idx=0)
    _add_box(bm, -stem_hw, stem_hw, -hy, main_y0, slab_b, 0.0, mat_idx=0)

    # Ceiling slabs (T-shape)
    _add_box(bm, -hx, hx, main_y0, main_y1, ceil_z0, ceil_z1, mat_idx=3)
    _add_box(bm, -stem_hw, stem_hw, -hy, main_y0, ceil_z0, ceil_z1, mat_idx=3)

    # Back +Y wall (full X)
    _add_wall_segment_with_wainscot(
        bm, -hx, hx, main_y1 - wall_t, main_y1, wain_h, ceil_z0, 1, 2, 3
    )
    # Front -Y walls of main bar (left & right of stem)
    _add_wall_segment_with_wainscot(
        bm, -hx, -stem_hw, main_y0, main_y0 + wall_t, wain_h, ceil_z0, 1, 2, 3
    )
    _add_wall_segment_with_wainscot(
        bm, stem_hw, hx, main_y0, main_y0 + wall_t, wain_h, ceil_z0, 1, 2, 3
    )
    # Stem side walls
    _add_wall_segment_with_wainscot(
        bm, -stem_hw, -stem_hw + wall_t, -hy, main_y0, wain_h, ceil_z0, 1, 2, 3
    )
    _add_wall_segment_with_wainscot(
        bm, stem_hw - wall_t, stem_hw, -hy, main_y0, wain_h, ceil_z0, 1, 2, 3
    )

    # Ceiling ribs & pilasters along main run (X = -2.0, -1.1, +1.1, +2.0)
    for rx in (-2.0, -1.1, 1.1, 2.0):
        _add_box(bm, rx - 0.11, rx + 0.11, main_y0 + wall_t, main_y1 - wall_t, ceil_z0 - beam_drop, ceil_z0, 3)
        # Pilaster on back wall
        _add_box(bm, rx - 0.11, rx + 0.11, main_y1 - wall_t - 0.07, main_y1 - wall_t, 0.0, ceil_z0 - beam_drop, 3)
        _add_corbel(
            bm, rx - 0.09, rx + 0.09,
            main_y1 - wall_t - 0.28, main_y1 - wall_t - 0.07,
            ceil_z0 - beam_drop - 0.22, ceil_z0 - beam_drop,
            taper_axis="y", taper_dir=-1, mat_idx=3,
        )
    # Stem portal rib at Y = -0.3 + wall_t and Y = -1.6
    for ry in (-0.2, -1.6):
        _add_box(
            bm, -stem_hw + wall_t, stem_hw - wall_t,
            ry - 0.10, ry + 0.10, ceil_z0 - beam_drop, ceil_z0, 3,
        )

    obj = _bm_to_obj("corridor_t_junction", bm, mats, bevel_offset=0.0)
    return finalize_and_export(
        [obj], CATEGORY, "corridor_t_junction", 2000, COLLISION_CONCAVE, LAYER_ENV
    )


# ---------------------------------------------------------------------------
# 4. utility_room_6x6 (6.0 x 6.0 x 3.5m, cap 2200 tris)
# ---------------------------------------------------------------------------
def build_utility_room_6x6() -> Path:
    """Build 6.0x6.0x3.5m modular service room with 1.1x2.1m doorway cutout + pilasters."""
    reset_scene()
    mats = [
        get_mat("floor_slab"),       # 0
        get_mat("wall_tile"),        # 1
        get_mat("concrete_stained"), # 2
        get_mat("concrete_rough"),   # 3
        get_mat("rusted_steel"),     # 4
    ]
    bm = bmesh.new()

    hs = 3.0               # 6.0m x 6.0m
    wall_t = 0.22
    in_s = hs - wall_t     # 2.78m
    slab_b = -0.15
    ceil_z0 = 3.20
    ceil_z1 = FLOOR_H - 0.15  # 3.35m
    wain_h = 1.35
    beam_drop = 0.28

    # Floor & ceiling
    _add_box(bm, -hs, hs, -hs, hs, slab_b, 0.0, mat_idx=0)
    _add_box(bm, -hs, hs, -hs, hs, ceil_z0, ceil_z1, mat_idx=3)

    # -Y wall with 1.1 x 2.1m doorway cutout centered at X=0
    _add_doorway_wall_y(
        bm, -hs, hs, -hs, -in_s, 0.0, SERVICE_DOOR_W, SERVICE_DOOR_H,
        wain_h, ceil_z0, 1, 2, 3, 4,
    )
    # +Y, -X, +X solid walls
    _add_wall_segment_with_wainscot(bm, -hs, hs, in_s, hs, wain_h, ceil_z0, 1, 2, 3)
    _add_wall_segment_with_wainscot(bm, -hs, -in_s, -in_s, in_s, wain_h, ceil_z0, 1, 2, 3)
    _add_wall_segment_with_wainscot(bm, in_s, hs, -in_s, in_s, wain_h, ceil_z0, 1, 2, 3)

    # Corner & mid-wall pilasters + ceiling girder grid
    pil_w = 0.24
    pil_d = 0.12
    for px in (-1.6, 1.6):
        # Ceiling girders along Y
        _add_box(bm, px - 0.12, px + 0.12, -in_s, in_s, ceil_z0 - beam_drop, ceil_z0, 3)
        # Pilasters on -Y and +Y walls
        _add_box(bm, px - 0.5 * pil_w, px + 0.5 * pil_w, -in_s, -in_s + pil_d, 0.0, ceil_z0 - beam_drop, 3)
        _add_box(bm, px - 0.5 * pil_w, px + 0.5 * pil_w, in_s - pil_d, in_s, 0.0, ceil_z0 - beam_drop, 3)
        _add_corbel(
            bm, px - 0.10, px + 0.10, -in_s + pil_d, -in_s + pil_d + 0.26,
            ceil_z0 - beam_drop - 0.26, ceil_z0 - beam_drop,
            taper_axis="y", taper_dir=1, mat_idx=3,
        )
        _add_corbel(
            bm, px - 0.10, px + 0.10, in_s - pil_d - 0.26, in_s - pil_d,
            ceil_z0 - beam_drop - 0.26, ceil_z0 - beam_drop,
            taper_axis="y", taper_dir=-1, mat_idx=3,
        )

    for py in (-1.6, 1.6):
        # Ceiling cross-girders along X
        _add_box(bm, -in_s, in_s, py - 0.12, py + 0.12, ceil_z0 - beam_drop, ceil_z0, 3)
        # Pilasters on -X and +X walls
        _add_box(bm, -in_s, -in_s + pil_d, py - 0.5 * pil_w, py + 0.5 * pil_w, 0.0, ceil_z0 - beam_drop, 3)
        _add_box(bm, in_s - pil_d, in_s, py - 0.5 * pil_w, py + 0.5 * pil_w, 0.0, ceil_z0 - beam_drop, 3)

    obj = _bm_to_obj("utility_room_6x6", bm, mats, bevel_offset=0.004)
    return finalize_and_export(
        [obj], CATEGORY, "utility_room_6x6", 2200, COLLISION_CONCAVE, LAYER_ENV
    )


# ---------------------------------------------------------------------------
# 5. pump_station_hall_10x12 (10.0 x 12.0 x 7.0m, cap 3500 tris)
# ---------------------------------------------------------------------------
def build_pump_station_hall_10x12() -> Path:
    """Build 10x12x7m double-height wet masonry pump chamber with sunken sump & gantry ledges."""
    reset_scene()
    mats = [
        get_mat("floor_slab"),       # 0
        get_mat("wet_masonry"),      # 1
        get_mat("concrete_stained"), # 2
        get_mat("concrete_rough"),   # 3
        get_mat("rusted_steel"),     # 4
    ]
    bm = bmesh.new()

    hx = 5.0               # 10.0m X
    hy = 6.0               # 12.0m Y
    wall_t = 0.30
    in_x = hx - wall_t     # 4.7m
    in_y = hy - wall_t     # 5.7m

    sump_hx = 2.4          # 4.8m wide sunken sump
    sump_hy = 3.8          # 7.6m long sunken sump
    sump_z = -0.50         # sump floor surface
    sump_slab_b = -0.65    # total Z = 6.35 - (-0.65) = 7.00m
    ceil_z0 = 6.10
    ceil_z1 = 6.35

    # Walkway floor slabs around sunken sump (Z = -0.15 .. 0.0)
    _add_box(bm, -hx, hx, -hy, -sump_hy, -0.15, 0.0, mat_idx=0)
    _add_box(bm, -hx, hx, sump_hy, hy, -0.15, 0.0, mat_idx=0)
    _add_box(bm, -hx, -sump_hx, -sump_hy, sump_hy, -0.15, 0.0, mat_idx=0)
    _add_box(bm, sump_hx, hx, -sump_hy, sump_hy, -0.15, 0.0, mat_idx=0)

    # Sunken sump floor & perimeter retaining walls
    _add_box(bm, -sump_hx - 0.15, sump_hx + 0.15, -sump_hy - 0.15, sump_hy + 0.15, sump_slab_b, sump_z, 0)
    _add_box(bm, -sump_hx - 0.15, -sump_hx, -sump_hy, sump_hy, sump_z, 0.0, 1)
    _add_box(bm, sump_hx, sump_hx + 0.15, -sump_hy, sump_hy, sump_z, 0.0, 1)
    _add_box(bm, -sump_hx - 0.15, sump_hx + 0.15, -sump_hy - 0.15, -sump_hy, sump_z, 0.0, 1)
    _add_box(bm, -sump_hx - 0.15, sump_hx + 0.15, sump_hy, sump_hy + 0.15, sump_z, 0.0, 1)
    # Rusted steel sump curb trim
    _add_box(bm, -sump_hx - 0.04, sump_hx + 0.04, -sump_hy - 0.04, -sump_hy, 0.0, 0.04, 4)
    _add_box(bm, -sump_hx - 0.04, sump_hx + 0.04, sump_hy, sump_hy + 0.04, 0.0, 0.04, 4)

    # Ceiling slab
    _add_box(bm, -hx, hx, -hy, hy, ceil_z0, ceil_z1, mat_idx=3)

    # Outer walls: wet masonry lower (0..3.5m), stained concrete upper (3.5..6.1m)
    _add_doorway_wall_y(
        bm, -hx, hx, -hy, -in_y, 0.0, SERVICE_DOOR_W, SERVICE_DOOR_H,
        FLOOR_H, ceil_z0, 1, 2, 3, 4,
    )
    _add_wall_segment_with_wainscot(bm, -hx, hx, in_y, hy, FLOOR_H, ceil_z0, 1, 2, 3)
    _add_wall_segment_with_wainscot(bm, -hx, -in_x, -in_y, in_y, FLOOR_H, ceil_z0, 1, 2, 3)
    _add_wall_segment_with_wainscot(bm, in_x, hx, -in_y, in_y, FLOOR_H, ceil_z0, 1, 2, 3)

    # Cantilevered gantry ledges along -X and +X at Z = FLOOR_H (3.5m)
    gantry_w = 0.85
    gantry_z0 = FLOOR_H - 0.18
    gantry_z1 = FLOOR_H
    _add_box(bm, -in_x, -in_x + gantry_w, -in_y, in_y, gantry_z0, gantry_z1, 3)
    _add_box(bm, in_x - gantry_w, in_x, -in_y, in_y, gantry_z0, gantry_z1, 3)
    # Rusted steel gantry edge I-beam trim & safety toe-kick
    _add_box(bm, -in_x + gantry_w - 0.05, -in_x + gantry_w + 0.02, -in_y, in_y, gantry_z0 - 0.04, gantry_z1 + 0.06, 4)
    _add_box(bm, in_x - gantry_w - 0.02, in_x - gantry_w + 0.05, -in_y, in_y, gantry_z0 - 0.04, gantry_z1 + 0.06, 4)

    # Heavy Gothic pilasters, gantry corbels, and double-height ceiling trusses at Y = -4, -1.33, +1.33, +4
    beam_drop = 0.40
    for ry in (-4.0, -1.35, 1.35, 4.0):
        # Overhead concrete truss beam
        _add_box(bm, -in_x, in_x, ry - 0.16, ry + 0.16, ceil_z0 - beam_drop, ceil_z0, 3)
        # Wall pilasters
        _add_box(bm, -in_x, -in_x + 0.20, ry - 0.18, ry + 0.18, 0.0, ceil_z0 - beam_drop, 3)
        _add_box(bm, in_x - 0.20, in_x, ry - 0.18, ry + 0.18, 0.0, ceil_z0 - beam_drop, 3)
        # Gantry support corbels under Z = 3.32
        _add_corbel(
            bm, -in_x + 0.20, -in_x + gantry_w - 0.05,
            ry - 0.12, ry + 0.12,
            gantry_z0 - 0.55, gantry_z0,
            taper_axis="x", taper_dir=1, mat_idx=3,
        )
        _add_corbel(
            bm, in_x - gantry_w + 0.05, in_x - 0.20,
            ry - 0.12, ry + 0.12,
            gantry_z0 - 0.55, gantry_z0,
            taper_axis="x", taper_dir=-1, mat_idx=3,
        )
        # Ceiling haunch brackets
        _add_corbel(
            bm, -in_x + 0.20, -in_x + 0.70,
            ry - 0.14, ry + 0.14,
            ceil_z0 - beam_drop - 0.50, ceil_z0 - beam_drop,
            taper_axis="x", taper_dir=1, mat_idx=3,
        )
        _add_corbel(
            bm, in_x - 0.70, in_x - 0.20,
            ry - 0.14, ry + 0.14,
            ceil_z0 - beam_drop - 0.50, ceil_z0 - beam_drop,
            taper_axis="x", taper_dir=-1, mat_idx=3,
        )

    obj = _bm_to_obj("pump_station_hall_10x12", bm, mats, bevel_offset=0.0)
    return finalize_and_export(
        [obj], CATEGORY, "pump_station_hall_10x12", 3500, COLLISION_CONCAVE, LAYER_ENV
    )


def main() -> None:
    """Build and export all 5 modular room & corridor pieces."""
    build_corridor_straight_6m()
    build_corridor_corner_90()
    build_corridor_t_junction()
    build_utility_room_6x6()
    build_pump_station_hall_10x12()


if __name__ == "__main__":
    main()
