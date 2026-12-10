"""Wave 6C procedural Blender generator for Ecclesiastical Gothic Extras (13 pieces).

Run headless via:
    python3 tools/blender/run.py tools/blender/prefabs/wave6c_ecclesiastical.py

Outputs ONLY the 13 Wave 6C pieces into:
- assets/models/prefabs/gothic/<slug>.glb
- prefabs/gothic/<slug>.tscn
(Does not touch the 33 Wave 5 gothic files.)
"""

from __future__ import annotations

import math
from pathlib import Path
import sys

import bmesh
from mathutils import Vector

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

from common_prefab import (  # noqa: E402
    add_box,
    clean_scene,
    create_mesh_object,
    export_prefab_glb,
    extrude_profile,
    sample_arc,
)
from generate_tscns import (  # noqa: E402
    BoxCollider,
    ColliderSpec,
    ConvexCollider,
    PrefabTscnSpec,
    REPO_ROOT,
    blender_to_godot,
    write_prefab_tscn,
)

GLB_DIR: Path = REPO_ROOT / "assets" / "models" / "prefabs" / "gothic"


def _convex_from_blender(name: str, pts_blender: list[tuple[float, float, float]]) -> ConvexCollider:
    return ConvexCollider(name=name, points=tuple(blender_to_godot(*p) for p in pts_blender))


def _triangulate_ngons(bm: bmesh.types.BMesh) -> None:
    ngons = [f for f in bm.faces if len(f.verts) > 4]
    if ngons:
        bmesh.ops.triangulate(bm, faces=ngons)


def _translate_faces(bm: bmesh.types.BMesh, faces: list[bmesh.types.BMFace], vec: tuple[float, float, float]) -> None:
    verts = list({v for f in faces for v in f.verts})
    if verts:
        bmesh.ops.translate(bm, verts=verts, vec=Vector(vec))


def _sample_lancet(half_w: float, spring_z: float, apex_z: float, half_segs: int = 5) -> list[tuple[float, float]]:
    """Pointed lancet arch from (-half_w, spring_z) -> (0, apex_z) -> (+half_w, spring_z)."""
    c_x = half_w * 0.65
    term1 = (half_w + c_x) ** 2 - c_x**2 + spring_z**2 - apex_z**2
    c_z = term1 / (2.0 * (spring_z - apex_z))
    radius = math.sqrt(c_x**2 + (apex_z - c_z) ** 2)

    pts: list[tuple[float, float]] = []
    # Left arc
    a0 = math.atan2(spring_z - c_z, -half_w - c_x)
    a1 = math.atan2(apex_z - c_z, -c_x)
    for i in range(half_segs):
        ang = a0 + (a1 - a0) * (i / half_segs)
        pts.append((c_x + radius * math.cos(ang), c_z + radius * math.sin(ang)))
    pts.append((0.0, apex_z))
    # Right arc
    b0 = math.atan2(apex_z - c_z, c_x)
    b1 = math.atan2(spring_z - c_z, half_w + c_x)
    for i in range(1, half_segs + 1):
        ang = b0 + (b1 - b0) * (i / half_segs)
        pts.append((-c_x + radius * math.cos(ang), c_z + radius * math.sin(ang)))
    return pts


def _add_frustum_z(
    bm: bmesh.types.BMesh,
    sides: int,
    r0: float,
    r1: float,
    z0: float,
    z1: float,
    phase: float = 0.0,
) -> None:
    bot = [
        bm.verts.new(
            (r0 * math.cos(phase + 2.0 * math.pi * i / sides), r0 * math.sin(phase + 2.0 * math.pi * i / sides), z0)
        )
        for i in range(sides)
    ]
    top = [
        bm.verts.new(
            (r1 * math.cos(phase + 2.0 * math.pi * i / sides), r1 * math.sin(phase + 2.0 * math.pi * i / sides), z1)
        )
        for i in range(sides)
    ]
    created: list[bmesh.types.BMFace] = []
    for i in range(sides):
        j = (i + 1) % sides
        created.append(bm.faces.new((bot[i], bot[j], top[j], top[i])))
    created.append(bm.faces.new(list(reversed(bot))))
    created.append(bm.faces.new(top))
    bmesh.ops.recalc_face_normals(bm, faces=created)


# ---------------------------------------------------------------------------
# 13 Ecclesiastical Gothic Prefab Builders
# ---------------------------------------------------------------------------


def build_apse_half_6m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """6m W x 3m D x 5m H polygonal 5-sided semicircular apse wall bay (hollow interior)."""
    bm = bmesh.new()
    h = 5.0
    r_out = 3.0
    r_in = 2.55
    sides = 5
    # 5-facet semicircle from angle 0 to pi, shifted in Y by -1.5 so bbox is [-3,3] x [-1.5,1.5]
    outer = [(r_out * math.cos(math.pi * i / sides), r_out * math.sin(math.pi * i / sides) - 1.5) for i in range(sides + 1)]
    inner = [(r_in * math.cos(math.pi * i / sides), r_in * math.sin(math.pi * i / sides) - 1.5) for i in range(sides + 1)]
    profile = outer + list(reversed(inner))
    extrude_profile(bm, profile, depth=h, axis="Z", center_axis=False, cap=True)

    # Top parapet cornice overhang + exterior angle pilasters
    outer_cap = [((r_out + 0.10) * math.cos(math.pi * i / sides), (r_out + 0.10) * math.sin(math.pi * i / sides) - 1.5) for i in range(sides + 1)]
    cap_faces = extrude_profile(bm, outer_cap + list(reversed(inner)), depth=0.22, axis="Z", center_axis=False, cap=True)
    _translate_faces(bm, cap_faces, (0.0, 0.0, h - 0.22))
    _triangulate_ngons(bm)

    # 5 convex wall facet colliders so the apse interior is completely open/walkable
    colliders: list[ColliderSpec] = []
    for i in range(sides):
        ox0, oy0 = outer[i]
        ox1, oy1 = outer[i + 1]
        ix0, iy0 = inner[i]
        ix1, iy1 = inner[i + 1]
        pts = [
            (ix0, iy0, 0.0), (ox0, oy0, 0.0), (ox1, oy1, 0.0), (ix1, iy1, 0.0),
            (ix0, iy0, h), (ox0, oy0, h), (ox1, oy1, h), (ix1, iy1, h),
        ]
        colliders.append(_convex_from_blender(f"Facet{i}", pts))
    return bm, 0.0, "gothic_stone", colliders


def build_ambulatory_bay_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m W x 3m D x 4m H trapezoidal aisle bay w/ pointed arch passage + overhead vault."""
    bm = bmesh.new()
    # Outer wide arch wall at y=+1.30 (4m W), inner narrow arch wall at y=-1.30 (3.0m W)
    outer_arc = _sample_lancet(1.30, 1.80, 3.30, half_segs=6)
    prof_out = [(-2.0, 0.0), (-1.30, 0.0)] + outer_arc + [(1.30, 0.0), (2.0, 0.0), (2.0, 4.0), (-2.0, 4.0)]
    f_out = extrude_profile(bm, prof_out, depth=0.40, axis="Y", center_axis=True, cap=True)
    _translate_faces(bm, f_out, (0.0, 1.30, 0.0))

    inner_arc = _sample_lancet(0.95, 1.80, 3.30, half_segs=6)
    prof_in = [(-1.50, 0.0), (-0.95, 0.0)] + inner_arc + [(0.95, 0.0), (1.50, 0.0), (1.50, 4.0), (-1.50, 4.0)]
    f_in = extrude_profile(bm, prof_in, depth=0.40, axis="Y", center_axis=True, cap=True)
    _translate_faces(bm, f_in, (0.0, -1.30, 0.0))

    # Trapezoidal vaulted ceiling deck spanning outer & inner arches (z=3.60..4.0)
    roof_prof = [(-1.50, -1.50), (1.50, -1.50), (2.0, 1.50), (-2.0, 1.50)]
    f_roof = extrude_profile(bm, roof_prof, depth=0.40, axis="Z", center_axis=False, cap=True)
    _translate_faces(bm, f_roof, (0.0, 0.0, 3.60))
    _triangulate_ngons(bm)

    # Pass-through aisle colliders: 4 corner piers + overhead vault slab
    colliders: list[ColliderSpec] = [
        BoxCollider("OuterL", (0.70, 4.0, 0.40), (-1.65, 2.0, -1.30)),
        BoxCollider("OuterR", (0.70, 4.0, 0.40), (1.65, 2.0, -1.30)),
        BoxCollider("InnerL", (0.55, 4.0, 0.40), (-1.225, 2.0, 1.30)),
        BoxCollider("InnerR", (0.55, 4.0, 0.40), (1.225, 2.0, 1.30)),
        BoxCollider("VaultRoof", (4.0, 0.45, 3.0), (0.0, 3.775, 0.0)),
    ]
    return bm, 35.0, "gothic_stone", colliders


def build_triforium_arcade_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m W x 2.5m H x 0.45m D triple-arched shallow wall gallery arcade."""
    bm = bmesh.new()
    # Rear backing wall (0.18m) + bottom sill + top cornice
    add_box(bm, (4.0, 0.18, 2.50), (0.0, 0.135, 1.25))
    add_box(bm, (4.0, 0.45, 0.30), (0.0, 0.0, 0.15))
    add_box(bm, (4.0, 0.48, 0.25), (0.0, 0.0, 2.375))
    # Front triple pointed-arch bays
    bay_w = 4.0 / 3.0
    for i in range(3):
        cx = -2.0 + bay_w * (i + 0.5)
        hw = 0.5 * bay_w
        open_hw = 0.44
        arc = [(x + cx, z) for (x, z) in _sample_lancet(open_hw, 1.45, 2.05, half_segs=4)]
        prof = [(cx - hw, 0.30), (cx - open_hw, 0.30)] + arc + [(cx + open_hw, 0.30), (cx + hw, 0.30), (cx + hw, 2.25), (cx - hw, 2.25)]
        faces = extrude_profile(bm, prof, depth=0.27, axis="Y", center_axis=True, cap=True)
        _translate_faces(bm, faces, (0.0, -0.09, 0.0))
    _triangulate_ngons(bm)
    return bm, 35.0, "gothic_stone", [BoxCollider("Triforium", (4.0, 2.50, 0.45), (0.0, 1.25, 0.0))]


def build_clerestory_window_bay_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m W x 4m H x 0.45m D upper nave wall w/ triple lancet clerestory openings."""
    bm = bmesh.new()
    sill_z = 0.90
    depth = 0.45
    add_box(bm, (4.0, depth, sill_z), (0.0, 0.0, 0.5 * sill_z))
    add_box(bm, (3.40, depth + 0.10, 0.12), (0.0, 0.0, sill_z - 0.06))

    # Three lancet bays: left (-2.0..-0.65), center (-0.65..+0.65, taller), right (+0.65..+2.0)
    bays = [
        (-2.0, -0.65, -1.25, 0.35, 2.35, 3.05),
        (-0.65, 0.65, 0.0, 0.45, 2.55, 3.45),
        (0.65, 2.0, 1.25, 0.35, 2.35, 3.05),
    ]
    for x0, x1, cx, ohw, sp_z, ap_z in bays:
        arc = [(x + cx, z) for (x, z) in _sample_lancet(ohw, sp_z, ap_z, half_segs=4)]
        prof = [(x0, sill_z), (cx - ohw, sill_z)] + arc + [(cx + ohw, sill_z), (x1, sill_z), (x1, 4.0), (x0, 4.0)]
        extrude_profile(bm, prof, depth=depth, axis="Y", center_axis=True, cap=True)
    _triangulate_ngons(bm)

    colliders: list[ColliderSpec] = [
        BoxCollider("WallL", (0.40, 4.0, depth), (-1.80, 2.0, 0.0)),
        BoxCollider("WallR", (0.40, 4.0, depth), (1.80, 2.0, 0.0)),
        BoxCollider("MullionL", (0.45, 2.55, depth), (-0.675, 2.175, 0.0)),
        BoxCollider("MullionR", (0.45, 2.55, depth), (0.675, 2.175, 0.0)),
        BoxCollider("Sill", (3.20, sill_z, depth), (0.0, 0.5 * sill_z, 0.0)),
        BoxCollider("Lintel", (3.20, 0.55, depth), (0.0, 3.725, 0.0)),
    ]
    return bm, 35.0, "gothic_stone", colliders


def build_choir_screen_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m W x 3m H x 0.35m D pierced rood/choir screen w/ central doorway + side tracery."""
    bm = bmesh.new()
    depth = 0.35
    # Central pointed doorway bay (x: -0.80..+0.80, opening 1.20m W x 2.30m H)
    door_arc = _sample_lancet(0.60, 1.55, 2.30, half_segs=5)
    prof_c = [(-0.80, 0.0), (-0.60, 0.0)] + door_arc + [(0.60, 0.0), (0.80, 0.0), (0.80, 3.0), (-0.80, 3.0)]
    extrude_profile(bm, prof_c, depth=depth, axis="Y", center_axis=True, cap=True)

    # Side pierced tracery bays (x: -2.0..-0.80 and +0.80..+2.0)
    for sx in (-1.0, 1.0):
        x_in = 0.80 * sx
        x_out = 2.0 * sx
        x_lo, x_hi = min(x_in, x_out), max(x_in, x_out)
        cx = 0.5 * (x_lo + x_hi)
        # Solid dwarf base (0..0.95m)
        add_box(bm, (1.20, depth, 0.95), (cx, 0.0, 0.475))
        # Open pointed tracery arch above dwarf base (0.95..2.55m)
        arc = [(x + cx, z) for (x, z) in _sample_lancet(0.42, 1.85, 2.50, half_segs=4)]
        prof_s = [(x_lo, 0.95), (cx - 0.42, 0.95)] + arc + [(cx + 0.42, 0.95), (x_hi, 0.95), (x_hi, 3.0), (x_lo, 3.0)]
        extrude_profile(bm, prof_s, depth=depth, axis="Y", center_axis=True, cap=True)

    # Rood loft top cornice
    add_box(bm, (4.0, depth + 0.14, 0.22), (0.0, 0.0, 2.89))
    _triangulate_ngons(bm)

    # Central doorway is completely pass-through!
    colliders: list[ColliderSpec] = [
        BoxCollider("SideLeft", (1.40, 3.0, depth), (-1.30, 1.50, 0.0)),
        BoxCollider("SideRight", (1.40, 3.0, depth), (1.30, 1.50, 0.0)),
        BoxCollider("DoorLintel", (1.20, 0.70, depth), (0.0, 2.65, 0.0)),
    ]
    return bm, 35.0, "gothic_stone", colliders


def build_gable_wimperg() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """2.4m W x 2.8m H x 0.35m D steep triangular pointed gablet w/ pierced oculus cutout."""
    bm = bmesh.new()
    depth = 0.35
    # Triangular gablet with central circular/trefoil piercing built from 3 surrounding sections
    cz = 0.95
    r = 0.42
    # Lower horizontal sill bar below cutout (0..0.53)
    arc_bot = sample_arc(0.0, cz, r, math.pi, 2.0 * math.pi, segments=6)
    prof_bot = [(-1.20, 0.0), (1.20, 0.0), (0.85, cz)] + list(reversed(arc_bot)) + [(-0.85, cz)]
    extrude_profile(bm, prof_bot, depth=depth, axis="Y", center_axis=True, cap=True)
    # Upper triangular crown above cutout (cz..2.60)
    arc_top = sample_arc(0.0, cz, r, 0.0, math.pi, segments=6)
    prof_top = [(0.85, cz), (0.0, 2.60), (-0.85, cz)] + list(reversed(arc_top))
    extrude_profile(bm, prof_top, depth=depth, axis="Y", center_axis=True, cap=True)
    # Apex finial block (2.55..2.80)
    add_box(bm, (0.22, depth + 0.06, 0.25), (0.0, 0.0, 2.675))
    _triangulate_ngons(bm)

    pts = [
        (-1.20, -0.175, 0.0), (1.20, -0.175, 0.0), (0.0, -0.175, 2.80),
        (-1.20, 0.175, 0.0), (1.20, 0.175, 0.0), (0.0, 0.175, 2.80),
    ]
    return bm, 35.0, "gothic_stone", [_convex_from_blender("Wimperg", pts)]


def build_crocket_finial() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """0.4m sq x 1.6m H ornate stepped crocket pinnacle finial."""
    bm = bmesh.new()
    add_box(bm, (0.40, 0.40, 0.24), (0.0, 0.0, 0.12))
    _add_frustum_z(bm, 8, 0.18, 0.09, 0.24, 1.32)
    # 2 tiers of 4 projecting crocket buds
    for tz, r_off in ((0.55, 0.15), (0.95, 0.12)):
        for sx, sy in [(-1, 0), (1, 0), (0, -1), (0, 1)]:
            add_box(bm, (0.10, 0.10, 0.14), (sx * r_off, sy * r_off, tz))
    # Flared finial bloom cap (1.32..1.60)
    _add_frustum_z(bm, 8, 0.09, 0.16, 1.32, 1.46)
    _add_frustum_z(bm, 8, 0.16, 0.03, 1.46, 1.60)
    _triangulate_ngons(bm)
    return bm, 0.0, "gothic_stone", [BoxCollider("Finial", (0.40, 1.60, 0.40), (0.0, 0.80, 0.0))]


def build_gargoyle_spout_block() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """0.5m W x 1.4m L x 0.6m H cantilevered drainage block spout."""
    bm = bmesh.new()
    # Wall anchor block at back (-Y: -0.70..-0.20)
    add_box(bm, (0.50, 0.50, 0.60), (0.0, -0.45, 0.30))
    # Tapered cantilevered spout beam (y: -0.20..+0.55) with recessed drainage trough on top
    add_box(bm, (0.36, 0.75, 0.24), (0.0, 0.175, 0.22))
    add_box(bm, (0.08, 0.75, 0.14), (-0.14, 0.175, 0.41))
    add_box(bm, (0.08, 0.75, 0.14), (0.14, 0.175, 0.41))
    # Projecting chamfered snout tip (y: +0.55..+0.70)
    add_box(bm, (0.28, 0.15, 0.26), (0.0, 0.625, 0.28))
    return bm, 0.0, "gothic_stone", [BoxCollider("Spout", (0.50, 0.60, 1.40), (0.0, 0.30, 0.0))]


def build_lych_gate_frame() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """3.0m W x 3.2m H x 2.0m D timber-framed pitched-roof churchyard gate (accent_orange)."""
    bm = bmesh.new()
    # 4 corner timber posts (0.20m sq) on low dwarf plinths (0.35m H)
    for sx in (-1.35, 1.35):
        for sy in (-0.85, 0.85):
            add_box(bm, (0.30, 0.30, 0.35), (sx, sy, 0.175))
            add_box(bm, (0.20, 0.20, 1.85), (sx, sy, 1.275))
    # Side wall plates & low side rails (leaving front/back +Y/-Y completely pass-through!)
    for sx in (-1.35, 1.35):
        add_box(bm, (0.20, 2.0, 0.18), (sx, 0.0, 2.15))
        add_box(bm, (0.16, 1.60, 0.14), (sx, 0.0, 0.90))
    # Cross tie-beams at front & back eaves
    for sy in (-0.85, 0.85):
        add_box(bm, (2.90, 0.18, 0.18), (0.0, sy, 2.15))

    # Pitched gable roof shell (z=2.20 at eaves x=±1.50 rising to z=3.20 at ridge x=0, extruded along Y=2.0)
    roof_prof = [(-1.50, 2.18), (-1.35, 2.18), (0.0, 3.02), (1.35, 2.18), (1.50, 2.18), (0.0, 3.20)]
    extrude_profile(bm, roof_prof, depth=2.0, axis="Y", center_axis=True, cap=True)
    _triangulate_ngons(bm)

    # Pass-through gate colliders: 2 side post walls + 2 sloped roof planes
    colliders: list[ColliderSpec] = [
        BoxCollider("SideLeft", (0.30, 2.20, 2.0), (-1.35, 1.10, 0.0)),
        BoxCollider("SideRight", (0.30, 2.20, 2.0), (1.35, 1.10, 0.0)),
        _convex_from_blender(
            "RoofLeft",
            [
                (-1.50, -1.0, 2.18), (-1.35, -1.0, 2.18), (0.0, -1.0, 3.02), (0.0, -1.0, 3.20),
                (-1.50, 1.0, 2.18), (-1.35, 1.0, 2.18), (0.0, 1.0, 3.02), (0.0, 1.0, 3.20),
            ],
        ),
        _convex_from_blender(
            "RoofRight",
            [
                (1.35, -1.0, 2.18), (1.50, -1.0, 2.18), (0.0, -1.0, 3.20), (0.0, -1.0, 3.02),
                (1.35, 1.0, 2.18), (1.50, 1.0, 2.18), (0.0, 1.0, 3.20), (0.0, 1.0, 3.02),
            ],
        ),
    ]
    return bm, 0.0, "accent_orange", colliders


def build_cloister_arcade_4m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """4m W x 3.5m H x 0.45m D low dwarf wall (0.85m) + twin pointed open cloister arches."""
    bm = bmesh.new()
    dwarf_h = 0.85
    depth = 0.45
    add_box(bm, (4.0, depth, dwarf_h), (0.0, 0.0, 0.5 * dwarf_h))
    add_box(bm, (4.0, depth + 0.10, 0.10), (0.0, 0.0, dwarf_h - 0.05))

    for cx, x0, x1 in ((-1.0, -2.0, 0.0), (1.0, 0.0, 2.0)):
        arc = [(x + cx, z) for (x, z) in _sample_lancet(0.68, 2.10, 2.95, half_segs=5)]
        prof = [(x0, dwarf_h), (cx - 0.68, dwarf_h)] + arc + [(cx + 0.68, dwarf_h), (x1, dwarf_h), (x1, 3.50), (x0, 3.50)]
        extrude_profile(bm, prof, depth=depth, axis="Y", center_axis=True, cap=True)
    _triangulate_ngons(bm)

    colliders: list[ColliderSpec] = [
        BoxCollider("DwarfWall", (4.0, dwarf_h, depth), (0.0, 0.5 * dwarf_h, 0.0)),
        BoxCollider("PierL", (0.32, 3.50 - dwarf_h, depth), (-1.84, dwarf_h + 0.5 * (3.50 - dwarf_h), 0.0)),
        BoxCollider("PierC", (0.64, 3.50 - dwarf_h, depth), (0.0, dwarf_h + 0.5 * (3.50 - dwarf_h), 0.0)),
        BoxCollider("PierR", (0.32, 3.50 - dwarf_h, depth), (1.84, dwarf_h + 0.5 * (3.50 - dwarf_h), 0.0)),
        BoxCollider("Lintel", (4.0, 0.55, depth), (0.0, 3.225, 0.0)),
    ]
    return bm, 35.0, "gothic_stone", colliders


def build_sedilia_niche() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """2.4m W x 2.6m H x 0.6m D recessed triple pointed-arch priest seating niche."""
    bm = bmesh.new()
    # Rear backing wall (0.16m) + stepped stone bench seat (0.48m H)
    add_box(bm, (2.40, 0.16, 2.60), (0.0, 0.22, 1.30))
    add_box(bm, (2.20, 0.44, 0.48), (0.0, -0.08, 0.24))
    # Front triple pointed-arch canopy facade (0.44m deep)
    bay_w = 2.40 / 3.0
    for i in range(3):
        cx = -1.20 + bay_w * (i + 0.5)
        hw = 0.5 * bay_w
        open_hw = 0.30
        arc = [(x + cx, z) for (x, z) in _sample_lancet(open_hw, 1.65, 2.20, half_segs=4)]
        prof = [(cx - hw, 0.48), (cx - open_hw, 0.48)] + arc + [(cx + open_hw, 0.48), (cx + hw, 0.48), (cx + hw, 2.60), (cx - hw, 2.60)]
        faces = extrude_profile(bm, prof, depth=0.44, axis="Y", center_axis=True, cap=True)
        _translate_faces(bm, faces, (0.0, -0.08, 0.0))
    # Outer side cheeks down to floor
    add_box(bm, (0.14, 0.60, 2.60), (-1.13, 0.0, 1.30))
    add_box(bm, (0.14, 0.60, 2.60), (1.13, 0.0, 1.30))
    _triangulate_ngons(bm)

    colliders: list[ColliderSpec] = [
        BoxCollider("Back", (2.40, 2.60, 0.16), (0.0, 1.30, -0.22)),
        BoxCollider("Bench", (2.40, 0.48, 0.60), (0.0, 0.24, 0.0)),
        BoxCollider("Canopy", (2.40, 0.40, 0.60), (0.0, 2.40, 0.0)),
    ]
    return bm, 35.0, "gothic_stone", colliders


def build_piscina_niche() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """1.0m W x 1.8m H x 0.45m D recessed pointed-arch basin niche w/ stone shelf."""
    bm = bmesh.new()
    # Rear backing wall (0.15m) + lower base + projecting basin shelf
    add_box(bm, (1.0, 0.15, 1.80), (0.0, 0.15, 0.90))
    add_box(bm, (1.0, 0.45, 0.68), (0.0, 0.0, 0.34))
    add_box(bm, (0.76, 0.52, 0.12), (0.0, -0.035, 0.74))
    # Pointed arch surround (z=0.68..1.80)
    arc = _sample_lancet(0.32, 1.22, 1.60, half_segs=5)
    prof = [(-0.50, 0.68), (-0.32, 0.68)] + arc + [(0.32, 0.68), (0.50, 0.68), (0.50, 1.80), (-0.50, 1.80)]
    faces = extrude_profile(bm, prof, depth=0.30, axis="Y", center_axis=True, cap=True)
    _translate_faces(bm, faces, (0.0, -0.075, 0.0))
    _triangulate_ngons(bm)
    return bm, 35.0, "gothic_stone", [BoxCollider("Piscina", (1.0, 1.80, 0.45), (0.0, 0.90, 0.0))]


def build_spire_octagonal_8m() -> tuple[bmesh.types.BMesh, float, str, list[ColliderSpec]]:
    """3.0m base dia (r=1.5m) x 8.0m H tall tapering octagonal cathedral spire."""
    bm = bmesh.new()
    r_base = 1.50
    # Octagonal drum base (0..0.80m) + cornice band + steep 8-sided spire (0.80..7.70m) + finial (7.70..8.0m)
    _add_frustum_z(bm, 8, r_base, r_base, 0.0, 0.72)
    _add_frustum_z(bm, 8, r_base + 0.08, r_base, 0.72, 0.90)
    _add_frustum_z(bm, 8, r_base - 0.05, 0.12, 0.90, 7.65)
    _add_frustum_z(bm, 8, 0.16, 0.04, 7.65, 8.00)
    _triangulate_ngons(bm)

    # 16-vertex octagonal frustum convex collider
    pts = [
        (r_base * math.cos(2.0 * math.pi * i / 8), r_base * math.sin(2.0 * math.pi * i / 8), 0.0) for i in range(8)
    ] + [
        (0.12 * math.cos(2.0 * math.pi * i / 8), 0.12 * math.sin(2.0 * math.pi * i / 8), 8.0) for i in range(8)
    ]
    return bm, 0.0, "gothic_stone", [_convex_from_blender("Spire", pts)]


PIECES = [
    ("gothic_apse_half_6m", build_apse_half_6m),
    ("gothic_ambulatory_bay_4m", build_ambulatory_bay_4m),
    ("gothic_triforium_arcade_4m", build_triforium_arcade_4m),
    ("gothic_clerestory_window_bay_4m", build_clerestory_window_bay_4m),
    ("gothic_choir_screen_4m", build_choir_screen_4m),
    ("gothic_gable_wimperg", build_gable_wimperg),
    ("gothic_crocket_finial", build_crocket_finial),
    ("gothic_gargoyle_spout_block", build_gargoyle_spout_block),
    ("gothic_lych_gate_frame", build_lych_gate_frame),
    ("gothic_cloister_arcade_4m", build_cloister_arcade_4m),
    ("gothic_sedilia_niche", build_sedilia_niche),
    ("gothic_piscina_niche", build_piscina_niche),
    ("gothic_spire_octagonal_8m", build_spire_octagonal_8m),
]


def main() -> None:
    GLB_DIR.mkdir(parents=True, exist_ok=True)
    results: list[tuple[str, int, int]] = []

    for slug, builder in PIECES:
        clean_scene()
        bm, smooth_deg, mat_key, colliders = builder()
        obj = create_mesh_object(bm, name="Mesh", smooth_angle_deg=smooth_deg, center_xy=True)
        glb_path, tris = export_prefab_glb(obj, GLB_DIR / f"{slug}.glb", center_xy=True)
        tscn_path = write_prefab_tscn(
            PrefabTscnSpec(
                slug=slug,
                category="gothic",
                material=mat_key,
                colliders=colliders,
                mesh_name="Mesh",
            )
        )
        size_bytes = glb_path.stat().st_size
        results.append((slug, tris, size_bytes))
        print(f"[ECCL] {slug:34s} tris={tris:4d} glb={size_bytes:5d}B -> {tscn_path.name}")

    total_bytes = sum(b for _, _, b in results)
    max_tris = max(t for _, t, _ in results)
    print(f"\n[SUMMARY] Built {len(results)} ecclesiastical prefabs | max_tris={max_tris} | total_glb={total_bytes}B")


if __name__ == "__main__":
    main()
