#!/usr/bin/env python3
"""Unit tests for tools/scripts/check_export_boundaries.py."""

from __future__ import annotations

import importlib.util
import pathlib
import sys
import tempfile
import unittest

REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]
SCRIPT_PATH = REPO_ROOT / "tools" / "scripts" / "check_export_boundaries.py"


def _load_module():
    spec = importlib.util.spec_from_file_location("check_export_boundaries", SCRIPT_PATH)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


CHECKER = _load_module()


class CheckExportBoundariesTests(unittest.TestCase):
    def _write(self, root: pathlib.Path, rel_path: str, content: str) -> pathlib.Path:
        target = root / rel_path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(content, encoding="utf-8")
        return target

    def _write_presets(self, root: pathlib.Path) -> pathlib.Path:
        return self._write(
            root,
            "export_presets.cfg",
            (
                "[preset.0]\n"
                'name="Windows Desktop"\n'
                'exclude_filter="test/*,tools/*,addons/molotok/*,addons/godot_arkit/*"\n'
                "[preset.1]\n"
                'name="Linux"\n'
                'exclude_filter="test/*,tools/*,addons/molotok/*,addons/detour_event_sequencer/*"\n'
            ),
        )

    def test_parse_exclude_filters_unions_all_presets(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            presets = self._write_presets(pathlib.Path(tmp))
            filters = CHECKER.parse_exclude_filters(presets)
            self.assertEqual(
                filters,
                (
                    "addons/detour_event_sequencer/*",
                    "addons/godot_arkit/*",
                    "addons/molotok/*",
                    "test/*",
                    "tools/*",
                ),
            )

    def test_detects_excluded_class_name_reference_in_runtime_script(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            self._write_presets(root)
            self._write(
                root,
                "addons/molotok/molotok_playtest_request.gd",
                "class_name MolotokPlaytestRequest\nextends RefCounted\n",
            )
            self._write(
                root,
                "player/player.gd",
                (
                    "extends CharacterBody3D\n"
                    "func _ready() -> void:\n"
                    "    var req = MolotokPlaytestRequest.consume('a')\n"
                ),
            )
            violations = CHECKER.find_export_boundary_violations(root)
            self.assertEqual(len(violations), 1)
            self.assertEqual(violations[0].file, "player/player.gd")
            self.assertEqual(violations[0].line, 3)
            self.assertEqual(violations[0].kind, "script_class_name")
            self.assertEqual(violations[0].target, "MolotokPlaytestRequest")

    def test_ignores_comments_strings_and_dynamic_load_pattern(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            self._write_presets(root)
            self._write(
                root,
                "addons/molotok/molotok_playtest_request.gd",
                "class_name MolotokPlaytestRequest\nextends RefCounted\n",
            )
            self._write(
                root,
                "player/player.gd",
                (
                    "extends CharacterBody3D\n"
                    "## Dynamically loads MolotokPlaytestRequest when present.\n"
                    'const REQ_PATH: String = "res://addons/molotok/molotok_playtest_request.gd"\n'
                    "func _ready() -> void:\n"
                    "    if FileAccess.file_exists(REQ_PATH):\n"
                    '        var s: Script = load(REQ_PATH) as Script\n'
                    '        print("MolotokPlaytestRequest", s)\n'
                ),
            )
            violations = CHECKER.find_export_boundary_violations(root)
            self.assertEqual(violations, [])

    def test_detects_static_preload_of_excluded_path(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            self._write_presets(root)
            self._write(
                root,
                "player/player.gd",
                'const BAD = preload("res://addons/molotok/molotok_brush.gd")\n',
            )
            violations = CHECKER.find_export_boundary_violations(root)
            self.assertEqual(len(violations), 1)
            self.assertEqual(violations[0].kind, "script_preload")
            self.assertEqual(violations[0].target, "res://addons/molotok/molotok_brush.gd")

    def test_detects_excluded_scene_and_resource_ext_references(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            self._write_presets(root)
            self._write(
                root,
                "levels/demo.tscn",
                (
                    "[gd_scene format=3]\n"
                    '[ext_resource type="Script" path="res://addons/molotok/molotok_brush.gd" id="1"]\n'
                    '[ext_resource type="PackedScene" path="res://tools/dev_cylinder.tscn" id="2"]\n'
                ),
            )
            self._write(
                root,
                "prefabs/sample.tres",
                (
                    "[gd_resource type=\"Resource\" format=3]\n"
                    '[ext_resource type="Script" path="res://test/helper.gd" id="1"]\n'
                ),
            )
            # Excluded scene referencing excluded script is allowed.
            self._write(
                root,
                "test/internal.tscn",
                (
                    "[gd_scene format=3]\n"
                    '[ext_resource type="Script" path="res://addons/molotok/molotok_brush.gd" id="1"]\n'
                ),
            )
            violations = CHECKER.find_export_boundary_violations(root)
            self.assertEqual(len(violations), 3)
            self.assertEqual(
                [(v.file, v.target) for v in violations],
                [
                    ("levels/demo.tscn", "res://addons/molotok/molotok_brush.gd"),
                    ("levels/demo.tscn", "res://tools/dev_cylinder.tscn"),
                    ("prefabs/sample.tres", "res://test/helper.gd"),
                ],
            )

    def test_repository_has_zero_export_boundary_violations(self) -> None:
        violations = CHECKER.find_export_boundary_violations(REPO_ROOT)
        self.assertEqual(
            violations,
            [],
            f"Expected 0 export boundary violations in BellaSDK, found: {violations[:10]}",
        )


if __name__ == "__main__":
    unittest.main()
