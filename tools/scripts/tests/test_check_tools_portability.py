"""Unit tests for tools/scripts/check_tools_portability.py."""

from __future__ import annotations

import importlib.util
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT_PATH = Path(__file__).resolve().parents[1] / "check_tools_portability.py"
SPEC = importlib.util.spec_from_file_location("check_tools_portability", SCRIPT_PATH)
assert SPEC is not None and SPEC.loader is not None
PORTABILITY = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = PORTABILITY
SPEC.loader.exec_module(PORTABILITY)


class TestCheckToolsPortability(unittest.TestCase):
    """Verify multi-directory default scanning and binary/allowlist guards."""

    def test_default_scan_dirs_include_tools_addons_and_levels(self) -> None:
        self.assertEqual(PORTABILITY.DEFAULT_SCAN_DIRS, ("tools", "addons", "levels"))

    def test_iter_tool_files_scans_tools_addons_and_levels(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for rel in (
                "tools/example.py",
                "addons/sample/settings.cap",
                "levels/sample.tscn",
                "assets/ignored.txt",
                "addons/sample/icon.png",
            ):
                target = root / rel
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text("clean content\n", encoding="utf-8")

            found = {
                p.relative_to(root).as_posix()
                for p in PORTABILITY.iter_tool_files(root)
            }
            self.assertEqual(
                found,
                {
                    "tools/example.py",
                    "addons/sample/settings.cap",
                    "levels/sample.tscn",
                },
            )

    def test_scan_file_detects_hardcoded_paths_and_respects_allowlist(self) -> None:
        linux_prefix = "/" + "home/"
        macos_prefix = "/" + "Users/"
        desktop_prefix = "~" + "/Desktop"

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            scene = root / "levels" / "bad.tscn"
            scene.parent.mkdir(parents=True, exist_ok=True)
            scene.write_text(
                "\n".join([
                    f'file = "{linux_prefix}alice/project/video.ogv"',
                    f'path = "{macos_prefix}bob/file.txt"  # portability: ignore',
                    f'out = "{desktop_prefix}/out.png"',
                ])
                + "\n",
                encoding="utf-8",
            )

            violations = PORTABILITY.scan_file(scene, root)
            self.assertEqual(len(violations), 2)
            self.assertEqual(violations[0].line, 1)
            self.assertEqual(violations[1].line, 3)

    def test_scan_file_skips_binary_nul_bytes(self) -> None:
        linux_prefix = ("/" + "home/").encode("ascii")
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            blob = root / "addons" / "sample" / "cache.dat"
            blob.parent.mkdir(parents=True, exist_ok=True)
            blob.write_bytes(b"\x00\x01\x02" + linux_prefix + b"user/path")

            self.assertEqual(PORTABILITY.scan_file(blob, root), [])


if __name__ == "__main__":
    unittest.main()
