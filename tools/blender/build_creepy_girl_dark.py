#!/usr/bin/env python3
"""Builder & SkeletonProfileHumanoid rigger for creepy_girl_dark (1.25m shadow child).

Matches Pic 3 / spook_creepy_girl.png:
- 1.25m barefoot child (~8-10 yrs) wearing oversized t-shirt & knee-length shorts.
- Pitch-black matte-void surfaces + recessed matte black hair core + layered
  alpha-hash wispy shaggy hair cards (CULL_DISABLED, ALPHA_HASH, NO clay hair blob).
- Separate glowing crimson eye mesh (`CreepyGirlDark_Eyes`, #FF1818 emissive).
- 27-bone SkeletonProfileHumanoid rig, max-4 skin weights, 60 FPS NLA clips:
  `idle` (loop, N-1), `walk` (in-place loop, N-1), `psychic_push` (one-shot Bezier).
- Writes Godot 4 materials (`shadow_entity.gdshader`) and `asset_manifest.json`.
"""

from __future__ import annotations

import json
import math
import sys
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

_TOOL_DIR = Path(__file__).resolve().parent
if str(_TOOL_DIR) not in sys.path:
    sys.path.insert(0, str(_TOOL_DIR))

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector
from mathutils.bvhtree import BVHTree

from bl_ext.blender_org.mpfb.services.assetservice import AssetService
from bl_ext.blender_org.mpfb.services.humanservice import HumanService
from bl_ext.blender_org.mpfb.services.targetservice import TargetService
from common.armature import add_bone, create_action, create_armature, push_action_to_nla
from common.exporter import clean_scene, export_godot_glb

SDK_ROOT = Path(__file__).resolve().parents[2]
MODEL_DIR = SDK_ROOT / "assets" / "models" / "creepy_girl_dark"
TARGET_GLB = MODEL_DIR / "creepy_girl_dark.glb"

TARGET_HEIGHT_M: float = 1.25
FPS: int = 60
EXCLUDED_AUTO_KEY_BONES = {"Root", "LeftEye", "RightEye", "Jaw", "Tongue_01", "Tongue_02"}


def _smoothstep(edge0: float, edge1: float, x: float) -> float:
    if abs(edge1 - edge0) < 1e-8:
        return 0.0
    t = max(0.0, min(1.0, (x - edge0) / (edge1 - edge0)))
    return t * t * (3.0 - 2.0 * t)


def _save_image(path: Path, arr: np.ndarray) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    h, w, c = arr.shape
    rgba = np.ones((h, w, 4), dtype=np.float32)
    rgba[:, :, :c] = np.clip(arr, 0.0, 1.0)
    rgba = np.flipud(rgba)
    img = bpy.data.images.new(path.stem, width=w, height=h, alpha=(c == 4), float_buffer=False)
    img.pixels.foreach_set(rgba.ravel())
    img.filepath_raw = str(path)
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)


def _pt_seg_dist(p: Vector, a: Vector, b: Vector) -> Tuple[float, float]:
    ab = b - a
    l2 = ab.length_squared
    if l2 < 1e-10:
        return (p - a).length, 0.0
    t = max(0.0, min(1.0, (p - a).dot(ab) / l2))
    return (p - (a + ab * t)).length, t


# ---------------------------------------------------------------------------
# Stage 1: Child Base Body + Oversized T-Shirt & Knee-Length Shorts
# ---------------------------------------------------------------------------

def _create_child_base() -> Tuple[bpy.types.Object, bpy.types.Object]:
    macro = TargetService.get_default_macro_info_dict()
    macro.update(
        {
            "gender": 0.0,
            "age": 0.0,
            "muscle": 0.16,
            "weight": 0.34,
            "proportions": 0.40,
            "height": 0.30,
            "cupsize": 0.0,
            "firmness": 0.5,
            "race": {"asian": 0.0, "caucasian": 1.0, "african": 0.0},
        }
    )
    body = HumanService.create_human(
        mask_helpers=True,
        detailed_helpers=False,
        extra_vertex_groups=True,
        feet_on_ground=True,
        scale=0.1,
        macro_detail_dict=macro,
    )
    eye_path = AssetService.find_asset_absolute_path("high-poly/high-poly.mhclo", "eyes")
    if not eye_path:
        raise RuntimeError("Missing MPFB2 high-poly eyes asset.")
    eyes = HumanService.add_mhclo_asset(eye_path, body, asset_type="Eyes", subdiv_levels=0)

    deps = bpy.context.evaluated_depsgraph_get()
    for obj in (body, eyes):
        eval_obj = obj.evaluated_get(deps)
        mesh = bpy.data.meshes.new_from_object(eval_obj)
        old = obj.data
        obj.modifiers.clear()
        obj.shape_key_clear()
        obj.parent = None
        obj.matrix_world = Matrix.Identity(4)
        obj.data = mesh
        bpy.data.meshes.remove(old)
        obj.data.update()

    # Scale to child height 1.25m, center X/Y, feet on Z=0
    verts = [v.co for v in body.data.vertices]
    min_z, max_z = min(c.z for c in verts), max(c.z for c in verts)
    cur_h = max(max_z - min_z, 1e-4)
    scale_f = TARGET_HEIGHT_M / cur_h
    mid_x = 0.5 * (min(c.x for c in verts) + max(c.x for c in verts))
    pelvis_ys = [
        c.y for c in verts
        if abs(c.x) < 0.08 and (min_z + 0.44 * cur_h) <= c.z <= (min_z + 0.54 * cur_h)
    ]
    mid_y = sum(pelvis_ys) / len(pelvis_ys) if pelvis_ys else 0.0

    for obj in (body, eyes):
        for v in obj.data.vertices:
            v.co.x = (v.co.x - mid_x) * scale_f
            v.co.y = (v.co.y - mid_y) * scale_f
            v.co.z = (v.co.z - min_z) * scale_f
        obj.data.update()

    # Slight child-proportion head enlargement (+7% around neck pivot)
    neck_z = 0.99
    for obj in (body, eyes):
        for v in obj.data.vertices:
            if v.co.z > neck_z:
                t_head = _smoothstep(neck_z, 1.05, v.co.z)
                rel = v.co - Vector((0.0, 0.0, neck_z))
                v.co = Vector((0.0, 0.0, neck_z)) + rel * (1.0 + 0.07 * t_head)
        obj.data.update()

    # Re-normalize exact 1.25m height after child head adjustment
    verts = [v.co for v in body.data.vertices]
    min_z, max_z = min(c.z for c in verts), max(c.z for c in verts)
    scale_2 = TARGET_HEIGHT_M / max(max_z - min_z, 1e-4)
    for obj in (body, eyes):
        for v in obj.data.vertices:
            v.co.x *= scale_2
            v.co.y *= scale_2
            v.co.z = (v.co.z - min_z) * scale_2
        obj.data.update()

    return body, eyes


def _measure_child_landmarks(body: bpy.types.Object, eyes: bpy.types.Object) -> Dict[str, Vector]:
    verts = [v.co.copy() for v in body.data.vertices]
    min_z = min(v.z for v in verts)
    max_z = max(v.z for v in verts)

    def _avg(pts: List[Vector], fallback: Vector) -> Vector:
        return (sum(pts, Vector((0.0, 0.0, 0.0))) / float(len(pts))) if pts else fallback

    l_eye_pts = [v.co for v in eyes.data.vertices if v.co.x >= 0.0]
    r_eye_pts = [v.co for v in eyes.data.vertices if v.co.x < 0.0]
    l_eye = _avg(l_eye_pts, Vector((0.024, -0.075, 1.135)))
    r_eye = _avg(r_eye_pts, Vector((-0.024, -0.075, 1.135)))
    eye_x = 0.5 * (abs(l_eye.x) + abs(r_eye.x))
    eye_y = 0.5 * (l_eye.y + r_eye.y)
    eye_z = 0.5 * (l_eye.z + r_eye.z)
    l_eye = Vector((eye_x, eye_y, eye_z))
    r_eye = Vector((-eye_x, eye_y, eye_z))

    head_pts = [v for v in verts if v.z > eye_z - 0.10]
    ear_pts = [v.y for v in head_pts if abs(v.x) > 0.055]
    ear_y = sum(ear_pts) / max(1, len(ear_pts))
    chin_pts = [v for v in verts if abs(v.x) < 0.015 and eye_z - 0.095 < v.z < eye_z - 0.045 and v.y < ear_y]
    chin = min(chin_pts, key=lambda v: v.z) if chin_pts else Vector((0.0, ear_y - 0.06, eye_z - 0.070))

    torso_pts = [v for v in verts if abs(v.x) < 0.06 and 0.65 <= v.z <= 0.96]
    torso_y = sum(v.y for v in torso_pts) / max(1, len(torso_pts))

    # Accurate arm joint measurement on MPFB2 child mesh
    sh_pts = [v for v in verts if 0.115 < v.x < 0.145 and 0.91 < v.z < 0.99]
    sh_tail = _avg(sh_pts, Vector((0.128, torso_y + 0.015, 0.945)))
    sh_head = Vector((0.036, sh_tail.y + 0.005, sh_tail.z + 0.012))

    el_pts = [v for v in verts if 0.215 < v.x < 0.242 and 0.68 < v.z < 0.86]
    el_pt = _avg(el_pts, Vector((0.228, 0.022, 0.760)))

    wr_pts = [v for v in verts if 0.305 < v.x < 0.328 and 0.56 < v.z < 0.72]
    wr_pt = _avg(wr_pts, Vector((0.316, -0.138, 0.648)))

    vg_fn = body.vertex_groups.get("fingernails")
    fn_pts: List[Vector] = []
    if vg_fn:
        fn_pts = [
            v.co.copy() for v in body.data.vertices
            if v.co.x > 0.0 and any(g.group == vg_fn.index and g.weight > 0.3 for g in v.groups)
        ]
    hd_tip = _avg(fn_pts, Vector((0.382, -0.185, 0.580)))

    # Accurate leg joint measurement on MPFB2 child mesh
    knee_pts = [v for v in verts if v.x > 0.02 and 0.32 < v.z < 0.37]
    l_knee = _avg(knee_pts, Vector((0.088, torso_y - 0.015, 0.345)))

    ank_pts = [v for v in verts if v.x > 0.02 and 0.055 < v.z < 0.085]
    l_ank = _avg(ank_pts, Vector((0.115, torso_y + 0.008, 0.068)))
    l_hip = Vector((0.072, torso_y - 0.005, 0.625))

    foot_pts = [v for v in verts if v.x > 0.02 and v.z < 0.045]
    toe_y = min((v.y for v in foot_pts), default=l_ank.y - 0.115)
    l_ball = Vector((l_ank.x, l_ank.y - 0.065, 0.018))
    l_toe = Vector((l_ank.x, toe_y + 0.012, 0.014))

    return {
        "min_z": Vector((0.0, 0.0, min_z)),
        "max_z": Vector((0.0, 0.0, max_z)),
        "left_eye": l_eye,
        "right_eye": r_eye,
        "ear_y": Vector((0.0, ear_y, eye_z - 0.010)),
        "chin": chin,
        "torso_y": Vector((0.0, torso_y, 0.80)),
        "sh_head": sh_head,
        "sh_l": sh_tail,
        "el_l": el_pt,
        "wr_l": wr_pt,
        "hand_l": hd_tip,
        "l_hip": l_hip,
        "l_knee": l_knee,
        "l_ank": l_ank,
        "l_ball": l_ball,
        "l_toe": l_toe,
    }


def _build_lofted_tube(
    bm: bmesh.types.BMesh,
    rings: List[List[Vector]],
    uv_layer: bmesh.types.BMLayerItem,
    close_cap: bool = False,
) -> None:
    ring_verts: List[List[bmesh.types.BMVert]] = []
    for pts in rings:
        ring_verts.append([bm.verts.new(p) for p in pts])
    n_rings = len(ring_verts)
    n_seg = len(ring_verts[0])
    for ri in range(n_rings - 1):
        v0 = float(ri) / max(1, n_rings - 1)
        v1 = float(ri + 1) / max(1, n_rings - 1)
        for si in range(n_seg):
            sn = (si + 1) % n_seg
            u0 = float(si) / float(n_seg)
            u1 = float(si + 1) / float(n_seg)
            f = bm.faces.new(
                (ring_verts[ri][si], ring_verts[ri][sn], ring_verts[ri + 1][sn], ring_verts[ri + 1][si])
            )
            f.smooth = True
            for loop, uv in zip(f.loops, ((u0, v0), (u1, v0), (u1, v1), (u0, v1))):
                loop[uv_layer].uv = uv
    if close_cap and ring_verts:
        for cap in (ring_verts[0], list(reversed(ring_verts[-1]))):
            try:
                f = bm.faces.new(cap)
                f.smooth = True
            except ValueError:
                pass


def _build_oversized_garments(body: bpy.types.Object, lm: Dict[str, Vector]) -> bpy.types.Object:
    """Build oversized t-shirt + relaxed short sleeves + knee-length shorts matching Pic 3 silhouette."""
    torso_y = lm["torso_y"].y
    sh_l = lm["sh_l"]
    el_l = lm["el_l"]
    arm_dir = (el_l - sh_l).normalized()
    l_knee = lm["l_knee"]

    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()
    n_seg = 28

    def _tag_new_faces(start_idx: int, tag_name: str, tags: Dict[str, List[int]]) -> None:
        bm.faces.ensure_lookup_table()
        bm.faces.index_update()
        idxs = [f.index for f in bm.faces[start_idx:]]
        tags.setdefault(tag_name, []).extend(idxs)

    part_faces: Dict[str, List[int]] = {}

    # 1. Oversized boxy t-shirt torso (sloped crew-neck shoulders -> loose mid-thigh hem z=0.59)
    sh_z_top = sh_l.z + 0.032
    tshirt_levels = [
        (sh_z_top + 0.022, 0.056, 0.052, torso_y - 0.002, 0.000),  # inner collar rim
        (sh_z_top + 0.015, 0.068, 0.062, torso_y - 0.004, 0.001),  # crew neck outer
        (sh_l.z + 0.008, 0.122, 0.078, torso_y - 0.002, 0.001),    # sloped dropped shoulder
        (sh_l.z - 0.045, 0.130, 0.088, torso_y - 0.002, 0.003),    # chest
        (0.800, 0.128, 0.088, torso_y - 0.001, 0.004),             # waist drape
        (0.700, 0.136, 0.094, torso_y - 0.002, 0.005),             # hip flare
        (0.598, 0.146, 0.102, torso_y - 0.002, 0.006),             # oversized hem outer
        (0.590, 0.142, 0.098, torso_y - 0.002, 0.005),             # hem thickness lip
        (0.606, 0.132, 0.090, torso_y - 0.002, 0.002),             # inner hem tuck
    ]
    rings: List[List[Vector]] = []
    for z, rx, ry, cy, amp in tshirt_levels:
        ring: List[Vector] = []
        for si in range(n_seg):
            ang = (si / float(n_seg)) * math.tau
            fold = amp * (math.sin(ang * 5.0 + z * 12.0) + 0.5 * math.cos(ang * 3.0 - z * 8.0))
            px = (rx + fold) * math.cos(ang)
            py = cy + (ry + fold * 0.8) * math.sin(ang)
            pz = z + (0.005 * math.sin(ang * 4.0) if z < 0.62 else 0.0)
            ring.append(Vector((px, py, pz)))
        rings.append(ring)
    f0 = len(bm.faces)
    _build_lofted_tube(bm, rings, uv_layer)
    _tag_new_faces(f0, "part_torso", part_faces)

    # 2. Relaxed dropped short sleeves sloping smoothly from shoulder slope toward elbow
    arm_len = (el_l - sh_l).length
    sleeve_len = arm_len * 0.74
    for sign, tag in ((1.0, "part_sleeve_l"), (-1.0, "part_sleeve_r")):
        s_root = Vector((sign * (sh_l.x - 0.022), sh_l.y, sh_l.z - 0.018))
        s_dir = Vector((arm_dir.x * sign, arm_dir.y, arm_dir.z)).normalized()
        up_ref = Vector((0.0, 1.0, 0.0))
        lat_a = s_dir.cross(up_ref).normalized()
        lat_b = lat_a.cross(s_dir).normalized()
        sl_specs = [
            (-0.024, 0.032, 0.032, 0.000),              # tucked seamlessly inside shoulder slope
            (0.018, 0.048, 0.046, 0.001),
            (0.50 * sleeve_len, 0.056, 0.050, 0.002),
            (sleeve_len, 0.062, 0.055, 0.003),          # relaxed short sleeve cuff
            (sleeve_len + 0.004, 0.058, 0.052, 0.002),  # cuff edge
            (sleeve_len - 0.016, 0.046, 0.042, 0.001),  # inner cuff return
        ]
        sl_rings: List[List[Vector]] = []
        n_sl = 20
        for dist_along, ra, rb, f_amp in sl_specs:
            c = s_root + s_dir * dist_along
            ring = []
            for si in range(n_sl):
                ang = (si / float(n_sl)) * math.tau
                fold = f_amp * math.sin(ang * 4.0 + dist_along * 15.0)
                pt = c + lat_a * ((ra + fold) * math.cos(ang)) + lat_b * ((rb + fold) * math.sin(ang))
                ring.append(pt)
            sl_rings.append(ring)
        f0 = len(bm.faces)
        _build_lofted_tube(bm, sl_rings, uv_layer)
        _tag_new_faces(f0, tag, part_faces)

    # 3. Loose knee-length shorts (waist tucked under t-shirt + 2 wide leg tubes down to z=0.335m)
    hip_rings: List[List[Vector]] = []
    for z, rx, ry in (
        (0.68, 0.124, 0.088),
        (0.58, 0.134, 0.092),
        (0.49, 0.140, 0.095),
    ):
        ring = []
        for si in range(n_seg):
            ang = (si / float(n_seg)) * math.tau
            ring.append(Vector((rx * math.cos(ang), torso_y + ry * math.sin(ang), z)))
        hip_rings.append(ring)
    f0 = len(bm.faces)
    _build_lofted_tube(bm, hip_rings, uv_layer)
    _tag_new_faces(f0, "part_torso", part_faces)

    n_leg = 22
    for sign, tag in ((1.0, "part_shorts_l"), (-1.0, "part_shorts_r")):
        leg_x = sign * l_knee.x
        leg_y = l_knee.y
        leg_specs = [
            (0.60, sign * 0.062, 0.078, 0.085, 0.001),  # inside pelvis/t-shirt
            (0.50, sign * 0.072, 0.080, 0.086, 0.003),  # upper thigh wide shorts
            (0.40, leg_x, 0.076, 0.080, 0.004),         # mid-thigh
            (0.335, leg_x, 0.074, 0.078, 0.005),        # knee-length cuff outer
            (0.330, leg_x, 0.070, 0.074, 0.004),        # cuff lip
            (0.348, leg_x, 0.058, 0.062, 0.001),        # inner cuff tuck
        ]
        l_rings: List[List[Vector]] = []
        for z, cx, rx, ry, f_amp in leg_specs:
            ring = []
            for si in range(n_leg):
                ang = (si / float(n_leg)) * math.tau
                fold = f_amp * math.sin(ang * 4.0 + z * 18.0)
                ring.append(Vector((cx + (rx + fold) * math.cos(ang), leg_y + (ry + fold) * math.sin(ang), z)))
            l_rings.append(ring)
        f0 = len(bm.faces)
        _build_lofted_tube(bm, l_rings, uv_layer)
        _tag_new_faces(f0, tag, part_faces)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    garment_mesh = bpy.data.meshes.new("CreepyGirlDark_Garments")
    bm.to_mesh(garment_mesh)
    bm.free()
    garment_mesh.update()
    garment_obj = bpy.data.objects.new("CreepyGirlDark_Garments", garment_mesh)
    bpy.context.collection.objects.link(garment_obj)

    for tag, f_idxs in part_faces.items():
        vg = garment_obj.vertex_groups.new(name=tag)
        v_idxs = set()
        for fi in f_idxs:
            if fi < len(garment_mesh.polygons):
                v_idxs.update(garment_mesh.polygons[fi].vertices)
        if v_idxs:
            vg.add(list(v_idxs), 1.0, "REPLACE")
    return garment_obj


def _merge_body_and_garments(
    body: bpy.types.Object,
    garments: bpy.types.Object,
    lm: Dict[str, Vector],
) -> bpy.types.Object:
    """Trim completely hidden interior body faces under clothes and join into CreepyGirlDark_Body."""
    sh_l = lm["sh_l"]
    el_l = lm["el_l"]
    arm_dir = (el_l - sh_l).normalized()
    sleeve_len = (el_l - sh_l).length * 0.78

    bm = bmesh.new()
    bm.from_mesh(body.data)
    del_faces = []
    for f in bm.faces:
        c = f.calc_center_median()
        if c.z > sh_l.z + 0.015:
            continue
        if c.z < 0.365:
            continue
        if abs(c.x) > sh_l.x + 0.010 and c.z > 0.45:
            d_along = (Vector((abs(c.x), c.y, c.z)) - sh_l).dot(arm_dir)
            if d_along > sleeve_len - 0.025:
                continue
        del_faces.append(f)

    bmesh.ops.delete(bm, geom=del_faces, context="FACES")
    loose = [v for v in bm.verts if not v.link_faces]
    if loose:
        bmesh.ops.delete(bm, geom=loose, context="VERTS")
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(body.data)
    bm.free()
    body.data.update()

    # Join garments onto body
    bpy.ops.object.select_all(action="DESELECT")
    body.select_set(True)
    garments.select_set(True)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.join()

    body.name = "CreepyGirlDark_Body"
    body.data.name = "CreepyGirlDark_Body"
    for p in body.data.polygons:
        p.use_smooth = True
    body.data.update()
    return body


# ---------------------------------------------------------------------------
# Stage 2: Recessed Hair Root Core + Alpha-Hash Shaggy Hair Cards + Crimson Eyes
# ---------------------------------------------------------------------------

def _generate_dark_hair_card_texture(tex_size: int = 1024) -> Path:
    alb_p = MODEL_DIR / "creepy_girl_dark_hair_cards_albedo.png"
    yy, xx = np.mgrid[0:tex_size, 0:tex_size].astype(np.float32) / float(tex_size)
    rng = np.random.default_rng(707)
    alpha = np.zeros((tex_size, tex_size), dtype=np.float32)
    n_clumps = 6
    for ci in range(n_clumps):
        u0 = ci / float(n_clumps)
        u1 = (ci + 1) / float(n_clumps)
        uc = 0.5 * (u0 + u1)
        half_w = 0.46 / float(n_clumps)
        ix0 = max(0, int(u0 * tex_size))
        ix1 = min(tex_size, int(u1 * tex_size) + 1)
        x_sl = xx[:, ix0:ix1]
        y_sl = yy[:, ix0:ix1]
        # Tapered spiky/shaggy strand clumps matching Pic 3 jagged tips
        n_strands = 46 if ci < 4 else 24
        for _ in range(n_strands):
            s_off = float(rng.uniform(-0.85, 0.85)) * half_w
            s_amp = float(rng.uniform(0.05, 0.18)) * half_w
            s_freq = float(rng.uniform(1.0, 2.2)) * math.pi
            s_phase = float(rng.uniform(0.0, math.tau))
            s_len = float(rng.uniform(0.65, 0.99))
            s_start = float(rng.uniform(0.0, 0.08))
            s_width = float(rng.uniform(0.0014, 0.0030))
            # Converge tips slightly into jagged spikes
            taper_x = 1.0 - 0.65 * (y_sl ** 1.2)
            u_center = uc + s_off * taper_x + s_amp * np.sin(y_sl * s_freq + s_phase) * y_sl
            du = np.abs(x_sl - u_center)
            w_cur = s_width * (1.0 - 0.70 * np.clip(y_sl / max(s_len, 0.1), 0.0, 1.0))
            strand_prof = np.exp(-0.5 * (du / np.maximum(w_cur, 1e-4)) ** 2)
            fade_root = np.clip((y_sl - s_start) / 0.05, 0.0, 1.0)
            fade_tip = np.clip((s_len - y_sl) / 0.16, 0.0, 1.0)
            alpha[:, ix0:ix1] = np.maximum(alpha[:, ix0:ix1], strand_prof * fade_root * fade_tip)

    alpha_clean = np.clip((alpha - 0.16) / 0.42, 0.0, 1.0) ** 0.72
    rgba = np.zeros((tex_size, tex_size, 4), dtype=np.float32)
    rgba[:, :, 0] = 0.008
    rgba[:, :, 1] = 0.008
    rgba[:, :, 2] = 0.010
    rgba[:, :, 3] = alpha_clean
    _save_image(alb_p, rgba)
    return alb_p


def _make_void_material(name: str) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Base Color"].default_value = (0.008, 0.008, 0.010, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.98
    bsdf.inputs["Metallic"].default_value = 0.0
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.02
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def _make_dark_hair_cards_material(alb_p: Path) -> bpy.types.Material:
    mat = bpy.data.materials.new(name="M_CreepyGirlDark_HairCards")
    mat.use_nodes = True
    mat.use_backface_culling = False
    if hasattr(mat, "blend_method"):
        mat.blend_method = "HASHED"
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = 0.98
    bsdf.inputs["Metallic"].default_value = 0.0
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.02
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    tex = nt.nodes.new("ShaderNodeTexImage")
    img = bpy.data.images.load(str(alb_p), check_existing=True)
    img.colorspace_settings.name = "sRGB"
    tex.image = img
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
    return mat


def _build_shaggy_hair(
    body_obj: bpy.types.Object,
    lm: Dict[str, Vector],
    void_mat: bpy.types.Material,
) -> Tuple[bpy.types.Object, bpy.types.Object]:
    """Build recessed matte-black root core + layered alpha-hash wispy shaggy hair cards."""
    deps = bpy.context.evaluated_depsgraph_get()
    body_bvh = BVHTree.FromObject(body_obj, deps)
    ear_y = lm["ear_y"].y
    eye_z = lm["left_eye"].z
    head_center = Vector((0.0, ear_y + 0.008, eye_z + 0.015))

    # 1. Recessed matte-black root core (skull cap hugging upper/back cranium, zero clay silhouette!)
    bm_core = bmesh.new()
    bmesh.ops.create_icosphere(bm_core, subdivisions=3, radius=0.088)
    for v in bm_core.verts:
        # Stretch into skull shape, recessed -7mm inside outer hair volume
        p = Vector((v.co.x * 0.92, v.co.y * 1.06, v.co.z * 1.02)) + head_center
        # Keep face front clear around eyes/nose/mouth
        if p.y < ear_y - 0.015 and p.z < eye_z + 0.030 and abs(p.x) < 0.068:
            p.y = ear_y - 0.012
        loc, nrm, _, _ = body_bvh.find_nearest(p)
        if loc is not None and nrm is not None:
            # Hug head scalp closely (+2mm outside skull, recessed well beneath hair cards)
            if (p - loc).dot(nrm) < 0.002:
                p = loc + nrm.normalized() * 0.002
        v.co = p
    del_f = [f for f in bm_core.faces if f.calc_center_median().z < eye_z - 0.075]
    if del_f:
        bmesh.ops.delete(bm_core, geom=del_f, context="FACES")
    loose = [v for v in bm_core.verts if not v.link_faces]
    if loose:
        bmesh.ops.delete(bm_core, geom=loose, context="VERTS")
    bmesh.ops.recalc_face_normals(bm_core, faces=bm_core.faces)
    for f in bm_core.faces:
        f.smooth = True

    core_mesh = bpy.data.meshes.new("CreepyGirlDark_Hair")
    bm_core.to_mesh(core_mesh)
    bm_core.free()
    core_mesh.update()
    core_obj = bpy.data.objects.new("CreepyGirlDark_Hair", core_mesh)
    bpy.context.collection.objects.link(core_obj)
    core_obj.data.materials.append(void_mat)

    # 2. Generate alpha-hash wispy hair card texture
    hc_alb = _generate_dark_hair_card_texture(1024)
    hc_mat = _make_dark_hair_cards_material(hc_alb)

    # 3. Layered shaggy spiky cards matching Pic 3 silhouette
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()
    rng = np.random.default_rng(808)

    def _add_card(
        pts: List[Vector],
        norms: List[Vector],
        w_root: float,
        w_tip: float,
        clump_idx: int,
    ) -> None:
        u0 = clump_idx / 6.0
        u1 = (clump_idx + 1) / 6.0
        n_seg = len(pts) - 1
        if n_seg < 1:
            return
        rows: List[Tuple[bmesh.types.BMVert, bmesh.types.BMVert, bmesh.types.BMVert]] = []
        for i, (pt, nrm) in enumerate(zip(pts, norms)):
            t = float(i) / float(n_seg)
            tang = (pts[i + 1] - pt) if i < n_seg else (pt - pts[i - 1])
            if tang.length < 1e-6:
                tang = Vector((0.0, 0.0, -1.0))
            tang.normalize()
            side_v = tang.cross(nrm)
            if side_v.length < 1e-5:
                side_v = Vector((1.0, 0.0, 0.0))
            side_v.normalize()
            hw = 0.5 * (w_root * (1.0 - t) + w_tip * t)
            camber = hw * 0.20
            vl = bm.verts.new(pt - side_v * hw - nrm * camber)
            vm = bm.verts.new(pt + nrm * (camber * 0.4))
            vr = bm.verts.new(pt + side_v * hw - nrm * camber)
            rows.append((vl, vm, vr))

        for i in range(n_seg):
            v0 = 1.0 - (float(i) / float(n_seg))
            v1 = 1.0 - (float(i + 1) / float(n_seg))
            um = 0.5 * (u0 + u1)
            for qv, quv in (
                ((rows[i][0], rows[i][1], rows[i + 1][1], rows[i + 1][0]), ((u0, v0), (um, v0), (um, v1), (u0, v1))),
                ((rows[i][1], rows[i][2], rows[i + 1][2], rows[i + 1][1]), ((um, v0), (u1, v0), (u1, v1), (um, v1))),
            ):
                try:
                    f = bm.faces.new(qv)
                    f.smooth = True
                    for loop, uv in zip(f.loops, quv):
                        loop[uv_layer].uv = uv
                except ValueError:
                    pass

    # A. Crown -> shaggy sides & back bob (240 radial cascading + spiky outward wisps)
    crown_top = Vector((0.0, ear_y + 0.012, eye_z + 0.095))
    for k in range(240):
        az = (k / 240.0) * math.tau + float(rng.uniform(-0.04, 0.04))
        layer = k % 3  # 0=inner dense, 1=mid volume, 2=outer jagged wispy flare
        clump = (4 + (k % 2)) if layer == 2 else (k % 4)
        # Front face bangs are handled separately so keep front-center azimuths shorter/higher
        is_front = math.cos(az) > 0.68  # -Y is cos=1 when using dir (sin, -cos)
        n_steps = 5
        pts_c: List[Vector] = []
        nrms_c: List[Vector] = []

        r_start = float(rng.uniform(0.008, 0.032))
        radial_dir = Vector((math.sin(az), -math.cos(az), 0.0))
        start_p = crown_top + radial_dir * r_start + Vector((0.0, 0.0, -0.008 * r_start * 10.0))
        card_len = float(rng.uniform(0.085, 0.125)) if is_front else float(rng.uniform(0.165, 0.225))
        if layer == 2:
            card_len *= 1.08

        for si in range(n_steps):
            ts = float(si) / float(n_steps - 1)
            # Curve down around skull, then kick outward/inward jaggedly near tips like Pic 3
            lat_r = r_start + 0.092 * math.sin(min(1.0, ts * 1.15) * math.pi * 0.5)
            flare = (0.018 * (ts ** 2.2) * (1.0 if layer == 2 else 0.45))
            if not is_front and ts > 0.65 and k % 2 == 0:
                # Subtle jaw-hugging inward curl + outward spiky tips
                flare += 0.012 * math.sin((ts - 0.65) * math.pi * 2.5) * (1.0 if layer == 2 else -0.6)
            lift = 0.006 + 0.007 * layer + flare
            z_drop = card_len * (ts ** 1.18) * (0.65 if ts < 0.35 else 1.0)
            probe = Vector((
                crown_top.x + radial_dir.x * (lat_r + lift),
                crown_top.y + radial_dir.y * (lat_r + lift),
                crown_top.z - z_drop,
            ))
            loc, nrm, _, _ = body_bvh.find_nearest(probe)
            if loc is not None and nrm is not None:
                nrm_out = nrm.normalized()
                # Keep bangs clear of eyes
                if is_front and probe.z < eye_z + 0.025 and abs(probe.x) < 0.055:
                    probe.z = eye_z + 0.025
                min_pos = loc + nrm_out * (0.005 + 0.006 * layer + flare)
                if (probe - loc).dot(nrm_out) < (0.005 + 0.006 * layer):
                    probe = min_pos
            else:
                nrm_out = (radial_dir + Vector((0.0, 0.0, 0.2))).normalized()
            pts_c.append(probe)
            nrms_c.append(nrm_out)

        w_r = 0.026 if layer < 2 else 0.020
        w_t = 0.018 if layer < 2 else 0.011
        _add_card(pts_c, nrms_c, w_r, w_t, clump)

    # B. Forehead tousled bangs (64 layered wispy bangs framing brow above glowing eyes)
    for k in range(64):
        u_x = (k / 63.0) * 2.0 - 1.0
        clump = 4 + (k % 2)
        x0 = u_x * 0.068 + float(rng.uniform(-0.004, 0.004))
        z0 = eye_z + 0.072 + float(rng.uniform(-0.005, 0.005))
        # Center bangs slightly shorter so both crimson eyes stay clearly visible; sides frame temples
        drop = 0.044 + 0.028 * (abs(u_x) ** 1.3) + float(rng.uniform(-0.006, 0.006))
        sweep_x = u_x * 0.018 + float(rng.uniform(-0.008, 0.008))
        pts_c = []
        nrms_c = []
        for si in range(4):
            ts = si / 3.0
            px = x0 + sweep_x * ts
            pz = z0 - drop * ts
            probe = Vector((px, ear_y - 0.10, pz))
            loc, nrm, _, _ = body_bvh.find_nearest(probe)
            if loc is not None and nrm is not None:
                nrm_out = nrm.normalized()
                pt = loc + nrm_out * (0.007 + 0.006 * (k % 2) + 0.005 * ts)
            else:
                nrm_out = Vector((0.0, -1.0, 0.15)).normalized()
                pt = probe
            pts_c.append(pt)
            nrms_c.append(nrm_out)
        _add_card(pts_c, nrms_c, 0.022, 0.010, clump)

    # C. Silhouette spiky tips around outer crown/sides (36 dramatic Pic-3 hair spikes)
    for k in range(36):
        ang = math.radians(-110.0 + (k / 35.0) * 220.0)
        z_base = eye_z + float(rng.uniform(-0.030, 0.065))
        dir_out = Vector((math.sin(ang), -math.cos(ang) * 0.35, float(rng.uniform(-0.35, 0.25)))).normalized()
        if abs(dir_out.x) < 0.25:
            dir_out.x = 0.35 if k % 2 == 0 else -0.35
            dir_out.normalize()
        root_p = Vector((dir_out.x * 0.088, ear_y + dir_out.y * 0.065, z_base))
        spike_len = float(rng.uniform(0.038, 0.062))
        pts_c = []
        nrms_c = []
        for si in range(4):
            ts = si / 3.0
            curve_z = -0.014 * (ts ** 2)
            pts_c.append(root_p + dir_out * (spike_len * ts) + Vector((0.0, 0.0, curve_z)))
            nrms_c.append(Vector((0.0, -1.0, 0.25)).normalized())
        _add_card(pts_c, nrms_c, 0.020, 0.004, 4 + (k % 2))

    hc_mesh = bpy.data.meshes.new("CreepyGirlDark_HairCards")
    bm.to_mesh(hc_mesh)
    bm.free()
    hc_mesh.update()
    hc_obj = bpy.data.objects.new("CreepyGirlDark_HairCards", hc_mesh)
    bpy.context.collection.objects.link(hc_obj)
    hc_obj.data.materials.append(hc_mat)
    return core_obj, hc_obj


def _build_glowing_crimson_eyes(eyes_obj: bpy.types.Object, lm: Dict[str, Vector]) -> bpy.types.Object:
    """Create separate glowing crimson almond eye mesh (`CreepyGirlDark_Eyes`, #FF1818)."""
    eye_alb_p = MODEL_DIR / "creepy_girl_dark_eyes_albedo.png"
    sz = 512
    yy, xx = np.mgrid[0:sz, 0:sz].astype(np.float32) / float(sz)
    dx = (xx - 0.5) * 2.0
    dy = (yy - 0.5) * 2.0
    # Almond mask + glowing crimson iris/pupil matching Pic 3
    r_eye = np.sqrt((dx * 0.95) ** 2 + (dy * 1.45) ** 2)
    r_iris = np.sqrt(dx ** 2 + dy ** 2)
    img = np.zeros((sz, sz, 3), dtype=np.float32)
    # Dark crimson sclera -> bright #FF1818 iris -> hot crimson-orange pupil glow
    sclera = np.array([0.38, 0.02, 0.02], dtype=np.float32)
    crimson = np.array([1.0, 0.094, 0.094], dtype=np.float32)  # #FF1818
    hot_core = np.array([1.0, 0.36, 0.28], dtype=np.float32)

    w_glow = np.clip(1.0 - r_eye * 0.92, 0.0, 1.0) ** 1.2
    img = sclera[None, None, :] * (1.0 - w_glow[:, :, None]) + crimson[None, None, :] * w_glow[:, :, None]
    w_iris = 1.0 - np.clip((r_iris - 0.28) / 0.10, 0.0, 1.0)
    img = img * (1.0 - w_iris[:, :, None]) + crimson[None, None, :] * w_iris[:, :, None]
    w_pupil = 1.0 - np.clip((r_iris - 0.11) / 0.05, 0.0, 1.0)
    img = img * (1.0 - w_pupil[:, :, None]) + hot_core[None, None, :] * w_pupil[:, :, None]
    _save_image(eye_alb_p, img)

    mat = bpy.data.materials.new(name="M_CreepyGirlDark_Eyes")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = 0.20
    bsdf.inputs["Metallic"].default_value = 0.0
    if "Emission Strength" in bsdf.inputs:
        bsdf.inputs["Emission Strength"].default_value = 4.2
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    tex = nt.nodes.new("ShaderNodeTexImage")
    img_b = bpy.data.images.load(str(eye_alb_p), check_existing=True)
    img_b.colorspace_settings.name = "sRGB"
    tex.image = img_b
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    if "Emission Color" in bsdf.inputs:
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Emission Color"])

    # Sculpt almond-shaped glowing eye lenses seated cleanly in the child head eye sockets
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()
    for ec, sign in ((lm["left_eye"], 1.0), (lm["right_eye"], -1.0)):
        n_ring = 16
        # 2 concentric rings + center vertex forming slightly forward-proud almond eye lens
        center_p = Vector((ec.x, ec.y - 0.0115, ec.z))
        vc = bm.verts.new(center_p)
        ring_mid: List[bmesh.types.BMVert] = []
        ring_out: List[bmesh.types.BMVert] = []
        for i in range(n_ring):
            ang = (i / float(n_ring)) * math.tau
            cx = math.cos(ang)
            sz_a = math.sin(ang)
            # Almond eye envelope: wider horizontally, slightly angled fierce inner slant
            rx = 0.0125
            rz = 0.0068 * (1.0 - 0.22 * (cx ** 2))
            tilt = -0.14 * sign * cx * 0.012
            p_out = Vector((ec.x + cx * rx, ec.y - 0.0072 + 0.0025 * (cx ** 2), ec.z + sz_a * rz + tilt))
            p_mid = center_p.lerp(p_out, 0.55) + Vector((0.0, -0.0012, 0.0))
            ring_mid.append(bm.verts.new(p_mid))
            ring_out.append(bm.verts.new(p_out))
        for i in range(n_ring):
            inext = (i + 1) % n_ring
            f1 = bm.faces.new((vc, ring_mid[i], ring_mid[inext]))
            f2 = bm.faces.new((ring_mid[i], ring_out[i], ring_out[inext], ring_mid[inext]))
            for f in (f1, f2):
                f.smooth = True
                for loop in f.loops:
                    rel = loop.vert.co - center_p
                    u = 0.5 + rel.x / (0.0125 * 2.1)
                    v = 0.5 + rel.z / (0.0075 * 2.1)
                    loop[uv_layer].uv = (max(0.02, min(0.98, u)), max(0.02, min(0.98, v)))

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    eyes_mesh = bpy.data.meshes.new("CreepyGirlDark_Eyes")
    bm.to_mesh(eyes_mesh)
    bm.free()
    eyes_mesh.update()

    bpy.data.objects.remove(eyes_obj, do_unlink=True)
    new_eyes = bpy.data.objects.new("CreepyGirlDark_Eyes", eyes_mesh)
    bpy.context.collection.objects.link(new_eyes)
    new_eyes.data.materials.append(mat)
    return new_eyes


# ---------------------------------------------------------------------------
# Stage 3: 27-Bone SkeletonProfileHumanoid Rig & Max-4 Skin Weights
# ---------------------------------------------------------------------------

def _build_rig_and_skin(
    body: bpy.types.Object,
    hair_core: bpy.types.Object,
    hair_cards: bpy.types.Object,
    eyes_obj: bpy.types.Object,
    lm: Dict[str, Vector],
) -> bpy.types.Object:
    torso_y = lm["torso_y"].y
    head_y = lm["ear_y"].y
    eye_z = lm["left_eye"].z
    chin_z = lm["chin"].z

    sh_head = lm["sh_head"]
    sh_tail = lm["sh_l"]
    el_pt = lm["el_l"]
    wr_pt = lm["wr_l"]
    hd_tip = lm["hand_l"]

    z_hips = lm["l_hip"].z + 0.025
    l_hip = lm["l_hip"]
    l_knee = lm["l_knee"]
    l_ank = lm["l_ank"]
    l_ball = lm["l_ball"]
    l_toe = lm["l_toe"]

    def _mir(v: Vector) -> Vector:
        return Vector((-v.x, v.y, v.z))

    arm_obj = create_armature("CreepyGirlDark_Armature")
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="EDIT")

    bone_specs: List[Tuple[str, Optional[str], Vector, Vector, bool]] = [
        ("Root", None, Vector((0.0, 0.0, 0.0)), Vector((0.0, 0.0, 0.12)), False),
        ("Hips", "Root", Vector((0.0, torso_y, z_hips)), Vector((0.0, torso_y, z_hips + 0.070)), True),
        ("Spine", "Hips", Vector((0.0, torso_y, z_hips + 0.070)), Vector((0.0, torso_y, 0.835)), True),
        ("Chest", "Spine", Vector((0.0, torso_y, 0.835)), Vector((0.0, torso_y, 0.985)), True),
        ("Neck", "Chest", Vector((0.0, head_y, 0.985)), Vector((0.0, head_y, 1.045)), True),
        ("Head", "Neck", Vector((0.0, head_y, 1.045)), Vector((0.0, head_y, 1.245)), True),
        ("LeftEye", "Head", lm["left_eye"], lm["left_eye"] + Vector((0.0, 0.0, 0.018)), False),
        ("RightEye", "Head", lm["right_eye"], lm["right_eye"] + Vector((0.0, 0.0, 0.018)), False),
        ("Jaw", "Head", Vector((0.0, head_y + 0.01, eye_z - 0.02)), Vector((0.0, lm["chin"].y, chin_z)), False),
        ("Tongue_01", "Jaw", Vector((0.0, head_y - 0.02, chin_z + 0.02)), Vector((0.0, head_y - 0.04, chin_z + 0.02)), False),
        ("Tongue_02", "Tongue_01", Vector((0.0, head_y - 0.04, chin_z + 0.02)), Vector((0.0, head_y - 0.055, chin_z + 0.02)), False),
        ("LeftShoulder", "Chest", sh_head, sh_tail, True),
        ("LeftUpperArm", "LeftShoulder", sh_tail, el_pt, True),
        ("LeftLowerArm", "LeftUpperArm", el_pt, wr_pt, True),
        ("LeftHand", "LeftLowerArm", wr_pt, hd_tip, True),
        ("RightShoulder", "Chest", _mir(sh_head), _mir(sh_tail), True),
        ("RightUpperArm", "RightShoulder", _mir(sh_tail), _mir(el_pt), True),
        ("RightLowerArm", "RightUpperArm", _mir(el_pt), _mir(wr_pt), True),
        ("RightHand", "RightLowerArm", _mir(wr_pt), _mir(hd_tip), True),
        ("LeftUpperLeg", "Hips", l_hip, l_knee, True),
        ("LeftLowerLeg", "LeftUpperLeg", l_knee, l_ank, True),
        ("LeftFoot", "LeftLowerLeg", l_ank, l_ball, True),
        ("LeftToes", "LeftFoot", l_ball, l_toe, True),
        ("RightUpperLeg", "Hips", _mir(l_hip), _mir(l_knee), True),
        ("RightLowerLeg", "RightUpperLeg", _mir(l_knee), _mir(l_ank), True),
        ("RightFoot", "RightLowerLeg", _mir(l_ank), _mir(l_ball), True),
        ("RightToes", "RightFoot", _mir(l_ball), _mir(l_toe), True),
    ]
    for bname, p_name, bh, bt, use_def in bone_specs:
        eb = add_bone(arm_obj, bname, bh, bt, parent_name=p_name, use_deform=use_def)
        if p_name and p_name in arm_obj.data.edit_bones:
            peb = arm_obj.data.edit_bones[p_name]
            eb.use_connect = (eb.head - peb.tail).length < 0.002

    for eb in arm_obj.data.edit_bones:
        if "Foot" in eb.name or "Toes" in eb.name or eb.name in ("Jaw", "Tongue_01", "Tongue_02"):
            eb.align_roll(Vector((0.0, 0.0, 1.0)))
        else:
            eb.align_roll(Vector((0.0, -1.0, 0.0)))

    bpy.ops.object.mode_set(mode="OBJECT")

    # Rigidly bind Hair, HairCards, and Eyes to Head
    for obj in (hair_core, hair_cards, eyes_obj):
        obj.parent = arm_obj
        obj.vertex_groups.clear()
        vg = obj.vertex_groups.new(name="Head")
        vg.add([v.index for v in obj.data.vertices], 1.0, "REPLACE")
        mod = obj.modifiers.new(name="Armature", type="ARMATURE")
        mod.object = arm_obj

    # Deterministic spatial weights for CreepyGirlDark_Body (max 4 weights/vert)
    # Capture semantic garment/body part tags before clearing vertex groups
    part_tags: Dict[int, str] = {}
    for tag in ("part_torso", "part_sleeve_l", "part_sleeve_r", "part_shorts_l", "part_shorts_r"):
        vg = body.vertex_groups.get(tag)
        if vg is not None:
            for v in body.data.vertices:
                if any(g.group == vg.index for g in v.groups):
                    part_tags[v.index] = tag

    body.parent = arm_obj
    body.vertex_groups.clear()
    deform_bones = [b for b in arm_obj.data.bones if b.use_deform]
    vgroups = {b.name: body.vertex_groups.new(name=b.name) for b in deform_bones}
    segs: Dict[str, Tuple[Vector, Vector]] = {
        b.name: (b.head_local.copy(), b.tail_local.copy()) for b in deform_bones
    }

    z_hip_floor = z_hips - 0.055
    x_arm_split = sh_tail.x - 0.010
    z_arm_min = wr_pt.z - 0.15
    l_hand_dir = (hd_tip - wr_pt).normalized()
    r_wr_pt = _mir(wr_pt)
    r_hand_dir = (_mir(hd_tip) - r_wr_pt).normalized()

    for v in body.data.vertices:
        p = v.co
        abs_x = abs(p.x)
        side = "Left" if p.x >= 0.0 else "Right"
        tag = part_tags.get(v.index, "")
        raw: Dict[str, float] = {}

        if p.z > 1.025 and not tag:
            t_neck = _smoothstep(1.025, 1.065, p.z)
            raw["Head"] = t_neck
            raw["Neck"] = 1.0 - t_neck
        elif tag in ("part_sleeve_l", "part_sleeve_r") or (not tag and abs_x > x_arm_split and p.z > z_arm_min):
            cur_wr = wr_pt if p.x >= 0.0 else r_wr_pt
            cur_hd = l_hand_dir if p.x >= 0.0 else r_hand_dir
            along_hand = (p - cur_wr).dot(cur_hd)
            if not tag and along_hand > 0.012:
                raw[f"{side}Hand"] = 1.0
            elif not tag and along_hand > -0.015:
                t_w = _smoothstep(-0.015, 0.012, along_hand)
                raw[f"{side}Hand"] = t_w
                raw[f"{side}LowerArm"] = 1.0 - t_w
            else:
                sigma = 0.048
                for bname in ("Chest", f"{side}Shoulder", f"{side}UpperArm", f"{side}LowerArm"):
                    d, _ = _pt_seg_dist(p, *segs[bname])
                    raw[bname] = math.exp(-((d / sigma) ** 2))
                if abs_x > x_arm_split + 0.035:
                    raw.pop("Chest", None)
        elif tag in ("part_shorts_l", "part_shorts_r") or p.z < z_hip_floor:
            sigma = 0.055
            if p.z >= z_hip_floor:
                t_h = _smoothstep(z_hip_floor, z_hips, p.z)
                d_leg, _ = _pt_seg_dist(p, *segs[f"{side}UpperLeg"])
                raw["Hips"] = 0.65 * t_h
                raw[f"{side}UpperLeg"] = (1.0 - 0.65 * t_h) * math.exp(-((d_leg / 0.08) ** 2)) + 0.1
            else:
                for bname in (f"{side}UpperLeg", f"{side}LowerLeg", f"{side}Foot", f"{side}Toes"):
                    d, _ = _pt_seg_dist(p, *segs[bname])
                    raw[bname] = math.exp(-((d / sigma) ** 2))
        elif p.z < z_hips + 0.025:
            lr_blend = _smoothstep(-0.035, 0.035, p.x)
            t_hips = _smoothstep(z_hip_floor, z_hips + 0.020, p.z)
            d_hips, _ = _pt_seg_dist(p, *segs["Hips"])
            d_lleg, _ = _pt_seg_dist(p, *segs["LeftUpperLeg"])
            d_rleg, _ = _pt_seg_dist(p, *segs["RightUpperLeg"])
            sigma = 0.060
            raw = {
                "Hips": (math.exp(-((d_hips / sigma) ** 2)) + 1.4) * t_hips,
                "LeftUpperLeg": lr_blend * math.exp(-((d_lleg / sigma) ** 2)) * (1.0 - 0.85 * t_hips),
                "RightUpperLeg": (1.0 - lr_blend) * math.exp(-((d_rleg / sigma) ** 2)) * (1.0 - 0.85 * t_hips),
            }
        else:
            sigma = 0.055
            for bname in ("Hips", "Spine", "Chest", "Neck", "LeftShoulder", "RightShoulder"):
                d, _ = _pt_seg_dist(p, *segs[bname])
                raw[bname] = math.exp(-((d / sigma) ** 2))
            if abs_x < 0.045 or p.x < 0.0:
                raw.pop("LeftShoulder", None)
            if abs_x < 0.045 or p.x > 0.0:
                raw.pop("RightShoulder", None)
            if abs_x > 0.070 or p.z < 0.960:
                raw.pop("Neck", None)

        top4 = sorted(raw.items(), key=lambda kv: kv[1], reverse=True)[:4]
        tot = sum(w for _, w in top4)
        if tot < 1e-8:
            fb = f"{side}LowerLeg" if p.z < z_hip_floor else "Hips"
            vgroups[fb].add([v.index], 1.0, "REPLACE")
        else:
            for bname, w in top4:
                nw = w / tot
                if nw > 1e-4:
                    vgroups[bname].add([v.index], nw, "REPLACE")

    mod_b = body.modifiers.new(name="Armature", type="ARMATURE")
    mod_b.object = arm_obj
    return arm_obj


# ---------------------------------------------------------------------------
# Stage 4: 60 FPS IK Animations (`idle`, `walk`, `psychic_push`)
# ---------------------------------------------------------------------------

def _solve_two_bone_ik(root: Vector, target: Vector, len1: float, len2: float, pole_dir: Vector) -> Vector:
    delta = target - root
    raw_len = delta.length
    min_d = max(0.025, abs(len1 - len2) + 0.004)
    max_d = max(min_d + 0.004, len1 + len2 - 0.003)
    dist = max(min_d, min(raw_len, max_d))
    fwd = Vector((0.0, 0.0, -1.0)) if raw_len < 1e-6 else (delta / raw_len)
    cos_a = max(-0.995, min(0.995, (len1 * len1 + dist * dist - len2 * len2) / (2.0 * len1 * dist)))
    sin_a = math.sqrt(max(0.0, 1.0 - cos_a * cos_a))
    ortho = pole_dir - fwd * pole_dir.dot(fwd)
    if ortho.length_squared < 1e-6:
        fb = Vector((0.0, 0.0, 1.0)) if abs(fwd.z) < 0.9 else Vector((1.0, 0.0, 0.0))
        ortho = fb - fwd * fb.dot(fwd)
    ortho.normalize()
    return root + fwd * (len1 * cos_a) + ortho * (len1 * sin_a)


def _aim_pose_bone(arm_obj: bpy.types.Object, bone_name: str, target_dir: Vector, roll_hint: Vector | None = None) -> None:
    bpy.context.view_layer.update()
    pb = arm_obj.pose.bones[bone_name]
    pb.rotation_mode = "QUATERNION"
    cur_dir = pb.tail - pb.head
    if cur_dir.length_squared < 1e-10 or target_dir.length_squared < 1e-10:
        return
    tgt_n = target_dir.normalized()
    pivot = pb.head.copy()
    if roll_hint is not None and roll_hint.length_squared > 1e-8:
        z_axis = roll_hint - tgt_n * roll_hint.dot(tgt_n)
        if z_axis.length_squared > 1e-6:
            z_axis.normalize()
            x_axis = tgt_n.cross(z_axis).normalized()
            z_axis = x_axis.cross(tgt_n).normalized()
            rot_mat = Matrix((
                (x_axis.x, tgt_n.x, z_axis.x, 0.0),
                (x_axis.y, tgt_n.y, z_axis.y, 0.0),
                (x_axis.z, tgt_n.z, z_axis.z, 0.0),
                (0.0, 0.0, 0.0, 1.0),
            ))
            pb.matrix = Matrix.Translation(pivot) @ rot_mat
            bpy.context.view_layer.update()
            return
    dq = cur_dir.normalized().rotation_difference(tgt_n)
    pb.matrix = Matrix.Translation(pivot) @ dq.to_matrix().to_4x4() @ Matrix.Translation(-pivot) @ pb.matrix
    bpy.context.view_layer.update()


def _reset_pose(arm_obj: bpy.types.Object) -> None:
    for pb in arm_obj.pose.bones:
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = Quaternion((1.0, 0.0, 0.0, 0.0))
        pb.location = Vector((0.0, 0.0, 0.0))
    bpy.context.view_layer.update()


def _set_euler(arm_obj: bpy.types.Object, bone_name: str, rx_deg: float, ry_deg: float, rz_deg: float) -> None:
    if bone_name not in arm_obj.pose.bones:
        return
    pb = arm_obj.pose.bones[bone_name]
    pb.rotation_mode = "QUATERNION"
    qx = Quaternion(Vector((1.0, 0.0, 0.0)), math.radians(rx_deg))
    qy = Quaternion(Vector((0.0, 1.0, 0.0)), math.radians(ry_deg))
    qz = Quaternion(Vector((0.0, 0.0, 1.0)), math.radians(rz_deg))
    pb.rotation_quaternion = qy @ qx @ qz


def _solve_leg(arm_obj: bpy.types.Object, side: str, ankle_target: Vector, knee_pole: Vector, foot_fwd: Vector) -> None:
    bpy.context.view_layer.update()
    u_n, l_n, f_n = f"{side}UpperLeg", f"{side}LowerLeg", f"{side}Foot"
    u_pb, l_pb = arm_obj.pose.bones[u_n], arm_obj.pose.bones[l_n]
    hip_pos = u_pb.head.copy()
    l1 = (u_pb.tail - u_pb.head).length
    l2 = (l_pb.tail - l_pb.head).length
    knee_pos = _solve_two_bone_ik(hip_pos, ankle_target, l1, l2, knee_pole)
    _aim_pose_bone(arm_obj, u_n, knee_pos - hip_pos, roll_hint=knee_pole)
    _aim_pose_bone(arm_obj, l_n, ankle_target - knee_pos, roll_hint=knee_pole)
    _aim_pose_bone(arm_obj, f_n, foot_fwd, roll_hint=Vector((0.0, 0.0, 1.0)))


def _solve_arm(
    arm_obj: bpy.types.Object,
    side: str,
    wrist_target: Vector,
    elbow_pole: Vector,
    hand_dir: Vector | None = None,
    hand_roll: Vector | None = None,
) -> None:
    bpy.context.view_layer.update()
    u_n, l_n, h_n = f"{side}UpperArm", f"{side}LowerArm", f"{side}Hand"
    u_pb, l_pb = arm_obj.pose.bones[u_n], arm_obj.pose.bones[l_n]
    sh_pos = u_pb.head.copy()
    l1 = (u_pb.tail - u_pb.head).length
    l2 = (l_pb.tail - l_pb.head).length
    elbow_pos = _solve_two_bone_ik(sh_pos, wrist_target, l1, l2, elbow_pole)
    u_dir = (elbow_pos - sh_pos).normalized()
    f_dir = (wrist_target - elbow_pos).normalized()
    perp_u = f_dir - u_dir * f_dir.dot(u_dir)
    roll_u = perp_u.normalized() if perp_u.length_squared > 1e-4 else -elbow_pole
    perp_f = -u_dir + f_dir * u_dir.dot(f_dir)
    roll_f = perp_f.normalized() if perp_f.length_squared > 1e-4 else -elbow_pole
    _aim_pose_bone(arm_obj, u_n, u_dir, roll_hint=roll_u)
    _aim_pose_bone(arm_obj, l_n, f_dir, roll_hint=roll_f)
    if hand_dir is None:
        inward_x = -0.06 if side == "Left" else 0.06
        resolved_hand = (f_dir + roll_f * 0.12 + Vector((inward_x, 0.0, 0.0))).normalized()
    else:
        resolved_hand = hand_dir.normalized()
    _aim_pose_bone(arm_obj, h_n, resolved_hand, roll_hint=(hand_roll or roll_f))


def _get_action_fcurves(action: bpy.types.Action) -> List[bpy.types.FCurve]:
    fcurves: List[bpy.types.FCurve] = []
    if hasattr(action, "layers"):
        for layer in action.layers:
            for strip in layer.strips:
                for bag in getattr(strip, "channelbags", []):
                    fcurves.extend(bag.fcurves)
    elif hasattr(action, "fcurves"):
        fcurves.extend(action.fcurves)
    return fcurves


def _finalize_action(arm_obj: bpy.types.Object, action: bpy.types.Action, total_frames: int, loop_trim: bool) -> None:
    fcurves = _get_action_fcurves(action)
    by_path: Dict[str, Dict[int, bpy.types.FCurve]] = {}
    for fc in fcurves:
        if fc.data_path.endswith("rotation_quaternion"):
            by_path.setdefault(fc.data_path, {})[fc.array_index] = fc
    for idx_map in by_path.values():
        if len(idx_map) != 4:
            continue
        fc_w, fc_x, fc_y, fc_z = idx_map[0], idx_map[1], idx_map[2], idx_map[3]
        n = min(len(fc.keyframe_points) for fc in (fc_w, fc_x, fc_y, fc_z))
        if n < 2:
            continue
        prev = Quaternion((fc_w.keyframe_points[0].co.y, fc_x.keyframe_points[0].co.y, fc_y.keyframe_points[0].co.y, fc_z.keyframe_points[0].co.y))
        for i in range(1, n):
            curr = Quaternion((fc_w.keyframe_points[i].co.y, fc_x.keyframe_points[i].co.y, fc_y.keyframe_points[i].co.y, fc_z.keyframe_points[i].co.y))
            if prev.dot(curr) < 0.0:
                curr.negate()
                fc_w.keyframe_points[i].co.y = curr.w
                fc_x.keyframe_points[i].co.y = curr.x
                fc_y.keyframe_points[i].co.y = curr.y
                fc_z.keyframe_points[i].co.y = curr.z
            prev = curr
        for fc in (fc_w, fc_x, fc_y, fc_z):
            fc.update()

    for fc in fcurves:
        for kp in fc.keyframe_points:
            kp.interpolation = "BEZIER"
            kp.handle_left_type = "AUTO_CLAMPED"
            kp.handle_right_type = "AUTO_CLAMPED"

    end_frame = (total_frames - 1) if loop_trim else total_frames
    action.use_frame_range = True
    action.frame_start = 0.0
    action.frame_end = float(end_frame)
    push_action_to_nla(arm_obj, action, track_name=action.name)
    track = arm_obj.animation_data.nla_tracks[-1]
    strip = track.strips[-1]
    strip.action_frame_start = 0.0
    strip.action_frame_end = float(end_frame)
    strip.frame_start = 0.0
    strip.frame_end = float(end_frame)
    arm_obj.animation_data.action = None


def _insert_keys(arm_obj: bpy.types.Object, frame: int) -> None:
    for pb in arm_obj.pose.bones:
        if pb.name in EXCLUDED_AUTO_KEY_BONES:
            continue
        pb.keyframe_insert(data_path="rotation_quaternion", frame=frame)
        if pb.name == "Hips":
            pb.keyframe_insert(data_path="location", frame=frame)


def _get_rest_foot_info(arm_obj: bpy.types.Object) -> Tuple[Vector, Vector, Vector, Vector]:
    l_ank = arm_obj.data.bones["LeftFoot"].head_local.copy()
    r_ank = arm_obj.data.bones["RightFoot"].head_local.copy()
    l_dir = (arm_obj.data.bones["LeftFoot"].tail_local - l_ank).normalized()
    r_dir = (arm_obj.data.bones["RightFoot"].tail_local - r_ank).normalized()
    return l_ank, r_ank, l_dir, r_dir


def _bake_idle(arm_obj: bpy.types.Object) -> None:
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="POSE")
    action = create_action(arm_obj, "idle")
    l_rest, r_rest, l_dir, r_dir = _get_rest_foot_info(arm_obj)
    l_foot_dir = Quaternion(Vector((0.0, 0.0, 1.0)), math.radians(4.0)) @ l_dir
    r_foot_dir = Quaternion(Vector((0.0, 0.0, 1.0)), math.radians(-5.0)) @ r_dir
    l_ank = l_rest + Vector((0.004, -0.008, 0.0))
    r_ank = r_rest + Vector((-0.004, 0.006, 0.0))

    hips_z = arm_obj.data.bones["Hips"].head_local.z
    u_len = (arm_obj.data.bones["LeftUpperArm"].tail_local - arm_obj.data.bones["LeftUpperArm"].head_local).length
    f_len = (arm_obj.data.bones["LeftLowerArm"].tail_local - arm_obj.data.bones["LeftLowerArm"].head_local).length
    sh_z = arm_obj.data.bones["LeftUpperArm"].head_local.z
    wrist_z_base = max(hips_z - 0.13, sh_z - 0.95 * (u_len + f_len))

    for frame in range(0, 181, 15):
        phase = (frame / 180.0) * math.tau
        breath = 0.5 - 0.5 * math.cos(phase * 2.0)
        sway = math.sin(phase)
        overlap = math.sin(phase - 0.5)

        bpy.context.scene.frame_set(frame)
        _reset_pose(arm_obj)

        hips = arm_obj.pose.bones["Hips"]
        hips.location = Vector((-0.014 * sway, -0.004 - 0.005 * breath, 0.002 * sway))
        _set_euler(arm_obj, "Hips", -0.5, -2.5 * sway, 2.0 * sway)
        _set_euler(arm_obj, "Spine", 2.0 - 2.6 * breath, 1.8 * sway, -1.5 * sway)
        _set_euler(arm_obj, "Chest", 3.0 - 3.5 * breath, 2.0 * overlap, -1.8 * overlap)
        # Eerie child head-tilt & slight forward gaze
        _set_euler(arm_obj, "Neck", 3.5 + 1.8 * breath, -1.4 * overlap, 2.8 + 1.4 * overlap)
        _set_euler(arm_obj, "Head", 4.5 + 2.2 * breath, -2.5 * overlap, 4.5 + 1.8 * overlap)
        _set_euler(arm_obj, "LeftShoulder", 0.0, 1.5, -7.0 + 2.5 * breath)
        _set_euler(arm_obj, "RightShoulder", 0.0, -1.5, 7.0 - 2.5 * breath)
        bpy.context.view_layer.update()

        _solve_leg(arm_obj, "Left", l_ank, Vector((0.12, -1.0, 0.0)), l_foot_dir)
        _solve_leg(arm_obj, "Right", r_ank, Vector((-0.12, -1.0, 0.0)), r_foot_dir)

        l_wrist = Vector((0.195 + 0.008 * sway, -0.048 - 0.010 * breath + 0.008 * overlap, wrist_z_base + 0.010 * breath))
        r_wrist = Vector((-0.195 + 0.008 * sway, -0.046 - 0.010 * breath - 0.008 * overlap, wrist_z_base + 0.010 * breath))
        _solve_arm(arm_obj, "Left", l_wrist, Vector((0.40, 0.88, -0.20)), Vector((-0.06, -0.16, -0.98)))
        _solve_arm(arm_obj, "Right", r_wrist, Vector((-0.40, 0.88, -0.20)), Vector((0.06, -0.16, -0.98)))
        _insert_keys(arm_obj, frame)

    _finalize_action(arm_obj, action, total_frames=180, loop_trim=True)
    _reset_pose(arm_obj)
    bpy.ops.object.mode_set(mode="OBJECT")


def _bake_walk(arm_obj: bpy.types.Object) -> None:
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="POSE")
    action = create_action(arm_obj, "walk")

    l_rest, r_rest, l_dir, r_dir = _get_rest_foot_info(arm_obj)
    hips_z = arm_obj.data.bones["Hips"].head_local.z
    u_len = (arm_obj.data.bones["LeftUpperArm"].tail_local - arm_obj.data.bones["LeftUpperArm"].head_local).length
    f_len = (arm_obj.data.bones["LeftLowerArm"].tail_local - arm_obj.data.bones["LeftLowerArm"].head_local).length
    sh_z = arm_obj.data.bones["LeftUpperArm"].head_local.z
    wrist_z_base = max(hips_z - 0.11, sh_z - 0.94 * (u_len + f_len))
    stride_half = 0.185

    for frame in range(0, 65, 4):
        u = frame / 64.0
        phase = u * math.tau
        chest_phase = phase - 0.24
        bpy.context.scene.frame_set(frame)
        _reset_pose(arm_obj)

        bob = -0.026 - 0.016 * math.cos(2.0 * phase)
        lat = -0.014 * math.cos(phase)
        hip_yaw = 5.5 * math.cos(phase)
        hip_roll = 2.6 * math.sin(phase)
        chest_yaw = -5.5 * math.cos(chest_phase)

        hips = arm_obj.pose.bones["Hips"]
        hips.location = Vector((lat, bob, 0.0))
        _set_euler(arm_obj, "Hips", 2.5, hip_yaw, hip_roll)
        _set_euler(arm_obj, "Spine", 2.5, chest_yaw * 0.45, -hip_roll * 0.5)
        _set_euler(arm_obj, "Chest", 3.5, chest_yaw * 0.55, -hip_roll * 0.4)
        _set_euler(arm_obj, "Neck", -2.0, -chest_yaw * 0.35, 2.0)
        _set_euler(arm_obj, "Head", -2.5, -chest_yaw * 0.35, 3.0)
        _set_euler(arm_obj, "LeftShoulder", 0.0, 1.5, -7.5)
        _set_euler(arm_obj, "RightShoulder", 0.0, -1.5, 7.5)
        bpy.context.view_layer.update()

        for side_idx, (side, rest_a, rest_d, off_x) in enumerate([
            ("Left", l_rest, l_dir, 0.004),
            ("Right", r_rest, r_dir, -0.004),
        ]):
            su = (u + 0.5 * side_idx) % 1.0
            if su <= 0.52:
                st = su / 0.52
                # Stance phase: linear ground sweep (zero foot sliding!)
                y_off = -stride_half + (2.0 * stride_half) * st
                z_off = 0.014 * max(0.0, 1.0 - st / 0.16) + 0.026 * _smoothstep(0.78, 1.0, st)
                pitch = 10.0 * max(0.0, 1.0 - st / 0.14) - 18.0 * _smoothstep(0.82, 1.0, st)
            else:
                sw = (su - 0.52) / 0.48
                y_off = stride_half - (2.0 * stride_half) * _smoothstep(0.0, 1.0, sw)
                z_off = 0.026 * (1.0 - sw) + 0.062 * math.sin(sw * math.pi)
                pitch = -16.0 * math.sin(sw * math.pi) + 10.0 * _smoothstep(0.70, 1.0, sw)
            ankle_tgt = rest_a + Vector((off_x, y_off, z_off))
            foot_dir = (Quaternion(Vector((1.0, 0.0, 0.0)), math.radians(pitch)) @ rest_d).normalized()
            pole_x = 0.12 if side == "Left" else -0.12
            _solve_leg(arm_obj, side, ankle_tgt, Vector((pole_x, -1.0, 0.05)), foot_dir)

        l_arm_y = -0.045 + 0.095 * math.cos(chest_phase)
        r_arm_y = -0.045 - 0.095 * math.cos(chest_phase)
        l_arm_z = wrist_z_base + 0.018 * abs(math.cos(chest_phase))
        r_arm_z = wrist_z_base + 0.018 * abs(math.cos(chest_phase))
        _solve_arm(arm_obj, "Left", Vector((0.195, l_arm_y, l_arm_z)), Vector((0.42, 0.86, -0.20)))
        _solve_arm(arm_obj, "Right", Vector((-0.195, r_arm_y, r_arm_z)), Vector((-0.42, 0.86, -0.20)))
        _insert_keys(arm_obj, frame)

    _finalize_action(arm_obj, action, total_frames=64, loop_trim=True)
    _reset_pose(arm_obj)
    bpy.ops.object.mode_set(mode="OBJECT")


def _bake_psychic_push(arm_obj: bpy.types.Object) -> None:
    """One-shot Bezier clip: tense windup raising both arms -> sharp twin-palm thrust -> trembling hold & settle."""
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="POSE")
    action = create_action(arm_obj, "psychic_push")

    l_rest, r_rest, l_dir, r_dir = _get_rest_foot_info(arm_obj)
    l_ank_base = l_rest + Vector((0.008, 0.010, 0.0))
    r_ank_base = r_rest + Vector((-0.008, -0.020, 0.0))

    hips_z = arm_obj.data.bones["Hips"].head_local.z
    sh_z = arm_obj.data.bones["LeftUpperArm"].head_local.z
    u_len = (arm_obj.data.bones["LeftUpperArm"].tail_local - arm_obj.data.bones["LeftUpperArm"].head_local).length
    f_len = (arm_obj.data.bones["LeftLowerArm"].tail_local - arm_obj.data.bones["LeftLowerArm"].head_local).length
    arm_reach = u_len + f_len
    wrist_z_idle = max(hips_z - 0.08, sh_z - 0.90 * arm_reach)

    # Keyframes across 0..89 (1.5s @ 60 FPS)
    frames = [0, 8, 16, 24, 30, 36, 42, 48, 54, 60, 66, 76, 89]
    for frame in frames:
        bpy.context.scene.frame_set(frame)
        _reset_pose(arm_obj)

        if frame <= 24:
            # Tense anticipation windup: crouch, draw elbows back behind torso, raise hands to chest
            t = _smoothstep(0.0, 24.0, float(frame))
            hip_y = 0.038 * t
            hip_z_drop = -0.045 * t
            spine_pit = -12.0 * t
            chest_pit = -10.0 * t
            head_pit = 16.0 * t
            w_x = 0.215 - 0.030 * t
            w_y = -0.065 + 0.080 * t  # draw elbows/hands back in windup
            w_z = wrist_z_idle + (sh_z - 0.06 - wrist_z_idle) * t
            h_dir = Vector((0.0, -0.35 * t, -1.0 + 1.45 * t)).normalized()
            pole_z = -0.30 * t
        elif frame <= 36:
            # Sharp twin-palm telekinetic thrust straight forward (-Y) & slightly upward
            t = _smoothstep(24.0, 36.0, float(frame))
            hip_y = 0.038 - 0.098 * t
            hip_z_drop = -0.045 + 0.015 * t
            spine_pit = -12.0 + 28.0 * t
            chest_pit = -10.0 + 26.0 * t
            head_pit = 16.0 - 28.0 * t
            w_x = 0.185
            w_y = 0.015 - 0.375 * t  # strong forward thrust (-0.36m in front!)
            w_z = (sh_z - 0.06) + 0.090 * t  # clearly above chest, unmistakable silhouette
            h_dir = Vector((0.0, -0.22, 0.97)).normalized()
            pole_z = -0.25
        elif frame <= 66:
            # Trembling telekinetic hold
            t_hold = (frame - 36) / 30.0
            quiver = math.sin((frame - 36) * 1.65) * (1.0 - 0.45 * t_hold)
            quiver2 = math.cos((frame - 36) * 2.15) * (1.0 - 0.45 * t_hold)
            hip_y = -0.060 + 0.008 * t_hold
            hip_z_drop = -0.030
            spine_pit = 16.0 - 2.0 * t_hold + 0.9 * quiver
            chest_pit = 16.0 - 2.0 * t_hold + 1.1 * quiver2
            head_pit = -12.0 + 1.5 * quiver
            w_x = 0.185 + 0.006 * quiver2
            w_y = -0.360 + 0.010 * t_hold + 0.008 * quiver
            w_z = sh_z + 0.030 + 0.008 * quiver2
            h_dir = Vector((0.04 * quiver, -0.22, 0.97)).normalized()
            pole_z = -0.25
        else:
            # Smooth settle back to neutral stance
            t = _smoothstep(66.0, 89.0, float(frame))
            hip_y = -0.052 * (1.0 - t)
            hip_z_drop = -0.030 * (1.0 - t)
            spine_pit = 14.0 * (1.0 - t)
            chest_pit = 14.0 * (1.0 - t)
            head_pit = -10.5 * (1.0 - t)
            w_x = 0.185 + (0.215 - 0.185) * t
            w_y = -0.350 + (-0.065 - -0.350) * t
            w_z = (sh_z + 0.030) + (wrist_z_idle - (sh_z + 0.030)) * t
            h_dir = Vector((0.0, -0.22, 0.97)).lerp(Vector((0.0, -0.15, -0.98)), t).normalized()
            pole_z = -0.25 * (1.0 - t)

        hips = arm_obj.pose.bones["Hips"]
        # Note: Hips local space has +Y up in bone coords? Wait: check bone roll in _bake_walk:
        # In _bake_walk, hips.location = (lat, bob_z, 0) because bone head->tail is +Z and roll is -Y,
        # so bone local Y is world Z (vertical)! Bone local Z is world +Y (back/front)!
        hips.location = Vector((0.0, hip_z_drop, hip_y))
        _set_euler(arm_obj, "Hips", spine_pit * 0.25, 0.0, 0.0)
        _set_euler(arm_obj, "Spine", spine_pit * 0.75, 0.0, 0.0)
        _set_euler(arm_obj, "Chest", chest_pit, 0.0, 0.0)
        _set_euler(arm_obj, "Neck", head_pit * 0.4, 0.0, 0.0)
        _set_euler(arm_obj, "Head", head_pit * 0.6, 0.0, 2.5)
        _set_euler(arm_obj, "LeftShoulder", 0.0, -8.0 * _smoothstep(0.0, 36.0, float(min(frame, 36))), -7.0)
        _set_euler(arm_obj, "RightShoulder", 0.0, 8.0 * _smoothstep(0.0, 36.0, float(min(frame, 36))), 7.0)
        bpy.context.view_layer.update()

        _solve_leg(arm_obj, "Left", l_ank_base, Vector((0.12, -1.0, 0.05)), l_dir)
        _solve_leg(arm_obj, "Right", r_ank_base, Vector((-0.12, -1.0, 0.05)), r_dir)

        _solve_arm(
            arm_obj,
            "Left",
            Vector((w_x, w_y, w_z)),
            Vector((0.55, 0.72, pole_z)),
            hand_dir=h_dir,
            hand_roll=Vector((0.0, -1.0, 0.0)),
        )
        _solve_arm(
            arm_obj,
            "Right",
            Vector((-w_x, w_y, w_z)),
            Vector((-0.55, 0.72, pole_z)),
            hand_dir=Vector((-h_dir.x, h_dir.y, h_dir.z)),
            hand_roll=Vector((0.0, -1.0, 0.0)),
        )
        _insert_keys(arm_obj, frame)

    _finalize_action(arm_obj, action, total_frames=89, loop_trim=False)
    _reset_pose(arm_obj)
    bpy.ops.object.mode_set(mode="OBJECT")


# ---------------------------------------------------------------------------
# Stage 5: Godot Materials (.tres) & Asset Manifest
# ---------------------------------------------------------------------------

def _write_godot_materials_and_manifest(total_tris: int) -> None:
    MODEL_DIR.mkdir(parents=True, exist_ok=True)

    void_tres = (
        '[gd_resource type="ShaderMaterial" load_steps=2 format=3]\n\n'
        '[ext_resource type="Shader" path="res://shaders/shadow_entity.gdshader" id="1_shader"]\n\n'
        '[resource]\n'
        'resource_name = "M_CreepyGirlDark_Void"\n'
        'shader = ExtResource("1_shader")\n'
        'shader_parameter/void_albedo = Color(0.008, 0.008, 0.01, 1)\n'
        'shader_parameter/void_roughness = 0.98\n'
        'shader_parameter/void_specular = 0.02\n'
        'shader_parameter/rim_color = Color(0.035, 0.035, 0.048, 1)\n'
        'shader_parameter/rim_power = 3.8\n'
        'shader_parameter/rim_strength = 0.08\n'
        'shader_parameter/use_alpha_hash = false\n'
        'shader_parameter/alpha_hash_scale = 1.0\n'
    )
    (MODEL_DIR / "creepy_girl_dark_void.tres").write_text(void_tres, encoding="utf-8")

    hair_cards_tres = (
        '[gd_resource type="ShaderMaterial" load_steps=3 format=3]\n\n'
        '[ext_resource type="Shader" path="res://shaders/shadow_entity.gdshader" id="1_shader"]\n'
        '[ext_resource type="Texture2D" path="res://assets/models/creepy_girl_dark/creepy_girl_dark_hair_cards_albedo.png" id="2_tex"]\n\n'
        '[resource]\n'
        'resource_name = "M_CreepyGirlDark_HairCards"\n'
        'shader = ExtResource("1_shader")\n'
        'shader_parameter/void_albedo = Color(0.008, 0.008, 0.01, 1)\n'
        'shader_parameter/void_roughness = 0.98\n'
        'shader_parameter/void_specular = 0.02\n'
        'shader_parameter/rim_color = Color(0.035, 0.035, 0.048, 1)\n'
        'shader_parameter/rim_power = 3.8\n'
        'shader_parameter/rim_strength = 0.08\n'
        'shader_parameter/use_alpha_hash = true\n'
        'shader_parameter/alpha_tex = ExtResource("2_tex")\n'
        'shader_parameter/alpha_hash_scale = 1.0\n'
    )
    (MODEL_DIR / "creepy_girl_dark_hair_cards.tres").write_text(hair_cards_tres, encoding="utf-8")

    eyes_tres = (
        '[gd_resource type="StandardMaterial3D" load_steps=2 format=3]\n\n'
        '[ext_resource type="Texture2D" path="res://assets/models/creepy_girl_dark/creepy_girl_dark_eyes_albedo.png" id="1_albedo"]\n\n'
        '[resource]\n'
        'resource_name = "M_CreepyGirlDark_Eyes"\n'
        'albedo_color = Color(1, 0.094, 0.094, 1)\n'
        'albedo_texture = ExtResource("1_albedo")\n'
        'roughness = 0.2\n'
        'emission_enabled = true\n'
        'emission = Color(1, 0.094, 0.094, 1)\n'
        'emission_energy_multiplier = 3.8\n'
        'emission_texture = ExtResource("1_albedo")\n'
    )
    (MODEL_DIR / "creepy_girl_dark_eyes.tres").write_text(eyes_tres, encoding="utf-8")

    manifest = {
        "prop_slug": "creepy_girl_dark",
        "tri_count": total_tris,
        "uv_layers": 1,
        "material_slots": 3,
        "materials": [
            "res://assets/models/creepy_girl_dark/creepy_girl_dark_void.tres",
            "res://assets/models/creepy_girl_dark/creepy_girl_dark_hair_cards.tres",
            "res://assets/models/creepy_girl_dark/creepy_girl_dark_eyes.tres",
        ],
        "target_layer": "Layer 3 Interactive (NPC CharacterBody3D collision_layer=4)",
        "collision_hint": "CapsuleShape3D (NPC CharacterBody3D; height=1.25, radius=0.20)",
        "generator": "MPFB2 Child Base + Procedural Oversized T-Shirt/Shorts + Alpha-Hash Hair Cards",
        "dimensions_m": [0.64, 1.25, 0.30],
        "scale": [1.0, 1.0, 1.0],
        "rigged": True,
        "skeleton_profile": "SkeletonProfileHumanoid",
        "bone_count": 27,
        "animations": ["idle", "walk", "psychic_push"],
        "meshes": [
            "CreepyGirlDark_Body",
            "CreepyGirlDark_Hair",
            "CreepyGirlDark_HairCards",
            "CreepyGirlDark_Eyes",
        ],
    }
    (MODEL_DIR / "asset_manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")


def main() -> int:
    clean_scene()
    bpy.context.scene.render.fps = FPS
    MODEL_DIR.mkdir(parents=True, exist_ok=True)

    body, eyes_mpfb = _create_child_base()
    lm = _measure_child_landmarks(body, eyes_mpfb)

    garments = _build_oversized_garments(body, lm)
    body_obj = _merge_body_and_garments(body, garments, lm)
    void_mat = _make_void_material("M_CreepyGirlDark_Void")
    body_obj.data.materials.clear()
    body_obj.data.materials.append(void_mat)

    hair_core, hair_cards = _build_shaggy_hair(body_obj, lm, void_mat)
    eyes_obj = _build_glowing_crimson_eyes(eyes_mpfb, lm)

    arm_obj = _build_rig_and_skin(body_obj, hair_core, hair_cards, eyes_obj, lm)
    _bake_idle(arm_obj)
    _bake_walk(arm_obj)
    _bake_psychic_push(arm_obj)

    bpy.context.scene.frame_set(0)
    _reset_pose(arm_obj)

    valid = {
        "CreepyGirlDark_Armature",
        "CreepyGirlDark_Body",
        "CreepyGirlDark_Hair",
        "CreepyGirlDark_HairCards",
        "CreepyGirlDark_Eyes",
    }
    total_tris = 0
    for obj in list(bpy.data.objects):
        if obj.name not in valid:
            bpy.data.objects.remove(obj, do_unlink=True)
        elif obj.type == "MESH":
            obj.data.name = obj.name
            obj.data.validate(clean_customdata=False)
            obj.data.update()
            obj.data.calc_loop_triangles()
            total_tris += len(obj.data.loop_triangles)

    export_godot_glb(
        filepath=TARGET_GLB,
        export_animations=True,
        apply_modifiers=False,
        export_morph=False,
        save_blend=False,
    )
    _write_godot_materials_and_manifest(total_tris)
    print(f"[build_creepy_girl_dark] Exported {TARGET_GLB} ({total_tris} tris, {len(arm_obj.data.bones)} bones)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
