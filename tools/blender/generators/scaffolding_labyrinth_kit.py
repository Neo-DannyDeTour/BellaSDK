"""Procedural Blender generator for the modular grated scaffolding labyrinth kit.

Generates 7 snap-aligned modular GLBs in assets/models/scaffolding_labyrinth_kit/
on a 2.0m x 2.0m footprint and 2.6m bay height (origin at floor center y=0 in Godot):
1. scaff_bay_open.glb       - 2.0m x 2.0m x 2.6m open bay: 4 corner posts (r=0.032m),
                              bolted base plates, coupler clamps, lower/upper ledger rails,
                              and grated metal walkway floor deck.
2. scaff_wall_grated.glb    - 2.0m x 2.6m steel angle-iron grated wall panel (XY plane),
                              mid-rail, 3D diagonal steel lattice struts, and thin grate quad.
3. scaff_wall_doorway.glb   - 2.0m x 2.6m wall frame with 1.1m x 2.15m doorway opening,
                              grated transom above, and grated side piers.
4. scaff_ceiling_grated.glb - 2.0m x 2.0m x 0.10m grated steel ceiling/walkable deck module
                              with perimeter C-channel frame and cross-ribs.
5. scaff_floor_deck.glb     - 2.0m x 2.0m standalone steel/plank walkway platform with
                              side toe-boards and ledger hook brackets.
6. scaff_cage_door.glb      - 1.10m x 2.15m chainlink/grated steel cage door (XY plane)
                              with 3 barrel hinges, lockbox, handles, and 3D diagonal braces.
7. scaff_support_legs.glb   - 2.0m x 2.0m x 2.0m adjustable stilt frame with screw-jack
                              feet, top spigot couplers, and 4-sided X-bracing.

Material slot convention (consistent across pieces):
- Slot 0: steel_galv   -> res://assets/models/silo_tower_kit/silo_steel.tres
- Slot 1: steel_rusted -> res://assets/materials/rusted_steel/rusted_steel.tres
- Slot 2: grate_mesh   -> dedicated planar grate quad (for scaffolding_grate.tres alpha-scissor)

Conventions:
- Blender Z-up exports to Godot Y-up via export_yup=True: Godot (x, y, z) = Blender (x, z, -y).
- Clean world-metric UVs (1.0m tile on grate quads, 1.5m box UVs on structural steel).
- Tri budget strictly <= 3,500 tris per GLB.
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
_OUT_DIR = _REPO_ROOT / "assets" / "models" / "scaffolding_labyrinth_kit"

BAY_W = 2.0
BAY_D = 2.0
BAY_H = 2.6
POST_XY = 0.96
POST_R = 0.032
LEDGER_R = 0.024
DOOR_W = 1.10
DOOR_H = 2.15


def _make_materials() -> tuple[bpy.types.Material, bpy.types.Material, bpy.types.Material]:
    """Create galvanized steel, rusted steel, and grate mesh placeholder PBR materials."""
    steel_galv = create_pbr_material(
        "steel_galv",
        base_color=(0.42, 0.44, 0.46, 1.0),
        metallic=0.88,
        roughness=0.45,
    )
    steel_rusted = create_pbr_material(
        "steel_rusted",
        base_color=(0.28, 0.21, 0.17, 1.0),
        metallic=0.72,
        roughness=0.68,
    )
    grate_mesh = create_pbr_material(
        "grate_mesh",
        base_color=(0.14, 0.15, 0.16, 0.42),
        metallic=0.80,
        roughness=0.55,
    )
    if hasattr(grate_mesh, "blend_method"):
        grate_mesh.blend_method = "BLEND"
    return steel_galv, steel_rusted, grate_mesh


def _apply_uvs(bm: bmesh.types.BMesh, steel_tile: float = 1.5, grate_tile: float = 1.0) -> None:
    """Assign world-metric triplanar box UVs (1.0m tile for grate_mesh slot 2)."""
    uv_layer = bm.loops.layers.uv.verify()
    inv_steel = 1.0 / steel_tile
    inv_grate = 1.0 / grate_tile
    for face in bm.faces:
        inv = inv_grate if face.material_index == 2 else inv_steel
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


def _add_box(
    bm: bmesh.types.BMesh,
    p_min: tuple[float, float, float],
    p_max: tuple[float, float, float],
    mat_idx: int = 0,
) -> None:
    """Append an axis-aligned watertight box to BMesh."""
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
    for q in (
        (0, 3, 2, 1),
        (4, 5, 6, 7),
        (0, 1, 5, 4),
        (1, 2, 6, 5),
        (2, 3, 7, 6),
        (3, 0, 4, 7),
    ):
        f = bm.faces.new([verts[i] for i in q])
        f.material_index = mat_idx


def _add_cylinder(
    bm: bmesh.types.BMesh,
    p0: tuple[float, float, float],
    p1: tuple[float, float, float],
    radius: float,
    segments: int = 8,
    mat_idx: int = 0,
    cap_ends: bool = True,
) -> None:
    """Append a cylindrical tube from p0 to p1."""
    dx, dy, dz = p1[0] - p0[0], p1[1] - p0[1], p1[2] - p0[2]
    length = math.sqrt(dx * dx + dy * dy + dz * dz)
    if length < 1e-6:
        return
    ax, ay, az = dx / length, dy / length, dz / length

    # Pick an arbitrary non-parallel vector to build orthonormal frame
    ref = (1.0, 0.0, 0.0) if abs(ax) < 0.85 else (0.0, 1.0, 0.0)
    # u = normalize(ref x axis)
    ux = ref[1] * az - ref[2] * ay
    uy = ref[2] * ax - ref[0] * az
    uz = ref[0] * ay - ref[1] * ax
    ulen = math.sqrt(ux * ux + uy * uy + uz * uz)
    ux, uy, uz = ux / ulen, uy / ulen, uz / ulen
    # v = axis x u
    vx = ay * uz - az * uy
    vy = az * ux - ax * uz
    vz = ax * uy - ay * ux

    ring0: list[bmesh.types.BMVert] = []
    ring1: list[bmesh.types.BMVert] = []
    for i in range(segments):
        ang = (2.0 * math.pi * i) / segments
        ca, sa = math.cos(ang) * radius, math.sin(ang) * radius
        ox = ux * ca + vx * sa
        oy = uy * ca + vy * sa
        oz = uz * ca + vz * sa
        ring0.append(bm.verts.new((p0[0] + ox, p0[1] + oy, p0[2] + oz)))
        ring1.append(bm.verts.new((p1[0] + ox, p1[1] + oy, p1[2] + oz)))

    for i in range(segments):
        ni = (i + 1) % segments
        f = bm.faces.new((ring0[i], ring0[ni], ring1[ni], ring1[i]))
        f.material_index = mat_idx

    if cap_ends:
        f0 = bm.faces.new(list(reversed(ring0)))
        f0.material_index = mat_idx
        f1 = bm.faces.new(ring1)
        f1.material_index = mat_idx


def _add_beam(
    bm: bmesh.types.BMesh,
    p0: tuple[float, float, float],
    p1: tuple[float, float, float],
    normal_dir: tuple[float, float, float],
    half_normal: float,
    half_width: float,
    mat_idx: int = 0,
) -> None:
    """Append a rectangular strut from p0 to p1 aligned to normal_dir."""
    dx, dy, dz = p1[0] - p0[0], p1[1] - p0[1], p1[2] - p0[2]
    length = math.sqrt(dx * dx + dy * dy + dz * dz)
    if length < 1e-6:
        return
    ax, ay, az = dx / length, dy / length, dz / length

    nx, ny, nz = normal_dir
    dot = nx * ax + ny * ay + nz * az
    nx, ny, nz = nx - dot * ax, ny - dot * ay, nz - dot * az
    nlen = math.sqrt(nx * nx + ny * ny + nz * nz)
    if nlen < 1e-6:
        return
    nx, ny, nz = nx / nlen, ny / nlen, nz / nlen

    wx = ay * nz - az * ny
    wy = az * nx - ax * nz
    wz = ax * ny - ay * nx

    offsets = [
        (-nx * half_normal - wx * half_width, -ny * half_normal - wy * half_width, -nz * half_normal - wz * half_width),
        (nx * half_normal - wx * half_width, ny * half_normal - wy * half_width, nz * half_normal - wz * half_width),
        (nx * half_normal + wx * half_width, ny * half_normal + wy * half_width, nz * half_normal + wz * half_width),
        (-nx * half_normal + wx * half_width, -ny * half_normal + wy * half_width, -nz * half_normal + wz * half_width),
    ]
    v0 = [bm.verts.new((p0[0] + ox, p0[1] + oy, p0[2] + oz)) for ox, oy, oz in offsets]
    v1 = [bm.verts.new((p1[0] + ox, p1[1] + oy, p1[2] + oz)) for ox, oy, oz in offsets]
    for q in (
        (v0[0], v0[3], v0[2], v0[1]),
        (v1[0], v1[1], v1[2], v1[3]),
        (v0[0], v0[1], v1[1], v1[0]),
        (v0[1], v0[2], v1[2], v1[1]),
        (v0[2], v0[3], v1[3], v1[2]),
        (v0[3], v0[0], v1[0], v1[3]),
    ):
        f = bm.faces.new(q)
        f.material_index = mat_idx


def _add_grate_quad_xz(
    bm: bmesh.types.BMesh,
    x0: float,
    x1: float,
    z0: float,
    z1: float,
    y_pos: float = 0.0,
    mat_idx: int = 2,
) -> None:
    """Append a single clean planar grate quad in the Blender XZ plane (Godot XY)."""
    if x1 <= x0 or z1 <= z0:
        return
    verts = [
        bm.verts.new((x0, y_pos, z0)),
        bm.verts.new((x1, y_pos, z0)),
        bm.verts.new((x1, y_pos, z1)),
        bm.verts.new((x0, y_pos, z1)),
    ]
    f = bm.faces.new(verts)
    f.material_index = mat_idx


def _add_grate_quad_xy(
    bm: bmesh.types.BMesh,
    x0: float,
    x1: float,
    y0: float,
    y1: float,
    z_pos: float = 0.0,
    mat_idx: int = 2,
) -> None:
    """Append a single clean horizontal grate quad in the Blender XY plane (Godot XZ)."""
    if x1 <= x0 or y1 <= y0:
        return
    verts = [
        bm.verts.new((x0, y0, z_pos)),
        bm.verts.new((x1, y0, z_pos)),
        bm.verts.new((x1, y1, z_pos)),
        bm.verts.new((x0, y1, z_pos)),
    ]
    f = bm.faces.new(verts)
    f.material_index = mat_idx


def _add_x_lattice_xz(
    bm: bmesh.types.BMesh,
    x0: float,
    x1: float,
    z0: float,
    z1: float,
    cols: int = 2,
    y_center: float = 0.0,
    bar_half_w: float = 0.009,
    bar_half_t: float = 0.005,
    mat_idx: int = 0,
) -> None:
    """Append 3D diagonal X-lattice steel bars across an XZ rectangle."""
    if cols <= 0 or x1 <= x0 or z1 <= z0:
        return
    step_x = (x1 - x0) / cols
    y_off = 0.004
    for i in range(cols):
        xa = x0 + i * step_x
        xb = xa + step_x
        _add_beam(
            bm,
            (xa, y_center + y_off, z0),
            (xb, y_center + y_off, z1),
            normal_dir=(0.0, 1.0, 0.0),
            half_normal=bar_half_t,
            half_width=bar_half_w,
            mat_idx=mat_idx,
        )
        _add_beam(
            bm,
            (xb, y_center - y_off, z0),
            (xa, y_center - y_off, z1),
            normal_dir=(0.0, 1.0, 0.0),
            half_normal=bar_half_t,
            half_width=bar_half_w,
            mat_idx=mat_idx,
        )


def _finalize_and_export(
    bm: bmesh.types.BMesh,
    name: str,
    materials: list[bpy.types.Material],
    smooth_angle_deg: float = 38.0,
) -> Path:
    """Finalize BMesh with UVs, smooth+EdgeSplit, log stats, and export GLB."""
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    _apply_uvs(bm, steel_tile=1.5, grate_tile=1.0)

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

    # Evaluate triangle count and bounds
    tri_count = sum(max(0, len(p.vertices) - 2) for p in obj.data.polygons)
    xs = [v.co.x for v in obj.data.vertices]
    ys = [v.co.y for v in obj.data.vertices]
    zs = [v.co.z for v in obj.data.vertices]
    size_x = max(xs) - min(xs)
    size_y = max(ys) - min(ys)
    size_z = max(zs) - min(zs)
    print(
        f"[ScaffKit] {name}: {tri_count} tris | "
        f"Godot size=({size_x:.3f}, {size_z:.3f}, {size_y:.3f})m"
    )
    if tri_count > 3500:
        raise RuntimeError(f"{name} exceeded 3500 tri budget ({tri_count} tris)")

    return export_godot_glb(_OUT_DIR / f"{name}.glb", export_animations=False)


def build_bay_open() -> Path:
    """1. scaff_bay_open.glb: 2.0m x 2.0m x 2.6m open scaffolding bay with floor deck."""
    clean_scene()
    galv, rusted, grate = _make_materials()
    bm = bmesh.new()

    corners = [
        (-POST_XY, -POST_XY),
        (POST_XY, -POST_XY),
        (POST_XY, POST_XY),
        (-POST_XY, POST_XY),
    ]

    # 4 vertical galvanized steel tubular corner posts (r=0.032m, h=2.6m)
    for cx, cy in corners:
        _add_cylinder(bm, (cx, cy, 0.018), (cx, cy, BAY_H), POST_R, segments=10, mat_idx=0)
        # Top alignment spigot pin
        _add_cylinder(bm, (cx, cy, BAY_H), (cx, cy, BAY_H + 0.055), 0.020, segments=8, mat_idx=1)

        # Bolted steel base plate (0.14m x 0.14m x 0.018m) + 4 bolt heads
        bp = 0.068
        _add_box(bm, (cx - bp, cy - bp, 0.0), (cx + bp, cy + bp, 0.018), mat_idx=1)
        for bx in (-0.048, 0.048):
            for by in (-0.048, 0.048):
                _add_box(
                    bm,
                    (cx + bx - 0.008, cy + by - 0.008, 0.018),
                    (cx + bx + 0.008, cy + by + 0.008, 0.030),
                    mat_idx=0,
                )

        # Coupler clamps at lower (z=0.08) and upper (z=2.55) ledger junctions
        for z_cl in (0.08, 2.55):
            _add_cylinder(
                bm,
                (cx, cy, z_cl - 0.036),
                (cx, cy, z_cl + 0.036),
                POST_R + 0.014,
                segments=8,
                mat_idx=1,
            )
            # Clamp bolt boss facing inward toward bay center
            sx = -1.0 if cx > 0 else 1.0
            sy = -1.0 if cy > 0 else 1.0
            _add_box(
                bm,
                (min(cx, cx + sx * 0.058) - 0.014, min(cy, cy + sy * 0.058) - 0.014, z_cl - 0.022),
                (max(cx, cx + sx * 0.058) + 0.014, max(cy, cy + sy * 0.058) + 0.014, z_cl + 0.022),
                mat_idx=1,
            )

    # Horizontal ledger rails at z=0.08m and z=2.55m
    edges = [
        ((-POST_XY, -POST_XY), (POST_XY, -POST_XY)),
        ((POST_XY, -POST_XY), (POST_XY, POST_XY)),
        ((POST_XY, POST_XY), (-POST_XY, POST_XY)),
        ((-POST_XY, POST_XY), (-POST_XY, -POST_XY)),
    ]
    for z_rail in (0.08, 2.55):
        for (x0, y0), (x1, y1) in edges:
            _add_cylinder(bm, (x0, y0, z_rail), (x1, y1, z_rail), LEDGER_R, segments=8, mat_idx=0)

    # Sturdy grated metal walkway floor deck (2.0m x 2.0m, z=0.02..0.085)
    # Perimeter box-channel deck frame
    _add_box(bm, (-0.995, -0.995, 0.024), (0.995, -0.945, 0.082), mat_idx=0)
    _add_box(bm, (-0.995, 0.945, 0.024), (0.995, 0.995, 0.082), mat_idx=0)
    _add_box(bm, (-0.995, -0.945, 0.024), (-0.945, 0.945, 0.082), mat_idx=0)
    _add_box(bm, (0.945, -0.945, 0.024), (0.995, 0.945, 0.082), mat_idx=0)

    # Under-deck structural steel cross-bearers (3 X + 3 Y)
    for pos in (-0.48, 0.0, 0.48):
        _add_box(bm, (-0.945, pos - 0.015, 0.028), (0.945, pos + 0.015, 0.074), mat_idx=1)
        _add_box(bm, (pos - 0.015, -0.945, 0.028), (pos + 0.015, 0.945, 0.074), mat_idx=1)

    # Raised traction ribs on deck surface
    for pos in (-0.72, -0.24, 0.24, 0.72):
        _add_box(bm, (-0.945, pos - 0.008, 0.074), (0.945, pos + 0.008, 0.084), mat_idx=1)

    # Grated floor mesh surface (Slot 2: grate_mesh)
    _add_grate_quad_xy(bm, -0.945, 0.945, -0.945, 0.945, z_pos=0.078, mat_idx=2)

    return _finalize_and_export(bm, "scaff_bay_open", [galv, rusted, grate])


def build_wall_grated() -> Path:
    """2. scaff_wall_grated.glb: 2.0m x 2.6m steel angle-iron grated wall panel (XY plane)."""
    clean_scene()
    galv, rusted, grate = _make_materials()
    bm = bmesh.new()

    hw = BAY_W * 0.5  # 1.0m
    ft = 0.028  # half-depth of angle-iron frame (total 56mm thick)
    fw = 0.048  # frame face width

    # Outer perimeter angle-iron frame (Slot 0)
    _add_box(bm, (-hw, -ft, 0.0), (-hw + fw, ft, BAY_H), mat_idx=0)
    _add_box(bm, (hw - fw, -ft, 0.0), (hw, ft, BAY_H), mat_idx=0)
    _add_box(bm, (-hw + fw, -ft, 0.0), (hw - fw, ft, fw), mat_idx=0)
    _add_box(bm, (-hw + fw, -ft, BAY_H - fw), (hw - fw, ft, BAY_H), mat_idx=0)

    # Horizontal mid-rail at z=1.30m + center vertical stiffener
    z_mid = BAY_H * 0.5
    _add_box(bm, (-hw + fw, -ft * 0.9, z_mid - 0.026), (hw - fw, ft * 0.9, z_mid + 0.026), mat_idx=0)
    _add_box(bm, (-0.018, -ft * 0.75, fw), (0.018, ft * 0.75, BAY_H - fw), mat_idx=0)

    # Corner welded gusset plates & scaffolding clamp brackets (Slot 1)
    for sx in (-1.0, 1.0):
        gx0 = -hw + fw if sx < 0 else hw - fw - 0.11
        gx1 = gx0 + 0.11
        for gz0, gz1 in ((fw, fw + 0.11), (BAY_H - fw - 0.11, BAY_H - fw)):
            _add_box(bm, (gx0, -ft * 0.65, gz0), (gx1, ft * 0.65, gz1), mat_idx=1)
        # Side mounting coupler lugs at 3 heights
        for zl in (0.28, z_mid, BAY_H - 0.28):
            lx0 = -hw - 0.018 if sx < 0 else hw - 0.004
            lx1 = -hw + 0.004 if sx < 0 else hw + 0.018
            _add_box(bm, (lx0, -0.022, zl - 0.035), (lx1, 0.022, zl + 0.035), mat_idx=1)

    # 3D diagonal steel lattice struts (lower & upper bays, left & right of center mullion)
    _add_x_lattice_xz(bm, -hw + fw, -0.018, fw, z_mid - 0.026, cols=1, mat_idx=1)
    _add_x_lattice_xz(bm, 0.018, hw - fw, fw, z_mid - 0.026, cols=1, mat_idx=1)
    _add_x_lattice_xz(bm, -hw + fw, -0.018, z_mid + 0.026, BAY_H - fw, cols=1, mat_idx=1)
    _add_x_lattice_xz(bm, 0.018, hw - fw, z_mid + 0.026, BAY_H - fw, cols=1, mat_idx=1)

    # Thin planar grate quads (Slot 2: grate_mesh) ready for alpha-tested scaffolding_grate.tres
    _add_grate_quad_xz(bm, -hw + fw, hw - fw, fw, z_mid - 0.026, y_pos=0.0, mat_idx=2)
    _add_grate_quad_xz(bm, -hw + fw, hw - fw, z_mid + 0.026, BAY_H - fw, y_pos=0.0, mat_idx=2)

    return _finalize_and_export(bm, "scaff_wall_grated", [galv, rusted, grate])


def build_wall_doorway() -> Path:
    """3. scaff_wall_doorway.glb: 2.0m x 2.6m frame with 1.1m x 2.15m doorway + transom/piers."""
    clean_scene()
    galv, rusted, grate = _make_materials()
    bm = bmesh.new()

    hw = BAY_W * 0.5  # 1.0m
    hdw = DOOR_W * 0.5  # 0.55m
    ft = 0.030
    fw = 0.048

    # Outer left/right jambs & top header
    _add_box(bm, (-hw, -ft, 0.0), (-hw + fw, ft, BAY_H), mat_idx=0)
    _add_box(bm, (hw - fw, -ft, 0.0), (hw, ft, BAY_H), mat_idx=0)
    _add_box(bm, (-hw + fw, -ft, BAY_H - fw), (hw - fw, ft, BAY_H), mat_idx=0)

    # Bottom sills under side piers only (doorway threshold remains completely flush/open)
    _add_box(bm, (-hw + fw, -ft, 0.0), (-hdw, ft, fw), mat_idx=0)
    _add_box(bm, (hdw, -ft, 0.0), (hw - fw, ft, fw), mat_idx=0)

    # Doorway jamb posts (extending full height to top header for structural rigidity)
    _add_box(bm, (-hdw - fw, -ft, 0.0), (-hdw, ft, BAY_H - fw), mat_idx=0)
    _add_box(bm, (hdw, -ft, 0.0), (hdw + fw, ft, BAY_H - fw), mat_idx=0)

    # Doorway lintel beam at z=2.15..2.205m across full width
    _add_box(bm, (-hw + fw, -ft, DOOR_H), (hw - fw, ft, DOOR_H + 0.055), mat_idx=0)

    # Mid-rail bars inside left & right side piers
    z_pier_mid = DOOR_H * 0.5
    _add_box(bm, (-hw + fw, -ft * 0.85, z_pier_mid - 0.022), (-hdw - fw, ft * 0.85, z_pier_mid + 0.022), mat_idx=0)
    _add_box(bm, (hdw + fw, -ft * 0.85, z_pier_mid - 0.022), (hw - fw, ft * 0.85, z_pier_mid + 0.022), mat_idx=0)

    # Welded strike/hinge mounting plates & corner gussets (Slot 1)
    for zl in (0.30, 1.08, 1.85):
        _add_box(bm, (-hdw - 0.012, -0.020, zl - 0.045), (-hdw + 0.004, 0.020, zl + 0.045), mat_idx=1)
    _add_box(bm, (hdw - 0.004, -0.022, 0.98), (hdw + 0.012, 0.022, 1.16), mat_idx=1)

    # 3D diagonal steel lattice struts in side piers & transom
    for xa, xb in ((-hw + fw, -hdw - fw), (hdw + fw, hw - fw)):
        _add_x_lattice_xz(bm, xa, xb, fw, z_pier_mid - 0.022, cols=1, bar_half_w=0.008, mat_idx=1)
        _add_x_lattice_xz(bm, xa, xb, z_pier_mid + 0.022, DOOR_H, cols=1, bar_half_w=0.008, mat_idx=1)
        _add_grate_quad_xz(bm, xa, xb, fw, DOOR_H, y_pos=0.0, mat_idx=2)

    # Transom bay above doorway (z=2.205..2.552)
    z_tr0 = DOOR_H + 0.055
    z_tr1 = BAY_H - fw
    _add_x_lattice_xz(bm, -hdw, hdw, z_tr0, z_tr1, cols=2, bar_half_w=0.008, mat_idx=1)
    _add_x_lattice_xz(bm, -hw + fw, -hdw - fw, z_tr0, z_tr1, cols=1, bar_half_w=0.007, mat_idx=1)
    _add_x_lattice_xz(bm, hdw + fw, hw - fw, z_tr0, z_tr1, cols=1, bar_half_w=0.007, mat_idx=1)
    _add_grate_quad_xz(bm, -hw + fw, hw - fw, z_tr0, z_tr1, y_pos=0.0, mat_idx=2)

    return _finalize_and_export(bm, "scaff_wall_doorway", [galv, rusted, grate])


def build_ceiling_grated() -> Path:
    """4. scaff_ceiling_grated.glb: 2.0m x 2.0m x 0.10m grated steel ceiling/walkable deck."""
    clean_scene()
    galv, rusted, grate = _make_materials()
    bm = bmesh.new()

    hw = BAY_W * 0.5  # 1.0m
    h = 0.10
    web_t = 0.016
    flange_w = 0.055
    flange_t = 0.016

    # Perimeter C-channel frame (web + top/bottom inward flanges on all 4 sides, Slot 0)
    # South (-Y) and North (+Y) channels
    for sy in (-1.0, 1.0):
        y_out = sy * hw
        y_web = sy * (hw - web_t)
        y_in = sy * (hw - flange_w)
        _add_box(bm, (-hw, min(y_out, y_web), 0.0), (hw, max(y_out, y_web), h), mat_idx=0)
        _add_box(bm, (-hw, min(y_out, y_in), 0.0), (hw, max(y_out, y_in), flange_t), mat_idx=0)
        _add_box(bm, (-hw, min(y_out, y_in), h - flange_t), (hw, max(y_out, y_in), h), mat_idx=0)

    # West (-X) and East (+X) channels
    for sx in (-1.0, 1.0):
        x_out = sx * hw
        x_web = sx * (hw - web_t)
        x_in = sx * (hw - flange_w)
        _add_box(bm, (min(x_out, x_web), -hw + web_t, 0.0), (max(x_out, x_web), hw - web_t, h), mat_idx=0)
        _add_box(bm, (min(x_out, x_in), -hw + flange_w, 0.0), (max(x_out, x_in), hw - flange_w, flange_t), mat_idx=0)
        _add_box(bm, (min(x_out, x_in), -hw + flange_w, h - flange_t), (max(x_out, x_in), hw - flange_w, h), mat_idx=0)

    # Structural cross-ribs (3 X + 3 Y joists, Slot 1)
    span = hw - web_t
    for pos in (-0.50, 0.0, 0.50):
        _add_box(bm, (-span, pos - 0.014, 0.016), (span, pos + 0.014, h - 0.012), mat_idx=1)
        _add_box(bm, (pos - 0.014, -span, 0.016), (pos + 0.014, span, h - 0.012), mat_idx=1)

    # Secondary thin grate bearing bars on top surface for visual richness
    for pos in (-0.75, -0.25, 0.25, 0.75):
        _add_box(bm, (-span, pos - 0.007, h - 0.016), (span, pos + 0.007, h - 0.004), mat_idx=1)

    # Corner tie brackets (Slot 1)
    for cx in (-hw + 0.09, hw - 0.09):
        for cy in (-hw + 0.09, hw - 0.09):
            _add_box(bm, (cx - 0.055, cy - 0.055, 0.008), (cx + 0.055, cy + 0.055, 0.024), mat_idx=1)

    # Walkable wire-mesh grate quad (Slot 2: grate_mesh)
    _add_grate_quad_xy(bm, -span, span, -span, span, z_pos=h - 0.008, mat_idx=2)

    return _finalize_and_export(bm, "scaff_ceiling_grated", [galv, rusted, grate])


def build_floor_deck() -> Path:
    """5. scaff_floor_deck.glb: 2.0m x 2.0m standalone steel/plank walkway platform with toe-boards."""
    clean_scene()
    galv, rusted, grate = _make_materials()
    bm = bmesh.new()

    hw = BAY_W * 0.5  # 1.0m
    deck_h = 0.080

    # Perimeter steel ledger-bearing frame (Slot 0)
    _add_box(bm, (-hw, -hw, 0.0), (hw, -hw + 0.045, deck_h), mat_idx=0)
    _add_box(bm, (-hw, hw - 0.045, 0.0), (hw, hw, deck_h), mat_idx=0)
    _add_box(bm, (-hw, -hw + 0.045, 0.0), (-hw + 0.045, hw - 0.045, deck_h), mat_idx=0)
    _add_box(bm, (hw - 0.045, -hw + 0.045, 0.0), (hw, hw - 0.045, deck_h), mat_idx=0)

    # Under-deck transverse stiffeners (Slot 1)
    for y_pos in (-0.60, 0.0, 0.60):
        _add_box(bm, (-hw + 0.045, y_pos - 0.018, 0.008), (hw - 0.045, y_pos + 0.018, 0.050), mat_idx=1)

    # 4 heavy industrial steel walkway planks running along Y (Godot Z) with drainage gaps
    plank_w = 0.445
    plank_centers = (-0.705, -0.235, 0.235, 0.705)
    for idx, px in enumerate(plank_centers):
        x0 = px - plank_w * 0.5
        x1 = px + plank_w * 0.5
        # Plank side lips (Slot 0)
        _add_box(bm, (x0, -hw + 0.045, 0.042), (x0 + 0.032, hw - 0.045, deck_h), mat_idx=0)
        _add_box(bm, (x1 - 0.032, -hw + 0.045, 0.042), (x1, hw - 0.045, deck_h), mat_idx=0)
        # Central plank plate (Slot 0 on outer planks, Slot 2 grate inlay on inner 2 planks)
        if idx in (0, 3):
            _add_box(bm, (x0 + 0.032, -hw + 0.045, 0.056), (x1 - 0.032, hw - 0.045, deck_h), mat_idx=0)
            # Anti-slip cross cleats
            for cy in (-0.72, -0.36, 0.0, 0.36, 0.72):
                _add_box(bm, (x0 + 0.04, cy - 0.012, deck_h), (x1 - 0.04, cy + 0.012, deck_h + 0.006), mat_idx=1)
        else:
            _add_grate_quad_xy(bm, x0 + 0.032, x1 - 0.032, -hw + 0.045, hw - 0.045, z_pos=deck_h - 0.004, mat_idx=2)
            for cy in (-0.64, -0.22, 0.22, 0.64):
                _add_box(bm, (x0 + 0.032, cy - 0.010, 0.056), (x1 - 0.032, cy + 0.010, deck_h), mat_idx=1)

    # Raised steel toe-boards (kick-plates) along left (-X) and right (+X) edges (z=0.08..0.22m)
    toe_h = 0.14
    for sx in (-1.0, 1.0):
        tx0 = -hw if sx < 0 else hw - 0.022
        tx1 = -hw + 0.022 if sx < 0 else hw
        _add_box(bm, (tx0, -hw, deck_h), (tx1, hw, deck_h + toe_h), mat_idx=1)
        # Top rolled lip on toe-board
        lx0 = -hw if sx < 0 else hw - 0.036
        lx1 = -hw + 0.036 if sx < 0 else hw
        _add_box(bm, (lx0, -hw, deck_h + toe_h - 0.016), (lx1, hw, deck_h + toe_h), mat_idx=0)
        # Toe-board clamp brackets at 3 points
        for by in (-0.82, 0.0, 0.82):
            bx0 = -hw - 0.012 if sx < 0 else hw - 0.028
            bx1 = -hw + 0.028 if sx < 0 else hw + 0.012
            _add_box(bm, (bx0, by - 0.024, deck_h - 0.010), (bx1, by + 0.024, deck_h + 0.065), mat_idx=0)

    # 4 corner ledger-hook claws underneath (Slot 1)
    for sx in (-0.88, 0.88):
        for sy in (-0.96, 0.96):
            _add_box(bm, (sx - 0.032, sy - 0.026, -0.042), (sx + 0.032, sy + 0.026, 0.008), mat_idx=1)

    return _finalize_and_export(bm, "scaff_floor_deck", [galv, rusted, grate])


def build_cage_door() -> Path:
    """6. scaff_cage_door.glb: 1.10m x 2.15m chainlink/grated steel cage door with handle & hinges."""
    clean_scene()
    galv, rusted, grate = _make_materials()
    bm = bmesh.new()

    # 5mm clearance inside 1.10m x 2.15m doorway opening
    hw = DOOR_W * 0.5 - 0.005  # 0.545m
    h_bot = 0.010
    h_top = DOOR_H - 0.010  # 2.140m
    ft = 0.022  # half thickness (44mm steel box-section door frame)
    fw = 0.042

    # Outer rectangular steel door frame (Slot 0)
    _add_box(bm, (-hw, -ft, h_bot), (-hw + fw, ft, h_top), mat_idx=0)
    _add_box(bm, (hw - fw, -ft, h_bot), (hw, ft, h_top), mat_idx=0)
    _add_box(bm, (-hw + fw, -ft, h_bot), (hw - fw, ft, h_bot + fw), mat_idx=0)
    _add_box(bm, (-hw + fw, -ft, h_top - fw), (hw - fw, ft, h_top), mat_idx=0)

    # Horizontal mid-lock rail (z=1.02..1.08) and lower kick-panel rail (z=0.25..0.29)
    _add_box(bm, (-hw + fw, -ft, 1.02), (hw - fw, ft, 1.08), mat_idx=0)
    _add_box(bm, (-hw + fw, -ft * 0.9, 0.25), (hw - fw, ft * 0.9, 0.29), mat_idx=0)

    # Solid rusted steel kick-plate at bottom (z=0.052..0.25) (Slot 1)
    _add_box(bm, (-hw + fw, -0.009, h_bot + fw), (hw - fw, 0.009, 0.25), mat_idx=1)

    # 3D diagonal steel lattice braces in lower & upper mesh bays
    _add_x_lattice_xz(bm, -hw + fw, hw - fw, 0.29, 1.02, cols=1, bar_half_w=0.009, mat_idx=0)
    _add_x_lattice_xz(bm, -hw + fw, hw - fw, 1.08, h_top - fw, cols=1, bar_half_w=0.009, mat_idx=0)

    # Chainlink / expanded-metal grate quads (Slot 2: grate_mesh)
    _add_grate_quad_xz(bm, -hw + fw, hw - fw, 0.29, 1.02, y_pos=0.0, mat_idx=2)
    _add_grate_quad_xz(bm, -hw + fw, hw - fw, 1.08, h_top - fw, y_pos=0.0, mat_idx=2)

    # 3 heavy industrial barrel hinges on left (-X) edge (Slot 1)
    for zh in (0.30, 1.08, 1.85):
        _add_cylinder(bm, (-hw - 0.012, 0.0, zh - 0.048), (-hw - 0.012, 0.0, zh + 0.048), 0.013, segments=8, mat_idx=1)
        _add_box(bm, (-hw - 0.010, -0.025, zh - 0.032), (-hw + 0.055, 0.025, zh + 0.032), mat_idx=1)

    # Industrial padlock lockbox + dual U-shaped pull handles on right (+X) edge (Slot 1)
    _add_box(bm, (hw - 0.13, -0.028, 0.96), (hw - 0.01, 0.028, 1.15), mat_idx=1)
    # Padlock hasp eye protruding slightly
    _add_box(bm, (hw - 0.01, -0.010, 1.03), (hw + 0.026, 0.010, 1.08), mat_idx=0)
    # Front (-Y) and Back (+Y) industrial U-pull handles
    hx = hw - 0.075
    for sy in (-1.0, 1.0):
        y_base = sy * 0.028
        y_grip = sy * 0.078
        _add_cylinder(bm, (hx, y_base, 0.99), (hx, y_grip, 0.99), 0.009, segments=6, mat_idx=0)
        _add_cylinder(bm, (hx, y_base, 1.12), (hx, y_grip, 1.12), 0.009, segments=6, mat_idx=0)
        _add_cylinder(bm, (hx, y_grip, 0.985), (hx, y_grip, 1.125), 0.011, segments=8, mat_idx=0)

    return _finalize_and_export(bm, "scaff_cage_door", [galv, rusted, grate])


def build_support_legs() -> Path:
    """7. scaff_support_legs.glb: 2.0m x 2.0m x 2.0m adjustable stilt frame with X-bracing."""
    clean_scene()
    galv, rusted, _ = _make_materials()
    bm = bmesh.new()

    stilt_h = 2.0
    corners = [
        (-POST_XY, -POST_XY),
        (POST_XY, -POST_XY),
        (POST_XY, POST_XY),
        (-POST_XY, POST_XY),
    ]

    # 4 vertical adjustable stilt legs
    for cx, cy in corners:
        # Base footplate (0.16m x 0.16m x 0.02m, Slot 1)
        _add_box(bm, (cx - 0.08, cy - 0.08, 0.0), (cx + 0.08, cy + 0.08, 0.020), mat_idx=1)
        # Threaded screw-jack spindle (z=0.02..0.28, Slot 1)
        _add_cylinder(bm, (cx, cy, 0.020), (cx, cy, 0.28), 0.020, segments=8, mat_idx=1)
        # Adjustment wing-nut collar at z=0.23..0.27
        _add_cylinder(bm, (cx, cy, 0.23), (cx, cy, 0.27), 0.044, segments=6, mat_idx=1)
        _add_box(bm, (cx - 0.072, cy - 0.012, 0.24), (cx + 0.072, cy + 0.012, 0.262), mat_idx=1)
        # Main vertical galvanized steel stilt tube (z=0.26..2.00, r=0.032m, Slot 0)
        _add_cylinder(bm, (cx, cy, 0.26), (cx, cy, stilt_h), POST_R, segments=10, mat_idx=0)
        # Top saddle plate & spigot coupler pin (z=1.96..2.06)
        _add_box(bm, (cx - 0.062, cy - 0.062, stilt_h - 0.024), (cx + 0.062, cy + 0.062, stilt_h), mat_idx=1)
        _add_cylinder(bm, (cx, cy, stilt_h), (cx, cy, stilt_h + 0.055), 0.020, segments=8, mat_idx=1)

        # Coupler clamps at z=0.34 and z=1.90
        for zc in (0.34, 1.90):
            _add_cylinder(bm, (cx, cy, zc - 0.032), (cx, cy, zc + 0.032), POST_R + 0.013, segments=8, mat_idx=1)

    # Horizontal perimeter tie ledgers at z=0.34m and z=1.90m + 4-sided X-bracing
    faces_spec = [
        ((-POST_XY, -POST_XY), (POST_XY, -POST_XY), (0.0, -1.0, 0.0)),
        ((POST_XY, -POST_XY), (POST_XY, POST_XY), (1.0, 0.0, 0.0)),
        ((POST_XY, POST_XY), (-POST_XY, POST_XY), (0.0, 1.0, 0.0)),
        ((-POST_XY, POST_XY), (-POST_XY, -POST_XY), (-1.0, 0.0, 0.0)),
    ]
    z_lo = 0.34
    z_hi = 1.90
    for (x0, y0), (x1, y1), normal in faces_spec:
        _add_cylinder(bm, (x0, y0, z_lo), (x1, y1, z_lo), 0.022, segments=8, mat_idx=0)
        _add_cylinder(bm, (x0, y0, z_hi), (x1, y1, z_hi), 0.022, segments=8, mat_idx=0)

        # Diagonal X-bracing struts offset slightly along face normal to avoid coplanar overlap
        off = 0.012
        nx, ny, nz = normal
        _add_cylinder(
            bm,
            (x0 + nx * off, y0 + ny * off, z_lo),
            (x1 + nx * off, y1 + ny * off, z_hi),
            0.016,
            segments=6,
            mat_idx=0,
        )
        _add_cylinder(
            bm,
            (x1 - nx * off, y1 - ny * off, z_lo),
            (x0 - nx * off, y0 - ny * off, z_hi),
            0.016,
            segments=6,
            mat_idx=0,
        )

        # Center X-intersection clamp plate (Slot 1)
        mx = (x0 + x1) * 0.5
        my = (y0 + y1) * 0.5
        mz = (z_lo + z_hi) * 0.5
        _add_beam(
            bm,
            (mx, my, mz - 0.042),
            (mx, my, mz + 0.042),
            normal_dir=normal,
            half_normal=0.026,
            half_width=0.042,
            mat_idx=1,
        )

    return _finalize_and_export(bm, "scaff_support_legs", [galv, rusted])


def main() -> None:
    """Generate all 7 modular scaffolding labyrinth kit GLBs."""
    _OUT_DIR.mkdir(parents=True, exist_ok=True)
    builders = [
        build_bay_open,
        build_wall_grated,
        build_wall_doorway,
        build_ceiling_grated,
        build_floor_deck,
        build_cage_door,
        build_support_legs,
    ]
    outputs: list[Path] = []
    for builder in builders:
        outputs.append(builder())
    print(f"[ScaffKit] Generated {len(outputs)} GLBs in {_OUT_DIR}")


if __name__ == "__main__":
    main()
