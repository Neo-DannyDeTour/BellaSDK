"""Procedural Blender generator for the modular post-Soviet silo MEP & wire kit.

Generates 11 modular GLBs in assets/models/silo_mep_kit/:
1. pipe_rack_straight_2m.glb  - 2.0m 3-tier rusted industrial pipe bundle + flanges + U-brackets
2. pipe_rack_straight_4m.glb  - 4.0m 3-tier rusted industrial pipe bundle + flanges + U-brackets
3. pipe_rack_curved_6m.glb    - 30-deg curved arc (-15..+15 deg) at r=5.55m hugging r=6.0m silo wall
4. pipe_elbow_90.glb          - 90-degree flanged main pipe corner (0.14m dia)
5. pipe_vertical_riser_2m.glb - 2.0m vertical drop pipe with flanges and wall U-brackets
6. pipe_pressure_gauge.glb    - Standalone dial pressure gauge + T-stem for pipe mounting
7. electrobox_closed.glb      - 0.55m x 0.75m x 0.24m rusted steel electrical panel + louvers/latch
8. electrobox_open_dual.glb   - 0.95m x 0.85m x 0.28m double/ajar cabinet with interior breakers
9. electrobox_junction_small.glb - 0.30m x 0.36m x 0.16m compact wall junction box
10. wire_swag_2m.glb          - 2.0m static multi-strand sagging rubber wire bundle
11. wire_drop_bundle.glb      - 2.2m static vertical dropping rubber cable bundle

Coordinate conventions (Blender Z-up -> Godot Y-up via export_yup=True):
- Godot (x, y, z) = Blender (x, z, -y).
- Straight pipe racks run along X (-L/2..+L/2), wall-mount back at Godot -Z, front faces +Z.
- Curved pipe rack center is at origin (0,0,0), arc spans -15..+15 deg around Godot -Z
  (Blender +Y), centerline at r=5.55m, wall brackets reach r=5.95m (flush with r=6.0m silo wall).
- Electrical boxes have back flush at Godot z=0 and extend toward +Z.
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
from mathutils import Matrix, Vector

_REPO_ROOT = _TOOL_DIR.parent.parent
_OUT_DIR = _REPO_ROOT / "assets" / "models" / "silo_mep_kit"

# 3-tier pipe layout offsets (in Blender Z = Godot Y):
# Main heavy pipe at bottom, 2 smaller conduits stacked above it (matches refs 1, 2, 3).
MAIN_PIPE_R = 0.07  # 0.14m diameter
CONDUIT_R = 0.03    # 0.06m diameter
TIER_Z = (0.0, 0.18, 0.31)
TIER_R = (MAIN_PIPE_R, CONDUIT_R, CONDUIT_R)
WALL_OFFSET = 0.16  # Distance from pipe center to wall backing plate (straight racks)
CURVED_R = 5.55     # Centerline radius for curved silo pipe rack
SILO_WALL_R = 5.96  # Backing plate radius hugging r=6.0m silo wall


def _apply_box_uvs(bm: bmesh.types.BMesh, tile_meters: float = 1.0) -> None:
    """Assign world-metric triplanar box UVs to all faces."""
    uv_layer = bm.loops.layers.uv.verify()
    inv = 1.0 / max(tile_meters, 1e-4)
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


def _add_box(
    bm: bmesh.types.BMesh,
    p_min: tuple[float, float, float],
    p_max: tuple[float, float, float],
    mat_idx: int = 0,
    matrix: Matrix | None = None,
    chamfer: float = 0.0,
) -> None:
    """Append an axis-aligned box (optionally transformed & chamfered) to BMesh."""
    x0, y0, z0 = p_min
    x1, y1, z1 = p_max
    if x1 <= x0 or y1 <= y0 or z1 <= z0:
        return

    coords = [
        Vector((x0, y0, z0)),
        Vector((x1, y0, z0)),
        Vector((x1, y1, z0)),
        Vector((x0, y1, z0)),
        Vector((x0, y0, z1)),
        Vector((x1, y0, z1)),
        Vector((x1, y1, z1)),
        Vector((x0, y1, z1)),
    ]
    if matrix is not None:
        coords = [matrix @ c for c in coords]

    verts = [bm.verts.new(c) for c in coords]
    quads = [
        (0, 3, 2, 1),
        (4, 5, 6, 7),
        (0, 1, 5, 4),
        (1, 2, 6, 5),
        (2, 3, 7, 6),
        (3, 0, 4, 7),
    ]
    faces = []
    for q in quads:
        f = bm.faces.new([verts[i] for i in q])
        f.material_index = mat_idx
        faces.append(f)

    if chamfer > 0.0:
        edges = list({e for f in faces for e in f.edges})
        bmesh.ops.bevel(
            bm,
            geom=edges,
            offset=chamfer,
            offset_type="OFFSET",
            segments=1,
            profile=0.5,
            affect="EDGES",
            clamp_overlap=True,
        )


def _add_cylinder(
    bm: bmesh.types.BMesh,
    p0: Vector,
    p1: Vector,
    radius: float,
    segments: int = 16,
    mat_idx: int = 0,
    cap_ends: bool = True,
) -> None:
    """Append a cylinder between p0 and p1."""
    axis = p1 - p0
    length = axis.length
    if length < 1e-5:
        return
    z_dir = axis.normalized()
    up = Vector((0.0, 0.0, 1.0)) if abs(z_dir.z) < 0.95 else Vector((1.0, 0.0, 0.0))
    x_dir = up.cross(z_dir).normalized()
    y_dir = z_dir.cross(x_dir).normalized()

    ring0 = []
    ring1 = []
    for i in range(segments):
        ang = (2.0 * math.pi * i) / segments
        radial = (x_dir * math.cos(ang) + y_dir * math.sin(ang)) * radius
        ring0.append(bm.verts.new(p0 + radial))
        ring1.append(bm.verts.new(p1 + radial))

    for i in range(segments):
        ni = (i + 1) % segments
        f = bm.faces.new([ring0[i], ring0[ni], ring1[ni], ring1[i]])
        f.material_index = mat_idx

    if cap_ends:
        f0 = bm.faces.new(list(reversed(ring0)))
        f0.material_index = mat_idx
        f1 = bm.faces.new(ring1)
        f1.material_index = mat_idx


def _add_swept_tube(
    bm: bmesh.types.BMesh,
    points: list[Vector],
    radius: float,
    radial_segments: int = 12,
    mat_idx: int = 0,
    cap_ends: bool = True,
) -> None:
    """Sweep a circular cross-section along a polyline using parallel transport frames."""
    if len(points) < 2:
        return

    rings: list[list[bmesh.types.BMVert]] = []
    prev_tan = (points[1] - points[0]).normalized()
    ref = Vector((0.0, 0.0, 1.0)) if abs(prev_tan.z) < 0.9 else Vector((1.0, 0.0, 0.0))
    normal = prev_tan.cross(ref).normalized()
    binormal = prev_tan.cross(normal).normalized()

    for idx, pt in enumerate(points):
        if idx == 0:
            tan = (points[1] - points[0]).normalized()
        elif idx == len(points) - 1:
            tan = (points[-1] - points[-2]).normalized()
        else:
            t_in = (points[idx] - points[idx - 1]).normalized()
            t_out = (points[idx + 1] - points[idx]).normalized()
            tan = (t_in + t_out)
            tan = tan.normalized() if tan.length > 1e-5 else t_out

        # Parallel transport normal
        rot_axis = prev_tan.cross(tan)
        if rot_axis.length > 1e-6:
            rot_angle = prev_tan.angle(tan)
            rot_mat = Matrix.Rotation(rot_angle, 3, rot_axis.normalized())
            normal = (rot_mat @ normal).normalized()
        binormal = tan.cross(normal).normalized()
        normal = binormal.cross(tan).normalized()
        prev_tan = tan

        ring = []
        for s in range(radial_segments):
            ang = (2.0 * math.pi * s) / radial_segments
            offset = (normal * math.cos(ang) + binormal * math.sin(ang)) * radius
            ring.append(bm.verts.new(pt + offset))
        rings.append(ring)

    for r_i in range(len(rings) - 1):
        r0 = rings[r_i]
        r1 = rings[r_i + 1]
        for s in range(radial_segments):
            ns = (s + 1) % radial_segments
            f = bm.faces.new([r0[s], r0[ns], r1[ns], r1[s]])
            f.material_index = mat_idx

    if cap_ends:
        f0 = bm.faces.new(list(reversed(rings[0])))
        f0.material_index = mat_idx
        f1 = bm.faces.new(rings[-1])
        f1.material_index = mat_idx


def _add_flange_with_bolts(
    bm: bmesh.types.BMesh,
    center: Vector,
    axis: Vector,
    pipe_radius: float,
    mat_flange: int = 1,
    mat_bolt: int = 2,
    bolt_count: int = 6,
) -> None:
    """Add a bolted pipe flange collar centered at `center` oriented along `axis`."""
    z_dir = axis.normalized()
    up = Vector((0.0, 0.0, 1.0)) if abs(z_dir.z) < 0.95 else Vector((1.0, 0.0, 0.0))
    x_dir = up.cross(z_dir).normalized()
    y_dir = z_dir.cross(x_dir).normalized()

    flange_r = pipe_radius + 0.038
    flange_thick = 0.036
    p0 = center - z_dir * (flange_thick * 0.5)
    p1 = center + z_dir * (flange_thick * 0.5)
    _add_cylinder(bm, p0, p1, flange_r, segments=16, mat_idx=mat_flange, cap_ends=True)

    # Raised inner weld collar
    _add_cylinder(
        bm,
        center - z_dir * 0.032,
        center + z_dir * 0.032,
        pipe_radius + 0.012,
        segments=14,
        mat_idx=mat_flange,
        cap_ends=True,
    )

    # Hex-like bolts around perimeter
    bolt_r_ring = pipe_radius + 0.023
    for i in range(bolt_count):
        ang = (2.0 * math.pi * i) / bolt_count + 0.25
        b_center = center + (x_dir * math.cos(ang) + y_dir * math.sin(ang)) * bolt_r_ring
        _add_cylinder(
            bm,
            b_center - z_dir * 0.028,
            b_center + z_dir * 0.028,
            0.008,
            segments=6,
            mat_idx=mat_bolt,
            cap_ends=True,
        )


def _add_u_bracket_assembly(
    bm: bmesh.types.BMesh,
    matrix: Matrix,
    wall_dist: float,
    mat_bracket: int = 2,
) -> None:
    """Add a vertical wall-mount backing strut + 3 U-strap clamps in local bracket frame.

    Local frame:
    - +Y points toward the wall (wall surface at y = +wall_dist)
    - +Z is vertical up
    - +X is pipe run direction
    """
    # Vertical steel strut mounted to wall
    strut_w = 0.055
    strut_d = 0.025
    _add_box(
        bm,
        (-strut_w * 0.5, wall_dist - strut_d, -0.13),
        (strut_w * 0.5, wall_dist, 0.40),
        mat_idx=mat_bracket,
        matrix=matrix,
    )
    # Top and bottom wall anchor plates with bolts
    for z_plate in (-0.10, 0.37):
        _add_box(
            bm,
            (-0.055, wall_dist - 0.012, z_plate - 0.032),
            (0.055, wall_dist, z_plate + 0.032),
            mat_idx=mat_bracket,
            matrix=matrix,
        )
        for bx in (-0.035, 0.035):
            p0 = matrix @ Vector((bx, wall_dist - 0.024, z_plate))
            p1 = matrix @ Vector((bx, wall_dist - 0.004, z_plate))
            _add_cylinder(bm, p0, p1, 0.007, segments=6, mat_idx=mat_bracket)

    # Stand-off saddle arms + U-clamp bands for each of the 3 tiers
    for z_t, r_t in zip(TIER_Z, TIER_R):
        # Stand-off arm from wall strut to pipe back
        _add_box(
            bm,
            (-0.020, r_t * 0.4, z_t - 0.022),
            (0.020, wall_dist - strut_d + 0.005, z_t + 0.022),
            mat_idx=mat_bracket,
            matrix=matrix,
        )
        # U-strap clamp collar around pipe
        p0 = matrix @ Vector((-0.016, 0.0, z_t))
        p1 = matrix @ Vector((0.016, 0.0, z_t))
        _add_cylinder(bm, p0, p1, r_t + 0.010, segments=14, mat_idx=mat_bracket)


def _finalize_and_export(
    bm: bmesh.types.BMesh,
    name: str,
    materials: list[bpy.types.Material],
    out_path: Path,
    tile_meters: float = 1.0,
    smooth_angle_deg: float = 38.0,
) -> None:
    """Recalculate normals, UVs, convert BMesh to Object, and export GLB."""
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    _apply_box_uvs(bm, tile_meters=tile_meters)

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

    tri_count = sum(len(p.vertices) - 2 for p in obj.data.polygons)
    print(f"[silo_mep_wire_kit] Built {name}: ~{tri_count} tris")
    export_godot_glb(out_path, export_animations=False)


def _make_mep_materials() -> dict[str, bpy.types.Material]:
    """Create shared industrial post-Soviet MEP materials."""
    return {
        "pipe_rust": create_pbr_material(
            "mep_pipe_rust",
            base_color=(0.24, 0.16, 0.12, 1.0),
            metallic=0.68,
            roughness=0.72,
        ),
        "conduit_steel": create_pbr_material(
            "mep_conduit_steel",
            base_color=(0.28, 0.27, 0.25, 1.0),
            metallic=0.72,
            roughness=0.62,
        ),
        "dark_iron": create_pbr_material(
            "mep_dark_iron",
            base_color=(0.12, 0.11, 0.10, 1.0),
            metallic=0.78,
            roughness=0.65,
        ),
        "box_steel": create_pbr_material(
            "mep_box_steel",
            base_color=(0.25, 0.21, 0.18, 1.0),
            metallic=0.58,
            roughness=0.74,
        ),
        "caution_yellow": create_pbr_material(
            "mep_caution_yellow",
            base_color=(0.68, 0.50, 0.10, 1.0),
            metallic=0.10,
            roughness=0.68,
        ),
        "danger_red": create_pbr_material(
            "mep_danger_red",
            base_color=(0.54, 0.12, 0.10, 1.0),
            metallic=0.12,
            roughness=0.65,
        ),
        "brass": create_pbr_material(
            "mep_brass",
            base_color=(0.56, 0.43, 0.20, 1.0),
            metallic=0.85,
            roughness=0.45,
        ),
        "gauge_face": create_pbr_material(
            "mep_gauge_face",
            base_color=(0.82, 0.80, 0.74, 1.0),
            metallic=0.0,
            roughness=0.45,
        ),
        "cable_rubber": create_pbr_material(
            "mep_cable_rubber",
            base_color=(0.07, 0.07, 0.08, 1.0),
            metallic=0.05,
            roughness=0.78,
        ),
        "interior_dark": create_pbr_material(
            "mep_interior_dark",
            base_color=(0.06, 0.06, 0.06, 1.0),
            metallic=0.45,
            roughness=0.82,
        ),
    }


def build_pipe_rack_straight(length: float, name: str) -> None:
    """Build a straight 3-tier industrial pipe rack of given length along X."""
    clean_scene()
    mats = _make_mep_materials()
    mat_list = [mats["pipe_rust"], mats["conduit_steel"], mats["dark_iron"]]
    bm = bmesh.new()

    half_l = length * 0.5
    # 3 pipes along X (Blender Y=0, wall at Blender Y=+WALL_OFFSET -> Godot Z=-WALL_OFFSET)
    _add_cylinder(
        bm, Vector((-half_l, 0.0, TIER_Z[0])), Vector((half_l, 0.0, TIER_Z[0])),
        TIER_R[0], segments=16, mat_idx=0, cap_ends=True
    )
    _add_cylinder(
        bm, Vector((-half_l, 0.0, TIER_Z[1])), Vector((half_l, 0.0, TIER_Z[1])),
        TIER_R[1], segments=12, mat_idx=1, cap_ends=True
    )
    _add_cylinder(
        bm, Vector((-half_l, 0.0, TIER_Z[2])), Vector((half_l, 0.0, TIER_Z[2])),
        TIER_R[2], segments=12, mat_idx=1, cap_ends=True
    )

    # Bolted flanges on main pipe (ends + middle if 4m)
    flange_xs = [-half_l + 0.04, half_l - 0.04]
    if length >= 3.5:
        flange_xs.append(0.0)
    for fx in flange_xs:
        _add_flange_with_bolts(
            bm, Vector((fx, 0.0, TIER_Z[0])), Vector((1.0, 0.0, 0.0)),
            TIER_R[0], mat_flange=0, mat_bolt=2, bolt_count=6
        )

    # Small coupling collars on conduit pipes
    for fx in flange_xs:
        for z_c in (TIER_Z[1], TIER_Z[2]):
            _add_cylinder(
                bm, Vector((fx - 0.025, 0.0, z_c)), Vector((fx + 0.025, 0.0, z_c)),
                CONDUIT_R + 0.008, segments=12, mat_idx=2
            )

    # Wall-mount U-brackets
    bracket_xs = [-0.65, 0.65] if length < 3.0 else [-1.5, -0.5, 0.5, 1.5]
    for bx in bracket_xs:
        mat_xform = Matrix.Translation(Vector((bx, 0.0, 0.0)))
        _add_u_bracket_assembly(bm, mat_xform, wall_dist=WALL_OFFSET, mat_bracket=2)

    _finalize_and_export(bm, name, mat_list, _OUT_DIR / f"{name}.glb")


def build_pipe_rack_curved_6m() -> None:
    """Build 30-deg curved arc (-15..+15 deg) of the 3-tier pipe rack at r=5.55m."""
    clean_scene()
    mats = _make_mep_materials()
    mat_list = [mats["pipe_rust"], mats["conduit_steel"], mats["dark_iron"]]
    bm = bmesh.new()

    arc_deg = 30.0
    steps = 18
    angles = [
        math.radians(-arc_deg * 0.5 + arc_deg * i / steps)
        for i in range(steps + 1)
    ]

    # Arc centered at origin (0,0,0), centered on Blender +Y (Godot -Z)
    # x = r * sin(a), y = r * cos(a)
    for tier_idx, (z_t, r_t) in enumerate(zip(TIER_Z, TIER_R)):
        pts = [Vector((CURVED_R * math.sin(a), CURVED_R * math.cos(a), z_t)) for a in angles]
        mat_i = 0 if tier_idx == 0 else 1
        seg = 16 if tier_idx == 0 else 12
        _add_swept_tube(bm, pts, r_t, radial_segments=seg, mat_idx=mat_i, cap_ends=True)

    # Bolted flanges at both ends (-14.5 deg, +14.5 deg) and center (0 deg)
    for deg in (-14.5, 0.0, 14.5):
        a = math.radians(deg)
        pos = Vector((CURVED_R * math.sin(a), CURVED_R * math.cos(a), TIER_Z[0]))
        tan = Vector((math.cos(a), -math.sin(a), 0.0))
        _add_flange_with_bolts(bm, pos, tan, TIER_R[0], mat_flange=0, mat_bolt=2, bolt_count=6)
        for z_c in (TIER_Z[1], TIER_Z[2]):
            c_pos = Vector((CURVED_R * math.sin(a), CURVED_R * math.cos(a), z_c))
            _add_cylinder(
                bm, c_pos - tan * 0.025, c_pos + tan * 0.025,
                CONDUIT_R + 0.008, segments=12, mat_idx=2
            )

    # Wall-mount U-brackets reaching out to r = SILO_WALL_R (5.96m)
    wall_dist = SILO_WALL_R - CURVED_R
    for deg in (-10.0, 0.0, 10.0):
        a = math.radians(deg)
        pos = Vector((CURVED_R * math.sin(a), CURVED_R * math.cos(a), 0.0))
        # Local +Y points radially outward (sin(a), cos(a), 0), local +X is tangent (cos(a), -sin(a), 0)
        rot = Matrix.Rotation(-a, 4, "Z")
        xform = Matrix.Translation(pos) @ rot
        _add_u_bracket_assembly(bm, xform, wall_dist=wall_dist, mat_bracket=2)

    _finalize_and_export(bm, "pipe_rack_curved_6m", mat_list, _OUT_DIR / "pipe_rack_curved_6m.glb")


def build_pipe_elbow_90() -> None:
    """Build 90-degree flanged corner for 0.14m main pipe (from -X to -Z downward)."""
    clean_scene()
    mats = _make_mep_materials()
    mat_list = [mats["pipe_rust"], mats["dark_iron"]]
    bm = bmesh.new()

    bend_r = 0.24
    steps = 12
    pts = []
    # Starts at (-bend_r, 0, 0) heading +X, curves down to (0, 0, -bend_r) heading -Z
    for i in range(steps + 1):
        ang = (math.pi * 0.5) * (i / steps)
        x = -bend_r + bend_r * math.sin(ang)
        z = -bend_r + bend_r * math.cos(ang)
        pts.append(Vector((x, 0.0, z)))

    _add_swept_tube(bm, pts, MAIN_PIPE_R, radial_segments=16, mat_idx=0, cap_ends=True)
    _add_flange_with_bolts(
        bm, Vector((-bend_r + 0.02, 0.0, 0.0)), Vector((1.0, 0.0, 0.0)),
        MAIN_PIPE_R, mat_flange=0, mat_bolt=1, bolt_count=6
    )
    _add_flange_with_bolts(
        bm, Vector((0.0, 0.0, -bend_r + 0.02)), Vector((0.0, 0.0, 1.0)),
        MAIN_PIPE_R, mat_flange=0, mat_bolt=1, bolt_count=6
    )

    _finalize_and_export(bm, "pipe_elbow_90", mat_list, _OUT_DIR / "pipe_elbow_90.glb")


def build_pipe_vertical_riser_2m() -> None:
    """Build 2.0m vertical drop pipe with bolted flanges and wall-mount U-brackets."""
    clean_scene()
    mats = _make_mep_materials()
    mat_list = [mats["pipe_rust"], mats["dark_iron"]]
    bm = bmesh.new()

    _add_cylinder(
        bm, Vector((0.0, 0.0, 0.0)), Vector((0.0, 0.0, 2.0)),
        MAIN_PIPE_R, segments=16, mat_idx=0, cap_ends=True
    )
    for fz in (0.04, 1.0, 1.96):
        _add_flange_with_bolts(
            bm, Vector((0.0, 0.0, fz)), Vector((0.0, 0.0, 1.0)),
            MAIN_PIPE_R, mat_flange=0, mat_bolt=1, bolt_count=6
        )

    # Two horizontal wall-mount brackets (wall at Blender +Y = WALL_OFFSET)
    for bz in (0.45, 1.55):
        _add_box(
            bm, (-0.09, WALL_OFFSET - 0.015, bz - 0.032),
            (0.09, WALL_OFFSET, bz + 0.032), mat_idx=1
        )
        _add_box(
            bm, (-0.024, MAIN_PIPE_R * 0.5, bz - 0.020),
            (0.024, WALL_OFFSET - 0.010, bz + 0.020), mat_idx=1
        )
        _add_cylinder(
            bm, Vector((0.0, 0.0, bz - 0.016)), Vector((0.0, 0.0, bz + 0.016)),
            MAIN_PIPE_R + 0.010, segments=14, mat_idx=1
        )

    _finalize_and_export(
        bm, "pipe_vertical_riser_2m", mat_list, _OUT_DIR / "pipe_vertical_riser_2m.glb"
    )


def build_pipe_pressure_gauge() -> None:
    """Build standalone industrial dial pressure gauge + T-stem (origin at base, faces +Z Godot)."""
    clean_scene()
    mats = _make_mep_materials()
    mat_list = [mats["dark_iron"], mats["brass"], mats["gauge_face"], mats["danger_red"]]
    bm = bmesh.new()

    # T-saddle collar at bottom (mounts onto top of 0.14m pipe)
    _add_cylinder(
        bm, Vector((-0.035, 0.0, 0.0)), Vector((0.035, 0.0, 0.0)),
        0.028, segments=12, mat_idx=0
    )
    # Brass hex nut & vertical stem
    _add_cylinder(
        bm, Vector((0.0, 0.0, 0.01)), Vector((0.0, 0.0, 0.045)),
        0.020, segments=6, mat_idx=1
    )
    _add_cylinder(
        bm, Vector((0.0, 0.0, 0.045)), Vector((0.0, 0.0, 0.135)),
        0.011, segments=10, mat_idx=1
    )
    # Second hex nut under dial housing
    _add_cylinder(
        bm, Vector((0.0, 0.0, 0.125)), Vector((0.0, 0.0, 0.150)),
        0.018, segments=6, mat_idx=1
    )

    # Dial housing centered at z = 0.225 (faces Blender -Y = Godot +Z)
    dial_c = Vector((0.0, 0.0, 0.225))
    dial_r = 0.075
    _add_cylinder(
        bm, dial_c + Vector((0.0, 0.028, 0.0)), dial_c + Vector((0.0, -0.024, 0.0)),
        dial_r, segments=20, mat_idx=0
    )
    # Front rim bezel
    _add_cylinder(
        bm, dial_c + Vector((0.0, -0.020, 0.0)), dial_c + Vector((0.0, -0.030, 0.0)),
        dial_r + 0.005, segments=20, mat_idx=1
    )
    # Off-white dial face recessed slightly inside rim
    _add_cylinder(
        bm, dial_c + Vector((0.0, -0.022, 0.0)), dial_c + Vector((0.0, -0.031, 0.0)),
        dial_r - 0.009, segments=20, mat_idx=2
    )
    # Center pin + angled pressure needle
    _add_cylinder(
        bm, dial_c + Vector((0.0, -0.030, 0.0)), dial_c + Vector((0.0, -0.036, 0.0)),
        0.007, segments=8, mat_idx=0
    )
    needle_mat = Matrix.Translation(dial_c + Vector((0.0, -0.033, 0.0))) @ Matrix.Rotation(
        math.radians(-42.0), 4, "Y"
    )
    _add_box(bm, (-0.003, -0.002, -0.012), (0.003, 0.002, 0.052), mat_idx=3, matrix=needle_mat)

    # Tick marks around dial
    for i in range(9):
        ang = math.radians(-120.0 + i * 30.0)
        tm = Matrix.Translation(dial_c + Vector((0.0, -0.032, 0.0))) @ Matrix.Rotation(ang, 4, "Y")
        _add_box(bm, (-0.002, -0.001, 0.048), (0.002, 0.001, 0.058), mat_idx=0, matrix=tm)

    _finalize_and_export(
        bm, "pipe_pressure_gauge", mat_list, _OUT_DIR / "pipe_pressure_gauge.glb", tile_meters=0.5
    )


def _add_louvers(
    bm: bmesh.types.BMesh,
    x_center: float,
    y_front: float,
    z_start: float,
    width: float,
    count: int = 5,
    spacing: float = 0.022,
    mat_idx: int = 0,
    matrix: Matrix | None = None,
) -> None:
    """Add stamped louvered vent slats onto an electrical panel door."""
    for i in range(count):
        z = z_start + i * spacing
        _add_box(
            bm,
            (x_center - width * 0.5, y_front - 0.012, z),
            (x_center + width * 0.5, y_front + 0.002, z + 0.010),
            mat_idx=mat_idx,
            matrix=matrix,
        )


def _add_conduit_stub(
    bm: bmesh.types.BMesh,
    base: Vector,
    direction: Vector,
    length: float = 0.14,
    radius: float = 0.022,
    mat_pipe: int = 1,
    mat_nut: int = 2,
) -> None:
    """Add a top/bottom conduit entry stub with hex locknut."""
    d = direction.normalized()
    _add_cylinder(bm, base, base + d * 0.025, radius + 0.010, segments=6, mat_idx=mat_nut)
    _add_cylinder(bm, base, base + d * length, radius, segments=10, mat_idx=mat_pipe)


def build_electrobox_closed() -> None:
    """Build 0.55m x 0.75m x 0.24m rusted steel electrical panel with louvers, latch, caution plate."""
    clean_scene()
    mats = _make_mep_materials()
    mat_list = [
        mats["box_steel"],
        mats["conduit_steel"],
        mats["dark_iron"],
        mats["caution_yellow"],
    ]
    bm = bmesh.new()

    w, d, h = 0.55, 0.24, 0.75
    # Back flush at Blender y=0, extends toward Blender -Y (= Godot +Z)
    _add_box(bm, (-w * 0.5, -d + 0.025, 0.0), (w * 0.5, 0.0, h), mat_idx=0, chamfer=0.006)
    # Recessed door panel on front
    _add_box(
        bm, (-w * 0.5 + 0.018, -d, 0.018), (w * 0.5 - 0.018, -d + 0.030, h - 0.018),
        mat_idx=0, chamfer=0.004
    )
    # Mounting flanges on top & bottom back
    for mz in (-0.035, h - 0.005):
        _add_box(bm, (-w * 0.42, -0.014, mz), (w * 0.42, 0.0, mz + 0.040), mat_idx=2)

    # Louvered vents near upper front
    _add_louvers(bm, 0.0, -d, h - 0.20, width=0.26, count=5, spacing=0.024, mat_idx=2)

    # Flat front caution decal plate (mid-door)
    _add_box(bm, (-0.09, -d - 0.004, h * 0.36), (0.09, -d + 0.002, h * 0.36 + 0.17), mat_idx=3)

    # Side hinges (left side, -X)
    for hz in (0.14, h - 0.14):
        _add_cylinder(
            bm, Vector((-w * 0.5 - 0.006, -d + 0.018, hz - 0.035)),
            Vector((-w * 0.5 - 0.006, -d + 0.018, hz + 0.035)),
            0.011, segments=8, mat_idx=2
        )

    # Right side latch & handle (+X)
    _add_box(bm, (w * 0.5 - 0.065, -d - 0.022, h * 0.44), (w * 0.5 - 0.028, -d, h * 0.56), mat_idx=2)
    _add_box(bm, (w * 0.5 - 0.056, -d - 0.038, h * 0.48), (w * 0.5 - 0.036, -d - 0.018, h * 0.52), mat_idx=2)

    # Top and bottom conduit stubs
    for cx in (-0.14, -0.04, 0.10):
        _add_conduit_stub(bm, Vector((cx, -d * 0.5, h)), Vector((0.0, 0.0, 1.0)), length=0.14)
    for cx in (-0.14, 0.0, 0.14):
        _add_conduit_stub(bm, Vector((cx, -d * 0.5, 0.0)), Vector((0.0, 0.0, -1.0)), length=0.12)

    _finalize_and_export(bm, "electrobox_closed", mat_list, _OUT_DIR / "electrobox_closed.glb")


def build_electrobox_open_dual() -> None:
    """Build 0.95m x 0.85m x 0.28m double/ajar electrical cabinet with interior breaker switches."""
    clean_scene()
    mats = _make_mep_materials()
    mat_list = [
        mats["box_steel"],
        mats["conduit_steel"],
        mats["dark_iron"],
        mats["danger_red"],
        mats["caution_yellow"],
        mats["interior_dark"],
        mats["cable_rubber"],
    ]
    bm = bmesh.new()

    w, d, h = 0.95, 0.28, 0.85
    wall_t = 0.025
    # Hollow cabinet shell (back, top, bottom, left, right, center divider)
    _add_box(bm, (-w * 0.5, -wall_t, 0.0), (w * 0.5, 0.0, h), mat_idx=0)  # back
    _add_box(bm, (-w * 0.5, -d + 0.03, h - wall_t), (w * 0.5, 0.0, h), mat_idx=0)  # top
    _add_box(bm, (-w * 0.5, -d + 0.03, 0.0), (w * 0.5, 0.0, wall_t), mat_idx=0)  # bottom
    _add_box(bm, (-w * 0.5, -d + 0.03, 0.0), (-w * 0.5 + wall_t, 0.0, h), mat_idx=0)  # left
    _add_box(bm, (w * 0.5 - wall_t, -d + 0.03, 0.0), (w * 0.5, 0.0, h), mat_idx=0)  # right
    _add_box(bm, (-0.012, -d + 0.04, wall_t), (0.012, -wall_t, h - wall_t), mat_idx=5)  # divider

    # Interior dark backplate in right bay (visible through ajar door)
    _add_box(bm, (0.02, -0.055, 0.06), (w * 0.5 - 0.04, -wall_t, h - 0.06), mat_idx=5)

    # Interior DIN rails + breaker switch modules in right bay
    for row_z in (0.26, 0.48, 0.66):
        _add_box(bm, (0.04, -0.075, row_z - 0.015), (w * 0.5 - 0.06, -0.052, row_z + 0.015), mat_idx=1)
        for b_idx in range(6):
            bx = 0.07 + b_idx * 0.060
            # Breaker body
            _add_box(bm, (bx, -0.125, row_z - 0.045), (bx + 0.046, -0.065, row_z + 0.045), mat_idx=2)
            # Toggle switch lever
            toggle_mat = 3 if b_idx == 0 else 4 if b_idx == 3 else 1
            _add_box(
                bm, (bx + 0.012, -0.150, row_z - 0.012), (bx + 0.034, -0.122, row_z + 0.014),
                mat_idx=toggle_mat
            )

    # Red main shutoff switch lever in lower right bay
    _add_box(bm, (0.08, -0.135, 0.09), (0.19, -0.06, 0.19), mat_idx=2)
    _add_box(bm, (0.11, -0.175, 0.11), (0.16, -0.13, 0.17), mat_idx=3)

    # Internal wire harness loops
    for wx in (0.055, 0.42):
        pts = [
            Vector((wx, -0.08, 0.04)),
            Vector((wx, -0.10, 0.26)),
            Vector((wx, -0.09, 0.50)),
            Vector((wx, -0.08, 0.78)),
        ]
        _add_swept_tube(bm, pts, 0.010, radial_segments=8, mat_idx=6, cap_ends=True)

    # Left door (closed)
    door_w = w * 0.5 - 0.016
    _add_box(
        bm, (-w * 0.5 + 0.008, -d, 0.012), (-0.008, -d + 0.032, h - 0.012),
        mat_idx=0, chamfer=0.004
    )
    _add_louvers(bm, -w * 0.25, -d, h - 0.22, width=0.24, count=5, spacing=0.024, mat_idx=2)
    _add_box(bm, (-w * 0.25 - 0.085, -d - 0.004, h * 0.34), (-w * 0.25 + 0.085, -d + 0.002, h * 0.34 + 0.18), mat_idx=3)
    # Left door latch
    _add_box(bm, (-0.055, -d - 0.025, h * 0.44), (-0.025, -d, h * 0.56), mat_idx=2)

    # Right door (swung ajar ~58 deg outward around right edge hinge at x = +w/2, y = -d+0.02)
    hinge_pos = Vector((w * 0.5 - 0.008, -d + 0.018, 0.0))
    ajar_mat = Matrix.Translation(hinge_pos) @ Matrix.Rotation(math.radians(58.0), 4, "Z")
    _add_box(
        bm, (-door_w, -0.018, 0.012), (0.0, 0.014, h - 0.012),
        mat_idx=0, matrix=ajar_mat, chamfer=0.004
    )
    _add_louvers(bm, -door_w * 0.5, -0.018, h - 0.22, width=0.24, count=5, spacing=0.024, mat_idx=2, matrix=ajar_mat)
    _add_box(
        bm, (-door_w * 0.5 - 0.08, -0.022, h * 0.36), (-door_w * 0.5 + 0.08, -0.016, h * 0.36 + 0.16),
        mat_idx=4, matrix=ajar_mat
    )

    # Hinges on left and right edges
    for hx in (-w * 0.5 - 0.006, w * 0.5 + 0.006):
        for hz in (0.16, h - 0.16):
            _add_cylinder(
                bm, Vector((hx, -d + 0.018, hz - 0.035)), Vector((hx, -d + 0.018, hz + 0.035)),
                0.011, segments=8, mat_idx=2
            )

    # Top and bottom conduit entries
    for cx in (-0.34, -0.18, 0.16, 0.32):
        _add_conduit_stub(bm, Vector((cx, -d * 0.5, h)), Vector((0.0, 0.0, 1.0)), length=0.16)
    for cx in (-0.32, -0.12, 0.14, 0.30):
        _add_conduit_stub(bm, Vector((cx, -d * 0.5, 0.0)), Vector((0.0, 0.0, -1.0)), length=0.12)

    _finalize_and_export(bm, "electrobox_open_dual", mat_list, _OUT_DIR / "electrobox_open_dual.glb")


def build_electrobox_junction_small() -> None:
    """Build 0.30m x 0.36m x 0.16m compact wall junction box."""
    clean_scene()
    mats = _make_mep_materials()
    mat_list = [mats["box_steel"], mats["conduit_steel"], mats["dark_iron"], mats["caution_yellow"]]
    bm = bmesh.new()

    w, d, h = 0.30, 0.16, 0.36
    _add_box(bm, (-w * 0.5, -d + 0.022, 0.0), (w * 0.5, 0.0, h), mat_idx=0, chamfer=0.005)
    # Front lid with corner bolts
    _add_box(bm, (-w * 0.5 + 0.010, -d, 0.010), (w * 0.5 - 0.010, -d + 0.026, h - 0.010), mat_idx=0, chamfer=0.003)
    for bx in (-w * 0.5 + 0.030, w * 0.5 - 0.030):
        for bz in (0.030, h - 0.030):
            _add_cylinder(
                bm, Vector((bx, -d - 0.008, bz)), Vector((bx, -d + 0.004, bz)),
                0.008, segments=6, mat_idx=2
            )
    # Recessed switch plate & rotary dial
    _add_box(bm, (-0.065, -d - 0.005, 0.11), (0.065, -d + 0.002, 0.25), mat_idx=2)
    _add_cylinder(bm, Vector((0.0, -d - 0.022, 0.18)), Vector((0.0, -d - 0.004, 0.18)), 0.022, segments=10, mat_idx=3)

    # Top & bottom conduit stubs
    for cx in (-0.07, 0.07):
        _add_conduit_stub(bm, Vector((cx, -d * 0.5, h)), Vector((0.0, 0.0, 1.0)), length=0.10, radius=0.018)
        _add_conduit_stub(bm, Vector((cx, -d * 0.5, 0.0)), Vector((0.0, 0.0, -1.0)), length=0.10, radius=0.018)

    _finalize_and_export(
        bm, "electrobox_junction_small", mat_list, _OUT_DIR / "electrobox_junction_small.glb"
    )


def build_wire_swag_2m() -> None:
    """Build 2.0m static multi-strand sagging rubber wire bundle (along X, sags in -Z)."""
    clean_scene()
    mats = _make_mep_materials()
    mat_list = [mats["cable_rubber"], mats["dark_iron"]]
    bm = bmesh.new()

    strands = [
        (0.28, 0.014, 0.0, 0.0),
        (0.36, 0.011, -0.025, 0.02),
        (0.22, 0.010, 0.022, -0.015),
        (0.42, 0.009, -0.012, 0.035),
    ]
    steps = 18
    for sag, rad, y_off, z_off in strands:
        pts = []
        for i in range(steps + 1):
            t = i / steps
            x = -1.0 + 2.0 * t
            # Parabolic/catenary sag peaking at t=0.5
            sag_curve = 4.0 * t * (1.0 - t)
            z = z_off - sag * sag_curve
            y = y_off * (0.4 + 0.6 * sag_curve)
            pts.append(Vector((x, y, z)))
        _add_swept_tube(bm, pts, rad, radial_segments=8, mat_idx=0, cap_ends=True)

    # End clamp ties
    for ex in (-0.98, 0.98):
        _add_cylinder(
            bm, Vector((ex - 0.018, 0.0, 0.0)), Vector((ex + 0.018, 0.0, 0.0)),
            0.038, segments=10, mat_idx=1
        )

    _finalize_and_export(bm, "wire_swag_2m", mat_list, _OUT_DIR / "wire_swag_2m.glb", tile_meters=0.5)


def build_wire_drop_bundle() -> None:
    """Build 2.2m static vertical dropping wire bundle (origin at top z=0, drops to z=-2.2m)."""
    clean_scene()
    mats = _make_mep_materials()
    mat_list = [mats["cable_rubber"], mats["dark_iron"]]
    bm = bmesh.new()

    strands = [
        (0.013, -0.025, 0.0, 0.025, 0.015),
        (0.011, 0.0, -0.018, -0.020, 0.022),
        (0.010, 0.025, -0.010, 0.018, -0.018),
    ]
    steps = 18
    drop_h = 2.2
    for rad, x0, y0, sway_x, sway_y in strands:
        pts = []
        for i in range(steps + 1):
            t = i / steps
            z = -drop_h * t
            x = x0 + sway_x * math.sin(t * math.pi * 1.35)
            y = y0 - 0.04 * math.sin(t * math.pi) + sway_y * math.sin(t * math.pi * 2.0)
            pts.append(Vector((x, y, z)))
        _add_swept_tube(bm, pts, rad, radial_segments=8, mat_idx=0, cap_ends=True)

    # Wall cable tie clips along drop
    for cz in (-0.35, -1.10, -1.85):
        _add_box(bm, (-0.045, -0.055, cz - 0.012), (0.045, 0.010, cz + 0.012), mat_idx=1)

    _finalize_and_export(
        bm, "wire_drop_bundle", mat_list, _OUT_DIR / "wire_drop_bundle.glb", tile_meters=0.5
    )


def main() -> None:
    """Build all 11 silo MEP & wire kit GLBs."""
    _OUT_DIR.mkdir(parents=True, exist_ok=True)
    build_pipe_rack_straight(2.0, "pipe_rack_straight_2m")
    build_pipe_rack_straight(4.0, "pipe_rack_straight_4m")
    build_pipe_rack_curved_6m()
    build_pipe_elbow_90()
    build_pipe_vertical_riser_2m()
    build_pipe_pressure_gauge()
    build_electrobox_closed()
    build_electrobox_open_dual()
    build_electrobox_junction_small()
    build_wire_swag_2m()
    build_wire_drop_bundle()
    print(f"[silo_mep_wire_kit] Completed all 11 GLBs in {_OUT_DIR}")


if __name__ == "__main__":
    main()
