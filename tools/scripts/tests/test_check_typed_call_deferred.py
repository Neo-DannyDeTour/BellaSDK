"""Unit tests for tools/scripts/check_typed_call_deferred.py."""

from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parents[1]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import check_typed_call_deferred as checker  # noqa: E402


class TestCheckTypedCallDeferred(unittest.TestCase):
    """Verify typed Callable and call_deferred() static checks and path filtering."""

    def _check_source(self, source: str, rel_path: str = "core/sample.gd") -> list[checker.Violation]:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            target = root / rel_path
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(source, encoding="utf-8")
            return checker.check_file(target)

    def test_detects_string_and_stringname_callable_constructors(self) -> None:
        source = (
            "func _test(obj: Node) -> void:\n"
            '\tvar a: Callable = Callable(obj, "fn")\n'
            "\tvar b: Callable = Callable(obj, 'fn_single')\n"
            '\tvar c: Callable = Callable(obj, &"fn_name")\n'
            "\tvar d: Callable = Callable(obj, &'fn_name_single')\n"
            '\tCallable(obj, &"deferred_fn").call_deferred()\n'
            '\tCallable(self, "self_deferred_fn").call_deferred(1, 2)\n'
        )
        violations = self._check_source(source)
        self.assertEqual([v.line for v in violations], [2, 3, 4, 5, 6, 7])
        for v in violations:
            self.assertIn("Callable(obj, method)", v.reason)

    def test_detects_multiline_and_nested_receiver_callable_constructors(self) -> None:
        source = (
            "func _test() -> void:\n"
            "\tvar cb1: Callable = Callable(\n"
            "\t\tget_node(\"Child\"),\n"
            '\t\t&"_on_ready"\n'
            "\t)\n"
            '\tvar cb2: Callable = Callable(find_target(1, 2), "trigger")\n'
        )
        violations = self._check_source(source)
        self.assertEqual([v.line for v in violations], [2, 6])

    def test_allows_empty_callable_and_typed_first_class_callables(self) -> None:
        source = (
            "func _handler() -> void:\n"
            "\tpass\n"
            "\n"
            "func _test(obj: Node) -> void:\n"
            "\tvar empty_cb: Callable = Callable()\n"
            "\tvar copy_cb: Callable = Callable(empty_cb)\n"
            "\tvar direct_cb: Callable = _handler\n"
            "\tvar member_cb: Callable = obj.queue_free\n"
            "\t_handler.call_deferred()\n"
            "\tobj.queue_free.call_deferred()\n"
            '\t# Callable(obj, "ignored_in_comment")\n'
            '\tvar doc: String = \'Callable(obj, &"ignored_in_string")\'\n'
        )
        violations = self._check_source(source)
        self.assertEqual(violations, [])

    def test_allowlist_comment_suppresses_callable_and_call_deferred_violations(self) -> None:
        source = (
            "func _test(obj: Node) -> void:\n"
            '\tvar a: Callable = Callable(obj, "fn")  # typed-call-deferred: ignore\n'
            '\tCallable(obj, &"fn").call_deferred()  # typed-call-deferred: ignore\n'
            "\tvar b: Callable = Callable(\n"
            "\t\tobj,\n"
            '\t\t&"multiline_fn"  # typed-call-deferred: ignore\n'
            "\t)\n"
            '\tcall_deferred("legacy_fn")  # typed-call-deferred: ignore\n'
        )
        violations = self._check_source(source)
        self.assertEqual(violations, [])

    def test_detects_legacy_call_deferred_forms(self) -> None:
        source = (
            "const METHOD_SYNC: StringName = &\"_sync\"\n"
            "func _test(obj: Node) -> void:\n"
            '\tcall_deferred("_sync")\n'
            '\tself.call_deferred(&"_sync")\n'
            '\tobj.call_deferred("_sync")\n'
            "\tobj.call_deferred(METHOD_SYNC)\n"
        )
        violations = self._check_source(source)
        self.assertEqual([v.line for v in violations], [3, 4, 5, 6])

    def test_collect_gd_files_includes_test_and_molotok_and_excludes_third_party_addons(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            expected_included = [
                "core/game.gd",
                "levels/testbed_loader.gd",
                "test/unit/test_sample.gd",
                "addons/molotok/molotok_viewport_controller.gd",
            ]
            expected_excluded = [
                "addons/SunshineClouds2/cloud.gd",
                "addons/assets_manager/plugin.gd",
                "addons/godot_arkit/arkit.gd",
                "addons/hammerforge/brush.gd",
                "addons/renderdoc_launcher/launcher.gd",
                "addons/gut/gut.gd",
                ".godot/generated.gd",
                ".git/hooks/sample.gd",
            ]
            for rel in expected_included + expected_excluded:
                p = root / rel
                p.parent.mkdir(parents=True, exist_ok=True)
                p.write_text("extends Node\n", encoding="utf-8")

            collected = checker.collect_gd_files([], root)
            collected_rel = [p.resolve().relative_to(root.resolve()).as_posix() for p in collected]
            self.assertEqual(collected_rel, sorted(expected_included))

    def test_main_returns_nonzero_on_violation_and_zero_when_clean(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            bad_file = root / "bad.gd"
            bad_file.write_text(
                'func f(obj: Node) -> void:\n\tCallable(obj, &"boom").call_deferred()\n',
                encoding="utf-8",
            )
            good_file = root / "good.gd"
            good_file.write_text(
                "func f(obj: Node) -> void:\n\tobj.queue_free.call_deferred()\n",
                encoding="utf-8",
            )
            self.assertEqual(checker.main([str(bad_file)]), 1)
            self.assertEqual(checker.main([str(good_file)]), 0)


if __name__ == "__main__":
    unittest.main()
