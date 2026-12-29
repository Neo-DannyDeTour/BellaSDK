#!/usr/bin/env python3
"""Generate reflector_mirror.glb matching ref_reflector_mirror_v3 plate.

ZERO cables/hoses!
Coordinate contract (export_yup=True maps Blender (X,Y,Z) -> Godot (X,Z,-Y)):
- Ground pivot at Z = 0 Blender -> Y = 0 Godot.
- Optical head centered at Z = 1.12m Blender -> Y = 1.12m Godot (matches StationaryLaserStand).
- Outgoing brass aperture faces +Y Blender -> -Z Godot; rear shield & handle at -Y Blender -> +Z Godot.
- Separate named objects:
  - PedestalBase: origin (0, 0, 0)
  - MirrorHeadFrame: origin (0, 0, 1.12) Blender -> (0, 1.12, 0) Godot
  - OpticalGlassGlobe: smooth clear spherical shell around open 300+ cavity
  - PrismCrystalCore: faceted double-terminated hexagonal crystal prism at (0, 0, 1.12)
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
    make_knurled_grip_mat,
    make_lathe,
    make_tarnished_brass_mat,
    set_smooth,
    smart_unwrap_multi,
)

OUT_DIR = Path("assets/models/props/reflector_mirror")
TEX_DIR = OUT_DIR / "textures"
GLB_PATH = OUT_DIR / "reflector_mirror.glb"
BLEND_PATH = OUT_DIR / "reflector_mirror.blend"
AXIS_Z = 1.12
GLOBE_R = 0.255


def make_optical_glass_mat() -> bpy.types.Material:
    mat = bpy.data.materials.new("Mat_OpticalGlassGlobe")
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.86, 0.94, 0.96, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.06
    bsdf.inputs["Metallic"].default_value = 0.0
    if "Transmission Weight" in bsdf.inputs:
        bsdf.inputs["Transmission Weight"].default_value = 0.94
    if "IOR" in bsdf.inputs:
        bsdf.inputs["IOR"].default_value = 1.52
    if "Alpha" in bsdf.inputs:
        bsdf.inputs["Alpha"].default_value = 0.22
    return mat


def make_prism_crystal_mat() -> bpy.types.Material:
    mat = bpy.data.materials.new("Mat_PrismCrystal")
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.58, 0.90, 0.92, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.08
    bsdf.inputs["Metallic"].default_value = 0.0
    if "Transmission Weight" in bsdf.inputs:
        bsdf.inputs["Transmission Weight"].default_value = 0.80
    if "Emission Color" in bsdf.inputs:
        bsdf.inputs["Emission Color"].default_value = (0.42, 0.86, 0.92, 1.0)
        bsdf.inputs["Emission Strength"].default_value = 1.15
    return mat


def build_pedestal(mat_steel: bpy.types.Material, mat_gun: bpy.types.Material) -> bpy.types.Object:
    parts: list[bpy.types.Object] = []

    base_plate = make_cyl("BasePlate", 0.26, 0.048, 8, (0.0, 0.0, 0.024), mat_steel, rot=(0.0, 0.0, math.pi / 8.0), bevel=0.005)
    parts.append(base_plate)
    boss = make_cyl("BaseBoss", 0.165, 0.030, 8, (0.0, 0.0, 0.060), mat_steel, rot=(0.0, 0.0, math.pi / 8.0), bevel=0.004)
    parts.append(boss)

    for i in range(8):
        a = i * (2.0 * math.pi / 8.0)
        parts.append(make_hex_bolt(f"BaseBolt_{i}", 0.015, 0.018, (math.cos(a) * 0.21, math.sin(a) * 0.21, 0.055), mat_gun))
        parts.append(make_cyl(f"BaseWasher_{i}", 0.021, 0.005, 10, (math.cos(a) * 0.21, math.sin(a) * 0.21, 0.049), mat_steel))

    col_prof = [
        (0.112, 0.070),
        (0.100, 0.095),
        (0.088, 0.125),
        (0.088, 0.655),
        (0.102, 0.680),
        (0.138, 0.700),
        (0.138, 0.735),
        (0.098, 0.752),
        (0.098, 0.818),
        (0.116, 0.835),
        (0.116, 0.865),
    ]
    parts.append(make_lathe("ColumnCore", col_prof, 24, mat_steel, axis="Z"))

    for i in range(8):
        a = i * (2.0 * math.pi / 8.0)
        parts.append(make_hex_bolt(f"ColBolt_{i}", 0.009, 0.013, (math.cos(a) * 0.120, math.sin(a) * 0.120, 0.740), mat_gun))

    return join_with_pivot(parts, "PedestalBase", (0.0, 0.0, 0.0))


def make_meridian_rib(name: str, azimuth_rad: float, mat: bpy.types.Material) -> bpy.types.Object:
    """Curved tarnished-brass meridian rib hugging the glass globe outside radius."""
    curve_data = bpy.data.curves.new(name + "_c", type="CURVE")
    curve_data.dimensions = "3D"
    curve_data.bevel_depth = 0.0115
    curve_data.bevel_resolution = 2
    curve_data.resolution_u = 10

    sp = curve_data.splines.new("POLY")
    steps = 16
    sp.points.add(steps)
    r = GLOBE_R + 0.006
    ca, sa = math.cos(azimuth_rad), math.sin(azimuth_rad)
    for k in range(steps + 1):
        lat = math.radians(-62.0 + 124.0 * (k / steps))
        rr = math.cos(lat) * r
        z = AXIS_Z + math.sin(lat) * r
        sp.points[k].co = (ca * rr, sa * rr, z, 1.0)

    obj = bpy.data.objects.new(name, curve_data)
    bpy.context.scene.collection.objects.link(obj)
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.convert(target="MESH")
    rib = bpy.context.active_object
    set_smooth(rib)
    rib.data.materials.append(mat)
    return rib


def make_rear_shield(mat_gun: bpy.types.Material) -> bpy.types.Object:
    """Solid opaque ~60-degree curved dark cast-iron rear backing shield at -Y Blender (+Z Godot)."""
    bm = bmesh.new()
    segs_u = 14
    segs_v = 14
    half_az = math.radians(32.0)  # ~64 deg total opaque rear shield
    r_in = GLOBE_R + 0.003
    r_out = GLOBE_R + 0.024

    def grid(r: float) -> list[list[bmesh.types.BMVert]]:
        g = []
        for iv in range(segs_v + 1):
            lat = math.radians(-62.0 + 124.0 * (iv / segs_v))
            row = []
            for iu in range(segs_u + 1):
                az = -math.pi * 0.5 - half_az + 2.0 * half_az * (iu / segs_u)
                rr = math.cos(lat) * r
                row.append(bm.verts.new((math.cos(az) * rr, math.sin(az) * rr, AXIS_Z + math.sin(lat) * r)))
            g.append(row)
        return g

    g_in = grid(r_in)
    g_out = grid(r_out)
    for iv in range(segs_v):
        for iu in range(segs_u):
            bm.faces.new((g_out[iv][iu], g_out[iv][iu + 1], g_out[iv + 1][iu + 1], g_out[iv + 1][iu]))
            bm.faces.new((g_in[iv][iu + 1], g_in[iv][iu], g_in[iv + 1][iu], g_in[iv + 1][iu + 1]))
    # Rim caps
    for iu in range(segs_u):
        bm.faces.new((g_in[0][iu], g_in[0][iu + 1], g_out[0][iu + 1], g_out[0][iu]))
        bm.faces.new((g_out[-1][iu], g_out[-1][iu + 1], g_in[-1][iu + 1], g_in[-1][iu]))
    for iv in range(segs_v):
        bm.faces.new((g_out[iv][0], g_in[iv][0], g_in[iv + 1][0], g_out[iv + 1][0]))
        bm.faces.new((g_in[iv][-1], g_out[iv][-1], g_out[iv + 1][-1], g_in[iv + 1][-1]))

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new("RearShield")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new("RearShield", mesh)
    bpy.context.scene.collection.objects.link(obj)
    set_smooth(obj)
    obj.data.materials.append(mat_gun)
    return obj


def build_mirror_head(
    mat_steel: bpy.types.Material,
    mat_gun: bpy.types.Material,
    mat_brass: bpy.types.Material,
    mat_grip: bpy.types.Material,
) -> bpy.types.Object:
    parts: list[bpy.types.Object] = []

    # Bottom & top bolted circular cast-steel caps
    bot_prof = [
        (0.115, AXIS_Z - 0.258),
        (0.188, AXIS_Z - 0.244),
        (0.205, AXIS_Z - 0.228),
        (0.205, AXIS_Z - 0.204),
        (0.168, AXIS_Z - 0.194),
        (0.055, AXIS_Z - 0.202),
    ]
    parts.append(make_lathe("BotCap", bot_prof, 28, mat_steel, axis="Z"))

    top_prof = [
        (0.008, AXIS_Z + 0.272),
        (0.105, AXIS_Z + 0.268),
        (0.175, AXIS_Z + 0.248),
        (0.196, AXIS_Z + 0.226),
        (0.196, AXIS_Z + 0.206),
        (0.162, AXIS_Z + 0.196),
    ]
    parts.append(make_lathe("TopCap", top_prof, 28, mat_steel, axis="Z"))

    # Bolts around top and bottom caps
    for i in range(10):
        a = i * (2.0 * math.pi / 10.0)
        parts.append(make_hex_bolt(f"BotCapBolt_{i}", 0.0085, 0.012, (math.cos(a) * 0.188, math.sin(a) * 0.188, AXIS_Z - 0.202), mat_gun))
        parts.append(make_hex_bolt(f"TopCapBolt_{i}", 0.0085, 0.012, (math.cos(a) * 0.176, math.sin(a) * 0.176, AXIS_Z + 0.222), mat_gun))

    # Slim curved brass meridian ribs leaving 300+ horizontally wide-open glass!
    for idx, deg in enumerate((38.0, 142.0, 215.0, 325.0)):
        parts.append(make_meridian_rib(f"MeridianRib_{idx}", math.radians(deg), mat_brass))

    # Front (+Y Blender / -Z Godot) machined brass circular emitter aperture bezel
    bez_prof = [
        (0.072, GLOBE_R - 0.012),
        (0.098, GLOBE_R - 0.008),
        (0.104, GLOBE_R + 0.004),
        (0.104, GLOBE_R + 0.020),
        (0.094, GLOBE_R + 0.028),
        (0.070, GLOBE_R + 0.028),
        (0.064, GLOBE_R + 0.016),
        (0.064, GLOBE_R - 0.012),
    ]
    parts.append(make_lathe("ApertureBezel", bez_prof, 28, mat_brass, axis="Y", loc=(0.0, 0.0, AXIS_Z)))
    for i in range(6):
        a = i * (math.pi / 3.0)
        parts.append(
            make_hex_bolt(
                f"BezelBolt_{i}",
                0.006,
                0.008,
                (math.cos(a) * 0.088, GLOBE_R + 0.026, AXIS_Z + math.sin(a) * 0.088),
                mat_gun,
                rot=(math.pi * 0.5, 0.0, 0.0),
            )
        )

    # Rear ~60 deg opaque dark cast-iron backing shield at -Y Blender (+Z Godot)
    parts.append(make_rear_shield(mat_gun))

    # Rear flared trapezoidal black steel spade grip handle + knurled vertical bar
    parts.append(make_box("HandleBracket", (0.118, 0.036, 0.096), (0.0, -GLOBE_R - 0.026, AXIS_Z), mat_gun, bevel=0.004))
    parts.append(make_box("HandleArmTop", (0.028, 0.165, 0.022), (0.0, -GLOBE_R - 0.102, AXIS_Z + 0.058), mat_steel, bevel=0.003, rot=(-0.22, 0.0, 0.0)))
    parts.append(make_box("HandleArmBot", (0.028, 0.165, 0.022), (0.0, -GLOBE_R - 0.102, AXIS_Z - 0.058), mat_steel, bevel=0.003, rot=(0.22, 0.0, 0.0)))
    parts.append(make_cyl("HandleGrip", 0.022, 0.172, 16, (0.0, -GLOBE_R - 0.178, AXIS_Z), mat_grip, bevel=0.003))
    parts.append(make_cyl("HandleCapTop", 0.028, 0.016, 14, (0.0, -GLOBE_R - 0.178, AXIS_Z + 0.088), mat_steel, bevel=0.002))
    parts.append(make_cyl("HandleCapBot", 0.028, 0.016, 14, (0.0, -GLOBE_R - 0.178, AXIS_Z - 0.088), mat_steel, bevel=0.002))

    # Small inner bottom pedestal stem supporting crystal prism
    parts.append(make_cyl("CrystalStem", 0.026, 0.068, 12, (0.0, 0.0, AXIS_Z - 0.170), mat_brass, bevel=0.002))

    return join_with_pivot(parts, "MirrorHeadFrame", (0.0, 0.0, AXIS_Z))


def build_glass_globe(mat_glass: bpy.types.Material) -> bpy.types.Object:
    bpy.ops.mesh.primitive_uv_sphere_add(segments=36, ring_count=22, radius=GLOBE_R, location=(0.0, 0.0, AXIS_Z))
    obj = bpy.context.active_object
    obj.name = "OpticalGlassGlobe"
    obj.data.name = "OpticalGlassGlobe"
    set_smooth(obj)
    obj.data.materials.append(mat_glass)
    return obj


def build_prism_crystal(mat_prism: bpy.types.Material) -> bpy.types.Object:
    """Faceted double-terminated hexagonal crystal prism centered at (0, 0, 1.12)."""
    bm = bmesh.new()
    segs = 6
    r = 0.056
    h_body = 0.068
    h_tip = 0.132

    top_tip = bm.verts.new((0.0, 0.0, AXIS_Z + h_tip))
    bot_tip = bm.verts.new((0.0, 0.0, AXIS_Z - h_tip))
    top_ring = []
    bot_ring = []
    for i in range(segs):
        a = i * (2.0 * math.pi / segs)
        top_ring.append(bm.verts.new((math.cos(a) * r, math.sin(a) * r, AXIS_Z + h_body)))
        bot_ring.append(bm.verts.new((math.cos(a) * r, math.sin(a) * r, AXIS_Z - h_body)))
    for i in range(segs):
        j = (i + 1) % segs
        bm.faces.new((bot_ring[i], bot_ring[j], top_ring[j], top_ring[i]))
        bm.faces.new((top_ring[i], top_ring[j], top_tip))
        bm.faces.new((bot_ring[j], bot_ring[i], bot_tip))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new("PrismCrystalCore")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new("PrismCrystalCore", mesh)
    bpy.context.scene.collection.objects.link(obj)
    # Keep facets crisp (flat shading)!
    mesh.polygons.foreach_set("use_smooth", [False] * len(mesh.polygons))
    mesh.update()
    obj.data.materials.append(mat_prism)
    saved = bpy.context.scene.cursor.location.copy()
    bpy.context.scene.cursor.location = (0.0, 0.0, AXIS_Z)
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
    bpy.context.scene.cursor.location = saved
    return obj


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    TEX_DIR.mkdir(parents=True, exist_ok=True)
    clear_scene()

    mat_steel = make_cast_steel_mat()
    mat_gun = make_dark_gunmetal_mat()
    mat_brass = make_tarnished_brass_mat()
    mat_grip = make_knurled_grip_mat()
    mat_glass = make_optical_glass_mat()
    mat_prism = make_prism_crystal_mat()

    pedestal = build_pedestal(mat_steel, mat_gun)
    head = build_mirror_head(mat_steel, mat_gun, mat_brass, mat_grip)
    globe = build_glass_globe(mat_glass)
    prism = build_prism_crystal(mat_prism)

    total_tris = sum(count_tris(o) for o in (pedestal, head, globe, prism))
    print(
        f"[reflector_mirror] PedestalBase={count_tris(pedestal)}, MirrorHeadFrame={count_tris(head)}, "
        f"OpticalGlassGlobe={count_tris(globe)}, PrismCrystalCore={count_tris(prism)}, Total={total_tris} tris"
    )

    smart_unwrap_multi([pedestal, head], margin=0.006)
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND_PATH.resolve()))

    bake_shared_orm_atlas(
        [pedestal, head],
        TEX_DIR,
        "reflector_mirror",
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
    print(f"[reflector_mirror] exported {GLB_PATH}")


if __name__ == "__main__":
    main()
