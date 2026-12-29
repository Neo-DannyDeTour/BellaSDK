#!/usr/bin/env python3
"""Generate industrial_button.glb matching ref_industrial_button plate.

Coordinate contract (export_yup=True maps Blender (X,Y,Z) -> Godot (X,Z,-Y)):
- Back mounting plate at Y = 0 in Blender -> Z = 0 in Godot.
- Button front faces +Y in Blender -> -Z outward in Godot.
- Centered on X = 0, Z = 0 (mid-height) so wall mounting is symmetric.
- Separate named objects:
  - ButtonBase: cast-iron beveled box, left mounting ears, right hinge lugs,
    4 corner hex bolts, recessed face with corner bosses, machined steel
    circular collar with 4 socket screws.
  - ButtonCap: smooth convex domed lens cap, pivot at cap base so pressing
    moves along local +Z in Godot (-Y in Blender) into the wall.
- Target tri budget: 1,200-3,000 tris.
"""

from __future__ import annotations

import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

OUT_DIR = Path("assets/models/props/industrial_button")
TEX_DIR = OUT_DIR / "textures"
GLB_PATH = OUT_DIR / "industrial_button.glb"
BLEND_PATH = OUT_DIR / "industrial_button.blend"


def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def set_smooth(obj: bpy.types.Object) -> None:
    mesh = obj.data
    if isinstance(mesh, bpy.types.Mesh):
        mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))
        mesh.update()


def add_bevel_and_wn(obj: bpy.types.Object, width: float = 0.003, segments: int = 2) -> None:
    bev = obj.modifiers.new(name="Bevel", type="BEVEL")
    bev.width = width
    bev.segments = segments
    bev.limit_method = "ANGLE"
    bev.angle_limit = math.radians(32.0)
    bev.harden_normals = False
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.modifier_apply(modifier=bev.name)
    set_smooth(obj)


def make_cast_iron_material() -> bpy.types.Material:
    mat = bpy.data.materials.new("Mat_CastIron")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    texcoord = nt.nodes.new("ShaderNodeTexCoord")
    ao = nt.nodes.new("ShaderNodeAmbientOcclusion")
    ao.samples = 8
    ao.inputs["Distance"].default_value = 0.035

    geom = nt.nodes.new("ShaderNodeNewGeometry")
    point_ramp = nt.nodes.new("ShaderNodeValToRGB")
    point_ramp.color_ramp.elements[0].position = 0.50
    point_ramp.color_ramp.elements[0].color = (0.0, 0.0, 0.0, 1.0)
    point_ramp.color_ramp.elements[1].position = 0.58
    point_ramp.color_ramp.elements[1].color = (1.0, 1.0, 1.0, 1.0)
    nt.links.new(geom.outputs["Pointiness"], point_ramp.inputs["Fac"])

    # Macro grime noise
    n_macro = nt.nodes.new("ShaderNodeTexNoise")
    n_macro.inputs["Scale"].default_value = 10.0
    n_macro.inputs["Detail"].default_value = 6.0
    n_macro.inputs["Roughness"].default_value = 0.65
    nt.links.new(texcoord.outputs["Object"], n_macro.inputs["Vector"])

    # Micro cast-iron pitting
    n_micro = nt.nodes.new("ShaderNodeTexNoise")
    n_micro.inputs["Scale"].default_value = 95.0
    n_micro.inputs["Detail"].default_value = 8.0
    n_micro.inputs["Roughness"].default_value = 0.72
    nt.links.new(texcoord.outputs["Object"], n_micro.inputs["Vector"])

    # Base paint color (Soviet dark slate cast iron) + visible rust mottling
    col_ramp = nt.nodes.new("ShaderNodeValToRGB")
    col_ramp.color_ramp.elements[0].position = 0.22
    col_ramp.color_ramp.elements[0].color = (0.09, 0.10, 0.11, 1.0)
    e_mid = col_ramp.color_ramp.elements.new(0.58)
    e_mid.color = (0.16, 0.17, 0.18, 1.0)
    col_ramp.color_ramp.elements[1].position = 0.80
    col_ramp.color_ramp.elements[1].color = (0.30, 0.16, 0.09, 1.0)
    nt.links.new(n_macro.outputs["Fac"], col_ramp.inputs["Fac"])

    # Bare edge wear reveal
    mix_edge = nt.nodes.new("ShaderNodeMix")
    mix_edge.data_type = "RGBA"
    mix_edge.inputs["B"].default_value = (0.56, 0.57, 0.59, 1.0)
    nt.links.new(point_ramp.outputs["Color"], mix_edge.inputs["Factor"])
    nt.links.new(col_ramp.outputs["Color"], mix_edge.inputs["A"])

    # AO crevice darkening
    mix_ao = nt.nodes.new("ShaderNodeMix")
    mix_ao.data_type = "RGBA"
    mix_ao.blend_type = "MULTIPLY"
    mix_ao.inputs["Factor"].default_value = 0.55
    nt.links.new(mix_edge.outputs["Result"], mix_ao.inputs["A"])
    nt.links.new(ao.outputs["Color"], mix_ao.inputs["B"])
    nt.links.new(mix_ao.outputs["Result"], bsdf.inputs["Base Color"])

    # Roughness: matte painted iron (0.58-0.78), smoother on worn edges
    r_map = nt.nodes.new("ShaderNodeMapRange")
    r_map.inputs["From Min"].default_value = 0.2
    r_map.inputs["From Max"].default_value = 0.8
    r_map.inputs["To Min"].default_value = 0.54
    r_map.inputs["To Max"].default_value = 0.78
    nt.links.new(n_micro.outputs["Fac"], r_map.inputs["Value"])

    r_edge = nt.nodes.new("ShaderNodeMix")
    r_edge.data_type = "FLOAT"
    r_edge.inputs["B"].default_value = 0.32
    nt.links.new(point_ramp.outputs["Color"], r_edge.inputs["Factor"])
    nt.links.new(r_map.outputs["Result"], r_edge.inputs["A"])
    nt.links.new(r_edge.outputs["Result"], bsdf.inputs["Roughness"])

    # Metallic: low on painted body, high on worn edges
    m_edge = nt.nodes.new("ShaderNodeMix")
    m_edge.data_type = "FLOAT"
    m_edge.inputs["A"].default_value = 0.25
    m_edge.inputs["B"].default_value = 0.90
    nt.links.new(point_ramp.outputs["Color"], m_edge.inputs["Factor"])
    nt.links.new(m_edge.outputs["Result"], bsdf.inputs["Metallic"])

    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.22
    bump.inputs["Distance"].default_value = 0.002
    nt.links.new(n_micro.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])

    return mat


def make_steel_collar_material() -> bpy.types.Material:
    mat = bpy.data.materials.new("Mat_MachinedSteel")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    texcoord = nt.nodes.new("ShaderNodeTexCoord")
    ao = nt.nodes.new("ShaderNodeAmbientOcclusion")
    ao.samples = 8
    ao.inputs["Distance"].default_value = 0.02

    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 42.0
    noise.inputs["Detail"].default_value = 6.0
    nt.links.new(texcoord.outputs["Object"], noise.inputs["Vector"])

    col_ramp = nt.nodes.new("ShaderNodeValToRGB")
    col_ramp.color_ramp.elements[0].position = 0.25
    col_ramp.color_ramp.elements[0].color = (0.48, 0.49, 0.51, 1.0)
    col_ramp.color_ramp.elements[1].position = 0.78
    col_ramp.color_ramp.elements[1].color = (0.74, 0.75, 0.77, 1.0)
    nt.links.new(noise.outputs["Fac"], col_ramp.inputs["Fac"])

    mix_ao = nt.nodes.new("ShaderNodeMix")
    mix_ao.data_type = "RGBA"
    mix_ao.blend_type = "MULTIPLY"
    mix_ao.inputs["Factor"].default_value = 0.5
    nt.links.new(col_ramp.outputs["Color"], mix_ao.inputs["A"])
    nt.links.new(ao.outputs["Color"], mix_ao.inputs["B"])
    nt.links.new(mix_ao.outputs["Result"], bsdf.inputs["Base Color"])

    r_map = nt.nodes.new("ShaderNodeMapRange")
    r_map.inputs["From Min"].default_value = 0.2
    r_map.inputs["From Max"].default_value = 0.8
    r_map.inputs["To Min"].default_value = 0.26
    r_map.inputs["To Max"].default_value = 0.44
    nt.links.new(noise.outputs["Fac"], r_map.inputs["Value"])
    nt.links.new(r_map.outputs["Result"], bsdf.inputs["Roughness"])

    bsdf.inputs["Metallic"].default_value = 0.92

    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.14
    bump.inputs["Distance"].default_value = 0.001
    nt.links.new(noise.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])

    return mat


def make_button_cap_material() -> bpy.types.Material:
    mat = bpy.data.materials.new("Mat_ButtonLensCap")
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.85, 0.10, 0.07, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.16
    bsdf.inputs["Metallic"].default_value = 0.0
    if "Emission Color" in bsdf.inputs:
        bsdf.inputs["Emission Color"].default_value = (0.95, 0.12, 0.06, 1.0)
        bsdf.inputs["Emission Strength"].default_value = 1.6
    if "Coat Weight" in bsdf.inputs:
        bsdf.inputs["Coat Weight"].default_value = 0.65
        bsdf.inputs["Coat Roughness"].default_value = 0.08
    return mat


def create_box(name: str, size: tuple[float, float, float], loc: tuple[float, float, float]) -> bpy.types.Object:
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    return obj


def create_cylinder(
    name: str,
    radius: float,
    depth: float,
    verts: int,
    loc: tuple[float, float, float],
    rot_x: float = math.pi * 0.5,
) -> bpy.types.Object:
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=radius, depth=depth, location=loc)
    obj = bpy.context.active_object
    obj.name = name
    obj.rotation_euler = (rot_x, 0.0, 0.0)
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    return obj


def build_base_parts(mat_iron: bpy.types.Material, mat_steel: bpy.types.Material) -> list[bpy.types.Object]:
    parts: list[bpy.types.Object] = []

    # Main cast-iron enclosure: 0.22m W x 0.24m H x 0.072m D, back at Y=0
    body = create_box("Body", (0.22, 0.072, 0.24), (0.0, 0.036, 0.0))
    add_bevel_and_wn(body, width=0.008, segments=2)
    body.data.materials.append(mat_iron)
    parts.append(body)

    # Top and bottom reinforcing lip blocks
    for sz in (-1.0, 1.0):
        lip = create_box(f"Lip_{int(sz)}", (0.15, 0.056, 0.018), (0.0, 0.028, sz * 0.123))
        add_bevel_and_wn(lip, width=0.003, segments=1)
        lip.data.materials.append(mat_iron)
        parts.append(lip)

    # Recessed front bezel perimeter frame (4 bevelled bars forming crisp lip)
    frame_y = 0.073
    for sx in (-1.0, 1.0):
        bar = create_box(f"FrameV_{int(sx)}", (0.016, 0.012, 0.228), (sx * 0.098, frame_y, 0.0))
        add_bevel_and_wn(bar, width=0.0025, segments=1)
        bar.data.materials.append(mat_iron)
        parts.append(bar)
    for sz in (-1.0, 1.0):
        # Shorten FrameH to 0.180 so it butts cleanly between FrameV (x=+/-0.098, inner +/-0.090) with zero overlap
        bar = create_box(f"FrameH_{int(sz)}", (0.180, 0.012, 0.016), (0.0, frame_y, sz * 0.106))
        add_bevel_and_wn(bar, width=0.0025, segments=1)
        bar.data.materials.append(mat_iron)
        parts.append(bar)

    # 4 corner mounting bosses + hex bolts + washers
    for sx in (-1.0, 1.0):
        for sz in (-1.0, 1.0):
            bx = sx * 0.088
            bz = sz * 0.096
            washer = create_cylinder(f"Washer_{int(sx)}_{int(sz)}", 0.013, 0.004, 12, (bx, 0.074, bz))
            washer.data.materials.append(mat_iron)
            parts.append(washer)
            bolt = create_cylinder(f"Bolt_{int(sx)}_{int(sz)}", 0.0095, 0.009, 6, (bx, 0.079, bz))
            add_bevel_and_wn(bolt, width=0.0015, segments=1)
            bolt.data.materials.append(mat_steel)
            parts.append(bolt)

    # Left-side mounting ears with holes (true ring geometry via extruded torus/tube)
    for sz in (-1.0, 1.0):
        ez = sz * 0.076
        bm = bmesh.new()
        r_outer = 0.019
        r_inner = 0.008
        segs = 14
        thick = 0.012
        # Build flat ear plate with semicircular outer tip and circular hole
        for y_off in (0.0, thick):
            ring_out = []
            ring_in = []
            for i in range(segs):
                a = 2.0 * math.pi * i / segs
                ox = -0.126 + math.cos(a) * r_outer
                oz = ez + math.sin(a) * r_outer
                if ox > -0.108:
                    ox = -0.106
                ring_out.append(bm.verts.new((ox, y_off, oz)))
                ring_in.append(bm.verts.new((-0.126 + math.cos(a) * r_inner, y_off, ez + math.sin(a) * r_inner)))
        bm.verts.ensure_lookup_table()
        # Cap front/back rings & connect sides
        n = segs
        for i in range(n):
            j = (i + 1) % n
            # Back face (y=0)
            bm.faces.new((bm.verts[i * 2], bm.verts[i * 2 + 1], bm.verts[j * 2 + 1], bm.verts[j * 2]))
            # Front face (y=thick)
            off = 2 * n
            bm.faces.new((bm.verts[off + j * 2], bm.verts[off + j * 2 + 1], bm.verts[off + i * 2 + 1], bm.verts[off + i * 2]))
            # Outer rim
            bm.faces.new((bm.verts[i * 2], bm.verts[j * 2], bm.verts[off + j * 2], bm.verts[off + i * 2]))
            # Inner hole rim
            bm.faces.new((bm.verts[j * 2 + 1], bm.verts[i * 2 + 1], bm.verts[off + i * 2 + 1], bm.verts[off + j * 2 + 1]))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        mesh = bpy.data.meshes.new(f"Ear_{int(sz)}")
        bm.to_mesh(mesh)
        bm.free()
        ear = bpy.data.objects.new(f"Ear_{int(sz)}", mesh)
        bpy.context.scene.collection.objects.link(ear)
        ear.location = (0.0, 0.002, 0.0)
        add_bevel_and_wn(ear, width=0.0018, segments=1)
        ear.data.materials.append(mat_iron)
        parts.append(ear)

    # Right-side hinge barrels
    for sz in (-1.0, 1.0):
        hinge = create_cylinder(f"Hinge_{int(sz)}", 0.0085, 0.036, 10, (0.112, 0.056, sz * 0.072), rot_x=0.0)
        add_bevel_and_wn(hinge, width=0.0015, segments=1)
        hinge.data.materials.append(mat_iron)
        parts.append(hinge)

    # Machined steel stepped circular collar (lathe ring) around the button opening
    profile = [
        (0.050, 0.070),
        (0.072, 0.070),
        (0.072, 0.079),
        (0.068, 0.082),
        (0.063, 0.082),
        (0.063, 0.092),
        (0.057, 0.097),
        (0.050, 0.097),
        (0.047, 0.092),
        (0.047, 0.074),
        (0.050, 0.070),
    ]
    bm = bmesh.new()
    segs = 32
    rings = []
    for r, y in profile:
        ring = []
        for i in range(segs):
            a = 2.0 * math.pi * i / segs
            ring.append(bm.verts.new((math.cos(a) * r, y, math.sin(a) * r)))
        rings.append(ring)
    for k in range(len(rings) - 1):
        r0 = rings[k]
        r1 = rings[k + 1]
        for i in range(segs):
            j = (i + 1) % segs
            bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    cmesh = bpy.data.meshes.new("SteelCollar")
    bm.to_mesh(cmesh)
    bm.free()
    collar = bpy.data.objects.new("SteelCollar", cmesh)
    bpy.context.scene.collection.objects.link(collar)
    set_smooth(collar)
    collar.data.materials.append(mat_steel)
    parts.append(collar)

    # 4 small socket screws around the outer flange of the steel collar
    for i in range(4):
        a = math.radians(45.0 + 90.0 * i)
        sx = math.cos(a) * 0.0655
        sz = math.sin(a) * 0.0655
        screw = create_cylinder(f"CollarScrew_{i}", 0.0042, 0.005, 6, (sx, 0.083, sz))
        screw.data.materials.append(mat_steel)
        parts.append(screw)

    return parts


def build_button_cap(mat_cap: bpy.types.Material) -> bpy.types.Object:
    """Smooth convex domed lens cap centered at X=0, Z=0, pivot at cap base Y=0.078."""
    bm = bmesh.new()
    segs = 28
    rings_n = 8
    r_max = 0.0465
    dome_h = 0.025
    base_y = 0.078

    # Skirt + smooth dome profile (local coordinates with pivot at base_y -> local y=0)
    ring_verts = []
    profile = [(r_max, 0.0), (r_max, 0.008)]
    for k in range(1, rings_n):
        t = k / rings_n
        theta = t * (math.pi * 0.48)
        r = r_max * math.cos(theta)
        y = 0.008 + dome_h * math.sin(theta)
        profile.append((r, y))

    for r, y in profile:
        ring = []
        for i in range(segs):
            a = 2.0 * math.pi * i / segs
            ring.append(bm.verts.new((math.cos(a) * r, y, math.sin(a) * r)))
        ring_verts.append(ring)

    # Apex vertex
    apex = bm.verts.new((0.0, 0.008 + dome_h, 0.0))

    # Connect rings
    for k in range(len(ring_verts) - 1):
        r0 = ring_verts[k]
        r1 = ring_verts[k + 1]
        for i in range(segs):
            j = (i + 1) % segs
            bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
    # Top cap fan
    last = ring_verts[-1]
    for i in range(segs):
        j = (i + 1) % segs
        bm.faces.new((last[i], last[j], apex))
    # Back cap (closes manifold)
    bm.faces.new(list(reversed(ring_verts[0])))

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    uv_layer = bm.loops.layers.uv.new("UVMap")
    for face in bm.faces:
        for loop in face.loops:
            co = loop.vert.co
            u = 0.5 + (co.x / (2.0 * r_max)) * 0.92
            v = 0.5 + (co.z / (2.0 * r_max)) * 0.92
            loop[uv_layer].uv = (u, v)

    mesh = bpy.data.meshes.new("ButtonCap")
    bm.to_mesh(mesh)
    bm.free()
    cap = bpy.data.objects.new("ButtonCap", mesh)
    bpy.context.scene.collection.objects.link(cap)
    cap.location = (0.0, base_y, 0.0)
    set_smooth(cap)
    cap.data.materials.append(mat_cap)
    return cap


def join_objects(parts: list[bpy.types.Object], name: str) -> bpy.types.Object:
    bpy.ops.object.select_all(action="DESELECT")
    for p in parts:
        p.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    obj = bpy.context.active_object
    obj.name = name
    obj.data.name = name
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return obj


def smart_unwrap(obj: bpy.types.Object) -> None:
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66.0), island_margin=0.015)
    bpy.ops.uv.pack_islands(margin=0.008)
    bpy.ops.object.mode_set(mode="OBJECT")


def count_tris(obj: bpy.types.Object) -> int:
    return sum(max(0, len(p.vertices) - 2) for p in obj.data.polygons)


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    TEX_DIR.mkdir(parents=True, exist_ok=True)
    clear_scene()

    mat_iron = make_cast_iron_material()
    mat_steel = make_steel_collar_material()
    mat_cap = make_button_cap_material()

    parts = build_base_parts(mat_iron, mat_steel)
    base = join_objects(parts, "ButtonBase")
    smart_unwrap(base)

    cap = build_button_cap(mat_cap)

    # Save .blend BEFORE baking so bake_pbr_orm.py can load it
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND_PATH.resolve()))

    print(
        f"[industrial_button] saved {BLEND_PATH} | "
        f"ButtonBase={count_tris(base)} tris, ButtonCap={count_tris(cap)} tris, "
        f"Total={count_tris(base) + count_tris(cap)} tris"
    )

    # Also bake single combined material? Wait: bake_pbr_orm.py bakes one material per object.
    # For clean 1-material GLB export on ButtonBase, export GLB after baking directly here using bake_pbr_orm helpers
    # or save raw procedural GLB first, then swap baked ORM textures in export step.
    sys.path.insert(0, str(Path("tools/blender").resolve()))
    import bake_pbr_orm  # type: ignore

    # Add a neutral world & lights for AO baking
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 16
    scene.cycles.use_denoising = False

    # Bake full ButtonBase (both Mat_CastIron & Mat_MachinedSteel) onto one 2K texture atlas
    size = 2048
    albedo_img = bpy.data.images.new("IB_Albedo", width=size, height=size, alpha=False, float_buffer=False)
    albedo_img.colorspace_settings.name = "sRGB"
    normal_img = bpy.data.images.new("IB_Normal", width=size, height=size, alpha=False, float_buffer=False)
    normal_img.colorspace_settings.name = "Non-Color"
    ao_img = bpy.data.images.new("IB_AO", width=size, height=size, alpha=False, float_buffer=True)
    ao_img.colorspace_settings.name = "Non-Color"
    rough_img = bpy.data.images.new("IB_Rough", width=size, height=size, alpha=False, float_buffer=True)
    rough_img.colorspace_settings.name = "Non-Color"
    metal_img = bpy.data.images.new("IB_Metal", width=size, height=size, alpha=False, float_buffer=True)
    metal_img.colorspace_settings.name = "Non-Color"

    def set_active_bake_image(mats: list[bpy.types.Material], img: bpy.types.Image) -> list[bpy.types.Node]:
        nodes = []
        for m in mats:
            nt = m.node_tree
            node = nt.nodes.new("ShaderNodeTexImage")
            node.image = img
            nt.nodes.active = node
            nodes.append(node)
        return nodes

    def remove_nodes(mats: list[bpy.types.Material], nodes: list[bpy.types.Node]) -> None:
        for m, n in zip(mats, nodes):
            m.node_tree.nodes.remove(n)

    mats = [mat_iron, mat_steel]
    bpy.ops.object.select_all(action="DESELECT")
    base.select_set(True)
    bpy.context.view_layer.objects.active = base
    scene.render.bake.margin = 12

    # 1. Albedo (EMIT Base Color directly so metallic steel collar & edges aren't blacked out!)
    saved_alb = []
    emit_alb = []
    for m in mats:
        nt = m.node_tree
        out_n = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL")
        bsdf_n = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
        orig_src = out_n.inputs["Surface"].links[0].from_socket
        emit = nt.nodes.new("ShaderNodeEmission")
        col_in = bsdf_n.inputs["Base Color"]
        if col_in.is_linked:
            nt.links.new(col_in.links[0].from_socket, emit.inputs["Color"])
        else:
            emit.inputs["Color"].default_value = col_in.default_value
        nt.links.new(emit.outputs["Emission"], out_n.inputs["Surface"])
        saved_alb.append((m, out_n, orig_src))
        emit_alb.append(emit)

    nodes = set_active_bake_image(mats, albedo_img)
    bpy.ops.object.bake(type="EMIT")
    remove_nodes(mats, nodes)

    for (m, out_n, orig_src), emit in zip(saved_alb, emit_alb):
        m.node_tree.links.new(orig_src, out_n.inputs["Surface"])
        m.node_tree.nodes.remove(emit)

    # 2. Normal (OpenGL +Y tangent)
    nodes = set_active_bake_image(mats, normal_img)
    scene.render.bake.normal_space = "TANGENT"
    bpy.ops.object.bake(type="NORMAL")
    remove_nodes(mats, nodes)

    # 3. AO
    nodes = set_active_bake_image(mats, ao_img)
    bpy.ops.object.bake(type="AO")
    remove_nodes(mats, nodes)

    # 4. Roughness
    nodes = set_active_bake_image(mats, rough_img)
    bpy.ops.object.bake(type="ROUGHNESS")
    remove_nodes(mats, nodes)

    # 5. Metallic via EMIT reroute
    saved_links = []
    emit_nodes = []
    for m in mats:
        nt = m.node_tree
        out_n = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL")
        bsdf_n = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
        orig_src = out_n.inputs["Surface"].links[0].from_socket
        emit = nt.nodes.new("ShaderNodeEmission")
        met_in = bsdf_n.inputs["Metallic"]
        if met_in.is_linked:
            nt.links.new(met_in.links[0].from_socket, emit.inputs["Color"])
        else:
            val = float(met_in.default_value)
            emit.inputs["Color"].default_value = (val, val, val, 1.0)
        nt.links.new(emit.outputs["Emission"], out_n.inputs["Surface"])
        saved_links.append((m, out_n, orig_src))
        emit_nodes.append(emit)

    nodes = set_active_bake_image(mats, metal_img)
    bpy.ops.object.bake(type="EMIT")
    remove_nodes(mats, nodes)

    for (m, out_n, orig_src), emit in zip(saved_links, emit_nodes):
        m.node_tree.links.new(orig_src, out_n.inputs["Surface"])
        m.node_tree.nodes.remove(emit)

    # Save PNGs + pack ORM
    import numpy as np

    albedo_path = TEX_DIR / "industrial_button_albedo.png"
    normal_path = TEX_DIR / "industrial_button_normal.png"
    orm_path = TEX_DIR / "industrial_button_orm.png"

    albedo_img.filepath_raw = str(albedo_path.resolve())
    albedo_img.file_format = "PNG"
    albedo_img.save()

    normal_img.filepath_raw = str(normal_path.resolve())
    normal_img.file_format = "PNG"
    normal_img.save()

    ao_px = np.array(ao_img.pixels[:], dtype=np.float32).reshape((size, size, 4))[:, :, 0]
    rg_px = np.array(rough_img.pixels[:], dtype=np.float32).reshape((size, size, 4))[:, :, 0]
    mt_px = np.array(metal_img.pixels[:], dtype=np.float32).reshape((size, size, 4))[:, :, 0]
    orm = np.ones((size, size, 4), dtype=np.float32)
    orm[:, :, 0] = np.clip(ao_px, 0.0, 1.0)
    orm[:, :, 1] = np.clip(rg_px, 0.0, 1.0)
    orm[:, :, 2] = np.clip(mt_px, 0.0, 1.0)

    orm_img = bpy.data.images.new("IB_ORM", width=size, height=size, alpha=False, float_buffer=False)
    orm_img.colorspace_settings.name = "Non-Color"
    orm_img.pixels[:] = orm.ravel().tolist()
    orm_img.filepath_raw = str(orm_path.resolve())
    orm_img.file_format = "PNG"
    orm_img.save()

    # Build clean baked Principled BSDF material for GLB export
    baked_mat = bpy.data.materials.new("Mat_IndustrialButtonBase")
    baked_mat.use_nodes = True
    nt = baked_mat.node_tree
    bsdf = nt.nodes["Principled BSDF"]

    t_alb = nt.nodes.new("ShaderNodeTexImage")
    t_alb.image = bpy.data.images.load(str(albedo_path.resolve()))
    t_alb.image.colorspace_settings.name = "sRGB"
    nt.links.new(t_alb.outputs["Color"], bsdf.inputs["Base Color"])

    t_orm = nt.nodes.new("ShaderNodeTexImage")
    t_orm.image = bpy.data.images.load(str(orm_path.resolve()))
    t_orm.image.colorspace_settings.name = "Non-Color"
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(t_orm.outputs["Color"], sep.inputs["Color"])
    nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
    nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])

    t_nrm = nt.nodes.new("ShaderNodeTexImage")
    t_nrm.image = bpy.data.images.load(str(normal_path.resolve()))
    t_nrm.image.colorspace_settings.name = "Non-Color"
    nrm_node = nt.nodes.new("ShaderNodeNormalMap")
    nrm_node.inputs["Strength"].default_value = 0.45
    nt.links.new(t_nrm.outputs["Color"], nrm_node.inputs["Color"])
    nt.links.new(nrm_node.outputs["Normal"], bsdf.inputs["Normal"])

    base.data.materials.clear()
    base.data.materials.append(baked_mat)

    bpy.ops.export_scene.gltf(
        filepath=str(GLB_PATH.resolve()),
        export_format="GLB",
        export_yup=True,
        export_texcoords=True,
        export_normals=True,
        export_materials="EXPORT",
    )
    print(f"[industrial_button] exported {GLB_PATH}")


if __name__ == "__main__":
    main()
