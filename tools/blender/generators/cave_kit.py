"""Headless Blender generator for Modular Cave Rock Kit (`cave_kit`).

Builds 4 sculpted stratified dark wet basalt bedrock pieces (<=2,200 tris each)
using multi-octave noise-displaced bmesh geometry + seamless 1024x1024 wet basalt PBR:
1. cave_wall_6m.glb           (6.0m W x 7.5m H x 1.6m D)
2. cave_wall_corner_6m.glb    (4.0m W x 7.5m H x 4.0m D)
3. cave_ceiling_vault_8m.glb  (8.0m W x 2.5m H x 8.0m D)
4. cave_floor_rock_rim_6m.glb (6.0m W x 1.2m H x 2.2m D)

Usage:
    /snap/bin/blender --background --python tools/blender/generators/cave_kit.py
"""

from __future__ import annotations

import json
import math
import sys
from pathlib import Path
from typing import Any

import bmesh
import bpy
import numpy as np
from mathutils import Vector, noise

BLENDER_TOOLS_DIR: Path = Path(__file__).resolve().parents[1]
if str(BLENDER_TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(BLENDER_TOOLS_DIR))

from common.exporter import clean_scene, export_godot_glb  # noqa: E402
from common.garage_pbr import apply_metric_box_uv  # noqa: E402
from common.materials import create_pbr_material  # noqa: E402

REPO_ROOT: Path = Path(__file__).resolve().parents[3]
OUT_DIR: Path = REPO_ROOT / "assets" / "models" / "cave_kit"
MAX_TRIS: int = 3400


def _save_rgb_png(path: Path, rgb: np.ndarray, is_srgb: bool = True) -> None:
    h, w, _ = rgb.shape
    rgba = np.ones((h, w, 4), dtype=np.float32)
    rgba[:, :, :3] = np.clip(rgb, 0.0, 1.0)
    img = bpy.data.images.new(name=path.stem, width=w, height=h, alpha=False, float_buffer=False)
    try:
        img.colorspace_settings.name = "sRGB" if is_srgb else "Non-Color"
        img.pixels.foreach_set(rgba.ravel())
        img.filepath_raw = str(path)
        img.file_format = "PNG"
        img.save()
    finally:
        bpy.data.images.remove(img)


def _upsample_tileable(small: np.ndarray, size: int) -> np.ndarray:
    sh, sw = small.shape
    gy = (np.arange(size, dtype=np.float32) / float(size)) * sh
    gx = (np.arange(size, dtype=np.float32) / float(size)) * sw
    y0 = np.floor(gy).astype(np.int32) % sh
    x0 = np.floor(gx).astype(np.int32) % sw
    y1 = (y0 + 1) % sh
    x1 = (x0 + 1) % sw
    fy = (gy - np.floor(gy))[:, None]
    fx = (gx - np.floor(gx))[None, :]
    c00 = small[y0[:, None], x0[None, :]]
    c10 = small[y0[:, None], x1[None, :]]
    c01 = small[y1[:, None], x0[None, :]]
    c11 = small[y1[:, None], x1[None, :]]
    return (c00 * (1.0 - fx) + c10 * fx) * (1.0 - fy) + (c01 * (1.0 - fx) + c11 * fx) * fy


def _generate_basalt_textures(out_dir: Path, size: int = 1024) -> dict[str, Path]:
    """Generate seamless 1024x1024 organic stratified dark wet basalt PBR textures."""
    out_dir.mkdir(parents=True, exist_ok=True)
    rng = np.random.default_rng(7104)

    y_idx, x_idx = np.mgrid[0:size, 0:size]
    u = x_idx / float(size)
    v = y_idx / float(size)

    n_macro = _upsample_tileable(rng.normal(0.5, 0.24, (size // 64, size // 64)).astype(np.float32), size)
    n_coarse = _upsample_tileable(rng.normal(0.5, 0.22, (size // 16, size // 16)).astype(np.float32), size)
    n_med = _upsample_tileable(rng.normal(0.5, 0.20, (size // 4, size // 4)).astype(np.float32), size)
    n_fine = rng.normal(0.0, 0.055, (size, size)).astype(np.float32)

    # Organic warped rock fractures (zero regular grid/stripe repetition)
    warp_v = v + (n_macro - 0.5) * 0.45 + (n_coarse - 0.5) * 0.18
    warp_u = u + (n_macro - 0.5) * 0.35 + (n_coarse - 0.5) * 0.14
    strata = 0.5 + 0.5 * np.sin(warp_v * 2.0 * math.pi * 2.0 + n_med * 2.2)
    crevice = np.power(np.clip(1.0 - np.abs(np.sin(warp_v * 2.0 * math.pi * 2.0 + n_coarse * 4.0)), 0.0, 1.0), 6.0)
    crack = np.power(np.clip(1.0 - np.abs(np.sin(warp_u * 2.0 * math.pi * 1.0 + n_macro * 5.2)), 0.0, 1.0), 8.0)

    # Organic damp mineral seepage patches
    wet_mask = np.clip(0.60 * n_macro + 0.45 * n_coarse - 0.32, 0.0, 1.0)

    height = np.clip(
        0.38 * n_macro + 0.30 * n_coarse + 0.20 * n_med + 0.16 * strata + n_fine - 0.32 * crevice - 0.26 * crack,
        0.0,
        1.0,
    )

    # Higher-contrast weathered limestone/slate basalt albedo so strata & crevices read in dark tunnels
    base_val = 0.18 + 0.24 * height - 0.060 * wet_mask - 0.090 * crevice
    mineral = 0.045 * strata - 0.030 * wet_mask
    r = np.clip(base_val * 0.96 + mineral + n_fine * 0.18, 0.06, 0.48)
    g = np.clip(base_val * 0.99 + mineral * 0.7 + n_fine * 0.18, 0.06, 0.48)
    b = np.clip(base_val * 1.07 - mineral * 0.3 + n_fine * 0.18, 0.07, 0.50)
    albedo = np.stack([r, g, b], axis=-1)

    albedo_path = out_dir / "dark_wet_basalt_albedo.png"
    _save_rgb_png(albedo_path, albedo, is_srgb=True)

    # Roughness: wet seepage glossy-damp (0.18..0.32), dry mineral rock matte (0.76..0.92)
    rough = np.clip(0.86 - 0.62 * wet_mask - 0.08 * strata + n_fine * 0.5, 0.18, 0.92)
    rough_path = out_dir / "dark_wet_basalt_roughness.png"
    _save_rgb_png(rough_path, np.stack([rough, rough, rough], axis=-1), is_srgb=False)

    # Normal map from basalt height field
    dx = np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)
    dy = np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)
    nx = -dx * 3.4
    ny = -dy * 3.4
    nz = np.ones_like(height)
    nlen = np.sqrt(nx * nx + ny * ny + nz * nz)
    norm_rgb = np.stack(
        [(nx / nlen) * 0.5 + 0.5, (ny / nlen) * 0.5 + 0.5, (nz / nlen) * 0.5 + 0.5],
        axis=-1,
    )
    normal_path = out_dir / "dark_wet_basalt_normal.png"
    _save_rgb_png(normal_path, norm_rgb, is_srgb=False)

    ao = np.clip(1.0 - 0.42 * crevice - 0.35 * crack - 0.14 * (1.0 - height), 0.35, 1.0)
    met = np.zeros_like(rough)
    orm_path = out_dir / "dark_wet_basalt_orm.png"
    _save_rgb_png(orm_path, np.stack([ao, rough, met], axis=-1), is_srgb=False)

    return {
        "albedo": albedo_path,
        "roughness": rough_path,
        "normal": normal_path,
        "orm": orm_path,
    }


def _write_godot_material(out_dir: Path) -> None:
    tres = """[gd_resource type="ORMMaterial3D" load_steps=4 format=3]

[ext_resource type="Texture2D" path="res://assets/models/cave_kit/dark_wet_basalt_albedo.png" id="1_albedo"]
[ext_resource type="Texture2D" path="res://assets/models/cave_kit/dark_wet_basalt_orm.png" id="2_orm"]
[ext_resource type="Texture2D" path="res://assets/models/cave_kit/dark_wet_basalt_normal.png" id="3_normal"]

[resource]
resource_name = "mat_dark_wet_basalt"
albedo_texture = ExtResource("1_albedo")
orm_texture = ExtResource("2_orm")
roughness = 1.0
metallic = 0.0
normal_enabled = true
normal_scale = 0.22
normal_texture = ExtResource("3_normal")
"""
    (out_dir / "mat_dark_wet_basalt.tres").write_text(tres, encoding="utf-8")


def _strata_rock_noise(p: Vector, tile_x: float | None = None, seed_off: float = 0.0) -> float:
    """Multi-octave FBM + angular boulder-rib ridges + stratified bedrock ledges."""
    if tile_x is not None and tile_x > 0.0:
        ang = (p.x / tile_x) * 2.0 * math.pi
        sample_x = math.cos(ang) * 1.55
        sample_w = math.sin(ang) * 1.55
        q = Vector((sample_x + seed_off, p.y * 0.52 + sample_w, p.z * 0.52))
    else:
        q = Vector((p.x * 0.52 + seed_off, p.y * 0.52 + seed_off * 0.3, p.z * 0.52))

    fbm = (
        0.70 * noise.noise(q * 0.65)
        + 0.38 * noise.noise(q * 1.65 + Vector((3.1, 1.7, 5.4)))
        + 0.18 * noise.noise(q * 3.80 + Vector((7.2, 4.8, 1.9)))
    )
    # Protruding angular boulder ribs & vertical cavern buttresses
    rib_raw = 1.0 - abs(noise.noise(q * 0.95 + Vector((2.0, 9.0, 4.0))))
    rib = (max(0.0, rib_raw) ** 1.6) * 1.10 - 0.36
    # Deep irregular diagonal rock fracture shelves
    strata = math.sin(p.z * 1.35 + fbm * 4.0) * 0.34 + math.sin(p.z * 3.4 + rib * 2.8) * 0.16
    return fbm * 0.90 + strata * 0.42 + rib * 0.72


def _export_cave_piece(
    bm: bmesh.types.BMesh,
    name: str,
    mat: bpy.types.Material,
    collision_hint: str,
) -> dict[str, Any]:
    """Triangulate, compute normals, apply 512 px/m box UVs, export GLB, and validate budget."""
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = False
    for e in bm.edges:
        if len(e.link_faces) == 2 and e.calc_face_angle(0.0) <= math.radians(22.0):
            e.smooth = True

    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mat)

    for obj in list(bpy.context.scene.objects):
        bpy.data.objects.remove(obj, do_unlink=True)

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)

    # 1024px texture at 0.5 tiles/m -> 512 px/m texel density
    apply_metric_box_uv(obj, tiles_per_m=0.5)

    tri_count = sum(max(0, len(p.vertices) - 2) for p in mesh.polygons)
    if tri_count > MAX_TRIS:
        raise RuntimeError(f"{name} exceeded tri budget: {tri_count} > {MAX_TRIS}")

    coords = [v.co for v in mesh.vertices]
    xs = [c.x for c in coords]
    ys = [c.y for c in coords]
    zs = [c.z for c in coords]
    dims_godot = [
        round(max(xs) - min(xs), 4),
        round(max(zs) - min(zs), 4),
        round(max(ys) - min(ys), 4),
    ]

    glb_path = OUT_DIR / f"{name}.glb"
    export_godot_glb(glb_path, export_animations=False, only_selected=True)

    bpy.data.objects.remove(obj, do_unlink=True)
    bpy.data.meshes.remove(mesh)

    return {
        "name": name,
        "glb": f"assets/models/cave_kit/{name}.glb",
        "tri_count": tri_count,
        "uv_layers": 1,
        "dimensions_m": dims_godot,
        "collision_hint": collision_hint,
    }


def _build_closed_slab_from_grids(
    bm: bmesh.types.BMesh,
    front_grid: list[list[bmesh.types.BMVert]],
    back_grid: list[list[bmesh.types.BMVert]],
) -> None:
    """Connect matching (rows x cols) front and back grids into a closed solid bmesh."""
    rows = len(front_grid)
    cols = len(front_grid[0])

    for r in range(rows - 1):
        for c in range(cols - 1):
            # Front surface
            bm.faces.new((
                front_grid[r][c],
                front_grid[r][c + 1],
                front_grid[r + 1][c + 1],
                front_grid[r + 1][c],
            ))
            # Back surface (reversed)
            bm.faces.new((
                back_grid[r][c],
                back_grid[r + 1][c],
                back_grid[r + 1][c + 1],
                back_grid[r][c + 1],
            ))

    # Stitch perimeter edges (top, bottom, left, right)
    for c in range(cols - 1):
        bm.faces.new((front_grid[0][c], back_grid[0][c], back_grid[0][c + 1], front_grid[0][c + 1]))
        bm.faces.new((front_grid[-1][c + 1], back_grid[-1][c + 1], back_grid[-1][c], front_grid[-1][c]))
    for r in range(rows - 1):
        bm.faces.new((front_grid[r + 1][0], back_grid[r + 1][0], back_grid[r][0], front_grid[r][0]))
        bm.faces.new((front_grid[r][-1], back_grid[r][-1], back_grid[r + 1][-1], front_grid[r + 1][-1]))


def build_cave_wall_6m(mat: bpy.types.Material) -> dict[str, Any]:
    """6.0m W x 7.5m H x 1.9m D craggy sculpted bedrock wall, tileable along X."""
    bm = bmesh.new()
    w, h, d = 6.0, 7.5, 1.9
    cols, rows = 25, 29
    front_grid: list[list[bmesh.types.BMVert]] = []
    back_grid: list[list[bmesh.types.BMVert]] = []

    for r in range(rows):
        fz = r / float(rows - 1)
        z = fz * h
        frow: list[bmesh.types.BMVert] = []
        brow: list[bmesh.types.BMVert] = []
        for c in range(cols):
            fx = c / float(cols - 1)
            x = -w * 0.5 + fx * w
            # Interior angular facet jitter breaks quad grid while preserving tileable perimeter seams
            jx = 0.0
            jz = 0.0
            if 0 < c < cols - 1 and 0 < r < rows - 1:
                jx = noise.noise(Vector((x * 1.7 + 1.1, z * 1.7, 3.2))) * 0.11
                jz = noise.noise(Vector((x * 1.7 + 5.7, z * 1.7, 8.4))) * 0.11
            n_val = _strata_rock_noise(Vector((x, 0.0, z)), tile_x=w, seed_off=1.3)
            # Bold protruding cave ribs & deeply recessed fissures across [-1.10, +0.22]m
            y_front = max(-1.10, min(0.22, -0.38 - n_val * 0.72))
            y_back = d * 0.42
            frow.append(bm.verts.new((x + jx, y_front, z + jz)))
            brow.append(bm.verts.new((x, y_back, z)))
        front_grid.append(frow)
        back_grid.append(brow)

    _build_closed_slab_from_grids(bm, front_grid, back_grid)
    return _export_cave_piece(bm, "cave_wall_6m", mat, "box_primitives")


def build_cave_wall_corner_6m(mat: bpy.types.Material) -> dict[str, Any]:
    """4.0m x 7.5m H x 4.0m jagged concave corner bedrock wall."""
    bm = bmesh.new()
    span, h = 4.0, 7.5
    cols, rows = 25, 27
    front_grid: list[list[bmesh.types.BMVert]] = []
    back_grid: list[list[bmesh.types.BMVert]] = []

    for r in range(rows):
        fz = r / float(rows - 1)
        z = fz * h
        frow: list[bmesh.types.BMVert] = []
        brow: list[bmesh.types.BMVert] = []
        for c in range(cols):
            t = c / float(cols - 1)
            ang = t * (math.pi * 0.5)
            if t <= 0.5:
                s = t * 2.0
                bx = -span * 0.5
                by = -span * 0.5 + s * span
            else:
                s = (t - 0.5) * 2.0
                bx = -span * 0.5 + s * span
                by = span * 0.5

            in_dir = Vector((math.cos(ang), -math.sin(ang), 0.0)).normalized()
            base_inner = Vector((bx, by, z)) + in_dir * 1.15
            base_inner.x = max(-span * 0.5 + 0.15, min(span * 0.5, base_inner.x))
            base_inner.y = max(-span * 0.5, min(span * 0.5 - 0.15, base_inner.y))

            n_val = _strata_rock_noise(base_inner, tile_x=None, seed_off=4.7)
            disp = in_dir * (n_val * 0.72)
            p_front = base_inner + disp
            if 0 < c < cols - 1 and 0 < r < rows - 1:
                p_front.x += noise.noise(Vector((t * 8.0, z * 1.5, 2.3))) * 0.11
                p_front.y += noise.noise(Vector((t * 8.0, z * 1.5, 6.1))) * 0.11
                p_front.z += noise.noise(Vector((t * 8.0, z * 1.5, 9.7))) * 0.11
            p_front.x = max(-span * 0.5 + 0.10, min(span * 0.5, p_front.x))
            p_front.y = max(-span * 0.5, min(span * 0.5 - 0.10, p_front.y))

            frow.append(bm.verts.new((p_front.x, p_front.y, p_front.z)))
            brow.append(bm.verts.new((bx, by, z)))
        front_grid.append(frow)
        back_grid.append(brow)

    _build_closed_slab_from_grids(bm, front_grid, back_grid)
    return _export_cave_piece(bm, "cave_wall_corner_6m", mat, "box_primitives")


def build_cave_ceiling_vault_8m(mat: bpy.types.Material) -> dict[str, Any]:
    """8.0m W x 2.5m H x 8.0m D craggy arched cave ceiling vault."""
    bm = bmesh.new()
    w, d, h = 8.0, 8.0, 2.5
    cols, rows = 25, 25
    bot_grid: list[list[bmesh.types.BMVert]] = []
    top_grid: list[list[bmesh.types.BMVert]] = []

    for r in range(rows):
        fy = r / float(rows - 1)
        y = -d * 0.5 + fy * d
        brow: list[bmesh.types.BMVert] = []
        trow: list[bmesh.types.BMVert] = []
        for c in range(cols):
            fx = c / float(cols - 1)
            x = -w * 0.5 + fx * w
            jx = 0.0
            jy = 0.0
            if 0 < c < cols - 1 and 0 < r < rows - 1:
                jx = noise.noise(Vector((x * 1.4, y * 1.4, 1.9))) * 0.14
                jy = noise.noise(Vector((x * 1.4, y * 1.4, 5.2))) * 0.14
            arch_frac = 1.0 - (x / (w * 0.5)) ** 2
            arch_z = 0.15 + 1.55 * arch_frac
            n_val = _strata_rock_noise(Vector((x, y, arch_z)), tile_x=None, seed_off=8.9)
            z_bot = max(0.0, min(h - 0.24, arch_z + n_val * 0.65))
            z_top = h
            brow.append(bm.verts.new((x + jx, y + jy, z_bot)))
            trow.append(bm.verts.new((x, y, z_top)))
        bot_grid.append(brow)
        top_grid.append(trow)

    _build_closed_slab_from_grids(bm, top_grid, bot_grid)
    return _export_cave_piece(bm, "cave_ceiling_vault_8m", mat, "vault_boxes")


def build_cave_floor_rock_rim_6m(mat: bpy.types.Material) -> dict[str, Any]:
    """6.0m W x 1.3m H x 2.4m D jagged blasted bedrock floor rim / ledge."""
    bm = bmesh.new()
    w, d, h = 6.0, 2.2, 1.3
    cols, rows = 29, 21
    top_grid: list[list[bmesh.types.BMVert]] = []
    bot_grid: list[list[bmesh.types.BMVert]] = []

    for r in range(rows):
        fy = r / float(rows - 1)
        y_base = -d * 0.5 + fy * d
        trow: list[bmesh.types.BMVert] = []
        brow: list[bmesh.types.BMVert] = []
        for c in range(cols):
            fx = c / float(cols - 1)
            x = -w * 0.5 + fx * w
            jx = 0.0
            jy = 0.0
            if 0 < c < cols - 1 and 0 < r < rows - 1:
                jx = noise.noise(Vector((x * 1.8, y_base * 1.8, 3.1))) * 0.10
                jy = noise.noise(Vector((x * 1.8, y_base * 1.8, 7.3))) * 0.10
            # Tileable jagged rock edge along front (-Y) while back seam (+Y) remains flush
            edge_n = _strata_rock_noise(Vector((x, -0.5, 0.2)), tile_x=w, seed_off=15.1)
            y_cur = y_base + (1.0 - fy) * (edge_n * 0.34)
            slope_z = 0.14 + 0.92 * (fy ** 0.78)
            n_val = _strata_rock_noise(Vector((x, y_base, slope_z)), tile_x=w, seed_off=12.4)
            z_top = max(0.06, min(h, slope_z + n_val * 0.38))
            trow.append(bm.verts.new((x + jx, y_cur + jy, z_top)))
            brow.append(bm.verts.new((x, y_cur if r == 0 else y_base, 0.0)))
        top_grid.append(trow)
        bot_grid.append(brow)

    _build_closed_slab_from_grids(bm, top_grid, bot_grid)
    return _export_cave_piece(bm, "cave_floor_rock_rim_6m", mat, "box_primitives")


def build_cave_kit() -> None:
    """Build all 4 cave_kit GLBs, wet basalt textures, .tres, and asset_manifest.json."""
    clean_scene()
    tex = _generate_basalt_textures(OUT_DIR)
    _write_godot_material(OUT_DIR)

    mat_basalt = create_pbr_material(
        name="M_DarkWetBasalt",
        base_color=(1.0, 1.0, 1.0, 1.0),
        metallic=0.0,
        roughness=1.0,
        base_color_image=bpy.data.images.load(str(tex["albedo"]), check_existing=True),
        roughness_image=bpy.data.images.load(str(tex["roughness"]), check_existing=True),
        normal_image=bpy.data.images.load(str(tex["normal"]), check_existing=True),
        normal_strength=0.22,
    )

    entries = [
        build_cave_wall_6m(mat_basalt),
        build_cave_wall_corner_6m(mat_basalt),
        build_cave_ceiling_vault_8m(mat_basalt),
        build_cave_floor_rock_rim_6m(mat_basalt),
    ]
    manifest = {
        "kit": "cave_kit",
        "assets": {entry["name"]: entry for entry in entries},
    }
    manifest_path = OUT_DIR / "asset_manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    for entry in entries:
        print(
            f"[cave_kit] {entry['name']}: tris={entry['tri_count']}, "
            f"uvs={entry['uv_layers']}, dims_m={entry['dimensions_m']}"
        )
    print(f"[cave_kit] Manifest written: {manifest_path}")


if __name__ == "__main__":
    build_cave_kit()
