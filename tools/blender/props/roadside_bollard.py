"""Procedural post-Soviet roadside bollard mesh for Godot 4 (Blender 5.x)."""

from __future__ import annotations

import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector

REPO_ROOT: Path = Path(__file__).resolve().parents[3]
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from tools.blender.common.exporter import clean_scene, export_godot_glb  # noqa: E402

SLUG: str = "roadside_bollard"
OUT_DIR: Path = REPO_ROOT / "assets" / "models" / SLUG
OUTPUT_GLB: Path = OUT_DIR / f"{SLUG}.glb"
MANIFEST_PATH: Path = OUT_DIR / "asset_manifest.json"
SEGMENTS: int = 20
TOTAL_HEIGHT: float = 0.95

# Profile rings: (radius_m, z_m) from ground Z=0 to domed cap top
PROFILE: list[tuple[float, float]] = [
    (0.072, 0.000),  # base flange bottom
    (0.072, 0.022),  # flange rim
    (0.066, 0.032),  # flange bevel
    (0.055, 0.055),  # collar to shaft
    (0.055, 0.240),  # shaft band 1
    (0.055, 0.450),  # shaft band 2
    (0.055, 0.660),  # shaft band 3
    (0.055, 0.875),  # shaft top under cap
    (0.062, 0.885),  # cap overhang bottom
    (0.064, 0.902),  # cap rim
    (0.056, 0.922),  # dome ring 1
    (0.036, 0.940),  # dome ring 2
    (0.014, 0.948),  # dome ring 3
]


def build_bollard() -> bpy.types.Object:
    """Create single manifold bollard with cylindrical UVs for horizontal stripes."""
    bm = bmesh.new()
    rings: list[list[bmesh.types.BMVert]] = []

    for radius, z_pos in PROFILE:
        ring: list[bmesh.types.BMVert] = []
        for i in range(SEGMENTS):
            angle = (2.0 * math.pi * i) / SEGMENTS
            x_pos = radius * math.cos(angle)
            y_pos = radius * math.sin(angle)
            ring.append(bm.verts.new((x_pos, y_pos, z_pos)))
        rings.append(ring)

    # Side quads
    for r_idx in range(len(rings) - 1):
        curr_ring = rings[r_idx]
        next_ring = rings[r_idx + 1]
        for i in range(SEGMENTS):
            j = (i + 1) % SEGMENTS
            bm.faces.new((curr_ring[i], curr_ring[j], next_ring[j], next_ring[i]))

    # Cap bottom and dome apex
    bottom_center = bm.verts.new((0.0, 0.0, 0.0))
    top_center = bm.verts.new((0.0, 0.0, TOTAL_HEIGHT))
    for i in range(SEGMENTS):
        j = (i + 1) % SEGMENTS
        bm.faces.new((bottom_center, rings[0][j], rings[0][i]))
        bm.faces.new((rings[-1][i], rings[-1][j], top_center))

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    # Cylindrical UV projection prevents stripe tilt/breaks from Smart UV islands
    uv_layer = bm.loops.layers.uv.new("UVMap")
    for face in bm.faces:
        raw_u: list[float] = []
        for loop in face.loops:
            co: Vector = loop.vert.co
            u_val = (math.atan2(co.y, co.x) / (2.0 * math.pi)) + 0.5
            raw_u.append(u_val)
        crosses_seam = (max(raw_u) - min(raw_u)) > 0.5
        for loop, u_val in zip(face.loops, raw_u):
            if crosses_seam and u_val < 0.25:
                u_val += 1.0
            v_val = max(0.0, min(1.0, loop.vert.co.z / TOTAL_HEIGHT))
            loop[uv_layer].uv = (u_val, v_val)

    mesh = bpy.data.meshes.new("RoadsideBollardMesh")
    bm.to_mesh(mesh)
    bm.free()

    for poly in mesh.polygons:
        poly.use_smooth = True

    obj = bpy.data.objects.new("RoadsideBollard", mesh)
    bpy.context.collection.objects.link(obj)
    obj.location = (0.0, 0.0, 0.0)
    obj.scale = (1.0, 1.0, 1.0)
    return obj


def write_manifest(obj: bpy.types.Object) -> None:
    """Write BellaSDK asset_manifest.json for /3d QA gate."""
    mesh: bpy.types.Mesh = obj.data
    mesh.calc_loop_triangles()
    tri_count = len(mesh.loop_triangles)
    dims = obj.dimensions
    manifest = {
        "slug": SLUG,
        "source": "procedural_bpy",
        "glb": f"assets/models/{SLUG}/{SLUG}.glb",
        "material": f"assets/materials/{SLUG}/{SLUG}.gdshader",
        "tri_count": tri_count,
        "tri_budget": 2000,
        "uv_layers": len(mesh.uv_layers),
        "dimensions_m": {
            "x": round(float(dims.x), 4),
            "y": round(float(dims.y), 4),
            "z": round(float(dims.z), 4),
        },
        "collision_hint": "CylinderShape3D(radius=0.064, height=0.95)",
        "layer": "Layer 1 Environment",
    }
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"[Manifest] Wrote {MANIFEST_PATH} (tris={tri_count}, uv_layers={len(mesh.uv_layers)})")


def main() -> None:
    """Clean scene, build bollard, write manifest, export Godot GLB."""
    clean_scene()
    obj = build_bollard()
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    write_manifest(obj)
    export_godot_glb(OUTPUT_GLB, export_animations=False)


if __name__ == "__main__":
    main()
