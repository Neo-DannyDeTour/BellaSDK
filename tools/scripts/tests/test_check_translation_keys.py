"""Unit tests for tools/scripts/check_translation_keys.py."""

from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parents[1]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import check_translation_keys as checker  # noqa: E402


class TestCheckTranslationKeys(unittest.TestCase):
    def _write_temp_gd(self, tmpdir: str, name: str, content: str) -> Path:
        path = Path(tmpdir) / name
        path.write_text(content, encoding="utf-8")
        return path

    def test_valid_single_multiline_escaped_and_dynamic_calls(self) -> None:
        catalog = {
            "Hello",
            "Line 1\n\nLine 2",
            "Part one and part two",
        }
        source = """extends Node

func _ready() -> void:
	var a: String = tr("Hello")
	var b: String = tr("Line 1\\n\\nLine 2")
	var c: String = tr(
		(
			"Part one "
			+ "and part two"
		)
	)
	var dyn: String = tr(a)
	var glyph: String = tr("LB")
	# tr("Commented Out Key")
	var literal_text: String = "tr('Inside String')"
	var ignored: String = tr("Not In CSV")  # translation-key: ignore
"""
        with tempfile.TemporaryDirectory() as tmpdir:
            gd_path = self._write_temp_gd(tmpdir, "sample.gd", source)
            violations = checker.check_file(gd_path, catalog)
            self.assertEqual(violations, [])

    def test_reports_missing_single_and_multiline_keys(self) -> None:
        catalog = {"Known Key"}
        source = """extends Node

func _test() -> void:
	var ok: String = tr("Known Key")
	var bad_one: String = tr("Missing Single")
	var bad_multi: String = tr(
		"Missing "
		+ "Multiline"
	)
"""
        with tempfile.TemporaryDirectory() as tmpdir:
            gd_path = self._write_temp_gd(tmpdir, "missing.gd", source)
            violations = checker.check_file(gd_path, catalog)
            self.assertEqual(len(violations), 2)
            self.assertEqual(violations[0].line, 5)
            self.assertEqual(violations[0].key, "Missing Single")
            self.assertEqual(violations[1].line, 6)
            self.assertEqual(violations[1].key, "Missing Multiline")

    def test_main_exits_nonzero_on_missing_key(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            csv_path = Path(tmpdir) / "translations.csv"
            csv_path.write_text('"id","en","es","ru"\n"Hello","Hello","Hola","Привет"\n', encoding="utf-8")
            gd_path = self._write_temp_gd(tmpdir, "bad.gd", 'func f():\n\treturn tr("Unknown")\n')
            exit_code = checker.main(["--csv", str(csv_path), str(gd_path)])
            self.assertEqual(exit_code, 1)


if __name__ == "__main__":
    unittest.main()
