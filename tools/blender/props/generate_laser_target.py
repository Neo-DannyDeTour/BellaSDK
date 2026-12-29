#!/usr/bin/env python3
"""Generate laser_target.glb matching ref_laser_target plate.

Coordinate contract (export_yup=True maps Blender (X,Y,Z) -> Godot (X,Z,-Y)):
- ~0.90m x 0.90m x 0.48m centered around origin (matches existing 1.0m BoxShape3D).
- Front receptor face points +Y Blender -> -Z Godot.
- Separate named objects:
  - HousingFrame: octagonal bolted cast-steel mounting flange, radial gussets,
    4 heavy radial clamps curving over the outer dome bezel, ribbed collar,
    short capped conduit boss on -X side (no hose!).
  - InnerGlassChamber: thick inner cylindrical optical glass chamber around core.
  - OuterGlassDome: outer faceted octagonal armored optical glass dome.
  - CitadelCoreMesh: smooth subdivided icosphere centered inside InnerGlassChamber.
- Baked 2K Albedo + ORM + OpenGL +Y Normal (normal_scale = 0.45).
"""

from __future__ import annotations

import math
import sys
from pathlib import Path

import bmesh
import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))
from _hard_surface_common import (  # noqa: E402
    bake_shared_orm_atlas,
    clear_scene,
    count_tris,
    join_with_pivot,
    make_box,
    make_cast_steel_mat,
    make_cyl,
    make_dark_gunmetal_mat,
    make_hex_bolt,
    make_lathe,
    set_smooth,
    smart_unwrap_multi,
)

OUT_DIR = Path("assets/models/props/laser_target")
TEX_DIR = OUT_DIR / "textures"
GLB_PATH = OUT_DIR / "laser_target.glb"
BLEND_PATH = OUT_DIR / "laser_target.blend"


def make_glass_mat(name: str, rgba: tuple[float, float, float, float], alpha: float) -> bpy.types.Material:
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = rgba
    bsdf.inputs["Roughness"].default_value = 0.08
    bsdf.inputs["Metallic"].default_value = 0.0
    if "Transmission Weight" in bsdf.inputs:
        bsdf.inputs["Transmission Weight"].default_value = 0.90
    if "IOR" in bsdf.inputs:
        bsdf.inputs["IOR"].default_value = 1.50
    if "Alpha" in bsdf.inputs:
        bsdf.inputs["Alpha"].default_value = alpha
    return mat


def make_citadel_core_mat() -> bpy.types.Material:
    mat = bpy.data.materials.new("Mat_CitadelCore")
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.35, 0.88, 0.98, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.14
    bsdf.inputs["Metallic"].default_value = 0.0
    if "Emission Color" in bsdf.inputs:
        bsdf.inputs["Emission Color"].default_value = (0.35, 0.88, 1.0, 1.0)
        bsdf.inputs["Emission Strength"].default_value = 2.4
    return mat


def build_housing(mat_steel: bpy.types.Material, mat_gun: bpy.types.Material) -> bpy.types.Object:
    parts: list[bpy.types.Object] = []

    # Back octagonal mounting flange (~0.90m across)
    flange = make_cyl(
        "BackFlange",
        0.465,
        0.056,
        8,
        (0.0, -0.212, 0.0),
        mat_steel,
        rot=(math.pi * 0.5, math.pi / 8.0, 0.0),
        bevel=0.008,
    )
    parts.append(flange)

    # 8 large anchor hex bolts on back flange
    for i in range(8):
        a = i * (2.0 * math.pi / 8.0) + math.pi / 8.0
        parts.append(
            make_hex_bolt(
                f"FlangeBolt_{i}",
                0.022,
                0.024,
                (math.cos(a) * 0.405, -0.175, math.sin(a) * 0.405),
                mat_gun,
                rot=(math.pi * 0.5, 0.0, 0.0),
            )
        )

    # Main hollow octagonal stepped housing body (closed rear recess + forward collar ring)
    collar_prof = [
        (0.375, -0.184),
        (0.375, 0.028),
        (0.355, 0.050),
        (0.355, 0.105),
        (0.312, 0.130),
        (0.248, 0.130),
        (0.228, 0.105),
        (0.228, -0.120),
        (0.010, -0.128),
    ]
    parts.append(make_lathe("HousingDrum", collar_prof, 8, mat_steel, axis="Y", loc=(0.0, 0.0, 0.0)))
    # Rotate octagonal drum by 22.5 deg so flats align with world X/Z
    parts[-1].rotation_euler = (0.0, math.pi / 8.0, 0.0)
    bpy.context.view_layer.objects.active = parts[-1]
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)

    # Inner dark ribbed optical chamber liner ring
    liner_prof = [
        (0.185, -0.095),
        (0.222, -0.095),
        (0.222, 0.068),
        (0.195, 0.088),
        (0.178, 0.088),
        (0.178, 0.055),
        (0.185, 0.045),
    ]
    parts.append(make_lathe("InnerLiner", liner_prof, 24, mat_gun, axis="Y"))

    # 8 radial rear gusset ribs around drum
    for i in range(8):
        a = i * (2.0 * math.pi / 8.0) + math.pi / 8.0
        parts.append(
            make_box(
                f"RadialGusset_{i}",
                (0.028, 0.215, 0.092),
                (math.cos(a) * 0.362, -0.082, math.sin(a) * 0.362),
                mat_steel,
                bevel=0.004,
                rot=(0.0, -a + math.pi * 0.5, 0.0),
            )
        )

    # 4 heavy armored radial retention clamps at 45/135/225/315 deg
    for i in range(4):
        a = math.radians(45.0 + 90.0 * i)
        ca, sa = math.cos(a), math.sin(a)
        # Outer clamp block on drum side
        parts.append(
            make_box(
                f"ClampSide_{i}",
                (0.092, 0.160, 0.052),
                (ca * 0.352, 0.048, sa * 0.352),
                mat_gun,
                bevel=0.005,
                rot=(0.0, -a + math.pi * 0.5, 0.0),
            )
        )
        # Front clamping lip hooking over outer glass dome rim
        parts.append(
            make_box(
                f"ClampTip_{i}",
                (0.084, 0.052, 0.086),
                (ca * 0.296, 0.130, sa * 0.296),
                mat_gun,
                bevel=0.005,
                rot=(0.0, -a + math.pi * 0.5, 0.0),
            )
        )
        # Fastener bolt on each clamp lip
        parts.append(
            make_hex_bolt(
                f"ClampBolt_{i}",
                0.012,
                0.016,
                (ca * 0.312, 0.156, sa * 0.312),
                mat_steel,
                rot=(math.pi * 0.5, 0.0, 0.0),
            )
        )

    # Short capped conduit boss on -X side (no hose!)
    parts.append(make_cyl("ConduitBossBase", 0.068, 0.072, 12, (-0.365, -0.045, 0.0), mat_gun, rot=(0.0, math.pi * 0.5, 0.0), bevel=0.004))
    parts.append(make_cyl("ConduitBossCap", 0.052, 0.044, 12, (-0.415, -0.045, 0.0), mat_steel, rot=(0.0, math.pi * 0.5, 0.0), bevel=0.004))

    return join_with_pivot(parts, "HousingFrame", (0.0, 0.0, 0.0))


def build_inner_glass(mat_glass: bpy.types.Material) -> bpy.types.Object:
    obj = make_cyl(
        "InnerGlassChamber",
        0.168,
        0.185,
        32,
        (0.0, 0.025, 0.0),
        mat_glass,
        rot=(math.pi * 0.5, 0.0, 0.0),
        bevel=0.008,
    )
    obj.data.name = "InnerGlassChamber"
    set_smooth(obj)
    return obj


def build_outer_glass_dome(mat_glass: bpy.types.Material) -> bpy.types.Object:
    """Faceted octagonal armored optical glass dome facing +Y Blender (-Z Godot)."""
    prof = [
        (0.282, 0.105),
        (0.278, 0.132),
        (0.212, 0.212),
        (0.118, 0.240),
        (0.004, 0.240),
    ]
    obj = make_lathe("OuterGlassDome", prof, 8, mat_glass, axis="Y")
    obj.rotation_euler = (0.0, math.pi / 8.0, 0.0)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    # Keep faceted armored panes crisp
    obj.data.polygons.foreach_set("use_smooth", [False] * len(obj.data.polygons))
    obj.data.update()
    return obj


def build_citadel_core(mat_core: bpy.types.Material) -> bpy.types.Object:
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=3, radius=0.088, location=(0.0, 0.022, 0.0))
    obj = bpy.context.active_object
    obj.name = "CitadelCoreMesh"
    obj.data.name = "CitadelCoreMesh"
    set_smooth(obj)
    obj.data.materials.append(mat_core)
    return obj


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    TEX_DIR.mkdir(parents=True, exist_ok=True)
    clear_scene()

    mat_steel = make_cast_steel_mat()
    mat_gun = make_dark_gunmetal_mat()
    mat_inner_glass = make_glass_mat("Mat_InnerGlassChamber", (0.78, 0.94, 0.96, 1.0), 0.28)
    mat_outer_glass = make_glass_mat("Mat_OuterGlassDome", (0.84, 0.95, 0.95, 1.0), 0.22)
    mat_core = make_citadel_core_mat()

    housing = build_housing(mat_steel, mat_gun)
    inner_g = build_inner_glass(mat_inner_glass)
    outer_g = build_outer_glass_dome(mat_outer_glass)
    core = build_citadel_core(mat_core)

    total_tris = sum(count_tris(o) for o in (housing, inner_g, outer_g, core))
    print(
        f"[laser_target] HousingFrame={count_tris(housing)}, InnerGlassChamber={count_tris(inner_g)}, "
        f"OuterGlassDome={count_tris(outer_g)}, CitadelCoreMesh={count_tris(core)}, Total={total_tris} tris"
    )

    smart_unwrap_multi([housing], margin=0.006)
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND_PATH.resolve()))

    bake_shared_orm_atlas(
        [housing],
        TEX_DIR,
        "laser_target",
        size=2048,
        samples=10,
        normal_scale=0.45,
    )

    bpy.ops.export_scene.gltf(
        filepath=str(GLB_PATH.resolve()),
        export_format="GLB",
        export_yup=True,
        export_texcoords=True,
        export_normals=True,
        export_materials="EXPORT",
    )
    print(f"[laser_target] exported {GLB_PATH}")


if __name__ == "__main__":
    main()
