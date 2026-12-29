#!/usr/bin/env python3
"""Generate stationary_laser_stand.glb matching ref_stationary_laser_stand_v2 plate.

ZERO cables/hoses/wires!
Coordinate contract (export_yup=True maps Blender (X,Y,Z) -> Godot (X,Z,-Y)):
- Base on floor Z = 0 Blender -> Y = 0 Godot.
- Turret emitter axis centered at Z = 1.12m Blender -> Y = 1.12m Godot, facing +Y (-Z Godot).
- Separate named objects:
  - PedestalBase: origin (0, 0, 0). Bolted octagonal plate ~0.56m wide, 8 hex bolts,
    8 gusset ribs, ribbed column, bolted upper flange + 360 slip-ring collar.
  - TurretBody: origin (0, 0, 1.12) Blender -> (0, 1.12, 0) Godot.
  - RotatingRing: origin (0, 0.32, 1.12) Blender -> (0, 1.12, -0.32) Godot.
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
    add_bevel,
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

OUT_DIR = Path("assets/models/props/stationary_laser_stand")
TEX_DIR = OUT_DIR / "textures"
GLB_PATH = OUT_DIR / "stationary_laser_stand.glb"
BLEND_PATH = OUT_DIR / "stationary_laser_stand.blend"
AXIS_Z = 1.12


def make_red_lens_mat() -> bpy.types.Material:
    mat = bpy.data.materials.new("Mat_EmitterRedLens")
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.72, 0.06, 0.05, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.12
    bsdf.inputs["Metallic"].default_value = 0.0
    if "Emission Color" in bsdf.inputs:
        bsdf.inputs["Emission Color"].default_value = (1.0, 0.10, 0.06, 1.0)
        bsdf.inputs["Emission Strength"].default_value = 2.2
    return mat


def build_pedestal(mat_steel: bpy.types.Material, mat_gun: bpy.types.Material) -> bpy.types.Object:
    parts: list[bpy.types.Object] = []

    # Octagonal bolted base plate (~0.56m across flats)
    base_plate = make_cyl("BasePlate", 0.30, 0.052, 8, (0.0, 0.0, 0.026), mat_steel, rot=(0.0, 0.0, math.pi / 8.0), bevel=0.006)
    parts.append(base_plate)

    # Raised octagonal boss ring on base plate
    boss = make_cyl("BaseBoss", 0.20, 0.036, 8, (0.0, 0.0, 0.066), mat_steel, rot=(0.0, 0.0, math.pi / 8.0), bevel=0.005)
    parts.append(boss)

    # 8 radial gusset ribs + 8 base anchor hex bolts
    for i in range(8):
        a = i * (2.0 * math.pi / 8.0)
        bx = math.cos(a) * 0.245
        by = math.sin(a) * 0.245
        parts.append(make_hex_bolt(f"BaseBolt_{i}", 0.017, 0.020, (bx, by, 0.060), mat_gun))
        parts.append(make_cyl(f"BaseWasher_{i}", 0.024, 0.006, 10, (bx, by, 0.053), mat_steel))

        ga = a + math.pi / 8.0
        gx = math.cos(ga) * 0.160
        gy = math.sin(ga) * 0.160
        # Tilt gusset inward (-0.34 rad) so top meets column cleanly and bottom rests on base boss
        rib = make_box(f"Gusset_{i}", (0.095, 0.024, 0.18), (gx, gy, 0.132), mat_steel, bevel=0.003, rot=(0.0, -0.34, ga))
        parts.append(rib)

    # Lathe-turned central ribbed pedestal column + upper flange + 360 slip-ring collar
    col_prof = [
        (0.145, 0.078),
        (0.145, 0.180),
        (0.128, 0.200),
        (0.118, 0.220),
        (0.118, 0.560),
        (0.132, 0.585),
        (0.142, 0.640),
        (0.178, 0.665),  # wide bolted flange lower
        (0.178, 0.705),  # wide bolted flange upper
        (0.128, 0.725),
        (0.128, 0.790),  # slip-ring bearing waist
        (0.140, 0.805),
        (0.140, 0.848),  # upper rotating slip-ring collar
        (0.120, 0.865),
        (0.088, 0.895),
    ]
    parts.append(make_lathe("ColumnCore", col_prof, 24, mat_steel, axis="Z"))

    # 8 vertical stiffening ribs along column barrel
    for i in range(8):
        a = i * (2.0 * math.pi / 8.0) + math.pi / 8.0
        parts.append(make_box(f"ColRib_{i}", (0.022, 0.018, 0.34), (math.cos(a) * 0.122, math.sin(a) * 0.122, 0.39), mat_steel, bevel=0.0025, rot=(0.0, 0.0, a)))

    # 12 hex bolts around upper flange
    for i in range(12):
        a = i * (2.0 * math.pi / 12.0)
        parts.append(make_hex_bolt(f"FlangeBolt_{i}", 0.011, 0.015, (math.cos(a) * 0.156, math.sin(a) * 0.156, 0.711), mat_gun))

    return join_with_pivot(parts, "PedestalBase", (0.0, 0.0, 0.0))


def build_turret_body(
    mat_steel: bpy.types.Material,
    mat_gun: bpy.types.Material,
    mat_brass: bpy.types.Material,
    mat_grip: bpy.types.Material,
    mat_lens: bpy.types.Material,
) -> tuple[bpy.types.Object, bpy.types.Object]:
    parts: list[bpy.types.Object] = []

    # Yoke base saddle sitting on slip-ring collar (z ~ 0.87..0.94)
    parts.append(make_box("YokeSaddle", (0.28, 0.24, 0.056), (0.0, 0.0, 0.905), mat_steel, bevel=0.006))

    # Left & right heavy trunnion cradle arms + circular pivot caps
    for sx in (-1.0, 1.0):
        parts.append(make_box(f"TrunnionArm_{int(sx)}", (0.048, 0.20, 0.25), (sx * 0.145, 0.0, 1.025), mat_steel, bevel=0.005))
        parts.append(make_box(f"TrunnionRib_{int(sx)}", (0.022, 0.09, 0.16), (sx * 0.172, 0.0, 0.995), mat_steel, bevel=0.003))
        parts.append(make_cyl(f"TrunnionCap_{int(sx)}", 0.072, 0.026, 18, (sx * 0.176, 0.0, AXIS_Z), mat_gun, rot=(0.0, math.pi * 0.5, 0.0), bevel=0.004))
        parts.append(make_cyl(f"TrunnionNut_{int(sx)}", 0.032, 0.032, 12, (sx * 0.188, 0.0, AXIS_Z), mat_steel, rot=(0.0, math.pi * 0.5, 0.0), bevel=0.003))
        # Trunnion cap perimeter rivets
        for ri in range(6):
            a = ri * (math.pi / 3.0)
            parts.append(
                make_hex_bolt(
                    f"TrunnionBolt_{int(sx)}_{ri}",
                    0.007,
                    0.010,
                    (sx * 0.189, math.cos(a) * 0.052, AXIS_Z + math.sin(a) * 0.052),
                    mat_steel,
                    rot=(0.0, math.pi * 0.5, 0.0),
                )
            )

    # Main beveled breech housing centered around (0, -0.02, 1.12)
    parts.append(make_box("BreechMain", (0.24, 0.42, 0.24), (0.0, -0.04, AXIS_Z + 0.01), mat_steel, bevel=0.016))
    parts.append(make_box("BreechTopPlate", (0.19, 0.30, 0.042), (0.0, -0.03, AXIS_Z + 0.140), mat_gun, bevel=0.006))
    parts.append(make_box("BreechSightRail", (0.09, 0.15, 0.022), (0.0, -0.03, AXIS_Z + 0.168), mat_steel, bevel=0.003))
    parts.append(make_box("BreechRearBlock", (0.18, 0.08, 0.17), (0.0, -0.27, AXIS_Z + 0.01), mat_gun, bevel=0.008))

    # Side armor cheek panels + corner hex bolts
    for sx in (-1.0, 1.0):
        parts.append(make_box(f"CheekPanel_{int(sx)}", (0.018, 0.18, 0.15), (sx * 0.122, -0.15, AXIS_Z + 0.01), mat_gun, bevel=0.003))
        for by in (-0.21, -0.09):
            for bz in (-0.05, 0.07):
                parts.append(make_hex_bolt(f"CheekBolt_{int(sx)}_{by:.2f}_{bz:.2f}", 0.0065, 0.008, (sx * 0.132, by, AXIS_Z + bz), mat_steel, rot=(0.0, math.pi * 0.5, 0.0)))

    # Fixed forward barrel sleeve projecting along +Y Blender (-Z Godot)
    barrel_prof = [
        (0.112, 0.150),
        (0.112, 0.185),
        (0.092, 0.195),
        (0.082, 0.205),
        (0.082, 0.440),  # inner barrel tube under RotatingRing
        (0.090, 0.448),
        (0.090, 0.478),
        (0.080, 0.488),
        (0.080, 0.528),  # front muzzle ring
        (0.068, 0.534),
        (0.060, 0.520),  # recessed inner lens bevel
        (0.056, 0.492),
    ]
    parts.append(make_lathe("BarrelCore", barrel_prof, 24, mat_gun, axis="Y", loc=(0.0, 0.0, AXIS_Z)))

    # Fixed rear brass collar behind the rotating collimator ring
    rear_brass_prof = [
        (0.096, 0.192),
        (0.104, 0.200),
        (0.104, 0.236),
        (0.095, 0.244),
    ]
    parts.append(make_lathe("RearBrassCollar", rear_brass_prof, 24, mat_brass, axis="Y", loc=(0.0, 0.0, AXIS_Z)))

    # Twin rear Rambo-style spade grip handles (side-by-side vertical knurled grips + crossbars + thumb trigger)
    for sx in (-1.0, 1.0):
        gx = sx * 0.072
        # Top & bottom horizontal mounting brackets extending rearward (-Y)
        parts.append(make_box(f"GripTopArm_{int(sx)}", (0.024, 0.145, 0.022), (gx, -0.375, AXIS_Z + 0.092), mat_gun, bevel=0.003))
        parts.append(make_box(f"GripBotArm_{int(sx)}", (0.024, 0.145, 0.022), (gx, -0.375, AXIS_Z - 0.072), mat_gun, bevel=0.003))
        # Knurled vertical grip cylinder
        parts.append(make_cyl(f"GripBar_{int(sx)}", 0.021, 0.148, 16, (gx, -0.440, AXIS_Z + 0.010), mat_grip, bevel=0.003))
        # Guard collars top/bottom of grip
        parts.append(make_cyl(f"GripCapTop_{int(sx)}", 0.025, 0.014, 14, (gx, -0.440, AXIS_Z + 0.082), mat_steel, bevel=0.002))
        parts.append(make_cyl(f"GripCapBot_{int(sx)}", 0.025, 0.014, 14, (gx, -0.440, AXIS_Z - 0.062), mat_steel, bevel=0.002))
        # Thumb trigger lever inside grip frame
        parts.append(make_box(f"Trigger_{int(sx)}", (0.010, 0.020, 0.056), (gx, -0.398, AXIS_Z + 0.044), mat_steel, bevel=0.002, rot=(-0.22, 0.0, 0.0)))

    # Rear crossbar tying both spade grips together
    parts.append(make_box("GripCrossTop", (0.168, 0.024, 0.024), (0.0, -0.325, AXIS_Z + 0.092), mat_steel, bevel=0.003))
    parts.append(make_box("GripCrossBot", (0.168, 0.024, 0.024), (0.0, -0.325, AXIS_Z - 0.072), mat_steel, bevel=0.003))

    # Recessed red emitter lens disc (kept as separate material slot or baked emissive)
    lens = make_cyl("EmitterLens", 0.056, 0.014, 24, (0.0, 0.494, AXIS_Z), mat_lens, rot=(math.pi * 0.5, 0.0, 0.0))

    turret = join_with_pivot(parts, "TurretBody", (0.0, 0.0, AXIS_Z))
    return turret, lens


def build_rotating_ring(mat_brass: bpy.types.Material, mat_gun: bpy.types.Material) -> bpy.types.Object:
    """Tarnished-brass & gunmetal notched vented collimator ring centered on barrel axis."""
    parts: list[bpy.types.Object] = []
    ring_y = 0.345

    # Front & rear brass retaining bands
    for dy in (-0.066, 0.066):
        band_prof = [
            (0.088, ring_y + dy - 0.016),
            (0.112, ring_y + dy - 0.016),
            (0.118, ring_y + dy - 0.010),
            (0.118, ring_y + dy + 0.010),
            (0.112, ring_y + dy + 0.016),
            (0.088, ring_y + dy + 0.016),
        ]
        parts.append(make_lathe(f"BrassBand_{dy:.2f}", band_prof, 24, mat_brass, axis="Y", loc=(0.0, 0.0, AXIS_Z)))

    # Inner gunmetal vented drum sleeve
    parts.append(make_cyl("RingInner", 0.095, 0.116, 24, (0.0, ring_y, AXIS_Z), mat_gun, rot=(math.pi * 0.5, 0.0, 0.0)))

    # 12 radial brass notched louver bars leaving dark cooling slots between them
    for i in range(12):
        a = i * (2.0 * math.pi / 12.0)
        rx = math.cos(a) * 0.107
        rz = AXIS_Z + math.sin(a) * 0.107
        bar = make_box(f"CollimatorBar_{i}", (0.022, 0.112, 0.022), (rx, ring_y, rz), mat_brass, bevel=0.0025, rot=(0.0, -a, 0.0))
        parts.append(bar)

    return join_with_pivot(parts, "RotatingRing", (0.0, ring_y, AXIS_Z))


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    TEX_DIR.mkdir(parents=True, exist_ok=True)
    clear_scene()

    mat_steel = make_cast_steel_mat()
    mat_gun = make_dark_gunmetal_mat()
    mat_brass = make_tarnished_brass_mat()
    mat_grip = make_knurled_grip_mat()
    mat_lens = make_red_lens_mat()

    pedestal = build_pedestal(mat_steel, mat_gun)
    turret, lens = build_turret_body(mat_steel, mat_gun, mat_brass, mat_grip, mat_lens)
    ring = build_rotating_ring(mat_brass, mat_gun)

    total_tris = sum(count_tris(o) for o in (pedestal, turret, ring, lens))
    print(
        f"[stationary_laser_stand] PedestalBase={count_tris(pedestal)}, "
        f"TurretBody={count_tris(turret)}, RotatingRing={count_tris(ring)}, "
        f"EmitterLens={count_tris(lens)}, Total={total_tris} tris"
    )

    smart_unwrap_multi([pedestal, turret, ring], margin=0.005)
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND_PATH.resolve()))

    bake_shared_orm_atlas(
        [pedestal, turret, ring],
        TEX_DIR,
        "stationary_laser_stand",
        size=2048,
        samples=10,
        normal_scale=0.45,
    )

    # Join lens into TurretBody preserving its emissive material slot on surface 1
    bpy.ops.object.select_all(action="DESELECT")
    turret.select_set(True)
    lens.select_set(True)
    bpy.context.view_layer.objects.active = turret
    bpy.ops.object.join()

    bpy.ops.export_scene.gltf(
        filepath=str(GLB_PATH.resolve()),
        export_format="GLB",
        export_yup=True,
        export_texcoords=True,
        export_normals=True,
        export_materials="EXPORT",
    )
    print(f"[stationary_laser_stand] exported {GLB_PATH}")


if __name__ == "__main__":
    main()
