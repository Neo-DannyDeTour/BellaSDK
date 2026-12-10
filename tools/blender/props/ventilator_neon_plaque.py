"""Headless Blender generator for Pic 4 Ventilator Neon Plaque (`ventilator_neon_plaque`).

Exports to `assets/models/ventilator_neon_plaque/`:
- `ventilator_neon_plaque.glb` (rounded oblong 0.72x0.34x0.16m dark-steel lightbox atop 0.90m conduit pipe + recessed `SignFace` mesh)
- `ventilator_plaque_on.png` (1024x512 glowing bright green `VENTILATOR ON`)
- `ventilator_plaque_off.png` (1024x512 crimson red `VENTILATOR OFF`)
- `mat_plaque_on.tres` and `mat_plaque_off.tres`
- `asset_manifest.json`

Usage:
    /snap/bin/blender --background --python tools/blender/props/ventilator_neon_plaque.py
"""

from __future__ import annotations

import json
import math
import subprocess
import sys
from pathlib import Path

if "--textures-only" in sys.argv:
    from PIL import Image, ImageDraw, ImageFilter, ImageFont
else:
    import bmesh
    import bpy
    from mathutils import Euler, Matrix, Vector

    BLENDER_TOOLS_DIR: Path = Path(__file__).resolve().parents[1]
    if str(BLENDER_TOOLS_DIR) not in sys.path:
        sys.path.insert(0, str(BLENDER_TOOLS_DIR))

    from common.exporter import clean_scene, export_godot_glb  # noqa: E402
    from common.garage_pbr import apply_metric_box_uv, bevel_sharp_edges, load_project_pbr  # noqa: E402
    from common.materials import create_pbr_material  # noqa: E402

REPO_ROOT: Path = Path(__file__).resolve().parents[3]
OUT_DIR: Path = REPO_ROOT / "assets" / "models" / "ventilator_neon_plaque"

PIPE_H: float = 0.90
BOX_W: float = 0.72
BOX_H: float = 0.34
BOX_D: float = 0.16
BEZEL_W: float = 0.020
RECESS_D: float = 0.018


def _find_bold_font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    candidates = (
        "/usr/share/fonts/fonts-go/Go-Bold.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
        str(REPO_ROOT / "assets/fonts/StalinistOne-Regular.ttf"),
    )
    for path in candidates:
        if Path(path).is_file():
            return ImageFont.truetype(path, size=size)
    return ImageFont.load_default()


def _generate_plaque_textures(out_dir: Path) -> tuple[Path, Path]:
    """Generate crisp 1024x512 RGBA emissive textures for ON (green) and OFF (red)."""
    out_dir.mkdir(parents=True, exist_ok=True)
    hi_w, hi_h = 2048, 1024
    out_w, out_h = 1024, 512

    specs = (
        (
            "ventilator_plaque_on.png",
            "VENTILATOR",
            "ON",
            (6, 24, 10, 255),        # dark emerald acrylic backdrop
            (24, 180, 68, 255),     # inner rim glow
            (40, 255, 95, 255),     # neon green halo
            (205, 255, 215, 255),   # hot core text
        ),
        (
            "ventilator_plaque_off.png",
            "VENTILATOR",
            "OFF",
            (28, 6, 6, 255),        # dark crimson acrylic backdrop
            (165, 24, 18, 255),     # crimson rim
            (240, 48, 36, 255),     # red neon halo
            (255, 195, 185, 255),   # crisp legible red core
        ),
    )

    paths: list[Path] = []
    font_top = _find_bold_font(205)
    font_bot = _find_bold_font(250)

    for fname, line1, line2, bg_col, rim_col, glow_col, core_col in specs:
        base = Image.new("RGBA", (hi_w, hi_h), bg_col)
        glow_layer = Image.new("RGBA", (hi_w, hi_h), (0, 0, 0, 0))
        gdraw = ImageDraw.Draw(glow_layer)

        # Subtle vertical industrial diffuser ribs
        bdraw = ImageDraw.Draw(base)
        for sx in range(0, hi_w, 16):
            shade = (
                max(0, bg_col[0] - 4),
                max(0, bg_col[1] - 4),
                max(0, bg_col[2] - 4),
                255,
            )
            bdraw.line([(sx, 0), (sx, hi_h)], fill=shade, width=3)

        # Rounded stadium pill inner neon border
        pad = 58
        gdraw.rounded_rectangle(
            [pad, pad, hi_w - pad, hi_h - pad],
            radius=(hi_h - 2 * pad) // 2,
            outline=rim_col,
            width=18,
        )

        # Center text blocks
        bb1 = gdraw.textbbox((0, 0), line1, font=font_top)
        w1, h1 = bb1[2] - bb1[0], bb1[3] - bb1[1]
        bb2 = gdraw.textbbox((0, 0), line2, font=font_bot)
        w2, h2 = bb2[2] - bb2[0], bb2[3] - bb2[1]

        x1 = (hi_w - w1) // 2 - bb1[0]
        y1 = hi_h // 2 - h1 - 45 - bb1[1]
        x2 = (hi_w - w2) // 2 - bb2[0]
        y2 = hi_h // 2 + 25 - bb2[1]

        gdraw.text((x1, y1), line1, font=font_top, fill=glow_col)
        gdraw.text((x2, y2), line2, font=font_bot, fill=glow_col)

        blurred_wide = glow_layer.filter(ImageFilter.GaussianBlur(radius=34))
        blurred_tight = glow_layer.filter(ImageFilter.GaussianBlur(radius=10))

        comp = Image.alpha_composite(base, blurred_wide)
        comp = Image.alpha_composite(comp, blurred_tight)

        cdraw = ImageDraw.Draw(comp)
        cdraw.rounded_rectangle(
            [pad, pad, hi_w - pad, hi_h - pad],
            radius=(hi_h - 2 * pad) // 2,
            outline=glow_col,
            width=6,
        )
        cdraw.text((x1, y1), line1, font=font_top, fill=core_col)
        cdraw.text((x2, y2), line2, font=font_bot, fill=core_col)

        final_img = comp.resize((out_w, out_h), Image.Resampling.LANCZOS)
        out_path = out_dir / fname
        final_img.save(out_path, format="PNG")
        paths.append(out_path)

    return paths[0], paths[1]


def _write_plaque_materials(out_dir: Path) -> None:
    """Save Godot 4 StandardMaterial3D `.tres` files for ON and OFF plaque states."""
    mat_on = """[gd_resource type="StandardMaterial3D" load_steps=2 format=3]

[ext_resource type="Texture2D" path="res://assets/models/ventilator_neon_plaque/ventilator_plaque_on.png" id="1_tex"]

[resource]
resource_name = "mat_plaque_on"
albedo_texture = ExtResource("1_tex")
roughness = 0.24
emission_enabled = true
emission = Color(0.18, 1, 0.35, 1)
emission_energy_multiplier = 2.6
emission_operator = 1
emission_texture = ExtResource("1_tex")
"""
    mat_off = """[gd_resource type="StandardMaterial3D" load_steps=2 format=3]

[ext_resource type="Texture2D" path="res://assets/models/ventilator_neon_plaque/ventilator_plaque_off.png" id="1_tex"]

[resource]
resource_name = "mat_plaque_off"
albedo_texture = ExtResource("1_tex")
roughness = 0.35
emission_enabled = true
emission = Color(1, 0.18, 0.14, 1)
emission_energy_multiplier = 1.4
emission_operator = 1
emission_texture = ExtResource("1_tex")
"""
    (out_dir / "mat_plaque_on.tres").write_text(mat_on, encoding="utf-8")
    (out_dir / "mat_plaque_off.tres").write_text(mat_off, encoding="utf-8")


def _stadium_points(width: float, height: float, arc_segs: int = 16) -> list[tuple[float, float]]:
    """Return CCW 2D (X, Z) points for a rounded oblong / stadium silhouette centered at (0, 0)."""
    r = height * 0.5
    straight_half = max(0.0, width * 0.5 - r)
    pts: list[tuple[float, float]] = []
    # Right semicircle (-90 deg -> +90 deg)
    for i in range(arc_segs + 1):
        a = -math.pi * 0.5 + math.pi * (i / float(arc_segs))
        pts.append((straight_half + r * math.cos(a), r * math.sin(a)))
    # Left semicircle (+90 deg -> +270 deg)
    for i in range(arc_segs + 1):
        a = math.pi * 0.5 + math.pi * (i / float(arc_segs))
        pts.append((-straight_half + r * math.cos(a), r * math.sin(a)))
    return pts


def _extrude_ring_shell(
    bm: bmesh.types.BMesh,
    outer_pts: list[tuple[float, float]],
    inner_pts: list[tuple[float, float]],
    y_front: float,
    y_back: float,
    y_recess: float,
    z_offset: float,
    mat_idx: int,
) -> None:
    """Build dark-steel stadium housing with recessed front bezel and solid backplate."""
    n = len(outer_pts)
    of_verts = [bm.verts.new((x, y_front, z + z_offset)) for x, z in outer_pts]
    ob_verts = [bm.verts.new((x, y_back, z + z_offset)) for x, z in outer_pts]
    if_verts = [bm.verts.new((x, y_front, z + z_offset)) for x, z in inner_pts]
    ir_verts = [bm.verts.new((x, y_recess, z + z_offset)) for x, z in inner_pts]

    faces: list[bmesh.types.BMFace] = []
    # Solid rear cap
    faces.append(bm.faces.new(ob_verts))
    # Inner recessed back backing behind SignFace (shifted 4mm behind y_recess to avoid coplanar overlap)
    backing_verts = [bm.verts.new((x, y_recess + 0.004, z + z_offset)) for x, z in inner_pts]
    faces.append(bm.faces.new(list(reversed(backing_verts))))

    for i in range(n):
        j = (i + 1) % n
        # Outer rim wall
        faces.append(bm.faces.new((of_verts[i], ob_verts[i], ob_verts[j], of_verts[j])))
        # Front bezel lip
        faces.append(bm.faces.new((of_verts[i], of_verts[j], if_verts[j], if_verts[i])))
        # Inner bezel recess cheek
        faces.append(bm.faces.new((if_verts[i], if_verts[j], ir_verts[j], ir_verts[i])))

    for f in faces:
        f.material_index = mat_idx


def _add_box(
    bm: bmesh.types.BMesh,
    center: tuple[float, float, float],
    size: tuple[float, float, float],
    mat_idx: int,
    rot_euler: tuple[float, float, float] = (0.0, 0.0, 0.0),
) -> None:
    xform = (
        Matrix.Translation(Vector(center))
        @ Euler(rot_euler, "XYZ").to_matrix().to_4x4()
        @ Matrix.Diagonal((size[0], size[1], size[2], 1.0))
    )
    res = bmesh.ops.create_cube(bm, size=1.0, matrix=xform)
    vset = set(res["verts"])
    for f in bm.faces:
        if all(v in vset for v in f.verts):
            f.material_index = mat_idx


def _add_cyl(
    bm: bmesh.types.BMesh,
    p0: tuple[float, float, float],
    p1: tuple[float, float, float],
    r: float,
    segments: int = 14,
    mat_idx: int = 0,
) -> None:
    v0, v1 = Vector(p0), Vector(p1)
    delta = v1 - v0
    mid = (v0 + v1) * 0.5
    quat = Vector((0.0, 0.0, 1.0)).rotation_difference(delta.normalized())
    xform = Matrix.Translation(mid) @ quat.to_matrix().to_4x4()
    res = bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segments,
        radius1=r,
        radius2=r,
        depth=delta.length,
        matrix=xform,
    )
    vset = set(res["verts"])
    for f in bm.faces:
        if all(v in vset for v in f.verts):
            f.material_index = mat_idx


def _ensure_textures_via_python(out_dir: Path) -> tuple[Path, Path]:
    """Generate plaque textures using system python3 (which provides Pillow)."""
    subprocess.run(["/usr/bin/python3", str(Path(__file__).resolve()), "--textures-only"], check=True)
    return out_dir / "ventilator_plaque_on.png", out_dir / "ventilator_plaque_off.png"


def build_ventilator_neon_plaque() -> dict[str, object]:
    """Build and export ventilator_neon_plaque.glb, textures, .tres, and asset_manifest.json."""
    clean_scene()
    on_png, _ = _ensure_textures_via_python(OUT_DIR)
    _write_plaque_materials(OUT_DIR)

    m_housing = load_project_pbr(
        "molded_charcoal_plastic",
        mat_name="M_PlaqueDarkSteel",
        metallic_fallback=0.72,
        roughness_fallback=0.52,
        normal_strength=0.22,
        base_tint=(0.45, 0.48, 0.50, 1.0),
    )
    m_pipe = load_project_pbr(
        "rusted_steel",
        mat_name="M_PlaqueConduit",
        metallic_fallback=0.78,
        roughness_fallback=0.58,
        normal_strength=0.22,
    )
    m_sign = create_pbr_material(
        name="M_SignFaceOn",
        base_color=(1.0, 1.0, 1.0, 1.0),
        metallic=0.0,
        roughness=0.24,
        emission_color=(0.18, 1.0, 0.35, 1.0),
        emission_strength=2.6,
        base_color_image=bpy.data.images.load(str(on_png), check_existing=True),
    )
    if m_sign.use_nodes:
        bsdf = m_sign.node_tree.nodes.get("Principled BSDF")
        tex_n = next((n for n in m_sign.node_tree.nodes if n.type == "TEX_IMAGE"), None)
        if bsdf and tex_n and "Emission Color" in bsdf.inputs:
            m_sign.node_tree.links.new(tex_n.outputs["Color"], bsdf.inputs["Emission Color"])

    # 1. Housing + 0.90m vertical conduit pipe
    bm = bmesh.new()
    box_cz = PIPE_H + BOX_H * 0.5  # 1.07m
    y_front = -BOX_D * 0.5         # -0.08m
    y_back = BOX_D * 0.5           # +0.08m
    y_recess = y_front + RECESS_D  # -0.062m

    outer_pts = _stadium_points(BOX_W, BOX_H, arc_segs=14)
    inner_pts = _stadium_points(BOX_W - 2.0 * BEZEL_W, BOX_H - 2.0 * BEZEL_W, arc_segs=14)
    _extrude_ring_shell(bm, outer_pts, inner_pts, y_front, y_back, y_recess, box_cz, mat_idx=0)

    # Perimeter mounting ears/lugs welded cleanly into the stadium housing rim (zero floating parts)
    for sx, sz, ang in ((-1.0, 1.0, 32.0), (1.0, 1.0, -32.0), (-1.0, -1.0, -32.0), (1.0, -1.0, 32.0)):
        ex = sx * (BOX_W * 0.5 - 0.085)
        ez = box_cz + sz * (BOX_H * 0.5 - 0.010)
        _add_box(bm, (ex, 0.02, ez), (0.044, 0.032, 0.068), mat_idx=1, rot_euler=(0.0, math.radians(ang), 0.0))

    # 0.90m vertical steel conduit pipe + bottom & top hex/collar couplings
    _add_cyl(bm, (0.0, 0.0, 0.0), (0.0, 0.0, PIPE_H + 0.01), r=0.022, segments=12, mat_idx=1)
    _add_cyl(bm, (0.0, 0.0, 0.0), (0.0, 0.0, 0.032), r=0.042, segments=12, mat_idx=1)
    _add_cyl(bm, (0.0, 0.0, PIPE_H - 0.035), (0.0, 0.0, PIPE_H + 0.015), r=0.034, segments=8, mat_idx=1)

    bevel_sharp_edges(bm, offset=0.0025, angle_deg=35.0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = False
    for e in bm.edges:
        if len(e.link_faces) == 2 and e.calc_face_angle(0.0) <= math.radians(38.0):
            e.smooth = True

    housing_mesh = bpy.data.meshes.new("PlaqueHousing")
    bm.to_mesh(housing_mesh)
    bm.free()
    housing_mesh.materials.append(m_housing)
    housing_mesh.materials.append(m_pipe)

    housing_obj = bpy.data.objects.new("PlaqueHousing", housing_mesh)
    bpy.context.scene.collection.objects.link(housing_obj)
    apply_metric_box_uv(housing_obj, tiles_per_m=1.2)

    # 2. Dedicated `SignFace` mesh slot (recessed stadium panel facing -Y -> Godot +Z)
    sbm = bmesh.new()
    sign_w = BOX_W - 2.0 * BEZEL_W - 0.004
    sign_h = BOX_H - 2.0 * BEZEL_W - 0.004
    sign_pts = _stadium_points(sign_w, sign_h, arc_segs=14)
    # Build face in reverse order so normal points -Y (front in Blender -> +Z in Godot)
    s_verts = [sbm.verts.new((x, y_recess + 0.001, z + box_cz)) for x, z in reversed(sign_pts)]
    s_face = sbm.faces.new(s_verts)
    s_face.material_index = 0
    bmesh.ops.triangulate(sbm, faces=[s_face])

    uv_layer = sbm.loops.layers.uv.verify()
    x_min, x_max = -sign_w * 0.5, sign_w * 0.5
    z_min, z_max = box_cz - sign_h * 0.5, box_cz + sign_h * 0.5
    for f in sbm.faces:
        for loop in f.loops:
            co = loop.vert.co
            u = (co.x - x_min) / (x_max - x_min)
            v = (co.z - z_min) / (z_max - z_min)
            loop[uv_layer].uv = (u, v)

    bmesh.ops.recalc_face_normals(sbm, faces=sbm.faces)
    # Ensure normal faces -Y
    for f in sbm.faces:
        if f.normal.y > 0.0:
            f.normal_flip()

    sign_mesh = bpy.data.meshes.new("SignFace")
    sbm.to_mesh(sign_mesh)
    sbm.free()
    sign_mesh.materials.append(m_sign)

    sign_obj = bpy.data.objects.new("SignFace", sign_mesh)
    bpy.context.scene.collection.objects.link(sign_obj)

    tri_count = sum(
        sum(max(0, len(p.vertices) - 2) for p in obj.data.polygons)
        for obj in (housing_obj, sign_obj)
    )
    all_pts = [
        v.co
        for obj in (housing_obj, sign_obj)
        for v in obj.data.vertices
    ]
    xs = [p.x for p in all_pts]
    ys = [p.y for p in all_pts]
    zs = [p.z for p in all_pts]
    dims_godot = [
        round(max(xs) - min(xs), 4),
        round(max(zs) - min(zs), 4),
        round(max(ys) - min(ys), 4),
    ]

    glb_path = OUT_DIR / "ventilator_neon_plaque.glb"
    export_godot_glb(glb_path, export_animations=False, only_selected=False)

    manifest = {
        "name": "ventilator_neon_plaque",
        "glb": "assets/models/ventilator_neon_plaque/ventilator_neon_plaque.glb",
        "tri_count": tri_count,
        "uv_layers": 1,
        "dimensions_m": dims_godot,
        "collision_hint": "box_primitives",
    }
    (OUT_DIR / "asset_manifest.json").write_text(
        json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    print(f"[ventilator_neon_plaque] tris={tri_count}, dims_m={dims_godot}, exported={glb_path}")
    return manifest


if __name__ == "__main__":
    if "--textures-only" in sys.argv:
        _generate_plaque_textures(OUT_DIR)
    else:
        build_ventilator_neon_plaque()
