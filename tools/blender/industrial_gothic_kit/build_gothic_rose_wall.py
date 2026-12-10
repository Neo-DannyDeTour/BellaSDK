"""Procedural Blender generator for the 18m x 25m Gothic Rose Window Wall.

Builds:
- assets/models/industrial_gothic_kit/gothic_rose_window_wall.glb
- assets/models/industrial_gothic_kit/gothic_rose_window_wall_frosted_glass.png
- props/industrial_gothic_kit/gothic_frosted_backlit_glass.tres
- props/industrial_gothic_kit/gothic_rose_window_wall.tscn

Coordinate frame:
- Blender (X, Y, Z) -> Godot (X, Z, -Y)
- Origin: bottom-center (0, 0, 0)
- Width: 18.0m (X in [-9.0, +9.0])
- Height: 25.0m (Blender Z in [0.0, 25.0], Godot Y in [0.0, 25.0])
- Front face: Blender -Y (Godot +Z)
"""

from __future__ import annotations

import math
from pathlib import Path
import re
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector
import numpy as np

BLENDER_TOOLS_DIR: Path = Path(__file__).resolve().parents[1]
if str(BLENDER_TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(BLENDER_TOOLS_DIR))

from common.exporter import clean_scene, export_godot_glb  # noqa: E402
from common.garage_pbr import apply_metric_box_uv, load_project_pbr  # noqa: E402
from common.materials import create_pbr_material  # noqa: E402

REPO_ROOT: Path = Path(__file__).resolve().parents[3]
MODEL_OUT_DIR: Path = REPO_ROOT / "assets" / "models" / "industrial_gothic_kit"
PROP_OUT_DIR: Path = REPO_ROOT / "props" / "industrial_gothic_kit"


def generate_frosted_glass_texture(out_path: Path, size: int = 512) -> Path:
    """Create a seamless pale-blue/white frosted cathedral glass texture using numpy + bpy."""
    out_path.parent.mkdir(parents=True, exist_ok=True)
    rng = np.random.default_rng(42)
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32) / float(size)

    # Multi-frequency smooth frosted variation via separable cosine/sine + blurred noise
    noise_low = rng.uniform(-1.0, 1.0, (size // 16, size // 16)).astype(np.float32)
    noise_low = np.repeat(np.repeat(noise_low, 16, axis=0), 16, axis=1)
    # Box-blur 3 passes for soft crystalline frost
    for _ in range(3):
        noise_low = (
            np.roll(noise_low, 1, axis=0)
            + np.roll(noise_low, -1, axis=0)
            + np.roll(noise_low, 1, axis=1)
            + np.roll(noise_low, -1, axis=1)
            + noise_low
        ) * 0.2
    noise_fine = rng.normal(0.0, 0.03, (size, size)).astype(np.float32)

    wave = (
        0.04 * np.sin(xx * 2.0 * math.pi * 6.0) * np.cos(yy * 2.0 * math.pi * 6.0)
        + 0.025 * np.sin((xx + yy) * 2.0 * math.pi * 11.0)
    )
    lum = np.clip(0.84 + noise_low * 0.14 + noise_fine + wave, 0.58, 1.0)

    # Subtle leaded-pane grid modulation
    grid_x = np.abs(np.sin(xx * math.pi * 4.0))
    grid_y = np.abs(np.sin(yy * math.pi * 4.0))
    lead = np.minimum(grid_x, grid_y)
    lead_mask = np.clip(lead / 0.04, 0.72, 1.0)
    lum = lum * lead_mask

    rgba = np.ones((size, size, 4), dtype=np.float32)
    rgba[:, :, 0] = np.clip(lum * 0.78, 0.0, 1.0)
    rgba[:, :, 1] = np.clip(lum * 0.90, 0.0, 1.0)
    rgba[:, :, 2] = np.clip(lum * 1.00, 0.0, 1.0)

    img = bpy.data.images.new(name="FrostedGlassTex", width=size, height=size, alpha=False, float_buffer=False)
    try:
        img.pixels.foreach_set(rgba.ravel())
        img.filepath_raw = str(out_path)
        img.file_format = "PNG"
        img.save()
    finally:
        bpy.data.images.remove(img)
    return out_path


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


def _add_chamfered_pilaster(
    bm: bmesh.types.BMesh,
    center_x: float,
    y_front: float,
    y_back: float,
    z_bot: float,
    z_top: float,
    width: float,
    chamfer: float,
) -> None:
    """Create a vertical column/pilaster with 45-degree chamfered front corners."""
    hw = width * 0.5
    profile = [
        (center_x - hw, y_back),
        (center_x + hw, y_back),
        (center_x + hw, y_front + chamfer),
        (center_x + hw - chamfer, y_front),
        (center_x - hw + chamfer, y_front),
        (center_x - hw, y_front + chamfer),
    ]
    bot = [bm.verts.new((x, y, z_bot)) for (x, y) in profile]
    top = [bm.verts.new((x, y, z_top)) for (x, y) in profile]
    bm.faces.new(list(reversed(bot)))
    bm.faces.new(top)
    n = len(profile)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((bot[i], bot[j], top[j], top[i]))


def _add_cylinder_z(
    bm: bmesh.types.BMesh,
    radius: float,
    z_bot: float,
    z_top: float,
    center_xy: tuple[float, float],
    segments: int = 16,
) -> None:
    cx, cy = center_xy
    depth = z_top - z_bot
    cz = 0.5 * (z_bot + z_top)
    bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segments,
        radius1=radius,
        radius2=radius,
        depth=depth,
        matrix=Matrix.Translation((cx, cy, cz)),
    )


def _add_frustum_z(
    bm: bmesh.types.BMesh,
    r_bot: float,
    r_top: float,
    z_bot: float,
    z_top: float,
    center_xy: tuple[float, float],
    segments: int = 16,
) -> None:
    cx, cy = center_xy
    depth = z_top - z_bot
    cz = 0.5 * (z_bot + z_top)
    bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segments,
        radius1=r_bot,
        radius2=r_top,
        depth=depth,
        matrix=Matrix.Translation((cx, cy, cz)),
    )


def _add_ring_y(
    bm: bmesh.types.BMesh,
    center_xz: tuple[float, float],
    r_inner: float,
    r_outer: float,
    y_front: float,
    y_back: float,
    segments: int = 48,
) -> None:
    """Create a hollow circular ring in the X-Z plane extruded along Y."""
    cx, cz = center_xz
    f_in: list[bmesh.types.BMVert] = []
    f_out: list[bmesh.types.BMVert] = []
    b_in: list[bmesh.types.BMVert] = []
    b_out: list[bmesh.types.BMVert] = []
    for i in range(segments):
        a = 2.0 * math.pi * i / segments
        ca, sa = math.cos(a), math.sin(a)
        f_in.append(bm.verts.new((cx + r_inner * ca, y_front, cz + r_inner * sa)))
        f_out.append(bm.verts.new((cx + r_outer * ca, y_front, cz + r_outer * sa)))
        b_in.append(bm.verts.new((cx + r_inner * ca, y_back, cz + r_inner * sa)))
        b_out.append(bm.verts.new((cx + r_outer * ca, y_back, cz + r_outer * sa)))
    for i in range(segments):
        j = (i + 1) % segments
        bm.faces.new((f_in[i], f_out[i], f_out[j], f_in[j]))
        bm.faces.new((b_out[i], b_in[i], b_in[j], b_out[j]))
        bm.faces.new((f_out[i], b_out[i], b_out[j], f_out[j]))
        bm.faces.new((b_in[i], f_in[i], f_in[j], b_in[j]))


def _add_swept_molding_y(
    bm: bmesh.types.BMesh,
    pts_xz: list[tuple[float, float]],
    width_in_plane: float,
    y_front: float,
    y_back: float,
) -> None:
    """Sweep a rectangular stone molding along a 2D curve in X-Z."""
    hw = width_in_plane * 0.5
    rings: list[tuple[bmesh.types.BMVert, bmesh.types.BMVert, bmesh.types.BMVert, bmesh.types.BMVert]] = []
    n = len(pts_xz)
    for i, (px, pz) in enumerate(pts_xz):
        if i == 0:
            tx, tz = pts_xz[1][0] - px, pts_xz[1][1] - pz
        elif i == n - 1:
            tx, tz = px - pts_xz[n - 2][0], pz - pts_xz[n - 2][1]
        else:
            tx, tz = pts_xz[i + 1][0] - pts_xz[i - 1][0], pts_xz[i + 1][1] - pts_xz[i - 1][1]
        length = math.hypot(tx, tz) or 1.0
        nx, nz = -tz / length, tx / length
        v_fi = bm.verts.new((px - nx * hw, y_front, pz - nz * hw))
        v_fo = bm.verts.new((px + nx * hw, y_front, pz + nz * hw))
        v_bo = bm.verts.new((px + nx * hw, y_back, pz + nz * hw))
        v_bi = bm.verts.new((px - nx * hw, y_back, pz - nz * hw))
        rings.append((v_fi, v_fo, v_bo, v_bi))
    for i in range(n - 1):
        a = rings[i]
        b = rings[i + 1]
        for k in range(4):
            kn = (k + 1) % 4
            bm.faces.new((a[k], a[kn], b[kn], b[k]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(list(rings[-1]))


def _lancet_arch_pts(
    cx: float, half_w: float, spring_z: float, apex_z: float, half_segs: int = 8
) -> list[tuple[float, float]]:
    """Sample a pointed gothic lancet arch from right spring (+half_w) to left spring (-half_w)."""
    pts: list[tuple[float, float]] = []
    h_arch = apex_z - spring_z
    # Right half: t from 0 (right impost) to 1 (apex)
    for i in range(half_segs):
        t = i / half_segs
        ang = 0.5 * math.pi * t
        x = cx + half_w * math.cos(ang) ** 0.88
        z = spring_z + h_arch * math.sin(ang) ** 0.82
        pts.append((x, z))
    pts.append((cx, apex_z))
    # Left half: t from 1 down to 0
    for i in range(1, half_segs + 1):
        t = 1.0 - (i / half_segs)
        ang = 0.5 * math.pi * t
        x = cx - half_w * math.cos(ang) ** 0.88
        z = spring_z + h_arch * math.sin(ang) ** 0.82
        pts.append((x, z))
    return pts


def _lancet_half_width_at_z(half_w: float, spring_z: float, apex_z: float, z: float) -> float:
    if z <= spring_z:
        return half_w
    if z >= apex_z:
        return 0.0
    ratio = (z - spring_z) / (apex_z - spring_z)
    sin_a = min(1.0, max(0.0, ratio ** (1.0 / 0.82)))
    cos_a = math.sqrt(max(0.0, 1.0 - sin_a * sin_a))
    return half_w * (cos_a ** 0.88)


def _lancet_z_at_dx(half_w: float, spring_z: float, apex_z: float, abs_dx: float) -> float:
    if abs_dx >= half_w:
        return spring_z
    cos_a = min(1.0, max(0.0, (abs_dx / half_w) ** (1.0 / 0.88)))
    sin_a = math.sqrt(max(0.0, 1.0 - cos_a * cos_a))
    return spring_z + (apex_z - spring_z) * (sin_a ** 0.82)


def build_gothic_rose_wall(glass_tex_path: Path) -> list[bpy.types.Object]:
    """Construct the 18m x 25m Industrial-Gothic Rose Window Wall."""
    mat_masonry = load_project_pbr("wet_sewer_masonry", mat_name="M_igk_wet_sewer_masonry", normal_strength=0.20)
    mat_trim = load_project_pbr("stone_wall_masonry", mat_name="M_igk_stone_wall", normal_strength=0.18)
    mat_iron = load_project_pbr("gothic_wrought_metal", mat_name="M_igk_wrought_iron", metallic_fallback=0.88, roughness_fallback=0.45)

    glass_img = bpy.data.images.load(str(glass_tex_path.resolve()), check_existing=True)
    mat_glass = create_pbr_material(
        name="M_igk_frosted_backlit_glass",
        base_color=(0.76, 0.88, 0.98, 1.0),
        metallic=0.0,
        roughness=0.35,
        base_color_image=glass_img,
        emission_color=(0.62, 0.82, 1.0, 1.0),
        emission_strength=1.4,
    )

    bm_wall = bmesh.new()
    bm_trim = bmesh.new()
    bm_iron = bmesh.new()
    bm_glass = bmesh.new()

    wall_w = 18.0
    wall_h = 25.0
    hw = wall_w * 0.5  # 9.0
    y_front = -0.70
    y_back = 0.70
    wall_d = y_back - y_front  # 1.40

    # -------------------------------------------------------------------------
    # 1. LOWER BASE PLINTH (Z = 0.00 .. 2.40m)
    # -------------------------------------------------------------------------
    # Main lower masonry base
    _add_box(bm_wall, (wall_w, wall_d, 2.40), (0.0, 0.0, 1.20))
    # Heavy projecting plinth courses at base
    _add_box(bm_trim, (wall_w + 0.36, wall_d + 0.50, 1.45), (0.0, -0.15, 0.725), bevel=0.025)
    _add_box(bm_trim, (wall_w + 0.24, wall_d + 0.36, 0.30), (0.0, -0.10, 1.60), bevel=0.02)
    # Continuous window sill ledge at Z = 2.24 .. 2.44m
    _add_box(bm_trim, (13.60, wall_d + 0.34, 0.22), (0.0, -0.11, 2.33), bevel=0.02)

    # -------------------------------------------------------------------------
    # 2. LOWER TIER WALL & 3 TALL ARCHED LANCET WINDOWS (Z = 2.40 .. 12.60m)
    # -------------------------------------------------------------------------
    tier1_top = 12.60
    wing_w = 2.70  # [-9.0, -6.30] and [6.30, 9.0]
    _add_box(bm_wall, (wing_w, wall_d, tier1_top - 2.40), (-hw + wing_w * 0.5, 0.0, 0.5 * (2.40 + tier1_top)))
    _add_box(bm_wall, (wing_w, wall_d, tier1_top - 2.40), (hw - wing_w * 0.5, 0.0, 0.5 * (2.40 + tier1_top)))

    bay_centers = [-4.20, 0.0, 4.20]
    bay_hw = 2.10  # Each bay spans 4.20m
    win_hw = 1.20  # 2.40m clear lancet opening width
    win_spring = 8.40
    win_apex = 11.15
    pier_w = bay_hw - win_hw  # 0.90m pier each side -> 1.80m pier between windows

    for cx in bay_centers:
        # Left & right vertical piers below springing line
        _add_box(
            bm_wall,
            (pier_w, wall_d, win_spring - 2.40),
            (cx - win_hw - pier_w * 0.5, 0.0, 0.5 * (2.40 + win_spring)),
        )
        _add_box(
            bm_wall,
            (pier_w, wall_d, win_spring - 2.40),
            (cx + win_hw + pier_w * 0.5, 0.0, 0.5 * (2.40 + win_spring)),
        )

        # Upper spandrel around pointed lancet arch (clean radial quad grid)
        arch_pts = _lancet_arch_pts(cx, win_hw, win_spring, win_apex, half_segs=10)
        outer_pts: list[tuple[float, float]] = []
        for ix, iz in arch_pts:
            dx = ix - cx
            dz = iz - win_spring
            if abs(dx) < 1e-6 and dz > 0.0:
                outer_pts.append((cx, tier1_top))
                continue
            t_x = bay_hw / abs(dx) if abs(dx) > 1e-6 else 1e9
            t_z = (tier1_top - win_spring) / dz if dz > 1e-6 else 1e9
            t_hit = min(t_x, t_z)
            outer_pts.append((cx + dx * t_hit, win_spring + dz * t_hit))

        f_in = [bm_wall.verts.new((x, y_front, z)) for (x, z) in arch_pts]
        f_out = [bm_wall.verts.new((x, y_front, z)) for (x, z) in outer_pts]
        b_in = [bm_wall.verts.new((x, y_back, z)) for (x, z) in arch_pts]
        b_out = [bm_wall.verts.new((x, y_back, z)) for (x, z) in outer_pts]
        for i in range(len(arch_pts) - 1):
            bm_wall.faces.new((f_in[i], f_out[i], f_out[i + 1], f_in[i + 1]))
            bm_wall.faces.new((b_in[i + 1], b_out[i + 1], b_out[i], b_in[i]))
            bm_wall.faces.new((f_in[i], f_in[i + 1], b_in[i + 1], b_in[i]))
            bm_wall.faces.new((f_out[i + 1], f_out[i], b_out[i], b_out[i + 1]))

        # Stepped stone jambs + pointed lancet hood mold trim
        for side in (-1.0, 1.0):
            _add_box(
                bm_trim,
                (0.24, wall_d + 0.16, win_spring - 2.40),
                (cx + side * (win_hw + 0.08), -0.04, 0.5 * (2.40 + win_spring)),
                bevel=0.02,
            )
        hood_pts = _lancet_arch_pts(cx, win_hw + 0.16, win_spring, win_apex + 0.24, half_segs=10)
        _add_swept_molding_y(bm_trim, hood_pts, 0.28, y_front - 0.16, y_front + 0.45)

        # Wrought-iron lancet perimeter frame + rectangular grid muntins (symmetric around glass)
        frame_pts = _lancet_arch_pts(cx, win_hw - 0.03, win_spring, win_apex - 0.03, half_segs=10)
        _add_swept_molding_y(bm_iron, frame_pts, 0.09, -0.14, 0.14)
        # Side & sill iron frame bars
        _add_box(bm_iron, (0.09, 0.28, win_spring - 2.40), (cx - win_hw + 0.045, 0.0, 0.5 * (2.40 + win_spring)))
        _add_box(bm_iron, (0.09, 0.28, win_spring - 2.40), (cx + win_hw - 0.045, 0.0, 0.5 * (2.40 + win_spring)))
        _add_box(bm_iron, (win_hw * 2.0, 0.28, 0.10), (cx, 0.0, 2.45))

        # 3 vertical iron mullions per lancet window (4 columns of rectangular panes)
        for dx in (-0.60, 0.0, 0.60):
            z_top = _lancet_z_at_dx(win_hw - 0.04, win_spring, win_apex - 0.04, abs(dx))
            h_bar = z_top - 2.42
            _add_box(bm_iron, (0.065, 0.24, h_bar), (cx + dx, 0.0, 2.42 + h_bar * 0.5))

        # 9 horizontal iron transoms forming crisp rectangular window pane grid
        for tz in (3.25, 4.10, 4.95, 5.80, 6.65, 7.50, 8.35, 9.20, 10.05):
            hw_at_z = _lancet_half_width_at_z(win_hw - 0.03, win_spring, win_apex - 0.03, tz)
            if hw_at_z > 0.12:
                _add_box(bm_iron, (hw_at_z * 2.0, 0.24, 0.065), (cx, 0.0, tz))

        # Frosted pale-blue/white backlit lancet glass centered inside iron grid (Y = -0.02 .. +0.02)
        pane_pts = [(cx - win_hw, 2.40), (cx + win_hw, 2.40)] + _lancet_arch_pts(
            cx, win_hw, win_spring, win_apex, half_segs=10
        )
        # Deduplicate close endpoints
        clean_poly: list[tuple[float, float]] = [pane_pts[0], pane_pts[1]]
        for pt in pane_pts[2:]:
            if math.hypot(pt[0] - clean_poly[-1][0], pt[1] - clean_poly[-1][1]) > 1e-3:
                clean_poly.append(pt)
        if math.hypot(clean_poly[0][0] - clean_poly[-1][0], clean_poly[0][1] - clean_poly[-1][1]) < 1e-3:
            clean_poly.pop()
        gf = [bm_glass.verts.new((px, -0.02, pz)) for (px, pz) in clean_poly]
        gb = [bm_glass.verts.new((px, 0.02, pz)) for (px, pz) in clean_poly]
        bm_glass.faces.new(gf)
        bm_glass.faces.new(list(reversed(gb)))

    # Sturdy round stone columns separating & flanking the 3 lancet windows
    col_xs = [-6.30, -2.10, 2.10, 6.30]
    for col_x in col_xs:
        col_y = y_front - 0.12
        # Square stepped base plinth
        _add_box(bm_trim, (1.16, 1.16, 0.75), (col_x, col_y, 1.98), bevel=0.025)
        _add_frustum_z(bm_trim, 0.52, 0.44, 2.35, 2.65, (col_x, col_y), segments=16)
        # Round stone shaft
        _add_cylinder_z(bm_trim, 0.42, 2.65, 8.10, (col_x, col_y), segments=16)
        # Neck astragal + flared gothic capital + abacus
        _add_cylinder_z(bm_trim, 0.47, 8.05, 8.20, (col_x, col_y), segments=16)
        _add_frustum_z(bm_trim, 0.44, 0.58, 8.20, 8.62, (col_x, col_y), segments=16)
        _add_box(bm_trim, (1.18, 1.18, 0.24), (col_x, col_y, 8.74), bevel=0.02)

    # -------------------------------------------------------------------------
    # 3. HEAVY HORIZONTAL CORNICE DIVIDING TIERS (Z = 12.60 .. 13.55m)
    # -------------------------------------------------------------------------
    _add_box(bm_trim, (wall_w + 0.24, wall_d + 0.36, 0.22), (0.0, -0.14, 12.71), bevel=0.02)
    _add_box(bm_trim, (wall_w + 0.44, wall_d + 0.58, 0.24), (0.0, -0.24, 12.94), bevel=0.02)
    _add_box(bm_trim, (wall_w + 0.68, wall_d + 0.86, 0.26), (0.0, -0.36, 13.19), bevel=0.025)
    _add_box(bm_trim, (wall_w + 0.84, wall_d + 1.04, 0.24), (0.0, -0.44, 13.44), bevel=0.025)
    # Corbel dentils under horizontal cornice
    for idx in range(17):
        dx = -7.60 + idx * (15.20 / 16.0)
        _add_box(bm_trim, (0.34, 0.44, 0.34), (dx, y_front - 0.18, 12.44), bevel=0.02)

    # -------------------------------------------------------------------------
    # 4. UPPER TIER WALL + HUGE CIRCULAR ROSE WINDOW (Z = 13.55 .. 24.10m)
    # -------------------------------------------------------------------------
    upper_bot = 13.55
    upper_top = 24.10
    rose_cz = 18.85
    rose_r_open = 3.80  # 7.60m clear aperture diameter
    rose_segs = 48

    inner_rose: list[tuple[float, float]] = []
    outer_rect: list[tuple[float, float]] = []
    for i in range(rose_segs + 1):
        a = 2.0 * math.pi * (i / rose_segs)
        ca, sa = math.cos(a), math.sin(a)
        inner_rose.append((rose_r_open * ca, rose_cz + rose_r_open * sa))
        t_x = hw / abs(ca) if abs(ca) > 1e-6 else 1e9
        if sa > 1e-6:
            t_z = (upper_top - rose_cz) / sa
        elif sa < -1e-6:
            t_z = (rose_cz - upper_bot) / (-sa)
        else:
            t_z = 1e9
        t_hit = min(t_x, t_z)
        outer_rect.append((ca * t_hit, rose_cz + sa * t_hit))

    rf_in = [bm_wall.verts.new((x, y_front, z)) for (x, z) in inner_rose[:-1]]
    rf_out = [bm_wall.verts.new((x, y_front, z)) for (x, z) in outer_rect[:-1]]
    rb_in = [bm_wall.verts.new((x, y_back, z)) for (x, z) in inner_rose[:-1]]
    rb_out = [bm_wall.verts.new((x, y_back, z)) for (x, z) in outer_rect[:-1]]

    for i in range(rose_segs):
        j = (i + 1) % rose_segs
        bm_wall.faces.new((rf_in[i], rf_out[i], rf_out[j], rf_in[j]))
        bm_wall.faces.new((rb_in[j], rb_out[j], rb_out[i], rb_in[i]))
        bm_wall.faces.new((rf_in[i], rf_in[j], rb_in[j], rb_in[i]))
        bm_wall.faces.new((rf_out[j], rf_out[i], rb_out[i], rb_out[j]))

    # Stepped stone rose architrave (3 concentric recessed orders)
    _add_ring_y(bm_trim, (0.0, rose_cz), 4.26, 4.62, y_front - 0.30, y_front + 0.08, segments=48)
    _add_ring_y(bm_trim, (0.0, rose_cz), 3.98, 4.30, y_front - 0.16, y_front + 0.35, segments=48)
    _add_ring_y(bm_trim, (0.0, rose_cz), 3.74, 4.02, y_front + 0.02, 0.28, segments=48)

    # Carved stone rose tracery (concentric rings + 16 radial spokes + petal arches, visible both sides)
    _add_ring_y(bm_trim, (0.0, rose_cz), 0.34, 0.66, -0.26, 0.26, segments=32)
    _add_ring_y(bm_trim, (0.0, rose_cz), 0.70, 0.92, -0.22, 0.22, segments=32)
    _add_ring_y(bm_trim, (0.0, rose_cz), 1.92, 2.16, -0.24, 0.24, segments=48)
    _add_ring_y(bm_trim, (0.0, rose_cz), 3.54, 3.82, -0.28, 0.28, segments=48)

    # Central stone rosette hub
    bmesh.ops.create_cone(
        bm_trim,
        cap_ends=True,
        cap_tris=False,
        segments=16,
        radius1=0.38,
        radius2=0.38,
        depth=0.56,
        matrix=Matrix.Translation((0.0, 0.0, rose_cz)) @ Matrix.Rotation(math.pi * 0.5, 4, "X"),
    )

    spoke_count = 16
    for i in range(spoke_count):
        ang = 2.0 * math.pi * i / spoke_count
        ca, sa = math.cos(ang), math.sin(ang)
        r_mid = 0.5 * (0.42 + 3.66)
        spoke_len = 3.66 - 0.42
        _add_box(
            bm_trim,
            (spoke_len, 0.44, 0.13),
            (r_mid * ca, 0.0, rose_cz + r_mid * sa),
            rot_euler=(0.0, -ang, 0.0),
            bevel=0.015,
        )

        # Outer petal arch bridging spoke i -> spoke i+1 in [r=2.85 .. 3.54]
        a0 = 2.0 * math.pi * i / spoke_count
        a1 = 2.0 * math.pi * (i + 1) / spoke_count
        am = 0.5 * (a0 + a1)
        petal_pts: list[tuple[float, float]] = []
        p_segs = 8
        for k in range(p_segs + 1):
            t = k / p_segs
            ak = a0 + (a1 - a0) * t
            u = 1.0 - abs(2.0 * t - 1.0)
            rk = 2.86 + (3.54 - 2.86) * (math.sin(0.5 * math.pi * u) ** 0.78)
            petal_pts.append((rk * math.cos(ak), rose_cz + rk * math.sin(ak)))
        _add_swept_molding_y(bm_trim, petal_pts, 0.11, -0.20, 0.20)

        # Inner petal cusp arch in [r=1.52 .. 1.94]
        inner_petal: list[tuple[float, float]] = []
        for k in range(7):
            t = k / 6.0
            ak = a0 + (a1 - a0) * t
            u = 1.0 - abs(2.0 * t - 1.0)
            rk = 1.54 + (1.94 - 1.54) * (math.sin(0.5 * math.pi * u) ** 0.80)
            inner_petal.append((rk * math.cos(ak), rose_cz + rk * math.sin(ak)))
        _add_swept_molding_y(bm_trim, inner_petal, 0.09, -0.18, 0.18)

        # Small quatrefoil boss dot between outer petal apex and outer ring
        _add_box(
            bm_trim,
            (0.16, 0.36, 0.16),
            (3.38 * math.cos(am), 0.0, rose_cz + 3.38 * math.sin(am)),
            rot_euler=(0.0, -am, 0.0),
            bevel=0.02,
        )

    # Frosted pale-blue/white backlit rose glass disc centered inside tracery (Y = -0.02 .. +0.02)
    r_glass = 3.78
    gf_verts = [
        bm_glass.verts.new((r_glass * math.cos(2.0 * math.pi * i / 48), -0.02, rose_cz + r_glass * math.sin(2.0 * math.pi * i / 48)))
        for i in range(48)
    ]
    gb_verts = [
        bm_glass.verts.new((r_glass * math.cos(2.0 * math.pi * i / 48), 0.02, rose_cz + r_glass * math.sin(2.0 * math.pi * i / 48)))
        for i in range(48)
    ]
    bm_glass.faces.new(gf_verts)
    bm_glass.faces.new(list(reversed(gb_verts)))

    # -------------------------------------------------------------------------
    # 5. CHAMFERED SIDE PILASTERS & TOP CROWN PARAPET CORNICE (Z = 0 .. 25.0m)
    # -------------------------------------------------------------------------
    for side in (-1.0, 1.0):
        px = side * 8.30
        _add_chamfered_pilaster(
            bm_trim,
            center_x=px,
            y_front=y_front - 0.38,
            y_back=y_back + 0.14,
            z_bot=0.0,
            z_top=wall_h,
            width=1.60,
            chamfer=0.26,
        )
        # Base & mid & top pilaster collars (wider than wall plinth/cornice to avoid coplanar X overlap)
        _add_box(bm_trim, (1.88, wall_d + 0.72, 1.55), (px, -0.14, 0.775), bevel=0.03)
        _add_box(bm_trim, (1.88, wall_d + 0.80, 0.90), (px, -0.22, 13.05), bevel=0.03)
        _add_box(bm_trim, (1.92, wall_d + 0.84, 0.95), (px, -0.24, wall_h - 0.475), bevel=0.03)

    # Top crown parapet cornice (Z = 24.10 .. 25.00m)
    _add_box(bm_wall, (wall_w, wall_d, 0.90), (0.0, 0.0, 24.55))
    _add_box(bm_trim, (wall_w + 0.36, wall_d + 0.56, 0.30), (0.0, -0.22, 24.25), bevel=0.025)
    _add_box(bm_trim, (wall_w + 0.60, wall_d + 0.82, 0.45), (0.0, -0.34, 24.775), bevel=0.03)

    obj_wall = _bm_to_obj(bm_wall, "gothic_rose_window_wall_masonry", mat_masonry, smooth_angle=35.0)
    obj_trim = _bm_to_obj(bm_trim, "gothic_rose_window_wall_trim", mat_trim, smooth_angle=35.0)
    obj_iron = _bm_to_obj(bm_iron, "gothic_rose_window_wall_iron", mat_iron, smooth_angle=38.0)
    obj_glass = _bm_to_obj(bm_glass, "gothic_rose_window_wall_glass", mat_glass, smooth_angle=45.0)

    for o in (obj_wall, obj_trim, obj_iron):
        apply_metric_box_uv(o, tiles_per_m=0.25)
    apply_metric_box_uv(obj_glass, tiles_per_m=0.25)

    return [obj_wall, obj_trim, obj_iron, obj_glass]


def _read_tres_uid(res_path: str) -> str:
    disk = REPO_ROOT / res_path.replace("res://", "")
    if not disk.is_file():
        return ""
    m = re.search(r'uid="(uid://[^"]+)"', disk.read_text(encoding="utf-8"))
    return m.group(1) if m else ""


def write_resources() -> None:
    """Write frosted glass .tres and StaticBody3D .tscn under props/industrial_gothic_kit/."""
    PROP_OUT_DIR.mkdir(parents=True, exist_ok=True)

    glass_tres = PROP_OUT_DIR / "gothic_frosted_backlit_glass.tres"
    glass_tres.write_text(
        "\n".join(
            [
                '[gd_resource type="StandardMaterial3D" load_steps=2 format=3]',
                "",
                '[ext_resource type="Texture2D" path="res://assets/models/industrial_gothic_kit/gothic_rose_window_wall_frosted_glass.png" id="1_tex"]',
                "",
                "[resource]",
                'resource_name = "gothic_frosted_backlit_glass"',
                "cull_mode = 2",
                "albedo_color = Color(0.8, 0.91, 1.0, 1)",
                'albedo_texture = ExtResource("1_tex")',
                "roughness = 0.35",
                "emission_enabled = true",
                "emission = Color(0.64, 0.83, 1.0, 1)",
                "emission_energy_multiplier = 1.4",
                "emission_operator = 1",
                'emission_texture = ExtResource("1_tex")',
                "uv1_scale = Vector3(1, 1, 1)",
                "",
            ]
        ),
        encoding="utf-8",
    )

    masonry_uid = _read_tres_uid("res://assets/materials/wet_sewer_masonry/wet_sewer_masonry.tres")
    trim_uid = _read_tres_uid("res://assets/materials/stone_wall_masonry/stone_wall_masonry.tres")
    iron_uid = _read_tres_uid("res://assets/materials/gothic_wrought_metal/gothic_wrought_metal.tres")

    def _uid_attr(uid: str) -> str:
        return f' uid="{uid}"' if uid else ""

    tscn_lines = [
        "[gd_scene load_steps=7 format=3]",
        "",
        '[ext_resource type="PackedScene" path="res://assets/models/industrial_gothic_kit/gothic_rose_window_wall.glb" id="1_model"]',
        f'[ext_resource type="Material"{_uid_attr(masonry_uid)} path="res://assets/materials/wet_sewer_masonry/wet_sewer_masonry.tres" id="2_masonry"]',
        f'[ext_resource type="Material"{_uid_attr(trim_uid)} path="res://assets/materials/stone_wall_masonry/stone_wall_masonry.tres" id="3_trim"]',
        f'[ext_resource type="Material"{_uid_attr(iron_uid)} path="res://assets/materials/gothic_wrought_metal/gothic_wrought_metal.tres" id="4_iron"]',
        '[ext_resource type="Material" path="res://props/industrial_gothic_kit/gothic_frosted_backlit_glass.tres" id="5_glass"]',
        "",
        '[sub_resource type="BoxShape3D" id="BoxShape3D_Wall"]',
        "size = Vector3(18.0, 25.0, 1.6)",
        "",
        '[node name="GothicRoseWindowWall" type="StaticBody3D"]',
        "collision_layer = 1",
        "collision_mask = 0",
        "",
        '[node name="Model" parent="." instance=ExtResource("1_model")]',
        "",
        '[node name="gothic_rose_window_wall_masonry" parent="Model" index="0"]',
        "layers = 1",
        'material_override = ExtResource("2_masonry")',
        "",
        '[node name="gothic_rose_window_wall_trim" parent="Model" index="1"]',
        "layers = 1",
        'material_override = ExtResource("3_trim")',
        "",
        '[node name="gothic_rose_window_wall_iron" parent="Model" index="2"]',
        "layers = 1",
        'material_override = ExtResource("4_iron")',
        "",
        '[node name="gothic_rose_window_wall_glass" parent="Model" index="3"]',
        "layers = 1",
        'material_override = ExtResource("5_glass")',
        "",
        '[node name="ColWall" type="CollisionShape3D" parent="."]',
        "transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 12.5, 0)",
        'shape = SubResource("BoxShape3D_Wall")',
        "",
        '[editable path="Model"]',
        "",
    ]
    out_tscn = PROP_OUT_DIR / "gothic_rose_window_wall.tscn"
    out_tscn.write_text("\n".join(tscn_lines), encoding="utf-8")
    print(f"[RoseWall] Wrote {out_tscn}")


def main() -> None:
    clean_scene()
    MODEL_OUT_DIR.mkdir(parents=True, exist_ok=True)
    glass_tex = generate_frosted_glass_texture(
        MODEL_OUT_DIR / "gothic_rose_window_wall_frosted_glass.png"
    )
    objs = build_gothic_rose_wall(glass_tex)

    depsgraph = bpy.context.evaluated_depsgraph_get()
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

    glb_path = MODEL_OUT_DIR / "gothic_rose_window_wall.glb"
    export_godot_glb(glb_path, export_animations=False)
    write_resources()
    size = maxs - mins
    print(
        f"[RoseWall] tris={total_tris} dims_blender=({size.x:.3f}, {size.y:.3f}, {size.z:.3f}) "
        f"min=({mins.x:.3f}, {mins.y:.3f}, {mins.z:.3f}) max=({maxs.x:.3f}, {maxs.y:.3f}, {maxs.z:.3f})"
    )


if __name__ == "__main__":
    main()
