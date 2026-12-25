"""Unit tests for tools/scripts/run_gut_tests.py."""

from __future__ import annotations

import contextlib
import io
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

REPO_ROOT = Path(__file__).resolve().parents[1]
SCRIPTS_DIR = REPO_ROOT / "tools" / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import run_gut_tests  # noqa: E402


class RunGutTestsUnitTest(unittest.TestCase):
    def setUp(self) -> None:
        self.base = Path(tempfile.mkdtemp(prefix="test-run-gut-"))
        self.repo = self.base / "repo"
        self.repo.mkdir()
        (self.repo / ".gut-version").write_text("v9.7.1\n", encoding="utf-8")
        (self.repo / ".gutconfig.json").write_text("{}\n", encoding="utf-8")
        stubs_path = self.repo / ".github" / "scripts" / "create_excluded_asset_stubs.py"
        stubs_path.parent.mkdir(parents=True, exist_ok=True)
        stubs_path.write_text("#!/usr/bin/env python3\n", encoding="utf-8")

        self.gut_origin = self._create_mock_gut_repo()

    def tearDown(self) -> None:
        run_gut_tests.remove_tree(self.base)

    def _git(self, cwd: Path, *args: str) -> None:
        subprocess.run(
            ["git", *args],
            cwd=str(cwd),
            check=True,
            capture_output=True,
            text=True,
        )

    def _create_mock_gut_repo(self) -> Path:
        """Create a local git repository tagged v9.7.1 and v9.8.0 with addons/gut/."""
        origin = self.base / "mock-gut-origin"
        origin.mkdir()
        self._git(origin, "init")
        self._git(origin, "config", "user.name", "Test User")
        self._git(origin, "config", "user.email", "test@example.com")

        addon_dir = origin / "addons" / "gut"
        addon_dir.mkdir(parents=True)
        (addon_dir / "gut_cmdln.gd").write_text("# v9.7.1\n", encoding="utf-8")
        (addon_dir / "plugin.cfg").write_text("[plugin]\nversion=\"9.7.1\"\n", encoding="utf-8")
        self._git(origin, "add", ".")
        self._git(origin, "commit", "-m", "Release v9.7.1")
        self._git(origin, "tag", "v9.7.1")

        (addon_dir / "gut_cmdln.gd").write_text("# v9.8.0\n", encoding="utf-8")
        (addon_dir / "plugin.cfg").write_text("[plugin]\nversion=\"9.8.0\"\n", encoding="utf-8")
        self._git(origin, "add", ".")
        self._git(origin, "commit", "-m", "Release v9.8.0")
        self._git(origin, "tag", "v9.8.0")

        return origin

    def test_read_gut_version_ignores_comments_and_blank_lines(self) -> None:
        (self.repo / ".gut-version").write_text(
            "\n# Pinned GUT release\n  v9.7.1  \r\n", encoding="utf-8"
        )
        self.assertEqual(run_gut_tests.read_gut_version(self.repo), "v9.7.1")
        self.assertEqual(run_gut_tests.read_gut_version(self.repo, "v9.8.0"), "v9.8.0")

    def test_read_gut_version_errors_when_missing_or_empty(self) -> None:
        (self.repo / ".gut-version").unlink()
        with self.assertRaises(run_gut_tests.BootstrapError):
            run_gut_tests.read_gut_version(self.repo)

        (self.repo / ".gut-version").write_text("# comment only\n\n", encoding="utf-8")
        with self.assertRaises(run_gut_tests.BootstrapError):
            run_gut_tests.read_gut_version(self.repo)

    def test_normalize_test_selection_accepts_paths_and_stems(self) -> None:
        cases = {
            "test_foo": "test_foo",
            "test_foo.gd": "test_foo",
            "test/unit/test_foo.gd": "test_foo",
            r"test\unit\test_foo.gd": "test_foo",
            "res://test/unit/test_foo.gd": "test_foo",
        }
        for raw, expected in cases.items():
            with self.subTest(raw=raw):
                self.assertEqual(run_gut_tests.normalize_test_selection(raw), expected)

    def test_ensure_gut_installed_is_idempotent_and_supports_force_and_upgrade(self) -> None:
        installed_first = run_gut_tests.ensure_gut_installed(
            self.repo, "v9.7.1", repo_url=str(self.gut_origin)
        )
        self.assertTrue(installed_first)
        marker = self.repo / "addons" / "gut" / run_gut_tests.GUT_MARKER_FILENAME
        self.assertEqual(marker.read_text(encoding="utf-8").strip(), "v9.7.1")
        self.assertIn(
            "v9.7.1",
            (self.repo / "addons" / "gut" / "gut_cmdln.gd").read_text(encoding="utf-8"),
        )

        # Second run with matching version skips cloning.
        with mock.patch.object(run_gut_tests.subprocess, "run") as mock_run:
            installed_second = run_gut_tests.ensure_gut_installed(
                self.repo, "v9.7.1", repo_url=str(self.gut_origin)
            )
            self.assertFalse(installed_second)
            mock_run.assert_not_called()

        # Passing force=True re-clones.
        installed_forced = run_gut_tests.ensure_gut_installed(
            self.repo, "v9.7.1", repo_url=str(self.gut_origin), force=True
        )
        self.assertTrue(installed_forced)

        # Changing the pinned tag upgrades addons/gut/.
        installed_upgrade = run_gut_tests.ensure_gut_installed(
            self.repo, "v9.8.0", repo_url=str(self.gut_origin)
        )
        self.assertTrue(installed_upgrade)
        self.assertEqual(marker.read_text(encoding="utf-8").strip(), "v9.8.0")
        self.assertIn(
            "v9.8.0",
            (self.repo / "addons" / "gut" / "gut_cmdln.gd").read_text(encoding="utf-8"),
        )

    def test_clone_failure_preserves_existing_installation(self) -> None:
        run_gut_tests.ensure_gut_installed(
            self.repo, "v9.7.1", repo_url=str(self.gut_origin)
        )
        with self.assertRaises(run_gut_tests.BootstrapError) as ctx:
            run_gut_tests.ensure_gut_installed(
                self.repo, "v0.0.0-nonexistent", repo_url=str(self.gut_origin)
            )
        self.assertIn("Failed to clone GUT v0.0.0-nonexistent", str(ctx.exception))
        # Existing install must remain intact.
        self.assertEqual(
            run_gut_tests.get_installed_gut_version(self.repo / "addons" / "gut"),
            "v9.7.1",
        )

    def test_main_bootstrap_only_does_not_require_godot_or_create_stubs(self) -> None:
        stderr = io.StringIO()
        with mock.patch.object(run_gut_tests.shutil, "which", side_effect=lambda name: None if name == "godot" else "/usr/bin/git"):
            with contextlib.redirect_stderr(stderr):
                rc = run_gut_tests.main(
                    [
                        "--bootstrap-only",
                        "--repo-root",
                        str(self.repo),
                        "--repo-url",
                        str(self.gut_origin),
                    ]
                )
        self.assertEqual(rc, 0, msg=stderr.getvalue())
        self.assertTrue((self.repo / "addons" / "gut" / "gut_cmdln.gd").is_file())

    def test_main_fails_fast_when_godot_missing(self) -> None:
        stderr = io.StringIO()
        with mock.patch.object(run_gut_tests.shutil, "which", return_value=None):
            with contextlib.redirect_stderr(stderr):
                rc = run_gut_tests.main(
                    [
                        "--repo-root",
                        str(self.repo),
                        "--repo-url",
                        str(self.gut_origin),
                    ]
                )
        self.assertEqual(rc, 1)
        self.assertIn("Godot executable 'godot' was not found on PATH", stderr.getvalue())

    def test_main_full_workflow_and_flags(self) -> None:
        fake_godot = self.base / "fake_godot"
        fake_godot.write_text("", encoding="utf-8")

        recorded_cmds: list[list[str]] = []

        def fake_run_step(cmd: list[str], cwd: Path, description: str) -> int:
            recorded_cmds.append(list(cmd))
            return 0

        with mock.patch.object(run_gut_tests, "_run_step", side_effect=fake_run_step):
            rc = run_gut_tests.main(
                [
                    "--repo-root",
                    str(self.repo),
                    "--repo-url",
                    str(self.gut_origin),
                    "--godot",
                    str(fake_godot),
                ]
            )
        self.assertEqual(rc, 0)
        self.assertEqual(len(recorded_cmds), 3)
        self.assertEqual(
            recorded_cmds[0],
            [sys.executable, str(self.repo / ".github" / "scripts" / "create_excluded_asset_stubs.py")],
        )
        self.assertEqual(recorded_cmds[1], [str(fake_godot), "--headless", "--import"])
        self.assertEqual(
            recorded_cmds[2],
            [
                str(fake_godot),
                "--headless",
                "-s",
                "res://addons/gut/gut_cmdln.gd",
                "-gconfig=res://.gutconfig.json",
                "-gexit",
                "-gignore_pause",
            ],
        )

        # Now test --skip-stubs, --skip-import, --select, --unit-test-name, --no-junit-xml.
        recorded_cmds.clear()
        with mock.patch.object(run_gut_tests, "_run_step", side_effect=fake_run_step):
            rc = run_gut_tests.main(
                [
                    "--repo-root",
                    str(self.repo),
                    "--repo-url",
                    str(self.gut_origin),
                    "--godot",
                    str(fake_godot),
                    "--skip-stubs",
                    "--skip-import",
                    "--select",
                    "test/unit/test_asset_resolver.gd",
                    "--unit-test-name",
                    "test_fallback",
                    "--no-junit-xml",
                ]
            )
        self.assertEqual(rc, 0)
        self.assertEqual(len(recorded_cmds), 1)
        self.assertEqual(
            recorded_cmds[0],
            [
                str(fake_godot),
                "--headless",
                "-s",
                "res://addons/gut/gut_cmdln.gd",
                "-gconfig=res://.gutconfig.json",
                "-gselect=test_asset_resolver",
                "-gunit_test_name=test_fallback",
                "-gjunit_xml_file=",
                "-gexit",
                "-gignore_pause",
            ],
        )


if __name__ == "__main__":
    unittest.main()
