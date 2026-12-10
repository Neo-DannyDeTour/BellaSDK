"""Headless Blender generator for rigged, animated Breakable Industrial Vent Duct.

Exports to assets/models/breakable_vent/breakable_vent.glb:
- Dimensions: 0.89 m wide (X) x 1.61 m tall (Y in Godot / Z in Blender) x 10.34 m long (Z in Godot / Y in Blender).
- Centered at origin so top walking surface and bounding box match BoxShape3D(0.89, 1.61, 10.34).
- 6 sheet-metal segments with riveted transverse seam flanges, diagonal cross-break creases,
  rusted mounting brackets, 3 mm bevels, and weathered galvanized/rusted steel PBR (normal_strength=0.20).
- 5-bone chain armature (VentRoot -> Seg_0..Seg_4) with smooth Gaussian skin weights.
- 60 FPS Bezier animations:
  * idle (frames 0-1)
  * bend_warning (frames 0-120 = 2.0s non-looping: anticipation creak, progressive sag/twist, severe buckling).
"""

from __future__ import annotations

import math
import sys
from pathlib import Path

_TOOL_DIR = Path(__file__).resolve().parent.parent
if str(_TOOL_DIR) not in sys.path:
    sys.path.insert(0, str(_TOOL_DIR))

import bmesh  # noqa: E402
import bpy  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

from common.armature import (  # noqa: E402
    add_bone,
    create_action,
    create_armature,
    push_action_to_nla,
)
from common.exporter import clean_scene, export_godot_glb  # noqa: E402
from common.garage_pbr import (  # noqa: E402
    apply_metric_box_uv,
    bevel_sharp_edges,
    load_project_pbr,
)

# Exact outer envelope matching original CSGBox3D (0.89, 1.61, 10.34)
VENT_WIDTH: float = 0.89
VENT_HEIGHT: float = 1.61
VENT_LENGTH: float = 10.34

# Inner duct shell dimensions (leaving room for seam flanges + bolts inside outer envelope)
SHELL_HW: float = 0.422
SHELL_HH: float = 0.782
FLANGE_HW: float = 0.440
FLANGE_HH: float = 0.800
BOLT_PROTRUSION: float = 0.005  # 0.440 + 0.005 = 0.445 (0.89m), 0.800 + 0.005 = 0.805 (1.61m)

NUM_SEGMENTS: int = 6
SUBS_PER_SEGMENT: int = 4  # 24 longitudinal rings -> smooth bending across 5-bone chain
NUM_BONES: int = 5


def _add_box(
    bm: bmesh.types.BMesh,
    p0: tuple[float, float, float],
    p1: tuple[float, float, float],
    mat_idx: int = 0,
) -> None:
    x0, y0, z0 = p0
    x1, y1, z1 = p1
    cx, cy, cz = (x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5
    sx, sy, sz = abs(x1 - x0), abs(y1 - y0), abs(z1 - z0)
    mat = Matrix.Translation((cx, cy, cz)) @ Matrix.Diagonal((sx, sy, sz, 1.0))
    res = bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
    vset = set(res["verts"])
    for f in bm.faces:
        if all(v in vset for v in f.verts):
            f.material_index = mat_idx


def _add_hex_bolt(
    bm: bmesh.types.BMesh,
    center: tuple[float, float, float],
    normal_axis: str,
    sign: float,
    radius: float = 0.011,
    depth: float = 0.010,
    mat_idx: int = 1,
) -> None:
    """Create a 6-sided rivet/bolt head seated into a flange face."""
    cx, cy, cz = center
    if normal_axis == "Z":
        rot = Matrix.Identity(4)
        offset = (0.0, 0.0, sign * (depth * 0.5 - 0.005))
    elif normal_axis == "X":
        rot = Matrix.Rotation(math.pi * 0.5, 4, "Y")
        offset = (sign * (depth * 0.5 - 0.005), 0.0, 0.0)
    else:
        rot = Matrix.Rotation(math.pi * 0.5, 4, "X")
        offset = (0.0, sign * (depth * 0.5 - 0.005), 0.0)

    loc = Matrix.Translation((cx + offset[0], cy + offset[1], cz + offset[2]))
    res = bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=6,
        radius1=radius,
        radius2=radius * 0.85,
        depth=depth,
        matrix=loc @ rot,
    )
    vset = set(res["verts"])
    for f in bm.faces:
        if all(v in vset for v in f.verts):
            f.material_index = mat_idx


def _build_duct_shell(bm: bmesh.types.BMesh, mat_idx: int = 0) -> None:
    """Build the 10.34m segmented sheet-metal duct shell with cross-break stiffening creases."""
    half_len = VENT_LENGTH * 0.5
    seg_len = VENT_LENGTH / float(NUM_SEGMENTS)
    total_rings = NUM_SEGMENTS * SUBS_PER_SEGMENT
    ring_step = VENT_LENGTH / float(total_rings)

    # Ring profile: 8 perimeter points around the rectangle so each face has a center vertex
    # for authentic HVAC diagonal cross-break stiffening creases.
    # Order (CCW looking from +Y):
    # 0: (-hw, +hh), 1: (0, +hh), 2: (+hw, +hh), 3: (+hw, 0),
    # 4: (+hw, -hh), 5: (0, -hh), 6: (-hw, -hh), 7: (-hw, 0)
    base_profile = [
        (-SHELL_HW, SHELL_HH),
        (0.0, SHELL_HH),
        (SHELL_HW, SHELL_HH),
        (SHELL_HW, 0.0),
        (SHELL_HW, -SHELL_HH),
        (0.0, -SHELL_HH),
        (-SHELL_HW, -SHELL_HH),
        (-SHELL_HW, 0.0),
    ]
    mid_normals = {
        1: (0.0, 1.0),
        3: (1.0, 0.0),
        5: (0.0, -1.0),
        7: (-1.0, 0.0),
    }

    rings: list[list[bmesh.types.BMVert]] = []
    for r_idx in range(total_rings + 1):
        y = -half_len + r_idx * ring_step
        sub_idx = r_idx % SUBS_PER_SEGMENT
        # Mid-ring of each segment gets a 9mm outward cross-break crease peak
        crease = 0.009 if sub_idx == (SUBS_PER_SEGMENT // 2) else 0.0

        ring_verts: list[bmesh.types.BMVert] = []
        for p_idx, (px, pz) in enumerate(base_profile):
            if p_idx in mid_normals and crease > 0.0:
                nx, nz = mid_normals[p_idx]
                px += nx * crease
                pz += nz * crease
            ring_verts.append(bm.verts.new((px, y, pz)))
        rings.append(ring_verts)

    n_pts = len(base_profile)
    for r_idx in range(total_rings):
        r0 = rings[r_idx]
        r1 = rings[r_idx + 1]
        for p_idx in range(n_pts):
            p_next = (p_idx + 1) % n_pts
            f = bm.faces.new((r0[p_idx], r0[p_next], r1[p_next], r1[p_idx]))
            f.material_index = mat_idx

    # Recessed hollow duct interior caps at both ends (-Y and +Y) so ends read as openable/hollow
    for end_idx, y_sign in ((0, -1.0), (-1, 1.0)):
        outer_ring = rings[end_idx]
        y_outer = outer_ring[0].co.y
        y_inner = y_outer - y_sign * 0.14
        wall_t = 0.025
        inner_hw = SHELL_HW - wall_t
        inner_hh = SHELL_HH - wall_t
        inner_profile = [
            (-inner_hw, inner_hh),
            (0.0, inner_hh),
            (inner_hw, inner_hh),
            (inner_hw, 0.0),
            (inner_hw, -inner_hh),
            (0.0, -inner_hh),
            (-inner_hw, -inner_hh),
            (-inner_hw, 0.0),
        ]
        rim_ring = [bm.verts.new((px, y_outer, pz)) for px, pz in inner_profile]
        depth_ring = [bm.verts.new((px, y_inner, pz)) for px, pz in inner_profile]

        for p_idx in range(n_pts):
            p_next = (p_idx + 1) % n_pts
            if y_sign < 0.0:
                f_rim = bm.faces.new((outer_ring[p_idx], rim_ring[p_idx], rim_ring[p_next], outer_ring[p_next]))
                f_wall = bm.faces.new((rim_ring[p_idx], depth_ring[p_idx], depth_ring[p_next], rim_ring[p_next]))
            else:
                f_rim = bm.faces.new((outer_ring[p_idx], outer_ring[p_next], rim_ring[p_next], rim_ring[p_idx]))
                f_wall = bm.faces.new((rim_ring[p_idx], rim_ring[p_next], depth_ring[p_next], depth_ring[p_idx]))
            f_rim.material_index = mat_idx
            f_wall.material_index = 1  # Darker rusted interior baffle

        # Interior baffle plate
        baffle_verts = depth_ring if y_sign > 0.0 else list(reversed(depth_ring))
        f_baffle = bm.faces.new(baffle_verts)
        f_baffle.material_index = 1


def _build_flanges_and_brackets(bm: bmesh.types.BMesh) -> None:
    """Add riveted transverse seam flanges every ~1.72m and rusted mounting brackets."""
    half_len = VENT_LENGTH * 0.5
    seg_len = VENT_LENGTH / float(NUM_SEGMENTS)
    flange_w = 0.048
    in_x = SHELL_HW - 0.004
    in_z = SHELL_HH - 0.004

    bracket_stations = {0, 2, 4, 6}

    for i in range(NUM_SEGMENTS + 1):
        yc = -half_len + i * seg_len
        if i == 0:
            y0, y1 = -half_len, -half_len + flange_w
        elif i == NUM_SEGMENTS:
            y0, y1 = half_len - flange_w, half_len
        else:
            y0, y1 = yc - flange_w * 0.5, yc + flange_w * 0.5
        ym = (y0 + y1) * 0.5

        # 4 flange bars forming a raised collar around the duct shell
        _add_box(bm, (-FLANGE_HW, y0, in_z), (FLANGE_HW, y1, FLANGE_HH), mat_idx=0)
        _add_box(bm, (-FLANGE_HW, y0, -FLANGE_HH), (FLANGE_HW, y1, -in_z), mat_idx=0)
        _add_box(bm, (-FLANGE_HW, y0, -in_z), (-in_x, y1, in_z), mat_idx=0)
        _add_box(bm, (in_x, y0, -in_z), (FLANGE_HW, y1, in_z), mat_idx=0)

        # Rivets / bolts on top, bottom, left, right faces of the flange
        for bx in (-0.32, -0.11, 0.11, 0.32):
            _add_hex_bolt(bm, (bx, ym, FLANGE_HH), "Z", 1.0, mat_idx=1)
            _add_hex_bolt(bm, (bx, ym, -FLANGE_HH), "Z", -1.0, mat_idx=1)
        for bz in (-0.60, -0.36, -0.12, 0.12, 0.36, 0.60):
            _add_hex_bolt(bm, (-FLANGE_HW, ym, bz), "X", -1.0, mat_idx=1)
            _add_hex_bolt(bm, (FLANGE_HW, ym, bz), "X", 1.0, mat_idx=1)

        # Rusted steel mounting brackets at primary hanger stations
        if i in bracket_stations:
            by0 = max(-half_len, ym - 0.055)
            by1 = min(half_len, ym + 0.055)
            # Lower cradle strap & side gussets
            _add_box(bm, (-FLANGE_HW - 0.004, by0, -FLANGE_HH - 0.004), (FLANGE_HW + 0.004, by1, -FLANGE_HH + 0.022), mat_idx=1)
            for sx in (-1.0, 1.0):
                bx_in = sx * (FLANGE_HW - 0.012)
                bx_out = sx * (FLANGE_HW + 0.004)
                x_min, x_max = min(bx_in, bx_out), max(bx_in, bx_out)
                # Vertical side hanger strap
                _add_box(bm, (x_min, by0 + 0.015, -FLANGE_HH + 0.022), (x_max, by1 - 0.015, FLANGE_HH - 0.020), mat_idx=1)
                # Upper mounting ear/tab
                _add_box(bm, (x_min, by0 + 0.008, FLANGE_HH - 0.045), (x_max, by1 - 0.008, FLANGE_HH), mat_idx=1)


def _assign_smooth_skin_weights(mesh_obj: bpy.types.Object, arm_obj: bpy.types.Object) -> None:
    """Assign smooth Gaussian weights along the 10.34m Y length across Seg_0..Seg_4."""
    bone_names = [f"Seg_{i}" for i in range(NUM_BONES)]
    for bname in bone_names:
        mesh_obj.vertex_groups.new(name=bname)

    half_len = VENT_LENGTH * 0.5
    seg_len = VENT_LENGTH / float(NUM_BONES)
    centers = [-half_len + (i + 0.5) * seg_len for i in range(NUM_BONES)]
    sigma = seg_len * 0.72

    vgroups = [mesh_obj.vertex_groups[bname] for bname in bone_names]
    for idx, v in enumerate(mesh_obj.data.vertices):
        y = v.co.y
        raw_w = [math.exp(-((y - c) / sigma) ** 2) for c in centers]
        total_w = sum(raw_w)
        if total_w <= 1e-8:
            vgroups[0].add([idx], 1.0, "REPLACE")
            continue
        for vg, w in zip(vgroups, raw_w):
            norm_w = w / total_w
            if norm_w > 0.001:
                vg.add([idx], norm_w, "REPLACE")

    arm_mod = mesh_obj.modifiers.new(name="Armature", type="ARMATURE")
    arm_mod.object = arm_obj
    mesh_obj.parent = arm_obj


def _set_bezier_handles(action: bpy.types.Action) -> None:
    """Ensure all fcurve keyframes use smooth BEZIER interpolation with AUTO_CLAMPED handles."""
    fcurves = getattr(action, "fcurves", None)
    if fcurves is None:
        return
    for fcurve in fcurves:
        for kp in fcurve.keyframe_points:
            kp.interpolation = "BEZIER"
            kp.handle_left_type = "AUTO_CLAMPED"
            kp.handle_right_type = "AUTO_CLAMPED"
        fcurve.update()


def _create_animations(arm_obj: bpy.types.Object) -> None:
    """Create 60 FPS Bezier 'idle' and 'bend_warning' animations and push to NLA."""
    bpy.context.scene.render.fps = 60
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="POSE")
    pose_bones = arm_obj.pose.bones
    bone_names = [f"Seg_{i}" for i in range(NUM_BONES)]

    for bname in bone_names:
        pose_bones[bname].rotation_mode = "XYZ"

    # --- Clip 1: idle (frames 0-1) ---
    idle_action = create_action(arm_obj, "idle")
    for frame in (0, 1):
        bpy.context.scene.frame_set(frame)
        for bname in bone_names:
            pb = pose_bones[bname]
            pb.location = (0.0, 0.0, 0.0)
            pb.rotation_euler = (0.0, 0.0, 0.0)
            pb.keyframe_insert(data_path="location", frame=frame)
            pb.keyframe_insert(data_path="rotation_euler", frame=frame)
    _set_bezier_handles(idle_action)
    push_action_to_nla(arm_obj, idle_action, track_name="idle")

    # --- Clip 2: bend_warning (frames 0-120 = 2.0s @ 60fps, non-looping) ---
    # Bone +Y points along the duct length; +X is world +X.
    # Negative rotation_euler.x pitches the +Y tip downward (-Z in Blender / -Y in Godot).
    # rotation_euler.y twists along the duct axis.
    bend_action = create_action(arm_obj, "bend_warning")

    # Keyframe schedule: (frame, pitch_scale_rad, twist_deg, mid_drop_z)
    # 0-15: anticipation creak & vibration (~1-2 deg jitter)
    # 15-70: progressive downward sag (-0.25m mid-span) + lateral twist (4-6 deg) + strain tremors
    # 70-120: severe buckling sag (-0.55m droop, 10-14 deg twist) right up to structural failure
    keyframes: list[tuple[int, float, float, float]] = [
        (0, 0.000, 0.0, 0.000),
        (5, -0.008, 1.4, -0.012),
        (10, 0.004, -1.6, 0.005),
        (15, -0.012, 1.8, -0.020),
        (28, -0.042, 3.2, -0.085),
        (36, -0.036, 2.5, -0.072),   # bracket strain tremor pulse
        (50, -0.082, 4.8, -0.175),
        (58, -0.076, 4.1, -0.162),   # bracket strain tremor pulse
        (70, -0.115, 5.8, -0.250),   # -0.25m mid-span sag, ~5.8 deg twist
        (86, -0.165, 8.2, -0.365),
        (98, -0.155, 7.6, -0.345),   # final bracket snap pulse
        (110, -0.220, 11.4, -0.490),
        (120, -0.250, 13.5, -0.550), # -0.55m severe buckling droop, 13.5 deg twist
    ]

    for frame, pitch_amp, twist_deg, mid_drop in keyframes:
        bpy.context.scene.frame_set(frame)
        twist_rad = math.radians(twist_deg)

        # Chain angles create a realistic buckled sag curve (down into mid-span, curling up slightly at far end)
        pitches = [
            pitch_amp * 0.85,
            pitch_amp * 0.65,
            -pitch_amp * 0.45,
            -pitch_amp * 0.70,
            -pitch_amp * 0.25,
        ]
        twists = [
            twist_rad * 0.25,
            twist_rad * 0.55,
            twist_rad * 1.00,
            -twist_rad * 0.35,
            -twist_rad * 0.20,
        ]
        # Subtle mid-span vertical drop reinforcement on Seg_2 so exact -0.25m / -0.55m droop reads clearly
        z_offsets = [0.0, 0.0, mid_drop * 0.25, 0.0, 0.0]

        for idx, bname in enumerate(bone_names):
            pb = pose_bones[bname]
            pb.location = (0.0, 0.0, z_offsets[idx])
            pb.rotation_euler = (pitches[idx], twists[idx], 0.0)
            pb.keyframe_insert(data_path="location", frame=frame)
            pb.keyframe_insert(data_path="rotation_euler", frame=frame)

    _set_bezier_handles(bend_action)
    push_action_to_nla(arm_obj, bend_action, track_name="bend_warning")

    # Reset pose and clear active action so NLA tracks export cleanly
    bpy.ops.pose.transforms_clear()
    arm_obj.animation_data.action = None
    bpy.ops.object.mode_set(mode="OBJECT")


def generate_breakable_vent(output_dir: Path) -> Path:
    """Build, rig, animate, and export breakable_vent.glb."""
    clean_scene()

    mat_galv = load_project_pbr(
        "weathered_galvanized_steel",
        "M_Vent_Galvanized",
        metallic_fallback=0.65,
        normal_strength=0.20,
    )
    mat_rust = load_project_pbr(
        "rusted_steel",
        "M_Vent_Rusted",
        metallic_fallback=0.45,
        normal_strength=0.20,
    )

    bm = bmesh.new()
    _build_duct_shell(bm, mat_idx=0)
    _build_flanges_and_brackets(bm)
    bevel_sharp_edges(bm, offset=0.003, angle_deg=35.0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    for f in bm.faces:
        f.smooth = False
    thresh = math.radians(38.0)
    for e in bm.edges:
        if len(e.link_faces) == 2 and e.calc_face_angle(0.0) <= thresh:
            e.smooth = True

    mesh_data = bpy.data.meshes.new("BreakableVentMesh")
    bm.to_mesh(mesh_data)
    bm.free()

    vent_obj = bpy.data.objects.new("BreakableVentMesh", mesh_data)
    bpy.context.collection.objects.link(vent_obj)
    vent_obj.data.materials.append(mat_galv)
    vent_obj.data.materials.append(mat_rust)
    apply_metric_box_uv(vent_obj, tiles_per_m=0.8)

    # 5-bone chain armature along the 10.34m length (Blender Y -> Godot Z)
    arm_obj = create_armature("VentArmature")
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="EDIT")

    half_len = VENT_LENGTH * 0.5
    seg_len = VENT_LENGTH / float(NUM_BONES)
    add_bone(arm_obj, "VentRoot", (0.0, -half_len, 0.0), (0.0, -half_len + 0.5, 0.0), use_deform=False)

    parent = "VentRoot"
    for i in range(NUM_BONES):
        y0 = -half_len + i * seg_len
        y1 = y0 + seg_len
        bname = f"Seg_{i}"
        add_bone(arm_obj, bname, (0.0, y0, 0.0), (0.0, y1, 0.0), parent_name=parent, use_deform=True)
        parent = bname

    bpy.ops.object.mode_set(mode="OBJECT")

    _assign_smooth_skin_weights(vent_obj, arm_obj)
    _create_animations(arm_obj)

    out_path = output_dir / "breakable_vent.glb"
    export_godot_glb(
        filepath=out_path,
        export_animations=True,
        apply_modifiers=False,  # Preserve Armature modifier for skinning
        save_blend=False,
    )
    return out_path


def main() -> None:
    try:
        sdk_root = Path(__file__).resolve().parent.parent.parent.parent
        out_dir = sdk_root / "assets" / "models" / "breakable_vent"
        generate_breakable_vent(out_dir)
    except Exception:
        import traceback

        traceback.print_exc()
        sys.exit(1)


if __name__ == "__main__":
    main()
