"""Procedural Blender generator for concrete floor hole slab with rebar + rubble pack.

Generates 6 game-ready GLBs under assets/models/concrete_floor_hole/:
- concrete_floor_hole.glb       (4.0 x 4.0 x 0.35 m modular slab, ~2.1 m jagged hole + bent rebar)
- concrete_rubble_mound.glb     (~2.4 x 2.0 x 0.65 m fallen debris mound with embedded rebar)
- concrete_rubble_slab_a.glb    (~1.05 x 0.85 x 0.34 m fallen slab chunk with rebar)
- concrete_rubble_chunk_b.glb   (~0.68 x 0.55 x 0.38 m heavy concrete block with rebar stub)
- concrete_rubble_chunk_c.glb   (~0.48 x 0.42 x 0.28 m jagged concrete chunk)
- concrete_rubble_cluster_d.glb (~0.85 x 0.72 x 0.22 m small rubble scatter cluster)

Run headless:
    /snap/bin/blender --background --python tools/blender/props/concrete_floor_hole_kit.py
"""

from __future__ import annotations

import json
import math
import random
import sys
from pathlib import Path
from typing import Any

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

REPO_ROOT: Path = Path(__file__).resolve().parents[3]
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from tools.blender.common.exporter import clean_scene, export_godot_glb

OUT_DIR: Path = REPO_ROOT / "assets" / "models" / "concrete_floor_hole"

# Material preview specs (Godot .tscn overrides these with project ORMMaterial3Ds)
MAT_PREVIEW: dict[str, tuple[tuple[float, float, float, float], float, float]] = {
    "factory_floor_slab": ((0.44, 0.44, 0.42, 1.0), 0.86, 0.0),
    "aggregate_concrete": ((0.34, 0.33, 0.31, 1.0), 0.94, 0.0),
    "rusted_steel": ((0.28, 0.13, 0.07, 1.0), 0.68, 0.75),
}


def _make_material(name: str) -> bpy.types.Material:
    mat = bpy.data.materials.get(name)
    if mat is not None:
        return mat
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf is not None:
        color, rough, metal = MAT_PREVIEW[name]
        bsdf.inputs["Base Color"].default_value = color
        bsdf.inputs["Roughness"].default_value = rough
        bsdf.inputs["Metallic"].default_value = metal
    return mat


def _finalize_mesh_object(
    name: str,
    bm: bmesh.types.BMesh,
    mat_name: str,
    smooth: bool = False,
) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()

    mesh.polygons.foreach_set("use_smooth", [smooth] * len(mesh.polygons))

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(_make_material(mat_name))

    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66.0), island_margin=0.02)
    bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    return obj


def _scene_stats(objs: list[bpy.types.Object]) -> dict[str, Any]:
    total_tris = 0
    min_v = Vector((1e9, 1e9, 1e9))
    max_v = Vector((-1e9, -1e9, -1e9))
    uv_layers = 0
    for obj in objs:
        if obj.type != "MESH":
            continue
        mesh = obj.data
        uv_layers = max(uv_layers, len(mesh.uv_layers))
        for poly in mesh.polygons:
            total_tris += max(1, len(poly.vertices) - 2)
        for corner in obj.bound_box:
            w = obj.matrix_world @ Vector(corner)
            min_v.x = min(min_v.x, w.x)
            min_v.y = min(min_v.y, w.y)
            min_v.z = min(min_v.z, w.z)
            max_v.x = max(max_v.x, w.x)
            max_v.y = max(max_v.y, w.y)
            max_v.z = max(max_v.z, w.z)
    dims = max_v - min_v
    return {
        "tri_count": total_tris,
        "uv_layers": uv_layers,
        # Exported with Y-up: Godot (X, Y, Z) = Blender (X, Z, -Y)
        "dimensions_m": [round(dims.x, 3), round(dims.z, 3), round(dims.y, 3)],
        "meshes": [obj.name for obj in objs if obj.type == "MESH"],
    }


def _add_bent_rebar(
    bm: bmesh.types.BMesh,
    points: list[Vector],
    radius: float = 0.013,
    sides: int = 6,
) -> None:
    """Extrude a faceted bent rebar rod along 3D polyline points with capped ends."""
    if len(points) < 2:
        return
    rings: list[list[bmesh.types.BMVert]] = []
    for i, pt in enumerate(points):
        if i == 0:
            tangent = (points[1] - points[0]).normalized()
        elif i == len(points) - 1:
            tangent = (points[-1] - points[-2]).normalized()
        else:
            tangent = (points[i + 1] - points[i - 1]).normalized()
        if tangent.length < 1e-6:
            tangent = Vector((1.0, 0.0, 0.0))

        ref = Vector((0.0, 0.0, 1.0)) if abs(tangent.z) < 0.9 else Vector((1.0, 0.0, 0.0))
        binorm = tangent.cross(ref).normalized()
        norm = binorm.cross(tangent).normalized()

        # Subtle rib swell on alternating segments
        r = radius * (1.12 if (i % 2 == 1 and 0 < i < len(points) - 1) else 1.0)
        ring: list[bmesh.types.BMVert] = []
        for s in range(sides):
            ang = (2.0 * math.pi * s) / sides
            offset = (math.cos(ang) * norm + math.sin(ang) * binorm) * r
            ring.append(bm.verts.new(pt + offset))
        rings.append(ring)

    for i in range(len(rings) - 1):
        r0 = rings[i]
        r1 = rings[i + 1]
        for s in range(sides):
            sn = (s + 1) % sides
            try:
                bm.faces.new((r0[s], r0[sn], r1[sn], r1[s]))
            except ValueError:
                pass

    # Cap ends
    try:
        bm.faces.new(list(reversed(rings[0])))
    except ValueError:
        pass
    try:
        bm.faces.new(rings[-1])
    except ValueError:
        pass


def _add_rock_chunk(
    bm: bmesh.types.BMesh,
    center: Vector,
    scale: Vector,
    rot: Euler,
    rng: random.Random,
    subdivisions: int = 2,
    jaggedness: float = 0.24,
    flatten_bottom: bool = False,
) -> None:
    """Create an angular fractured concrete chunk via displaced icosphere."""
    ret = bmesh.ops.create_icosphere(bm, subdivisions=subdivisions, radius=0.5)
    verts: list[bmesh.types.BMVert] = ret["verts"]

    # Low-frequency deterministic rock planes for angular concrete cleavage
    planes: list[tuple[Vector, float]] = []
    for _ in range(5):
        n = Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1))).normalized()
        planes.append((n, rng.uniform(0.28, 0.44)))

    rot_mat = rot.to_matrix().to_4x4()
    for v in verts:
        p = v.co.copy()
        # Cleave against random fracture planes
        for pn, pd in planes:
            dot = p.dot(pn)
            if dot > pd:
                p -= pn * (dot - pd) * 0.72
        # Add jagged noise
        jitter = 1.0 + rng.uniform(-jaggedness, jaggedness)
        p *= jitter
        p = Vector((p.x * scale.x, p.y * scale.y, p.z * scale.z))
        p = rot_mat @ p
        p += center
        if flatten_bottom and p.z < 0.0:
            p.z = 0.0
        v.co = p


def _square_perimeter_points(half_size: float, n_per_side: int) -> list[Vector]:
    """Generate 4 * n_per_side CCW points around a square starting at angle -45 deg (SE -> NE -> NW -> SW)."""
    pts: list[Vector] = []
    # Right edge (+X): y from -half to +half
    for i in range(n_per_side):
        t = i / n_per_side
        pts.append(Vector((half_size, -half_size + 2.0 * half_size * t, 0.0)))
    # Top edge (+Y): x from +half to -half
    for i in range(n_per_side):
        t = i / n_per_side
        pts.append(Vector((half_size - 2.0 * half_size * t, half_size, 0.0)))
    # Left edge (-X): y from +half to -half
    for i in range(n_per_side):
        t = i / n_per_side
        pts.append(Vector((-half_size, half_size - 2.0 * half_size * t, 0.0)))
    # Bottom edge (-Y): x from -half to +half
    for i in range(n_per_side):
        t = i / n_per_side
        pts.append(Vector((-half_size + 2.0 * half_size * t, -half_size, 0.0)))
    return pts


def build_concrete_floor_hole() -> dict[str, Any]:
    """Build 4.0 x 4.0 x 0.35 m modular floor slab with ~2.1 m jagged hole and bent rebar."""
    clean_scene()
    rng = random.Random(2026)

    half_size = 2.0
    thickness = 0.35
    n_per_side = 8
    n_ring = n_per_side * 4  # 32 radial segments

    outer_xy = _square_perimeter_points(half_size, n_per_side)

    # Generate jagged oval-ish hole radius per angle matching outer_xy directions
    hole_top_xy: list[Vector] = []
    hole_bot_xy: list[Vector] = []
    spall_top_xy: list[Vector] = []

    for p_out in outer_xy:
        ang = math.atan2(p_out.y, p_out.x)
        # Organic multi-harmonic jagged hole (~1.05 - 1.24 m radius -> ~2.1 - 2.4 m diameter)
        base_r = (
            1.12
            + 0.07 * math.cos(2.0 * ang - 0.5)
            + 0.06 * math.sin(3.0 * ang + 0.9)
            + 0.04 * math.cos(5.0 * ang - 1.2)
            + rng.uniform(-0.05, 0.05)
        )
        base_r = max(0.98, min(1.32, base_r))
        dir_v = Vector((math.cos(ang), math.sin(ang), 0.0))

        # Top rim is slightly wider (crater spalling from collapse) than bottom rim
        r_top = base_r + rng.uniform(0.03, 0.11)
        r_bot = base_r + rng.uniform(-0.04, 0.04)
        r_spall = min(half_size - 0.25, r_top + rng.uniform(0.16, 0.30))

        hole_top_xy.append(dir_v * r_top)
        hole_bot_xy.append(dir_v * r_bot)
        spall_top_xy.append(dir_v * r_spall)

    # 1. Slab shell mesh (top surface, spall lip, bottom surface, 4 outer edges)
    bm_slab = bmesh.new()
    v_out_top = [bm_slab.verts.new(Vector((p.x, p.y, 0.0))) for p in outer_xy]
    v_out_bot = [bm_slab.verts.new(Vector((p.x, p.y, -thickness))) for p in outer_xy]
    v_spall_top = [
        bm_slab.verts.new(Vector((p.x, p.y, rng.uniform(-0.010, -0.002))))
        for p in spall_top_xy
    ]
    v_hole_top = [
        bm_slab.verts.new(Vector((p.x, p.y, rng.uniform(-0.032, -0.012))))
        for p in hole_top_xy
    ]
    v_hole_bot = [
        bm_slab.verts.new(Vector((p.x, p.y, -thickness + rng.uniform(0.005, 0.025))))
        for p in hole_bot_xy
    ]

    for i in range(n_ring):
        inext = (i + 1) % n_ring
        # Top outer deck
        bm_slab.faces.new((v_out_top[i], v_out_top[inext], v_spall_top[inext], v_spall_top[i]))
        # Top spalled lip sloping slightly into the hole
        bm_slab.faces.new((v_spall_top[i], v_spall_top[inext], v_hole_top[inext], v_hole_top[i]))
        # Bottom ceiling face (winding reversed for -Z normal)
        bm_slab.faces.new((v_out_bot[inext], v_out_bot[i], v_hole_bot[i], v_hole_bot[inext]))
        # Outer vertical slab edge
        bm_slab.faces.new((v_out_bot[i], v_out_bot[inext], v_out_top[inext], v_out_top[i]))

    slab_obj = _finalize_mesh_object("concrete_floor_hole_slab", bm_slab, "factory_floor_slab")

    # 2. Fractured concrete inner wall + clinging concrete chunks
    bm_frac = bmesh.new()
    # 4 vertical rings from top rim to bottom rim for craggy cross-section
    z_fracs = [0.0, 0.32, 0.68, 1.0]
    wall_rings: list[list[bmesh.types.BMVert]] = []

    # Read exact top/bot Z from slab vertices so seam is watertight
    top_pts = [Vector((hole_top_xy[i].x, hole_top_xy[i].y, -0.022)) for i in range(n_ring)]
    bot_pts = [Vector((hole_bot_xy[i].x, hole_bot_xy[i].y, -thickness + 0.015)) for i in range(n_ring)]

    for r_idx, t in enumerate(z_fracs):
        ring: list[bmesh.types.BMVert] = []
        for i in range(n_ring):
            base_pt = top_pts[i].lerp(bot_pts[i], t)
            if 0 < r_idx < len(z_fracs) - 1:
                radial = Vector((base_pt.x, base_pt.y, 0.0)).normalized()
                # Craggy inward/outward rock strata
                disp_r = rng.uniform(-0.075, 0.065)
                disp_z = rng.uniform(-0.022, 0.022)
                base_pt += radial * disp_r + Vector((0.0, 0.0, disp_z))
            ring.append(bm_frac.verts.new(base_pt))
        wall_rings.append(ring)

    for r_idx in range(len(wall_rings) - 1):
        r0 = wall_rings[r_idx]
        r1 = wall_rings[r_idx + 1]
        for i in range(n_ring):
            inext = (i + 1) % n_ring
            # Winding faces inward toward hole center
            bm_frac.faces.new((r0[i], r0[inext], r1[inext], r1[i]))

    # Add 14 jagged clinging concrete chunks along the broken rim
    for i in range(0, n_ring, 2):
        if rng.random() < 0.15:
            continue
        pt = top_pts[i].lerp(bot_pts[i], rng.uniform(0.18, 0.78))
        radial = Vector((pt.x, pt.y, 0.0)).normalized()
        chunk_pos = pt - radial * rng.uniform(0.01, 0.05)
        chunk_scale = Vector((
            rng.uniform(0.14, 0.28),
            rng.uniform(0.12, 0.24),
            rng.uniform(0.09, 0.18),
        ))
        rot = Euler((rng.uniform(-0.5, 0.5), rng.uniform(-0.5, 0.5), rng.uniform(0, math.tau)))
        _add_rock_chunk(bm_frac, chunk_pos, chunk_scale, rot, rng, subdivisions=1, jaggedness=0.22)

    frac_obj = _finalize_mesh_object("concrete_floor_hole_fracture", bm_frac, "aggregate_concrete")

    # 3. Exposed bent rebar rods emerging from fractured edges (orthogonal X/Y rebar mat)
    bm_rebar = bmesh.new()
    # Place rebar along realistic ~0.34 m concrete reinforcement grid intervals
    grid_offsets = [-0.96, -0.64, -0.32, 0.0, 0.32, 0.64, 0.96]

    def _find_rim_radius_at_angle(ang: float) -> float:
        # Interpolate approximate hole rim radius at angle
        best_r = 1.12
        best_diff = 1e9
        for p in hole_top_xy:
            pa = math.atan2(p.y, p.x)
            diff = abs(math.atan2(math.sin(ang - pa), math.cos(ang - pa)))
            if diff < best_diff:
                best_diff = diff
                best_r = p.length
        return best_r

    # X-aligned rebar rods (protruding from left -X and right +X edges of hole)
    for y_val in grid_offsets:
        for sign in (-1.0, 1.0):
            # Approximate X on rim at this Y
            if abs(y_val) >= 1.04:
                continue
            approx_x = sign * math.sqrt(max(0.05, 1.12 * 1.12 - y_val * y_val))
            ang = math.atan2(y_val, approx_x)
            rim_r = _find_rim_radius_at_angle(ang)
            if abs(y_val) >= rim_r - 0.08:
                continue
            rim_x = sign * math.sqrt(max(0.04, rim_r * rim_r - y_val * y_val))
            inward_dir = Vector((-sign, 0.0, 0.0))

            z_embed = rng.uniform(-0.24, -0.14)
            protrude = rng.uniform(0.18, 0.34)
            bend_down = rng.uniform(0.07, 0.22)
            lat_twist = rng.uniform(-0.07, 0.07)

            p0 = Vector((rim_x + sign * 0.12, y_val, z_embed))
            p1 = Vector((rim_x, y_val, z_embed))
            p2 = p1 + inward_dir * (protrude * 0.45) + Vector((0.0, lat_twist * 0.3, -bend_down * 0.25))
            p3 = p1 + inward_dir * protrude + Vector((0.0, lat_twist, -bend_down))
            _add_bent_rebar(bm_rebar, [p0, p1, p2, p3], radius=rng.uniform(0.011, 0.015), sides=6)

    # Y-aligned rebar rods (protruding from front -Y and back +Y edges of hole)
    for x_val in grid_offsets:
        for sign in (-1.0, 1.0):
            if abs(x_val) >= 1.02:
                continue
            approx_y = sign * math.sqrt(max(0.05, 1.12 * 1.12 - x_val * x_val))
            ang = math.atan2(approx_y, x_val)
            rim_r = _find_rim_radius_at_angle(ang)
            if abs(x_val) >= rim_r - 0.08:
                continue
            rim_y = sign * math.sqrt(max(0.04, rim_r * rim_r - x_val * x_val))
            inward_dir = Vector((0.0, -sign, 0.0))

            # Secondary rebar layer slightly higher than X-rods so they cross authentically
            z_embed = rng.uniform(-0.16, -0.09)
            protrude = rng.uniform(0.16, 0.32)
            bend_down = rng.uniform(0.06, 0.20)
            lat_twist = rng.uniform(-0.07, 0.07)

            p0 = Vector((x_val, rim_y + sign * 0.12, z_embed))
            p1 = Vector((x_val, rim_y, z_embed))
            p2 = p1 + inward_dir * (protrude * 0.48) + Vector((lat_twist * 0.3, 0.0, -bend_down * 0.28))
            p3 = p1 + inward_dir * protrude + Vector((lat_twist, 0.0, -bend_down))
            _add_bent_rebar(bm_rebar, [p0, p1, p2, p3], radius=rng.uniform(0.011, 0.014), sides=6)

    rebar_obj = _finalize_mesh_object("concrete_floor_hole_rebar", bm_rebar, "rusted_steel")

    objs = [slab_obj, frac_obj, rebar_obj]
    stats = _scene_stats(objs)
    export_godot_glb(OUT_DIR / "concrete_floor_hole.glb", export_animations=False)
    stats["collision_hint"] = "4-box StaticBody3D perimeter around hole opening; rebar visual-only"
    return stats


def _add_broken_slab_fragment(
    bm_top: bmesh.types.BMesh,
    bm_frac: bmesh.types.BMesh,
    center: Vector,
    size_xy: tuple[float, float],
    thickness: float,
    rot: Euler,
    rng: random.Random,
    n_verts: int = 9,
) -> list[Vector]:
    """Build a jagged polygonal slab chunk (flat top surface + fractured concrete body).

    Returns world-space rim anchor points for attaching bent rebar rods.
    """
    rx, ry = size_xy[0] * 0.5, size_xy[1] * 0.5
    local_ring: list[Vector] = []
    for i in range(n_verts):
        ang = (math.tau * i) / n_verts + rng.uniform(-0.12, 0.12)
        r_var = rng.uniform(0.76, 1.12)
        local_ring.append(Vector((math.cos(ang) * rx * r_var, math.sin(ang) * ry * r_var, 0.0)))

    xform = Matrix.Translation(center) @ rot.to_matrix().to_4x4()
    half_t = thickness * 0.5

    # Top flat cap in bm_top
    top_verts_cap = [bm_top.verts.new(xform @ Vector((p.x, p.y, half_t))) for p in local_ring]
    bm_top.faces.new(top_verts_cap)

    # Fractured sides + bottom in bm_frac
    top_v = [bm_frac.verts.new(xform @ Vector((p.x, p.y, half_t))) for p in local_ring]
    mid_v = [
        bm_frac.verts.new(
            xform
            @ Vector((
                p.x * rng.uniform(0.92, 1.12),
                p.y * rng.uniform(0.92, 1.12),
                rng.uniform(-half_t * 0.25, half_t * 0.25),
            ))
        )
        for p in local_ring
    ]
    bot_v = [
        bm_frac.verts.new(
            xform
            @ Vector((
                p.x * rng.uniform(0.84, 1.06),
                p.y * rng.uniform(0.84, 1.06),
                -half_t + rng.uniform(-0.02, 0.02),
            ))
        )
        for p in local_ring
    ]

    for i in range(n_verts):
        inext = (i + 1) % n_verts
        bm_frac.faces.new((top_v[i], mid_v[i], mid_v[inext], top_v[inext]))
        bm_frac.faces.new((mid_v[i], bot_v[i], bot_v[inext], mid_v[inext]))
    bm_frac.faces.new(list(reversed(bot_v)))

    return [v.co.copy() for v in mid_v]


def build_rubble_mound() -> dict[str, Any]:
    """Build large fallen concrete debris mound (~2.4 x 2.0 x 0.65 m) with embedded rebar."""
    clean_scene()
    rng = random.Random(3001)

    bm_frac = bmesh.new()
    bm_top = bmesh.new()
    bm_rebar = bmesh.new()

    # Broad rubble talus base mound (flattened bottom at Z=0)
    base_clusters = [
        (Vector((0.0, 0.0, 0.16)), Vector((1.75, 1.45, 0.50))),
        (Vector((-0.55, 0.30, 0.12)), Vector((1.10, 0.95, 0.36))),
        (Vector((0.60, -0.25, 0.13)), Vector((1.15, 0.90, 0.38))),
        (Vector((0.10, 0.52, 0.10)), Vector((0.95, 0.78, 0.30))),
        (Vector((-0.35, -0.48, 0.11)), Vector((0.92, 0.80, 0.32))),
    ]
    for pos, scl in base_clusters:
        rot = Euler((rng.uniform(-0.2, 0.2), rng.uniform(-0.2, 0.2), rng.uniform(0, math.tau)))
        _add_rock_chunk(
            bm_frac, pos, scl, rot, rng, subdivisions=2, jaggedness=0.22, flatten_bottom=True
        )

    # 3 prominent fallen floor slab fragments resting tilted on top of the mound
    slab_specs = [
        (Vector((-0.22, 0.08, 0.38)), (0.98, 0.76), 0.24, Euler((0.28, -0.24, 0.45))),
        (Vector((0.46, -0.18, 0.30)), (0.84, 0.68), 0.22, Euler((-0.32, 0.26, -0.85))),
        (Vector((-0.15, -0.45, 0.25)), (0.72, 0.56), 0.20, Euler((0.36, 0.18, 1.75))),
    ]
    for pos, size_xy, thick, rot in slab_specs:
        anchors = _add_broken_slab_fragment(bm_top, bm_frac, pos, size_xy, thick, rot, rng, n_verts=8)
        # Attach 3 bent rebar rods per major slab piece
        for k in range(3):
            a = anchors[(k * 3) % len(anchors)]
            out_dir = (a - pos).normalized()
            out_dir.z = max(-0.15, out_dir.z + rng.uniform(0.10, 0.45))
            out_dir.normalize()
            length = rng.uniform(0.28, 0.52)
            p0 = a - out_dir * 0.12
            p1 = a
            p2 = a + out_dir * (length * 0.55) + Vector((0.0, 0.0, rng.uniform(-0.04, 0.08)))
            p3 = a + out_dir * length + Vector((rng.uniform(-0.09, 0.09), rng.uniform(-0.09, 0.09), rng.uniform(-0.12, 0.04)))
            p3.z = max(0.03, p3.z)
            _add_bent_rebar(bm_rebar, [p0, p1, p2, p3], radius=0.013, sides=6)

    # 10 smaller skirt concrete chunks scattered around the mound perimeter
    for i in range(10):
        ang = (math.tau * i) / 10.0 + rng.uniform(-0.22, 0.22)
        dist = rng.uniform(0.68, 1.08)
        cx = math.cos(ang) * dist
        cy = math.sin(ang) * dist * 0.85
        sz = rng.uniform(0.16, 0.34)
        rot = Euler((rng.uniform(0, math.tau), rng.uniform(0, math.tau), rng.uniform(0, math.tau)))
        _add_rock_chunk(
            bm_frac,
            Vector((cx, cy, sz * 0.35)),
            Vector((sz * 1.25, sz * 1.0, sz * 0.72)),
            rot,
            rng,
            subdivisions=1,
            jaggedness=0.25,
            flatten_bottom=True,
        )

    frac_obj = _finalize_mesh_object("concrete_rubble_mound_concrete", bm_frac, "aggregate_concrete")
    top_obj = _finalize_mesh_object("concrete_rubble_mound_slab_top", bm_top, "factory_floor_slab")
    rebar_obj = _finalize_mesh_object("concrete_rubble_mound_rebar", bm_rebar, "rusted_steel")

    objs = [frac_obj, top_obj, rebar_obj]
    stats = _scene_stats(objs)
    export_godot_glb(OUT_DIR / "concrete_rubble_mound.glb", export_animations=False)
    stats["collision_hint"] = "BoxShape3D or ConvexPolygonShape3D covering mound volume"
    return stats


def build_rubble_slab_a() -> dict[str, Any]:
    """Build large broken floor slab chunk (~1.05 x 0.85 x 0.34 m) with 3 bent rebar rods."""
    clean_scene()
    rng = random.Random(3002)

    bm_top = bmesh.new()
    bm_frac = bmesh.new()
    bm_rebar = bmesh.new()

    center = Vector((0.0, 0.0, 0.16))
    anchors = _add_broken_slab_fragment(
        bm_top, bm_frac, center, (1.02, 0.84), 0.30, Euler((0.06, -0.05, 0.2)), rng, n_verts=10
    )
    # Add 2 clinging underside fracture lumps so bottom sits grounded on Z=0
    for dx, dy in ((-0.18, 0.12), (0.20, -0.14)):
        _add_rock_chunk(
            bm_frac,
            Vector((dx, dy, 0.09)),
            Vector((0.46, 0.38, 0.20)),
            Euler((0.1, -0.1, rng.uniform(0, math.tau))),
            rng,
            subdivisions=1,
            jaggedness=0.20,
            flatten_bottom=True,
        )

    for idx in (0, 3, 6):
        a = anchors[idx]
        out_dir = (a - center).normalized()
        out_dir.z = rng.uniform(0.05, 0.28)
        out_dir.normalize()
        length = rng.uniform(0.24, 0.42)
        p0 = a - out_dir * 0.10
        p1 = a
        p2 = a + out_dir * (length * 0.5) + Vector((0.0, 0.0, 0.03))
        p3 = a + out_dir * length + Vector((rng.uniform(-0.07, 0.07), rng.uniform(-0.07, 0.07), rng.uniform(-0.08, 0.06)))
        p3.z = max(0.04, p3.z)
        _add_bent_rebar(bm_rebar, [p0, p1, p2, p3], radius=0.013, sides=6)

    frac_obj = _finalize_mesh_object("concrete_rubble_slab_a_concrete", bm_frac, "aggregate_concrete")
    top_obj = _finalize_mesh_object("concrete_rubble_slab_a_slab_top", bm_top, "factory_floor_slab")
    rebar_obj = _finalize_mesh_object("concrete_rubble_slab_a_rebar", bm_rebar, "rusted_steel")

    objs = [frac_obj, top_obj, rebar_obj]
    stats = _scene_stats(objs)
    export_godot_glb(OUT_DIR / "concrete_rubble_slab_a.glb", export_animations=False)
    stats["collision_hint"] = "BoxShape3D (1.05, 0.34, 0.85)"
    return stats


def build_rubble_chunk_b() -> dict[str, Any]:
    """Build heavy angular broken concrete block (~0.68 x 0.55 x 0.38 m) with 1 bent rebar stub."""
    clean_scene()
    rng = random.Random(3003)

    bm_frac = bmesh.new()
    bm_rebar = bmesh.new()

    _add_rock_chunk(
        bm_frac,
        Vector((0.0, 0.0, 0.18)),
        Vector((0.72, 0.58, 0.42)),
        Euler((0.15, -0.20, 0.5)),
        rng,
        subdivisions=2,
        jaggedness=0.22,
        flatten_bottom=True,
    )
    _add_rock_chunk(
        bm_frac,
        Vector((0.18, 0.08, 0.12)),
        Vector((0.36, 0.32, 0.26)),
        Euler((-0.2, 0.1, 1.2)),
        rng,
        subdivisions=1,
        jaggedness=0.24,
        flatten_bottom=True,
    )

    p0 = Vector((0.05, 0.0, 0.22))
    p1 = Vector((0.26, 0.06, 0.26))
    p2 = Vector((0.40, 0.12, 0.31))
    p3 = Vector((0.52, 0.16, 0.24))
    _add_bent_rebar(bm_rebar, [p0, p1, p2, p3], radius=0.013, sides=6)

    frac_obj = _finalize_mesh_object("concrete_rubble_chunk_b_concrete", bm_frac, "aggregate_concrete")
    rebar_obj = _finalize_mesh_object("concrete_rubble_chunk_b_rebar", bm_rebar, "rusted_steel")

    objs = [frac_obj, rebar_obj]
    stats = _scene_stats(objs)
    export_godot_glb(OUT_DIR / "concrete_rubble_chunk_b.glb", export_animations=False)
    stats["collision_hint"] = "BoxShape3D (0.68, 0.38, 0.55)"
    return stats


def build_rubble_chunk_c() -> dict[str, Any]:
    """Build medium jagged concrete chunk (~0.48 x 0.42 x 0.28 m)."""
    clean_scene()
    rng = random.Random(3004)

    bm_frac = bmesh.new()
    _add_rock_chunk(
        bm_frac,
        Vector((0.0, 0.0, 0.14)),
        Vector((0.52, 0.44, 0.32)),
        Euler((-0.18, 0.25, 1.1)),
        rng,
        subdivisions=2,
        jaggedness=0.25,
        flatten_bottom=True,
    )

    frac_obj = _finalize_mesh_object("concrete_rubble_chunk_c_concrete", bm_frac, "aggregate_concrete")
    objs = [frac_obj]
    stats = _scene_stats(objs)
    export_godot_glb(OUT_DIR / "concrete_rubble_chunk_c.glb", export_animations=False)
    stats["collision_hint"] = "BoxShape3D (0.48, 0.28, 0.42)"
    return stats


def build_rubble_cluster_d() -> dict[str, Any]:
    """Build low scatter cluster of 6 small broken concrete stones (~0.85 x 0.72 x 0.22 m)."""
    clean_scene()
    rng = random.Random(3005)

    bm_frac = bmesh.new()
    stones = [
        (Vector((-0.24, 0.12, 0.09)), Vector((0.32, 0.26, 0.20))),
        (Vector((0.18, 0.18, 0.08)), Vector((0.28, 0.24, 0.18))),
        (Vector((0.02, -0.06, 0.10)), Vector((0.30, 0.25, 0.22))),
        (Vector((-0.16, -0.22, 0.07)), Vector((0.24, 0.20, 0.15))),
        (Vector((0.28, -0.16, 0.06)), Vector((0.22, 0.19, 0.14))),
        (Vector((-0.34, -0.05, 0.05)), Vector((0.18, 0.16, 0.12))),
    ]
    for pos, scl in stones:
        rot = Euler((rng.uniform(0, math.tau), rng.uniform(0, math.tau), rng.uniform(0, math.tau)))
        _add_rock_chunk(
            bm_frac, pos, scl, rot, rng, subdivisions=1, jaggedness=0.26, flatten_bottom=True
        )

    frac_obj = _finalize_mesh_object("concrete_rubble_cluster_d_concrete", bm_frac, "aggregate_concrete")
    objs = [frac_obj]
    stats = _scene_stats(objs)
    export_godot_glb(OUT_DIR / "concrete_rubble_cluster_d.glb", export_animations=False)
    stats["collision_hint"] = "BoxShape3D (0.85, 0.22, 0.72)"
    return stats


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    manifest: dict[str, Any] = {
        "kit": "concrete_floor_hole",
        "art_direction": "Gritty Semi-Realistic / Post-Soviet Industrial Gothic",
        "layer": "Layer 1 Environment",
        "materials": {
            "factory_floor_slab": "res://assets/materials/factory_floor_slab/factory_floor_slab.tres",
            "aggregate_concrete": "res://assets/materials/aggregate_concrete/aggregate_concrete.tres",
            "rusted_steel": "res://assets/materials/rusted_steel/rusted_steel.tres",
        },
        "assets": {},
    }

    builders = {
        "concrete_floor_hole": build_concrete_floor_hole,
        "concrete_rubble_mound": build_rubble_mound,
        "concrete_rubble_slab_a": build_rubble_slab_a,
        "concrete_rubble_chunk_b": build_rubble_chunk_b,
        "concrete_rubble_chunk_c": build_rubble_chunk_c,
        "concrete_rubble_cluster_d": build_rubble_cluster_d,
    }
    for slug, fn in builders.items():
        stats = fn()
        manifest["assets"][slug] = stats
        print(f"[KIT] {slug}: {stats['tri_count']} tris, dims={stats['dimensions_m']} m, uv={stats['uv_layers']}")

    manifest_path = OUT_DIR / "asset_manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"[KIT] Wrote manifest: {manifest_path}")


if __name__ == "__main__":
    main()
