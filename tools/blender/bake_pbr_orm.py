#!/usr/bin/env python3
"""Headless Blender 5.3 Cycles PBR & ORM Texture Baker for BellaSDK (Godot 4.8).

Bakes any Cycles Shader Node material onto either a flat 2m x 2m tileable UV
plane (default) or an existing UV-mapped mesh object (--object), producing:
  - <slug>_albedo.png  (sRGB, DIFFUSE color-only, zero lighting)
  - <slug>_normal.png  (Linear tangent-space OpenGL +Y)
  - <slug>_orm.png     (Linear RGB: R=AO, G=Roughness, B=Metallic)

Usage:
    blender --background [<file.blend>] --python tools/blender/bake_pbr_orm.py -- \\
        --material <name> --out-dir <dir> --slug <slug> \\
        [--size 2048] [--object <name>] [--preset wood] [--normal-scale 0.45] \\
        [--triplanar] [--build-tres] [--smoke-test]
"""

from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Dict, Optional, Tuple

import bpy
import numpy as np

PRESET_NORMAL_SCALES: Dict[str, float] = {
    "stone": 0.55,
    "plaster": 0.40,
    "wood": 0.45,
    "metal": 0.35,
    "fabric": 0.40,
    "wet": 0.35,
}


def parse_args(argv: list[str]) -> argparse.Namespace:
    """Parse CLI arguments after Blender's `--` separator."""
    if "--" in argv:
        script_args = argv[argv.index("--") + 1 :]
    else:
        script_args = []

    parser = argparse.ArgumentParser(
        description="Bake Cycles shader material to Godot 4 Albedo, Normal (+Y), and ORM PNGs."
    )
    parser.add_argument(
        "--material",
        type=str,
        default="",
        help="Name of the Blender material to bake (optional when --smoke-test is set).",
    )
    parser.add_argument(
        "--out-dir",
        type=Path,
        required=True,
        help="Output directory for baked PNGs (and optional .tres).",
    )
    parser.add_argument(
        "--slug",
        type=str,
        required=True,
        help="Output filename prefix (<slug>_albedo.png, <slug>_normal.png, <slug>_orm.png).",
    )
    parser.add_argument(
        "--size",
        type=int,
        default=2048,
        help="Square texture resolution in pixels (default: 2048).",
    )
    parser.add_argument(
        "--object",
        type=str,
        default="",
        help="Existing UV-mapped mesh object name to bake. Defaults to a flat 2m x 2m UV plane.",
    )
    parser.add_argument(
        "--preset",
        type=str,
        default="wood",
        choices=sorted(PRESET_NORMAL_SCALES.keys()),
        help="Material preset for default normal scale calibration (default: wood).",
    )
    parser.add_argument(
        "--normal-scale",
        type=float,
        default=None,
        help="Calibrated Godot normal_scale passed to build-tres (defaults to preset value).",
    )
    parser.add_argument(
        "--samples",
        type=int,
        default=16,
        help="Cycles bake samples (default: 16).",
    )
    parser.add_argument(
        "--margin",
        type=int,
        default=-1,
        help="Bake UV margin in pixels (-1 = auto: 0 for flat plane, 16 for custom object).",
    )
    parser.add_argument(
        "--triplanar",
        action="store_true",
        help="Enable uv1_triplanar when --build-tres is invoked.",
    )
    parser.add_argument(
        "--build-tres",
        action="store_true",
        help="Invoke process_pbr.py build-tres to emit a Godot 4 ORMMaterial3D .tres.",
    )
    parser.add_argument(
        "--smoke-test",
        action="store_true",
        help="Build a procedural Principled BSDF test material (Noise + ColorRamp + Roughness + Metallic) and bake it.",
    )

    args = parser.parse_args(script_args)
    if not args.smoke_test and not args.material:
        parser.error("--material is required unless --smoke-test is specified.")
    if args.smoke_test and not args.material:
        args.material = "SmokeTestPBR"
    if args.size < 16:
        parser.error("--size must be >= 16.")
    if args.normal_scale is None:
        args.normal_scale = PRESET_NORMAL_SCALES.get(args.preset, 0.45)
    return args


def build_smoke_test_material(name: str) -> bpy.types.Material:
    """Create a procedural Principled BSDF material for end-to-end bake verification."""
    existing = bpy.data.materials.get(name)
    if existing is not None:
        bpy.data.materials.remove(existing)

    mat = bpy.data.materials.new(name=name)
    if mat.node_tree is None:
        mat.use_nodes = True
    tree = mat.node_tree
    tree.nodes.clear()

    out_node = tree.nodes.new("ShaderNodeOutputMaterial")
    out_node.location = (600, 0)

    bsdf = tree.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (300, 0)

    tex_coord = tree.nodes.new("ShaderNodeTexCoord")
    tex_coord.location = (-600, 0)

    noise = tree.nodes.new("ShaderNodeTexNoise")
    noise.location = (-360, 120)
    noise.inputs["Scale"].default_value = 6.0
    noise.inputs["Detail"].default_value = 6.0
    noise.inputs["Roughness"].default_value = 0.55

    color_ramp = tree.nodes.new("ShaderNodeValToRGB")
    color_ramp.location = (-80, 260)
    color_ramp.color_ramp.elements[0].position = 0.25
    color_ramp.color_ramp.elements[0].color = (0.18, 0.14, 0.11, 1.0)
    color_ramp.color_ramp.elements[1].position = 0.78
    color_ramp.color_ramp.elements[1].color = (0.62, 0.54, 0.44, 1.0)

    rough_map = tree.nodes.new("ShaderNodeMapRange")
    rough_map.location = (-80, 0)
    rough_map.inputs["From Min"].default_value = 0.2
    rough_map.inputs["From Max"].default_value = 0.8
    rough_map.inputs["To Min"].default_value = 0.25
    rough_map.inputs["To Max"].default_value = 0.88

    metal_ramp = tree.nodes.new("ShaderNodeValToRGB")
    metal_ramp.location = (-80, -240)
    metal_ramp.color_ramp.interpolation = "CONSTANT"
    metal_ramp.color_ramp.elements[0].position = 0.0
    metal_ramp.color_ramp.elements[0].color = (0.0, 0.0, 0.0, 1.0)
    metal_ramp.color_ramp.elements[1].position = 0.65
    metal_ramp.color_ramp.elements[1].color = (1.0, 1.0, 1.0, 1.0)

    bump = tree.nodes.new("ShaderNodeBump")
    bump.location = (60, -420)
    bump.inputs["Strength"].default_value = 0.35
    bump.inputs["Distance"].default_value = 0.04

    links = tree.links
    links.new(tex_coord.outputs["UV"], noise.inputs["Vector"])
    links.new(noise.outputs["Fac"], color_ramp.inputs["Fac"])
    links.new(color_ramp.outputs["Color"], bsdf.inputs["Base Color"])
    links.new(noise.outputs["Fac"], rough_map.inputs["Value"])
    links.new(rough_map.outputs["Result"], bsdf.inputs["Roughness"])
    links.new(noise.outputs["Fac"], metal_ramp.inputs["Fac"])
    links.new(metal_ramp.outputs["Color"], bsdf.inputs["Metallic"])
    links.new(noise.outputs["Fac"], bump.inputs["Height"])
    links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    links.new(bsdf.outputs["BSDF"], out_node.inputs["Surface"])

    return mat


def create_tileable_plane(material: bpy.types.Material) -> bpy.types.Object:
    """Create a clean 2m x 2m UV-mapped plane assigned to the target material."""
    bpy.ops.mesh.primitive_plane_add(size=2.0, enter_editmode=False, location=(0.0, 0.0, 0.0))
    plane = bpy.context.active_object
    plane.name = "BakeTilePlane_2m"
    mesh = plane.data
    if not mesh.uv_layers:
        mesh.uv_layers.new(name="UVMap")
    mesh.uv_layers.active_index = 0
    if mesh.materials:
        mesh.materials[0] = material
    else:
        mesh.materials.append(material)
    return plane


def resolve_target_object(
    object_name: str, material: bpy.types.Material
) -> Tuple[bpy.types.Object, bool]:
    """Return (bake_object, is_temp_plane) ready for Cycles baking."""
    if object_name:
        obj = bpy.data.objects.get(object_name)
        if obj is None:
            raise ValueError(f"Object '{object_name}' not found in scene.")
        if obj.type != "MESH":
            raise ValueError(f"Object '{object_name}' is type '{obj.type}', expected MESH.")
        if not obj.data.uv_layers:
            raise ValueError(f"Object '{object_name}' has no UV layers for baking.")
        has_mat = any(slot.material == material for slot in obj.material_slots)
        if not has_mat:
            if obj.data.materials:
                obj.data.materials[0] = material
            else:
                obj.data.materials.append(material)
        return obj, False

    return create_tileable_plane(material), True


def configure_cycles(scene: bpy.types.Scene, samples: int, margin: int) -> None:
    """Configure deterministic CPU Cycles baking settings."""
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = max(1, samples)
    scene.cycles.use_adaptive_sampling = False
    scene.cycles.use_denoising = False
    scene.render.bake.margin = max(0, margin)
    scene.render.bake.use_clear = True
    scene.render.bake.use_selected_to_active = False


def select_only(obj: bpy.types.Object) -> None:
    """Ensure only the bake target object is selected and active."""
    bpy.ops.object.select_all(action="DESELECT")
    obj.hide_viewport = False
    obj.hide_render = False
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


def find_material_output(tree: bpy.types.NodeTree) -> bpy.types.Node:
    """Locate the active Material Output node in a shader node tree."""
    for node in tree.nodes:
        if node.type == "OUTPUT_MATERIAL" and getattr(node, "is_active_output", True):
            return node
    for node in tree.nodes:
        if node.type == "OUTPUT_MATERIAL":
            return node
    raise ValueError("Material has no ShaderNodeOutputMaterial node.")


def find_principled_bsdf(tree: bpy.types.NodeTree) -> Optional[bpy.types.Node]:
    """Locate the Principled BSDF node feeding the Material Output, if any."""
    out_node = find_material_output(tree)
    surface_input = out_node.inputs.get("Surface")
    if surface_input and surface_input.is_linked:
        src = surface_input.links[0].from_node
        if src.type == "BSDF_PRINCIPLED":
            return src
    for node in tree.nodes:
        if node.type == "BSDF_PRINCIPLED":
            return node
    return None


def make_bake_image(name: str, size: int, colorspace: str) -> bpy.types.Image:
    """Create a fresh square Blender image configured for sRGB or Non-Color baking."""
    existing = bpy.data.images.get(name)
    if existing is not None:
        bpy.data.images.remove(existing)
    img = bpy.data.images.new(name=name, width=size, height=size, alpha=False, float_buffer=False)
    img.colorspace_settings.name = colorspace
    return img


def save_image_png(img: bpy.types.Image, out_path: Path) -> None:
    """Write a Blender Image directly to an 8-bit RGB PNG without view transform."""
    out_path.parent.mkdir(parents=True, exist_ok=True)
    img.filepath_raw = str(out_path)
    img.file_format = "PNG"
    img.save()


def set_active_bake_node(tree: bpy.types.NodeTree, img: bpy.types.Image) -> bpy.types.Node:
    """Attach or reuse the active ShaderNodeTexImage target node for Cycles baking."""
    bake_node = tree.nodes.get("__BELLASDK_BAKE_TARGET__")
    if bake_node is None:
        bake_node = tree.nodes.new("ShaderNodeTexImage")
        bake_node.name = "__BELLASDK_BAKE_TARGET__"
        bake_node.location = (600, -350)
    bake_node.image = img
    for node in tree.nodes:
        node.select = False
    bake_node.select = True
    tree.nodes.active = bake_node
    return bake_node


def read_image_luma(img: bpy.types.Image, size: int) -> np.ndarray:
    """Read a Blender image's pixel buffer as a 2D float32 array in [0.0, 1.0]."""
    raw = np.empty(size * size * 4, dtype=np.float32)
    img.pixels.foreach_get(raw)
    rgba = raw.reshape((size, size, 4))
    return np.clip(rgba[..., 0], 0.0, 1.0)


def bake_socket_via_emit(
    tree: bpy.types.NodeTree,
    out_node: bpy.types.Node,
    socket: bpy.types.NodeSocket,
    img_name: str,
    size: int,
) -> np.ndarray:
    """Bake a linked scalar/color socket via temporary Emission pass, or return constant."""
    if not socket.is_linked:
        val = float(np.clip(socket.default_value, 0.0, 1.0))
        return np.full((size, size), val, dtype=np.float32)

    surface_input = out_node.inputs["Surface"]
    orig_surface_from = surface_input.links[0].from_socket if surface_input.is_linked else None
    src_socket = socket.links[0].from_socket

    emit_node = tree.nodes.new("ShaderNodeEmission")
    emit_node.name = "__BELLASDK_TEMP_EMIT__"
    emit_node.inputs["Strength"].default_value = 1.0

    img = make_bake_image(img_name, size, "Non-Color")
    set_active_bake_node(tree, img)

    try:
        tree.links.new(src_socket, emit_node.inputs["Color"])
        for link in list(surface_input.links):
            tree.links.remove(link)
        tree.links.new(emit_node.outputs["Emission"], surface_input)
        bpy.ops.object.bake(type="EMIT")
        return read_image_luma(img, size)
    finally:
        for link in list(surface_input.links):
            tree.links.remove(link)
        if orig_surface_from is not None:
            tree.links.new(orig_surface_from, surface_input)
        tree.nodes.remove(emit_node)
        bpy.data.images.remove(img)


def bake_albedo_diffuse(
    tree: bpy.types.NodeTree,
    bsdf: Optional[bpy.types.Node],
    size: int,
    out_path: Path,
) -> None:
    """Bake sRGB color-only DIFFUSE albedo, temporarily zeroing Metallic so metals keep Base Color."""
    metal_socket = bsdf.inputs.get("Metallic") if bsdf is not None else None
    saved_metal_val: Optional[float] = None
    saved_metal_from: Optional[bpy.types.NodeSocket] = None

    if metal_socket is not None:
        saved_metal_val = float(metal_socket.default_value)
        if metal_socket.is_linked:
            saved_metal_from = metal_socket.links[0].from_socket
            for link in list(metal_socket.links):
                tree.links.remove(link)
        metal_socket.default_value = 0.0

    img = make_bake_image("__BELLASDK_ALBEDO__", size, "sRGB")
    set_active_bake_node(tree, img)

    try:
        bpy.ops.object.bake(
            type="DIFFUSE",
            pass_filter={"COLOR"},
        )
        save_image_png(img, out_path)
    finally:
        if metal_socket is not None:
            if saved_metal_from is not None:
                tree.links.new(saved_metal_from, metal_socket)
            if saved_metal_val is not None:
                metal_socket.default_value = saved_metal_val
        bpy.data.images.remove(img)


def bake_normal_opengl(tree: bpy.types.NodeTree, size: int, out_path: Path) -> None:
    """Bake tangent-space OpenGL (+Y) normal map."""
    img = make_bake_image("__BELLASDK_NORMAL__", size, "Non-Color")
    set_active_bake_node(tree, img)
    try:
        bpy.ops.object.bake(
            type="NORMAL",
            normal_space="TANGENT",
            normal_r="POS_X",
            normal_g="POS_Y",
            normal_b="POS_Z",
        )
        save_image_png(img, out_path)
    finally:
        bpy.data.images.remove(img)


def bake_ao_channel(tree: bpy.types.NodeTree, size: int) -> np.ndarray:
    """Bake linear Cycles Ambient Occlusion channel."""
    img = make_bake_image("__BELLASDK_AO__", size, "Non-Color")
    set_active_bake_node(tree, img)
    try:
        bpy.ops.object.bake(type="AO")
        return read_image_luma(img, size)
    finally:
        bpy.data.images.remove(img)


def bake_roughness_fallback(tree: bpy.types.NodeTree, size: int) -> np.ndarray:
    """Fallback Cycles ROUGHNESS bake when no Principled BSDF node is present."""
    img = make_bake_image("__BELLASDK_ROUGHNESS__", size, "Non-Color")
    set_active_bake_node(tree, img)
    try:
        bpy.ops.object.bake(type="ROUGHNESS")
        return read_image_luma(img, size)
    finally:
        bpy.data.images.remove(img)


def save_orm_png(
    ao: np.ndarray,
    roughness: np.ndarray,
    metallic: np.ndarray,
    size: int,
    out_path: Path,
) -> None:
    """Pack linear R=AO, G=Roughness, B=Metallic into a single PNG via Blender Image."""
    orm_rgba = np.ones((size, size, 4), dtype=np.float32)
    orm_rgba[..., 0] = np.clip(ao, 0.0, 1.0)
    orm_rgba[..., 1] = np.clip(roughness, 0.0, 1.0)
    orm_rgba[..., 2] = np.clip(metallic, 0.0, 1.0)

    img = make_bake_image("__BELLASDK_ORM__", size, "Non-Color")
    try:
        img.pixels.foreach_set(orm_rgba.ravel())
        save_image_png(img, out_path)
    finally:
        bpy.data.images.remove(img)


def find_process_pbr_script() -> Path:
    """Locate process_pbr.py under .agents/skills/asset/scripts/, asset/scripts/, or pbr/scripts/."""
    script_dir = Path(__file__).resolve().parent
    repo_root = script_dir.parent.parent
    candidates = [
        repo_root / ".agents" / "skills" / "asset" / "scripts" / "process_pbr.py",
        repo_root / "asset" / "scripts" / "process_pbr.py",
        repo_root / ".agents" / "skills" / "pbr" / "scripts" / "process_pbr.py",
    ]
    for candidate in candidates:
        if candidate.is_file():
            return candidate
    raise FileNotFoundError(
        "Could not locate process_pbr.py in .agents/skills/asset/scripts/, "
        "asset/scripts/, or .agents/skills/pbr/scripts/."
    )


def invoke_build_tres(
    slug: str,
    albedo_path: Path,
    normal_path: Path,
    orm_path: Path,
    out_dir: Path,
    normal_scale: float,
    triplanar: bool,
) -> Path:
    """Invoke process_pbr.py build-tres to generate a calibrated Godot 4 ORMMaterial3D."""
    process_pbr = find_process_pbr_script()
    python_bin = shutil.which("python3") or sys.executable
    tres_path = out_dir / f"{slug}.tres"

    cmd = [
        python_bin,
        str(process_pbr),
        "build-tres",
        "--name",
        slug,
        "--albedo",
        str(albedo_path),
        "--orm",
        str(orm_path),
        "--normal",
        str(normal_path),
        "--normal-scale",
        f"{normal_scale:.4g}",
        "--output",
        str(tres_path),
    ]
    if triplanar:
        cmd.append("--triplanar")

    result = subprocess.run(cmd, check=False, capture_output=True, text=True)
    if result.returncode != 0:
        raise RuntimeError(
            f"process_pbr.py build-tres failed (exit {result.returncode}):\n"
            f"{result.stdout}\n{result.stderr}"
        )
    if result.stdout.strip():
        print(result.stdout.strip())
    return tres_path


def main() -> None:
    """Entry point for headless Blender PBR + ORM baking."""
    args = parse_args(sys.argv)
    out_dir: Path = args.out_dir.resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    if args.smoke_test:
        material = build_smoke_test_material(args.material)
    else:
        material = bpy.data.materials.get(args.material)
        if material is None:
            available = ", ".join(m.name for m in bpy.data.materials) or "<none>"
            raise ValueError(f"Material '{args.material}' not found. Available: {available}")

    if material.node_tree is None:
        raise ValueError(f"Material '{material.name}' does not use shader nodes.")

    target_obj, is_temp_plane = resolve_target_object(args.object, material)
    effective_margin = args.margin if args.margin >= 0 else (0 if is_temp_plane else 16)
    configure_cycles(bpy.context.scene, samples=args.samples, margin=effective_margin)
    select_only(target_obj)

    hidden_render_objs: list[Tuple[bpy.types.Object, bool]] = []
    if is_temp_plane:
        for scene_obj in bpy.context.scene.objects:
            if scene_obj != target_obj and not scene_obj.hide_render:
                hidden_render_objs.append((scene_obj, scene_obj.hide_render))
                scene_obj.hide_render = True

    tree = material.node_tree
    out_node = find_material_output(tree)
    bsdf = find_principled_bsdf(tree)

    albedo_path = out_dir / f"{args.slug}_albedo.png"
    normal_path = out_dir / f"{args.slug}_normal.png"
    orm_path = out_dir / f"{args.slug}_orm.png"

    try:
        print(
            f"[bake_pbr_orm] Baking '{material.name}' on '{target_obj.name}' "
            f"({args.size}x{args.size}, samples={args.samples}, margin={effective_margin})..."
        )
        bake_albedo_diffuse(tree, bsdf, args.size, albedo_path)
        bake_normal_opengl(tree, args.size, normal_path)
        ao_ch = bake_ao_channel(tree, args.size)

        if bsdf is not None:
            rough_ch = bake_socket_via_emit(
                tree, out_node, bsdf.inputs["Roughness"], "__BELLASDK_ROUGH__", args.size
            )
            metal_ch = bake_socket_via_emit(
                tree, out_node, bsdf.inputs["Metallic"], "__BELLASDK_METAL__", args.size
            )
        else:
            rough_ch = bake_roughness_fallback(tree, args.size)
            metal_ch = np.zeros((args.size, args.size), dtype=np.float32)

        save_orm_png(ao_ch, rough_ch, metal_ch, args.size, orm_path)
    finally:
        for scene_obj, prev_hide in hidden_render_objs:
            scene_obj.hide_render = prev_hide
        bake_node = tree.nodes.get("__BELLASDK_BAKE_TARGET__")
        if bake_node is not None:
            tree.nodes.remove(bake_node)
        if is_temp_plane and target_obj.name in bpy.data.objects:
            mesh_data = target_obj.data
            bpy.data.objects.remove(target_obj, do_unlink=True)
            if mesh_data.users == 0:
                bpy.data.meshes.remove(mesh_data)

    print(f"[bake_pbr_orm] Albedo: {albedo_path}")
    print(f"[bake_pbr_orm] Normal: {normal_path}")
    print(f"[bake_pbr_orm] ORM:    {orm_path}")

    if args.build_tres:
        tres_path = invoke_build_tres(
            slug=args.slug,
            albedo_path=albedo_path,
            normal_path=normal_path,
            orm_path=orm_path,
            out_dir=out_dir,
            normal_scale=args.normal_scale,
            triplanar=args.triplanar,
        )
        print(f"[bake_pbr_orm] Tres:   {tres_path}")


if __name__ == "__main__":
    main()
