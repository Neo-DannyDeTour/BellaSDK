"""Unit tests for tools/scripts/check_dynamic_autoload_lookups.py."""

from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = Path(__file__).resolve().parents[3]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import check_dynamic_autoload_lookups as checker  # noqa: E402


class TestCheckDynamicAutoloadLookups(unittest.TestCase):
    """Verify .gd autoload detection, .tscn/@tool/allowlist exclusions, and repo compliance."""

    def _create_sample_repo(self, root: Path) -> None:
        (root / "core").mkdir(parents=True, exist_ok=True)
        (root / "core" / "singletons").mkdir(parents=True, exist_ok=True)
        (root / "ui").mkdir(parents=True, exist_ok=True)
        (root / "gameplay").mkdir(parents=True, exist_ok=True)
        (root / "test").mkdir(parents=True, exist_ok=True)

        (root / "core" / "global_settings.gd").write_text("extends Node\n", encoding="utf-8")
        (root / "core" / "global_settings.gd.uid").write_text(
            "uid://gdsettings123\n", encoding="utf-8"
        )
        (root / "core" / "smoke_manager.gd").write_text("extends Node\n", encoding="utf-8")
        (root / "ui" / "in_game_console.tscn").write_text(
            '[gd_scene format=3 uid="uid://tscnconsole123"]\n', encoding="utf-8"
        )
        (root / "project.godot").write_text(
            "[autoload]\n"
            'GlobalSettings="*uid://gdsettings123"\n'
            'SmokeManager="*res://core/smoke_manager.gd"\n'
            'InGameConsole="*uid://tscnconsole123"\n'
            'ShockwaveManager="*res://vfx/shockwave_manager.tscn"\n',
            encoding="utf-8",
        )

    def test_parse_gd_autoloads_excludes_tscn_autoloads(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._create_sample_repo(root)
            gd_autoloads = checker.parse_gd_autoloads(root)
            self.assertEqual(gd_autoloads, frozenset({"GlobalSettings", "SmokeManager"}))

    def test_flags_gd_autoload_dynamic_root_lookups(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._create_sample_repo(root)
            gd_autoloads = checker.parse_gd_autoloads(root)

            script = root / "gameplay" / "bad.gd"
            script.write_text(
                "extends Node\n"
                'const BAD_PATH: NodePath = ^"/root/GlobalSettings"\n'
                "func f() -> void:\n"
                '\tvar a: Node = get_node_or_null("/root/SmokeManager")\n'
                '\tvar b: Node = get_tree().root.get_node_or_null("GlobalSettings")\n'
                '\tif has_node("/root/SmokeManager"):\n'
                '\t\tvar c: Node = get_node("/root/SmokeManager")\n',
                encoding="utf-8",
            )
            violations = checker.check_file(script, gd_autoloads)
            self.assertEqual(
                [(v.line, v.autoload) for v in violations],
                [
                    (2, "GlobalSettings"),
                    (4, "SmokeManager"),
                    (5, "GlobalSettings"),
                    (6, "SmokeManager"),
                    (7, "SmokeManager"),
                ],
            )

    def test_allows_tscn_autoloads_and_comments(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._create_sample_repo(root)
            gd_autoloads = checker.parse_gd_autoloads(root)

            script = root / "gameplay" / "tscn_ok.gd"
            script.write_text(
                "extends Node\n"
                'const CONSOLE_PATH: NodePath = ^"/root/InGameConsole"\n'
                "func f() -> void:\n"
                '\t# Do not use get_node_or_null("/root/GlobalSettings") here\n'
                '\tvar c: Node = get_node_or_null("/root/InGameConsole")\n'
                '\tvar s: Node = get_tree().root.get_node_or_null("ShockwaveManager")\n',
                encoding="utf-8",
            )
            self.assertEqual(checker.check_file(script, gd_autoloads), [])

    def test_allows_inline_and_preceding_allowlist_comments(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._create_sample_repo(root)
            gd_autoloads = checker.parse_gd_autoloads(root)

            script = root / "gameplay" / "allowlisted.gd"
            script.write_text(
                "extends Node\n"
                "func f() -> void:\n"
                '\tvar a: Node = get_node_or_null("/root/GlobalSettings") # dynamic-autoload-lookup: ignore\n'
                "\t# dynamic-autoload-lookup: ignore -- init-order cycle\n"
                '\tvar b: Node = get_tree().root.get_node_or_null("SmokeManager")\n',
                encoding="utf-8",
            )
            self.assertEqual(checker.check_file(script, gd_autoloads), [])

    def test_skips_tool_scripts_tests_and_system_locator(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._create_sample_repo(root)
            gd_autoloads = checker.parse_gd_autoloads(root)

            tool_script = root / "gameplay" / "editor_tool.gd"
            tool_script.write_text(
                "@tool\n"
                "extends Node\n"
                "func f() -> void:\n"
                '\tvar a: Node = get_node_or_null("/root/SmokeManager")\n',
                encoding="utf-8",
            )
            test_script = root / "test" / "test_sample.gd"
            test_script.write_text(
                "extends Node\n"
                "func f() -> void:\n"
                '\tvar a: Node = get_node_or_null("/root/SmokeManager")\n',
                encoding="utf-8",
            )
            locator_script = root / "core" / "singletons" / "system_locator.gd"
            locator_script.write_text(
                "extends Node\n"
                "func f() -> void:\n"
                '\tvar a: Node = get_node_or_null("/root/SmokeManager")\n',
                encoding="utf-8",
            )

            self.assertEqual(checker.check_file(tool_script, gd_autoloads), [])
            collected = checker.collect_gd_files([root], root)
            self.assertNotIn(test_script, collected)
            self.assertNotIn(locator_script, collected)

    def test_repository_passes_check(self) -> None:
        gd_autoloads = checker.parse_gd_autoloads(REPO_ROOT)
        self.assertIn("GlobalSettings", gd_autoloads)
        self.assertIn("SmokeManager", gd_autoloads)
        self.assertNotIn("InGameConsole", gd_autoloads)
        self.assertNotIn("SonarManager", gd_autoloads)
        self.assertNotIn("ShockwaveManager", gd_autoloads)

        violations: list[checker.Violation] = []
        for gd_file in checker.collect_gd_files([REPO_ROOT], REPO_ROOT):
            violations.extend(checker.check_file(gd_file, gd_autoloads))
        self.assertEqual(violations, [])


if __name__ == "__main__":
    unittest.main()
