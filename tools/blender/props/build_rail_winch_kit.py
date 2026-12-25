"""Headless Blender procedural generator for rail_beam, moving_platform, and hand_winch.

Generates game-ready GLB models + asset_manifest.json with clean UVs, exact
game_test.tscn dimensions, and separate rotating sub-meshes for the Hand Winch.
"""

import argparse
import json
import math
import os
import sys
from pathlib import Path

import bpy
import bmesh
from mathutils import Matrix, Vector

_REPO_HINT = Path(__file__).resolve().parents[3]
if str(_REPO_HINT) not in sys.path:
    sys.path.insert(0, str(_REPO_HINT))

from tools.blender.common.paths import (  # noqa: E402
    REPO_ROOT,
    parse_blender_cli_args,
    resolve_output_dir,
)

PROJECT_ROOT: Path = REPO_ROOT


def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_pbr_material(name: str, albedo_rel: str, orm_rel: str, normal_rel: str) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    albedo_path = str(PROJECT_ROOT / albedo_rel)
    if os.path.isfile(albedo_path):
        tex_a = nt.nodes.new("ShaderNodeTexImage")
        tex_a.image = bpy.data.images.load(albedo_path, check_existing=True)
        nt.links.new(tex_a.outputs["Color"], bsdf.inputs["Base Color"])

    orm_path = str(PROJECT_ROOT / orm_rel)
    if os.path.isfile(orm_path):
        tex_orm = nt.nodes.new("ShaderNodeTexImage")
        tex_orm.image = bpy.data.images.load(orm_path, check_existing=True)
        tex_orm.image.colorspace_settings.name = "Non-Color"
        sep = nt.nodes.new("ShaderNodeSeparateColor")
        nt.links.new(tex_orm.outputs["Color"], sep.inputs["Color"])
        nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
        nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])

    norm_path = str(PROJECT_ROOT / normal_rel)
    if os.path.isfile(norm_path):
        tex_n = nt.nodes.new("ShaderNodeTexImage")
        tex_n.image = bpy.data.images.load(norm_path, check_existing=True)
        tex_n.image.colorspace_settings.name = "Non-Color"
        nmap = nt.nodes.new("ShaderNodeNormalMap")
        nt.links.new(tex_n.outputs["Color"], nmap.inputs["Color"])
        nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])

    return mat


def make_materials() -> tuple[bpy.types.Material, bpy.types.Material]:
    mat_steel = make_pbr_material(
        "Mat_RailSteel",
        "assets/materials/rail_weathered_steel/textures/rail_weathered_steel_albedo.png",
        "assets/materials/rail_weathered_steel/textures/rail_weathered_steel_orm.png",
        "assets/materials/rail_weathered_steel/textures/rail_weathered_steel_normal.png",
    )
    mat_enamel = make_pbr_material(
        "Mat_EnamelIron",
        "assets/materials/industrial_enamel_iron/textures/industrial_enamel_iron_albedo.png",
        "assets/materials/industrial_enamel_iron/textures/industrial_enamel_iron_orm.png",
        "assets/materials/industrial_enamel_iron/textures/industrial_enamel_iron_normal.png",
    )
    return mat_steel, mat_enamel


def add_box(
    bm: bmesh.types.BMesh,
    size: tuple[float, float, float],
    center: tuple[float, float, float],
    mat_idx: int = 0,
    bevel: float = 0.0,
) -> None:
    ret = bmesh.ops.create_cube(bm, size=1.0)
    verts = ret["verts"]
    bmesh.ops.scale(bm, vec=Vector(size), verts=verts)
    bmesh.ops.translate(bm, vec=Vector(center), verts=verts)
    vert_set = set(verts)
    faces = [f for f in bm.faces if all(v in vert_set for v in f.verts)]
    for f in faces:
        f.material_index = mat_idx
    if bevel > 0.0:
        edges = list({e for f in faces for e in f.edges})
        bmesh.ops.bevel(
            bm,
            geom=edges,
            offset=bevel,
            segments=1,
            affect="EDGES",
            clamp_overlap=True,
        )


def add_cylinder(
    bm: bmesh.types.BMesh,
    radius: float,
    depth: float,
    center: tuple[float, float, float],
    axis: str = "Z",
    segments: int = 16,
    mat_idx: int = 0,
) -> None:
    rot = Matrix.Identity(4)
    if axis == "X":
        rot = Matrix.Rotation(math.radians(90.0), 4, "Y")
    elif axis == "Y":
        rot = Matrix.Rotation(math.radians(90.0), 4, "X")
    mat = Matrix.Translation(Vector(center)) @ rot
    ret = bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segments,
        radius1=radius,
        radius2=radius,
        depth=depth,
        matrix=mat,
    )
    vert_set = set(ret["verts"])
    for f in bm.faces:
        if all(v in vert_set for v in f.verts):
            f.material_index = mat_idx


def apply_box_uv(obj: bpy.types.Object, uv_scale: float = 1.0) -> None:
    mesh = obj.data
    bm = bmesh.new()
    bm.from_mesh(mesh)
    uv_layer = bm.loops.layers.uv.verify()
    for f in bm.faces:
        n = f.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in f.loops:
            co = loop.vert.co * uv_scale
            if az >= ax and az >= ay:
                loop[uv_layer].uv = (co.x, co.y)
            elif ax >= ay and ax >= az:
                loop[uv_layer].uv = (co.y, co.z)
            else:
                loop[uv_layer].uv = (co.x, co.z)
    bm.to_mesh(mesh)
    bm.free()


def finalize_mesh(obj: bpy.types.Object, uv_scale: float = 1.0) -> int:
    mesh = obj.data
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    apply_box_uv(obj, uv_scale=uv_scale)

    # Set flat/smooth shading cleanly using angle
    for poly in mesh.polygons:
        poly.use_smooth = False

    # Count tris
    bm_t = bmesh.new()
    bm_t.from_mesh(mesh)
    bmesh.ops.triangulate(bm_t, faces=bm_t.faces)
    tri_count = len(bm_t.faces)
    bm_t.free()
    return tri_count


def export_glb_and_manifest(
    slug: str,
    objects: list[bpy.types.Object],
    collision_hint: str,
    layer: str,
    materials_used: list[str],
    output_root: Path | None = None,
) -> None:
    base_dir = output_root if output_root is not None else (PROJECT_ROOT / "assets" / "models")
    out_dir = base_dir / slug
    out_dir.mkdir(parents=True, exist_ok=True)
    glb_path = str(out_dir / f"{slug}.glb")

    bpy.ops.object.select_all(action="DESELECT")
    total_tris = 0
    min_co = Vector((1e9, 1e9, 1e9))
    max_co = Vector((-1e9, -1e9, -1e9))

    for obj in objects:
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        bm_t = bmesh.new()
        bm_t.from_mesh(obj.data)
        bmesh.ops.triangulate(bm_t, faces=bm_t.faces)
        total_tris += len(bm_t.faces)
        bm_t.free()
        for corner in obj.bound_box:
            wc = obj.matrix_world @ Vector(corner)
            min_co.x = min(min_co.x, wc.x)
            min_co.y = min(min_co.y, wc.y)
            min_co.z = min(min_co.z, wc.z)
            max_co.x = max(max_co.x, wc.x)
            max_co.y = max(max_co.y, wc.y)
            max_co.z = max(max_co.z, wc.z)

    bpy.ops.export_scene.gltf(
        filepath=glb_path,
        export_format="GLB",
        use_selection=True,
        export_apply=False,
        export_yup=True,
        export_materials="EXPORT",
        export_texcoords=True,
        export_normals=True,
    )

    dims_blender = max_co - min_co
    # Convert Blender (X, Y, Z-up) -> Godot (X, Z-up->Y, Y->Z)
    manifest = {
        "slug": slug,
        "glb_path": f"res://assets/models/{slug}/{slug}.glb",
        "tri_count": total_tris,
        "uv_layers": 1,
        "dimensions_m": {
            "x": round(dims_blender.x, 4),
            "y": round(dims_blender.z, 4),
            "z": round(dims_blender.y, 4),
        },
        "collision_hint": collision_hint,
        "layer": layer,
        "materials": materials_used,
        "submeshes": [o.name for o in objects],
    }
    manifest_path = out_dir / "asset_manifest.json"
    with open(manifest_path, "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)
    print(f"Exported {slug}: {total_tris} tris, dims(Godot)={manifest['dimensions_m']} -> {glb_path}")


# ---------------------------------------------------------------------------
# 1. RAIL BEAM (1.0m x 0.30m x 0.30m in Godot; scalable along X)
# ---------------------------------------------------------------------------
def build_rail_beam(output_root: Path | None = None) -> None:
    clear_scene()
    mat_steel, _ = make_materials()

    mesh = bpy.data.meshes.new("RailBeamMesh")
    obj = bpy.data.objects.new("RailBeam", mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(mat_steel)

    bm = bmesh.new()
    # Blender coords: X = length (1.0m), Y = width (0.30m), Z = height (0.30m)
    # Centered at (0, 0, 0) so Z spans [-0.15, +0.15]
    # Extrude a crisp crane I-beam cross-section in YZ along X=[-0.5, +0.5]
    profile_yz = [
        (-0.150, -0.150),  # bottom flange outer left
        (0.150, -0.150),   # bottom flange outer right
        (0.150, -0.115),   # bottom flange edge right
        (0.115, -0.095),   # bottom flange shoulder right
        (0.042, -0.085),   # web bottom right
        (0.042, 0.075),    # web top right
        (0.082, 0.095),    # top head under-shoulder right
        (0.082, 0.135),    # top head side right
        (0.062, 0.150),    # top running crown right
        (-0.062, 0.150),   # top running crown left
        (-0.082, 0.135),   # top head side left
        (-0.082, 0.095),   # top head under-shoulder left
        (-0.042, 0.075),   # web top left
        (-0.042, -0.085),  # web bottom left
        (-0.115, -0.095),  # bottom flange shoulder left
        (-0.150, -0.115),  # bottom flange edge left
    ]

    v_neg = [bm.verts.new((-0.5, y, z)) for (y, z) in profile_yz]
    v_pos = [bm.verts.new((0.5, y, z)) for (y, z) in profile_yz]
    n = len(profile_yz)

    # Side quads along X
    for i in range(n):
        j = (i + 1) % n
        f = bm.faces.new((v_neg[i], v_neg[j], v_pos[j], v_pos[i]))
        f.material_index = 0

    # End caps
    f_start = bm.faces.new(list(reversed(v_neg)))
    f_start.material_index = 0
    f_end = bm.faces.new(v_pos)
    f_end.material_index = 0

    bm.to_mesh(mesh)
    bm.free()

    finalize_mesh(obj, uv_scale=0.5)
    export_glb_and_manifest(
        slug="rail_beam",
        objects=[obj],
        collision_hint="BoxShape3D",
        layer="Layer 1 Environment",
        materials_used=["res://assets/materials/rail_weathered_steel/rail_weathered_steel.tres"],
        output_root=output_root,
    )


# ---------------------------------------------------------------------------
# 2. MOVING PLATFORM (Godot: X=1.31m travel, Y=0.30m height, Z=2.30m width)
# ---------------------------------------------------------------------------
def build_moving_platform(output_root: Path | None = None) -> None:
    clear_scene()
    mat_steel, mat_enamel = make_materials()

    mesh = bpy.data.meshes.new("MovingPlatformMesh")
    obj = bpy.data.objects.new("MovingPlatform", mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(mat_enamel)  # slot 0: painted structural frame
    obj.data.materials.append(mat_steel)   # slot 1: worn steel deck ribs, wheels, tow clevis

    bm = bmesh.new()
    # Blender coords: X = 1.31m (travel axis), Y = 2.30m (across rails), Z = 0.30m ([-0.15, +0.15])
    # Top walkable deck surface sits at Z = +0.15m matching CSGBox3D top!
    px, py = 1.31, 2.30

    # 1. Heavy perimeter C-channel frame (Mat 0)
    beam_h = 0.14
    beam_z = 0.15 - beam_h * 0.5  # Z = +0.08
    # Front/back long beams (along Y)
    add_box(bm, (0.09, py, beam_h), (-px * 0.5 + 0.045, 0.0, beam_z), mat_idx=0, bevel=0.008)
    add_box(bm, (0.09, py, beam_h), (px * 0.5 - 0.045, 0.0, beam_z), mat_idx=0, bevel=0.008)
    # Left/right end caps (along X)
    add_box(bm, (px - 0.18, 0.10, beam_h), (0.0, -py * 0.5 + 0.05, beam_z), mat_idx=0, bevel=0.008)
    add_box(bm, (px - 0.18, 0.10, beam_h), (0.0, py * 0.5 - 0.05, beam_z), mat_idx=0, bevel=0.008)

    # 2. Recessed steel deck plate + industrial tread ribs (Mat 1)
    add_box(bm, (px - 0.16, py - 0.18, 0.045), (0.0, 0.0, 0.122), mat_idx=1, bevel=0.003)
    # 7 cross-tread steel ribs along Y across the deck
    for i in range(-3, 4):
        rx = i * 0.17
        add_box(bm, (0.035, py - 0.22, 0.012), (rx, 0.0, 0.146), mat_idx=1, bevel=0.002)

    # 3. Structural cross-bracing under-beams (Mat 0)
    for ry in (-0.65, 0.0, 0.65):
        add_box(bm, (px - 0.18, 0.06, 0.09), (0.0, ry, 0.045), mat_idx=0, bevel=0.004)

    # 4. Corner bumper gusset plates + bolts (Mat 1)
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            add_box(
                bm,
                (0.14, 0.14, 0.02),
                (sx * (px * 0.5 - 0.07), sy * (py * 0.5 - 0.07), 0.152),
                mat_idx=1,
                bevel=0.003,
            )

    # 5. Four rail-guide wheel bogies aligned to the 2.18m rail gauge (Y = +-1.09m)
    # Each bogie has outer & inner side brackets + flanged steel roller wheel
    rail_y = 1.09
    for sy in (-1.0, 1.0):
        by = sy * rail_y
        # Side skirt housing along X
        add_box(bm, (px - 0.12, 0.035, 0.16), (0.0, by - sy * 0.085, -0.02), mat_idx=0, bevel=0.004)
        add_box(bm, (px - 0.12, 0.035, 0.16), (0.0, by + sy * 0.085, -0.02), mat_idx=0, bevel=0.004)
        for sx in (-1.0, 1.0):
            wx = sx * 0.42
            # Wheel tread
            add_cylinder(bm, 0.095, 0.09, (wx, by, -0.055), axis="Y", segments=14, mat_idx=1)
            # Wheel flanges (left/right rims)
            add_cylinder(bm, 0.115, 0.018, (wx, by - 0.048, -0.055), axis="Y", segments=14, mat_idx=1)
            add_cylinder(bm, 0.115, 0.018, (wx, by + 0.048, -0.055), axis="Y", segments=14, mat_idx=1)
            # Axle pin
            add_cylinder(bm, 0.028, 0.22, (wx, by, -0.055), axis="Y", segments=10, mat_idx=1)

    # 6. Tow clevis / steel cable hitch brackets on both X faces (Mat 1)
    for sx in (-1.0, 1.0):
        cx = sx * (px * 0.5 + 0.04)
        add_box(bm, (0.09, 0.16, 0.08), (cx, 0.0, 0.08), mat_idx=0, bevel=0.005)
        add_cylinder(bm, 0.022, 0.18, (sx * (px * 0.5 + 0.065), 0.0, 0.08), axis="Y", segments=10, mat_idx=1)

    bm.to_mesh(mesh)
    bm.free()

    finalize_mesh(obj, uv_scale=0.6)
    export_glb_and_manifest(
        slug="moving_platform",
        objects=[obj],
        collision_hint="BoxShape3D",
        layer="Layer 1 Environment",
        materials_used=[
            "res://assets/materials/industrial_enamel_iron/industrial_enamel_iron.tres",
            "res://assets/materials/rail_weathered_steel/rail_weathered_steel.tres",
        ],
        output_root=output_root,
    )


# ---------------------------------------------------------------------------
# 3. HAND WINCH / WINDLASS (Godot: ~1.05m tall, base at Y=0, separate Drum & Crank)
# ---------------------------------------------------------------------------
def build_hand_winch(output_root: Path | None = None) -> None:
    clear_scene()
    mat_steel, mat_enamel = make_materials()

    # In Blender: X = left/right (drum axle axis), Y = forward/back, Z = up (0 at floor)
    # In Godot (Y-up): X = left/right (drum axle), Y = up, Z = forward/back
    axle_z = 0.78  # Drum & crank center height above floor

    # --- A. Static WinchFrame ---
    frame_mesh = bpy.data.meshes.new("WinchFrameMesh")
    frame_obj = bpy.data.objects.new("WinchFrame", frame_mesh)
    bpy.context.collection.objects.link(frame_obj)
    frame_obj.data.materials.append(mat_enamel)  # 0
    frame_obj.data.materials.append(mat_steel)   # 1

    bm = bmesh.new()
    # Heavy bolted baseplate
    add_box(bm, (0.56, 0.48, 0.04), (0.0, 0.0, 0.02), mat_idx=0, bevel=0.006)
    # 4 corner anchor bolts
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            add_cylinder(bm, 0.022, 0.03, (sx * 0.23, sy * 0.19, 0.05), axis="Z", segments=6, mat_idx=1)

    # Two A-frame cast-iron side cheeks (at X = +-0.20)
    for sx in (-1.0, 1.0):
        cx = sx * 0.20
        # Main vertical pedestal column
        add_box(bm, (0.055, 0.24, 0.76), (cx, 0.0, 0.42), mat_idx=0, bevel=0.008)
        # Flared front & back buttress feet
        add_box(bm, (0.045, 0.14, 0.34), (cx, 0.14, 0.21), mat_idx=0, bevel=0.006)
        add_box(bm, (0.045, 0.14, 0.34), (cx, -0.14, 0.21), mat_idx=0, bevel=0.006)
        # Circular bearing boss housing around axle
        add_cylinder(bm, 0.11, 0.085, (cx, 0.0, axle_z), axis="X", segments=16, mat_idx=0)
        # Steel bearing collar
        add_cylinder(bm, 0.06, 0.105, (cx, 0.0, axle_z), axis="X", segments=14, mat_idx=1)

    # Cross-tie bars stiffening the frame
    add_box(bm, (0.36, 0.07, 0.07), (0.0, 0.0, 0.26), mat_idx=0, bevel=0.005)
    add_box(bm, (0.36, 0.06, 0.055), (0.0, -0.14, 0.56), mat_idx=0, bevel=0.005)

    # Front cable fairlead guide roller (at Y = +0.19, Z = 0.68)
    add_cylinder(bm, 0.028, 0.36, (0.0, 0.19, 0.66), axis="X", segments=12, mat_idx=1)
    # Ratchet pawl arm on right cheek
    add_box(bm, (0.03, 0.14, 0.035), (0.145, -0.09, 0.91), mat_idx=1, bevel=0.004)
    add_cylinder(bm, 0.018, 0.07, (0.155, -0.15, 0.89), axis="X", segments=8, mat_idx=1)

    bm.to_mesh(frame_mesh)
    bm.free()
    finalize_mesh(frame_obj, uv_scale=0.8)

    # --- B. Rotating WinchDrum (pivot at (0, 0, axle_z)) ---
    drum_mesh = bpy.data.meshes.new("WinchDrumMesh")
    drum_obj = bpy.data.objects.new("WinchDrum", drum_mesh)
    bpy.context.collection.objects.link(drum_obj)
    drum_obj.location = (0.0, 0.0, axle_z)
    drum_obj.data.materials.append(mat_enamel)  # 0
    drum_obj.data.materials.append(mat_steel)   # 1

    bm = bmesh.new()
    # Central steel drive shaft
    add_cylinder(bm, 0.032, 0.54, (0.0, 0.0, 0.0), axis="X", segments=14, mat_idx=1)
    # Core cable drum barrel
    add_cylinder(bm, 0.115, 0.30, (0.0, 0.0, 0.0), axis="X", segments=18, mat_idx=1)
    # Ridged wound cable coil bands along drum
    for i in range(-4, 5):
        add_cylinder(bm, 0.128, 0.022, (i * 0.028, 0.0, 0.0), axis="X", segments=18, mat_idx=1)
    # Left & right cast-iron spool flanges
    add_cylinder(bm, 0.19, 0.024, (-0.155, 0.0, 0.0), axis="X", segments=20, mat_idx=0)
    add_cylinder(bm, 0.19, 0.024, (0.155, 0.0, 0.0), axis="X", segments=20, mat_idx=0)
    # Spur ratchet gear teeth around right flange (12 teeth)
    for t in range(12):
        ang = t * (2.0 * math.pi / 12.0)
        ty = math.cos(ang) * 0.198
        tz = math.sin(ang) * 0.198
        ret = bmesh.ops.create_cube(bm, size=1.0)
        verts = ret["verts"]
        bmesh.ops.scale(bm, vec=Vector((0.026, 0.032, 0.036)), verts=verts)
        bmesh.ops.rotate(bm, cent=Vector((0, 0, 0)), matrix=Matrix.Rotation(ang, 3, "X"), verts=verts)
        bmesh.ops.translate(bm, vec=Vector((0.155, ty, tz)), verts=verts)
        vset = set(verts)
        for f in bm.faces:
            if all(v in vset for v in f.verts):
                f.material_index = 1

    bm.to_mesh(drum_mesh)
    bm.free()
    finalize_mesh(drum_obj, uv_scale=1.0)

    # --- C. Rotating WinchCrank (pivot at (0.28, 0, axle_z)) ---
    crank_mesh = bpy.data.meshes.new("WinchCrankMesh")
    crank_obj = bpy.data.objects.new("WinchCrank", crank_mesh)
    bpy.context.collection.objects.link(crank_obj)
    crank_obj.location = (0.28, 0.0, axle_z)
    crank_obj.data.materials.append(mat_enamel)  # 0
    crank_obj.data.materials.append(mat_steel)   # 1

    bm = bmesh.new()
    # Hub boss on shaft
    add_cylinder(bm, 0.048, 0.055, (0.0, 0.0, 0.0), axis="X", segments=14, mat_idx=0)
    # Forged crank arm extending upward along +Z (0.27m throw, so top reaches ~1.05m!)
    add_box(bm, (0.032, 0.058, 0.30), (0.0, 0.0, 0.125), mat_idx=0, bevel=0.006)
    # Counterweight lobe opposite arm
    add_box(bm, (0.036, 0.068, 0.09), (0.0, 0.0, -0.055), mat_idx=0, bevel=0.006)
    # Perpendicular grip handle extending outward along +X at Z = +0.255
    add_cylinder(bm, 0.018, 0.17, (0.095, 0.0, 0.255), axis="X", segments=12, mat_idx=1)
    # Thick grip sleeve
    add_cylinder(bm, 0.026, 0.12, (0.105, 0.0, 0.255), axis="X", segments=12, mat_idx=0)
    # End cap nut
    add_cylinder(bm, 0.022, 0.018, (0.18, 0.0, 0.255), axis="X", segments=6, mat_idx=1)

    bm.to_mesh(crank_mesh)
    bm.free()
    finalize_mesh(crank_obj, uv_scale=1.0)

    export_glb_and_manifest(
        slug="hand_winch",
        objects=[frame_obj, drum_obj, crank_obj],
        collision_hint="BoxShape3D",
        layer="Layer 3 Interactive",
        materials_used=[
            "res://assets/materials/industrial_enamel_iron/industrial_enamel_iron.tres",
            "res://assets/materials/rail_weathered_steel/rail_weathered_steel.tres",
        ],
        output_root=output_root,
    )


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Generate rail_beam, moving_platform, and hand_winch GLBs and manifests."
    )
    parser.add_argument(
        "--output-dir",
        default=None,
        help="Base output directory for generated asset folders (default: <repo_root>/assets/models).",
    )
    return parser.parse_args(parse_blender_cli_args(argv))


def main(argv: list[str] | None = None) -> None:
    args = parse_args(argv)
    output_root = resolve_output_dir(Path("assets") / "models", args.output_dir)
    build_rail_beam(output_root=output_root)
    build_moving_platform(output_root=output_root)
    build_hand_winch(output_root=output_root)


if __name__ == "__main__":
    main()
