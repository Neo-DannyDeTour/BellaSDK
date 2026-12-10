"""Procedural Blender 5.3 builder for Subway Kit stairs and landings.

Exports 6 modular Post-Soviet Industrial Gothic metro stair assets to
assets/models/subway_kit/stairs/<slug>/<slug>.glb with asset_manifest.json.
"""

from __future__ import annotations

import math
from pathlib import Path
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

SCRIPT_DIR: Path = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

from subway_common import (  # noqa: E402
    FLOOR_H,
    VSH_H,
    VSH_SIZE,
    bevel_sharp_edges,
    finalize_and_export,
    get_mat,
    reset_scene,
    set_smooth_by_angle,
)

CATEGORY: str = "stairs"
LAYER_ENV: str = "Layer 1 Environment"
COLLISION_CONCAVE: str = "ConcavePolygonShape3D"
COLLISION_BOX: str = "BoxShape3D"


def _create_mesh_obj(name: str, bm: bmesh.types.BMesh, mat: bpy.types.Material) -> bpy.types.Object:
    """Convert a BMesh to a scene object, assign material, and apply EdgeSplit smoothing."""
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(mat)
    set_smooth_by_angle(obj, angle_deg=38.0)
    return obj


def _add_box(
    bm: bmesh.types.BMesh,
    center: Vector,
    size: Vector,
) -> None:
    """Append an axis-aligned box to bm."""
    mat = Matrix.Translation(center) @ Matrix.Diagonal((size.x, size.y, size.z, 1.0))
    bmesh.ops.create_cube(bm, size=1.0, matrix=mat)


def _add_prism_between(
    bm: bmesh.types.BMesh,
    p0: Vector,
    p1: Vector,
    radius: float,
    segments: int = 6,
) -> None:
    """Append a closed cylindrical/polygonal pipe segment between p0 and p1."""
    delta = p1 - p0
    length = delta.length
    if length < 1e-5:
        return
    z_axis = delta.normalized()
    up = Vector((0.0, 0.0, 1.0))
    if abs(z_axis.dot(up)) > 0.98:
        up = Vector((1.0, 0.0, 0.0))
    x_axis = up.cross(z_axis).normalized()
    y_axis = z_axis.cross(x_axis).normalized()

    ring0: list[bmesh.types.BMVert] = []
    ring1: list[bmesh.types.BMVert] = []
    for i in range(segments):
        ang = 2.0 * math.pi * i / segments
        offset = (x_axis * math.cos(ang) + y_axis * math.sin(ang)) * radius
        ring0.append(bm.verts.new(p0 + offset))
        ring1.append(bm.verts.new(p1 + offset))

    for i in range(segments):
        j = (i + 1) % segments
        bm.faces.new((ring0[i], ring0[j], ring1[j], ring1[i]))
    bm.faces.new(tuple(reversed(ring0)))
    bm.faces.new(tuple(ring1))


def _add_swept_profile(
    bm: bmesh.types.BMesh,
    profile_xz: list[tuple[float, float]],
    p0: Vector,
    p1: Vector,
) -> None:
    """Sweep a 2D closed polygon (local X, local Z) from p0 to p1."""
    delta = p1 - p0
    length = delta.length
    if length < 1e-5:
        return
    fwd = delta.normalized()
    world_up = Vector((0.0, 0.0, 1.0))
    if abs(fwd.dot(world_up)) > 0.99:
        side = Vector((1.0, 0.0, 0.0))
    else:
        side = fwd.cross(world_up).normalized()
    local_up = side.cross(fwd).normalized()

    ring0: list[bmesh.types.BMVert] = []
    ring1: list[bmesh.types.BMVert] = []
    for px, pz in profile_xz:
        off = side * px + local_up * pz
        ring0.append(bm.verts.new(p0 + off))
        ring1.append(bm.verts.new(p1 + off))

    n = len(profile_xz)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((ring0[i], ring0[j], ring1[j], ring1[i]))
    bm.faces.new(tuple(reversed(ring0)))
    bm.faces.new(tuple(ring1))


def _c_channel_profile(
    width: float,
    height: float,
    flange: float,
    web: float,
    inward_sign: float,
) -> list[tuple[float, float]]:
    """Return a 2D C-channel cross-section profile centered on X=0, Z=0."""
    hw = width * 0.5
    hh = height * 0.5
    if inward_sign >= 0.0:
        return [
            (-hw, -hh),
            (hw, -hh),
            (hw, -hh + flange),
            (-hw + web, -hh + flange),
            (-hw + web, hh - flange),
            (hw, hh - flange),
            (hw, hh),
            (-hw, hh),
        ]
    return [
        (-hw, -hh),
        (hw, -hh),
        (hw, hh),
        (-hw, hh),
        (-hw, hh - flange),
        (hw - web, hh - flange),
        (hw - web, -hh + flange),
        (-hw, -hh + flange),
    ]


def _add_railing_run(
    bm_steel: bmesh.types.BMesh,
    bm_paint: bmesh.types.BMesh,
    p_start: Vector,
    p_end: Vector,
    rail_height: float = 0.98,
    num_posts: int = 4,
    add_kickplate: bool = False,
) -> None:
    """Build a tubular steel guardrail with stanchions and optional kickplate."""
    top_r = 0.025
    mid_r = 0.017
    post_r = 0.022

    # Stanchions + base flanges
    for i in range(num_posts):
        t = i / max(1, num_posts - 1)
        base = p_start.lerp(p_end, t)
        top = base + Vector((0.0, 0.0, rail_height))
        _add_prism_between(bm_paint, base, top, post_r, segments=6)
        _add_box(bm_steel, base + Vector((0.0, 0.0, 0.01)), Vector((0.08, 0.08, 0.02)))

    # Top and mid rails
    _add_prism_between(
        bm_paint,
        p_start + Vector((0.0, 0.0, rail_height)),
        p_end + Vector((0.0, 0.0, rail_height)),
        top_r,
        segments=6,
    )
    _add_prism_between(
        bm_paint,
        p_start + Vector((0.0, 0.0, rail_height * 0.52)),
        p_end + Vector((0.0, 0.0, rail_height * 0.52)),
        mid_r,
        segments=6,
    )

    if add_kickplate:
        delta = p_end - p_start
        length = delta.length
        if length > 1e-4:
            mid = (p_start + p_end) * 0.5 + Vector((0.0, 0.0, 0.06))
            ang = math.atan2(delta.y, delta.x)
            rot = Matrix.Rotation(ang, 4, "Z")
            mat = Matrix.Translation(mid) @ rot @ Matrix.Diagonal((length, 0.02, 0.12, 1.0))
            bmesh.ops.create_cube(bm_steel, size=1.0, matrix=mat)


def _add_stair_flight(
    bm_treads: bmesh.types.BMesh,
    bm_stringers: bmesh.types.BMesh,
    bm_rails: bmesh.types.BMesh,
    center_x: float,
    width: float,
    y_bottom: float,
    z_bottom: float,
    y_top: float,
    z_top: float,
    num_steps: int,
    rail_left: bool = True,
    rail_right: bool = True,
) -> None:
    """Build a straight stair flight climbing along Y from (y_bottom, z_bottom) to (y_top, z_top)."""
    dy_total = y_top - y_bottom
    dz_total = z_top - z_bottom
    step_run = abs(dy_total) / num_steps
    step_rise = dz_total / num_steps
    dir_y = 1.0 if dy_total >= 0.0 else -1.0

    # C-channel stringers on both sides
    str_w = 0.08
    str_h = 0.24
    tread_w = width - 2.0 * (0.02 + str_w) - 0.015
    tread_d = step_run + 0.03
    tread_h = 0.045

    for i in range(num_steps):
        z_tread_top = z_bottom + (i + 1) * step_rise
        y_center = y_bottom + dir_y * (i + 0.5) * step_run
        _add_box(
            bm_treads,
            Vector((center_x, y_center, z_tread_top - tread_h * 0.5)),
            Vector((tread_w, tread_d, tread_h)),
        )
        # Front nosing lip
        y_nose = y_center - dir_y * (tread_d * 0.5 - 0.015)
        _add_box(
            bm_stringers,
            Vector((center_x, y_nose, z_tread_top - tread_h - 0.01)),
            Vector((tread_w, 0.03, 0.02)),
        )

    for side_sign in (-1.0, 1.0):
        sx = center_x + side_sign * (width * 0.5 - str_w * 0.5 - 0.02)
        p0 = Vector((sx, y_bottom, z_bottom + 0.08))
        p1 = Vector((sx, y_top, z_top + 0.04))
        # Compensate for _add_swept_profile()'s fwd.cross(Z) flip when climbing toward -Y
        fwd_side_x = 1.0 if (p1 - p0).cross(Vector((0.0, 0.0, 1.0))).x >= 0.0 else -1.0
        prof = _c_channel_profile(
            str_w,
            str_h,
            flange=0.022,
            web=0.018,
            inward_sign=-side_sign * fwd_side_x,
        )
        _add_swept_profile(bm_stringers, prof, p0, p1)
        # Base footplate if starting at ground
        if z_bottom < 0.05:
            _add_box(
                bm_stringers,
                Vector((sx, y_bottom - dir_y * 0.04, 0.015)),
                Vector((0.12, 0.14, 0.03)),
            )

    # Cross-bracing under stringers
    for frac in (0.25, 0.5, 0.75):
        yb = y_bottom + dy_total * frac
        zb = z_bottom + dz_total * frac - 0.08
        _add_box(bm_rails, Vector((center_x, yb, zb)), Vector((tread_w, 0.05, 0.05)))

    # Handrails
    rail_offset_x = width * 0.5 - 0.04
    num_posts = max(3, num_steps // 4 + 1)
    if rail_left:
        _add_railing_run(
            bm_stringers,
            bm_rails,
            Vector((center_x - rail_offset_x, y_bottom, z_bottom + 0.14)),
            Vector((center_x - rail_offset_x, y_top, z_top + 0.12)),
            rail_height=0.95,
            num_posts=num_posts,
        )
    if rail_right:
        _add_railing_run(
            bm_stringers,
            bm_rails,
            Vector((center_x + rail_offset_x, y_bottom, z_bottom + 0.14)),
            Vector((center_x + rail_offset_x, y_top, z_top + 0.12)),
            rail_height=0.95,
            num_posts=num_posts,
        )


def build_stairs_single_3m5() -> None:
    """Build stairs_single_3m5 (2.0x5.2x3.5m, cap 2500 tris)."""
    reset_scene()
    bm_treads = bmesh.new()
    bm_stringers = bmesh.new()
    bm_rails = bmesh.new()

    _add_stair_flight(
        bm_treads=bm_treads,
        bm_stringers=bm_stringers,
        bm_rails=bm_rails,
        center_x=0.0,
        width=2.0,
        y_bottom=2.50,
        z_bottom=0.0,
        y_top=-2.55,
        z_top=FLOOR_H,
        num_steps=18,
        rail_left=True,
        rail_right=True,
    )

    objs = [
        _create_mesh_obj("Treads", bm_treads, get_mat("diamond_plate")),
        _create_mesh_obj("Stringers", bm_stringers, get_mat("rusted_steel")),
        _create_mesh_obj("Handrails", bm_rails, get_mat("painted_metal")),
    ]
    finalize_and_export(
        objs,
        category=CATEGORY,
        slug="stairs_single_3m5",
        tri_budget=2500,
        collision_hint=COLLISION_CONCAVE,
        layer=LAYER_ENV,
    )


def build_stairs_double_6m() -> None:
    """Build stairs_double_6m (4.2x5.3x6.0m switchback, cap 4000 tris)."""
    reset_scene()
    bm_treads = bmesh.new()
    bm_steel = bmesh.new()
    bm_paint = bmesh.new()

    # Mid-landing: 4.2m wide (X: -2.1..+2.1), 2.0m deep (Y: -2.65..-0.65), top at Z=3.0m
    landing_z_top = 3.0
    landing_h = 0.18
    _add_box(
        bm_treads,
        Vector((0.0, -1.65, landing_z_top - 0.015)),
        Vector((4.2, 2.0, 0.03)),
    )
    # Perimeter I-beam frame under mid-landing
    for yb in (-2.60, -0.70):
        _add_box(bm_steel, Vector((0.0, yb, landing_z_top - 0.105)), Vector((4.2, 0.10, 0.15)))
    for xb in (-2.05, 0.0, 2.05):
        _add_box(bm_steel, Vector((xb, -1.65, landing_z_top - 0.105)), Vector((0.10, 2.0, 0.15)))

    # 2 support columns under mid-landing down to Z=0
    for cx in (-1.95, 1.95):
        _add_box(bm_steel, Vector((cx, -2.50, (landing_z_top - landing_h) * 0.5)), Vector((0.16, 0.16, landing_z_top - landing_h)))
        _add_box(bm_steel, Vector((cx, -2.50, 0.015)), Vector((0.28, 0.28, 0.03)))

    # Mid-landing back & side guardrails
    _add_railing_run(
        bm_steel,
        bm_paint,
        Vector((-2.06, -2.61, landing_z_top)),
        Vector((2.06, -2.61, landing_z_top)),
        rail_height=1.02,
        num_posts=5,
        add_kickplate=True,
    )
    _add_railing_run(
        bm_steel,
        bm_paint,
        Vector((-2.06, -2.61, landing_z_top)),
        Vector((-2.06, -0.65, landing_z_top)),
        rail_height=1.02,
        num_posts=3,
        add_kickplate=True,
    )
    _add_railing_run(
        bm_steel,
        bm_paint,
        Vector((2.06, -2.61, landing_z_top)),
        Vector((2.06, -0.65, landing_z_top)),
        rail_height=1.02,
        num_posts=3,
        add_kickplate=True,
    )

    # Lower flight (left: X=-1.1, climbs Y=+2.55 -> -0.65, Z=0.0 -> 3.0)
    _add_stair_flight(
        bm_treads=bm_treads,
        bm_stringers=bm_steel,
        bm_rails=bm_paint,
        center_x=-1.1,
        width=2.0,
        y_bottom=2.55,
        z_bottom=0.0,
        y_top=-0.65,
        z_top=3.0,
        num_steps=16,
        rail_left=True,
        rail_right=True,
    )

    # Upper flight (right: X=+1.1, climbs Y=-0.65 -> +2.60, Z=3.0 -> 6.0)
    _add_stair_flight(
        bm_treads=bm_treads,
        bm_stringers=bm_steel,
        bm_rails=bm_paint,
        center_x=1.1,
        width=2.0,
        y_bottom=-0.65,
        z_bottom=3.0,
        y_top=2.60,
        z_top=6.0,
        num_steps=16,
        rail_left=True,
        rail_right=True,
    )

    objs = [
        _create_mesh_obj("Treads", bm_treads, get_mat("diamond_plate")),
        _create_mesh_obj("SteelFrame", bm_steel, get_mat("rusted_steel")),
        _create_mesh_obj("Handrails", bm_paint, get_mat("painted_metal")),
    ]
    finalize_and_export(
        objs,
        category=CATEGORY,
        slug="stairs_double_6m",
        tri_budget=4000,
        collision_hint=COLLISION_CONCAVE,
        layer=LAYER_ENV,
    )


def build_stairs_vsh_wrap_3m() -> None:
    """Build stairs_vsh_wrap_3m (8.0x4.0x3.0m wall-hugging shaft stairs, cap 3000 tris)."""
    reset_scene()
    bm_treads = bmesh.new()
    bm_steel = bmesh.new()
    bm_paint = bmesh.new()

    # Fits inside 8x8m VSH shaft (VSH_SIZE=8.0, VSH_H=3.0), footprint X:[-4,4], Y:[-2,2]
    # Bottom landing at X:[-4.0, -2.0], Y:[-2.0, 0.0], Z=0..0.18
    _add_box(bm_treads, Vector((-3.0, -1.0, 0.165)), Vector((2.0, 2.0, 0.03)))
    _add_box(bm_steel, Vector((-3.0, -1.0, 0.075)), Vector((2.0, 2.0, 0.15)))

    # Corner mid-landing at X:[+2.0, +4.0], Y:[-2.0, 0.0], Z_top=1.5m
    mid_z = VSH_H * 0.5
    _add_box(bm_treads, Vector((3.0, -1.0, mid_z - 0.015)), Vector((2.0, 2.0, 0.03)))
    _add_box(bm_steel, Vector((3.0, -1.0, mid_z - 0.105)), Vector((2.0, 2.0, 0.15)))
    # Wall-anchor gussets under corner landing
    _add_box(bm_steel, Vector((3.0, -1.92, mid_z - 0.35)), Vector((1.6, 0.16, 0.34)))

    # Flight 1 along -Y wall (X: -2.0 -> +2.0, Y centered at -1.1, width 1.8m, Z: 0.18 -> 1.5)
    num_steps_1 = 8
    run_1 = 4.0 / num_steps_1
    rise_1 = (mid_z - 0.18) / num_steps_1
    for i in range(num_steps_1):
        xc = -2.0 + (i + 0.5) * run_1
        zt = 0.18 + (i + 1) * rise_1
        _add_box(bm_treads, Vector((xc, -1.1, zt - 0.022)), Vector((run_1 + 0.03, 1.64, 0.044)))

    for sy in (-1.94, -0.26):
        _add_prism_between(bm_steel, Vector((-2.0, sy, 0.10)), Vector((2.0, sy, mid_z - 0.06)), 0.09, segments=4)

    # Flight 1 open-side guardrail (Y = -0.24)
    _add_railing_run(
        bm_steel,
        bm_paint,
        Vector((-2.0, -0.24, 0.18)),
        Vector((2.0, -0.24, mid_z)),
        rail_height=0.95,
        num_posts=4,
    )
    # Corner landing open-side rail (X = -4.0..-2.0, Y = -0.04)
    _add_railing_run(
        bm_steel,
        bm_paint,
        Vector((-3.96, -0.04, 0.18)),
        Vector((-2.0, -0.04, 0.18)),
        rail_height=0.95,
        num_posts=3,
        add_kickplate=True,
    )

    # Flight 2 along +X wall (X centered at +3.1, width 1.8m, Y: 0.0 -> +1.96, Z: 1.5 -> 3.0)
    _add_stair_flight(
        bm_treads=bm_treads,
        bm_stringers=bm_steel,
        bm_rails=bm_paint,
        center_x=3.1,
        width=1.8,
        y_bottom=0.0,
        z_bottom=mid_z,
        y_top=1.96,
        z_top=VSH_H,
        num_steps=8,
        rail_left=True,
        rail_right=False,
    )

    objs = [
        _create_mesh_obj("Treads", bm_treads, get_mat("diamond_plate")),
        _create_mesh_obj("Stringers", bm_steel, get_mat("rusted_steel")),
        _create_mesh_obj("Handrails", bm_paint, get_mat("painted_metal")),
    ]
    finalize_and_export(
        objs,
        category=CATEGORY,
        slug="stairs_vsh_wrap_3m",
        tri_budget=3000,
        collision_hint=COLLISION_CONCAVE,
        layer=LAYER_ENV,
    )


def build_stair_railing_2m() -> None:
    """Build stair_railing_2m (2.0x0.10x1.05m, cap 600 tris)."""
    reset_scene()
    bm_steel = bmesh.new()
    bm_paint = bmesh.new()

    # Exact bounds: X=2.0 (-1..+1), Y=0.10 (-0.05..+0.05), Z=1.05 (0..1.05)
    # Base plates (0.10m Y depth)
    for px in (-0.95, 0.0, 0.95):
        _add_box(bm_steel, Vector((px, 0.0, 0.01)), Vector((0.10, 0.10, 0.02)))
        _add_prism_between(bm_paint, Vector((px, 0.0, 0.02)), Vector((px, 0.0, 1.022)), 0.022, segments=6)

    # Kickplate
    _add_box(bm_steel, Vector((0.0, 0.0, 0.07)), Vector((2.0, 0.02, 0.10)))

    # Top rail (center Z=1.022, radius=0.028 -> top Z=1.05)
    _add_prism_between(bm_paint, Vector((-1.0, 0.0, 1.022)), Vector((1.0, 0.0, 1.022)), 0.028, segments=6)
    # Mid rail
    _add_prism_between(bm_paint, Vector((-1.0, 0.0, 0.55)), Vector((1.0, 0.0, 0.55)), 0.018, segments=6)

    objs = [
        _create_mesh_obj("KickplateBase", bm_steel, get_mat("rusted_steel")),
        _create_mesh_obj("TubularRails", bm_paint, get_mat("painted_metal")),
    ]
    finalize_and_export(
        objs,
        category=CATEGORY,
        slug="stair_railing_2m",
        tri_budget=600,
        collision_hint=COLLISION_BOX,
        layer=LAYER_ENV,
    )


def build_stair_landing_2x2() -> None:
    """Build stair_landing_2x2 (2.0x2.0x0.18m, cap 600 tris)."""
    reset_scene()
    bm_deck = bmesh.new()
    bm_frame = bmesh.new()

    # Top diamond plate deck: 2.0x2.0x0.03m at Z=0.15..0.18
    _add_box(bm_deck, Vector((0.0, 0.0, 0.165)), Vector((2.0, 2.0, 0.03)))
    bevel_sharp_edges(bm_deck, offset=0.004, angle_deg=35.0)

    # Perimeter I-beam frame (Z=0.0..0.15)
    beam_h = 0.15
    flange_h = 0.02
    web_t = 0.024
    beam_w = 0.10

    for sign in (-1.0, 1.0):
        # X-running perimeter beams
        cy = sign * (1.0 - beam_w * 0.5)
        _add_box(bm_frame, Vector((0.0, cy, flange_h * 0.5)), Vector((2.0, beam_w, flange_h)))
        _add_box(bm_frame, Vector((0.0, cy, beam_h - flange_h * 0.5)), Vector((2.0, beam_w, flange_h)))
        _add_box(bm_frame, Vector((0.0, cy, beam_h * 0.5)), Vector((2.0, web_t, beam_h - 2.0 * flange_h)))

        # Y-running perimeter beams
        cx = sign * (1.0 - beam_w * 0.5)
        _add_box(bm_frame, Vector((cx, 0.0, flange_h * 0.5)), Vector((beam_w, 1.80, flange_h)))
        _add_box(bm_frame, Vector((cx, 0.0, beam_h - flange_h * 0.5)), Vector((beam_w, 1.80, flange_h)))
        _add_box(bm_frame, Vector((cx, 0.0, beam_h * 0.5)), Vector((web_t, 1.80, beam_h - 2.0 * flange_h)))

    # Center cross-joist
    _add_box(bm_frame, Vector((0.0, 0.0, beam_h * 0.5)), Vector((0.06, 1.80, beam_h - 0.02)))

    objs = [
        _create_mesh_obj("DiamondDeck", bm_deck, get_mat("diamond_plate")),
        _create_mesh_obj("IBeamFrame", bm_frame, get_mat("rusted_steel")),
    ]
    finalize_and_export(
        objs,
        category=CATEGORY,
        slug="stair_landing_2x2",
        tri_budget=600,
        collision_hint=COLLISION_BOX,
        layer=LAYER_ENV,
    )


def build_stair_step_unit() -> None:
    """Build stair_step_unit (2.0x0.30x0.18m, cap 150 tris)."""
    reset_scene()
    bm_conc = bmesh.new()
    bm_nosing = bmesh.new()

    # Main concrete block: 2.0x0.30x0.165m (Z=0.0..0.165)
    _add_box(bm_conc, Vector((0.0, 0.0, 0.0825)), Vector((2.0, 0.30, 0.165)))
    bevel_sharp_edges(bm_conc, offset=0.004, angle_deg=35.0)

    # Anti-slip diamond-plate nosing strip on top-front (-Y) edge reaching Z=0.18m
    _add_box(bm_nosing, Vector((0.0, -0.11, 0.1725)), Vector((2.0, 0.08, 0.015)))

    objs = [
        _create_mesh_obj("StepConcrete", bm_conc, get_mat("concrete_rough")),
        _create_mesh_obj("StepNosing", bm_nosing, get_mat("diamond_plate")),
    ]
    finalize_and_export(
        objs,
        category=CATEGORY,
        slug="stair_step_unit",
        tri_budget=150,
        collision_hint=COLLISION_BOX,
        layer=LAYER_ENV,
    )


def main() -> None:
    """Build and export Subway Kit stair assets (optionally filtered via --only <slug>)."""
    builders: dict[str, object] = {
        "stairs_single_3m5": build_stairs_single_3m5,
        "stairs_double_6m": build_stairs_double_6m,
        "stairs_vsh_wrap_3m": build_stairs_vsh_wrap_3m,
        "stair_railing_2m": build_stair_railing_2m,
        "stair_landing_2x2": build_stair_landing_2x2,
        "stair_step_unit": build_stair_step_unit,
    }
    if "--only" in sys.argv:
        idx = sys.argv.index("--only")
        if idx + 1 < len(sys.argv):
            target = sys.argv[idx + 1]
            if target not in builders:
                raise KeyError(f"Unknown stair target: {target}")
            builders[target]()  # type: ignore[operator]
            return
    for fn in builders.values():
        fn()  # type: ignore[operator]


if __name__ == "__main__":
    main()
