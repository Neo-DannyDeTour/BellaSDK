"""Unit tests for .github/scripts/verify_gut_results.py."""

from __future__ import annotations

import contextlib
import io
import json
import pathlib
import shutil
import sys
import tempfile
import unittest

REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]
GH_SCRIPTS_DIR = REPO_ROOT / ".github" / "scripts"
if str(GH_SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(GH_SCRIPTS_DIR))

import verify_gut_results  # noqa: E402


class VerifyGutResultsUnitTest(unittest.TestCase):
    def setUp(self) -> None:
        self.root = pathlib.Path(tempfile.mkdtemp(prefix="test-verify-gut-"))
        (self.root / "test" / "unit").mkdir(parents=True)
        (self.root / "test" / "integration").mkdir(parents=True)
        (self.root / "test" / "unit" / "test_alpha.gd").write_text(
            "extends GutTest\n", encoding="utf-8"
        )
        (self.root / "test" / "integration" / "test_beta.gd").write_text(
            "extends GutTest\n", encoding="utf-8"
        )
        (self.root / ".gutconfig.json").write_text(
            json.dumps(
                {
                    "configured_dirs": ["res://test/unit", "res://test/integration"],
                    "dirs": ["res://test/unit", "res://test/integration"],
                }
            ),
            encoding="utf-8",
        )

    def tearDown(self) -> None:
        shutil.rmtree(self.root, ignore_errors=True)

    def _write_xml(self, suites: list[str]) -> pathlib.Path:
        xml_path = self.root / "gut_test_results.xml"
        parts = ['<?xml version="1.0" encoding="UTF-8"?>', "<testsuites>"]
        for suite in suites:
            parts.append(
                f'  <testsuite name="res://{suite}" tests="1" failures="0">'
                f'<testcase name="test_ok" status="pass" /></testsuite>'
            )
        parts.append("</testsuites>")
        xml_path.write_text("\n".join(parts), encoding="utf-8")
        return xml_path

    def test_multiple_test_dirs_passes_when_all_loaded(self) -> None:
        xml_path = self._write_xml(
            ["test/unit/test_alpha.gd", "test/integration/test_beta.gd"]
        )
        stdout = io.StringIO()
        stderr = io.StringIO()
        with contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
            rc = verify_gut_results.main(
                [
                    "--xml",
                    str(xml_path),
                    "--root",
                    str(self.root),
                    "--test-dir",
                    "test/unit",
                    "--test-dir",
                    "test/integration",
                ]
            )
        self.assertEqual(rc, 0)
        self.assertEqual(stderr.getvalue(), "")

    def test_missing_integration_suite_fails_with_nonzero_exit_code(self) -> None:
        xml_path = self._write_xml(["test/unit/test_alpha.gd"])
        stdout = io.StringIO()
        stderr = io.StringIO()
        with contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
            rc = verify_gut_results.main(
                [
                    "--xml",
                    str(xml_path),
                    "--root",
                    str(self.root),
                    "--test-dir",
                    "test/unit",
                    "--test-dir",
                    "test/integration",
                ]
            )
        self.assertNotEqual(rc, 0)
        self.assertIn("test/integration/test_beta.gd", stderr.getvalue())

    def test_default_reads_dirs_from_gutconfig_json(self) -> None:
        xml_path = self._write_xml(["test/unit/test_alpha.gd"])
        stdout = io.StringIO()
        stderr = io.StringIO()
        with contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
            rc = verify_gut_results.main(
                ["--xml", str(xml_path), "--root", str(self.root)]
            )
        self.assertNotEqual(rc, 0)
        self.assertIn("test/integration/test_beta.gd", stderr.getvalue())

        xml_both = self._write_xml(
            ["test/unit/test_alpha.gd", "test/integration/test_beta.gd"]
        )
        stdout2 = io.StringIO()
        stderr2 = io.StringIO()
        with contextlib.redirect_stdout(stdout2), contextlib.redirect_stderr(stderr2):
            rc2 = verify_gut_results.main(
                ["--xml", str(xml_both), "--root", str(self.root)]
            )
        self.assertEqual(rc2, 0)
        self.assertEqual(stderr2.getvalue(), "")

    def test_gutconfig_full_includes_integration_dir(self) -> None:
        full_dirs = verify_gut_results.load_gutconfig_dirs(
            REPO_ROOT / ".gutconfig.full.json"
        )
        self.assertIn(pathlib.Path("test/unit"), full_dirs)
        self.assertIn(pathlib.Path("test/integration"), full_dirs)
        self.assertIn(pathlib.Path("test/asset_integration"), full_dirs)


if __name__ == "__main__":
    unittest.main()
