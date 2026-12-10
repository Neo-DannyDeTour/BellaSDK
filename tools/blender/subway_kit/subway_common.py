"""Shared snap constants, PBR material loader, and GLB/manifest exporter for Subway Tunnels kit."""

from __future__ import annotations

import json
from pathlib import Path
import sys
import bpy
from mathutils import Vector

BLENDER_TOOLS_DIR: Path = Path(__file__).resolve().parents[1]
if str(BLENDER_TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(BLENDER_TOOLS_DIR))

from common.exporter import clean_scene, export_godot_glb  # noqa: E402
from common.garage_pbr import (  # noqa: E402
    apply_metric_box_uv,
    bevel_sharp_edges,
    load_project_pbr,
)

REPO_ROOT: Path = Path(__file__).resolve().parents[3]
OUTPUT_ROOT: Path = REPO_ROOT / "assets" / "models" / "subway_kit"

# --- Canonical Snap Grid (meters, Blender -Y = Godot -Z forward) ---
MAIN_BORE_WIDTH: float = 8.0
MAIN_BORE_INNER_RADIUS: float = 3.0
MAIN_BORE_HEIGHT: float = 6.6
MAIN_BORE_LEN: float = 6.0

BIG_ARCH_WIDTH: float = 10.0
BIG_ARCH_HEIGHT: float = 7.8
BIG_ARCH_LEN: float = 4.0

SMALL_TUNNEL_W: float = 4.0
SMALL_TUNNEL_H: float = 4.0
SMALL_TUNNEL_LEN: float = 2.0

VSH_SIZE: float = 8.0
VSH_H: float = 3.0

FLOOR_H: float = 3.5
CORRIDOR_W: float = 2.4
RAIL_GAUGE: float = 1.52

SERVICE_DOOR_W: float = 1.1
SERVICE_DOOR_H: float = 2.1
HERMETIC_DOOR_W: float = 1.4
HERMETIC_DOOR_H: float = 2.3
HERMETIC_GATE_W: float = 4.8
HERMETIC_GATE_H: float = 3.6

# Role -> (material_slug, metallic_fallback, roughness_fallback)
SUBWAY_MATERIALS: dict[str, tuple[str, float, float]] = {
    "concrete_stained": ("factory_stained_concrete", 0.0, 0.85),
    "concrete_rough": ("aggregate_concrete", 0.0, 0.90),
    "floor_slab": ("factory_floor_slab", 0.0, 0.78),
    "wet_masonry": ("wet_sewer_masonry", 0.0, 0.45),
    "hazard_concrete": ("hazard_striped_concrete", 0.0, 0.75),
    "rusted_steel": ("rusted_steel", 0.85, 0.55),
    "rail_steel": ("rail_weathered_steel", 0.88, 0.42),
    "timber_sleeper": ("silo_timber_beam", 0.0, 0.88),
    "diamond_plate": ("steel_diamond_plate", 0.85, 0.45),
    "painted_metal": ("painted_industrial_metal", 0.75, 0.50),
    "red_enamel": ("chipped_red_enamel_metal", 0.70, 0.45),
    "lattice_grate": ("galvanized_lattice_steel", 0.85, 0.40),
    "wall_tile": ("grimy_square_wall_tile", 0.0, 0.35),
    "cable_rubber": ("ribbed_black_cable_rubber", 0.0, 0.72),
    "conduit_metal": ("conduit_ribbed_metal", 0.82, 0.48),
    "galvanized_steel": ("weathered_galvanized_steel", 0.85, 0.42),
    "truss_steel": ("pillar_rusted_truss_steel", 0.85, 0.55),
    "safety_orange": ("pvc_safety_orange", 0.0, 0.52),
    "charcoal_plastic": ("molded_charcoal_plastic", 0.0, 0.58),
    "table_wood": ("industrial_table_wood", 0.0, 0.78),
    "crate_wood": ("weathered_olive_crate_wood", 0.0, 0.86),
    "olive_metal": ("olive_drab_ammo_metal", 0.80, 0.52),
    "dark_wood": ("dark_weathered_wood", 0.0, 0.82),
    "brass": ("tarnished_brass", 0.90, 0.38),
}


def get_mat(role: str) -> bpy.types.Material:
    """Return a cached BellaSDK PBR material for the given subway material role."""
    if role not in SUBWAY_MATERIALS:
        raise KeyError(f"Unknown subway material role: {role}")
    mat_name = f"M_subway_{role}"
    existing = bpy.data.materials.get(mat_name)
    if existing is not None:
        return existing
    slug, metallic_fb, rough_fb = SUBWAY_MATERIALS[role]
    normal_strength = 0.1 if role == "painted_metal" else 0.22
    return load_project_pbr(
        slug=slug,
        mat_name=mat_name,
        metallic_fallback=metallic_fb,
        roughness_fallback=rough_fb,
        normal_strength=normal_strength,
    )


def reset_scene() -> None:
    """Clear the Blender scene for the next modular asset."""
    clean_scene()


def set_smooth_by_angle(obj: bpy.types.Object, angle_deg: float = 38.0) -> None:
    """Apply smooth shading to shallow edges and EdgeSplit for Blender 5.3 compatibility."""
    if obj.type != "MESH" or obj.data is None:
        return
    for poly in obj.data.polygons:
        poly.use_smooth = True
    mod = obj.modifiers.new(name="EdgeSplit", type="EDGE_SPLIT")
    mod.split_angle = angle_deg * 3.141592653589793 / 180.0
    mod.use_edge_angle = True


def _tri_count(objs: list[bpy.types.Object]) -> int:
    """Compute triangulated polygon count across mesh objects (including modifiers)."""
    depsgraph = bpy.context.evaluated_depsgraph_get()
    total = 0
    for obj in objs:
        if obj.type != "MESH" or obj.data is None:
            continue
        eval_obj = obj.evaluated_get(depsgraph)
        mesh = eval_obj.to_mesh()
        mesh.calc_loop_triangles()
        total += len(mesh.loop_triangles)
        eval_obj.to_mesh_clear()
    return total


def _world_bounds(objs: list[bpy.types.Object]) -> tuple[list[float], list[float], list[float]]:
    """Return (min_xyz, max_xyz, size_xyz) in world space."""
    mins = Vector((1e9, 1e9, 1e9))
    maxs = Vector((-1e9, -1e9, -1e9))
    for obj in objs:
        if obj.type != "MESH":
            continue
        for corner in obj.bound_box:
            w = obj.matrix_world @ Vector(corner)
            mins.x = min(mins.x, w.x)
            mins.y = min(mins.y, w.y)
            mins.z = min(mins.z, w.z)
            maxs.x = max(maxs.x, w.x)
            maxs.y = max(maxs.y, w.y)
            maxs.z = max(maxs.z, w.z)
    size = maxs - mins
    return (
        [round(mins.x, 4), round(mins.y, 4), round(mins.z, 4)],
        [round(maxs.x, 4), round(maxs.y, 4), round(maxs.z, 4)],
        [round(size.x, 4), round(size.y, 4), round(size.z, 4)],
    )


def finalize_and_export(
    objs: list[bpy.types.Object],
    category: str,
    slug: str,
    tri_budget: int,
    collision_hint: str,
    layer: str,
    tiles_per_m: float = 0.5,
) -> Path:
    """UV, validate budgets, export GLB, and write asset_manifest.json."""
    mesh_objs = [o for o in objs if o.type == "MESH" and o.data is not None]
    if not mesh_objs:
        raise ValueError(f"No mesh objects supplied for {category}/{slug}")

    bpy.ops.object.select_all(action="DESELECT")
    for obj in mesh_objs:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = mesh_objs[0]
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)

    for obj in mesh_objs:
        if len(obj.data.uv_layers) == 0:
            apply_metric_box_uv(obj, tiles_per_m=tiles_per_m)

    tris = _tri_count(mesh_objs)
    if tris > tri_budget:
        raise ValueError(
            f"[{category}/{slug}] tri_count={tris} exceeds budget={tri_budget}"
        )

    uv_layers = min(len(o.data.uv_layers) for o in mesh_objs)
    bmin, bmax, dims = _world_bounds(mesh_objs)
    mats = sorted(
        {m.name for o in mesh_objs for m in o.data.materials if m is not None}
    )

    out_dir = OUTPUT_ROOT / category / slug
    out_dir.mkdir(parents=True, exist_ok=True)
    glb_path = out_dir / f"{slug}.glb"

    bpy.ops.object.select_all(action="DESELECT")
    for obj in mesh_objs:
        obj.select_set(True)
    export_godot_glb(
        filepath=glb_path,
        export_animations=False,
        apply_modifiers=True,
        only_selected=True,
        save_blend=False,
    )

    manifest = {
        "slug": slug,
        "category": category,
        "glb": str(glb_path.relative_to(REPO_ROOT)),
        "tri_count": tris,
        "tri_budget": tri_budget,
        "uv_layers": uv_layers,
        "dimensions_m": {"x": dims[0], "y": dims[1], "z": dims[2]},
        "bounds_min_m": bmin,
        "bounds_max_m": bmax,
        "collision_hint": collision_hint,
        "layer": layer,
        "materials": mats,
    }
    manifest_path = out_dir / "asset_manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(
        f"[SubwayKit] Exported {category}/{slug}: "
        f"tris={tris}/{tri_budget}, dims=({dims[0]:.2f}, {dims[1]:.2f}, {dims[2]:.2f})m"
    )
    return glb_path
