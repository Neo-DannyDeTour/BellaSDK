"""Procedural Gritty Industrial 3-Dial Combination Padlock (combination_lock).

Generates a ~0.25m tall industrial 3-dial padlock with 5 separate sub-meshes
(LockBody, Shackle, Dial1, Dial2, Dial3), knurled metal dials with engraved/textured
digits 0-9, weathered gunmetal/brass PBR maps, ORM, .tres (normal_scale = 0.2),
GLB, and asset_manifest.json.

Run headless via Blender:
    /snap/bin/blender --background --python tools/blender/props/combination_lock_model.py
"""

from __future__ import annotations

import json
import math
import subprocess
import sys
from pathlib import Path

REPO_ROOT: Path = Path(__file__).resolve().parents[3]
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from tools.blender.common.paths import get_process_pbr_path  # noqa: E402

PROP_SLUG: str = "combination_lock"
ASSET_DIR: Path = REPO_ROOT / "assets" / "models" / PROP_SLUG
TEX_DIR: Path = ASSET_DIR / "textures"
TARGET_HEIGHT_M: float = 0.25
TRI_BUDGET: int = 3200
NORMAL_SCALE: float = 0.2


def _fbm_noise(h: int, w: int, seed: int, octaves: list[tuple[int, float]]) -> "np.ndarray":
    import numpy as np
    from PIL import Image

    rng = np.random.default_rng(seed)
    acc = np.zeros((h, w), dtype=np.float32)
    w_sum = 0.0
    for grid_res, weight in octaves:
        grid = rng.random((grid_res, grid_res), dtype=np.float32)
        img = Image.fromarray((grid * 255.0).astype(np.uint8), mode="L")
        up = img.resize((w, h), Image.Resampling.BILINEAR)
        acc += (np.asarray(up, dtype=np.float32) / 255.0) * weight
        w_sum += weight
    return np.clip(acc / max(w_sum, 1e-6), 0.0, 1.0)


def _paint_gunmetal(size: int, seed: int) -> tuple["np.ndarray", "np.ndarray"]:
    import numpy as np

    macro = _fbm_noise(size, size, seed, [(6, 0.5), (18, 0.3), (48, 0.2)])
    grime = _fbm_noise(size, size, seed + 17, [(10, 0.5), (32, 0.5)])
    fine = _fbm_noise(size, size, seed + 41, [(64, 0.5), (160, 0.5)])

    base = np.array([62.0, 66.0, 72.0], dtype=np.float32)
    worn = np.array([96.0, 100.0, 108.0], dtype=np.float32)
    rust = np.array([78.0, 56.0, 44.0], dtype=np.float32)

    col = base[None, None, :] * (1.0 - 0.55 * macro[..., None]) + worn[None, None, :] * (0.55 * macro[..., None])
    rust_mask = np.clip((grime - 0.60) * 1.4, 0.0, 0.45)
    col = col * (1.0 - rust_mask[..., None]) + rust[None, None, :] * rust_mask[..., None]
    col += (fine[..., None] - 0.5) * 14.0

    metallic = np.full((size, size), 0.82, dtype=np.float32) - rust_mask * 0.45
    return np.clip(col, 32.0, 235.0), np.clip(metallic, 0.1, 0.92)


def _paint_brass(size: int, seed: int) -> tuple["np.ndarray", "np.ndarray"]:
    import numpy as np

    macro = _fbm_noise(size, size, seed, [(8, 0.5), (24, 0.5)])
    fine = _fbm_noise(size, size, seed + 31, [(64, 0.6), (140, 0.4)])
    brass = np.array([164.0, 134.0, 74.0], dtype=np.float32)
    tarnish = np.array([92.0, 78.0, 48.0], dtype=np.float32)

    col = brass[None, None, :] * (1.0 - 0.48 * macro[..., None]) + tarnish[None, None, :] * (0.48 * macro[..., None])
    col += (fine[..., None] - 0.5) * 12.0
    metallic = np.full((size, size), 0.86, dtype=np.float32) - macro * 0.18
    return np.clip(col, 32.0, 235.0), np.clip(metallic, 0.2, 0.95)


def _paint_shackle_steel(size: int, seed: int) -> tuple["np.ndarray", "np.ndarray"]:
    import numpy as np

    macro = _fbm_noise(size, size, seed, [(8, 0.4), (28, 0.6)])
    scratches = _fbm_noise(size, size, seed + 61, [(12, 0.3), (96, 0.7)])
    steel = np.array([142.0, 146.0, 152.0], dtype=np.float32)
    dark = np.array([88.0, 90.0, 94.0], dtype=np.float32)

    col = steel[None, None, :] * (1.0 - 0.42 * macro[..., None]) + dark[None, None, :] * (0.42 * macro[..., None])
    col += (scratches[..., None] - 0.5) * 18.0
    metallic = np.full((size, size), 0.90, dtype=np.float32)
    return np.clip(col, 35.0, 235.0), metallic


def _paint_dial_strip(size: int, seed: int) -> tuple["np.ndarray", "np.ndarray"]:
    import numpy as np
    from PIL import Image, ImageDraw, ImageFont

    base_rgb, base_met = _paint_gunmetal(size, seed)
    img = Image.fromarray(base_rgb.astype(np.uint8), mode="RGB")
    draw = ImageDraw.Draw(img)

    # Knurled bands on top & bottom quarters of this quadrant (V = 0..0.25 and 0.75..1.0)
    band_h = size // 4
    for x in range(0, size, 8):
        draw.rectangle([x, 0, x + 3, band_h], fill=(42, 44, 48))
        draw.rectangle([x, size - band_h, x + 3, size], fill=(42, 44, 48))

    # Central brass/steel number band
    draw.rectangle([0, band_h, size, size - band_h], fill=(74, 72, 66))
    draw.line([(0, band_h), (size, band_h)], fill=(140, 120, 74), width=3)
    draw.line([(0, size - band_h), (size, size - band_h)], fill=(140, 120, 74), width=3)

    # Draw digits 0..9 across X
    try:
        font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", int(size * 0.14))
    except OSError:
        font = ImageFont.load_default()

    step = size / 10.0
    for d in range(10):
        cx = int((d + 0.5) * step)
        cy = size // 2
        txt = str(d)
        # Subtle divider tick
        tx = int(d * step)
        draw.line([(tx, band_h + 6), (tx, size - band_h - 6)], fill=(45, 45, 45), width=2)
        # Engraved dark shadow + crisp brass/ivory digit
        draw.text((cx + 2, cy + 2), txt, fill=(28, 28, 28), font=font, anchor="mm")
        draw.text((cx, cy), txt, fill=(215, 198, 148), font=font, anchor="mm")

    arr = np.asarray(img, dtype=np.float32)
    return np.clip(arr, 32.0, 235.0), base_met


def _patch_tres_normal_scale(tres_path: Path, normal_scale: float) -> None:
    text = tres_path.read_text(encoding="utf-8")
    if "normal_scale" in text:
        return
    text = text.replace("normal_enabled = true\n", f"normal_enabled = true\nnormal_scale = {normal_scale}\n")
    tres_path.write_text(text, encoding="utf-8")


def generate_textures() -> None:
    """Synthesize weathered 1024x1024 PBR texture atlas and compile ORM + .tres."""
    import numpy as np
    from PIL import Image

    TEX_DIR.mkdir(parents=True, exist_ok=True)
    atlas_size = 1024
    half = atlas_size // 2

    q00_rgb, q00_met = _paint_gunmetal(half, seed=101)
    q01_rgb, q01_met = _paint_brass(half, seed=202)
    q10_rgb, q10_met = _paint_shackle_steel(half, seed=303)
    q11_rgb, q11_met = _paint_dial_strip(half, seed=404)

    albedo = np.zeros((atlas_size, atlas_size, 3), dtype=np.float32)
    albedo[0:half, 0:half] = q00_rgb
    albedo[0:half, half:atlas_size] = q01_rgb
    albedo[half:atlas_size, 0:half] = q10_rgb
    albedo[half:atlas_size, half:atlas_size] = q11_rgb
    albedo = np.clip(albedo, 32.0, 235.0).astype(np.uint8)

    metallic = np.zeros((atlas_size, atlas_size), dtype=np.float32)
    metallic[0:half, 0:half] = q00_met
    metallic[0:half, half:atlas_size] = q01_met
    metallic[half:atlas_size, 0:half] = q10_met
    metallic[half:atlas_size, half:atlas_size] = q11_met
    metallic_u8 = np.clip(metallic * 255.0, 0.0, 255.0).astype(np.uint8)

    albedo_path = TEX_DIR / f"{PROP_SLUG}_albedo.png"
    metallic_path = TEX_DIR / f"{PROP_SLUG}_metallic_tmp.png"
    Image.fromarray(albedo, mode="RGB").save(albedo_path, format="PNG")
    Image.fromarray(metallic_u8, mode="L").save(metallic_path, format="PNG")

    process_pbr = get_process_pbr_path()
    subprocess.run(
        [
            sys.executable,
            str(process_pbr),
            "derive-maps",
            str(albedo_path),
            "--out-dir",
            str(TEX_DIR),
            "--slug",
            PROP_SLUG,
            "--preset",
            "metal",
            "--base-roughness",
            "0.46",
            "--normal-strength",
            "1.6",
            "--non-seamless",
        ],
        check=True,
    )

    ao_path = TEX_DIR / f"{PROP_SLUG}_ao.png"
    rough_path = TEX_DIR / f"{PROP_SLUG}_roughness.png"
    normal_path = TEX_DIR / f"{PROP_SLUG}_normal.png"
    orm_path = TEX_DIR / f"{PROP_SLUG}_orm.png"
    tres_path = ASSET_DIR / f"{PROP_SLUG}.tres"

    subprocess.run(
        [
            sys.executable,
            str(process_pbr),
            "pack-orm",
            "--ao",
            str(ao_path),
            "--roughness",
            str(rough_path),
            "--metallic",
            str(metallic_path),
            "--output",
            str(orm_path),
        ],
        check=True,
    )
    subprocess.run(
        [
            sys.executable,
            str(process_pbr),
            "build-tres",
            "--name",
            PROP_SLUG,
            "--albedo",
            str(albedo_path),
            "--normal",
            str(normal_path),
            "--orm",
            str(orm_path),
            "--output",
            str(tres_path),
        ],
        check=True,
    )
    _patch_tres_normal_scale(tres_path, NORMAL_SCALE)

    for tmp in (metallic_path, TEX_DIR / f"{PROP_SLUG}_height.png", ao_path, rough_path):
        tmp.unlink(missing_ok=True)
    print(f"[Textures] Generated PBR maps + {tres_path.relative_to(REPO_ROOT)}")


def _ensure_textures_exist() -> None:
    required = [
        TEX_DIR / f"{PROP_SLUG}_albedo.png",
        TEX_DIR / f"{PROP_SLUG}_normal.png",
        TEX_DIR / f"{PROP_SLUG}_orm.png",
        ASSET_DIR / f"{PROP_SLUG}.tres",
    ]
    if all(p.is_file() for p in required):
        return
    venv_py = REPO_ROOT / ".venv" / "bin" / "python"
    py_bin = str(venv_py) if venv_py.is_file() else sys.executable
    subprocess.run([py_bin, str(Path(__file__).resolve()), "--gen-textures"], check=True)


def _create_atlas_material() -> "bpy.types.Material":
    import bpy

    mat = bpy.data.materials.new(name=f"M_{PROP_SLUG}")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    out.location = (520, 0)
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (200, 0)
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    tex_alb = nt.nodes.new("ShaderNodeTexImage")
    tex_alb.location = (-360, 260)
    img_alb = bpy.data.images.load(str(TEX_DIR / f"{PROP_SLUG}_albedo.png"), check_existing=True)
    img_alb.colorspace_settings.name = "sRGB"
    tex_alb.image = img_alb
    nt.links.new(tex_alb.outputs["Color"], bsdf.inputs["Base Color"])

    tex_orm = nt.nodes.new("ShaderNodeTexImage")
    tex_orm.location = (-360, 0)
    img_orm = bpy.data.images.load(str(TEX_DIR / f"{PROP_SLUG}_orm.png"), check_existing=True)
    img_orm.colorspace_settings.name = "Non-Color"
    tex_orm.image = img_orm

    sep = nt.nodes.new("ShaderNodeSeparateColor")
    sep.location = (-100, 0)
    nt.links.new(tex_orm.outputs["Color"], sep.inputs["Color"])
    nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
    nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])

    tex_nrm = nt.nodes.new("ShaderNodeTexImage")
    tex_nrm.location = (-360, -260)
    img_nrm = bpy.data.images.load(str(TEX_DIR / f"{PROP_SLUG}_normal.png"), check_existing=True)
    img_nrm.colorspace_settings.name = "Non-Color"
    tex_nrm.image = img_nrm

    nrm_node = nt.nodes.new("ShaderNodeNormalMap")
    nrm_node.location = (-100, -260)
    nrm_node.inputs["Strength"].default_value = NORMAL_SCALE * 3.0
    nt.links.new(tex_nrm.outputs["Color"], nrm_node.inputs["Color"])
    nt.links.new(nrm_node.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def _assign_quadrant_box_uvs(bm: "bmesh.types.BMesh", faces: list, quad: tuple[float, float, float, float], scale: float = 4.0) -> None:
    uv_layer = bm.loops.layers.uv.verify()
    u0, v0, u1, v1 = quad
    du = u1 - u0
    dv = v1 - v0
    for f in faces:
        n = f.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in f.loops:
            co = loop.vert.co
            if az >= ax and az >= ay:
                tu, tv = co.x * scale + 0.5, co.y * scale + 0.5
            elif ax >= ay and ax >= az:
                tu, tv = co.y * scale + 0.5, co.z * scale + 0.5
            else:
                tu, tv = co.x * scale + 0.5, co.z * scale + 0.5
            u = u0 + (tu % 1.0) * du
            v = v0 + (tv % 1.0) * dv
            loop[uv_layer].uv = (max(u0 + 0.01, min(u1 - 0.01, u)), max(v0 + 0.01, min(v1 - 0.01, v)))


def _build_lock_body(mat: "bpy.types.Material") -> "bpy.types.Object":
    import bmesh
    import bpy
    from mathutils import Matrix, Vector

    bm = bmesh.new()

    # Main chamfered gunmetal housing (width 0.21m, depth 0.068m, height 0.145m)
    # Centered around Z = -0.025 so total lock (body + shackle) centers nicely near Z = 0
    body_z = -0.025
    ret = bmesh.ops.create_cube(
        bm,
        size=1.0,
        matrix=Matrix.Translation(Vector((0.0, 0.0, body_z))) @ Matrix.Diagonal((0.210, 0.068, 0.145, 1.0)),
    )
    bmesh.ops.bevel(
        bm,
        geom=list(bm.edges),
        offset=0.008,
        segments=2,
        affect="EDGES",
        clamp_overlap=True,
    )
    gunmetal_faces = list(bm.faces)
    for f in gunmetal_faces:
        f.smooth = False

    # Side bumper ribs (left & right)
    for sx in (-0.106, 0.106):
        r = bmesh.ops.create_cube(
            bm,
            size=1.0,
            matrix=Matrix.Translation(Vector((sx, 0.0, body_z))) @ Matrix.Diagonal((0.010, 0.072, 0.115, 1.0)),
        )
        vset = set(r["verts"])
        for f in bm.faces:
            if all(v in vset for v in f.verts):
                gunmetal_faces.append(f)
                f.smooth = False

    # Brass shackle collars on top of body + 4 front corner rivets + dial divider plates
    brass_faces = []
    top_z = body_z + 0.0725
    for cx in (-0.058, 0.058):
        r = bmesh.ops.create_cone(
            bm,
            cap_ends=True,
            cap_tris=False,
            segments=12,
            radius1=0.020,
            radius2=0.018,
            depth=0.016,
            matrix=Matrix.Translation(Vector((cx, 0.0, top_z + 0.006))),
        )
        vset = set(r["verts"])
        for f in bm.faces:
            if all(v in vset for v in f.verts):
                brass_faces.append(f)
                f.smooth = True

    # 4 corner rivets on front (-Y) and back (+Y)
    for rx in (-0.088, 0.088):
        for rz in (body_z - 0.054, body_z + 0.054):
            for ry in (-0.035, 0.035):
                r = bmesh.ops.create_cone(
                    bm,
                    cap_ends=True,
                    cap_tris=False,
                    segments=8,
                    radius1=0.006,
                    radius2=0.004,
                    depth=0.005,
                    matrix=Matrix.Translation(Vector((rx, ry, rz))) @ Matrix.Rotation(math.pi * 0.5, 4, "X"),
                )
                vset = set(r["verts"])
                for f in bm.faces:
                    if all(v in vset for v in f.verts):
                        brass_faces.append(f)
                        f.smooth = False

    # Brass indicator arrow bezel below dials on front (-Y)
    for dx in (-0.056, 0.0, 0.056):
        r = bmesh.ops.create_cone(
            bm,
            cap_ends=True,
            cap_tris=False,
            segments=3,
            radius1=0.008,
            radius2=0.008,
            depth=0.004,
            matrix=Matrix.Translation(Vector((dx, -0.036, body_z - 0.046))) @ Matrix.Rotation(math.pi * 0.5, 4, "X"),
        )
        vset = set(r["verts"])
        for f in bm.faces:
            if all(v in vset for v in f.verts):
                brass_faces.append(f)
                f.smooth = False

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.faces.ensure_lookup_table()
    # In PIL, top-left is (0,0), in Blender UV bottom-left is (0,0).
    # PIL q00 (top-left) -> Blender UV V=[0.5, 1.0], U=[0.0, 0.5]
    # PIL q01 (top-right) -> Blender UV V=[0.5, 1.0], U=[0.5, 1.0]
    _assign_quadrant_box_uvs(bm, gunmetal_faces, (0.0, 0.5, 0.5, 1.0), scale=4.5)
    _assign_quadrant_box_uvs(bm, brass_faces, (0.5, 0.5, 1.0, 1.0), scale=8.0)

    mesh = bpy.data.meshes.new("LockBody_mesh")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new("LockBody", mesh)
    obj.data.materials.append(mat)
    bpy.context.collection.objects.link(obj)
    return obj


def _build_shackle(mat: "bpy.types.Material") -> "bpy.types.Object":
    import bmesh
    import bpy
    from mathutils import Matrix, Vector

    bm = bmesh.new()

    # U-shaped shackle path in XZ plane (Y=0), from Z=0.045 up to Z=0.155
    leg_x = 0.058
    arch_r = leg_x
    arch_cz = 0.095
    leg_bot_z = 0.040
    tube_r = 0.0125
    ring_segs = 12

    path_pts: list[tuple[Vector, Vector]] = []
    # Left leg up
    for k in range(3):
        t = k / 2.0
        z = leg_bot_z + t * (arch_cz - leg_bot_z)
        path_pts.append((Vector((-leg_x, 0.0, z)), Vector((0.0, 0.0, 1.0))))

    # Semicircular arch
    arch_steps = 14
    for k in range(1, arch_steps):
        ang = math.pi * (1.0 - k / arch_steps)
        px = math.cos(ang) * arch_r
        pz = arch_cz + math.sin(ang) * arch_r
        tx = math.sin(ang)
        tz = -math.cos(ang)
        path_pts.append((Vector((px, 0.0, pz)), Vector((tx, 0.0, tz)).normalized()))

    # Right leg down
    for k in range(3):
        t = k / 2.0
        z = arch_cz - t * (arch_cz - leg_bot_z)
        path_pts.append((Vector((leg_x, 0.0, z)), Vector((0.0, 0.0, -1.0))))

    rings: list[list] = []
    for pos, tangent in path_pts:
        up = Vector((0.0, 1.0, 0.0))
        side = tangent.cross(up).normalized()
        ring = []
        for s in range(ring_segs):
            a = 2.0 * math.pi * s / ring_segs
            offset = (side * math.cos(a) + up * math.sin(a)) * tube_r
            ring.append(bm.verts.new(pos + offset))
        rings.append(ring)

    for r_idx in range(len(rings) - 1):
        r0 = rings[r_idx]
        r1 = rings[r_idx + 1]
        for s in range(ring_segs):
            sn = (s + 1) % ring_segs
            f = bm.faces.new((r0[s], r0[sn], r1[sn], r1[s]))
            f.smooth = True

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.faces.ensure_lookup_table()
    # PIL q10 (bottom-left) -> Blender UV V=[0.0, 0.5], U=[0.0, 0.5]
    _assign_quadrant_box_uvs(bm, list(bm.faces), (0.0, 0.0, 0.5, 0.5), scale=6.0)

    mesh = bpy.data.meshes.new("Shackle_mesh")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new("Shackle", mesh)
    obj.data.materials.append(mat)
    bpy.context.collection.objects.link(obj)
    return obj


def _build_dial(name: str, cx: float, mat: "bpy.types.Material", digit_offset: int) -> "bpy.types.Object":
    import bmesh
    import bpy
    from mathutils import Matrix, Vector

    bm = bmesh.new()
    # Horizontal cylinder along X axis, slightly protruding on -Y (front)
    cy = -0.016
    cz = -0.025
    radius = 0.028
    width = 0.036
    segs = 20

    # Build cylinder along X with 3 axial bands: left knurl, center digit band, right knurl
    x_stations = [-width * 0.5, -width * 0.30, width * 0.30, width * 0.5]
    rings = []
    for xi, x_val in enumerate(x_stations):
        r_val = radius * (1.03 if xi in (0, 3) else 0.99)
        ring = []
        for s in range(segs):
            ang = 2.0 * math.pi * s / segs
            # Subtle knurl modulation on outer rings
            knurl = 1.0 + (0.03 if (xi in (0, 3) and s % 2 == 0) else 0.0)
            y_val = cy - math.cos(ang) * r_val * knurl
            z_val = cz + math.sin(ang) * r_val * knurl
            ring.append(bm.verts.new(Vector((cx + x_val, y_val, z_val))))
        rings.append(ring)

    uv_layer = bm.loops.layers.uv.verify()
    # PIL q11 (bottom-right) -> Blender UV U=[0.5, 1.0], V=[0.0, 0.5]
    # In PIL q11: top/bottom quarters are knurl, middle half is digits 0-9 along X (U)
    for b_idx in range(len(rings) - 1):
        r0 = rings[b_idx]
        r1 = rings[b_idx + 1]
        if b_idx == 0:
            v_lo, v_hi = 0.38, 0.49
        elif b_idx == 1:
            v_lo, v_hi = 0.13, 0.37
        else:
            v_lo, v_hi = 0.01, 0.12

        for s in range(segs):
            sn = (s + 1) % segs
            f = bm.faces.new((r0[s], r1[s], r1[sn], r0[sn]))
            f.smooth = (b_idx == 1)
            # Map circumference angle to digit strip U in [0.5, 1.0]
            u_a = 0.5 + ((s / segs + digit_offset * 0.1) % 1.0) * 0.5
            u_b = 0.5 + (((s + 1) / segs + digit_offset * 0.1) % 1.0) * 0.5
            if u_b < u_a:
                u_b = 1.0
            f.loops[0][uv_layer].uv = (u_a, v_lo)
            f.loops[1][uv_layer].uv = (u_a, v_hi)
            f.loops[2][uv_layer].uv = (u_b, v_hi)
            f.loops[3][uv_layer].uv = (u_b, v_lo)

    # Cap ends
    for end_ring, flip in ((rings[0], True), (rings[-1], False)):
        verts = list(reversed(end_ring)) if flip else end_ring
        f = bm.faces.new(verts)
        f.smooth = False
        for loop in f.loops:
            loop[uv_layer].uv = (0.55, 0.44)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(f"{name}_mesh")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.data.materials.append(mat)
    bpy.context.collection.objects.link(obj)
    return obj


def build_prop() -> None:
    """Build combination_lock GLB with 5 sub-meshes and asset_manifest.json."""
    import bpy

    from tools.blender.common.exporter import clean_scene, export_godot_glb

    _ensure_textures_exist()
    clean_scene()

    mat = _create_atlas_material()
    objs = [
        _build_lock_body(mat),
        _build_shackle(mat),
        _build_dial("Dial1", -0.056, mat, digit_offset=4),
        _build_dial("Dial2", 0.0, mat, digit_offset=5),
        _build_dial("Dial3", 0.056, mat, digit_offset=1),
    ]

    # Normalize total height to TARGET_HEIGHT_M while keeping center near origin
    all_coords = [o.matrix_world @ v.co for o in objs for v in o.data.vertices]
    min_z = min(c.z for c in all_coords)
    max_z = max(c.z for c in all_coords)
    scale_f = TARGET_HEIGHT_M / max(max_z - min_z, 1e-5)

    for obj in objs:
        for v in obj.data.vertices:
            v.co *= scale_f
        obj.data.update()

    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

    tri_count = sum(len(p.vertices) - 2 for o in objs for p in o.data.polygons)
    all_coords = [o.matrix_world @ v.co for o in objs for v in o.data.vertices]
    dx = max(c.x for c in all_coords) - min(c.x for c in all_coords)
    dy = max(c.y for c in all_coords) - min(c.y for c in all_coords)
    dz = max(c.z for c in all_coords) - min(c.z for c in all_coords)
    godot_dims = [round(float(dx), 4), round(float(dz), 4), round(float(dy), 4)]

    glb_path = ASSET_DIR / f"{PROP_SLUG}.glb"
    export_godot_glb(glb_path, export_animations=False, apply_modifiers=True)

    manifest = {
        "prop_slug": PROP_SLUG,
        "sub_meshes": [o.name for o in objs],
        "tri_count": tri_count,
        "uv_layers": 1,
        "dimensions_m": godot_dims,
        "target_layer": "Layer 3 Interactive",
        "collision_hint": "BoxShape3D",
        "generator": "procedural_bpy",
        "tri_budget": TRI_BUDGET,
        "normal_scale": NORMAL_SCALE,
        "material": f"res://assets/models/{PROP_SLUG}/{PROP_SLUG}.tres",
        "mesh": f"res://assets/models/{PROP_SLUG}/{PROP_SLUG}.glb",
    }
    (ASSET_DIR / "asset_manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"[OK] {PROP_SLUG}: tris={tri_count}/{TRI_BUDGET}, dims_m={godot_dims}, sub_meshes={[o.name for o in objs]}")


if __name__ == "__main__":
    if "--gen-textures" in sys.argv:
        generate_textures()
    else:
        build_prop()
