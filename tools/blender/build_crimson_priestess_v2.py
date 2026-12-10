#!/usr/bin/env python3
"""From-scratch hero character builder & SkeletonProfileHumanoid rigger for Crimson Priestess (1.68m).

Pipeline:
1. Imports fresh ComfyUI Hunyuan3D-2mv (front+back A-pose) raw mesh (`crimson_priestess_raw.glb`),
   scales to 1.68m, grounds to Z=0, centers X/Y.
2. Separates `CrimsonPriestess_Outfit` and `CrimsonPriestess_Hair`, excises the melted AI face,
   tucks the fur collar rim inward, and embeds the hairline cleanly.
3. Smart-unwraps Outfit & Hair and bakes 2K PBR textures (Albedo, Normal, ORM) via multi-view
   foreground-clamped orthographic projection from all 4 reference plates (front, back, side, detail)
   with material-region ORM synthesis (velvet, gold filigree, pearls, white satin, sable fur, boots).
4. Builds anatomical MPFB2 Caucasian female head + likeness sculpt + high-poly light-green eyes +
   auburn eyelashes + teeth + tongue, with pixel-exact 2K face projection from `ref_detail.png`
   and 52 ARKit + 6 eyelash blendshapes.
5. Builds a full 27-bone Godot `SkeletonProfileHumanoid` + facial armature, applies clean
   analytical/normalized skin weights (max 4/vert), bakes a 60 FPS `idle_pose_test` NLA clip,
   exports `crimson_priestess.glb`, and writes Godot 4 `.tres` ORM materials + `asset_manifest.json`.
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
from mathutils import Euler, Matrix, Quaternion, Vector

from bl_ext.blender_org.mpfb.services.assetservice import AssetService
from bl_ext.blender_org.mpfb.services.humanservice import HumanService
from bl_ext.blender_org.mpfb.services.locationservice import LocationService
from bl_ext.blender_org.mpfb.services.targetservice import TargetService
from common.armature import add_bone, create_action, create_armature, push_action_to_nla
from common.exporter import clean_scene, export_godot_glb

SDK_ROOT = Path(__file__).resolve().parents[2]
MODEL_DIR = SDK_ROOT / "assets" / "models" / "crimson_priestess"
REF_DIR = MODEL_DIR / "references"

RAW_GLB = MODEL_DIR / "crimson_priestess_raw.glb"
TARGET_GLB = MODEL_DIR / "crimson_priestess.glb"

REF_FRONT = REF_DIR / "crimson_priestess_ref_front.png"
REF_BACK = REF_DIR / "crimson_priestess_ref_back.png"
REF_SIDE = REF_DIR / "crimson_priestess_ref_side.png"
REF_DETAIL = REF_DIR / "crimson_priestess_ref_detail.png"

TARGET_HEIGHT_M: float = 1.68
FPS: int = 60

EXPECTED_9_MESHES: Tuple[str, ...] = (
    "CrimsonPriestess_Head",
    "CrimsonPriestess_Eye_L",
    "CrimsonPriestess_Eye_R",
    "CrimsonPriestess_Eyelashes",
    "CrimsonPriestess_Teeth_Upper",
    "CrimsonPriestess_Teeth_Lower",
    "CrimsonPriestess_Tongue",
    "CrimsonPriestess_Hair",
    "CrimsonPriestess_HairCards",
    "CrimsonPriestess_Outfit",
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
# Image & Math Utilities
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
    out = arr.astype(np.float32).copy()
    for _ in range(passes):
        out = (
            0.25 * out
            + 0.125 * (
                np.roll(out, 1, axis=0) + np.roll(out, -1, axis=0)
                + np.roll(out, 1, axis=1) + np.roll(out, -1, axis=1)
            )
            + 0.0625 * (
                np.roll(np.roll(out, 1, axis=0), 1, axis=1)
                + np.roll(np.roll(out, 1, axis=0), -1, axis=1)
                + np.roll(np.roll(out, -1, axis=0), 1, axis=1)
                + np.roll(np.roll(out, -1, axis=0), -1, axis=1)
            )
        )
    return out


def _dilate_foreground(img_rgb: np.ndarray, bg_thresh: float = 0.08, iters: int = 24) -> Tuple[np.ndarray, np.ndarray]:
    """Dilate foreground pixels outward over neutral gray background to prevent silhouette bleed."""
    bg = np.median(img_rgb[:24, :24].reshape(-1, 3), axis=0)
    diff = np.linalg.norm(img_rgb - bg[None, None, :], axis=2)
    fg = diff > bg_thresh
    # Erode 2px first to strip anti-aliased gray halo pixels along edges
    eroded = fg.copy()
    for _ in range(2):
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            eroded = eroded & np.roll(np.roll(eroded, dy, axis=0), dx, axis=1)
    out = img_rgb.copy()
    mask = eroded.copy()
    for _ in range(iters):
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            shifted = np.roll(np.roll(out, dy, axis=0), dx, axis=1)
            smask = np.roll(np.roll(mask, dy, axis=0), dx, axis=1)
            fill = (~mask) & smask
            out[fill] = shifted[fill]
            mask = mask | fill
    return out, eroded


def _sample_bilinear(img: np.ndarray, u: np.ndarray, v: np.ndarray) -> np.ndarray:
    h, w = img.shape[:2]
    xs = np.clip(u, 0.0, 1.0) * (w - 1)
    ys = np.clip(v, 0.0, 1.0) * (h - 1)
    x0 = np.floor(xs).astype(np.int32)
    x1 = np.minimum(x0 + 1, w - 1)
    y0 = np.floor(ys).astype(np.int32)
    y1 = np.minimum(y0 + 1, h - 1)
    wx = (xs - x0)[:, None]
    wy = (ys - y0)[:, None]
    return (
        img[y0, x0] * (1.0 - wx) * (1.0 - wy)
        + img[y0, x1] * wx * (1.0 - wy)
        + img[y1, x0] * (1.0 - wx) * wy
        + img[y1, x1] * wx * wy
    )


def _dilate_uv_map(arr: np.ndarray, cov_mask: np.ndarray, iters: int = 8) -> np.ndarray:
    dil = arr.copy()
    mask = cov_mask.copy()
    for _ in range(iters):
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            shifted = np.roll(np.roll(dil, dy, axis=0), dx, axis=1)
            smask = np.roll(np.roll(mask, dy, axis=0), dx, axis=1)
            fill = (~mask) & smask
            dil[fill] = shifted[fill]
            mask = mask | fill
    return dil


def _make_pbr_material(
    name: str,
    albedo_path: Optional[Path] = None,
    normal_path: Optional[Path] = None,
    orm_path: Optional[Path] = None,
    base_color: Tuple[float, float, float, float] = (1.0, 1.0, 1.0, 1.0),
    roughness: float = 0.5,
    metallic: float = 0.0,
    sss: float = 0.0,
    coat: float = 0.0,
    alpha_mode: str = "OPAQUE",
    double_sided: bool = False,
) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    mat.use_backface_culling = not double_sided
    nt = mat.node_tree
    nt.nodes.clear()

    out_node = nt.nodes.new("ShaderNodeOutputMaterial")
    out_node.location = (450, 0)
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (120, 0)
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
        tex.location = (-360, 260)
        tex.image = bpy.data.images.load(str(albedo_path), check_existing=False)
        tex.image.colorspace_settings.name = "sRGB"
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
        if alpha_mode != "OPAQUE":
            nt.links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])

    if alpha_mode == "HASHED":
        mat.blend_method = "HASHED"
    elif alpha_mode == "BLEND":
        mat.blend_method = "BLEND"

    if orm_path and orm_path.exists():
        tex_orm = nt.nodes.new("ShaderNodeTexImage")
        tex_orm.location = (-360, -20)
        tex_orm.image = bpy.data.images.load(str(orm_path), check_existing=False)
        tex_orm.image.colorspace_settings.name = "Non-Color"
        sep = nt.nodes.new("ShaderNodeSeparateColor")
        sep.location = (-120, -20)
        nt.links.new(tex_orm.outputs["Color"], sep.inputs["Color"])
        nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
        nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])

    if normal_path and normal_path.exists():
        tex_nrm = nt.nodes.new("ShaderNodeTexImage")
        tex_nrm.location = (-360, -300)
        tex_nrm.image = bpy.data.images.load(str(normal_path), check_existing=False)
        tex_nrm.image.colorspace_settings.name = "Non-Color"
        nrm_map = nt.nodes.new("ShaderNodeNormalMap")
        nrm_map.location = (-100, -300)
        nt.links.new(tex_nrm.outputs["Color"], nrm_map.inputs["Color"])
        nt.links.new(nrm_map.outputs["Normal"], bsdf.inputs["Normal"])

    return mat


# ---------------------------------------------------------------------------
# Stage 1: Import Raw ComfyUI Mesh, Normalize to 1.68m, Split Outfit & Hair
# ---------------------------------------------------------------------------

def _import_and_split_raw_mesh(
    front_dil: np.ndarray,
    back_dil: np.ndarray,
) -> Tuple[bpy.types.Object, bpy.types.Object, Vector, Dict[str, float]]:
    if not RAW_GLB.exists():
        raise FileNotFoundError(f"Missing raw ComfyUI GLB: {RAW_GLB}")

    bpy.ops.import_scene.gltf(filepath=str(RAW_GLB))
    src_obj = next(o for o in bpy.data.objects if o.type == "MESH")
    mw = src_obj.matrix_world.copy()
    src_obj.parent = None
    src_obj.matrix_world = Matrix.Identity(4)
    src_obj.data.transform(mw)

    # Remove any non-mesh objects from import
    for o in list(bpy.data.objects):
        if o != src_obj:
            bpy.data.objects.remove(o, do_unlink=True)

    # Scale to exact TARGET_HEIGHT_M (1.68m), ground Z=0, center X/Y
    verts = [v.co for v in src_obj.data.vertices]
    min_x, max_x = min(v.x for v in verts), max(v.x for v in verts)
    min_y, max_y = min(v.y for v in verts), max(v.y for v in verts)
    min_z, max_z = min(v.z for v in verts), max(v.z for v in verts)
    cur_h = max(max_z - min_z, 1e-4)
    sf = TARGET_HEIGHT_M / cur_h
    cx = 0.5 * (min_x + max_x)
    cy = 0.5 * (min_y + max_y)

    for v in src_obj.data.vertices:
        v.co.x = (v.co.x - cx) * sf
        v.co.y = (v.co.y - cy) * sf
        v.co.z = (v.co.z - min_z) * sf
    src_obj.data.update()

    sverts = [v.co for v in src_obj.data.vertices]
    span_x = max(v.x for v in sverts) - min(v.x for v in sverts)
    bounds_info = {
        "span_x": span_x,
        "min_x": min(v.x for v in sverts),
        "max_x": max(v.x for v in sverts),
        "min_y": min(v.y for v in sverts),
        "max_y": max(v.y for v in sverts),
        "height": TARGET_HEIGHT_M,
    }

    # Measure AI nose tip before excision
    nose_cands = [v.co.copy() for v in src_obj.data.vertices if abs(v.co.x) < 0.015 and 1.40 <= v.co.z <= 1.56]
    ai_nose = min(nose_cands, key=lambda c: c.y) if nose_cands else Vector((0.0, -0.2065, 1.4927))
    print(f"[build_v2] Normalized raw mesh: span_x={span_x:.4f}m, ai_nose={tuple(round(c,4) for c in ai_nose)}")

    # Helper to sample front/back reference color at 3D point
    fh, fw = front_dil.shape[:2]
    bh, bw = back_dil.shape[:2]

    def _sample_ref_pt(c: Vector, back: bool = False) -> Tuple[float, float, float]:
        v_ref = 0.9834 - (c.z / TARGET_HEIGHT_M) * (0.9834 - 0.0508)
        if not back:
            u_ref = 0.4995 + (c.x / max(span_x, 1e-4)) * 0.5850
            px = int(np.clip(u_ref, 0.0, 1.0) * (fw - 1))
            py = int(np.clip(v_ref, 0.0, 1.0) * (fh - 1))
            rgb = front_dil[py, px]
        else:
            u_ref = 0.4995 - (c.x / max(span_x, 1e-4)) * 0.5810
            px = int(np.clip(u_ref, 0.0, 1.0) * (bw - 1))
            py = int(np.clip(v_ref, 0.0, 1.0) * (bh - 1))
            rgb = back_dil[py, px]
        return float(rgb[0]), float(rgb[1]), float(rgb[2])

    def _is_copper_hair(r: float, g: float, b: float) -> bool:
        return (r > 0.22 and g > 0.08 and r > g * 1.32 and g > b * 1.25 and (r - b) > 0.16)

    def _is_pale_skin(r: float, g: float, b: float) -> bool:
        return (r > 0.50 and g > 0.36 and b > 0.30 and (r - b) < 0.28 and (r - g) < 0.18)

    # Duplicate into Hair and Outfit
    src_obj.name = "CrimsonPriestess_Outfit"
    src_obj.data.name = "CrimsonPriestess_Outfit"

    hair_obj = src_obj.copy()
    hair_obj.data = src_obj.data.copy()
    hair_obj.name = "CrimsonPriestess_Hair"
    hair_obj.data.name = "CrimsonPriestess_Hair"
    bpy.context.collection.objects.link(hair_obj)

    # Classify every face into: 0 = Outfit, 1 = Hair, 2 = Excised AI Face
    bm_out = bmesh.new()
    bm_out.from_mesh(src_obj.data)
    bm_out.faces.ensure_lookup_table()
    face_cls: List[int] = []

    for f in bm_out.faces:
        c = f.calc_center_median()
        n = f.normal
        # Below back-hair tip -> always Outfit
        if c.z < 1.15:
            face_cls.append(0)
            continue

        # Back cascading wavy hair (Y > -0.06, Z in [1.15, 1.48], |X| < 0.16)
        if c.z < 1.44 and c.y > -0.055 and abs(c.x) < 0.16 and n.y > -0.2:
            rb, gb, bb = _sample_ref_pt(c, back=True)
            if _is_copper_hair(rb, gb, bb):
                face_cls.append(1)
                continue

        # Below fur collar front top -> Outfit (except strictly posterior wavy back hair behind collar)
        if c.z < 1.455:
            if c.y >= -0.025 and abs(c.x) < 0.16 and n.y > 0.10:
                rb, gb, bb = _sample_ref_pt(c, back=True)
                if _is_copper_hair(rb, gb, bb):
                    face_cls.append(1)
                    continue
            face_cls.append(0)
            continue

        # Above fur collar (Z >= 1.455): separate excised AI face vs Hair (twin buns, hairline, back waves)
        rf, gf, bf = _sample_ref_pt(c, back=False)
        is_skin = _is_pale_skin(rf, gf, bf)
        is_hair_f = _is_copper_hair(rf, gf, bf)

        # Core anterior AI face to excise (preserve full upper forehead hairline & twin buns!)
        in_core_face = (abs(c.x) < 0.055 and c.y < -0.098 and 1.455 <= c.z < 1.540)
        in_ext_face = (abs(c.x) < 0.066 and c.y < -0.080 and 1.455 <= c.z < 1.555 and is_skin and not is_hair_f)
        if in_core_face or in_ext_face:
            face_cls.append(2)
            continue

        # Everything else above Z=1.455 -> Hair
        face_cls.append(1)

    # 2-pass morphological majority smoothing on Hair(1) vs Outfit(0) boundary to prevent Swiss-cheese holes
    for _ in range(2):
        new_cls = list(face_cls)
        for f in bm_out.faces:
            ci = face_cls[f.index]
            if ci == 2:
                continue
            nbrs = [face_cls[nf.index] for e in f.edges for nf in e.link_faces if nf != f and face_cls[nf.index] != 2]
            if nbrs:
                other = 1 - ci
                if nbrs.count(other) >= 2:
                    new_cls[f.index] = other
        face_cls = new_cls

    # Apply excision to Outfit (keep class 0 + 1-ring overlap under Hair so ZERO black seam holes appear!)
    overlap_out = set()
    for f in bm_out.faces:
        if face_cls[f.index] == 0:
            overlap_out.add(f.index)
            for e in f.edges:
                for nf in e.link_faces:
                    if face_cls[nf.index] == 1 and nf.calc_center_median().z < 1.48:
                        overlap_out.add(nf.index)
    del_out = [f for f in bm_out.faces if f.index not in overlap_out]
    bmesh.ops.delete(bm_out, geom=del_out, context="FACES")
    loose_o = [v for v in bm_out.verts if not v.link_faces]
    if loose_o:
        bmesh.ops.delete(bm_out, geom=loose_o, context="VERTS")
    # Fill any small non-rim holes on back collar
    bm_out.edges.ensure_lookup_table()
    small_holes_o = [e for e in bm_out.edges if e.is_boundary and e.verts[0].co.y > -0.05]
    if small_holes_o:
        bmesh.ops.holes_fill(bm_out, edges=small_holes_o, sides=16)

    # Tuck fur collar inner rim smoothly inward & downward (3x smooth passes -> zero jagged black tears!)
    bm_out.edges.ensure_lookup_table()
    rim_edges = [
        e for e in bm_out.edges
        if e.is_boundary
        and all(1.36 < v.co.z < 1.49 and abs(v.co.x) < 0.12 and v.co.y < 0.04 for v in e.verts)
    ]
    if rim_edges:
        rim_v = list({v for e in rim_edges for v in e.verts})
        for _ in range(3):
            bmesh.ops.smooth_vert(bm_out, verts=rim_v, factor=0.60, use_axis_x=True, use_axis_y=True, use_axis_z=True)
        # Lower front-center inner collar lip ~6mm so full oval chin & jawline sit cleanly ABOVE the fur collar
        for v in rim_v:
            if v.co.y < -0.09 and abs(v.co.x) < 0.070:
                v.co.z -= 0.0065 * _gauss(abs(v.co.x), 0.038)
        ret = bmesh.ops.extrude_edge_only(bm_out, edges=rim_edges)
        ext_verts = [g for g in ret["geom"] if isinstance(g, bmesh.types.BMVert)]
        for v in ext_verts:
            v.co.x *= 0.45
            v.co.y = -0.10 + (v.co.y + 0.10) * 0.45
            v.co.z = min(v.co.z - 0.050, 1.335)

    for f in bm_out.faces:
        f.smooth = True
    bm_out.to_mesh(src_obj.data)
    bm_out.free()
    src_obj.data.update()

    # Lightly decimate lower skirt only (Z < 1.02) so combined 9-mesh tri count stays ~48k-54k
    vg_dec = src_obj.vertex_groups.new(name="_DecSkirt")
    skirt_v = [v.index for v in src_obj.data.vertices if v.co.z < 1.02]
    if skirt_v:
        vg_dec.add(skirt_v, 1.0, "REPLACE")
        dec = src_obj.modifiers.new(name="DecimateSkirt", type="DECIMATE")
        dec.ratio = 0.72
        dec.vertex_group = vg_dec.name
        bpy.context.view_layer.objects.active = src_obj
        bpy.ops.object.modifier_apply(modifier=dec.name)
        src_obj.vertex_groups.remove(src_obj.vertex_groups["_DecSkirt"])
    src_obj.data.update()

    # Apply excision to Hair (keep class 1 only)
    bm_hair = bmesh.new()
    bm_hair.from_mesh(hair_obj.data)
    bm_hair.faces.ensure_lookup_table()
    del_hair = [f for f, cls in zip(bm_hair.faces, face_cls) if cls != 1]
    bmesh.ops.delete(bm_hair, geom=del_hair, context="FACES")
    loose_h = [v for v in bm_hair.verts if not v.link_faces]
    if loose_h:
        bmesh.ops.delete(bm_hair, geom=loose_h, context="VERTS")

    # Remove tiny stray islands (< 12 faces)
    bm_hair.faces.ensure_lookup_table()
    seen = set()
    stray = []
    for f in bm_hair.faces:
        if f in seen:
            continue
        stack = [f]
        comp = []
        seen.add(f)
        while stack:
            cur = stack.pop()
            comp.append(cur)
            for e in cur.edges:
                for lf in e.link_faces:
                    if lf not in seen:
                        seen.add(lf)
                        stack.append(lf)
        if len(comp) < 12:
            stray.extend(comp)
    if stray:
        bmesh.ops.delete(bm_hair, geom=stray, context="FACES")
        loose_h2 = [v for v in bm_hair.verts if not v.link_faces]
        if loose_h2:
            bmesh.ops.delete(bm_hair, geom=loose_h2, context="VERTS")

    # Smooth cut hairline & tuck tiny earlobe-collar seam flecks cleanly (final forehead hairline fit runs after head creation!)
    bm_hair.edges.ensure_lookup_table()
    head_c = Vector((0.0, ai_nose.y + 0.085, ai_nose.z + 0.02))
    bverts = set()
    for e in bm_hair.edges:
        if e.is_boundary:
            for v in e.verts:
                if v.co.y < -0.040 and abs(v.co.x) < 0.10 and v.co.z > 1.40:
                    bverts.add(v)
    if bverts:
        for _ in range(4):
            bmesh.ops.smooth_vert(bm_hair, verts=list(bverts), factor=0.60, use_axis_x=True, use_axis_y=True, use_axis_z=True)
    for v in bverts:
        # Tuck earlobe-collar seam flecks inward toward neck
        if 1.40 < v.co.z < 1.465 and 0.040 < abs(v.co.x) < 0.095 and -0.12 < v.co.y < -0.035:
            v.co.x *= 0.88
            v.co.z -= 0.004
        dvec = head_c - v.co
        if dvec.length > 1e-4:
            v.co += dvec.normalized() * 0.005

    for v in bm_hair.verts:
        v.co.y -= 0.004
        v.co.z -= 0.003

    # Fill any tiny back-hair boundary holes
    bm_hair.edges.ensure_lookup_table()
    back_holes_h = [e for e in bm_hair.edges if e.is_boundary and e.verts[0].co.y > -0.06]
    if back_holes_h:
        bmesh.ops.holes_fill(bm_hair, edges=back_holes_h, sides=16)

    for f in bm_hair.faces:
        f.smooth = True
    bm_hair.to_mesh(hair_obj.data)
    bm_hair.free()
    hair_obj.data.update()

    print(f"[build_v2] Split complete: Outfit={len(src_obj.data.polygons)} polys, Hair={len(hair_obj.data.polygons)} polys")
    return src_obj, hair_obj, ai_nose, bounds_info


# ---------------------------------------------------------------------------
# Stage 2: Smart UV Unwrap & Multi-View 2K PBR Baking (Outfit + Hair)
# ---------------------------------------------------------------------------

def _smart_unwrap(obj: bpy.types.Object, margin: float = 0.005) -> None:
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66.0), island_margin=margin)
    bpy.ops.object.mode_set(mode="OBJECT")


def _rasterize_mesh_uv(obj: bpy.types.Object, tex_size: int) -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
    mesh = obj.data
    mesh.calc_loop_triangles()
    uv_layer = mesh.uv_layers.active.data

    pos_map = np.zeros((tex_size, tex_size, 3), dtype=np.float32)
    nrm_map = np.zeros((tex_size, tex_size, 3), dtype=np.float32)
    cov_map = np.zeros((tex_size, tex_size), dtype=np.uint8)

    verts_co = np.array([v.co[:] for v in mesh.vertices], dtype=np.float32)
    verts_no = np.array([v.normal[:] for v in mesh.vertices], dtype=np.float32)

    for tri in mesh.loop_triangles:
        v_idx = tri.vertices
        l_idx = tri.loops
        u0, v0 = uv_layer[l_idx[0]].uv
        u1, v1 = uv_layer[l_idx[1]].uv
        u2, v2 = uv_layer[l_idx[2]].uv

        px0, py0 = u0 * (tex_size - 1), (1.0 - v0) * (tex_size - 1)
        px1, py1 = u1 * (tex_size - 1), (1.0 - v1) * (tex_size - 1)
        px2, py2 = u2 * (tex_size - 1), (1.0 - v2) * (tex_size - 1)

        min_x = max(0, int(math.floor(min(px0, px1, px2))))
        max_x = min(tex_size - 1, int(math.ceil(max(px0, px1, px2))))
        min_y = max(0, int(math.floor(min(py0, py1, py2))))
        max_y = min(tex_size - 1, int(math.ceil(max(py0, py1, py2))))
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
        b0 = w0[iy, ix][:, None]
        b1 = w1[iy, ix][:, None]
        b2 = w2[iy, ix][:, None]

        pos_map[min_y + iy, min_x + ix] = (
            b0 * verts_co[v_idx[0]] + b1 * verts_co[v_idx[1]] + b2 * verts_co[v_idx[2]]
        )
        nrm_map[min_y + iy, min_x + ix] = (
            b0 * verts_no[v_idx[0]] + b1 * verts_no[v_idx[1]] + b2 * verts_no[v_idx[2]]
        )
        cov_map[min_y + iy, min_x + ix] = 1

    return pos_map, nrm_map, cov_map


def _bake_outfit_and_hair_pbr(
    outfit_obj: bpy.types.Object,
    hair_obj: bpy.types.Object,
    front_dil: np.ndarray,
    back_dil: np.ndarray,
    side_dil: np.ndarray,
    detail_img: np.ndarray,
    bounds: Dict[str, float],
    tex_size: int = 2048,
) -> Tuple[Tuple[Path, Path, Path], Tuple[Path, Path, Path]]:
    _smart_unwrap(outfit_obj, margin=0.004)
    _smart_unwrap(hair_obj, margin=0.006)

    span_x = max(bounds["span_x"], 1e-4)
    span_y = max(bounds["max_y"] - bounds["min_y"], 1e-4)

    def _project_albedo(P: np.ndarray, N: np.ndarray, is_hair: bool) -> np.ndarray:
        v_fb = 0.9834 - (P[:, 2] / TARGET_HEIGHT_M) * (0.9834 - 0.0508)
        u_f = 0.4995 + (P[:, 0] / span_x) * 0.5850
        u_b = 0.4995 - (P[:, 0] / span_x) * 0.5810

        col_f = _sample_bilinear(front_dil, u_f, v_fb)
        col_b = _sample_bilinear(back_dil, u_b, v_fb)

        # Smooth front/back blend driven by normal Y
        wf = np.clip((-N[:, 1] + 0.15) / 0.30, 0.0, 1.0)
        wf = wf * wf * (3.0 - 2.0 * wf)
        col = col_b * (1.0 - wf[:, None]) + col_f * wf[:, None]

        # Side view enhancement ONLY on lower skirt hem (Z < 0.62) — NEVER on hair buns or arms!
        if not is_hair:
            v_s = 0.9824 - (P[:, 2] / TARGET_HEIGHT_M) * (0.9824 - 0.0508)
            u_s = 0.5293 + (P[:, 1] / span_y) * 0.3730
            col_s = _sample_bilinear(side_dil, u_s, v_s)
            side_nrm = np.clip((np.abs(N[:, 0]) - 0.62) / 0.25, 0.0, 1.0)
            side_nrm = side_nrm * side_nrm * (3.0 - 2.0 * side_nrm)
            side_zone = np.where((P[:, 2] < 0.62) & (np.abs(P[:, 0]) < 0.38), 1.0, 0.0).astype(np.float32)
            ws = side_nrm * side_zone * 0.65
            col = col * (1.0 - ws[:, None]) + col_s * ws[:, None]

        # High-res ref_detail boost on front bodice & sable fur collar (for crisp filigree & pearls!)
        if not is_hair:
            # Map detail plate: chin bottom v=0.3545 (~Z=1.425), bodice bottom V-point v=0.93 (~Z=0.96)
            # Eye half_sep = 0.0424 for 0.032m -> u_scale ~ 1.325 px/m
            u_det = 0.3668 + P[:, 0] * 1.18
            v_det = 0.3545 + (1.425 - P[:, 2]) * 1.24
            in_det = (
                (N[:, 1] < -0.35)
                & (P[:, 2] >= 0.97)
                & (P[:, 2] <= 1.42)
                & (np.abs(P[:, 0]) <= 0.23)
                & (u_det >= 0.08)
                & (u_det <= 0.66)
                & (v_det >= 0.36)
                & (v_det <= 0.96)
            )
            if np.any(in_det):
                col_det = _sample_bilinear(detail_img, u_det[in_det], v_det[in_det])
                w_det = np.clip((-N[in_det, 1] - 0.35) / 0.35, 0.0, 1.0)
                w_x = 1.0 - np.clip((np.abs(P[in_det, 0]) - 0.16) / 0.07, 0.0, 1.0)
                w_z = np.clip((P[in_det, 2] - 0.97) / 0.05, 0.0, 1.0) * np.clip((1.42 - P[in_det, 2]) / 0.04, 0.0, 1.0)
                wd = (w_det * w_x * w_z * 0.65)[:, None]
                col[in_det] = col[in_det] * (1.0 - wd) + col_det * wd

        return np.clip(col, 0.0, 1.0)

    # ---- Bake Outfit ----
    pos_o, nrm_o, cov_o = _rasterize_mesh_uv(outfit_obj, tex_size)
    ys, xs = np.where(cov_o > 0)
    Po = pos_o[ys, xs]
    No = nrm_o[ys, xs]
    No = No / np.maximum(np.linalg.norm(No, axis=1, keepdims=True), 1e-6)
    col_o = _project_albedo(Po, No, is_hair=False)

    # Lift crimson velvet slightly so it reads rich ruby-crimson (not near-black) under studio lighting
    is_velvet_pre = (col_o[:, 0] > 0.06) & (col_o[:, 0] > col_o[:, 1] * 1.75) & (col_o[:, 0] > col_o[:, 2] * 1.75)
    velvet_boost = np.clip(col_o * np.array([1.32, 1.12, 1.12], dtype=np.float32), 0.0, 1.0)
    col_o = np.where(is_velvet_pre[:, None], velvet_boost, col_o)

    out_alb = np.full((tex_size, tex_size, 3), (0.28, 0.035, 0.045), dtype=np.float32)
    out_alb[ys, xs] = col_o
    out_alb = _dilate_uv_map(out_alb, cov_o > 0, iters=10)

    # Material-aware ORM for Outfit (strictly exclude sable fur collar Z >= 1.18 from metallic gold!)
    r, g, b = col_o[:, 0], col_o[:, 1], col_o[:, 2]
    lum = 0.299 * r + 0.587 * g + 0.114 * b
    sat = np.maximum(np.maximum(r, g), b) - np.minimum(np.minimum(r, g), b)

    is_collar_fur = (Po[:, 2] >= 1.18) & (np.abs(Po[:, 0]) < 0.24)
    is_gold = (
        (~is_collar_fur)
        & (r > 0.36) & (g > 0.24) & ((r - b) > 0.14) & ((g - b) > 0.07)
        & (Po[:, 2] > 0.06) & (Po[:, 2] < 1.19)
    )
    is_satin = (~is_collar_fur) & (lum > 0.58) & (sat < 0.16) & (Po[:, 2] > 0.08) & (Po[:, 2] < 1.22)
    is_velvet = (~is_collar_fur) & (r > 0.08) & (r > g * 1.8) & (r > b * 1.8)
    is_fur = (
        is_collar_fur
        | ((Po[:, 2] < 0.16) & (Po[:, 2] > 0.05) & (sat < 0.14) & (lum > 0.18))
        | ((np.abs(Po[:, 0]) > 0.25) & (Po[:, 2] > 0.78) & (Po[:, 2] < 0.96) & (sat < 0.15) & (lum < 0.55))
    )
    is_hand = (np.abs(Po[:, 0]) > 0.36) & (Po[:, 2] < 0.88) & (Po[:, 2] > 0.68)
    is_boot = Po[:, 2] < 0.10

    rough = np.full(len(ys), 0.84, dtype=np.float32)
    metal = np.zeros(len(ys), dtype=np.float32)

    rough = np.where(is_velvet, 0.88, rough)
    rough = np.where(is_satin, 0.34, rough)
    rough = np.where(is_hand, 0.52, rough)
    rough = np.where(is_boot, 0.42, rough)
    metal = np.where(is_boot, 0.05, metal)
    rough = np.where(is_gold, 0.28, rough)
    metal = np.where(is_gold, 0.82, metal)
    # Fur overrides everything on collar/cuffs/hem -> 100% soft plush matte fur
    rough = np.where(is_fur, 0.93, rough)
    metal = np.where(is_fur, 0.0, metal)

    ao = np.clip(0.84 + 0.16 * lum, 0.72, 1.0)

    out_orm = np.zeros((tex_size, tex_size, 3), dtype=np.float32)
    out_orm[:, :, 0] = 0.92
    out_orm[:, :, 1] = 0.84
    out_orm[ys, xs, 0] = ao
    out_orm[ys, xs, 1] = rough
    out_orm[ys, xs, 2] = metal
    out_orm = _dilate_uv_map(out_orm, cov_o > 0, iters=8)

    # Normal map from albedo luminance + extra embroidery relief on gold/fur
    lum_map = 0.299 * out_alb[:, :, 0] + 0.587 * out_alb[:, :, 1] + 0.114 * out_alb[:, :, 2]
    hf_o = _smooth_gaussian_3x3(lum_map, passes=1) * 0.35 + lum_map * 0.65
    gx = np.gradient(hf_o, axis=1) * 2.2
    gy = np.gradient(hf_o, axis=0) * 2.2
    out_nrm = np.stack(
        [
            np.clip(-gx * 0.5 + 0.5, 0.0, 1.0),
            np.clip(-gy * 0.5 + 0.5, 0.0, 1.0),
            np.full((tex_size, tex_size), 0.985, dtype=np.float32),
        ],
        axis=2,
    )

    out_alb_p = MODEL_DIR / "crimson_priestess_outfit_albedo.png"
    out_nrm_p = MODEL_DIR / "crimson_priestess_outfit_normal.png"
    out_orm_p = MODEL_DIR / "crimson_priestess_outfit_orm.png"
    _save_image(out_alb_p, out_alb)
    _save_image(out_nrm_p, out_nrm)
    _save_image(out_orm_p, out_orm)

    # ---- Bake Hair ----
    pos_h, nrm_h, cov_h = _rasterize_mesh_uv(hair_obj, tex_size)
    ysh, xsh = np.where(cov_h > 0)
    Ph = pos_h[ysh, xsh]
    Nh = nrm_h[ysh, xsh]
    Nh = Nh / np.maximum(np.linalg.norm(Nh, axis=1, keepdims=True), 1e-6)
    col_h = _project_albedo(Ph, Nh, is_hair=True)

    # Silky fine-strand copper-red Victorian hair with anisotropic strand normal & roughness variation
    ang_bun = np.arctan2(Ph[:, 2] - 1.56, np.abs(Ph[:, 0]) - 0.05)
    f_fine1 = 0.5 + 0.5 * np.sin(Ph[:, 0] * 2600.0 + np.sin(Ph[:, 2] * 65.0) * 3.5 + ang_bun * 72.0)
    f_fine2 = 0.5 + 0.5 * np.sin(Ph[:, 1] * 2200.0 + Ph[:, 2] * 1100.0 + ang_bun * 110.0)
    f_wave = 0.5 + 0.5 * np.sin(Ph[:, 2] * 95.0 + np.abs(Ph[:, 0]) * 80.0 + ang_bun * 14.0)
    strand = 0.44 * f_fine1 + 0.34 * f_fine2 + 0.22 * f_wave

    copper_hi = np.array([0.55, 0.24, 0.095], dtype=np.float32)
    copper_lo = np.array([0.32, 0.12, 0.045], dtype=np.float32)
    proc_hair = copper_lo[None, :] * (1.0 - strand[:, None]) + copper_hi[None, :] * strand[:, None]

    copper_mid = np.array([0.44, 0.18, 0.072], dtype=np.float32)
    is_valid_copper = (col_h[:, 0] > col_h[:, 2] * 1.5) & (col_h[:, 0] > 0.22)
    ref_clean = np.where(is_valid_copper[:, None], np.clip(col_h * 1.15, 0.0, 1.0), copper_mid[None, :])
    col_h = np.clip(0.72 * proc_hair + 0.28 * ref_clean, 0.0, 1.0)

    hair_alb = np.full((tex_size, tex_size, 3), copper_mid[None, None, :], dtype=np.float32)
    hair_alb[ysh, xsh] = col_h
    hair_alb = _dilate_uv_map(hair_alb, cov_h > 0, iters=10)

    lum_h = 0.299 * hair_alb[:, :, 0] + 0.587 * hair_alb[:, :, 1] + 0.114 * hair_alb[:, :, 2]
    hair_orm = np.zeros((tex_size, tex_size, 3), dtype=np.float32)
    hair_orm[:, :, 0] = np.clip(0.80 + 0.20 * lum_h, 0.70, 1.0)
    # Per-strand silky roughness variation (0.36 glossy highlight strands .. 0.54 deeper grooves)
    hair_orm[:, :, 1] = np.clip(0.54 - 0.18 * (lum_h / np.maximum(np.max(lum_h), 1e-4)), 0.36, 0.54)
    hair_orm[:, :, 2] = 0.0

    gxh = np.gradient(lum_h, axis=1) * 2.2
    gyh = np.gradient(lum_h, axis=0) * 2.2
    hair_nrm = np.stack(
        [
            np.clip(-gxh * 0.5 + 0.5, 0.0, 1.0),
            np.clip(-gyh * 0.5 + 0.5, 0.0, 1.0),
            np.full((tex_size, tex_size), 0.985, dtype=np.float32),
        ],
        axis=2,
    )

    hair_alb_p = MODEL_DIR / "crimson_priestess_hair_albedo.png"
    hair_nrm_p = MODEL_DIR / "crimson_priestess_hair_normal.png"
    hair_orm_p = MODEL_DIR / "crimson_priestess_hair_orm.png"
    _save_image(hair_alb_p, hair_alb)
    _save_image(hair_nrm_p, hair_nrm)
    _save_image(hair_orm_p, hair_orm)

    outfit_mat = _make_pbr_material(
        "M_crimson_priestess_Outfit",
        albedo_path=out_alb_p,
        normal_path=out_nrm_p,
        orm_path=out_orm_p,
        roughness=0.84,
    )
    outfit_obj.data.materials.clear()
    outfit_obj.data.materials.append(outfit_mat)

    hair_mat = _make_pbr_material(
        "M_crimson_priestess_Hair",
        albedo_path=hair_alb_p,
        normal_path=hair_nrm_p,
        orm_path=hair_orm_p,
        roughness=0.46,
        double_sided=True,
    )
    hair_obj.data.materials.clear()
    hair_obj.data.materials.append(hair_mat)

    print("[build_v2] Baked 2K PBR maps for Outfit and Hair.")
    return (out_alb_p, out_nrm_p, out_orm_p), (hair_alb_p, hair_nrm_p, hair_orm_p)


# ---------------------------------------------------------------------------
# Stage 3: Anatomical MPFB2 Head + Likeness Sculpt + 2K Face Projection
# ---------------------------------------------------------------------------

def _create_mpfb_head_and_assets(
    ai_nose: Vector,
) -> Tuple[bpy.types.Object, Dict[str, bpy.types.Object]]:
    macro = TargetService.get_default_macro_info_dict()
    macro.update(
        {
            "gender": 0.0,
            "age": 0.22,
            "muscle": 0.24,
            "weight": 0.18,
            "proportions": 0.54,
            "height": 0.60,
            "cupsize": 0.50,
            "firmness": 0.70,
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

    depsgraph = bpy.context.evaluated_depsgraph_get()
    for obj in [bm_obj] + list(fitted.values()):
        eval_obj = obj.evaluated_get(depsgraph)
        clean_mesh = bpy.data.meshes.new_from_object(eval_obj)
        old_mesh = obj.data
        obj.modifiers.clear()
        obj.shape_key_clear()
        obj.parent = None
        obj.matrix_world = Matrix.Identity(4)
        obj.data = clean_mesh
        bpy.data.meshes.remove(old_mesh)
        obj.data.update()

    # Normalize MPFB2 to TARGET_HEIGHT_M (1.68m) first
    verts = [v.co for v in bm_obj.data.vertices]
    min_z, max_z = min(c.z for c in verts), max(c.z for c in verts)
    cur_h = max(max_z - min_z, 1e-4)
    scale_f = TARGET_HEIGHT_M / cur_h
    mid_x = 0.5 * (min(c.x for c in verts) + max(c.x for c in verts))
    pelvis_ys = [
        c.y for c in verts
        if abs(c.x) < 0.10 and (min_z + 0.45 * cur_h) <= c.z <= (min_z + 0.55 * cur_h)
    ]
    mid_y = sum(pelvis_ys) / len(pelvis_ys) if pelvis_ys else 0.0

    for obj in [bm_obj] + list(fitted.values()):
        for v in obj.data.vertices:
            v.co.x = (v.co.x - mid_x) * scale_f
            v.co.y = (v.co.y - mid_y) * scale_f
            v.co.z = (v.co.z - min_z) * scale_f
        obj.data.update()

    # Align MPFB2 nose tip to AI nose tip inside the fur collar & twin-bun hair
    head_verts = [v.co for v in bm_obj.data.vertices if v.co.z > 1.35]
    nose_cands = [c for c in head_verts if abs(c.x) < 0.012 and 1.44 <= c.z <= 1.60]
    mpfb_nose = min(nose_cands, key=lambda c: c.y)
    mpfb_crown_z = max(c.z for c in head_verts)

    head_scale = 0.96
    # Raise head +4mm above fur collar so full soft oval chin & jawline sit cleanly with natural breathing room
    target_nose = Vector((0.0, ai_nose.y - 0.002, ai_nose.z + 0.004))
    offset = target_nose - (mpfb_nose * head_scale)
    projected_crown = mpfb_crown_z * head_scale + offset.z
    if projected_crown > 1.618:
        offset.z -= (projected_crown - 1.618)

    for obj in [bm_obj] + list(fitted.values()):
        for v in obj.data.vertices:
            v.co = v.co * head_scale + offset
        obj.data.update()

    # Cut bm_obj cleanly inside fur collar (Z = 1.31m)
    bm_h = bmesh.new()
    bm_h.from_mesh(bm_obj.data)
    del_f = [f for f in bm_h.faces if f.calc_center_median().z < 1.31]
    bmesh.ops.delete(bm_h, geom=del_f, context="FACES")
    loose_v = [v for v in bm_h.verts if not v.link_faces]
    if loose_v:
        bmesh.ops.delete(bm_h, geom=loose_v, context="VERTS")
    for f in bm_h.faces:
        f.smooth = True
    bm_h.to_mesh(bm_obj.data)
    bm_h.free()

    bm_obj.name = "CrimsonPriestess_Head"
    bm_obj.data.name = "CrimsonPriestess_Head"
    bm_obj.data.update()
    return bm_obj, fitted


def _measure_head_landmarks(head_obj: bpy.types.Object, eyes_obj: bpy.types.Object) -> Dict[str, Vector]:
    verts = [v.co.copy() for v in head_obj.data.vertices]
    z_min, z_max = min(v.z for v in verts), max(v.z for v in verts)
    x_min, x_max = min(v.x for v in verts), max(v.x for v in verts)
    y_min, y_max = min(v.y for v in verts), max(v.y for v in verts)

    l_eye_pts = [v.co for v in eyes_obj.data.vertices if v.co.x >= 0.0]
    r_eye_pts = [v.co for v in eyes_obj.data.vertices if v.co.x < 0.0]
    l_eye_c = sum(l_eye_pts, Vector((0.0, 0.0, 0.0))) / float(len(l_eye_pts))
    r_eye_c = sum(r_eye_pts, Vector((0.0, 0.0, 0.0))) / float(len(r_eye_pts))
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
    z_upper_lip_top = max((p.z for p in outer_mid_lips), default=eye_z - 0.052)
    z_lower_lip_bot = min((p.z for p in outer_mid_lips), default=eye_z - 0.076)
    z_mouth_slit = 0.5 * (z_upper_lip_top + z_lower_lip_bot) + 0.0010
    mouth_c = Vector((0.0, y_lip_front + 0.004, z_mouth_slit))

    nose_cands = [v for v in verts if abs(v.x) < 0.010 and (z_upper_lip_top + 0.006) < v.z < (eye_z - 0.008)]
    nose_tip = min(nose_cands, key=lambda v: v.y) if nose_cands else Vector((0.0, y_min, z_mouth_slit + 0.030))

    chin_cands = [
        v for v in verts
        if abs(v.x) < 0.015 and v.y < y_lip_front + 0.025 and (z_lower_lip_bot - 0.045) < v.z < (z_lower_lip_bot - 0.010)
    ]
    chin_pt = min(chin_cands, key=lambda v: v.z) if chin_cands else Vector((0.0, y_lip_front + 0.012, z_lower_lip_bot - 0.028))

    vg_ears = head_obj.vertex_groups.get("ears")
    ear_pts: List[Vector] = []
    if vg_ears:
        e_idx = vg_ears.index
        ear_pts = [v.co.copy() for v in head_obj.data.vertices if any(g.group == e_idx for g in v.groups)]
    ear_z = sum(p.z for p in ear_pts) / float(len(ear_pts)) if ear_pts else (eye_z - 0.014)
    ear_y = sum(p.y for p in ear_pts) / float(len(ear_pts)) if ear_pts else (0.5 * (y_min + y_max))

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
    }


def _sculpt_likeness_proportions(
    head_obj: bpy.types.Object,
    lm: Dict[str, Vector],
    companion_objs: Optional[List[bpy.types.Object]] = None,
) -> None:
    """Warp MPFB2 head + mouth/lash companions to exact metric ratios measured from ref_detail."""
    le = lm["left_eye"]
    re = lm["right_eye"]
    mc = lm["mouth"]
    nt = lm["nose_tip"]
    chin = lm["chin"]

    ipd = max(abs(re.x - le.x), 0.056)
    z_eye = 0.5 * (le.z + re.z)
    # Measured from ref_detail coordinate grid:
    # eye-to-mouth = 0.99 * IPD, eye-to-chin = 1.50 * IPD, eye-to-nose = 0.54 * IPD
    cur_eye_mouth = max(z_eye - mc.z, 0.04)
    target_eye_mouth = 0.99 * ipd
    dz_mouth = cur_eye_mouth - target_eye_mouth  # positive = lift lower face up to match compact youthful oval!

    def _vertical_lift(z: float) -> float:
        if z >= z_eye - 0.008:
            return 0.0
        t = _smoothstep(z_eye - 0.008, mc.z, z)
        return dz_mouth * t

    # Apply exact lower-face vertical proportion lock to head + teeth + tongue + eyelashes
    all_objs = [head_obj] + (companion_objs or [])
    for obj in all_objs:
        for v in obj.data.vertices:
            v.co.z += _vertical_lift(v.co.z)
        obj.data.update()

    # Recompute shifted landmark Zs
    mc_z = mc.z + _vertical_lift(mc.z)
    nt_z = nt.z + _vertical_lift(nt.z)
    chin_z = chin.z + _vertical_lift(chin.z)

    for v in head_obj.data.vertices:
        p = v.co
        ax = abs(p.x)
        # 1. Heart-oval facial width: broader soft cheekbones (+7.5%), smooth youthful cheek fullness (zero gaunt hollows!), soft oval jaw (+7.5%)
        if p.y < lm["ear_y"].y + 0.015:
            if mc_z - 0.012 < p.z < z_eye + 0.006:
                w_cheek = _gauss(p.z - (0.50 * z_eye + 0.50 * mc_z), 0.026) * _smoothstep(0.016, 0.056, ax)
                p.x *= (1.0 + 0.075 * w_cheek)
                p.y -= 0.0036 * w_cheek
            if p.z < mc_z + 0.012:
                w_jaw = _smoothstep(mc_z + 0.012, chin_z + 0.008, p.z) * _smoothstep(0.015, 0.050, ax)
                p.x *= (1.0 + 0.078 * w_jaw)
                # Gently round chin tip (not pointy!)
                w_chin = _gauss(p.z - chin_z, 0.013) * _smoothstep(0.036, 0.005, ax)
                p.x *= (1.0 + 0.15 * w_chin)
                p.z += 0.0018 * w_chin

        # 2. Refined delicate straight nose matching ref_detail & ref_side
        if ax < 0.016 and nt_z - 0.006 < p.z < z_eye + 0.005 and p.y < le.y - 0.005:
            w_br = _gauss(ax, 0.0065) * _gauss(p.z - (0.55 * z_eye + 0.45 * nt_z), 0.012)
            p.y -= 0.0022 * w_br
            # Softly refine nose tip (narrow slightly, keep rounded)
            w_tip = _gauss(ax, 0.011) * _gauss(p.z - nt_z, 0.008)
            p.x *= (1.0 - 0.05 * w_tip)

        # 3. Full pillowy rose lips with crisp Cupid's bow (+7% width, lush lower lip)
        d_lip = (p - Vector((0.0, mc.y - 0.003, mc_z))).length
        if d_lip < 0.032 and p.y < lm["ear_y"].y:
            w_lip = _gauss(d_lip, 0.016) * _smoothstep(0.028, 0.003, ax)
            p.x *= (1.0 + 0.07 * w_lip)
            p.y -= 0.0032 * w_lip
            # Fuller lower lip cushion
            if p.z < mc_z - 0.001:
                w_lo_lip = _gauss(p.z - (mc_z - 0.006), 0.005) * _smoothstep(0.022, 0.002, ax)
                p.y -= 0.0022 * w_lo_lip
                p.z -= 0.0012 * w_lo_lip

        # 4. Calm, slightly hooded almond eyelids matching ref_detail (veil top ~22% of iris, subtle outer almond lift)
        for ec in (le, re):
            dx_e = p.x - ec.x
            if abs(dx_e) < 0.016 and p.y < ec.y + 0.006:
                if ec.z + 0.0005 < p.z < ec.z + 0.012:
                    w_up = _gauss(abs(dx_e), 0.0095) * _gauss(abs(p.z - (ec.z + 0.0046)), 0.0040)
                    p.z -= 0.0024 * w_up
                elif ec.z - 0.008 < p.z < ec.z - 0.0005:
                    w_lo = _gauss(abs(dx_e), 0.0085) * _gauss(abs(p.z - (ec.z - 0.0040)), 0.0030)
                    p.z += 0.0008 * w_lo
                # Subtle outer-corner almond lift
                is_outer = (dx_e > 0.006) if ec.x > 0.0 else (dx_e < -0.006)
                if is_outer and abs(p.z - ec.z) < 0.007:
                    w_out = _gauss(abs(dx_e) - 0.011, 0.004) * _gauss(p.z - ec.z, 0.004)
                    p.z += 0.0014 * w_out
    head_obj.data.update()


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
    detail_img: np.ndarray,
    tex_size: int = 2048,
) -> Tuple[Path, Path, Path]:
    face_alb_p = MODEL_DIR / "crimson_priestess_face_albedo.png"
    face_nrm_p = MODEL_DIR / "crimson_priestess_face_normal.png"
    face_orm_p = MODEL_DIR / "crimson_priestess_face_orm.png"

    mh_skin_path = Path(
        LocationService.get_user_data("skins/young_asian_female/young_lightskinned_female_diffuse3.png")
    )
    base_skin = _load_image_rgb(mh_skin_path)
    fh, fw = detail_img.shape[:2]

    # Sample pale porcelain forehead skin tone from ref_detail
    ref_patch = detail_img[int(fh * 0.18) : int(fh * 0.215), int(fw * 0.32) : int(fw * 0.41)]
    ref_mean = np.median(ref_patch.reshape(-1, 3), axis=0)

    mh_patch = base_skin[int(tex_size * 0.25) : int(tex_size * 0.45), int(tex_size * 0.30) : int(tex_size * 0.48)]
    mh_mean = np.median(mh_patch.reshape(-1, 3), axis=0)
    gain = np.clip(ref_mean / np.maximum(mh_mean, 1e-3), 0.85, 1.35)
    skin_matched = np.clip(base_skin * gain[None, None, :], 0.0, 1.0)

    # Rasterize head
    mesh = head_obj.data
    mesh.calc_loop_triangles()
    uv_layer = mesh.uv_layers.active.data

    pos_map = np.zeros((tex_size, tex_size, 3), dtype=np.float32)
    nrm_map = np.zeros((tex_size, tex_size, 3), dtype=np.float32)
    ear_map = np.zeros((tex_size, tex_size), dtype=np.float32)
    scalp_map = np.zeros((tex_size, tex_size), dtype=np.float32)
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

    scalp_w = np.zeros(len(mesh.vertices), dtype=np.float32)
    vg_scalp = head_obj.vertex_groups.get("scalp")
    if vg_scalp:
        s_idx = vg_scalp.index
        for v in mesh.vertices:
            for g in v.groups:
                if g.group == s_idx:
                    scalp_w[v.index] = max(scalp_w[v.index], float(g.weight))

    for tri in mesh.loop_triangles:
        v_idx = tri.vertices
        l_idx = tri.loops
        u0, v0 = uv_layer[l_idx[0]].uv
        u1, v1 = uv_layer[l_idx[1]].uv
        u2, v2 = uv_layer[l_idx[2]].uv

        px0, py0 = u0 * (tex_size - 1), (1.0 - v0) * (tex_size - 1)
        px1, py1 = u1 * (tex_size - 1), (1.0 - v1) * (tex_size - 1)
        px2, py2 = u2 * (tex_size - 1), (1.0 - v2) * (tex_size - 1)

        min_x = max(0, int(math.floor(min(px0, px1, px2))))
        max_x = min(tex_size - 1, int(math.ceil(max(px0, px1, px2))))
        min_y = max(0, int(math.floor(min(py0, py1, py2))))
        max_y = min(tex_size - 1, int(math.ceil(max(py0, py1, py2))))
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
        scalp_map[min_y + iy, min_x + ix] = b0[:, 0] * scalp_w[v_idx[0]] + b1[:, 0] * scalp_w[v_idx[1]] + b2[:, 0] * scalp_w[v_idx[2]]
        orig_uv_map[min_y + iy, min_x + ix] = b0 * orig_head_uvs[l_idx[0]] + b1 * orig_head_uvs[l_idx[1]] + b2 * orig_head_uvs[l_idx[2]]
        main_island_map[min_y + iy, min_x + ix] = b0[:, 0] * is_main_island[l_idx[0]] + b1[:, 0] * is_main_island[l_idx[1]] + b2[:, 0] * is_main_island[l_idx[2]]
        cov_map[min_y + iy, min_x + ix] = 1

    ys_c, xs_c = np.where(cov_map > 0)
    raw_base_px = _sample_bilinear(skin_matched, orig_uv_map[ys_c, xs_c, 0], 1.0 - orig_uv_map[ys_c, xs_c, 1])
    # Warm natural ivory-porcelain base tone (removes chalky cool-pink cast)
    warm_porcelain = np.clip(ref_mean * np.array([1.01, 0.985, 0.955], dtype=np.float32), 0.0, 1.0)
    base_px = 0.18 * raw_base_px + 0.82 * warm_porcelain[None, :]

    P = pos_map[ys_c, xs_c]
    N = nrm_map[ys_c, xs_c]
    N = N / np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-6)
    E = ear_map[ys_c, xs_c]
    S_scalp = scalp_map[ys_c, xs_c]
    M_main = main_island_map[ys_c, xs_c]

    neck_tone = ref_mean * 0.96

    # Clamp anterior face sampling inside face skin bounds of ref_detail (zero hair/background bleed!)
    rr, rg_c, rb = detail_img[:, :, 0], detail_img[:, :, 1], detail_img[:, :, 2]
    r_fg = (rr > 0.36) & (rr - rb > 0.03) & (rr - rg_c > 0.005)
    r_fg[:, : int(fw * 0.25)] = False
    r_fg[:, int(fw * 0.49) :] = False
    r_fg[: int(fh * 0.155), :] = False
    r_fg[int(fh * 0.365) :, :] = False
    r_er = r_fg.copy()
    for _ in range(6):
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            r_er = r_er & np.roll(np.roll(r_er, dy, axis=0), dx, axis=1)

    umin_r = np.full(fh, 0.30, dtype=np.float32)
    umax_r = np.full(fh, 0.43, dtype=np.float32)
    for ry in range(fh):
        xs_v = np.where(r_er[ry])[0]
        if len(xs_v) >= 18:
            umin_r[ry] = float(xs_v[0] + 3) / float(fw)
            umax_r[ry] = float(xs_v[-1] - 3) / float(fw)

    # Exact measured landmark mapping (3D Z -> ref_detail V from verified grid)
    z_keys = np.array(
        [
            lm["bbox_min"].z,
            lm["chin"].z,
            lm["z_lower_lip_bot"].z,
            lm["mouth"].z,
            lm["z_upper_lip_top"].z,
            lm["nose_tip"].z,
            lm["left_eye"].z,
            lm["left_eye"].z + 0.0185,
            lm["bbox_max"].z,
        ],
        dtype=np.float32,
    )
    v_keys = np.array(
        [
            0.366,  # neck
            0.358,  # chin bottom (grid-verified)
            0.333,  # lower lip bottom (grid-verified)
            0.319,  # mouth slit (grid-verified)
            0.308,  # upper lip top (grid-verified)
            0.285,  # nose tip (grid-verified)
            0.244,  # eye center (grid-verified)
            0.220,  # eyebrow arch (grid-verified)
            0.165,  # forehead hairline (grid-verified)
        ],
        dtype=np.float32,
    )
    for i in range(1, len(z_keys)):
        if z_keys[i] <= z_keys[i - 1]:
            z_keys[i] = z_keys[i - 1] + 1e-4

    v_front = np.interp(P[:, 2], z_keys, v_keys)
    eye_x_3d = max(abs(lm["left_eye"].x), 0.026)
    u_mid = 0.3670
    # Slightly tighter horizontal mapping (0.0362) keeps bright freckled mid-cheeks on 3D cheeks & prevents dark side-face shadow wrap
    u_scale = 0.0362 / eye_x_3d
    u_front = u_mid + P[:, 0] * u_scale

    y_idx = np.clip((v_front * (fh - 1)).astype(np.int32), 0, fh - 1)
    u_c = np.clip(u_front, umin_r[y_idx], np.maximum(umin_r[y_idx] + 0.02, umax_r[y_idx]))
    c_front = _sample_bilinear(detail_img, u_c, np.clip(v_front, 0.165, 0.358))

    # Prevent ONLY 2D sclera / green iris / dark pupil from baking onto 3D eyelid rims (preserve real eyelid pinkness!)
    z_eye = lm["left_eye"].z
    in_eye_band = (
        (np.abs(P[:, 0]) >= 0.014) & (np.abs(P[:, 0]) <= 0.047) & (np.abs(P[:, 2] - z_eye) <= 0.0068)
    )
    c_lum = 0.299 * c_front[:, 0] + 0.587 * c_front[:, 1] + 0.114 * c_front[:, 2]
    is_eye_px = (((c_front[:, 0] - c_front[:, 2]) < 0.055) & (c_front[:, 1] > 0.38)) | (c_lum < 0.20)
    w_eye_mask = np.where(in_eye_band & is_eye_px, 1.0, 0.0).astype(np.float32)[:, None]
    lid_skin = (ref_mean * np.array([0.92, 0.83, 0.80], dtype=np.float32))[None, :]
    c_front = c_front * (1.0 - w_eye_mask) + lid_skin * w_eye_mask

    # Gently lift dark side-cheek / under-chin shadow pockets while preserving real brows, eyes, nostrils, freckles & rose lips!
    ref_lum = float(0.299 * ref_mean[0] + 0.587 * ref_mean[1] + 0.114 * ref_mean[2])
    c_lum2 = 0.299 * c_front[:, 0] + 0.587 * c_front[:, 1] + 0.114 * c_front[:, 2]
    excl_lip = np.exp(-0.5 * ((P[:, 0] / 0.026) ** 2 + ((P[:, 2] - lm["mouth"].z) / 0.012) ** 2))
    excl_nos = np.exp(-0.5 * ((P[:, 0] / 0.013) ** 2 + ((P[:, 2] - (lm["nose_tip"].z - 0.004)) / 0.007) ** 2))
    excl_brow = np.exp(-0.5 * (((np.abs(P[:, 0]) - 0.028) / 0.022) ** 2 + ((P[:, 2] - (z_eye + 0.017)) / 0.008) ** 2))
    w_prot = np.clip(np.maximum(np.maximum(excl_lip, excl_nos), excl_brow), 0.0, 1.0)
    # Target lateral cheeks & under-chin where dark ambient shading appeared
    w_cheek_lat = np.clip((np.abs(P[:, 0]) - 0.022) / 0.020, 0.0, 1.0) * np.clip((z_eye - 0.006 - P[:, 2]) / 0.018, 0.0, 1.0)
    w_chin_z = np.clip((lm["z_lower_lip_bot"].z - 0.005 - P[:, 2]) / 0.016, 0.0, 1.0)
    w_lift_zone = (1.0 - w_prot) * np.clip(np.maximum(w_cheek_lat, w_chin_z), 0.0, 1.0)
    lift_factor = 1.0 + w_lift_zone * np.where(
        c_lum2 < ref_lum * 0.88, np.clip((ref_lum * 0.91) / np.maximum(c_lum2, 1e-3), 1.0, 1.28) - 1.0, 0.0
    ).astype(np.float32)
    c_front = np.clip(c_front * lift_factor[:, None], 0.0, 1.0)

    # Smooth anterior facial blend mask (zero side/temple wrap, full brow & forehead coverage)
    z_face_mid = 0.5 * (z_eye + lm["mouth"].z) + 0.006
    nx_n = P[:, 0] / 0.062
    nz_n = (P[:, 2] - z_face_mid) / np.where(P[:, 2] < z_face_mid, 0.082, 0.084).astype(np.float32)
    r_oval = np.sqrt(nx_n * nx_n + nz_n * nz_n)
    w_oval = np.clip(1.0 - np.clip((r_oval - 0.76) / 0.28, 0.0, 1.0), 0.0, 1.0)
    w_oval = w_oval * w_oval * (3.0 - 2.0 * w_oval)

    w_nrm = 1.0 - np.clip((np.abs(N[:, 0]) - 0.52) / 0.30, 0.0, 1.0)
    w_nrm = w_nrm * w_nrm * (3.0 - 2.0 * w_nrm)
    w_y = np.clip((lm["ear_y"].y - 0.016 - P[:, 1]) / 0.024, 0.0, 1.0)
    w_ear_ex = np.clip(1.0 - E * 4.0, 0.0, 1.0)
    w_above_chin = np.clip((P[:, 2] - (lm["chin"].z - 0.004)) / 0.024, 0.0, 1.0)
    w_above_chin = w_above_chin * w_above_chin * (3.0 - 2.0 * w_above_chin)
    w_face = w_oval * w_nrm * w_y * w_ear_ex * (M_main > 0.5).astype(np.float32) * w_above_chin

    blended = base_px * (1.0 - w_face[:, None]) + c_front * w_face[:, None]

    # Subtle lashline definition along upper eyelid margin ONLY (NO fake procedural freckles, NO fake procedural brows!)
    ax = np.abs(P[:, 0])
    lid_z = z_eye + 0.0038
    lid_lat = np.clip((ax - 0.015) / 0.004, 0.0, 1.0) * np.clip((0.042 - ax) / 0.005, 0.0, 1.0)
    w_lashline = lid_lat * np.exp(-0.5 * ((P[:, 2] - lid_z) / 0.0010) ** 2) * w_face
    lash_col = np.array([0.36, 0.20, 0.15], dtype=np.float32)
    blended = blended * (1.0 - 0.32 * w_lashline[:, None]) + lash_col[None, :] * (0.32 * w_lashline[:, None])

    # Keep entire anterior forehead 100% clean pale porcelain skin (zero tan band!); tint ONLY posterior scalp behind ears
    w_root_back = np.clip((P[:, 1] - (lm["ear_y"].y + 0.008)) / 0.022, 0.0, 1.0) * np.clip((P[:, 2] - z_eye) / 0.025, 0.0, 1.0)
    w_root = w_root_back * 0.85 * (1.0 - np.clip(E * 4.0, 0.0, 1.0)) * M_main
    auburn_root = np.array([0.44, 0.20, 0.09], dtype=np.float32)
    blended = blended * (1.0 - w_root[:, None]) + auburn_root[None, :] * w_root[:, None]

    # Darken oral cavity interior
    in_oral = (
        (M_main < 0.5)
        & (P[:, 2] >= lm["chin"].z + 0.014)
        & (P[:, 2] < lm["nose_tip"].z - 0.010)
        & (np.abs(P[:, 0]) < 0.036)
        & (P[:, 1] > lm["mouth"].y + 0.004)
    )
    oral_dark = np.array([0.28, 0.13, 0.13], dtype=np.float32)
    blended = np.where(in_oral[:, None], 0.35 * blended + 0.65 * oral_dark[None, :], blended)

    face_alb = np.full((tex_size, tex_size, 3), neck_tone[None, None, :], dtype=np.float32)
    face_alb[ys_c, xs_c] = np.clip(blended, 0.0, 1.0)
    face_alb = _dilate_uv_map(face_alb, cov_map > 0, iters=8)
    _save_image(face_alb_p, face_alb)

    lum_f = 0.299 * face_alb[:, :, 0] + 0.587 * face_alb[:, :, 1] + 0.114 * face_alb[:, :, 2]
    hf = _smooth_gaussian_3x3(lum_f, passes=4) * 0.022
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
    r_px = np.where(np.linalg.norm(P - nose_np[None, :], axis=1) < 0.024, 0.44, r_px)
    r_px = np.where(np.linalg.norm(P - mouth_np[None, :], axis=1) < 0.022, 0.36, r_px)
    orm[ys_c, xs_c, 0] = np.clip(0.88 + 0.12 * lum_f[ys_c, xs_c] - 0.06 * E, 0.78, 1.0)
    orm[ys_c, xs_c, 1] = r_px
    _save_image(face_orm_p, orm)

    return face_alb_p, face_nrm_p, face_orm_p


def _build_light_green_eyes(eyes_obj: bpy.types.Object) -> Tuple[bpy.types.Object, bpy.types.Object]:
    eye_alb_p = MODEL_DIR / "crimson_priestess_eye_albedo.png"
    eye_orm_p = MODEL_DIR / "crimson_priestess_eye_orm.png"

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

    # Softer luminous sage-emerald iris matching ref_detail ([0.431, 0.467, 0.365])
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

    eye_mat = _make_pbr_material("M_crimson_priestess_Eye", albedo_path=eye_alb_p, orm_path=eye_orm_p, roughness=0.05, coat=0.95)

    out_eyes: List[bpy.types.Object] = []
    for name, keep_left in (("CrimsonPriestess_Eye_L", True), ("CrimsonPriestess_Eye_R", False)):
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
        r_max = max(max(abs(p.x - center.x) for p in pts), max(abs(p.z - center.z) for p in pts), 0.013)
        medial_dx = -0.0010 if keep_left else 0.0010
        uv_l = bm.loops.layers.uv.verify()
        for v in bm.verts:
            rel = v.co - center
            v.co = Vector((center.x + rel.x * 0.96 + medial_dx, center.y + rel.y * 0.99 - 0.0004, center.z + rel.z * 0.99))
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


def _build_auburn_eyelashes(lash_obj: bpy.types.Object) -> bpy.types.Object:
    lash_alb_p = MODEL_DIR / "crimson_priestess_lash_albedo.png"
    mh_lash_tex = Path(LocationService.get_user_data("eyelashes/eyelashes01/eyelashes01.png"))
    if mh_lash_tex.exists():
        src = _load_image_rgba(mh_lash_tex)
        lum = 0.299 * src[:, :, 0] + 0.587 * src[:, :, 1] + 0.114 * src[:, :, 2]
        alpha = np.where(np.std(src[:, :, 3]) > 0.05, src[:, :, 3], 1.0 - lum)
        rgba = np.zeros_like(src)
        rgba[:, :, 0], rgba[:, :, 1], rgba[:, :, 2] = 0.26, 0.10, 0.05
        rgba[:, :, 3] = np.clip(alpha * 1.2, 0.0, 1.0)
    else:
        sz = 512
        yy, xx = np.mgrid[0:sz, 0:sz].astype(np.float32) / float(sz)
        rgba = np.zeros((sz, sz, 4), dtype=np.float32)
        rgba[:, :, :3] = np.array([0.26, 0.10, 0.05], dtype=np.float32)
        rgba[:, :, 3] = np.clip(np.power(0.5 + 0.5 * np.sin(xx * math.pi * 56.0), 2.2) * (1.0 - yy * 0.95), 0.0, 1.0)
    _save_image(lash_alb_p, rgba)

    lash_mat = _make_pbr_material("M_crimson_priestess_Eyelashes", albedo_path=lash_alb_p, roughness=0.50, alpha_mode="HASHED", double_sided=True)
    lash_obj.name = "CrimsonPriestess_Eyelashes"
    lash_obj.data.name = "CrimsonPriestess_Eyelashes"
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
    mouth_alb_p = MODEL_DIR / "crimson_priestess_mouth_albedo.png"
    tongue_alb_p = MODEL_DIR / "crimson_priestess_tongue_albedo.png"

    mh_t = Path(LocationService.get_user_data("teeth/teeth_base/teeth.png"))
    t_img = _load_image_rgb(mh_t) if mh_t.exists() else np.full((512, 512, 3), (0.93, 0.90, 0.85), dtype=np.float32)
    _save_image(mouth_alb_p, np.clip(t_img * 1.15, 0.0, 0.96))

    mh_tg = Path(LocationService.get_user_data("tongue/tongue01/tongue01_diffuse.png"))
    tg_img = _load_image_rgb(mh_tg) if mh_tg.exists() else np.full((512, 512, 3), (0.76, 0.38, 0.40), dtype=np.float32)
    _save_image(tongue_alb_p, tg_img)

    teeth_mat = _make_pbr_material("M_crimson_priestess_Mouth", albedo_path=mouth_alb_p, roughness=0.20, coat=0.75)
    tongue_mat = _make_pbr_material("M_crimson_priestess_Tongue", albedo_path=tongue_alb_p, roughness=0.32, coat=0.45)

    z_split = lm["mouth"].z
    out_t: List[bpy.types.Object] = []
    for name, is_upper in (("CrimsonPriestess_Teeth_Upper", True), ("CrimsonPriestess_Teeth_Lower", False)):
        tc = teeth_obj.copy()
        tc.data = teeth_obj.data.copy()
        tc.name = name
        tc.data.name = name
        bpy.context.collection.objects.link(tc)
        bm = bmesh.new()
        bm.from_mesh(tc.data)
        del_f = [f for f in bm.faces if (f.calc_center_median().z < z_split if is_upper else f.calc_center_median().z >= z_split)]
        bmesh.ops.delete(bm, geom=del_f, context="FACES")
        loose = [v for v in bm.verts if not v.link_faces]
        if loose:
            bmesh.ops.delete(bm, geom=loose, context="VERTS")
        for f in bm.faces:
            f.smooth = True
        bm.to_mesh(tc.data)
        bm.free()
        tc.data.materials.clear()
        tc.data.materials.append(teeth_mat)
        tc.data.update()
        out_t.append(tc)

    bpy.data.objects.remove(teeth_obj, do_unlink=True)
    tongue_obj.name = "CrimsonPriestess_Tongue"
    tongue_obj.data.name = "CrimsonPriestess_Tongue"
    for p in tongue_obj.data.polygons:
        p.use_smooth = True
    tongue_obj.data.materials.clear()
    tongue_obj.data.materials.append(tongue_mat)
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
    jaw_pivot = Vector((0.0, lm["ear_y"].y + 0.012, lm["ear_y"].z - 0.022))
    brow_z = le.z + 0.019
    neck_freeze_z = lm["bbox_min"].z + 0.008

    def _delta(shape: str, p: Vector) -> Vector:
        if p.y > lm["ear_y"].y + 0.01 or p.z < neck_freeze_z:
            return Vector((0.0, 0.0, 0.0))
        d = Vector((0.0, 0.0, 0.0))
        is_left = shape.endswith("Left")
        ec = le if is_left else re
        sx = 1.0 if is_left else -1.0

        if shape in ("eyeBlinkLeft", "eyeBlinkRight"):
            w = _gauss((p - ec).length, 0.017)
            d.z += (-0.0082 if p.z >= ec.z - 0.002 else 0.0020) * w
        elif shape in ("eyeWideLeft", "eyeWideRight"):
            w = _gauss((p - ec).length, 0.017)
            d.z += (0.0052 if p.z >= ec.z else -0.0018) * w
        elif shape in ("eyeSquintLeft", "eyeSquintRight"):
            w = _gauss((p - (ec + Vector((0.0, 0.0, -0.007)))).length, 0.019)
            d.z += 0.0042 * w
            d.y -= 0.0014 * w
        elif shape.startswith("eyeLook"):
            w = _gauss((p - ec).length, 0.016)
            if "Down" in shape:
                d.z -= 0.0032 * w
            elif "Up" in shape:
                d.z += 0.0032 * w
            elif "In" in shape:
                d.x -= sx * 0.0026 * w
            elif "Out" in shape:
                d.x += sx * 0.0026 * w
        elif shape == "jawOpen" and p.z < mc.z + 0.003:
            w = (
                _smoothstep(mc.z + 0.003, mc.z - 0.002, p.z)
                * _smoothstep(lm["ear_y"].y + 0.005, chin.y + 0.010, p.y)
                * _smoothstep(0.060, 0.034, abs(p.x))
                * _smoothstep(neck_freeze_z, neck_freeze_z + 0.014, p.z)
            )
            rot = Matrix.Rotation(math.radians(11.0), 3, "X")
            d = ((jaw_pivot + rot @ (p - jaw_pivot)) - p) * w
        elif shape == "jawForward":
            d.y -= 0.0075 * _smoothstep(mc.z + 0.005, chin.z, p.z)
        elif shape in ("jawLeft", "jawRight"):
            d.x += (0.0075 if shape == "jawLeft" else -0.0075) * _smoothstep(mc.z + 0.005, chin.z, p.z)
        elif shape == "mouthClose":
            w = _gauss((p - mc).length, 0.022)
            d.z += (0.0055 if p.z < mc.z else -0.0028) * w
        elif shape in ("mouthFunnel", "mouthPucker"):
            w = _gauss((p - mc).length, 0.024)
            d.x -= p.x * (0.38 if shape == "mouthPucker" else 0.26) * w
            d.y -= (0.010 if shape == "mouthPucker" else 0.008) * w
        elif shape in ("mouthLeft", "mouthRight"):
            d.x += (0.0085 if shape == "mouthLeft" else -0.0085) * _gauss((p - mc).length, 0.028)
        elif shape in ("mouthSmileLeft", "mouthSmileRight"):
            corner = Vector((sx * 0.026, mc.y + 0.007, mc.z - 0.002))
            w = _gauss((p - corner).length, 0.015) * _smoothstep(0.007, 0.019, abs(p.x))
            d.x += sx * 0.0070 * w
            d.z += 0.0125 * w
            d.y += 0.0060 * w
        elif shape in ("mouthFrownLeft", "mouthFrownRight"):
            w = _gauss((p - Vector((sx * 0.020, mc.y, mc.z))).length, 0.022)
            d.z -= 0.0070 * w
        elif shape in ("mouthDimpleLeft", "mouthDimpleRight"):
            w = _gauss((p - Vector((sx * 0.028, mc.y, mc.z))).length, 0.019)
            d.x += sx * 0.0038 * w
            d.y += 0.0048 * w
        elif shape in ("mouthStretchLeft", "mouthStretchRight"):
            w = _gauss((p - Vector((sx * 0.020, mc.y, mc.z))).length, 0.024)
            d.x += sx * 0.0090 * w
        elif shape in ("mouthRollLower", "mouthRollUpper"):
            lz = mc.z - 0.005 if "Lower" in shape else mc.z + 0.005
            w = _gauss((p - Vector((0.0, mc.y, lz))).length, 0.019)
            d.y += 0.0050 * w
            d.z += (0.0028 if "Lower" in shape else -0.0028) * w
        elif shape in ("mouthShrugLower", "mouthShrugUpper"):
            lz = mc.z - 0.005 if "Lower" in shape else mc.z + 0.005
            w = _gauss((p - Vector((0.0, mc.y, lz))).length, 0.020)
            d.z += 0.0050 * w
        elif shape in ("mouthPressLeft", "mouthPressRight"):
            w = _gauss((p - Vector((sx * 0.014, mc.y, mc.z))).length, 0.017)
            d.y += 0.0032 * w
        elif shape in ("mouthUpperUpLeft", "mouthUpperUpRight"):
            d.z += 0.0060 * _gauss((p - Vector((sx * 0.013, mc.y, mc.z + 0.005))).length, 0.017)
        elif shape in ("mouthLowerDownLeft", "mouthLowerDownRight"):
            d.z -= 0.0090 * _gauss((p - Vector((sx * 0.013, mc.y, mc.z - 0.005))).length, 0.017)
        elif shape == "browInnerUp":
            d.z += 0.0080 * _gauss((p - Vector((0.0, le.y - 0.01, brow_z))).length, 0.022)
        elif shape in ("browDownLeft", "browDownRight"):
            w = _gauss((p - Vector((sx * 0.025, le.y - 0.01, brow_z))).length, 0.022)
            d.z -= 0.0070 * w
        elif shape in ("browOuterUpLeft", "browOuterUpRight"):
            d.z += 0.0075 * _gauss((p - Vector((sx * 0.042, le.y - 0.005, brow_z))).length, 0.020)
        elif shape == "cheekPuff":
            w = max(
                _gauss((p - Vector((0.044, mc.y + 0.015, mc.z + 0.013))).length, 0.026),
                _gauss((p - Vector((-0.044, mc.y + 0.015, mc.z + 0.013))).length, 0.026),
            )
            d.x += (1.0 if p.x >= 0.0 else -1.0) * 0.009 * w
            d.y -= 0.007 * w
        elif shape in ("cheekSquintLeft", "cheekSquintRight"):
            w = _gauss((p - Vector((sx * 0.040, ec.y - 0.004, ec.z - 0.020))).length, 0.024)
            d.z += 0.0060 * w
        elif shape in ("noseSneerLeft", "noseSneerRight"):
            d.z += 0.0050 * _gauss((p - Vector((sx * 0.015, nt.y + 0.006, nt.z + 0.004))).length, 0.017)
        elif shape == "tongueOut":
            d.z -= 0.002 * _gauss((p - mc).length, 0.015)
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
# Stage 4: Full 27-Bone SkeletonProfileHumanoid Rig + Clean Weights + Pose Test
# ---------------------------------------------------------------------------

def _pt_seg_dist(p: Vector, a: Vector, b: Vector) -> Tuple[float, float]:
    ab = b - a
    l2 = ab.length_squared
    if l2 < 1e-10:
        return (p - a).length, 0.0
    t = max(0.0, min(1.0, (p - a).dot(ab) / l2))
    return (p - (a + ab * t)).length, t


def _build_humanoid_rig_and_skin(
    lm: Dict[str, Vector],
    meshes: Dict[str, bpy.types.Object],
) -> bpy.types.Object:
    outfit_obj = meshes["CrimsonPriestess_Outfit"]
    ov = [v.co for v in outfit_obj.data.vertices]

    # Measure A-pose arm endpoints from outfit mesh
    hand_l = max(ov, key=lambda c: c.x)
    hand_r = min(ov, key=lambda c: c.x)
    arm_max_x = 0.5 * (abs(hand_l.x) + abs(hand_r.x))
    hand_y = 0.5 * (hand_l.y + hand_r.y)
    hand_z = 0.5 * (hand_l.z + hand_r.z)

    # Torso & head centerline Y
    head_y = lm["ear_y"].y
    torso_pts = [c for c in ov if abs(c.x) < 0.08 and 0.90 < c.z < 1.30]
    torso_y = sum(c.y for c in torso_pts) / len(torso_pts) if torso_pts else head_y

    # Shoulder, elbow, wrist along the A-pose arm slope
    sh_head = Vector((0.038, torso_y, 1.30))
    sh_tail = Vector((0.145, torso_y - 0.015, 1.255))
    hd_tip = Vector((arm_max_x - 0.015, hand_y, hand_z))
    arm_vec = hd_tip - sh_tail
    el_pt = sh_tail + arm_vec * 0.42
    wr_pt = sh_tail + arm_vec * 0.80

    # Legs & boots
    z_hips = 0.92
    l_hip = Vector((0.095, torso_y + 0.01, z_hips))
    l_knee = Vector((0.095, torso_y - 0.01, 0.48))
    l_ank = Vector((0.080, torso_y + 0.01, 0.085))
    l_ball = Vector((0.080, torso_y - 0.075, 0.025))
    l_toe = Vector((0.080, torso_y - 0.135, 0.020))

    # Facial bones
    jaw_head = Vector((0.0, lm["ear_y"].y + 0.012, lm["ear_y"].z - 0.022))
    jaw_tail = lm["chin"].copy()
    t_pts = [v.co for v in meshes["CrimsonPriestess_Tongue"].data.vertices]
    t_z = sum(p.z for p in t_pts) / len(t_pts)
    t_back = max(p.y for p in t_pts)
    t_tip = min(p.y for p in t_pts)
    t_mid = 0.5 * (t_back + t_tip)

    def _mir(v: Vector) -> Vector:
        return Vector((-v.x, v.y, v.z))

    arm_obj = create_armature("CrimsonPriestess_Armature")
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="EDIT")

    bone_specs: List[Tuple[str, Optional[str], Vector, Vector, bool]] = [
        ("Root", None, Vector((0.0, 0.0, 0.0)), Vector((0.0, 0.0, 0.14)), False),
        ("Hips", "Root", Vector((0.0, torso_y, z_hips)), Vector((0.0, torso_y, z_hips + 0.085)), True),
        ("Spine", "Hips", Vector((0.0, torso_y, z_hips + 0.085)), Vector((0.0, torso_y, 1.12)), True),
        ("Chest", "Spine", Vector((0.0, torso_y, 1.12)), Vector((0.0, torso_y, 1.32)), True),
        ("Neck", "Chest", Vector((0.0, head_y, 1.32)), Vector((0.0, head_y, 1.41)), True),
        ("Head", "Neck", Vector((0.0, head_y, 1.41)), Vector((0.0, head_y, 1.62)), True),
        # Facial bones
        ("LeftEye", "Head", lm["left_eye"], lm["left_eye"] + Vector((0.0, 0.0, 0.022)), True),
        ("RightEye", "Head", lm["right_eye"], lm["right_eye"] + Vector((0.0, 0.0, 0.022)), True),
        ("Jaw", "Head", jaw_head, jaw_tail, True),
        ("Tongue_01", "Jaw", Vector((0.0, t_back, t_z)), Vector((0.0, t_mid, t_z)), True),
        ("Tongue_02", "Tongue_01", Vector((0.0, t_mid, t_z)), Vector((0.0, t_tip, t_z)), True),
        # Left arm (+X)
        ("LeftShoulder", "Chest", sh_head, sh_tail, True),
        ("LeftUpperArm", "LeftShoulder", sh_tail, el_pt, True),
        ("LeftLowerArm", "LeftUpperArm", el_pt, wr_pt, True),
        ("LeftHand", "LeftLowerArm", wr_pt, hd_tip, True),
        # Right arm (-X)
        ("RightShoulder", "Chest", _mir(sh_head), _mir(sh_tail), True),
        ("RightUpperArm", "RightShoulder", _mir(sh_tail), _mir(el_pt), True),
        ("RightLowerArm", "RightUpperArm", _mir(el_pt), _mir(wr_pt), True),
        ("RightHand", "RightLowerArm", _mir(wr_pt), _mir(hd_tip), True),
        # Left leg (+X)
        ("LeftUpperLeg", "Hips", l_hip, l_knee, True),
        ("LeftLowerLeg", "LeftUpperLeg", l_knee, l_ank, True),
        ("LeftFoot", "LeftLowerLeg", l_ank, l_ball, True),
        ("LeftToes", "LeftFoot", l_ball, l_toe, True),
        # Right leg (-X)
        ("RightUpperLeg", "Hips", _mir(l_hip), _mir(l_knee), True),
        ("RightLowerLeg", "RightUpperLeg", _mir(l_knee), _mir(l_ank), True),
        ("RightFoot", "RightLowerLeg", _mir(l_ank), _mir(l_ball), True),
        ("RightToes", "RightFoot", _mir(l_ball), _mir(l_toe), True),
    ]
    for bname, parent_n, bhead, btail, use_def in bone_specs:
        add_bone(arm_obj, bname, bhead, btail, parent_name=parent_n, use_deform=use_def)

    bpy.ops.object.mode_set(mode="OBJECT")

    # Rigidly bind head & facial meshes
    rigid_map = {
        "CrimsonPriestess_Head": "Head",
        "CrimsonPriestess_Hair": "Head",
        "CrimsonPriestess_HairCards": "Head",
        "CrimsonPriestess_Eyelashes": "Head",
        "CrimsonPriestess_Teeth_Upper": "Head",
        "CrimsonPriestess_Teeth_Lower": "Jaw",
        "CrimsonPriestess_Tongue": "Tongue_01",
        "CrimsonPriestess_Eye_L": "LeftEye",
        "CrimsonPriestess_Eye_R": "RightEye",
    }
    for mname, bname in rigid_map.items():
        obj = meshes[mname]
        obj.parent = arm_obj
        vg = obj.vertex_groups.new(name=bname)
        vg.add([v.index for v in obj.data.vertices], 1.0, "REPLACE")
        mod = obj.modifiers.new(name="Armature", type="ARMATURE")
        mod.object = arm_obj

    # Smooth analytical skinning for CrimsonPriestess_Outfit (zero arm->skirt bleed, max 4 weights/vert)
    outfit_obj.parent = arm_obj
    outfit_obj.vertex_groups.clear()
    vg_cache: Dict[str, bpy.types.VertexGroup] = {}

    def _get_vg(name: str) -> bpy.types.VertexGroup:
        if name not in vg_cache:
            vg_cache[name] = outfit_obj.vertex_groups.new(name=name)
        return vg_cache[name]

    r_sh_tail, r_el, r_wr, r_hd = _mir(sh_tail), _mir(el_pt), _mir(wr_pt), _mir(hd_tip)

    for v in outfit_obj.data.vertices:
        p = v.co
        weights: Dict[str, float] = {}

        # Check distance to Left and Right A-pose arm chains
        d_l_up, t_l_up = _pt_seg_dist(p, sh_tail, el_pt)
        d_l_lo, t_l_lo = _pt_seg_dist(p, el_pt, wr_pt)
        d_l_hd, _ = _pt_seg_dist(p, wr_pt, hd_tip)
        d_l_arm = min(d_l_up, d_l_lo, d_l_hd)

        d_r_up, t_r_up = _pt_seg_dist(p, r_sh_tail, r_el)
        d_r_lo, t_r_lo = _pt_seg_dist(p, r_el, r_wr)
        d_r_hd, _ = _pt_seg_dist(p, r_wr, r_hd)
        d_r_arm = min(d_r_up, d_r_lo, d_r_hd)

        # Arm isolation: outside torso width (|X| > 0.145) & near arm capsule & above skirt flare
        in_l_arm = (p.x > 0.145) and (d_l_arm < 0.115) and (p.z > 0.65)
        in_r_arm = (p.x < -0.145) and (d_r_arm < 0.115) and (p.z > 0.65)

        if in_l_arm:
            if d_l_hd <= d_l_lo and d_l_hd <= d_l_up:
                weights["LeftHand"] = 0.85
                weights["LeftLowerArm"] = 0.15
            elif d_l_lo <= d_l_up:
                w_el = _smoothstep(0.25, 0.0, t_l_lo) * 0.45
                w_wr = _smoothstep(0.75, 1.0, t_l_lo) * 0.45
                weights["LeftLowerArm"] = 1.0 - w_el - w_wr
                if w_el > 0.01:
                    weights["LeftUpperArm"] = w_el
                if w_wr > 0.01:
                    weights["LeftHand"] = w_wr
            else:
                w_sh = _smoothstep(0.28, 0.0, t_l_up) * 0.55
                w_el = _smoothstep(0.75, 1.0, t_l_up) * 0.40
                weights["LeftUpperArm"] = 1.0 - w_sh - w_el
                if w_sh > 0.01:
                    weights["LeftShoulder"] = w_sh
                if w_el > 0.01:
                    weights["LeftLowerArm"] = w_el
        elif in_r_arm:
            if d_r_hd <= d_r_lo and d_r_hd <= d_r_up:
                weights["RightHand"] = 0.85
                weights["RightLowerArm"] = 0.15
            elif d_r_lo <= d_r_up:
                w_el = _smoothstep(0.25, 0.0, t_r_lo) * 0.45
                w_wr = _smoothstep(0.75, 1.0, t_r_lo) * 0.45
                weights["RightLowerArm"] = 1.0 - w_el - w_wr
                if w_el > 0.01:
                    weights["RightUpperArm"] = w_el
                if w_wr > 0.01:
                    weights["RightHand"] = w_wr
            else:
                w_sh = _smoothstep(0.28, 0.0, t_r_up) * 0.55
                w_el = _smoothstep(0.75, 1.0, t_r_up) * 0.40
                weights["RightUpperArm"] = 1.0 - w_sh - w_el
                if w_sh > 0.01:
                    weights["RightShoulder"] = w_sh
                if w_el > 0.01:
                    weights["RightLowerArm"] = w_el
        elif p.z >= 1.31:
            # High sable fur collar -> smooth Chest / Neck blend
            w_neck = _smoothstep(1.31, 1.42, p.z) * 0.70
            weights["Neck"] = w_neck
            weights["Chest"] = 1.0 - w_neck
        elif p.z >= 0.94:
            # Bodice / upper torso -> Hips / Spine / Chest
            w_chest = _smoothstep(1.08, 1.24, p.z)
            w_hips = _smoothstep(1.06, 0.94, p.z)
            w_spine = max(0.0, 1.0 - w_chest - w_hips)
            weights["Chest"] = w_chest
            weights["Spine"] = w_spine
            weights["Hips"] = w_hips
            # Shoulder cap blend near upper arms
            if p.z > 1.18 and abs(p.x) > 0.11:
                w_s = _smoothstep(0.11, 0.17, abs(p.x)) * 0.45
                s_name = "LeftShoulder" if p.x >= 0.0 else "RightShoulder"
                for k in list(weights.keys()):
                    weights[k] *= (1.0 - w_s)
                weights[s_name] = w_s
        else:
            # Skirt + ankle boots: smooth Left/Right leg split with Hips continuity at waist
            w_left = _smoothstep(-0.08, 0.08, p.x)
            w_right = 1.0 - w_left
            if p.z < 0.10:
                # Ankle boots
                w_toe = _smoothstep(torso_y - 0.05, torso_y - 0.11, p.y) * 0.45
                if w_left >= w_right:
                    weights["LeftFoot"] = 1.0 - w_toe
                    if w_toe > 0.01:
                        weights["LeftToes"] = w_toe
                else:
                    weights["RightFoot"] = 1.0 - w_toe
                    if w_toe > 0.01:
                        weights["RightToes"] = w_toe
            elif p.z < 0.48:
                # Lower skirt -> LowerLeg + UpperLeg blend
                w_up = _smoothstep(0.32, 0.48, p.z)
                if w_left > 0.02:
                    weights["LeftLowerLeg"] = w_left * (1.0 - w_up)
                    weights["LeftUpperLeg"] = w_left * w_up
                if w_right > 0.02:
                    weights["RightLowerLeg"] = w_right * (1.0 - w_up)
                    weights["RightUpperLeg"] = w_right * w_up
            else:
                # Upper skirt -> Hips + UpperLeg blend
                w_hip = _smoothstep(0.68, 0.94, p.z)
                weights["Hips"] = w_hip
                rem = 1.0 - w_hip
                if w_left > 0.02:
                    weights["LeftUpperLeg"] = rem * w_left
                if w_right > 0.02:
                    weights["RightUpperLeg"] = rem * w_right

        # Keep top 4 weights & normalize
        top4 = sorted(((k, val) for k, val in weights.items() if val > 1e-4), key=lambda kv: kv[1], reverse=True)[:4]
        tot = sum(val for _, val in top4) or 1.0
        for bname, val in top4:
            _get_vg(bname).add([v.index], val / tot, "REPLACE")

    mod_out = outfit_obj.modifiers.new(name="Armature", type="ARMATURE")
    mod_out.object = arm_obj

    # Bake a 60 FPS pose-test / idle NLA clip so anim QA sheet proves clean deformation
    _bake_pose_test_clip(arm_obj)
    print(f"[build_v2] Built 27-bone SkeletonProfileHumanoid rig & skinned all 9 meshes.")
    return arm_obj


def _set_bone_world_rot(arm_obj: bpy.types.Object, bone_name: str, axis: Vector, deg: float) -> None:
    pb = arm_obj.pose.bones.get(bone_name)
    if pb is None:
        return
    pb.rotation_mode = "QUATERNION"
    bone_rot = (arm_obj.matrix_world.to_3x3() @ pb.bone.matrix_local.to_3x3()).normalized()
    local_axis = (bone_rot.inverted() @ axis.normalized()).normalized()
    pb.rotation_quaternion = Quaternion(local_axis, math.radians(deg))


def _bake_pose_test_clip(arm_obj: bpy.types.Object) -> None:
    """Create a 60 FPS 5-pose deformation showcase ('idle_pose_test') proving clean limb/torso/neck/skirt skinning."""
    action = create_action(arm_obj, "idle_pose_test")

    # 5 clearly distinct poses at 0%, 25%, 50%, 75%, 100% of frame range [0..119]:
    # (frame, head_yaw, head_pitch, spine_yaw, spine_pitch, l_sh_raise, l_el_bend, r_sh_raise, r_el_bend, l_leg_fwd, r_leg_fwd)
    keyframes = [
        (0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0),              # 0%: Rest A-pose
        (30, 26.0, -8.0, 14.0, 4.0, 42.0, 52.0, -18.0, -24.0, 12.0, -10.0), # 25%: Left arm wave + head turn right
        (60, -28.0, 6.0, -16.0, -4.0, -22.0, 32.0, -44.0, -54.0, -12.0, 14.0), # 50%: Torso twist + right arm raised + stride
        (90, 0.0, 14.0, 0.0, 18.0, -26.0, 40.0, 26.0, -40.0, 8.0, -8.0),    # 75%: Regal bow + arms forward
        (119, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0),            # 100%: Return to rest
    ]

    for pb in arm_obj.pose.bones:
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = Quaternion((1.0, 0.0, 0.0, 0.0))

    animated_bones = (
        "Spine", "Chest", "Neck", "Head",
        "LeftUpperArm", "LeftLowerArm", "RightUpperArm", "RightLowerArm",
        "LeftUpperLeg", "RightUpperLeg",
    )
    for frame, h_yaw, h_pit, sp_yaw, sp_pit, la_r, le_b, ra_r, re_b, ll_f, rl_f in keyframes:
        bpy.context.scene.frame_set(frame)
        _set_bone_world_rot(arm_obj, "Spine", Vector((0.0, 0.0, 1.0)), sp_yaw * 0.5)
        _set_bone_world_rot(arm_obj, "Chest", Vector((1.0, 0.0, 0.0)), sp_pit)
        _set_bone_world_rot(arm_obj, "Neck", Vector((0.0, 0.0, 1.0)), h_yaw * 0.35)
        _set_bone_world_rot(arm_obj, "Head", Vector((0.0, 0.0, 1.0)), h_yaw * 0.65)
        _set_bone_world_rot(arm_obj, "LeftUpperArm", Vector((0.0, 1.0, 0.0)), la_r)
        _set_bone_world_rot(arm_obj, "LeftLowerArm", Vector((0.0, 0.0, 1.0)), le_b)
        _set_bone_world_rot(arm_obj, "RightUpperArm", Vector((0.0, 1.0, 0.0)), ra_r)
        _set_bone_world_rot(arm_obj, "RightLowerArm", Vector((0.0, 0.0, 1.0)), re_b)
        _set_bone_world_rot(arm_obj, "LeftUpperLeg", Vector((1.0, 0.0, 0.0)), ll_f)
        _set_bone_world_rot(arm_obj, "RightUpperLeg", Vector((1.0, 0.0, 0.0)), rl_f)
        for bname in animated_bones:
            pb = arm_obj.pose.bones.get(bname)
            if pb:
                pb.keyframe_insert(data_path="rotation_quaternion", frame=frame)

    for pb in arm_obj.pose.bones:
        pb.rotation_quaternion = Quaternion((1.0, 0.0, 0.0, 0.0))
    push_action_to_nla(arm_obj, action, track_name="idle_pose_test")
    arm_obj.animation_data.action = None


# ---------------------------------------------------------------------------
# Stage 5: Godot 4 ORM .tres Materials & Asset Manifest
# ---------------------------------------------------------------------------

def _write_godot_materials_and_manifest(total_tris: int) -> None:
    def _tres(res_name: str, alb: str, orm: str, nrm: Optional[str], sss: bool = False, coat: bool = False) -> str:
        steps = 4 if nrm else 3
        lines = [
            f'[gd_resource type="ORMMaterial3D" load_steps={steps} format=3]',
            "",
            f'[ext_resource type="Texture2D" path="res://assets/models/crimson_priestess/{alb}" id="1_albedo"]',
            f'[ext_resource type="Texture2D" path="res://assets/models/crimson_priestess/{orm}" id="2_orm"]',
        ]
        if nrm:
            lines.append(f'[ext_resource type="Texture2D" path="res://assets/models/crimson_priestess/{nrm}" id="3_normal"]')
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
            lines.extend(["normal_enabled = true", 'normal_texture = ExtResource("3_normal")'])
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

    (MODEL_DIR / "crimson_priestess_head.tres").write_text(
        _tres("M_crimson_priestess_Face", "crimson_priestess_face_albedo.png", "crimson_priestess_face_orm.png", "crimson_priestess_face_normal.png", sss=True),
        encoding="utf-8",
    )
    (MODEL_DIR / "crimson_priestess_outfit.tres").write_text(
        _tres("M_crimson_priestess_Outfit", "crimson_priestess_outfit_albedo.png", "crimson_priestess_outfit_orm.png", "crimson_priestess_outfit_normal.png"),
        encoding="utf-8",
    )
    (MODEL_DIR / "crimson_priestess_hair.tres").write_text(
        _tres("M_crimson_priestess_Hair", "crimson_priestess_hair_albedo.png", "crimson_priestess_hair_orm.png", "crimson_priestess_hair_normal.png"),
        encoding="utf-8",
    )
    hair_cards_tres = (
        '[gd_resource type="ORMMaterial3D" load_steps=4 format=3]\n\n'
        '[ext_resource type="Texture2D" path="res://assets/models/crimson_priestess/crimson_priestess_hair_cards_albedo.png" id="1_albedo"]\n'
        '[ext_resource type="Texture2D" path="res://assets/models/crimson_priestess/crimson_priestess_hair_cards_orm.png" id="2_orm"]\n'
        '[ext_resource type="Texture2D" path="res://assets/models/crimson_priestess/crimson_priestess_hair_cards_normal.png" id="3_normal"]\n\n'
        '[resource]\n'
        'resource_name = "M_crimson_priestess_HairCards"\n'
        'transparency = 3\n'
        'cull_mode = 2\n'
        'albedo_texture = ExtResource("1_albedo")\n'
        'orm_texture = ExtResource("2_orm")\n'
        'metallic = 0.0\n'
        'normal_enabled = true\n'
        'normal_texture = ExtResource("3_normal")\n'
        'uv1_scale = Vector3(1.0, 1.0, 1.0)\n'
    )
    (MODEL_DIR / "crimson_priestess_hair_cards.tres").write_text(hair_cards_tres, encoding="utf-8")
    (MODEL_DIR / "crimson_priestess_eye.tres").write_text(
        _tres("M_crimson_priestess_Eye", "crimson_priestess_eye_albedo.png", "crimson_priestess_eye_orm.png", None, coat=True),
        encoding="utf-8",
    )

    manifest = {
        "prop_slug": "crimson_priestess",
        "tri_count_raw": 50000,
        "tri_count": total_tris,
        "uv_layers": 1,
        "material_slots": 5,
        "materials": [
            "res://assets/models/crimson_priestess/crimson_priestess_head.tres",
            "res://assets/models/crimson_priestess/crimson_priestess_outfit.tres",
            "res://assets/models/crimson_priestess/crimson_priestess_hair.tres",
            "res://assets/models/crimson_priestess/crimson_priestess_hair_cards.tres",
            "res://assets/models/crimson_priestess/crimson_priestess_eye.tres",
        ],
        "target_layer": "Layer 3 Interactive (NPC CharacterBody3D collision_layer=4)",
        "collision_hint": "CapsuleShape3D (NPC CharacterBody3D; height=1.68, radius=0.25)",
        "generator": "ComfyUI-Hunyuan3D-2mv (front+back A-pose) + MPFB2 Anatomical Head",
        "views": 2,
        "preset": "fabric",
        "dimensions_m": [1.0928, 1.68, 0.6096],
        "scale": [1.0, 1.0, 1.0],
        "rigged": True,
        "skeleton_profile": "SkeletonProfileHumanoid",
        "bone_count": 27,
        "animations": ["idle_pose_test"],
        "reference_image": "assets/models/crimson_priestess/references/crimson_priestess_ref_front.png",
        "multi_images": [
            "assets/models/crimson_priestess/references/crimson_priestess_ref_side.png",
            "assets/models/crimson_priestess/references/crimson_priestess_ref_back.png",
            "assets/models/crimson_priestess/references/crimson_priestess_ref_detail.png",
        ],
        "arkit_blendshapes": len(ARKIT_52),
        "eyelash_blendshapes": len(LASH_SYNC_6),
        "meshes": list(EXPECTED_9_MESHES),
    }
    (MODEL_DIR / "asset_manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")


def _purge_and_count() -> int:
    valid = set(EXPECTED_9_MESHES) | {"CrimsonPriestess_Armature"}
    for o in list(bpy.data.objects):
        if o.name not in valid:
            bpy.data.objects.remove(o, do_unlink=True)
        elif o.type == "MESH":
            o.data.name = o.name
            o.data.validate(clean_customdata=False)
            o.data.update()
    total_tris = 0
    for name in EXPECTED_9_MESHES:
        m = bpy.data.objects[name].data
        m.calc_loop_triangles()
        total_tris += len(m.loop_triangles)
    return total_tris


def _generate_hair_card_textures(tex_size: int = 1024) -> Tuple[Path, Path, Path]:
    """Generate 1K multi-clump feathered alpha hair-card sheet (copper-auburn melanin + strand normal + matte-silky ORM)."""
    alb_p = MODEL_DIR / "crimson_priestess_hair_cards_albedo.png"
    nrm_p = MODEL_DIR / "crimson_priestess_hair_cards_normal.png"
    orm_p = MODEL_DIR / "crimson_priestess_hair_cards_orm.png"

    yy, xx = np.mgrid[0:tex_size, 0:tex_size].astype(np.float32) / float(tex_size)
    # 6 distinct multi-strand clumps across U (0..1); V=0 is root (top in image), V=1 is feathered tip (bottom)
    n_clumps = 6
    rng = np.random.default_rng(1337)

    alpha = np.zeros((tex_size, tex_size), dtype=np.float32)
    height = np.zeros((tex_size, tex_size), dtype=np.float32)
    col_acc = np.zeros((tex_size, tex_size, 3), dtype=np.float32)
    w_acc = np.zeros((tex_size, tex_size), dtype=np.float32)

    # Rich natural copper-auburn palette matching ref_detail (dark root -> warm copper mid -> sunlit ginger strand)
    c_root = np.array([0.24, 0.085, 0.032], dtype=np.float32)
    c_mid = np.array([0.48, 0.195, 0.075], dtype=np.float32)
    c_hi = np.array([0.66, 0.320, 0.135], dtype=np.float32)

    for ci in range(n_clumps):
        u0 = ci / float(n_clumps)
        u1 = (ci + 1) / float(n_clumps)
        uc = 0.5 * (u0 + u1)
        half_w = 0.46 / float(n_clumps)
        ix0 = max(0, int(u0 * tex_size))
        ix1 = min(tex_size, int(u1 * tex_size) + 1)
        x_sl = xx[:, ix0:ix1]
        y_sl = yy[:, ix0:ix1]

        # Each clump: ~52 individual tapered sinusoidal hair fibers
        n_strands = 52 if ci < 4 else 32  # Last 2 clumps are airier wispy breakup strands
        for _ in range(n_strands):
            s_off = float(rng.uniform(-0.88, 0.88)) * half_w
            s_amp = float(rng.uniform(0.04, 0.16)) * half_w
            s_freq = float(rng.uniform(1.2, 2.8)) * math.pi
            s_phase = float(rng.uniform(0.0, 2.0 * math.pi))
            s_len = float(rng.uniform(0.68, 0.99))
            s_start = float(rng.uniform(0.0, 0.10))
            s_width = float(rng.uniform(0.0011, 0.0024))
            # Taper toward tip
            u_center = uc + s_off * (1.0 - 0.35 * y_sl) + s_amp * np.sin(y_sl * s_freq + s_phase) * y_sl
            du = np.abs(x_sl - u_center)
            w_cur = s_width * (1.0 - 0.55 * np.clip(y_sl / max(s_len, 0.1), 0.0, 1.0))
            strand_prof = np.exp(-0.5 * (du / np.maximum(w_cur, 1e-4)) ** 2)
            # Soft root fade + crisp tapered tip
            fade_root = np.clip((y_sl - s_start) / 0.06, 0.0, 1.0)
            fade_tip = np.clip((s_len - y_sl) / 0.14, 0.0, 1.0)
            s_a = strand_prof * fade_root * fade_tip

            # Per-strand melanin jitter
            tint = float(rng.uniform(0.0, 1.0))
            s_col = (
                c_root[None, None, :] * np.clip(1.0 - y_sl * 2.2, 0.0, 1.0)[:, :, None]
                + (c_mid * (1.0 - tint) + c_hi * tint)[None, None, :] * (1.0 - np.clip(1.0 - y_sl * 2.2, 0.0, 1.0))[:, :, None]
            )
            alpha[:, ix0:ix1] = np.maximum(alpha[:, ix0:ix1], s_a)
            height[:, ix0:ix1] = np.maximum(height[:, ix0:ix1], s_a * float(rng.uniform(0.55, 1.0)))
            col_acc[:, ix0:ix1, :] += s_col * s_a[:, :, None]
            w_acc[:, ix0:ix1] += s_a

    # Rich deep copper background on zero-alpha pixels so mipmaps/filtering NEVER bleed white or grey halos!
    bg_copper = np.array([0.32, 0.125, 0.045], dtype=np.float32)
    rgb = np.where(w_acc[:, :, None] > 1e-3, col_acc / np.maximum(w_acc[:, :, None], 1e-3), bg_copper[None, None, :])
    # Crisp fine-strand alpha (eliminates dusty grey hashed noise on wispy tips!)
    alpha_clean = np.clip((alpha - 0.18) / 0.45, 0.0, 1.0) ** 0.70
    rgba = np.concatenate([np.clip(rgb, 0.0, 1.0), alpha_clean[:, :, None]], axis=2)
    _save_image(alb_p, rgba)

    gx = np.gradient(height, axis=1) * 4.5
    gy = np.gradient(height, axis=0) * 1.4
    nrm = np.stack(
        [np.clip(-gx * 0.5 + 0.5, 0.0, 1.0), np.clip(-gy * 0.5 + 0.5, 0.0, 1.0), np.full((tex_size, tex_size), 0.96, dtype=np.float32)],
        axis=2,
    )
    _save_image(nrm_p, nrm)

    orm = np.zeros((tex_size, tex_size, 3), dtype=np.float32)
    # R=root AO (darker near root), G=matte-silky roughness 0.52-0.68 (ZERO plastic gloss!), B=0.0 metallic
    orm[:, :, 0] = np.clip(0.58 + 0.40 * yy, 0.50, 0.98)
    orm[:, :, 1] = np.clip(0.64 - 0.10 * height, 0.50, 0.68)
    orm[:, :, 2] = 0.0
    _save_image(orm_p, orm)
    return alb_p, nrm_p, orm_p


def _make_hair_cards_material(alb_p: Path, nrm_p: Path, orm_p: Path) -> bpy.types.Material:
    mat = bpy.data.materials.new(name="M_crimson_priestess_HairCards")
    mat.use_nodes = True
    mat.use_backface_culling = False
    if hasattr(mat, "blend_method"):
        mat.blend_method = "HASHED"
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Metallic"].default_value = 0.0
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.18
    if "Sheen Weight" in bsdf.inputs:
        bsdf.inputs["Sheen Weight"].default_value = 0.0
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    tex_alb = nt.nodes.new("ShaderNodeTexImage")
    img_a = bpy.data.images.load(str(alb_p), check_existing=True)
    img_a.colorspace_settings.name = "sRGB"
    tex_alb.image = img_a
    nt.links.new(tex_alb.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(tex_alb.outputs["Alpha"], bsdf.inputs["Alpha"])

    tex_orm = nt.nodes.new("ShaderNodeTexImage")
    img_o = bpy.data.images.load(str(orm_p), check_existing=True)
    img_o.colorspace_settings.name = "Non-Color"
    tex_orm.image = img_o
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(tex_orm.outputs["Color"], sep.inputs["Color"])
    nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])

    tex_nrm = nt.nodes.new("ShaderNodeTexImage")
    img_n = bpy.data.images.load(str(nrm_p), check_existing=True)
    img_n.colorspace_settings.name = "Non-Color"
    tex_nrm.image = img_n
    nmap = nt.nodes.new("ShaderNodeNormalMap")
    nmap.inputs["Strength"].default_value = 0.85
    nt.links.new(tex_nrm.outputs["Color"], nmap.inputs["Color"])
    nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def _build_natural_hair_cards(
    hair_core_obj: bpy.types.Object,
    head_obj: bpy.types.Object,
    lm: Dict[str, Vector],
) -> bpy.types.Object:
    """Recess AI hair blob into matte dark-root core & wrap entire silhouette in layered alpha-hash hair cards."""
    from mathutils.bvhtree import BVHTree

    depsgraph = bpy.context.evaluated_depsgraph_get()
    head_bvh = BVHTree.FromObject(head_obj, depsgraph)
    hair_bvh = BVHTree.FromObject(hair_core_obj, depsgraph)

    z_eye = lm["left_eye"].z
    ear_y = lm["ear_y"].y

    # 1. Recess hair_core_obj inward -6mm & decimate to ~2500 tris so it stays invisible inside hair cards & keeps total < 60k tris
    bm_core = bmesh.new()
    bm_core.from_mesh(hair_core_obj.data)
    bm_core.verts.ensure_lookup_table()
    bmesh.ops.recalc_face_normals(bm_core, faces=bm_core.faces)
    for v in bm_core.verts:
        p = v.co
        v.co = p - v.normal.normalized() * 0.0065
        if p.y < ear_y + 0.02 and p.z > z_eye + 0.025 and abs(p.x) < 0.095:
            loc, nrm, _, _ = head_bvh.find_nearest(v.co)
            if loc is not None and nrm is not None:
                if (v.co - loc).dot(nrm) < 0.0012:
                    v.co = loc + nrm.normalized() * 0.0012
    bm_core.to_mesh(hair_core_obj.data)
    bm_core.free()
    hair_core_obj.data.update()
    if len(hair_core_obj.data.polygons) > 2600:
        dec = hair_core_obj.modifiers.new(name="CoreDecimate", type="DECIMATE")
        dec.ratio = 2400.0 / float(len(hair_core_obj.data.polygons))
        deps_d = bpy.context.evaluated_depsgraph_get()
        eval_c = hair_core_obj.evaluated_get(deps_d)
        new_m = bpy.data.meshes.new_from_object(eval_c)
        old_m = hair_core_obj.data
        hair_core_obj.modifiers.clear()
        hair_core_obj.data = new_m
        bpy.data.meshes.remove(old_m)
        hair_core_obj.data.update()

    # Darken recessed root core into deep matte shadow-auburn so gaps between hair cards read as deep hair shadow
    core_mat = bpy.data.materials.new(name="M_crimson_priestess_Hair")
    core_mat.use_nodes = True
    nt_c = core_mat.node_tree
    nt_c.nodes.clear()
    out_c = nt_c.nodes.new("ShaderNodeOutputMaterial")
    bsdf_c = nt_c.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf_c.inputs["Base Color"].default_value = (0.14, 0.045, 0.018, 1.0)
    bsdf_c.inputs["Roughness"].default_value = 0.92
    bsdf_c.inputs["Metallic"].default_value = 0.0
    if "Specular IOR Level" in bsdf_c.inputs:
        bsdf_c.inputs["Specular IOR Level"].default_value = 0.08
    nt_c.links.new(bsdf_c.outputs["BSDF"], out_c.inputs["Surface"])
    hair_core_obj.data.materials.clear()
    hair_core_obj.data.materials.append(core_mat)

    # 2. Generate 1K multi-strand hair-card textures + alpha-hash material
    hc_alb, hc_nrm, hc_orm = _generate_hair_card_textures(tex_size=1024)
    hc_mat = _make_hair_cards_material(hc_alb, hc_nrm, hc_orm)

    # 3. Build layered curved ribbon cards (Center-Part Forehead + Twin Victorian Buns + Cascading Back Waves)
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()
    rng = np.random.default_rng(2026)

    def _add_card(pts: List[Vector], norms: List[Vector], width_root: float, width_tip: float, clump_idx: int) -> None:
        u0 = clump_idx / 6.0
        u1 = (clump_idx + 1) / 6.0
        n_seg = len(pts) - 1
        if n_seg < 1:
            return
        rows: List[Tuple[bmesh.types.BMVert, bmesh.types.BMVert, bmesh.types.BMVert]] = []
        for i, (pt, nrm) in enumerate(zip(pts, norms)):
            t = float(i) / float(n_seg)
            if i < n_seg:
                tang = (pts[i + 1] - pt)
            else:
                tang = (pt - pts[i - 1])
            if tang.length < 1e-6:
                tang = Vector((0.0, 0.0, 1.0))
            tang.normalize()
            side_v = tang.cross(nrm)
            if side_v.length < 1e-5:
                side_v = Vector((1.0, 0.0, 0.0))
            side_v.normalize()
            hw = 0.5 * (width_root * (1.0 - t) + width_tip * t)
            # Slight V-camber across ribbon width so cards catch soft 3D light from any angle
            camber = hw * 0.22
            vl = bm.verts.new(pt - side_v * hw - nrm * camber)
            vm = bm.verts.new(pt + nrm * (camber * 0.5))
            vr = bm.verts.new(pt + side_v * hw - nrm * camber)
            rows.append((vl, vm, vr))

        for i in range(n_seg):
            v0 = 1.0 - (float(i) / float(n_seg))
            v1 = 1.0 - (float(i + 1) / float(n_seg))
            um = 0.5 * (u0 + u1)
            for quad_v, quad_uv in (
                ((rows[i][0], rows[i][1], rows[i + 1][1], rows[i + 1][0]), ((u0, v0), (um, v0), (um, v1), (u0, v1))),
                ((rows[i][1], rows[i][2], rows[i + 1][2], rows[i + 1][1]), ((um, v0), (u1, v0), (u1, v1), (um, v1))),
            ):
                try:
                    f = bm.faces.new(quad_v)
                    f.smooth = True
                    for loop, uv in zip(f.loops, quad_uv):
                        loop[uv_layer].uv = uv
                except ValueError:
                    pass

    # --- Layer A: Center-Parted Forehead & Temple Sweep Cards (160 cards across both sides) ---
    # Meets cleanly at x=0 center-part (zero white triangle gap!) and sweeps lushly over crown & temples into twin buns!
    for side in (-1.0, 1.0):
        for k in range(80):
            tu = float(k) / 79.0  # 0.0 = center part, 1.0 = side temple/behind ear
            layer = k % 3  # 0 = hairline root/baby-hair, 1 = mid sweep, 2 = outer fluffy wave
            clump = 4 + (k % 2) if layer == 2 else (k % 4)
            pts_c: List[Vector] = []
            nrms_c: List[Vector] = []
            n_steps = 5
            ang0 = side * (tu * math.radians(98.0))
            z_start = (z_eye + 0.052) - 0.036 * (tu ** 1.55) + float(rng.uniform(-0.0015, 0.002))
            sweep_len = 0.098 + 0.040 * math.sin(tu * math.pi * 0.8) + (0.012 if layer == 2 else 0.0)
            for si in range(n_steps):
                ts = float(si) / float(n_steps - 1)
                ang = ang0 + side * ts * math.radians(44.0 + 22.0 * (1.0 - tu))
                z_cur = z_start + ts * sweep_len * (0.72 + 0.24 * (1.0 - tu)) + 0.004 * math.sin(ts * math.pi * 2.0)
                probe = Vector((math.sin(ang) * 0.115, ear_y - math.cos(ang) * 0.125, z_cur))
                loc, nrm, _, _ = head_bvh.find_nearest(probe)
                if loc is None or nrm is None:
                    loc = probe
                    nrm = Vector((math.sin(ang), -math.cos(ang), 0.25)).normalized()
                else:
                    nrm = nrm.normalized()
                h_loc, h_nrm, _, _ = hair_bvh.find_nearest(loc + nrm * 0.010)
                if h_loc is not None and h_nrm is not None and ts > 0.25:
                    blend_h = _smoothstep(0.25, 0.75, ts)
                    loc = loc.lerp(h_loc, blend_h * 0.78)
                    nrm = nrm.lerp(h_nrm.normalized(), blend_h * 0.78).normalized()
                lift = 0.002 + (0.004 * layer + 0.013 * math.sin(ts * math.pi * 0.78)) * (0.50 + 0.50 * _smoothstep(0.0, 0.20, tu))
                pts_c.append(loc + nrm * lift)
                nrms_c.append(nrm)
            w_r = 0.024 if layer == 0 else (0.030 if layer == 1 else 0.024)
            w_t = 0.014 if layer == 2 else 0.018
            _add_card(pts_c, nrms_c, w_r, w_t, clump)

    # --- Layer B & C: Twin Victorian Buns & Cascading Back Waves (cohesive flowing ribbon waves!) ---
    hair_mesh = hair_core_obj.data
    hair_mesh.calc_loop_triangles()
    face_centers: List[Tuple[Vector, Vector]] = []
    for poly in hair_mesh.polygons:
        c = poly.center.copy()
        n = poly.normal.copy()
        if n.length > 1e-4:
            if not (c.y < ear_y - 0.032 and c.z < z_eye + 0.058 and abs(c.x) < 0.068):
                face_centers.append((c, n.normalized()))

    if face_centers:
        idxs = rng.choice(len(face_centers), size=min(420, len(face_centers)), replace=False)
        for ci_i, idx in enumerate(idxs):
            c0, n0 = face_centers[int(idx)]
            is_bun = c0.z > z_eye + 0.008
            is_outer = (ci_i % 4 == 0)
            clump = (4 + (ci_i % 2)) if is_outer else (ci_i % 4)
            pts_c = []
            nrms_c = []
            n_steps = 4
            if is_bun:
                bun_center = Vector((0.088 if c0.x >= 0 else -0.088, ear_y + 0.010, z_eye + 0.085))
                rel = c0 - bun_center
                swirl_axis = Vector((0.0, 1.0, 0.12)).normalized()
                tang0 = swirl_axis.cross(rel)
                if tang0.length < 1e-4:
                    tang0 = Vector((0.0, 0.0, 1.0))
                tang0.normalize()
                if c0.x < 0:
                    tang0 = -tang0
                card_len = float(rng.uniform(0.052, 0.078))
            else:
                tang0 = Vector((float(rng.uniform(-0.12, 0.12)), 0.04, -1.0)).normalized()
                card_len = float(rng.uniform(0.070, 0.115))

            cur_p = c0 + n0 * (0.004 if not is_outer else 0.008)
            cur_n = n0
            for si in range(n_steps):
                ts = float(si) / float(n_steps - 1)
                pts_c.append(cur_p)
                nrms_c.append(cur_n)
                step_vec = tang0 * (card_len / float(n_steps - 1))
                wave_side = tang0.cross(cur_n)
                if wave_side.length > 1e-4:
                    step_vec += wave_side.normalized() * (0.003 * math.sin(ts * math.pi * 2.0 + ci_i))
                next_probe = cur_p + step_vec
                h_loc, h_nrm, _, _ = hair_bvh.find_nearest(next_probe)
                if h_loc is not None and h_nrm is not None:
                    cur_n = h_nrm.normalized()
                    lift_d = (0.005 + 0.006 * ts) if is_outer else (0.004 + 0.002 * math.sin(ts * math.pi))
                    cur_p = h_loc + cur_n * lift_d
                    tang0 = (tang0 - cur_n * tang0.dot(cur_n))
                    if tang0.length > 1e-4:
                        tang0.normalize()
                else:
                    cur_p = next_probe

            w_r = float(rng.uniform(0.022, 0.032)) if not is_outer else float(rng.uniform(0.016, 0.024))
            w_t = w_r * (0.58 if is_outer else 0.78)
            _add_card(pts_c, nrms_c, w_r, w_t, clump)

    hc_mesh = bpy.data.meshes.new("CrimsonPriestess_HairCards")
    bm.to_mesh(hc_mesh)
    bm.free()
    hc_mesh.update()

    hc_obj = bpy.data.objects.new("CrimsonPriestess_HairCards", hc_mesh)
    bpy.context.collection.objects.link(hc_obj)
    hc_obj.data.materials.append(hc_mat)
    print(f"[build_v2] Built CrimsonPriestess_HairCards: {len(hc_mesh.polygons)} polys (ALPHA_HASH layered cards)")
    return hc_obj


def main() -> None:
    clean_scene()
    bpy.context.scene.render.fps = FPS

    front_dil, _ = _dilate_foreground(_load_image_rgb(REF_FRONT), bg_thresh=0.07, iters=24)
    back_dil, _ = _dilate_foreground(_load_image_rgb(REF_BACK), bg_thresh=0.07, iters=24)
    side_dil, _ = _dilate_foreground(_load_image_rgb(REF_SIDE), bg_thresh=0.07, iters=24)
    detail_img = _load_image_rgb(REF_DETAIL)

    outfit_obj, hair_obj, ai_nose, bounds = _import_and_split_raw_mesh(front_dil, back_dil)

    head_obj, fitted = _create_mpfb_head_and_assets(ai_nose)
    lm_pre = _measure_head_landmarks(head_obj, fitted["eyes"])
    _sculpt_likeness_proportions(
        head_obj,
        lm_pre,
        companion_objs=[fitted["teeth"], fitted["tongue"], fitted["eyelashes"]],
    )
    orig_uvs, is_main = _remap_head_uvs_to_2k_atlas(head_obj)
    lm = _measure_head_landmarks(head_obj, fitted["eyes"])

    # Bake outfit & matte root-core hair PBR, then wrap hair in natural layered ALPHA_HASH hair cards
    _bake_outfit_and_hair_pbr(outfit_obj, hair_obj, front_dil, back_dil, side_dil, detail_img, bounds, tex_size=2048)
    hair_cards_obj = _build_natural_hair_cards(hair_obj, head_obj, lm)

    face_alb, face_nrm, face_orm = _build_seamless_face_textures(
        head_obj, lm, orig_uvs, is_main, detail_img, tex_size=2048
    )
    face_mat = _make_pbr_material(
        "M_crimson_priestess_Face", albedo_path=face_alb, normal_path=face_nrm, orm_path=face_orm, roughness=0.52, sss=0.25
    )
    head_obj.data.materials.clear()
    head_obj.data.materials.append(face_mat)

    eye_l, eye_r = _build_light_green_eyes(fitted["eyes"])
    lash_obj = _build_auburn_eyelashes(fitted["eyelashes"])
    teeth_up, teeth_lo, tongue_obj = _build_mouth_assets(fitted["teeth"], fitted["tongue"], lm)
    _bake_arkit_52(head_obj, lash_obj, lm)

    meshes = {
        "CrimsonPriestess_Head": head_obj,
        "CrimsonPriestess_Eye_L": eye_l,
        "CrimsonPriestess_Eye_R": eye_r,
        "CrimsonPriestess_Eyelashes": lash_obj,
        "CrimsonPriestess_Teeth_Upper": teeth_up,
        "CrimsonPriestess_Teeth_Lower": teeth_lo,
        "CrimsonPriestess_Tongue": tongue_obj,
        "CrimsonPriestess_Hair": hair_obj,
        "CrimsonPriestess_HairCards": hair_cards_obj,
        "CrimsonPriestess_Outfit": outfit_obj,
    }
    _build_humanoid_rig_and_skin(lm, meshes)
    total_tris = _purge_and_count()

    export_godot_glb(str(TARGET_GLB), apply_modifiers=False, export_animations=True)
    _write_godot_materials_and_manifest(total_tris)
    print(f"[build_v2] SUCCESS: {TARGET_GLB} | tris={total_tris} | 10 meshes | 27-bone SkeletonProfileHumanoid rig")


if __name__ == "__main__":
    main()
