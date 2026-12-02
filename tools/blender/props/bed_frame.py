import math
import random
import sys
from pathlib import Path

import bpy
import bmesh
from mathutils import Matrix, Vector

REPO_ROOT = Path(__file__).resolve().parents[3]
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from tools.blender.common.exporter import clean_scene, export_godot_glb

EXPORT_PATH = str(REPO_ROOT / "assets/models/bed_frame/bed_frame.glb")
MATERIAL_NAME = "bed_frame_rusted_steel"

LENGTH_Y = 1.95
WIDTH_X = 0.95
LEG_HEIGHT_Z = 0.45
DECK_Z = 0.36
RAIL_W = 0.045
RAIL_H = 0.050
SLAT_COUNT = 15
SLAT_W = 0.042
SLAT_H = 0.012
LEG_SIZE = 0.045
BEVEL_OFFSET = 0.004


def _add_box(bm: bmesh.types.BMesh, size: Vector, center: Vector, rot_x: float = 0.0) -> None:
    mat = Matrix.Translation(center) @ Matrix.Rotation(rot_x, 4, "X")
    mat = mat @ Matrix.Diagonal((size.x, size.y, size.z, 1.0))
    bmesh.ops.create_cube(bm, size=1.0, matrix=mat)


def build_bed_frame() -> bpy.types.Object:
    rng = random.Random(42)
    bm = bmesh.new()

    half_x = WIDTH_X * 0.5
    half_y = LENGTH_Y * 0.5
    rail_z = DECK_Z + RAIL_H * 0.5

    # Side rails (left/right) span between corner legs; center spine spans between end rails
    inner_l = LENGTH_Y - LEG_SIZE * 2.0
    for x_pos in (-half_x + RAIL_W * 0.5, half_x - RAIL_W * 0.5):
        _add_box(bm, Vector((RAIL_W, inner_l, RAIL_H)), Vector((x_pos, 0.0, rail_z)))
    spine_l = LENGTH_Y - RAIL_W * 2.0
    _add_box(bm, Vector((RAIL_W, spine_l, RAIL_H)), Vector((0.0, 0.0, rail_z)))

    # Head and foot end rails along X (span between corner legs)
    inner_w = WIDTH_X - LEG_SIZE * 2.0
    for y_pos in (-half_y + RAIL_W * 0.5, half_y - RAIL_W * 0.5):
        _add_box(bm, Vector((inner_w, RAIL_W, RAIL_H)), Vector((0.0, y_pos, rail_z)))

    # 15 flat cross-slats with subtle wear tilt
    slat_span_y = LENGTH_Y - RAIL_W * 2.4
    slat_step = slat_span_y / (SLAT_COUNT - 1)
    slat_start_y = -slat_span_y * 0.5
    slat_z = DECK_Z + RAIL_H + SLAT_H * 0.45
    slat_len_x = WIDTH_X - 0.012

    for i in range(SLAT_COUNT):
        y_pos = slat_start_y + i * slat_step
        sag_z = rng.uniform(-0.0025, 0.0025)
        tilt_x = rng.uniform(-0.015, 0.015)
        _add_box(bm, Vector((slat_len_x, SLAT_W, SLAT_H)), Vector((0.0, y_pos, slat_z + sag_z)), tilt_x)

    # 4 corner legs (Z=0 ground pivot) + foot pads + corner gussets
    leg_offset_x = half_x - LEG_SIZE * 0.5
    leg_offset_y = half_y - LEG_SIZE * 0.5
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            lx = sx * leg_offset_x
            ly = sy * leg_offset_y
            _add_box(bm, Vector((LEG_SIZE, LEG_SIZE, LEG_HEIGHT_Z)), Vector((lx, ly, LEG_HEIGHT_Z * 0.5)))
            _add_box(bm, Vector((LEG_SIZE + 0.014, LEG_SIZE + 0.014, 0.012)), Vector((lx, ly, 0.006)))
            # Corner gusset plate under deck
            gx = sx * (half_x - 0.065)
            gy = sy * (half_y - 0.065)
            _add_box(bm, Vector((0.09, 0.09, 0.012)), Vector((gx, gy, DECK_Z - 0.006)))

    # Chunky industrial chamfers (1 segment)
    bmesh.ops.bevel(
        bm,
        geom=list(bm.edges),
        offset=BEVEL_OFFSET,
        segments=1,
        affect="EDGES",
        clamp_overlap=True,
    )
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))

    mesh = bpy.data.meshes.new("BedFrameMesh")
    bm.to_mesh(mesh)
    bm.free()

    # Flat-faceted bevels avoid Blender 5.x auto-smooth API changes
    mesh.polygons.foreach_set("use_smooth", [False] * len(mesh.polygons))

    obj = bpy.data.objects.new("BedFrameMesh", mesh)
    bpy.context.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)

    mat = bpy.data.materials.new(name=MATERIAL_NAME)
    mat.use_nodes = True
    obj.data.materials.append(mat)

    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66.0), island_margin=0.02)
    bpy.ops.object.mode_set(mode="OBJECT")

    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    return obj


def main() -> None:
    clean_scene()
    build_bed_frame()
    export_godot_glb(EXPORT_PATH, export_animations=False)


if __name__ == "__main__":
    main()
