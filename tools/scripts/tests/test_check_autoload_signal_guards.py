"""Unit tests for tools/scripts/check_autoload_signal_guards.py."""

from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parents[1]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import check_autoload_signal_guards as checker  # noqa: E402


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

    def test_check_file_detects_redundant_autoload_signal_guards(self) -> None:
        declared = {
            "Events": frozenset({"monster_roared", "player_cinematic_lock_requested"}),
            "GlobalSettings": frozenset({"setting_changed"}),
        }
        source = """extends Node

func _test(target: Node) -> void:
\tif is_instance_valid(Events) and Events.has_signal(&"monster_roared"):
\t\tEvents.monster_roared.emit(1.0)
\tif is_instance_valid(Events) and Events.has_signal("player_cinematic_lock_requested"):
\t\tEvents.player_cinematic_lock_requested.emit(true)
\tif GlobalSettings.has_signal('setting_changed'):
\t\tpass
\tif Events.has_signal(&"dynamic_undeclared_signal"):
\t\tpass
\tif target.has_signal(&"monster_roared"):
\t\tpass
"""
        with tempfile.TemporaryDirectory() as tmpdir:
            gd_path = self._write_file(Path(tmpdir), "sample.gd", source)
            violations = checker.check_file(gd_path, declared)
            self.assertEqual(len(violations), 3)
            self.assertEqual(
                [(v.line, v.autoload, v.signal_name) for v in violations],
                [
                    (4, "Events", "monster_roared"),
                    (6, "Events", "player_cinematic_lock_requested"),
                    (8, "GlobalSettings", "setting_changed"),
                ],
            )

    def test_check_file_honors_allowlist_comment_and_ignores_comments_and_strings(self) -> None:
        declared = {
            "Events": frozenset({"monster_roared"}),
            "GlobalSettings": frozenset({"setting_changed"}),
        }
        source = """extends Node

func _test() -> void:
\t# Events.has_signal(&"monster_roared")
\tvar text: String = "Events.has_signal('monster_roared')"
\tif Events.has_signal(&"monster_roared"):  # autoload-signal-guard: ignore
\t\tpass
\tif GlobalSettings.has_signal("setting_changed"):  # autoload-signal-guard: ignore
\t\tpass
"""
        with tempfile.TemporaryDirectory() as tmpdir:
            gd_path = self._write_file(Path(tmpdir), "ignored.gd", source)
            violations = checker.check_file(gd_path, declared)
            self.assertEqual(violations, [])

    def test_parse_declared_signals_reads_static_declarations(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            repo_root = Path(tmpdir)
            self._write_file(
                repo_root,
                "core/events.gd",
                'extends Node\nsignal monster_roared(duration: float)\n# signal commented_out\n',
            )
            self._write_file(
                repo_root,
                "core/global_settings.gd",
                'extends Node\nsignal setting_changed(key: String)\n',
            )
            declared = checker.parse_declared_signals(repo_root)
            self.assertEqual(declared["Events"], frozenset({"monster_roared"}))
            self.assertEqual(declared["GlobalSettings"], frozenset({"setting_changed"}))


if __name__ == "__main__":
    unittest.main()
