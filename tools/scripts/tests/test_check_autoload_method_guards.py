"""Unit tests for tools/scripts/check_autoload_method_guards.py."""

from __future__ import annotations

import contextlib
import io
from pathlib import Path
import sys
import tempfile
import unittest

SCRIPTS_DIR = Path(__file__).resolve().parents[1]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import check_autoload_method_guards as checker  # noqa: E402


def _make_sample_project(root: Path) -> None:
    """Create a minimal Godot project with res://, uid://, and .tscn autoloads."""
    (root / "core").mkdir(parents=True, exist_ok=True)
    (root / "ui").mkdir(parents=True, exist_ok=True)
    (root / "addons" / "third_party").mkdir(parents=True, exist_ok=True)
    (root / "test" / "unit").mkdir(parents=True, exist_ok=True)

    # 1. Direct res:// autoload
    (root / "core" / "global_settings.gd").write_text(
        "extends Node\n\n"
        "func get_setting(section: String, key: String, default_val: Variant) -> Variant:\n"
        "\treturn default_val\n\n"
        "static func ensure_default_actions() -> void:\n"
        "\tpass\n\n"
        "class InnerHelper:\n"
        "\tfunc inner_only() -> void:\n"
        "\t\tpass\n",
        encoding="utf-8",
    )

    # 2. uid:// autoload resolved via .gd.uid sidecar
    (root / "core" / "save_manager.gd").write_text(
        "extends Node\n\n"
        "func has_saves() -> bool:\n"
        "\treturn false\n\n"
        "func create_save() -> void:\n"
        "\tpass\n",
        encoding="utf-8",
    )
    (root / "core" / "save_manager.gd.uid").write_text("uid://save123\n", encoding="utf-8")

    # 3. uid:// autoload pointing to a .tscn scene with an ExtResource root script
    (root / "ui" / "subtitle_layer.gd").write_text(
        "extends CanvasLayer\n\n"
        "func show_caption(text: String) -> void:\n"
        "\tpass\n",
        encoding="utf-8",
    )
    (root / "ui" / "subtitle_layer.tscn").write_text(
        '[gd_scene format=3 uid="uid://sub999"]\n\n'
        '[ext_resource type="Script" path="res://ui/subtitle_layer.gd" id="1_sub"]\n\n'
        '[node name="SubtitleLayer" type="CanvasLayer"]\n'
        'script = ExtResource("1_sub")\n',
        encoding="utf-8",
    )

    (root / "project.godot").write_text(
        '[application]\nconfig/name="Test"\n\n'
        "[autoload]\n"
        'GlobalSettings="*res://core/global_settings.gd"\n'
        'SaveManager="*uid://save123"\n'
        'SubtitleLayer="*uid://sub999"\n',
        encoding="utf-8",
    )


class TestAutoloadResolution(unittest.TestCase):
    """Verify [autoload] resolution across res://, uid:// sidecars, and .tscn scenes."""

    def test_loads_static_methods_and_ignores_inner_class_methods(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _make_sample_project(root)

            methods = checker.load_autoload_methods(root)
            self.assertEqual(
                set(methods.keys()),
                {"GlobalSettings", "SaveManager", "SubtitleLayer"},
            )
            self.assertIn("get_setting", methods["GlobalSettings"])
            self.assertIn("ensure_default_actions", methods["GlobalSettings"])
            self.assertNotIn("inner_only", methods["GlobalSettings"])
            self.assertEqual(methods["SaveManager"], frozenset({"has_saves", "create_save"}))
            self.assertEqual(methods["SubtitleLayer"], frozenset({"show_caption"}))


class TestCheckFileViolations(unittest.TestCase):
    """Verify detection of positive violations, allowlists, masking, and non-autoload calls."""

    def test_detects_positive_has_method_and_call_violations(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _make_sample_project(root)
            methods = checker.load_autoload_methods(root)

            script = root / "ui" / "panel.gd"
            script.write_text(
                "extends Control\n\n"
                "func _ready() -> void:\n"
                '\tif is_instance_valid(SaveManager) and SaveManager.has_method(&"has_saves"):\n'
                "\t\tSaveManager.has_saves()\n"
                '\tif GlobalSettings.has_method("get_setting"):\n'
                "\t\tvar _v: Variant = GlobalSettings.call(\n"
                '\t\t\t&"get_setting", "Gameplay", "show_item_prompts", true\n'
                "\t\t)\n"
                "\tif SubtitleLayer.has_method('show_caption'):\n"
                "\t\tSubtitleLayer.call('show_caption', 'hi')\n",
                encoding="utf-8",
            )

            violations = checker.check_file(script, methods)
            found = [(v.line, v.autoload_name, v.call_kind, v.method_name) for v in violations]
            self.assertEqual(
                found,
                [
                    (4, "SaveManager", "has_method", "has_saves"),
                    (6, "GlobalSettings", "has_method", "get_setting"),
                    (7, "GlobalSettings", "call", "get_setting"),
                    (10, "SubtitleLayer", "has_method", "show_caption"),
                    (11, "SubtitleLayer", "call", "show_caption"),
                ],
            )

    def test_respects_allowlist_comment(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _make_sample_project(root)
            methods = checker.load_autoload_methods(root)

            script = root / "ui" / "allowed.gd"
            script.write_text(
                "extends Control\n\n"
                "func _ready() -> void:\n"
                '\tif SaveManager.has_method(&"has_saves"):  # autoload-method-guard: ignore\n'
                '\t\tSaveManager.call(&"create_save")  # autoload-method-guard: ignore\n',
                encoding="utf-8",
            )

            violations = checker.check_file(script, methods)
            self.assertEqual(violations, [])

    def test_ignores_masked_strings_and_comments(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _make_sample_project(root)
            methods = checker.load_autoload_methods(root)

            script = root / "ui" / "masked.gd"
            script.write_text(
                "extends Control\n\n"
                '# SaveManager.has_method(&"has_saves")\n'
                '# GlobalSettings.call(&"get_setting", "A", "B", true)\n'
                'const DOC_DOUBLE: String = "SaveManager.has_method(\'has_saves\')"\n'
                "const DOC_SINGLE: String = 'GlobalSettings.call(\"get_setting\")'\n"
                'const DOC_TRIPLE: String = """\n'
                'SaveManager.has_method("has_saves")\n'
                'GlobalSettings.call(&"get_setting", "A", "B", true)\n'
                '"""\n',
                encoding="utf-8",
            )

            violations = checker.check_file(script, methods)
            self.assertEqual(violations, [])

    def test_ignores_non_autoload_and_non_static_calls(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _make_sample_project(root)
            methods = checker.load_autoload_methods(root)

            script = root / "ui" / "non_autoload.gd"
            script.write_text(
                "extends Control\n\n"
                "func _ready() -> void:\n"
                "\tvar parent: Node = get_parent()\n"
                '\tif is_instance_valid(parent) and parent.has_method("toggle_pause"):\n'
                '\t\tparent.call("toggle_pause")\n'
                '\tif SaveManager.has_signal(&"save_completed"):\n'
                "\t\tpass\n"
                '\tif SaveManager.has_method(&"nonexistent_optional_hook"):\n'
                "\t\tpass\n"
                '\tif wrapper.SaveManager.has_method(&"has_saves"):\n'
                "\t\tpass\n"
                "\tvar dynamic_name: StringName = _pick_method()\n"
                "\tSaveManager.call(dynamic_name)\n",
                encoding="utf-8",
            )

            violations = checker.check_file(script, methods)
            self.assertEqual(violations, [])

    def test_excludes_addons_and_test_directories_and_sets_exit_codes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _make_sample_project(root)

            # Violations in excluded dirs must be ignored
            (root / "addons" / "third_party" / "plugin.gd").write_text(
                'func f() -> void:\n\tif SaveManager.has_method("has_saves"):\n\t\tpass\n',
                encoding="utf-8",
            )
            (root / "test" / "unit" / "test_save.gd").write_text(
                'func test_it() -> void:\n\tif SaveManager.has_method("has_saves"):\n\t\tpass\n',
                encoding="utf-8",
            )

            stdout_buf = io.StringIO()
            stderr_buf = io.StringIO()
            with (
                contextlib.redirect_stdout(stdout_buf),
                contextlib.redirect_stderr(stderr_buf),
            ):
                exit_clean = checker.main(["--project-root", str(root)])
            self.assertEqual(exit_clean, 0)
            self.assertEqual(stderr_buf.getvalue(), "")

            # Adding a violation in a runtime file must fail with exit code 1
            (root / "ui" / "bad.gd").write_text(
                'func f() -> void:\n\tif SaveManager.has_method("has_saves"):\n\t\tpass\n',
                encoding="utf-8",
            )
            stdout_buf = io.StringIO()
            stderr_buf = io.StringIO()
            with (
                contextlib.redirect_stdout(stdout_buf),
                contextlib.redirect_stderr(stderr_buf),
            ):
                exit_fail = checker.main(["--project-root", str(root)])
            self.assertEqual(exit_fail, 1)
            self.assertIn("ui/bad.gd:2", stderr_buf.getvalue())


if __name__ == "__main__":
    unittest.main()
