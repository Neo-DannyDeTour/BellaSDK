"""Headless Blender generator for 2-piece sliding industrial drop ladder.

Produces `assets/models/drop_ladder/drop_ladder.glb` with two separate mesh
objects (`UpperSection` fixed, `LowerSection` sliding) plus `asset_manifest.json`.
Coordinate convention (Godot Y-up after glTF export):
- Origin (0, 0, 0): Top-center of back wall mount.
- Width along X: -0.275m .. +0.275m (0.55m total).
- Height along Godot Y (Blender Z): 0.0m down to -2.50m retracted (-4.50m extended).
- Depth along Godot +Z (Blender -Y): back wall at 0.0m, climb face toward +Z.
"""

import json
import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector


OUT_DIR = "assets/models/drop_ladder"
GLB_PATH = os.path.join(OUT_DIR, "drop_ladder.glb")
MANIFEST_PATH = os.path.join(OUT_DIR, "asset_manifest.json")
TEX_DIR = "assets/materials/weathered_galvanized_steel/textures"

# Shared dimensions (meters)
LADDER_WIDTH = 0.55
SECTION_HEIGHT = 2.50
RAIL_THICKNESS = 0.030
RAIL_DEPTH = 0.075
RUNG_RADIUS = 0.017
RUNG_SEGMENTS = 10
RUNG_COUNT = 8
TOP_MARGIN = 0.25
RUNG_STEP = 2.00 / (RUNG_COUNT - 1)  # 0.285714m -> aligns at exact 2.0m drop
UV_WORLD_SCALE = 2.0  # 2m x 2m PBR tile span

UPPER_Y_CENTER = -0.055  # Blender -Y -> Godot +Z = +0.055m
LOWER_Y_CENTER = -0.140  # Blender -Y -> Godot +Z = +0.140m (flush in front)


def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def create_material() -> bpy.types.Material:
    mat = bpy.data.materials.new(name="WeatheredGalvanizedSteel")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    albedo_path = os.path.abspath(
        os.path.join(TEX_DIR, "weathered_galvanized_steel_albedo.png")
    )
    normal_path = os.path.abspath(
        os.path.join(TEX_DIR, "weathered_galvanized_steel_normal.png")
    )
    orm_path = os.path.abspath(
        os.path.join(TEX_DIR, "weathered_galvanized_steel_orm.png")
    )

    if os.path.exists(albedo_path):
        tex_alb = nt.nodes.new("ShaderNodeTexImage")
        tex_alb.image = bpy.data.images.load(albedo_path)
        tex_alb.image.colorspace_settings.name = "sRGB"
        nt.links.new(tex_alb.outputs["Color"], bsdf.inputs["Base Color"])

    if os.path.exists(orm_path):
        tex_orm = nt.nodes.new("ShaderNodeTexImage")
        tex_orm.image = bpy.data.images.load(orm_path)
        tex_orm.image.colorspace_settings.name = "Non-Color"
        sep = nt.nodes.new("ShaderNodeSeparateColor")
        nt.links.new(tex_orm.outputs["Color"], sep.inputs["Color"])
        nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
        nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])

    if os.path.exists(normal_path):
        tex_nrm = nt.nodes.new("ShaderNodeTexImage")
        tex_nrm.image = bpy.data.images.load(normal_path)
        tex_nrm.image.colorspace_settings.name = "Non-Color"
        nrm_map = nt.nodes.new("ShaderNodeNormalMap")
        nrm_map.inputs["Strength"].default_value = 0.85
        nt.links.new(tex_nrm.outputs["Color"], nrm_map.inputs["Color"])
        nt.links.new(nrm_map.outputs["Normal"], bsdf.inputs["Normal"])

    return mat


def add_beveled_box(
    bm: bmesh.types.BMesh,
    center: Vector,
    size: Vector,
    bevel_width: float = 0.004,
) -> None:
    mat = Matrix.Translation(center) @ Matrix.Diagonal(
        (size.x, size.y, size.z, 1.0)
    )
    ret = bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
    verts = ret["verts"]
    edges = list({e for v in verts for e in v.link_edges})
    if bevel_width > 0.0:
        bmesh.ops.bevel(
            bm,
            geom=edges,
            offset=bevel_width,
            segments=1,
            affect="EDGES",
            clamp_overlap=True,
        )


def add_rung(
    bm: bmesh.types.BMesh,
    z_height: float,
    y_center: float,
    span_x: float,
) -> None:
    rot = Matrix.Rotation(math.pi * 0.5, 4, "Y")
    trans = Matrix.Translation((0.0, y_center, z_height))
    bmesh.ops.create_cone(
        bm,
        cap_ends=False,
        cap_tris=False,
        segments=RUNG_SEGMENTS,
        radius1=RUNG_RADIUS,
        radius2=RUNG_RADIUS,
        depth=span_x,
        matrix=trans @ rot,
    )


def apply_box_uvs(bm: bmesh.types.BMesh, scale: float = UV_WORLD_SCALE) -> None:
    uv_layer = bm.loops.layers.uv.verify()
    for face in bm.faces:
        n = face.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in face.loops:
            co = loop.vert.co
            if ax >= ay and ax >= az:
                u, v = co.y / scale, co.z / scale
            elif ay >= ax and ay >= az:
                u, v = co.x / scale, co.z / scale
            else:
                u, v = co.x / scale, co.y / scale
            loop[uv_layer].uv = (u, v)


def finalize_mesh(
    name: str, bm: bmesh.types.BMesh, mat: bpy.types.Material
) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    apply_box_uvs(bm)

    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()

    # Smooth rungs/bevels cleanly via angle-based sharp edges
    for poly in mesh.polygons:
        poly.use_smooth = True

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(mat)
    return obj


def build_upper_section(mat: bpy.types.Material) -> bpy.types.Object:
    bm = bmesh.new()
    rail_x = (LADDER_WIDTH - RAIL_THICKNESS) * 0.5
    inner_span = LADDER_WIDTH - RAIL_THICKNESS * 1.4

    # Left & right vertical steel rails (top Z=0.0 to bottom Z=-2.50)
    for side in (-1.0, 1.0):
        add_beveled_box(
            bm,
            Vector((side * rail_x, UPPER_Y_CENTER, -SECTION_HEIGHT * 0.5)),
            Vector((RAIL_THICKNESS, RAIL_DEPTH, SECTION_HEIGHT)),
            bevel_width=0.004,
        )

        # Wall-mount standoff brackets at top & bottom (connects to wall at Y=0)
        for z_br in (-0.14, -2.36):
            add_beveled_box(
                bm,
                Vector((side * rail_x, -0.025, z_br)),
                Vector((RAIL_THICKNESS * 1.15, 0.050, 0.080)),
                bevel_width=0.003,
            )
            # Wall flange plate flush at Y=0
            add_beveled_box(
                bm,
                Vector((side * rail_x, -0.006, z_br)),
                Vector((0.075, 0.012, 0.110)),
                bevel_width=0.002,
            )

        # Slide guide U-collars near bottom of upper section embracing lower rail
        for z_g in (-2.08, -2.42):
            # Outer side cheek
            add_beveled_box(
                bm,
                Vector(
                    (
                        side * (LADDER_WIDTH * 0.5 + 0.009),
                        (UPPER_Y_CENTER + LOWER_Y_CENTER) * 0.5,
                        z_g,
                    )
                ),
                Vector((0.014, 0.175, 0.065)),
                bevel_width=0.002,
            )
            # Front retainer strap across lower rail front face
            add_beveled_box(
                bm,
                Vector((side * rail_x, LOWER_Y_CENTER - RAIL_DEPTH * 0.5 - 0.008, z_g)),
                Vector((RAIL_THICKNESS + 0.026, 0.012, 0.065)),
                bevel_width=0.002,
            )

    # 8 cylindrical rungs
    for i in range(RUNG_COUNT):
        z_r = -TOP_MARGIN - i * RUNG_STEP
        add_rung(bm, z_r, UPPER_Y_CENTER, inner_span)

    return finalize_mesh("UpperSection", bm, mat)


def build_lower_section(mat: bpy.types.Material) -> bpy.types.Object:
    bm = bmesh.new()
    rail_x = (LADDER_WIDTH - RAIL_THICKNESS) * 0.5
    inner_span = LADDER_WIDTH - RAIL_THICKNESS * 1.4

    # Left & right sliding steel rails
    for side in (-1.0, 1.0):
        add_beveled_box(
            bm,
            Vector((side * rail_x, LOWER_Y_CENTER, -SECTION_HEIGHT * 0.5)),
            Vector((RAIL_THICKNESS, RAIL_DEPTH, SECTION_HEIGHT)),
            bevel_width=0.004,
        )

        # Top stop-hook lugs (engage UpperSection guide collar at max drop)
        add_beveled_box(
            bm,
            Vector((side * rail_x, UPPER_Y_CENTER - 0.042, -0.045)),
            Vector((RAIL_THICKNESS * 1.25, 0.028, 0.055)),
            bevel_width=0.002,
        )

        # Bottom heavy foot cap
        add_beveled_box(
            bm,
            Vector((side * rail_x, LOWER_Y_CENTER, -SECTION_HEIGHT + 0.012)),
            Vector((RAIL_THICKNESS + 0.010, RAIL_DEPTH + 0.010, 0.024)),
            bevel_width=0.003,
        )

    # 8 cylindrical rungs aligned with upper rungs at retracted & 2.0m extended
    for i in range(RUNG_COUNT):
        z_r = -TOP_MARGIN - i * RUNG_STEP
        add_rung(bm, z_r, LOWER_Y_CENTER, inner_span)

    return finalize_mesh("LowerSection", bm, mat)


def export_glb_and_manifest(objs: list[bpy.types.Object]) -> None:
    os.makedirs(OUT_DIR, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objs:
        obj.select_set(True)

    bpy.ops.export_scene.gltf(
        filepath=os.path.abspath(GLB_PATH),
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=True,
        export_normals=True,
        export_tangents=True,
        export_texcoords=True,
        export_materials="EXPORT",
    )

    total_tris = 0
    uv_layers = 0
    min_co = Vector((1e9, 1e9, 1e9))
    max_co = Vector((-1e9, -1e9, -1e9))

    for obj in objs:
        mesh = obj.data
        mesh.calc_loop_triangles()
        total_tris += len(mesh.loop_triangles)
        uv_layers = max(uv_layers, len(mesh.uv_layers))
        for v in mesh.vertices:
            w = obj.matrix_world @ v.co
            min_co.x = min(min_co.x, w.x)
            min_co.y = min(min_co.y, w.y)
            min_co.z = min(min_co.z, w.z)
            max_co.x = max(max_co.x, w.x)
            max_co.y = max(max_co.y, w.y)
            max_co.z = max(max_co.z, w.z)

    dims = max_co - min_co
    manifest = {
        "slug": "drop_ladder",
        "source": "procedural_bpy",
        "submeshes": [o.name for o in objs],
        "tri_count": total_tris,
        "uv_layers": uv_layers,
        "dimensions_m": {
            "x_width": round(dims.x, 4),
            "y_height_retracted": round(dims.z, 4),
            "y_height_extended": round(dims.z + 2.0, 4),
            "z_depth": round(dims.y, 4),
        },
        "slide_drop_m": 2.0,
        "material_tres": "res://assets/materials/weathered_galvanized_steel/weathered_galvanized_steel.tres",
        "collision_hint": "BoxShape3D",
        "render_layer": 3,
        "physics_layer": 1,
    }
    with open(MANIFEST_PATH, "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)
    print(f"Exported {GLB_PATH} ({total_tris} tris) and {MANIFEST_PATH}")


def main() -> None:
    clear_scene()
    mat = create_material()
    upper = build_upper_section(mat)
    lower = build_lower_section(mat)
    export_glb_and_manifest([upper, lower])


if __name__ == "__main__":
    main()
