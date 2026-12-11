"""Procedural Blender generator for Recharger Sequence props.

Generates 3 game-ready GLB props:
1. ceiling_lamp_drum -> assets/models/ceiling_lamp_drum/ceiling_lamp_drum.glb
   Fluted/ribbed warm translucent upper drum shade + spoked radial wrought-iron bottom cage grid
   over frosted diffuser + ceiling stem (matches PIC1 reference).
2. keycard_lock -> assets/models/keycard_lock/keycard_lock.glb
   Armored industrial wall-mounted keycard terminal (~0.32x0.48x0.16m) with card-swipe slot,
   conduit entry gland, keypad detail, and dedicated ReaderMesh LED/slot target.
3. stair_straight_1m_h_dressed -> assets/models/stair_straight_1m_h_dressed/stair_straight_1m_h_dressed.glb
   Exact 2.0x2.0x1.0m 5-step industrial stair with cast concrete stepped core + plinth,
   mitered bolted steel stringers, diamond-tread steps, and nosing bars (zero Z-fighting).
"""

from __future__ import annotations

import argparse
import math
from pathlib import Path
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

BLENDER_TOOLS_DIR: Path = Path(__file__).resolve().parents[1]
if str(BLENDER_TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(BLENDER_TOOLS_DIR))

from common.exporter import clean_scene, export_godot_glb  # noqa: E402
from common.garage_pbr import apply_metric_box_uv, load_project_pbr  # noqa: E402
from common.materials import create_pbr_material  # noqa: E402

REPO_ROOT: Path = Path(__file__).resolve().parents[3]


def _set_smooth_by_angle(obj: bpy.types.Object, angle_deg: float = 38.0) -> None:
    if obj.type != "MESH" or obj.data is None:
        return
    for poly in obj.data.polygons:
        poly.use_smooth = True
    mod = obj.modifiers.new(name="EdgeSplit", type="EDGE_SPLIT")
    mod.split_angle = math.radians(angle_deg)
    mod.use_edge_angle = True


def _bm_to_obj(
    bm: bmesh.types.BMesh,
    name: str,
    mat: bpy.types.Material,
    smooth_angle: float | None = 38.0,
) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(mat)
    if smooth_angle is not None:
        _set_smooth_by_angle(obj, smooth_angle)
    return obj


def _add_box(
    bm: bmesh.types.BMesh,
    size: tuple[float, float, float],
    center: tuple[float, float, float] = (0.0, 0.0, 0.0),
    rot_euler: tuple[float, float, float] = (0.0, 0.0, 0.0),
    bevel: float = 0.0,
) -> None:
    sx, sy, sz = size
    mat = (
        Matrix.Translation(center)
        @ Matrix.Rotation(rot_euler[2], 4, "Z")
        @ Matrix.Rotation(rot_euler[1], 4, "Y")
        @ Matrix.Rotation(rot_euler[0], 4, "X")
        @ Matrix.Diagonal((sx, sy, sz, 1.0))
    )
    res = bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
    if bevel > 0.0:
        edges = list({e for v in res["verts"] for e in v.link_edges})
        bmesh.ops.bevel(
            bm,
            geom=edges,
            offset=bevel,
            offset_type="OFFSET",
            segments=1,
            profile=0.5,
            affect="EDGES",
            clamp_overlap=True,
        )


def _add_cylinder(
    bm: bmesh.types.BMesh,
    radius: float,
    depth: float,
    segments: int = 16,
    center: tuple[float, float, float] = (0.0, 0.0, 0.0),
    rot_euler: tuple[float, float, float] = (0.0, 0.0, 0.0),
    cap_ends: bool = True,
) -> None:
    mat = (
        Matrix.Translation(center)
        @ Matrix.Rotation(rot_euler[2], 4, "Z")
        @ Matrix.Rotation(rot_euler[1], 4, "Y")
        @ Matrix.Rotation(rot_euler[0], 4, "X")
    )
    bmesh.ops.create_cone(
        bm,
        cap_ends=cap_ends,
        cap_tris=False,
        segments=segments,
        radius1=radius,
        radius2=radius,
        depth=depth,
        matrix=mat,
    )


def _add_ring_tube(
    bm: bmesh.types.BMesh,
    r_inner: float,
    r_outer: float,
    depth: float,
    segments: int = 32,
    center: tuple[float, float, float] = (0.0, 0.0, 0.0),
) -> None:
    cx, cy, cz = center
    hz = depth * 0.5
    bot_in: list[bmesh.types.BMVert] = []
    bot_out: list[bmesh.types.BMVert] = []
    top_in: list[bmesh.types.BMVert] = []
    top_out: list[bmesh.types.BMVert] = []
    for i in range(segments):
        a = 2.0 * math.pi * i / segments
        ca, sa = math.cos(a), math.sin(a)
        bot_in.append(bm.verts.new((cx + r_inner * ca, cy + r_inner * sa, cz - hz)))
        bot_out.append(bm.verts.new((cx + r_outer * ca, cy + r_outer * sa, cz - hz)))
        top_in.append(bm.verts.new((cx + r_inner * ca, cy + r_inner * sa, cz + hz)))
        top_out.append(bm.verts.new((cx + r_outer * ca, cy + r_outer * sa, cz + hz)))
    for i in range(segments):
        j = (i + 1) % segments
        bm.faces.new((bot_out[i], bot_out[j], top_out[j], top_out[i]))
        bm.faces.new((top_in[i], top_in[j], bot_in[j], bot_in[i]))
        bm.faces.new((top_out[i], top_out[j], top_in[j], top_in[i]))
        bm.faces.new((bot_in[i], bot_in[j], bot_out[j], bot_out[i]))


def _make_emissive_mat(
    name: str,
    base_color: tuple[float, float, float, float],
    emission_color: tuple[float, float, float, float],
    emission_strength: float,
    roughness: float = 0.35,
) -> bpy.types.Material:
    mat = create_pbr_material(name=name, base_color=base_color, metallic=0.0, roughness=roughness)
    if mat.use_nodes:
        bsdf = mat.node_tree.nodes.get("Principled BSDF")
        if bsdf is not None:
            if "Emission Color" in bsdf.inputs:
                bsdf.inputs["Emission Color"].default_value = emission_color
            if "Emission Strength" in bsdf.inputs:
                bsdf.inputs["Emission Strength"].default_value = emission_strength
    return mat


def _tri_count(objs: list[bpy.types.Object]) -> int:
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


def _world_bounds(objs: list[bpy.types.Object]) -> list[float]:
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
    sz = maxs - mins
    return [round(sz.x, 4), round(sz.y, 4), round(sz.z, 4)]


# =============================================================================
# 1. CEILING LAMP DRUM (MATCHES PIC1 REFERENCE)
# =============================================================================


def build_ceiling_lamp_drum() -> list[bpy.types.Object]:
    """Build cylindrical fluted drum ceiling lamp with spoked wrought-iron bottom cage."""
    mat_iron = load_project_pbr(
        slug="gothic_wrought_metal",
        mat_name="M_lamp_wrought_iron",
        metallic_fallback=0.88,
        roughness_fallback=0.45,
    )
    mat_shade = _make_emissive_mat(
        name="M_lamp_drum_shade",
        base_color=(0.76, 0.56, 0.42, 1.0),
        emission_color=(1.0, 0.68, 0.38, 1.0),
        emission_strength=1.4,
        roughness=0.52,
    )
    mat_diffuser = _make_emissive_mat(
        name="M_lamp_drum_diffuser",
        base_color=(0.94, 0.90, 0.80, 1.0),
        emission_color=(1.0, 0.92, 0.74, 1.0),
        emission_strength=2.2,
        roughness=0.28,
    )

    bm_metal = bmesh.new()
    bm_shade = bmesh.new()
    bm_diffuser = bmesh.new()

    # Pivot at ceiling mount z = 0.0, hanging downward (-Z in Blender -> -Y in Godot)
    # Ceiling canopy rose & mounting plate
    _add_cylinder(bm_metal, radius=0.085, depth=0.022, segments=20, center=(0.0, 0.0, -0.011))
    bmesh.ops.create_cone(
        bm_metal,
        cap_ends=True,
        cap_tris=False,
        segments=20,
        radius1=0.042,
        radius2=0.072,
        depth=0.036,
        matrix=Matrix.Translation((0.0, 0.0, -0.040)),
    )
    # Suspension stem rod (z = -0.055 .. -0.26)
    _add_cylinder(bm_metal, radius=0.014, depth=0.22, segments=12, center=(0.0, 0.0, -0.16))
    # Upper drum collar & cap plate
    _add_cylinder(bm_metal, radius=0.032, depth=0.032, segments=14, center=(0.0, 0.0, -0.265))
    _add_cylinder(bm_metal, radius=0.275, depth=0.018, segments=32, center=(0.0, 0.0, -0.280))

    # Fluted/ribbed cylindrical warm translucent shade (dia ~0.55m, height 0.28m: z = -0.28 .. -0.56)
    shade_top_z = -0.285
    shade_bot_z = -0.560
    segs = 48  # 16 vertical flutes x 3 verts per flute
    flutes = 16
    r_base = 0.268
    r_amp = 0.011
    z_rings = 4

    outer_rings: list[list[bmesh.types.BMVert]] = []
    for rz_i in range(z_rings + 1):
        t = rz_i / z_rings
        z_val = shade_top_z + (shade_bot_z - shade_top_z) * t
        # Slight drum barrel taper (slightly narrower at bottom like PIC1)
        taper = 1.0 - 0.035 * t
        ring: list[bmesh.types.BMVert] = []
        for s in range(segs):
            a = 2.0 * math.pi * s / segs
            r = (r_base + r_amp * math.cos(flutes * a)) * taper
            ring.append(bm_shade.verts.new((r * math.cos(a), r * math.sin(a), z_val)))
        outer_rings.append(ring)

    for rz_i in range(z_rings):
        r0 = outer_rings[rz_i]
        r1 = outer_rings[rz_i + 1]
        for s in range(segs):
            sn = (s + 1) % segs
            bm_shade.faces.new((r0[s], r1[s], r1[sn], r0[sn]))

    # Subtle inner wall so underside glimpse looks thick
    inner_top: list[bmesh.types.BMVert] = []
    inner_bot: list[bmesh.types.BMVert] = []
    for s in range(segs):
        a = 2.0 * math.pi * s / segs
        r_in = r_base - 0.018
        inner_top.append(bm_shade.verts.new((r_in * math.cos(a), r_in * math.sin(a), shade_top_z)))
        inner_bot.append(bm_shade.verts.new((r_in * math.cos(a), r_in * math.sin(a), shade_bot_z)))
    for s in range(segs):
        sn = (s + 1) % segs
        bm_shade.faces.new((inner_top[s], inner_top[sn], inner_bot[sn], inner_bot[s]))
        bm_shade.faces.new((outer_rings[-1][s], inner_bot[s], inner_bot[sn], outer_rings[-1][sn]))

    # Bottom frosted diffuser disc (z = -0.556)
    _add_cylinder(
        bm_diffuser,
        radius=0.258,
        depth=0.014,
        segments=32,
        center=(0.0, 0.0, -0.554),
    )

    # Spoked radial wrought-iron bottom cage grid (matches PIC1 concentric rings + radial spokes)
    cage_z = -0.564
    # Outer rim ring, mid ring, inner hub ring
    _add_ring_tube(bm_metal, 0.252, 0.275, 0.024, segments=32, center=(0.0, 0.0, cage_z + 0.004))
    _add_ring_tube(bm_metal, 0.148, 0.164, 0.016, segments=28, center=(0.0, 0.0, cage_z))
    _add_ring_tube(bm_metal, 0.058, 0.074, 0.016, segments=20, center=(0.0, 0.0, cage_z))
    # Center hub finial button
    _add_cylinder(bm_metal, radius=0.018, depth=0.022, segments=12, center=(0.0, 0.0, cage_z - 0.004))

    # 8 primary spokes from inner hub ring to outer rim
    for i in range(8):
        a = 2.0 * math.pi * i / 8
        r_mid = (0.066 + 0.262) * 0.5
        length = 0.262 - 0.066
        _add_box(
            bm_metal,
            (length, 0.014, 0.015),
            (r_mid * math.cos(a), r_mid * math.sin(a), cage_z),
            rot_euler=(0.0, 0.0, a),
        )
    # 8 secondary spokes between mid ring and outer rim (staggered 22.5 deg like PIC1)
    for i in range(8):
        a = 2.0 * math.pi * (i + 0.5) / 8
        r_mid = (0.156 + 0.262) * 0.5
        length = 0.262 - 0.156
        _add_box(
            bm_metal,
            (length, 0.012, 0.014),
            (r_mid * math.cos(a), r_mid * math.sin(a), cage_z),
            rot_euler=(0.0, 0.0, a),
        )

    return [
        _bm_to_obj(bm_metal, "ceiling_lamp_drum_metal", mat_iron, smooth_angle=38.0),
        _bm_to_obj(bm_shade, "ceiling_lamp_drum_shade", mat_shade, smooth_angle=55.0),
        _bm_to_obj(bm_diffuser, "ceiling_lamp_drum_diffuser", mat_diffuser, smooth_angle=45.0),
    ]


# =============================================================================
# 2. ARMORED INDUSTRIAL KEYCARD LOCK TERMINAL (~0.32 x 0.48 x 0.16m)
# =============================================================================


def build_keycard_lock() -> list[bpy.types.Object]:
    """Build wall-mounted armored keycard terminal with card-swipe slot, keypad & LED ReaderMesh."""
    mat_body = load_project_pbr(
        slug="painted_industrial_metal",
        mat_name="M_keycard_body",
        metallic_fallback=0.72,
        roughness_fallback=0.50,
    )
    mat_trim = load_project_pbr(
        slug="gothic_wrought_metal",
        mat_name="M_keycard_trim",
        metallic_fallback=0.88,
        roughness_fallback=0.42,
    )
    mat_reader = _make_emissive_mat(
        name="M_keycard_reader_led",
        base_color=(0.95, 0.12, 0.12, 1.0),
        emission_color=(1.0, 0.15, 0.15, 1.0),
        emission_strength=2.0,
        roughness=0.22,
    )

    bm_body = bmesh.new()
    bm_trim = bmesh.new()
    bm_reader = bmesh.new()

    # Orientation: X width [-0.16, 0.16], Z height [-0.24, 0.24], Y depth [-0.08, 0.08]
    # Front faces Blender -Y (which becomes Godot +Z).

    # Heavy wall-mount backplate + 4 hex corner anchor bolts (back at y = +0.08)
    _add_box(bm_trim, (0.32, 0.020, 0.44), (0.0, 0.070, 0.0), bevel=0.004)
    for sx in (-0.135, 0.135):
        for sz in (-0.195, 0.195):
            _add_cylinder(
                bm_trim,
                radius=0.011,
                depth=0.018,
                segments=6,
                center=(sx, 0.056, sz),
                rot_euler=(math.pi * 0.5, 0.0, 0.0),
            )

    # Armored main housing enclosure
    _add_box(bm_body, (0.27, 0.115, 0.39), (-0.005, 0.005, -0.005), bevel=0.010)
    # Protective upper rain hood / visor overhang
    _add_box(
        bm_trim,
        (0.285, 0.145, 0.022),
        (-0.005, -0.005, 0.192),
        rot_euler=(math.radians(8.0), 0.0, 0.0),
        bevel=0.004,
    )
    # Recessed faceplate bezel
    _add_box(bm_trim, (0.23, 0.016, 0.34), (-0.008, -0.055, -0.008), bevel=0.004)

    # Vertical card-swipe slot assembly on right side (x = +0.078)
    _add_box(bm_trim, (0.022, 0.042, 0.25), (0.058, -0.064, -0.010), bevel=0.003)
    _add_box(bm_trim, (0.022, 0.042, 0.25), (0.100, -0.064, -0.010), bevel=0.003)
    # Slot backing groove
    _add_box(bm_body, (0.024, 0.022, 0.24), (0.079, -0.058, -0.010))

    # 3x4 industrial keypad buttons on lower-left front face
    for row in range(4):
        for col in range(3):
            kx = -0.088 + col * 0.038
            kz = -0.005 - row * 0.036
            _add_box(bm_body, (0.026, 0.016, 0.024), (kx, -0.068, kz), bevel=0.003)

    # Top conduit entry gland + hex locknut + stub pipe (extends z up to +0.24)
    _add_cylinder(bm_trim, radius=0.026, depth=0.024, segments=6, center=(0.0, 0.025, 0.205))
    _add_cylinder(bm_trim, radius=0.018, depth=0.045, segments=12, center=(0.0, 0.025, 0.222))

    # Dedicated ReaderMesh target: upper status LED lightbar + illuminated swipe-slot indicator
    _add_box(bm_reader, (0.125, 0.018, 0.042), (-0.045, -0.070, 0.105), bevel=0.003)
    _add_box(bm_reader, (0.012, 0.014, 0.160), (0.079, -0.074, -0.010), bevel=0.002)

    return [
        _bm_to_obj(bm_body, "keycard_lock_body", mat_body, smooth_angle=35.0),
        _bm_to_obj(bm_trim, "keycard_lock_trim", mat_trim, smooth_angle=38.0),
        _bm_to_obj(bm_reader, "ReaderMesh", mat_reader, smooth_angle=35.0),
    ]


# =============================================================================
# 3. STAIR STRAIGHT 1M H DRESSED (EXACT 2.00 x 2.00 x 1.00m)
# =============================================================================


def _extrude_yz_prism(
    bm: bmesh.types.BMesh,
    profile_yz: list[tuple[float, float]],
    x0: float,
    x1: float,
) -> None:
    """Extrude a closed 2D (Y, Z) polygon prism cleanly from x0 to x1."""
    v0 = [bm.verts.new((x0, py, pz)) for (py, pz) in profile_yz]
    v1 = [bm.verts.new((x1, py, pz)) for (py, pz) in profile_yz]
    n = len(profile_yz)
    created: list[bmesh.types.BMFace] = []
    for i in range(n):
        j = (i + 1) % n
        created.append(bm.faces.new((v0[i], v0[j], v1[j], v1[i])))
    created.append(bm.faces.new(list(reversed(v0))))
    created.append(bm.faces.new(v1))
    bmesh.ops.recalc_face_normals(bm, faces=created)


def build_stair_straight_1m_h_dressed() -> list[bpy.types.Object]:
    """Build dressed 5-step 2.0x2.0x1.0m industrial stair with zero Z-fighting."""
    mat_concrete = load_project_pbr(
        slug="pillar_weathered_concrete",
        mat_name="M_stair_concrete",
        metallic_fallback=0.0,
        roughness_fallback=0.86,
    )
    mat_stringer = load_project_pbr(
        slug="gothic_wrought_metal",
        mat_name="M_stair_stringer",
        metallic_fallback=0.88,
        roughness_fallback=0.46,
    )
    mat_tread = load_project_pbr(
        slug="steel_diamond_plate",
        mat_name="M_stair_diamond_tread",
        metallic_fallback=0.84,
        roughness_fallback=0.44,
    )

    bm_conc = bmesh.new()
    bm_steel = bmesh.new()
    bm_tread = bmesh.new()

    # Exact bounds: X in [-1.0, +1.0], Y in [-1.0, +1.0], Z in [0.0, 1.0]
    # 5 steps ascending along +Y (step_d = 0.40m, step_h = 0.20m)
    steps = 5
    step_d = 0.40
    step_h = 0.20
    core_w = 1.82  # X in [-0.91, +0.91], 4mm clear of steel stringers at +/-0.914
    half_core = core_w * 0.5

    # Single manifold concrete stepped core + grounded base plinth (zero internal coplanar faces)
    # Clears 2mm below 0.020m treads (top_z - 0.022) and 2mm behind 0.022m nosing bars (y0 + 0.024).
    conc_profile: list[tuple[float, float]] = [
        (-1.000, 0.000),
        (1.000, 0.000),
        (1.000, steps * step_h - 0.022),
    ]
    for i in range(steps - 1, -1, -1):
        y_face = -1.0 + i * step_d + 0.024
        z_top = (i + 1) * step_h - 0.022
        z_next = i * step_h - 0.022 if i > 0 else 0.040
        conc_profile.append((y_face, z_top))
        conc_profile.append((y_face, z_next))
    conc_profile.append((-1.000, 0.040))
    _extrude_yz_prism(bm_conc, conc_profile, -half_core, half_core)

    for i in range(steps):
        y0 = -1.0 + i * step_d
        top_z = (i + 1) * step_h

        # Heavy anti-slip steel nosing bar along leading edge (Y in [y0, y0 + 0.022])
        _add_box(
            bm_steel,
            (core_w, 0.022, 0.026),
            (0.0, y0 + 0.011, top_z - 0.013),
            bevel=0.002,
        )

        # Diamond-tread steel plate (0.020m thick at [top_z - 0.020, top_z], behind nosing bar)
        tread_y0 = y0 + 0.024
        tread_y1 = y0 + step_d - (0.002 if i < steps - 1 else 0.0)
        _add_box(
            bm_tread,
            (core_w, tread_y1 - tread_y0, 0.020),
            (0.0, 0.5 * (tread_y0 + tread_y1), top_z - 0.010),
            bevel=0.002,
        )

    # Left & right mitered steel stringer prisms with integrated landing cap and bottom footplate
    # Inner face at +/-0.914 (4mm gap from concrete); outer face at +/-0.996; rivets flush to +/-1.000
    stringer_profile: list[tuple[float, float]] = [
        (-1.000, 0.000),
        (-0.640, 0.000),
        (1.000, 0.820),
        (1.000, 1.000),
        (0.560, 1.000),
        (-1.000, 0.220),
    ]
    for sign in (-1.0, 1.0):
        x_in = sign * 0.914
        x_out = sign * 0.996
        _extrude_yz_prism(bm_steel, stringer_profile, min(x_in, x_out), max(x_in, x_out))

        # Recessed collar + hex bolt rivets along outer stringer faces (within [-1.000, +1.000])
        for i in range(steps):
            by = -0.80 + i * step_d
            bz = 0.08 + i * step_h
            _add_cylinder(
                bm_steel,
                radius=0.022,
                depth=0.004,
                segments=12,
                center=(sign * 0.996, by, bz),
                rot_euler=(0.0, math.pi * 0.5, 0.0),
            )
            _add_cylinder(
                bm_steel,
                radius=0.012,
                depth=0.004,
                segments=6,
                center=(sign * 0.998, by, bz),
                rot_euler=(0.0, math.pi * 0.5, 0.0),
            )

    return [
        _bm_to_obj(bm_conc, "stair_concrete_core", mat_concrete, smooth_angle=35.0),
        _bm_to_obj(bm_steel, "stair_steel_stringers", mat_stringer, smooth_angle=38.0),
        _bm_to_obj(bm_tread, "stair_diamond_treads", mat_tread, smooth_angle=35.0),
    ]


PROPS: dict[str, tuple[callable, Path, int, float]] = {
    "ceiling_lamp_drum": (
        build_ceiling_lamp_drum,
        REPO_ROOT / "assets" / "models" / "ceiling_lamp_drum" / "ceiling_lamp_drum.glb",
        2800,
        2.0,
    ),
    "keycard_lock": (
        build_keycard_lock,
        REPO_ROOT / "assets" / "models" / "keycard_lock" / "keycard_lock.glb",
        2000,
        4.0,
    ),
    "stair_straight_1m_h_dressed": (
        build_stair_straight_1m_h_dressed,
        REPO_ROOT / "assets" / "models" / "stair_straight_1m_h_dressed" / "stair_straight_1m_h_dressed.glb",
        2500,
        1.0,
    ),
}


def main() -> None:
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    parser = argparse.ArgumentParser()
    parser.add_argument("--only", type=str, default="", help="Comma-separated prop slugs")
    args = parser.parse_args(argv)

    targets = [s.strip() for s in args.only.split(",") if s.strip()] if args.only else list(PROPS.keys())

    for slug in targets:
        if slug not in PROPS:
            raise ValueError(f"Unknown prop slug: {slug}")
        builder, out_glb, budget, tiles_per_m = PROPS[slug]
        clean_scene()
        objs = builder()
        mesh_objs = [o for o in objs if o.type == "MESH" and o.data is not None]

        bpy.ops.object.select_all(action="DESELECT")
        for o in mesh_objs:
            o.select_set(True)
        bpy.context.view_layer.objects.active = mesh_objs[0]
        bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)

        for o in mesh_objs:
            if len(o.data.uv_layers) == 0:
                apply_metric_box_uv(o, tiles_per_m=tiles_per_m)

        tris = _tri_count(mesh_objs)
        dims = _world_bounds(mesh_objs)
        uv_layers = min(len(o.data.uv_layers) for o in mesh_objs)
        mats = sorted({m.name for o in mesh_objs for m in o.data.materials if m is not None})

        out_glb.parent.mkdir(parents=True, exist_ok=True)
        export_godot_glb(str(out_glb), only_selected=False)

        status = "OK" if tris <= budget else f"OVER_BUDGET({tris}>{budget})"
        print(f"[PROP] {slug}: tris={tris}/{budget} dims={dims} uv={uv_layers} mats={mats} [{status}]")


if __name__ == "__main__":
    main()
