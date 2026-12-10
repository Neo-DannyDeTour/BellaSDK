"""Reusable bmesh and GLB export helpers for modular Godot 4 level prefabs.

Conventions:
- Units: meters (1 Blender unit = 1 Godot meter).
- Pivot: bottom-center (min_z = 0.0 in Blender -> min_y = 0.0 in Godot with +Y up).
- Materials: single placeholder material slot; no images embedded in GLBs.
- Blender 5.x compatible (no deprecated use_auto_smooth).
"""

from __future__ import annotations

import math
from pathlib import Path
from typing import Iterable, Sequence

import bmesh
import bpy
from mathutils import Matrix, Vector


def clean_scene() -> None:
    """Clear all objects and purge orphan data blocks."""
    if bpy.context.object and bpy.context.object.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")

    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj, do_unlink=True)

    for collection in (
        bpy.data.meshes,
        bpy.data.materials,
        bpy.data.textures,
        bpy.data.images,
        bpy.data.armatures,
        bpy.data.actions,
        bpy.data.curves,
        bpy.data.lights,
        bpy.data.cameras,
    ):
        for block in list(collection):
            collection.remove(block)


def get_placeholder_material(name: str = "PrefabMat") -> bpy.types.Material:
    """Return a single lightweight textureless material for surface slot 0."""
    mat = bpy.data.materials.get(name)
    if mat is None:
        mat = bpy.data.materials.new(name=name)
        mat.use_nodes = False
        mat.diffuse_color = (0.7, 0.7, 0.7, 1.0)
    return mat


def sample_arc(
    cx: float,
    cy: float,
    radius: float,
    start_rad: float,
    end_rad: float,
    segments: int,
) -> list[tuple[float, float]]:
    """Sample `segments + 1` points along a circular arc from `start_rad` to `end_rad`."""
    if segments < 1:
        raise ValueError("segments must be >= 1")
    pts: list[tuple[float, float]] = []
    for i in range(segments + 1):
        t = i / segments
        ang = start_rad + (end_rad - start_rad) * t
        pts.append((cx + radius * math.cos(ang), cy + radius * math.sin(ang)))
    return pts


def _map_2d_to_3d(u: float, v: float, w: float, axis: str) -> tuple[float, float, float]:
    """Map 2D profile (u, v) + extrude coordinate w to 3D (x, y, z)."""
    if axis == "Y":
        return (u, w, v)
    if axis == "Z":
        return (u, v, w)
    if axis == "X":
        return (w, u, v)
    raise ValueError(f"Unsupported extrude axis: {axis}")


def extrude_profile(
    bm: bmesh.types.BMesh,
    profile_2d: Sequence[tuple[float, float]],
    depth: float,
    axis: str = "Y",
    center_axis: bool = True,
    cap: bool = True,
) -> list[bmesh.types.BMFace]:
    """Extrude a closed 2D polygon along `axis` by `depth` and return created faces.

    Axis mapping:
    - axis="Y": profile is (x, z), extruded along Y.
    - axis="Z": profile is (x, y), extruded along Z.
    - axis="X": profile is (y, z), extruded along X.
    """
    n = len(profile_2d)
    if n < 3:
        raise ValueError("profile_2d must contain at least 3 points")

    w0 = -0.5 * depth if center_axis else 0.0
    w1 = 0.5 * depth if center_axis else depth

    front_verts = [bm.verts.new(_map_2d_to_3d(u, v, w0, axis)) for (u, v) in profile_2d]
    back_verts = [bm.verts.new(_map_2d_to_3d(u, v, w1, axis)) for (u, v) in profile_2d]

    created: list[bmesh.types.BMFace] = []
    for i in range(n):
        j = (i + 1) % n
        created.append(bm.faces.new((front_verts[i], front_verts[j], back_verts[j], back_verts[i])))

    if cap:
        created.append(bm.faces.new(front_verts))
        created.append(bm.faces.new(list(reversed(back_verts))))

    bmesh.ops.recalc_face_normals(bm, faces=created)
    return created


def lathe_profile(
    bm: bmesh.types.BMesh,
    profile_rz: Sequence[tuple[float, float]],
    segments: int = 16,
    angle_rad: float = 2.0 * math.pi,
    start_rad: float = 0.0,
    cap_ends: bool = True,
    closed_profile: bool = False,
) -> list[bmesh.types.BMFace]:
    """Revolve a 2D `(radius, z)` profile around the Z axis.

    Handles full 360-degree seamless wraps, partial sweeps with optional end caps,
    and automatic pole collapse where `abs(radius) < 1e-6`.
    """
    if segments < 1 or len(profile_rz) < 2:
        raise ValueError("lathe_profile requires segments >= 1 and >= 2 profile points")

    full_circle = abs(abs(angle_rad) - 2.0 * math.pi) < 1e-5
    ring_count = segments if full_circle else segments + 1
    eps = 1e-6

    rings: list[list[bmesh.types.BMVert]] = []
    pole_verts: dict[int, bmesh.types.BMVert] = {}

    for p_idx, (r, z) in enumerate(profile_rz):
        if abs(r) < eps:
            pole_verts[p_idx] = bm.verts.new((0.0, 0.0, z))

    for s in range(ring_count):
        ang = start_rad + angle_rad * (s / segments)
        ca = math.cos(ang)
        sa = math.sin(ang)
        ring: list[bmesh.types.BMVert] = []
        for p_idx, (r, z) in enumerate(profile_rz):
            if p_idx in pole_verts:
                ring.append(pole_verts[p_idx])
            else:
                ring.append(bm.verts.new((r * ca, r * sa, z)))
        rings.append(ring)

    created: list[bmesh.types.BMFace] = []
    p_edges = len(profile_rz) if closed_profile else len(profile_rz) - 1
    n_p = len(profile_rz)

    for s in range(segments):
        r0 = rings[s]
        r1 = rings[(s + 1) % ring_count]
        for p in range(p_edges):
            p_next = (p + 1) % n_p
            v00, v01 = r0[p], r0[p_next]
            v10, v11 = r1[p], r1[p_next]
            verts = []
            for v in (v00, v10, v11, v01):
                if not verts or verts[-1] != v:
                    verts.append(v)
            if len(verts) >= 3 and verts[0] == verts[-1]:
                verts.pop()
            if len(set(verts)) >= 3:
                try:
                    created.append(bm.faces.new(verts))
                except ValueError:
                    pass

    if not full_circle and cap_ends and len(profile_rz) >= 3:
        start_cap = list(dict.fromkeys(rings[0]))
        end_cap = list(dict.fromkeys(reversed(rings[-1])))
        if len(start_cap) >= 3:
            try:
                created.append(bm.faces.new(start_cap))
            except ValueError:
                pass
        if len(end_cap) >= 3:
            try:
                created.append(bm.faces.new(end_cap))
            except ValueError:
                pass

    bmesh.ops.recalc_face_normals(bm, faces=created)
    return created


def add_box(
    bm: bmesh.types.BMesh,
    size_xyz: tuple[float, float, float],
    center_xyz: tuple[float, float, float] = (0.0, 0.0, 0.0),
) -> list[bmesh.types.BMFace]:
    """Add an axis-aligned box into `bm`."""
    sx, sy, sz = size_xyz
    cx, cy, cz = center_xyz
    mat = Matrix.Translation((cx, cy, cz)) @ Matrix.Diagonal((sx, sy, sz, 1.0))
    ret = bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
    verts = set(ret["verts"])
    return [f for f in bm.faces if all(v in verts for v in f.verts)]


def apply_box_uv(bm: bmesh.types.BMesh, scale: float = 1.0) -> None:
    """Assign clean cubic box-projected UVs (1m = `scale` UV units) to all loops."""
    uv_layer = bm.loops.layers.uv.verify()
    bm.faces.ensure_lookup_table()
    for face in bm.faces:
        n = face.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in face.loops:
            co = loop.vert.co
            if az >= ax and az >= ay:
                u, v = co.x, co.y
            elif ax >= ay and ax >= az:
                u, v = co.y, co.z
            else:
                u, v = co.x, co.z
            loop[uv_layer].uv = (u * scale, v * scale)


def apply_auto_smooth(bm: bmesh.types.BMesh, smooth_angle_deg: float = 35.0) -> None:
    """Apply flat or angle-based smooth shading in bmesh (Blender 5.x safe)."""
    if smooth_angle_deg <= 0.0:
        for face in bm.faces:
            face.smooth = False
        for edge in bm.edges:
            edge.smooth = False
        return

    threshold = math.radians(smooth_angle_deg)
    for face in bm.faces:
        face.smooth = True
    for edge in bm.edges:
        if len(edge.link_faces) == 2:
            edge.smooth = edge.calc_face_angle(math.pi) <= threshold
        else:
            edge.smooth = False


def shift_bm_bottom_center(bm: bmesh.types.BMesh, center_xy: bool = True) -> None:
    """Translate bmesh vertices so min_z == 0.0 (and XY bbox centered if `center_xy`)."""
    if not bm.verts:
        return
    xs = [v.co.x for v in bm.verts]
    ys = [v.co.y for v in bm.verts]
    zs = [v.co.z for v in bm.verts]
    dx = -0.5 * (min(xs) + max(xs)) if center_xy else 0.0
    dy = -0.5 * (min(ys) + max(ys)) if center_xy else 0.0
    dz = -min(zs)
    if abs(dx) > 1e-7 or abs(dy) > 1e-7 or abs(dz) > 1e-7:
        bmesh.ops.translate(bm, verts=list(bm.verts), vec=Vector((dx, dy, dz)))


def apply_transforms(obj: bpy.types.Object) -> None:
    """Bake object transform matrix into its mesh data and reset matrix_world to identity."""
    if obj.type != "MESH" or obj.data is None:
        return
    if obj.matrix_world != Matrix.Identity(4):
        obj.data.transform(obj.matrix_world)
        obj.matrix_world = Matrix.Identity(4)


def origin_bottom_center(obj: bpy.types.Object, center_xy: bool = True) -> None:
    """Move mesh vertices so origin is at bottom-center (min_z = 0.0)."""
    apply_transforms(obj)
    mesh: bpy.types.Mesh = obj.data
    if not mesh.vertices:
        return
    xs = [v.co.x for v in mesh.vertices]
    ys = [v.co.y for v in mesh.vertices]
    zs = [v.co.z for v in mesh.vertices]
    dx = -0.5 * (min(xs) + max(xs)) if center_xy else 0.0
    dy = -0.5 * (min(ys) + max(ys)) if center_xy else 0.0
    dz = -min(zs)
    if abs(dx) > 1e-7 or abs(dy) > 1e-7 or abs(dz) > 1e-7:
        mesh.transform(Matrix.Translation((dx, dy, dz)))
    mesh.update()


def create_mesh_object(
    bm: bmesh.types.BMesh,
    name: str = "Mesh",
    smooth_angle_deg: float = 35.0,
    center_xy: bool = True,
    uv_scale: float = 1.0,
) -> bpy.types.Object:
    """Finalize `bm` into a scene-linked mesh object ready for prefab GLB export."""
    bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    shift_bm_bottom_center(bm, center_xy=center_xy)
    apply_box_uv(bm, scale=uv_scale)
    apply_auto_smooth(bm, smooth_angle_deg=smooth_angle_deg)

    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()

    mesh.materials.clear()
    mesh.materials.append(get_placeholder_material())
    mesh.update()

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def count_tris(obj: bpy.types.Object) -> int:
    """Return exact triangulated face count for a mesh object."""
    depsgraph = bpy.context.evaluated_depsgraph_get()
    eval_obj = obj.evaluated_get(depsgraph)
    mesh = eval_obj.to_mesh()
    try:
        mesh.calc_loop_triangles()
        return len(mesh.loop_triangles)
    finally:
        eval_obj.to_mesh_clear()


def export_prefab_glb(
    obj: bpy.types.Object,
    out_path: Path | str,
    center_xy: bool = True,
) -> tuple[Path, int]:
    """Export a single prefab mesh object as a lightweight Godot 4 GLB (+Y up, no images)."""
    dest = Path(out_path).resolve()
    dest.parent.mkdir(parents=True, exist_ok=True)

    origin_bottom_center(obj, center_xy=center_xy)
    if not obj.data.materials:
        obj.data.materials.append(get_placeholder_material())

    tris = count_tris(obj)

    for o in bpy.context.scene.objects:
        o.select_set(o == obj)
    bpy.context.view_layer.objects.active = obj

    bpy.ops.export_scene.gltf(
        filepath=str(dest),
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=True,
        export_materials="EXPORT",
        export_animations=False,
        export_cameras=False,
        export_lights=False,
        export_normals=True,
        export_texcoords=True,
        export_tangents=False,
    )
    return dest, tris
