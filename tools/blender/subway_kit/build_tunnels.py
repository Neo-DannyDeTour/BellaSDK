"""Clean-room procedural Blender 5.3 builder for the Subway Tunnels modular kit."""

from __future__ import annotations

import math
from pathlib import Path
import sys
import bmesh
import bpy
from mathutils import Vector

KIT_DIR: Path = Path(__file__).resolve().parent
if str(KIT_DIR) not in sys.path:
    sys.path.insert(0, str(KIT_DIR))

from subway_common import (  # noqa: E402
    BIG_ARCH_HEIGHT,
    BIG_ARCH_LEN,
    BIG_ARCH_WIDTH,
    MAIN_BORE_HEIGHT,
    MAIN_BORE_INNER_RADIUS,
    MAIN_BORE_LEN,
    MAIN_BORE_WIDTH,
    RAIL_GAUGE,
    SMALL_TUNNEL_H,
    SMALL_TUNNEL_W,
    VSH_H,
    VSH_SIZE,
    bevel_sharp_edges,
    finalize_and_export,
    get_mat,
    reset_scene,
    set_smooth_by_angle,
)

LAYER_ENV: str = "Layer 1 Environment"
COLL_CONCAVE: str = "ConcavePolygonShape3D"
COLL_BOX: str = "BoxShape3D"


def _make_obj(
    name: str,
    bm: bmesh.types.BMesh,
    mat: bpy.types.Material,
    bevel_offset: float = 0.0,
    smooth_angle: float = 38.0,
) -> bpy.types.Object:
    """Finalize a BMesh into a scene object with material, normals, and EdgeSplit."""
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if bevel_offset > 0.0:
        bevel_sharp_edges(bm, offset=bevel_offset, angle_deg=35.0)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(mat)
    set_smooth_by_angle(obj, angle_deg=smooth_angle)
    return obj


def _add_box(
    bm: bmesh.types.BMesh,
    center: tuple[float, float, float],
    size: tuple[float, float, float],
) -> None:
    """Append an axis-aligned box to an existing BMesh."""
    ret = bmesh.ops.create_cube(bm, size=1.0)
    verts = ret["verts"]
    sx, sy, sz = size
    cx, cy, cz = center
    for v in verts:
        v.co.x = v.co.x * sx + cx
        v.co.y = v.co.y * sy + cy
        v.co.z = v.co.z * sz + cz


def _add_transformed_box(
    bm: bmesh.types.BMesh,
    origin: Vector,
    right: Vector,
    forward: Vector,
    up: Vector,
    local_center: tuple[float, float, float],
    size: tuple[float, float, float],
) -> None:
    """Append a box oriented in a local (right, forward, up) frame."""
    ret = bmesh.ops.create_cube(bm, size=1.0)
    sx, sy, sz = size
    lx, ly, lz = local_center
    for v in ret["verts"]:
        px = v.co.x * sx + lx
        py = v.co.y * sy + ly
        pz = v.co.z * sz + lz
        v.co = origin + right * px + forward * py + up * pz


def _arch_profile_pairs(
    outer_w: float,
    outer_h: float,
    inner_r: float,
    spring_z: float,
    arch_segs: int = 16,
) -> tuple[list[tuple[float, float]], list[tuple[float, float]]]:
    """Build paired (outer, inner) 2D horseshoe arch points from left floor to right floor."""
    outer_r = outer_w * 0.5
    outer_spring_z = outer_h - outer_r
    outer: list[tuple[float, float]] = [(-outer_r, 0.0)]
    inner: list[tuple[float, float]] = [(-inner_r, 0.0)]

    for i in range(arch_segs + 1):
        ang = math.pi * (1.0 - float(i) / float(arch_segs))
        ca = math.cos(ang)
        sa = math.sin(ang)
        outer.append((outer_r * ca, outer_spring_z + outer_r * sa))
        inner.append((inner_r * ca, spring_z + inner_r * sa))

    outer.append((outer_r, 0.0))
    inner.append((inner_r, 0.0))
    return outer, inner


def _box_bore_profile_pairs(
    outer_w: float,
    outer_h: float,
    inner_w: float,
    inner_h: float,
    haunch: float = 0.55,
) -> tuple[list[tuple[float, float]], list[tuple[float, float]]]:
    """Build paired (outer, inner) 2D points for a cut-and-cover haunched box bore."""
    ox = outer_w * 0.5
    ix = inner_w * 0.5
    outer = [
        (-ox, 0.0),
        (-ox, outer_h * 0.5),
        (-ox, outer_h),
        (ox, outer_h),
        (ox, outer_h * 0.5),
        (ox, 0.0),
    ]
    inner = [
        (-ix, 0.0),
        (-ix, inner_h - haunch),
        (-ix + haunch, inner_h),
        (ix - haunch, inner_h),
        (ix, inner_h - haunch),
        (ix, 0.0),
    ]
    return outer, inner


def _sweep_annulus_frames(
    bm: bmesh.types.BMesh,
    outer: list[tuple[float, float]],
    inner: list[tuple[float, float]],
    frames: list[tuple[Vector, Vector, Vector]],
    cap_ends: bool = True,
) -> None:
    """Sweep paired outer/inner 2D profiles along (origin, right, up) frames."""
    k = len(outer)
    o_rings: list[list[bmesh.types.BMVert]] = []
    i_rings: list[list[bmesh.types.BMVert]] = []

    for origin, right, up in frames:
        o_ring = [bm.verts.new(origin + right * px + up * pz) for px, pz in outer]
        i_ring = [bm.verts.new(origin + right * px + up * pz) for px, pz in inner]
        o_rings.append(o_ring)
        i_rings.append(i_ring)

    for f_idx in range(len(frames) - 1):
        o0, o1 = o_rings[f_idx], o_rings[f_idx + 1]
        i0, i1 = i_rings[f_idx], i_rings[f_idx + 1]
        for j in range(k - 1):
            bm.faces.new((o0[j], o0[j + 1], o1[j + 1], o1[j]))
            bm.faces.new((i0[j + 1], i0[j], i1[j], i1[j + 1]))
        bm.faces.new((o0[0], o1[0], i1[0], i0[0]))
        bm.faces.new((o0[-1], i0[-1], i1[-1], o1[-1]))

    if cap_ends:
        for j in range(k - 1):
            bm.faces.new((o_rings[0][j + 1], o_rings[0][j], i_rings[0][j], i_rings[0][j + 1]))
            bm.faces.new((o_rings[-1][j], o_rings[-1][j + 1], i_rings[-1][j + 1], i_rings[-1][j]))


def _straight_frames(y_positions: list[float]) -> list[tuple[Vector, Vector, Vector]]:
    """Create straight Y-aligned frames."""
    right = Vector((1.0, 0.0, 0.0))
    up = Vector((0.0, 0.0, 1.0))
    return [(Vector((0.0, y, 0.0)), right, up) for y in y_positions]


def _add_walkway_and_floor(
    floor_bm: bmesh.types.BMesh,
    curb_bm: bmesh.types.BMesh,
    y_len: float,
    inner_half_w: float,
    railbed_half_w: float = 1.4,
    curb_h: float = 0.32,
) -> None:
    """Add central railbed floor at Z=0 and side concrete walkway curbs."""
    _add_box(floor_bm, (0.0, 0.0, 0.005), (inner_half_w * 2.0, y_len, 0.01))
    curb_w = inner_half_w - railbed_half_w
    if curb_w > 0.05:
        cx = railbed_half_w + curb_w * 0.5
        _add_box(curb_bm, (-cx, 0.0, curb_h * 0.5), (curb_w, y_len, curb_h))
        _add_box(curb_bm, (cx, 0.0, curb_h * 0.5), (curb_w, y_len, curb_h))


# ---------------------------------------------------------------------------
# 1. tunnel_tubing_straight_6m
# ---------------------------------------------------------------------------
def build_tunnel_tubing_straight_6m() -> None:
    """Build cast-iron ribbed ring tubing bore (8.0 x 6.0 x 6.6m)."""
    reset_scene()
    w, length, h = MAIN_BORE_WIDTH, MAIN_BORE_LEN, MAIN_BORE_HEIGHT
    r_in = MAIN_BORE_INNER_RADIUS
    outer, inner = _arch_profile_pairs(w, h, r_in, spring_z=2.6, arch_segs=18)

    bm_iron = bmesh.new()
    _sweep_annulus_frames(bm_iron, outer, inner, _straight_frames([-length * 0.5, length * 0.5]))

    # 6 cast-iron rings with circumferential rib flanges and radial segment flanges
    ring_count = 6
    ring_len = length / float(ring_count)
    rib_outer_r = r_in + 0.04
    rib_inner_r = r_in - 0.14
    rib_segs = 18
    for r_idx in range(ring_count + 1):
        ry = -length * 0.5 + float(r_idx) * ring_len
        thickness = 0.08 if r_idx in (0, ring_count) else 0.12
        y0 = max(-length * 0.5, ry - thickness * 0.5)
        y1 = min(length * 0.5, ry + thickness * 0.5)
        r_out, r_in_pts = _arch_profile_pairs(
            rib_outer_r * 2.0, 2.6 + rib_outer_r, rib_inner_r, spring_z=2.6, arch_segs=rib_segs
        )
        _sweep_annulus_frames(bm_iron, r_out, r_in_pts, _straight_frames([y0, y1]))

    # Radial segment flanges with bolt bosses inside each ring
    for r_idx in range(ring_count):
        cy = -length * 0.5 + (float(r_idx) + 0.5) * ring_len
        for seg_i in range(1, 9):
            ang = math.pi * float(seg_i) / 9.0
            ca, sa = math.cos(ang), math.sin(ang)
            nx, nz = ca, sa
            px = (r_in - 0.07) * ca
            pz = 2.6 + (r_in - 0.07) * sa
            right = Vector((-sa, 0.0, ca))
            fwd = Vector((0.0, 1.0, 0.0))
            up = Vector((nx, 0.0, nz))
            _add_transformed_box(
                bm_iron,
                Vector((px, cy, pz)),
                right,
                fwd,
                up,
                (0.0, 0.0, 0.0),
                (0.08, ring_len - 0.12, 0.14),
            )

    bm_floor = bmesh.new()
    bm_curb = bmesh.new()
    _add_walkway_and_floor(bm_floor, bm_curb, length, r_in, railbed_half_w=1.45, curb_h=0.35)

    objs = [
        _make_obj("tubing_iron", bm_iron, get_mat("rusted_steel")),
        _make_obj("tubing_floor", bm_floor, get_mat("floor_slab")),
        _make_obj("tubing_curbs", bm_curb, get_mat("concrete_rough"), bevel_offset=0.005),
    ]
    finalize_and_export(objs, "tunnel", "tunnel_tubing_straight_6m", 6000, COLL_CONCAVE, LAYER_ENV)


# ---------------------------------------------------------------------------
# 2. tunnel_concrete_straight_6m
# ---------------------------------------------------------------------------
def build_tunnel_concrete_straight_6m() -> None:
    """Build poured concrete arch with expansion joints and cable ledge (8.0 x 6.0 x 6.6m)."""
    reset_scene()
    w, length, h = MAIN_BORE_WIDTH, MAIN_BORE_LEN, MAIN_BORE_HEIGHT
    r_in = MAIN_BORE_INNER_RADIUS
    outer, inner = _arch_profile_pairs(w, h, r_in, spring_z=2.6, arch_segs=18)

    bm_arch = bmesh.new()
    # Segment along Y at expansion joints (-3, -1, +1, +3) with slight recessed joint collars
    y_stops = [-3.0, -1.04, -0.96, 0.96, 1.04, 3.0]
    for s_idx in range(0, len(y_stops), 2):
        _sweep_annulus_frames(
            bm_arch, outer, inner, _straight_frames([y_stops[s_idx], y_stops[s_idx + 1]])
        )

    bm_joint = bmesh.new()
    j_out, j_in = _arch_profile_pairs(w - 0.08, h - 0.04, r_in + 0.04, spring_z=2.6, arch_segs=18)
    for jy0, jy1 in [(-1.04, -0.96), (0.96, 1.04)]:
        _sweep_annulus_frames(bm_joint, j_out, j_in, _straight_frames([jy0, jy1]))

    bm_floor = bmesh.new()
    bm_curb = bmesh.new()
    _add_walkway_and_floor(bm_floor, bm_curb, length, r_in, railbed_half_w=1.45, curb_h=0.35)
    # Concrete cable ledge along -X wall
    _add_box(bm_curb, (-r_in + 0.14, 0.0, 1.45), (0.28, length, 0.12))

    bm_steel = bmesh.new()
    for by in [-2.0, 0.0, 2.0]:
        _add_box(bm_steel, (-r_in + 0.12, by, 1.32), (0.22, 0.08, 0.16))
        _add_box(bm_steel, (-r_in + 0.06, by, 1.85), (0.10, 0.06, 0.45))

    objs = [
        _make_obj("conc_arch", bm_arch, get_mat("concrete_stained")),
        _make_obj("conc_joints", bm_joint, get_mat("concrete_rough")),
        _make_obj("conc_floor", bm_floor, get_mat("floor_slab")),
        _make_obj("conc_curbs", bm_curb, get_mat("concrete_rough"), bevel_offset=0.005),
        _make_obj("conc_brackets", bm_steel, get_mat("rusted_steel")),
    ]
    finalize_and_export(objs, "tunnel", "tunnel_concrete_straight_6m", 2500, COLL_CONCAVE, LAYER_ENV)


# ---------------------------------------------------------------------------
# 3. tunnel_concrete_box_6m
# ---------------------------------------------------------------------------
def build_tunnel_concrete_box_6m() -> None:
    """Build cut-and-cover rectangular concrete bore with recessed light alcoves (7.5 x 6.0 x 6.6m)."""
    reset_scene()
    w, length, h = 7.5, MAIN_BORE_LEN, MAIN_BORE_HEIGHT
    inner_w, inner_h = 5.9, 5.4
    outer, inner = _box_bore_profile_pairs(w, h, inner_w, inner_h, haunch=0.55)

    bm_box = bmesh.new()
    _sweep_annulus_frames(bm_box, outer, inner, _straight_frames([-length * 0.5, length * 0.5]))

    # Transverse ceiling beams
    bm_beams = bmesh.new()
    for by in [-2.0, 0.0, 2.0]:
        _add_box(bm_beams, (0.0, by, inner_h - 0.16), (inner_w - 1.1, 0.28, 0.32))

    # Recessed light alcove frames on both upper side walls
    bm_alcove = bmesh.new()
    for side in (-1.0, 1.0):
        wx = side * (inner_w * 0.5 - 0.04)
        for ay in (-1.5, 1.5):
            _add_box(bm_alcove, (wx, ay, 3.6), (0.08, 0.85, 0.45))

    bm_floor = bmesh.new()
    bm_curb = bmesh.new()
    _add_walkway_and_floor(bm_floor, bm_curb, length, inner_w * 0.5, railbed_half_w=1.45, curb_h=0.35)

    objs = [
        _make_obj("box_shell", bm_box, get_mat("concrete_stained")),
        _make_obj("box_beams", bm_beams, get_mat("concrete_rough"), bevel_offset=0.004),
        _make_obj("box_alcoves", bm_alcove, get_mat("rusted_steel")),
        _make_obj("box_floor", bm_floor, get_mat("floor_slab")),
        _make_obj("box_curbs", bm_curb, get_mat("concrete_rough"), bevel_offset=0.004),
    ]
    finalize_and_export(objs, "tunnel", "tunnel_concrete_box_6m", 2500, COLL_CONCAVE, LAYER_ENV)


# ---------------------------------------------------------------------------
# 4. tunnel_big_arch_4m
# ---------------------------------------------------------------------------
def build_tunnel_big_arch_4m() -> None:
    """Build wide station/junction concrete arch with steel ribs (10.0 x 4.0 x 7.8m)."""
    reset_scene()
    w, length, h = BIG_ARCH_WIDTH, BIG_ARCH_LEN, BIG_ARCH_HEIGHT
    r_in = 4.1
    spring_z = 2.8
    outer, inner = _arch_profile_pairs(w, h, r_in, spring_z=spring_z, arch_segs=20)

    bm_arch = bmesh.new()
    _sweep_annulus_frames(bm_arch, outer, inner, _straight_frames([-length * 0.5, length * 0.5]))

    # Heavy steel ribs at y = -1.5, 0.0, +1.5
    bm_ribs = bmesh.new()
    rib_out, rib_in = _arch_profile_pairs(
        (r_in + 0.03) * 2.0, spring_z + r_in + 0.03, r_in - 0.22, spring_z=spring_z, arch_segs=20
    )
    for ry in (-1.5, 0.0, 1.5):
        _sweep_annulus_frames(bm_ribs, rib_out, rib_in, _straight_frames([ry - 0.11, ry + 0.11]))

    bm_floor = bmesh.new()
    bm_curb = bmesh.new()
    _add_walkway_and_floor(bm_floor, bm_curb, length, r_in, railbed_half_w=1.8, curb_h=0.45)

    bm_hazard = bmesh.new()
    for side in (-1.0, 1.0):
        _add_box(bm_hazard, (side * 1.92, 0.0, 0.43), (0.24, length, 0.06))

    objs = [
        _make_obj("big_arch_conc", bm_arch, get_mat("concrete_stained")),
        _make_obj("big_arch_ribs", bm_ribs, get_mat("rusted_steel")),
        _make_obj("big_arch_floor", bm_floor, get_mat("floor_slab")),
        _make_obj("big_arch_curbs", bm_curb, get_mat("concrete_rough"), bevel_offset=0.005),
        _make_obj("big_arch_hazard", bm_hazard, get_mat("hazard_concrete")),
    ]
    finalize_and_export(objs, "tunnel", "tunnel_big_arch_4m", 4000, COLL_CONCAVE, LAYER_ENV)


# ---------------------------------------------------------------------------
# 5. tunnel_small_straight_2m
# ---------------------------------------------------------------------------
def build_tunnel_small_straight_2m() -> None:
    """Build service tunnel arch/box segment (4.0 x 2.0 x 4.0m)."""
    reset_scene()
    w, length, h = SMALL_TUNNEL_W, 2.0, SMALL_TUNNEL_H
    outer, inner = _box_bore_profile_pairs(w, h, inner_w=2.8, inner_h=3.2, haunch=0.45)

    bm_wall = bmesh.new()
    _sweep_annulus_frames(bm_wall, outer, inner, _straight_frames([-length * 0.5, length * 0.5]))

    bm_floor = bmesh.new()
    _add_box(bm_floor, (0.0, 0.0, 0.01), (2.8, length, 0.02))

    bm_pipe = bmesh.new()
    _add_box(bm_pipe, (-1.30, 0.0, 2.15), (0.16, length, 0.08))
    _add_box(bm_pipe, (-1.32, 0.0, 2.05), (0.10, 0.08, 0.16))

    objs = [
        _make_obj("small_wall", bm_wall, get_mat("wet_masonry")),
        _make_obj("small_floor", bm_floor, get_mat("floor_slab")),
        _make_obj("small_pipe", bm_pipe, get_mat("rusted_steel")),
    ]
    finalize_and_export(objs, "tunnel", "tunnel_small_straight_2m", 1200, COLL_CONCAVE, LAYER_ENV)


# ---------------------------------------------------------------------------
# 6. tunnel_small_doorway_4m
# ---------------------------------------------------------------------------
def build_tunnel_small_doorway_4m() -> None:
    """Build service tunnel with recessed 1.1 x 2.1m side doorway cutout (4.0 x 4.0 x 4.0m)."""
    reset_scene()
    w, length, h = SMALL_TUNNEL_W, 4.0, SMALL_TUNNEL_H
    inner_w, inner_h = 2.8, 3.2
    haunch = 0.45
    door_w, door_h = 1.1, 2.1
    half_dw = door_w * 0.5

    bm_wall = bmesh.new()
    outer, inner = _box_bore_profile_pairs(w, h, inner_w, inner_h, haunch=haunch)
    # Full-length -X wall, ceiling, and floor-level +X segments outside doorway
    # Left (-X) half + ceiling from y=-2..+2 via two end bays + lintel over doorway
    _sweep_annulus_frames(bm_wall, outer, inner, _straight_frames([-2.0, -half_dw]))
    _sweep_annulus_frames(bm_wall, outer, inner, _straight_frames([half_dw, 2.0]))

    # Middle bay (-half_dw..+half_dw): -X wall, ceiling, and +X lintel above door_h
    wall_t = (w - inner_w) * 0.5  # 0.6m
    _add_box(bm_wall, (-(inner_w * 0.5 + wall_t * 0.5), 0.0, h * 0.5), (wall_t, door_w, h))
    # Ceiling over middle bay
    _add_box(bm_wall, (0.0, 0.0, (inner_h + h) * 0.5), (w, door_w, h - inner_h))
    # +X lintel above doorway (z = 2.1..4.0)
    _add_box(
        bm_wall,
        (inner_w * 0.5 + wall_t * 0.5, 0.0, (door_h + h) * 0.5),
        (wall_t, door_w, h - door_h),
    )

    bm_floor = bmesh.new()
    _add_box(bm_floor, (0.0, 0.0, 0.01), (inner_w, length, 0.02))
    # Doorway threshold floor extension through +X wall
    _add_box(bm_floor, (inner_w * 0.5 + wall_t * 0.5, 0.0, 0.01), (wall_t, door_w, 0.02))

    # Recessed rusted_steel door frame around the 1.1 x 2.1m cutout (flush with outer +X=2.0)
    bm_frame = bmesh.new()
    fx = inner_w * 0.5 + wall_t * 0.5 - 0.01
    fw = wall_t + 0.02
    _add_box(bm_frame, (fx, -half_dw + 0.03, door_h * 0.5), (fw, 0.06, door_h))
    _add_box(bm_frame, (fx, half_dw - 0.03, door_h * 0.5), (fw, 0.06, door_h))
    _add_box(bm_frame, (fx, 0.0, door_h - 0.03), (fw, door_w, 0.06))

    objs = [
        _make_obj("door_wall", bm_wall, get_mat("wet_masonry")),
        _make_obj("door_floor", bm_floor, get_mat("floor_slab")),
        _make_obj("door_frame", bm_frame, get_mat("rusted_steel"), bevel_offset=0.003),
    ]
    finalize_and_export(objs, "tunnel", "tunnel_small_doorway_4m", 1800, COLL_CONCAVE, LAYER_ENV)


# ---------------------------------------------------------------------------
# 7. tunnel_small_t_junction
# ---------------------------------------------------------------------------
def build_tunnel_small_t_junction() -> None:
    """Build service tunnel T-intersection (6.0 x 6.0 x 4.0m)."""
    reset_scene()
    # Main run along Y: y in [-3.0, +3.0], x in [-2.0, +2.0], z in [0, 4.0]
    # Branch along +X: x in [+2.0, +4.0], y in [-2.0, +2.0], z in [0, 4.0]
    # Total bounds: x in [-2.0, +4.0] (6.0m), y in [-3.0, +3.0] (6.0m), z in [0, 4.0] (4.0m)
    inner_w, inner_h = 2.8, 3.2
    outer, inner = _box_bore_profile_pairs(4.0, 4.0, inner_w, inner_h, haunch=0.45)

    bm_wall = bmesh.new()
    # North & south main bays (y = -3..-1.4 and y = +1.4..+3.0)
    _sweep_annulus_frames(bm_wall, outer, inner, _straight_frames([-3.0, -1.4]))
    _sweep_annulus_frames(bm_wall, outer, inner, _straight_frames([1.4, 3.0]))

    # Center junction: -X wall (x = -2.0..-1.4, y = -1.4..+1.4, z = 0..4.0)
    _add_box(bm_wall, (-1.7, 0.0, 2.0), (0.6, 2.8, 4.0))
    # Center ceiling slab (x = -2.0..+2.0, y = -1.4..+1.4, z = 3.2..4.0)
    _add_box(bm_wall, (0.0, 0.0, 3.6), (4.0, 2.8, 0.8))
    # Corner pilasters where +X branch meets main run
    _add_box(bm_wall, (1.7, -1.7, 2.0), (0.6, 0.6, 4.0))
    _add_box(bm_wall, (1.7, 1.7, 2.0), (0.6, 0.6, 4.0))

    # +X branch swept from x = 1.4 to x = 4.0
    x_frames = [
        (Vector((1.4, 0.0, 0.0)), Vector((0.0, -1.0, 0.0)), Vector((0.0, 0.0, 1.0))),
        (Vector((4.0, 0.0, 0.0)), Vector((0.0, -1.0, 0.0)), Vector((0.0, 0.0, 1.0))),
    ]
    _sweep_annulus_frames(bm_wall, outer, inner, x_frames)

    bm_floor = bmesh.new()
    _add_box(bm_floor, (0.0, 0.0, 0.01), (inner_w, 6.0, 0.02))
    _add_box(bm_floor, (2.7, 0.0, 0.01), (2.6, inner_w, 0.02))

    bm_steel = bmesh.new()
    for py in (-1.42, 1.42):
        _add_box(bm_steel, (1.42, py, 1.6), (0.10, 0.10, 3.2))

    objs = [
        _make_obj("tjunc_wall", bm_wall, get_mat("concrete_stained")),
        _make_obj("tjunc_floor", bm_floor, get_mat("floor_slab")),
        _make_obj("tjunc_steel", bm_steel, get_mat("rusted_steel")),
    ]
    finalize_and_export(objs, "tunnel", "tunnel_small_t_junction", 2500, COLL_CONCAVE, LAYER_ENV)


# ---------------------------------------------------------------------------
# 8. tunnel_turn_15deg
# ---------------------------------------------------------------------------
def build_tunnel_turn_15deg() -> None:
    """Build 15-degree modular curved concrete bore (R=30m centerline)."""
    reset_scene()
    radius = 30.0
    angle_total = math.radians(15.0)
    segs = 6
    w, h, r_in = MAIN_BORE_WIDTH, MAIN_BORE_HEIGHT, MAIN_BORE_INNER_RADIUS
    outer, inner = _arch_profile_pairs(w, h, r_in, spring_z=2.6, arch_segs=16)

    frames: list[tuple[Vector, Vector, Vector]] = []
    up = Vector((0.0, 0.0, 1.0))
    for i in range(segs + 1):
        theta = angle_total * (float(i) / float(segs))
        ct, st = math.cos(theta), math.sin(theta)
        origin = Vector((radius * (1.0 - ct), -radius * st, 0.0))
        right = Vector((ct, st, 0.0))
        frames.append((origin, right, up))

    bm_arch = bmesh.new()
    _sweep_annulus_frames(bm_arch, outer, inner, frames)

    # Curved floor slab + side walkway curbs
    bm_floor = bmesh.new()
    floor_out = [(-r_in, 0.0), (r_in, 0.0)]
    floor_in = [(-r_in, 0.015), (r_in, 0.015)]
    _sweep_annulus_frames(bm_floor, floor_out, floor_in, frames)

    bm_curb = bmesh.new()
    for sx0, sx1 in [(-r_in, -1.45), (1.45, r_in)]:
        c_out = [(sx0, 0.0), (sx1, 0.0)]
        c_in = [(sx0, 0.35), (sx1, 0.35)]
        _sweep_annulus_frames(bm_curb, c_out, c_in, frames)

    # Expansion joint ribs every 5 degrees
    bm_joint = bmesh.new()
    j_out, j_in = _arch_profile_pairs(w - 0.08, h - 0.04, r_in + 0.05, spring_z=2.6, arch_segs=16)
    for deg_mark in (5.0, 10.0):
        th0 = math.radians(deg_mark - 0.1)
        th1 = math.radians(deg_mark + 0.1)
        j_frames = []
        for th in (th0, th1):
            ct, st = math.cos(th), math.sin(th)
            j_frames.append((Vector((radius * (1.0 - ct), -radius * st, 0.0)), Vector((ct, st, 0.0)), up))
        _sweep_annulus_frames(bm_joint, j_out, j_in, j_frames)

    objs = [
        _make_obj("turn15_arch", bm_arch, get_mat("concrete_stained")),
        _make_obj("turn15_joints", bm_joint, get_mat("concrete_rough")),
        _make_obj("turn15_floor", bm_floor, get_mat("floor_slab")),
        _make_obj("turn15_curbs", bm_curb, get_mat("concrete_rough")),
    ]
    finalize_and_export(objs, "tunnel", "tunnel_turn_15deg", 3000, COLL_CONCAVE, LAYER_ENV)


# ---------------------------------------------------------------------------
# 9. railway_straight_6m
# ---------------------------------------------------------------------------
def build_railway_straight_6m() -> None:
    """Build 1520mm broad-gauge steel I-rails + timber sleepers + tie plates + ballast (2.7 x 6.0 x 0.36m)."""
    reset_scene()
    length = MAIN_BORE_LEN

    # Ballast bed: trapezoidal prism 2.7m wide at bottom, 2.2m at top, z=0..0.12m
    bm_ballast = bmesh.new()
    b_outer = [(-1.35, 0.0), (-1.10, 0.12), (1.10, 0.12), (1.35, 0.0)]
    b_inner = [(-1.35, 0.0), (-1.35, 0.0), (1.35, 0.0), (1.35, 0.0)]
    # Build ballast directly as an extruded quad prism along Y
    v_f = [bm_ballast.verts.new(Vector((px, -length * 0.5, pz))) for px, pz in b_outer]
    v_b = [bm_ballast.verts.new(Vector((px, length * 0.5, pz))) for px, pz in b_outer]
    bm_ballast.faces.new(tuple(v_f))
    bm_ballast.faces.new(tuple(reversed(v_b)))
    for i in range(4):
        ni = (i + 1) % 4
        bm_ballast.faces.new((v_f[i], v_b[i], v_b[ni], v_f[ni]))
    _ = b_inner

    # 10 timber sleepers (2.5 x 0.22 x 0.12m) at z=0.08..0.20m
    bm_sleepers = bmesh.new()
    sleeper_count = 10
    spacing = length / float(sleeper_count)
    for i in range(sleeper_count):
        sy = -length * 0.5 + (float(i) + 0.5) * spacing
        _add_box(bm_sleepers, (0.0, sy, 0.14), (2.50, 0.22, 0.12))

    # Tie plates at each rail-sleeper intersection (z=0.20..0.22m)
    # 1520mm inner-to-inner gauge + 0.072m rail head -> rail center at +/-(1.52/2 + 0.036) = +/-0.796m
    rail_cx = RAIL_GAUGE * 0.5 + 0.036
    bm_plates = bmesh.new()
    for i in range(sleeper_count):
        sy = -length * 0.5 + (float(i) + 0.5) * spacing
        for side in (-1.0, 1.0):
            _add_box(bm_plates, (side * rail_cx, sy, 0.21), (0.26, 0.24, 0.02))

    # Steel I-rails (z=0.22..0.36m, height=0.14m): foot + web + head
    bm_rails = bmesh.new()
    for side in (-1.0, 1.0):
        rx = side * rail_cx
        _add_box(bm_rails, (rx, 0.0, 0.232), (0.14, length, 0.024))
        _add_box(bm_rails, (rx, 0.0, 0.280), (0.022, length, 0.072))
        _add_box(bm_rails, (rx, 0.0, 0.338), (0.072, length, 0.044))

    objs = [
        _make_obj("rail_ballast", bm_ballast, get_mat("concrete_rough")),
        _make_obj("rail_sleepers", bm_sleepers, get_mat("timber_sleeper"), bevel_offset=0.004),
        _make_obj("rail_plates", bm_plates, get_mat("rusted_steel")),
        _make_obj("rail_steel", bm_rails, get_mat("rail_steel")),
    ]
    finalize_and_export(objs, "tunnel", "railway_straight_6m", 3500, COLL_BOX, LAYER_ENV)


# ---------------------------------------------------------------------------
# 10. tunnel_vent_shaft_vsh_3m
# ---------------------------------------------------------------------------
def build_tunnel_vent_shaft_vsh_3m() -> None:
    """Build vertical ventilation shaft concrete ring with ribs and grate collar (8.0 x 8.0 x 3.0m)."""
    reset_scene()
    half = VSH_SIZE * 0.5  # 4.0m
    h = VSH_H  # 3.0m
    r_in = 2.8
    segs = 16

    # Outer square perimeter sampled to match 16 inner circular vertices
    bm_conc = bmesh.new()
    outer_pts: list[tuple[float, float]] = []
    inner_pts: list[tuple[float, float]] = []
    for i in range(segs):
        ang = 2.0 * math.pi * float(i) / float(segs)
        ca, sa = math.cos(ang), math.sin(ang)
        inner_pts.append((r_in * ca, r_in * sa))
        scale = half / max(abs(ca), abs(sa))
        outer_pts.append((ca * scale, sa * scale))

    v_bot_out = [bm_conc.verts.new(Vector((px, py, 0.0))) for px, py in outer_pts]
    v_top_out = [bm_conc.verts.new(Vector((px, py, h))) for px, py in outer_pts]
    v_bot_in = [bm_conc.verts.new(Vector((px, py, 0.0))) for px, py in inner_pts]
    v_top_in = [bm_conc.verts.new(Vector((px, py, h))) for px, py in inner_pts]

    for i in range(segs):
        ni = (i + 1) % segs
        bm_conc.faces.new((v_bot_out[i], v_bot_out[ni], v_top_out[ni], v_top_out[i]))
        bm_conc.faces.new((v_bot_in[ni], v_bot_in[i], v_top_in[i], v_top_in[ni]))
        bm_conc.faces.new((v_top_out[i], v_top_out[ni], v_top_in[ni], v_top_in[i]))
        bm_conc.faces.new((v_bot_out[ni], v_bot_out[i], v_bot_in[i], v_bot_in[ni]))

    # 8 vertical concrete ribs inside shaft
    bm_ribs = bmesh.new()
    for i in range(8):
        ang = 2.0 * math.pi * float(i) / 8.0
        ca, sa = math.cos(ang), math.sin(ang)
        pos = Vector(((r_in - 0.10) * ca, (r_in - 0.10) * sa, h * 0.5))
        right = Vector((-sa, ca, 0.0))
        fwd = Vector((ca, sa, 0.0))
        up = Vector((0.0, 0.0, 1.0))
        _add_transformed_box(bm_ribs, pos, right, fwd, up, (0.0, 0.0, 0.0), (0.24, 0.22, h))

    # Grate collar frame + steel cross-bars at z = 2.75m
    bm_collar = bmesh.new()
    for i in range(8):
        ang = 2.0 * math.pi * float(i) / 8.0
        ca, sa = math.cos(ang), math.sin(ang)
        pos = Vector(((r_in - 0.12) * ca, (r_in - 0.12) * sa, 2.75))
        right = Vector((-sa, ca, 0.0))
        fwd = Vector((ca, sa, 0.0))
        up = Vector((0.0, 0.0, 1.0))
        _add_transformed_box(bm_collar, pos, right, fwd, up, (0.0, 0.0, 0.0), (2.3, 0.24, 0.14))

    bm_grate = bmesh.new()
    for bar_x in (-1.6, -0.8, 0.0, 0.8, 1.6):
        span = 2.0 * math.sqrt(max(0.1, (r_in - 0.15) ** 2 - bar_x ** 2))
        _add_box(bm_grate, (bar_x, 0.0, 2.75), (0.06, span, 0.08))
    for bar_y in (-1.4, 0.0, 1.4):
        span = 2.0 * math.sqrt(max(0.1, (r_in - 0.15) ** 2 - bar_y ** 2))
        _add_box(bm_grate, (0.0, bar_y, 2.75), (span, 0.06, 0.08))

    objs = [
        _make_obj("vsh_ring", bm_conc, get_mat("concrete_stained")),
        _make_obj("vsh_ribs", bm_ribs, get_mat("concrete_rough")),
        _make_obj("vsh_collar", bm_collar, get_mat("rusted_steel")),
        _make_obj("vsh_grate", bm_grate, get_mat("lattice_grate")),
    ]
    finalize_and_export(objs, "tunnel", "tunnel_vent_shaft_vsh_3m", 3000, COLL_CONCAVE, LAYER_ENV)


def main() -> None:
    """Build and export all 10 subway tunnel modular assets."""
    build_tunnel_tubing_straight_6m()
    build_tunnel_concrete_straight_6m()
    build_tunnel_concrete_box_6m()
    build_tunnel_big_arch_4m()
    build_tunnel_small_straight_2m()
    build_tunnel_small_doorway_4m()
    build_tunnel_small_t_junction()
    build_tunnel_turn_15deg()
    build_railway_straight_6m()
    build_tunnel_vent_shaft_vsh_3m()
    print("[SubwayKit] All 10 tunnel pieces exported successfully.")


if __name__ == "__main__":
    main()
