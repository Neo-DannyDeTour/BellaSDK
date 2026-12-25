"""Unit tests for CI asset stub generation and GUT JUnit XML verification."""

from __future__ import annotations

import importlib.util
import pathlib
import subprocess
import tempfile
import unittest

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent


def _load_script(name: str, rel_path: str):
    spec = importlib.util.spec_from_file_location(name, REPO_ROOT / rel_path)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


stubber = _load_script("create_excluded_asset_stubs", ".github/scripts/create_excluded_asset_stubs.py")
verifier = _load_script("verify_gut_results", ".github/scripts/verify_gut_results.py")


class TestCreateExcludedAssetStubs(unittest.TestCase):
    """Tests for `.github/scripts/create_excluded_asset_stubs.py`."""

    def test_skips_gd_scripts_and_optional_addons_and_emits_uids(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            subprocess.run(["git", "init", "-q"], cwd=root, check=True)
            (root / ".gitignore").write_text(
                "assets/\naddons/humanizer/\naddons/piper_tts_extension/\n",
                encoding="utf-8",
            )
            (root / "sample.tscn").write_text(
                '[gd_scene format=3]\n'
                '[ext_resource type="Texture2D" uid="uid://bnxm4ierfoklq" '
                'path="res://assets/tex.png" id="1"]\n'
                '[ext_resource type="PackedScene" uid="uid://cjl4xx0jeqi7q" '
                'path="res://assets/wall.glb" id="2"]\n'
                '[ext_resource type="Material" uid="uid://coniyskrwahs4" '
                'path="res://assets/mat.tres" id="3"]\n'
                '[ext_resource type="Shader" uid="uid://c28fbgq1hlnvx" '
                'path="res://assets/fx.gdshader" id="4"]\n'
                '[ext_resource type="Script" path="res://assets/weapon.gd" id="5"]\n'
                '[ext_resource type="PackedScene" '
                'path="res://addons/humanizer/scenes/humanizer_api.tscn" id="6"]\n'
                '[ext_resource type="PackedScene" '
                'path="res://addons/piper_tts_extension/tts_manager.tscn" id="7"]\n'
                '[node name="Root" type="Node3D"]\n'
                '[node name="Model" parent="." instance=ExtResource("2")]\n'
                '[node name="wall_mesh" parent="Model" index="0"]\n',
                encoding="utf-8",
            )

            created, skipped = stubber.create_stubs(root, dry_run=False)
            self.assertEqual(created, 4)
            self.assertEqual(skipped, 0)

            # Never stubs .gd files or optional addons.
            self.assertFalse((root / "assets/weapon.gd").exists())
            self.assertFalse((root / "addons/humanizer/scenes/humanizer_api.tscn").exists())
            self.assertFalse((root / "addons/piper_tts_extension/tts_manager.tscn").exists())

            # Emits UID-aligned .import sidecars for imported assets.
            tex_import = (root / "assets/tex.png.import").read_text(encoding="utf-8")
            self.assertIn('importer="texture"', tex_import)
            self.assertIn('uid="uid://bnxm4ierfoklq"', tex_import)

            glb_import = (root / "assets/wall.glb.import").read_text(encoding="utf-8")
            self.assertIn('importer="scene"', glb_import)
            self.assertIn('uid="uid://cjl4xx0jeqi7q"', glb_import)
            self.assertIn(b"wall_mesh", (root / "assets/wall.glb").read_bytes())

            # Emits inline UID header for .tres and .uid sidecar for .gdshader.
            self.assertIn(
                'uid="uid://coniyskrwahs4"',
                (root / "assets/mat.tres").read_text(encoding="utf-8"),
            )
            self.assertEqual(
                (root / "assets/fx.gdshader.uid").read_text(encoding="utf-8").strip(),
                "uid://c28fbgq1hlnvx",
            )

    def test_resolves_conflicting_uids_deterministically_by_majority(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            subprocess.run(["git", "init", "-q"], cwd=root, check=True)
            (root / ".gitignore").write_text("assets/\n", encoding="utf-8")
            # Alphabetically earliest file has stale UID; two later files agree on canonical UID.
            (root / "a_stale.tscn").write_text(
                '[gd_scene format=3]\n'
                '[ext_resource type="PackedScene" uid="uid://d3m7pkwfce7nv" '
                'path="res://assets/fence.glb" id="1"]\n',
                encoding="utf-8",
            )
            (root / "m_level1.tscn").write_text(
                '[gd_scene format=3]\n'
                '[ext_resource type="PackedScene" uid="uid://cngw8pkq7g6na" '
                'path="res://assets/fence.glb" id="1"]\n',
                encoding="utf-8",
            )
            (root / "z_level2.tscn").write_text(
                '[gd_scene format=3]\n'
                '[ext_resource type="PackedScene" uid="uid://cngw8pkq7g6na" '
                'path="res://assets/fence.glb" id="1"]\n',
                encoding="utf-8",
            )

            created, skipped = stubber.create_stubs(root, dry_run=False)
            self.assertEqual(created, 1)
            self.assertEqual(skipped, 0)
            glb_import = (root / "assets/fence.glb.import").read_text(encoding="utf-8")
            self.assertIn('uid="uid://cngw8pkq7g6na"', glb_import)


class TestVerifyGutResults(unittest.TestCase):
    """Tests for `.github/scripts/verify_gut_results.py`."""

    def test_passes_clean_xml_and_rejects_unloaded_or_pending(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            unit_dir = root / "test/unit"
            unit_dir.mkdir(parents=True)
            (unit_dir / "test_a.gd").write_text("extends GutTest\n", encoding="utf-8")
            (unit_dir / "test_b.gd").write_text("extends GutTest\n", encoding="utf-8")

            xml_ok = root / "ok.xml"
            xml_ok.write_text(
                '<testsuites>'
                '<testsuite name="test/unit/test_a.gd"><testcase name="t1" status="pass"/></testsuite>'
                '<testsuite name="test/unit/test_b.gd"><testcase name="t2" status="pass"/></testsuite>'
                '</testsuites>',
                encoding="utf-8",
            )
            self.assertEqual(verifier.verify_results(xml_ok, pathlib.Path("test/unit"), root), [])

            xml_bad = root / "bad.xml"
            xml_bad.write_text(
                '<testsuites>'
                '<testsuite name="test/unit/test_a.gd">'
                '<testcase name="t1" status="pending"><skipped message="pending"/></testcase>'
                '</testsuite>'
                '</testsuites>',
                encoding="utf-8",
            )
            errs = verifier.verify_results(xml_bad, pathlib.Path("test/unit"), root)
            self.assertEqual(len(errs), 2)
            self.assertTrue(any("pending" in e for e in errs))
            self.assertTrue(any("test/unit/test_b.gd" in e for e in errs))


if __name__ == "__main__":
    unittest.main()
