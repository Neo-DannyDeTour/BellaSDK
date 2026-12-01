"""Procedural Blender generator for 1.5m x 1.5m Floor Grate Door.

Exports `assets/models/floor_grate_door/floor_grate_door.glb` with two named
meshes for runtime articulation in Godot:
  - `DoorFrame`: Static 1.5m x 1.5m outer steel rim/collar frame, inner seat
    lip, corner bolt plates, and hinge barrels. Origin at (0, 0, 0).
  - `DoorLeaf`: Hinged grate leaf with pivot at (0, -0.75, 0.055) in Blender
    (Godot `(0, 0.055, 0.75)`), so `rotation.x` swings open 90 deg upward.
    Includes heavy yellow-painted steel border frame, open see-through steel
    grate bars, and welded metal grab handles on both side edges.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

_TOOL_DIR = Path(__file__).resolve().parent.parent
if str(_TOOL_DIR) not in sys.path:
    sys.path.insert(0, str(_TOOL_DIR))

import bmesh
import bpy
from common.exporter import clean_scene, export_godot_glb
from common.materials import create_pbr_material
from mathutils import Vector

# Dimensions (meters)
OPENING_SIZE = 1.50
RIM_WIDTH = 0.09
RIM_HEIGHT = 0.06
LEAF_CLEARANCE = 0.01
LEAF_SIZE = OPENING_SIZE - LEAF_CLEARANCE * 2.0  # 1.48m
LEAF_FRAME_W = 0.08
LEAF_THICKNESS = 0.045
HINGE_Y = -OPENING_SIZE * 0.5  # -0.75m in Blender -> +0.75m Z in Godot
HINGE_Z = 0.055
BEVEL_OFFSET = 0.0025
UV_TILE_METERS = 1.0


def _load_image_if_exists(path: Path) -> bpy.types.Image | None:
    if path.is_file():
        return bpy.data.images.load(str(path.resolve()), check_existing=True)
    return None


def _add_beveled_box(
    bm: bmesh.types.BMesh,
    center: Vector,
    size: Vector,
    mat_idx: int,
    bevel: float = BEVEL_OFFSET,
) -> None:
    """Create an axis-aligned box with optional chamfered edges."""
    res = bmesh.ops.create_cube(bm, size=1.0)
    verts = res["verts"]
    bmesh.ops.scale(bm, vec=size, verts=verts)
    bmesh.ops.translate(bm, vec=center, verts=verts)

    vert_set = set(verts)
    faces = [f for f in bm.faces if all(v in vert_set for v in f.verts)]
    for f in faces:
        f.material_index = mat_idx

    if bevel > 0.0:
        edges = [e for e in bm.edges if all(v in vert_set for v in e.verts)]
        bmesh.ops.bevel(
            bm,
            geom=edges,
            offset=bevel,
            segments=1,
            profile=0.5,
            affect="EDGES",
        )


def _box_project_uvs(bm: bmesh.types.BMesh, tile_meters: float = UV_TILE_METERS) -> None:
    """Assign world-space metric box UVs to all faces."""
    uv_layer = bm.loops.layers.uv.verify()
    scale = 1.0 / tile_meters
    for face in bm.faces:
        n = face.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in face.loops:
            co = loop.vert.co
            if ax >= ay and ax >= az:
                u, v = co.y * scale, co.z * scale
            elif ay >= ax and ay >= az:
                u, v = co.x * scale, co.z * scale
            else:
                u, v = co.x * scale, co.y * scale
            loop[uv_layer].uv = (u, v)


def _finalize_mesh(
    bm: bmesh.types.BMesh,
    name: str,
    materials: list[bpy.types.Material],
    location: Vector = Vector((0.0, 0.0, 0.0)),
) -> bpy.types.Object:
    """Recalculate normals, project UVs, triangulate, and create a scene object."""
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    _box_project_uvs(bm, UV_TILE_METERS)
    bmesh.ops.triangulate(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new(f"SM_{name}")
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(name, mesh)
    obj.location = location
    bpy.context.collection.objects.link(obj)
    for mat in materials:
        obj.data.materials.append(mat)
    return obj


def _create_materials(project_root: Path) -> dict[str, bpy.types.Material]:
    """Create PBR materials for frame, yellow border, grate bars, and handles."""
    paint_dir = project_root / "assets/materials/painted_industrial_metal/textures"
    steel_dir = project_root / "assets/materials/galvanized_lattice_steel/textures"
    rust_dir = project_root / "assets/materials/rusted_steel/textures"

    mat_frame = create_pbr_material(
        name="M_FloorGrateFrame",
        base_color=(0.20, 0.22, 0.24, 1.0),
        metallic=0.80,
        roughness=0.55,
        base_color_image=_load_image_if_exists(rust_dir / "rusted_steel_albedo.png"),
        roughness_image=_load_image_if_exists(rust_dir / "rusted_steel_roughness.png"),
        normal_image=_load_image_if_exists(rust_dir / "rusted_steel_normal.png"),
        normal_strength=0.2,
    )

    mat_yellow = create_pbr_material(
        name="M_FloorGrateYellow",
        base_color=(0.88, 0.64, 0.08, 1.0),
        metallic=0.25,
        roughness=0.45,
        base_color_image=_load_image_if_exists(paint_dir / "painted_industrial_metal_albedo.png"),
        roughness_image=_load_image_if_exists(paint_dir / "painted_industrial_metal_roughness.png"),
        normal_image=_load_image_if_exists(paint_dir / "painted_industrial_metal_normal.png"),
        normal_strength=0.2,
    )

    mat_grate = create_pbr_material(
        name="M_FloorGrateBars",
        base_color=(0.32, 0.34, 0.36, 1.0),
        metallic=0.88,
        roughness=0.42,
        base_color_image=_load_image_if_exists(steel_dir / "galvanized_lattice_steel_albedo.png"),
        roughness_image=_load_image_if_exists(
            steel_dir / "galvanized_lattice_steel_roughness.png"
        ),
        normal_image=_load_image_if_exists(steel_dir / "galvanized_lattice_steel_normal.png"),
        normal_strength=0.2,
    )

    return {
        "frame": mat_frame,
        "yellow": mat_yellow,
        "grate": mat_grate,
    }


def _build_door_frame(mats: dict[str, bpy.types.Material]) -> bpy.types.Object:
    """Build static outer rim/collar frame with 1.5m x 1.5m clear opening."""
    bm = bmesh.new()
    half_open = OPENING_SIZE * 0.5
    outer_half = half_open + RIM_WIDTH
    outer_len = OPENING_SIZE + RIM_WIDTH * 2.0
    rim_cz = RIM_HEIGHT * 0.5
    rim_offset = half_open + RIM_WIDTH * 0.5

    # 4 outer collar rails (Slot 0: frame steel)
    _add_beveled_box(
        bm, Vector((0.0, -rim_offset, rim_cz)), Vector((outer_len, RIM_WIDTH, RIM_HEIGHT)), 0
    )
    _add_beveled_box(
        bm, Vector((0.0, rim_offset, rim_cz)), Vector((outer_len, RIM_WIDTH, RIM_HEIGHT)), 0
    )
    _add_beveled_box(
        bm, Vector((-rim_offset, 0.0, rim_cz)), Vector((RIM_WIDTH, OPENING_SIZE, RIM_HEIGHT)), 0
    )
    _add_beveled_box(
        bm, Vector((rim_offset, 0.0, rim_cz)), Vector((RIM_WIDTH, OPENING_SIZE, RIM_HEIGHT)), 0
    )

    # Inner bottom support lip so the grate visibly seats inside the collar
    lip_w = 0.025
    lip_h = 0.012
    lip_offset = half_open - lip_w * 0.5
    _add_beveled_box(
        bm, Vector((0.0, -lip_offset, lip_h * 0.5)), Vector((OPENING_SIZE, lip_w, lip_h)), 0, 0.001
    )
    _add_beveled_box(
        bm, Vector((0.0, lip_offset, lip_h * 0.5)), Vector((OPENING_SIZE, lip_w, lip_h)), 0, 0.001
    )
    _add_beveled_box(
        bm,
        Vector((-lip_offset, 0.0, lip_h * 0.5)),
        Vector((lip_w, OPENING_SIZE - lip_w * 2.0, lip_h)),
        0,
        0.001,
    )
    _add_beveled_box(
        bm,
        Vector((lip_offset, 0.0, lip_h * 0.5)),
        Vector((lip_w, OPENING_SIZE - lip_w * 2.0, lip_h)),
        0,
        0.001,
    )

    # 4 corner anchor bolts on top of rim
    bolt_pos = outer_half - RIM_WIDTH * 0.5
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            _add_beveled_box(
                bm,
                Vector((sx * bolt_pos, sy * bolt_pos, RIM_HEIGHT + 0.006)),
                Vector((0.024, 0.024, 0.012)),
                0,
                0.002,
            )

    # 2 heavy hinge knuckles on the -Y rim edge aligned with HINGE_Z
    for hx in (-0.52, 0.52):
        _add_beveled_box(
            bm,
            Vector((hx, HINGE_Y - 0.028, HINGE_Z)),
            Vector((0.11, 0.056, 0.036)),
            0,
            0.003,
        )

    return _finalize_mesh(bm, "DoorFrame", [mats["frame"]])


def _build_door_leaf(mats: dict[str, bpy.types.Material]) -> bpy.types.Object:
    """Build hinged grate leaf with yellow border, open grate bars, and side grab handles.

    Local origin is at the hinge edge (0, HINGE_Y, HINGE_Z), so `rotation.x`
    in Godot swings the leaf 90 deg upward around the hinge axis.
    """
    bm = bmesh.new()
    # Material slots: 0 = yellow border, 1 = grate bars & handles, 2 = hinge straps
    slot_yellow = 0
    slot_grate = 1
    slot_frame = 2

    y_start = LEAF_CLEARANCE
    y_end = OPENING_SIZE - LEAF_CLEARANCE
    y_mid = (y_start + y_end) * 0.5
    z_mid = -LEAF_THICKNESS * 0.5
    half_x = LEAF_SIZE * 0.5

    # Yellow-painted steel border frame (4 perimeter members)
    _add_beveled_box(
        bm,
        Vector((0.0, y_start + LEAF_FRAME_W * 0.5, z_mid)),
        Vector((LEAF_SIZE, LEAF_FRAME_W, LEAF_THICKNESS)),
        slot_yellow,
    )
    _add_beveled_box(
        bm,
        Vector((0.0, y_end - LEAF_FRAME_W * 0.5, z_mid)),
        Vector((LEAF_SIZE, LEAF_FRAME_W, LEAF_THICKNESS)),
        slot_yellow,
    )
    inner_y_len = LEAF_SIZE - LEAF_FRAME_W * 2.0
    _add_beveled_box(
        bm,
        Vector((-half_x + LEAF_FRAME_W * 0.5, y_mid, z_mid)),
        Vector((LEAF_FRAME_W, inner_y_len, LEAF_THICKNESS)),
        slot_yellow,
    )
    _add_beveled_box(
        bm,
        Vector((half_x - LEAF_FRAME_W * 0.5, y_mid, z_mid)),
        Vector((LEAF_FRAME_W, inner_y_len, LEAF_THICKNESS)),
        slot_yellow,
    )

    # Open see-through steel grate bars inside border frame
    inner_half_x = half_x - LEAF_FRAME_W
    inner_y0 = y_start + LEAF_FRAME_W
    inner_y1 = y_end - LEAF_FRAME_W
    num_long_bars = 9
    for i in range(1, num_long_bars + 1):
        t = i / (num_long_bars + 1)
        bx = -inner_half_x + t * (inner_half_x * 2.0)
        _add_beveled_box(
            bm,
            Vector((bx, y_mid, z_mid)),
            Vector((0.014, inner_y_len, 0.036)),
            slot_grate,
            0.001,
        )

    num_cross_bars = 9
    for j in range(1, num_cross_bars + 1):
        t = j / (num_cross_bars + 1)
        by = inner_y0 + t * (inner_y1 - inner_y0)
        _add_beveled_box(
            bm,
            Vector((0.0, by, z_mid)),
            Vector((inner_half_x * 2.0, 0.012, 0.022)),
            slot_grate,
            0.001,
        )

    # Hinge strap plates connecting leaf to hinge axis
    for hx in (-0.52, 0.52):
        _add_beveled_box(
            bm,
            Vector((hx, 0.04, 0.004)),
            Vector((0.065, 0.12, 0.014)),
            slot_frame,
            0.002,
        )

    # Distinctive welded metal grab handles on both side edges (-X and +X)
    handle_y = 1.12
    handle_span = 0.24
    handle_h = 0.055
    for sx in (-1.0, 1.0):
        hx = sx * (half_x - LEAF_FRAME_W * 0.5)
        # Welded base pads
        for dy in (-handle_span * 0.5, handle_span * 0.5):
            _add_beveled_box(
                bm,
                Vector((hx, handle_y + dy, 0.004)),
                Vector((0.036, 0.036, 0.008)),
                slot_grate,
                0.001,
            )
            # Vertical handle stanchion
            _add_beveled_box(
                bm,
                Vector((hx, handle_y + dy, 0.008 + handle_h * 0.5)),
                Vector((0.020, 0.020, handle_h)),
                slot_grate,
                0.002,
            )
        # Horizontal grab bar
        _add_beveled_box(
            bm,
            Vector((hx, handle_y, 0.008 + handle_h)),
            Vector((0.024, handle_span + 0.024, 0.022)),
            slot_grate,
            0.003,
        )

    return _finalize_mesh(
        bm,
        "DoorLeaf",
        [mats["yellow"], mats["grate"], mats["frame"]],
        location=Vector((0.0, HINGE_Y, HINGE_Z)),
    )


def build_floor_grate_door(project_root: Path, output_dir: Path) -> Path:
    """Generate and export floor_grate_door.glb."""
    clean_scene()
    output_dir.mkdir(parents=True, exist_ok=True)
    mats = _create_materials(project_root)
    _build_door_frame(mats)
    _build_door_leaf(mats)

    glb_path = output_dir / "floor_grate_door.glb"
    export_godot_glb(glb_path, export_animations=False, apply_modifiers=True)
    return glb_path


def main() -> None:
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    parser = argparse.ArgumentParser(description="Generate 1.5m x 1.5m floor grate door GLB")
    parser.add_argument(
        "--output-dir",
        default="assets/models/floor_grate_door",
        help="Output directory relative to project root",
    )
    args = parser.parse_args(argv)
    project_root = Path(__file__).resolve().parent.parent.parent.parent
    out_dir = (project_root / args.output_dir).resolve()
    build_floor_grate_door(project_root, out_dir)


if __name__ == "__main__":
    main()
