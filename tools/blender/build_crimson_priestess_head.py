#!/usr/bin/env python3
"""MPFB2-Based Head Swap & ARKit-52 Facial Rig Builder for Crimson Priestess (1.78m).

Preserves the Hunyuan3D outfit/fur collar/hands/boots (CrimsonPriestess_Outfit) and
sculpted crimson twin-bun hair (CrimsonPriestess_Hair) from crimson_priestess_outfit_source.glb,
removes only the melted AI head inside the collar/hairline, and fits an anatomical MPFB2
Caucasian female head + green-iris eyes + auburn eyelashes + teeth + tongue with:
- Seamless -Y anterior projection of crimson_priestess_ref_detail.png (no side/temple wrap)
- 52 ARKit blendshapes on CrimsonPriestess_Head + 6 eyelid keys on CrimsonPriestess_Eyelashes
- CrimsonPriestess_Armature (Root -> Neck -> Head -> Jaw / Eye_L / Eye_R)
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
from mathutils import Matrix, Vector

from bl_ext.blender_org.mpfb.services.assetservice import AssetService
from bl_ext.blender_org.mpfb.services.humanservice import HumanService
from bl_ext.blender_org.mpfb.services.locationservice import LocationService
from bl_ext.blender_org.mpfb.services.targetservice import TargetService
from common.exporter import clean_scene, export_godot_glb

SDK_ROOT = Path(__file__).resolve().parents[2]
MODEL_DIR = SDK_ROOT / "assets" / "models" / "crimson_priestess"
REF_DIR = MODEL_DIR / "references"
SOURCE_GLB = MODEL_DIR / "crimson_priestess_outfit_source.glb"
TARGET_GLB = MODEL_DIR / "crimson_priestess.glb"
DETAIL_REF = REF_DIR / "crimson_priestess_ref_detail.png"

TARGET_HEIGHT_M: float = 1.78

EXPECTED_9_MESHES: Tuple[str, ...] = (
    "CrimsonPriestess_Head",
    "CrimsonPriestess_Eye_L",
    "CrimsonPriestess_Eye_R",
    "CrimsonPriestess_Eyelashes",
    "CrimsonPriestess_Teeth_Upper",
    "CrimsonPriestess_Teeth_Lower",
    "CrimsonPriestess_Tongue",
    "CrimsonPriestess_Hair",
    "CrimsonPriestess_Outfit",
)

ARKIT_52: Tuple[str, ...] = (
    "browDownLeft",
    "browDownRight",
    "browInnerUp",
    "browOuterUpLeft",
    "browOuterUpRight",
    "cheekPuff",
    "cheekSquintLeft",
    "cheekSquintRight",
    "eyeBlinkLeft",
    "eyeBlinkRight",
    "eyeLookDownLeft",
    "eyeLookDownRight",
    "eyeLookInLeft",
    "eyeLookInRight",
    "eyeLookOutLeft",
    "eyeLookOutRight",
    "eyeLookUpLeft",
    "eyeLookUpRight",
    "eyeSquintLeft",
    "eyeSquintRight",
    "eyeWideLeft",
    "eyeWideRight",
    "jawForward",
    "jawLeft",
    "jawOpen",
    "jawRight",
    "mouthClose",
    "mouthDimpleLeft",
    "mouthDimpleRight",
    "mouthFrownLeft",
    "mouthFrownRight",
    "mouthFunnel",
    "mouthLeft",
    "mouthLowerDownLeft",
    "mouthLowerDownRight",
    "mouthPressLeft",
    "mouthPressRight",
    "mouthPucker",
    "mouthRight",
    "mouthRollLower",
    "mouthRollUpper",
    "mouthShrugLower",
    "mouthShrugUpper",
    "mouthSmileLeft",
    "mouthSmileRight",
    "mouthStretchLeft",
    "mouthStretchRight",
    "mouthUpperUpLeft",
    "mouthUpperUpRight",
    "noseSneerLeft",
    "noseSneerRight",
    "tongueOut",
)

LASH_SYNC_6: Tuple[str, ...] = (
    "eyeBlinkLeft",
    "eyeBlinkRight",
    "eyeWideLeft",
    "eyeWideRight",
    "eyeSquintLeft",
    "eyeSquintRight",
)


def _load_image_rgba(path: Path) -> np.ndarray:
    """Load an image via Blender as float32 RGBA (H, W, 4) top-down."""
    img = bpy.data.images.load(str(path), check_existing=False)
    w, h = img.size[0], img.size[1]
    arr = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4)
    arr = np.flipud(arr).copy()
    bpy.data.images.remove(img)
    return arr


def _load_image_rgb(path: Path) -> np.ndarray:
    return _load_image_rgba(path)[:, :, :3]


def _save_image(path: Path, arr: np.ndarray) -> None:
    """Save a top-down float32 RGB or RGBA numpy array to PNG via Blender."""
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
    """Apply fast separable 3x3 binomial smoothing without scipy dependency."""
    out = arr.astype(np.float32).copy()
    for _ in range(passes):
        out = (
            0.25 * out
            + 0.125
            * (
                np.roll(out, 1, axis=0)
                + np.roll(out, -1, axis=0)
                + np.roll(out, 1, axis=1)
                + np.roll(out, -1, axis=1)
            )
            + 0.0625
            * (
                np.roll(np.roll(out, 1, axis=0), 1, axis=1)
                + np.roll(np.roll(out, 1, axis=0), -1, axis=1)
                + np.roll(np.roll(out, -1, axis=0), 1, axis=1)
                + np.roll(np.roll(out, -1, axis=0), -1, axis=1)
            )
        )
    return out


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
    """Create a Principled BSDF material wired with glTF-compatible PBR textures."""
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
        tex.image = bpy.data.images.load(str(albedo_path), check_existing=True)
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
        tex_orm.image = bpy.data.images.load(str(orm_path), check_existing=True)
        tex_orm.image.colorspace_settings.name = "Non-Color"
        sep = nt.nodes.new("ShaderNodeSeparateColor")
        sep.location = (-120, -20)
        nt.links.new(tex_orm.outputs["Color"], sep.inputs["Color"])
        nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
        nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])

    if normal_path and normal_path.exists():
        tex_nrm = nt.nodes.new("ShaderNodeTexImage")
        tex_nrm.location = (-360, -300)
        tex_nrm.image = bpy.data.images.load(str(normal_path), check_existing=True)
        tex_nrm.image.colorspace_settings.name = "Non-Color"
        nrm_map = nt.nodes.new("ShaderNodeNormalMap")
        nrm_map.location = (-100, -300)
        nt.links.new(tex_nrm.outputs["Color"], nrm_map.inputs["Color"])
        nt.links.new(nrm_map.outputs["Normal"], bsdf.inputs["Normal"])

    return mat


def _import_and_split_source_outfit_and_hair() -> Tuple[bpy.types.Object, bpy.types.Object, Vector]:
    """Import crimson_priestess_outfit_source.glb, split Outfit & Hair, remove melted AI head."""
    if not SOURCE_GLB.exists():
        raise FileNotFoundError(f"Missing source GLB: {SOURCE_GLB}")

    bpy.ops.import_scene.gltf(filepath=str(SOURCE_GLB))
    src_obj = bpy.data.objects.get("CrimsonPriestess")
    if src_obj is None:
        src_obj = next(o for o in bpy.data.objects if o.type == "MESH")
    src_obj.name = "CrimsonPriestess_Outfit"
    src_obj.data.name = "CrimsonPriestess_Outfit"

    # Measure anterior nose tip of melted AI head before deleting it for exact 3D alignment
    mesh = src_obj.data
    nose_cands = [
        v.co.copy()
        for v in mesh.vertices
        if abs(v.co.x) < 0.015 and 1.54 <= v.co.z <= 1.62 and v.co.y < -0.15
    ]
    ai_nose = min(nose_cands, key=lambda c: c.y) if nose_cands else Vector((0.0, -0.1976, 1.5805))

    # Load head_albedo to classify skin vs crimson hair polygons on material slot 0
    head_alb_path = MODEL_DIR / "crimson_priestess_head_albedo.png"
    head_px = _load_image_rgb(head_alb_path) if head_alb_path.exists() else None
    hh, hw = (head_px.shape[0], head_px.shape[1]) if head_px is not None else (0, 0)

    # Duplicate into Hair object
    hair_obj = src_obj.copy()
    hair_obj.data = src_obj.data.copy()
    hair_obj.name = "CrimsonPriestess_Hair"
    hair_obj.data.name = "CrimsonPriestess_Hair"
    bpy.context.collection.objects.link(hair_obj)

    # 1. Outfit: keep material slot 1 (M_crimson_priestess_Outfit) AND Mat[0] fur collar (Z < 1.470, Y < 0.045)
    bm_out = bmesh.new()
    bm_out.from_mesh(src_obj.data)
    del_out = []
    for f in bm_out.faces:
        if f.material_index == 1:
            continue
        c = f.calc_center_median()
        in_fur_collar = (c.y < 0.025) and (c.z < 1.470 or (c.z < 1.545 and abs(c.x) > 0.052))
        if not in_fur_collar:
            del_out.append(f)

    bmesh.ops.delete(bm_out, geom=del_out, context="FACES")
    loose_out = [v for v in bm_out.verts if not v.link_faces]
    if loose_out:
        bmesh.ops.delete(bm_out, geom=loose_out, context="VERTS")
    for f in bm_out.faces:
        f.smooth = True
    bm_out.to_mesh(src_obj.data)
    bm_out.free()
    src_obj.data.update()

    # Decimate ONLY the lower skirt/dress (Z < 1.25) so fur collar stays 100% untouched and total tris <= 60,000
    vg_skirt = src_obj.vertex_groups.new(name="_DecimateSkirt")
    skirt_verts = [v.index for v in src_obj.data.vertices if v.co.z < 1.25]
    if skirt_verts:
        vg_skirt.add(skirt_verts, 1.0, "REPLACE")
        dec_mod = src_obj.modifiers.new(name="DecimateOutfit", type="DECIMATE")
        dec_mod.ratio = 0.80
        dec_mod.vertex_group = vg_skirt.name
        bpy.context.view_layer.objects.active = src_obj
        bpy.ops.object.modifier_apply(modifier=dec_mod.name)
        if "_DecimateSkirt" in src_obj.vertex_groups:
            src_obj.vertex_groups.remove(src_obj.vertex_groups["_DecimateSkirt"])
    src_obj.data.update()

    # Close/tuck the inner rim of the fur collar inward & downward so zero black void appears around neck/chin
    bm_col = bmesh.new()
    bm_col.from_mesh(src_obj.data)
    bm_col.edges.ensure_lookup_table()
    rim_edges = [
        e
        for e in bm_col.edges
        if e.is_boundary
        and all(1.40 < v.co.z < 1.55 and abs(v.co.x) < 0.095 and v.co.y < 0.055 for v in e.verts)
    ]
    if rim_edges:
        ret = bmesh.ops.extrude_edge_only(bm_col, edges=rim_edges)
        ext_verts = [g for g in ret["geom"] if isinstance(g, bmesh.types.BMVert)]
        for v in ext_verts:
            # Pull inward toward neck center and down to Z=1.375 inside collar
            v.co.x *= 0.48
            v.co.y = v.co.y * 0.48 + 0.005
            v.co.z = min(v.co.z - 0.045, 1.385)
        for f in bm_col.faces:
            f.smooth = True
    bm_col.to_mesh(src_obj.data)
    bm_col.free()
    src_obj.data.update()

    # 2. Hair: keep ONLY material slot 0 crimson hair (delete Mat[1], fur collar, and melted AI head)
    bm_hair = bmesh.new()
    bm_hair.from_mesh(hair_obj.data)
    uv_layer = bm_hair.loops.layers.uv.active
    del_hair = []
    for f in bm_hair.faces:
        if f.material_index != 0:
            del_hair.append(f)
            continue
        c = f.calc_center_median()
        is_skin_col = False
        if head_px is not None and uv_layer is not None:
            us = [l[uv_layer].uv[0] for l in f.loops]
            vs = [l[uv_layer].uv[1] for l in f.loops]
            u_px = int(np.clip(sum(us) / len(us), 0.0, 1.0) * (hw - 1))
            v_px = int(np.clip(1.0 - sum(vs) / len(vs), 0.0, 1.0) * (hh - 1))
            r, g, b = head_px[v_px, u_px]
            is_skin_col = (r > 0.44 and g > 0.29 and b > 0.23 and (r - b) < 0.32)

        in_fur_collar = (c.y < 0.025) and (c.z < 1.470 or (c.z < 1.545 and abs(c.x) > 0.052))
        # Delete ONLY central anterior AI face/forehead (never punch holes in twin buns or back hair)
        in_core_face = (abs(c.x) < 0.060 and c.y < -0.012 and 1.46 < c.z < 1.660)
        in_extended_face = (abs(c.x) < 0.072 and c.y < 0.005 and c.z < 1.675 and is_skin_col)
        if in_fur_collar or in_core_face or in_extended_face:
            del_hair.append(f)

    bmesh.ops.delete(bm_hair, geom=del_hair, context="FACES")
    loose_h = [v for v in bm_hair.verts if not v.link_faces]
    if loose_h:
        bmesh.ops.delete(bm_hair, geom=loose_h, context="VERTS")

    # Delete ONLY tiny (< 8 face) stray fragments in the anterior face zone (never touch twin buns)
    bm_hair.faces.ensure_lookup_table()
    seen_f = set()
    stray_faces = []
    for f in bm_hair.faces:
        if f in seen_f:
            continue
        stack = [f]
        comp = []
        seen_f.add(f)
        while stack:
            cur = stack.pop()
            comp.append(cur)
            for e in cur.edges:
                for lf in e.link_faces:
                    if lf not in seen_f:
                        seen_f.add(lf)
                        stack.append(lf)
        if len(comp) < 8:
            avg_c = sum((cf.calc_center_median() for cf in comp), Vector((0.0, 0.0, 0.0))) / float(len(comp))
            if avg_c.y < -0.02 and abs(avg_c.x) < 0.085 and 1.48 < avg_c.z < 1.68:
                stray_faces.extend(comp)
    if stray_faces:
        bmesh.ops.delete(bm_hair, geom=stray_faces, context="FACES")
        loose_h2 = [v for v in bm_hair.verts if not v.link_faces]
        if loose_h2:
            bmesh.ops.delete(bm_hair, geom=loose_h2, context="VERTS")

    # Embed the cut hairline boundary vertices into the MPFB2 cranium so hair emerges with zero sawtooth gap
    bm_hair.edges.ensure_lookup_table()
    hair_center = Vector((0.0, -0.045, 1.595))
    boundary_verts = set()
    for e in bm_hair.edges:
        if e.is_boundary:
            for v in e.verts:
                if v.co.y < 0.015 and abs(v.co.x) < 0.088 and v.co.z > 1.48:
                    boundary_verts.add(v)
    for v in boundary_verts:
        to_center = (hair_center - v.co)
        if to_center.length > 1e-4:
            v.co += to_center.normalized() * 0.010

    # Shift hair slightly forward/down onto MPFB2 cranium
    for v in bm_hair.verts:
        v.co.y -= 0.012
        v.co.z -= 0.008
    for f in bm_hair.faces:
        f.smooth = True
    bm_hair.to_mesh(hair_obj.data)
    bm_hair.free()

    # Keep only hair material on Hair object
    hair_mat = hair_obj.data.materials[0] if hair_obj.data.materials else None
    hair_obj.data.materials.clear()
    if hair_mat is not None:
        hair_mat.name = "M_crimson_priestess_Hair"
        hair_obj.data.materials.append(hair_mat)
    for p in hair_obj.data.polygons:
        p.material_index = 0
    hair_obj.data.update()

    print(
        f"[crimson_priestess] Split Outfit ({len(src_obj.data.polygons)} polys) & "
        f"Hair ({len(hair_obj.data.polygons)} polys); AI nose={tuple(round(x, 4) for x in ai_nose)}"
    )
    return src_obj, hair_obj, ai_nose


def _create_mpfb_caucasian_head_and_assets(
    ai_nose: Vector,
) -> Tuple[bpy.types.Object, Dict[str, bpy.types.Object]]:
    """Spawn MPFB2 Caucasian female + eyes/eyelashes/teeth/tongue in canonical pose, then align."""
    macro = TargetService.get_default_macro_info_dict()
    macro.update(
        {
            "gender": 0.0,
            "age": 0.24,
            "muscle": 0.28,
            "weight": 0.20,
            "proportions": 0.54,
            "height": 0.65,
            "cupsize": 0.55,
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

    # Fit official MakeHuman CC0 eyes, eyelashes, teeth, and tongue BEFORE baking helpers/scaling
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
            raise RuntimeError(f"Missing MPFB2 system asset: {subdir}/{frag}")
        asset_obj = HumanService.add_mhclo_asset(
            apath, bm_obj, asset_type=subdir.capitalize(), subdiv_levels=0
        )
        fitted[subdir] = asset_obj

    # Bake modifiers cleanly while preserving vertex groups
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

    # Scale to 1.78m height first
    verts = [v.co for v in bm_obj.data.vertices]
    min_z = min(c.z for c in verts)
    max_z = max(c.z for c in verts)
    cur_h = max(max_z - min_z, 1e-4)
    scale_f = TARGET_HEIGHT_M / cur_h
    mid_x = 0.5 * (min(c.x for c in verts) + max(c.x for c in verts))
    pelvis_ys = [
        c.y
        for c in verts
        if abs(c.x) < 0.10 and (min_z + 0.45 * cur_h) <= c.z <= (min_z + 0.55 * cur_h)
    ]
    mid_y = sum(pelvis_ys) / len(pelvis_ys) if pelvis_ys else 0.0

    for obj in [bm_obj] + list(fitted.values()):
        for v in obj.data.vertices:
            v.co.x = (v.co.x - mid_x) * scale_f
            v.co.y = (v.co.y - mid_y) * scale_f
            v.co.z = (v.co.z - min_z) * scale_f
        obj.data.update()

    # Measure MPFB2 nose tip & skull top, then align to source head inside fur collar & twin-bun hair
    head_verts = [v.co for v in bm_obj.data.vertices if v.co.z > 1.45]
    nose_cands = [c for c in head_verts if abs(c.x) < 0.012 and 1.56 <= c.z <= 1.70]
    mpfb_nose = min(nose_cands, key=lambda c: c.y)
    mpfb_crown_z = max(c.z for c in head_verts)

    # Target nose sits slightly in front of ai_nose so face is crisp, crown <= 1.710 under twin-bun hair
    target_nose = Vector((0.0, min(ai_nose.y, -0.192), 1.582))
    head_scale = 0.96
    offset = target_nose - (mpfb_nose * head_scale)
    # Clamp crown if needed
    projected_crown = mpfb_crown_z * head_scale + offset.z
    if projected_crown > 1.710:
        offset.z -= (projected_crown - 1.710)

    for obj in [bm_obj] + list(fitted.values()):
        for v in obj.data.vertices:
            v.co = v.co * head_scale + offset
        obj.data.update()

    # Cut bm_obj cleanly inside fur collar (Z = 1.380m, tucked inside fur collar)
    z_cut = 1.380
    bm_h = bmesh.new()
    bm_h.from_mesh(bm_obj.data)
    del_f = [f for f in bm_h.faces if f.calc_center_median().z < z_cut]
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


def _measure_head_landmarks(
    head_obj: bpy.types.Object,
    eyes_obj: bpy.types.Object,
) -> Dict[str, Vector]:
    """Measure exact 3D facial landmarks from CrimsonPriestess_Head and fitted MPFB2 high-poly eyes."""
    verts = [v.co.copy() for v in head_obj.data.vertices]
    z_min = min(v.z for v in verts)
    z_max = max(v.z for v in verts)
    x_min = min(v.x for v in verts)
    x_max = max(v.x for v in verts)
    y_min = min(v.y for v in verts)
    y_max = max(v.y for v in verts)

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
        lip_pts = [
            v.co.copy()
            for v in head_obj.data.vertices
            if any(g.group == l_idx for g in v.groups)
        ]
    front_mid_lips = [p for p in lip_pts if abs(p.x) < 0.006]
    y_lip_front = min((p.y for p in front_mid_lips), default=y_min + 0.005)
    outer_mid_lips = [p for p in front_mid_lips if p.y < y_lip_front + 0.008]
    z_upper_lip_top = max((p.z for p in outer_mid_lips), default=eye_z - 0.056)
    z_lower_lip_bot = min((p.z for p in outer_mid_lips), default=eye_z - 0.082)
    z_mouth_slit = 0.5 * (z_upper_lip_top + z_lower_lip_bot) + 0.0010
    mouth_c = Vector((0.0, y_lip_front + 0.004, z_mouth_slit))

    nose_cands = [
        v for v in verts if abs(v.x) < 0.010 and (z_upper_lip_top + 0.006) < v.z < (eye_z - 0.008)
    ]
    nose_tip = (
        min(nose_cands, key=lambda v: v.y)
        if nose_cands
        else Vector((0.0, y_min, z_mouth_slit + 0.032))
    )

    chin_cands = [
        v
        for v in verts
        if abs(v.x) < 0.015
        and v.y < y_lip_front + 0.025
        and (z_lower_lip_bot - 0.048) < v.z < (z_lower_lip_bot - 0.012)
    ]
    chin_pt = (
        min(chin_cands, key=lambda v: v.z)
        if chin_cands
        else Vector((0.0, y_lip_front + 0.012, z_lower_lip_bot - 0.030))
    )

    vg_ears = head_obj.vertex_groups.get("ears")
    ear_pts: List[Vector] = []
    if vg_ears:
        e_idx = vg_ears.index
        ear_pts = [
            v.co.copy()
            for v in head_obj.data.vertices
            if any(g.group == e_idx for g in v.groups)
        ]
    ear_z = sum(p.z for p in ear_pts) / float(len(ear_pts)) if ear_pts else (eye_z - 0.015)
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


def _remap_head_uvs_to_2k_atlas(
    head_obj: bpy.types.Object,
) -> Tuple[np.ndarray, np.ndarray]:
    """Remap CrimsonPriestess_Head main island to [0.04, 0.96] of its dedicated 2K atlas."""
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
        mu_min = float(np.min(orig_uvs[main_mask, 0]))
        mu_max = float(np.max(orig_uvs[main_mask, 0]))
        mv_min = float(np.min(orig_uvs[main_mask, 1]))
        mv_max = float(np.max(orig_uvs[main_mask, 1]))
        mu_span = max(mu_max - mu_min, 1e-4)
        mv_span = max(mv_max - mv_min, 1e-4)
        for i in np.where(main_mask)[0]:
            nu = 0.04 + ((orig_uvs[i, 0] - mu_min) / mu_span) * 0.92
            nv = 0.04 + ((orig_uvs[i, 1] - mv_min) / mv_span) * 0.92
            uv_data[i].uv = (nu, nv)

    if np.any(other_mask):
        other_idx = np.where(other_mask)[0]
        neck_other_idx = [i for i in other_idx if orig_uvs[i, 1] > 0.70]
        inner_other_idx = [i for i in other_idx if orig_uvs[i, 1] <= 0.70]
        for group_idx, (u0_box, v0_box, span_box) in (
            (inner_other_idx, (0.045, 0.045, 0.080)),
            (neck_other_idx, (0.145, 0.045, 0.095)),
        ):
            if not group_idx:
                continue
            arr = orig_uvs[group_idx]
            ou_min = float(np.min(arr[:, 0]))
            ou_max = float(np.max(arr[:, 0]))
            ov_min = float(np.min(arr[:, 1]))
            ov_max = float(np.max(arr[:, 1]))
            ou_span = max(ou_max - ou_min, 1e-4)
            ov_span = max(ov_max - ov_min, 1e-4)
            for i in group_idx:
                nu = u0_box + ((orig_uvs[i, 0] - ou_min) / ou_span) * span_box
                nv = v0_box + ((orig_uvs[i, 1] - ov_min) / ov_span) * span_box
                uv_data[i].uv = (nu, nv)

    mesh.update()
    return orig_uvs, is_main


def _build_seamless_face_textures(
    head_obj: bpy.types.Object,
    lm: Dict[str, Vector],
    orig_head_uvs: np.ndarray,
    is_main_island: np.ndarray,
    tex_size: int = 2048,
) -> Tuple[Path, Path, Path]:
    """Project ONLY crimson_priestess_ref_detail.png onto -Y anterior facial mask (zero temple/side wrap)."""
    face_alb_path = MODEL_DIR / "crimson_priestess_face_albedo.png"
    face_nrm_path = MODEL_DIR / "crimson_priestess_face_normal.png"
    face_orm_path = MODEL_DIR / "crimson_priestess_face_orm.png"

    mh_skin_path = Path(
        LocationService.get_user_data(
            "skins/young_asian_female/young_lightskinned_female_diffuse3.png"
        )
    )
    base_skin = _load_image_rgb(mh_skin_path)
    front_img = _load_image_rgb(DETAIL_REF)
    fh, fw, _ = front_img.shape

    # Sample fair freckled cheek/forehead tone from ref_detail (centered at u=0.3667, v=0.18..0.21)
    ref_patch = front_img[int(fh * 0.18) : int(fh * 0.215), int(fw * 0.32) : int(fw * 0.41)]
    ref_mean = np.median(ref_patch.reshape(-1, 3), axis=0)

    mh_patch = base_skin[
        int(tex_size * 0.25) : int(tex_size * 0.45),
        int(tex_size * 0.30) : int(tex_size * 0.48),
    ]
    mh_mean = np.median(mh_patch.reshape(-1, 3), axis=0)
    gain = np.clip(ref_mean / np.maximum(mh_mean, 1e-3), 0.85, 1.35)
    skin_matched = np.clip(base_skin * gain[None, None, :], 0.0, 1.0)

    # Rasterize CrimsonPriestess_Head onto dedicated 2K atlas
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

    vg_ears = head_obj.vertex_groups.get("ears")
    ear_weights = np.zeros(len(mesh.vertices), dtype=np.float32)
    if vg_ears:
        e_idx = vg_ears.index
        for v in mesh.vertices:
            for g in v.groups:
                if g.group == e_idx:
                    ear_weights[v.index] = max(ear_weights[v.index], float(g.weight))

    vg_scalp = head_obj.vertex_groups.get("scalp")
    scalp_weights = np.zeros(len(mesh.vertices), dtype=np.float32)
    if vg_scalp:
        s_idx = vg_scalp.index
        for v in mesh.vertices:
            for g in v.groups:
                if g.group == s_idx:
                    scalp_weights[v.index] = max(scalp_weights[v.index], float(g.weight))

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
        ear_map[min_y + iy, min_x + ix] = (
            b0[:, 0] * ear_weights[v_idx[0]]
            + b1[:, 0] * ear_weights[v_idx[1]]
            + b2[:, 0] * ear_weights[v_idx[2]]
        )
        scalp_map[min_y + iy, min_x + ix] = (
            b0[:, 0] * scalp_weights[v_idx[0]]
            + b1[:, 0] * scalp_weights[v_idx[1]]
            + b2[:, 0] * scalp_weights[v_idx[2]]
        )
        orig_uv_map[min_y + iy, min_x + ix] = (
            b0 * orig_head_uvs[l_idx[0]]
            + b1 * orig_head_uvs[l_idx[1]]
            + b2 * orig_head_uvs[l_idx[2]]
        )
        main_island_map[min_y + iy, min_x + ix] = (
            b0[:, 0] * is_main_island[l_idx[0]]
            + b1[:, 0] * is_main_island[l_idx[1]]
            + b2[:, 0] * is_main_island[l_idx[2]]
        )
        cov_map[min_y + iy, min_x + ix] = 1

    ys_c, xs_c = np.where(cov_map > 0)
    ou = np.clip(orig_uv_map[ys_c, xs_c, 0], 0.0, 1.0) * (tex_size - 1)
    ov = np.clip(1.0 - orig_uv_map[ys_c, xs_c, 1], 0.0, 1.0) * (tex_size - 1)
    ou0 = np.floor(ou).astype(np.int32)
    ou1 = np.minimum(ou0 + 1, tex_size - 1)
    ov0 = np.floor(ov).astype(np.int32)
    ov1 = np.minimum(ov0 + 1, tex_size - 1)
    owx = (ou - ou0)[:, None]
    owy = (ov - ov0)[:, None]
    base_px = (
        skin_matched[ov0, ou0] * (1.0 - owx) * (1.0 - owy)
        + skin_matched[ov0, ou1] * owx * (1.0 - owy)
        + skin_matched[ov1, ou0] * (1.0 - owx) * owy
        + skin_matched[ov1, ou1] * owx * owy
    )

    P = pos_map[ys_c, xs_c]
    N = nrm_map[ys_c, xs_c]
    N = N / np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-6)
    E = ear_map[ys_c, xs_c]
    S_scalp = scalp_map[ys_c, xs_c]
    M_main = main_island_map[ys_c, xs_c]

    neck_ring_mask = (P[:, 2] < lm["bbox_min"].z + 0.025) & (M_main > 0.5)
    neck_tone = (
        np.median(base_px[neck_ring_mask], axis=0)
        if np.any(neck_ring_mask)
        else ref_mean * 0.96
    )
    w_scalp_clean = np.clip(S_scalp, 0.0, 1.0) * (1.0 - np.clip(E * 4.0, 0.0, 1.0)) * M_main
    w_scalp_clean = w_scalp_clean * w_scalp_clean * (3.0 - 2.0 * w_scalp_clean)
    base_px = base_px * (1.0 - 0.85 * w_scalp_clean[:, None]) + neck_tone[None, :] * (0.85 * w_scalp_clean[:, None])

    # Clamped anterior face sampler restricted to main portrait (x in [0.16, 0.56], y in [0.14, 0.37])
    rr, rg_c, rb = front_img[:, :, 0], front_img[:, :, 1], front_img[:, :, 2]
    r_fg = (rr - rb > 0.04) & (rr - rg_c > 0.01) & (rr > 0.35)
    r_fg[:, : int(fw * 0.16)] = False
    r_fg[:, int(fw * 0.56) :] = False
    r_fg[: int(fh * 0.15), :] = False
    r_fg[int(fh * 0.37) :, :] = False
    r_eroded = r_fg.copy()
    for _ in range(8):
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            r_eroded = r_eroded & np.roll(np.roll(r_eroded, dy, axis=0), dx, axis=1)

    umin_r = np.full(fh, 0.30, dtype=np.float32)
    umax_r = np.full(fh, 0.43, dtype=np.float32)
    for ry in range(fh):
        xs_v = np.where(r_eroded[ry])[0]
        if len(xs_v) >= 20:
            umin_r[ry] = float(xs_v[0] + 4) / float(fw)
            umax_r[ry] = float(xs_v[-1] - 4) / float(fw)

    z_neck_bot = lm["bbox_min"].z
    z_chin = lm["chin"].z
    z_low_lip_bot = lm["z_lower_lip_bot"].z
    z_mouth_slit = lm["mouth"].z
    z_up_lip_top = lm["z_upper_lip_top"].z
    z_nose = lm["nose_tip"].z
    z_eye = lm["left_eye"].z
    z_brow = z_eye + 0.017
    z_crown = lm["bbox_max"].z

    z_keys = np.array(
        [
            z_neck_bot,
            z_chin,
            z_low_lip_bot,
            z_mouth_slit,
            z_up_lip_top,
            z_nose,
            z_eye,
            z_brow,
            z_crown,
        ],
        dtype=np.float32,
    )
    v_keys = np.array(
        [
            0.370,  # lower neck (clamped)
            0.355,  # chin tip
            0.332,  # mentolabial crease
            0.320,  # mouth slit
            0.312,  # upper lip vermilion peak
            0.283,  # nose tip
            0.240,  # eye center
            0.225,  # eyebrow arch
            0.168,  # forehead / hairline
        ],
        dtype=np.float32,
    )
    for i in range(1, len(z_keys)):
        if z_keys[i] <= z_keys[i - 1]:
            z_keys[i] = z_keys[i - 1] + 1e-4

    v_front = np.interp(P[:, 2], z_keys, v_keys)
    eye_x_3d = max(abs(lm["left_eye"].x), 0.028)
    u_mid = 0.3667
    u_scale = 0.0385 / eye_x_3d
    u_front = u_mid + P[:, 0] * u_scale

    y_samp = np.clip(v_front, 0.168, 0.355) * (fh - 1)
    y0 = np.floor(y_samp).astype(np.int32)
    y1 = np.minimum(y0 + 1, fh - 1)
    u_lo = umin_r[y0]
    u_hi = np.maximum(u_lo + 0.02, umax_r[y0])
    u_c = np.clip(u_front, u_lo, u_hi)
    x_samp = u_c * (fw - 1)
    x0 = np.floor(x_samp).astype(np.int32)
    x1 = np.minimum(x0 + 1, fw - 1)
    wx = (x_samp - x0)[:, None]
    wy = (y_samp - y0)[:, None]
    c_front = (
        front_img[y0, x0] * (1.0 - wx) * (1.0 - wy)
        + front_img[y0, x1] * wx * (1.0 - wy)
        + front_img[y1, x0] * (1.0 - wx) * wy
        + front_img[y1, x1] * wx * wy
    )

    # Prevent 2D white sclera / green iris from baking onto 3D eyelid margins
    in_eye_band = (
        (np.abs(P[:, 0]) >= 0.012)
        & (np.abs(P[:, 0]) <= 0.052)
        & (np.abs(P[:, 2] - z_eye) <= 0.010)
    )
    # Detect bright sclera or green iris pixels in photo
    is_sclera_or_iris = ((c_front[:, 0] - c_front[:, 2]) < 0.06) & (c_front[:, 1] > 0.38)
    w_eye_mask = np.where(in_eye_band & is_sclera_or_iris, 1.0, 0.0).astype(np.float32)[:, None]
    eyelid_skin_col = (ref_mean * np.array([0.92, 0.85, 0.82], dtype=np.float32))[None, :]
    c_front = c_front * (1.0 - w_eye_mask) + eyelid_skin_col * w_eye_mask

    # Smoothly harmonize under-chin shadow well below lower lip (zero horizontal lip line)
    ref_lum = float(0.299 * ref_mean[0] + 0.587 * ref_mean[1] + 0.114 * ref_mean[2])
    c_lum = 0.299 * c_front[:, 0] + 0.587 * c_front[:, 1] + 0.114 * c_front[:, 2]
    w_chin_zone = np.clip((z_low_lip_bot - 0.006 - P[:, 2]) / 0.016, 0.0, 1.0)
    w_chin_zone = w_chin_zone * w_chin_zone * (3.0 - 2.0 * w_chin_zone)
    chin_lift = 1.0 + w_chin_zone * np.where(
        c_lum < ref_lum * 0.90,
        np.clip((ref_lum * 0.92) / np.maximum(c_lum, 1e-3), 1.0, 1.45) - 1.0,
        0.0,
    ).astype(np.float32)
    c_front = np.clip(c_front * chin_lift[:, None], 0.0, 1.0)

    # Anterior -Y facial mask with smooth cheek falloff (zero side/temple wrap)
    nx_norm = P[:, 0] / 0.060
    z_face_mid = 0.5 * (z_eye + z_mouth_slit) + 0.006
    nz_denom = np.where(P[:, 2] < z_face_mid, 0.090, 0.080).astype(np.float32)
    nz_norm = (P[:, 2] - z_face_mid) / nz_denom
    r_oval = np.sqrt(nx_norm * nx_norm + nz_norm * nz_norm)
    w_oval = np.clip(1.0 - np.clip((r_oval - 0.70) / 0.34, 0.0, 1.0), 0.0, 1.0)
    w_oval = w_oval * w_oval * (3.0 - 2.0 * w_oval)

    w_nrm = 1.0 - np.clip((np.abs(N[:, 0]) - 0.48) / 0.34, 0.0, 1.0)
    w_nrm = w_nrm * w_nrm * (3.0 - 2.0 * w_nrm)

    y_cutoff = lm["ear_y"].y - 0.020
    w_y = np.clip((y_cutoff - P[:, 1]) / 0.025, 0.0, 1.0)
    w_ear_excl = np.clip(1.0 - E * 4.0, 0.0, 1.0)
    w_main_only = np.where(M_main > 0.5, 1.0, 0.0).astype(np.float32)
    w_above_chin = np.clip((P[:, 2] - (z_chin - 0.004)) / 0.032, 0.0, 1.0)
    w_above_chin = w_above_chin * w_above_chin * (3.0 - 2.0 * w_above_chin)

    w_face = w_oval * w_nrm * w_y * w_ear_excl * w_main_only * w_above_chin
    blended_px = base_px * (1.0 - w_face[:, None]) + c_front * w_face[:, None]

    # Subtle baked facial AO (keep brow bone clean so eyebrows don't smudge)
    d_eye_l = np.sqrt((P[:, 0] - eye_x_3d) ** 2 + ((P[:, 2] - (z_eye + 0.003)) * 1.6) ** 2)
    d_eye_r = np.sqrt((P[:, 0] + eye_x_3d) ** 2 + ((P[:, 2] - (z_eye + 0.003)) * 1.6) ** 2)
    ao_eye = np.maximum(np.exp(-0.5 * (d_eye_l / 0.007) ** 2), np.exp(-0.5 * (d_eye_r / 0.007) ** 2))
    ao_nostril = np.exp(-0.5 * ((P[:, 0] / 0.014) ** 2 + ((P[:, 2] - (z_nose - 0.005)) / 0.007) ** 2))
    baked_ao = np.clip(1.0 - 0.05 * ao_eye * w_face - 0.12 * ao_nostril * w_face, 0.82, 1.0)
    blended_px = blended_px * baked_ao[:, None]

    # Crisp auburn-copper eyebrow arches along the MPFB2 brow ridge
    ax = np.abs(P[:, 0])
    brow_arch_z = z_eye + 0.0145 + 0.0035 * np.sin(np.clip((ax - 0.015) / 0.028, 0.0, 1.0) * math.pi)
    brow_lat = np.clip((ax - 0.013) / 0.004, 0.0, 1.0) * np.clip((0.047 - ax) / 0.006, 0.0, 1.0)
    brow_vert = np.exp(-0.5 * ((P[:, 2] - brow_arch_z) / 0.0022) ** 2)
    w_brow = brow_lat * brow_vert * w_face * np.where(P[:, 1] < lm["ear_y"].y - 0.03, 1.0, 0.0)
    brow_col = np.array([0.36, 0.15, 0.08], dtype=np.float32)
    blended_px = blended_px * (1.0 - 0.82 * w_brow[:, None]) + brow_col[None, :] * (0.82 * w_brow[:, None])

    # Blend scalp, upper forehead & temples toward warm auburn hair-root tone so zero pale scalp shows
    w_hair_root = np.clip(S_scalp * 1.15, 0.0, 1.0) * (1.0 - np.clip(E * 4.0, 0.0, 1.0)) * M_main
    w_forehead_cap = np.clip((P[:, 2] - (z_brow + 0.026)) / 0.018, 0.0, 1.0) * M_main
    w_temple_cap = np.clip((P[:, 1] - (lm["ear_y"].y - 0.032)) / 0.020, 0.0, 1.0) * np.clip((P[:, 2] - (z_eye - 0.01)) / 0.025, 0.0, 1.0) * (1.0 - np.clip(E * 4.0, 0.0, 1.0)) * M_main
    w_root = np.maximum(w_hair_root, np.maximum(w_forehead_cap, w_temple_cap)) * (1.0 - w_face * 0.85)
    auburn_root = np.array([0.32, 0.14, 0.08], dtype=np.float32)
    blended_px = blended_px * (1.0 - 0.82 * w_root[:, None]) + auburn_root[None, :] * (0.82 * w_root[:, None])

    # Darken deep oral-cavity interior pixels
    in_oral_cavity = (
        (M_main < 0.5)
        & (P[:, 2] >= z_chin + 0.015)
        & (P[:, 2] < z_nose - 0.012)
        & (np.abs(P[:, 0]) < 0.038)
        & (P[:, 1] > lm["mouth"].y + 0.004)
        & (P[:, 1] < lm["mouth"].y + 0.055)
    )
    oral_dark = np.array([0.28, 0.13, 0.13], dtype=np.float32)
    blended_px = np.where(in_oral_cavity[:, None], 0.35 * blended_px + 0.65 * oral_dark[None, :], blended_px)

    face_albedo = np.full((tex_size, tex_size, 3), neck_tone[None, None, :], dtype=np.float32)
    face_albedo[ys_c, xs_c] = np.clip(blended_px, 0.0, 1.0)

    # Dilate UV islands by 8px to prevent mip seam bleed
    dil = face_albedo.copy()
    mask = cov_map > 0
    for _ in range(8):
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            shifted = np.roll(np.roll(dil, dy, axis=0), dx, axis=1)
            smask = np.roll(np.roll(mask, dy, axis=0), dx, axis=1)
            fill = (~mask) & smask
            dil[fill] = shifted[fill]
            mask = mask | fill
    face_albedo = np.clip(dil, 0.0, 1.0)
    _save_image(face_alb_path, face_albedo)

    lum_f_raw = (
        0.299 * face_albedo[:, :, 0]
        + 0.587 * face_albedo[:, :, 1]
        + 0.114 * face_albedo[:, :, 2]
    ).astype(np.float32)
    lum_f_smooth = _smooth_gaussian_3x3(lum_f_raw, passes=5)
    hf = lum_f_smooth * 0.025
    gx = np.gradient(hf, axis=1) * 1.1
    gy = np.gradient(hf, axis=0) * 1.1
    face_nrm = np.stack(
        [
            np.clip(-gx * 0.5 + 0.5, 0.0, 1.0),
            np.clip(-gy * 0.5 + 0.5, 0.0, 1.0),
            np.full((tex_size, tex_size), 0.996, dtype=np.float32),
        ],
        axis=2,
    )
    _save_image(face_nrm_path, face_nrm)

    orm = np.zeros((tex_size, tex_size, 3), dtype=np.float32)
    orm[:, :, 0] = 0.95
    orm[:, :, 1] = 0.54
    orm[:, :, 2] = 0.0
    mouth_np = np.array(lm["mouth"][:], dtype=np.float32)
    nose_np = np.array(lm["nose_tip"][:], dtype=np.float32)
    dist_lips = np.linalg.norm(P - mouth_np[None, :], axis=1)
    dist_nose = np.linalg.norm(P - nose_np[None, :], axis=1)
    rough_px = np.full(len(ys_c), 0.54, dtype=np.float32)
    rough_px = np.where(dist_nose < 0.026, 0.44, rough_px)
    rough_px = np.where(dist_lips < 0.024, 0.38, rough_px)
    ao_px = np.clip(0.88 + 0.12 * lum_f_raw[ys_c, xs_c] - 0.08 * E, 0.76, 1.0)
    orm[ys_c, xs_c, 0] = ao_px
    orm[ys_c, xs_c, 1] = rough_px
    _save_image(face_orm_path, orm)

    return face_alb_path, face_nrm_path, face_orm_path


def _build_green_eyes_from_mpfb(
    eyes_obj: bpy.types.Object,
) -> Tuple[bpy.types.Object, bpy.types.Object]:
    """Split MPFB2 high-poly eyes into CrimsonPriestess_Eye_L & Eye_R with emerald-green iris."""
    eye_alb_path = MODEL_DIR / "crimson_priestess_eye_albedo.png"
    eye_orm_path = MODEL_DIR / "crimson_priestess_eye_orm.png"

    sz = 1024
    yy, xx = np.mgrid[0:sz, 0:sz].astype(np.float32) / float(sz)
    dx = xx - 0.5
    dy = yy - 0.5
    r = np.sqrt(dx * dx + dy * dy)
    ang = np.arctan2(dy, dx)

    img = np.zeros((sz, sz, 3), dtype=np.float32)
    img[:, :, 0] = 0.94
    img[:, :, 1] = 0.92
    img[:, :, 2] = 0.90

    iris_r = 0.215
    pupil_r = 0.066

    radial_f1 = 0.5 + 0.5 * np.sin(ang * 44.0 + 1.4 * np.sin(r * 55.0))
    radial_f2 = 0.5 + 0.5 * np.sin(ang * 96.0 + 0.9 * np.cos(r * 80.0))
    radial_f3 = 0.5 + 0.5 * np.cos(ang * 168.0 - r * 35.0)
    fiber = 0.45 * radial_f1 + 0.35 * radial_f2 + 0.20 * radial_f3

    collarette_r = 0.118 + 0.010 * np.sin(ang * 13.0) + 0.006 * np.cos(ang * 23.0)
    w_amber = np.exp(-0.5 * (np.maximum(0.0, r - pupil_r) / 0.038) ** 2) * (
        1.0 - np.clip((r - collarette_r) / 0.025, 0.0, 1.0)
    )

    col_amber = np.array([0.44, 0.48, 0.22], dtype=np.float32)
    col_green_hi = np.array([0.30, 0.58, 0.32], dtype=np.float32)
    col_green_lo = np.array([0.14, 0.35, 0.18], dtype=np.float32)
    col_limbal = np.array([0.07, 0.16, 0.09], dtype=np.float32)

    iris_rgb = (
        col_green_lo[None, None, :] * (1.0 - fiber[:, :, None])
        + col_green_hi[None, None, :] * fiber[:, :, None]
    )
    iris_rgb = iris_rgb * (1.0 - 0.55 * w_amber[:, :, None]) + col_amber[None, None, :] * (
        0.55 * w_amber[:, :, None]
    )

    w_limbal = np.clip((r - 0.182) / 0.024, 0.0, 1.0)
    iris_rgb = iris_rgb * (1.0 - 0.85 * w_limbal[:, :, None]) + col_limbal[None, None, :] * (
        0.85 * w_limbal[:, :, None]
    )

    iris_alpha = 1.0 - np.clip((r - (iris_r - 0.004)) / 0.014, 0.0, 1.0)
    iris_alpha = iris_alpha * iris_alpha * (3.0 - 2.0 * iris_alpha)
    img = img * (1.0 - iris_alpha[:, :, None]) + iris_rgb * iris_alpha[:, :, None]

    pup_alpha = 1.0 - np.clip((r - (pupil_r - 0.003)) / 0.006, 0.0, 1.0)
    pup_col = np.array([0.015, 0.015, 0.015], dtype=np.float32)
    img = img * (1.0 - pup_alpha[:, :, None]) + pup_col[None, None, :] * pup_alpha[:, :, None]

    canthus_tone = np.array([0.85, 0.67, 0.60], dtype=np.float32)
    periph_w = np.clip((r - 0.34) / 0.14, 0.0, 1.0)[:, :, None]
    img = img * (1.0 - 0.65 * periph_w) + canthus_tone[None, None, :] * (0.65 * periph_w)

    lid_shadow = 1.0 - 0.32 * np.clip((-dy - 0.02) / 0.19, 0.0, 1.0)
    img = np.clip(img * lid_shadow[:, :, None], 0.0, 1.0)
    _save_image(eye_alb_path, img)

    iris_mask = r < iris_r
    orm = np.zeros((sz, sz, 3), dtype=np.float32)
    orm[:, :, 0] = 0.96
    orm[:, :, 1] = np.where(iris_mask, 0.04, 0.12)
    orm[:, :, 2] = 0.0
    _save_image(eye_orm_path, orm)

    eye_mat = _make_pbr_material(
        "M_crimson_priestess_Eye",
        albedo_path=eye_alb_path,
        orm_path=eye_orm_path,
        roughness=0.05,
        coat=0.95,
    )

    out_eyes: List[bpy.types.Object] = []
    for name, keep_left in (("CrimsonPriestess_Eye_L", True), ("CrimsonPriestess_Eye_R", False)):
        e_copy = eyes_obj.copy()
        e_copy.data = eyes_obj.data.copy()
        e_copy.name = name
        e_copy.data.name = name
        bpy.context.collection.objects.link(e_copy)

        bm = bmesh.new()
        bm.from_mesh(e_copy.data)
        del_faces = [
            f
            for f in bm.faces
            if (f.calc_center_median().x < 0.0 if keep_left else f.calc_center_median().x >= 0.0)
        ]
        bmesh.ops.delete(bm, geom=del_faces, context="FACES")
        loose = [v for v in bm.verts if not v.link_faces]
        if loose:
            bmesh.ops.delete(bm, geom=loose, context="VERTS")

        pts = [v.co.copy() for v in bm.verts]
        center = sum(pts, Vector((0.0, 0.0, 0.0))) / float(len(pts))
        rx = max(abs(p.x - center.x) for p in pts)
        rz = max(abs(p.z - center.z) for p in pts)
        r_max = max(rx, rz, 0.0135)
        medial_dx = -0.0012 if keep_left else 0.0012

        uv_layer = bm.loops.layers.uv.verify()
        for v in bm.verts:
            rel = v.co - center
            lat_excess = max(0.0, abs(v.co.x) - (abs(center.x) + 0.0025))
            lat_tuck_y = 0.24 * lat_excess
            v.co = Vector(
                (
                    center.x + rel.x * 0.95 + medial_dx,
                    center.y + rel.y * 0.99 - 0.0004 + lat_tuck_y,
                    center.z + rel.z * 0.99,
                )
            )

        for f in bm.faces:
            f.smooth = True
            for loop in f.loops:
                rel = loop.vert.co - center
                u = 0.5 + (rel.x / (r_max * 2.15))
                v_uv = 0.5 + (rel.z / (r_max * 2.15))
                if rel.y > 0.003:
                    u = 0.06
                    v_uv = 0.06
                loop[uv_layer].uv = (max(0.01, min(0.99, u)), max(0.01, min(0.99, v_uv)))

        bm.to_mesh(e_copy.data)
        bm.free()
        e_copy.data.materials.clear()
        e_copy.data.materials.append(eye_mat)
        e_copy.data.update()
        out_eyes.append(e_copy)

    bpy.data.objects.remove(eyes_obj, do_unlink=True)
    return out_eyes[0], out_eyes[1]


def _build_auburn_eyelashes_from_mpfb(lash_obj: bpy.types.Object) -> bpy.types.Object:
    """Configure MPFB2 fitted eyelashes01 as CrimsonPriestess_Eyelashes with auburn feathered alpha."""
    lash_alb_path = MODEL_DIR / "crimson_priestess_lash_albedo.png"
    mh_lash_tex = Path(LocationService.get_user_data("eyelashes/eyelashes01/eyelashes01.png"))

    if mh_lash_tex.exists():
        src = _load_image_rgba(mh_lash_tex)
        lum = 0.299 * src[:, :, 0] + 0.587 * src[:, :, 1] + 0.114 * src[:, :, 2]
        a_ch = src[:, :, 3]
        alpha = np.where(np.std(a_ch) > 0.05, a_ch, 1.0 - lum)
        alpha = np.clip(alpha * 1.25, 0.0, 1.0)
        rgba = np.zeros_like(src)
        rgba[:, :, 0] = 0.24
        rgba[:, :, 1] = 0.085
        rgba[:, :, 2] = 0.045
        rgba[:, :, 3] = alpha
    else:
        sz = 512
        yy, xx = np.mgrid[0:sz, 0:sz].astype(np.float32) / float(sz)
        strand = np.power(0.5 + 0.5 * np.sin(xx * math.pi * 56.0), 2.2)
        taper = np.clip(1.0 - yy * 0.95, 0.0, 1.0)
        alpha = np.clip((strand * 0.85 + 0.15) * taper * np.sin(xx * math.pi), 0.0, 1.0)
        rgba = np.zeros((sz, sz, 4), dtype=np.float32)
        rgba[:, :, :3] = np.array([0.24, 0.085, 0.045], dtype=np.float32)
        rgba[:, :, 3] = alpha

    _save_image(lash_alb_path, rgba)

    lash_mat = _make_pbr_material(
        "M_crimson_priestess_Eyelashes",
        albedo_path=lash_alb_path,
        roughness=0.50,
        alpha_mode="HASHED",
        double_sided=True,
    )

    lash_obj.name = "CrimsonPriestess_Eyelashes"
    lash_obj.data.name = "CrimsonPriestess_Eyelashes"
    for p in lash_obj.data.polygons:
        p.use_smooth = True
    lash_obj.data.materials.clear()
    lash_obj.data.materials.append(lash_mat)
    lash_obj.data.update()
    return lash_obj


def _build_mouth_from_mpfb(
    teeth_obj: bpy.types.Object,
    tongue_obj: bpy.types.Object,
    lm: Dict[str, Vector],
) -> Tuple[bpy.types.Object, bpy.types.Object, bpy.types.Object]:
    """Split MPFB2 teeth_base into CrimsonPriestess_Teeth_Upper/Lower & configure Tongue."""
    mouth_alb_path = MODEL_DIR / "crimson_priestess_mouth_albedo.png"
    tongue_alb_path = MODEL_DIR / "crimson_priestess_tongue_albedo.png"

    mh_teeth_tex = Path(LocationService.get_user_data("teeth/teeth_base/teeth.png"))
    mh_tongue_tex = Path(LocationService.get_user_data("tongue/tongue01/tongue01_diffuse.png"))

    if mh_teeth_tex.exists():
        t_img = _load_image_rgb(mh_teeth_tex)
        is_enamel = (t_img[:, :, 0] - t_img[:, :, 1]) < 0.08
        enamel_boost = np.clip(t_img * 1.32 + 0.06, 0.0, 0.96)
        t_img = np.where(is_enamel[:, :, None], enamel_boost, t_img)
    else:
        t_img = np.full((512, 512, 3), (0.93, 0.90, 0.85), dtype=np.float32)
    _save_image(mouth_alb_path, t_img)

    if mh_tongue_tex.exists():
        tg_img = _load_image_rgb(mh_tongue_tex)
    else:
        tg_img = np.full((512, 512, 3), (0.76, 0.38, 0.40), dtype=np.float32)
    _save_image(tongue_alb_path, tg_img)

    teeth_mat = _make_pbr_material(
        "M_crimson_priestess_Mouth",
        albedo_path=mouth_alb_path,
        base_color=(0.94, 0.91, 0.86, 1.0),
        roughness=0.20,
        coat=0.75,
    )
    tongue_mat = _make_pbr_material(
        "M_crimson_priestess_Tongue",
        albedo_path=tongue_alb_path,
        base_color=(0.76, 0.38, 0.40, 1.0),
        roughness=0.32,
        coat=0.45,
    )

    z_split = lm["mouth"].z
    for v in teeth_obj.data.vertices:
        v.co.y -= 0.0028
        if v.co.z >= z_split:
            v.co.z -= 0.0028
        else:
            v.co.z += 0.0018
    teeth_obj.data.update()

    for v in tongue_obj.data.vertices:
        v.co.y += 0.0030
        v.co.z -= 0.0020
    tongue_obj.data.update()

    out_teeth: List[bpy.types.Object] = []
    for name, is_upper in (
        ("CrimsonPriestess_Teeth_Upper", True),
        ("CrimsonPriestess_Teeth_Lower", False),
    ):
        t_copy = teeth_obj.copy()
        t_copy.data = teeth_obj.data.copy()
        t_copy.name = name
        t_copy.data.name = name
        bpy.context.collection.objects.link(t_copy)

        bm = bmesh.new()
        bm.from_mesh(t_copy.data)
        del_faces = [
            f
            for f in bm.faces
            if (
                f.calc_center_median().z < z_split
                if is_upper
                else f.calc_center_median().z >= z_split
            )
        ]
        bmesh.ops.delete(bm, geom=del_faces, context="FACES")
        loose = [v for v in bm.verts if not v.link_faces]
        if loose:
            bmesh.ops.delete(bm, geom=loose, context="VERTS")
        for f in bm.faces:
            f.smooth = True
        bm.to_mesh(t_copy.data)
        bm.free()
        t_copy.data.materials.clear()
        t_copy.data.materials.append(teeth_mat)
        t_copy.data.update()
        out_teeth.append(t_copy)

    bpy.data.objects.remove(teeth_obj, do_unlink=True)

    tongue_obj.name = "CrimsonPriestess_Tongue"
    tongue_obj.data.name = "CrimsonPriestess_Tongue"
    for p in tongue_obj.data.polygons:
        p.use_smooth = True
    tongue_obj.data.materials.clear()
    tongue_obj.data.materials.append(tongue_mat)
    tongue_obj.data.update()

    return out_teeth[0], out_teeth[1], tongue_obj


def _bake_arkit_52_shape_keys(
    head_obj: bpy.types.Object,
    lash_obj: bpy.types.Object,
    lm: Dict[str, Vector],
) -> None:
    """Bake all 52 ARKit blendshapes on CrimsonPriestess_Head + 6 eyelid keys on Eyelashes."""
    head_obj.shape_key_clear()
    head_obj.shape_key_add(name="Basis", from_mix=False)
    head_obj.data.shape_keys.use_relative = True
    lash_obj.shape_key_clear()
    lash_obj.shape_key_add(name="Basis", from_mix=False)
    lash_obj.data.shape_keys.use_relative = True

    le = lm["left_eye"]
    re = lm["right_eye"]
    mc = lm["mouth"]
    nt = lm["nose_tip"]
    chin = lm["chin"]
    jaw_pivot = Vector((0.0, lm["ear_y"].y + 0.012, lm["ear_y"].z - 0.025))
    brow_z = le.z + 0.021
    mouth_half_w = 0.0215
    neck_freeze_z = lm["bbox_min"].z + 0.008

    def compute_delta(shape: str, p: Vector) -> Vector:
        if p.y > lm["ear_y"].y + 0.01 or p.z < neck_freeze_z:
            return Vector((0.0, 0.0, 0.0))

        d = Vector((0.0, 0.0, 0.0))
        is_left = shape.endswith("Left")
        eye_c = le if is_left else re
        sx = 1.0 if is_left else -1.0

        if shape in ("eyeBlinkLeft", "eyeBlinkRight"):
            w = _gauss((p - eye_c).length, 0.018)
            if p.z >= eye_c.z - 0.002:
                d.z -= 0.0085 * w
            else:
                d.z += 0.0022 * w
        elif shape in ("eyeWideLeft", "eyeWideRight"):
            w = _gauss((p - eye_c).length, 0.018)
            if p.z >= eye_c.z:
                d.z += 0.0055 * w
            else:
                d.z -= 0.0020 * w
        elif shape in ("eyeSquintLeft", "eyeSquintRight"):
            w = _gauss((p - (eye_c + Vector((0.0, 0.0, -0.008)))).length, 0.020)
            d.z += 0.0045 * w
            d.y -= 0.0015 * w
        elif shape.startswith("eyeLook"):
            w = _gauss((p - eye_c).length, 0.017)
            if "Down" in shape:
                d.z -= 0.0035 * w
            elif "Up" in shape:
                d.z += 0.0035 * w
            elif "In" in shape:
                d.x -= sx * 0.0028 * w
            elif "Out" in shape:
                d.x += sx * 0.0028 * w
        elif shape == "jawOpen":
            if p.z < mc.z + 0.003:
                w = (
                    _smoothstep(mc.z + 0.003, mc.z - 0.002, p.z)
                    * _smoothstep(lm["ear_y"].y + 0.005, chin.y + 0.010, p.y)
                    * _smoothstep(0.062, 0.036, abs(p.x))
                    * _smoothstep(neck_freeze_z, neck_freeze_z + 0.014, p.z)
                )
                rel = p - jaw_pivot
                rot = Matrix.Rotation(math.radians(11.0), 3, "X")
                d = ((jaw_pivot + rot @ rel) - p) * w
        elif shape == "jawForward":
            w = _smoothstep(mc.z + 0.005, chin.z, p.z)
            d.y -= 0.008 * w
        elif shape in ("jawLeft", "jawRight"):
            w = _smoothstep(mc.z + 0.005, chin.z, p.z)
            d.x += (0.008 if shape == "jawLeft" else -0.008) * w
        elif shape == "mouthClose":
            w = _gauss((p - mc).length, 0.024)
            d.z += (0.006 if p.z < mc.z else -0.003) * w
        elif shape == "mouthFunnel":
            w = _gauss((p - mc).length, 0.026)
            d.x -= p.x * 0.28 * w
            d.y -= 0.009 * w
        elif shape == "mouthPucker":
            w = _gauss((p - mc).length, 0.025)
            d.x -= p.x * 0.40 * w
            d.y -= 0.011 * w
        elif shape in ("mouthLeft", "mouthRight"):
            w = _gauss((p - mc).length, 0.030)
            d.x += (0.009 if shape == "mouthLeft" else -0.009) * w
        elif shape in ("mouthSmileLeft", "mouthSmileRight"):
            corner = Vector((sx * 0.028, mc.y + 0.008, mc.z - 0.002))
            w = _gauss((p - corner).length, 0.016) * _smoothstep(0.008, 0.020, abs(p.x))
            d.x += sx * 0.0075 * w
            d.z += 0.0135 * w
            d.y += 0.0065 * w
        elif shape in ("mouthFrownLeft", "mouthFrownRight"):
            corner = Vector((sx * mouth_half_w, mc.y, mc.z))
            w = _gauss((p - corner).length, 0.024)
            d.z -= 0.0075 * w
        elif shape in ("mouthDimpleLeft", "mouthDimpleRight"):
            corner = Vector((sx * (mouth_half_w + 0.008), mc.y, mc.z))
            w = _gauss((p - corner).length, 0.020)
            d.x += sx * 0.004 * w
            d.y += 0.005 * w
        elif shape in ("mouthStretchLeft", "mouthStretchRight"):
            corner = Vector((sx * mouth_half_w, mc.y, mc.z))
            w = _gauss((p - corner).length, 0.026)
            d.x += sx * 0.0095 * w
            d.z -= 0.002 * w
        elif shape in ("mouthRollLower", "mouthRollUpper"):
            lip_z = mc.z - 0.005 if "Lower" in shape else mc.z + 0.005
            w = _gauss((p - Vector((0.0, mc.y, lip_z))).length, 0.020)
            d.y += 0.0055 * w
            d.z += (0.003 if "Lower" in shape else -0.003) * w
        elif shape in ("mouthShrugLower", "mouthShrugUpper"):
            lip_z = mc.z - 0.005 if "Lower" in shape else mc.z + 0.005
            w = _gauss((p - Vector((0.0, mc.y, lip_z))).length, 0.022)
            d.z += 0.0055 * w
            d.y -= 0.003 * w
        elif shape in ("mouthPressLeft", "mouthPressRight"):
            corner = Vector((sx * mouth_half_w * 0.7, mc.y, mc.z))
            w = _gauss((p - corner).length, 0.018)
            d.y += 0.0035 * w
            d.z += (0.0025 if p.z < mc.z else -0.0025) * w
        elif shape in ("mouthUpperUpLeft", "mouthUpperUpRight"):
            pt = Vector((sx * 0.014, mc.y, mc.z + 0.006))
            w = _gauss((p - pt).length, 0.018)
            d.z += 0.0065 * w
        elif shape in ("mouthLowerDownLeft", "mouthLowerDownRight"):
            pt = Vector((sx * 0.014, mc.y, mc.z - 0.006))
            w = _gauss((p - pt).length, 0.018)
            d.z -= 0.0095 * w
        elif shape == "browInnerUp":
            w = _gauss((p - Vector((0.0, le.y - 0.01, brow_z))).length, 0.024)
            d.z += 0.0085 * w
        elif shape in ("browDownLeft", "browDownRight"):
            pt = Vector((sx * 0.026, le.y - 0.01, brow_z))
            w = _gauss((p - pt).length, 0.024)
            d.z -= 0.0075 * w
            d.x -= sx * 0.003 * w
        elif shape in ("browOuterUpLeft", "browOuterUpRight"):
            pt = Vector((sx * 0.044, le.y - 0.005, brow_z))
            w = _gauss((p - pt).length, 0.022)
            d.z += 0.0080 * w
        elif shape == "cheekPuff":
            w = max(
                _gauss((p - Vector((0.046, mc.y + 0.016, mc.z + 0.014))).length, 0.028),
                _gauss((p - Vector((-0.046, mc.y + 0.016, mc.z + 0.014))).length, 0.028),
            )
            d.x += (1.0 if p.x >= 0.0 else -1.0) * 0.010 * w
            d.y -= 0.008 * w
        elif shape in ("cheekSquintLeft", "cheekSquintRight"):
            pt = Vector((sx * 0.042, eye_c.y - 0.004, eye_c.z - 0.022))
            w = _gauss((p - pt).length, 0.026)
            d.z += 0.0065 * w
            d.y -= 0.0035 * w
        elif shape in ("noseSneerLeft", "noseSneerRight"):
            pt = Vector((sx * 0.016, nt.y + 0.006, nt.z + 0.004))
            w = _gauss((p - pt).length, 0.018)
            d.z += 0.0055 * w
        elif shape == "tongueOut":
            w = _gauss((p - mc).length, 0.016)
            d.z -= 0.002 * w
        return d

    for shape_name in ARKIT_52:
        sk = head_obj.shape_key_add(name=shape_name, from_mix=False)
        sk.value = 0.0
        for idx, v in enumerate(head_obj.data.vertices):
            sk.data[idx].co = v.co + compute_delta(shape_name, v.co)
    head_obj.active_shape_key_index = 0

    for shape_name in LASH_SYNC_6:
        sk = lash_obj.shape_key_add(name=shape_name, from_mix=False)
        sk.value = 0.0
        for idx, v in enumerate(lash_obj.data.vertices):
            sk.data[idx].co = v.co + compute_delta(shape_name, v.co)
    lash_obj.active_shape_key_index = 0


def _build_armature_and_bind(
    lm: Dict[str, Vector],
    meshes: Dict[str, bpy.types.Object],
) -> bpy.types.Object:
    """Create CrimsonPriestess_Armature (Root -> Neck -> Head -> Jaw / Eye_L / Eye_R) & bind."""
    arm_data = bpy.data.armatures.new("CrimsonPriestess_Armature")
    arm_obj = bpy.data.objects.new("CrimsonPriestess_Armature", arm_data)
    bpy.context.collection.objects.link(arm_obj)
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="EDIT")

    eb = arm_data.edit_bones
    b_root = eb.new("Root")
    b_root.head = Vector((0.0, 0.0, 0.0))
    b_root.tail = Vector((0.0, 0.0, 0.15))

    b_neck = eb.new("Neck")
    b_neck.parent = b_root
    b_neck.head = Vector((0.0, 0.0, 1.35))
    b_neck.tail = Vector((0.0, 0.0, 1.48))

    b_head = eb.new("Head")
    b_head.parent = b_neck
    b_head.head = Vector((0.0, 0.0, 1.48))
    b_head.tail = Vector((0.0, 0.0, 1.68))

    jaw_pivot = Vector((0.0, lm["ear_y"].y + 0.012, lm["ear_y"].z - 0.025))
    b_jaw = eb.new("Jaw")
    b_jaw.parent = b_head
    b_jaw.head = jaw_pivot
    b_jaw.tail = lm["chin"].copy()

    b_eye_l = eb.new("Eye_L")
    b_eye_l.parent = b_head
    b_eye_l.head = lm["left_eye"].copy()
    b_eye_l.tail = lm["left_eye"] + Vector((0.0, -0.03, 0.0))

    b_eye_r = eb.new("Eye_R")
    b_eye_r.parent = b_head
    b_eye_r.head = lm["right_eye"].copy()
    b_eye_r.tail = lm["right_eye"] + Vector((0.0, -0.03, 0.0))

    bpy.ops.object.mode_set(mode="OBJECT")

    bone_assignments: Dict[str, str] = {
        "CrimsonPriestess_Head": "Head",
        "CrimsonPriestess_Hair": "Head",
        "CrimsonPriestess_Eyelashes": "Head",
        "CrimsonPriestess_Teeth_Upper": "Head",
        "CrimsonPriestess_Teeth_Lower": "Jaw",
        "CrimsonPriestess_Tongue": "Jaw",
        "CrimsonPriestess_Eye_L": "Eye_L",
        "CrimsonPriestess_Eye_R": "Eye_R",
        "CrimsonPriestess_Outfit": "Root",
    }

    for mesh_name, bone_name in bone_assignments.items():
        obj = meshes[mesh_name]
        obj.parent = arm_obj
        vg = obj.vertex_groups.get(bone_name)
        if vg is None:
            vg = obj.vertex_groups.new(name=bone_name)
        all_idx = [v.index for v in obj.data.vertices]
        vg.add(all_idx, 1.0, "REPLACE")
        mod = obj.modifiers.new(name="Armature", type="ARMATURE")
        mod.object = arm_obj

    return arm_obj


def _purge_stray_objects() -> int:
    """Keep only CrimsonPriestess_Armature and EXPECTED_9_MESHES; return total tri count."""
    valid_names = set(EXPECTED_9_MESHES) | {"CrimsonPriestess_Armature"}
    for obj in list(bpy.data.objects):
        if obj.name not in valid_names:
            bpy.data.objects.remove(obj, do_unlink=True)
        elif obj.type == "MESH":
            obj.data.name = obj.name
            obj.data.validate(clean_customdata=False)
            obj.data.update()

    present = sorted(o.name for o in bpy.context.scene.objects if o.type == "MESH")
    missing = [n for n in EXPECTED_9_MESHES if n not in present]
    if missing or len(present) != 9:
        raise RuntimeError(f"Expected 9 modular meshes, got {len(present)}: {present} (missing={missing})")

    total_tris = 0
    for name in EXPECTED_9_MESHES:
        mesh = bpy.data.objects[name].data
        mesh.calc_loop_triangles()
        total_tris += len(mesh.loop_triangles)
    return total_tris


def main() -> None:
    clean_scene()
    outfit_obj, hair_obj, ai_nose = _import_and_split_source_outfit_and_hair()
    head_obj, fitted = _create_mpfb_caucasian_head_and_assets(ai_nose)
    orig_head_uvs, is_main_island = _remap_head_uvs_to_2k_atlas(head_obj)
    lm = _measure_head_landmarks(head_obj, fitted["eyes"])
    print(
        f"[crimson_priestess] Landmarks: eyeL={lm['left_eye']}, nose={lm['nose_tip']}, "
        f"mouth={lm['mouth']}, chin={lm['chin']}"
    )

    face_alb, face_nrm, face_orm = _build_seamless_face_textures(
        head_obj, lm, orig_head_uvs, is_main_island, tex_size=2048
    )
    face_mat = _make_pbr_material(
        "M_crimson_priestess_Face",
        albedo_path=face_alb,
        normal_path=face_nrm,
        orm_path=face_orm,
        roughness=0.52,
        sss=0.25,
    )
    head_obj.data.materials.clear()
    head_obj.data.materials.append(face_mat)

    eye_l, eye_r = _build_green_eyes_from_mpfb(fitted["eyes"])
    lash_obj = _build_auburn_eyelashes_from_mpfb(fitted["eyelashes"])
    teeth_up, teeth_lo, tongue_obj = _build_mouth_from_mpfb(fitted["teeth"], fitted["tongue"], lm)

    _bake_arkit_52_shape_keys(head_obj, lash_obj, lm)

    meshes = {
        "CrimsonPriestess_Head": head_obj,
        "CrimsonPriestess_Eye_L": eye_l,
        "CrimsonPriestess_Eye_R": eye_r,
        "CrimsonPriestess_Eyelashes": lash_obj,
        "CrimsonPriestess_Teeth_Upper": teeth_up,
        "CrimsonPriestess_Teeth_Lower": teeth_lo,
        "CrimsonPriestess_Tongue": tongue_obj,
        "CrimsonPriestess_Hair": hair_obj,
        "CrimsonPriestess_Outfit": outfit_obj,
    }
    _build_armature_and_bind(lm, meshes)
    total_tris = _purge_stray_objects()

    export_godot_glb(str(TARGET_GLB), apply_modifiers=False)
    print(f"[crimson_priestess] Exported 9-mesh rigged GLB ({total_tris} tris) -> {TARGET_GLB}")

    manifest_path = MODEL_DIR / "asset_manifest.json"
    if manifest_path.exists():
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        manifest["tri_count"] = total_tris
        manifest["rigged"] = True
        manifest["arkit_blendshapes"] = len(ARKIT_52)
        manifest["eyelash_blendshapes"] = len(LASH_SYNC_6)
        manifest["meshes"] = list(EXPECTED_9_MESHES)
        manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
