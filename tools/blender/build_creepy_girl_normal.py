#!/usr/bin/env python3
"""Hero Character Builder & SkeletonProfileHumanoid Rigger for creepy_girl_normal (1.25m).

4-Stage Hero Pipeline:
1. Generates MPFB2 Caucasian child base (1.25m, barefoot, relaxed A-pose) + true 3D portrait
   shrinkwrap against `creepy_girl_normal_head_raw.glb` for exact child likeness.
2. Builds 2-layer sage-green eyes (matching Crimson Priestess), ginger eyelashes, teeth, tongue,
   2K delit freckled skin (`NormalMap` 0.22 + Forward+ SSS), and 52 ARKit + 6 lash blendshapes.
3. Builds tattered pale clinical hospital robe (V-neck below collarbone, relaxed A-pose sleeves,
   frayed ragged hem, weathered clinical linen 2K PBR) + bare child limbs/feet, plus full-coverage
   matte auburn root core & layered ALPHA_HASH copper-red wavy hair cards (NO clay hair!).
4. Builds 27-bone SkeletonProfileHumanoid + facial rig, max-4 skin weights, 60 FPS NLA clips
   (`idle`, `walk`, `psychic_push`), Godot 4 `.tres` materials + `asset_manifest.json`.
"""

from __future__ import annotations

import json
import math
import sys
from pathlib import Path
from typing import Dict, List, Optional, Tuple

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
from bl_ext.blender_org.mpfb.services.locationservice import LocationService
from bl_ext.blender_org.mpfb.services.targetservice import TargetService
from common.armature import add_bone, create_action, create_armature, push_action_to_nla
from common.exporter import clean_scene, export_godot_glb

SDK_ROOT = Path(__file__).resolve().parents[2]
MODEL_DIR = SDK_ROOT / "assets" / "models" / "creepy_girl_normal"
REF_DIR = MODEL_DIR / "references"

HEAD_RAW_GLB = REF_DIR / "creepy_girl_normal_head_raw.glb"
TARGET_GLB = MODEL_DIR / "creepy_girl_normal.glb"

REF_FRONT = REF_DIR / "creepy_girl_normal_ref_front.png"
REF_BACK = REF_DIR / "creepy_girl_normal_ref_back.png"
REF_SIDE = REF_DIR / "creepy_girl_normal_ref_side.png"
REF_DETAIL = REF_DIR / "creepy_girl_normal_ref_detail.png"
HEAD_CROP = REF_DIR / "creepy_girl_normal_head_crop.png"

TARGET_HEIGHT_M: float = 1.25
FPS: int = 60
EXCLUDED_AUTO_KEY_BONES = {"Root", "LeftEye", "RightEye", "Jaw", "Tongue_01", "Tongue_02"}

EXPECTED_MESHES: Tuple[str, ...] = (
    "CreepyGirlNormal_Head",
    "CreepyGirlNormal_Eye_L",
    "CreepyGirlNormal_Eye_R",
    "CreepyGirlNormal_Eyelashes",
    "CreepyGirlNormal_Teeth_Upper",
    "CreepyGirlNormal_Teeth_Lower",
    "CreepyGirlNormal_Tongue",
    "CreepyGirlNormal_Hair",
    "CreepyGirlNormal_HairCards",
    "CreepyGirlNormal_Outfit",
)

ARKIT_52: Tuple[str, ...] = (
    "browDownLeft", "browDownRight", "browInnerUp", "browOuterUpLeft", "browOuterUpRight",
    "cheekPuff", "cheekSquintLeft", "cheekSquintRight",
    "eyeBlinkLeft", "eyeBlinkRight",
    "eyeLookDownLeft", "eyeLookDownRight", "eyeLookInLeft", "eyeLookInRight",
    "eyeLookOutLeft", "eyeLookOutRight", "eyeLookUpLeft", "eyeLookUpRight",
    "eyeSquintLeft", "eyeSquintRight", "eyeWideLeft", "eyeWideRight",
    "jawForward", "jawLeft", "jawOpen", "jawRight",
    "mouthClose", "mouthDimpleLeft", "mouthDimpleRight", "mouthFrownLeft", "mouthFrownRight",
    "mouthFunnel", "mouthLeft", "mouthLowerDownLeft", "mouthLowerDownRight",
    "mouthPressLeft", "mouthPressRight", "mouthPucker", "mouthRight",
    "mouthRollLower", "mouthRollUpper", "mouthShrugLower", "mouthShrugUpper",
    "mouthSmileLeft", "mouthSmileRight", "mouthStretchLeft", "mouthStretchRight",
    "mouthUpperUpLeft", "mouthUpperUpRight",
    "noseSneerLeft", "noseSneerRight", "tongueOut",
)

LASH_SYNC_6: Tuple[str, ...] = (
    "eyeBlinkLeft", "eyeBlinkRight",
    "eyeWideLeft", "eyeWideRight",
    "eyeSquintLeft", "eyeSquintRight",
)


# ---------------------------------------------------------------------------
# Utilities
# ---------------------------------------------------------------------------

def _load_image_rgba(path: Path) -> np.ndarray:
    img = bpy.data.images.load(str(path), check_existing=False)
    w, h = img.size[0], img.size[1]
    arr = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4)
    arr = np.flipud(arr).copy()
    bpy.data.images.remove(img)
    return arr


def _load_image_rgb(path: Path) -> np.ndarray:
    return _load_image_rgba(path)[:, :, :3]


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


def _smoothstep(edge0: float, edge1: float, x: float) -> float:
    if abs(edge1 - edge0) < 1e-8:
        return 0.0
    t = max(0.0, min(1.0, (x - edge0) / (edge1 - edge0)))
    return t * t * (3.0 - 2.0 * t)


def _gauss(d: float, sigma: float) -> float:
    return math.exp(-0.5 * (d / max(sigma, 1e-6)) ** 2)


def _smooth_gaussian_3x3(arr: np.ndarray, passes: int = 3) -> np.ndarray:
    out = arr.copy()
    for _ in range(passes):
        p = np.pad(out, 1, mode="edge")
        out = (
            4.0 * p[1:-1, 1:-1]
            + 2.0 * (p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:])
            + (p[:-2, :-2] + p[:-2, 2:] + p[2:, :-2] + p[2:, 2:])
        ) / 16.0
    return out


def _sample_bilinear(img: np.ndarray, u: np.ndarray, v: np.ndarray) -> np.ndarray:
    h, w = img.shape[:2]
    x = np.clip(u, 0.0, 1.0) * (w - 1)
    y = np.clip(v, 0.0, 1.0) * (h - 1)
    x0 = np.floor(x).astype(np.int32)
    y0 = np.floor(y).astype(np.int32)
    x1 = np.minimum(x0 + 1, w - 1)
    y1 = np.minimum(y0 + 1, h - 1)
    fx = (x - x0)[:, None]
    fy = (y - y0)[:, None]
    return (
        img[y0, x0] * (1.0 - fx) * (1.0 - fy)
        + img[y0, x1] * fx * (1.0 - fy)
        + img[y1, x0] * (1.0 - fx) * fy
        + img[y1, x1] * fx * fy
    )


def _dilate_uv_map(arr: np.ndarray, cov_mask: np.ndarray, iters: int = 8) -> np.ndarray:
    out = arr.copy()
    cur = cov_mask.copy()
    for _ in range(iters):
        nxt = cur.copy()
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            sh = np.roll(np.roll(cur, dy, axis=0), dx, axis=1)
            sh_val = np.roll(np.roll(out, dy, axis=0), dx, axis=1)
            fill = (~nxt) & sh
            out[fill] = sh_val[fill]
            nxt = nxt | sh
        cur = nxt
    return out


def _make_pbr_material(
    name: str,
    albedo_path: Optional[Path] = None,
    normal_path: Optional[Path] = None,
    orm_path: Optional[Path] = None,
    base_color: Tuple[float, float, float, float] = (1.0, 1.0, 1.0, 1.0),
    roughness: float = 0.55,
    metallic: float = 0.0,
    sss: float = 0.0,
    coat: float = 0.0,
    normal_strength: float = 0.22,
    alpha_mode: str = "OPAQUE",
    double_sided: bool = False,
) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    mat.use_backface_culling = not double_sided
    nt = mat.node_tree
    nt.nodes.clear()

    out_node = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out_node.inputs["Surface"])

    bsdf.inputs["Base Color"].default_value = base_color
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    if sss > 0.0 and "Subsurface Weight" in bsdf.inputs:
        bsdf.inputs["Subsurface Weight"].default_value = sss
    if coat > 0.0 and "Coat Weight" in bsdf.inputs:
        bsdf.inputs["Coat Weight"].default_value = coat

    if albedo_path and albedo_path.exists():
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = bpy.data.images.load(str(albedo_path), check_existing=False)
        tex.image.colorspace_settings.name = "sRGB"
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
        if alpha_mode != "OPAQUE":
            nt.links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])

    if alpha_mode == "HASHED" and hasattr(mat, "blend_method"):
        mat.blend_method = "HASHED"
    elif alpha_mode == "BLEND" and hasattr(mat, "blend_method"):
        mat.blend_method = "BLEND"

    if orm_path and orm_path.exists():
        tex_orm = nt.nodes.new("ShaderNodeTexImage")
        tex_orm.image = bpy.data.images.load(str(orm_path), check_existing=False)
        tex_orm.image.colorspace_settings.name = "Non-Color"
        sep = nt.nodes.new("ShaderNodeSeparateColor")
        nt.links.new(tex_orm.outputs["Color"], sep.inputs["Color"])
        nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
        nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])

    if normal_path and normal_path.exists():
        tex_nrm = nt.nodes.new("ShaderNodeTexImage")
        tex_nrm.image = bpy.data.images.load(str(normal_path), check_existing=False)
        tex_nrm.image.colorspace_settings.name = "Non-Color"
        nrm_map = nt.nodes.new("ShaderNodeNormalMap")
        nrm_map.inputs["Strength"].default_value = normal_strength
        nt.links.new(tex_nrm.outputs["Color"], nrm_map.inputs["Color"])
        nt.links.new(nrm_map.outputs["Normal"], bsdf.inputs["Normal"])

    return mat


# ---------------------------------------------------------------------------
# Stage 1 & 2: MPFB2 Child Base (1.25m) + Portrait 3D Shrinkwrap + Head Split
# ---------------------------------------------------------------------------

def _create_mpfb_child_and_shrinkwrap() -> Tuple[bpy.types.Object, bpy.types.Object, Dict[str, bpy.types.Object]]:
    macro = TargetService.get_default_macro_info_dict()
    macro.update(
        {
            "gender": 0.0,
            "age": 0.22,
            "muscle": 0.16,
            "weight": 0.28,
            "proportions": 0.48,
            "height": 0.35,
            "cupsize": 0.0,
            "firmness": 0.5,
            "race": {"asian": 0.0, "caucasian": 1.0, "african": 0.0},
        }
    )
    bm_obj = HumanService.create_human(
        mask_helpers=True,
        detailed_helpers=True,
        extra_vertex_groups=True,
        feet_on_ground=True,
        scale=0.1,
        macro_detail_dict=macro,
    )

    mhclo_specs = (
        ("eyes", "high-poly/high-poly.mhclo"),
        ("eyelashes", "eyelashes01/eyelashes01.mhclo"),
        ("teeth", "teeth_base/teeth_base.mhclo"),
        ("tongue", "tongue01/tongue01.mhclo"),
    )
    fitted: Dict[str, bpy.types.Object] = {}
    for subdir, frag in mhclo_specs:
        apath = AssetService.find_asset_absolute_path(frag, subdir)
        if not apath:
            raise RuntimeError(f"Missing MPFB2 asset: {subdir}/{frag}")
        fitted[subdir] = HumanService.add_mhclo_asset(
            apath, bm_obj, asset_type=subdir.capitalize(), subdiv_levels=0
        )

    deps = bpy.context.evaluated_depsgraph_get()
    for obj in [bm_obj] + list(fitted.values()):
        eval_obj = obj.evaluated_get(deps)
        clean_mesh = bpy.data.meshes.new_from_object(eval_obj)
        old_mesh = obj.data
        obj.modifiers.clear()
        obj.shape_key_clear()
        obj.parent = None
        obj.matrix_world = Matrix.Identity(4)
        obj.data = clean_mesh
        bpy.data.meshes.remove(old_mesh)
        obj.data.update()

    # Scale to exact 1.25m, center X/Y, feet on Z=0
    verts = [v.co for v in bm_obj.data.vertices]
    min_z, max_z = min(c.z for c in verts), max(c.z for c in verts)
    cur_h = max(max_z - min_z, 1e-4)
    scale_f = TARGET_HEIGHT_M / cur_h
    mid_x = 0.5 * (min(c.x for c in verts) + max(c.x for c in verts))
    pelvis_ys = [
        c.y for c in verts
        if abs(c.x) < 0.08 and (min_z + 0.44 * cur_h) <= c.z <= (min_z + 0.54 * cur_h)
    ]
    mid_y = sum(pelvis_ys) / len(pelvis_ys) if pelvis_ys else 0.0

    for obj in [bm_obj] + list(fitted.values()):
        for v in obj.data.vertices:
            v.co.x = (v.co.x - mid_x) * scale_f
            v.co.y = (v.co.y - mid_y) * scale_f
            v.co.z = (v.co.z - min_z) * scale_f
        obj.data.update()

    # Re-normalize exact 1.25m height without inflating child head proportions
    verts = [v.co for v in bm_obj.data.vertices]
    min_z, max_z = min(c.z for c in verts), max(c.z for c in verts)
    scale_2 = TARGET_HEIGHT_M / max(max_z - min_z, 1e-4)
    for obj in [bm_obj] + list(fitted.values()):
        for v in obj.data.vertices:
            v.co.x *= scale_2
            v.co.y *= scale_2
            v.co.z = (v.co.z - min_z) * scale_2
        obj.data.update()

    eye_verts_pre = [v.co.z for v in fitted["eyes"].data.vertices]
    approx_eye_z = sum(eye_verts_pre) / max(1, len(eye_verts_pre))
    approx_chin_fallback = approx_eye_z - 0.072

    # Stage 2: True 3D Portrait Shrinkwrap onto `creepy_girl_normal_head_raw.glb`
    if HEAD_RAW_GLB.exists():
        bpy.ops.import_scene.gltf(filepath=str(HEAD_RAW_GLB))
        hraw = next((o for o in bpy.data.objects if o.type == "MESH" and o not in [bm_obj] + list(fitted.values())), None)
        if hraw is not None:
            mw = hraw.matrix_world.copy()
            hraw.parent = None
            hraw.matrix_world = Matrix.Identity(4)
            hraw.data.transform(mw)
            hverts = [v.co for v in hraw.data.vertices]
            hz_min, hz_max = min(c.z for c in hverts), max(c.z for c in hverts)
            hx_mid = 0.5 * (min(c.x for c in hverts) + max(c.x for c in hverts))
            hy_mid = 0.5 * (min(c.y for c in hverts) + max(c.y for c in hverts))

            mp_z_top = max(v.co.z for v in bm_obj.data.vertices if v.co.z > approx_eye_z)
            vg_lips_pre = bm_obj.vertex_groups.get("lips")
            lip_z_min = approx_eye_z - 0.048
            if vg_lips_pre:
                l_pre_idx = vg_lips_pre.index
                lip_zs = [v.co.z for v in bm_obj.data.vertices if any(g.group == l_pre_idx for g in v.groups)]
                if lip_zs:
                    lip_z_min = min(lip_zs)
            mp_chin = min(
                (v.co.z for v in bm_obj.data.vertices if abs(v.co.x) < 0.018 and v.co.y < 0.01 and (lip_z_min - 0.042) < v.co.z < (lip_z_min - 0.008)),
                default=approx_chin_fallback,
            )
            h_sf = (mp_z_top - (mp_chin - 0.04)) / max(hz_max - hz_min, 1e-4)
            for v in hraw.data.vertices:
                v.co.x = (v.co.x - hx_mid) * h_sf
                v.co.y = (v.co.y - hy_mid) * h_sf
                v.co.z = (v.co.z - hz_min) * h_sf + (mp_chin - 0.04)
            hraw.data.update()

            raw_nose_cands = [v.co for v in hraw.data.vertices if abs(v.co.x) < 0.015 and mp_chin + 0.025 < v.co.z < approx_eye_z - 0.004]
            mp_nose_cands = [v.co for v in bm_obj.data.vertices if abs(v.co.x) < 0.012 and (mp_chin + 0.022) < v.co.z < (approx_eye_z - 0.004)]
            if raw_nose_cands and mp_nose_cands:
                raw_nose = min(raw_nose_cands, key=lambda c: c.y)
                mp_nose = min(mp_nose_cands, key=lambda c: c.y)
                d_n = mp_nose - raw_nose
                for v in hraw.data.vertices:
                    v.co += d_n
                hraw.data.update()
                deps2 = bpy.context.evaluated_depsgraph_get()
                raw_bvh = BVHTree.FromObject(hraw, deps2)
                eye_ref_z = approx_eye_z
                for v in bm_obj.data.vertices:
                    p = v.co
                    if p.z > mp_chin - 0.01 and p.y < mp_nose.y + 0.095 and abs(p.x) < 0.072:
                        near_eye = (abs(abs(p.x) - 0.024) < 0.015) and (abs(p.z - eye_ref_z) < 0.011)
                        near_lip = (abs(p.x) < 0.026) and (abs(p.z - (mp_nose.z - 0.024)) < 0.012)
                        if not near_eye and not near_lip:
                            loc, _, _, dist = raw_bvh.find_nearest(p)
                            if loc is not None and dist < 0.018:
                                v.co = p.lerp(loc, 0.36)
                bm_obj.data.update()
            bpy.data.objects.remove(hraw, do_unlink=True)
            print("[creepy_girl_normal] Applied 3D portrait shrinkwrap to child head.")

    # Duplicate bm_obj -> Body (bare arms/hands/legs/feet) & Head (extends continuously inside robe V-neck)
    body_obj = bm_obj.copy()
    body_obj.data = bm_obj.data.copy()
    body_obj.name = "CreepyGirlNormal_BodyRaw"
    bpy.context.collection.objects.link(body_obj)

    vg_lips_h = bm_obj.vertex_groups.get("lips")
    lip_min_h = approx_eye_z - 0.048
    if vg_lips_h:
        l_h_idx = vg_lips_h.index
        lip_zs_h = [v.co.z for v in bm_obj.data.vertices if any(g.group == l_h_idx for g in v.groups)]
        if lip_zs_h:
            lip_min_h = min(lip_zs_h)
    chin_z_h = min(
        (v.co.z for v in bm_obj.data.vertices if abs(v.co.x) < 0.018 and v.co.y < 0.01 and (lip_min_h - 0.042) < v.co.z < (lip_min_h - 0.008)),
        default=approx_chin_fallback,
    )
    z_head_cut = chin_z_h - 0.140
    z_sh_trim = chin_z_h - 0.045
    neck_pts = [v.co for v in bm_obj.data.vertices if (chin_z_h - 0.065) <= v.co.z <= (chin_z_h - 0.025) and abs(v.co.x) < 0.055]
    neck_cy = sum(p.y for p in neck_pts) / float(len(neck_pts)) if neck_pts else 0.020

    bm_h = bmesh.new()
    bm_h.from_mesh(bm_obj.data)
    # Keep jaw, neck & upper chest continuous inside robe collar (down to z_head_cut)
    del_f = [
        f for f in bm_h.faces
        if f.calc_center_median().z < z_head_cut
        or (f.calc_center_median().z < z_sh_trim and abs(f.calc_center_median().x) > 0.066)
    ]
    bmesh.ops.delete(bm_h, geom=del_f, context="FACES")
    loose_v = [v for v in bm_h.verts if not v.link_faces]
    if loose_v:
        bmesh.ops.delete(bm_h, geom=loose_v, context="VERTS")
    for v in bm_h.verts:
        if v.co.z < z_head_cut + 0.020:
            t_tuck = _smoothstep(z_head_cut + 0.020, z_head_cut, v.co.z)
            v.co.x *= 1.0 - 0.12 * t_tuck
            v.co.y = neck_cy + (v.co.y - neck_cy) * (1.0 - 0.12 * t_tuck)
    for f in bm_h.faces:
        f.smooth = True
    bm_h.to_mesh(bm_obj.data)
    bm_h.free()

    bm_obj.name = "CreepyGirlNormal_Head"
    bm_obj.data.name = "CreepyGirlNormal_Head"
    bm_obj.data.update()
    return bm_obj, body_obj, fitted


def _measure_landmarks(
    head_obj: bpy.types.Object,
    body_obj: bpy.types.Object,
    eyes_obj: bpy.types.Object,
) -> Dict[str, Vector]:
    verts_h = [v.co.copy() for v in head_obj.data.vertices]
    verts_b = [v.co.copy() for v in body_obj.data.vertices]
    z_min, z_max = min(v.z for v in verts_h), max(v.z for v in verts_h)
    x_min, x_max = min(v.x for v in verts_h), max(v.x for v in verts_h)
    y_min, y_max = min(v.y for v in verts_h), max(v.y for v in verts_h)

    def _avg(pts: List[Vector], fb: Vector) -> Vector:
        return (sum(pts, Vector((0.0, 0.0, 0.0))) / float(len(pts))) if pts else fb

    l_eye_pts = [v.co for v in eyes_obj.data.vertices if v.co.x >= 0.0]
    r_eye_pts = [v.co for v in eyes_obj.data.vertices if v.co.x < 0.0]
    l_eye_c = _avg(l_eye_pts, Vector((0.024, -0.07, 1.14)))
    r_eye_c = _avg(r_eye_pts, Vector((-0.024, -0.07, 1.14)))
    eye_x = 0.5 * (abs(l_eye_c.x) + abs(r_eye_c.x))
    eye_y = 0.5 * (l_eye_c.y + r_eye_c.y)
    eye_z = 0.5 * (l_eye_c.z + r_eye_c.z)
    l_eye_c = Vector((eye_x, eye_y, eye_z))
    r_eye_c = Vector((-eye_x, eye_y, eye_z))

    vg_lips = head_obj.vertex_groups.get("lips")
    lip_pts: List[Vector] = []
    if vg_lips:
        l_idx = vg_lips.index
        lip_pts = [v.co.copy() for v in head_obj.data.vertices if any(g.group == l_idx for g in v.groups)]
    front_mid_lips = [p for p in lip_pts if abs(p.x) < 0.006]
    y_lip_front = min((p.y for p in front_mid_lips), default=y_min + 0.005)
    outer_mid_lips = [p for p in front_mid_lips if p.y < y_lip_front + 0.008]
    z_upper_lip_top = max((p.z for p in outer_mid_lips), default=eye_z - 0.044)
    z_lower_lip_bot = min((p.z for p in outer_mid_lips), default=eye_z - 0.064)
    z_mouth_slit = 0.5 * (z_upper_lip_top + z_lower_lip_bot) + 0.0008
    mouth_c = Vector((0.0, y_lip_front + 0.004, z_mouth_slit))

    nose_cands = [v for v in verts_h if abs(v.x) < 0.010 and (z_upper_lip_top + 0.005) < v.z < (eye_z - 0.006)]
    nose_tip = min(nose_cands, key=lambda v: v.y) if nose_cands else Vector((0.0, y_min, z_mouth_slit + 0.025))

    chin_cands = [
        v for v in verts_h
        if abs(v.x) < 0.015 and v.y < y_lip_front + 0.022 and (z_lower_lip_bot - 0.040) < v.z < (z_lower_lip_bot - 0.008)
    ]
    chin_pt = min(chin_cands, key=lambda v: v.z) if chin_cands else Vector((0.0, y_lip_front + 0.010, z_lower_lip_bot - 0.024))

    vg_ears = head_obj.vertex_groups.get("ears")
    ear_pts: List[Vector] = []
    if vg_ears:
        e_idx = vg_ears.index
        ear_pts = [v.co.copy() for v in head_obj.data.vertices if any(g.group == e_idx for g in v.groups)]
    ear_z = sum(p.z for p in ear_pts) / float(len(ear_pts)) if ear_pts else (eye_z - 0.012)
    ear_y = sum(p.y for p in ear_pts) / float(len(ear_pts)) if ear_pts else (0.5 * (y_min + y_max))

    neck_cands = [p for p in verts_h if (chin_pt.z - 0.065) <= p.z <= (chin_pt.z - 0.025) and abs(p.x) < 0.055]
    neck_y_val = sum(p.y for p in neck_cands) / float(len(neck_cands)) if neck_cands else 0.020
    neck_rx = max((abs(p.x) for p in neck_cands), default=0.042)
    neck_ry = max((abs(p.y - neck_y_val) for p in neck_cands), default=0.040)
    neck_y_pt = Vector((0.0, neck_y_val, chin_pt.z - 0.045))
    neck_radii_pt = Vector((neck_rx, neck_ry, chin_pt.z - 0.045))
    torso_pts = [v for v in verts_b if abs(v.x) < 0.06 and 0.65 <= v.z <= 1.02]
    torso_y = sum(v.y for v in torso_pts) / max(1, len(torso_pts))

    sh_pts = [v for v in verts_b if 0.095 < v.x < 0.145 and (chin_pt.z - 0.110) < v.z < (chin_pt.z - 0.005)]
    sh_tail = _avg(sh_pts, Vector((0.122, torso_y + 0.015, chin_pt.z - 0.060)))
    sh_head = Vector((0.036, sh_tail.y + 0.005, sh_tail.z + 0.012))

    el_pts = [v for v in verts_b if 0.175 < v.x < 0.245 and 0.70 < v.z < 0.92]
    el_pt = _avg(el_pts, Vector((0.215, 0.022, 0.800)))

    wr_pts = [v for v in verts_b if 0.255 < v.x < 0.345 and 0.58 < v.z < 0.78]
    wr_pt = _avg(wr_pts, Vector((0.300, -0.110, 0.675)))

    vg_fn = body_obj.vertex_groups.get("fingernails")
    fn_pts: List[Vector] = []
    if vg_fn:
        fn_pts = [
            v.co.copy() for v in body_obj.data.vertices
            if v.co.x > 0.0 and any(g.group == vg_fn.index and g.weight > 0.3 for g in v.groups)
        ]
    hd_tip = _avg(fn_pts, Vector((0.365, -0.155, 0.610)))

    knee_pts = [v for v in verts_b if v.x > 0.02 and 0.32 < v.z < 0.39]
    l_knee = _avg(knee_pts, Vector((0.082, torso_y - 0.012, 0.355)))
    ank_pts = [v for v in verts_b if v.x > 0.02 and 0.055 < v.z < 0.090]
    l_ank = _avg(ank_pts, Vector((0.105, torso_y + 0.008, 0.070)))
    l_hip = Vector((0.068, torso_y - 0.005, 0.650))

    foot_pts = [v for v in verts_b if v.x > 0.02 and v.z < 0.045]
    toe_y = min((v.y for v in foot_pts), default=l_ank.y - 0.115)
    l_ball = Vector((l_ank.x, l_ank.y - 0.065, 0.018))
    l_toe = Vector((l_ank.x, toe_y + 0.012, 0.014))

    print(
        f"[creepy_girl_normal] Landmarks: eye_z={eye_z:.3f}, chin_z={chin_pt.z:.3f}, "
        f"neck_r=({neck_rx:.3f},{neck_ry:.3f}), sh_l.z={sh_tail.z:.3f}, el_l.z={el_pt.z:.3f}, "
        f"wr_l.z={wr_pt.z:.3f}, hip_z={l_hip.z:.3f}, knee_z={l_knee.z:.3f}"
    )

    return {
        "bbox_min": Vector((x_min, y_min, z_min)),
        "bbox_max": Vector((x_max, y_max, z_max)),
        "mouth": mouth_c,
        "z_upper_lip_top": Vector((0.0, y_lip_front, z_upper_lip_top)),
        "z_lower_lip_bot": Vector((0.0, y_lip_front, z_lower_lip_bot)),
        "nose_tip": nose_tip,
        "left_eye": l_eye_c,
        "right_eye": r_eye_c,
        "chin": chin_pt,
        "ear_y": Vector((0.0, ear_y, ear_z)),
        "neck_y": neck_y_pt,
        "neck_radii": neck_radii_pt,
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


def _remap_head_uvs_to_2k_atlas(head_obj: bpy.types.Object) -> Tuple[np.ndarray, np.ndarray]:
    mesh = head_obj.data
    uv_data = mesh.uv_layers.active.data
    n_loops = len(uv_data)
    orig_uvs = np.empty((n_loops, 2), dtype=np.float32)
    is_main = np.zeros(n_loops, dtype=np.float32)

    for i in range(n_loops):
        u, v = uv_data[i].uv
        orig_uvs[i, 0] = u
        orig_uvs[i, 1] = v
        if u >= 0.60:
            is_main[i] = 1.0

    main_mask = is_main > 0.5
    other_mask = ~main_mask

    if np.any(main_mask):
        mu_min, mu_max = float(np.min(orig_uvs[main_mask, 0])), float(np.max(orig_uvs[main_mask, 0]))
        mv_min, mv_max = float(np.min(orig_uvs[main_mask, 1])), float(np.max(orig_uvs[main_mask, 1]))
        mu_span, mv_span = max(mu_max - mu_min, 1e-4), max(mv_max - mv_min, 1e-4)
        for i in np.where(main_mask)[0]:
            uv_data[i].uv = (
                0.04 + ((orig_uvs[i, 0] - mu_min) / mu_span) * 0.92,
                0.04 + ((orig_uvs[i, 1] - mv_min) / mv_span) * 0.92,
            )

    if np.any(other_mask):
        other_idx = np.where(other_mask)[0]
        neck_other = [i for i in other_idx if orig_uvs[i, 1] > 0.70]
        inner_other = [i for i in other_idx if orig_uvs[i, 1] <= 0.70]
        for group_idx, (u0_box, v0_box, span_box) in (
            (inner_other, (0.045, 0.045, 0.080)),
            (neck_other, (0.145, 0.045, 0.095)),
        ):
            if not group_idx:
                continue
            arr = orig_uvs[group_idx]
            ou_min, ou_max = float(np.min(arr[:, 0])), float(np.max(arr[:, 0]))
            ov_min, ov_max = float(np.min(arr[:, 1])), float(np.max(arr[:, 1]))
            ou_span, ov_span = max(ou_max - ou_min, 1e-4), max(ov_max - ov_min, 1e-4)
            for i in group_idx:
                uv_data[i].uv = (
                    u0_box + ((orig_uvs[i, 0] - ou_min) / ou_span) * span_box,
                    v0_box + ((orig_uvs[i, 1] - ov_min) / ov_span) * span_box,
                )
    mesh.update()
    return orig_uvs, is_main


def _build_seamless_face_textures(
    head_obj: bpy.types.Object,
    lm: Dict[str, Vector],
    orig_head_uvs: np.ndarray,
    is_main_island: np.ndarray,
    head_crop_img: np.ndarray,
    tex_size: int = 2048,
) -> Tuple[Path, Path, Path, np.ndarray]:
    face_alb_p = MODEL_DIR / "creepy_girl_normal_face_albedo.png"
    face_nrm_p = MODEL_DIR / "creepy_girl_normal_face_normal.png"
    face_orm_p = MODEL_DIR / "creepy_girl_normal_face_orm.png"

    mh_skin_path = Path(
        LocationService.get_user_data("skins/young_asian_female/young_lightskinned_female_diffuse3.png")
    )
    base_skin = _load_image_rgb(mh_skin_path)
    fh, fw = head_crop_img.shape[:2]

    ref_patch = head_crop_img[int(fh * 0.36) : int(fh * 0.43), int(fw * 0.46) : int(fw * 0.64)]
    ref_mean = np.median(ref_patch.reshape(-1, 3), axis=0)
    mh_patch = base_skin[int(tex_size * 0.25) : int(tex_size * 0.45), int(tex_size * 0.30) : int(tex_size * 0.48)]
    mh_mean = np.median(mh_patch.reshape(-1, 3), axis=0)
    gain = np.clip(ref_mean / np.maximum(mh_mean, 1e-3), 0.85, 1.35)
    skin_matched = np.clip(base_skin * gain[None, None, :], 0.0, 1.0)

    mesh = head_obj.data
    mesh.calc_loop_triangles()
    uv_layer = mesh.uv_layers.active.data

    pos_map = np.zeros((tex_size, tex_size, 3), dtype=np.float32)
    nrm_map = np.zeros((tex_size, tex_size, 3), dtype=np.float32)
    ear_map = np.zeros((tex_size, tex_size), dtype=np.float32)
    orig_uv_map = np.zeros((tex_size, tex_size, 2), dtype=np.float32)
    main_island_map = np.zeros((tex_size, tex_size), dtype=np.float32)
    cov_map = np.zeros((tex_size, tex_size), dtype=np.uint8)

    verts_co = np.array([v.co[:] for v in mesh.vertices], dtype=np.float32)
    verts_no = np.array([v.normal[:] for v in mesh.vertices], dtype=np.float32)

    ear_w = np.zeros(len(mesh.vertices), dtype=np.float32)
    vg_ears = head_obj.vertex_groups.get("ears")
    if vg_ears:
        e_idx = vg_ears.index
        for v in mesh.vertices:
            for g in v.groups:
                if g.group == e_idx:
                    ear_w[v.index] = max(ear_w[v.index], float(g.weight))

    for tri in mesh.loop_triangles:
        v_idx = tri.vertices
        l_idx = tri.loops
        u0, v0 = uv_layer[l_idx[0]].uv
        u1, v1 = uv_layer[l_idx[1]].uv
        u2, v2 = uv_layer[l_idx[2]].uv
        px0, py0 = u0 * (tex_size - 1), (1.0 - v0) * (tex_size - 1)
        px1, py1 = u1 * (tex_size - 1), (1.0 - v1) * (tex_size - 1)
        px2, py2 = u2 * (tex_size - 1), (1.0 - v2) * (tex_size - 1)
        min_x, max_x = max(0, int(math.floor(min(px0, px1, px2)))), min(tex_size - 1, int(math.ceil(max(px0, px1, px2))))
        min_y, max_y = max(0, int(math.floor(min(py0, py1, py2)))), min(tex_size - 1, int(math.ceil(max(py0, py1, py2))))
        if max_x < min_x or max_y < min_y:
            continue
        denom = (py1 - py2) * (px0 - px2) + (px2 - px1) * (py0 - py2)
        if abs(denom) < 1e-7:
            continue
        inv_d = 1.0 / denom
        xs = np.arange(min_x, max_x + 1, dtype=np.float32)
        ys = np.arange(min_y, max_y + 1, dtype=np.float32)
        gx, gy = np.meshgrid(xs, ys)
        w0 = ((py1 - py2) * (gx - px2) + (px2 - px1) * (gy - py2)) * inv_d
        w1 = ((py2 - py0) * (gx - px2) + (px0 - px2) * (gy - py2)) * inv_d
        w2 = 1.0 - w0 - w1
        inside = (w0 >= -0.002) & (w1 >= -0.002) & (w2 >= -0.002)
        if not np.any(inside):
            continue
        iy, ix = np.where(inside)
        b0, b1, b2 = w0[iy, ix][:, None], w1[iy, ix][:, None], w2[iy, ix][:, None]
        pos_map[min_y + iy, min_x + ix] = b0 * verts_co[v_idx[0]] + b1 * verts_co[v_idx[1]] + b2 * verts_co[v_idx[2]]
        nrm_map[min_y + iy, min_x + ix] = b0 * verts_no[v_idx[0]] + b1 * verts_no[v_idx[1]] + b2 * verts_no[v_idx[2]]
        ear_map[min_y + iy, min_x + ix] = b0[:, 0] * ear_w[v_idx[0]] + b1[:, 0] * ear_w[v_idx[1]] + b2[:, 0] * ear_w[v_idx[2]]
        orig_uv_map[min_y + iy, min_x + ix] = b0 * orig_head_uvs[l_idx[0]] + b1 * orig_head_uvs[l_idx[1]] + b2 * orig_head_uvs[l_idx[2]]
        main_island_map[min_y + iy, min_x + ix] = b0[:, 0] * is_main_island[l_idx[0]] + b1[:, 0] * is_main_island[l_idx[1]] + b2[:, 0] * is_main_island[l_idx[2]]
        cov_map[min_y + iy, min_x + ix] = 1

    ys_c, xs_c = np.where(cov_map > 0)
    raw_base_px = _sample_bilinear(skin_matched, orig_uv_map[ys_c, xs_c, 0], 1.0 - orig_uv_map[ys_c, xs_c, 1])
    warm_porcelain = np.clip(ref_mean * np.array([1.02, 0.99, 0.96], dtype=np.float32), 0.0, 1.0)
    base_px = 0.16 * raw_base_px + 0.84 * warm_porcelain[None, :]

    P = pos_map[ys_c, xs_c]
    N = nrm_map[ys_c, xs_c]
    N = N / np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-6)
    E = ear_map[ys_c, xs_c]
    M_main = main_island_map[ys_c, xs_c]
    neck_tone = warm_porcelain * 0.98

    z_eye = lm["left_eye"].z
    eye_x_3d = max(abs(lm["left_eye"].x), 0.022)
    z_keys = np.array(
        [
            lm["bbox_min"].z,
            lm["chin"].z,
            lm["z_lower_lip_bot"].z,
            lm["mouth"].z,
            lm["z_upper_lip_top"].z,
            lm["nose_tip"].z,
            z_eye,
            z_eye + 0.026,
            lm["bbox_max"].z,
        ],
        dtype=np.float32,
    )
    v_keys = np.array([0.870, 0.835, 0.750, 0.720, 0.700, 0.625, 0.503, 0.435, 0.270], dtype=np.float32)
    for i in range(1, len(z_keys)):
        if z_keys[i] <= z_keys[i - 1]:
            z_keys[i] = z_keys[i - 1] + 1e-4

    v_front = np.interp(P[:, 2], z_keys, v_keys)
    u_mid = 0.558
    u_scale = 0.106 / eye_x_3d
    u_front = u_mid + P[:, 0] * u_scale

    u_c = np.clip(u_front, 0.36, 0.76)
    c_front = _sample_bilinear(head_crop_img, u_c, np.clip(v_front, 0.27, 0.835))

    in_eye_band = (
        (np.abs(P[:, 0]) >= eye_x_3d * 0.42)
        & (np.abs(P[:, 0]) <= eye_x_3d * 1.48)
        & (np.abs(P[:, 2] - z_eye) <= 0.011)
        & (P[:, 1] < lm["ear_y"].y)
    )
    c_lum = 0.299 * c_front[:, 0] + 0.587 * c_front[:, 1] + 0.114 * c_front[:, 2]
    is_eye_px = (((c_front[:, 0] - c_front[:, 2]) < 0.06) & (c_front[:, 1] > 0.35)) | (c_lum < 0.28)
    w_eye_mask = np.where(in_eye_band & is_eye_px, 1.0, 0.0).astype(np.float32)[:, None]
    lid_skin = (warm_porcelain * np.array([0.96, 0.88, 0.85], dtype=np.float32))[None, :]
    c_front = c_front * (1.0 - w_eye_mask) + lid_skin * w_eye_mask

    # Gentle delighting across orbital under-eye shadows, side cheeks & under-chin (preserves freckles/brows/lips)
    ref_lum = float(0.299 * ref_mean[0] + 0.587 * ref_mean[1] + 0.114 * ref_mean[2])
    c_lum2 = 0.299 * c_front[:, 0] + 0.587 * c_front[:, 1] + 0.114 * c_front[:, 2]
    excl_lip = np.exp(-0.5 * ((P[:, 0] / 0.036) ** 2 + ((P[:, 2] - lm["mouth"].z) / 0.012) ** 2))
    excl_nos = np.exp(-0.5 * ((P[:, 0] / 0.016) ** 2 + ((P[:, 2] - (lm["nose_tip"].z - 0.004)) / 0.008) ** 2))
    excl_brow = np.exp(-0.5 * (((np.abs(P[:, 0]) - eye_x_3d) / (eye_x_3d * 0.55)) ** 2 + ((P[:, 2] - (z_eye + 0.025)) / 0.010) ** 2))
    w_prot = np.clip(np.maximum(np.maximum(excl_lip, excl_nos), excl_brow), 0.0, 1.0)
    w_shadow = np.where(c_lum2 < ref_lum * 0.90, np.clip((ref_lum * 0.93) / np.maximum(c_lum2, 1e-3), 1.0, 1.35) - 1.0, 0.0).astype(np.float32)
    c_front = np.clip(c_front * (1.0 + (1.0 - w_prot) * w_shadow)[:, None], 0.0, 1.0)

    z_face_mid = 0.5 * (z_eye + lm["mouth"].z) + 0.008
    nx_n = P[:, 0] / (eye_x_3d * 2.05)
    nz_n = (P[:, 2] - z_face_mid) / np.where(P[:, 2] < z_face_mid, 0.095, 0.108).astype(np.float32)
    r_oval = np.sqrt(nx_n * nx_n + nz_n * nz_n)
    w_oval = np.clip(1.0 - np.clip((r_oval - 0.72) / 0.30, 0.0, 1.0), 0.0, 1.0)
    w_oval = w_oval * w_oval * (3.0 - 2.0 * w_oval)

    w_nrm = 1.0 - np.clip((np.abs(N[:, 0]) - 0.52) / 0.32, 0.0, 1.0)
    w_nrm = w_nrm * w_nrm * (3.0 - 2.0 * w_nrm)
    w_y = np.clip((lm["ear_y"].y - 0.014 - P[:, 1]) / 0.028, 0.0, 1.0)
    w_ear_ex = np.clip(1.0 - E * 4.0, 0.0, 1.0)
    w_above_chin = np.clip((P[:, 2] - (lm["chin"].z - 0.008)) / 0.026, 0.0, 1.0)
    w_above_chin = w_above_chin * w_above_chin * (3.0 - 2.0 * w_above_chin)
    w_face = w_oval * w_nrm * w_y * w_ear_ex * (M_main > 0.5).astype(np.float32) * w_above_chin

    blended = base_px * (1.0 - w_face[:, None]) + c_front * w_face[:, None]

    # Subtle upper lashline + arched copper-ginger eyebrows matching ref_detail.png
    ax = np.abs(P[:, 0])
    lid_z = z_eye + 0.0055
    lid_lat = np.clip((ax - eye_x_3d * 0.48) / 0.006, 0.0, 1.0) * np.clip((eye_x_3d * 1.40 - ax) / 0.007, 0.0, 1.0)
    w_lashline = lid_lat * np.exp(-0.5 * ((P[:, 2] - lid_z) / 0.0014) ** 2) * w_face
    lash_col = np.array([0.42, 0.22, 0.14], dtype=np.float32)
    blended = blended * (1.0 - 0.28 * w_lashline[:, None]) + lash_col[None, :] * (0.28 * w_lashline[:, None])

    brow_t = np.clip((ax - eye_x_3d * 0.42) / (eye_x_3d * 0.98), 0.0, 1.0)
    brow_arch_z = z_eye + 0.0175 + 0.0030 * np.sin(brow_t * math.pi * 0.88)
    brow_lat = np.clip((ax - eye_x_3d * 0.40) / 0.006, 0.0, 1.0) * np.clip((eye_x_3d * 1.42 - ax) / 0.008, 0.0, 1.0)
    w_brow = brow_lat * np.exp(-0.5 * ((P[:, 2] - brow_arch_z) / 0.0024) ** 2) * w_face
    brow_col = np.array([0.42, 0.17, 0.075], dtype=np.float32)
    blended = blended * (1.0 - 0.62 * w_brow[:, None]) + brow_col[None, :] * (0.62 * w_brow[:, None])

    # Subtle recessed scalp tint ONLY on upper crown & back behind ears (never visible on forehead/jaw)
    skull_h = max(float(lm["bbox_max"].z - z_eye), 0.085)
    w_root_top = np.clip((P[:, 2] - (z_eye + 0.58 * skull_h)) / 0.022, 0.0, 1.0) * np.clip((P[:, 1] - (-0.082)) / 0.030, 0.0, 1.0)
    w_root_back = np.clip((P[:, 1] - (lm["ear_y"].y + 0.016)) / 0.024, 0.0, 1.0) * np.clip((P[:, 2] - (z_eye - 0.055)) / 0.030, 0.0, 1.0)
    w_root = np.maximum(w_root_top, w_root_back) * 0.65 * (1.0 - np.clip(E * 4.0, 0.0, 1.0)) * M_main
    auburn_root = np.array([0.48, 0.18, 0.065], dtype=np.float32)
    blended = blended * (1.0 - w_root[:, None]) + auburn_root[None, :] * w_root[:, None]

    in_oral = (
        (M_main < 0.5)
        & (P[:, 2] >= lm["chin"].z + 0.012)
        & (P[:, 2] < lm["nose_tip"].z - 0.008)
        & (np.abs(P[:, 0]) < 0.032)
        & (P[:, 1] > lm["mouth"].y + 0.004)
    )
    oral_dark = np.array([0.28, 0.13, 0.13], dtype=np.float32)
    blended = np.where(in_oral[:, None], 0.35 * blended + 0.65 * oral_dark[None, :], blended)

    face_alb = np.full((tex_size, tex_size, 3), neck_tone[None, None, :], dtype=np.float32)
    face_alb[ys_c, xs_c] = np.clip(blended, 0.0, 1.0)
    face_alb = _dilate_uv_map(face_alb, cov_map > 0, iters=8)
    _save_image(face_alb_p, face_alb)

    lum_f = 0.299 * face_alb[:, :, 0] + 0.587 * face_alb[:, :, 1] + 0.114 * face_alb[:, :, 2]
    hf = _smooth_gaussian_3x3(lum_f, passes=4) * 0.020
    gx, gy = np.gradient(hf, axis=1) * 1.1, np.gradient(hf, axis=0) * 1.1
    face_nrm = np.stack(
        [np.clip(-gx * 0.5 + 0.5, 0.0, 1.0), np.clip(-gy * 0.5 + 0.5, 0.0, 1.0), np.full((tex_size, tex_size), 0.996, dtype=np.float32)],
        axis=2,
    )
    _save_image(face_nrm_p, face_nrm)

    orm = np.zeros((tex_size, tex_size, 3), dtype=np.float32)
    orm[:, :, 0] = 0.96
    orm[:, :, 1] = 0.54
    mouth_np = np.array(lm["mouth"][:], dtype=np.float32)
    nose_np = np.array(lm["nose_tip"][:], dtype=np.float32)
    r_px = np.full(len(ys_c), 0.54, dtype=np.float32)
    r_px = np.where(np.linalg.norm(P - nose_np[None, :], axis=1) < 0.022, 0.44, r_px)
    r_px = np.where(np.linalg.norm(P - mouth_np[None, :], axis=1) < 0.020, 0.36, r_px)
    orm[ys_c, xs_c, 0] = np.clip(0.88 + 0.12 * lum_f[ys_c, xs_c] - 0.06 * E, 0.78, 1.0)
    orm[ys_c, xs_c, 1] = r_px
    _save_image(face_orm_p, orm)

    return face_alb_p, face_nrm_p, face_orm_p, warm_porcelain


def _build_light_green_eyes(eyes_obj: bpy.types.Object) -> Tuple[bpy.types.Object, bpy.types.Object]:
    eye_alb_p = MODEL_DIR / "creepy_girl_normal_eye_albedo.png"
    eye_orm_p = MODEL_DIR / "creepy_girl_normal_eye_orm.png"

    sz = 1024
    yy, xx = np.mgrid[0:sz, 0:sz].astype(np.float32) / float(sz)
    dx, dy = xx - 0.5, yy - 0.5
    r = np.sqrt(dx * dx + dy * dy)
    ang = np.arctan2(dy, dx)

    img = np.zeros((sz, sz, 3), dtype=np.float32)
    img[:, :, 0], img[:, :, 1], img[:, :, 2] = 0.95, 0.93, 0.91

    iris_r, pupil_r = 0.238, 0.068
    f1 = 0.5 + 0.5 * np.sin(ang * 44.0 + 1.4 * np.sin(r * 55.0))
    f2 = 0.5 + 0.5 * np.sin(ang * 96.0 + 0.9 * np.cos(r * 80.0))
    f3 = 0.5 + 0.5 * np.cos(ang * 168.0 - r * 35.0)
    fiber = 0.45 * f1 + 0.35 * f2 + 0.20 * f3

    col_amber = np.array([0.48, 0.48, 0.30], dtype=np.float32)
    col_green_hi = np.array([0.45, 0.56, 0.40], dtype=np.float32)
    col_green_lo = np.array([0.26, 0.40, 0.27], dtype=np.float32)
    col_limbal = np.array([0.13, 0.21, 0.14], dtype=np.float32)

    iris_rgb = col_green_lo[None, None, :] * (1.0 - fiber[:, :, None]) + col_green_hi[None, None, :] * fiber[:, :, None]
    coll_r = 0.112 + 0.008 * np.sin(ang * 13.0)
    w_amb = np.exp(-0.5 * (np.maximum(0.0, r - pupil_r) / 0.035) ** 2) * (1.0 - np.clip((r - coll_r) / 0.022, 0.0, 1.0))
    iris_rgb = iris_rgb * (1.0 - 0.45 * w_amb[:, :, None]) + col_amber[None, None, :] * (0.45 * w_amb[:, :, None])
    w_limb = np.clip((r - 0.178) / 0.026, 0.0, 1.0)
    iris_rgb = iris_rgb * (1.0 - 0.80 * w_limb[:, :, None]) + col_limbal[None, None, :] * (0.80 * w_limb[:, :, None])

    iris_a = 1.0 - np.clip((r - (iris_r - 0.004)) / 0.014, 0.0, 1.0)
    iris_a = iris_a * iris_a * (3.0 - 2.0 * iris_a)
    img = img * (1.0 - iris_a[:, :, None]) + iris_rgb * iris_a[:, :, None]

    pup_a = 1.0 - np.clip((r - (pupil_r - 0.003)) / 0.006, 0.0, 1.0)
    img = img * (1.0 - pup_a[:, :, None]) + np.array([0.018, 0.018, 0.018], dtype=np.float32)[None, None, :] * pup_a[:, :, None]

    canthus = np.array([0.86, 0.69, 0.63], dtype=np.float32)
    periph = np.clip((r - 0.34) / 0.14, 0.0, 1.0)[:, :, None]
    img = img * (1.0 - 0.60 * periph) + canthus[None, None, :] * (0.60 * periph)
    lid_sh = 1.0 - 0.25 * np.clip((-dy - 0.02) / 0.19, 0.0, 1.0)
    img = np.clip(img * lid_sh[:, :, None], 0.0, 1.0)
    _save_image(eye_alb_p, img)

    orm = np.zeros((sz, sz, 3), dtype=np.float32)
    orm[:, :, 0] = 0.96
    orm[:, :, 1] = np.where(r < iris_r, 0.04, 0.12)
    _save_image(eye_orm_p, orm)

    eye_mat = _make_pbr_material("M_creepy_girl_normal_Eye", albedo_path=eye_alb_p, orm_path=eye_orm_p, roughness=0.05, coat=0.95)

    out_eyes: List[bpy.types.Object] = []
    for name, keep_left in (("CreepyGirlNormal_Eye_L", True), ("CreepyGirlNormal_Eye_R", False)):
        ec = eyes_obj.copy()
        ec.data = eyes_obj.data.copy()
        ec.name = name
        ec.data.name = name
        bpy.context.collection.objects.link(ec)

        bm = bmesh.new()
        bm.from_mesh(ec.data)
        del_f = [f for f in bm.faces if (f.calc_center_median().x < 0.0 if keep_left else f.calc_center_median().x >= 0.0)]
        bmesh.ops.delete(bm, geom=del_f, context="FACES")
        loose = [v for v in bm.verts if not v.link_faces]
        if loose:
            bmesh.ops.delete(bm, geom=loose, context="VERTS")

        pts = [v.co.copy() for v in bm.verts]
        center = sum(pts, Vector((0.0, 0.0, 0.0))) / float(len(pts))
        r_max = max(max(abs(p.x - center.x) for p in pts), max(abs(p.z - center.z) for p in pts), 0.011)
        medial_dx = -0.0008 if keep_left else 0.0008
        uv_l = bm.loops.layers.uv.verify()
        for v in bm.verts:
            rel = v.co - center
            v.co = Vector((center.x + rel.x * 0.96 + medial_dx, center.y + rel.y * 0.99 - 0.0003, center.z + rel.z * 0.99))
        for f in bm.faces:
            f.smooth = True
            for loop in f.loops:
                rel = loop.vert.co - center
                u = 0.5 + (rel.x / (r_max * 2.15))
                v_uv = 0.5 + (rel.z / (r_max * 2.15))
                if rel.y > 0.003:
                    u, v_uv = 0.06, 0.06
                loop[uv_l].uv = (max(0.01, min(0.99, u)), max(0.01, min(0.99, v_uv)))
        bm.to_mesh(ec.data)
        bm.free()
        ec.data.materials.clear()
        ec.data.materials.append(eye_mat)
        ec.data.update()
        out_eyes.append(ec)

    bpy.data.objects.remove(eyes_obj, do_unlink=True)
    return out_eyes[0], out_eyes[1]


def _build_ginger_eyelashes(lash_obj: bpy.types.Object) -> bpy.types.Object:
    lash_alb_p = MODEL_DIR / "creepy_girl_normal_lash_albedo.png"
    mh_lash_tex = Path(LocationService.get_user_data("eyelashes/eyelashes01/eyelashes01.png"))
    if mh_lash_tex.exists():
        src = _load_image_rgba(mh_lash_tex)
        lum = 0.299 * src[:, :, 0] + 0.587 * src[:, :, 1] + 0.114 * src[:, :, 2]
        alpha = np.where(np.std(src[:, :, 3]) > 0.05, src[:, :, 3], 1.0 - lum)
        rgba = np.zeros_like(src)
        rgba[:, :, 0], rgba[:, :, 1], rgba[:, :, 2] = 0.34, 0.14, 0.07
        rgba[:, :, 3] = np.clip(alpha * 1.15, 0.0, 1.0)
    else:
        sz = 512
        yy, xx = np.mgrid[0:sz, 0:sz].astype(np.float32) / float(sz)
        rgba = np.zeros((sz, sz, 4), dtype=np.float32)
        rgba[:, :, :3] = np.array([0.34, 0.14, 0.07], dtype=np.float32)
        rgba[:, :, 3] = np.clip(np.power(0.5 + 0.5 * np.sin(xx * math.pi * 56.0), 2.2) * (1.0 - yy * 0.95), 0.0, 1.0)
    _save_image(lash_alb_p, rgba)

    lash_mat = _make_pbr_material("M_creepy_girl_normal_Eyelashes", albedo_path=lash_alb_p, roughness=0.50, alpha_mode="HASHED", double_sided=True)
    lash_obj.name = "CreepyGirlNormal_Eyelashes"
    lash_obj.data.name = "CreepyGirlNormal_Eyelashes"
    for p in lash_obj.data.polygons:
        p.use_smooth = True
    lash_obj.data.materials.clear()
    lash_obj.data.materials.append(lash_mat)
    lash_obj.data.update()
    return lash_obj


def _build_mouth_assets(
    teeth_obj: bpy.types.Object,
    tongue_obj: bpy.types.Object,
    lm: Dict[str, Vector],
) -> Tuple[bpy.types.Object, bpy.types.Object, bpy.types.Object]:
    mouth_alb_p = MODEL_DIR / "creepy_girl_normal_mouth_albedo.png"
    tongue_alb_p = MODEL_DIR / "creepy_girl_normal_tongue_albedo.png"
    mh_t = Path(LocationService.get_user_data("teeth/teeth_base/teeth_base_diffuse.png"))
    mh_g = Path(LocationService.get_user_data("tongue/tongue01/tongue01_diffuse.png"))
    if mh_t.exists():
        _save_image(mouth_alb_p, _load_image_rgb(mh_t))
    else:
        _save_image(mouth_alb_p, np.full((256, 256, 3), np.array([0.88, 0.85, 0.80], dtype=np.float32), dtype=np.float32))
    if mh_g.exists():
        _save_image(tongue_alb_p, _load_image_rgb(mh_g))
    else:
        _save_image(tongue_alb_p, np.full((256, 256, 3), np.array([0.65, 0.30, 0.30], dtype=np.float32), dtype=np.float32))

    mat_t = _make_pbr_material("M_creepy_girl_normal_Mouth", albedo_path=mouth_alb_p, roughness=0.25)
    mat_g = _make_pbr_material("M_creepy_girl_normal_Tongue", albedo_path=tongue_alb_p, roughness=0.45)

    for v in teeth_obj.data.vertices:
        v.co.y += 0.004
    teeth_obj.data.update()

    z_split = lm["mouth"].z
    out_t: List[bpy.types.Object] = []
    for name, keep_upper in (("CreepyGirlNormal_Teeth_Upper", True), ("CreepyGirlNormal_Teeth_Lower", False)):
        tc = teeth_obj.copy()
        tc.data = teeth_obj.data.copy()
        tc.name = name
        tc.data.name = name
        bpy.context.collection.objects.link(tc)
        bm = bmesh.new()
        bm.from_mesh(tc.data)
        del_f = [f for f in bm.faces if (f.calc_center_median().z < z_split if keep_upper else f.calc_center_median().z >= z_split)]
        bmesh.ops.delete(bm, geom=del_f, context="FACES")
        loose = [v for v in bm.verts if not v.link_faces]
        if loose:
            bmesh.ops.delete(bm, geom=loose, context="VERTS")
        for f in bm.faces:
            f.smooth = True
        bm.to_mesh(tc.data)
        bm.free()
        tc.data.materials.clear()
        tc.data.materials.append(mat_t)
        tc.data.update()
        out_t.append(tc)

    bpy.data.objects.remove(teeth_obj, do_unlink=True)
    tongue_obj.name = "CreepyGirlNormal_Tongue"
    tongue_obj.data.name = "CreepyGirlNormal_Tongue"
    for p in tongue_obj.data.polygons:
        p.use_smooth = True
    tongue_obj.data.materials.clear()
    tongue_obj.data.materials.append(mat_g)
    tongue_obj.data.update()
    return out_t[0], out_t[1], tongue_obj


def _bake_arkit_52(head_obj: bpy.types.Object, lash_obj: bpy.types.Object, lm: Dict[str, Vector]) -> None:
    head_obj.shape_key_clear()
    head_obj.shape_key_add(name="Basis", from_mix=False)
    head_obj.data.shape_keys.use_relative = True
    lash_obj.shape_key_clear()
    lash_obj.shape_key_add(name="Basis", from_mix=False)
    lash_obj.data.shape_keys.use_relative = True

    le, re, mc, nt, chin = lm["left_eye"], lm["right_eye"], lm["mouth"], lm["nose_tip"], lm["chin"]
    eye_x = max(abs(le.x), 0.025)
    jaw_pivot = Vector((0.0, lm["ear_y"].y + 0.010, lm["ear_y"].z - 0.018))
    brow_z = le.z + 0.025
    neck_freeze_z = lm["bbox_min"].z + 0.008
    mouth_hw = 0.032

    def _delta(shape: str, p: Vector) -> Vector:
        if p.y > lm["ear_y"].y + 0.01 or p.z < neck_freeze_z:
            return Vector((0.0, 0.0, 0.0))
        d = Vector((0.0, 0.0, 0.0))
        is_left = shape.endswith("Left")
        ec = le if is_left else re
        sx = 1.0 if is_left else -1.0

        if shape in ("eyeBlinkLeft", "eyeBlinkRight"):
            w = _gauss((p - ec).length, eye_x * 0.45)
            d.z += (-0.0085 if p.z >= ec.z - 0.002 else 0.0022) * w
        elif shape in ("eyeWideLeft", "eyeWideRight"):
            w = _gauss((p - ec).length, eye_x * 0.45)
            d.z += (0.0055 if p.z >= ec.z else -0.0020) * w
        elif shape in ("eyeSquintLeft", "eyeSquintRight"):
            w = _gauss((p - (ec + Vector((0.0, 0.0, -0.008)))).length, eye_x * 0.48)
            d.z += 0.0044 * w
            d.y -= 0.0014 * w
        elif shape.startswith("eyeLook"):
            w = _gauss((p - ec).length, eye_x * 0.40)
            if "Down" in shape:
                d.z -= 0.0032 * w
            elif "Up" in shape:
                d.z += 0.0032 * w
            elif "In" in shape:
                d.x -= sx * 0.0028 * w
            elif "Out" in shape:
                d.x += sx * 0.0028 * w
        elif shape == "jawOpen" and p.z < mc.z - 0.0005:
            # Strict lower-lip split prevents stretching upper lip down across teeth
            w = (
                _smoothstep(mc.z - 0.0005, mc.z - 0.0045, p.z)
                * _smoothstep(lm["ear_y"].y + 0.005, chin.y + 0.015, p.y)
                * _smoothstep(0.068, 0.036, abs(p.x))
                * _smoothstep(neck_freeze_z, neck_freeze_z + 0.015, p.z)
            )
            rot = Matrix.Rotation(math.radians(9.5), 3, "X")
            d = ((jaw_pivot + rot @ (p - jaw_pivot)) - p) * w
        elif shape == "jawForward":
            d.y -= 0.0075 * _smoothstep(mc.z + 0.002, chin.z, p.z)
        elif shape in ("jawLeft", "jawRight"):
            d.x += (0.0075 if shape == "jawLeft" else -0.0075) * _smoothstep(mc.z + 0.002, chin.z, p.z)
        elif shape == "mouthClose":
            w = _gauss((p - mc).length, 0.026)
            d.z += (0.0052 if p.z < mc.z else -0.0028) * w
        elif shape in ("mouthFunnel", "mouthPucker"):
            w = _gauss((p - mc).length, 0.028)
            d.x -= p.x * (0.36 if shape == "mouthPucker" else 0.24) * w
            d.y -= (0.0095 if shape == "mouthPucker" else 0.008) * w
        elif shape in ("mouthLeft", "mouthRight"):
            d.x += (0.0085 if shape == "mouthLeft" else -0.0085) * _gauss((p - mc).length, 0.032)
        elif shape in ("mouthSmileLeft", "mouthSmileRight"):
            corner = Vector((sx * mouth_hw, mc.y + 0.005, mc.z + 0.001))
            w = _gauss((p - corner).length, 0.022) * _smoothstep(0.008, mouth_hw * 0.72, abs(p.x))
            d.x += sx * 0.0055 * w
            d.z += 0.0060 * w
            d.y += 0.0052 * w
        elif shape in ("mouthFrownLeft", "mouthFrownRight"):
            w = _gauss((p - Vector((sx * mouth_hw * 0.85, mc.y, mc.z))).length, 0.024)
            d.z -= 0.0060 * w
        elif shape in ("mouthDimpleLeft", "mouthDimpleRight"):
            w = _gauss((p - Vector((sx * mouth_hw * 1.05, mc.y, mc.z))).length, 0.020)
            d.x += sx * 0.0040 * w
            d.y += 0.0048 * w
        elif shape in ("mouthStretchLeft", "mouthStretchRight"):
            w = _gauss((p - Vector((sx * mouth_hw * 0.85, mc.y, mc.z))).length, 0.026)
            d.x += sx * 0.0085 * w
        elif shape in ("mouthRollLower", "mouthRollUpper"):
            lz = mc.z - 0.005 if "Lower" in shape else mc.z + 0.005
            w = _gauss((p - Vector((0.0, mc.y, lz))).length, 0.022)
            d.y += 0.0048 * w
            d.z += (0.0028 if "Lower" in shape else -0.0028) * w
        elif shape in ("mouthShrugLower", "mouthShrugUpper"):
            lz = mc.z - 0.005 if "Lower" in shape else mc.z + 0.005
            w = _gauss((p - Vector((0.0, mc.y, lz))).length, 0.024)
            d.z += 0.0048 * w
        elif shape in ("mouthPressLeft", "mouthPressRight"):
            w = _gauss((p - Vector((sx * 0.018, mc.y, mc.z))).length, 0.020)
            d.y += 0.0032 * w
        elif shape in ("mouthUpperUpLeft", "mouthUpperUpRight"):
            w = _gauss((p - Vector((sx * 0.015, mc.y, mc.z + 0.005))).length, 0.020) * _smoothstep(mc.z - 0.001, mc.z + 0.003, p.z)
            d.z += 0.0055 * w
        elif shape in ("mouthLowerDownLeft", "mouthLowerDownRight"):
            w = _gauss((p - Vector((sx * 0.015, mc.y, mc.z - 0.006))).length, 0.020) * _smoothstep(mc.z + 0.001, mc.z - 0.004, p.z)
            d.z -= 0.0072 * w
        elif shape == "browInnerUp":
            d.z += 0.0080 * _gauss((p - Vector((0.0, le.y - 0.015, brow_z))).length, eye_x * 0.65)
        elif shape in ("browDownLeft", "browDownRight"):
            w = _gauss((p - Vector((sx * eye_x * 0.85, le.y - 0.015, brow_z))).length, eye_x * 0.55)
            d.z -= 0.0070 * w
        elif shape in ("browOuterUpLeft", "browOuterUpRight"):
            d.z += 0.0075 * _gauss((p - Vector((sx * eye_x * 1.25, le.y - 0.008, brow_z))).length, eye_x * 0.52)
        elif shape == "cheekPuff":
            w = max(
                _gauss((p - Vector((0.055, mc.y + 0.018, mc.z + 0.016))).length, 0.032),
                _gauss((p - Vector((-0.055, mc.y + 0.018, mc.z + 0.016))).length, 0.032),
            )
            d.x += (1.0 if p.x >= 0.0 else -1.0) * 0.009 * w
            d.y -= 0.007 * w
        elif shape in ("cheekSquintLeft", "cheekSquintRight"):
            w = _gauss((p - Vector((sx * eye_x * 1.15, ec.y - 0.006, ec.z - 0.024))).length, 0.028)
            d.z += 0.0060 * w
        elif shape in ("noseSneerLeft", "noseSneerRight"):
            d.z += 0.0052 * _gauss((p - Vector((sx * 0.018, nt.y + 0.008, nt.z + 0.004))).length, 0.020)
        elif shape == "tongueOut":
            d.z -= 0.0022 * _gauss((p - mc).length, 0.020)
        return d

    for name in ARKIT_52:
        sk = head_obj.shape_key_add(name=name, from_mix=False)
        sk.value = 0.0
        for i, v in enumerate(head_obj.data.vertices):
            sk.data[i].co = v.co + _delta(name, v.co)
    head_obj.active_shape_key_index = 0

    for name in LASH_SYNC_6:
        sk = lash_obj.shape_key_add(name=name, from_mix=False)
        sk.value = 0.0
        for i, v in enumerate(lash_obj.data.vertices):
            sk.data[i].co = v.co + _delta(name, v.co)
    lash_obj.active_shape_key_index = 0


# ---------------------------------------------------------------------------
# Stage 3: Tattered Clinical Hospital Robe + Bare Limbs + Alpha-Hash Red Hair
# ---------------------------------------------------------------------------

def _pt_seg_dist(p: Vector, a: Vector, b: Vector) -> Tuple[float, float]:
    ab = b - a
    l2 = ab.length_squared
    if l2 < 1e-10:
        return (p - a).length, 0.0
    t = max(0.0, min(1.0, (p - a).dot(ab) / l2))
    return (p - (a + ab * t)).length, t


def _build_lofted_tube(
    bm: bmesh.types.BMesh,
    rings: List[List[Vector]],
    uv_layer: bmesh.types.BMLayerItem,
) -> None:
    ring_verts: List[List[bmesh.types.BMVert]] = [[bm.verts.new(p) for p in pts] for pts in rings]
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


def _build_hospital_robe_and_body(
    body_obj: bpy.types.Object,
    lm: Dict[str, Vector],
    skin_tone: np.ndarray,
) -> bpy.types.Object:
    """Build tattered pale clinical hospital robe (V-neck below collarbone, A-pose sleeves, ragged hem) + bare child limbs."""
    torso_y = lm["torso_y"].y
    sh_l = lm["sh_l"]
    el_l = lm["el_l"]
    arm_dir = (el_l - sh_l).normalized()

    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()
    n_seg = 32
    part_faces: Dict[str, List[int]] = {}

    def _tag_new_faces(start_idx: int, tag_name: str) -> None:
        bm.faces.ensure_lookup_table()
        bm.faces.index_update()
        part_faces.setdefault(tag_name, []).extend(f.index for f in bm.faces[start_idx:])

    # 1. Draped V-neck clinical hospital gown torso (collar seals tightly inside neck -> tattered knee/calf hem z=0.36)
    neck_y = lm["neck_y"].y
    n_rx = float(lm["neck_radii"].x)
    n_ry = float(lm["neck_radii"].y)
    robe_levels = [
        (sh_l.z - 0.012, max(0.030, n_rx * 0.85), max(0.028, n_ry * 0.85), neck_y, 0.000, -0.010),  # inner collar seal inside neck/chest
        (sh_l.z + 0.018, max(0.056, n_rx * 1.25), max(0.052, n_ry * 1.22), neck_y, 0.001, -0.022),  # snug collarbone V-neck rim
        (sh_l.z + 0.014, 0.136, 0.088, 0.5 * (neck_y + torso_y), 0.001, -0.008),  # relaxed dropped shoulder
        (sh_l.z - 0.055, 0.128, 0.086, torso_y - 0.002, 0.003, 0.0),              # chest
        (0.810, 0.124, 0.084, torso_y - 0.001, 0.004, 0.0),                       # waist
        (0.660, 0.140, 0.098, torso_y - 0.002, 0.006, 0.0),                       # hip drape
        (0.500, 0.158, 0.114, torso_y - 0.002, 0.008, 0.0),                       # flared gown skirt
        (0.365, 0.170, 0.122, torso_y - 0.002, 0.011, 0.0),                       # tattered knee/upper-calf hem outer
        (0.358, 0.164, 0.116, torso_y - 0.002, 0.009, 0.0),                       # hem thickness lip
        (0.385, 0.148, 0.104, torso_y - 0.002, 0.004, 0.0),                       # inner hem return
    ]
    rings: List[List[Vector]] = []
    for z, rx, ry, cy, amp, vneck_dip in robe_levels:
        ring: List[Vector] = []
        for si in range(n_seg):
            ang = (si / float(n_seg)) * math.tau
            fold = amp * (math.sin(ang * 5.0 + z * 11.0) + 0.55 * math.cos(ang * 3.0 - z * 7.0))
            px = (rx + fold) * math.cos(ang)
            py = cy + (ry + fold * 0.8) * math.sin(ang)
            # Front V-neck dip (front is -Y => sin(ang) < 0 around 270 deg)
            v_dip = vneck_dip * max(0.0, -math.sin(ang)) ** 2.2
            # Asymmetric ragged tattered hem below z=0.40
            tatter = 0.0
            if z < 0.40:
                tatter = 0.018 * math.sin(ang * 7.0 + 0.8) + 0.012 * math.cos(ang * 11.0) - 0.008 * abs(math.sin(ang * 4.0))
            ring.append(Vector((px, py, z + v_dip + tatter)))
        rings.append(ring)
    f0 = len(bm.faces)
    _build_lofted_tube(bm, rings, uv_layer)
    _tag_new_faces(f0, "part_robe_torso")

    # 2. Relaxed short sleeves sloping along A-pose upper arms
    arm_len = (el_l - sh_l).length
    sleeve_len = arm_len * 0.78
    for sign, tag in ((1.0, "part_sleeve_l"), (-1.0, "part_sleeve_r")):
        s_root = Vector((sign * (sh_l.x - 0.020), sh_l.y, sh_l.z - 0.018))
        s_dir = Vector((arm_dir.x * sign, arm_dir.y, arm_dir.z)).normalized()
        up_ref = Vector((0.0, 1.0, 0.0))
        lat_a = s_dir.cross(up_ref).normalized()
        lat_b = lat_a.cross(s_dir).normalized()
        sl_specs = [
            (-0.022, 0.032, 0.032, 0.000),
            (0.018, 0.048, 0.045, 0.001),
            (0.55 * sleeve_len, 0.056, 0.050, 0.002),
            (sleeve_len, 0.062, 0.054, 0.004),
            (sleeve_len + 0.004, 0.058, 0.050, 0.003),
            (sleeve_len - 0.018, 0.045, 0.040, 0.001),
        ]
        sl_rings: List[List[Vector]] = []
        n_sl = 20
        for dist_along, ra, rb, f_amp in sl_specs:
            c = s_root + s_dir * dist_along
            ring = []
            for si in range(n_sl):
                ang = (si / float(n_sl)) * math.tau
                fold = f_amp * math.sin(ang * 5.0 + dist_along * 16.0)
                pt = c + lat_a * ((ra + fold) * math.cos(ang)) + lat_b * ((rb + fold) * math.sin(ang))
                ring.append(pt)
            sl_rings.append(ring)
        f0 = len(bm.faces)
        _build_lofted_tube(bm, sl_rings, uv_layer)
        _tag_new_faces(f0, tag)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    robe_mesh = bpy.data.meshes.new("CreepyGirlNormal_RobeTemp")
    bm.to_mesh(robe_mesh)
    bm.free()
    robe_mesh.update()
    robe_obj = bpy.data.objects.new("CreepyGirlNormal_RobeTemp", robe_mesh)
    bpy.context.collection.objects.link(robe_obj)
    for tag, f_idxs in part_faces.items():
        vg = robe_obj.vertex_groups.new(name=tag)
        v_idxs = set()
        for fi in f_idxs:
            if fi < len(robe_mesh.polygons):
                v_idxs.update(robe_mesh.polygons[fi].vertices)
        if v_idxs:
            vg.add(list(v_idxs), 1.0, "REPLACE")

    # Trim hidden MPFB2 body torso/hips/thighs (keep ONLY bare lower legs <0.39 inside skirt + 3-segment arm chain)
    wr_l = lm["wr_l"]
    hand_l = lm["hand_l"]
    bm_b = bmesh.new()
    bm_b.from_mesh(body_obj.data)
    del_f = []
    for f in bm_b.faces:
        c = f.calc_center_median()
        # Keep bare lower legs & feet strictly below z=0.39 (cleanly tucked inside robe hem)
        if c.z < 0.39:
            continue
        # Keep ONLY true upper-arm (beyond sleeve cuff), elbow, forearm, and hand along bent 3-segment arm chain
        if abs(c.x) > sh_l.x + 0.010 and c.z > 0.55:
            c_abs = Vector((abs(c.x), c.y, c.z))
            d_up, t_up = _pt_seg_dist(c_abs, sh_l, el_l)
            d_fore, _ = _pt_seg_dist(c_abs, el_l, wr_l)
            d_hand, _ = _pt_seg_dist(c_abs, wr_l, hand_l)
            in_upper = (d_up < 0.085) and (t_up * arm_len > sleeve_len - 0.025)
            if in_upper or d_fore < 0.085 or d_hand < 0.085:
                continue
        del_f.append(f)

    bmesh.ops.delete(bm_b, geom=del_f, context="FACES")
    loose = [v for v in bm_b.verts if not v.link_faces]
    if loose:
        bmesh.ops.delete(bm_b, geom=loose, context="VERTS")
    bmesh.ops.recalc_face_normals(bm_b, faces=bm_b.faces)
    bm_b.to_mesh(body_obj.data)
    bm_b.free()
    body_obj.data.update()

    # Tag bare limbs so PBR baker paints them warm porcelain skin, while robe gets tattered linen!
    vg_skin = body_obj.vertex_groups.new(name="part_bare_skin")
    vg_skin.add([v.index for v in body_obj.data.vertices], 1.0, "REPLACE")

    # Join robe + bare limbs into CreepyGirlNormal_Outfit
    bpy.ops.object.select_all(action="DESELECT")
    body_obj.select_set(True)
    robe_obj.select_set(True)
    bpy.context.view_layer.objects.active = body_obj
    bpy.ops.object.join()

    body_obj.name = "CreepyGirlNormal_Outfit"
    body_obj.data.name = "CreepyGirlNormal_Outfit"
    for p in body_obj.data.polygons:
        p.use_smooth = True
    body_obj.data.update()

    # Smart-unwrap & bake 2K PBR (tattered pale clinical linen + warm porcelain bare limbs)
    _smart_unwrap(body_obj, margin=0.004)
    tex_size = 2048
    mesh = body_obj.data
    mesh.calc_loop_triangles()
    uv_layer_data = mesh.uv_layers.active.data
    pos_map = np.zeros((tex_size, tex_size, 3), dtype=np.float32)
    skin_mask_map = np.zeros((tex_size, tex_size), dtype=np.float32)
    cov_map = np.zeros((tex_size, tex_size), dtype=np.uint8)

    verts_co = np.array([v.co[:] for v in mesh.vertices], dtype=np.float32)
    vg_sk = body_obj.vertex_groups.get("part_bare_skin")
    sk_w = np.zeros(len(mesh.vertices), dtype=np.float32)
    if vg_sk:
        s_idx = vg_sk.index
        for v in mesh.vertices:
            if any(g.group == s_idx for g in v.groups):
                sk_w[v.index] = 1.0

    for tri in mesh.loop_triangles:
        v_idx, l_idx = tri.vertices, tri.loops
        u0, v0 = uv_layer_data[l_idx[0]].uv
        u1, v1 = uv_layer_data[l_idx[1]].uv
        u2, v2 = uv_layer_data[l_idx[2]].uv
        px0, py0 = u0 * (tex_size - 1), (1.0 - v0) * (tex_size - 1)
        px1, py1 = u1 * (tex_size - 1), (1.0 - v1) * (tex_size - 1)
        px2, py2 = u2 * (tex_size - 1), (1.0 - v2) * (tex_size - 1)
        min_x, max_x = max(0, int(math.floor(min(px0, px1, px2)))), min(tex_size - 1, int(math.ceil(max(px0, px1, px2))))
        min_y, max_y = max(0, int(math.floor(min(py0, py1, py2)))), min(tex_size - 1, int(math.ceil(max(py0, py1, py2))))
        if max_x < min_x or max_y < min_y:
            continue
        denom = (py1 - py2) * (px0 - px2) + (px2 - px1) * (py0 - py2)
        if abs(denom) < 1e-7:
            continue
        inv_d = 1.0 / denom
        xs = np.arange(min_x, max_x + 1, dtype=np.float32)
        ys = np.arange(min_y, max_y + 1, dtype=np.float32)
        gx, gy = np.meshgrid(xs, ys)
        w0 = ((py1 - py2) * (gx - px2) + (px2 - px1) * (gy - py2)) * inv_d
        w1 = ((py2 - py0) * (gx - px2) + (px0 - px2) * (gy - py2)) * inv_d
        w2 = 1.0 - w0 - w1
        inside = (w0 >= -0.002) & (w1 >= -0.002) & (w2 >= -0.002)
        if not np.any(inside):
            continue
        iy, ix = np.where(inside)
        b0, b1, b2 = w0[iy, ix][:, None], w1[iy, ix][:, None], w2[iy, ix][:, None]
        pos_map[min_y + iy, min_x + ix] = b0 * verts_co[v_idx[0]] + b1 * verts_co[v_idx[1]] + b2 * verts_co[v_idx[2]]
        skin_mask_map[min_y + iy, min_x + ix] = b0[:, 0] * sk_w[v_idx[0]] + b1[:, 0] * sk_w[v_idx[1]] + b2[:, 0] * sk_w[v_idx[2]]
        cov_map[min_y + iy, min_x + ix] = 1

    ys, xs = np.where(cov_map > 0)
    P = pos_map[ys, xs]
    is_skin = skin_mask_map[ys, xs] > 0.5

    # Procedural delit clinical linen weave + subtle pale celadon/off-white tint + frayed hem grime
    linen_base = np.array([0.84, 0.85, 0.82], dtype=np.float32)
    weave = 0.015 * np.sin(P[:, 0] * 420.0) * np.sin(P[:, 2] * 420.0)
    fold_shade = 0.03 * np.sin(P[:, 0] * 36.0 + P[:, 2] * 14.0)
    hem_wear = np.clip((0.46 - P[:, 2]) / 0.10, 0.0, 1.0)
    hem_pat = 0.5 + 0.5 * np.sin(P[:, 0] * 55.0 + P[:, 1] * 48.0 + P[:, 2] * 32.0)
    grime_col = np.array([0.56, 0.54, 0.49], dtype=np.float32)
    robe_col = np.clip(linen_base[None, :] + weave[:, None] + fold_shade[:, None], 0.0, 1.0)
    robe_col = robe_col * (1.0 - 0.30 * hem_wear[:, None] * hem_pat[:, None]) + grime_col[None, :] * (0.30 * hem_wear[:, None] * hem_pat[:, None])

    # Warm porcelain bare limb skin matching face tone + subtle natural knee/knuckle blush
    skin_blush = np.clip(skin_tone * np.array([1.02, 0.90, 0.86], dtype=np.float32), 0.0, 1.0)
    w_knee = np.exp(-((P[:, 2] - 0.345) / 0.035) ** 2) * 0.25
    limb_col = skin_tone[None, :] * (1.0 - w_knee[:, None]) + skin_blush[None, :] * w_knee[:, None]

    alb_p = MODEL_DIR / "creepy_girl_normal_outfit_albedo.png"
    nrm_p = MODEL_DIR / "creepy_girl_normal_outfit_normal.png"
    orm_p = MODEL_DIR / "creepy_girl_normal_outfit_orm.png"

    alb = np.full((tex_size, tex_size, 3), linen_base[None, None, :], dtype=np.float32)
    alb[ys, xs] = np.clip(np.where(is_skin[:, None], limb_col, robe_col), 0.0, 1.0)
    alb = _dilate_uv_map(alb, cov_map > 0, iters=10)
    _save_image(alb_p, alb)

    lum_a = 0.299 * alb[:, :, 0] + 0.587 * alb[:, :, 1] + 0.114 * alb[:, :, 2]
    hf = _smooth_gaussian_3x3(lum_a, passes=3) * 0.030
    gx, gy = np.gradient(hf, axis=1) * 1.1, np.gradient(hf, axis=0) * 1.1
    nrm = np.stack(
        [np.clip(-gx * 0.5 + 0.5, 0.0, 1.0), np.clip(-gy * 0.5 + 0.5, 0.0, 1.0), np.full((tex_size, tex_size), 0.992, dtype=np.float32)],
        axis=2,
    )
    _save_image(nrm_p, nrm)

    orm = np.zeros((tex_size, tex_size, 3), dtype=np.float32)
    orm[:, :, 0] = 0.94
    orm[:, :, 1] = 0.86
    orm[ys, xs, 0] = np.clip(0.86 + 0.12 * lum_a[ys, xs], 0.76, 1.0)
    orm[ys, xs, 1] = np.where(is_skin, 0.54, 0.88)
    _save_image(orm_p, orm)

    out_mat = _make_pbr_material(
        "M_creepy_girl_normal_Outfit",
        albedo_path=alb_p,
        normal_path=nrm_p,
        orm_path=orm_p,
        normal_strength=0.22,
    )
    body_obj.data.materials.clear()
    body_obj.data.materials.append(out_mat)
    return body_obj


def _smart_unwrap(obj: bpy.types.Object, margin: float = 0.005) -> None:
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66.0), island_margin=margin)
    bpy.ops.object.mode_set(mode="OBJECT")


def _generate_red_hair_card_textures(tex_size: int = 1024) -> Tuple[Path, Path, Path]:
    alb_p = MODEL_DIR / "creepy_girl_normal_hair_cards_albedo.png"
    nrm_p = MODEL_DIR / "creepy_girl_normal_hair_cards_normal.png"
    orm_p = MODEL_DIR / "creepy_girl_normal_hair_cards_orm.png"

    yy, xx = np.mgrid[0:tex_size, 0:tex_size].astype(np.float32) / float(tex_size)
    n_clumps = 6
    rng = np.random.default_rng(2027)
    alpha = np.zeros((tex_size, tex_size), dtype=np.float32)
    height = np.zeros((tex_size, tex_size), dtype=np.float32)
    col_acc = np.zeros((tex_size, tex_size, 3), dtype=np.float32)
    w_acc = np.zeros((tex_size, tex_size), dtype=np.float32)

    c_root = np.array([0.38, 0.135, 0.042], dtype=np.float32)
    c_mid = np.array([0.64, 0.250, 0.075], dtype=np.float32)
    c_hi = np.array([0.84, 0.420, 0.145], dtype=np.float32)

    for ci in range(n_clumps):
        u0 = ci / float(n_clumps)
        u1 = (ci + 1) / float(n_clumps)
        uc = 0.5 * (u0 + u1)
        half_w = 0.46 / float(n_clumps)
        ix0, ix1 = max(0, int(u0 * tex_size)), min(tex_size, int(u1 * tex_size) + 1)
        x_sl, y_sl = xx[:, ix0:ix1], yy[:, ix0:ix1]
        n_strands = 68 if ci < 4 else 40
        for _ in range(n_strands):
            s_off = float(rng.uniform(-0.88, 0.88)) * half_w
            s_amp = float(rng.uniform(0.06, 0.20)) * half_w
            s_freq = float(rng.uniform(1.4, 2.8)) * math.pi
            s_phase = float(rng.uniform(0.0, math.tau))
            s_len = float(rng.uniform(0.72, 0.99))
            s_start = float(rng.uniform(0.0, 0.07))
            s_width = float(rng.uniform(0.0012, 0.0025))
            u_center = uc + s_off * (1.0 - 0.30 * y_sl) + s_amp * np.sin(y_sl * s_freq + s_phase) * y_sl
            du = np.abs(x_sl - u_center)
            w_cur = s_width * (1.0 - 0.50 * np.clip(y_sl / max(s_len, 0.1), 0.0, 1.0))
            strand_prof = np.exp(-0.5 * (du / np.maximum(w_cur, 1e-4)) ** 2)
            fade_root = np.clip((y_sl - s_start) / 0.05, 0.0, 1.0)
            fade_tip = np.clip((s_len - y_sl) / 0.14, 0.0, 1.0)
            s_a = strand_prof * fade_root * fade_tip
            tint = float(rng.uniform(0.0, 1.0))
            s_col = (
                c_root[None, None, :] * np.clip(1.0 - y_sl * 2.0, 0.0, 1.0)[:, :, None]
                + (c_mid * (1.0 - tint) + c_hi * tint)[None, None, :] * (1.0 - np.clip(1.0 - y_sl * 2.0, 0.0, 1.0))[:, :, None]
            )
            alpha[:, ix0:ix1] = np.maximum(alpha[:, ix0:ix1], s_a)
            height[:, ix0:ix1] = np.maximum(height[:, ix0:ix1], s_a * float(rng.uniform(0.55, 1.0)))
            col_acc[:, ix0:ix1, :] += s_col * s_a[:, :, None]
            w_acc[:, ix0:ix1] += s_a

    bg_copper = np.array([0.36, 0.14, 0.045], dtype=np.float32)
    rgb = np.where(w_acc[:, :, None] > 1e-3, col_acc / np.maximum(w_acc[:, :, None], 1e-3), bg_copper[None, None, :])
    alpha_clean = np.clip((alpha - 0.12) / 0.42, 0.0, 1.0) ** 0.68
    _save_image(alb_p, np.concatenate([np.clip(rgb, 0.0, 1.0), alpha_clean[:, :, None]], axis=2))

    gx = np.gradient(height, axis=1) * 4.2
    gy = np.gradient(height, axis=0) * 1.4
    nrm = np.stack(
        [np.clip(-gx * 0.5 + 0.5, 0.0, 1.0), np.clip(-gy * 0.5 + 0.5, 0.0, 1.0), np.full((tex_size, tex_size), 0.96, dtype=np.float32)],
        axis=2,
    )
    _save_image(nrm_p, nrm)

    orm = np.zeros((tex_size, tex_size, 3), dtype=np.float32)
    orm[:, :, 0] = np.clip(0.58 + 0.40 * yy, 0.50, 0.98)
    orm[:, :, 1] = np.clip(0.64 - 0.10 * height, 0.50, 0.68)
    _save_image(orm_p, orm)
    return alb_p, nrm_p, orm_p


def _build_full_coverage_red_hair(
    head_obj: bpy.types.Object,
    lm: Dict[str, Vector],
) -> Tuple[bpy.types.Object, bpy.types.Object]:
    """Build exact anatomical recessed auburn root cap + full-skull layered alpha-hash wavy copper-red hair cards."""
    deps = bpy.context.evaluated_depsgraph_get()
    head_bvh = BVHTree.FromObject(head_obj, deps)
    z_eye = lm["left_eye"].z
    ear_y = lm["ear_y"].y
    skull_v = [v.co for v in head_obj.data.vertices if v.co.z > z_eye - 0.06]
    head_top_z = max(c.z for c in skull_v)
    skull_h = max(head_top_z - z_eye, 0.085)
    y_fore_min = min(c.y for c in skull_v if c.z > z_eye + 0.45 * skull_h)
    y_back_max = max(c.y for c in skull_v)
    crown_center = Vector((0.0, ear_y + 0.005, head_top_z))

    # 1. Anatomical scalp root cap extracted from CreepyGirlNormal_Head (natural forehead hairline + nape)
    ear_v_idx = set()
    vg_ears = head_obj.vertex_groups.get("ears")
    if vg_ears:
        e_idx = vg_ears.index
        for v in head_obj.data.vertices:
            if any(g.group == e_idx and g.weight > 0.25 for g in v.groups):
                ear_v_idx.add(v.index)

    bm_core = bmesh.new()
    bm_core.from_mesh(head_obj.data)
    bm_core.verts.ensure_lookup_table()
    # Natural child hairline (starts ~0.50*skull_h above eyes cleanly across upper forehead, curves down behind ears)
    keep_v = set()
    for v in bm_core.verts:
        if v.index in ear_v_idx:
            continue
        p = v.co
        in_back_nape = (p.y > ear_y + 0.016) and (p.z >= z_eye - 0.055)
        in_crown = (p.y > -0.095) and (p.z >= z_eye + 0.50 * skull_h - 0.042 * _smoothstep(-0.068, ear_y + 0.020, p.y))
        if in_back_nape or in_crown:
            keep_v.add(v)
    del_f = [f for f in bm_core.faces if any(v not in keep_v for v in f.verts)]
    if del_f:
        bmesh.ops.delete(bm_core, geom=del_f, context="FACES")
    loose = [v for v in bm_core.verts if not v.link_faces]
    if loose:
        bmesh.ops.delete(bm_core, geom=loose, context="VERTS")
    bm_core.normal_update()
    for v in bm_core.verts:
        is_rim = any(len(e.link_faces) < 2 for e in v.link_edges)
        v.co += v.normal.normalized() * (-0.0010 if is_rim else 0.0020)
    bmesh.ops.recalc_face_normals(bm_core, faces=bm_core.faces)
    for f in bm_core.faces:
        f.smooth = True

    core_mesh = bpy.data.meshes.new("CreepyGirlNormal_Hair")
    bm_core.to_mesh(core_mesh)
    bm_core.free()
    core_mesh.update()
    core_obj = bpy.data.objects.new("CreepyGirlNormal_Hair", core_mesh)
    bpy.context.collection.objects.link(core_obj)

    core_alb_p = MODEL_DIR / "creepy_girl_normal_hair_albedo.png"
    core_orm_p = MODEL_DIR / "creepy_girl_normal_hair_orm.png"
    _save_image(core_alb_p, np.full((64, 64, 3), np.array([0.30, 0.10, 0.030], dtype=np.float32), dtype=np.float32))
    _save_image(core_orm_p, np.full((64, 64, 3), np.array([0.85, 0.90, 0.0], dtype=np.float32), dtype=np.float32))
    core_mat = _make_pbr_material("M_creepy_girl_normal_Hair", albedo_path=core_alb_p, orm_path=core_orm_p, roughness=0.90)
    core_obj.data.materials.append(core_mat)

    hair_bvh = BVHTree.FromObject(core_obj, bpy.context.evaluated_depsgraph_get())

    # 2. Generate hair card textures + material
    hc_alb, hc_nrm, hc_orm = _generate_red_hair_card_textures(tex_size=1024)
    hc_mat = _make_pbr_material(
        "M_creepy_girl_normal_HairCards",
        albedo_path=hc_alb,
        normal_path=hc_nrm,
        orm_path=hc_orm,
        normal_strength=0.22,
        alpha_mode="HASHED",
        double_sided=True,
    )

    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()
    rng = np.random.default_rng(2028)

    def _clamp_head_clear(pt: Vector, min_clear: float = 0.0075) -> Tuple[Vector, Vector]:
        out_pt = pt.copy()
        out_nrm = (out_pt - Vector((0.0, ear_y, z_eye + 0.03))).normalized()
        loc, nrm, _, _ = head_bvh.find_nearest(out_pt)
        if loc is not None and nrm is not None:
            n_out = nrm.normalized()
            signed = (out_pt - loc).dot(n_out)
            if signed < min_clear:
                out_pt = loc + n_out * min_clear
            out_nrm = n_out
        return out_pt, out_nrm

    def _add_card(pts: List[Vector], norms: List[Vector], w_root: float, w_tip: float, clump_idx: int) -> None:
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
            camber = hw * 0.18
            # Keep every card edge safely clear of skin so zero Cycles alpha-hash intersection diamonds ever form!
            pl, _ = _clamp_head_clear(pt - side_v * hw - nrm * camber, 0.0055)
            pm, _ = _clamp_head_clear(pt + nrm * (camber * 0.45), 0.0065)
            pr, _ = _clamp_head_clear(pt + side_v * hw - nrm * camber, 0.0055)
            vl = bm.verts.new(pl)
            vm = bm.verts.new(pm)
            vr = bm.verts.new(pr)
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

    def _project_scalp(probe: Vector, min_lift: float) -> Tuple[Vector, Vector]:
        h_loc, h_nrm, _, _ = hair_bvh.find_nearest(probe)
        if h_loc is not None and h_nrm is not None:
            nrm = h_nrm.normalized()
            return h_loc + nrm * min_lift, nrm
        loc, nrm, _, _ = head_bvh.find_nearest(probe)
        if loc is not None and nrm is not None:
            nrm = nrm.normalized()
            return loc + nrm * (min_lift + 0.004), nrm
        nrm = (probe - Vector((0.0, ear_y, z_eye + 0.04))).normalized()
        return probe + nrm * min_lift, nrm

    # A. Center-parted hairline + swept temple waves (sweeps OUTWARD past temples so eyes/brows stay 100% clear!)
    y_part_front = max(y_fore_min - 0.010, -0.102)
    y_part_back = min(y_back_max - 0.020, 0.095)
    for side in (-1.0, 1.0):
        for k in range(148):
            tu = float(k) / 147.0  # 0.0 = center-part front -> 1.0 = rear crown
            layer = k % 3
            clump = 4 + (k % 2) if layer == 2 else (k % 4)
            y0 = y_part_front + tu * (y_part_back - y_part_front) + float(rng.uniform(-0.003, 0.003))
            x0 = side * (0.0010 + 0.004 * layer + float(rng.uniform(0.0, 0.003)))
            p_start = Vector((x0, y0, head_top_z + 0.05))
            root_pt, root_nrm = _project_scalp(p_start, 0.0035 + 0.0035 * layer)
            if tu < 0.32:
                f_low = 1.0 - tu / 0.32
                root_pt.z -= 0.015 * f_low
                root_pt, root_nrm = _clamp_head_clear(root_pt, 0.0045 + 0.0035 * layer)
            pts_c: List[Vector] = [root_pt]
            nrms_c: List[Vector] = [root_nrm]
            n_steps = 8
            drop_len = 0.23 + 0.06 * tu + float(rng.uniform(-0.012, 0.012))
            for si in range(1, n_steps):
                ts = float(si) / float(n_steps - 1)
                # Sweep swiftly sideways past temples (min lateral 0.070m by eye height) matching ref_detail.png
                lat_phase = min(1.0, ts * 2.1)
                ang = side * (lat_phase * math.radians(96.0 - 14.0 * tu))
                r_lat = 0.014 + 0.090 * math.sin(lat_phase * math.pi * 0.5)
                wave_y = 0.007 * math.sin(ts * math.pi * 2.6 + k * 0.6)
                wave_x = side * (0.006 * math.sin(ts * math.pi * 2.4 + k * 0.8))
                y_cur = y0 + 0.088 * min(1.0, ts * 1.45) * (1.0 - 0.55 * tu) + wave_y
                z_cur = root_pt.z - drop_len * (ts ** 1.32)
                if tu <= 0.55:
                    z_cur = max(z_cur, lm["sh_l"].z + 0.022)
                probe = Vector((math.sin(ang) * r_lat + wave_x, y_cur, z_cur))
                if abs(probe.x) < 0.068 and probe.y < ear_y and z_cur < z_eye + 0.042:
                    probe.x = side * 0.068
                if ts < 0.56:
                    loc_s, nrm_s = _project_scalp(probe, 0.005 + 0.005 * layer + 0.004 * math.sin(ts * math.pi))
                else:
                    nrm_s = Vector((side * 0.88, 0.25, 0.14)).normalized()
                    y_post = pts_c[-1].y + 0.004 + wave_y * 0.40
                    if tu > 0.55 and z_cur < lm["sh_l"].z + 0.040:
                        y_post = max(y_post, lm["torso_y"].y + 0.075)
                    loc_s = Vector((
                        pts_c[-1].x + side * 0.002 + wave_x * 0.55,
                        y_post,
                        z_cur,
                    ))
                    loc_s, _ = _clamp_head_clear(loc_s, 0.006)
                pts_c.append(loc_s)
                nrms_c.append(nrm_s)
            _add_card(pts_c, nrms_c, 0.032 if layer < 2 else 0.020, 0.024 if layer < 2 else 0.012, clump)

        # Side temple & cheek-edge face-framing curls (strictly outside |x|>=0.066 near temples/cheeks, zero eye block)
        for wi in range(7):
            wt = float(wi) / 6.0
            root_w = Vector((
                side * (0.060 + 0.012 * wt),
                ear_y - 0.048 + 0.028 * wt,
                z_eye + 0.036 - 0.010 * wt,
            ))
            root_w, rn_w = _clamp_head_clear(root_w, 0.005)
            w_pts: List[Vector] = [root_w]
            w_nrms: List[Vector] = [rn_w]
            for si in range(1, 7):
                ts = float(si) / 6.0
                xw = root_w.x + side * (0.012 * ts + 0.006 * math.sin(ts * math.pi * 2.5 + wi))
                yw = root_w.y + 0.018 * ts + 0.005 * math.cos(ts * math.pi * 2.2 + wi)
                zw = root_w.z - (0.18 + 0.06 * wt) * (ts ** 1.15)
                lp, np_w = _clamp_head_clear(Vector((xw, yw, zw)), 0.006)
                w_pts.append(lp)
                w_nrms.append(np_w)
            _add_card(w_pts, w_nrms, 0.015, 0.008, 4 + (wi % 2))

    # B. Crown & upper-parietal volume (starts cleanly behind front hairline |az_mod| >= 55 deg so face is 100% open!)
    for tier, (r_ring, n_cards, card_len_base) in enumerate((
        (0.014, 80, 0.27),
        (0.044, 120, 0.29),
        (0.074, 136, 0.28),
    )):
        for k in range(n_cards):
            az_deg = (k / float(n_cards)) * 360.0 + float(rng.uniform(-4.0, 4.0))
            az_mod = ((az_deg + 180.0) % 360.0) - 180.0
            if abs(az_mod) < 55.0:
                continue
            az = math.radians(az_deg)
            layer = (k + tier) % 3
            clump = (4 + (k % 2)) if layer == 2 else (k % 4)
            sweep_sgn = 1.0 if az_mod >= 0.0 else -1.0
            is_rear = abs(az_mod) >= 85.0
            card_len = (card_len_base + 0.07) if is_rear else card_len_base
            radial = Vector((math.sin(az), -math.cos(az), 0.0))
            p_probe = Vector((
                crown_center.x + radial.x * r_ring,
                crown_center.y + radial.y * r_ring,
                head_top_z + 0.05,
            ))
            root_pt, root_nrm = _project_scalp(p_probe, 0.004 + 0.004 * layer)
            pts_c = [root_pt]
            nrms_c = [root_nrm]
            n_steps = 8
            for si in range(1, n_steps):
                ts = float(si) / float(n_steps - 1)
                az_cur = az + sweep_sgn * (0.45 * ts if abs(az_mod) < 85.0 else 0.0)
                rad_cur = Vector((math.sin(az_cur), -math.cos(az_cur), 0.0))
                lat_r = r_ring + 0.094 * math.sin(min(1.0, ts * 1.25) * math.pi * 0.5)
                wave_t = 0.008 * math.sin(ts * math.pi * 2.8 + k * 0.7)
                z_p = root_pt.z - card_len * (ts ** 1.16)
                if not is_rear:
                    z_p = max(z_p, lm["sh_l"].z + 0.024)
                probe = Vector((
                    crown_center.x + rad_cur.x * lat_r + rad_cur.y * wave_t,
                    crown_center.y + rad_cur.y * lat_r - rad_cur.x * wave_t,
                    z_p,
                ))
                if ts < 0.56:
                    loc_s, nrm_s = _project_scalp(probe, 0.005 + 0.005 * layer + 0.006 * ts)
                else:
                    nrm_s = (rad_cur + Vector((0.0, 0.0, 0.15))).normalized()
                    y_post = pts_c[-1].y * 0.72 + probe.y * 0.28 - rad_cur.x * wave_t * 0.4
                    if is_rear and z_p < lm["sh_l"].z + 0.045:
                        y_post = max(y_post, lm["torso_y"].y + 0.088)
                    loc_s = Vector((
                        pts_c[-1].x * 0.72 + probe.x * 0.28 + rad_cur.y * wave_t * 0.4,
                        y_post,
                        z_p,
                    ))
                    loc_s, _ = _clamp_head_clear(loc_s, 0.006)
                pts_c.append(loc_s)
                nrms_c.append(nrm_s)
            _add_card(pts_c, nrms_c, 0.036 if layer < 2 else 0.022, 0.024 if layer < 2 else 0.012, clump)

    hc_mesh = bpy.data.meshes.new("CreepyGirlNormal_HairCards")
    bm.to_mesh(hc_mesh)
    bm.free()
    hc_mesh.update()
    hc_obj = bpy.data.objects.new("CreepyGirlNormal_HairCards", hc_mesh)
    bpy.context.collection.objects.link(hc_obj)
    hc_obj.data.materials.append(hc_mat)
    return core_obj, hc_obj


# ---------------------------------------------------------------------------
# Stage 4: 27-Bone SkeletonProfileHumanoid Rig + Max-4 Weights + 60 FPS Clips
# ---------------------------------------------------------------------------


def _build_humanoid_rig_and_skin(
    lm: Dict[str, Vector],
    meshes: Dict[str, bpy.types.Object],
) -> bpy.types.Object:
    outfit_obj = meshes["CreepyGirlNormal_Outfit"]
    torso_y = lm["torso_y"].y
    head_y = lm["ear_y"].y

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

    jaw_head = Vector((0.0, lm["ear_y"].y + 0.010, lm["ear_y"].z - 0.018))
    jaw_tail = lm["chin"].copy()
    t_pts = [v.co for v in meshes["CreepyGirlNormal_Tongue"].data.vertices]
    t_z = sum(p.z for p in t_pts) / len(t_pts)
    t_back, t_tip = max(p.y for p in t_pts), min(p.y for p in t_pts)
    t_mid = 0.5 * (t_back + t_tip)

    def _mir(v: Vector) -> Vector:
        return Vector((-v.x, v.y, v.z))

    arm_obj = create_armature("CreepyGirlNormal_Armature")
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="EDIT")

    spine_mid_z = 0.5 * (z_hips + 0.070 + sh_tail.z)
    chest_top_z = sh_tail.z + 0.015
    chin_neck_z = max(chest_top_z + 0.045, lm["chin"].z - 0.005)
    bone_specs: List[Tuple[str, Optional[str], Vector, Vector, bool]] = [
        ("Root", None, Vector((0.0, 0.0, 0.0)), Vector((0.0, 0.0, 0.12)), False),
        ("Hips", "Root", Vector((0.0, torso_y, z_hips)), Vector((0.0, torso_y, z_hips + 0.070)), True),
        ("Spine", "Hips", Vector((0.0, torso_y, z_hips + 0.070)), Vector((0.0, torso_y, spine_mid_z)), True),
        ("Chest", "Spine", Vector((0.0, torso_y, spine_mid_z)), Vector((0.0, torso_y, chest_top_z)), True),
        ("Neck", "Chest", Vector((0.0, head_y, chest_top_z)), Vector((0.0, head_y, chin_neck_z)), True),
        ("Head", "Neck", Vector((0.0, head_y, chin_neck_z)), Vector((0.0, head_y, 1.245)), True),
        ("LeftEye", "Head", lm["left_eye"], lm["left_eye"] + Vector((0.0, 0.0, 0.018)), True),
        ("RightEye", "Head", lm["right_eye"], lm["right_eye"] + Vector((0.0, 0.0, 0.018)), True),
        ("Jaw", "Head", jaw_head, jaw_tail, True),
        ("Tongue_01", "Jaw", Vector((0.0, t_back, t_z)), Vector((0.0, t_mid, t_z)), True),
        ("Tongue_02", "Tongue_01", Vector((0.0, t_mid, t_z)), Vector((0.0, t_tip, t_z)), True),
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

    rigid_map = {
        "CreepyGirlNormal_Head": "Head",
        "CreepyGirlNormal_Hair": "Head",
        "CreepyGirlNormal_HairCards": "Head",
        "CreepyGirlNormal_Eyelashes": "Head",
        "CreepyGirlNormal_Teeth_Upper": "Head",
        "CreepyGirlNormal_Teeth_Lower": "Jaw",
        "CreepyGirlNormal_Tongue": "Tongue_01",
        "CreepyGirlNormal_Eye_L": "LeftEye",
        "CreepyGirlNormal_Eye_R": "RightEye",
    }
    for mname, bname in rigid_map.items():
        obj = meshes[mname]
        obj.parent = arm_obj
        obj.vertex_groups.clear()
        vg = obj.vertex_groups.new(name=bname)
        vg.add([v.index for v in obj.data.vertices], 1.0, "REPLACE")
        mod = obj.modifiers.new(name="Armature", type="ARMATURE")
        mod.object = arm_obj

    part_tags: Dict[int, str] = {}
    for tag in ("part_robe_torso", "part_sleeve_l", "part_sleeve_r", "part_bare_skin"):
        vg = outfit_obj.vertex_groups.get(tag)
        if vg is not None:
            for v in outfit_obj.data.vertices:
                if any(g.group == vg.index for g in v.groups):
                    part_tags[v.index] = tag

    outfit_obj.parent = arm_obj
    outfit_obj.vertex_groups.clear()
    deform_bones = [b for b in arm_obj.data.bones if b.use_deform]
    vgroups = {b.name: outfit_obj.vertex_groups.new(name=b.name) for b in deform_bones}
    segs: Dict[str, Tuple[Vector, Vector]] = {
        b.name: (b.head_local.copy(), b.tail_local.copy()) for b in deform_bones
    }

    z_hip_floor = z_hips - 0.055
    x_arm_split = sh_tail.x - 0.010
    z_arm_min = wr_pt.z - 0.15
    l_hand_dir = (hd_tip - wr_pt).normalized()
    r_wr_pt = _mir(wr_pt)
    r_hand_dir = (_mir(hd_tip) - r_wr_pt).normalized()

    for v in outfit_obj.data.vertices:
        p = v.co
        abs_x = abs(p.x)
        side = "Left" if p.x >= 0.0 else "Right"
        tag = part_tags.get(v.index, "")
        raw: Dict[str, float] = {}

        if tag in ("part_sleeve_l", "part_sleeve_r") or (tag == "part_bare_skin" and abs_x > x_arm_split and p.z > z_arm_min):
            cur_wr = wr_pt if p.x >= 0.0 else r_wr_pt
            cur_hd = l_hand_dir if p.x >= 0.0 else r_hand_dir
            along_hand = (p - cur_wr).dot(cur_hd)
            if tag == "part_bare_skin" and along_hand > 0.012:
                raw[f"{side}Hand"] = 1.0
            elif tag == "part_bare_skin" and along_hand > -0.015:
                tw = _smoothstep(-0.015, 0.012, along_hand)
                raw[f"{side}Hand"] = tw
                raw[f"{side}LowerArm"] = 1.0 - tw
            else:
                sigma = 0.048
                for bname in ("Chest", f"{side}Shoulder", f"{side}UpperArm", f"{side}LowerArm"):
                    d, _ = _pt_seg_dist(p, *segs[bname])
                    raw[bname] = math.exp(-((d / sigma) ** 2))
                if abs_x > x_arm_split + 0.035:
                    raw.pop("Chest", None)
        elif p.z < z_hip_floor:
            if tag == "part_robe_torso":
                # Draped mid-calf robe skirt follows Hips + smooth Left/Right UpperLeg split (never ankles!)
                w_left = _smoothstep(-0.08, 0.08, p.x)
                w_hip = _smoothstep(0.38, z_hips, p.z)
                raw["Hips"] = 0.25 + 0.75 * w_hip
                rem = 1.0 - raw["Hips"]
                raw["LeftUpperLeg"] = rem * w_left
                raw["RightUpperLeg"] = rem * (1.0 - w_left)
            else:
                sigma = 0.050
                for bname in (f"{side}UpperLeg", f"{side}LowerLeg", f"{side}Foot", f"{side}Toes"):
                    d, _ = _pt_seg_dist(p, *segs[bname])
                    raw[bname] = math.exp(-((d / sigma) ** 2))
        elif p.z < z_hips + 0.025:
            lr_blend = _smoothstep(-0.045, 0.045, p.x)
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
            if abs_x > 0.070 or p.z < sh_tail.z - 0.010:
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

    mod_out = outfit_obj.modifiers.new(name="Armature", type="ARMATURE")
    mod_out.object = arm_obj
    return arm_obj


# ---------------------------------------------------------------------------
# 60 FPS IK Animations (`idle`, `walk`, `psychic_push`)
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
        hips.location = Vector((-0.012 * sway, -0.004 - 0.005 * breath, 0.002 * sway))
        _set_euler(arm_obj, "Hips", -0.5, -2.5 * sway, 2.0 * sway)
        _set_euler(arm_obj, "Spine", 1.5 - 2.6 * breath, 1.8 * sway, -1.5 * sway)
        _set_euler(arm_obj, "Chest", 2.0 - 3.2 * breath, 2.0 * overlap, -1.8 * overlap)
        _set_euler(arm_obj, "Neck", 2.0 + 1.5 * breath, -1.2 * overlap, 1.5 + 1.2 * overlap)
        _set_euler(arm_obj, "Head", 2.5 + 2.0 * breath, -2.2 * overlap, 2.5 + 1.5 * overlap)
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
    stride_half = 0.180

    for frame in range(0, 65, 4):
        u = frame / 64.0
        phase = u * math.tau
        chest_phase = phase - 0.24
        bpy.context.scene.frame_set(frame)
        _reset_pose(arm_obj)

        bob = -0.026 - 0.015 * math.cos(2.0 * phase)
        lat = -0.014 * math.cos(phase)
        hip_yaw = 5.5 * math.cos(phase)
        hip_roll = 2.6 * math.sin(phase)
        chest_yaw = -5.5 * math.cos(chest_phase)

        hips = arm_obj.pose.bones["Hips"]
        hips.location = Vector((lat, bob, 0.0))
        _set_euler(arm_obj, "Hips", 2.5, hip_yaw, hip_roll)
        _set_euler(arm_obj, "Spine", 2.0, chest_yaw * 0.45, -hip_roll * 0.5)
        _set_euler(arm_obj, "Chest", 2.8, chest_yaw * 0.55, -hip_roll * 0.4)
        _set_euler(arm_obj, "Neck", -1.8, -chest_yaw * 0.35, 1.0)
        _set_euler(arm_obj, "Head", -2.2, -chest_yaw * 0.35, 1.5)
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
                y_off = -stride_half + (2.0 * stride_half) * st
                z_off = 0.014 * max(0.0, 1.0 - st / 0.16) + 0.024 * _smoothstep(0.78, 1.0, st)
                pitch = 10.0 * max(0.0, 1.0 - st / 0.14) - 18.0 * _smoothstep(0.82, 1.0, st)
            else:
                sw = (su - 0.52) / 0.48
                y_off = stride_half - (2.0 * stride_half) * _smoothstep(0.0, 1.0, sw)
                z_off = 0.024 * (1.0 - sw) + 0.060 * math.sin(sw * math.pi)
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
    wrist_z_idle = max(hips_z - 0.13, sh_z - 0.95 * (u_len + f_len))

    frames = [0, 8, 16, 24, 30, 36, 42, 48, 54, 60, 66, 76, 89]
    for frame in frames:
        bpy.context.scene.frame_set(frame)
        _reset_pose(arm_obj)

        if frame <= 24:
            t = _smoothstep(0.0, 24.0, float(frame))
            hip_y = 0.036 * t
            hip_z_drop = -0.042 * t
            spine_pit = -11.0 * t
            chest_pit = -9.0 * t
            head_pit = 14.0 * t
            w_x = 0.195 - 0.010 * t
            w_y = -0.048 + 0.068 * t
            w_z = wrist_z_idle + (sh_z - 0.06 - wrist_z_idle) * t
            h_dir = Vector((0.0, -0.35 * t, -1.0 + 1.45 * t)).normalized()
            pole_z = -0.30 * t
        elif frame <= 36:
            t = _smoothstep(24.0, 36.0, float(frame))
            hip_y = 0.036 - 0.096 * t
            hip_z_drop = -0.042 + 0.014 * t
            spine_pit = -11.0 + 26.0 * t
            chest_pit = -9.0 + 24.0 * t
            head_pit = 14.0 - 26.0 * t
            w_x = 0.185
            w_y = 0.020 - 0.380 * t
            w_z = (sh_z - 0.06) + 0.085 * t
            h_dir = Vector((0.0, -0.22, 0.97)).normalized()
            pole_z = -0.25
        elif frame <= 66:
            t_hold = (frame - 36) / 30.0
            quiver = math.sin((frame - 36) * 1.65) * (1.0 - 0.45 * t_hold)
            quiver2 = math.cos((frame - 36) * 2.15) * (1.0 - 0.45 * t_hold)
            hip_y = -0.060 + 0.008 * t_hold
            hip_z_drop = -0.028
            spine_pit = 15.0 - 2.0 * t_hold + 0.9 * quiver
            chest_pit = 15.0 - 2.0 * t_hold + 1.1 * quiver2
            head_pit = -12.0 + 1.5 * quiver
            w_x = 0.185 + 0.006 * quiver2
            w_y = -0.360 + 0.010 * t_hold + 0.008 * quiver
            w_z = sh_z + 0.025 + 0.008 * quiver2
            h_dir = Vector((0.04 * quiver, -0.22, 0.97)).normalized()
            pole_z = -0.25
        else:
            t = _smoothstep(66.0, 89.0, float(frame))
            hip_y = -0.052 * (1.0 - t)
            hip_z_drop = -0.028 * (1.0 - t)
            spine_pit = 13.0 * (1.0 - t)
            chest_pit = 13.0 * (1.0 - t)
            head_pit = -10.5 * (1.0 - t)
            w_x = 0.185 + (0.195 - 0.185) * t
            w_y = -0.350 + (-0.048 - -0.350) * t
            w_z = (sh_z + 0.025) + (wrist_z_idle - (sh_z + 0.025)) * t
            h_dir = Vector((0.0, -0.22, 0.97)).lerp(Vector((0.0, -0.16, -0.98)), t).normalized()
            pole_z = -0.25 * (1.0 - t)

        hips = arm_obj.pose.bones["Hips"]
        hips.location = Vector((0.0, hip_z_drop, hip_y))
        _set_euler(arm_obj, "Hips", spine_pit * 0.25, 0.0, 0.0)
        _set_euler(arm_obj, "Spine", spine_pit * 0.75, 0.0, 0.0)
        _set_euler(arm_obj, "Chest", chest_pit, 0.0, 0.0)
        _set_euler(arm_obj, "Neck", head_pit * 0.4, 0.0, 0.0)
        _set_euler(arm_obj, "Head", head_pit * 0.6, 0.0, 2.0)
        _set_euler(arm_obj, "LeftShoulder", 0.0, -6.0 * _smoothstep(0.0, 36.0, float(min(frame, 36))), -7.0)
        _set_euler(arm_obj, "RightShoulder", 0.0, 6.0 * _smoothstep(0.0, 36.0, float(min(frame, 36))), 7.0)
        bpy.context.view_layer.update()

        _solve_leg(arm_obj, "Left", l_ank_base, Vector((0.12, -1.0, 0.05)), l_dir)
        _solve_leg(arm_obj, "Right", r_ank_base, Vector((-0.12, -1.0, 0.05)), r_dir)
        _solve_arm(arm_obj, "Left", Vector((w_x, w_y, w_z)), Vector((0.55, 0.72, pole_z)), hand_dir=h_dir, hand_roll=Vector((0.0, -1.0, 0.0)))
        _solve_arm(arm_obj, "Right", Vector((-w_x, w_y, w_z)), Vector((-0.55, 0.72, pole_z)), hand_dir=Vector((-h_dir.x, h_dir.y, h_dir.z)), hand_roll=Vector((0.0, -1.0, 0.0)))
        _insert_keys(arm_obj, frame)

    _finalize_action(arm_obj, action, total_frames=89, loop_trim=False)
    _reset_pose(arm_obj)
    bpy.ops.object.mode_set(mode="OBJECT")


# ---------------------------------------------------------------------------
# Stage 5: Godot Materials (.tres) & Asset Manifest
# ---------------------------------------------------------------------------

def _write_godot_materials_and_manifest(total_tris: int) -> None:
    def _tres(
        res_name: str,
        alb: str,
        orm: str,
        nrm: Optional[str],
        sss: bool = False,
        coat: bool = False,
    ) -> str:
        steps = 4 if nrm else 3
        lines = [
            f'[gd_resource type="ORMMaterial3D" load_steps={steps} format=3]',
            "",
            f'[ext_resource type="Texture2D" path="res://assets/models/creepy_girl_normal/{alb}" id="1_albedo"]',
            f'[ext_resource type="Texture2D" path="res://assets/models/creepy_girl_normal/{orm}" id="2_orm"]',
        ]
        if nrm:
            lines.append(f'[ext_resource type="Texture2D" path="res://assets/models/creepy_girl_normal/{nrm}" id="3_normal"]')
        lines.extend([
            "",
            "[resource]",
            f'resource_name = "{res_name}"',
            'albedo_texture = ExtResource("1_albedo")',
            'orm_texture = ExtResource("2_orm")',
            "roughness = 1.0",
            "metallic = 1.0",
        ])
        if nrm:
            lines.extend(["normal_enabled = true", "normal_scale = 0.22", 'normal_texture = ExtResource("3_normal")'])
        lines.append("uv1_scale = Vector3(1.0, 1.0, 1.0)")
        if sss:
            lines.extend([
                "subsurf_scatter_enabled = true",
                "subsurf_scatter_strength = 0.25",
                "subsurf_scatter_skin_mode = true",
            ])
        if coat:
            lines.extend(["clearcoat_enabled = true", "clearcoat = 0.9", "clearcoat_roughness = 0.05"])
        return "\n".join(lines) + "\n"

    (MODEL_DIR / "creepy_girl_normal_head.tres").write_text(
        _tres("M_creepy_girl_normal_Face", "creepy_girl_normal_face_albedo.png", "creepy_girl_normal_face_orm.png", "creepy_girl_normal_face_normal.png", sss=True),
        encoding="utf-8",
    )
    (MODEL_DIR / "creepy_girl_normal_outfit.tres").write_text(
        _tres("M_creepy_girl_normal_Outfit", "creepy_girl_normal_outfit_albedo.png", "creepy_girl_normal_outfit_orm.png", "creepy_girl_normal_outfit_normal.png"),
        encoding="utf-8",
    )
    (MODEL_DIR / "creepy_girl_normal_hair.tres").write_text(
        _tres("M_creepy_girl_normal_Hair", "creepy_girl_normal_hair_albedo.png", "creepy_girl_normal_hair_orm.png", None),
        encoding="utf-8",
    )
    hair_cards_tres = (
        '[gd_resource type="ORMMaterial3D" load_steps=4 format=3]\n\n'
        '[ext_resource type="Texture2D" path="res://assets/models/creepy_girl_normal/creepy_girl_normal_hair_cards_albedo.png" id="1_albedo"]\n'
        '[ext_resource type="Texture2D" path="res://assets/models/creepy_girl_normal/creepy_girl_normal_hair_cards_orm.png" id="2_orm"]\n'
        '[ext_resource type="Texture2D" path="res://assets/models/creepy_girl_normal/creepy_girl_normal_hair_cards_normal.png" id="3_normal"]\n\n'
        '[resource]\n'
        'resource_name = "M_creepy_girl_normal_HairCards"\n'
        'transparency = 3\n'
        'cull_mode = 2\n'
        'albedo_texture = ExtResource("1_albedo")\n'
        'orm_texture = ExtResource("2_orm")\n'
        'metallic = 0.0\n'
        'normal_enabled = true\n'
        'normal_scale = 0.22\n'
        'normal_texture = ExtResource("3_normal")\n'
        'uv1_scale = Vector3(1.0, 1.0, 1.0)\n'
    )
    (MODEL_DIR / "creepy_girl_normal_hair_cards.tres").write_text(hair_cards_tres, encoding="utf-8")
    (MODEL_DIR / "creepy_girl_normal_eye.tres").write_text(
        _tres("M_creepy_girl_normal_Eye", "creepy_girl_normal_eye_albedo.png", "creepy_girl_normal_eye_orm.png", None, coat=True),
        encoding="utf-8",
    )

    manifest = {
        "prop_slug": "creepy_girl_normal",
        "tri_count": total_tris,
        "uv_layers": 1,
        "material_slots": 5,
        "materials": [
            "res://assets/models/creepy_girl_normal/creepy_girl_normal_head.tres",
            "res://assets/models/creepy_girl_normal/creepy_girl_normal_outfit.tres",
            "res://assets/models/creepy_girl_normal/creepy_girl_normal_hair.tres",
            "res://assets/models/creepy_girl_normal/creepy_girl_normal_hair_cards.tres",
            "res://assets/models/creepy_girl_normal/creepy_girl_normal_eye.tres",
        ],
        "target_layer": "Layer 3 Interactive (NPC CharacterBody3D collision_layer=4)",
        "collision_hint": "CapsuleShape3D (NPC CharacterBody3D; height=1.25, radius=0.20)",
        "generator": "MPFB2 Child Base + Hunyuan3D Portrait 3D Shrinkwrap + Clinical Robe + Alpha-Hash Hair Cards",
        "preset": "fabric",
        "dimensions_m": [0.78, 1.25, 0.30],
        "scale": [1.0, 1.0, 1.0],
        "rigged": True,
        "skeleton_profile": "SkeletonProfileHumanoid",
        "bone_count": 27,
        "animations": ["idle", "walk", "psychic_push"],
        "reference_image": "assets/models/creepy_girl_normal/references/creepy_girl_normal_ref_front.png",
        "multi_images": [
            "assets/models/creepy_girl_normal/references/creepy_girl_normal_ref_side.png",
            "assets/models/creepy_girl_normal/references/creepy_girl_normal_ref_back.png",
            "assets/models/creepy_girl_normal/references/creepy_girl_normal_ref_detail.png",
        ],
        "arkit_blendshapes": len(ARKIT_52),
        "eyelash_blendshapes": len(LASH_SYNC_6),
        "meshes": list(EXPECTED_MESHES),
    }
    (MODEL_DIR / "asset_manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")


def main() -> int:
    clean_scene()
    bpy.context.scene.render.fps = FPS
    MODEL_DIR.mkdir(parents=True, exist_ok=True)

    head_crop_rgb = _load_image_rgb(HEAD_CROP if HEAD_CROP.exists() else REF_DETAIL)
    head_obj, body_obj, fitted = _create_mpfb_child_and_shrinkwrap()
    lm = _measure_landmarks(head_obj, body_obj, fitted["eyes"])

    orig_uvs, is_main = _remap_head_uvs_to_2k_atlas(head_obj)
    f_alb, f_nrm, f_orm, skin_tone = _build_seamless_face_textures(head_obj, lm, orig_uvs, is_main, head_crop_rgb, tex_size=2048)
    head_mat = _make_pbr_material(
        "M_creepy_girl_normal_Face",
        albedo_path=f_alb,
        normal_path=f_nrm,
        orm_path=f_orm,
        sss=0.25,
        normal_strength=0.22,
    )
    head_obj.data.materials.clear()
    head_obj.data.materials.append(head_mat)

    eye_l, eye_r = _build_light_green_eyes(fitted["eyes"])
    lash_obj = _build_ginger_eyelashes(fitted["eyelashes"])
    t_up, t_lo, tongue_obj = _build_mouth_assets(fitted["teeth"], fitted["tongue"], lm)
    _bake_arkit_52(head_obj, lash_obj, lm)

    outfit_obj = _build_hospital_robe_and_body(body_obj, lm, skin_tone)
    hair_core_obj, hair_cards_obj = _build_full_coverage_red_hair(head_obj, lm)

    meshes: Dict[str, bpy.types.Object] = {
        "CreepyGirlNormal_Head": head_obj,
        "CreepyGirlNormal_Eye_L": eye_l,
        "CreepyGirlNormal_Eye_R": eye_r,
        "CreepyGirlNormal_Eyelashes": lash_obj,
        "CreepyGirlNormal_Teeth_Upper": t_up,
        "CreepyGirlNormal_Teeth_Lower": t_lo,
        "CreepyGirlNormal_Tongue": tongue_obj,
        "CreepyGirlNormal_Hair": hair_core_obj,
        "CreepyGirlNormal_HairCards": hair_cards_obj,
        "CreepyGirlNormal_Outfit": outfit_obj,
    }
    arm_obj = _build_humanoid_rig_and_skin(lm, meshes)
    _bake_idle(arm_obj)
    _bake_walk(arm_obj)
    _bake_psychic_push(arm_obj)

    bpy.context.scene.frame_set(0)
    _reset_pose(arm_obj)

    valid = set(EXPECTED_MESHES) | {"CreepyGirlNormal_Armature"}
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
        export_morph=True,
        export_morph_normal=True,
        save_blend=False,
    )
    _write_godot_materials_and_manifest(total_tris)
    print(f"[build_creepy_girl_normal] Exported {TARGET_GLB} ({total_tris} tris, {len(arm_obj.data.bones)} bones)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
