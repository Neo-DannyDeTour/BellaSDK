"""Procedural post-Soviet industrial steel/wood window frame kit for Godot 4 (Blender 5.x).

Target snap dimensions (Godot local space, origin at bottom-center):
- Width (X): 2.78 m (-1.39 to +1.39)
- Height (Y): 1.18 m (0.00 to +1.18)
- Depth (Z): 0.35 m (-0.175 to +0.175)
- Center jump opening clear: 1.66 m wide (-0.83 to +0.83) x 1.05 m tall (0.055 to 1.105)
"""

from __future__ import annotations

import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

REPO_ROOT: Path = Path(__file__).resolve().parents[3]
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from tools.blender.common.exporter import clean_scene, export_godot_glb  # noqa: E402

SLUG: str = "window_frame_kit"
OUT_DIR: Path = REPO_ROOT / "assets" / "models" / SLUG
OUTPUT_GLB: Path = OUT_DIR / f"{SLUG}.glb"
MANIFEST_PATH: Path = OUT_DIR / "asset_manifest.json"

# Exact snap dimensions (Blender Z-up: X=width, Y=depth, Z=height)
TOTAL_WIDTH: float = 2.78
TOTAL_HEIGHT: float = 1.18
TOTAL_DEPTH: float = 0.35

HALF_W: float = TOTAL_WIDTH * 0.5  # 1.39 m
FRAME_DEPTH: float = 0.24
JAMB_W: float = 0.095
HEADER_H: float = 0.075
SILL_H: float = 0.055
MULLION_X: float = 0.86  # inner clear opening = [-0.83, +0.83] = 1.66 m wide
MULLION_W: float = 0.060

# Material slot indices
MAT_FRAME_METAL: int = 0
MAT_WOOD: int = 1
MAT_RUST_STEEL: int = 2

MAT_DEFS: list[tuple[str, str]] = [
    ("PaintedIndustrialMetal", "painted_industrial_metal"),
    ("DarkWeatheredWood", "dark_weathered_wood"),
    ("RustedSteel", "rusted_steel"),
]


def load_pbr_material(mat_name: str, folder_slug: str) -> bpy.types.Material:
    """Create a Blender Principled BSDF material wired to existing project ORM textures."""
    mat = bpy.data.materials.new(name=mat_name)
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    links = mat.node_tree.links
    nodes.clear()

    out_node = nodes.new("ShaderNodeOutputMaterial")
    out_node.location = (500, 0)

    bsdf = nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (180, 0)
    links.new(bsdf.outputs["BSDF"], out_node.inputs["Surface"])

    tex_dir = REPO_ROOT / "assets" / "materials" / folder_slug / "textures"
    albedo_path = tex_dir / f"{folder_slug}_albedo.png"
    orm_path = tex_dir / f"{folder_slug}_orm.png"
    normal_path = tex_dir / f"{folder_slug}_normal.png"

    if albedo_path.exists():
        img = bpy.data.images.load(str(albedo_path), check_existing=True)
        img.colorspace_settings.name = "sRGB"
        tex_albedo = nodes.new("ShaderNodeTexImage")
        tex_albedo.image = img
        tex_albedo.location = (-360, 260)
        links.new(tex_albedo.outputs["Color"], bsdf.inputs["Base Color"])

    if orm_path.exists():
        img_orm = bpy.data.images.load(str(orm_path), check_existing=True)
        img_orm.colorspace_settings.name = "Non-Color"
        tex_orm = nodes.new("ShaderNodeTexImage")
        tex_orm.image = img_orm
        tex_orm.location = (-360, -20)

        sep = nodes.new("ShaderNodeSeparateColor")
        sep.location = (-80, -20)
        links.new(tex_orm.outputs["Color"], sep.inputs["Color"])
        links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
        links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])

    if normal_path.exists():
        img_norm = bpy.data.images.load(str(normal_path), check_existing=True)
        img_norm.colorspace_settings.name = "Non-Color"
        tex_norm = nodes.new("ShaderNodeTexImage")
        tex_norm.image = img_norm
        tex_norm.location = (-360, -320)

        norm_map = nodes.new("ShaderNodeNormalMap")
        norm_map.inputs["Strength"].default_value = 0.65
        norm_map.location = (-80, -320)
        links.new(tex_norm.outputs["Color"], norm_map.inputs["Color"])
        links.new(norm_map.outputs["Normal"], bsdf.inputs["Normal"])

    return mat


def add_box(
    bm: bmesh.types.BMesh,
    center: tuple[float, float, float],
    size: tuple[float, float, float],
    mat_idx: int,
    bevel: float = 0.0,
    rot_euler: tuple[float, float, float] = (0.0, 0.0, 0.0),
    uv_vertical: bool = False,
) -> list[bmesh.types.BMFace]:
    """Create a box (optionally beveled and rotated) with material index and orientation tag."""
    existing_faces = set(bm.faces)
    mat_scale = Matrix.Diagonal((size[0], size[1], size[2], 1.0))
    mat_rot = Euler(rot_euler, "XYZ").to_matrix().to_4x4()
    mat_trans = Matrix.Translation(Vector(center))
    xform = mat_trans @ mat_rot @ mat_scale

    ret = bmesh.ops.create_cube(bm, size=1.0, matrix=xform)
    vert_set = set(ret["verts"])

    if bevel > 0.0:
        edges = [e for e in bm.edges if e.verts[0] in vert_set and e.verts[1] in vert_set]
        bmesh.ops.bevel(
            bm,
            geom=edges,
            offset=bevel,
            segments=1,
            affect="EDGES",
            clamp_overlap=True,
        )

    new_faces = [f for f in bm.faces if f not in existing_faces]
    for f in new_faces:
        f.material_index = mat_idx
        f.smooth = False
        f.tag = uv_vertical

    return new_faces


def add_hex_prism(
    bm: bmesh.types.BMesh,
    center: tuple[float, float, float],
    radius: float,
    depth: float,
    axis: str,
    mat_idx: int,
    segments: int = 6,
) -> None:
    """Create a chunky bolt head or barrel hinge aligned to 'X', 'Y', or 'Z'."""
    if axis == "Y":
        rot = Euler((math.pi * 0.5, 0.0, 0.0), "XYZ").to_matrix().to_4x4()
    elif axis == "X":
        rot = Euler((0.0, math.pi * 0.5, 0.0), "XYZ").to_matrix().to_4x4()
    else:
        rot = Matrix.Identity(4)

    xform = Matrix.Translation(Vector(center)) @ rot
    ret = bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segments,
        radius1=radius,
        radius2=radius,
        depth=depth,
        matrix=xform,
    )
    vert_set = set(ret["verts"])
    for f in bm.faces:
        if all(v in vert_set for v in f.verts):
            f.material_index = mat_idx
            f.smooth = segments >= 8
            f.tag = False


def build_window_frame_kit() -> bpy.types.Object:
    """Build procedural post-Soviet industrial steel/wood window frame kit."""
    bm = bmesh.new()

    header_bottom = TOTAL_HEIGHT - HEADER_H  # 1.105
    jamb_height = header_bottom - SILL_H  # 1.050
    jamb_mid_z = SILL_H + jamb_height * 0.5  # 0.580

    # 1. PROTRUDING WEATHERED WOOD SILL LEDGE (full width 2.78m, depth 0.35m, Z: 0.000..0.055)
    add_box(
        bm,
        center=(0.0, 0.0, SILL_H * 0.5),
        size=(TOTAL_WIDTH, TOTAL_DEPTH, SILL_H),
        mat_idx=MAT_WOOD,
        bevel=0.006,
        uv_vertical=False,
    )
    # Metal drip-edge flashing strips along both front and back outer edges of the sill
    for side in (-1.0, 1.0):
        add_box(
            bm,
            center=(0.0, side * (TOTAL_DEPTH * 0.5 - 0.012), SILL_H - 0.010),
            size=(TOTAL_WIDTH - 0.004, 0.026, 0.022),
            mat_idx=MAT_RUST_STEEL,
            bevel=0.0,
            uv_vertical=False,
        )

    # 2. OUTER STRUCTURAL STEEL FRAME (header + left/right jambs + inner stepped rebate)
    # Header lintel (Z: 1.105..1.180, width 2.78m, depth 0.26m)
    add_box(
        bm,
        center=(0.0, 0.0, TOTAL_HEIGHT - HEADER_H * 0.5),
        size=(TOTAL_WIDTH, FRAME_DEPTH + 0.02, HEADER_H),
        mat_idx=MAT_FRAME_METAL,
        bevel=0.006,
        uv_vertical=False,
    )
    # Header underside inner stop lip (creates recessed sash shadow line)
    add_box(
        bm,
        center=(0.0, 0.0, header_bottom - 0.010),
        size=(TOTAL_WIDTH - JAMB_W * 2.0, 0.08, 0.020),
        mat_idx=MAT_FRAME_METAL,
        bevel=0.0,
        uv_vertical=False,
    )

    # Left & right outer steel jambs
    for side in (-1.0, 1.0):
        jamb_cx = side * (HALF_W - JAMB_W * 0.5)
        add_box(
            bm,
            center=(jamb_cx, 0.0, jamb_mid_z),
            size=(JAMB_W, FRAME_DEPTH, jamb_height),
            mat_idx=MAT_FRAME_METAL,
            bevel=0.005,
            uv_vertical=True,
        )
        # Inner sash stop rebate along each jamb
        stop_cx = side * (HALF_W - JAMB_W - 0.012)
        add_box(
            bm,
            center=(stop_cx, 0.0, jamb_mid_z),
            size=(0.024, 0.085, jamb_height),
            mat_idx=MAT_FRAME_METAL,
            bevel=0.0,
            uv_vertical=True,
        )

    # 3. SIDE MULLION POSTS (leave center [-0.83, +0.83] = 1.66m clear for jumping)
    for side in (-1.0, 1.0):
        mx = side * MULLION_X
        # Steel core post
        add_box(
            bm,
            center=(mx, 0.0, jamb_mid_z),
            size=(MULLION_W, 0.11, jamb_height),
            mat_idx=MAT_FRAME_METAL,
            bevel=0.004,
            uv_vertical=True,
        )
        # Weathered wood inner sash casing on the outer side of the mullion
        wood_cx = mx + side * (MULLION_W * 0.5 + 0.014)
        add_box(
            bm,
            center=(wood_cx, 0.0, jamb_mid_z),
            size=(0.028, 0.075, jamb_height - 0.01),
            mat_idx=MAT_WOOD,
            bevel=0.0,
            uv_vertical=True,
        )

    # 4. SIDE BAY TRANSOMS & BROKEN / OPEN CASEMENT DETAILS
    bay_inner_x = MULLION_X + MULLION_W * 0.5 + 0.028  # 0.918
    bay_outer_x = HALF_W - JAMB_W - 0.024  # 1.271
    bay_w = bay_outer_x - bay_inner_x  # 0.353
    bay_cx = (bay_inner_x + bay_outer_x) * 0.5  # 1.0945

    # Left side bay (-X): upper & lower horizontal transoms + snapped diagonal muntin
    add_box(
        bm,
        center=(-bay_cx, 0.0, 0.72),
        size=(bay_w, 0.065, 0.045),
        mat_idx=MAT_WOOD,
        bevel=0.0,
        uv_vertical=False,
    )
    add_box(
        bm,
        center=(-bay_cx, 0.0, 0.36),
        size=(bay_w, 0.065, 0.042),
        mat_idx=MAT_WOOD,
        bevel=0.0,
        uv_vertical=False,
    )
    # Vertical wood glazing bar in top-left pane (intact)
    add_box(
        bm,
        center=(-bay_cx, 0.0, 0.912),
        size=(0.032, 0.048, 0.355),
        mat_idx=MAT_WOOD,
        bevel=0.0,
        uv_vertical=True,
    )
    # Broken/tilted lower muntin shard in bottom-left pane
    add_box(
        bm,
        center=(-bay_cx + 0.02, 0.008, 0.21),
        size=(0.032, 0.044, 0.26),
        mat_idx=MAT_WOOD,
        bevel=0.0,
        rot_euler=(0.06, 0.24, 0.0),
        uv_vertical=True,
    )

    # Right side bay (+X): upper transom + busted/sagging lower cross-bar
    add_box(
        bm,
        center=(bay_cx, 0.0, 0.72),
        size=(bay_w, 0.065, 0.045),
        mat_idx=MAT_WOOD,
        bevel=0.0,
        uv_vertical=False,
    )
    # Sagging/broken wooden crossbar angled down from right jamb
    add_box(
        bm,
        center=(bay_cx + 0.03, -0.015, 0.34),
        size=(bay_w * 0.82, 0.055, 0.040),
        mat_idx=MAT_WOOD,
        bevel=0.0,
        rot_euler=(0.0, -0.18, 0.08),
        uv_vertical=False,
    )
    # Snapped upper muntin stub hanging from header in top-right pane
    add_box(
        bm,
        center=(bay_cx, 0.0, 0.99),
        size=(0.032, 0.046, 0.20),
        mat_idx=MAT_WOOD,
        bevel=0.0,
        rot_euler=(0.0, 0.07, 0.0),
        uv_vertical=True,
    )

    # 5. CORNER L-GUSSET BRACKETS + BOLT HEADS (front and back faces, all 4 corners)
    bracket_t = 0.014
    bracket_w = 0.055
    bracket_arm = 0.19
    for y_side in (-1.0, 1.0):
        by = y_side * (FRAME_DEPTH * 0.5 + bracket_t * 0.5 - 0.002)
        bolt_y = y_side * (FRAME_DEPTH * 0.5 + bracket_t + 0.004)
        for x_side in (-1.0, 1.0):
            # Top corner L-bracket
            top_x_arm = x_side * (HALF_W - bracket_arm * 0.5 - 0.01)
            top_z_arm = TOTAL_HEIGHT - HEADER_H * 0.5
            add_box(
                bm,
                center=(top_x_arm, by, top_z_arm),
                size=(bracket_arm, bracket_t, bracket_w),
                mat_idx=MAT_RUST_STEEL,
                bevel=0.0,
            )
            add_box(
                bm,
                center=(x_side * (HALF_W - JAMB_W * 0.5), by, TOTAL_HEIGHT - bracket_arm * 0.5 - 0.01),
                size=(bracket_w, bracket_t, bracket_arm),
                mat_idx=MAT_RUST_STEEL,
                bevel=0.0,
            )
            # Bottom corner L-bracket (anchors jamb to sill)
            bot_z = SILL_H + bracket_arm * 0.5
            add_box(
                bm,
                center=(x_side * (HALF_W - JAMB_W * 0.5), by, bot_z),
                size=(bracket_w, bracket_t, bracket_arm),
                mat_idx=MAT_RUST_STEEL,
                bevel=0.0,
            )
            # Chunky hex bolts on top & bottom brackets
            add_hex_prism(
                bm,
                center=(x_side * (HALF_W - 0.155), bolt_y, top_z_arm),
                radius=0.011,
                depth=0.012,
                axis="Y",
                mat_idx=MAT_RUST_STEEL,
                segments=6,
            )
            add_hex_prism(
                bm,
                center=(x_side * (HALF_W - JAMB_W * 0.5), bolt_y, TOTAL_HEIGHT - 0.155),
                radius=0.011,
                depth=0.012,
                axis="Y",
                mat_idx=MAT_RUST_STEEL,
                segments=6,
            )
            add_hex_prism(
                bm,
                center=(x_side * (HALF_W - JAMB_W * 0.5), bolt_y, SILL_H + 0.13),
                radius=0.011,
                depth=0.012,
                axis="Y",
                mat_idx=MAT_RUST_STEEL,
                segments=6,
            )

    # 6. HEAVY INDUSTRIAL BARREL HINGES & CORRODED LATCH HARDWARE ON MULLIONS
    for side in (-1.0, 1.0):
        hx = side * (MULLION_X - MULLION_W * 0.5 - 0.014)
        for hz in (0.28, 0.88):
            # Cylindrical hinge barrel
            add_hex_prism(
                bm,
                center=(hx, -0.045, hz),
                radius=0.013,
                depth=0.085,
                axis="Z",
                mat_idx=MAT_RUST_STEEL,
                segments=8,
            )
            # Hinge strap plate wrapped onto mullion face
            add_box(
                bm,
                center=(side * MULLION_X, -0.058, hz),
                size=(MULLION_W + 0.012, 0.010, 0.036),
                mat_idx=MAT_RUST_STEEL,
                bevel=0.0,
            )

    # Corroded latch handle stub on right mullion (interior side)
    add_box(
        bm,
        center=(MULLION_X, -0.062, 0.58),
        size=(0.034, 0.014, 0.11),
        mat_idx=MAT_RUST_STEEL,
        bevel=0.0,
    )
    add_box(
        bm,
        center=(MULLION_X - 0.025, -0.082, 0.56),
        size=(0.065, 0.018, 0.020),
        mat_idx=MAT_RUST_STEEL,
        bevel=0.0,
        rot_euler=(0.0, 0.25, 0.0),
    )

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    # Clean box-projected world-scale UVs (1 UV unit = 1 meter; grain runs along V)
    uv_layer = bm.loops.layers.uv.new("UVMap")
    uv_scale = 1.0
    for face in bm.faces:
        n = face.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        vertical = bool(face.tag)
        for loop in face.loops:
            co: Vector = loop.vert.co
            if az >= ax and az >= ay:
                u, v = co.y * uv_scale, co.x * uv_scale
            elif ay >= ax and ay >= az:
                if vertical:
                    u, v = co.x * uv_scale, co.z * uv_scale
                else:
                    u, v = co.z * uv_scale, co.x * uv_scale
            else:
                if vertical:
                    u, v = co.y * uv_scale, co.z * uv_scale
                else:
                    u, v = co.z * uv_scale, co.y * uv_scale
            loop[uv_layer].uv = (u, v)

    mesh = bpy.data.meshes.new("WindowFrameKitMesh")
    bm.to_mesh(mesh)
    bm.free()

    for mat_name, folder_slug in MAT_DEFS:
        mesh.materials.append(load_pbr_material(mat_name, folder_slug))

    obj = bpy.data.objects.new("WindowFrameKit", mesh)
    bpy.context.collection.objects.link(obj)
    obj.location = (0.0, 0.0, 0.0)
    obj.scale = (1.0, 1.0, 1.0)
    return obj


def write_manifest(obj: bpy.types.Object) -> None:
    """Write BellaSDK asset_manifest.json for /3d QA gate."""
    mesh: bpy.types.Mesh = obj.data
    mesh.calc_loop_triangles()
    tri_count = len(mesh.loop_triangles)
    dims = obj.dimensions
    # Exported to Godot with +Y up: Godot (X, Y, Z) = Blender (X, Z, Y)
    manifest = {
        "slug": SLUG,
        "source": "procedural_bpy",
        "glb": f"assets/models/{SLUG}/{SLUG}.glb",
        "materials": [
            "assets/materials/painted_industrial_metal/painted_industrial_metal.tres",
            "assets/materials/dark_weathered_wood/dark_weathered_wood.tres",
            "assets/materials/rusted_steel/rusted_steel.tres",
        ],
        "tri_count": tri_count,
        "tri_budget": 2000,
        "uv_layers": len(mesh.uv_layers),
        "dimensions_m": {
            "x": round(float(dims.x), 4),
            "y": round(float(dims.z), 4),
            "z": round(float(dims.y), 4),
        },
        "origin_godot": "bottom-center (X=0, Y=0 sill bottom, Z=0 frame center)",
        "clear_opening_m": {
            "width_x": 1.66,
            "height_y": 1.05,
            "y_range": [0.055, 1.105],
        },
        "collision_hint": "4x BoxShape3D (left jamb+bay, right jamb+bay, sill, header)",
        "layer": "Layer 1 Environment",
    }
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(
        f"[Manifest] Wrote {MANIFEST_PATH} "
        f"(tris={tri_count}, uv_layers={len(mesh.uv_layers)}, "
        f"godot_dims=({dims.x:.3f}, {dims.z:.3f}, {dims.y:.3f}))"
    )


def main() -> None:
    """Clean scene, build window frame kit, write manifest, export Godot GLB."""
    clean_scene()
    obj = build_window_frame_kit()
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    write_manifest(obj)
    export_godot_glb(OUTPUT_GLB, export_animations=False)


if __name__ == "__main__":
    main()
