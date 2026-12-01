"""Procedural 5-Tier Molded Plastic Utility Shelf (2.0m H x 1.0m W x 0.45m D).

Matches user reference:
- Dark charcoal injection-molded polypropylene utility shelving unit
- Exact dimensions: W = 1.000m (X), D = 0.450m (Y), H = 2.000m (Z), min_z = 0.0
- 5 ventilated rectangular-grid shelf decks with thick perimeter rims & corner collars
- 4 tubular corner posts with flared bottom feet
- Real cut-through grid slots via non-coplanar rib matrix (<= 3,500 tris)
- World-scale box UVs (0.5m tile span) for molded_charcoal_plastic PBR material

Usage:
    /snap/bin/blender --background --python tools/blender/props/plastic_utility_shelf.py
"""

from __future__ import annotations

import json
import math
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

REPO_ROOT: Path = Path(__file__).resolve().parents[3]
SLUG: str = "plastic_utility_shelf"
NODE_NAME: str = "PlasticUtilityShelf"
MAT_SLUG: str = "molded_charcoal_plastic"
MAT_NAME: str = "M_MoldedCharcoalPlastic"
OUT_DIR: Path = REPO_ROOT / "assets" / "models" / SLUG
MAT_TEX_DIR: Path = REPO_ROOT / "assets" / "materials" / MAT_SLUG / "textures"

# Exact target dimensions (meters, Blender Z-up)
WIDTH_X: float = 1.000
DEPTH_Y: float = 0.450
HEIGHT_Z: float = 2.000
UV_TILE_M: float = 0.500

FOOT_H: float = 0.032
DECK_H: float = 0.056
NUM_TIERS: int = 5
TRI_BUDGET: int = 3500


def _clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def _add_box(bm: bmesh.types.BMesh, center: tuple[float, float, float], size: tuple[float, float, float]) -> None:
    mat = Matrix.Translation(Vector(center)) @ Matrix.Diagonal((size[0], size[1], size[2], 1.0))
    bmesh.ops.create_cube(bm, size=1.0, matrix=mat)


def _add_cylinder(
    bm: bmesh.types.BMesh,
    center: tuple[float, float, float],
    r_bot: float,
    r_top: float,
    height: float,
    segments: int = 12,
) -> None:
    mat = Matrix.Translation(Vector(center))
    bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segments,
        radius1=r_bot,
        radius2=r_top,
        depth=height,
        matrix=mat,
    )


def _apply_box_uvs(bm: bmesh.types.BMesh, tile_m: float) -> None:
    uv_layer = bm.loops.layers.uv.verify()
    inv_tile = 1.0 / tile_m
    for face in bm.faces:
        n = face.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in face.loops:
            co = loop.vert.co
            if az >= ax and az >= ay:
                u, v = co.x * inv_tile, co.y * inv_tile
            elif ax >= ay and ax >= az:
                u, v = co.y * inv_tile, co.z * inv_tile
            else:
                u, v = co.x * inv_tile, co.z * inv_tile
            loop[uv_layer].uv = (u, v)


def _build_shelf_mesh() -> bpy.types.Mesh:
    bm = bmesh.new()

    hx = WIDTH_X * 0.5  # 0.500
    hy = DEPTH_Y * 0.5  # 0.225

    # Corner post XY centers (collar radius 0.030m fits flush inside 1.000m x 0.450m)
    collar_r = 0.030
    post_r = 0.019
    post_x = hx - collar_r  # 0.470
    post_y = hy - collar_r  # 0.195

    # Tier bottom Z positions: lowest at FOOT_H, highest top flush at HEIGHT_Z
    z_first = FOOT_H
    z_last = HEIGHT_Z - DECK_H
    tier_step = (z_last - z_first) / float(NUM_TIERS - 1)
    tier_bottoms = [z_first + i * tier_step for i in range(NUM_TIERS)]

    # 1. Four tubular corner posts + flared bottom feet
    post_z_bot = FOOT_H + 0.010
    post_z_top = HEIGHT_Z - 0.010
    post_h = post_z_top - post_z_bot
    post_zc = 0.5 * (post_z_bot + post_z_top)

    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            px = sx * post_x
            py = sy * post_y
            # Main tubular post
            _add_cylinder(bm, (px, py, post_zc), post_r, post_r, post_h, segments=12)
            # Flared tapered foot cap (z = 0.000 .. FOOT_H)
            _add_cylinder(bm, (px, py, FOOT_H * 0.5), 0.016, 0.023, FOOT_H, segments=12)

    # 2. Five ventilated molded shelf decks
    rim_t = 0.026
    rim_lip_h = 0.006
    inner_x = WIDTH_X - 2.0 * collar_r
    inner_y = DEPTH_Y - 2.0 * collar_r
    grid_span_x = WIDTH_X - 2.0 * rim_t - 0.002
    grid_span_y = DEPTH_Y - 2.0 * rim_t - 0.002

    # Grid rib counts (creates 6 rows x 12 cols of crisp rectangular ventilation slots)
    n_long_ribs = 5  # parallel to X
    n_trans_ribs = 11  # parallel to Y

    for z_bot in tier_bottoms:
        z_top = z_bot + DECK_H
        z_mid = z_bot + DECK_H * 0.5

        # 2a. Four rounded corner collars
        for sx in (-1.0, 1.0):
            for sy in (-1.0, 1.0):
                _add_cylinder(
                    bm,
                    (sx * post_x, sy * post_y, z_mid),
                    collar_r,
                    collar_r,
                    DECK_H,
                    segments=10,
                )

        # 2b. Outer perimeter rim rails spanning between corner collars
        # Front & back long rails (along X)
        for sy in (-1.0, 1.0):
            ry = sy * (hy - rim_t * 0.5)
            _add_box(bm, (0.0, ry, z_mid), (inner_x, rim_t, DECK_H))
            # Subtle top/bottom molded edge bead on front/back rim
            _add_box(bm, (0.0, sy * (hy - 0.004), z_top - rim_lip_h * 0.5), (inner_x, 0.008, rim_lip_h))
        # Left & right short rails (along Y)
        for sx in (-1.0, 1.0):
            rx = sx * (hx - rim_t * 0.5)
            _add_box(bm, (rx, 0.0, z_mid), (rim_t, inner_y, DECK_H))

        # 2c. Ventilated grid deck (recessed slightly below top rim edge, non-coplanar rib heights)
        grid_zc = z_top - 0.018
        # Longitudinal ribs (along X)
        for i in range(n_long_ribs):
            frac = (i + 1) / float(n_long_ribs + 1)
            gy = -grid_span_y * 0.5 + frac * grid_span_y
            _add_box(bm, (0.0, gy, grid_zc), (grid_span_x, 0.011, 0.018))
        # Transverse ribs (along Y, slightly thinner in Z to avoid coplanar Z-fighting)
        for j in range(n_trans_ribs):
            frac = (j + 1) / float(n_trans_ribs + 1)
            gx = -grid_span_x * 0.5 + frac * grid_span_x
            _add_box(bm, (gx, 0.0, grid_zc), (0.011, grid_span_y, 0.014))

        # 2d. Under-deck center structural rib along X for realistic molded stiffness
        _add_box(bm, (0.0, 0.0, z_bot + 0.014), (grid_span_x, 0.016, 0.022))

    # Clean up normals, triangulate, and compute world-scale box UVs
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    _apply_box_uvs(bm, UV_TILE_M)

    mesh = bpy.data.meshes.new(NODE_NAME)
    bm.to_mesh(mesh)
    bm.free()

    # Smooth shading only on curved faces (auto-smooth via sharp angle equivalent using normals)
    mesh.update()
    return mesh


def _create_material() -> bpy.types.Material:
    mat = bpy.data.materials.new(name=MAT_NAME)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    out.location = (400, 0)
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (100, 0)
    bsdf.inputs["Base Color"].default_value = (0.055, 0.058, 0.062, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.62
    bsdf.inputs["Metallic"].default_value = 0.0
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    albedo_path = MAT_TEX_DIR / f"{MAT_SLUG}_albedo.png"
    normal_path = MAT_TEX_DIR / f"{MAT_SLUG}_normal.png"
    orm_path = MAT_TEX_DIR / f"{MAT_SLUG}_orm.png"

    if albedo_path.is_file():
        tex_alb = nt.nodes.new("ShaderNodeTexImage")
        tex_alb.location = (-350, 220)
        tex_alb.image = bpy.data.images.load(str(albedo_path))
        tex_alb.image.colorspace_settings.name = "sRGB"
        nt.links.new(tex_alb.outputs["Color"], bsdf.inputs["Base Color"])

    if orm_path.is_file():
        tex_orm = nt.nodes.new("ShaderNodeTexImage")
        tex_orm.location = (-350, -40)
        tex_orm.image = bpy.data.images.load(str(orm_path))
        tex_orm.image.colorspace_settings.name = "Non-Color"
        sep = nt.nodes.new("ShaderNodeSeparateColor")
        sep.location = (-100, -40)
        nt.links.new(tex_orm.outputs["Color"], sep.inputs["Color"])
        nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
        nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])

    if normal_path.is_file():
        tex_nrm = nt.nodes.new("ShaderNodeTexImage")
        tex_nrm.location = (-350, -320)
        tex_nrm.image = bpy.data.images.load(str(normal_path))
        tex_nrm.image.colorspace_settings.name = "Non-Color"
        nrm_map = nt.nodes.new("ShaderNodeNormalMap")
        nrm_map.location = (-100, -320)
        nrm_map.inputs["Strength"].default_value = 0.85
        nt.links.new(tex_nrm.outputs["Color"], nrm_map.inputs["Color"])
        nt.links.new(nrm_map.outputs["Normal"], bsdf.inputs["Normal"])

    return mat


def main() -> None:
    _clear_scene()
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    mesh = _build_shelf_mesh()
    obj = bpy.data.objects.new(NODE_NAME, mesh)
    bpy.context.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)

    mat = _create_material()
    obj.data.materials.append(mat)

    # Verify bounds (Blender X=W, Y=D, Z=H -> Godot X=W, Y=H, Z=D)
    bpy.context.view_layer.update()
    bbox = [obj.matrix_world @ Vector(c) for c in obj.bound_box]
    min_x = min(v.x for v in bbox)
    max_x = max(v.x for v in bbox)
    min_y = min(v.y for v in bbox)
    max_y = max(v.y for v in bbox)
    min_z = min(v.z for v in bbox)
    max_z = max(v.z for v in bbox)

    tri_count = sum(len(p.vertices) - 2 for p in mesh.polygons)
    uv_layers = len(mesh.uv_layers)

    glb_path = OUT_DIR / f"{SLUG}.glb"
    bpy.ops.export_scene.gltf(
        filepath=str(glb_path),
        export_format="GLB",
        use_selection=True,
        export_apply=True,
        export_yup=True,
        export_materials="EXPORT",
        export_texcoords=True,
        export_normals=True,
    )

    dims_godot = [round(max_x - min_x, 4), round(max_z - min_z, 4), round(max_y - min_y, 4)]
    manifest = {
        "prop_slug": SLUG,
        "tri_count": tri_count,
        "tri_budget": TRI_BUDGET,
        "uv_layers": uv_layers,
        "min_y": round(min_z, 4),
        "dimensions_m": dims_godot,
        "layer": "Layer 1 Environment",
        "target_layer": "Layer 1 Environment",
        "collision_hint": "BoxShape3D",
        "generator": "procedural_bpy",
        "material": f"res://assets/materials/{MAT_SLUG}/{MAT_SLUG}.tres",
        "mesh": f"res://assets/models/{SLUG}/{SLUG}.glb",
    }
    manifest_path = OUT_DIR / "asset_manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

    print(
        f"[plastic_utility_shelf] Exported {glb_path} | tris={tri_count}/{TRI_BUDGET} "
        f"| uv_layers={uv_layers} | dims_m(W,H,D)={dims_godot} | min_y={round(min_z, 4)}"
    )
    assert uv_layers >= 1, "Missing UV layer"
    assert tri_count <= TRI_BUDGET, f"Tri count {tri_count} exceeds budget {TRI_BUDGET}"
    assert math.isclose(dims_godot[0], WIDTH_X, abs_tol=0.002), f"Width mismatch: {dims_godot[0]}"
    assert math.isclose(dims_godot[1], HEIGHT_Z, abs_tol=0.002), f"Height mismatch: {dims_godot[1]}"
    assert math.isclose(dims_godot[2], DEPTH_Y, abs_tol=0.002), f"Depth mismatch: {dims_godot[2]}"


if __name__ == "__main__":
    main()
