#!/usr/bin/env python3
"""Fix bottom cap UVs on oil_drum_green.glb and oil_drum_red.glb.

Remaps the bottom cap faces (normal.z < -0.5 and z < 0.08 in Blender Z-up)
cleanly onto the clean flat painted-metal body band between ribs in
Barrels_T_Barrel_01_{Green,Red}_BaseColor.png (zero bung-cap normal cones):
    center UV = (0.34, 0.41), radius = 0.055.
"""

from __future__ import annotations

import math
from pathlib import Path

import bmesh
import bpy

# Clean flat painted-metal body band between ribs (u in [0.285, 0.395], v in [0.355, 0.465])
# in Blender UV (u=0 left, v=0 bottom). Avoids top-right lid normal-map bung cones.
LID_CENTER_U = 0.34
LID_CENTER_V = 0.41
LID_RADIUS_UV = 0.055

DRUM_FILES = [
    (
        Path("assets/models/props/oil_drums/oil_drum_green.glb"),
        Path("assets/VisTEST/2. Modular_Models/Props/Barrels_T_Barrel_01_Green_BaseColor.png"),
    ),
    (
        Path("assets/models/props/oil_drums/oil_drum_red.glb"),
        Path("assets/VisTEST/2. Modular_Models/Props/Barrels_T_Barrel_01_Red_BaseColor.png"),
    ),
]


def fix_drum(glb_path: Path) -> None:
    """Remap bottom cap UVs cleanly onto the top-right lid island and re-export."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(glb_path))

    mesh_objs = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    if not mesh_objs:
        raise RuntimeError(f"No mesh objects found in {glb_path}")

    for obj in mesh_objs:
        mesh = obj.data
        bm = bmesh.new()
        bm.from_mesh(mesh)
        uv_layer = bm.loops.layers.uv.active
        if uv_layer is None:
            uv_layer = bm.loops.layers.uv.new("UVMap")

        # Determine XY radius from bottom vertices
        bot_faces = []
        for face in bm.faces:
            world_normal = (obj.matrix_world.to_3x3() @ face.normal).normalized()
            world_center = obj.matrix_world @ face.calc_center_median()
            if world_normal.z < -0.5 and world_center.z < 0.08:
                bot_faces.append(face)

        if not bot_faces:
            bm.free()
            raise RuntimeError(f"No bottom cap faces found in {glb_path}")

        max_r = 0.0
        xs = []
        ys = []
        for face in bot_faces:
            for loop in face.loops:
                co = obj.matrix_world @ loop.vert.co
                xs.append(co.x)
                ys.append(co.y)
        cx = 0.5 * (min(xs) + max(xs))
        cy = 0.5 * (min(ys) + max(ys))
        for face in bot_faces:
            for loop in face.loops:
                co = obj.matrix_world @ loop.vert.co
                r = math.hypot(co.x - cx, co.y - cy)
                if r > max_r:
                    max_r = r

        inv_r = 1.0 / max(max_r, 1e-6)
        for face in bot_faces:
            for loop in face.loops:
                co = obj.matrix_world @ loop.vert.co
                nx = (co.x - cx) * inv_r
                ny = (co.y - cy) * inv_r
                loop[uv_layer].uv.x = LID_CENTER_U + nx * LID_RADIUS_UV
                loop[uv_layer].uv.y = LID_CENTER_V + ny * LID_RADIUS_UV

        bm.to_mesh(mesh)
        bm.free()
        mesh.update()

        print(
            f"[fix_oil_drum_bottom] {glb_path.name}: remapped {len(bot_faces)} "
            f"bottom cap faces (max_r={max_r:.4f}m) -> UV center=({LID_CENTER_U}, {LID_CENTER_V}) r={LID_RADIUS_UV}"
        )

    bpy.ops.export_scene.gltf(
        filepath=str(glb_path),
        export_format="GLB",
        export_yup=True,
        export_texcoords=True,
        export_normals=True,
        export_materials="EXPORT",
    )


def main() -> None:
    for glb_path, _tex in DRUM_FILES:
        fix_drum(glb_path)


if __name__ == "__main__":
    main()
