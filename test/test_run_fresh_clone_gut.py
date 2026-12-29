#!/usr/bin/env python3
"""Unit tests for .github/scripts/run_fresh_clone_gut.py."""

from __future__ import annotations

import importlib.util
import json
import pathlib
import tempfile
import unittest

REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]
SCRIPT_PATH = REPO_ROOT / ".github" / "scripts" / "run_fresh_clone_gut.py"


def _load_module():
    spec = importlib.util.spec_from_file_location("run_fresh_clone_gut", SCRIPT_PATH)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


RUNNER = _load_module()


class RunFreshCloneGutTests(unittest.TestCase):
    def test_repo_discovery_has_no_stale_exclusions(self) -> None:
        selected, excluded, stale = RUNNER.discover_clean_clone_tests(REPO_ROOT)
        self.assertEqual(stale, [])
        self.assertGreater(len(selected), 150)
        self.assertEqual(len(excluded), len(RUNNER.ASSET_DEPENDENT_UNIT_TESTS))

    def test_discover_detects_stale_exclusions_and_filters_tests(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            unit_dir = root / "test" / "unit"
            unit_dir.mkdir(parents=True)
            (unit_dir / "test_alpha.gd").write_text("extends GutTest\n", encoding="utf-8")
            (unit_dir / "test_beta.gd").write_text("extends GutTest\n", encoding="utf-8")
            (unit_dir / "helper.gd").write_text("extends RefCounted\n", encoding="utf-8")

            selected, excluded, stale = RUNNER.discover_clean_clone_tests(
                root,
                exclusions={
                    "test/unit/test_beta.gd": "asset dependent",
                    "test/unit/test_deleted.gd": "stale",
                },
            )
            self.assertEqual(selected, ["test/unit/test_alpha.gd"])
            self.assertEqual(excluded, ["test/unit/test_beta.gd"])
            self.assertEqual(stale, ["test/unit/test_deleted.gd"])

    def test_build_temp_gut_config_clears_dirs_and_sets_tests(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            base_cfg = root / ".gutconfig.json"
            base_cfg.write_text(
                json.dumps(
                    {
                        "dirs": ["res://test/unit", "res://test/integration"],
                        "configured_dirs": ["res://test/unit"],
                        "include_subdirs": True,
                        "failure_error_types": ["engine", "push_error", "gut"],
                    }
                ),
                encoding="utf-8",
            )
            xml_path = root / "out.xml"
            cfg = RUNNER.build_temp_gut_config(
                base_cfg,
                ["test/unit/test_alpha.gd", "test/unit/test_gamma.gd"],
                xml_path,
            )
            self.assertEqual(cfg["dirs"], [])
            self.assertEqual(cfg["configured_dirs"], [])
            self.assertFalse(cfg["include_subdirs"])
            self.assertEqual(
                cfg["tests"],
                ["res://test/unit/test_alpha.gd", "res://test/unit/test_gamma.gd"],
            )
            self.assertEqual(cfg["junit_xml_file"], str(xml_path))
            self.assertEqual(cfg["failure_error_types"], ["engine", "push_error", "gut"])

    def test_verify_junit_xml_catches_failures_and_unloaded_scripts(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            xml_path = pathlib.Path(tmp) / "results.xml"
            xml_path.write_text(
                """<?xml version="1.0" encoding="UTF-8"?>
<testsuites>
  <testsuite name="res://test/unit/test_alpha.gd" tests="2">
    <testcase name="test_pass" status="pass"/>
    <testcase name="test_fail" status="fail"><failure>boom</failure></testcase>
  </testsuite>
</testsuites>
""",
                encoding="utf-8",
            )
            errors, loaded, cases = RUNNER.verify_junit_xml(
                xml_path,
                ["test/unit/test_alpha.gd", "test/unit/test_missing.gd"],
            )
            self.assertEqual(loaded, 1)
            self.assertEqual(cases, 2)
            self.assertEqual(len(errors), 2)
            self.assertIn("failing test", errors[0])
            self.assertIn("test/unit/test_missing.gd", errors[1])


if __name__ == "__main__":
    unittest.main()
