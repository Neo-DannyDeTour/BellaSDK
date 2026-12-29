#!/usr/bin/env python3
"""Generate krotovuha_health_upgrade.glb matching ref_krotovuha_health_upgrade plate.

Coordinate contract (export_yup=True maps Blender (X,Y,Z) -> Godot (X,Z,-Y)):
- Ground pivot at Z = 0 in Blender -> Y = 0 in Godot.
- Total height: 0.30 m, diameter ~0.16 m, uniform scale 1.0.
- Front (mole face, digging paws, twine bow) faces +Y in Blender -> -Z in Godot.
- Separate named objects:
  - JarGlass: thick lathe-spun mason jar with threaded neck and rolled rim.
  - AmberLiquid: inner liquid volume with concave meniscus + tiny suspended bubbles.
  - MoleSpecimen: velvety dark-brown curled mole with pale digging paws, claws,
    pink snout, tiny eyes, rear feet, and stubby tail (<=3,000 tris).
  - ClothLid: pleated blue-and-white gingham cloth cap + twisted hemp twine & bow.
- Target tri budget: 3,500-8,000 tris total.
"""

from __future__ import annotations

import math
import random
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Euler, Matrix, Vector

OUT_DIR = Path("assets/models/props/krotovuha_health_upgrade")
TEX_DIR = OUT_DIR / "textures"
GLB_PATH = OUT_DIR / "krotovuha_health_upgrade.glb"
BLEND_PATH = OUT_DIR / "krotovuha_health_upgrade.blend"


def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def set_smooth(obj: bpy.types.Object) -> None:
    mesh = obj.data
    if isinstance(mesh, bpy.types.Mesh):
        mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))
        mesh.update()


def count_tris(obj: bpy.types.Object) -> int:
    return sum(max(0, len(p.vertices) - 2) for p in obj.data.polygons)


def generate_gingham_texture(out_path: Path, size: int = 512) -> None:
    """Create crisp woven blue-and-white gingham check albedo PNG."""
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    cells = 8.0
    gx = (np.floor(xx / (size / cells)) % 2).astype(np.float32)
    gy = (np.floor(yy / (size / cells)) % 2).astype(np.float32)

    # Subtle fabric weave modulation
    weave = 0.94 + 0.06 * np.sin(xx * 1.45) * np.sin(yy * 1.45)
    # 3 classic gingham tones: cream white, sky slate blue, deep denim navy
    white = np.array([0.90, 0.89, 0.85], dtype=np.float32)
    mid_blue = np.array([0.46, 0.59, 0.75], dtype=np.float32)
    dark_blue = np.array([0.23, 0.35, 0.55], dtype=np.float32)

    rgb = np.empty((size, size, 3), dtype=np.float32)
    both = (gx > 0.5) & (gy > 0.5)
    one = ((gx > 0.5) ^ (gy > 0.5))
    none = ~(both | one)
    rgb[none] = white
    rgb[one] = mid_blue
    rgb[both] = dark_blue
    rgb = np.clip(rgb * weave[:, :, None], 0.0, 1.0)

    rgba = np.ones((size, size, 4), dtype=np.float32)
    rgba[:, :, :3] = rgb
    img = bpy.data.images.new("GinghamTex", width=size, height=size, alpha=False, float_buffer=False)
    img.colorspace_settings.name = "sRGB"
    img.pixels[:] = rgba.ravel().tolist()
    img.filepath_raw = str(out_path.resolve())
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)


def make_glass_material() -> bpy.types.Material:
    mat = bpy.data.materials.new("Mat_JarGlass")
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.88, 0.94, 0.90, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.06
    bsdf.inputs["Metallic"].default_value = 0.0
    if "Transmission Weight" in bsdf.inputs:
        bsdf.inputs["Transmission Weight"].default_value = 0.92
    if "IOR" in bsdf.inputs:
        bsdf.inputs["IOR"].default_value = 1.50
    if "Alpha" in bsdf.inputs:
        bsdf.inputs["Alpha"].default_value = 0.16
    mat.blend_method = "BLEND" if hasattr(mat, "blend_method") else "OPAQUE"
    return mat


def make_amber_liquid_material() -> bpy.types.Material:
    mat = bpy.data.materials.new("Mat_AmberLiquid")
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.82, 0.50, 0.08, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.08
    bsdf.inputs["Metallic"].default_value = 0.0
    if "Transmission Weight" in bsdf.inputs:
        bsdf.inputs["Transmission Weight"].default_value = 0.85
    if "IOR" in bsdf.inputs:
        bsdf.inputs["IOR"].default_value = 1.36
    if "Alpha" in bsdf.inputs:
        bsdf.inputs["Alpha"].default_value = 0.34
    if "Emission Color" in bsdf.inputs:
        bsdf.inputs["Emission Color"].default_value = (0.78, 0.44, 0.06, 1.0)
        bsdf.inputs["Emission Strength"].default_value = 0.12
    return mat


def make_gingham_material(tex_path: Path) -> bpy.types.Material:
    mat = bpy.data.materials.new("Mat_GinghamCloth")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(str(tex_path.resolve()))
    tex.image.colorspace_settings.name = "sRGB"
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.88
    bsdf.inputs["Metallic"].default_value = 0.0
    return mat


def make_twine_material() -> bpy.types.Material:
    mat = bpy.data.materials.new("Mat_HempTwine")
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.56, 0.44, 0.28, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.90
    bsdf.inputs["Metallic"].default_value = 0.0
    return mat


def make_solid_mat(name: str, rgba: tuple[float, float, float, float], rough: float) -> bpy.types.Material:
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = rgba
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = 0.0
    return mat


def lathe_profile(
    name: str,
    profile: list[tuple[float, float]],
    segs: int = 32,
    cap_bottom: bool = True,
    cap_top: bool = False,
) -> bpy.types.Object:
    bm = bmesh.new()
    rings = []
    for r, z in profile:
        ring = []
        for i in range(segs):
            a = 2.0 * math.pi * i / segs
            ring.append(bm.verts.new((math.cos(a) * r, math.sin(a) * r, z)))
        rings.append(ring)

    for k in range(len(rings) - 1):
        r0 = rings[k]
        r1 = rings[k + 1]
        for i in range(segs):
            j = (i + 1) % segs
            bm.faces.new((r0[i], r0[j], r1[j], r1[i]))

    if cap_bottom and profile[0][0] > 1e-4:
        c = bm.verts.new((0.0, 0.0, profile[0][1]))
        r0 = rings[0]
        for i in range(segs):
            j = (i + 1) % segs
            bm.faces.new((r0[j], r0[i], c))
    if cap_top and profile[-1][0] > 1e-4:
        c = bm.verts.new((0.0, 0.0, profile[-1][1]))
        rt = rings[-1]
        for i in range(segs):
            j = (i + 1) % segs
            bm.faces.new((rt[i], rt[j], c))

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    uv_layer = bm.loops.layers.uv.new("UVMap")
    for face in bm.faces:
        for loop in face.loops:
            co = loop.vert.co
            u = (math.atan2(co.y, co.x) / (2.0 * math.pi)) + 0.5
            v = co.z / 0.30
            loop[uv_layer].uv = (u, v)

    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    set_smooth(obj)
    return obj


def build_jar_glass(mat_glass: bpy.types.Material) -> bpy.types.Object:
    # Thick outer wall + neck threads + rolled rim (0.00 -> 0.278 m, cloth sits up to 0.30 m)
    profile = [
        (0.056, 0.000),
        (0.068, 0.004),
        (0.077, 0.015),
        (0.080, 0.030),
        (0.080, 0.205),
        (0.078, 0.220),
        (0.072, 0.232),
        (0.061, 0.242),
        (0.057, 0.248),
        # Lower glass thread ridge
        (0.060, 0.252),
        (0.057, 0.256),
        # Upper glass thread ridge
        (0.060, 0.261),
        (0.057, 0.265),
        # Rolled lip rim
        (0.061, 0.270),
        (0.061, 0.276),
        (0.056, 0.279),
        (0.051, 0.276),
        # Inner neck wall down to floor
        (0.052, 0.242),
        (0.073, 0.214),
        (0.074, 0.025),
        (0.064, 0.012),
        (0.004, 0.011),
    ]
    jar = lathe_profile("JarGlass", profile, segs=32, cap_bottom=True, cap_top=False)
    jar.data.materials.append(mat_glass)
    return jar


def build_amber_liquid(mat_liq: bpy.types.Material) -> bpy.types.Object:
    # Inner amber cylinder with slightly concave meniscus at top
    profile = [
        (0.062, 0.013),
        (0.0715, 0.024),
        (0.072, 0.205),
        (0.0715, 0.222),
        (0.0695, 0.226),  # meniscus edge rises at wall
        (0.062, 0.223),
        (0.032, 0.2215),
        (0.002, 0.221),
    ]
    liq = lathe_profile("AmberLiquid", profile, segs=28, cap_bottom=True, cap_top=True)

    # Add 12 tiny suspended bubbles inside amber volume
    rng = random.Random(42)
    bm = bmesh.new()
    bm.from_mesh(liq.data)
    for _ in range(12):
        r = rng.uniform(0.028, 0.064)
        a = rng.uniform(0.0, 2.0 * math.pi)
        z = rng.uniform(0.032, 0.214)
        rad = rng.uniform(0.0020, 0.0042)
        bmesh.ops.create_icosphere(
            bm,
            subdivisions=1,
            radius=rad,
            matrix=Matrix.Translation((math.cos(a) * r, math.sin(a) * r, z)),
        )
    bm.to_mesh(liq.data)
    bm.free()
    set_smooth(liq)
    liq.data.materials.append(mat_liq)
    return liq


def add_uv_sphere_part(
    name: str,
    radius: float,
    scale: tuple[float, float, float],
    loc: tuple[float, float, float],
    rot_deg: tuple[float, float, float],
    mat: bpy.types.Material,
    segs: int = 16,
    rings: int = 12,
) -> bpy.types.Object:
    bpy.ops.mesh.primitive_uv_sphere_add(segments=segs, ring_count=rings, radius=radius, location=loc)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = scale
    obj.rotation_euler = Euler([math.radians(a) for a in rot_deg], "XYZ")
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    set_smooth(obj)
    obj.data.materials.append(mat)
    return obj


def build_mole_specimen() -> bpy.types.Object:
    """Build comedic velvety dark-brown curled mole facing +Y Blender (-Z Godot)."""
    mat_fur = make_solid_mat("Mat_MoleFur", (0.14, 0.095, 0.068, 1.0), 0.92)
    mat_skin = make_solid_mat("Mat_MoleSkinPink", (0.76, 0.56, 0.50, 1.0), 0.68)
    mat_claw = make_solid_mat("Mat_MoleClaw", (0.88, 0.82, 0.72, 1.0), 0.42)
    mat_eye = make_solid_mat("Mat_MoleEye", (0.04, 0.03, 0.03, 1.0), 0.14)

    parts: list[bpy.types.Object] = []

    # Plump pear-shaped body curled forward inside jar
    parts.append(add_uv_sphere_part("MoleTorso", 0.044, (0.94, 0.86, 1.24), (0.0, -0.004, 0.100), (14, 0, -4), mat_fur, 12, 8))
    # Belly pad bulge
    parts.append(add_uv_sphere_part("MoleBelly", 0.034, (0.92, 0.72, 1.05), (0.0, 0.012, 0.086), (10, 0, 0), mat_fur, 10, 7))
    # Domed head slightly turned left (+X/-X view)
    parts.append(add_uv_sphere_part("MoleHead", 0.032, (0.98, 1.05, 0.88), (-0.002, 0.012, 0.156), (18, 0, -10), mat_fur, 12, 8))
    # Tapered furry muzzle bridge
    parts.append(add_uv_sphere_part("MoleMuzzle", 0.016, (0.82, 1.38, 0.72), (-0.006, 0.038, 0.153), (20, 0, -12), mat_fur, 8, 6))
    # Cute pink pointed snout tip
    parts.append(add_uv_sphere_part("MoleSnout", 0.0085, (0.90, 1.25, 0.78), (-0.009, 0.054, 0.151), (18, 0, -12), mat_skin, 8, 5))
    # Tiny dark squinty eyes
    for sx in (-1.0, 1.0):
        ex = -0.003 + sx * 0.0155
        ey = 0.034 - (0.002 if sx > 0 else 0.0)
        parts.append(add_uv_sphere_part(f"MoleEye_{int(sx)}", 0.0032, (1.0, 0.8, 0.8), (ex, ey, 0.163), (0, 0, 0), mat_eye, 8, 6))

    # Iconic broad pale digging front paws splayed forward toward glass (+Y)
    for sx in (-1.0, 1.0):
        # Upper arm nub
        parts.append(
            add_uv_sphere_part(
                f"MoleArm_{int(sx)}",
                0.016,
                (0.85, 1.15, 0.85),
                (sx * 0.034, 0.016, 0.124),
                (25, sx * -15, sx * -20),
                mat_fur,
                10,
                8,
            )
        )
        # Broad pink spade palm
        px = sx * 0.032
        py = 0.038
        pz = 0.118
        parts.append(
            add_uv_sphere_part(
                f"MolePalm_{int(sx)}",
                0.014,
                (1.10, 0.45, 0.95),
                (px, py, pz),
                (18, sx * -18, sx * -15),
                mat_skin,
                12,
                8,
            )
        )
        # 5 chunky pale digging claws fanning downward-forward
        for ci in range(5):
            t = (ci - 2.0) / 2.0
            cx = px + t * 0.0105 + sx * 0.002
            cz = pz - 0.010 - (1.0 - abs(t)) * 0.003
            cy = py + 0.008
            parts.append(
                add_uv_sphere_part(
                    f"MoleClaw_{int(sx)}_{ci}",
                    0.0026,
                    (0.75, 0.75, 2.55),
                    (cx, cy, cz),
                    (38, 0, sx * -12),
                    mat_claw,
                    8,
                    5,
                )
            )

    # Tucked rear haunches + pale hind feet + toes
    for sx in (-1.0, 1.0):
        parts.append(
            add_uv_sphere_part(
                f"MoleHaunch_{int(sx)}",
                0.022,
                (0.95, 1.05, 0.95),
                (sx * 0.026, 0.006, 0.062),
                (-15, 0, sx * 12),
                mat_fur,
                10,
                8,
            )
        )
        fx = sx * 0.028
        fy = 0.028
        fz = 0.056
        parts.append(
            add_uv_sphere_part(
                f"MoleFoot_{int(sx)}",
                0.010,
                (0.90, 1.25, 0.55),
                (fx, fy, fz),
                (-22, 0, sx * 15),
                mat_skin,
                10,
                6,
            )
        )
        for ti in range(4):
            t = (ti - 1.5) / 1.5
            parts.append(
                add_uv_sphere_part(
                    f"MoleToe_{int(sx)}_{ti}",
                    0.0022,
                    (0.7, 1.8, 0.7),
                    (fx + t * 0.006, fy + 0.010, fz + 0.002),
                    (-10, 0, sx * 10),
                    mat_claw,
                    6,
                    4,
                )
            )

    # Stubby tapered tail curled forward near bottom
    parts.append(add_uv_sphere_part("MoleTail", 0.007, (0.72, 2.2, 0.68), (-0.006, 0.004, 0.036), (-22, 0, 18), mat_fur, 10, 6))

    bpy.ops.object.select_all(action="DESELECT")
    for p in parts:
        p.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    mole = bpy.context.active_object
    mole.name = "MoleSpecimen"
    mole.data.name = "MoleSpecimen"
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    set_smooth(mole)
    return mole


def build_cloth_lid(tex_path: Path) -> bpy.types.Object:
    """Pleated blue-and-white gingham cloth cap + twisted hemp twine & front bow."""
    mat_cloth = make_gingham_material(tex_path)
    mat_twine = make_twine_material()

    # Draped pleated cloth skirt over mouth (z = 0.236 .. 0.300 m)
    bm = bmesh.new()
    segs = 36
    rings_n = 9
    r_top = 0.056
    z_top = 0.299
    rings = []
    arc_dists: list[list[float]] = []

    for k in range(rings_n):
        t = k / (rings_n - 1)  # 0=center-ish top, 1=drooping hem
        ring = []
        row_arc = []
        for i in range(segs):
            a = 2.0 * math.pi * i / segs
            # Square-ish cloth corners (4 corner pleats drooping lower)
            corner = abs(math.cos(2.0 * a))
            pleat = math.sin(10.0 * a) * 0.0038 + math.sin(6.0 * a) * 0.0025
            if t < 0.32:
                # Flat domed top cap
                rt = (t / 0.32) * r_top
                r = rt
                z = z_top - 0.005 * (t / 0.32) ** 2
            elif t < 0.56:
                # Cinched waist at twine (z ~ 0.262)
                s = (t - 0.32) / 0.24
                r = r_top + s * 0.006 + pleat * s * 0.7
                z = 0.294 - s * 0.032
            else:
                # Flared pleated skirt hanging down
                s = (t - 0.56) / 0.44
                r = 0.062 + s * 0.015 + pleat * (1.0 + s * 0.9)
                droop = 0.028 + 0.014 * corner
                z = 0.262 - s * droop
            co = Vector((math.cos(a) * r, math.sin(a) * r, z))
            ring.append(bm.verts.new(co))
            if k == 0:
                row_arc.append(math.hypot(co.x, co.y))
            else:
                prev_co = rings[k - 1][i].co
                row_arc.append(arc_dists[k - 1][i] + (co - prev_co).length)
        rings.append(ring)
        arc_dists.append(row_arc)

    apex = bm.verts.new((0.0, 0.0, 0.300))
    vert_uv_map: dict[bmesh.types.BMVert, tuple[float, float]] = {apex: (0.5, 0.5)}
    uv_scale = 4.4
    for k in range(rings_n):
        for i in range(segs):
            a = 2.0 * math.pi * i / segs
            r_flat = arc_dists[k][i]
            vert_uv_map[rings[k][i]] = (0.5 + math.cos(a) * r_flat * uv_scale, 0.5 + math.sin(a) * r_flat * uv_scale)

    for i in range(segs):
        j = (i + 1) % segs
        bm.faces.new((apex, rings[0][i], rings[0][j]))
    for k in range(len(rings) - 1):
        r0 = rings[k]
        r1 = rings[k + 1]
        for i in range(segs):
            j = (i + 1) % segs
            bm.faces.new((r0[i], r0[j], r1[j], r1[i]))

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    uv_layer = bm.loops.layers.uv.new("UVMap")
    for face in bm.faces:
        for loop in face.loops:
            # Radial arc-length UV projection preserves square gingham checks on hanging skirt
            loop[uv_layer].uv = vert_uv_map.get(loop.vert, (0.5, 0.5))

    mesh = bpy.data.meshes.new("ClothCap")
    bm.to_mesh(mesh)
    bm.free()
    cloth = bpy.data.objects.new("ClothCap", mesh)
    bpy.context.scene.collection.objects.link(cloth)
    solid = cloth.modifiers.new("Solidify", "SOLIDIFY")
    solid.thickness = 0.0022
    bpy.context.view_layer.objects.active = cloth
    bpy.ops.object.modifier_apply(modifier=solid.name)
    set_smooth(cloth)
    cloth.data.materials.append(mat_cloth)

    # Hemp twine double wrap around cinched neck
    twine_parts: list[bpy.types.Object] = []
    for k, z_off in enumerate((0.263, 0.2585)):
        bpy.ops.mesh.primitive_torus_add(
            major_radius=0.0622,
            minor_radius=0.0032,
            major_segments=28,
            minor_segments=8,
            location=(0.0, 0.0, z_off),
        )
        t_obj = bpy.context.active_object
        t_obj.name = f"TwineRing_{k}"
        t_obj.rotation_euler = (math.radians(1.5 if k == 0 else -1.2), 0.0, 0.0)
        bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
        set_smooth(t_obj)
        t_obj.data.materials.append(mat_twine)
        twine_parts.append(t_obj)

    # Bow knot + two loops + two dangling tails on front (+Y Blender -> -Z Godot)
    curve_data = bpy.data.curves.new("TwineBowCurve", type="CURVE")
    curve_data.dimensions = "3D"
    curve_data.bevel_depth = 0.0029
    curve_data.bevel_resolution = 2
    curve_data.resolution_u = 8

    splines_pts = [
        # Left bow loop
        [(0.0, 0.064, 0.261), (-0.018, 0.072, 0.273), (-0.032, 0.074, 0.266), (-0.016, 0.068, 0.256), (0.0, 0.064, 0.261)],
        # Right bow loop
        [(0.0, 0.064, 0.261), (0.018, 0.072, 0.275), (0.033, 0.074, 0.266), (0.016, 0.068, 0.256), (0.0, 0.064, 0.261)],
        # Left tail
        [(0.0, 0.065, 0.260), (-0.008, 0.072, 0.246), (-0.014, 0.074, 0.232)],
        # Right tail
        [(0.0, 0.065, 0.260), (0.011, 0.074, 0.245), (0.022, 0.078, 0.230)],
    ]
    for pts in splines_pts:
        sp = curve_data.splines.new("POLY")
        sp.points.add(len(pts) - 1)
        for i, (x, y, z) in enumerate(pts):
            sp.points[i].co = (x, y, z, 1.0)
    bow_curve = bpy.data.objects.new("TwineBow", curve_data)
    bpy.context.scene.collection.objects.link(bow_curve)
    bpy.ops.object.select_all(action="DESELECT")
    bow_curve.select_set(True)
    bpy.context.view_layer.objects.active = bow_curve
    bpy.ops.object.convert(target="MESH")
    bow = bpy.context.active_object
    set_smooth(bow)
    bow.data.materials.append(mat_twine)
    twine_parts.append(bow)

    # Join cloth + twine into single ClothLid object (preserves both materials)
    bpy.ops.object.select_all(action="DESELECT")
    cloth.select_set(True)
    for tp in twine_parts:
        tp.select_set(True)
    bpy.context.view_layer.objects.active = cloth
    bpy.ops.object.join()
    lid = bpy.context.active_object
    lid.name = "ClothLid"
    lid.data.name = "ClothLid"
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return lid


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    TEX_DIR.mkdir(parents=True, exist_ok=True)
    clear_scene()

    gingham_path = TEX_DIR / "krotovuha_gingham.png"
    generate_gingham_texture(gingham_path, size=512)

    jar = build_jar_glass(make_glass_material())
    liq = build_amber_liquid(make_amber_liquid_material())
    mole = build_mole_specimen()
    lid = build_cloth_lid(gingham_path)

    total_tris = sum(count_tris(o) for o in (jar, liq, mole, lid))
    print(
        f"[krotovuha] JarGlass={count_tris(jar)}, AmberLiquid={count_tris(liq)}, "
        f"MoleSpecimen={count_tris(mole)}, ClothLid={count_tris(lid)}, Total={total_tris} tris"
    )

    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND_PATH.resolve()))
    bpy.ops.export_scene.gltf(
        filepath=str(GLB_PATH.resolve()),
        export_format="GLB",
        export_yup=True,
        export_texcoords=True,
        export_normals=True,
        export_materials="EXPORT",
    )
    print(f"[krotovuha] exported {GLB_PATH}")


if __name__ == "__main__":
    main()
