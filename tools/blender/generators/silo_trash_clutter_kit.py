"""Procedural Blender generator for the non-interactable silo floor trash & clutter kit.

Generates 7 decorative industrial clutter GLBs in assets/models/silo_trash_kit/:
1. trash_dirt_mound.glb        - Low-profile floor dirt/rubble/gravel mound with concrete chunks
2. trash_cardboard_pile.glb    - Flattened/torn cardboard boxes & scattered paper scraps
3. trash_coiled_cables.glb     - Messy coiled black rubber cables with loose ends on floor
4. trash_cans_rags_scatter.glb - Crushed tin cans, crumpled cloth rags, small debris cluster
5. trash_rusted_bucket.glb     - Dented rusted metal bucket with rolled rim & wire bail handle
6. trash_rusted_barrel.glb     - Weathered 200L oil drum with rolling rim ribs & top bungs
7. trash_metal_shelving.glb    - Rusted warehouse metal rack shelf with wire grid & boxes

Conventions:
- Origin at bottom-center (Blender Z=0 -> Godot min_y=0).
- Clean world-metric triplanar box UVs.
- Pure visual meshes (NO '-colonly' collision proxies; StaticBody3D added in Godot .tscn ONLY
  for trash_rusted_barrel and trash_metal_shelving).
"""

from __future__ import annotations

import math
import random
import sys
from pathlib import Path

_TOOL_DIR = Path(__file__).resolve().parent.parent
if str(_TOOL_DIR) not in sys.path:
    sys.path.insert(0, str(_TOOL_DIR))

import bmesh
import bpy
from common.exporter import clean_scene, export_godot_glb
from common.materials import create_pbr_material
from mathutils import Euler, Matrix, Vector

_REPO_ROOT = _TOOL_DIR.parent.parent
_OUT_DIR = _REPO_ROOT / "assets" / "models" / "silo_trash_kit"


def _apply_box_uvs(bm: bmesh.types.BMesh, tile_meters: float = 1.0) -> None:
    """Assign world-metric triplanar box UVs."""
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
    """Append an axis-aligned box with optional transform and chamfer."""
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


def _add_swept_tube(
    bm: bmesh.types.BMesh,
    points: list[Vector],
    radius: float,
    radial_segments: int = 8,
    mat_idx: int = 0,
    cap_ends: bool = True,
) -> None:
    """Sweep a circular cross-section along a polyline using parallel transport."""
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
            tan = t_in + t_out
            tan = tan.normalized() if tan.length > 1e-5 else t_out

        rot_axis = prev_tan.cross(tan)
        if rot_axis.length > 1e-6:
            rot_mat = Matrix.Rotation(prev_tan.angle(tan), 3, rot_axis.normalized())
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


def _add_sheet_grid(
    bm: bmesh.types.BMesh,
    grid_pts: list[list[Vector]],
    thickness: float,
    mat_idx: int = 0,
) -> None:
    """Create a solid deformed thin sheet (cardboard, paper, cloth) from a 2D point grid."""
    rows = len(grid_pts)
    cols = len(grid_pts[0])
    bot = [[bm.verts.new(grid_pts[r][c]) for c in range(cols)] for r in range(rows)]
    top = [
        [bm.verts.new(grid_pts[r][c] + Vector((0.0, 0.0, thickness))) for c in range(cols)]
        for r in range(rows)
    ]

    for r in range(rows - 1):
        for c in range(cols - 1):
            fb = bm.faces.new([bot[r][c], bot[r + 1][c], bot[r + 1][c + 1], bot[r][c + 1]])
            fb.material_index = mat_idx
            ft = bm.faces.new([top[r][c], top[r][c + 1], top[r + 1][c + 1], top[r + 1][c]])
            ft.material_index = mat_idx

    for c in range(cols - 1):
        f1 = bm.faces.new([bot[0][c], bot[0][c + 1], top[0][c + 1], top[0][c]])
        f1.material_index = mat_idx
        f2 = bm.faces.new(
            [bot[rows - 1][c + 1], bot[rows - 1][c], top[rows - 1][c], top[rows - 1][c + 1]]
        )
        f2.material_index = mat_idx

    for r in range(rows - 1):
        f3 = bm.faces.new([bot[r + 1][0], bot[r][0], top[r][0], top[r + 1][0]])
        f3.material_index = mat_idx
        f4 = bm.faces.new(
            [bot[r][cols - 1], bot[r + 1][cols - 1], top[r + 1][cols - 1], top[r][cols - 1]]
        )
        f4.material_index = mat_idx


def _finalize_and_export(
    bm: bmesh.types.BMesh,
    name: str,
    materials: list[bpy.types.Material],
    out_path: Path,
    tile_meters: float = 1.0,
    smooth_angle_deg: float = 42.0,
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
    print(f"[silo_trash_clutter_kit] Built {name}: ~{tri_count} tris")
    export_godot_glb(out_path, export_animations=False)


def _make_trash_materials() -> dict[str, bpy.types.Material]:
    """Create gritty post-Soviet clutter PBR materials."""
    return {
        "dirt": create_pbr_material(
            "trash_dirt",
            base_color=(0.15, 0.12, 0.09, 1.0),
            metallic=0.0,
            roughness=0.95,
        ),
        "rubble": create_pbr_material(
            "trash_rubble",
            base_color=(0.30, 0.28, 0.25, 1.0),
            metallic=0.0,
            roughness=0.90,
        ),
        "cardboard": create_pbr_material(
            "trash_cardboard",
            base_color=(0.36, 0.27, 0.17, 1.0),
            metallic=0.0,
            roughness=0.88,
        ),
        "paper": create_pbr_material(
            "trash_paper",
            base_color=(0.58, 0.54, 0.45, 1.0),
            metallic=0.0,
            roughness=0.85,
        ),
        "cable_black": create_pbr_material(
            "trash_cable_black",
            base_color=(0.06, 0.06, 0.07, 1.0),
            metallic=0.05,
            roughness=0.75,
        ),
        "tin_can": create_pbr_material(
            "trash_tin_can",
            base_color=(0.42, 0.38, 0.34, 1.0),
            metallic=0.78,
            roughness=0.52,
        ),
        "cloth_rag": create_pbr_material(
            "trash_cloth_rag",
            base_color=(0.24, 0.25, 0.22, 1.0),
            metallic=0.0,
            roughness=0.94,
        ),
        "rusted_metal": create_pbr_material(
            "trash_rusted_metal",
            base_color=(0.26, 0.16, 0.11, 1.0),
            metallic=0.65,
            roughness=0.76,
        ),
        "barrel_painted": create_pbr_material(
            "trash_barrel_painted",
            base_color=(0.18, 0.22, 0.24, 1.0),
            metallic=0.52,
            roughness=0.72,
        ),
        "shelf_steel": create_pbr_material(
            "trash_shelf_steel",
            base_color=(0.20, 0.18, 0.16, 1.0),
            metallic=0.72,
            roughness=0.70,
        ),
    }


def build_trash_dirt_mound() -> None:
    """Build low-profile floor dirt/rubble/gravel mound with embedded concrete chunks."""
    clean_scene()
    rng = random.Random(101)
    mats = _make_trash_materials()
    mat_list = [mats["dirt"], mats["rubble"]]
    bm = bmesh.new()

    # Radial polar mound mesh (flat bottom z=0, lumpy organic dome up to ~0.22m)
    rings = 7
    sectors = 18
    rx_base = 0.72
    ry_base = 0.50

    center_top = bm.verts.new(Vector((0.04, -0.02, 0.21)))
    ring_verts: list[list[bmesh.types.BMVert]] = []

    for r_i in range(1, rings + 1):
        frac = r_i / rings
        row = []
        for s_i in range(sectors):
            ang = (2.0 * math.pi * s_i) / sectors
            lobe = 1.0 + 0.18 * math.sin(ang * 2.0 + 0.6) + 0.10 * math.cos(ang * 3.0 - 0.4)
            x = math.cos(ang) * rx_base * frac * lobe
            y = math.sin(ang) * ry_base * frac * lobe
            if r_i == rings:
                z = 0.0
            else:
                bell = math.cos(frac * math.pi * 0.5) ** 1.4
                bump = 0.025 * math.sin(x * 7.5 + y * 5.2) + rng.uniform(-0.012, 0.014)
                z = max(0.012, 0.21 * bell + bump * (1.0 - frac))
            row.append(bm.verts.new(Vector((x, y, z))))
        ring_verts.append(row)

    # Top fan
    for s_i in range(sectors):
        ns = (s_i + 1) % sectors
        f = bm.faces.new([center_top, ring_verts[0][s_i], ring_verts[0][ns]])
        f.material_index = 0

    # Side quads
    for r_i in range(rings - 1):
        for s_i in range(sectors):
            ns = (s_i + 1) % sectors
            f = bm.faces.new(
                [ring_verts[r_i][s_i], ring_verts[r_i + 1][s_i], ring_verts[r_i + 1][ns], ring_verts[r_i][ns]]
            )
            f.material_index = 0

    # Embedded angular concrete rubble chunks & gravel stones
    for _ in range(14):
        ang = rng.uniform(0.0, 2.0 * math.pi)
        dist = rng.uniform(0.08, 0.62)
        cx = math.cos(ang) * dist
        cy = math.sin(ang) * dist * 0.72
        bell = max(0.0, math.cos(min(1.0, dist / 0.72) * math.pi * 0.5) ** 1.4)
        cz = 0.17 * bell + 0.015
        sx = rng.uniform(0.035, 0.085)
        sy = rng.uniform(0.030, 0.075)
        sz = rng.uniform(0.022, 0.055)
        rot = Euler((rng.uniform(-0.5, 0.5), rng.uniform(-0.5, 0.5), rng.uniform(0.0, 6.28))).to_matrix().to_4x4()
        xform = Matrix.Translation(Vector((cx, cy, cz))) @ rot
        _add_box(bm, (-sx, -sy, -sz * 0.5), (sx, sy, sz * 0.5), mat_idx=1, matrix=xform, chamfer=0.008)

    _finalize_and_export(bm, "trash_dirt_mound", mat_list, _OUT_DIR / "trash_dirt_mound.glb")


def build_trash_cardboard_pile() -> None:
    """Build flattened/torn cardboard boxes & scattered paper scraps."""
    clean_scene()
    rng = random.Random(202)
    mats = _make_trash_materials()
    mat_list = [mats["cardboard"], mats["paper"]]
    bm = bmesh.new()

    # 3 overlapping creased flattened cardboard sheets
    sheets = [
        (0.68, 0.48, Vector((-0.12, -0.05, 0.004)), 0.18, 0.025),
        (0.56, 0.42, Vector((0.18, 0.10, 0.018)), -0.52, 0.032),
        (0.46, 0.34, Vector((-0.02, 0.16, 0.032)), 1.05, 0.045),
    ]
    for w, d, pos, yaw, curl in sheets:
        rot = Matrix.Rotation(yaw, 4, "Z")
        xform = Matrix.Translation(pos) @ rot
        rows, cols = 5, 5
        grid = []
        for r in range(rows):
            row = []
            v = r / (rows - 1) - 0.5
            for c in range(cols):
                u = c / (cols - 1) - 0.5
                # Crease down middle + lifted corners
                edge_lift = curl * (abs(u) * 1.4 + abs(v) * 1.2) ** 1.6
                crease = 0.015 * math.sin((u + 0.5) * math.pi)
                jitter_z = rng.uniform(0.0, 0.008)
                local_pt = Vector((u * w, v * d, edge_lift + crease + jitter_z))
                row.append(xform @ local_pt)
            grid.append(row)
        _add_sheet_grid(bm, grid, thickness=0.007, mat_idx=0)

    # Half-crushed open cardboard box resting on one side
    box_xform = Matrix.Translation(Vector((-0.26, 0.18, 0.004))) @ Matrix.Rotation(0.35, 4, "Z")
    # Bottom & crushed angled walls
    _add_box(bm, (-0.18, -0.14, 0.0), (0.18, 0.14, 0.010), mat_idx=0, matrix=box_xform)
    # Tilted wall flaps
    wall_l = box_xform @ Matrix.Translation(Vector((-0.18, 0.0, 0.01))) @ Matrix.Rotation(math.radians(32.0), 4, "Y")
    _add_box(bm, (-0.005, -0.14, 0.0), (0.005, 0.14, 0.16), mat_idx=0, matrix=wall_l)
    wall_r = box_xform @ Matrix.Translation(Vector((0.18, 0.0, 0.01))) @ Matrix.Rotation(math.radians(-48.0), 4, "Y")
    _add_box(bm, (-0.005, -0.14, 0.0), (0.005, 0.14, 0.15), mat_idx=0, matrix=wall_r)
    wall_b = box_xform @ Matrix.Translation(Vector((0.0, 0.14, 0.01))) @ Matrix.Rotation(math.radians(28.0), 4, "X")
    _add_box(bm, (-0.18, -0.005, 0.0), (0.18, 0.005, 0.14), mat_idx=0, matrix=wall_b)

    # Scattered torn paper scraps around pile
    for _ in range(7):
        px = rng.uniform(-0.55, 0.55)
        py = rng.uniform(-0.42, 0.42)
        pw = rng.uniform(0.08, 0.18)
        pd = rng.uniform(0.06, 0.14)
        yaw = rng.uniform(0.0, 6.28)
        xform = Matrix.Translation(Vector((px, py, 0.003))) @ Matrix.Rotation(yaw, 4, "Z")
        grid = []
        for r in range(3):
            row = []
            for c in range(3):
                u = (c / 2.0) - 0.5
                v = (r / 2.0) - 0.5
                z = 0.012 * (abs(u) + abs(v)) + rng.uniform(0.0, 0.004)
                row.append(xform @ Vector((u * pw, v * pd, z)))
            grid.append(row)
        _add_sheet_grid(bm, grid, thickness=0.003, mat_idx=1)

    _finalize_and_export(bm, "trash_cardboard_pile", mat_list, _OUT_DIR / "trash_cardboard_pile.glb")


def build_trash_coiled_cables() -> None:
    """Build messy coiled black rubber cables on floor with overlapping loops & loose ends."""
    clean_scene()
    mats = _make_trash_materials()
    mat_list = [mats["cable_black"]]
    bm = bmesh.new()

    coils = [
        # (center_x, center_y, rx, ry, turns, radius, z_base, phase)
        (0.0, 0.0, 0.34, 0.28, 2.3, 0.014, 0.015, 0.0),
        (0.08, -0.05, 0.26, 0.31, 1.8, 0.011, 0.032, 1.4),
        (-0.10, 0.08, 0.22, 0.19, 1.6, 0.010, 0.044, 2.8),
    ]
    for cx, cy, rx, ry, turns, rad, z_base, phase in coils:
        steps = int(turns * 20)
        pts = []
        for i in range(steps + 1):
            t = i / steps
            ang = phase + t * turns * 2.0 * math.pi
            r_mod = 0.86 + 0.24 * t + 0.08 * math.sin(ang * 2.3)
            x = cx + math.cos(ang) * rx * r_mod
            y = cy + math.sin(ang) * ry * r_mod
            z = z_base + 0.012 * math.sin(ang * 1.7 + phase) + 0.010 * t
            pts.append(Vector((x, y, max(rad, z))))
        _add_swept_tube(bm, pts, rad, radial_segments=7, mat_idx=0, cap_ends=True)

    # Two loose splayed cable tail ends snaking out onto the floor
    tail1 = [
        Vector((0.20, 0.10, 0.024)),
        Vector((0.36, 0.16, 0.014)),
        Vector((0.50, 0.08, 0.013)),
        Vector((0.62, 0.14, 0.013)),
    ]
    tail2 = [
        Vector((-0.18, -0.14, 0.022)),
        Vector((-0.34, -0.22, 0.012)),
        Vector((-0.48, -0.18, 0.011)),
        Vector((-0.58, -0.28, 0.011)),
    ]
    _add_swept_tube(bm, tail1, 0.012, radial_segments=7, mat_idx=0, cap_ends=True)
    _add_swept_tube(bm, tail2, 0.010, radial_segments=7, mat_idx=0, cap_ends=True)

    _finalize_and_export(
        bm, "trash_coiled_cables", mat_list, _OUT_DIR / "trash_coiled_cables.glb", tile_meters=0.5
    )


def _add_crushed_can(
    bm: bmesh.types.BMesh,
    xform: Matrix,
    radius: float = 0.033,
    height: float = 0.115,
    crush: float = 0.45,
    mat_idx: int = 0,
) -> None:
    """Add a dented/pinched tin can along local Z."""
    rings_n = 6
    segs = 12
    rings = []
    for r_i in range(rings_n):
        t = r_i / (rings_n - 1)
        z = (t - 0.5) * height
        pinch = 1.0 - crush * math.sin(t * math.pi)
        ring = []
        for s_i in range(segs):
            ang = (2.0 * math.pi * s_i) / segs
            rx = radius * (1.0 + 0.15 * crush * math.sin(t * math.pi))
            ry = radius * pinch
            pt = xform @ Vector((math.cos(ang) * rx, math.sin(ang) * ry, z))
            ring.append(bm.verts.new(pt))
        rings.append(ring)

    for r_i in range(rings_n - 1):
        for s_i in range(segs):
            ns = (s_i + 1) % segs
            f = bm.faces.new([rings[r_i][s_i], rings[r_i][ns], rings[r_i + 1][ns], rings[r_i + 1][s_i]])
            f.material_index = mat_idx

    f0 = bm.faces.new(list(reversed(rings[0])))
    f0.material_index = mat_idx
    f1 = bm.faces.new(rings[-1])
    f1.material_index = mat_idx


def build_trash_cans_rags_scatter() -> None:
    """Build crushed tin cans, crumpled cloth rags, and small debris scatter."""
    clean_scene()
    rng = random.Random(303)
    mats = _make_trash_materials()
    mat_list = [mats["tin_can"], mats["cloth_rag"], mats["rubble"]]
    bm = bmesh.new()

    # 4 crushed tin cans lying on floor
    can_specs = [
        (Vector((-0.22, -0.12, 0.028)), Euler((1.57, 0.0, 0.5)), 0.45),
        (Vector((0.24, 0.10, 0.025)), Euler((1.57, 0.2, -1.1)), 0.55),
        (Vector((0.08, -0.24, 0.056)), Euler((0.05, 0.08, 0.8)), 0.25),
        (Vector((-0.14, 0.22, 0.026)), Euler((1.52, -0.1, 2.2)), 0.50),
    ]
    for pos, rot, crush in can_specs:
        xform = Matrix.Translation(pos) @ rot.to_matrix().to_4x4()
        _add_crushed_can(bm, xform, crush=crush, mat_idx=0)

    # 2 crumpled cloth rags
    rag_specs = [
        (Vector((0.0, 0.02, 0.003)), 0.38, 0.28, 0.4),
        (Vector((-0.26, 0.08, 0.003)), 0.30, 0.22, -0.9),
    ]
    for pos, rw, rd, yaw in rag_specs:
        xform = Matrix.Translation(pos) @ Matrix.Rotation(yaw, 4, "Z")
        rows, cols = 6, 6
        grid = []
        for r in range(rows):
            row = []
            v = r / (rows - 1) - 0.5
            for c in range(cols):
                u = c / (cols - 1) - 0.5
                dist_edge = max(abs(u), abs(v))
                fold = 0.045 * (1.0 - dist_edge * 1.4) * (0.5 + 0.5 * math.sin(u * 14.0 + v * 9.0))
                z = max(0.002, fold + 0.012 * math.cos(u * 8.0) * math.cos(v * 8.0))
                row.append(xform @ Vector((u * rw, v * rd, z)))
            grid.append(row)
        _add_sheet_grid(bm, grid, thickness=0.005, mat_idx=1)

    # Small concrete/debris flecks
    for _ in range(10):
        px = rng.uniform(-0.38, 0.38)
        py = rng.uniform(-0.32, 0.32)
        s = rng.uniform(0.014, 0.032)
        xform = Matrix.Translation(Vector((px, py, s * 0.5))) @ Matrix.Rotation(rng.uniform(0.0, 6.28), 4, "Z")
        _add_box(bm, (-s, -s * 0.8, -s * 0.4), (s, s * 0.8, s * 0.4), mat_idx=2, matrix=xform, chamfer=0.004)

    _finalize_and_export(
        bm, "trash_cans_rags_scatter", mat_list, _OUT_DIR / "trash_cans_rags_scatter.glb", tile_meters=0.5
    )


def build_trash_rusted_bucket() -> None:
    """Build dented rusted metal bucket with rolled rim & wire bail handle."""
    clean_scene()
    mats = _make_trash_materials()
    mat_list = [mats["rusted_metal"], mats["shelf_steel"]]
    bm = bmesh.new()

    segs = 20
    rings_h = 8
    r_bot = 0.115
    r_top = 0.155
    height = 0.30
    thick = 0.006

    # Outer & inner tapered bucket walls with subtle denting
    outer_rings = []
    inner_rings = []
    for r_i in range(rings_h):
        t = r_i / (rings_h - 1)
        z = t * height
        r = r_bot + (r_top - r_bot) * t
        o_ring = []
        i_ring = []
        for s_i in range(segs):
            ang = (2.0 * math.pi * s_i) / segs
            # Subtle organic dent on one side
            dent = -0.014 * math.exp(-((ang - 1.1) ** 2) * 3.5) * math.sin(t * math.pi)
            ro = r + dent + (0.006 if r_i == rings_h - 1 else 0.0)
            ri = max(0.05, ro - thick)
            o_ring.append(bm.verts.new(Vector((math.cos(ang) * ro, math.sin(ang) * ro, z))))
            i_ring.append(bm.verts.new(Vector((math.cos(ang) * ri, math.sin(ang) * ri, max(0.012, z)))))
        outer_rings.append(o_ring)
        inner_rings.append(i_ring)

    for r_i in range(rings_h - 1):
        for s_i in range(segs):
            ns = (s_i + 1) % segs
            f_out = bm.faces.new(
                [outer_rings[r_i][s_i], outer_rings[r_i][ns], outer_rings[r_i + 1][ns], outer_rings[r_i + 1][s_i]]
            )
            f_out.material_index = 0
            f_in = bm.faces.new(
                [inner_rings[r_i][ns], inner_rings[r_i][s_i], inner_rings[r_i + 1][s_i], inner_rings[r_i + 1][ns]]
            )
            f_in.material_index = 0

    # Top rolled rim bridge
    for s_i in range(segs):
        ns = (s_i + 1) % segs
        f_rim = bm.faces.new(
            [outer_rings[-1][s_i], outer_rings[-1][ns], inner_rings[-1][ns], inner_rings[-1][s_i]]
        )
        f_rim.material_index = 0

    # Bottom caps (outer & inner)
    fb_out = bm.faces.new(list(reversed(outer_rings[0])))
    fb_out.material_index = 0
    fb_in = bm.faces.new(inner_rings[0])
    fb_in.material_index = 0

    # Handle ear lugs
    for sx in (-1.0, 1.0):
        _add_box(bm, (sx * (r_top + 0.002) - 0.010, -0.014, height - 0.025),
                 (sx * (r_top + 0.002) + 0.010, 0.014, height + 0.015), mat_idx=1)

    # Wire bail handle resting tilted over rim
    bail_pts = []
    bail_tilt = Matrix.Translation(Vector((0.0, 0.0, height))) @ Matrix.Rotation(math.radians(52.0), 4, "X")
    for i in range(15):
        ang = math.pi * (i / 14.0)
        bx = math.cos(ang) * (r_top + 0.012)
        bz = math.sin(ang) * (r_top + 0.025)
        bail_pts.append(bail_tilt @ Vector((bx, 0.0, bz)))
    _add_swept_tube(bm, bail_pts, 0.0045, radial_segments=6, mat_idx=1, cap_ends=True)

    _finalize_and_export(
        bm, "trash_rusted_bucket", mat_list, _OUT_DIR / "trash_rusted_bucket.glb", tile_meters=0.6
    )


def build_trash_rusted_barrel() -> None:
    """Build weathered 200L oil drum (0.58m dia x 0.88m tall) with rim ribs & top bung caps."""
    clean_scene()
    mats = _make_trash_materials()
    mat_list = [mats["barrel_painted"], mats["rusted_metal"], mats["shelf_steel"]]
    bm = bmesh.new()

    segs = 24
    r_base = 0.29
    # Profile of (z, radius_offset, mat_idx) for realistic 200L steel drum with 2 rolling hoops
    profile = [
        (0.000, 0.006, 1),
        (0.022, 0.008, 1),
        (0.032, 0.000, 0),
        (0.275, 0.000, 0),
        (0.290, 0.014, 1),
        (0.312, 0.014, 1),
        (0.326, 0.000, 0),
        (0.555, 0.000, 0),
        (0.570, 0.014, 1),
        (0.592, 0.014, 1),
        (0.606, 0.000, 0),
        (0.848, 0.000, 0),
        (0.858, 0.008, 1),
        (0.880, 0.006, 1),
    ]

    rings = []
    for z, r_off, _ in profile:
        ring = []
        for s_i in range(segs):
            ang = (2.0 * math.pi * s_i) / segs
            # Subtle weathered dent near mid-upper wall
            dent = -0.012 * math.exp(-((ang - 0.8) ** 2) * 3.0) * math.exp(-((z - 0.44) ** 2) * 28.0)
            r = r_base + r_off + dent
            ring.append(bm.verts.new(Vector((math.cos(ang) * r, math.sin(ang) * r, z))))
        rings.append(ring)

    for r_i in range(len(profile) - 1):
        mat_i = profile[r_i][2]
        for s_i in range(segs):
            ns = (s_i + 1) % segs
            f = bm.faces.new([rings[r_i][s_i], rings[r_i][ns], rings[r_i + 1][ns], rings[r_i + 1][s_i]])
            f.material_index = mat_i

    # Recessed top lid & bottom cap
    top_inner = [
        bm.verts.new(Vector((math.cos(2.0 * math.pi * s / segs) * (r_base - 0.012),
                             math.sin(2.0 * math.pi * s / segs) * (r_base - 0.012), 0.856)))
        for s in range(segs)
    ]
    for s_i in range(segs):
        ns = (s_i + 1) % segs
        f_lip = bm.faces.new([rings[-1][s_i], rings[-1][ns], top_inner[ns], top_inner[s_i]])
        f_lip.material_index = 1
    f_top = bm.faces.new(top_inner)
    f_top.material_index = 1
    f_bot = bm.faces.new(list(reversed(rings[0])))
    f_bot.material_index = 1

    # Top large (2") and small (3/4") bung caps
    for bx, by, br in ((0.14, 0.04, 0.032), (-0.15, -0.05, 0.018)):
        pts = [Vector((bx, by, 0.855)), Vector((bx, by, 0.876))]
        _add_swept_tube(bm, pts, br, radial_segments=8, mat_idx=2, cap_ends=True)

    _finalize_and_export(bm, "trash_rusted_barrel", mat_list, _OUT_DIR / "trash_rusted_barrel.glb")


def build_trash_metal_shelving() -> None:
    """Build rusted industrial warehouse metal rack shelf (1.20m W x 1.85m H x 0.50m D) with boxes."""
    clean_scene()
    mats = _make_trash_materials()
    mat_list = [mats["shelf_steel"], mats["rusted_metal"], mats["cardboard"], mats["barrel_painted"]]
    bm = bmesh.new()

    w, d, h = 1.20, 0.50, 1.85
    post = 0.036

    # 4 vertical corner L-angle uprights
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            px = sx * (w * 0.5 - post * 0.5)
            py = sy * (d * 0.5 - post * 0.5)
            _add_box(bm, (px - post * 0.5, py - post * 0.5, 0.0), (px + post * 0.5, py + post * 0.5, h), mat_idx=0)
            # Floor footpad
            _add_box(bm, (px - 0.032, py - 0.032, 0.0), (px + 0.032, py + 0.032, 0.012), mat_idx=1)

    # 4 horizontal shelf tiers (z = 0.14, 0.68, 1.24, 1.80)
    shelf_zs = (0.14, 0.68, 1.24, 1.80)
    for sz in shelf_zs:
        # Outer frame rails
        _add_box(bm, (-w * 0.5, -d * 0.5, sz - 0.035), (w * 0.5, -d * 0.5 + 0.025, sz), mat_idx=0)
        _add_box(bm, (-w * 0.5, d * 0.5 - 0.025, sz - 0.035), (w * 0.5, d * 0.5, sz), mat_idx=0)
        _add_box(bm, (-w * 0.5, -d * 0.5, sz - 0.035), (-w * 0.5 + 0.025, d * 0.5, sz), mat_idx=0)
        _add_box(bm, (w * 0.5 - 0.025, -d * 0.5, sz - 0.035), (w * 0.5, d * 0.5, sz), mat_idx=0)
        # Recessed rusted sheet / wire-deck shelf surface
        _add_box(bm, (-w * 0.5 + 0.02, -d * 0.5 + 0.02, sz - 0.014), (w * 0.5 - 0.02, d * 0.5 - 0.02, sz - 0.002), mat_idx=1)

    # Wire-mesh grid bars on left, right, and back faces (gives industrial cage-shelf silhouette like ref 1 & 2)
    # Back vertical bars
    for i in range(1, 6):
        bx = -w * 0.5 + w * (i / 6.0)
        _add_box(bm, (bx - 0.005, d * 0.5 - 0.014, 0.14), (bx + 0.005, d * 0.5 - 0.004, 1.80), mat_idx=0)
    # Back horizontal bars
    for hz in (0.41, 0.96, 1.52):
        _add_box(bm, (-w * 0.5 + 0.02, d * 0.5 - 0.014, hz - 0.005), (w * 0.5 - 0.02, d * 0.5 - 0.004, hz + 0.005), mat_idx=0)
    # Side cross-bars
    for sx in (-1.0, 1.0):
        px = sx * (w * 0.5 - 0.012)
        for hz in (0.41, 0.96, 1.52):
            _add_box(bm, (px - 0.005, -d * 0.5 + 0.02, hz - 0.005), (px + 0.005, d * 0.5 - 0.02, hz + 0.005), mat_idx=0)
        _add_box(bm, (px - 0.005, -0.005, 0.14), (px + 0.005, 0.005, 1.80), mat_idx=0)

    # Stacked weathered cardboard boxes & metal parts bin on shelves
    # Shelf 1 (z=0.14): large cardboard box + metal toolbox
    b1 = Matrix.Translation(Vector((-0.26, 0.02, 0.14))) @ Matrix.Rotation(0.08, 4, "Z")
    _add_box(bm, (-0.22, -0.17, 0.0), (0.22, 0.17, 0.34), mat_idx=2, matrix=b1, chamfer=0.006)
    b2 = Matrix.Translation(Vector((0.28, -0.02, 0.14))) @ Matrix.Rotation(-0.14, 4, "Z")
    _add_box(bm, (-0.18, -0.14, 0.0), (0.18, 0.14, 0.24), mat_idx=3, matrix=b2, chamfer=0.005)

    # Shelf 2 (z=0.68): pair of slightly skewed cardboard cartons
    b3 = Matrix.Translation(Vector((-0.18, -0.03, 0.68))) @ Matrix.Rotation(-0.10, 4, "Z")
    _add_box(bm, (-0.20, -0.16, 0.0), (0.20, 0.16, 0.30), mat_idx=2, matrix=b3, chamfer=0.006)
    b4 = Matrix.Translation(Vector((0.26, 0.04, 0.68))) @ Matrix.Rotation(0.18, 4, "Z")
    _add_box(bm, (-0.16, -0.13, 0.0), (0.16, 0.13, 0.22), mat_idx=2, matrix=b4, chamfer=0.005)

    # Shelf 3 (z=1.24): wide low crate + small metal canister
    b5 = Matrix.Translation(Vector((0.12, 0.0, 1.24))) @ Matrix.Rotation(0.05, 4, "Z")
    _add_box(bm, (-0.24, -0.16, 0.0), (0.24, 0.16, 0.26), mat_idx=2, matrix=b5, chamfer=0.006)
    _add_swept_tube(
        bm, [Vector((-0.34, 0.02, 1.24)), Vector((-0.34, 0.02, 1.48))],
        0.085, radial_segments=12, mat_idx=3, cap_ends=True
    )

    _finalize_and_export(bm, "trash_metal_shelving", mat_list, _OUT_DIR / "trash_metal_shelving.glb")


def main() -> None:
    """Build all 7 silo floor trash & clutter GLBs."""
    _OUT_DIR.mkdir(parents=True, exist_ok=True)
    build_trash_dirt_mound()
    build_trash_cardboard_pile()
    build_trash_coiled_cables()
    build_trash_cans_rags_scatter()
    build_trash_rusted_bucket()
    build_trash_rusted_barrel()
    build_trash_metal_shelving()
    print(f"[silo_trash_clutter_kit] Completed all 7 GLBs in {_OUT_DIR}")


if __name__ == "__main__":
    main()
