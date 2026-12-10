"""Headless Blender generator for Pic 1 Tripod Floodlight (`tripod_work_lamp`).

Exports to `assets/models/tripod_work_lamp/`:
- `tripod_work_lamp.glb` (~1,600-1,900 tris, 1.65m tall safety-yellow tripod + ribbed black halogen head)
- `tripod_yellow_{albedo,normal,roughness,orm}.png` (1024x1024 weathered safety yellow paint)
- `asset_manifest.json`

Usage:
    /snap/bin/blender --background --python tools/blender/props/tripod_work_lamp.py
"""

from __future__ import annotations

import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Euler, Matrix, Vector

BLENDER_TOOLS_DIR: Path = Path(__file__).resolve().parents[1]
if str(BLENDER_TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(BLENDER_TOOLS_DIR))

from common.exporter import clean_scene, export_godot_glb  # noqa: E402
from common.garage_pbr import apply_metric_box_uv, bevel_sharp_edges, load_project_pbr  # noqa: E402
from common.materials import create_pbr_material  # noqa: E402

REPO_ROOT: Path = Path(__file__).resolve().parents[3]
OUT_DIR: Path = REPO_ROOT / "assets" / "models" / "tripod_work_lamp"


def _save_rgb_png(path: Path, rgb: np.ndarray, is_srgb: bool = True) -> None:
    """Save an (H, W, 3) float32 [0..1] array as an 8-bit PNG via Blender."""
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
    """Bilinearly upsample a tileable 2D grid to (size, size)."""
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


def _generate_safety_yellow_textures(out_dir: Path, size: int = 1024) -> dict[str, Path]:
    """Synthesize a seamless 1024x1024 weathered industrial safety-yellow painted steel PBR set."""
    out_dir.mkdir(parents=True, exist_ok=True)
    rng = np.random.default_rng(4201)

    y_idx, x_idx = np.mgrid[0:size, 0:size]
    u = x_idx / float(size)
    v = y_idx / float(size)

    coarse = rng.normal(0.5, 0.18, (size // 16, size // 16)).astype(np.float32).clip(0.0, 1.0)
    c_up = _upsample_tileable(coarse, size)

    noise_fine = rng.normal(0.0, 0.04, (size, size)).astype(np.float32)
    streak = 0.03 * np.sin(u * 2.0 * math.pi * 6.0 + c_up * 4.0) + 0.02 * np.cos(v * 2.0 * math.pi * 3.0)
    grime = np.clip((c_up - 0.55) * 1.4, 0.0, 0.35)

    r = np.clip(0.93 - grime * 0.35 + noise_fine + streak, 0.30, 0.98)
    g = np.clip(0.73 - grime * 0.32 + noise_fine * 0.8 + streak * 0.8, 0.24, 0.85)
    b = np.clip(0.05 + grime * 0.08 + noise_fine * 0.3, 0.02, 0.22)

    albedo = np.stack([r, g, b], axis=-1)
    albedo_path = out_dir / "tripod_yellow_albedo.png"
    _save_rgb_png(albedo_path, albedo, is_srgb=True)

    rough = np.clip(0.46 + grime * 0.45 + noise_fine * 1.5, 0.36, 0.78)
    rough_path = out_dir / "tripod_yellow_roughness.png"
    _save_rgb_png(rough_path, np.stack([rough, rough, rough], axis=-1), is_srgb=False)

    height = (c_up * 0.6 + noise_fine * 0.8).astype(np.float32)
    dx = np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)
    dy = np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)
    nx = -dx * 2.5
    ny = -dy * 2.5
    nz = np.ones_like(height)
    norm_len = np.sqrt(nx * nx + ny * ny + nz * nz)
    norm_rgb = np.stack(
        [(nx / norm_len) * 0.5 + 0.5, (ny / norm_len) * 0.5 + 0.5, (nz / norm_len) * 0.5 + 0.5],
        axis=-1,
    )
    normal_path = out_dir / "tripod_yellow_normal.png"
    _save_rgb_png(normal_path, norm_rgb, is_srgb=False)

    ao = np.clip(1.0 - grime * 0.45, 0.65, 1.0)
    met = np.full_like(rough, 0.18)
    orm = np.stack([ao, rough, met], axis=-1)
    orm_path = out_dir / "tripod_yellow_orm.png"
    _save_rgb_png(orm_path, orm, is_srgb=False)

    return {
        "albedo": albedo_path,
        "roughness": rough_path,
        "normal": normal_path,
        "orm": orm_path,
    }


def _assign_mat(verts: list[bmesh.types.BMVert], mat_idx: int) -> None:
    vset = set(verts)
    for v in verts:
        for f in v.link_faces:
            if all(fv in vset for fv in f.verts):
                f.material_index = mat_idx


def _add_box(
    bm: bmesh.types.BMesh,
    center: tuple[float, float, float],
    size: tuple[float, float, float],
    mat_idx: int,
    rot_euler: tuple[float, float, float] = (0.0, 0.0, 0.0),
) -> list[bmesh.types.BMVert]:
    xform = (
        Matrix.Translation(Vector(center))
        @ Euler(rot_euler, "XYZ").to_matrix().to_4x4()
        @ Matrix.Diagonal((size[0], size[1], size[2], 1.0))
    )
    res = bmesh.ops.create_cube(bm, size=1.0, matrix=xform)
    _assign_mat(res["verts"], mat_idx)
    return res["verts"]


def _add_cyl(
    bm: bmesh.types.BMesh,
    p0: tuple[float, float, float],
    p1: tuple[float, float, float],
    r1: float,
    r2: float | None = None,
    segments: int = 12,
    mat_idx: int = 0,
    cap_ends: bool = True,
) -> list[bmesh.types.BMVert]:
    v0, v1 = Vector(p0), Vector(p1)
    delta = v1 - v0
    length = delta.length
    if length < 1e-5:
        return []
    mid = (v0 + v1) * 0.5
    quat = Vector((0.0, 0.0, 1.0)).rotation_difference(delta.normalized())
    xform = Matrix.Translation(mid) @ quat.to_matrix().to_4x4()
    res = bmesh.ops.create_cone(
        bm,
        cap_ends=cap_ends,
        cap_tris=False,
        segments=segments,
        radius1=r1,
        radius2=r1 if r2 is None else r2,
        depth=length,
        matrix=xform,
    )
    _assign_mat(res["verts"], mat_idx)
    return res["verts"]


def _build_head_geometry(bm: bmesh.types.BMesh, pivot_z: float, tilt_deg: float) -> None:
    """Build the ribbed black halogen floodlight head, glass lens, and warm emissive reflector."""
    # Head local coords centered at (0, 0, 0) facing -Y (front), rotated by tilt around X, shifted to Z=pivot_z
    head_bm = bmesh.new()
    mat_black = 1
    mat_steel = 3
    mat_reflector = 4
    mat_glass = 5

    # Front housing frame (0.26m W x 0.21m H x 0.055m D)
    _add_box(head_bm, (0.0, -0.028, 0.0), (0.26, 0.055, 0.21), mat_black)

    # Tapered rear die-cast shell (stepped 2-stage chamfered rear housing)
    _add_box(head_bm, (0.0, 0.018, 0.0), (0.21, 0.042, 0.165), mat_black)
    _add_box(head_bm, (0.0, 0.048, 0.0), (0.16, 0.032, 0.125), mat_black)

    # 5 horizontal cooling fins on rear backplate
    for i in range(5):
        fz = -0.044 + i * 0.022
        _add_box(head_bm, (0.0, 0.068, fz), (0.135, 0.012, 0.008), mat_black)

    # Top carry handle bar & uprights
    _add_box(head_bm, (-0.065, 0.005, 0.125), (0.016, 0.016, 0.042), mat_black)
    _add_box(head_bm, (0.065, 0.005, 0.125), (0.016, 0.016, 0.042), mat_black)
    _add_box(head_bm, (0.0, 0.005, 0.146), (0.155, 0.020, 0.016), mat_black)

    # Front protective bezel frame (4 perimeter rails creating recessed lens cavity)
    bezel_y = -0.064
    _add_box(head_bm, (0.0, bezel_y, 0.095), (0.272, 0.020, 0.024), mat_black)
    _add_box(head_bm, (0.0, bezel_y, -0.095), (0.272, 0.020, 0.024), mat_black)
    _add_box(head_bm, (-0.124, bezel_y, 0.0), (0.024, 0.020, 0.166), mat_black)
    _add_box(head_bm, (0.124, bezel_y, 0.0), (0.024, 0.020, 0.166), mat_black)

    # Emissive warm reflector dish + glowing halogen tube inside cavity (y = -0.056)
    _add_box(head_bm, (0.0, -0.056, 0.0), (0.215, 0.006, 0.160), mat_reflector)
    _add_cyl(head_bm, (-0.075, -0.061, 0.0), (0.075, -0.061, 0.0), 0.011, segments=10, mat_idx=mat_reflector)

    # Clear front glass lens seated cleanly 6mm in front of reflector (zero Z-fighting)
    _add_box(head_bm, (0.0, -0.069, 0.0), (0.222, 0.004, 0.164), mat_glass)

    # Side pivot thumb-bolts connecting to U-yoke
    for sx in (-1.0, 1.0):
        _add_cyl(
            head_bm,
            (sx * 0.132, 0.0, 0.0),
            (sx * 0.162, 0.0, 0.0),
            0.014,
            segments=10,
            mat_idx=mat_steel,
        )

    bevel_sharp_edges(head_bm, offset=0.0025, angle_deg=35.0)

    # Transform head_bm into main bm at Z = pivot_z with downward pitch tilt
    xform = Matrix.Translation((0.0, 0.0, pivot_z)) @ Euler((math.radians(-tilt_deg), 0.0, 0.0), "XYZ").to_matrix().to_4x4()
    bmesh.ops.transform(head_bm, matrix=xform, verts=head_bm.verts)

    # Merge head_bm into bm preserving material_index
    vert_map: dict[bmesh.types.BMVert, bmesh.types.BMVert] = {}
    for v in head_bm.verts:
        vert_map[v] = bm.verts.new(v.co)
    for f in head_bm.faces:
        nf = bm.faces.new([vert_map[v] for v in f.verts])
        nf.material_index = f.material_index
    head_bm.free()


def build_tripod_work_lamp() -> dict[str, object]:
    """Build and export tripod_work_lamp.glb and asset_manifest.json."""
    clean_scene()
    tex = _generate_safety_yellow_textures(OUT_DIR)

    # Materials:
    # 0: Safety Yellow painted metal
    # 1: Ribbed black housing / collars / yoke (molded_charcoal_plastic)
    # 2: Dark rubber tripod feet (rubber_garage_mat)
    # 3: Rusted/dark hardware bolts & thumbscrews (rusted_steel)
    # 4: Warm emissive halogen reflector
    # 5: Tempered front glass lens
    m_yellow = create_pbr_material(
        name="M_TripodYellow",
        base_color=(1.0, 1.0, 1.0, 1.0),
        metallic=0.18,
        roughness=1.0,
        base_color_image=bpy.data.images.load(str(tex["albedo"]), check_existing=True),
        roughness_image=bpy.data.images.load(str(tex["roughness"]), check_existing=True),
        normal_image=bpy.data.images.load(str(tex["normal"]), check_existing=True),
        normal_strength=0.22,
    )
    m_black = load_project_pbr(
        "molded_charcoal_plastic",
        mat_name="M_TripodBlackHardware",
        metallic_fallback=0.25,
        roughness_fallback=0.55,
        normal_strength=0.22,
    )
    m_rubber = load_project_pbr(
        "rubber_garage_mat",
        mat_name="M_TripodRubberFeet",
        metallic_fallback=0.0,
        roughness_fallback=0.88,
        normal_strength=0.22,
    )
    m_steel = load_project_pbr(
        "rusted_steel",
        mat_name="M_TripodBolts",
        metallic_fallback=0.78,
        roughness_fallback=0.58,
        normal_strength=0.22,
    )
    m_reflector = create_pbr_material(
        name="M_HalogenReflector",
        base_color=(1.0, 0.90, 0.68, 1.0),
        metallic=0.2,
        roughness=0.25,
        emission_color=(1.0, 0.80, 0.45, 1.0),
        emission_strength=5.0,
    )
    m_glass = create_pbr_material(
        name="M_HalogenLensGlass",
        base_color=(0.75, 0.82, 0.85, 0.24),
        metallic=0.0,
        roughness=0.08,
    )
    m_glass.blend_method = "BLEND" if hasattr(m_glass, "blend_method") else "OPAQUE"
    if m_glass.use_nodes:
        bsdf = m_glass.node_tree.nodes.get("Principled BSDF")
        if bsdf and "Alpha" in bsdf.inputs:
            bsdf.inputs["Alpha"].default_value = 0.24

    bm = bmesh.new()

    # 1. Center telescoping mast (Pic 1 proportions)
    # Lower hub collar at Z=0.14m, slider ring at Z=0.30m, mid height lock at Z=0.86m, top yoke at Z=1.39m
    _add_cyl(bm, (0.0, 0.0, 0.08), (0.0, 0.0, 0.86), 0.018, segments=12, mat_idx=0)
    _add_cyl(bm, (0.0, 0.0, 0.86), (0.0, 0.0, 1.39), 0.014, segments=12, mat_idx=0)

    # Lower hub collar + upper mast brace slider collar
    _add_cyl(bm, (0.0, 0.0, 0.115), (0.0, 0.0, 0.175), 0.032, segments=12, mat_idx=1)
    _add_cyl(bm, (0.0, 0.0, 0.265), (0.0, 0.0, 0.315), 0.028, segments=12, mat_idx=1)

    # Mid-mast height lock collar + clamping knob
    _add_cyl(bm, (0.0, 0.0, 0.835), (0.0, 0.0, 0.905), 0.027, segments=12, mat_idx=1)
    _add_cyl(bm, (0.022, 0.0, 0.870), (0.056, 0.0, 0.870), 0.008, segments=8, mat_idx=1)
    _add_box(bm, (0.058, 0.0, 0.870), (0.014, 0.034, 0.014), mat_idx=1)

    # Top yoke collar
    _add_cyl(bm, (0.0, 0.0, 1.375), (0.0, 0.0, 1.425), 0.024, segments=12, mat_idx=1)

    # 2. Three splayed folding legs + brace struts + rubber feet touching exact Z=0.0
    for deg in (30.0, 150.0, 270.0):
        ang = math.radians(deg)
        ca, sa = math.cos(ang), math.sin(ang)
        # Main yellow leg tube from hub (r=0.028, z=0.14) to rubber foot collar (r=0.49, z=0.022)
        p_hub = (ca * 0.028, sa * 0.028, 0.140)
        p_foot = (ca * 0.495, sa * 0.495, 0.022)
        _add_cyl(bm, p_hub, p_foot, 0.013, segments=10, mat_idx=0)

        # Dark rubber foot boot touching Z=0.0
        _add_cyl(
            bm,
            (ca * 0.498, sa * 0.498, 0.0),
            (ca * 0.498, sa * 0.498, 0.030),
            0.022,
            0.018,
            segments=10,
            mat_idx=2,
        )

        # Diagonal black brace strut from slider collar (r=0.024, z=0.29) to mid-leg (r=0.24, z=0.085)
        _add_cyl(
            bm,
            (ca * 0.024, sa * 0.024, 0.290),
            (ca * 0.240, sa * 0.240, 0.085),
            0.008,
            segments=8,
            mat_idx=1,
        )

    # 3. U-yoke bracket supporting the floodlight head at Z=1.54m (total height = 1.65m)
    yoke_bm = bmesh.new()
    _add_box(yoke_bm, (0.0, 0.0, 1.430), (0.295, 0.028, 0.016), mat_idx=1)
    _add_box(yoke_bm, (-0.140, 0.0, 1.490), (0.016, 0.028, 0.125), mat_idx=1)
    _add_box(yoke_bm, (0.140, 0.0, 1.490), (0.016, 0.028, 0.125), mat_idx=1)
    bevel_sharp_edges(yoke_bm, offset=0.002, angle_deg=35.0)

    vmap: dict[bmesh.types.BMVert, bmesh.types.BMVert] = {v: bm.verts.new(v.co) for v in yoke_bm.verts}
    for f in yoke_bm.faces:
        nf = bm.faces.new([vmap[v] for v in f.verts])
        nf.material_index = f.material_index
    yoke_bm.free()

    # 4. Ribbed black halogen head (center Z=1.545m -> top ~1.65m)
    _build_head_geometry(bm, pivot_z=1.545, tilt_deg=8.0)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = False
    thresh = math.radians(38.0)
    for e in bm.edges:
        if len(e.link_faces) == 2 and e.calc_face_angle(0.0) <= thresh:
            e.smooth = True

    mesh = bpy.data.meshes.new("TripodWorkLamp")
    bm.to_mesh(mesh)
    bm.free()

    for mat in (m_yellow, m_black, m_rubber, m_steel, m_reflector, m_glass):
        mesh.materials.append(mat)

    obj = bpy.data.objects.new("TripodWorkLamp", mesh)
    bpy.context.scene.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    apply_metric_box_uv(obj, tiles_per_m=1.2)

    tri_count = sum(max(0, len(p.vertices) - 2) for p in mesh.polygons)
    coords = [v.co for v in mesh.vertices]
    xs = [c.x for c in coords]
    ys = [c.y for c in coords]
    zs = [c.z for c in coords]
    dims_godot = [
        round(max(xs) - min(xs), 4),
        round(max(zs) - min(zs), 4),
        round(max(ys) - min(ys), 4),
    ]

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    glb_path = OUT_DIR / "tripod_work_lamp.glb"
    export_godot_glb(glb_path, export_animations=False, only_selected=True)

    manifest = {
        "name": "tripod_work_lamp",
        "glb": "assets/models/tripod_work_lamp/tripod_work_lamp.glb",
        "tri_count": tri_count,
        "uv_layers": len(mesh.uv_layers),
        "dimensions_m": dims_godot,
        "collision_hint": "box_primitives",
    }
    (OUT_DIR / "asset_manifest.json").write_text(
        json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    print(f"[tripod_work_lamp] tris={tri_count}, dims_m={dims_godot}, exported={glb_path}")
    return manifest


if __name__ == "__main__":
    build_tripod_work_lamp()
