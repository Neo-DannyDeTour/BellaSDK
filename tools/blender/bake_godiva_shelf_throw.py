#!/usr/bin/env python3
"""Adds or replaces the 'shelf_throw' NLA clip on assets/models/godiva/godiva_rigged.glb.

Preserves all existing mesh, materials, armature, and mocap NLA tracks in godiva_rigged.glb,
bakes a 120-frame (2.00s @ 60 FPS) in-place one-shot 'shelf_throw' animation matching the
recorded reference video (high two-hand grab -> left windup -> explosive twist-fling down-right
-> follow-through -> upright recovery), and re-exports godiva_rigged.glb.

Usage:
    /snap/bin/blender --background --python tools/blender/bake_godiva_shelf_throw.py
"""

from __future__ import annotations

import sys
from pathlib import Path

_TOOL_DIR = Path(__file__).resolve().parent
if str(_TOOL_DIR) not in sys.path:
    sys.path.insert(0, str(_TOOL_DIR))

import bpy
from mathutils import Vector

from common.exporter import clean_scene, export_godot_glb
from retarget_godiva_mocap import _remove_existing_clip
from rig_godiva import (
    _get_rest_foot_info,
    _insert_all_bone_keys,
    _push_clip_zero_based,
    _reset_pose,
    _set_bone_euler_local,
    _solve_arm_target,
    _solve_planted_leg,
)

REPO_ROOT = Path(__file__).resolve().parents[2]
GODIVA_GLB = REPO_ROOT / "assets" / "models" / "godiva" / "godiva_rigged.glb"
CLIP_NAME = "shelf_throw"
TOTAL_FRAMES = 120


def _bake_shelf_throw_clip(arm_obj: bpy.types.Object) -> None:
    """Bakes high-grab twist-and-fling shelf throw (120 frames = 2.00s @ 60 FPS)."""
    _remove_existing_clip(arm_obj, CLIP_NAME)
    if not arm_obj.animation_data:
        arm_obj.animation_data_create()

    prev_mute = [tr.mute for tr in arm_obj.animation_data.nla_tracks]
    for tr in arm_obj.animation_data.nla_tracks:
        tr.mute = True

    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="POSE")
    action = bpy.data.actions.new(name=CLIP_NAME)
    arm_obj.animation_data.action = action

    l_rest, r_rest, l_dir, r_dir = _get_rest_foot_info(arm_obj)

    # Keyframes matched to VID_20261201_124450.mp4 (tightened to 2.00s @ 60 FPS):
    # (frame, hx, hz, hy, spx, yaw, roll, la_off, ra_off, lw, rw, l_ep, r_ep, l_hdir, r_hdir)
    keys = [
        # 0: Neutral walk-in approach
        (
            0, 0.00, -0.025, 0.00, 4.0, 0.0, 0.0,
            (0.00, 0.00, 0.00), (0.00, 0.00, 0.00),
            (0.21, -0.06, 0.78), (-0.21, -0.06, 0.78),
            (0.50, 0.75, -0.35), (-0.50, 0.75, -0.35),
            (-0.10, -0.30, -0.95), (0.10, -0.30, -0.95),
        ),
        # 14: Stepping in, raising arms to reach shelf
        (
            14, 0.03, -0.050, -0.01, 7.0, 10.0, 2.0,
            (0.04, -0.08, 0.00), (-0.04, 0.05, 0.00),
            (0.26, -0.26, 1.06), (-0.06, -0.28, 1.04),
            (0.65, 0.55, -0.45), (-0.30, 0.65, -0.55),
            (-0.20, -0.90, 0.35), (0.35, -0.88, 0.30),
        ),
        # 28: High two-hand grip on shelf (shoulder/neck height, right arm across)
        (
            28, 0.05, -0.070, -0.02, 9.0, 18.0, 4.0,
            (0.07, -0.10, 0.00), (-0.06, 0.06, 0.00),
            (0.30, -0.35, 1.32), (0.05, -0.37, 1.34),
            (0.72, 0.45, -0.35), (-0.22, 0.58, -0.40),
            (-0.25, -0.92, 0.28), (0.42, -0.88, 0.22),
        ),
        # 42: Anticipation windup — coiled left, knees loaded
        (
            42, 0.07, -0.100, 0.01, 11.0, 26.0, 6.0,
            (0.08, -0.10, 0.00), (-0.07, 0.07, 0.00),
            (0.32, -0.36, 1.36), (0.08, -0.38, 1.38),
            (0.74, 0.42, -0.30), (-0.18, 0.56, -0.35),
            (-0.25, -0.92, 0.28), (0.45, -0.86, 0.22),
        ),
        # 56: Heave initiation — hips lead twist right, pulling shelf across
        (
            56, -0.04, -0.125, -0.03, 20.0, -14.0, -6.0,
            (0.07, -0.08, 0.00), (-0.09, 0.03, 0.00),
            (0.08, -0.44, 1.20), (-0.20, -0.40, 1.18),
            (0.42, 0.65, -0.48), (-0.62, 0.52, -0.45),
            (-0.45, -0.85, -0.25), (-0.30, -0.88, -0.35),
        ),
        # 70: Explosive throw release — deep right twist + downward fling
        (
            70, -0.11, -0.145, -0.06, 34.0, -52.0, -14.0,
            (0.06, -0.06, 0.00), (-0.12, -0.04, 0.00),
            (-0.18, -0.42, 0.88), (-0.42, -0.34, 0.82),
            (0.22, 0.72, -0.45), (-0.65, 0.55, -0.35),
            (-0.55, -0.62, -0.55), (-0.52, -0.58, -0.62),
        ),
        # 84: Follow-through settle — slight overshoot low-right
        (
            84, -0.12, -0.160, -0.06, 38.0, -58.0, -15.0,
            (0.06, -0.06, 0.00), (-0.12, -0.04, 0.00),
            (-0.20, -0.38, 0.74), (-0.44, -0.28, 0.70),
            (0.20, 0.72, -0.42), (-0.66, 0.54, -0.34),
            (-0.52, -0.55, -0.65), (-0.48, -0.50, -0.72),
        ),
        # 102: Recovery — rising and un-twisting back toward forward walk
        (
            102, -0.03, -0.065, -0.02, 12.0, -14.0, -3.0,
            (0.02, -0.03, 0.00), (-0.04, -0.01, 0.00),
            (0.14, -0.16, 0.80), (-0.26, -0.14, 0.78),
            (0.46, 0.72, -0.40), (-0.54, 0.70, -0.38),
            (-0.15, -0.35, -0.92), (0.05, -0.32, -0.94),
        ),
        # 120: Neutral upright end matching frame 0
        (
            120, 0.00, -0.025, 0.00, 4.0, 0.0, 0.0,
            (0.00, 0.00, 0.00), (0.00, 0.00, 0.00),
            (0.21, -0.06, 0.78), (-0.21, -0.06, 0.78),
            (0.50, 0.75, -0.35), (-0.50, 0.75, -0.35),
            (-0.10, -0.30, -0.95), (0.10, -0.30, -0.95),
        ),
    ]

    for (
        frame, hx, hz, hy, spx, yaw, roll,
        la_off, ra_off, lw, rw, lep, rep, l_hdir, r_hdir,
    ) in keys:
        bpy.context.scene.frame_set(frame)
        _reset_pose(arm_obj)
        hips = arm_obj.pose.bones["Hips"]
        hips.location = Vector((hx, hz, hy))
        _set_bone_euler_local(arm_obj, "Hips", spx * 0.30, yaw * 0.32, roll * 0.45)
        _set_bone_euler_local(arm_obj, "Spine", spx * 0.35, yaw * 0.34, roll * 0.30)
        _set_bone_euler_local(arm_obj, "Chest", spx * 0.25, yaw * 0.24, roll * 0.18)
        _set_bone_euler_local(arm_obj, "UpperChest", spx * 0.10, yaw * 0.10, roll * 0.07)
        # Keep gaze stabilized forward toward player during twist
        _set_bone_euler_local(arm_obj, "Neck", -spx * 0.42, -yaw * 0.36, -roll * 0.25)
        _set_bone_euler_local(arm_obj, "Head", -spx * 0.48, -yaw * 0.48, -roll * 0.30)
        _set_bone_euler_local(arm_obj, "LeftShoulder", 0.0, 8.0, -3.0)
        _set_bone_euler_local(arm_obj, "RightShoulder", 0.0, -8.0, 3.0)
        bpy.context.view_layer.update()

        _solve_planted_leg(
            arm_obj, "Left", l_rest + Vector(la_off), Vector((0.24, -1.0, 0.20)), l_dir
        )
        _solve_planted_leg(
            arm_obj, "Right", r_rest + Vector(ra_off), Vector((-0.24, -1.0, 0.20)), r_dir
        )
        _solve_arm_target(arm_obj, "Left", Vector(lw), Vector(lep), Vector(l_hdir))
        _solve_arm_target(arm_obj, "Right", Vector(rw), Vector(rep), Vector(r_hdir))
        _insert_all_bone_keys(arm_obj, frame)

    _push_clip_zero_based(arm_obj, action, total_frames=TOTAL_FRAMES, is_loop=False)
    for tr, was_muted in zip(arm_obj.animation_data.nla_tracks, prev_mute):
        tr.mute = was_muted

    _reset_pose(arm_obj)
    bpy.ops.object.mode_set(mode="OBJECT")
    print(f"[Godiva] Baked '{CLIP_NAME}' NLA clip ({TOTAL_FRAMES} frames = 2.000s @ 60 FPS)")


def main() -> None:
    if not GODIVA_GLB.is_file():
        raise FileNotFoundError(f"Missing rigged Godiva GLB: {GODIVA_GLB}")

    clean_scene()
    bpy.context.scene.render.fps = 60
    bpy.ops.import_scene.gltf(filepath=str(GODIVA_GLB))
    bpy.context.view_layer.update()

    arm_obj = next((o for o in bpy.data.objects if o.type == "ARMATURE"), None)
    if arm_obj is None:
        raise RuntimeError("No armature found in godiva_rigged.glb")

    _bake_shelf_throw_clip(arm_obj)

    export_godot_glb(
        filepath=str(GODIVA_GLB),
        export_animations=True,
    )
    print(f"[Godiva] Exported updated GLB with '{CLIP_NAME}': {GODIVA_GLB}")


if __name__ == "__main__":
    main()
