"""Procedural Blender generator for 1.0m-tall straight chain-link fence panels (2 GLBs).

Generates low-height industrial security fence panels matching `fence_kit_intact.py`
conventions with `BASE_H = 1.0` for 2.0m and 4.0m widths:
  1. fence_straight_2m_h1m.glb  (2.0m W x 1.0m H)
  2. fence_straight_4m_h1m.glb  (4.0m W x 1.0m H, with center post)
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path
from typing import Any

_TOOL_DIR = Path(__file__).resolve().parent.parent
if str(_TOOL_DIR) not in sys.path:
    sys.path.insert(0, str(_TOOL_DIR))

import bmesh
from common.exporter import clean_scene
from generators.fence_kit_intact import (
    _add_base_fence_panel,
    _create_kit_materials,
    _finalize_and_export,
)
from mathutils import Vector

BASE_H = 1.0


def build_fence_straight_2m_h1m(project_root: Path, output_dir: Path) -> dict[str, Any]:
    """2.0m W x 1.0m H straight chain-link fence panel."""
    clean_scene()
    mats = _create_kit_materials(project_root)
    bm = bmesh.new()
    _add_base_fence_panel(bm, width=2.0, height=BASE_H, center_post=False)
    return _finalize_and_export(
        slug="fence_straight_2m_h1m",
        mesh_name="FenceStraight2mH1m",
        bm=bm,
        mats=mats,
        col_center=Vector((0.0, 0.0, BASE_H * 0.5)),
        col_size=Vector((2.0, 0.08, BASE_H)),
        collision_hint="StaticBody3D BoxShape3D (-colonly, 2.00 x 1.00 x 0.08m)",
        output_dir=output_dir,
        used_barb=False,
    )


def build_fence_straight_4m_h1m(project_root: Path, output_dir: Path) -> dict[str, Any]:
    """Double-bay 4.0m W x 1.0m H straight chain-link fence panel with center post."""
    clean_scene()
    mats = _create_kit_materials(project_root)
    bm = bmesh.new()
    _add_base_fence_panel(bm, width=4.0, height=BASE_H, center_post=True)
    return _finalize_and_export(
        slug="fence_straight_4m_h1m",
        mesh_name="FenceStraight4mH1m",
        bm=bm,
        mats=mats,
        col_center=Vector((0.0, 0.0, BASE_H * 0.5)),
        col_size=Vector((4.0, 0.08, BASE_H)),
        collision_hint="StaticBody3D BoxShape3D (-colonly, 4.00 x 1.00 x 0.08m)",
        output_dir=output_dir,
        used_barb=False,
    )


def main() -> None:
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    parser = argparse.ArgumentParser(description="Generate 1.0m-tall straight chain-link fences")
    parser.add_argument(
        "--output-dir",
        default="assets/models/chain_link_fence_kit",
        help="Output directory relative to project root",
    )
    args = parser.parse_args(argv)
    project_root = Path(__file__).resolve().parent.parent.parent.parent
    out_dir = (project_root / args.output_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    build_fence_straight_2m_h1m(project_root, out_dir)
    build_fence_straight_4m_h1m(project_root, out_dir)


if __name__ == "__main__":
    main()
