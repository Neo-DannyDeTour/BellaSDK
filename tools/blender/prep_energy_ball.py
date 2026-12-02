"""Headless Blender prep and procedural generator for Energy Ball VFX assets.

Generates or processes a sculpted spherical energy core (0.50 m diameter),
retopologizes Core_Mesh (~1024 tris), unwraps UVs, bakes Albedo + OpenGL Normal
(1024x1024), delights Albedo via NumPy, builds packed ORM + seamless tileable
shell_noise.png, creates Shell_Mesh (512 tris), and exports energy_ball.glb.

Usage:
    blender --background --python tools/blender/prep_energy_ball.py -- \
        --out assets/models/vfx/energy_ball [--input energy_core_raw.glb]
"""

import argparse
import math
import os
import sys
import bpy
import numpy as np

TARGET_DIAMETER = 0.50
CORE_TARGET_FACES = 512  # 512 quads = 1024 tris
TEX_RES = 1024
SHELL_SCALE = 1.18


def parse_args() -> argparse.Namespace:
    argv = sys.argv
    if "--" in argv:
        argv = argv[argv.index("--") + 1 :]
    else:
        argv = []
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--input",
        type=str,
        default="",
        help="Optional raw TRELLIS GLB path. If omitted, builds procedural sculpted core.",
    )
    parser.add_argument(
        "--out",
        type=str,
        default="assets/models/vfx/energy_ball",
        help="Output directory for energy_ball.glb and 1024x1024 textures.",
    )
    return parser.parse_args(argv)


def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def import_and_join_raw(filepath: str) -> bpy.types.Object:
    bpy.ops.import_scene.gltf(filepath=filepath)
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    bpy.ops.object.select_all(action="DESELECT")
    for m in meshes:
        m.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    if len(meshes) > 1:
        bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    obj.name = "Raw_Core"
    return obj


def build_procedural_raw_core(diameter: float) -> bpy.types.Object:
    """Sculpts a high-res swirling crystalline plasma core with carved spiral channels."""
    radius = diameter * 0.5
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=6, radius=radius, location=(0.0, 0.0, 0.0))
    obj = bpy.context.view_layer.objects.active
    obj.name = "Raw_Core"
    bpy.ops.object.shade_smooth()

    mesh = obj.data
    n_verts = len(mesh.vertices)
    coords = np.empty(n_verts * 3, dtype=np.float32)
    mesh.vertices.foreach_get("co", coords)
    pts = coords.reshape((n_verts, 3))

    lengths = np.linalg.norm(pts, axis=1, keepdims=True)
    dirs = pts / np.maximum(lengths, 1e-6)
    x, y, z = dirs[:, 0], dirs[:, 1], dirs[:, 2]

    # Spherical coordinates for swirling crystalline spiral ridges
    theta = np.arctan2(y, x)
    phi = np.arccos(np.clip(z, -1.0, 1.0))

    # Multi-band twisted spiral channels + crystalline faceted ridges
    spiral_a = np.sin(5.0 * theta + 7.5 * phi + 1.4 * np.sin(3.0 * theta - 4.0 * phi))
    spiral_b = np.sin(9.0 * theta - 10.0 * phi + 0.9 * np.cos(6.0 * phi + 4.0 * theta))
    crystal = np.abs(np.sin(6.0 * x + 5.0 * y - 4.0 * z) * np.cos(7.0 * y + 6.0 * z - 5.0 * x))
    ridges = 0.55 * (1.0 - np.abs(spiral_a)) + 0.30 * (1.0 - np.abs(spiral_b)) + 0.15 * crystal

    # Normalize ridge height [0..1] and displace radius
    r_min, r_max = float(ridges.min()), float(ridges.max())
    ridge_norm = (ridges - r_min) / max(r_max - r_min, 1e-5)
    disp = radius * (0.88 + 0.22 * ridge_norm)
    new_pts = dirs * disp[:, None]
    mesh.vertices.foreach_set("co", new_pts.ravel())
    mesh.update()

    # Assign procedural chalk-white & pale-cyan stone-plasma material for baking
    mat = bpy.data.materials.new(name="Raw_Core_Mat")
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    links = mat.node_tree.links
    bsdf = nodes.get("Principled BSDF")

    tex_coord = nodes.new("ShaderNodeTexCoord")
    noise_a = nodes.new("ShaderNodeTexNoise")
    noise_a.inputs["Scale"].default_value = 7.5
    noise_a.inputs["Detail"].default_value = 6.0
    noise_a.inputs["Roughness"].default_value = 0.55
    noise_a.inputs["Distortion"].default_value = 2.2

    wave = nodes.new("ShaderNodeTexWave")
    wave.wave_type = "RINGS"
    wave.rings_direction = "SPHERICAL"
    wave.inputs["Scale"].default_value = 4.5
    wave.inputs["Distortion"].default_value = 6.0
    wave.inputs["Detail"].default_value = 4.0

    mix_fac = nodes.new("ShaderNodeMix")
    mix_fac.data_type = "FLOAT"
    mix_fac.inputs["Factor"].default_value = 0.45

    ramp = nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.20
    ramp.color_ramp.elements[0].color = (0.48, 0.78, 0.88, 1.0)  # Pale cyan troughs
    ramp.color_ramp.elements[1].position = 0.78
    ramp.color_ramp.elements[1].color = (0.94, 0.96, 0.98, 1.0)  # Matte chalk-white ridges

    links.new(tex_coord.outputs["Object"], noise_a.inputs["Vector"])
    links.new(tex_coord.outputs["Object"], wave.inputs["Vector"])
    links.new(noise_a.outputs["Fac"], mix_fac.inputs["A"])
    links.new(wave.outputs["Fac"], mix_fac.inputs["B"])
    links.new(mix_fac.outputs["Result"], ramp.inputs["Fac"])
    if bsdf:
        links.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])
        bsdf.inputs["Roughness"].default_value = 0.65

    mesh.materials.append(mat)
    return obj


def normalize_transform(obj: bpy.types.Object, diameter: float) -> None:
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    bpy.ops.object.origin_set(type="ORIGIN_GEOMETRY", center="BOUNDS")
    obj.location = (0.0, 0.0, 0.0)
    max_dim = max(obj.dimensions)
    if max_dim > 0.0:
        scale_factor = diameter / max_dim
        obj.scale = (scale_factor, scale_factor, scale_factor)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)


def retopo_and_uv(src_obj: bpy.types.Object, target_quads: int) -> bpy.types.Object:
    bpy.ops.object.select_all(action="DESELECT")
    src_obj.select_set(True)
    bpy.context.view_layer.objects.active = src_obj
    bpy.ops.object.duplicate()
    core = bpy.context.view_layer.objects.active
    core.name = "Core_Mesh"
    core.data.materials.clear()

    # Voxel remesh only if mesh is non-manifold; keep manifold icosphere clean
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="DESELECT")
    bpy.ops.mesh.select_non_manifold()
    bpy.ops.object.mode_set(mode="OBJECT")
    has_non_manifold = any(v.select for v in core.data.vertices)
    if has_non_manifold:
        core.data.remesh_voxel_size = TARGET_DIAMETER / 48.0
        bpy.ops.object.voxel_remesh()

    # Ensure consistent outward normals for QuadriFlow
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=1e-5)
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")

    # Quadriflow quad retopology
    bpy.ops.object.quadriflow_remesh(
        use_mesh_symmetry=False,
        use_preserve_sharp=False,
        use_preserve_boundary=False,
        smooth_normals=True,
        mode="FACES",
        target_faces=target_quads,
    )

    core_tris = sum(max(len(p.vertices) - 2, 1) for p in core.data.polygons)
    target_tris = target_quads * 2
    if core_tris > int(target_tris * 1.5):
        mod = core.modifiers.new(name="Decimate", type="DECIMATE")
        mod.decimate_type = "COLLAPSE"
        mod.ratio = max(0.01, min(1.0, float(target_tris) / float(core_tris)))
        bpy.ops.object.modifier_apply(modifier=mod.name)
        core_tris = sum(max(len(p.vertices) - 2, 1) for p in core.data.polygons)

    bpy.ops.object.shade_smooth()
    print(f"Core_Mesh retopo -> {len(core.data.polygons)} polys ({core_tris} tris)")

    # Smart UV Project (60 deg angle limit)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60.0), island_margin=0.02)
    bpy.ops.object.mode_set(mode="OBJECT")
    return core


def setup_bake_scene() -> None:
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 16
    scene.cycles.bake_type = "DIFFUSE"
    scene.render.bake.use_pass_direct = False
    scene.render.bake.use_pass_indirect = False
    scene.render.bake.use_pass_color = True
    scene.render.bake.use_selected_to_active = True
    scene.render.bake.cage_extrusion = 0.06
    scene.render.bake.margin = 8


def create_bake_image(name: str, is_data: bool) -> bpy.types.Image:
    img = bpy.data.images.new(name=name, width=TEX_RES, height=TEX_RES, alpha=False)
    img.colorspace_settings.name = "Non-Color" if is_data else "sRGB"
    return img


def bake_core_maps(
    high: bpy.types.Object, low: bpy.types.Object
) -> tuple[bpy.types.Image, bpy.types.Image]:
    mat = bpy.data.materials.new(name="Core_PBR")
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    bsdf = nodes.get("Principled BSDF")
    if bsdf and "Roughness" in bsdf.inputs:
        bsdf.inputs["Roughness"].default_value = 0.65

    tex_node = nodes.new("ShaderNodeTexImage")
    low.data.materials.append(mat)

    bpy.ops.object.select_all(action="DESELECT")
    high.select_set(True)
    low.select_set(True)
    bpy.context.view_layer.objects.active = low

    # 1. Bake Albedo (Color pass only)
    albedo_img = create_bake_image("core_albedo", is_data=False)
    tex_node.image = albedo_img
    nodes.active = tex_node
    bpy.ops.object.bake(type="DIFFUSE")

    # 2. Bake OpenGL Tangent Normal (+Y)
    normal_img = create_bake_image("core_normal", is_data=True)
    tex_node.image = normal_img
    nodes.active = tex_node
    bpy.ops.object.bake(
        type="NORMAL",
        normal_space="TANGENT",
        normal_r="POS_X",
        normal_g="POS_Y",
        normal_b="POS_Z",
    )

    return albedo_img, normal_img


def delight_albedo_numpy(img: bpy.types.Image, out_path: str) -> None:
    pixels = np.array(img.pixels[:], dtype=np.float32).reshape((TEX_RES, TEX_RES, 4))
    rgb = pixels[:, :, :3]
    lum = 0.2126 * rgb[:, :, 0] + 0.7152 * rgb[:, :, 1] + 0.0722 * rgb[:, :, 2]
    mean_lum = float(np.mean(lum))
    ratio = np.clip(mean_lum / np.maximum(lum, 1e-4), 0.75, 1.35)
    delighted = np.clip(rgb * ratio[:, :, None], 0.0, 1.0)
    pixels[:, :, :3] = np.clip(delighted * 0.65 + rgb * 0.35, 0.0, 1.0)
    img.pixels[:] = pixels.ravel().tolist()
    img.filepath_raw = out_path
    img.file_format = "PNG"
    img.save()


def save_core_orm(out_path: str) -> None:
    """Packs linear ORM texture: R=AO (1.0), G=Roughness (0.65), B=Metallic (0.0)."""
    orm_img = create_bake_image("core_orm", is_data=True)
    pixels = np.empty((TEX_RES, TEX_RES, 4), dtype=np.float32)
    pixels[:, :, 0] = 1.0
    pixels[:, :, 1] = 0.65
    pixels[:, :, 2] = 0.0
    pixels[:, :, 3] = 1.0
    orm_img.pixels[:] = pixels.ravel().tolist()
    orm_img.filepath_raw = out_path
    orm_img.file_format = "PNG"
    orm_img.save()


def _periodic_fbm(u: np.ndarray, v: np.ndarray, seed: int) -> np.ndarray:
    """Strictly periodic 2D harmonic FBM on [0, 2*pi) for seamless tiling."""
    rng = np.random.default_rng(seed)
    acc = np.zeros_like(u, dtype=np.float32)
    amp = 0.5
    norm = 0.0
    for octave in range(5):
        freq = 2**octave
        for _ in range(3):
            kx = int(rng.integers(-freq, freq + 1))
            ky = int(rng.integers(-freq, freq + 1))
            if kx == 0 and ky == 0:
                kx = freq
            phase = float(rng.uniform(0.0, 2.0 * math.pi))
            acc += amp * np.sin(kx * u + ky * v + phase)
            norm += amp
        amp *= 0.52
    return (acc / max(norm, 1e-5)) * 0.5 + 0.5


def save_seamless_shell_noise(out_path: str) -> None:
    """Generates seamless 1024x1024 swirling marble plasma wisps on #000000."""
    lin = np.linspace(0.0, 2.0 * math.pi, TEX_RES, endpoint=False, dtype=np.float32)
    u, v = np.meshgrid(lin, lin)

    warp_x = _periodic_fbm(u, v, seed=101) * 2.4
    warp_y = _periodic_fbm(u, v, seed=202) * 2.4
    base = _periodic_fbm(u + warp_x, v + warp_y, seed=303)
    swirl = 0.5 + 0.5 * np.sin(2.0 * u + 3.0 * v + 4.5 * base)
    wisps = np.clip((swirl * 0.65 + base * 0.35 - 0.25) / 0.72, 0.0, 1.0)
    wisps = np.power(wisps, 1.55)

    noise_img = create_bake_image("shell_noise", is_data=True)
    pixels = np.empty((TEX_RES, TEX_RES, 4), dtype=np.float32)
    pixels[:, :, 0] = wisps
    pixels[:, :, 1] = wisps
    pixels[:, :, 2] = wisps
    pixels[:, :, 3] = 1.0
    noise_img.pixels[:] = pixels.ravel().tolist()
    noise_img.filepath_raw = out_path
    noise_img.file_format = "PNG"
    noise_img.save()


def create_shell_mesh(radius: float) -> bpy.types.Object:
    # 32 segments x 10 rings = 512 tris clean quad UV sphere
    bpy.ops.mesh.primitive_uv_sphere_add(
        segments=32, ring_count=10, radius=radius, location=(0.0, 0.0, 0.0)
    )
    shell = bpy.context.view_layer.objects.active
    shell.name = "Shell_Mesh"
    bpy.ops.object.shade_smooth()
    mat = bpy.data.materials.new(name="Shell_Aura")
    mat.use_nodes = True
    shell.data.materials.append(mat)
    return shell


def main() -> None:
    args = parse_args()
    out_dir = os.path.abspath(args.out)
    os.makedirs(out_dir, exist_ok=True)

    clear_scene()
    if args.input and os.path.isfile(args.input):
        raw_core = import_and_join_raw(os.path.abspath(args.input))
    else:
        raw_core = build_procedural_raw_core(TARGET_DIAMETER)

    normalize_transform(raw_core, TARGET_DIAMETER)
    core_mesh = retopo_and_uv(raw_core, CORE_TARGET_FACES)

    setup_bake_scene()
    albedo_img, normal_img = bake_core_maps(raw_core, core_mesh)

    albedo_path = os.path.join(out_dir, "core_albedo.png")
    normal_path = os.path.join(out_dir, "core_normal.png")
    orm_path = os.path.join(out_dir, "core_orm.png")
    noise_path = os.path.join(out_dir, "shell_noise.png")

    delight_albedo_numpy(albedo_img, albedo_path)
    normal_img.filepath_raw = normal_path
    normal_img.file_format = "PNG"
    normal_img.save()

    save_core_orm(orm_path)
    save_seamless_shell_noise(noise_path)

    # Delete high-poly source before adding shell & exporting
    bpy.data.objects.remove(raw_core, do_unlink=True)
    create_shell_mesh(radius=(TARGET_DIAMETER * 0.5) * SHELL_SCALE)

    glb_out = os.path.join(out_dir, "energy_ball.glb")
    bpy.ops.export_scene.gltf(
        filepath=glb_out,
        export_format="GLB",
        use_selection=False,
        export_apply=True,
        export_texcoords=True,
        export_normals=True,
        export_tangents=True,
    )
    print(f"Done -> {glb_out}")


if __name__ == "__main__":
    main()
