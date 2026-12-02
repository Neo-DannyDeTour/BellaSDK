"""Procedural weathered portrait painting frame for Godot 4."""

from __future__ import annotations

import math
import sys
from pathlib import Path
import bmesh
import bpy
from mathutils import Vector

_PROJECT_ROOT = Path(__file__).resolve().parents[2]
if str(_PROJECT_ROOT) not in sys.path:
    sys.path.insert(0, str(_PROJECT_ROOT))

from tools.blender.common.exporter import clean_scene, export_godot_glb

WIDTH_M: float = 0.68
HEIGHT_M: float = 0.90
DEPTH_M: float = 0.055
RAIL_WIDTH_M: float = 0.075
CANVAS_Y_M: float = -0.022
BEVEL_OFFSET_M: float = 0.0025
OUTPUT_GLB: str = "assets/models/painting_frame/painting_frame.glb"

# Molding cross-section: (inward_offset_from_outer_edge, depth_y_toward_front)
MOLDING_PROFILE: list[tuple[float, float]] = [
    (0.000, 0.000),
    (0.000, -0.044),
    (0.012, -0.055),
    (0.036, -0.055),
    (0.044, -0.042),
    (0.058, -0.038),
    (0.064, -0.028),
    (0.075, -0.028),
    (0.075, 0.000),
]


def _make_placeholder_material(
    name: str, rgba: tuple[float, float, float, float]
) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf is not None:
        bsdf.inputs["Base Color"].default_value = rgba
        bsdf.inputs["Roughness"].default_value = 0.78
    return mat


def _build_frame_mesh() -> bpy.types.Object:
    mesh = bpy.data.meshes.new("PaintingFrameMesh")
    obj = bpy.data.objects.new("PaintingFrame", mesh)
    bpy.context.collection.objects.link(obj)

    mat_wood = _make_placeholder_material("Frame_Wood", (0.11, 0.06, 0.03, 1.0))
    mat_canvas = _make_placeholder_material("Canvas_Art", (0.28, 0.24, 0.19, 1.0))
    mesh.materials.append(mat_wood)
    mesh.materials.append(mat_canvas)

    bm = bmesh.new()
    half_w = WIDTH_M * 0.5
    rings: list[list[bmesh.types.BMVert]] = [[], [], [], []]

    for r_in, y_pos in MOLDING_PROFILE:
        rings[0].append(bm.verts.new((-half_w + r_in, y_pos, r_in)))
        rings[1].append(bm.verts.new((half_w - r_in, y_pos, r_in)))
        rings[2].append(bm.verts.new((half_w - r_in, y_pos, HEIGHT_M - r_in)))
        rings[3].append(bm.verts.new((-half_w + r_in, y_pos, HEIGHT_M - r_in)))

    p_count = len(MOLDING_PROFILE)
    for c_idx in range(4):
        ring_a = rings[c_idx]
        ring_b = rings[(c_idx + 1) % 4]
        for p_idx in range(p_count):
            p_next = (p_idx + 1) % p_count
            face = bm.faces.new(
                (ring_a[p_idx], ring_b[p_idx], ring_b[p_next], ring_a[p_next])
            )
            face.material_index = 0

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    # Chunky bevel on frame edges for post-Soviet industrial gothic silhouette
    bevel_edges = [e for e in bm.edges if e.calc_face_angle(0.0) > math.radians(28.0)]
    bmesh.ops.bevel(
        bm,
        geom=bevel_edges,
        offset=BEVEL_OFFSET_M,
        offset_type="OFFSET",
        segments=2,
        profile=0.5,
        affect="EDGES",
        clamp_overlap=True,
    )

    # Recessed backer panel (closes rear cavity, Frame_Wood slot)
    back_inset = RAIL_WIDTH_M - 0.004
    b0 = bm.verts.new((-half_w + back_inset, 0.0, back_inset))
    b1 = bm.verts.new((half_w - back_inset, 0.0, back_inset))
    b2 = bm.verts.new((half_w - back_inset, 0.0, HEIGHT_M - back_inset))
    b3 = bm.verts.new((-half_w + back_inset, 0.0, HEIGHT_M - back_inset))
    back_face = bm.faces.new((b0, b3, b2, b1))
    back_face.material_index = 0

    # Recessed canvas quad facing -Y in Blender (+Z in Godot, Canvas_Art slot)
    cv_inset = RAIL_WIDTH_M - 0.002
    c0 = bm.verts.new((-half_w + cv_inset, CANVAS_Y_M, cv_inset))
    c1 = bm.verts.new((half_w - cv_inset, CANVAS_Y_M, cv_inset))
    c2 = bm.verts.new((half_w - cv_inset, CANVAS_Y_M, HEIGHT_M - cv_inset))
    c3 = bm.verts.new((-half_w + cv_inset, CANVAS_Y_M, HEIGHT_M - cv_inset))
    canvas_face = bm.faces.new((c0, c1, c2, c3))
    canvas_face.material_index = 1

    bm.to_mesh(mesh)
    bm.free()

    # Smart UV unwrap frame, then enforce exact [0..1] planar UVs on Canvas_Art
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66.0), island_margin=0.02)
    bpy.ops.object.mode_set(mode="OBJECT")

    uv_layer = mesh.uv_layers.active.data
    canvas_uvs = [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)]
    for poly in mesh.polygons:
        if poly.material_index == 1 and len(poly.loop_indices) == 4:
            for idx, loop_idx in enumerate(poly.loop_indices):
                uv_layer[loop_idx].uv = canvas_uvs[idx]

    for poly in mesh.polygons:
        poly.use_smooth = True

    obj.location = Vector((0.0, 0.0, 0.0))
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    return obj


def main() -> None:
    clean_scene()
    _build_frame_mesh()
    Path(OUTPUT_GLB).parent.mkdir(parents=True, exist_ok=True)
    export_godot_glb(OUTPUT_GLB, export_animations=False)


if __name__ == "__main__":
    main()
