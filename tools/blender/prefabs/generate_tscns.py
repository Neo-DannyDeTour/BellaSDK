"""Data-driven Godot 4 .tscn emitter for modular level prefabs (Waves 1-6).

Generates StaticBody3D prefab wrappers referencing a lightweight GLB PackedScene
with [editable path="Model"] + surface_material_override/0 pointing to a shared
res://prefabs/materials/*.tres resource, plus convex/primitive colliders only
(BoxShape3D, CylinderShape3D, ConvexPolygonShape3D; never ConcavePolygonShape3D).
"""

from __future__ import annotations

from dataclasses import dataclass, field
import math
from pathlib import Path
from typing import Iterable, Sequence, Union

REPO_ROOT: Path = Path(__file__).resolve().parents[3]

MATERIAL_PATHS: dict[str, str] = {
    "grid_grey": "res://prefabs/materials/prefab_grid_grey.tres",
    "gothic_stone": "res://prefabs/materials/prefab_gothic_stone.tres",
    "accent_orange": "res://prefabs/materials/prefab_accent_orange.tres",
    "mep_dark": "res://prefabs/materials/prefab_mep_dark.tres",
}


def slug_to_pascal(slug: str) -> str:
    """Convert snake_case prefab slug to PascalCase Godot node name."""
    return "".join(part.capitalize() for part in slug.split("_") if part)


def blender_to_godot(x: float, y: float, z: float) -> tuple[float, float, float]:
    """Convert Blender Z-up coordinates (X, Y, Z) to Godot Y-up (X, Z, -Y)."""
    return (x, z, -y)


def _fmt(val: float) -> str:
    """Format a float cleanly for Godot .tscn serialization."""
    if abs(val) < 1e-6:
        return "0"
    rounded = round(val, 5)
    if abs(rounded - round(rounded)) < 1e-5:
        return str(int(round(rounded)))
    return f"{rounded:.5f}".rstrip("0").rstrip(".")


def _transform_str(pos: tuple[float, float, float], rot_y_deg: float = 0.0) -> str | None:
    """Build Transform3D string for position + optional Y rotation, or None if identity."""
    px, py, pz = pos
    is_zero_pos = abs(px) < 1e-6 and abs(py) < 1e-6 and abs(pz) < 1e-6
    is_zero_rot = abs(rot_y_deg) < 1e-6
    if is_zero_pos and is_zero_rot:
        return None
    rad = math.radians(rot_y_deg)
    c = math.cos(rad)
    s = math.sin(rad)
    # Basis rotated around +Y by rad: X=(c, 0, -s), Y=(0, 1, 0), Z=(s, 0, c)
    # Godot Transform3D serializes row-major basis: (bx.x, by.x, bz.x, bx.y, by.y, bz.y, bx.z, by.z, bz.z, ox, oy, oz)
    vals = (c, 0.0, s, 0.0, 1.0, 0.0, -s, 0.0, c, px, py, pz)
    return "Transform3D(" + ", ".join(_fmt(v) for v in vals) + ")"


@dataclass(frozen=True)
class BoxCollider:
    """Axis-aligned or Y-rotated BoxShape3D collider in Godot space."""

    name: str
    size: tuple[float, float, float]
    pos: tuple[float, float, float] = (0.0, 0.0, 0.0)
    rot_y_deg: float = 0.0


@dataclass(frozen=True)
class CylinderCollider:
    """Vertical CylinderShape3D collider in Godot space."""

    name: str
    radius: float
    height: float
    pos: tuple[float, float, float] = (0.0, 0.0, 0.0)


@dataclass(frozen=True)
class ConvexCollider:
    """ConvexPolygonShape3D collider from Godot-space 3D points."""

    name: str
    points: tuple[tuple[float, float, float], ...]
    pos: tuple[float, float, float] = (0.0, 0.0, 0.0)
    rot_y_deg: float = 0.0


ColliderSpec = Union[BoxCollider, CylinderCollider, ConvexCollider]


@dataclass(frozen=True)
class PrefabTscnSpec:
    """Declarative specification for one GLB-backed StaticBody3D prefab .tscn."""

    slug: str
    category: str
    material: str
    colliders: Sequence[ColliderSpec]
    mesh_name: str = "Mesh"
    root_name: str = ""
    glb_res_path: str = ""
    out_tscn_path: Path | None = None

    def resolved_root_name(self) -> str:
        return self.root_name or slug_to_pascal(self.slug)

    def resolved_glb_res(self) -> str:
        if self.glb_res_path:
            return self.glb_res_path
        return f"res://assets/models/prefabs/{self.category}/{self.slug}.glb"

    def resolved_material_res(self) -> str:
        if self.material.startswith("res://"):
            return self.material
        if self.material not in MATERIAL_PATHS:
            raise KeyError(f"Unknown prefab material key: {self.material}")
        return MATERIAL_PATHS[self.material]

    def resolved_out_path(self) -> Path:
        if self.out_tscn_path is not None:
            return self.out_tscn_path
        return REPO_ROOT / "prefabs" / self.category / f"{self.slug}.tscn"


def render_prefab_tscn(spec: PrefabTscnSpec) -> str:
    """Render a Godot 4 .tscn string for `spec` with deduplicated primitive shapes."""
    if not spec.colliders:
        raise ValueError(f"{spec.slug}: must define at least one collider")

    glb_res = spec.resolved_glb_res()
    mat_res = spec.resolved_material_res()
    root_name = spec.resolved_root_name()

    # Deduplicate identical BoxShape3D / CylinderShape3D sub_resources for low memory.
    sub_defs: list[tuple[str, str, list[str]]] = []  # (sub_id, type_name, prop_lines)
    shape_key_to_id: dict[tuple, str] = {}
    col_shape_ids: list[str] = []

    for idx, col in enumerate(spec.colliders):
        if isinstance(col, BoxCollider):
            key = ("Box", tuple(round(v, 5) for v in col.size))
            if key not in shape_key_to_id:
                sub_id = f"BoxShape3D_{len(sub_defs)}"
                sx, sy, sz = col.size
                sub_defs.append((sub_id, "BoxShape3D", [f"size = Vector3({_fmt(sx)}, {_fmt(sy)}, {_fmt(sz)})"]))
                shape_key_to_id[key] = sub_id
            col_shape_ids.append(shape_key_to_id[key])
        elif isinstance(col, CylinderCollider):
            key = ("Cyl", round(col.radius, 5), round(col.height, 5))
            if key not in shape_key_to_id:
                sub_id = f"CylinderShape3D_{len(sub_defs)}"
                sub_defs.append(
                    (
                        sub_id,
                        "CylinderShape3D",
                        [f"height = {_fmt(col.height)}", f"radius = {_fmt(col.radius)}"],
                    )
                )
                shape_key_to_id[key] = sub_id
            col_shape_ids.append(shape_key_to_id[key])
        elif isinstance(col, ConvexCollider):
            sub_id = f"ConvexPolygonShape3D_{idx}"
            flat_coords: list[str] = []
            for x, y, z in col.points:
                flat_coords.extend((_fmt(x), _fmt(y), _fmt(z)))
            sub_defs.append(
                (
                    sub_id,
                    "ConvexPolygonShape3D",
                    [f"points = PackedVector3Array({', '.join(flat_coords)})"],
                )
            )
            col_shape_ids.append(sub_id)
        else:
            raise TypeError(f"Unsupported collider type: {type(col)}")

    load_steps = 1 + 2 + len(sub_defs)  # 2 ext_resources + sub_resources + scene
    lines: list[str] = [f"[gd_scene load_steps={load_steps} format=3]", ""]
    lines.append(f'[ext_resource type="PackedScene" path="{glb_res}" id="1_model"]')
    lines.append(f'[ext_resource type="Material" path="{mat_res}" id="2_mat"]')
    lines.append("")

    for sub_id, sub_type, prop_lines in sub_defs:
        lines.append(f'[sub_resource type="{sub_type}" id="{sub_id}"]')
        lines.extend(prop_lines)
        lines.append("")

    lines.append(f'[node name="{root_name}" type="StaticBody3D"]')
    lines.append("collision_layer = 1")
    lines.append("collision_mask = 0")
    lines.append("")

    lines.append('[node name="Model" parent="." instance=ExtResource("1_model")]')
    lines.append("")

    lines.append(f'[node name="{spec.mesh_name}" parent="Model" index="0"]')
    lines.append("layers = 1")
    lines.append('surface_material_override/0 = ExtResource("2_mat")')
    lines.append("")

    for col, sub_id in zip(spec.colliders, col_shape_ids):
        node_name = col.name if col.name.startswith("Col") else f"Col{col.name}"
        lines.append(f'[node name="{node_name}" type="CollisionShape3D" parent="."]')
        rot_y = getattr(col, "rot_y_deg", 0.0)
        xform = _transform_str(col.pos, rot_y)
        if xform is not None:
            lines.append(f"transform = {xform}")
        lines.append(f'shape = SubResource("{sub_id}")')
        lines.append("")

    lines.append('[editable path="Model"]')
    return "\n".join(lines) + "\n"


def write_prefab_tscn(spec: PrefabTscnSpec) -> Path:
    """Write a single prefab .tscn file to disk and return its path."""
    out_path = spec.resolved_out_path()
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(render_prefab_tscn(spec), encoding="utf-8")
    return out_path


def write_prefab_batch(specs: Iterable[PrefabTscnSpec]) -> list[Path]:
    """Write a batch of prefab .tscn files and return the written paths."""
    return [write_prefab_tscn(spec) for spec in specs]
