#!/usr/bin/env python3
"""Unit tests for .github/scripts/run_godot_with_stderr_gate.py."""

from __future__ import annotations

import importlib.util
import pathlib
import sys
import unittest

REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]
SCRIPT_PATH = REPO_ROOT / ".github" / "scripts" / "run_godot_with_stderr_gate.py"


def _load_module():
    spec = importlib.util.spec_from_file_location("run_godot_with_stderr_gate", SCRIPT_PATH)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


GATE = _load_module()


class RunGodotWithStderrGateTests(unittest.TestCase):
    def test_clean_stderr_has_zero_violations(self) -> None:
        lines = [
            "WARNING: 1 ObjectDB instance was leaked at exit.",
            "   at: cleanup (core/object/object.cpp:2609)",
        ]
        self.assertEqual(GATE.find_unallowlisted_errors(lines), [])

    def test_detects_error_and_script_error_lines(self) -> None:
        lines = [
            "ERROR: Resource file not found: res://vfx/reaction.gdshader",
            "SCRIPT ERROR: Parse Error: Could not preload resource file \"res://missing.gd\".",
        ]
        violations = GATE.find_unallowlisted_errors(lines)
        self.assertEqual(len(violations), 2)

    def test_allowlist_permits_exact_headless_noise_only(self) -> None:
        lines = [
            "ERROR: Dummy headless driver notice",
            "ERROR: Resource file not found: res://missing.png",
        ]
        violations = GATE.find_unallowlisted_errors(
            lines, allowlist_patterns=[r"^ERROR: Dummy headless driver notice$"]
        )
        self.assertEqual(
            violations,
            ["ERROR: Resource file not found: res://missing.png"],
        )

    def test_allowlist_cannot_suppress_missing_resource_or_parse_errors(self) -> None:
        lines = [
            "ERROR: Failed loading resource: res://vfx/reaction.gdshader.",
            "SCRIPT ERROR: Parse Error: Unexpected token.",
            "ERROR: Error importing 'res://assets/broken.png'.",
        ]
        violations = GATE.find_unallowlisted_errors(lines, allowlist_patterns=[r".*"])
        self.assertEqual(len(violations), 3)

    def test_main_fails_when_command_exits_zero_with_stderr_error(self) -> None:
        rc = GATE.main(
            [
                "--",
                sys.executable,
                "-c",
                "import sys; sys.stderr.write('ERROR: Missing res://broken.gdshader\\n')",
            ]
        )
        self.assertEqual(rc, 1)

    def test_main_passes_when_command_exits_zero_with_clean_stderr(self) -> None:
        rc = GATE.main(
            [
                "--",
                sys.executable,
                "-c",
                "import sys; print('ok'); sys.stderr.write('WARNING: benign\\n')",
            ]
        )
        self.assertEqual(rc, 0)

    def test_main_propagates_nonzero_exit_code(self) -> None:
        rc = GATE.main(["--", sys.executable, "-c", "import sys; sys.exit(3)"])
        self.assertEqual(rc, 3)


if __name__ == "__main__":
    unittest.main()
