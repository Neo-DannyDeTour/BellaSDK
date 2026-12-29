"""Unit tests for CI asset stub generation and GUT JUnit XML verification."""

from __future__ import annotations

import contextlib
import importlib.util
import io
import json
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

    def test_gutconfig_checks_unit_and_integration_dirs(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            unit_dir = root / "test/unit"
            integration_dir = root / "test/integration"
            unit_dir.mkdir(parents=True)
            integration_dir.mkdir(parents=True)
            (unit_dir / "test_unit_a.gd").write_text("extends GutTest\n", encoding="utf-8")
            (integration_dir / "test_combat_integration.gd").write_text(
                "extends GutTest\n", encoding="utf-8"
            )
            (integration_dir / "combat_arena_helper.gd").write_text(
                "extends Node\n", encoding="utf-8"
            )

            gutconfig = root / ".gutconfig.json"
            gutconfig.write_text(
                json.dumps(
                    {
                        "configured_dirs": ["res://test/unit", "res://test/integration"],
                        "dirs": ["res://test/unit", "res://test/integration", "res://test/unit"],
                        "include_subdirs": True,
                        "prefix": "test_",
                        "suffix": ".gd",
                    }
                ),
                encoding="utf-8",
            )

            xml_ok = root / "ok.xml"
            xml_ok.write_text(
                '<testsuites>'
                '<testsuite name="res://test/unit/test_unit_a.gd"><testcase name="t1" status="pass"/></testsuite>'
                '<testsuite name="res://test/integration/test_combat_integration.gd"><testcase name="t2" status="pass"/></testsuite>'
                '</testsuites>',
                encoding="utf-8",
            )
            stdout_buf = io.StringIO()
            stderr_buf = io.StringIO()
            with contextlib.redirect_stdout(stdout_buf), contextlib.redirect_stderr(stderr_buf):
                rc = verifier.main(
                    [
                        "--xml",
                        str(xml_ok),
                        "--gutconfig",
                        ".gutconfig.json",
                        "--root",
                        str(root),
                    ]
                )
            self.assertEqual(rc, 0, stderr_buf.getvalue())

            xml_missing_integration = root / "missing_integration.xml"
            xml_missing_integration.write_text(
                '<testsuites>'
                '<testsuite name="res://test/unit/test_unit_a.gd"><testcase name="t1" status="pass"/></testsuite>'
                '</testsuites>',
                encoding="utf-8",
            )
            stdout_buf = io.StringIO()
            stderr_buf = io.StringIO()
            with contextlib.redirect_stdout(stdout_buf), contextlib.redirect_stderr(stderr_buf):
                rc = verifier.main(
                    [
                        "--xml",
                        str(xml_missing_integration),
                        "--gutconfig",
                        ".gutconfig.json",
                        "--root",
                        str(root),
                    ]
                )
            self.assertEqual(rc, 1)
            self.assertIn("test/integration/test_combat_integration.gd", stderr_buf.getvalue())

    def test_repeatable_test_dir_flags_and_default_fallback(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            unit_dir = root / "test/unit"
            integration_dir = root / "test/integration"
            unit_dir.mkdir(parents=True)
            integration_dir.mkdir(parents=True)
            (unit_dir / "test_a.gd").write_text("extends GutTest\n", encoding="utf-8")
            (integration_dir / "test_combat.gd").write_text("extends GutTest\n", encoding="utf-8")

            xml_unit_only = root / "unit_only.xml"
            xml_unit_only.write_text(
                '<testsuites>'
                '<testsuite name="test/unit/test_a.gd"><testcase name="t1" status="pass"/></testsuite>'
                '</testsuites>',
                encoding="utf-8",
            )

            # Without --gutconfig or --test-dir, defaults to test/unit only.
            with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
                rc_default = verifier.main(["--xml", str(xml_unit_only), "--root", str(root)])
            self.assertEqual(rc_default, 0)

            # With repeatable --test-dir flags, catches missing integration script.
            stderr_buf = io.StringIO()
            with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(stderr_buf):
                rc_multi = verifier.main(
                    [
                        "--xml",
                        str(xml_unit_only),
                        "--test-dir",
                        "test/unit",
                        "--test-dir",
                        "test/integration",
                        "--root",
                        str(root),
                    ]
                )
            self.assertEqual(rc_multi, 1)
            self.assertIn("test/integration/test_combat.gd", stderr_buf.getvalue())

    def test_gutconfig_configured_dirs_fallback_and_include_subdirs_false(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            top_dir = root / "test/unit"
            nested_dir = top_dir / "nested"
            nested_dir.mkdir(parents=True)
            (top_dir / "spec_top.gd").write_text("extends GutTest\n", encoding="utf-8")
            (nested_dir / "spec_nested.gd").write_text("extends GutTest\n", encoding="utf-8")

            gutconfig = root / ".gutconfig.custom.json"
            gutconfig.write_text(
                json.dumps(
                    {
                        "configured_dirs": ["res://test/unit"],
                        "include_subdirs": False,
                        "prefix": "spec_",
                        "suffix": ".gd",
                    }
                ),
                encoding="utf-8",
            )

            xml_top_only = root / "top.xml"
            xml_top_only.write_text(
                '<testsuites>'
                '<testsuite name="test/unit/spec_top.gd"><testcase name="t1" status="pass"/></testsuite>'
                '</testsuites>',
                encoding="utf-8",
            )

            # include_subdirs=False ignores nested/spec_nested.gd.
            with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
                rc = verifier.main(
                    [
                        "--xml",
                        str(xml_top_only),
                        "--gutconfig",
                        ".gutconfig.custom.json",
                        "--root",
                        str(root),
                    ]
                )
            self.assertEqual(rc, 0)

    def test_gutconfig_missing_malformed_empty_or_missing_test_dir(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            xml_ok = root / "ok.xml"
            xml_ok.write_text(
                '<testsuites>'
                '<testsuite name="test/unit/test_a.gd"><testcase name="t1" status="pass"/></testsuite>'
                '</testsuites>',
                encoding="utf-8",
            )

            # 1. Missing config file
            stderr_buf = io.StringIO()
            with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(stderr_buf):
                rc = verifier.main(
                    ["--xml", str(xml_ok), "--gutconfig", "does_not_exist.json", "--root", str(root)]
                )
            self.assertEqual(rc, 1)
            self.assertIn("Missing GUT config file", stderr_buf.getvalue())

            # 2. Malformed JSON
            bad_json = root / "bad.json"
            bad_json.write_text("{not valid json", encoding="utf-8")
            stderr_buf = io.StringIO()
            with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(stderr_buf):
                rc = verifier.main(
                    ["--xml", str(xml_ok), "--gutconfig", "bad.json", "--root", str(root)]
                )
            self.assertEqual(rc, 1)
            self.assertIn("Failed to parse GUT config", stderr_buf.getvalue())

            # 3. Empty dirs / configured_dirs
            empty_dirs = root / "empty.json"
            empty_dirs.write_text(json.dumps({"dirs": [], "configured_dirs": []}), encoding="utf-8")
            stderr_buf = io.StringIO()
            with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(stderr_buf):
                rc = verifier.main(
                    ["--xml", str(xml_ok), "--gutconfig", "empty.json", "--root", str(root)]
                )
            self.assertEqual(rc, 1)
            self.assertIn("does not specify any test directories", stderr_buf.getvalue())

            # 4. Configured directory does not exist on disk
            missing_dir_cfg = root / "missing_dir.json"
            missing_dir_cfg.write_text(
                json.dumps({"dirs": ["res://test/nonexistent"]}), encoding="utf-8"
            )
            stderr_buf = io.StringIO()
            with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(stderr_buf):
                rc = verifier.main(
                    ["--xml", str(xml_ok), "--gutconfig", "missing_dir.json", "--root", str(root)]
                )
            self.assertEqual(rc, 1)
            self.assertIn("Configured test directory does not exist: test/nonexistent", stderr_buf.getvalue())

    def test_loads_repository_gutconfigs(self) -> None:
        main_cfg = verifier.load_gutconfig(pathlib.Path(".gutconfig.json"), REPO_ROOT)
        self.assertEqual(
            main_cfg.dirs,
            [pathlib.Path("test/unit"), pathlib.Path("test/integration")],
        )
        self.assertTrue(main_cfg.include_subdirs)
        self.assertEqual(main_cfg.prefix, "test_")
        self.assertEqual(main_cfg.suffix, ".gd")

        asset_cfg = verifier.load_gutconfig(
            pathlib.Path(".gutconfig.asset_integration.json"), REPO_ROOT
        )
        self.assertEqual(asset_cfg.dirs, [pathlib.Path("test/asset_integration")])
        self.assertTrue(asset_cfg.include_subdirs)


if __name__ == "__main__":
    unittest.main()
