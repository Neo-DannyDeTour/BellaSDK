"""Unit and regression tests for shared process_pbr.py path resolution."""

from __future__ import annotations

import os
import re
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

REPO_ROOT = Path(__file__).resolve().parents[3]
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from tools.blender.common.paths import get_process_pbr_path  # noqa: E402

SCAN_DIRS = ("tools/blender", "tools/scripts")
SELF_REL_PATH = Path(__file__).resolve().relative_to(REPO_ROOT).as_posix()

STALE_PBR_PATTERNS: tuple[tuple[str, re.Pattern[str]], ...] = (
    (
        "stale .agents/skills/pbr/ string path",
        re.compile(r"\.agents/skills/" + r"pbr\b"),
    ),
    (
        'stale "pbr" / "scripts" Path join',
        re.compile(r"""["']\.agents["']\s*/\s*["']skills["']\s*/\s*["']pbr["']"""),
    ),
    (
        'stale ".agents", "skills", "pbr" path tuple',
        re.compile(r"""["']\.agents["']\s*,\s*["']skills["']\s*,\s*["']pbr["']"""),
    ),
)

DUPLICATE_ASSET_PBR_PATTERNS: tuple[tuple[str, re.Pattern[str]], ...] = (
    (
        "hardcoded .agents/skills/asset/scripts/process_pbr.py string",
        re.compile(r"\.agents/skills/asset/scripts/" + r"process_pbr\.py"),
    ),
    (
        'hardcoded ".agents" / "skills" / "asset" / "scripts" / "process_pbr.py" Path join',
        re.compile(
            r"""["']\.agents["']\s*/\s*["']skills["']\s*/\s*["']asset["']"""
            r"""\s*/\s*["']scripts["']\s*/\s*["']process_pbr\.py["']"""
        ),
    ),
)


class TestProcessPbrPaths(unittest.TestCase):
    """Verify get_process_pbr_path() behavior and guard against stale skill paths."""

    def test_get_process_pbr_path_resolves_existing_script(self) -> None:
        with mock.patch.dict(os.environ, {}, clear=False):
            os.environ.pop("BELLASDK_ROOT", None)
            resolved = get_process_pbr_path()

        expected = (
            REPO_ROOT / ".agents" / "skills" / "asset" / "scripts" / "process_pbr.py"
        )
        self.assertEqual(resolved, expected)
        self.assertTrue(resolved.is_file())

    def test_get_process_pbr_path_respects_bellasdk_root_override(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            custom_root = Path(tmp).resolve()
            script = (
                custom_root
                / ".agents"
                / "skills"
                / "asset"
                / "scripts"
                / "process_pbr.py"
            )
            script.parent.mkdir(parents=True, exist_ok=True)
            script.write_text("# stub\n", encoding="utf-8")

            with mock.patch.dict(os.environ, {"BELLASDK_ROOT": str(custom_root)}):
                self.assertEqual(get_process_pbr_path(), script)

    def test_get_process_pbr_path_raises_when_missing(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            empty_root = Path(tmp).resolve()
            expected = (
                empty_root
                / ".agents"
                / "skills"
                / "asset"
                / "scripts"
                / "process_pbr.py"
            )
            with mock.patch.dict(os.environ, {"BELLASDK_ROOT": str(empty_root)}):
                with self.assertRaises(FileNotFoundError) as ctx:
                    get_process_pbr_path()
            self.assertIn(str(expected), str(ctx.exception))

    def test_no_stale_pbr_skill_paths_in_tools(self) -> None:
        violations: list[str] = []
        for rel_dir in SCAN_DIRS:
            base = REPO_ROOT / rel_dir
            for py_file in sorted(base.rglob("*.py")):
                rel_path = py_file.relative_to(REPO_ROOT).as_posix()
                if rel_path == SELF_REL_PATH:
                    continue
                text = py_file.read_text(encoding="utf-8")
                for line_no, line in enumerate(text.splitlines(), 1):
                    for label, pattern in STALE_PBR_PATTERNS:
                        if pattern.search(line):
                            violations.append(f"{rel_path}:{line_no}: {label}")
        self.assertEqual(
            violations,
            [],
            "Found stale .agents/skills/pbr/ references:\n" + "\n".join(violations),
        )

    def test_no_duplicate_process_pbr_path_literals_in_tools(self) -> None:
        allowed = {"tools/blender/common/paths.py", SELF_REL_PATH}
        violations: list[str] = []
        for rel_dir in SCAN_DIRS:
            base = REPO_ROOT / rel_dir
            for py_file in sorted(base.rglob("*.py")):
                rel_path = py_file.relative_to(REPO_ROOT).as_posix()
                if rel_path in allowed:
                    continue
                text = py_file.read_text(encoding="utf-8")
                for line_no, line in enumerate(text.splitlines(), 1):
                    for label, pattern in DUPLICATE_ASSET_PBR_PATTERNS:
                        if pattern.search(line):
                            violations.append(f"{rel_path}:{line_no}: {label}")
        self.assertEqual(
            violations,
            [],
            "Found duplicate hardcoded process_pbr.py paths (use get_process_pbr_path()):\n"
            + "\n".join(violations),
        )


if __name__ == "__main__":
    unittest.main()
