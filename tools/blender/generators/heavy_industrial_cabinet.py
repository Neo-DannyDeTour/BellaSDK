"""Headless Blender generator for Heavy Industrial Transformer/Machinery Cabinet.

Exports to assets/models/heavy_industrial_cabinet/:
- `heavy_industrial_cabinet.glb`: 1.80m (X) x 1.60m (Y in Godot / Z in Blender) x 1.80m (Z in Godot / Y in Blender)
  Centered at (0, 0, 0) to match BoxShape3D(1.8, 1.6, 1.8) and bottom markers at y = -0.8m.
  Features steel caster frame (-0.66..-0.60) + 4 heavy industrial swivel caster wheels touching z = -0.80m
  and recessed beveled `<-- PUSH -->` warning sign plates on all 4 vertical sides.
- `push_warning_decal.png` (512x512 crisp safety-yellow warning triangle + pushing hand + `<-- PUSH -->`)
- `asset_manifest.json`
"""

from __future__ import annotations

import json
import math
import os
import subprocess
import sys
from pathlib import Path

if "--textures-only" in sys.argv:
    from PIL import Image, ImageDraw, ImageFont
else:
    import bmesh
    import bpy
    from mathutils import Matrix, Vector

    _BLENDER_DIR: str = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    if _BLENDER_DIR not in sys.path:
        sys.path.insert(0, _BLENDER_DIR)

    from common.garage_pbr import apply_metric_box_uv, bevel_sharp_edges, load_project_pbr  # noqa: E402
    from common.materials import create_pbr_material  # noqa: E402

REPO_ROOT: str = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
OUT_DIR: str = os.path.join(REPO_ROOT, "assets", "models", "heavy_industrial_cabinet")

W: float = 1.80
D: float = 1.80
H: float = 1.60
GAP: float = 0.003

MAT_BODY: int = 0
MAT_FRAME: int = 1
MAT_RUBBER: int = 2
MAT_DECAL: int = 3


def _find_bold_font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    candidates = (
        "/usr/share/fonts/fonts-go/Go-Bold.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
    )
    for p in candidates:
        if Path(p).is_file():
            return ImageFont.truetype(p, size=size)
    return ImageFont.load_default()


def _generate_push_warning_decal(out_path: Path) -> None:
    """Generate crisp 512x512 safety-yellow warning triangle + pushing hand + <-- PUSH --> arrows."""
    out_path.parent.mkdir(parents=True, exist_ok=True)
    S = 1024
    yellow = (232, 184, 16, 255)
    black = (18, 18, 18, 255)
    dark_yellow = (196, 148, 10, 255)

    img = Image.new("RGBA", (S, S), yellow)
    draw = ImageDraw.Draw(img)

    # Outer industrial black border + subtle corner rivets
    border = 32
    draw.rectangle([border, border, S - border, S - border], outline=black, width=28)
    for rx in (border + 44, S - border - 44):
        for ry in (border + 44, S - border - 44):
            draw.ellipse([rx - 14, ry - 14, rx + 14, ry + 14], fill=black)

    # Large bold black warning triangle centered in upper 62%
    tri_top = (S // 2, 115)
    tri_bl = (190, 620)
    tri_br = (S - 190, 620)
    draw.polygon([tri_top, tri_br, tri_bl], fill=black)
    # Inner safety-yellow triangle cutout
    in_top = (S // 2, 188)
    in_bl = (262, 574)
    in_br = (S - 262, 574)
    draw.polygon([in_top, in_br, in_bl], fill=yellow)

    # Black pushing-hand pictogram + crate block inside triangle
    # Small crate silhouette on right inside triangle
    draw.rectangle([575, 420, 675, 545], fill=black)
    draw.line([(575, 420), (675, 545)], fill=dark_yellow, width=6)
    # Stylized pushing person/arm+palm silhouette from left pushing crate
    # Palm & forearm pushing against crate
    draw.rectangle([420, 445, 565, 480], fill=black)
    draw.rectangle([540, 418, 568, 495], fill=black)
    # Torso leaning forward
    draw.polygon([(355, 545), (410, 435), (455, 455), (405, 545)], fill=black)
    # Head
    draw.ellipse([402, 368, 456, 422], fill=black)
    # Legs braced back
    draw.polygon([(345, 545), (378, 545), (332, 566), (305, 566)], fill=black)

    # Bold black banner bar + <-- PUSH --> text & directional arrows in lower band
    draw.rectangle([86, 672, S - 86, 898], fill=black)

    font_push = _find_bold_font(126)
    txt = "PUSH"
    tb = draw.textbbox((0, 0), txt, font=font_push)
    tw, th = tb[2] - tb[0], tb[3] - tb[1]
    tx = (S - tw) // 2 - tb[0]
    ty = 785 - th // 2 - tb[1]
    draw.text((tx, ty), txt, font=font_push, fill=yellow)

    # Left arrow (<--)
    draw.polygon([(125, 785), (205, 725), (205, 760), (285, 760), (285, 810), (205, 810), (205, 845)], fill=yellow)
    # Right arrow (-->)
    draw.polygon([(S - 125, 785), (S - 205, 725), (S - 205, 760), (S - 285, 760), (S - 285, 810), (S - 205, 810), (S - 205, 845)], fill=yellow)

    final_img = img.resize((512, 512), Image.Resampling.LANCZOS)
    final_img.save(out_path, format="PNG")


def clear_scene() -> None:
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for col in (bpy.data.meshes, bpy.data.materials, bpy.data.images):
        for blk in list(col):
            if blk.users == 0:
                col.remove(blk)


def add_box(
    bm: bmesh.types.BMesh,
    p0: tuple[float, float, float],
    p1: tuple[float, float, float],
    mat_idx: int = MAT_BODY,
) -> list[bmesh.types.BMFace]:
    x0, y0, z0 = p0
    x1, y1, z1 = p1
    cx, cy, cz = (x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5
    sx, sy, sz = abs(x1 - x0), abs(y1 - y0), abs(z1 - z0)
    if sx < 1e-4 or sy < 1e-4 or sz < 1e-4:
        return []
    m = Matrix.Translation((cx, cy, cz)) @ Matrix.Diagonal((sx, sy, sz, 1.0))
    res = bmesh.ops.create_cube(bm, size=1.0, matrix=m)
    vset = set(res["verts"])
    faces: list[bmesh.types.BMFace] = []
    for f in bm.faces:
        if all(v in vset for v in f.verts):
            f.material_index = mat_idx
            faces.append(f)
    return faces


def add_cyl(
    bm: bmesh.types.BMesh,
    p0: tuple[float, float, float],
    p1: tuple[float, float, float],
    radius: float,
    segments: int = 12,
    mat_idx: int = MAT_FRAME,
) -> None:
    v0, v1 = Vector(p0), Vector(p1)
    delta = v1 - v0
    if delta.length < 1e-5:
        return
    mid = (v0 + v1) * 0.5
    quat = Vector((0.0, 0.0, 1.0)).rotation_difference(delta.normalized())
    xform = Matrix.Translation(mid) @ quat.to_matrix().to_4x4()
    res = bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segments,
        radius1=radius,
        radius2=radius,
        depth=delta.length,
        matrix=xform,
    )
    vset = set(res["verts"])
    for f in bm.faces:
        if all(v in vset for v in f.verts):
            f.material_index = mat_idx


def _add_swivel_caster(bm: bmesh.types.BMesh, cx: float, cy: float, frame_bot: float) -> None:
    """Add heavy industrial swivel caster at (cx, cy) with wheel bottom touching exact z = -0.80m."""
    # 1. Top mounting plate (frame_bot = -0.66 down to -0.674) + 4 bolts
    plate_bot = frame_bot - 0.014
    add_box(bm, (cx - 0.075, cy - 0.075, plate_bot), (cx + 0.075, cy + 0.075, frame_bot), MAT_FRAME)
    for bx in (-0.052, 0.052):
        for by in (-0.052, 0.052):
            add_box(
                bm,
                (cx + bx - 0.008, cy + by - 0.008, plate_bot - 0.006),
                (cx + bx + 0.008, cy + by + 0.008, plate_bot),
                MAT_FRAME,
            )

    # 2. Swivel bearing collar
    collar_bot = plate_bot - 0.018
    add_cyl(bm, (cx, cy, collar_bot), (cx, cy, plate_bot), radius=0.048, segments=12, mat_idx=MAT_FRAME)

    # 3. Swivel fork yoke descending to axle at z = -0.745 (wheel radius = 0.055 -> bottom = -0.800m)
    axle_z = -0.745
    wheel_r = 0.055
    wheel_half_w = 0.026
    trail_y = cy + (0.014 if cy > 0 else -0.014)
    # Fork top crown
    add_box(bm, (cx - 0.042, min(cy, trail_y) - 0.024, collar_bot - 0.014), (cx + 0.042, max(cy, trail_y) + 0.024, collar_bot), MAT_FRAME)
    # Two vertical fork legs straddling wheel
    for sx in (-1.0, 1.0):
        fx0 = cx + sx * (wheel_half_w + 0.004) - (0.010 if sx < 0 else 0.0)
        fx1 = fx0 + 0.010
        add_box(bm, (fx0, trail_y - 0.024, axle_z - 0.012), (fx1, trail_y + 0.024, collar_bot - 0.014), MAT_FRAME)

    # 4. Heavy rubber tire wheel (radius 0.055 around X axis at z = -0.745 -> exact bottom -0.800m)
    add_cyl(
        bm,
        (cx - wheel_half_w, trail_y, axle_z),
        (cx + wheel_half_w, trail_y, axle_z),
        radius=wheel_r,
        segments=16,
        mat_idx=MAT_RUBBER,
    )
    # Steel inner rim & axle bolt
    add_cyl(
        bm,
        (cx - wheel_half_w - 0.002, trail_y, axle_z),
        (cx + wheel_half_w + 0.002, trail_y, axle_z),
        radius=0.028,
        segments=12,
        mat_idx=MAT_FRAME,
    )
    add_cyl(
        bm,
        (cx - wheel_half_w - 0.018, trail_y, axle_z),
        (cx + wheel_half_w + 0.018, trail_y, axle_z),
        radius=0.010,
        segments=8,
        mat_idx=MAT_FRAME,
    )


def _add_warning_plate(
    bm: bmesh.types.BMesh,
    side: str,
    skin_coord: float,
    u_center: float,
    z_center: float,
    plate_size: float = 0.28,
) -> None:
    """Add a recessed beveled steel bezel + 3mm proud decal quad with exact [0..1] UVs."""
    half = plate_size * 0.5
    bezel_half = half + 0.016
    bezel_thick = 0.004
    decal_offset = 0.003

    if side in ("-Y", "+Y"):
        sy = -1.0 if side == "-Y" else 1.0
        y0 = skin_coord + sy * GAP
        y1 = y0 + sy * bezel_thick
        add_box(bm, (u_center - bezel_half, min(y0, y1), z_center - bezel_half), (u_center + bezel_half, max(y0, y1), z_center + bezel_half), MAT_FRAME)
        dy = y1 + sy * decal_offset
        if side == "-Y":
            pts = [
                (u_center - half, dy, z_center - half),
                (u_center + half, dy, z_center - half),
                (u_center + half, dy, z_center + half),
                (u_center - half, dy, z_center + half),
            ]
        else:
            pts = [
                (u_center + half, dy, z_center - half),
                (u_center - half, dy, z_center - half),
                (u_center - half, dy, z_center + half),
                (u_center + half, dy, z_center + half),
            ]
    else:
        sx = -1.0 if side == "-X" else 1.0
        x0 = skin_coord + sx * GAP
        x1 = x0 + sx * bezel_thick
        add_box(bm, (min(x0, x1), u_center - bezel_half, z_center - bezel_half), (max(x0, x1), u_center + bezel_half, z_center + bezel_half), MAT_FRAME)
        dx = x1 + sx * decal_offset
        if side == "-X":
            pts = [
                (dx, u_center + half, z_center - half),
                (dx, u_center - half, z_center - half),
                (dx, u_center - half, z_center + half),
                (dx, u_center + half, z_center + half),
            ]
        else:
            pts = [
                (dx, u_center - half, z_center - half),
                (dx, u_center + half, z_center - half),
                (dx, u_center + half, z_center + half),
                (dx, u_center - half, z_center + half),
            ]

    uv = bm.loops.layers.uv.verify()
    verts = [bm.verts.new(p) for p in pts]
    face = bm.faces.new(verts)
    face.material_index = MAT_DECAL
    uv_coords = ((0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0))
    for loop, uv_pt in zip(face.loops, uv_coords):
        loop[uv].uv = uv_pt


def _apply_body_metric_uv_preserving_decals(obj: bpy.types.Object, tiles_per_m: float = 0.8) -> None:
    """Apply metric box UVs to body/frame/rubber faces while keeping exact [0..1] decal UVs."""
    mesh = obj.data
    bm = bmesh.new()
    bm.from_mesh(mesh)
    uv = bm.loops.layers.uv.verify()
    for f in bm.faces:
        if f.material_index == MAT_DECAL:
            continue
        n = f.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in f.loops:
            co = loop.vert.co * tiles_per_m
            if az >= ax and az >= ay:
                loop[uv].uv = (co.x, co.y)
            elif ay >= ax and ay >= az:
                loop[uv].uv = (co.x, co.z)
            else:
                loop[uv].uv = (co.y, co.z)
    bm.to_mesh(mesh)
    bm.free()


def build_cabinet() -> None:
    clear_scene()
    decal_path = Path(OUT_DIR) / "push_warning_decal.png"
    subprocess.run(["/usr/bin/python3", str(Path(__file__).resolve()), "--textures-only"], check=True)

    m_body = load_project_pbr(
        "painted_industrial_metal",
        "M_Cabinet_Body",
        metallic_fallback=0.45,
        roughness_fallback=0.68,
        normal_strength=0.20,
    )
    m_frame = load_project_pbr(
        "rusted_steel",
        "M_Cabinet_Frame",
        metallic_fallback=0.75,
        roughness_fallback=0.78,
        normal_strength=0.20,
    )
    m_rubber = load_project_pbr(
        "rubber_garage_mat",
        "M_Cabinet_Caster_Rubber",
        metallic_fallback=0.0,
        roughness_fallback=0.88,
        normal_strength=0.20,
    )
    m_decal = create_pbr_material(
        name="M_Cabinet_Push_Warning",
        base_color=(1.0, 1.0, 1.0, 1.0),
        metallic=0.1,
        roughness=0.45,
        base_color_image=bpy.data.images.load(str(decal_path), check_existing=True),
    )

    bm = bmesh.new()
    hw, hd, hh = W * 0.5, D * 0.5, H * 0.5

    # 1. Steel caster frame (-0.66 .. -0.60) + 4 heavy industrial swivel caster wheels touching z = -0.80m
    frame_bot = -0.66
    frame_top = -0.60
    add_box(bm, (-hw + 0.04, -hd + 0.04, frame_bot), (-hw + 0.28, hd - 0.04, frame_top), MAT_FRAME)
    add_box(bm, (hw - 0.28, -hd + 0.04, frame_bot), (hw - 0.04, hd - 0.04, frame_top), MAT_FRAME)
    add_box(bm, (-hw + 0.28 + GAP, -hd + 0.04, frame_bot), (hw - 0.28 - GAP, -hd + 0.24, frame_top), MAT_FRAME)
    add_box(bm, (-hw + 0.28 + GAP, hd - 0.24, frame_bot), (hw - 0.28 - GAP, hd - 0.04, frame_top), MAT_FRAME)

    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            _add_swivel_caster(bm, sx * 0.68, sy * 0.68, frame_bot)

    # 2. Main recessed cabinet core (z = -0.597 to +0.64)
    core_bot = frame_top + GAP
    core_top = hh - 0.16
    core_hw = hw - 0.055
    core_hd = hd - 0.055
    add_box(bm, (-core_hw, -core_hd, core_bot), (core_hw, core_hd, core_top), MAT_BODY)

    # 3. Steel angle-iron corner posts + top/bottom/mid perimeter straps
    post_w = 0.075
    strap_top = core_top + 0.055
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            px0 = sx * hw - (post_w if sx > 0 else 0.0)
            px1 = sx * hw + (0.0 if sx > 0 else post_w)
            py0 = sy * hd - (post_w if sy > 0 else 0.0)
            py1 = sy * hd + (0.0 if sy > 0 else post_w)
            add_box(bm, (min(px0, px1), min(py0, py1), core_bot), (max(px0, px1), max(py0, py1), strap_top), MAT_FRAME)

    rx0, rx1 = -hw + post_w + GAP, hw - post_w - GAP
    ry0, ry1 = -hd + post_w + GAP, hd - post_w - GAP
    band_t = 0.048
    for zb, zt in ((core_bot, core_bot + 0.065), (-0.06, 0.01), (core_top - 0.01, strap_top)):
        add_box(bm, (rx0, -hd, zb), (rx1, -hd + band_t, zt), MAT_FRAME)
        add_box(bm, (rx0, hd - band_t, zb), (rx1, hd, zt), MAT_FRAME)
        add_box(bm, (-hw, ry0, zb), (-hw + band_t, ry1, zt), MAT_FRAME)
        add_box(bm, (hw - band_t, ry0, zb), (hw, ry1, zt), MAT_FRAME)

    # 4. Louvered / ribbed recessed panel details on all 4 sides + warning sign plates
    for sy in (-1.0, 1.0):
        face_y = sy * core_hd
        out_y0 = face_y - (0.024 if sy < 0 else -GAP)
        out_y1 = face_y - (GAP if sy < 0 else -0.024)
        y_min, y_max = min(out_y0, out_y1), max(out_y0, out_y1)
        add_box(bm, (-0.022, y_min, core_bot + 0.07), (0.022, y_max, core_top - 0.02), MAT_FRAME)
        for side_x in (-0.42, 0.42):
            for k in range(4):
                lz = core_bot + 0.12 + k * 0.090
                add_box(bm, (side_x - 0.24, y_min, lz), (side_x + 0.24, y_max, lz + 0.032), MAT_BODY)
            # Keep upper-left bay clear for the warning plate on both Front & Back
            if side_x > 0.0:
                for k in range(4):
                    lz = 0.10 + k * 0.10
                    add_box(bm, (side_x - 0.24, y_min, lz), (side_x + 0.24, y_max, lz + 0.032), MAT_BODY)

        _add_warning_plate(bm, "-Y" if sy < 0 else "+Y", face_y, u_center=-0.42, z_center=0.28, plate_size=0.30)

    # Front (-Y) heavy latch bar & junction box
    add_box(bm, (-0.12, -hd + 0.004, 0.03), (0.12, -core_hd - GAP, 0.15), MAT_FRAME)
    add_box(bm, (0.36, -hd + 0.008, 0.22), (0.62, -core_hd - GAP, 0.48), MAT_FRAME)

    # Left (-X) & Right (+X): heavy vertical stiffening ribs + centered warning plate
    for sx in (-1.0, 1.0):
        face_x = sx * core_hw
        ox0 = face_x - (0.026 if sx < 0 else -GAP)
        ox1 = face_x - (GAP if sx < 0 else -0.026)
        x_min, x_max = min(ox0, ox1), max(ox0, ox1)
        for ry in (-0.54, -0.18, 0.18, 0.54):
            add_box(bm, (x_min, ry - 0.025, core_bot + 0.07), (x_max, ry + 0.025, core_top - 0.02), MAT_BODY)
        _add_warning_plate(bm, "-X" if sx < 0 else "+X", face_x, u_center=0.0, z_center=0.28, plate_size=0.30)

    # 5. Stepped top roof cap (z = strap_top + GAP to +0.74)
    roof_top = hh - 0.06
    add_box(bm, (-core_hw + 0.04, -core_hd + 0.04, strap_top + GAP), (core_hw - 0.04, core_hd - 0.04, roof_top), MAT_BODY)

    # 6. Four heavy corner lifting lugs reaching z = +0.80 (hh)
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            lx = sx * (hw - 0.14)
            ly = sy * (hd - 0.14)
            add_box(bm, (lx - 0.045, ly - 0.045, strap_top + GAP), (lx + 0.045, ly + 0.045, hh), MAT_FRAME)

    os.makedirs(OUT_DIR, exist_ok=True)
    # Bevel only non-decal edges so the 4 warning decal quads stay crisp
    thresh = math.radians(35.0)
    bevel_edges = [
        e for e in bm.edges
        if len(e.link_faces) == 2
        and all(lf.material_index != MAT_DECAL for lf in e.link_faces)
        and e.calc_face_angle(0.0) >= thresh
    ]
    if bevel_edges:
        bmesh.ops.bevel(
            bm,
            geom=bevel_edges,
            offset=0.0025,
            offset_type="OFFSET",
            segments=1,
            profile=0.5,
            affect="EDGES",
            clamp_overlap=True,
        )
    mesh = bpy.data.meshes.new("HeavyIndustrialCabinet")
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = False
    smooth_thresh = math.radians(38.0)
    for e in bm.edges:
        if len(e.link_faces) == 2 and e.calc_face_angle(0.0) <= smooth_thresh:
            e.smooth = True
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new("HeavyIndustrialCabinet", mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(m_body)
    obj.data.materials.append(m_frame)
    obj.data.materials.append(m_rubber)
    obj.data.materials.append(m_decal)
    _apply_body_metric_uv_preserving_decals(obj, tiles_per_m=0.8)

    tri_count = sum(max(0, len(p.vertices) - 2) for p in obj.data.polygons)
    coords = [v.co for v in obj.data.vertices]
    xs = [c.x for c in coords]
    ys = [c.y for c in coords]
    zs = [c.z for c in coords]
    dims_godot = [
        round(max(xs) - min(xs), 4),
        round(max(zs) - min(zs), 4),
        round(max(ys) - min(ys), 4),
    ]

    out_path = os.path.join(OUT_DIR, "heavy_industrial_cabinet.glb")
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format="GLB",
        use_selection=False,
        export_apply=True,
        export_yup=True,
        export_materials="EXPORT",
        export_normals=True,
        export_texcoords=True,
    )
    manifest = {
        "name": "heavy_industrial_cabinet",
        "glb": "assets/models/heavy_industrial_cabinet/heavy_industrial_cabinet.glb",
        "tri_count": tri_count,
        "uv_layers": len(obj.data.uv_layers),
        "dimensions_m": dims_godot,
        "z_bounds_blender": [round(min(zs), 4), round(max(zs), 4)],
        "collision_hint": "box_primitives",
    }
    Path(OUT_DIR, "asset_manifest.json").write_text(
        json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    print(
        f"[heavy_industrial_cabinet] tris={tri_count}, dims_m={dims_godot}, "
        f"z_bounds={manifest['z_bounds_blender']}, exported={out_path}"
    )


if __name__ == "__main__":
    if "--textures-only" in sys.argv:
        _generate_push_warning_decal(Path(OUT_DIR) / "push_warning_decal.png")
    else:
        build_cabinet()
