"""Procedural 4-post automotive lift (AL4-12K) for Godot 4."""

import math
import sys
from pathlib import Path
import bmesh
import bpy
from mathutils import Vector

REPO_ROOT = Path(__file__).resolve().parents[3]
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from tools.blender.common.exporter import clean_scene, export_godot_glb

EXPORT_PATH = "assets/models/four_post_lift/four_post_lift.glb"

# Dimensions (meters), Z=0 floor, front wheel stops at -Y, ramps at +Y
POST_X = 1.42
POST_Y = 2.15
POST_H = 2.30
RUNWAY_X = 0.92
RUNWAY_LEN = 4.80
RUNWAY_W = 0.52
RUNWAY_H = 0.10
CARRIAGE_BASE_Z = 0.04
RAMP_HINGE_Y = RUNWAY_LEN * 0.5
RAMP_HINGE_Z = CARRIAGE_BASE_Z + RUNWAY_H
RAMP_LEN = 0.85


def make_material(
    name: str,
    color: tuple[float, float, float, float],
    metallic: float,
    roughness: float,
) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = color
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    return mat


def add_box(
    bm: bmesh.types.BMesh,
    size: tuple[float, float, float],
    center: tuple[float, float, float],
    mat_idx: int = 0,
) -> None:
    geom = bmesh.ops.create_cube(bm, size=1.0)
    verts = geom["verts"]
    sx, sy, sz = size
    cx, cy, cz = center
    for v in verts:
        v.co.x = v.co.x * sx + cx
        v.co.y = v.co.y * sy + cy
        v.co.z = v.co.z * sz + cz
    for f in bm.faces:
        if all(v in verts for v in f.verts):
            f.material_index = mat_idx


def add_cylinder(
    bm: bmesh.types.BMesh,
    radius: float,
    depth: float,
    center: tuple[float, float, float],
    segments: int = 12,
    axis: str = "Z",
    mat_idx: int = 0,
) -> None:
    geom = bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segments,
        radius1=radius,
        radius2=radius,
        depth=depth,
    )
    verts = geom["verts"]
    cx, cy, cz = center
    for v in verts:
        x, y, z = v.co.x, v.co.y, v.co.z
        if axis == "X":
            v.co = Vector((z + cx, y + cy, -x + cz))
        elif axis == "Y":
            v.co = Vector((x + cx, z + cy, -y + cz))
        else:
            v.co = Vector((x + cx, y + cy, z + cz))
    for f in bm.faces:
        if all(v in verts for v in f.verts):
            f.material_index = mat_idx


def finalize_mesh(
    name: str,
    bm: bmesh.types.BMesh,
    mats: list[bpy.types.Material],
    origin: tuple[float, float, float] = (0.0, 0.0, 0.0),
    bevel_width: float = 0.006,
) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.location = Vector(origin)
    for m in mats:
        obj.data.materials.append(m)

    if bevel_width > 0.0:
        bev = obj.modifiers.new(name="Bevel", type="BEVEL")
        bev.width = bevel_width
        bev.segments = 1
        bev.limit_method = "ANGLE"
        bev.angle_limit = math.radians(35.0)
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.modifier_apply(modifier=bev.name)

    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66.0), island_margin=0.02)
    bpy.ops.object.mode_set(mode="OBJECT")
    obj.select_set(False)
    return obj


def build_posts_static(mats: list[bpy.types.Material]) -> bpy.types.Object:
    bm = bmesh.new()
    # 4 C-channel posts + baseplates + top caps + adjuster studs
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            px = sx * POST_X
            py = sy * POST_Y
            # Baseplate (raw steel)
            add_box(bm, (0.34, 0.34, 0.02), (px, py, 0.01), mat_idx=2)
            # C-channel back web (faces outward along X)
            add_box(
                bm,
                (0.03, 0.18, POST_H - 0.04),
                (px + sx * 0.075, py, POST_H * 0.5),
                mat_idx=0,
            )
            # C-channel side flanges
            for fy in (-0.08, 0.08):
                add_box(
                    bm,
                    (0.16, 0.025, POST_H - 0.04),
                    (px, py + fy, POST_H * 0.5),
                    mat_idx=0,
                )
            # Top cap plate + threaded stud
            add_box(bm, (0.20, 0.20, 0.025), (px, py, POST_H - 0.0125), mat_idx=0)
            add_cylinder(bm, 0.014, 0.09, (px, py, POST_H + 0.045), 8, "Z", mat_idx=2)

    # Hydraulic power unit mounted on front-left post (-X, -Y)
    hx = -POST_X - 0.17
    hy = -POST_Y
    add_box(bm, (0.08, 0.16, 0.22), (hx + 0.05, hy, 1.25), mat_idx=1)
    add_cylinder(bm, 0.085, 0.32, (hx, hy, 1.48), 12, "Z", mat_idx=1)
    add_cylinder(bm, 0.08, 0.42, (hx, hy, 1.02), 12, "Z", mat_idx=1)
    add_box(bm, (0.09, 0.11, 0.14), (hx - 0.09, hy, 1.50), mat_idx=1)
    return finalize_mesh("Posts_Static", bm, mats, (0.0, 0.0, 0.0), 0.005)


def build_carriage_lift(mats: list[bpy.types.Material]) -> bpy.types.Object:
    bm = bmesh.new()
    rz = CARRIAGE_BASE_Z + RUNWAY_H * 0.5

    # 2 parallel drive-on runways + front wheel stops (-Y)
    for sx in (-1.0, 1.0):
        rx = sx * RUNWAY_X
        add_box(bm, (RUNWAY_W, RUNWAY_LEN, RUNWAY_H), (rx, 0.0, rz), mat_idx=0)
        # Side safety curb lips
        for lx in (-1.0, 1.0):
            add_box(
                bm,
                (0.03, RUNWAY_LEN, 0.035),
                (rx + lx * (RUNWAY_W * 0.5 - 0.015), 0.0, RAMP_HINGE_Z + 0.017),
                mat_idx=0,
            )
        # Front wheel stop chock at -Y
        add_box(
            bm,
            (RUNWAY_W - 0.04, 0.14, 0.11),
            (rx, -RUNWAY_LEN * 0.5 + 0.09, RAMP_HINGE_Z + 0.055),
            mat_idx=0,
        )

    # 2 crossbeams + 4 post slider gussets
    cb_w = POST_X * 2.0 - 0.06
    for sy in (-1.0, 1.0):
        cy = sy * POST_Y
        add_box(bm, (cb_w, 0.16, 0.16), (0.0, cy, CARRIAGE_BASE_Z + 0.08), mat_idx=0)
        for sx in (-1.0, 1.0):
            gx = sx * (POST_X - 0.12)
            add_box(bm, (0.24, 0.22, 0.34), (gx, cy, CARRIAGE_BASE_Z + 0.19), mat_idx=0)

    # Fused center rolling bridge jack between runways
    jack_span = (RUNWAY_X - RUNWAY_W * 0.5) * 2.0 + 0.10
    add_box(bm, (jack_span, 0.38, 0.14), (0.0, -0.35, RAMP_HINGE_Z - 0.01), mat_idx=0)
    add_box(bm, (0.95, 0.16, 0.09), (0.0, -0.35, RAMP_HINGE_Z + 0.10), mat_idx=0)
    for sx in (-0.42, 0.42):
        add_box(bm, (0.14, 0.14, 0.04), (sx, -0.35, RAMP_HINGE_Z + 0.165), mat_idx=3)
    add_box(bm, (0.26, 0.12, 0.18), (0.0, -0.10, RAMP_HINGE_Z - 0.04), mat_idx=1)

    return finalize_mesh("Carriage_Lift", bm, mats, (0.0, 0.0, 0.0), 0.006)


def build_ramp(name: str, side_x: float, mats: list[bpy.types.Material]) -> bpy.types.Object:
    bm = bmesh.new()
    # Local origin at hinge edge; slopes from (0,0,0) to (0, +RAMP_LEN, -RAMP_HINGE_Z)
    hw = (RUNWAY_W - 0.04) * 0.5
    thick = 0.045
    dz = -RAMP_HINGE_Z

    v0 = bm.verts.new((-hw, 0.0, 0.0))
    v1 = bm.verts.new((hw, 0.0, 0.0))
    v2 = bm.verts.new((hw, RAMP_LEN, dz + 0.03))
    v3 = bm.verts.new((-hw, RAMP_LEN, dz + 0.03))

    v4 = bm.verts.new((-hw, 0.0, -thick))
    v5 = bm.verts.new((hw, 0.0, -thick))
    v6 = bm.verts.new((hw, RAMP_LEN, dz))
    v7 = bm.verts.new((-hw, RAMP_LEN, dz))

    faces = [
        (v0, v1, v2, v3),
        (v7, v6, v5, v4),
        (v0, v4, v5, v1),
        (v2, v6, v7, v3),
        (v0, v3, v7, v4),
        (v1, v5, v6, v2),
    ]
    for fverts in faces:
        f = bm.faces.new(fverts)
        f.material_index = 0

    # End floor rollers + axle rod
    add_cylinder(bm, 0.012, RUNWAY_W, (0.0, RAMP_LEN, dz + 0.018), 8, "X", mat_idx=2)
    for rx in (-hw - 0.01, hw + 0.01):
        add_cylinder(bm, 0.024, 0.035, (rx, RAMP_LEN, dz + 0.018), 10, "X", mat_idx=2)

    origin = (side_x, RAMP_HINGE_Y, RAMP_HINGE_Z)
    return finalize_mesh(name, bm, mats, origin, 0.004)


def main() -> None:
    clean_scene()
    mats = [
        make_material("Mat_LiftBlue_Weathered", (0.055, 0.145, 0.36, 1.0), 0.35, 0.62),
        make_material("Mat_Hydraulic_Dark", (0.04, 0.045, 0.05, 1.0), 0.80, 0.48),
        make_material("Mat_Steel_Raw", (0.32, 0.33, 0.35, 1.0), 0.90, 0.42),
        make_material("Mat_Rubber_Pad", (0.025, 0.025, 0.028, 1.0), 0.00, 0.85),
    ]
    build_posts_static(mats)
    build_carriage_lift(mats)
    build_ramp("Ramp_L", -RUNWAY_X, mats)
    build_ramp("Ramp_R", RUNWAY_X, mats)
    export_godot_glb(EXPORT_PATH, export_animations=False)


if __name__ == "__main__":
    main()
