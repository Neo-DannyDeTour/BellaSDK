#!/usr/bin/env python3
"""Shared procedural hard-surface helpers & multi-material 2K ORM baker for props."""

from __future__ import annotations

import math
from pathlib import Path
from typing import Iterable

import bmesh
import bpy
import numpy as np


def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def set_smooth(obj: bpy.types.Object) -> None:
    mesh = obj.data
    if isinstance(mesh, bpy.types.Mesh):
        mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))
        mesh.update()


def count_tris(obj: bpy.types.Object) -> int:
    return sum(max(0, len(p.vertices) - 2) for p in obj.data.polygons)


def add_bevel(obj: bpy.types.Object, width: float = 0.004, segments: int = 2, angle_deg: float = 34.0) -> None:
    bev = obj.modifiers.new(name="Bevel", type="BEVEL")
    bev.width = width
    bev.segments = segments
    bev.limit_method = "ANGLE"
    bev.angle_limit = math.radians(angle_deg)
    bev.harden_normals = False
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.modifier_apply(modifier=bev.name)
    set_smooth(obj)


def make_box(
    name: str,
    size: tuple[float, float, float],
    loc: tuple[float, float, float],
    mat: bpy.types.Material,
    bevel: float = 0.004,
    rot: tuple[float, float, float] = (0.0, 0.0, 0.0),
) -> bpy.types.Object:
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = size
    obj.rotation_euler = rot
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    if bevel > 0.0:
        add_bevel(obj, width=bevel, segments=2)
    else:
        set_smooth(obj)
    obj.data.materials.append(mat)
    return obj


def make_cyl(
    name: str,
    radius: float,
    depth: float,
    verts: int,
    loc: tuple[float, float, float],
    mat: bpy.types.Material,
    rot: tuple[float, float, float] = (0.0, 0.0, 0.0),
    bevel: float = 0.0,
) -> bpy.types.Object:
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=radius, depth=depth, location=loc)
    obj = bpy.context.active_object
    obj.name = name
    obj.data.name = name
    obj.rotation_euler = rot
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    if bevel > 0.0:
        add_bevel(obj, width=bevel, segments=1)
    else:
        set_smooth(obj)
    obj.data.materials.append(mat)
    return obj


def make_hex_bolt(
    name: str,
    radius: float,
    height: float,
    loc: tuple[float, float, float],
    mat: bpy.types.Material,
    rot: tuple[float, float, float] = (0.0, 0.0, 0.0),
) -> bpy.types.Object:
    return make_cyl(name, radius, height, 6, loc, mat, rot=rot, bevel=radius * 0.14)


def make_lathe(
    name: str,
    profile: list[tuple[float, float]],
    segs: int,
    mat: bpy.types.Material,
    axis: str = "Z",
    loc: tuple[float, float, float] = (0.0, 0.0, 0.0),
    close_ends: bool = False,
) -> bpy.types.Object:
    """Lathe a list of (radius, axial_pos) pairs around Z or Y axis."""
    bm = bmesh.new()
    rings = []
    for r, p in profile:
        ring = []
        for i in range(segs):
            a = 2.0 * math.pi * i / segs
            ca, sa = math.cos(a) * r, math.sin(a) * r
            if axis == "Y":
                ring.append(bm.verts.new((ca, p, sa)))
            else:
                ring.append(bm.verts.new((ca, sa, p)))
        rings.append(ring)
    for k in range(len(rings) - 1):
        r0 = rings[k]
        r1 = rings[k + 1]
        for i in range(segs):
            j = (i + 1) % segs
            bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
    if close_ends:
        bm.faces.new(list(reversed(rings[0])))
        bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.location = loc
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    set_smooth(obj)
    obj.data.materials.append(mat)
    return obj


def _build_metal_shader(
    name: str,
    col_dark: tuple[float, float, float, float],
    col_mid: tuple[float, float, float, float],
    col_edge: tuple[float, float, float, float],
    rough_min: float,
    rough_max: float,
    metallic: float,
    noise_scale: float = 12.0,
    bump_strength: float = 0.18,
    ao_dist: float = 0.08,
    point_edge: bool = True,
) -> bpy.types.Material:
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    texcoord = nt.nodes.new("ShaderNodeTexCoord")
    ao = nt.nodes.new("ShaderNodeAmbientOcclusion")
    ao.samples = 8
    ao.inputs["Distance"].default_value = ao_dist

    n_macro = nt.nodes.new("ShaderNodeTexNoise")
    n_macro.inputs["Scale"].default_value = noise_scale
    n_macro.inputs["Detail"].default_value = 6.0
    n_macro.inputs["Roughness"].default_value = 0.65
    nt.links.new(texcoord.outputs["Object"], n_macro.inputs["Vector"])

    n_micro = nt.nodes.new("ShaderNodeTexNoise")
    n_micro.inputs["Scale"].default_value = noise_scale * 7.5
    n_micro.inputs["Detail"].default_value = 8.0
    n_micro.inputs["Roughness"].default_value = 0.72
    nt.links.new(texcoord.outputs["Object"], n_micro.inputs["Vector"])

    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.28
    ramp.color_ramp.elements[0].color = col_dark
    ramp.color_ramp.elements[1].position = 0.78
    ramp.color_ramp.elements[1].color = col_mid
    nt.links.new(n_macro.outputs["Fac"], ramp.inputs["Fac"])

    base_out = ramp.outputs["Color"]
    if point_edge:
        geom = nt.nodes.new("ShaderNodeNewGeometry")
        pr = nt.nodes.new("ShaderNodeValToRGB")
        pr.color_ramp.elements[0].position = 0.50
        pr.color_ramp.elements[0].color = (0.0, 0.0, 0.0, 1.0)
        pr.color_ramp.elements[1].position = 0.57
        pr.color_ramp.elements[1].color = (1.0, 1.0, 1.0, 1.0)
        nt.links.new(geom.outputs["Pointiness"], pr.inputs["Fac"])
        mix_e = nt.nodes.new("ShaderNodeMix")
        mix_e.data_type = "RGBA"
        mix_e.inputs["B"].default_value = col_edge
        nt.links.new(pr.outputs["Color"], mix_e.inputs["Factor"])
        nt.links.new(base_out, mix_e.inputs["A"])
        base_out = mix_e.outputs["Result"]

    mix_ao = nt.nodes.new("ShaderNodeMix")
    mix_ao.data_type = "RGBA"
    mix_ao.blend_type = "MULTIPLY"
    mix_ao.inputs["Factor"].default_value = 0.55
    nt.links.new(base_out, mix_ao.inputs["A"])
    nt.links.new(ao.outputs["Color"], mix_ao.inputs["B"])
    nt.links.new(mix_ao.outputs["Result"], bsdf.inputs["Base Color"])

    rmap = nt.nodes.new("ShaderNodeMapRange")
    rmap.inputs["From Min"].default_value = 0.2
    rmap.inputs["From Max"].default_value = 0.8
    rmap.inputs["To Min"].default_value = rough_min
    rmap.inputs["To Max"].default_value = rough_max
    nt.links.new(n_micro.outputs["Fac"], rmap.inputs["Value"])
    nt.links.new(rmap.outputs["Result"], bsdf.inputs["Roughness"])

    bsdf.inputs["Metallic"].default_value = metallic

    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = bump_strength
    bump.inputs["Distance"].default_value = 0.0025
    nt.links.new(n_micro.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def make_cast_steel_mat(name: str = "Mat_CastSteel") -> bpy.types.Material:
    return _build_metal_shader(
        name,
        col_dark=(0.14, 0.145, 0.15, 1.0),
        col_mid=(0.24, 0.245, 0.24, 1.0),
        col_edge=(0.50, 0.50, 0.52, 1.0),
        rough_min=0.40,
        rough_max=0.66,
        metallic=0.80,
        noise_scale=9.0,
        bump_strength=0.20,
    )


def make_dark_gunmetal_mat(name: str = "Mat_DarkGunmetal") -> bpy.types.Material:
    return _build_metal_shader(
        name,
        col_dark=(0.08, 0.085, 0.09, 1.0),
        col_mid=(0.16, 0.165, 0.175, 1.0),
        col_edge=(0.38, 0.39, 0.41, 1.0),
        rough_min=0.34,
        rough_max=0.58,
        metallic=0.86,
        noise_scale=14.0,
        bump_strength=0.16,
    )


def make_tarnished_brass_mat(name: str = "Mat_TarnishedBrass") -> bpy.types.Material:
    return _build_metal_shader(
        name,
        col_dark=(0.38, 0.29, 0.15, 1.0),
        col_mid=(0.66, 0.53, 0.29, 1.0),
        col_edge=(0.82, 0.70, 0.44, 1.0),
        rough_min=0.26,
        rough_max=0.48,
        metallic=0.92,
        noise_scale=13.0,
        bump_strength=0.15,
    )


def make_knurled_grip_mat(name: str = "Mat_KnurledGrip") -> bpy.types.Material:
    return _build_metal_shader(
        name,
        col_dark=(0.07, 0.07, 0.075, 1.0),
        col_mid=(0.13, 0.13, 0.14, 1.0),
        col_edge=(0.24, 0.24, 0.25, 1.0),
        rough_min=0.62,
        rough_max=0.82,
        metallic=0.18,
        noise_scale=48.0,
        bump_strength=0.32,
        point_edge=False,
    )


def join_with_pivot(parts: list[bpy.types.Object], name: str, pivot: tuple[float, float, float]) -> bpy.types.Object:
    """Join parts into one mesh and place its object origin cleanly at `pivot`."""
    bpy.ops.object.select_all(action="DESELECT")
    for p in parts:
        p.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    obj = bpy.context.active_object
    obj.name = name
    obj.data.name = name
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

    # Shift mesh vertices so origin sits exactly at `pivot`
    saved_cursor = bpy.context.scene.cursor.location.copy()
    bpy.context.scene.cursor.location = pivot
    bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
    bpy.context.scene.cursor.location = saved_cursor
    return obj


def smart_unwrap_multi(objs: Iterable[bpy.types.Object], margin: float = 0.006) -> None:
    """Unwrap multiple objects into ONE shared non-overlapping [0,1] UV atlas."""
    obj_list = list(objs)
    bpy.ops.object.select_all(action="DESELECT")
    for o in obj_list:
        o.select_set(True)
    bpy.context.view_layer.objects.active = obj_list[0]
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66.0), island_margin=0.012)
    bpy.ops.uv.pack_islands(margin=margin)
    bpy.ops.object.mode_set(mode="OBJECT")


def bake_shared_orm_atlas(
    objs: list[bpy.types.Object],
    tex_dir: Path,
    slug: str,
    size: int = 2048,
    samples: int = 12,
    normal_scale: float = 0.45,
) -> bpy.types.Material:
    """Bake Albedo + OpenGL +Y Normal + packed ORM across multiple joined objects into 1 material."""
    tex_dir.mkdir(parents=True, exist_ok=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = False

    # Collect unique materials on target objects
    mats: list[bpy.types.Material] = []
    seen = set()
    for o in objs:
        for m in o.data.materials:
            if m and m.name not in seen:
                mats.append(m)
                seen.add(m.name)

    def make_img(tag: str, cs: str, flt: bool = False) -> bpy.types.Image:
        img = bpy.data.images.new(f"{slug}_{tag}", width=size, height=size, alpha=False, float_buffer=flt)
        img.colorspace_settings.name = cs
        return img

    albedo_img = make_img("albedo", "sRGB", False)
    normal_img = make_img("normal", "Non-Color", False)
    ao_img = make_img("ao", "Non-Color", True)
    rough_img = make_img("rough", "Non-Color", True)
    metal_img = make_img("metal", "Non-Color", True)

    def attach(img: bpy.types.Image) -> list[bpy.types.Node]:
        nodes = []
        for m in mats:
            n = m.node_tree.nodes.new("ShaderNodeTexImage")
            n.image = img
            m.node_tree.nodes.active = n
            nodes.append(n)
        return nodes

    def detach(nodes: list[bpy.types.Node]) -> None:
        for m, n in zip(mats, nodes):
            m.node_tree.nodes.remove(n)

    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    scene.render.bake.margin = 10

    # 1. Albedo (EMIT Base Color directly so metallic surfaces aren't blacked out by DIFFUSE!)
    saved_alb = []
    emit_alb = []
    for m in mats:
        nt = m.node_tree
        out_n = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL")
        bsdf_n = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
        orig = out_n.inputs["Surface"].links[0].from_socket
        emit = nt.nodes.new("ShaderNodeEmission")
        col_in = bsdf_n.inputs["Base Color"]
        if col_in.is_linked:
            nt.links.new(col_in.links[0].from_socket, emit.inputs["Color"])
        else:
            emit.inputs["Color"].default_value = col_in.default_value
        nt.links.new(emit.outputs["Emission"], out_n.inputs["Surface"])
        saved_alb.append((m, out_n, orig))
        emit_alb.append(emit)

    ns = attach(albedo_img)
    bpy.ops.object.bake(type="EMIT")
    detach(ns)

    for (m, out_n, orig), emit in zip(saved_alb, emit_alb):
        m.node_tree.links.new(orig, out_n.inputs["Surface"])
        m.node_tree.nodes.remove(emit)

    # 2. Tangent Normal (OpenGL +Y)
    ns = attach(normal_img)
    scene.render.bake.normal_space = "TANGENT"
    bpy.ops.object.bake(type="NORMAL")
    detach(ns)

    # 3. AO
    ns = attach(ao_img)
    bpy.ops.object.bake(type="AO")
    detach(ns)

    # 4. Roughness
    ns = attach(rough_img)
    bpy.ops.object.bake(type="ROUGHNESS")
    detach(ns)

    # 5. Metallic via temporary EMIT reroute
    saved = []
    emits = []
    for m in mats:
        nt = m.node_tree
        out_n = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL")
        bsdf_n = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
        orig = out_n.inputs["Surface"].links[0].from_socket
        emit = nt.nodes.new("ShaderNodeEmission")
        met_in = bsdf_n.inputs["Metallic"]
        if met_in.is_linked:
            nt.links.new(met_in.links[0].from_socket, emit.inputs["Color"])
        else:
            v = float(met_in.default_value)
            emit.inputs["Color"].default_value = (v, v, v, 1.0)
        nt.links.new(emit.outputs["Emission"], out_n.inputs["Surface"])
        saved.append((m, out_n, orig))
        emits.append(emit)

    ns = attach(metal_img)
    bpy.ops.object.bake(type="EMIT")
    detach(ns)

    for (m, out_n, orig), emit in zip(saved, emits):
        m.node_tree.links.new(orig, out_n.inputs["Surface"])
        m.node_tree.nodes.remove(emit)

    albedo_path = tex_dir / f"{slug}_albedo.png"
    normal_path = tex_dir / f"{slug}_normal.png"
    orm_path = tex_dir / f"{slug}_orm.png"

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

    orm_img = make_img("orm", "Non-Color", False)
    orm_img.pixels[:] = orm.ravel().tolist()
    orm_img.filepath_raw = str(orm_path.resolve())
    orm_img.file_format = "PNG"
    orm_img.save()

    baked = bpy.data.materials.new(f"Mat_{slug}_Baked")
    baked.use_nodes = True
    nt = baked.node_tree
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
    nrm_node.inputs["Strength"].default_value = normal_scale
    nt.links.new(t_nrm.outputs["Color"], nrm_node.inputs["Color"])
    nt.links.new(nrm_node.outputs["Normal"], bsdf.inputs["Normal"])

    for o in objs:
        o.data.materials.clear()
        o.data.materials.append(baked)

    return baked
