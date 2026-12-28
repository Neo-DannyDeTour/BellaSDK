"""Unit tests for tools/scripts/check_deprecated_image_create.py."""

from __future__ import annotations

import contextlib
import io
from pathlib import Path
import sys
import tempfile
import unittest

SCRIPTS_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = Path(__file__).resolve().parents[3]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import check_deprecated_image_create as guard  # noqa: E402


class TestCheckFileDetection(unittest.TestCase):
    """Verify positive matches, valid calls, comment/string masking, and allowlist."""

    def _check_source(self, source: str) -> list[guard.Violation]:
        with tempfile.TemporaryDirectory() as tmp:
            script = Path(tmp) / "sample.gd"
            script.write_text(source, encoding="utf-8")
            return guard.check_file(script)

    def test_detects_deprecated_image_create_calls(self) -> None:
        source = (
            "extends Node\n"
            "\n"
            "func build() -> void:\n"
            "\tvar a: Image = Image.create(4, 4, false, Image.FORMAT_RGBA8)\n"
            "\tvar b: Image = Image.create (8, 8, false, Image.FORMAT_RGBA8)\n"
        )
        violations = self._check_source(source)
        self.assertEqual([v.line for v in violations], [4, 5])
        self.assertIn("Image.create_empty()", violations[0].reason)
        self.assertIn("Image.create(4, 4, false, Image.FORMAT_RGBA8)", violations[0].snippet)

    def test_allows_image_create_empty_and_other_create_methods(self) -> None:
        source = (
            "extends Node\n"
            "\n"
            "func build(data: PackedByteArray) -> void:\n"
            "\tvar a: Image = Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)\n"
            "\tvar b: Image = Image.create_from_data(4, 4, false, Image.FORMAT_RGBA8, data)\n"
            "\tvar c = CustomImage.create(4, 4, false, Image.FORMAT_RGBA8)\n"
        )
        violations = self._check_source(source)
        self.assertEqual(violations, [])

    def test_ignores_comments_docstrings_and_string_literals(self) -> None:
        source = (
            "## Replaces legacy Image.create(4, 4, false, Image.FORMAT_RGBA8) usage.\n"
            "extends Node\n"
            "\n"
            "const DOC := \"\"\"\n"
            "Example: Image.create(16, 16, false, Image.FORMAT_RGBA8)\n"
            "\"\"\"\n"
            "const SINGLE_DOC := '''\n"
            "Image.create(16, 16, false, Image.FORMAT_RGBA8)\n"
            "'''\n"
            "\n"
            "func describe() -> void:\n"
            "\t# Image.create(4, 4, false, Image.FORMAT_RGBA8)\n"
            "\tvar s1 := \"Do not call Image.create(4, 4, false, Image.FORMAT_RGBA8)\"\n"
            "\tvar s2 := 'Do not call Image.create(4, 4, false, Image.FORMAT_RGBA8)'\n"
            "\tvar s3 := \"Escaped \\\" Image.create(4, 4, false, Image.FORMAT_RGBA8)\"\n"
            "\tvar s4 := r\"Raw Image.create(4, 4, false, Image.FORMAT_RGBA8)\"\n"
        )
        violations = self._check_source(source)
        self.assertEqual(violations, [])

    def test_inline_allowlist_comment_suppresses_only_annotated_line(self) -> None:
        source = (
            "extends Node\n"
            "func build() -> void:\n"
            "\tvar ok: Image = Image.create(4, 4, false, Image.FORMAT_RGBA8)  # image-create: ignore\n"
            "\tvar bad: Image = Image.create(4, 4, false, Image.FORMAT_RGBA8)\n"
        )
        violations = self._check_source(source)
        self.assertEqual([v.line for v in violations], [4])


class TestPathFiltering(unittest.TestCase):
    """Verify first-party vs third-party addon, test/, and VCS/cache filtering."""

    def test_collect_gd_files_includes_first_party_and_excludes_third_party(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            included_rel = [
                "core/helper.gd",
                "test/unit/test_sample.gd",
                "addons/molotok/tool.gd",
                "addons/KGB_Agent/agent.gd",
                "addons/detour_event_sequencer/seq.gd",
                "addons/ci_tools/validate.gd",
            ]
            excluded_rel = [
                "addons/SunshineClouds2/clouds.gd",
                "addons/assets_manager/workspace.gd",
                "addons/hammerforge/face_data.gd",
                "addons/godot_arkit/arkit.gd",
                "addons/renderdoc_launcher/launcher.gd",
                "addons/gut/gut.gd",
                ".godot/generated.gd",
                ".git/hooks_sample.gd",
            ]

            all_files: list[Path] = []
            for rel in included_rel + excluded_rel:
                p = root / rel
                p.parent.mkdir(parents=True, exist_ok=True)
                p.write_text("extends Node\n", encoding="utf-8")
                all_files.append(p)

            # Directory traversal from repo root
            collected_dir = guard.collect_gd_files([], root)
            expected = sorted(root / rel for rel in included_rel)
            self.assertEqual(collected_dir, expected)

            # Explicit file list (as passed by pre-commit)
            collected_explicit = guard.collect_gd_files(all_files, root)
            self.assertEqual(collected_explicit, expected)


class TestMainCli(unittest.TestCase):
    """Verify CLI exit codes, stderr diagnostics, and clean repository state."""

    def test_main_returns_nonzero_and_reports_file_and_line(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            script = Path(tmp) / "bad.gd"
            script.write_text(
                "extends Node\nfunc f() -> void:\n\tvar img := Image.create(4, 4, false, Image.FORMAT_RGBA8)\n",
                encoding="utf-8",
            )
            stderr = io.StringIO()
            with contextlib.redirect_stderr(stderr):
                code = guard.main([str(script)])
            self.assertEqual(code, 1)
            err_out = stderr.getvalue()
            self.assertIn("bad.gd:3:", err_out)
            self.assertIn("Image.create_empty()", err_out)

    def test_main_returns_zero_on_clean_file(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            script = Path(tmp) / "good.gd"
            script.write_text(
                "extends Node\nfunc f() -> void:\n\tvar img := Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)\n",
                encoding="utf-8",
            )
            stdout = io.StringIO()
            with contextlib.redirect_stdout(stdout):
                code = guard.main([str(script)])
            self.assertEqual(code, 0)
            self.assertIn("Checked 1 GDScript file(s)", stdout.getvalue())

    def test_live_repository_passes_guard(self) -> None:
        stdout = io.StringIO()
        stderr = io.StringIO()
        with contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
            code = guard.main([])
        self.assertEqual(code, 0, msg=stderr.getvalue())


if __name__ == "__main__":
    unittest.main()
