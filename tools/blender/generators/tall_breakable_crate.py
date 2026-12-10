"""Headless Blender generator for Tall Breakable Wooden Crate + 8 plank gibs.

Builds a classic HL2/GameBanana-style framed wooden shipping crate (0.65m x 0.65m x 1.35m)
with corner posts, horizontal rails, recessed horizontal plank bays, mitered diagonal braces,
slatted lid, nailed battens, and explicit per-board grain-aligned UVs.

Exports to assets/models/breakable_tall_crate/:
  - tall_crate_intact.glb
  - tall_crate_gib_0.glb .. tall_crate_gib_7.glb
"""

from __future__ import annotations

import math
import os
import sys
import bpy
import bmesh
from mathutils import Matrix, Vector

_BLENDER_DIR: str = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
if _BLENDER_DIR not in sys.path:
    sys.path.insert(0, _BLENDER_DIR)

from common.garage_pbr import bevel_sharp_edges, load_project_pbr  # noqa: E402

REPO_ROOT: str = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
OUT_DIR: str = os.path.join(REPO_ROOT, "assets", "models", "breakable_tall_crate")

W: float = 0.65
D: float = 0.65
H: float = 1.35
POST_W: float = 0.068
BATTEN_T: float = 0.028
RAIL_H: float = 0.072
LID_H: float = 0.032
PLANK_T: float = 0.022
BRACE_T: float = 0.018
BRACE_W: float = 0.064
GAP: float = 0.002

NUM_PLANK_BANDS: int = 4
UV_U_SCALE: float = 0.85


def clear_scene() -> None:
    """Clear all objects and unused data-blocks from the Blender scene."""
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for col in (bpy.data.meshes, bpy.data.materials, bpy.data.images):
        for blk in list(col):
            if blk.users == 0:
                col.remove(blk)


def _merge_board_into(
    dst_bm: bmesh.types.BMesh,
    src_bm: bmesh.types.BMesh,
    mat_idx: int,
    u_axis: Vector,
    v_axis: Vector,
    w_axis: Vector,
    board_center: Vector,
    board_v_span: float,
    band_idx: int,
    u_offset: float,
) -> None:
    """Assign explicit per-board grain-aligned UVs on src_bm and merge it into dst_bm."""
    band_h = 1.0 / float(NUM_PLANK_BANDS)
    margin = 0.022
    v_lo = (band_idx % NUM_PLANK_BANDS) * band_h + margin
    v_hi = ((band_idx % NUM_PLANK_BANDS) + 1) * band_h - margin
    v_range = v_hi - v_lo
    half_v = max(board_v_span * 0.5, 1e-4)

    u_dir = u_axis.normalized()
    v_dir = v_axis.normalized()
    w_dir = w_axis.normalized()

    dst_uv = dst_bm.loops.layers.uv.verify()
    vert_map: dict[bmesh.types.BMVert, bmesh.types.BMVert] = {}
    for v in src_bm.verts:
        vert_map[v] = dst_bm.verts.new(v.co)

    for f in src_bm.faces:
        n = f.normal
        nu = abs(n.dot(u_dir))
        nv = abs(n.dot(v_dir))
        nw = abs(n.dot(w_dir))

        new_verts = [vert_map[v] for v in f.verts]
        try:
            nf = dst_bm.faces.new(new_verts)
        except ValueError:
            continue
        nf.material_index = mat_idx
        nf.smooth = False

        for loop in nf.loops:
            rel = loop.vert.co - board_center
            cu = rel.dot(u_dir)
            cv = rel.dot(v_dir)
            cw = rel.dot(w_dir)

            if nu >= nv and nu >= nw:
                # Cut end-grain face: map cross-section inside the plank band
                u_coord = u_offset + (cv / (2.0 * half_v)) * 0.14
                v_norm = 0.5 + (cw / (2.0 * half_v)) * 0.4
            elif nv >= nu and nv >= nw:
                # Long edge face along grain: U follows grain, V maps thickness into band center
                u_coord = u_offset + cu * UV_U_SCALE
                v_norm = 0.5 + (cw / (2.0 * half_v)) * 0.45
            else:
                # Main face: U strictly follows grain, V spans clean inside one plank band
                u_coord = u_offset + cu * UV_U_SCALE
                v_norm = 0.5 + (cv / (2.0 * half_v)) * 0.5

            v_coord = v_lo + max(0.0, min(1.0, v_norm)) * v_range
            loop[dst_uv].uv = (u_coord, v_coord)

    src_bm.free()


def add_board(
    dst_bm: bmesh.types.BMesh,
    p0: tuple[float, float, float],
    p1: tuple[float, float, float],
    u_axis: tuple[float, float, float],
    v_axis: tuple[float, float, float],
    w_axis: tuple[float, float, float],
    band_idx: int,
    u_offset: float,
    mat_idx: int = 0,
    bevel_offset: float = 0.0018,
) -> None:
    """Create a chamfered axis-aligned board with explicit grain-aligned UVs."""
    x0, y0, z0 = p0
    x1, y1, z1 = p1
    cx, cy, cz = (x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5
    sx, sy, sz = abs(x1 - x0), abs(y1 - y0), abs(z1 - z0)
    center = Vector((cx, cy, cz))

    bm = bmesh.new()
    mat = Matrix.Translation(center) @ Matrix.Diagonal((sx, sy, sz, 1.0))
    bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
    if bevel_offset > 0.0:
        bevel_sharp_edges(bm, offset=bevel_offset, angle_deg=35.0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    v_vec = Vector(v_axis).normalized()
    v_span = abs(v_vec.x) * sx + abs(v_vec.y) * sy + abs(v_vec.z) * sz
    _merge_board_into(
        dst_bm=dst_bm,
        src_bm=bm,
        mat_idx=mat_idx,
        u_axis=Vector(u_axis),
        v_axis=v_vec,
        w_axis=Vector(w_axis),
        board_center=center,
        board_v_span=v_span,
        band_idx=band_idx,
        u_offset=u_offset,
    )


def _clip_polygon_halfplane(
    poly: list[tuple[float, float]],
    nx: float,
    ny: float,
    d: float,
) -> list[tuple[float, float]]:
    """Clip 2D polygon to half-plane nx * x + ny * y <= d."""
    if not poly:
        return []
    out: list[tuple[float, float]] = []
    n = len(poly)
    for i in range(n):
        ax, ay = poly[i]
        bx, by = poly[(i + 1) % n]
        da = nx * ax + ny * ay - d
        db = nx * bx + ny * by - d
        in_a = da <= 1e-6
        in_b = db <= 1e-6
        if in_a and in_b:
            out.append((bx, by))
        elif in_a and not in_b:
            t = da / (da - db)
            out.append((ax + t * (bx - ax), ay + t * (by - ay)))
        elif not in_a and in_b:
            t = da / (da - db)
            out.append((ax + t * (bx - ax), ay + t * (by - ay)))
            out.append((bx, by))
    return out


def add_mitered_diagonal_brace(
    dst_bm: bmesh.types.BMesh,
    face_axis: str,
    face_sign: float,
    span_min: float,
    span_max: float,
    z_min: float,
    z_max: float,
    inner_pos: float,
    outer_pos: float,
    flip_diag: bool,
    band_idx: int,
    u_offset: float,
) -> None:
    """Build a mitered diagonal wooden brace neatly fitted inside a rectangular frame bay."""
    # Start with bay rectangle in 2D (span, z) and clip against diagonal strip half-planes
    poly: list[tuple[float, float]] = [
        (span_min, z_min),
        (span_max, z_min),
        (span_max, z_max),
        (span_min, z_max),
    ]
    p0 = (span_min, z_max if flip_diag else z_min)
    p1 = (span_max, z_min if flip_diag else z_max)
    dx = p1[0] - p0[0]
    dz = p1[1] - p0[1]
    length = math.hypot(dx, dz)
    if length < 1e-4:
        return
    ux, uz = dx / length, dz / length
    vx, vz = -uz, ux
    cx, cz = 0.5 * (p0[0] + p1[0]), 0.5 * (p0[1] + p1[1])
    half_bw = BRACE_W * 0.5

    # Clip to | (p - c) . v | <= half_bw
    cv_dot = cx * vx + cz * vz
    poly = _clip_polygon_halfplane(poly, vx, vz, cv_dot + half_bw)
    poly = _clip_polygon_halfplane(poly, -vx, -vz, -cv_dot + half_bw)
    if len(poly) < 3:
        return

    bm = bmesh.new()
    if face_axis == "Y":
        y0 = face_sign * inner_pos
        y1 = face_sign * outer_pos
        if y0 > y1:
            y0, y1 = y1, y0
        verts_a = [bm.verts.new((px, y0, pz)) for px, pz in poly]
        verts_b = [bm.verts.new((px, y1, pz)) for px, pz in poly]
        u_axis = Vector((ux, 0.0, uz))
        v_axis = Vector((vx, 0.0, vz))
        w_axis = Vector((0.0, 1.0, 0.0))
        center = Vector((cx, 0.5 * (y0 + y1), cz))
    else:
        x0 = face_sign * inner_pos
        x1 = face_sign * outer_pos
        if x0 > x1:
            x0, x1 = x1, x0
        verts_a = [bm.verts.new((x0, py, pz)) for py, pz in poly]
        verts_b = [bm.verts.new((x1, py, pz)) for py, pz in poly]
        u_axis = Vector((0.0, ux, uz))
        v_axis = Vector((0.0, vx, vz))
        w_axis = Vector((1.0, 0.0, 0.0))
        center = Vector((0.5 * (x0 + x1), cx, cz))

    bm.faces.new(list(reversed(verts_a)))
    bm.faces.new(verts_b)
    np_len = len(poly)
    for i in range(np_len):
        j = (i + 1) % np_len
        bm.faces.new((verts_a[i], verts_a[j], verts_b[j], verts_b[i]))

    bevel_sharp_edges(bm, offset=0.0015, angle_deg=35.0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    _merge_board_into(
        dst_bm=dst_bm,
        src_bm=bm,
        mat_idx=0,
        u_axis=u_axis,
        v_axis=v_axis,
        w_axis=w_axis,
        board_center=center,
        board_v_span=BRACE_W,
        band_idx=band_idx,
        u_offset=u_offset,
    )


def add_nail_head(
    dst_bm: bmesh.types.BMesh,
    pos: Vector,
    normal: Vector,
    mat_idx: int = 1,
) -> None:
    """Add a small weathered iron nail head proud of a batten surface."""
    n = normal.normalized()
    quat = Vector((0.0, 0.0, 1.0)).rotation_difference(n)
    xform = Matrix.Translation(pos + n * 0.0012) @ quat.to_matrix().to_4x4()
    res = bmesh.ops.create_cone(
        dst_bm,
        cap_ends=True,
        cap_tris=False,
        segments=6,
        radius1=0.0048,
        radius2=0.0038,
        depth=0.0028,
        matrix=xform,
    )
    uv = dst_bm.loops.layers.uv.verify()
    vset = set(res["verts"])
    for f in dst_bm.faces:
        if all(v in vset for v in f.verts):
            f.material_index = mat_idx
            f.smooth = False
            for loop in f.loops:
                loop[uv].uv = (0.5, 0.5)


def finalize_and_export(
    name: str,
    bm: bmesh.types.BMesh,
    mats: list[bpy.types.Material],
    filename: str,
) -> None:
    """Smooth shallow angles, finalize mesh, and export GLB."""
    os.makedirs(OUT_DIR, exist_ok=True)
    mesh = bpy.data.meshes.new(name)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = False
    thresh = math.radians(38.0)
    for e in bm.edges:
        if len(e.link_faces) == 2 and e.calc_face_angle(0.0) <= thresh:
            e.smooth = True
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    for m in mats:
        obj.data.materials.append(m)

    out_path = os.path.join(OUT_DIR, filename)
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format="GLB",
        use_selection=False,
        export_apply=True,
        export_yup=True,
        export_materials="EXPORT",
        export_normals=True,
        export_texcoords=True,
    )
    tris = sum(max(0, len(p.vertices) - 2) for p in mesh.polygons)
    print(f"[tall_breakable_crate] Exported: {out_path} ({tris} tris)")


def _load_crate_materials(include_nails: bool = True) -> list[bpy.types.Material]:
    m_wood = load_project_pbr(
        "aged_crate_wood",
        "M_TallCrate_Wood",
        metallic_fallback=0.0,
        roughness_fallback=0.75,
        normal_strength=0.20,
    )
    if not include_nails:
        return [m_wood]
    m_nail = load_project_pbr(
        "rusted_steel",
        "M_TallCrate_Nail",
        metallic_fallback=0.75,
        roughness_fallback=0.65,
        normal_strength=0.15,
    )
    return [m_wood, m_nail]


def build_intact() -> None:
    """Build intact framed wooden shipping crate (0.65m x 0.65m x 1.35m)."""
    clear_scene()
    mats = _load_crate_materials(include_nails=True)
    bm = bmesh.new()

    hw, hd = W * 0.5, D * 0.5
    body_top = H - LID_H - GAP
    recess_outer = hw - BATTEN_T
    recess_inner = recess_outer - PLANK_T

    # 1. Inner backing core so zero light leaks through 2mm plank gaps
    add_board(
        bm,
        (-recess_inner - 0.002, -recess_inner - 0.002, BATTEN_T),
        (recess_inner + 0.002, recess_inner + 0.002, body_top - 0.004),
        u_axis=(1.0, 0.0, 0.0),
        v_axis=(0.0, 0.0, 1.0),
        w_axis=(0.0, 1.0, 0.0),
        band_idx=3,
        u_offset=0.1,
        bevel_offset=0.0,
    )

    # 2. Four vertical corner posts (vertical grain along Z)
    post_idx = 0
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            x0 = sx * hw - (POST_W if sx > 0 else 0.0)
            x1 = sx * hw + (0.0 if sx > 0 else POST_W)
            y0 = sy * hd - (POST_W if sy > 0 else 0.0)
            y1 = sy * hd + (0.0 if sy > 0 else POST_W)
            add_board(
                bm,
                (min(x0, x1), min(y0, y1), 0.0),
                (max(x0, x1), max(y0, y1), body_top),
                u_axis=(0.0, 0.0, 1.0),
                v_axis=(1.0, 0.0, 0.0) if sy != 0 else (0.0, 1.0, 0.0),
                w_axis=(0.0, 1.0, 0.0),
                band_idx=post_idx,
                u_offset=0.17 * post_idx,
            )
            post_idx += 1

    # 3. Horizontal perimeter rails (bottom, middle, top) + nailed ends
    rx0, rx1 = -hw + POST_W + GAP, hw - POST_W - GAP
    ry0, ry1 = -hd + POST_W + GAP, hd - POST_W - GAP
    mid_z = (body_top - RAIL_H) * 0.5
    rail_tiers = (0.0, mid_z, body_top - RAIL_H)

    for t_idx, z_bot in enumerate(rail_tiers):
        z_top = z_bot + RAIL_H
        for s_idx, sy in enumerate((-1.0, 1.0)):
            y_in = sy * (hd - BATTEN_T)
            y_out = sy * hd
            add_board(
                bm,
                (rx0, min(y_in, y_out), z_bot),
                (rx1, max(y_in, y_out), z_top),
                u_axis=(1.0, 0.0, 0.0),
                v_axis=(0.0, 0.0, 1.0),
                w_axis=(0.0, 1.0, 0.0),
                band_idx=(t_idx + s_idx) % NUM_PLANK_BANDS,
                u_offset=0.23 * (t_idx + 2 * s_idx),
            )
            for nx_pos in (rx0 + 0.018, rx1 - 0.018):
                for nz_pos in (z_bot + 0.018, z_top - 0.018):
                    add_nail_head(bm, Vector((nx_pos, y_out, nz_pos)), Vector((0.0, sy, 0.0)))

        for s_idx, sx in enumerate((-1.0, 1.0)):
            x_in = sx * (hw - BATTEN_T)
            x_out = sx * hw
            add_board(
                bm,
                (min(x_in, x_out), ry0, z_bot),
                (max(x_in, x_out), ry1, z_top),
                u_axis=(0.0, 1.0, 0.0),
                v_axis=(0.0, 0.0, 1.0),
                w_axis=(1.0, 0.0, 0.0),
                band_idx=(t_idx + s_idx + 2) % NUM_PLANK_BANDS,
                u_offset=0.31 * (t_idx + 2 * s_idx + 1),
            )
            for ny_pos in (ry0 + 0.018, ry1 - 0.018):
                for nz_pos in (z_bot + 0.018, z_top - 0.018):
                    add_nail_head(bm, Vector((x_out, ny_pos, nz_pos)), Vector((sx, 0.0, 0.0)))

    # 4. Recessed horizontal planks + mitered diagonal braces inside lower & upper bays
    bays = (
        (rail_tiers[0] + RAIL_H + GAP, rail_tiers[1] - GAP, False),
        (rail_tiers[1] + RAIL_H + GAP, rail_tiers[2] - GAP, True),
    )
    planks_per_bay = 4
    bay_margin = 0.004

    for b_idx, (zb0, zb1, flip_diag) in enumerate(bays):
        bay_h = zb1 - zb0
        plank_h = (bay_h - (planks_per_bay - 1) * GAP) / float(planks_per_bay)

        for f_idx, sy in enumerate((-1.0, 1.0)):
            y_in = sy * recess_inner
            y_out = sy * recess_outer
            for p_i in range(planks_per_bay):
                pz0 = zb0 + p_i * (plank_h + GAP)
                pz1 = pz0 + plank_h
                add_board(
                    bm,
                    (rx0 - bay_margin, min(y_in, y_out), pz0),
                    (rx1 + bay_margin, max(y_in, y_out), pz1),
                    u_axis=(1.0, 0.0, 0.0),
                    v_axis=(0.0, 0.0, 1.0),
                    w_axis=(0.0, 1.0, 0.0),
                    band_idx=(p_i + b_idx + f_idx) % NUM_PLANK_BANDS,
                    u_offset=0.19 * p_i + 0.37 * b_idx + 0.11 * f_idx,
                    bevel_offset=0.0014,
                )
            add_mitered_diagonal_brace(
                bm,
                face_axis="Y",
                face_sign=sy,
                span_min=rx0,
                span_max=rx1,
                z_min=zb0,
                z_max=zb1,
                inner_pos=recess_outer - 0.001,
                outer_pos=recess_outer + BRACE_T,
                flip_diag=flip_diag,
                band_idx=(b_idx + f_idx + 1) % NUM_PLANK_BANDS,
                u_offset=0.41 * (b_idx + f_idx),
            )

        for f_idx, sx in enumerate((-1.0, 1.0)):
            x_in = sx * recess_inner
            x_out = sx * recess_outer
            for p_i in range(planks_per_bay):
                pz0 = zb0 + p_i * (plank_h + GAP)
                pz1 = pz0 + plank_h
                add_board(
                    bm,
                    (min(x_in, x_out), ry0 - bay_margin, pz0),
                    (max(x_in, x_out), ry1 + bay_margin, pz1),
                    u_axis=(0.0, 1.0, 0.0),
                    v_axis=(0.0, 0.0, 1.0),
                    w_axis=(1.0, 0.0, 0.0),
                    band_idx=(p_i + b_idx + f_idx + 2) % NUM_PLANK_BANDS,
                    u_offset=0.29 * p_i + 0.13 * b_idx + 0.21 * f_idx,
                    bevel_offset=0.0014,
                )
            add_mitered_diagonal_brace(
                bm,
                face_axis="X",
                face_sign=sx,
                span_min=ry0,
                span_max=ry1,
                z_min=zb0,
                z_max=zb1,
                inner_pos=recess_outer - 0.001,
                outer_pos=recess_outer + BRACE_T,
                flip_diag=not flip_diag,
                band_idx=(b_idx + f_idx + 3) % NUM_PLANK_BANDS,
                u_offset=0.53 * (b_idx + f_idx),
            )

    # 5. Slatted top lid (4 horizontal planks running along X) & bottom planks
    lid_planks = 4
    lid_pw = (D - (lid_planks - 1) * GAP) / float(lid_planks)
    for l_i in range(lid_planks):
        ly0 = -hd + l_i * (lid_pw + GAP)
        ly1 = ly0 + lid_pw
        add_board(
            bm,
            (-hw, ly0, H - LID_H),
            (hw, ly1, H),
            u_axis=(1.0, 0.0, 0.0),
            v_axis=(0.0, 1.0, 0.0),
            w_axis=(0.0, 0.0, 1.0),
            band_idx=l_i % NUM_PLANK_BANDS,
            u_offset=0.27 * l_i,
        )
        # Nails anchoring lid planks into corner/frame
        for nx_pos in (-hw + 0.032, hw - 0.032):
            add_nail_head(bm, Vector((nx_pos, 0.5 * (ly0 + ly1), H)), Vector((0.0, 0.0, 1.0)))

    # Bottom planks inside base frame (Z=0..0.024)
    bot_pw = (D - 2.0 * BATTEN_T - (lid_planks - 1) * GAP) / float(lid_planks)
    for b_i in range(lid_planks):
        by0 = -hd + BATTEN_T + b_i * (bot_pw + GAP)
        by1 = by0 + bot_pw
        add_board(
            bm,
            (-hw + BATTEN_T, by0, 0.0),
            (hw - BATTEN_T, by1, 0.024),
            u_axis=(1.0, 0.0, 0.0),
            v_axis=(0.0, 1.0, 0.0),
            w_axis=(0.0, 0.0, 1.0),
            band_idx=(b_i + 1) % NUM_PLANK_BANDS,
            u_offset=0.33 * b_i,
        )

    finalize_and_export("TallCrateIntact", bm, mats, "tall_crate_intact.glb")


def build_gibs() -> None:
    """Build 8 plank/post debris gibs with grain-aligned UVs matching scene BoxShape3D bounds."""
    gib_specs: list[tuple[str, float, float, float]] = [
        ("panel_z", 0.58, 0.032, 0.62),
        ("panel_z", 0.58, 0.032, 0.62),
        ("panel_z", 0.58, 0.032, 0.64),
        ("panel_x", 0.032, 0.58, 0.64),
        ("panel_x", 0.032, 0.58, 0.64),
        ("lid", 0.62, 0.62, 0.035),
        ("post", 0.07, 0.07, 1.28),
        ("post", 0.07, 0.07, 1.15),
    ]
    for idx, (kind, sx, sy, sz) in enumerate(gib_specs):
        clear_scene()
        mats = _load_crate_materials(include_nails=False)
        bm = bmesh.new()

        if kind == "panel_z":
            # 4 horizontal planks + vertical end batten within (sx, sy, sz)
            plank_t = sy * 0.62
            batten_t = sy - plank_t
            ph = (sz - 3.0 * GAP) / 4.0
            for i in range(4):
                z0 = -sz * 0.5 + i * (ph + GAP)
                add_board(
                    bm,
                    (-sx * 0.5, -sy * 0.5, z0),
                    (sx * 0.5, -sy * 0.5 + plank_t, z0 + ph),
                    u_axis=(1.0, 0.0, 0.0),
                    v_axis=(0.0, 0.0, 1.0),
                    w_axis=(0.0, 1.0, 0.0),
                    band_idx=(idx + i) % NUM_PLANK_BANDS,
                    u_offset=0.17 * (idx + i),
                )
            add_board(
                bm,
                (-sx * 0.5, -sy * 0.5 + plank_t, -sz * 0.5),
                (-sx * 0.5 + 0.068, sy * 0.5, sz * 0.5),
                u_axis=(0.0, 0.0, 1.0),
                v_axis=(1.0, 0.0, 0.0),
                w_axis=(0.0, 1.0, 0.0),
                band_idx=(idx + 2) % NUM_PLANK_BANDS,
                u_offset=0.43 * idx,
            )
        elif kind == "panel_x":
            plank_t = sx * 0.62
            ph = (sz - 3.0 * GAP) / 4.0
            for i in range(4):
                z0 = -sz * 0.5 + i * (ph + GAP)
                add_board(
                    bm,
                    (-sx * 0.5, -sy * 0.5, z0),
                    (-sx * 0.5 + plank_t, sy * 0.5, z0 + ph),
                    u_axis=(0.0, 1.0, 0.0),
                    v_axis=(0.0, 0.0, 1.0),
                    w_axis=(1.0, 0.0, 0.0),
                    band_idx=(idx + i) % NUM_PLANK_BANDS,
                    u_offset=0.23 * (idx + i),
                )
            add_board(
                bm,
                (-sx * 0.5 + plank_t, -sy * 0.5, -sz * 0.5),
                (sx * 0.5, -sy * 0.5 + 0.068, sz * 0.5),
                u_axis=(0.0, 0.0, 1.0),
                v_axis=(0.0, 1.0, 0.0),
                w_axis=(1.0, 0.0, 0.0),
                band_idx=(idx + 1) % NUM_PLANK_BANDS,
                u_offset=0.39 * idx,
            )
        elif kind == "lid":
            pw = (sy - 3.0 * GAP) / 4.0
            for i in range(4):
                y0 = -sy * 0.5 + i * (pw + GAP)
                add_board(
                    bm,
                    (-sx * 0.5, y0, -sz * 0.5),
                    (sx * 0.5, y0 + pw, sz * 0.5),
                    u_axis=(1.0, 0.0, 0.0),
                    v_axis=(0.0, 1.0, 0.0),
                    w_axis=(0.0, 0.0, 1.0),
                    band_idx=i % NUM_PLANK_BANDS,
                    u_offset=0.31 * i,
                )
        else:
            add_board(
                bm,
                (-sx * 0.5, -sy * 0.5, -sz * 0.5),
                (sx * 0.5, sy * 0.5, sz * 0.5),
                u_axis=(0.0, 0.0, 1.0),
                v_axis=(1.0, 0.0, 0.0),
                w_axis=(0.0, 1.0, 0.0),
                band_idx=idx % NUM_PLANK_BANDS,
                u_offset=0.29 * idx,
            )

        finalize_and_export(f"TallCrateGib{idx}", bm, mats, f"tall_crate_gib_{idx}.glb")


def main() -> None:
    """Export intact crate and 8 debris gibs."""
    build_intact()
    build_gibs()


if __name__ == "__main__":
    main()
