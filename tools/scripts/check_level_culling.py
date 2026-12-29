#!/usr/bin/env python3
"""Audit playable Godot level scenes (.tscn) for distance culling and fade coverage.

Uses only Python 3 standard library modules and runs without launching Godot.

Checks performed on target `.tscn` files:
1. Every ``Decal`` node enables ``distance_fade_enabled = true`` unless opted out
   via ``no_auto_cull`` / ``ignore_auto_culling`` / ``culling_exempt`` groups or
   ``metadata/no_auto_cull = true``.
2. Every non-directional local light (``OmniLight3D``, ``SpotLight3D``) enables
   ``distance_fade_enabled = true`` unless opted out via
   ``ignore_global_video_settings`` or culling opt-out groups/metadata.
   ``DirectionalLight3D`` nodes are never flagged.
3. Every non-structural, non-exempt ``MeshInstance3D`` backed by a small/medium
   inline primitive ``SubResource`` (max extent <= 12m) sets a positive
   ``visibility_range_end``.
4. Playable level scenes with static meshes or instanced props contain explicit
   ``visibility_range_end`` entries (preventing unbaked levels from landing).
"""

from __future__ import annotations

import argparse
import re
import sys
from dataclasses import dataclass
from pathlib import Path

DEFAULT_PLAYABLE_LEVELS: tuple[str, ...] = (
    "levels/game_test.tscn",
    "levels/vistest_game.tscn",
    "levels/testbed.tscn",
)

EXCLUDED_DIRS = frozenset({"addons", ".godot", ".git"})

CULL_EXEMPT_GROUPS = frozenset({"no_auto_cull", "ignore_auto_culling", "culling_exempt"})
LIGHT_EXEMPT_GROUPS = CULL_EXEMPT_GROUPS | frozenset({"ignore_global_video_settings"})

STRUCTURAL_NAME_TOKENS: tuple[str, ...] = (
    "floor",
    "wall",
    "ceiling",
    "roof",
    "ground",
    "terrain",
    "silo",
    "shaft",
    "vault",
    "arch",
    "bridge",
    "stair",
    "ramp",
    "tunnel",
    "road",
    "slab",
    "shell",
    "deck",
    "foundation",
    "building",
    "structure",
    "sky",
    "water",
    "ocean",
    "corridor",
    "hallway",
    "arena",
    "room",
    "pillar",
    "column",
)

INTERACTIVE_NAME_TOKENS: tuple[str, ...] = (
    "player",
    "npc",
    "enemy",
    "weapon",
    "door",
    "elevator",
    "mirror",
    "monitor",
    "screen",
    "button",
    "lever",
    "valve",
    "switch",
    "recharger",
    "pickable",
    "pickup",
    "trigger",
    "checkpoint",
    "camera",
    "label3d",
)

PRIMITIVE_MESH_TYPES = frozenset(
    {
        "BoxMesh",
        "CylinderMesh",
        "SphereMesh",
        "CapsuleMesh",
        "PrismMesh",
        "PlaneMesh",
        "QuadMesh",
        "TorusMesh",
    }
)

LARGE_EXTENT_MAX = 12.0

SECTION_HEADER_RE = re.compile(r"^\[(?P<kind>node|sub_resource)\s+(?P<attrs>[^\]]+)\]\s*$")
ATTR_RE = re.compile(r'(?P<key>[A-Za-z0-9_]+)\s*=\s*"(?P<val>[^"]*)"')
GROUPS_RE = re.compile(r"groups=\[(?P<items>[^\]]*)\]")
QUOTED_STR_RE = re.compile(r'"([^"]+)"')
SUBRESOURCE_REF_RE = re.compile(r'SubResource\("([^"]+)"\)')
FLOAT_RE = r"[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?"
VEC2_RE = re.compile(rf"Vector2\(\s*({FLOAT_RE})\s*,\s*({FLOAT_RE})\s*\)")
VEC3_RE = re.compile(rf"Vector3\(\s*({FLOAT_RE})\s*,\s*({FLOAT_RE})\s*,\s*({FLOAT_RE})\s*\)")
VIS_RANGE_END_RE = re.compile(rf"^visibility_range_end\s*=\s*({FLOAT_RE})\s*$", re.MULTILINE)
DISTANCE_FADE_TRUE_RE = re.compile(r"^distance_fade_enabled\s*=\s*true\s*$", re.MULTILINE)
META_NO_AUTO_CULL_RE = re.compile(r"^metadata/no_auto_cull\s*=\s*true\s*$", re.MULTILINE)
MESH_PROP_RE = re.compile(r"^mesh\s*=\s*(.+)$", re.MULTILINE)


@dataclass(frozen=True)
class Violation:
    """A single level culling or distance-fade audit violation."""

    path: Path
    line: int
    node_path: str
    kind: str
    reason: str


def _parse_attrs(attr_str: str) -> dict[str, str]:
    return {m.group("key"): m.group("val") for m in ATTR_RE.finditer(attr_str)}


def _parse_groups(attr_str: str) -> set[str]:
    match = GROUPS_RE.search(attr_str)
    if not match:
        return set()
    return set(QUOTED_STR_RE.findall(match.group("items")))


def _estimate_subresource_extent(sub_type: str, body: str) -> float | None:
    """Estimate max AABB extent for an inline primitive mesh SubResource."""
    if sub_type not in PRIMITIVE_MESH_TYPES:
        return None

    size_vec3 = re.search(r"^size\s*=\s*(.+)$", body, re.MULTILINE)
    if size_vec3:
        m3 = VEC3_RE.search(size_vec3.group(1))
        if m3:
            return max(abs(float(m3.group(1))), abs(float(m3.group(2))), abs(float(m3.group(3))))
        m2 = VEC2_RE.search(size_vec3.group(1))
        if m2:
            return max(abs(float(m2.group(1))), abs(float(m2.group(2))))

    extents: list[float] = []
    for prop in ("radius", "top_radius", "bottom_radius", "outer_radius"):
        m_prop = re.search(rf"^{prop}\s*=\s*({FLOAT_RE})\s*$", body, re.MULTILINE)
        if m_prop:
            extents.append(abs(float(m_prop.group(1))) * 2.0)
    m_height = re.search(rf"^height\s*=\s*({FLOAT_RE})\s*$", body, re.MULTILINE)
    if m_height:
        extents.append(abs(float(m_height.group(1))))

    if extents:
        return max(extents)
    # Default Godot primitive dimensions are 1-2m.
    return 2.0


def _is_structural_or_interactive(node_path: str) -> bool:
    lower = node_path.lower()
    return any(tok in lower for tok in STRUCTURAL_NAME_TOKENS) or any(
        tok in lower for tok in INTERACTIVE_NAME_TOKENS
    )


def _is_excluded(path: Path, repo_root: Path) -> bool:
    try:
        rel_parts = path.resolve().relative_to(repo_root.resolve()).parts
    except ValueError:
        rel_parts = path.parts
    return any(part in EXCLUDED_DIRS for part in rel_parts)


def check_file(path: Path) -> list[Violation]:
    """Audit a single `.tscn` level file for missing decal fade, light fade, and mesh culling."""
    source = path.read_text(encoding="utf-8", errors="replace")
    lines = source.splitlines()

    sub_extents: dict[str, float] = {}
    nodes: list[tuple[int, dict[str, str], set[str], str]] = []

    current_kind: str | None = None
    current_line = 0
    current_attrs: dict[str, str] = {}
    current_groups: set[str] = set()
    current_body: list[str] = []

    def _flush() -> None:
        if current_kind == "sub_resource":
            sub_id = current_attrs.get("id", "")
            sub_type = current_attrs.get("type", "")
            if sub_id and sub_type:
                ext = _estimate_subresource_extent(sub_type, "\n".join(current_body))
                if ext is not None:
                    sub_extents[sub_id] = ext
        elif current_kind == "node":
            nodes.append((current_line, current_attrs, current_groups, "\n".join(current_body)))

    for idx, line in enumerate(lines, start=1):
        match = SECTION_HEADER_RE.match(line)
        if match:
            _flush()
            current_kind = match.group("kind")
            current_line = idx
            attr_str = match.group("attrs")
            current_attrs = _parse_attrs(attr_str)
            current_groups = _parse_groups(attr_str)
            current_body = []
        elif line.startswith("[") and line.endswith("]"):
            _flush()
            current_kind = None
            current_body = []
        elif current_kind is not None:
            current_body.append(line)
    _flush()

    violations: list[Violation] = []
    has_any_visibility_range = False
    culled_candidate_count = 0

    for line_no, attrs, groups, body in nodes:
        node_type = attrs.get("type", "")
        node_name = attrs.get("name", "<unnamed>")
        parent = attrs.get("parent", "")
        node_path = f"{parent}/{node_name}" if parent and parent != "." else node_name

        vis_match = VIS_RANGE_END_RE.search(body)
        has_positive_vis = vis_match is not None and float(vis_match.group(1)) > 0.0
        if has_positive_vis:
            has_any_visibility_range = True

        meta_exempt = bool(META_NO_AUTO_CULL_RE.search(body))

        if node_type == "Decal":
            if meta_exempt or (groups & CULL_EXEMPT_GROUPS):
                continue
            if not DISTANCE_FADE_TRUE_RE.search(body):
                violations.append(
                    Violation(
                        path=path,
                        line=line_no,
                        node_path=node_path,
                        kind="decal_fade",
                        reason=(
                            f"Decal '{node_path}' is missing 'distance_fade_enabled = true'; "
                            "run tools/bake_level_culling.gd or opt out via 'no_auto_cull'."
                        ),
                    )
                )
        elif node_type in ("OmniLight3D", "SpotLight3D"):
            if meta_exempt or (groups & LIGHT_EXEMPT_GROUPS):
                continue
            if not DISTANCE_FADE_TRUE_RE.search(body):
                violations.append(
                    Violation(
                        path=path,
                        line=line_no,
                        node_path=node_path,
                        kind="light_fade",
                        reason=(
                            f"{node_type} '{node_path}' is missing 'distance_fade_enabled = true'; "
                            "run tools/bake_level_culling.gd or opt out via "
                            "'ignore_global_video_settings'."
                        ),
                    )
                )
        elif node_type == "MeshInstance3D":
            if meta_exempt or (groups & CULL_EXEMPT_GROUPS):
                continue
            if _is_structural_or_interactive(node_path):
                continue
            culled_candidate_count += 1
            if has_positive_vis:
                continue
            mesh_match = MESH_PROP_RE.search(body)
            if not mesh_match:
                continue
            sub_ref = SUBRESOURCE_REF_RE.search(mesh_match.group(1))
            if not sub_ref:
                continue
            extent = sub_extents.get(sub_ref.group(1))
            if extent is not None and extent <= LARGE_EXTENT_MAX:
                violations.append(
                    Violation(
                        path=path,
                        line=line_no,
                        node_path=node_path,
                        kind="mesh_culling",
                        reason=(
                            f"MeshInstance3D '{node_path}' (extent ~{extent:.1f}m) is missing "
                            "a positive 'visibility_range_end'; run tools/bake_level_culling.gd "
                            "or opt out via 'no_auto_cull'."
                        ),
                    )
                )

    if culled_candidate_count > 0 and not has_any_visibility_range and not violations:
        violations.append(
            Violation(
                path=path,
                line=1,
                node_path="<scene>",
                kind="scene_culling",
                reason=(
                    f"Level scene contains {culled_candidate_count} non-structural MeshInstance3D "
                    "node(s) with zero 'visibility_range_end' overrides; "
                    "run tools/bake_level_culling.gd."
                ),
            )
        )

    return violations


def collect_level_files(paths: list[Path], repo_root: Path) -> list[Path]:
    """Resolve input files/directories into sorted `.tscn` files to audit."""
    if not paths:
        defaults = [repo_root / rel for rel in DEFAULT_PLAYABLE_LEVELS]
        return [p for p in defaults if p.is_file()]

    found: set[Path] = set()
    for target in paths:
        if target.is_dir():
            for scene_file in target.rglob("*.tscn"):
                if not _is_excluded(scene_file, repo_root):
                    found.add(scene_file)
        elif target.is_file() and target.suffix == ".tscn":
            if not _is_excluded(target, repo_root):
                found.add(target)

    return sorted(found)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Audit playable Godot level scenes (.tscn) for Decal distance fade, "
            "local Light3D distance fade, and non-structural MeshInstance3D culling."
        )
    )
    parser.add_argument(
        "paths",
        nargs="*",
        type=Path,
        help="Optional .tscn files or directories to audit (defaults to playable levels).",
    )
    args = parser.parse_args(argv)

    repo_root = Path(__file__).resolve().parents[2]
    level_files = collect_level_files(args.paths, repo_root)

    all_violations: list[Violation] = []
    for level_file in level_files:
        all_violations.extend(check_file(level_file))

    if all_violations:
        for v in all_violations:
            try:
                display_path = v.path.resolve().relative_to(repo_root).as_posix()
            except ValueError:
                display_path = v.path.as_posix()
            print(f"{display_path}:{v.line}: [{v.kind}] {v.reason}", file=sys.stderr)
        print(
            f"\nFound {len(all_violations)} level culling/fade violation(s). "
            "Run 'godot --headless -s res://tools/run_bake_level_culling.gd' to bake culling.",
            file=sys.stderr,
        )
        return 1

    print(
        f"Checked {len(level_files)} level scene(s): "
        "all decals, local lights, and non-structural props have culling/fade configured."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
