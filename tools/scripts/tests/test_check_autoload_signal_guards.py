"""Unit tests for tools/scripts/check_autoload_signal_guards.py."""

from __future__ import annotations

import contextlib
import io
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parents[1]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import check_autoload_signal_guards as checker  # noqa: E402


def _make_sample_project(root: Path) -> None:
    """Create a minimal Godot project with res://, uid://, and .tscn autoloads."""
    (root / "core").mkdir(parents=True, exist_ok=True)
    (root / "ui").mkdir(parents=True, exist_ok=True)
    (root / "addons" / "third_party").mkdir(parents=True, exist_ok=True)
    (root / "addons" / "molotok").mkdir(parents=True, exist_ok=True)
    (root / "test" / "unit").mkdir(parents=True, exist_ok=True)

    # 1. Direct res:// autoload with inner class signal that must be ignored
    (root / "core" / "global_settings.gd").write_text(
        "extends Node\n\n"
        "signal setting_changed(key: String)\n"
        "# signal commented_out\n\n"
        "class InnerHelper:\n"
        "\tsignal inner_only_signal\n",
        encoding="utf-8",
    )

    # 2. uid:// autoload resolved via .gd.uid sidecar
    (root / "core" / "save_manager.gd").write_text(
        "extends Node\n\n"
        "signal load_completed(base_path: String, same_level: bool)\n"
        "signal save_completed\n",
        encoding="utf-8",
    )
    (root / "core" / "save_manager.gd.uid").write_text("uid://save123\n", encoding="utf-8")

    # 3. uid:// autoload pointing to a .tscn scene with an ExtResource path root script
    (root / "ui" / "input_helper.gd").write_text(
        "extends Node\n\n"
        "signal active_device_changed(device_type: int, joypad_id: int)\n"
        "signal controller_family_changed(family: String)\n",
        encoding="utf-8",
    )
    (root / "ui" / "input_helper.tscn").write_text(
        '[gd_scene format=3 uid="uid://input999"]\n\n'
        '[ext_resource type="Script" path="res://ui/input_helper.gd" id="1_inp"]\n\n'
        '[node name="InputHelper" type="Node"]\n'
        'script = ExtResource("1_inp")\n',
        encoding="utf-8",
    )

    # 4. res:// .tscn autoload whose root script is referenced only by uid://
    (root / "core" / "gesture_input_manager.gd").write_text(
        "extends Node\n\n"
        "signal action_triggered(action: String, gesture: String)\n",
        encoding="utf-8",
    )
    (root / "core" / "gesture_input_manager.gd.uid").write_text(
        "uid://gesture777\n", encoding="utf-8"
    )
    (root / "core" / "gesture_input_manager.tscn").write_text(
        '[gd_scene format=3 uid="uid://gesture_scene"]\n\n'
        '[ext_resource type="Script" uid="uid://gesture777" id="1_ges"]\n\n'
        '[node name="GestureInputManager" type="Node"]\n'
        'script = ExtResource("1_ges")\n',
        encoding="utf-8",
    )

    (root / "project.godot").write_text(
        '[application]\nconfig/name="Test"\n\n'
        "[autoload]\n"
        'GlobalSettings="*res://core/global_settings.gd"\n'
        'SaveManager="*uid://save123"\n'
        'InputHelper="*uid://input999"\n'
        'GestureInputManager="*res://core/gesture_input_manager.tscn"\n',
        encoding="utf-8",
    )


class TestCheckAutoloadSignalGuards(unittest.TestCase):
    def _write_file(self, root: Path, rel_path: str, content: str) -> Path:
        path = root / rel_path
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")
        return path

    def test_collect_gd_files_includes_first_party_addons_and_skips_third_party_and_test(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            repo_root = Path(tmpdir)
            expected_included = [
                self._write_file(repo_root, "core/events.gd", "extends Node\n"),
                self._write_file(
                    repo_root,
                    "addons/detour_event_sequencer/event_sequence_trigger.gd",
                    "extends Area3D\n",
                ),
                self._write_file(repo_root, "addons/molotok/plugin.gd", "extends EditorPlugin\n"),
                self._write_file(repo_root, "addons/ci_tools/validate_leaks.gd", "extends Node\n"),
                self._write_file(repo_root, "addons/KGB_Agent/agent.gd", "extends Node\n"),
            ]
            # Third-party addons, loose addon files, test/, and hidden dirs must be excluded.
            self._write_file(repo_root, "addons/SunshineClouds2/cloud.gd", "extends Node\n")
            self._write_file(repo_root, "addons/gut/gut.gd", "extends Node\n")
            self._write_file(repo_root, "addons/hammerforge/plugin.gd", "extends Node\n")
            self._write_file(repo_root, "addons/loose_script.gd", "extends Node\n")
            self._write_file(repo_root, "test/unit/test_sample.gd", "extends Node\n")
            self._write_file(
                repo_root, "addons/detour_event_sequencer/test/test_internal.gd", "extends Node\n"
            )
            self._write_file(repo_root, ".godot/imported.gd", "extends Node\n")

            collected = checker.collect_gd_files([], repo_root)
            self.assertEqual(collected, sorted(expected_included))

    def test_parse_declared_signals_resolves_project_godot_res_uid_and_tscn(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            repo_root = Path(tmpdir)
            _make_sample_project(repo_root)

            declared = checker.parse_declared_signals(repo_root)
            self.assertEqual(
                set(declared.keys()),
                {"GlobalSettings", "SaveManager", "InputHelper", "GestureInputManager"},
            )
            self.assertEqual(declared["GlobalSettings"], frozenset({"setting_changed"}))
            self.assertNotIn("inner_only_signal", declared["GlobalSettings"])
            self.assertEqual(
                declared["SaveManager"],
                frozenset({"load_completed", "save_completed"}),
            )
            self.assertEqual(
                declared["InputHelper"],
                frozenset({"active_device_changed", "controller_family_changed"}),
            )
            self.assertEqual(
                declared["GestureInputManager"],
                frozenset({"action_triggered"}),
            )

    def test_check_file_detects_has_signal_guards_and_signal_constructor_shims(self) -> None:
        declared = {
            "Events": frozenset({"monster_roared", "player_cinematic_lock_requested"}),
            "GlobalSettings": frozenset({"setting_changed"}),
            "InputHelper": frozenset({"active_device_changed"}),
            "SaveManager": frozenset({"load_completed"}),
            "GestureInputManager": frozenset({"action_triggered"}),
        }
        source = """extends Node

func _test(target: Node, dynamic_signal: StringName) -> void:
\tif is_instance_valid(Events) and Events.has_signal(&"monster_roared"):
\t\tEvents.monster_roared.emit(1.0)
\tif is_instance_valid(SaveManager) and SaveManager.has_signal("load_completed"):
\t\tpass
\tif GlobalSettings.has_signal('setting_changed'):
\t\tpass
\tif is_instance_valid(InputHelper) and InputHelper.has_signal(&"active_device_changed"):
\t\tif not Signal(InputHelper, &"active_device_changed").is_connected(_cb):
\t\t\tSignal(InputHelper, "active_device_changed").connect(_cb)
\tvar sig: Signal = Signal(
\t\tGestureInputManager,
\t\t'action_triggered'
\t)
\tif Events.has_signal(&"dynamic_undeclared_signal"):
\t\tpass
\tif Events.has_signal(dynamic_signal):
\t\tvar dyn: Signal = Signal(Events, dynamic_signal)
\tif target.has_signal(&"monster_roared"):
\t\tvar other: Signal = Signal(target, &"monster_roared")
\tif wrapper.InputHelper.has_signal(&"active_device_changed"):
\t\tpass
"""
        with tempfile.TemporaryDirectory() as tmpdir:
            gd_path = self._write_file(Path(tmpdir), "sample.gd", source)
            violations = checker.check_file(gd_path, declared)
            self.assertEqual(
                [(v.line, v.kind, v.autoload, v.signal_name) for v in violations],
                [
                    (4, "has_signal", "Events", "monster_roared"),
                    (6, "has_signal", "SaveManager", "load_completed"),
                    (8, "has_signal", "GlobalSettings", "setting_changed"),
                    (10, "has_signal", "InputHelper", "active_device_changed"),
                    (11, "Signal", "InputHelper", "active_device_changed"),
                    (12, "Signal", "InputHelper", "active_device_changed"),
                    (13, "Signal", "GestureInputManager", "action_triggered"),
                ],
            )

    def test_check_file_honors_allowlist_comment_and_ignores_comments_and_strings(self) -> None:
        declared = {
            "Events": frozenset({"monster_roared"}),
            "GlobalSettings": frozenset({"setting_changed"}),
            "InputHelper": frozenset({"active_device_changed"}),
        }
        source = """extends Node

func _test(signal_name: StringName) -> void:
\t# Events.has_signal(&"monster_roared")
\t# Signal(InputHelper, &"active_device_changed")
\tvar text: String = "Events.has_signal('monster_roared')"
\tvar shim_text: String = 'Signal(InputHelper, "active_device_changed")'
\tvar block: String = \"\"\"
\tEvents.has_signal(&"monster_roared")
\tSignal(InputHelper, &"active_device_changed")
\t\"\"\"
\tif Events.has_signal(&"monster_roared"):  # autoload-signal-guard: ignore
\t\tpass
\tif GlobalSettings.has_signal("setting_changed"):  # autoload-signal-guard: ignore
\t\tpass
\tvar s: Signal = Signal(InputHelper, &"active_device_changed")  # autoload-signal-guard: ignore
\tif Events.has_signal(signal_name):
\t\tvar dyn: Signal = Signal(Events, signal_name)
"""
        with tempfile.TemporaryDirectory() as tmpdir:
            gd_path = self._write_file(Path(tmpdir), "ignored.gd", source)
            violations = checker.check_file(gd_path, declared)
            self.assertEqual(violations, [])

    def test_main_scans_all_autoloads_and_sets_exit_codes(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            root = Path(tmpdir)
            _make_sample_project(root)

            # Violations in excluded dirs must be ignored
            self._write_file(
                root,
                "addons/third_party/plugin.gd",
                'func f() -> void:\n\tif InputHelper.has_signal(&"active_device_changed"):\n\t\tpass\n',
            )
            self._write_file(
                root,
                "test/unit/test_input.gd",
                'func test_it() -> void:\n\tvar s: Signal = Signal(InputHelper, &"active_device_changed")\n',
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
            self.assertIn("against 4 autoload(s)", stdout_buf.getvalue())

            # Violation in first-party addon must fail with exit code 1
            self._write_file(
                root,
                "addons/molotok/bad_hook.gd",
                'func f() -> void:\n'
                '\tif InputHelper.has_signal(&"active_device_changed"):\n'
                '\t\tSignal(InputHelper, &"active_device_changed").connect(_cb)\n',
            )
            stdout_buf = io.StringIO()
            stderr_buf = io.StringIO()
            with (
                contextlib.redirect_stdout(stdout_buf),
                contextlib.redirect_stderr(stderr_buf),
            ):
                exit_fail = checker.main(["--project-root", str(root)])
            self.assertEqual(exit_fail, 1)
            err_out = stderr_buf.getvalue()
            self.assertIn("addons/molotok/bad_hook.gd:2", err_out)
            self.assertIn("addons/molotok/bad_hook.gd:3", err_out)
            self.assertIn("Signal(InputHelper, 'active_device_changed')", err_out)


if __name__ == "__main__":
    unittest.main()
