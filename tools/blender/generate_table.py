"""Headless Blender generator for industrial workbench/table."""

import os
import sys
import bpy
import bmesh
from mathutils import Vector


def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_material(
    name: str,
    base_color: tuple[float, float, float, float],
    roughness: float,
    metallic: float,
) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = base_color
        bsdf.inputs["Roughness"].default_value = roughness
        bsdf.inputs["Metallic"].default_value = metallic
    return mat


def add_box(
    bm: bmesh.types.BMesh,
    size: tuple[float, float, float],
    center: tuple[float, float, float],
    mat_idx: int,
) -> None:
    ret = bmesh.ops.create_cube(bm, size=1.0)
    verts = ret["verts"]
    bmesh.ops.scale(bm, vec=Vector(size), verts=verts)
    bmesh.ops.translate(bm, vec=Vector(center), verts=verts)
    vert_set = set(verts)
    for face in bm.faces:
        if all(v in vert_set for v in face.verts):
            face.material_index = mat_idx


def bake_vertex_ao(bm: bmesh.types.BMesh, top_z_bottom: float) -> None:
    color_layer = bm.loops.layers.color.new("Col")
    for face in bm.faces:
        for loop in face.loops:
            v = loop.vert
            dist_under_top = abs(v.co.z - top_z_bottom)
            ao = 1.0
            if dist_under_top < 0.08:
                ao = 0.55 + (dist_under_top / 0.08) * 0.45
            elif v.co.z < 0.08:
                ao = 0.65 + (v.co.z / 0.08) * 0.35
            loop[color_layer] = (ao, ao, ao, 1.0)


def build_table(output_path: str) -> None:
    clear_scene()
    os.makedirs(os.path.dirname(os.path.abspath(output_path)), exist_ok=True)

    # Spec dimensions (Blender: X=Width, Y=Depth, Z=Height -> GLTF exports Y-up)
    w, d, h = 1.40, 0.75, 0.80
    top_t = 0.04
    overhang = 0.06
    leg_w = 0.035
    bar_w = 0.020
    bar_gap = 0.030

    mat_wood = make_material("Mat_WoodTop", (0.22, 0.17, 0.13, 1.0), 0.85, 0.0)
    mat_metal = make_material("Mat_MetalFrame", (0.18, 0.19, 0.20, 1.0), 0.55, 0.85)

    mesh = bpy.data.meshes.new("IndustrialTableMesh")
    obj = bpy.data.objects.new("IndustrialTableMesh", mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(mat_wood)
    obj.data.materials.append(mat_metal)

    bm = bmesh.new()

    # 1. Plank Top (Mat 0)
    top_z = h - (top_t * 0.5)
    add_box(bm, (w, d, top_t), (0.0, 0.0, top_z), 0)

    # 2. Four Square Tubular Legs (Mat 1)
    leg_h = h - top_t
    leg_z = leg_h * 0.5
    lx = (w * 0.5) - overhang - (leg_w * 0.5)
    ly = (d * 0.5) - overhang - (leg_w * 0.5)

    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            add_box(bm, (leg_w, leg_w, leg_h), (sx * lx, sy * ly, leg_z), 1)

    # 3. Dual-Bar Inset Horizontal Apron (Mat 1)
    span_x = (lx * 2.0) - leg_w
    span_y = (ly * 2.0) - leg_w
    upper_bar_z = h - top_t - (bar_w * 0.5) - 0.015
    lower_bar_z = upper_bar_z - bar_w - bar_gap

    for bz in (upper_bar_z, lower_bar_z):
        for sy in (-1.0, 1.0):
            add_box(bm, (span_x, bar_w, bar_w), (0.0, sy * ly, bz), 1)
        for sx in (-1.0, 1.0):
            add_box(bm, (bar_w, span_y, bar_w), (sx * lx, 0.0, bz), 1)

    # Vertical struts between dual bars
    strut_z = (upper_bar_z + lower_bar_z) * 0.5
    for sx in (-0.35, 0.0, 0.35):
        for sy in (-1.0, 1.0):
            add_box(bm, (bar_w, bar_w, bar_gap), (sx, sy * ly, strut_z), 1)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bake_vertex_ao(bm, h - top_t)
    bm.to_mesh(mesh)
    bm.free()

    # Cube projection UV unwrap (1.0m = 1.0 UV unit for 1m x 1m seamless wood)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.cube_project(cube_size=1.0)
    bpy.ops.object.mode_set(mode="OBJECT")

    export_kwargs = dict(
        filepath=output_path,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=True,
    )
    # Support both Blender 4.2+/5.x (export_vertex_color) and older Blender (export_colors)
    rna_props = bpy.ops.export_scene.gltf.get_rna_type().properties
    if "export_vertex_color" in rna_props:
        export_kwargs["export_vertex_color"] = "ACTIVE"
    elif "export_colors" in rna_props:
        export_kwargs["export_colors"] = True

    bpy.ops.export_scene.gltf(**export_kwargs)
    print(f"[generate_table] Exported {output_path} ({len(mesh.polygons)} polys)")


if __name__ == "__main__":
    argv = sys.argv
    out_file = "assets/models/industrial_table/industrial_table.glb"
    if "--" in argv:
        args = argv[argv.index("--") + 1 :]
        if args:
            out_file = args[0]
    build_table(out_file)
