"""Procedural Blender generator for the Industrial-Gothic Roof Kit.

Builds 5 textured architectural replacements for greybox Roof prefabs:
1. gothic_roof_barrel_vault_4m  (4.0m x 4.0m x 3.6m coffered ribbed gothic barrel-vault bay)
2. gothic_roof_corner_arch      (2.0m x 2.0m x 4.0m vaulted gothic corner arch transition)
3. gothic_roof_tower_drum       (6.0m dia x 4.0m tall weathered masonry tower drum w/ lancet slits)
4. gothic_roof_tower_cap        (6.4m dia x 4.5m tall standing-seam dark metal/slate turret cap + finial)
5. gothic_roof_deck_slab        (8.0m x 0.4m x 8.0m heavy ribbed concrete & gothic stone roof deck slab)

Coordinate frame:
- Blender (X, Y, Z) -> Godot (X, Z, -Y)
- All origins: bottom-center (0, 0, 0), standing upright with Godot +Y up.
"""

from __future__ import annotations

import math
from pathlib import Path
import re
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

BLENDER_TOOLS_DIR: Path = Path(__file__).resolve().parents[1]
if str(BLENDER_TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(BLENDER_TOOLS_DIR))

from common.exporter import clean_scene, export_godot_glb  # noqa: E402
from common.garage_pbr import apply_metric_box_uv, load_project_pbr  # noqa: E402

REPO_ROOT: Path = Path(__file__).resolve().parents[3]
MODEL_OUT_DIR: Path = REPO_ROOT / "assets" / "models" / "industrial_gothic_kit"
PROP_OUT_DIR: Path = REPO_ROOT / "props" / "industrial_gothic_kit"


def _set_smooth_by_angle(obj: bpy.types.Object, angle_deg: float = 38.0) -> None:
    if obj.type != "MESH" or obj.data is None:
        return
    for poly in obj.data.polygons:
        poly.use_smooth = True
    mod = obj.modifiers.new(name="EdgeSplit", type="EDGE_SPLIT")
    mod.split_angle = math.radians(angle_deg)
    mod.use_edge_angle = True


def _bm_to_obj(
    bm: bmesh.types.BMesh,
    name: str,
    mat: bpy.types.Material,
    smooth_angle: float | None = 38.0,
) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(mat)
    if smooth_angle is not None:
        _set_smooth_by_angle(obj, smooth_angle)
    return obj


def _add_box(
    bm: bmesh.types.BMesh,
    size: tuple[float, float, float],
    center: tuple[float, float, float] = (0.0, 0.0, 0.0),
    rot_euler: tuple[float, float, float] = (0.0, 0.0, 0.0),
    bevel: float = 0.0,
) -> list[bmesh.types.BMVert]:
    sx, sy, sz = size
    mat = (
        Matrix.Translation(center)
        @ Matrix.Rotation(rot_euler[2], 4, "Z")
        @ Matrix.Rotation(rot_euler[1], 4, "Y")
        @ Matrix.Rotation(rot_euler[0], 4, "X")
        @ Matrix.Diagonal((sx, sy, sz, 1.0))
    )
    res = bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
    verts = res["verts"]
    if bevel > 0.0:
        edges = list({e for v in verts for e in v.link_edges})
        bmesh.ops.bevel(
            bm,
            geom=edges,
            offset=bevel,
            offset_type="OFFSET",
            segments=1,
            profile=0.5,
            affect="EDGES",
            clamp_overlap=True,
        )
    return verts


def _add_prism_quad(
    bm: bmesh.types.BMesh,
    quad_xy: list[tuple[float, float]],
    z_bot: float,
    z_top: float,
) -> list[tuple[float, float, float]]:
    bot = [bm.verts.new((x, y, z_bot)) for (x, y) in quad_xy]
    top = [bm.verts.new((x, y, z_top)) for (x, y) in quad_xy]
    bm.faces.new(list(reversed(bot)))
    bm.faces.new(top)
    n = len(quad_xy)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((bot[i], bot[j], top[j], top[i]))
    return [(x, y, z_bot) for (x, y) in quad_xy] + [(x, y, z_top) for (x, y) in quad_xy]


def _add_cylinder_z(
    bm: bmesh.types.BMesh,
    radius: float,
    z_bot: float,
    z_top: float,
    center_xy: tuple[float, float] = (0.0, 0.0),
    segments: int = 16,
) -> None:
    cx, cy = center_xy
    bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segments,
        radius1=radius,
        radius2=radius,
        depth=z_top - z_bot,
        matrix=Matrix.Translation((cx, cy, 0.5 * (z_bot + z_top))),
    )


def _add_frustum_z(
    bm: bmesh.types.BMesh,
    r_bot: float,
    r_top: float,
    z_bot: float,
    z_top: float,
    center_xy: tuple[float, float] = (0.0, 0.0),
    segments: int = 16,
) -> None:
    cx, cy = center_xy
    bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segments,
        radius1=r_bot,
        radius2=r_top,
        depth=z_top - z_bot,
        matrix=Matrix.Translation((cx, cy, 0.5 * (z_bot + z_top))),
    )


def _add_ring_z(
    bm: bmesh.types.BMesh,
    r_inner: float,
    r_outer: float,
    z_bot: float,
    z_top: float,
    segments: int = 24,
) -> None:
    bi: list[bmesh.types.BMVert] = []
    bo: list[bmesh.types.BMVert] = []
    ti: list[bmesh.types.BMVert] = []
    to: list[bmesh.types.BMVert] = []
    for i in range(segments):
        a = 2.0 * math.pi * i / segments
        ca, sa = math.cos(a), math.sin(a)
        bi.append(bm.verts.new((r_inner * ca, r_inner * sa, z_bot)))
        bo.append(bm.verts.new((r_outer * ca, r_outer * sa, z_bot)))
        ti.append(bm.verts.new((r_inner * ca, r_inner * sa, z_top)))
        to.append(bm.verts.new((r_outer * ca, r_outer * sa, z_top)))
    for i in range(segments):
        j = (i + 1) % segments
        bm.faces.new((bo[i], bo[j], to[j], to[i]))
        bm.faces.new((ti[i], ti[j], bi[j], bi[i]))
        bm.faces.new((to[i], to[j], ti[j], ti[i]))
        bm.faces.new((bi[i], bi[j], bo[j], bo[i]))


def _add_swept_rib_yz(
    bm: bmesh.types.BMesh,
    pts_yz: list[tuple[float, float]],
    x_center: float,
    width_x: float,
    depth_in_plane: float,
) -> None:
    """Sweep a chamfered rectangular arch rib along a curve in Y-Z centered at x_center."""
    hx = width_x * 0.5
    hd = depth_in_plane * 0.5
    rings: list[tuple[bmesh.types.BMVert, bmesh.types.BMVert, bmesh.types.BMVert, bmesh.types.BMVert]] = []
    n = len(pts_yz)
    for i, (py, pz) in enumerate(pts_yz):
        if i == 0:
            ty, tz = pts_yz[1][0] - py, pts_yz[1][1] - pz
        elif i == n - 1:
            ty, tz = py - pts_yz[n - 2][0], pz - pts_yz[n - 2][1]
        else:
            ty, tz = pts_yz[i + 1][0] - pts_yz[i - 1][0], pts_yz[i + 1][1] - pts_yz[i - 1][1]
        length = math.hypot(ty, tz) or 1.0
        ny, nz = -tz / length, ty / length
        v0 = bm.verts.new((x_center - hx, py - ny * hd, pz - nz * hd))
        v1 = bm.verts.new((x_center + hx, py - ny * hd, pz - nz * hd))
        v2 = bm.verts.new((x_center + hx, py + ny * hd, pz + nz * hd))
        v3 = bm.verts.new((x_center - hx, py + ny * hd, pz + nz * hd))
        rings.append((v0, v1, v2, v3))
    for i in range(n - 1):
        a = rings[i]
        b = rings[i + 1]
        for k in range(4):
            kn = (k + 1) % 4
            bm.faces.new((a[k], a[kn], b[kn], b[k]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(list(rings[-1]))


def _point_arch_yz(half_span: float, spring_z: float, crown_z: float, half_segs: int = 8) -> list[tuple[float, float]]:
    """Sample a pointed gothic barrel arch in Y-Z from -half_span to +half_span."""
    pts: list[tuple[float, float]] = []
    rise = crown_z - spring_z
    for i in range(half_segs):
        t = i / half_segs
        ang = 0.5 * math.pi * t
        y = -half_span * (math.cos(ang) ** 0.90)
        z = spring_z + rise * (math.sin(ang) ** 0.85)
        pts.append((y, z))
    pts.append((0.0, crown_z))
    for i in range(1, half_segs + 1):
        t = 1.0 - (i / half_segs)
        ang = 0.5 * math.pi * t
        y = half_span * (math.cos(ang) ** 0.90)
        z = spring_z + rise * (math.sin(ang) ** 0.85)
        pts.append((y, z))
    return pts


# =============================================================================
# 1. COFFERED RIBBED GOTHIC BARREL VAULT BAY (4.0m x 4.0m x 3.6m)
# =============================================================================


def build_barrel_vault_4m() -> list[bpy.types.Object]:
    """4.0m W x 4.0m D x 3.6m H coffered ribbed gothic barrel vault bay (open along X)."""
    mat_masonry = load_project_pbr("wet_sewer_masonry", mat_name="M_igk_wet_sewer_masonry", normal_strength=0.20)
    mat_ribs = load_project_pbr("stone_wall_masonry", mat_name="M_igk_stone_wall", normal_strength=0.18)

    bm_vault = bmesh.new()
    bm_ribs = bmesh.new()

    spring_z = 0.65
    crown_z = 3.32
    top_z = 3.60
    half_span = 1.76

    inner_arc = _point_arch_yz(half_span, spring_z, crown_z, half_segs=7)
    # Extrude closed vault shell profile along X in [-2.0, +2.0]
    prof = [(-2.0, 0.0), (-half_span, 0.0)] + inner_arc + [(half_span, 0.0), (2.0, 0.0), (2.0, top_z), (-2.0, top_z)]

    v_left = [bm_vault.verts.new((-2.0, y, z)) for (y, z) in prof]
    v_right = [bm_vault.verts.new((2.0, y, z)) for (y, z) in prof]
    bm_vault.faces.new(list(reversed(v_left)))
    bm_vault.faces.new(v_right)
    n = len(prof)
    for i in range(n):
        j = (i + 1) % n
        bm_vault.faces.new((v_left[i], v_left[j], v_right[j], v_right[i]))

    # Heavy transverse gothic stone ribs (inset 2cm from X = +/-2.0 to avoid coplanar end overlap)
    rib_arc = _point_arch_yz(half_span - 0.02, spring_z, crown_z - 0.02, half_segs=7)
    for rx, rw, rd in [(-1.84, 0.26, 0.28), (-0.92, 0.16, 0.20), (0.0, 0.26, 0.28), (0.92, 0.16, 0.20), (1.84, 0.26, 0.28)]:
        _add_swept_rib_yz(bm_ribs, rib_arc, rx, rw, rd)

    # 7 Longitudinal coffer ribs along X creating crisp recessed ceiling coffers
    for idx in (2, 4, 6, 7, 8, 10, 12):
        py, pz = inner_arc[idx]
        # Compute inward surface normal toward (0, spring_z)
        dy, dz = -py, spring_z - pz
        dlen = math.hypot(dy, dz) or 1.0
        ang_x = math.atan2(-dy / dlen, -dz / dlen)
        _add_box(
            bm_ribs,
            (3.96, 0.18, 0.18),
            (0.0, py + (dy / dlen) * 0.05, pz + (dz / dlen) * 0.05),
            rot_euler=(ang_x, 0.0, 0.0),
            bevel=0.015,
        )

    # Springing cornice ledges + corner responds (kept strictly within X in [-2.0, +2.0])
    for sy in (-1.78, 1.78):
        _add_box(bm_ribs, (3.98, 0.24, 0.20), (0.0, sy, spring_z - 0.05), bevel=0.02)
        for sx in (-1.83, 0.0, 1.83):
            _add_box(bm_ribs, (0.32, 0.32, spring_z - 0.10), (sx, sy, 0.5 * (spring_z - 0.10)), bevel=0.02)

    obj_vault = _bm_to_obj(bm_vault, "gothic_roof_barrel_vault_4m_masonry", mat_masonry, smooth_angle=35.0)
    obj_ribs = _bm_to_obj(bm_ribs, "gothic_roof_barrel_vault_4m_ribs", mat_ribs, smooth_angle=35.0)
    for o in (obj_vault, obj_ribs):
        apply_metric_box_uv(o, tiles_per_m=0.5)
    return [obj_vault, obj_ribs]


# =============================================================================
# 2. VAULTED GOTHIC CORNER ARCH TRANSITION (2.0m x 2.0m x 4.0m)
# =============================================================================


def build_corner_arch() -> list[bpy.types.Object]:
    """2.0m x 2.0m x 4.0m vaulted gothic corner arch matching ArchCornerIn12seg footprint."""
    mat_masonry = load_project_pbr("wet_sewer_masonry", mat_name="M_igk_wet_sewer_masonry", normal_strength=0.20)
    mat_trim = load_project_pbr("stone_wall_masonry", mat_name="M_igk_stone_wall", normal_strength=0.18)

    bm_wall = bmesh.new()
    bm_trim = bmesh.new()

    h = 4.0
    segs = 16
    r_arc = 1.75
    arc_pts: list[tuple[float, float]] = []
    for i in range(segs + 1):
        ang = math.pi + 0.5 * math.pi * (i / segs)
        arc_pts.append((1.0 + r_arc * math.cos(ang), 1.0 + r_arc * math.sin(ang)))

    profile = [(-1.0, -1.0), (1.0, -1.0), (1.0, -0.75)] + list(reversed(arc_pts)) + [(-1.0, 1.0)]
    bot = [bm_wall.verts.new((x, y, 0.0)) for (x, y) in profile]
    top = [bm_wall.verts.new((x, y, h)) for (x, y) in profile]
    bm_wall.faces.new(list(reversed(bot)))
    bm_wall.faces.new(top)
    n = len(profile)
    for i in range(n):
        j = (i + 1) % n
        bm_wall.faces.new((bot[i], bot[j], top[j], top[i]))

    # Stepped gothic base plinth, mid stringcourse, and top architrave along concave arc
    for z0, z1, dr in [(0.0, 0.34, 0.06), (1.88, 2.12, 0.05), (3.66, 4.0, 0.07)]:
        r_in = r_arc - dr
        r_out = r_arc + 0.03
        for i in range(segs):
            # Inset end angles slightly so trim does not sit coplanar with mating wall ends
            t0 = 0.015 if i == 0 else (i / segs)
            t1 = 0.985 if i == segs - 1 else ((i + 1) / segs)
            a0 = math.pi + 0.5 * math.pi * t0
            a1 = math.pi + 0.5 * math.pi * t1
            quad = [
                (1.0 + r_out * math.cos(a0), 1.0 + r_out * math.sin(a0)),
                (1.0 + r_in * math.cos(a0), 1.0 + r_in * math.sin(a0)),
                (1.0 + r_in * math.cos(a1), 1.0 + r_in * math.sin(a1)),
                (1.0 + r_out * math.cos(a1), 1.0 + r_out * math.sin(a1)),
            ]
            _add_prism_quad(bm_trim, quad, z0, z1)

    # 3 vertical gothic stone pilasters along concave face (ends + 45-degree center)
    for idx, ang in enumerate([math.pi, 1.25 * math.pi, 1.5 * math.pi]):
        px = 1.0 + (r_arc - 0.03) * math.cos(ang)
        py = 1.0 + (r_arc - 0.03) * math.sin(ang)
        if idx == 0:
            py = 0.88
        elif idx == 2:
            px = 0.88
        _add_box(bm_trim, (0.20, 0.20, h - 0.02), (px, py, 0.5 * h), rot_euler=(0.0, 0.0, ang - math.pi), bevel=0.02)

    obj_wall = _bm_to_obj(bm_wall, "gothic_roof_corner_arch_masonry", mat_masonry, smooth_angle=38.0)
    obj_trim = _bm_to_obj(bm_trim, "gothic_roof_corner_arch_trim", mat_trim, smooth_angle=35.0)
    for o in (obj_wall, obj_trim):
        apply_metric_box_uv(o, tiles_per_m=0.5)
    return [obj_wall, obj_trim]


# =============================================================================
# 3. WEATHERED GOTHIC MASONRY ROUND TOWER DRUM (6.0m dia x 4.0m tall)
# =============================================================================


def build_tower_drum() -> list[bpy.types.Object]:
    """6.0m OD hollow round gothic masonry tower drum, 4.0m H, ribs & narrow lancet slits."""
    mat_masonry = load_project_pbr("wet_sewer_masonry", mat_name="M_igk_wet_sewer_masonry", normal_strength=0.20)
    mat_trim = load_project_pbr("stone_wall_masonry", mat_name="M_igk_stone_wall", normal_strength=0.18)
    mat_iron = load_project_pbr("gothic_wrought_metal", mat_name="M_igk_wrought_iron", metallic_fallback=0.88, roughness_fallback=0.45)

    bm_wall = bmesh.new()
    bm_trim = bmesh.new()
    bm_iron = bmesh.new()

    r_out, r_in, h = 3.0, 2.5, 4.0
    door_h = 2.40
    segs = 24
    step = 2.0 * math.pi / segs
    start = -0.5 * math.pi - step  # Doorway spans 2 segments (30 deg) centered at -Y (Godot +Z)

    for i in range(segs):
        a0 = start + i * step
        a1 = start + (i + 1) * step
        quad = [
            (r_in * math.cos(a0), r_in * math.sin(a0)),
            (r_out * math.cos(a0), r_out * math.sin(a0)),
            (r_out * math.cos(a1), r_out * math.sin(a1)),
            (r_in * math.cos(a1), r_in * math.sin(a1)),
        ]
        z0 = door_h if i in (0, 1) else 0.0
        _add_prism_quad(bm_wall, quad, z0, h)

    # Molded base plinth & top corbelled cornice rings (leaving doorway open at bottom)
    _add_ring_z(bm_trim, r_out - 0.05, r_out + 0.14, 3.66, 4.00, segments=24)
    _add_ring_z(bm_trim, r_out - 0.04, r_out + 0.08, 3.48, 3.66, segments=24)
    for i in range(2, segs):
        a0 = start + i * step
        a1 = start + (i + 1) * step
        quad = [
            ((r_out - 0.04) * math.cos(a0), (r_out - 0.04) * math.sin(a0)),
            ((r_out + 0.12) * math.cos(a0), (r_out + 0.12) * math.sin(a0)),
            ((r_out + 0.12) * math.cos(a1), (r_out + 0.12) * math.sin(a1)),
            ((r_out - 0.04) * math.cos(a1), (r_out - 0.04) * math.sin(a1)),
        ]
        _add_prism_quad(bm_trim, quad, 0.0, 0.36)

    # 12 exterior vertical gothic stone buttress ribs offset by 15 deg so lancet slits sit centered in bays
    for k in range(12):
        if k in (0, 11):
            # Doorway jambs already frame -75 deg and -105 deg
            continue
        ang = -0.5 * math.pi + 2.0 * math.pi * (k + 0.5) / 12.0
        bx = 3.01 * math.cos(ang)
        by = 3.01 * math.sin(ang)
        _add_box(bm_trim, (0.24, 0.28, 3.45), (bx, by, 1.90), rot_euler=(0.0, 0.0, ang), bevel=0.02)
        # Corbel cap at top of each rib
        _add_box(bm_trim, (0.32, 0.34, 0.22), (3.04 * math.cos(ang), 3.04 * math.sin(ang), 3.55), rot_euler=(0.0, 0.0, ang), bevel=0.02)

    # Doorway stone jambs & arch lintel at -Y (Godot +Z)
    for side in (-1.0, 1.0):
        ang = -0.5 * math.pi + side * step
        jx = 2.75 * math.cos(ang)
        jy = 2.75 * math.sin(ang)
        _add_box(bm_trim, (0.24, 0.62, door_h), (jx, jy, 0.5 * door_h), rot_euler=(0.0, 0.0, ang - 0.5 * math.pi), bevel=0.02)
    _add_box(bm_trim, (1.85, 0.66, 0.28), (0.0, -2.76, door_h + 0.14), bevel=0.02)

    # 3 Narrow gothic lancet arrow-slit windows (East 0, North +pi/2, West pi)
    for ang in (0.0, 0.5 * math.pi, math.pi):
        wx = 2.98 * math.cos(ang)
        wy = 2.98 * math.sin(ang)
        # Stone slit surround (left/right jambs + sill + pointed lintel)
        tx, ty = -math.sin(ang), math.cos(ang)
        for s in (-1.0, 1.0):
            _add_box(
                bm_trim,
                (0.22, 0.14, 1.55),
                (wx + tx * s * 0.20, wy + ty * s * 0.20, 2.12),
                rot_euler=(0.0, 0.0, ang),
                bevel=0.015,
            )
        _add_box(bm_trim, (0.24, 0.54, 0.16), (wx, wy, 1.32), rot_euler=(0.0, 0.0, ang), bevel=0.015)
        _add_box(bm_trim, (0.26, 0.54, 0.24), (wx, wy, 2.92), rot_euler=(0.0, 0.0, ang), bevel=0.02)
        # Dark recessed backing plate + wrought-iron grille bars inside slit
        _add_box(bm_iron, (0.06, 0.26, 1.44), (2.94 * math.cos(ang), 2.94 * math.sin(ang), 2.12), rot_euler=(0.0, 0.0, ang))
        _add_box(bm_iron, (0.04, 0.04, 1.44), (3.02 * math.cos(ang), 3.02 * math.sin(ang), 2.12), rot_euler=(0.0, 0.0, ang))
        for bz in (1.72, 2.12, 2.52):
            _add_box(bm_iron, (0.04, 0.24, 0.04), (3.02 * math.cos(ang), 3.02 * math.sin(ang), bz), rot_euler=(0.0, 0.0, ang))

    obj_wall = _bm_to_obj(bm_wall, "gothic_roof_tower_drum_masonry", mat_masonry, smooth_angle=38.0)
    obj_trim = _bm_to_obj(bm_trim, "gothic_roof_tower_drum_trim", mat_trim, smooth_angle=35.0)
    obj_iron = _bm_to_obj(bm_iron, "gothic_roof_tower_drum_iron", mat_iron, smooth_angle=38.0)
    for o in (obj_wall, obj_trim, obj_iron):
        apply_metric_box_uv(o, tiles_per_m=0.5)
    return [obj_wall, obj_trim, obj_iron]


# =============================================================================
# 4. STANDING-SEAM CONICAL TURRET CAP + FINIAL (6.4m dia x 4.5m tall)
# =============================================================================


def build_tower_cap() -> list[bpy.types.Object]:
    """6.4m base dia x 4.5m H standing-seam dark metal/slate conical turret cap + iron finial."""
    mat_roof = load_project_pbr(
        "rusted_standing_seam_roof",
        mat_name="M_igk_slate_roof",
        metallic_fallback=0.45,
        roughness_fallback=0.62,
        normal_strength=0.22,
        base_tint=(0.48, 0.52, 0.58, 1.0),
    )
    mat_iron = load_project_pbr("gothic_wrought_metal", mat_name="M_igk_wrought_iron", metallic_fallback=0.88, roughness_fallback=0.45)

    bm_roof = bmesh.new()
    bm_iron = bmesh.new()

    r_base = 3.20
    cone_top_z = 3.72
    r_top = 0.16
    segs = 24

    # Conical roof body with bottom soffit + eave skirt (Z = 0.0 .. 3.72m)
    eave_h = 0.18
    rings_rz = [
        (0.0, 0.0),
        (r_base, 0.0),
        (r_base, eave_h),
        (r_base * 0.65, eave_h + (cone_top_z - eave_h) * 0.35),
        (r_base * 0.32, eave_h + (cone_top_z - eave_h) * 0.68),
        (r_top, cone_top_z),
    ]
    ring_verts: list[list[bmesh.types.BMVert]] = []
    for rz, zz in rings_rz:
        if rz <= 1e-5:
            v_c = bm_roof.verts.new((0.0, 0.0, zz))
            ring_verts.append([v_c] * segs)
        else:
            rv = [
                bm_roof.verts.new((rz * math.cos(2.0 * math.pi * i / segs), rz * math.sin(2.0 * math.pi * i / segs), zz))
                for i in range(segs)
            ]
            ring_verts.append(rv)

    for k in range(len(rings_rz) - 1):
        r0 = ring_verts[k]
        r1 = ring_verts[k + 1]
        r0_zero = rings_rz[k][0] <= 1e-5
        for i in range(segs):
            j = (i + 1) % segs
            if r0_zero:
                bm_roof.faces.new((r0[0], r1[j], r1[i]))
            else:
                bm_roof.faces.new((r0[i], r0[j], r1[j], r1[i]))

    # 16 3D standing-seam ribs along cone slope + eave drip ring + 2 apron seam rings
    seam_count = 16
    slope_len = math.hypot(r_base - r_top, cone_top_z - eave_h)
    slope_pitch = math.atan2(r_base - r_top, cone_top_z - eave_h)
    mid_r = 0.5 * (r_base + r_top)
    mid_z = 0.5 * (eave_h + cone_top_z)
    for i in range(seam_count):
        az = 2.0 * math.pi * i / seam_count
        rot = Matrix.Rotation(az, 4, "Z") @ Matrix.Rotation(-slope_pitch, 4, "Y")
        pos = Vector((mid_r * math.cos(az), mid_r * math.sin(az), mid_z))
        mat = Matrix.Translation(pos) @ rot @ Matrix.Diagonal((0.065, 0.055, slope_len + 0.04, 1.0))
        bmesh.ops.create_cube(bm_iron, size=1.0, matrix=mat)

    _add_ring_z(bm_iron, r_base - 0.03, r_base + 0.04, 0.0, eave_h + 0.04, segments=24)
    for t in (0.35, 0.68):
        rr = r_base * (1.0 - t) + r_top * t
        zz = eave_h + (cone_top_z - eave_h) * t
        _add_ring_z(bm_iron, rr - 0.03, rr + 0.045, zz - 0.03, zz + 0.03, segments=24)

    # Wrought-iron gothic finial spire (Z = 3.66 .. 4.50m)
    _add_frustum_z(bm_iron, 0.24, 0.14, 3.66, 3.84, segments=16)
    _add_cylinder_z(bm_iron, 0.11, 3.82, 3.96, segments=12)
    _add_frustum_z(bm_iron, 0.055, 0.015, 3.94, 4.50, segments=12)
    # 4-way wrought-iron finial crossbars
    _add_box(bm_iron, (0.48, 0.045, 0.05), (0.0, 0.0, 4.18), bevel=0.008)
    _add_box(bm_iron, (0.045, 0.48, 0.05), (0.0, 0.0, 4.18), bevel=0.008)

    obj_roof = _bm_to_obj(bm_roof, "gothic_roof_tower_cap_roof", mat_roof, smooth_angle=42.0)
    obj_iron = _bm_to_obj(bm_iron, "gothic_roof_tower_cap_finial", mat_iron, smooth_angle=38.0)

    # Radial/cylindrical UVs on cone roof so standing-seam texture converges to apex
    mesh = obj_roof.data
    bm = bmesh.new()
    bm.from_mesh(mesh)
    uv = bm.loops.layers.uv.verify()
    for f in bm.faces:
        for loop in f.loops:
            co = loop.vert.co
            u = (math.atan2(co.y, co.x) / (2.0 * math.pi) + 0.5) * 8.0
            v = co.z * 0.55
            loop[uv].uv = (u, v)
    bm.to_mesh(mesh)
    bm.free()

    apply_metric_box_uv(obj_iron, tiles_per_m=1.0)
    return [obj_roof, obj_iron]


# =============================================================================
# 5. HEAVY RIBBED CONCRETE & GOTHIC STONE ROOF DECK SLAB (8.0m x 0.4m x 8.0m)
# =============================================================================


def build_deck_slab() -> list[bpy.types.Object]:
    """8.0m x 0.4m x 8.0m heavy ribbed concrete & gothic stone roof deck slab."""
    mat_concrete = load_project_pbr("precast_ribbed_roof_concrete", mat_name="M_igk_roof_concrete", normal_strength=0.20)
    mat_stone = load_project_pbr("stone_wall_masonry", mat_name="M_igk_stone_wall", normal_strength=0.18)
    mat_iron = load_project_pbr("gothic_wrought_metal", mat_name="M_igk_wrought_iron", metallic_fallback=0.88, roughness_fallback=0.45)

    bm_conc = bmesh.new()
    bm_stone = bmesh.new()
    bm_iron = bmesh.new()

    # Main upper concrete slab (7.28m x 7.28m inset inside stone perimeter beams, Z = 0.16 .. 0.40m)
    _add_box(bm_conc, (7.30, 7.30, 0.24), (0.0, 0.0, 0.28), bevel=0.015)

    # Perimeter gothic stone fascia beams sealing all edges (8.0m x 8.0m outer bounds, Z = 0.0 .. 0.40m)
    _add_box(bm_stone, (8.0, 0.38, 0.40), (0.0, -3.81, 0.20), bevel=0.02)
    _add_box(bm_stone, (8.0, 0.38, 0.40), (0.0, 3.81, 0.20), bevel=0.02)
    _add_box(bm_stone, (0.38, 7.24, 0.40), (-3.81, 0.0, 0.20), bevel=0.02)
    _add_box(bm_stone, (0.38, 7.24, 0.40), (3.81, 0.0, 0.20), bevel=0.02)

    # Underside heavy ribbed concrete/stone grid (3 x 3 ribs -> 4 x 4 coffered underside, Z = 0.0 .. 0.18m)
    for pos in (-1.90, 0.0, 1.90):
        _add_box(bm_conc, (7.24, 0.28, 0.18), (0.0, pos, 0.09), bevel=0.02)
        _add_box(bm_conc, (0.28, 7.24, 0.18), (pos, 0.0, 0.09), bevel=0.02)

    # Iron tie plates at rib intersections underneath
    for ix in (-1.90, 0.0, 1.90):
        for iy in (-1.90, 0.0, 1.90):
            _add_box(bm_iron, (0.36, 0.36, 0.03), (ix, iy, 0.015), bevel=0.005)

    obj_conc = _bm_to_obj(bm_conc, "gothic_roof_deck_slab_concrete", mat_concrete, smooth_angle=35.0)
    obj_stone = _bm_to_obj(bm_stone, "gothic_roof_deck_slab_stone", mat_stone, smooth_angle=35.0)
    obj_iron = _bm_to_obj(bm_iron, "gothic_roof_deck_slab_iron", mat_iron, smooth_angle=38.0)
    for o in (obj_conc, obj_stone, obj_iron):
        apply_metric_box_uv(o, tiles_per_m=0.5)
    return [obj_conc, obj_stone, obj_iron]


# =============================================================================
# .TRES & .TSCN GENERATION
# =============================================================================


def _read_tres_uid(res_path: str) -> str:
    disk = REPO_ROOT / res_path.replace("res://", "")
    if not disk.is_file():
        return ""
    m = re.search(r'uid="(uid://[^"]+)"', disk.read_text(encoding="utf-8"))
    return m.group(1) if m else ""


def _write_slate_roof_tres() -> None:
    PROP_OUT_DIR.mkdir(parents=True, exist_ok=True)
    out = PROP_OUT_DIR / "gothic_slate_standing_seam.tres"
    out.write_text(
        "\n".join(
            [
                '[gd_resource type="ORMMaterial3D" load_steps=4 format=3]',
                "",
                '[ext_resource type="Texture2D" path="res://assets/materials/rusted_standing_seam_roof/textures/rusted_standing_seam_roof_albedo.png" id="1_albedo"]',
                '[ext_resource type="Texture2D" path="res://assets/materials/rusted_standing_seam_roof/textures/rusted_standing_seam_roof_orm.png" id="2_orm"]',
                '[ext_resource type="Texture2D" path="res://assets/materials/rusted_standing_seam_roof/textures/rusted_standing_seam_roof_normal.png" id="3_normal"]',
                "",
                "[resource]",
                'resource_name = "gothic_slate_standing_seam"',
                "albedo_color = Color(0.46, 0.5, 0.56, 1)",
                'albedo_texture = ExtResource("1_albedo")',
                'orm_texture = ExtResource("2_orm")',
                "roughness = 1.0",
                "metallic = 0.75",
                "normal_enabled = true",
                "normal_scale = 0.25",
                'normal_texture = ExtResource("3_normal")',
                "uv1_triplanar = false",
                "uv1_scale = Vector3(1, 1, 1)",
                "",
            ]
        ),
        encoding="utf-8",
    )


MAT_PATHS: dict[str, str] = {
    "masonry": "res://assets/materials/wet_sewer_masonry/wet_sewer_masonry.tres",
    "stone": "res://assets/materials/stone_wall_masonry/stone_wall_masonry.tres",
    "iron": "res://assets/materials/gothic_wrought_metal/gothic_wrought_metal.tres",
    "concrete": "res://assets/materials/precast_ribbed_roof_concrete/precast_ribbed_roof_concrete.tres",
    "slate": "res://props/industrial_gothic_kit/gothic_slate_standing_seam.tres",
}


def _tower_drum_colliders() -> list[tuple[str, str, object]]:
    r_out, r_in, h, door_h = 3.0, 2.5, 4.0, 2.4
    segs = 12
    step = 2.0 * math.pi / segs
    start = -0.5 * math.pi - 0.5 * step
    cols: list[tuple[str, str, object]] = []
    for i in range(segs):
        a0 = start + i * step
        a1 = start + (i + 1) * step
        z0 = door_h if i == 0 else 0.0
        # Map Blender (x, y, z) -> Godot (x, z, -y)
        bpts = [
            (r_in * math.cos(a0), r_in * math.sin(a0), z0),
            (r_out * math.cos(a0), r_out * math.sin(a0), z0),
            (r_out * math.cos(a1), r_out * math.sin(a1), z0),
            (r_in * math.cos(a1), r_in * math.sin(a1), z0),
            (r_in * math.cos(a0), r_in * math.sin(a0), h),
            (r_out * math.cos(a0), r_out * math.sin(a0), h),
            (r_out * math.cos(a1), r_out * math.sin(a1), h),
            (r_in * math.cos(a1), r_in * math.sin(a1), h),
        ]
        gpts = [(round(x, 5), round(z, 5), round(-y, 5)) for (x, y, z) in bpts]
        cols.append((f"ColWall{i + 1:02d}", "convex", gpts))
    return cols


def _corner_arch_colliders() -> list[tuple[str, str, object]]:
    # Exact convex decomposition matching ArchCornerIn12seg (Blender -> Godot: x, z, -y)
    h = 4.0
    r_arc = 1.75
    arc = [(1.0 + r_arc * math.cos(math.pi + 0.5 * math.pi * (i / 4.0)), 1.0 + r_arc * math.sin(math.pi + 0.5 * math.pi * (i / 4.0))) for i in range(5)]

    def _to_g(bpts: list[tuple[float, float, float]]) -> list[tuple[float, float, float]]:
        return [(round(x, 5), round(z, 5), round(-y, 5)) for (x, y, z) in bpts]

    cols: list[tuple[str, str, object]] = [
        ("ColStubX", "convex", _to_g([(-1.0, -1.0, 0.0), (1.0, -1.0, 0.0), (1.0, -0.75, 0.0), (-1.0, -1.0, h), (1.0, -1.0, h), (1.0, -0.75, h)])),
        ("ColStubY", "convex", _to_g([(-1.0, -1.0, 0.0), (-1.0, 1.0, 0.0), (-0.75, 1.0, 0.0), (-1.0, -1.0, h), (-1.0, 1.0, h), (-0.75, 1.0, h)])),
    ]
    for s in range(4):
        x0, y0 = arc[s]
        x1, y1 = arc[s + 1]
        cols.append((f"ColArc{s}", "convex", _to_g([(-1.0, -1.0, 0.0), (x0, y0, 0.0), (x1, y1, 0.0), (-1.0, -1.0, h), (x0, y0, h), (x1, y1, h)])))
    return cols


def _tower_cap_colliders() -> list[tuple[str, str, object]]:
    r, h = 3.2, 4.5
    pts: list[tuple[float, float, float]] = [(0.0, h, 0.0)]
    for i in range(12):
        a = 2.0 * math.pi * (i / 12.0)
        pts.append((round(r * math.cos(a), 5), 0.0, round(-r * math.sin(a), 5)))
    return [("ColConeCap", "convex", pts)]


TSCN_SPECS: dict[str, tuple[str, list[tuple[str, str]], list[tuple[str, str, object]]]] = {
    "gothic_roof_barrel_vault_4m": (
        "GothicRoofBarrelVault4m",
        [
            ("gothic_roof_barrel_vault_4m_masonry", "masonry"),
            ("gothic_roof_barrel_vault_4m_ribs", "stone"),
        ],
        [
            ("ColVaultCap", "box", ((4.0, 0.36, 4.0), (0.0, 3.42, 0.0))),
            ("ColSpringNorth", "box", ((4.0, 0.80, 0.34), (0.0, 0.40, -1.83))),
            ("ColSpringSouth", "box", ((4.0, 0.80, 0.34), (0.0, 0.40, 1.83))),
        ],
    ),
    "gothic_roof_corner_arch": (
        "GothicRoofCornerArch",
        [
            ("gothic_roof_corner_arch_masonry", "masonry"),
            ("gothic_roof_corner_arch_trim", "stone"),
        ],
        _corner_arch_colliders(),
    ),
    "gothic_roof_tower_drum": (
        "GothicRoofTowerDrum",
        [
            ("gothic_roof_tower_drum_masonry", "masonry"),
            ("gothic_roof_tower_drum_trim", "stone"),
            ("gothic_roof_tower_drum_iron", "iron"),
        ],
        _tower_drum_colliders(),
    ),
    "gothic_roof_tower_cap": (
        "GothicRoofTowerCap",
        [
            ("gothic_roof_tower_cap_roof", "slate"),
            ("gothic_roof_tower_cap_finial", "iron"),
        ],
        _tower_cap_colliders(),
    ),
    "gothic_roof_deck_slab": (
        "GothicRoofDeckSlab",
        [
            ("gothic_roof_deck_slab_concrete", "concrete"),
            ("gothic_roof_deck_slab_stone", "stone"),
            ("gothic_roof_deck_slab_iron", "iron"),
        ],
        [("ColDeckSlab", "box", ((8.0, 0.4, 8.0), (0.0, 0.2, 0.0)))],
    ),
}


def write_tscn(slug: str) -> None:
    root_name, meshes, cols = TSCN_SPECS[slug]
    roles = list(dict.fromkeys(role for _, role in meshes))
    load_steps = 2 + len(roles) + len(cols)

    lines: list[str] = [f"[gd_scene load_steps={load_steps} format=3]", ""]
    lines.append(
        f'[ext_resource type="PackedScene" path="res://assets/models/industrial_gothic_kit/{slug}.glb" id="1_model"]'
    )

    role_ids: dict[str, str] = {}
    for idx, role in enumerate(roles, start=2):
        m_path = MAT_PATHS[role]
        m_uid = _read_tres_uid(m_path)
        uid_attr = f' uid="{m_uid}"' if m_uid else ""
        rid = f"{idx}_{role}"
        role_ids[role] = rid
        lines.append(f'[ext_resource type="Material"{uid_attr} path="{m_path}" id="{rid}"]')

    lines.append("")
    for cname, ctype, cdata in cols:
        if ctype == "box":
            (sx, sy, sz), _ = cdata  # type: ignore[misc]
            lines.append(f'[sub_resource type="BoxShape3D" id="Shape_{cname}"]')
            lines.append(f"size = Vector3({sx}, {sy}, {sz})")
        else:
            pts = cdata  # type: ignore[assignment]
            flat = ", ".join(f"{x}, {y}, {z}" for (x, y, z) in pts)  # type: ignore[misc]
            lines.append(f'[sub_resource type="ConvexPolygonShape3D" id="Shape_{cname}"]')
            lines.append(f"points = PackedVector3Array({flat})")
        lines.append("")

    lines.append(f'[node name="{root_name}" type="StaticBody3D"]')
    lines.append("collision_layer = 1")
    lines.append("collision_mask = 0")
    lines.append("")
    lines.append('[node name="Model" parent="." instance=ExtResource("1_model")]')
    lines.append("")

    for idx, (m_node, role) in enumerate(meshes):
        lines.append(f'[node name="{m_node}" parent="Model" index="{idx}"]')
        lines.append("layers = 1")
        lines.append(f'material_override = ExtResource("{role_ids[role]}")')
        lines.append("")

    for cname, ctype, cdata in cols:
        lines.append(f'[node name="{cname}" type="CollisionShape3D" parent="."]')
        if ctype == "box":
            _, (px, py, pz) = cdata  # type: ignore[misc]
            if (px, py, pz) != (0.0, 0.0, 0.0):
                lines.append(f"transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, {px}, {py}, {pz})")
        lines.append(f'shape = SubResource("Shape_{cname}")')
        lines.append("")

    lines.append('[editable path="Model"]')
    out_tscn = PROP_OUT_DIR / f"{slug}.tscn"
    out_tscn.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"[RoofKit] Wrote {out_tscn}")


BUILDERS: dict[str, callable] = {
    "gothic_roof_barrel_vault_4m": build_barrel_vault_4m,
    "gothic_roof_corner_arch": build_corner_arch,
    "gothic_roof_tower_drum": build_tower_drum,
    "gothic_roof_tower_cap": build_tower_cap,
    "gothic_roof_deck_slab": build_deck_slab,
}


def main() -> None:
    MODEL_OUT_DIR.mkdir(parents=True, exist_ok=True)
    PROP_OUT_DIR.mkdir(parents=True, exist_ok=True)
    _write_slate_roof_tres()

    depsgraph = bpy.context.evaluated_depsgraph_get()
    for slug, builder in BUILDERS.items():
        clean_scene()
        objs = builder()
        total_tris = 0
        mins = Vector((1e9, 1e9, 1e9))
        maxs = Vector((-1e9, -1e9, -1e9))
        for obj in objs:
            eval_obj = obj.evaluated_get(depsgraph)
            m = eval_obj.to_mesh()
            m.calc_loop_triangles()
            total_tris += len(m.loop_triangles)
            eval_obj.to_mesh_clear()
            for c in obj.bound_box:
                w = obj.matrix_world @ Vector(c)
                mins.x, mins.y, mins.z = min(mins.x, w.x), min(mins.y, w.y), min(mins.z, w.z)
                maxs.x, maxs.y, maxs.z = max(maxs.x, w.x), max(maxs.y, w.y), max(maxs.z, w.z)

        glb_path = MODEL_OUT_DIR / f"{slug}.glb"
        export_godot_glb(glb_path, export_animations=False)
        write_tscn(slug)
        size = maxs - mins
        print(
            f"[RoofKit] {slug}: tris={total_tris} "
            f"blender_dims=({size.x:.3f}, {size.y:.3f}, {size.z:.3f}) "
            f"min=({mins.x:.3f}, {mins.y:.3f}, {mins.z:.3f}) "
            f"max=({maxs.x:.3f}, {maxs.y:.3f}, {maxs.z:.3f})"
        )


if __name__ == "__main__":
    main()
