"""Unit and integration tests for tools/scripts/check_onboarding_docs.py."""

from __future__ import annotations

from pathlib import Path
import sys
import tempfile
import unittest

SCRIPTS_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = Path(__file__).resolve().parents[3]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import check_onboarding_docs as checker  # noqa: E402


def _create_valid_minimal_repo(root: Path) -> None:
    """Create a minimal valid repository tree that passes all onboarding doc checks."""
    (root / "ui").mkdir(parents=True, exist_ok=True)
    (root / "levels").mkdir(parents=True, exist_ok=True)
    (root / "tools" / "scripts").mkdir(parents=True, exist_ok=True)
    (root / "assets").mkdir(parents=True, exist_ok=True)

    (root / "ui" / "main_menu.tscn").write_text(
        '[gd_scene format=3 uid="uid://c261acv3ex6c0"]\n',
        encoding="utf-8",
    )
    (root / "levels" / "testbed_loader.tscn").write_text(
        '[gd_scene format=3 uid="uid://testbed000001"]\n',
        encoding="utf-8",
    )
    (root / "levels" / "testbed_loader.gd").write_text(
        'const DEBUG_AUTO_LAUNCH_FLAGS: PackedStringArray = [\n'
        '\t"--testbed",\n'
        '\t"--auto-launch-testbed",\n'
        ']\n',
        encoding="utf-8",
    )
    (root / "project.godot").write_text(
        '[application]\nrun/main_scene="uid://c261acv3ex6c0"\n',
        encoding="utf-8",
    )
    (root / "assets" / "logo.svg").write_text("<svg/>\n", encoding="utf-8")
    (root / "LICENSE").write_text("MIT\n", encoding="utf-8")
    (root / "tools" / "scripts" / "format_and_lint.py").write_text("#!/usr/bin/env python3\n", encoding="utf-8")
    (root / "tools" / "scripts" / "run_gut_tests.py").write_text("#!/usr/bin/env python3\n", encoding="utf-8")

    (root / "README.md").write_text(
        '<img src="assets/logo.svg" alt="Logo">\n'
        "Press **Play (`F5`)** to open `ui/main_menu.tscn`.\n"
        "Pass `--testbed` or `--auto-launch-testbed` to auto-launch `levels/testbed_loader.tscn`.\n"
        "See [CONTRIBUTING.md](CONTRIBUTING.md) and [`LICENSE`](LICENSE).\n",
        encoding="utf-8",
    )
    (root / "CONTRIBUTING.md").write_text(
        "Run `python3 tools/scripts/format_and_lint.py` (`tools/scripts/format_and_lint.py`).\n"
        "Run `python3 tools/scripts/run_gut_tests.py` (`tools/scripts/run_gut_tests.py`).\n",
        encoding="utf-8",
    )
    (root / "THIRD_PARTY_LICENSES.md").write_text(
        "Licensed under [`LICENSE`](LICENSE).\n"
        "Optional addon `addons/piper_tts_extension/` is distributed in the full asset archive.\n",
        encoding="utf-8",
    )


class TestCheckOnboardingDocs(unittest.TestCase):
    """Verify onboarding doc file reference, boot flow, and canonical runner checks."""

    def test_valid_minimal_repo_passes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _create_valid_minimal_repo(root)
            issues = checker.validate_onboarding_docs(root)
            self.assertEqual(issues, [])

    def test_fails_when_referenced_root_file_is_missing(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _create_valid_minimal_repo(root)
            (root / "THIRD_PARTY_LICENSES.md").write_text(
                "Tracks submodule in `.gitmodules`.\n",
                encoding="utf-8",
            )
            issues = checker.validate_onboarding_docs(root)
            self.assertTrue(
                any(".gitmodules" in issue.message and issue.file == "THIRD_PARTY_LICENSES.md" for issue in issues),
                f"Expected missing .gitmodules error, got: {issues}",
            )

    def test_fails_when_markdown_link_target_is_missing(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _create_valid_minimal_repo(root)
            readme = root / "README.md"
            readme.write_text(
                readme.read_text(encoding="utf-8") + "See [Missing](docs/NONEXISTENT.md).\n",
                encoding="utf-8",
            )
            issues = checker.validate_onboarding_docs(root)
            self.assertTrue(
                any("docs/NONEXISTENT.md" in issue.message and issue.file == "README.md" for issue in issues),
                f"Expected broken link error, got: {issues}",
            )

    def test_fails_when_readme_contradicts_project_godot_main_scene(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _create_valid_minimal_repo(root)
            # Revert README to claim F5 boots levels/testbed_loader.tscn directly without ui/main_menu.tscn
            (root / "README.md").write_text(
                "Press `F5` to run `levels/testbed_loader.tscn` directly.\n",
                encoding="utf-8",
            )
            issues = checker.validate_onboarding_docs(root)
            messages = [issue.message for issue in issues]
            self.assertTrue(
                any("ui/main_menu.tscn" in msg for msg in messages),
                f"Expected main scene mismatch error, got: {issues}",
            )
            self.assertTrue(
                any("--testbed" in msg for msg in messages),
                f"Expected missing --testbed flag error, got: {issues}",
            )

    def test_fails_when_project_godot_main_scene_changes_without_readme_update(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _create_valid_minimal_repo(root)
            (root / "levels" / "new_entry.tscn").write_text(
                '[gd_scene format=3 uid="uid://newentry00001"]\n',
                encoding="utf-8",
            )
            (root / "project.godot").write_text(
                '[application]\nrun/main_scene="res://levels/new_entry.tscn"\n',
                encoding="utf-8",
            )
            issues = checker.validate_onboarding_docs(root)
            self.assertTrue(
                any("levels/new_entry.tscn" in issue.message for issue in issues),
                f"Expected main scene drift error, got: {issues}",
            )

    def test_fails_when_contributing_omits_canonical_runners(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _create_valid_minimal_repo(root)
            (root / "CONTRIBUTING.md").write_text(
                "Clone GUT into /tmp/gut and run ./tools/scripts/format_and_lint.sh.\n",
                encoding="utf-8",
            )
            issues = checker.validate_onboarding_docs(root)
            messages = "\n".join(issue.message for issue in issues)
            self.assertIn("tools/scripts/format_and_lint.py", messages)
            self.assertIn("tools/scripts/run_gut_tests.py", messages)
            self.assertIn("/tmp/gut", messages)

    def test_fails_when_extended_guide_or_addon_readme_has_missing_local_path(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _create_valid_minimal_repo(root)
            (root / "docs" / "guides").mkdir(parents=True, exist_ok=True)
            (root / "addons" / "molotok").mkdir(parents=True, exist_ok=True)
            (root / "docs" / "CREATOR_TOOLS_SETUP.md").write_text(
                "See `tools/missing_script.py`.\n",
                encoding="utf-8",
            )
            (root / "docs" / "CI_AND_DEV_GUIDE.md").write_text(
                "See `docs/missing_ci_file.md`.\n",
                encoding="utf-8",
            )
            (root / "docs" / "guides" / "level_building_quickstart.md").write_text(
                "Open `levels/missing_scene.tscn`.\n",
                encoding="utf-8",
            )
            (root / "addons" / "molotok" / "README.md").write_text(
                "See [Missing Guide](../../docs/guides/nonexistent.md).\n",
                encoding="utf-8",
            )

            issues = checker.validate_onboarding_docs(root)
            formatted = "\n".join(issue.format() for issue in issues)
            self.assertIn("docs/CREATOR_TOOLS_SETUP.md:1:", formatted)
            self.assertIn("tools/missing_script.py", formatted)
            self.assertIn("docs/CI_AND_DEV_GUIDE.md:1:", formatted)
            self.assertIn("docs/missing_ci_file.md", formatted)
            self.assertIn("docs/guides/level_building_quickstart.md:1:", formatted)
            self.assertIn("levels/missing_scene.tscn", formatted)
            self.assertIn("addons/molotok/README.md:1:", formatted)
            self.assertIn("docs/guides/nonexistent.md", formatted)
            self.assertEqual(checker.main(["--repo-root", str(root)]), 1)

    def test_fails_when_guide_has_wrong_f5_boot_scene_claim(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _create_valid_minimal_repo(root)
            (root / "docs" / "guides").mkdir(parents=True, exist_ok=True)
            guide = root / "docs" / "guides" / "level_building_quickstart.md"
            guide.write_text(
                "Press **Play (`F5`)** to launch through `levels/testbed_loader.tscn`.\n",
                encoding="utf-8",
            )

            issues = checker.validate_onboarding_docs(root)
            self.assertTrue(
                any(
                    issue.file == "docs/guides/level_building_quickstart.md"
                    and issue.line == 1
                    and "ui/main_menu.tscn" in issue.message
                    for issue in issues
                ),
                f"Expected F5 boot-scene mismatch error, got: {issues}",
            )
            self.assertEqual(checker.main(["--repo-root", str(root)]), 1)

    def test_fails_on_stale_publish_release_flags(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _create_valid_minimal_repo(root)
            (root / "docs").mkdir(parents=True, exist_ok=True)
            (root / "docs" / "CREATOR_TOOLS_SETUP.md").write_text(
                "```bash\n"
                "./tools/scripts/publish_release.sh v1.0.2 --build-dir ./build\n"
                "BELLASDK_BUILD_DIR=./build ./tools/scripts/publish_release.sh v1.0.2\n"
                "```\n",
                encoding="utf-8",
            )

            issues = checker.validate_onboarding_docs(root)
            self.assertTrue(
                any(
                    issue.file == "docs/CREATOR_TOOLS_SETUP.md"
                    and issue.line == 2
                    and "--build-dir" in issue.message
                    for issue in issues
                ),
                f"Expected stale --build-dir error, got: {issues}",
            )
            self.assertTrue(
                any(
                    issue.file == "docs/CREATOR_TOOLS_SETUP.md"
                    and issue.line == 3
                    and "BELLASDK_BUILD_DIR" in issue.message
                    for issue in issues
                ),
                f"Expected stale BELLASDK_BUILD_DIR error, got: {issues}",
            )
            self.assertEqual(checker.main(["--repo-root", str(root)]), 1)

    def test_fails_on_stale_unrealdanny_repo_slug(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _create_valid_minimal_repo(root)
            (root / "docs").mkdir(parents=True, exist_ok=True)
            (root / "docs" / "CI_AND_DEV_GUIDE.md").write_text(
                "```bash\n"
                "gh attestation verify SHA256SUMS.txt --repo UnrealDanny/BellaSDK\n"
                "```\n",
                encoding="utf-8",
            )

            issues = checker.validate_onboarding_docs(root)
            self.assertTrue(
                any(
                    issue.file == "docs/CI_AND_DEV_GUIDE.md"
                    and issue.line == 2
                    and "UnrealDanny/BellaSDK" in issue.message
                    for issue in issues
                ),
                f"Expected stale repo slug error, got: {issues}",
            )
            self.assertEqual(checker.main(["--repo-root", str(root)]), 1)

    def test_fails_on_molotok_drop_to_floor_shortcut_mismatch(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _create_valid_minimal_repo(root)
            molotok_dir = root / "addons" / "molotok"
            molotok_dir.mkdir(parents=True, exist_ok=True)
            (molotok_dir / "molotok_shortcuts.gd").write_text(
                '&"drop_to_floor":\n'
                "{\n"
                '\t"label": "Drop to Floor",\n'
                '\t"keycode": int(KEY_D),\n'
                '\t"ctrl": true,\n'
                '\t"shift": true,\n'
                '\t"alt": false,\n'
                "},\n",
                encoding="utf-8",
            )
            readme = molotok_dir / "README.md"
            readme.write_text(
                "Press `Ctrl+Numpad 1` to drop it to the floor.\n",
                encoding="utf-8",
            )

            issues = checker.validate_onboarding_docs(root)
            self.assertTrue(
                any(
                    issue.file == "addons/molotok/README.md"
                    and issue.line == 1
                    and "Ctrl+Numpad 1" in issue.message
                    and "Ctrl+Shift+D" in issue.message
                    for issue in issues
                ),
                f"Expected Drop to Floor shortcut mismatch error, got: {issues}",
            )
            self.assertEqual(checker.main(["--repo-root", str(root)]), 1)

            readme.write_text(
                "Press `Ctrl+Shift+D` to drop it to the floor.\n",
                encoding="utf-8",
            )
            self.assertEqual(checker.validate_onboarding_docs(root), [])

    def test_live_repository_passes(self) -> None:
        issues = checker.validate_onboarding_docs(REPO_ROOT)
        self.assertEqual(
            issues,
            [],
            "Live repository failed onboarding doc checks:\n"
            + "\n".join(issue.format() for issue in issues),
        )


if __name__ == "__main__":
    unittest.main()
