"""Procedural Blender generator for the modular post-Soviet concrete silo tower kit.

Generates 5 modular GLBs in assets/models/silo_tower_kit/:
1. silo_floor_slab.glb       - r=6.0m, h=0.3m (y=-0.15..+0.15) disk with 1.5m x 1.5m cutout
                               at Godot (1.9627, 0, -1.8470)
2. silo_wall_lower.glb       - r_in=6.0m, r_out=6.4m, h=5.0m (y=0..5.0) with architectural rings
3. silo_wall_upper_window.glb - r_in=6.0m, r_out=6.4m, h=5.0m (y=0..5.0) with 110-deg x 1.4m
                               clerestory window, steel mullions, and translucent glass sub-mesh
4. silo_mezzanine_slab.glb   - r=6.0m half-circle chord slab, h=0.35m (y=0..0.35) + steel I-beam
5. silo_roof_pendentive.glb  - r_in=6.0m / r_out=6.4m pendentive dome roof with 8 ribs & crown

Conventions:
- Blender Z-up exports to Godot Y-up via export_yup=True: Godot (x, y, z) = Blender (x, z, -y).
- Radial symmetry uses 72 segments (5.0 deg/step) for exact alignment across all 5 pieces.
- Clean world-metric triplanar box UVs (2.0m tile).
- Each GLB includes a '-colonly' trimesh collision proxy for Godot Layer 1 Environment.
"""

from __future__ import annotations

import math
import sys
from pathlib import Path

_TOOL_DIR = Path(__file__).resolve().parent.parent
if str(_TOOL_DIR) not in sys.path:
    sys.path.insert(0, str(_TOOL_DIR))

import bmesh
import bpy
from common.exporter import clean_scene, export_godot_glb
from common.materials import create_pbr_material

_REPO_ROOT = _TOOL_DIR.parent.parent
_OUT_DIR = _REPO_ROOT / "assets" / "models" / "silo_tower_kit"

SEGMENTS = 72
INNER_R = 6.0
OUTER_R = 6.4
WALL_H = 5.0


def _apply_box_uvs(bm: bmesh.types.BMesh, tile_meters: float = 2.0) -> None:
    """Assign world-metric triplanar box UVs to all faces in a BMesh."""
    uv_layer = bm.loops.layers.uv.verify()
    inv = 1.0 / tile_meters
    for face in bm.faces:
        n = face.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in face.loops:
            co = loop.vert.co
            if az >= ax and az >= ay:
                u, v = co.x * inv, co.y * inv
            elif ax >= ay and ax >= az:
                u, v = co.y * inv, co.z * inv
            else:
                u, v = co.x * inv, co.z * inv
            loop[uv_layer].uv = (u, v)


def _finalize_bm_to_object(
    bm: bmesh.types.BMesh,
    name: str,
    materials: list[bpy.types.Material],
    smooth_angle_deg: float = 35.0,
) -> bpy.types.Object:
    """Recalculate normals, apply box UVs, convert BMesh to Object, and add EdgeSplit."""
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    _apply_box_uvs(bm, tile_meters=2.0)

    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    for mat in materials:
        obj.data.materials.append(mat)

    for poly in obj.data.polygons:
        poly.use_smooth = True

    if smooth_angle_deg > 0.0:
        mod = obj.modifiers.new(name="EdgeSplit", type="EDGE_SPLIT")
        mod.split_angle = math.radians(smooth_angle_deg)
        mod.use_edge_angle = True

    return obj


def _add_collision_proxy(source_obj: bpy.types.Object, suffix: str = "-colonly") -> bpy.types.Object:
    """Create a hidden trimesh collision proxy mesh for Godot '-colonly' import."""
    mesh_copy = source_obj.data.copy()
    mesh_copy.name = f"{source_obj.name}{suffix}_mesh"
    mesh_copy.materials.clear()

    col_obj = bpy.data.objects.new(f"{source_obj.name}{suffix}", mesh_copy)
    col_obj.matrix_world = source_obj.matrix_world.copy()
    col_obj.display_type = "WIRE"
    col_obj.hide_render = True
    bpy.context.collection.objects.link(col_obj)

    for mod in source_obj.modifiers:
        if mod.type == "EDGE_SPLIT":
            continue
        new_mod = col_obj.modifiers.new(name=mod.name, type=mod.type)
        if mod.type == "BOOLEAN":
            new_mod.operation = mod.operation
            new_mod.solver = mod.solver
            new_mod.object = mod.object

    return col_obj


def _make_materials() -> tuple[bpy.types.Material, bpy.types.Material, bpy.types.Material]:
    """Create concrete, steel, and glass placeholder PBR materials."""
    concrete = create_pbr_material(
        "concrete",
        base_color=(0.46, 0.45, 0.42, 1.0),
        metallic=0.0,
        roughness=0.88,
    )
    steel = create_pbr_material(
        "steel",
        base_color=(0.22, 0.24, 0.26, 1.0),
        metallic=0.85,
        roughness=0.52,
    )
    glass = create_pbr_material(
        "glass",
        base_color=(0.55, 0.68, 0.72, 0.35),
        metallic=0.05,
        roughness=0.15,
    )
    glass.blend_method = "BLEND" if hasattr(glass, "blend_method") else "OPAQUE"
    return concrete, steel, glass


def _make_timber_material() -> bpy.types.Material:
    """Create weathered structural timber placeholder PBR material."""
    return create_pbr_material(
        "timber",
        base_color=(0.34, 0.25, 0.18, 1.0),
        metallic=0.0,
        roughness=0.78,
    )


def _add_oriented_beam_bm(
    bm: bmesh.types.BMesh,
    p0: tuple[float, float, float],
    p1: tuple[float, float, float],
    radial_dir: tuple[float, float, float],
    half_radial: float,
    half_width: float,
    mat_idx: int = 0,
) -> None:
    """Append a watertight rectangular beam from p0 to p1 aligned to radial_dir."""
    dx, dy, dz = p1[0] - p0[0], p1[1] - p0[1], p1[2] - p0[2]
    length = math.sqrt(dx * dx + dy * dy + dz * dz)
    if length < 1e-6:
        return
    ax, ay, az = dx / length, dy / length, dz / length

    # Orthogonalize radial_dir against beam axis
    rx, ry, rz = radial_dir
    dot = rx * ax + ry * ay + rz * az
    rx, ry, rz = rx - dot * ax, ry - dot * ay, rz - dot * az
    rlen = math.sqrt(rx * rx + ry * ry + rz * rz)
    if rlen < 1e-6:
        return
    rx, ry, rz = rx / rlen, ry / rlen, rz / rlen

    # Width axis = axis x radial
    wx = ay * rz - az * ry
    wy = az * rx - ax * rz
    wz = ax * ry - ay * rx

    offsets = [
        (-rx * half_radial - wx * half_width, -ry * half_radial - wy * half_width, -rz * half_radial - wz * half_width),
        (rx * half_radial - wx * half_width, ry * half_radial - wy * half_width, rz * half_radial - wz * half_width),
        (rx * half_radial + wx * half_width, ry * half_radial + wy * half_width, rz * half_radial + wz * half_width),
        (-rx * half_radial + wx * half_width, -ry * half_radial + wy * half_width, -rz * half_radial + wz * half_width),
    ]
    v0 = [bm.verts.new((p0[0] + ox, p0[1] + oy, p0[2] + oz)) for ox, oy, oz in offsets]
    v1 = [bm.verts.new((p1[0] + ox, p1[1] + oy, p1[2] + oz)) for ox, oy, oz in offsets]

    quads = [
        (v0[0], v0[3], v0[2], v0[1]),
        (v1[0], v1[1], v1[2], v1[3]),
        (v0[0], v0[1], v1[1], v1[0]),
        (v0[1], v0[2], v1[2], v1[1]),
        (v0[2], v0[3], v1[3], v1[2]),
        (v0[3], v0[0], v1[0], v1[3]),
    ]
    for q in quads:
        f = bm.faces.new(q)
        f.material_index = mat_idx


def _add_arc_ring_segment(
    bm: bmesh.types.BMesh,
    r_in: float,
    r_out: float,
    z0: float,
    z1: float,
    start_idx: int,
    end_idx: int,
    total_segments: int = SEGMENTS,
    mat_idx: int = 0,
    cap_ends: bool = False,
) -> None:
    """Append a hollow cylindrical arc segment between start_idx and end_idx."""
    count = end_idx - start_idx
    if count <= 0:
        return
    full_circle = count == total_segments

    inner_bot: list[bmesh.types.BMVert] = []
    inner_top: list[bmesh.types.BMVert] = []
    outer_bot: list[bmesh.types.BMVert] = []
    outer_top: list[bmesh.types.BMVert] = []

    steps = count if full_circle else count + 1
    for i in range(steps):
        ang = (2.0 * math.pi * (start_idx + i)) / total_segments
        ca, sa = math.cos(ang), math.sin(ang)
        inner_bot.append(bm.verts.new((r_in * ca, r_in * sa, z0)))
        inner_top.append(bm.verts.new((r_in * ca, r_in * sa, z1)))
        outer_bot.append(bm.verts.new((r_out * ca, r_out * sa, z0)))
        outer_top.append(bm.verts.new((r_out * ca, r_out * sa, z1)))

    for i in range(count):
        ni = (i + 1) % count if full_circle else i + 1
        quads = [
            # Outer face
            (outer_bot[i], outer_bot[ni], outer_top[ni], outer_top[i]),
            # Inner face (inward normal)
            (inner_bot[ni], inner_bot[i], inner_top[i], inner_top[ni]),
            # Top face
            (inner_top[i], outer_top[i], outer_top[ni], inner_top[ni]),
            # Bottom face
            (outer_bot[i], inner_bot[i], inner_bot[ni], outer_bot[ni]),
        ]
        for q in quads:
            f = bm.faces.new(q)
            f.material_index = mat_idx

    if cap_ends and not full_circle:
        f_start = bm.faces.new((inner_bot[0], outer_bot[0], outer_top[0], inner_top[0]))
        f_start.material_index = mat_idx
        f_end = bm.faces.new((outer_bot[-1], inner_bot[-1], inner_top[-1], outer_top[-1]))
        f_end.material_index = mat_idx


def _add_box_bm(
    bm: bmesh.types.BMesh,
    p_min: tuple[float, float, float],
    p_max: tuple[float, float, float],
    mat_idx: int = 0,
) -> None:
    """Append an axis-aligned box to a BMesh."""
    x0, y0, z0 = p_min
    x1, y1, z1 = p_max
    if x1 <= x0 or y1 <= y0 or z1 <= z0:
        return
    coords = [
        (x0, y0, z0),
        (x1, y0, z0),
        (x1, y1, z0),
        (x0, y1, z0),
        (x0, y0, z1),
        (x1, y0, z1),
        (x1, y1, z1),
        (x0, y1, z1),
    ]
    verts = [bm.verts.new(c) for c in coords]
    quads = [
        (0, 3, 2, 1),
        (4, 5, 6, 7),
        (0, 1, 5, 4),
        (1, 2, 6, 5),
        (2, 3, 7, 6),
        (3, 0, 4, 7),
    ]
    for q in quads:
        f = bm.faces.new([verts[i] for i in q])
        f.material_index = mat_idx


def build_floor_slab() -> Path:
    """Build silo_floor_slab.glb: r=6.0m, h=0.3m with 1.5m x 1.5m cutout at Godot (1.9627, 0, -1.8470)."""
    clean_scene()
    concrete, _, _ = _make_materials()

    # Main disk: radius=INNER_R (6.0m), thickness=0.3m (z=-0.15 to +0.15)
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=SEGMENTS,
        radius=INNER_R,
        depth=0.30,
        location=(0.0, 0.0, 0.0),
    )
    slab = bpy.context.active_object
    slab.name = "silo_floor_slab"
    slab.data.materials.append(concrete)

    # Cutout box: exact 1.5m x 1.5m at Godot (1.9627, 0, -1.8470) -> Blender (1.9627, +1.8470, 0.0)
    bpy.ops.mesh.primitive_cube_add(
        size=1.0,
        location=(1.9627, 1.8470, 0.0),
    )
    cutter = bpy.context.active_object
    cutter.name = "CutoutTemp"
    cutter.scale = (1.50, 1.50, 0.60)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)

    bool_mod = slab.modifiers.new(name="Cutout", type="BOOLEAN")
    bool_mod.operation = "DIFFERENCE"
    bool_mod.solver = "EXACT"
    bool_mod.object = cutter

    bpy.context.view_layer.objects.active = slab
    bpy.ops.object.modifier_apply(modifier="Cutout")
    bpy.data.objects.remove(cutter, do_unlink=True)

    # Apply box UVs and smooth shading with EdgeSplit
    bm = bmesh.new()
    bm.from_mesh(slab.data)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    _apply_box_uvs(bm, tile_meters=2.0)
    bm.to_mesh(slab.data)
    bm.free()

    for poly in slab.data.polygons:
        poly.use_smooth = True
    edge_mod = slab.modifiers.new(name="EdgeSplit", type="EDGE_SPLIT")
    edge_mod.split_angle = math.radians(35.0)

    _add_collision_proxy(slab, "-colonly")
    return export_godot_glb(_OUT_DIR / "silo_floor_slab.glb", export_animations=False)


def build_wall_lower() -> Path:
    """Build silo_wall_lower.glb: hollow cylinder r_in=6.0, r_out=6.4, h=5.0 with ring bands."""
    clean_scene()
    concrete, _, _ = _make_materials()

    bm = bmesh.new()
    # Main cylinder wall
    _add_arc_ring_segment(bm, INNER_R, OUTER_R, 0.0, WALL_H, 0, SEGMENTS, mat_idx=0)
    # Subtle exterior horizontal architectural ring/band details
    _add_arc_ring_segment(bm, OUTER_R - 0.02, OUTER_R + 0.08, 0.0, 0.35, 0, SEGMENTS, mat_idx=0)
    _add_arc_ring_segment(bm, OUTER_R - 0.02, OUTER_R + 0.06, 2.40, 2.62, 0, SEGMENTS, mat_idx=0)
    _add_arc_ring_segment(bm, OUTER_R - 0.02, OUTER_R + 0.08, 4.75, 5.00, 0, SEGMENTS, mat_idx=0)

    wall = _finalize_bm_to_object(bm, "silo_wall_lower", [concrete])
    _add_collision_proxy(wall, "-colonly")
    return export_godot_glb(_OUT_DIR / "silo_wall_lower.glb", export_animations=False)


def build_wall_upper_window() -> Path:
    """Build silo_wall_upper_window.glb: 5.0m wall with 110-deg x 1.4m clerestory window."""
    clean_scene()
    concrete, steel, glass = _make_materials()

    # 72 segments = 5 deg each -> 110 deg = 22 segments (centered at +Y = idx 18, so idx 7..29)
    win_start = 7
    win_end = 29
    win_z0 = 3.10
    win_z1 = 4.50  # height = 1.40m

    bm = bmesh.new()
    # Lower full ring (0..3.10m)
    _add_arc_ring_segment(bm, INNER_R, OUTER_R, 0.0, win_z0, 0, SEGMENTS, mat_idx=0)
    # Upper lintel ring (4.50..5.00m)
    _add_arc_ring_segment(bm, INNER_R, OUTER_R, win_z1, WALL_H, 0, SEGMENTS, mat_idx=0)
    # Middle wall arc excluding window (win_end .. win_start + SEGMENTS)
    _add_arc_ring_segment(
        bm,
        INNER_R,
        OUTER_R,
        win_z0,
        win_z1,
        win_end,
        win_start + SEGMENTS,
        mat_idx=0,
        cap_ends=True,
    )
    # Architectural exterior rings matching lower wall
    _add_arc_ring_segment(bm, OUTER_R - 0.02, OUTER_R + 0.08, 0.0, 0.25, 0, SEGMENTS, mat_idx=0)
    _add_arc_ring_segment(bm, OUTER_R - 0.02, OUTER_R + 0.06, 2.96, 3.10, 0, SEGMENTS, mat_idx=0)
    _add_arc_ring_segment(bm, OUTER_R - 0.02, OUTER_R + 0.08, 4.75, 5.00, 0, SEGMENTS, mat_idx=0)

    # Steel clerestory window frame (mat_idx=1) centered at wall midline
    r_mid = (INNER_R + OUTER_R) * 0.5
    r_frame_in = INNER_R + 0.12
    r_frame_out = OUTER_R - 0.12
    r_mull_in = INNER_R + 0.14
    r_mull_out = OUTER_R - 0.14
    frame_t = 0.06
    # Top and bottom curved steel frame rails
    _add_arc_ring_segment(
        bm, r_frame_in, r_frame_out, win_z0, win_z0 + frame_t, win_start, win_end, mat_idx=1, cap_ends=True
    )
    _add_arc_ring_segment(
        bm, r_frame_in, r_frame_out, win_z1 - frame_t, win_z1, win_start, win_end, mat_idx=1, cap_ends=True
    )
    # Horizontal mid-transom at z=3.80m
    z_mid = (win_z0 + win_z1) * 0.5
    _add_arc_ring_segment(
        bm, r_mull_in, r_mull_out, z_mid - 0.025, z_mid + 0.025, win_start, win_end, mat_idx=1, cap_ends=True
    )

    # Vertical steel jambs + 5 intermediate mullions (6 bays across 110 deg)
    mullion_count = 7
    for m in range(mullion_count):
        ang = (2.0 * math.pi * (win_start + (win_end - win_start) * (m / (mullion_count - 1)))) / SEGMENTS
        ca, sa = math.cos(ang), math.sin(ang)
        tx, ty = -sa, ca  # tangent vector
        half_w = 0.032 if m in (0, mullion_count - 1) else 0.022
        r0 = r_frame_in if m in (0, mullion_count - 1) else r_mull_in
        r1 = r_frame_out if m in (0, mullion_count - 1) else r_mull_out
        z_bot = win_z0 if m in (0, mullion_count - 1) else win_z0 + frame_t
        z_top = win_z1 if m in (0, mullion_count - 1) else win_z1 - frame_t

        corners = [
            (r0 * ca - tx * half_w, r0 * sa - ty * half_w, z_bot),
            (r1 * ca - tx * half_w, r1 * sa - ty * half_w, z_bot),
            (r1 * ca + tx * half_w, r1 * sa + ty * half_w, z_bot),
            (r0 * ca + tx * half_w, r0 * sa + ty * half_w, z_bot),
            (r0 * ca - tx * half_w, r0 * sa - ty * half_w, z_top),
            (r1 * ca - tx * half_w, r1 * sa - ty * half_w, z_top),
            (r1 * ca + tx * half_w, r1 * sa + ty * half_w, z_top),
            (r0 * ca + tx * half_w, r0 * sa + ty * half_w, z_top),
        ]
        vs = [bm.verts.new(c) for c in corners]
        for q in [
            (0, 3, 2, 1),
            (4, 5, 6, 7),
            (0, 1, 5, 4),
            (1, 2, 6, 5),
            (2, 3, 7, 6),
            (3, 0, 4, 7),
        ]:
            f = bm.faces.new([vs[i] for i in q])
            f.material_index = 1

    wall = _finalize_bm_to_object(bm, "silo_wall_upper_window", [concrete, steel])

    # Translucent glass pane sub-mesh (separate child object for clean transparency sorting)
    bm_glass = bmesh.new()
    _add_arc_ring_segment(
        bm_glass,
        r_mid - 0.01,
        r_mid + 0.01,
        win_z0 + frame_t,
        win_z1 - frame_t,
        win_start,
        win_end,
        mat_idx=0,
        cap_ends=True,
    )
    glass_obj = _finalize_bm_to_object(bm_glass, "silo_wall_upper_window_glass", [glass])
    glass_obj.parent = wall

    _add_collision_proxy(wall, "-colonly")
    return export_godot_glb(_OUT_DIR / "silo_wall_upper_window.glb", export_animations=False)


def build_mezzanine_slab() -> Path:
    """Build silo_mezzanine_slab.glb: half-circle chord slab r=6.0m, h=0.35m + steel I-beam rim."""
    clean_scene()
    concrete, steel, _ = _make_materials()

    bm = bmesh.new()
    slab_r = INNER_R - 0.01
    slab_h = 0.35
    half_segs = SEGMENTS // 2  # 36 segments = 180 deg (0..pi, y >= 0)

    # Concrete half-circle slab: top & bottom fan/chord faces + curved perimeter + chord face
    bot_verts: list[bmesh.types.BMVert] = []
    top_verts: list[bmesh.types.BMVert] = []
    for i in range(half_segs + 1):
        ang = math.pi * (i / half_segs)
        x = slab_r * math.cos(ang)
        y = slab_r * math.sin(ang)
        bot_verts.append(bm.verts.new((x, y, 0.0)))
        top_verts.append(bm.verts.new((x, y, slab_h)))

    f_top = bm.faces.new(top_verts)
    f_top.material_index = 0
    f_bot = bm.faces.new(list(reversed(bot_verts)))
    f_bot.material_index = 0

    for i in range(half_segs):
        f_arc = bm.faces.new((bot_verts[i], bot_verts[i + 1], top_verts[i + 1], top_verts[i]))
        f_arc.material_index = 0

    f_chord = bm.faces.new((bot_verts[-1], bot_verts[0], top_verts[0], top_verts[-1]))
    f_chord.material_index = 0

    # Steel I-beam rim along the straight chord edge (y in [-0.22, 0.02], x in [-slab_r, +slab_r])
    beam_x = slab_r - 0.02
    # Bottom flange
    _add_box_bm(bm, (-beam_x, -0.22, -0.02), (beam_x, 0.02, 0.03), mat_idx=1)
    # Top flange
    _add_box_bm(bm, (-beam_x, -0.22, slab_h - 0.03), (beam_x, 0.02, slab_h + 0.02), mat_idx=1)
    # Central web
    _add_box_bm(bm, (-beam_x, -0.115, 0.03), (beam_x, -0.085, slab_h - 0.03), mat_idx=1)
    # Web stiffener plates every 2.0m
    for sx in (-4.0, -2.0, 0.0, 2.0, 4.0):
        _add_box_bm(bm, (sx - 0.015, -0.21, 0.03), (sx + 0.015, -0.01, slab_h - 0.03), mat_idx=1)

    mezz = _finalize_bm_to_object(bm, "silo_mezzanine_slab", [concrete, steel])
    _add_collision_proxy(mezz, "-colonly")
    return export_godot_glb(_OUT_DIR / "silo_mezzanine_slab.glb", export_animations=False)


def build_roof_pendentive() -> Path:
    """Build silo_roof_pendentive.glb: pendentive dome roof capping r_in=6.0 / r_out=6.4 cylinder."""
    clean_scene()
    concrete, _, _ = _make_materials()

    bm = bmesh.new()

    # 1. Base collar ring (z=0.0..0.40)
    _add_arc_ring_segment(bm, INNER_R, OUTER_R, 0.0, 0.40, 0, SEGMENTS, mat_idx=0)
    _add_arc_ring_segment(bm, OUTER_R - 0.02, OUTER_R + 0.10, 0.0, 0.25, 0, SEGMENTS, mat_idx=0)

    # 2. Spherical pendentive dome shell (z=0.40..2.40, r_in=6.0->2.5, r_out=6.4->2.9)
    rings = 8
    z_base = 0.40
    z_crown = 2.40
    r_in_top = 2.50
    r_out_top = 2.90

    ring_in_verts: list[list[bmesh.types.BMVert]] = []
    ring_out_verts: list[list[bmesh.types.BMVert]] = []

    for r_idx in range(rings + 1):
        t = r_idx / rings
        # Smooth spherical quarter-arc easing
        ang_prof = t * (math.pi * 0.5)
        r_in_cur = INNER_R - (INNER_R - r_in_top) * (1.0 - math.cos(ang_prof))
        r_out_cur = OUTER_R - (OUTER_R - r_out_top) * (1.0 - math.cos(ang_prof))
        z_cur = z_base + (z_crown - z_base) * math.sin(ang_prof)

        in_row: list[bmesh.types.BMVert] = []
        out_row: list[bmesh.types.BMVert] = []
        for s in range(SEGMENTS):
            ang = (2.0 * math.pi * s) / SEGMENTS
            ca, sa = math.cos(ang), math.sin(ang)
            in_row.append(bm.verts.new((r_in_cur * ca, r_in_cur * sa, z_cur)))
            out_row.append(bm.verts.new((r_out_cur * ca, r_out_cur * sa, z_cur)))
        ring_in_verts.append(in_row)
        ring_out_verts.append(out_row)

    for r_idx in range(rings):
        for s in range(SEGMENTS):
            ns = (s + 1) % SEGMENTS
            f_out = bm.faces.new((
                ring_out_verts[r_idx][s],
                ring_out_verts[r_idx][ns],
                ring_out_verts[r_idx + 1][ns],
                ring_out_verts[r_idx + 1][s],
            ))
            f_out.material_index = 0
            f_in = bm.faces.new((
                ring_in_verts[r_idx][ns],
                ring_in_verts[r_idx][s],
                ring_in_verts[r_idx + 1][s],
                ring_in_verts[r_idx + 1][ns],
            ))
            f_in.material_index = 0

    # Bottom rim cap & top crown ring cap of shell
    for s in range(SEGMENTS):
        ns = (s + 1) % SEGMENTS
        f_bot = bm.faces.new((
            ring_out_verts[0][s],
            ring_in_verts[0][s],
            ring_in_verts[0][ns],
            ring_out_verts[0][ns],
        ))
        f_bot.material_index = 0
        f_top = bm.faces.new((
            ring_in_verts[-1][s],
            ring_out_verts[-1][s],
            ring_out_verts[-1][ns],
            ring_in_verts[-1][ns],
        ))
        f_top.material_index = 0

    # 3. 8 radial pendentive ribs bridging from perimeter to crown
    rib_count = 8
    for k in range(rib_count):
        ang = (2.0 * math.pi * k) / rib_count
        ca, sa = math.cos(ang), math.sin(ang)
        tx, ty = -sa, ca
        half_w = 0.16

        prev_quad: list[bmesh.types.BMVert] | None = None
        for r_idx in range(rings + 1):
            t = r_idx / rings
            ang_prof = t * (math.pi * 0.5)
            r_mid = INNER_R - (INNER_R - r_in_top) * (1.0 - math.cos(ang_prof))
            z_cur = z_base + (z_crown - z_base) * math.sin(ang_prof)
            r0 = r_mid - 0.24
            r1 = r_mid + 0.56
            z0 = z_cur - 0.18
            z1 = z_cur + 0.12

            q_verts = [
                bm.verts.new((r0 * ca - tx * half_w, r0 * sa - ty * half_w, z0)),
                bm.verts.new((r0 * ca + tx * half_w, r0 * sa + ty * half_w, z0)),
                bm.verts.new((r1 * ca + tx * half_w, r1 * sa + ty * half_w, z1)),
                bm.verts.new((r1 * ca - tx * half_w, r1 * sa - ty * half_w, z1)),
            ]
            if prev_quad is not None:
                for side in range(4):
                    ns = (side + 1) % 4
                    f_side = bm.faces.new((prev_quad[side], prev_quad[ns], q_verts[ns], q_verts[side]))
                    f_side.material_index = 0
            else:
                f_cap0 = bm.faces.new(list(reversed(q_verts)))
                f_cap0.material_index = 0
            prev_quad = q_verts

        if prev_quad is not None:
            f_cap1 = bm.faces.new(prev_quad)
            f_cap1.material_index = 0

    # 4. Concrete dome crown cupola & cap (z=2.35..3.15)
    _add_arc_ring_segment(bm, r_in_top, r_out_top + 0.15, 2.35, 2.95, 0, SEGMENTS, mat_idx=0)
    # Solid crown cap disk (z=2.85..3.15, r=r_out_top + 0.25)
    r_cap = r_out_top + 0.25
    cap_bot: list[bmesh.types.BMVert] = []
    cap_top: list[bmesh.types.BMVert] = []
    for s in range(SEGMENTS):
        ang = (2.0 * math.pi * s) / SEGMENTS
        ca, sa = math.cos(ang), math.sin(ang)
        cap_bot.append(bm.verts.new((r_cap * ca, r_cap * sa, 2.85)))
        cap_top.append(bm.verts.new((r_cap * ca, r_cap * sa, 3.15)))
    bm.faces.new(cap_top).material_index = 0
    bm.faces.new(list(reversed(cap_bot))).material_index = 0
    for s in range(SEGMENTS):
        ns = (s + 1) % SEGMENTS
        bm.faces.new((cap_bot[s], cap_bot[ns], cap_top[ns], cap_top[s])).material_index = 0

    roof = _finalize_bm_to_object(bm, "silo_roof_pendentive", [concrete])
    _add_collision_proxy(roof, "-colonly")
    return export_godot_glb(_OUT_DIR / "silo_roof_pendentive.glb", export_animations=False)


def build_x_bracing() -> Path:
    """Build silo_x_bracing.glb: 12-bay St. Andrew's cross timber+steel ring (h=3.0m) around OUTER_R."""
    clean_scene()
    _, steel, _ = _make_materials()
    timber = _make_timber_material()

    bm = bmesh.new()
    bays = 12  # 30 deg per bay -> exact 6-step alignment on 72-segment silo
    brace_h = 3.0
    r_mid = OUTER_R + 0.16  # 6.56m center -> clears 6.40m wall & 6.48m bands cleanly
    post_half_r = 0.11  # 0.22m radial depth (6.45..6.67m)
    post_half_w = 0.11  # 0.22m tangential width
    ring_half_r = 0.10  # 0.20m radial depth (recessed 1cm inside posts)
    ring_h = 0.22
    diag_half_r = 0.075  # 0.15m radial depth
    diag_half_w = 0.075  # 0.15m width

    # Precompute 12 post angles and center coordinates
    angles = [(2.0 * math.pi * k) / bays for k in range(bays)]
    post_xy = [(r_mid * math.cos(a), r_mid * math.sin(a)) for a in angles]

    # 1. 12 Vertical timber posts + top/bottom steel collar brackets + wall anchor cleats
    for k in range(bays):
        ang = angles[k]
        ca, sa = math.cos(ang), math.sin(ang)
        px, py = post_xy[k]
        rad = (ca, sa, 0.0)

        # Timber vertical post (mat_idx=0)
        _add_oriented_beam_bm(
            bm,
            (px, py, 0.0),
            (px, py, brace_h),
            radial_dir=rad,
            half_radial=post_half_r,
            half_width=post_half_w,
            mat_idx=0,
        )

        # Steel collar sleeves at bottom (z=0.0..0.28) and top (z=2.72..3.00) (mat_idx=1)
        for z0, z1 in ((0.0, 0.28), (brace_h - 0.28, brace_h)):
            _add_oriented_beam_bm(
                bm,
                (px, py, z0),
                (px, py, z1),
                radial_dir=rad,
                half_radial=post_half_r + 0.018,
                half_width=post_half_w + 0.018,
                mat_idx=1,
            )

        # Steel wall-anchor cleats tying post into concrete silo wall (r=6.38..6.47)
        for z_anc in (0.14, brace_h * 0.5, brace_h - 0.14):
            _add_oriented_beam_bm(
                bm,
                ((OUTER_R - 0.02) * ca, (OUTER_R - 0.02) * sa, z_anc - 0.09),
                ((OUTER_R - 0.02) * ca, (OUTER_R - 0.02) * sa, z_anc + 0.09),
                radial_dir=rad,
                half_radial=0.09,
                half_width=0.07,
                mat_idx=1,
            )

    # 2. 12 Bays: top/bottom timber ring girders + St. Andrew's cross diagonals + steel gusset plates
    for k in range(bays):
        nk = (k + 1) % bays
        x0, y0 = post_xy[k]
        x1, y1 = post_xy[nk]

        # Bay midpoint outward radial normal
        ang_mid = (angles[k] + angles[k] + (2.0 * math.pi / bays)) * 0.5
        cm, sm = math.cos(ang_mid), math.sin(ang_mid)
        bay_rad = (cm, sm, 0.0)

        # Bottom and top horizontal timber ring beams (mat_idx=0)
        _add_oriented_beam_bm(
            bm,
            (x0, y0, ring_h * 0.5),
            (x1, y1, ring_h * 0.5),
            radial_dir=bay_rad,
            half_radial=ring_half_r,
            half_width=ring_h * 0.5,
            mat_idx=0,
        )
        _add_oriented_beam_bm(
            bm,
            (x0, y0, brace_h - ring_h * 0.5),
            (x1, y1, brace_h - ring_h * 0.5),
            radial_dir=bay_rad,
            half_radial=ring_half_r,
            half_width=ring_h * 0.5,
            mat_idx=0,
        )

        # St. Andrew's cross timber diagonals (slight +-0.004m radial offset avoids coplanar z-fighting)
        z_lo = ring_h - 0.02
        z_hi = brace_h - ring_h + 0.02
        off = 0.004
        _add_oriented_beam_bm(
            bm,
            (x0 + cm * off, y0 + sm * off, z_lo),
            (x1 + cm * off, y1 + sm * off, z_hi),
            radial_dir=bay_rad,
            half_radial=diag_half_r,
            half_width=diag_half_w,
            mat_idx=0,
        )
        _add_oriented_beam_bm(
            bm,
            (x1 - cm * off, y1 - sm * off, z_lo),
            (x0 - cm * off, y0 - sm * off, z_hi),
            radial_dir=bay_rad,
            half_radial=diag_half_r,
            half_width=diag_half_w,
            mat_idx=0,
        )

        # Center X-intersection steel gusset clamp plate (mat_idx=1)
        mx = (x0 + x1) * 0.5
        my = (y0 + y1) * 0.5
        mz = brace_h * 0.5
        _add_oriented_beam_bm(
            bm,
            (mx, my, mz - 0.21),
            (mx, my, mz + 0.21),
            radial_dir=bay_rad,
            half_radial=diag_half_r + 0.024,
            half_width=0.21,
            mat_idx=1,
        )

        # Outer steel corner gusset strap at top & bottom of each diagonal
        tx = x1 - x0
        ty = y1 - y0
        tlen = math.sqrt(tx * tx + ty * ty)
        tx, ty = tx / tlen, ty / tlen
        for end_x, end_y, sgn in ((x0, y0, 1.0), (x1, y1, -1.0)):
            gx = end_x + tx * sgn * 0.26
            gy = end_y + ty * sgn * 0.26
            for gz in (ring_h + 0.14, brace_h - ring_h - 0.14):
                _add_oriented_beam_bm(
                    bm,
                    (gx, gy, gz - 0.09),
                    (gx, gy, gz + 0.09),
                    radial_dir=bay_rad,
                    half_radial=diag_half_r + 0.018,
                    half_width=0.09,
                    mat_idx=1,
                )

    bracing = _finalize_bm_to_object(bm, "silo_x_bracing", [timber, steel], smooth_angle_deg=35.0)
    _add_collision_proxy(bracing, "-colonly")
    return export_godot_glb(_OUT_DIR / "silo_x_bracing.glb", export_animations=False)


def main() -> None:
    """Generate all 6 modular silo tower kit GLBs."""
    _OUT_DIR.mkdir(parents=True, exist_ok=True)
    build_floor_slab()
    build_wall_lower()
    build_wall_upper_window()
    build_mezzanine_slab()
    build_roof_pendentive()
    build_x_bracing()
    print("[SiloTowerKit] All 6 GLBs generated successfully.")


if __name__ == "__main__":
    main()
