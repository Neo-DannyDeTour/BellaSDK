"""Procedural Cluster of Stacked Boxes Covered in Cloth (boxes_covered_in_cloth).

Generates a ~1.6m x 1.2m x 1.1m cluster of 5 stacked wooden/cardboard storage
boxes draped with a Blender cloth-simulated heavy weathered canvas/tarpaulin
sheet with realistic folds resting on the ground/boxes, ORM maps, .tres
(normal_scale = 0.2), GLB, and asset_manifest.json.

Run headless via Blender:
    /snap/bin/blender --background --python tools/blender/props/boxes_covered_in_cloth.py
"""

from __future__ import annotations

import json
import math
import subprocess
import sys
from pathlib import Path

REPO_ROOT: Path = Path(__file__).resolve().parents[3]
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from tools.blender.common.paths import get_process_pbr_path  # noqa: E402

PROP_SLUG: str = "boxes_covered_in_cloth"
ASSET_DIR: Path = REPO_ROOT / "assets" / "models" / PROP_SLUG
TEX_DIR: Path = ASSET_DIR / "textures"
TARGET_HEIGHT_M: float = 1.10
TRI_BUDGET: int = 4500
NORMAL_SCALE: float = 0.2


def _fbm_noise(h: int, w: int, seed: int, octaves: list[tuple[int, float]]) -> "np.ndarray":
    import numpy as np
    from PIL import Image

    rng = np.random.default_rng(seed)
    acc = np.zeros((h, w), dtype=np.float32)
    w_sum = 0.0
    for grid_res, weight in octaves:
        grid = rng.random((grid_res, grid_res), dtype=np.float32)
        img = Image.fromarray((grid * 255.0).astype(np.uint8), mode="L")
        up = img.resize((w, h), Image.Resampling.BILINEAR)
        acc += (np.asarray(up, dtype=np.float32) / 255.0) * weight
        w_sum += weight
    return np.clip(acc / max(w_sum, 1e-6), 0.0, 1.0)


def _paint_tarpaulin(size: int, seed: int) -> np.ndarray:
    import numpy as np

    macro = _fbm_noise(size, size, seed, [(6, 0.5), (18, 0.3), (48, 0.2)])
    mud = _fbm_noise(size, size, seed + 29, [(10, 0.45), (36, 0.55)])
    fine = _fbm_noise(size, size, seed + 53, [(64, 0.5), (192, 0.5)])

    olive = np.array([82.0, 92.0, 68.0], dtype=np.float32)
    faded = np.array([108.0, 115.0, 90.0], dtype=np.float32)
    dirt = np.array([76.0, 66.0, 52.0], dtype=np.float32)

    col = olive[None, None, :] * (1.0 - 0.5 * macro[..., None]) + faded[None, None, :] * (0.5 * macro[..., None])
    dirt_mask = np.clip((mud - 0.55) * 1.15, 0.0, 0.48)
    col = col * (1.0 - dirt_mask[..., None]) + dirt[None, None, :] * dirt_mask[..., None]
    col += (fine[..., None] - 0.5) * 10.0

    # Ripstop tarp grid weave
    yy, xx = np.mgrid[0:size, 0:size]
    grid_x = (xx % 16 == 0).astype(np.float32)
    grid_y = (yy % 16 == 0).astype(np.float32)
    weave = np.clip(grid_x + grid_y, 0.0, 1.0)
    col *= 1.0 - 0.06 * weave[..., None]

    return np.clip(col, 30.0, 235.0)


def _paint_cardboard_wood(size: int, seed: int) -> np.ndarray:
    import numpy as np

    macro = _fbm_noise(size, size, seed, [(6, 0.5), (20, 0.5)])
    grain = _fbm_noise(size, size, seed + 41, [(8, 0.3), (96, 0.7)])

    cardboard = np.array([138.0, 112.0, 82.0], dtype=np.float32)
    aged = np.array([104.0, 84.0, 60.0], dtype=np.float32)

    col = cardboard[None, None, :] * (1.0 - 0.45 * macro[..., None]) + aged[None, None, :] * (0.45 * macro[..., None])
    col += (grain[..., None] - 0.5) * 14.0

    # Subtle plank/corrugation lines
    yy = np.arange(size)[:, None]
    seams = ((yy % 64) < 2).astype(np.float32)
    col *= 1.0 - 0.14 * seams[..., None]
    return np.clip(col, 32.0, 230.0)


def _patch_tres_normal_scale(tres_path: Path, normal_scale: float) -> None:
    text = tres_path.read_text(encoding="utf-8")
    if "normal_scale" in text:
        return
    text = text.replace("normal_enabled = true\n", f"normal_enabled = true\nnormal_scale = {normal_scale}\n")
    tres_path.write_text(text, encoding="utf-8")


def generate_textures() -> None:
    """Synthesize weathered canvas + box 1024x1024 PBR atlas and compile ORM + .tres."""
    import numpy as np
    from PIL import Image

    TEX_DIR.mkdir(parents=True, exist_ok=True)
    atlas_size = 1024
    half = atlas_size // 2

    tarp_rgb = _paint_tarpaulin(half, seed=141)
    box_rgb = _paint_cardboard_wood(half, seed=241)

    albedo = np.zeros((atlas_size, atlas_size, 3), dtype=np.float32)
    albedo[0:half, 0:half] = tarp_rgb
    albedo[half:atlas_size, 0:half] = tarp_rgb * 0.92
    albedo[0:half, half:atlas_size] = box_rgb
    albedo[half:atlas_size, half:atlas_size] = box_rgb * 0.88
    albedo = np.clip(albedo, 30.0, 235.0).astype(np.uint8)

    albedo_path = TEX_DIR / f"{PROP_SLUG}_albedo.png"
    Image.fromarray(albedo, mode="RGB").save(albedo_path, format="PNG")

    process_pbr = get_process_pbr_path()
    subprocess.run(
        [
            sys.executable,
            str(process_pbr),
            "derive-maps",
            str(albedo_path),
            "--out-dir",
            str(TEX_DIR),
            "--slug",
            PROP_SLUG,
            "--preset",
            "fabric",
            "--base-roughness",
            "0.78",
            "--normal-strength",
            "1.8",
            "--non-seamless",
        ],
        check=True,
    )

    ao_path = TEX_DIR / f"{PROP_SLUG}_ao.png"
    rough_path = TEX_DIR / f"{PROP_SLUG}_roughness.png"
    normal_path = TEX_DIR / f"{PROP_SLUG}_normal.png"
    orm_path = TEX_DIR / f"{PROP_SLUG}_orm.png"
    tres_path = ASSET_DIR / f"{PROP_SLUG}.tres"

    subprocess.run(
        [
            sys.executable,
            str(process_pbr),
            "pack-orm",
            "--ao",
            str(ao_path),
            "--roughness",
            str(rough_path),
            "--metallic",
            "0.0",
            "--output",
            str(orm_path),
        ],
        check=True,
    )
    subprocess.run(
        [
            sys.executable,
            str(process_pbr),
            "build-tres",
            "--name",
            PROP_SLUG,
            "--albedo",
            str(albedo_path),
            "--normal",
            str(normal_path),
            "--orm",
            str(orm_path),
            "--output",
            str(tres_path),
        ],
        check=True,
    )
    _patch_tres_normal_scale(tres_path, NORMAL_SCALE)

    for tmp in (TEX_DIR / f"{PROP_SLUG}_height.png", ao_path, rough_path):
        tmp.unlink(missing_ok=True)
    print(f"[Textures] Generated PBR maps + {tres_path.relative_to(REPO_ROOT)}")


def _ensure_textures_exist() -> None:
    required = [
        TEX_DIR / f"{PROP_SLUG}_albedo.png",
        TEX_DIR / f"{PROP_SLUG}_normal.png",
        TEX_DIR / f"{PROP_SLUG}_orm.png",
        ASSET_DIR / f"{PROP_SLUG}.tres",
    ]
    if all(p.is_file() for p in required):
        return
    venv_py = REPO_ROOT / ".venv" / "bin" / "python"
    py_bin = str(venv_py) if venv_py.is_file() else sys.executable
    subprocess.run([py_bin, str(Path(__file__).resolve()), "--gen-textures"], check=True)


def _create_atlas_material() -> "bpy.types.Material":
    import bpy

    mat = bpy.data.materials.new(name=f"M_{PROP_SLUG}")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    out.location = (520, 0)
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (200, 0)
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    tex_alb = nt.nodes.new("ShaderNodeTexImage")
    tex_alb.location = (-360, 260)
    img_alb = bpy.data.images.load(str(TEX_DIR / f"{PROP_SLUG}_albedo.png"), check_existing=True)
    img_alb.colorspace_settings.name = "sRGB"
    tex_alb.image = img_alb
    nt.links.new(tex_alb.outputs["Color"], bsdf.inputs["Base Color"])

    tex_orm = nt.nodes.new("ShaderNodeTexImage")
    tex_orm.location = (-360, 0)
    img_orm = bpy.data.images.load(str(TEX_DIR / f"{PROP_SLUG}_orm.png"), check_existing=True)
    img_orm.colorspace_settings.name = "Non-Color"
    tex_orm.image = img_orm

    sep = nt.nodes.new("ShaderNodeSeparateColor")
    sep.location = (-100, 0)
    nt.links.new(tex_orm.outputs["Color"], sep.inputs["Color"])
    nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
    nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])

    tex_nrm = nt.nodes.new("ShaderNodeTexImage")
    tex_nrm.location = (-360, -260)
    img_nrm = bpy.data.images.load(str(TEX_DIR / f"{PROP_SLUG}_normal.png"), check_existing=True)
    img_nrm.colorspace_settings.name = "Non-Color"
    tex_nrm.image = img_nrm

    nrm_node = nt.nodes.new("ShaderNodeNormalMap")
    nrm_node.location = (-100, -260)
    nrm_node.inputs["Strength"].default_value = NORMAL_SCALE * 3.0
    nt.links.new(tex_nrm.outputs["Color"], nrm_node.inputs["Color"])
    nt.links.new(nrm_node.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def _build_boxes_object(mat: "bpy.types.Material") -> "bpy.types.Object":
    """Create 5 stacked storage boxes resting on Z=0."""
    import bmesh
    import bpy
    from mathutils import Matrix, Vector

    bm = bmesh.new()
    # (center_xyz, size_xyz, rot_z_deg)
    boxes = [
        ((-0.26, -0.14, 0.28), (0.68, 0.56, 0.56), 4.0),   # bottom left-front
        ((0.34, -0.06, 0.25), (0.62, 0.58, 0.50), -6.0),   # bottom right
        ((-0.08, 0.24, 0.26), (0.74, 0.48, 0.52), 2.5),    # bottom back
        ((-0.14, -0.02, 0.80), (0.58, 0.48, 0.48), -3.5),  # top left (tallest ~1.04m)
        ((0.30, 0.08, 0.68), (0.46, 0.42, 0.36), 8.0),     # top right step
    ]
    for center, size, rz in boxes:
        m = (
            Matrix.Translation(Vector(center))
            @ Matrix.Rotation(math.radians(rz), 4, "Z")
            @ Matrix.Diagonal((size[0], size[1], size[2], 1.0))
        )
        bmesh.ops.create_cube(bm, size=1.0, matrix=m)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    uv_layer = bm.loops.layers.uv.verify()
    # Map boxes to right half of atlas U=[0.52, 0.98], V=[0.02, 0.98]
    for f in bm.faces:
        n = f.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in f.loops:
            co = loop.vert.co
            if az >= ax and az >= ay:
                tu, tv = co.x * 1.2 + 0.5, co.y * 1.2 + 0.5
            elif ax >= ay and ax >= az:
                tu, tv = co.y * 1.2 + 0.5, co.z * 1.2 + 0.5
            else:
                tu, tv = co.x * 1.2 + 0.5, co.z * 1.2 + 0.5
            u = 0.52 + (tu % 1.0) * 0.46
            v = 0.04 + (tv % 1.0) * 0.92
            loop[uv_layer].uv = (u, v)

    mesh = bpy.data.meshes.new("BoxesCluster_mesh")
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new("BoxesCluster", mesh)
    obj.data.materials.append(mat)
    bpy.context.collection.objects.link(obj)
    return obj


def _simulate_draped_cloth(boxes_obj: "bpy.types.Object", mat: "bpy.types.Material") -> "bpy.types.Object":
    """Simulate a heavy canvas cloth draping over boxes_obj and resting on Z=0."""
    import bmesh
    import bpy
    from mathutils import Vector

    # Temporary ground collider at Z=0
    bm_g = bmesh.new()
    bmesh.ops.create_grid(bm_g, x_segments=2, y_segments=2, size=2.5)
    mesh_g = bpy.data.meshes.new("TempGround")
    bm_g.to_mesh(mesh_g)
    bm_g.free()
    ground_obj = bpy.data.objects.new("TempGround", mesh_g)
    bpy.context.collection.objects.link(ground_obj)

    # Enable collision on boxes and ground
    for col_obj in (boxes_obj, ground_obj):
        bpy.context.view_layer.objects.active = col_obj
        bpy.ops.object.modifier_add(type="COLLISION")
        col_obj.collision.thickness_outer = 0.015
        col_obj.collision.cloth_friction = 18.0

    # Cloth grid suspended above boxes
    nx, ny = 42, 34
    w, d = 2.05, 1.65
    bm_c = bmesh.new()
    grid = []
    for j in range(ny):
        vy = (j / (ny - 1) - 0.5) * d
        row = []
        for i in range(nx):
            vx = (i / (nx - 1) - 0.5) * w
            # Slight initial sag/ripple for natural folds
            vz = 1.12 + 0.015 * math.sin(vx * 5.0 + vy * 3.0)
            row.append(bm_c.verts.new(Vector((vx, vy, vz))))
        grid.append(row)

    uv_layer = bm_c.loops.layers.uv.verify()
    for j in range(ny - 1):
        for i in range(nx - 1):
            f = bm_c.faces.new((grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i]))
            f.smooth = True
            u0 = 0.02 + (i / (nx - 1)) * 0.46
            u1 = 0.02 + ((i + 1) / (nx - 1)) * 0.46
            v0 = 0.02 + (j / (ny - 1)) * 0.96
            v1 = 0.02 + ((j + 1) / (ny - 1)) * 0.96
            f.loops[0][uv_layer].uv = (u0, v0)
            f.loops[1][uv_layer].uv = (u1, v0)
            f.loops[2][uv_layer].uv = (u1, v1)
            f.loops[3][uv_layer].uv = (u0, v1)

    bmesh.ops.recalc_face_normals(bm_c, faces=bm_c.faces)
    mesh_c = bpy.data.meshes.new("DrapedCloth_mesh")
    bm_c.to_mesh(mesh_c)
    bm_c.free()

    cloth_obj = bpy.data.objects.new("DrapedCloth", mesh_c)
    cloth_obj.data.materials.append(mat)
    bpy.context.collection.objects.link(cloth_obj)

    bpy.context.view_layer.objects.active = cloth_obj
    cloth_mod = cloth_obj.modifiers.new(name="Cloth", type="CLOTH")
    cs = cloth_mod.settings
    cs.quality = 6
    cs.mass = 0.75
    cs.tension_stiffness = 30.0
    cs.compression_stiffness = 20.0
    cs.shear_stiffness = 20.0
    cs.bending_stiffness = 1.8
    cs.air_damping = 1.4
    cloth_mod.collision_settings.distance_min = 0.015
    cloth_mod.collision_settings.friction = 16.0

    # Step simulation to frame 42
    scene = bpy.context.scene
    scene.frame_start = 1
    scene.frame_end = 42
    for frame in range(1, 43):
        scene.frame_set(frame)

    # Bake cloth deformation into mesh and remove temporary ground & collision modifiers
    bpy.ops.object.select_all(action="DESELECT")
    cloth_obj.select_set(True)
    bpy.context.view_layer.objects.active = cloth_obj
    bpy.ops.object.convert(target="MESH")

    for mod in list(boxes_obj.modifiers):
        boxes_obj.modifiers.remove(mod)
    bpy.data.objects.remove(ground_obj, do_unlink=True)

    # Add subtle thickness via Solidify so underside edges aren't paper-thin
    sol = cloth_obj.modifiers.new(name="Solidify", type="SOLIDIFY")
    sol.thickness = 0.008
    sol.offset = 1.0
    bpy.ops.object.modifier_apply(modifier=sol.name)

    return cloth_obj


def build_prop() -> None:
    """Build boxes_covered_in_cloth GLB and asset_manifest.json."""
    import bpy

    from tools.blender.common.exporter import clean_scene, export_godot_glb

    _ensure_textures_exist()
    clean_scene()

    mat = _create_atlas_material()
    boxes_obj = _build_boxes_object(mat)
    cloth_obj = _simulate_draped_cloth(boxes_obj, mat)

    # Join boxes + cloth into a single clean mesh
    bpy.ops.object.select_all(action="DESELECT")
    boxes_obj.select_set(True)
    cloth_obj.select_set(True)
    bpy.context.view_layer.objects.active = cloth_obj
    bpy.ops.object.join()
    obj = bpy.context.active_object
    obj.name = "BoxesCoveredInCloth"

    # Normalize so min_z = 0, centered XY, height = TARGET_HEIGHT_M
    coords = [v.co for v in obj.data.vertices]
    min_x, max_x = min(c.x for c in coords), max(c.x for c in coords)
    min_y, max_y = min(c.y for c in coords), max(c.y for c in coords)
    min_z, max_z = min(c.z for c in coords), max(c.z for c in coords)
    scale_f = TARGET_HEIGHT_M / max(max_z - min_z, 1e-5)
    cx = 0.5 * (min_x + max_x)
    cy = 0.5 * (min_y + max_y)
    for v in obj.data.vertices:
        v.co.x = (v.co.x - cx) * scale_f
        v.co.y = (v.co.y - cy) * scale_f
        v.co.z = (v.co.z - min_z) * scale_f
    obj.data.update()

    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

    tri_count = sum(len(p.vertices) - 2 for p in obj.data.polygons)
    if tri_count > TRI_BUDGET:
        dec = obj.modifiers.new(name="Decimate", type="DECIMATE")
        dec.ratio = TRI_BUDGET / float(tri_count)
        bpy.ops.object.modifier_apply(modifier=dec.name)
        tri_count = sum(len(p.vertices) - 2 for p in obj.data.polygons)

    dims = obj.dimensions
    godot_dims = [round(float(dims.x), 4), round(float(dims.z), 4), round(float(dims.y), 4)]

    glb_path = ASSET_DIR / f"{PROP_SLUG}.glb"
    export_godot_glb(glb_path, export_animations=False, apply_modifiers=True)

    manifest = {
        "prop_slug": PROP_SLUG,
        "tri_count": tri_count,
        "uv_layers": len(obj.data.uv_layers),
        "dimensions_m": godot_dims,
        "target_layer": "Layer 1 Environment",
        "collision_hint": "BoxShape3D",
        "generator": "procedural_bpy_cloth_sim",
        "tri_budget": TRI_BUDGET,
        "normal_scale": NORMAL_SCALE,
        "material": f"res://assets/models/{PROP_SLUG}/{PROP_SLUG}.tres",
        "mesh": f"res://assets/models/{PROP_SLUG}/{PROP_SLUG}.glb",
    }
    (ASSET_DIR / "asset_manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"[OK] {PROP_SLUG}: tris={tri_count}/{TRI_BUDGET}, dims_m={godot_dims}, uv_layers={len(obj.data.uv_layers)}")


if __name__ == "__main__":
    if "--gen-textures" in sys.argv:
        generate_textures()
    else:
        build_prop()
