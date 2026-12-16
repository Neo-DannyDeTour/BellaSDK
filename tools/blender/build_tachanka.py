#!/usr/bin/env python3
"""Procedural hard-surface Blender 5.3 generator + Cycles AO/wear baker for the Tachanka.

Produces 3 snap-aligned modular GLBs in assets/models/tachanka/:
  - tachanka_wheel.glb   (R=0.42m 12-spoke iron-rimmed artillery wheel, axle along X)
  - tachanka_cart.glb    (Oak plank bed, leaf springs, rear axle spindles, ammo crate, pintle)
  - tachanka_turret.glb  (Maxim PM1910: TurretBase + TurretHead aiming -Y / Godot +Z)

Also supports --render-qa <out.png> to render a 2x3 multi-angle Cycles QA sheet directly
from the exported GLBs (testing real exported geometry + baked 2K textures).
"""

from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path
from typing import Dict, List, Optional, Tuple

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

REPO_ROOT = Path(__file__).resolve().parents[2]
MAT_ROOT = REPO_ROOT / "assets" / "materials"
OUT_ROOT = REPO_ROOT / "assets" / "models" / "tachanka"

# Exact shared snap contract (Blender coords: +Z up, -Y forward -> Godot +Y up, +Z forward)
WHEEL_RADIUS = 0.42
WHEEL_WIDTH = 0.095
AXLE_Y = 0.30
AXLE_Z = WHEEL_RADIUS
WHEEL_TRACK_X = 0.63
TURRET_SOCKET = (0.0, 0.35, 1.02)
TURRET_HEAD_PIVOT_Z = 0.32
TURRET_MUZZLE_LOCAL_Y = -0.84  # Blender -Y = Godot +Z


def _clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def _new_collection(name: str) -> bpy.types.Collection:
    col = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(col)
    return col


def _link(obj: bpy.types.Object, col: bpy.types.Collection) -> bpy.types.Object:
    for c in list(obj.users_collection):
        c.objects.unlink(obj)
    col.objects.link(obj)
    return obj


def _set_smooth(obj: bpy.types.Object, smooth: bool = True) -> None:
    if obj.type != "MESH":
        return
    mesh = obj.data
    mesh.polygons.foreach_set("use_smooth", [smooth] * len(mesh.polygons))
    mesh.update()


def _apply_bevel(obj: bpy.types.Object, width: float = 0.003, segments: int = 2) -> None:
    if obj.type != "MESH":
        return
    mod = obj.modifiers.new(name="Bevel", type="BEVEL")
    mod.width = width
    mod.segments = segments
    mod.limit_method = "ANGLE"
    mod.angle_limit = math.radians(32.0)
    mod.use_clamp_overlap = True
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.modifier_apply(modifier=mod.name)
    obj.select_set(False)
    _set_smooth(obj, True)


def _box_uv(obj: bpy.types.Object, scale: float = 1.0, grain_axis: str = "Y") -> None:
    """Assign clean oriented box UV projection so wood/metal grain follows object axes."""
    if obj.type != "MESH":
        return
    mesh = obj.data
    if not mesh.uv_layers:
        mesh.uv_layers.new(name="UVMap")
    uv_layer = mesh.uv_layers.active.data
    bm = bmesh.new()
    bm.from_mesh(mesh)
    uv_bm = bm.loops.layers.uv.verify()
    for face in bm.faces:
        n = face.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in face.loops:
            co = loop.vert.co
            if az >= ax and az >= ay:
                u, v = co.x, co.y
            elif ax >= ay and ax >= az:
                u, v = co.z, co.y
            else:
                u, v = co.x, co.z
            if grain_axis == "X":
                u, v = v, u
            elif grain_axis == "Z":
                u, v = co.x + co.y, co.z
            loop[uv_bm].uv = (u * scale, v * scale)
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()


def _make_box(
    name: str,
    size: Tuple[float, float, float],
    loc: Tuple[float, float, float],
    rot: Tuple[float, float, float] = (0.0, 0.0, 0.0),
    bevel: float = 0.003,
    col: Optional[bpy.types.Collection] = None,
    mat: Optional[bpy.types.Material] = None,
    uv_scale: float = 1.2,
    grain_axis: str = "Y",
) -> bpy.types.Object:
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.location = Vector(loc)
    obj.rotation_euler = Euler(rot, "XYZ")
    _link(obj, col or bpy.context.scene.collection)
    if bevel > 0.0:
        _apply_bevel(obj, width=bevel, segments=2)
    else:
        _set_smooth(obj, False)
    _box_uv(obj, scale=uv_scale, grain_axis=grain_axis)
    if mat:
        obj.data.materials.append(mat)
    return obj


def _make_cyl(
    name: str,
    radius: float,
    depth: float,
    loc: Tuple[float, float, float],
    rot: Tuple[float, float, float] = (0.0, 0.0, 0.0),
    verts: int = 24,
    bevel: float = 0.002,
    col: Optional[bpy.types.Collection] = None,
    mat: Optional[bpy.types.Material] = None,
    uv_scale: float = 1.4,
    grain_axis: str = "Z",
    r2: Optional[float] = None,
) -> bpy.types.Object:
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=verts,
        radius1=radius,
        radius2=radius if r2 is None else r2,
        depth=depth,
    )
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.location = Vector(loc)
    obj.rotation_euler = Euler(rot, "XYZ")
    _link(obj, col or bpy.context.scene.collection)
    if bevel > 0.0:
        _apply_bevel(obj, width=bevel, segments=2)
    else:
        _set_smooth(obj, True)
    _box_uv(obj, scale=uv_scale, grain_axis=grain_axis)
    if mat:
        obj.data.materials.append(mat)
    return obj


def _make_ring(
    name: str,
    r_inner: float,
    r_outer: float,
    width: float,
    segments: int,
    loc: Tuple[float, float, float] = (0.0, 0.0, 0.0),
    axis: str = "X",
    bevel: float = 0.0025,
    col: Optional[bpy.types.Collection] = None,
    mat: Optional[bpy.types.Material] = None,
    uv_scale: float = 1.2,
) -> bpy.types.Object:
    """Hollow cylinder / wheel rim aligned along X, Y, or Z."""
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    hw = width * 0.5
    ring_verts: List[Tuple[bmesh.types.BMVert, ...]] = []
    for i in range(segments):
        a = (2.0 * math.pi * i) / segments
        ca, sa = math.cos(a), math.sin(a)
        pts = [
            (r_outer * ca, r_outer * sa, -hw),
            (r_outer * ca, r_outer * sa, hw),
            (r_inner * ca, r_inner * sa, hw),
            (r_inner * ca, r_inner * sa, -hw),
        ]
        if axis == "X":
            pts = [(p[2], p[0], p[1]) for p in pts]
        elif axis == "Y":
            pts = [(p[0], p[2], p[1]) for p in pts]
        ring_verts.append(tuple(bm.verts.new(Vector(p)) for p in pts))
    for i in range(segments):
        j = (i + 1) % segments
        a0, a1, a2, a3 = ring_verts[i]
        b0, b1, b2, b3 = ring_verts[j]
        bm.faces.new((a0, b0, b1, a1))
        bm.faces.new((a1, b1, b2, a2))
        bm.faces.new((a2, b2, b3, a3))
        bm.faces.new((a3, b3, b0, a0))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.location = Vector(loc)
    _link(obj, col or bpy.context.scene.collection)
    if bevel > 0.0:
        _apply_bevel(obj, width=bevel, segments=2)
    else:
        _set_smooth(obj, True)
    _box_uv(obj, scale=uv_scale, grain_axis="Y")
    if mat:
        obj.data.materials.append(mat)
    return obj


def _make_curve_tube(
    name: str,
    points: List[Tuple[float, float, float]],
    radius: float,
    radii: Optional[List[float]] = None,
    res_u: int = 12,
    bevel_res: int = 4,
    col: Optional[bpy.types.Collection] = None,
    mat: Optional[bpy.types.Material] = None,
    uv_scale: float = 1.2,
    scale_profile: Tuple[float, float] = (1.0, 1.0),
) -> bpy.types.Object:
    """Create a smooth Blender Curve tube and convert it to a clean UV-mapped mesh."""
    curve_data = bpy.data.curves.new(name=f"{name}_curve", type="CURVE")
    curve_data.dimensions = "3D"
    curve_data.resolution_u = res_u
    curve_data.bevel_depth = radius
    curve_data.bevel_resolution = bevel_res
    curve_data.use_fill_caps = True
    spline = curve_data.splines.new("POLY")
    spline.points.add(len(points) - 1)
    for idx, pt in enumerate(points):
        spline.points[idx].co = (pt[0], pt[1], pt[2], 1.0)
        if radii and idx < len(radii):
            spline.points[idx].radius = radii[idx]
    c_obj = bpy.data.objects.new(name, curve_data)
    _link(c_obj, col or bpy.context.scene.collection)
    bpy.context.view_layer.objects.active = c_obj
    c_obj.select_set(True)
    bpy.ops.object.convert(target="MESH")
    c_obj.select_set(False)
    if scale_profile != (1.0, 1.0):
        for v in c_obj.data.vertices:
            v.co.x *= scale_profile[0]
            v.co.z *= scale_profile[1]
        c_obj.data.update()
    _set_smooth(c_obj, True)
    _box_uv(c_obj, scale=uv_scale, grain_axis="Y")
    if mat:
        c_obj.data.materials.append(mat)
    return c_obj


def _make_rivet(
    name: str,
    loc: Tuple[float, float, float],
    rot: Tuple[float, float, float] = (0.0, 0.0, 0.0),
    radius: float = 0.007,
    height: float = 0.005,
    col: Optional[bpy.types.Collection] = None,
    mat: Optional[bpy.types.Material] = None,
) -> bpy.types.Object:
    return _make_cyl(
        name, radius=radius, r2=radius * 0.65, depth=height,
        loc=loc, rot=rot, verts=8, bevel=0.0, col=col, mat=mat, uv_scale=2.0,
    )


def _make_hex_bolt(
    name: str,
    loc: Tuple[float, float, float],
    rot: Tuple[float, float, float] = (0.0, 0.0, 0.0),
    radius: float = 0.009,
    height: float = 0.008,
    col: Optional[bpy.types.Collection] = None,
    mat: Optional[bpy.types.Material] = None,
) -> bpy.types.Object:
    return _make_cyl(
        name, radius=radius, depth=height, loc=loc, rot=rot,
        verts=6, bevel=0.001, col=col, mat=mat, uv_scale=2.0,
    )


# ---------------------------------------------------------------------------
# Material Maker 1.8 Shader Loader + Cycles AO/Pointiness Cavity & Edge Wear
# ---------------------------------------------------------------------------

def _load_image(path: Path, colorspace: str = "sRGB") -> bpy.types.Image:
    img = bpy.data.images.load(str(path), check_existing=True)
    img.colorspace_settings.name = colorspace
    return img


def _build_source_material(
    slug: str,
    dirt_color: Tuple[float, float, float] = (0.04, 0.032, 0.025),
    edge_wear: float = 0.0,
    normal_strength: float = 0.42,
    ao_dist: float = 0.16,
) -> bpy.types.Material:
    """Build rich source shader combining Material Maker 2K PBR + Cycles AO dirt + Pointiness edge wear."""
    mat = bpy.data.materials.new(name=f"src_{slug}")
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    tex_dir = MAT_ROOT / slug / "textures"
    alb_img = _load_image(tex_dir / f"{slug}_albedo.png", "sRGB")
    orm_img = _load_image(tex_dir / f"{slug}_orm.png", "Non-Color")
    nrm_img = _load_image(tex_dir / f"{slug}_normal.png", "Non-Color")

    uv_node = nt.nodes.new("ShaderNodeUVMap")
    uv_node.uv_map = "UVMap"

    t_alb = nt.nodes.new("ShaderNodeTexImage")
    t_alb.image = alb_img
    nt.links.new(uv_node.outputs["UV"], t_alb.inputs["Vector"])

    t_orm = nt.nodes.new("ShaderNodeTexImage")
    t_orm.image = orm_img
    nt.links.new(uv_node.outputs["UV"], t_orm.inputs["Vector"])

    t_nrm = nt.nodes.new("ShaderNodeTexImage")
    t_nrm.image = nrm_img
    nt.links.new(uv_node.outputs["UV"], t_nrm.inputs["Vector"])

    sep_orm = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(t_orm.outputs["Color"], sep_orm.inputs["Color"])

    # Real geometric Cycles Ambient Occlusion for cavity grime & depth
    ao_node = nt.nodes.new("ShaderNodeAmbientOcclusion")
    ao_node.samples = 8
    ao_node.only_local = True
    ao_node.inputs["Distance"].default_value = ao_dist

    # Invert AO -> cavity mask (0 on exposed, 1 in deep crevices)
    inv_ao = nt.nodes.new("ShaderNodeMath")
    inv_ao.operation = "SUBTRACT"
    inv_ao.inputs[0].default_value = 1.0
    nt.links.new(ao_node.outputs["AO"], inv_ao.inputs[1])

    cavity_str = nt.nodes.new("ShaderNodeMath")
    cavity_str.operation = "MULTIPLY"
    cavity_str.use_clamp = True
    cavity_str.inputs[1].default_value = 0.68
    nt.links.new(inv_ao.outputs["Value"], cavity_str.inputs[0])

    # Mix cavity grime into albedo
    mix_dirt = nt.nodes.new("ShaderNodeMix")
    mix_dirt.data_type = "RGBA"
    mix_dirt.inputs["B"].default_value = (dirt_color[0], dirt_color[1], dirt_color[2], 1.0)
    nt.links.new(cavity_str.outputs["Value"], mix_dirt.inputs["Factor"])
    nt.links.new(t_alb.outputs["Color"], mix_dirt.inputs["A"])

    # Combine Material Maker AO with Cycles AO -> stored for ORM baking via custom output hook
    ao_mul = nt.nodes.new("ShaderNodeMath")
    ao_mul.operation = "MULTIPLY"
    ao_mul.use_clamp = True
    nt.links.new(sep_orm.outputs["Red"], ao_mul.inputs[0])
    nt.links.new(ao_node.outputs["AO"], ao_mul.inputs[1])

    # Increase roughness in dirty crevices
    rough_cavity = nt.nodes.new("ShaderNodeMath")
    rough_cavity.operation = "MULTIPLY_ADD"
    rough_cavity.use_clamp = True
    rough_cavity.inputs[1].default_value = 0.16
    nt.links.new(inv_ao.outputs["Value"], rough_cavity.inputs[0])
    nt.links.new(sep_orm.outputs["Green"], rough_cavity.inputs[2])

    cur_albedo = mix_dirt.outputs["Result"]
    cur_rough = rough_cavity.outputs["Value"]
    cur_metal = sep_orm.outputs["Blue"]

    # Optional subtle edge wear on metal/painted beveled corners
    if edge_wear > 0.0:
        geom = nt.nodes.new("ShaderNodeNewGeometry")
        edge_map = nt.nodes.new("ShaderNodeMapRange")
        edge_map.clamp = True
        edge_map.inputs["From Min"].default_value = 0.535
        edge_map.inputs["From Max"].default_value = 0.595
        edge_map.inputs["To Min"].default_value = 0.0
        edge_map.inputs["To Max"].default_value = edge_wear
        nt.links.new(geom.outputs["Pointiness"], edge_map.inputs["Value"])

        mix_edge_col = nt.nodes.new("ShaderNodeMix")
        mix_edge_col.data_type = "RGBA"
        mix_edge_col.inputs["B"].default_value = (0.28, 0.29, 0.31, 1.0)
        nt.links.new(edge_map.outputs["Result"], mix_edge_col.inputs["Factor"])
        nt.links.new(cur_albedo, mix_edge_col.inputs["A"])
        cur_albedo = mix_edge_col.outputs["Result"]

        mix_edge_r = nt.nodes.new("ShaderNodeMix")
        mix_edge_r.data_type = "FLOAT"
        mix_edge_r.inputs["B"].default_value = 0.28
        nt.links.new(edge_map.outputs["Result"], mix_edge_r.inputs["Factor"])
        nt.links.new(cur_rough, mix_edge_r.inputs["A"])
        cur_rough = mix_edge_r.outputs["Result"]

        mix_edge_m = nt.nodes.new("ShaderNodeMix")
        mix_edge_m.data_type = "FLOAT"
        mix_edge_m.inputs["B"].default_value = 0.90
        nt.links.new(edge_map.outputs["Result"], mix_edge_m.inputs["Factor"])
        nt.links.new(cur_metal, mix_edge_m.inputs["A"])
        cur_metal = mix_edge_m.outputs["Result"]

    nt.links.new(cur_albedo, bsdf.inputs["Base Color"])
    nt.links.new(cur_rough, bsdf.inputs["Roughness"])
    nt.links.new(cur_metal, bsdf.inputs["Metallic"])

    nrm_node = nt.nodes.new("ShaderNodeNormalMap")
    nrm_node.inputs["Strength"].default_value = normal_strength
    nt.links.new(t_nrm.outputs["Color"], nrm_node.inputs["Color"])
    nt.links.new(nrm_node.outputs["Normal"], bsdf.inputs["Normal"])

    # Hidden ORM emission combiner node (swapped onto Material Output during ORM EMIT bake)
    comb_orm = nt.nodes.new("ShaderNodeCombineColor")
    comb_orm.name = "ORM_BAKE_COMBINE"
    nt.links.new(ao_mul.outputs["Value"], comb_orm.inputs["Red"])
    nt.links.new(cur_rough, comb_orm.inputs["Green"])
    nt.links.new(cur_metal, comb_orm.inputs["Blue"])

    return mat


def _build_material_library() -> Dict[str, bpy.types.Material]:
    return {
        "wood": _build_source_material("tachanka_wood", dirt_color=(0.045, 0.032, 0.020), edge_wear=0.0, normal_strength=0.32, ao_dist=0.18),
        "gunmetal": _build_source_material("tachanka_gunmetal", dirt_color=(0.022, 0.024, 0.020), edge_wear=0.22, normal_strength=0.35, ao_dist=0.14),
        "steel": _build_source_material("tachanka_steel", dirt_color=(0.032, 0.025, 0.020), edge_wear=0.18, normal_strength=0.35, ao_dist=0.15),
        "brass": _build_source_material("tachanka_brass", dirt_color=(0.055, 0.040, 0.018), edge_wear=0.14, normal_strength=0.28, ao_dist=0.10),
    }


# ---------------------------------------------------------------------------
# Assembly 1: Detachable 12-Spoke Iron-Rimmed Artillery Wheel (R = 0.42 m)
# ---------------------------------------------------------------------------

def build_wheel(mats: Dict[str, bpy.types.Material]) -> Tuple[bpy.types.Collection, List[bpy.types.Object]]:
    col = _new_collection("TachankaWheel")
    objs: List[bpy.types.Object] = []

    # 1. Forged iron outer tire band (R = 0.404 .. 0.420)
    objs.append(_make_ring(
        "Wheel_IronTire", r_inner=0.404, r_outer=WHEEL_RADIUS, width=WHEEL_WIDTH,
        segments=48, axis="X", bevel=0.0025, col=col, mat=mats["steel"], uv_scale=1.5,
    ))
    # 24 domed perimeter tire rivets
    for i in range(24):
        a = (2.0 * math.pi * i) / 24.0
        y, z = WHEEL_RADIUS * math.cos(a), WHEEL_RADIUS * math.sin(a)
        objs.append(_make_rivet(
            f"Wheel_TireRivet_{i:02d}",
            loc=(0.0, y, z),
            rot=(a - math.pi * 0.5, 0.0, 0.0),
            radius=0.006, height=0.004, col=col, mat=mats["steel"],
        ))

    # 2. Wooden felloe rim (R = 0.352 .. 0.404)
    objs.append(_make_ring(
        "Wheel_WoodFelloe", r_inner=0.352, r_outer=0.404, width=0.086,
        segments=48, axis="X", bevel=0.003, col=col, mat=mats["wood"], uv_scale=1.6,
    ))

    # 6 forged iron felloe splice plates + hex bolts on both faces
    for i in range(6):
        a = (2.0 * math.pi * i) / 6.0 + math.pi / 12.0
        ca, sa = math.cos(a), math.sin(a)
        r_mid = 0.378
        for side in (-1.0, 1.0):
            objs.append(_make_box(
                f"Wheel_SplicePlate_{i}_{int(side)}",
                size=(0.006, 0.050, 0.068),
                loc=(side * 0.045, r_mid * ca, r_mid * sa),
                rot=(a, 0.0, 0.0),
                bevel=0.0015, col=col, mat=mats["steel"], uv_scale=2.0,
            ))
            for off in (-0.018, 0.018):
                by = (r_mid + off * 0.0) * ca - off * sa
                bz = (r_mid + off * 0.0) * sa + off * ca
                objs.append(_make_hex_bolt(
                    f"Wheel_SpliceBolt_{i}_{int(side)}_{int(off*100)}",
                    loc=(side * 0.050, by, bz),
                    rot=(0.0, math.pi * 0.5, 0.0),
                    radius=0.006, height=0.005, col=col, mat=mats["steel"],
                ))

    # 3. 12 tapered oval oak spokes with tenon roots
    for i in range(12):
        a = (2.0 * math.pi * i) / 12.0
        ca, sa = math.cos(a), math.sin(a)
        r_start, r_end = 0.082, 0.356
        r_mid = 0.5 * (r_start + r_end)
        length = r_end - r_start
        # Spoke shaft (tapered cylinder squashed into oval)
        spoke = _make_cyl(
            f"Wheel_Spoke_{i:02d}",
            radius=0.019, r2=0.015, depth=length,
            loc=(0.0, r_mid * ca, r_mid * sa),
            rot=(a - math.pi * 0.5, 0.0, 0.0),
            verts=12, bevel=0.002, col=col, mat=mats["wood"], uv_scale=1.8, grain_axis="Z",
        )
        # Squash slightly along X for classic oval artillery spoke cross-section
        for v in spoke.data.vertices:
            v.co.x *= 0.72
        spoke.data.update()
        objs.append(spoke)
        # Squared shoulder collar at hub seat
        objs.append(_make_box(
            f"Wheel_SpokeShoulder_{i:02d}",
            size=(0.036, 0.044, 0.036),
            loc=(0.0, 0.105 * ca, 0.105 * sa),
            rot=(a, 0.0, 0.0),
            bevel=0.002, col=col, mat=mats["wood"], uv_scale=1.8,
        ))

    # 4. Heavy stepped cast-iron artillery hub (bored cleanly along X)
    objs.append(_make_ring(
        "Wheel_HubCore", r_inner=0.026, r_outer=0.092, width=0.140,
        segments=24, axis="X", bevel=0.003, col=col, mat=mats["steel"], uv_scale=2.0,
    ))
    for side in (-1.0, 1.0):
        # Hub flange collar
        objs.append(_make_ring(
            f"Wheel_HubFlange_{int(side)}", r_inner=0.026, r_outer=0.108, width=0.018,
            segments=24, loc=(side * 0.042, 0.0, 0.0), axis="X",
            bevel=0.002, col=col, mat=mats["steel"], uv_scale=2.0,
        ))
        # Tapered hub nose barrel
        objs.append(_make_ring(
            f"Wheel_HubNose_{int(side)}", r_inner=0.026, r_outer=0.056, width=0.046,
            segments=20, loc=(side * 0.088, 0.0, 0.0), axis="X",
            bevel=0.0025, col=col, mat=mats["steel"], uv_scale=2.0,
        ))
    # 6 hex hub flange bolts on both sides
    for i in range(6):
        a = (2.0 * math.pi * i) / 6.0
        for side in (-1.0, 1.0):
            objs.append(_make_hex_bolt(
                f"Wheel_HubBolt_{i}_{int(side)}",
                loc=(side * 0.054, 0.084 * math.cos(a), 0.084 * math.sin(a)),
                rot=(0.0, math.pi * 0.5, 0.0),
                radius=0.008, height=0.008, col=col, mat=mats["steel"],
            ))

    return col, objs


# ---------------------------------------------------------------------------
# Assembly 2: Tachanka Cart Chassis, Leaf Springs, Axle, Bed, Ammo Crate, Pintle
# ---------------------------------------------------------------------------

def build_cart(mats: Dict[str, bpy.types.Material]) -> Tuple[bpy.types.Collection, List[bpy.types.Object]]:
    col = _new_collection("TachankaCart")
    objs: List[bpy.types.Object] = []

    # 1. Forged rear axle beam + machined stub spindles (wheels slide onto X = ±0.63)
    objs.append(_make_box(
        "Cart_AxleBeam", size=(1.04, 0.056, 0.056),
        loc=(0.0, AXLE_Y, AXLE_Z), bevel=0.004, col=col, mat=mats["steel"], uv_scale=1.5, grain_axis="X",
    ))
    for side in (-1.0, 1.0):
        # Stepped wheel-stop collar
        objs.append(_make_cyl(
            f"Cart_AxleCollar_{int(side)}", radius=0.044, depth=0.030,
            loc=(side * 0.535, AXLE_Y, AXLE_Z), rot=(0.0, math.pi * 0.5, 0.0),
            verts=20, bevel=0.002, col=col, mat=mats["steel"],
        ))
        # Machined cylindrical stub spindle extending through wheel hub
        objs.append(_make_cyl(
            f"Cart_AxleSpindle_{int(side)}", radius=0.024, depth=0.22,
            loc=(side * 0.65, AXLE_Y, AXLE_Z), rot=(0.0, math.pi * 0.5, 0.0),
            verts=20, bevel=0.0015, col=col, mat=mats["steel"],
        ))
        # Outer retaining washer + linchpin
        objs.append(_make_cyl(
            f"Cart_LinchWasher_{int(side)}", radius=0.036, depth=0.010,
            loc=(side * 0.742, AXLE_Y, AXLE_Z), rot=(0.0, math.pi * 0.5, 0.0),
            verts=16, bevel=0.001, col=col, mat=mats["steel"],
        ))
        objs.append(_make_cyl(
            f"Cart_LinchPin_{int(side)}", radius=0.006, depth=0.068,
            loc=(side * 0.752, AXLE_Y, AXLE_Z), rot=(0.0, 0.0, 0.0),
            verts=8, bevel=0.001, col=col, mat=mats["brass"],
        ))

    # 2. Semi-elliptic laminated leaf springs (5 stacked curved steel leaves per side)
    for side in (-1.0, 1.0):
        sx = side * 0.45
        for leaf_idx in range(5):
            half_span = 0.44 - leaf_idx * 0.055
            z_base = AXLE_Z + 0.034 + leaf_idx * 0.011
            arch_drop = 0.095 - leaf_idx * 0.012
            pts = []
            for k in range(11):
                t = (k / 10.0) * 2.0 - 1.0  # -1..1
                py = AXLE_Y + t * half_span
                pz = z_base + arch_drop * (t * t)
                pts.append((sx, py, pz))
            # Build leaf strip as curved ribbon of thin boxes along spline
            for k in range(10):
                p0, p1 = Vector(pts[k]), Vector(pts[k + 1])
                mid = (p0 + p1) * 0.5
                seg = p1 - p0
                pitch = math.atan2(seg.z, seg.y)
                objs.append(_make_box(
                    f"Cart_LeafSpring_{int(side)}_{leaf_idx}_{k}",
                    size=(0.052, seg.length + 0.004, 0.009),
                    loc=(mid.x, mid.y, mid.z),
                    rot=(pitch, 0.0, 0.0),
                    bevel=0.0015, col=col, mat=mats["steel"], uv_scale=2.0,
                ))
        # Axle U-bolt clamping saddle
        objs.append(_make_box(
            f"Cart_SpringClamp_{int(side)}", size=(0.078, 0.092, 0.088),
            loc=(sx, AXLE_Y, AXLE_Z + 0.048), bevel=0.003, col=col, mat=mats["steel"],
        ))
        # Front & rear shackle brackets connecting leaf spring tips up to chassis rails
        for end_y in (AXLE_Y - 0.44, AXLE_Y + 0.44):
            objs.append(_make_box(
                f"Cart_SpringShackle_{int(side)}_{int(end_y*100)}",
                size=(0.068, 0.048, 0.092),
                loc=(sx, end_y, 0.575), bevel=0.0025, col=col, mat=mats["steel"],
            ))
            objs.append(_make_hex_bolt(
                f"Cart_ShacklePin_{int(side)}_{int(end_y*100)}",
                loc=(sx + side * 0.036, end_y, 0.555), rot=(0.0, math.pi * 0.5, 0.0),
                radius=0.009, height=0.012, col=col, mat=mats["steel"],
            ))

    # 3. Heavy timber chassis frame (2 longitudinal oak rails + 4 cross-bearers)
    for side in (-1.0, 1.0):
        objs.append(_make_box(
            f"Cart_MainRail_{int(side)}", size=(0.068, 1.66, 0.068),
            loc=(side * 0.45, 0.06, 0.625), bevel=0.004, col=col, mat=mats["wood"], uv_scale=1.1, grain_axis="Y",
        ))
    for i, cy in enumerate((-0.72, -0.20, 0.30, 0.84)):
        objs.append(_make_box(
            f"Cart_CrossBearer_{i}", size=(1.02, 0.068, 0.056),
            loc=(0.0, cy, 0.630), bevel=0.0035, col=col, mat=mats["wood"], uv_scale=1.1, grain_axis="X",
        ))

    # 4. Individual beveled oak bed planks (9 planks with real 3mm gaps + subtle height variation)
    num_planks = 9
    bed_w = 0.96
    plank_w = (bed_w / num_planks) - 0.004
    for i in range(num_planks):
        px = -bed_w * 0.5 + (i + 0.5) * (bed_w / num_planks)
        z_jitter = ((i * 7) % 3 - 1) * 0.0012
        objs.append(_make_box(
            f"Cart_BedPlank_{i:02d}", size=(plank_w, 1.62, 0.028),
            loc=(px, 0.08, 0.674 + z_jitter), bevel=0.003, col=col, mat=mats["wood"], uv_scale=1.1, grain_axis="Y",
        ))
        # Carriage bolt heads along front and rear cross-bearers
        for by in (-0.70, 0.84):
            objs.append(_make_rivet(
                f"Cart_BedBolt_{i}_{int(by*10)}", loc=(px, by, 0.690 + z_jitter),
                radius=0.006, height=0.004, col=col, mat=mats["steel"],
            ))

    # 5. Flared oak sideboards (3 horizontal planks/side tilted outward 12 deg + 4 vertical iron straps)
    tilt = math.radians(12.0)
    for side in (-1.0, 1.0):
        for row in range(3):
            hz = 0.745 + row * 0.112
            hx = side * (0.495 + row * 0.024)
            objs.append(_make_box(
                f"Cart_SidePlank_{int(side)}_{row}", size=(0.026, 1.60, 0.104),
                loc=(hx, 0.08, hz), rot=(0.0, side * tilt, 0.0),
                bevel=0.003, col=col, mat=mats["wood"], uv_scale=1.1, grain_axis="Y",
            ))
        # Top iron cap rail
        objs.append(_make_box(
            f"Cart_SideCapRail_{int(side)}", size=(0.036, 1.62, 0.016),
            loc=(side * 0.548, 0.08, 1.028), rot=(0.0, side * tilt, 0.0),
            bevel=0.002, col=col, mat=mats["steel"], uv_scale=1.8,
        ))
        # 4 vertical forged iron side straps + domed rivets
        for j, sy in enumerate((-0.66, -0.18, 0.30, 0.82)):
            objs.append(_make_box(
                f"Cart_SideStrap_{int(side)}_{j}", size=(0.010, 0.038, 0.355),
                loc=(side * 0.532, sy, 0.858), rot=(0.0, side * tilt, 0.0),
                bevel=0.0015, col=col, mat=mats["steel"], uv_scale=2.0,
            ))
            for rz in (0.74, 0.855, 0.97):
                rx = side * (0.514 + (rz - 0.74) * math.tan(tilt))
                objs.append(_make_rivet(
                    f"Cart_SideRivet_{int(side)}_{j}_{int(rz*100)}",
                    loc=(rx + side * 0.006, sy, rz),
                    rot=(0.0, side * (math.pi * 0.5 + tilt), 0.0),
                    radius=0.006, height=0.005, col=col, mat=mats["steel"],
                ))
        # Rear corner iron angle bracket
        objs.append(_make_box(
            f"Cart_RearBracket_{int(side)}", size=(0.060, 0.014, 0.340),
            loc=(side * 0.50, 0.892, 0.855), bevel=0.002, col=col, mat=mats["steel"],
        ))
    # Rear steel deck lip strap
    objs.append(_make_box(
        "Cart_RearLipStrap", size=(1.00, 0.036, 0.022),
        loc=(0.0, 0.895, 0.678), bevel=0.002, col=col, mat=mats["steel"],
    ))

    # 6. Front driver bench, curved backrest, grab rail & sloped footrest
    objs.append(_make_box(
        "Cart_DriverBench", size=(1.04, 0.28, 0.032),
        loc=(0.0, -0.56, 0.965), bevel=0.0035, col=col, mat=mats["wood"], uv_scale=1.1, grain_axis="X",
    ))
    objs.append(_make_box(
        "Cart_FrontPanel", size=(0.98, 0.028, 0.28),
        loc=(0.0, -0.71, 0.82), bevel=0.003, col=col, mat=mats["wood"], uv_scale=1.1, grain_axis="X",
    ))
    # Slightly arched oak backrest
    objs.append(_make_box(
        "Cart_Backrest", size=(1.02, 0.030, 0.175),
        loc=(0.0, -0.43, 1.075), rot=(math.radians(-10.0), 0.0, 0.0),
        bevel=0.004, col=col, mat=mats["wood"], uv_scale=1.1, grain_axis="X",
    ))
    for side in (-1.0, 1.0):
        objs.append(_make_box(
            f"Cart_BackrestBracket_{int(side)}", size=(0.032, 0.010, 0.19),
            loc=(side * 0.42, -0.415, 1.055), rot=(math.radians(-10.0), 0.0, 0.0),
            bevel=0.0015, col=col, mat=mats["steel"],
        ))
    # Curved steel grab rail on left of driver seat
    objs.append(_make_curve_tube(
        "Cart_DriverGrabRail",
        points=[(-0.48, -0.68, 0.98), (-0.48, -0.68, 1.08), (-0.48, -0.44, 1.08), (-0.48, -0.44, 0.98)],
        radius=0.010, res_u=6, bevel_res=3, col=col, mat=mats["steel"],
    ))
    # Sloped front footrest board
    objs.append(_make_box(
        "Cart_Footrest", size=(0.92, 0.26, 0.028),
        loc=(0.0, -0.92, 0.69), rot=(math.radians(32.0), 0.0, 0.0),
        bevel=0.003, col=col, mat=mats["wood"], uv_scale=1.1, grain_axis="X",
    ))
    for side in (-1.0, 1.0):
        objs.append(_make_box(
            f"Cart_FootrestStrap_{int(side)}", size=(0.030, 0.27, 0.008),
            loc=(side * 0.42, -0.92, 0.706), rot=(math.radians(32.0), 0.0, 0.0),
            bevel=0.0015, col=col, mat=mats["steel"],
        ))

    # 7. Twin S-curved wooden tow shafts extending forward (-Y)
    for side in (-1.0, 1.0):
        sx = side * 0.44
        shaft_pts = [
            (sx, -0.68, 0.625),
            (sx, -1.05, 0.640),
            (sx * 1.04, -1.45, 0.720),
            (sx * 1.07, -1.85, 0.840),
            (sx * 1.08, -2.18, 0.875),
        ]
        objs.append(_make_curve_tube(
            f"Cart_TowShaft_{int(side)}",
            points=shaft_pts, radius=0.032, radii=[1.05, 1.0, 0.92, 0.82, 0.68],
            res_u=14, bevel_res=5, col=col, mat=mats["wood"], uv_scale=1.2,
        ))
        # Iron reinforcement collar at chassis join
        objs.append(_make_box(
            f"Cart_ShaftCollar_{int(side)}", size=(0.084, 0.14, 0.082),
            loc=(sx, -0.78, 0.628), bevel=0.0025, col=col, mat=mats["steel"],
        ))

    # 8. Strapped wooden Maxim ammo crate (rear-right deck) + feed box (left of pintle)
    crate_loc = (0.28, 0.64, 0.795)
    objs.append(_make_box(
        "Cart_AmmoCrateBody", size=(0.36, 0.24, 0.21),
        loc=crate_loc, bevel=0.004, col=col, mat=mats["wood"], uv_scale=1.5, grain_axis="X",
    ))
    objs.append(_make_box(
        "Cart_AmmoCrateLid", size=(0.375, 0.255, 0.032),
        loc=(crate_loc[0], crate_loc[1], crate_loc[2] + 0.112),
        bevel=0.0035, col=col, mat=mats["wood"], uv_scale=1.5, grain_axis="X",
    ))
    for ox in (-0.11, 0.11):
        objs.append(_make_box(
            f"Cart_CrateStrap_{int(ox*100)}", size=(0.026, 0.260, 0.238),
            loc=(crate_loc[0] + ox, crate_loc[1], crate_loc[2] + 0.008),
            bevel=0.0015, col=col, mat=mats["steel"],
        ))
        objs.append(_make_box(
            f"Cart_CrateClasp_{int(ox*100)}", size=(0.022, 0.014, 0.048),
            loc=(crate_loc[0] + ox, crate_loc[1] + 0.130, crate_loc[2] + 0.085),
            bevel=0.0015, col=col, mat=mats["brass"],
        ))
    # Smaller steel-strapped ammo feed box positioned on +X side of pintle (aligns with rotated turret ammo belt)
    objs.append(_make_box(
        "Cart_FeedBox", size=(0.15, 0.25, 0.17),
        loc=(0.24, 0.35, 0.773), bevel=0.003, col=col, mat=mats["gunmetal"], uv_scale=1.8,
    ))
    objs.append(_make_box(
        "Cart_FeedBoxLid", size=(0.162, 0.262, 0.020),
        loc=(0.24, 0.35, 0.862), bevel=0.002, col=col, mat=mats["steel"], uv_scale=2.0,
    ))
    objs.append(_make_box(
        "Cart_FeedBoxLatch", size=(0.012, 0.030, 0.042),
        loc=(0.160, 0.35, 0.842), bevel=0.001, col=col, mat=mats["brass"],
    ))

    # 9. Heavy bolted steel turret pintle pedestal (ends cleanly at TURRET_SOCKET Z = 1.02)
    px, py, pz_top = TURRET_SOCKET
    objs.append(_make_cyl(
        "Cart_PintleBasePlate", radius=0.175, depth=0.022,
        loc=(px, py, 0.698), verts=8, bevel=0.0025, col=col, mat=mats["gunmetal"],
    ))
    for i in range(8):
        a = (2.0 * math.pi * i) / 8.0 + math.pi / 8.0
        objs.append(_make_hex_bolt(
            f"Cart_PintleBolt_{i}", loc=(px + 0.140 * math.cos(a), py + 0.140 * math.sin(a), 0.713),
            radius=0.009, height=0.008, col=col, mat=mats["steel"],
        ))
    objs.append(_make_cyl(
        "Cart_PintleColumn", radius=0.058, r2=0.048, depth=0.30,
        loc=(px, py, 0.858), verts=24, bevel=0.002, col=col, mat=mats["gunmetal"],
    ))
    # 4 welded triangular steel gusset ribs
    for i in range(4):
        a = (math.pi * 0.5) * i + math.pi * 0.25
        objs.append(_make_box(
            f"Cart_PintleGusset_{i}", size=(0.014, 0.11, 0.17),
            loc=(px + 0.082 * math.cos(a), py + 0.082 * math.sin(a), 0.790),
            rot=(0.0, 0.0, a + math.pi * 0.5),
            bevel=0.002, col=col, mat=mats["gunmetal"],
        ))
    # Top mounting collar flange ending at Z = 1.02
    objs.append(_make_cyl(
        "Cart_PintleTopCollar", radius=0.072, depth=0.024,
        loc=(px, py, pz_top - 0.012), verts=24, bevel=0.0025, col=col, mat=mats["steel"],
    ))

    return col, objs


# ---------------------------------------------------------------------------
# Assembly 3: Maxim PM1910 Heavy Machine Gun Turret (TurretBase + TurretHead)
# ---------------------------------------------------------------------------

def _make_maxim_shield(
    name: str,
    loc: Tuple[float, float, float],
    col: bpy.types.Collection,
    mat: bpy.types.Material,
) -> bpy.types.Object:
    """Create smooth curved-arch Maxim PM1910 armored gun shield with real sighting cutout."""
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    ht = 0.0045  # 9 mm plate thickness

    # Build 2D outer contour (CCW in XZ) and inner rectangular aperture (X=-0.045..0.045, Z=0.085..0.185)
    # Connect outer ring to inner aperture ring cleanly as quad strips -> zero stair-stepping!
    ax, az0, az1 = 0.045, 0.085, 0.185
    # 16 outer boundary points matching 16 inner boundary points (4 per side of aperture)
    # Top arch: 5 points from (+0.23, 0.16) curving smoothly up over (0, 0.285) to (-0.23, 0.16)
    outer_pts = [
        # Bottom edge (left to right)
        (-0.23, -0.15), (-0.09, -0.15), (0.09, -0.15), (0.23, -0.15),
        # Right edge (bottom to shoulder)
        (0.23, -0.02), (0.23, 0.10), (0.22, 0.175),
        # Smooth curved top arch (right shoulder -> crown -> left shoulder)
        (0.175, 0.235), (0.095, 0.275), (0.0, 0.288), (-0.095, 0.275), (-0.175, 0.235),
        # Left edge (shoulder to bottom)
        (-0.22, 0.175), (-0.23, 0.10), (-0.23, -0.02),
    ]
    inner_pts = [
        # Bottom of aperture
        (-ax, az0), (-ax * 0.35, az0), (ax * 0.35, az0), (ax, az0),
        # Right of aperture
        (ax, az0 + 0.03), (ax, az0 + 0.07), (ax, az1),
        # Top of aperture (matching 5 arch points)
        (ax * 0.65, az1), (ax * 0.30, az1), (0.0, az1), (-ax * 0.30, az1), (-ax * 0.65, az1),
        # Left of aperture
        (-ax, az1), (-ax, az0 + 0.07), (-ax, az0 + 0.03),
    ]
    n = len(outer_pts)
    o_f = [bm.verts.new(Vector((x, -ht, z))) for x, z in outer_pts]
    o_b = [bm.verts.new(Vector((x, ht, z))) for x, z in outer_pts]
    i_f = [bm.verts.new(Vector((x, -ht, z))) for x, z in inner_pts]
    i_b = [bm.verts.new(Vector((x, ht, z))) for x, z in inner_pts]

    for k in range(n):
        kn = (k + 1) % n
        # Front face, back face, outer rim, inner aperture wall
        bm.faces.new((o_f[k], o_f[kn], i_f[kn], i_f[k]))
        bm.faces.new((o_b[kn], o_b[k], i_b[k], i_b[kn]))
        bm.faces.new((o_f[kn], o_f[k], o_b[k], o_b[kn]))
        bm.faces.new((i_f[k], i_f[kn], i_b[kn], i_b[k]))

    # Sliding aperture guide rails above & below sighting slot
    for sz, pos in [
        ((0.115, 0.014, 0.012), (0.0, -0.002, az1 + 0.008)),
        ((0.115, 0.014, 0.012), (0.0, -0.002, az0 - 0.008)),
    ]:
        res = bmesh.ops.create_cube(bm, size=1.0)
        bmesh.ops.scale(bm, vec=Vector(sz), verts=res["verts"])
        bmesh.ops.translate(bm, vec=Vector(pos), verts=res["verts"])

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.location = Vector(loc)
    obj.rotation_euler = Euler((math.radians(-10.0), 0.0, 0.0), "XYZ")
    _link(obj, col)
    _apply_bevel(obj, width=0.002, segments=2)
    _box_uv(obj, scale=1.5, grain_axis="Z")
    obj.data.materials.append(mat)
    return obj


def build_turret(
    mats: Dict[str, bpy.types.Material],
) -> Tuple[bpy.types.Collection, List[bpy.types.Object], List[bpy.types.Object]]:
    """Build Maxim PM1910 turret split into TurretBase (at 0,0,0) and TurretHead (pivot at Z=0.32)."""
    col = _new_collection("TachankaTurret")
    base_objs: List[bpy.types.Object] = []
    head_objs: List[bpy.types.Object] = []

    # ---- TurretBase (origin 0,0,0) ----
    base_objs.append(_make_cyl(
        "Turret_PintleShaft", radius=0.044, depth=0.14,
        loc=(0.0, 0.0, 0.07), verts=20, bevel=0.002, col=col, mat=mats["steel"],
    ))
    base_objs.append(_make_cyl(
        "Turret_TraverseRing", radius=0.082, depth=0.028,
        loc=(0.0, 0.0, 0.155), verts=24, bevel=0.0025, col=col, mat=mats["gunmetal"],
    ))
    # U-shaped traversing yoke cradle rising to pivot Z = 0.32
    base_objs.append(_make_box(
        "Turret_YokeBase", size=(0.18, 0.11, 0.026),
        loc=(0.0, 0.0, 0.182), bevel=0.003, col=col, mat=mats["gunmetal"],
    ))
    for side in (-1.0, 1.0):
        base_objs.append(_make_box(
            f"Turret_YokeArm_{int(side)}", size=(0.024, 0.088, 0.165),
            loc=(side * 0.082, 0.0, 0.265), bevel=0.003, col=col, mat=mats["gunmetal"],
        ))
        base_objs.append(_make_hex_bolt(
            f"Turret_TrunnionBolt_{int(side)}", loc=(side * 0.098, 0.0, TURRET_HEAD_PIVOT_Z),
            rot=(0.0, math.pi * 0.5, 0.0), radius=0.014, height=0.012, col=col, mat=mats["steel"],
        ))
    # Elevation screw & spoked brass handwheel behind yoke
    base_objs.append(_make_cyl(
        "Turret_ElevScrew", radius=0.010, depth=0.19,
        loc=(0.0, 0.135, 0.245), rot=(math.radians(-18.0), 0.0, 0.0),
        verts=12, bevel=0.001, col=col, mat=mats["steel"],
    ))
    base_objs.append(_make_ring(
        "Turret_ElevWheel", r_inner=0.036, r_outer=0.048, width=0.012,
        segments=16, loc=(0.0, 0.165, 0.165), axis="Z",
        bevel=0.0015, col=col, mat=mats["brass"],
    ))

    # ---- TurretHead (all coordinates built in local space relative to pivot (0, 0, 0.32)) ----
    # Barrel aims along Blender -Y (= Godot +Z)
    # 1. Corrugated/fluted cylindrical water-cooled barrel jacket
    head_objs.append(_make_cyl(
        "Maxim_WaterJacket", radius=0.056, depth=0.58,
        loc=(0.0, -0.41, 0.02), rot=(math.pi * 0.5, 0.0, 0.0),
        verts=28, bevel=0.002, col=col, mat=mats["gunmetal"], uv_scale=1.6,
    ))
    # 14 iconic corrugated cooling rings along water jacket
    for i in range(14):
        ry = -0.16 - i * 0.036
        head_objs.append(_make_cyl(
            f"Maxim_JacketRib_{i:02d}", radius=0.062, depth=0.014,
            loc=(0.0, ry, 0.02), rot=(math.pi * 0.5, 0.0, 0.0),
            verts=28, bevel=0.0015, col=col, mat=mats["gunmetal"], uv_scale=2.0,
        ))
    # Front & rear heavy end-caps on jacket
    for ey in (-0.125, -0.705):
        head_objs.append(_make_cyl(
            f"Maxim_JacketCap_{int(abs(ey)*100)}", radius=0.065, depth=0.026,
            loc=(0.0, ey, 0.02), rot=(math.pi * 0.5, 0.0, 0.0),
            verts=24, bevel=0.002, col=col, mat=mats["steel"],
        ))
    # Brass water-filler cap + strap on top of jacket
    head_objs.append(_make_cyl(
        "Maxim_WaterFillerCap", radius=0.024, depth=0.026,
        loc=(0.0, -0.46, 0.088), verts=16, bevel=0.002, col=col, mat=mats["brass"],
    ))
    head_objs.append(_make_cyl(
        "Maxim_SteamPlug", radius=0.012, depth=0.022,
        loc=(0.0, -0.66, -0.044), verts=12, bevel=0.001, col=col, mat=mats["brass"],
    ))
    # Inner barrel & conical muzzle booster extending to Y = -0.84
    head_objs.append(_make_cyl(
        "Maxim_BarrelInner", radius=0.020, depth=0.14,
        loc=(0.0, -0.76, 0.02), rot=(math.pi * 0.5, 0.0, 0.0),
        verts=20, bevel=0.0015, col=col, mat=mats["steel"],
    ))
    head_objs.append(_make_cyl(
        "Maxim_MuzzleBooster", radius=0.028, r2=0.019, depth=0.065,
        loc=(0.0, -0.815, 0.02), rot=(math.pi * 0.5, 0.0, 0.0),
        verts=20, bevel=0.0015, col=col, mat=mats["steel"],
    ))
    # Front hooded sight post
    head_objs.append(_make_box(
        "Maxim_FrontSight", size=(0.014, 0.018, 0.044),
        loc=(0.0, -0.695, 0.098), bevel=0.0015, col=col, mat=mats["steel"],
    ))

    # 2. Riveted rectangular breech receiver box (Y = -0.11 .. +0.25)
    head_objs.append(_make_box(
        "Maxim_Receiver", size=(0.125, 0.36, 0.165),
        loc=(0.0, 0.07, 0.015), bevel=0.004, col=col, mat=mats["gunmetal"], uv_scale=1.6,
    ))
    # Top hinged feed cover
    head_objs.append(_make_box(
        "Maxim_TopCover", size=(0.115, 0.32, 0.022),
        loc=(0.0, 0.07, 0.104), bevel=0.0025, col=col, mat=mats["steel"],
    ))
    # Left fusee spring box
    head_objs.append(_make_box(
        "Maxim_FuseeBox", size=(0.042, 0.24, 0.065),
        loc=(-0.080, 0.04, 0.02), bevel=0.003, col=col, mat=mats["gunmetal"],
    ))
    # Right brass crank charging handle
    head_objs.append(_make_box(
        "Maxim_CrankArm", size=(0.018, 0.11, 0.026),
        loc=(0.076, 0.11, 0.02), rot=(math.radians(22.0), 0.0, 0.0),
        bevel=0.002, col=col, mat=mats["brass"],
    ))
    head_objs.append(_make_cyl(
        "Maxim_CrankKnob", radius=0.014, depth=0.055,
        loc=(0.105, 0.155, 0.042), rot=(0.0, math.pi * 0.5, 0.0),
        verts=14, bevel=0.002, col=col, mat=mats["brass"],
    ))
    # Upright rear tangent sight leaf
    head_objs.append(_make_box(
        "Maxim_RearSight", size=(0.024, 0.014, 0.11),
        loc=(0.0, 0.19, 0.155), bevel=0.0015, col=col, mat=mats["steel"],
    ))
    # Receiver side rivets
    for side in (-1.0, 1.0):
        for ry in (-0.06, 0.05, 0.18):
            for rz in (-0.045, 0.075):
                head_objs.append(_make_rivet(
                    f"Maxim_RecvRivet_{int(side)}_{int((ry+1)*100)}_{int((rz+1)*100)}",
                    loc=(side * 0.066, ry, rz), rot=(0.0, side * math.pi * 0.5, 0.0),
                    radius=0.005, height=0.004, col=col, mat=mats["steel"],
                ))

    # 3. Twin rear spade grips + thumb firing trigger bar
    for side in (-1.0, 1.0):
        head_objs.append(_make_cyl(
            f"Maxim_SpadeGrip_{int(side)}", radius=0.014, depth=0.115,
            loc=(side * 0.058, 0.315, 0.015), verts=14, bevel=0.002, col=col, mat=mats["wood"],
        ))
        for ez in (-0.045, 0.072):
            head_objs.append(_make_box(
                f"Maxim_GripArm_{int(side)}_{int((ez+1)*100)}", size=(0.016, 0.075, 0.016),
                loc=(side * 0.058, 0.280, ez), bevel=0.0015, col=col, mat=mats["steel"],
            ))
    head_objs.append(_make_box(
        "Maxim_ThumbTrigger", size=(0.082, 0.018, 0.026),
        loc=(0.0, 0.295, 0.030), bevel=0.002, col=col, mat=mats["brass"],
    ))

    # 4. Armored angled Maxim gun shield with sighting cutout + rivets + struts
    head_objs.append(_make_maxim_shield("Maxim_GunShield", loc=(0.0, -0.145, 0.06), col=col, mat=mats["gunmetal"]))
    for sx, sz in [(-0.20, -0.04), (0.20, -0.04), (-0.20, 0.14), (0.20, 0.14), (-0.14, 0.24), (0.14, 0.24)]:
        head_objs.append(_make_rivet(
            f"Maxim_ShieldRivet_{int((sx+1)*100)}_{int((sz+1)*100)}",
            loc=(sx, -0.152 - (sz - 0.06) * math.tan(math.radians(10.0)), sz),
            rot=(math.pi * 0.5, 0.0, 0.0),
            radius=0.006, height=0.005, col=col, mat=mats["steel"],
        ))
    # Shield diagonal brace struts
    for side in (-1.0, 1.0):
        head_objs.append(_make_box(
            f"Maxim_ShieldStrut_{int(side)}", size=(0.018, 0.14, 0.022),
            loc=(side * 0.088, -0.075, -0.065), rot=(math.radians(18.0), 0.0, 0.0),
            bevel=0.002, col=col, mat=mats["steel"],
        ))

    # 5. Curved canvas-and-brass cartridge ammo belt draping down into feed box
    belt_pts = [
        (-0.068, 0.00, 0.015),
        (-0.145, 0.00, -0.03),
        (-0.205, 0.00, -0.16),
        (-0.232, 0.00, -0.32),
        (-0.240, 0.00, -0.47),
    ]
    # Canvas backing strap (wider along Y so cartridges sit cleanly inside canvas pockets)
    for i in range(len(belt_pts) - 1):
        p0, p1 = Vector(belt_pts[i]), Vector(belt_pts[i + 1])
        mid = (p0 + p1) * 0.5
        seg = p1 - p0
        roll = math.atan2(seg.x, -seg.z)
        head_objs.append(_make_box(
            f"Maxim_AmmoBeltCanvas_{i}", size=(0.010, 0.056, seg.length + 0.012),
            loc=(mid.x, mid.y, mid.z), rot=(0.0, roll, 0.0),
            bevel=0.0015, col=col, mat=mats["wood"], uv_scale=2.0,
        ))
    # 18 individual brass cartridge rounds seated along belt curve (pointing along barrel -Y)
    for i in range(18):
        t = i / 17.0
        seg_f = t * (len(belt_pts) - 1)
        idx = min(int(seg_f), len(belt_pts) - 2)
        frac = seg_f - idx
        p0, p1 = Vector(belt_pts[idx]), Vector(belt_pts[idx + 1])
        pos = p0.lerp(p1, frac)
        head_objs.append(_make_cyl(
            f"Maxim_Cartridge_{i:02d}", radius=0.0058, r2=0.0032, depth=0.068,
            loc=(pos.x, pos.y, pos.z), rot=(math.pi * 0.5, 0.0, 0.0),
            verts=8, bevel=0.0, col=col, mat=mats["brass"],
        ))

    return col, base_objs, head_objs


# ---------------------------------------------------------------------------
# Mesh Join, Clean BakeUV Packing, Cycles 2K Bake & GLB Export
# ---------------------------------------------------------------------------

def _join_objects(
    objs: List[bpy.types.Object],
    name: str,
    col: bpy.types.Collection,
    origin_world: Tuple[float, float, float] = (0.0, 0.0, 0.0),
) -> bpy.types.Object:
    """Join parts into one mesh whose object origin is locked to exact origin_world."""
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    joined = bpy.context.view_layer.objects.active
    joined.name = name
    _link(joined, col)
    # Apply world transforms so mesh vertices are in world coords with origin at (0,0,0)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    if origin_world != (0.0, 0.0, 0.0):
        offset = Vector(origin_world)
        for v in joined.data.vertices:
            v.co -= offset
        joined.data.update()
        joined.location = offset
    # Triangulate cleanly so glTF 2.0 computes MikkTSpace tangents with zero warnings
    bm = bmesh.new()
    bm.from_mesh(joined.data)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bm.to_mesh(joined.data)
    bm.free()
    joined.data.update()
    joined.select_set(False)
    return joined


def _setup_bake_uv(objs: List[bpy.types.Object]) -> None:
    """Create non-overlapping BakeUV packed cleanly across one or more objects."""
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        if "BakeUV" not in o.data.uv_layers:
            o.data.uv_layers.new(name="BakeUV")
        o.data.uv_layers.active = o.data.uv_layers["BakeUV"]
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66.0), island_margin=0.006, area_weight=0.0)
    bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.select_all(action="DESELECT")


def _configure_cycles_bake(samples: int = 24) -> None:
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = False
    scene.render.bake.margin = 8
    scene.render.bake.use_clear = True
    scene.render.bake.use_selected_to_active = False


def _bake_assembly_maps(
    objs: List[bpy.types.Object],
    slug: str,
    tex_size: int = 2048,
) -> Tuple[Path, Path, Path]:
    """Bake 2K Albedo (with Cycles AO dirt + edge wear), packed ORM, and analytical Normal."""
    tex_dir = OUT_ROOT / "textures"
    tex_dir.mkdir(parents=True, exist_ok=True)
    alb_path = tex_dir / f"{slug}_albedo.png"
    orm_path = tex_dir / f"{slug}_orm.png"
    nrm_path = tex_dir / f"{slug}_normal.png"

    _configure_cycles_bake(samples=12)
    _setup_bake_uv(objs)

    # Collect unique source materials on these objects
    src_mats: List[bpy.types.Material] = []
    for o in objs:
        for m in o.data.materials:
            if m and m not in src_mats:
                src_mats.append(m)

    def _run_bake_pass(bake_type: str, img_name: str, out_path: Path, colorspace: str) -> None:
        img = bpy.data.images.new(img_name, width=tex_size, height=tex_size, alpha=False)
        img.colorspace_settings.name = colorspace
        target_nodes = []
        for m in src_mats:
            nt = m.node_tree
            node = nt.nodes.new("ShaderNodeTexImage")
            node.image = img
            node.select = True
            nt.nodes.active = node
            target_nodes.append((nt, node))

        bpy.ops.object.select_all(action="DESELECT")
        for o in objs:
            o.select_set(True)
        bpy.context.view_layer.objects.active = objs[0]

        if bake_type == "DIFFUSE":
            bpy.context.scene.render.bake.use_pass_direct = False
            bpy.context.scene.render.bake.use_pass_indirect = False
            bpy.context.scene.render.bake.use_pass_color = True
            bpy.ops.object.bake(type="DIFFUSE")
        elif bake_type == "NORMAL":
            bpy.context.scene.render.bake.normal_space = "TANGENT"
            bpy.context.scene.render.bake.normal_r = "POS_X"
            bpy.context.scene.render.bake.normal_g = "POS_Y"
            bpy.context.scene.render.bake.normal_b = "POS_Z"
            bpy.ops.object.bake(type="NORMAL")
        elif bake_type == "EMIT":
            bpy.ops.object.bake(type="EMIT")

        img.filepath_raw = str(out_path)
        img.file_format = "PNG"
        img.save()
        for nt, node in target_nodes:
            nt.nodes.remove(node)
        bpy.data.images.remove(img)

    # Pass 1: Albedo (DIFFUSE color-only)
    _run_bake_pass("DIFFUSE", f"{slug}_alb_bake", alb_path, "sRGB")

    # Pass 2: Normal (Tangent +X +Y +Z OpenGL)
    _run_bake_pass("NORMAL", f"{slug}_nrm_bake", nrm_path, "Non-Color")

    # Pass 3: Packed ORM via EMIT (R=AO, G=Roughness, B=Metallic)
    saved_links = []
    for m in src_mats:
        nt = m.node_tree
        out = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL")
        comb = nt.nodes.get("ORM_BAKE_COMBINE")
        bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
        emit = nt.nodes.new("ShaderNodeEmission")
        nt.links.new(comb.outputs["Color"], emit.inputs["Color"])
        nt.links.new(emit.outputs["Emission"], out.inputs["Surface"])
        saved_links.append((nt, out, bsdf, emit))

    _run_bake_pass("EMIT", f"{slug}_orm_bake", orm_path, "Non-Color")

    for nt, out, bsdf, emit in saved_links:
        nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
        nt.nodes.remove(emit)

    return alb_path, orm_path, nrm_path


def _assign_baked_material(
    objs: List[bpy.types.Object],
    slug: str,
    alb_path: Path,
    orm_path: Path,
    nrm_path: Path,
) -> bpy.types.Material:
    """Replace multi-slot source materials with 1 clean baked PBR material on BakeUV."""
    mat = bpy.data.materials.new(name=f"{slug}_mat")
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    t_alb = nt.nodes.new("ShaderNodeTexImage")
    t_alb.image = _load_image(alb_path, "sRGB")
    nt.links.new(t_alb.outputs["Color"], bsdf.inputs["Base Color"])

    t_orm = nt.nodes.new("ShaderNodeTexImage")
    t_orm.image = _load_image(orm_path, "Non-Color")
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(t_orm.outputs["Color"], sep.inputs["Color"])
    nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
    nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])

    # glTF 2.0 Occlusion hook so ORM R-channel packs into glTF occlusionTexture
    gltf_grp = bpy.data.node_groups.get("glTF Material Output")
    if gltf_grp is None:
        gltf_grp = bpy.data.node_groups.new("glTF Material Output", "ShaderNodeTree")
        gltf_grp.interface.new_socket(name="Occlusion", in_out="INPUT", socket_type="NodeSocketFloat")
    gltf_node = nt.nodes.new("ShaderNodeGroup")
    gltf_node.node_tree = gltf_grp
    nt.links.new(sep.outputs["Red"], gltf_node.inputs["Occlusion"])

    t_nrm = nt.nodes.new("ShaderNodeTexImage")
    t_nrm.image = _load_image(nrm_path, "Non-Color")
    nrm_node = nt.nodes.new("ShaderNodeNormalMap")
    nrm_node.inputs["Strength"].default_value = 0.45
    nt.links.new(t_nrm.outputs["Color"], nrm_node.inputs["Color"])
    nt.links.new(nrm_node.outputs["Normal"], bsdf.inputs["Normal"])

    for o in objs:
        # Remove original UVMap so BakeUV becomes the sole UV channel exported to glTF
        if "UVMap" in o.data.uv_layers and "BakeUV" in o.data.uv_layers:
            o.data.uv_layers.remove(o.data.uv_layers["UVMap"])
            o.data.uv_layers["BakeUV"].name = "UVMap"
            o.data.uv_layers.active = o.data.uv_layers["UVMap"]
        o.data.materials.clear()
        o.data.materials.append(mat)

    return mat


def _export_glb(objs: List[bpy.types.Object], out_path: Path) -> Dict[str, object]:
    out_path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    tri_count = 0
    for o in objs:
        o.select_set(True)
        if o.type == "MESH":
            o.data.calc_loop_triangles()
            tri_count += len(o.data.loop_triangles)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.export_scene.gltf(
        filepath=str(out_path),
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=True,
        export_texcoords=True,
        export_normals=True,
        export_tangents=True,
        export_materials="EXPORT",
    )
    # Compute world bounding box
    mins = Vector((1e9, 1e9, 1e9))
    maxs = Vector((-1e9, -1e9, -1e9))
    for o in objs:
        if o.type == "MESH":
            for corner in o.bound_box:
                wc = o.matrix_world @ Vector(corner)
                mins.x, mins.y, mins.z = min(mins.x, wc.x), min(mins.y, wc.y), min(mins.z, wc.z)
                maxs.x, maxs.y, maxs.z = max(maxs.x, wc.x), max(maxs.y, wc.y), max(maxs.z, wc.z)
    dims = maxs - mins
    bpy.ops.object.select_all(action="DESELECT")
    return {
        "file": str(out_path.relative_to(REPO_ROOT)),
        "tri_count": tri_count,
        "uv_layers": 1,
        "dimensions_m": [round(dims.x, 3), round(dims.y, 3), round(dims.z, 3)],
    }


def build_all(bake_size: int = 2048, only: Optional[str] = None) -> None:
    OUT_ROOT.mkdir(parents=True, exist_ok=True)
    manifest_path = OUT_ROOT / "asset_manifest.json"
    if only and manifest_path.exists():
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    else:
        manifest = {
            "asset_pack": "tachanka",
            "wheel_radius_m": WHEEL_RADIUS,
            "sockets_godot": {
                "LeftWheelSocket": [-WHEEL_TRACK_X, AXLE_Z, -AXLE_Y],
                "RightWheelSocket": [WHEEL_TRACK_X, AXLE_Z, -AXLE_Y],
                "TurretMountSocket": [TURRET_SOCKET[0], TURRET_SOCKET[2], -TURRET_SOCKET[1]],
                "TurretHeadPivot": [0.0, TURRET_HEAD_PIVOT_Z, 0.0],
                "TurretMuzzleLocal": [0.0, 0.02, -TURRET_MUZZLE_LOCAL_Y],
            },
            "parts": {},
        }

    # 1. Build, bake, and export Wheel
    if only in (None, "wheel"):
        _clear_scene()
        mats = _build_material_library()
        w_col, w_parts = build_wheel(mats)
        w_mesh = _join_objects(w_parts, "TachankaWheel", w_col)
        alb, orm, nrm = _bake_assembly_maps([w_mesh], "tachanka_wheel", tex_size=bake_size)
        _assign_baked_material([w_mesh], "tachanka_wheel", alb, orm, nrm)
        manifest["parts"]["wheel"] = _export_glb([w_mesh], OUT_ROOT / "tachanka_wheel.glb")
        manifest["parts"]["wheel"]["collision_hint"] = "CylinderShape3D(radius=0.42, height=0.10)"
        print("Exported wheel:", manifest["parts"]["wheel"])

    # 2. Build, bake, and export Cart
    if only in (None, "cart"):
        _clear_scene()
        mats = _build_material_library()
        c_col, c_parts = build_cart(mats)
        c_mesh = _join_objects(c_parts, "TachankaCart", c_col)
        alb, orm, nrm = _bake_assembly_maps([c_mesh], "tachanka_cart", tex_size=bake_size)
        _assign_baked_material([c_mesh], "tachanka_cart", alb, orm, nrm)
        manifest["parts"]["cart"] = _export_glb([c_mesh], OUT_ROOT / "tachanka_cart.glb")
        manifest["parts"]["cart"]["collision_hint"] = "CompoundBoxShape3D"
        print("Exported cart:", manifest["parts"]["cart"])

    # 3. Build, bake, and export Turret (keep TurretBase + TurretHead separate!)
    if only in (None, "turret"):
        _clear_scene()
        mats = _build_material_library()
        t_col, base_parts, head_parts = build_turret(mats)
        t_base = _join_objects(base_parts, "TurretBase", t_col, origin_world=(0.0, 0.0, 0.0))
        t_head = _join_objects(head_parts, "TurretHead", t_col, origin_world=(0.0, 0.0, 0.0))
        t_head.parent = t_base
        t_head.location = Vector((0.0, 0.0, TURRET_HEAD_PIVOT_Z))
        alb, orm, nrm = _bake_assembly_maps([t_base, t_head], "tachanka_turret", tex_size=bake_size)
        _assign_baked_material([t_base, t_head], "tachanka_turret", alb, orm, nrm)
        manifest["parts"]["turret"] = _export_glb([t_base, t_head], OUT_ROOT / "tachanka_turret.glb")
        manifest["parts"]["turret"]["collision_hint"] = "ConvexPolygonShape3D"
        print("Exported turret:", manifest["parts"]["turret"])

    manifest_path.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(f"Manifest saved: {manifest_path}")


# ---------------------------------------------------------------------------
# Multi-Angle Cycles QA Contact Sheet Renderer (loads ACTUAL exported GLBs)
# ---------------------------------------------------------------------------

def render_qa_sheet(output_path: Path, samples: int = 32, tile_size: int = 512) -> None:
    import numpy as np

    _clear_scene()
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = True
    scene.render.resolution_x = tile_size
    scene.render.resolution_y = tile_size
    scene.render.resolution_percentage = 100
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"

    # Studio environment + 3-point warm/cool lighting
    world = bpy.data.worlds.new("QAWorld")
    scene.world = world
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (0.16, 0.165, 0.175, 1.0)
        bg.inputs["Strength"].default_value = 0.85

    # Matte studio ground plane at Z = 0
    bpy.ops.mesh.primitive_plane_add(size=14.0, location=(0.0, 0.0, 0.0))
    floor = bpy.context.active_object
    fmat = bpy.data.materials.new("QAFloor")
    fbsdf = fmat.node_tree.nodes.get("Principled BSDF")
    fbsdf.inputs["Base Color"].default_value = (0.14, 0.145, 0.15, 1.0)
    fbsdf.inputs["Roughness"].default_value = 0.88
    floor.data.materials.append(fmat)

    def _add_area(name: str, loc: Tuple[float, float, float], target: Tuple[float, float, float], energy: float, size: float, color: Tuple[float, float, float]) -> None:
        ldata = bpy.data.lights.new(name=name, type="AREA")
        ldata.energy = energy
        ldata.size = size
        ldata.color = color
        lobj = bpy.data.objects.new(name, ldata)
        lobj.location = Vector(loc)
        direction = Vector(target) - Vector(loc)
        lobj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
        scene.collection.objects.link(lobj)

    _add_area("KeyLight", (3.2, -2.6, 3.4), (0.0, 0.0, 0.8), energy=420.0, size=2.4, color=(1.0, 0.96, 0.90))
    _add_area("FillLight", (-3.5, -1.5, 2.2), (0.0, 0.0, 0.7), energy=150.0, size=3.2, color=(0.82, 0.90, 1.0))
    _add_area("RimLight", (-1.5, 3.8, 2.8), (0.0, 0.3, 0.9), energy=280.0, size=2.0, color=(1.0, 0.92, 0.80))

    # Import ACTUAL exported GLBs and assemble at exact socket coordinates
    def _import_glb(path: Path, loc: Tuple[float, float, float], rot_z: float = 0.0) -> None:
        before = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=str(path))
        added = [o for o in bpy.data.objects if o not in before]
        roots = [o for o in added if o.parent is None]
        for r in roots:
            r.location = Vector(loc)
            r.rotation_euler = Euler((0.0, 0.0, rot_z), "XYZ")

    _import_glb(OUT_ROOT / "tachanka_cart.glb", (0.0, 0.0, 0.0))
    _import_glb(OUT_ROOT / "tachanka_wheel.glb", (-WHEEL_TRACK_X, AXLE_Y, AXLE_Z))
    _import_glb(OUT_ROOT / "tachanka_wheel.glb", (WHEEL_TRACK_X, AXLE_Y, AXLE_Z), rot_z=math.pi)
    # Rotate turret 180 deg on cart so Maxim faces classic Tachanka rearward (+Y in Blender)
    _import_glb(OUT_ROOT / "tachanka_turret.glb", TURRET_SOCKET, rot_z=math.pi)

    # Save assembled .blend preview for user inspection
    bpy.ops.wm.save_as_mainfile(filepath=str(OUT_ROOT / "tachanka_assembled_preview.blend"))

    cam_data = bpy.data.cameras.new("QACam")
    cam_obj = bpy.data.objects.new("QACam", cam_data)
    scene.collection.objects.link(cam_obj)
    scene.camera = cam_obj

    views = [
        ("1. 3/4 Rear-Right (Hero)", (2.45, 2.15, 1.55), (0.0, -0.05, 0.85), 42.0, "PERSP"),
        ("2. 3/4 Front-Left", (-2.65, -2.55, 1.45), (0.0, -0.25, 0.78), 42.0, "PERSP"),
        ("3. Side Ortho", (-3.8, -0.25, 0.88), (0.0, -0.25, 0.88), 3.6, "ORTHO"),
        ("4. Close-Up: Maxim Turret", (0.92, 1.15, 1.56), (0.0, 0.48, 1.34), 52.0, "PERSP"),
        ("5. Close-Up: Wheel + Leaf Spring", (-1.38, 0.92, 0.68), (-0.52, 0.30, 0.46), 48.0, "PERSP"),
        ("6. Close-Up: Bed + Crate + Pintle", (0.98, 1.32, 1.45), (0.08, 0.42, 0.80), 46.0, "PERSP"),
    ]

    tiles: List[np.ndarray] = []
    tmp_tile = Path("/tmp/_tachanka_qa_tile.png")
    for label, loc, tgt, lens, ctype in views:
        cam_data.type = ctype
        if ctype == "ORTHO":
            cam_data.ortho_scale = lens
        else:
            cam_data.lens = lens
        cam_obj.location = Vector(loc)
        cam_obj.rotation_euler = (Vector(tgt) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = str(tmp_tile)
        bpy.ops.render.render(write_still=True)
        img = bpy.data.images.load(str(tmp_tile), check_existing=False)
        arr = np.array(img.pixels[:], dtype=np.float32).reshape((tile_size, tile_size, 4))
        bpy.data.images.remove(img)
        tiles.append(arr)

    # Stitch 2x3 grid in Blender bottom-up image coordinates (row 0 = bottom, row 1 = top)
    grid = np.zeros((tile_size * 2, tile_size * 3, 4), dtype=np.float32)
    for idx, arr in enumerate(tiles):
        col_i = idx % 3
        row_i = 1 - (idx // 3)
        grid[row_i * tile_size : (row_i + 1) * tile_size, col_i * tile_size : (col_i + 1) * tile_size] = arr
    out_img = bpy.data.images.new("QA_Sheet", width=tile_size * 3, height=tile_size * 2, alpha=False)
    out_img.pixels.foreach_set(grid.ravel())
    output_path.parent.mkdir(parents=True, exist_ok=True)
    out_img.filepath_raw = str(output_path)
    out_img.file_format = "PNG"
    out_img.save()
    bpy.data.images.remove(out_img)
    if tmp_tile.exists():
        tmp_tile.unlink()
    print(f"Saved 2x3 QA sheet: {output_path}")


def main() -> None:
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    parser = argparse.ArgumentParser(description="Build & bake modular Tachanka GLBs")
    parser.add_argument("--bake-size", type=int, default=2048)
    parser.add_argument("--only", type=str, choices=["wheel", "cart", "turret"], default=None)
    parser.add_argument("--render-qa", type=Path, default=None)
    parser.add_argument("--qa-only", action="store_true")
    parser.add_argument("--samples", type=int, default=48)
    args = parser.parse_args(argv)

    if not args.qa_only:
        build_all(bake_size=args.bake_size, only=args.only)
    if args.render_qa:
        render_qa_sheet(args.render_qa, samples=args.samples)


if __name__ == "__main__":
    main()
