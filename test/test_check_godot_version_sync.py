"""Unit tests for tools/scripts/check_godot_version_sync.py."""

from __future__ import annotations

import contextlib
import io
import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
SCRIPTS_DIR = REPO_ROOT / "tools" / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import check_godot_version_sync  # noqa: E402


def _write_minimal_repo(
    root: Path,
    manifest: str = "4.8-stable\n",
    project_features: str = 'config/features=PackedStringArray("4.8", "Forward Plus")\n',
    readme: str = (
        "![Godot 4.8](https://img.shields.io/badge/Godot-4.8-478CBF)\n"
        "2. **Open in Godot 4.8:**\n"
    ),
    agents: str = (
        "- **Target Engine**: Godot 4.8 (`project.godot` `config/features` targets `\"4.8\"`).\n"
        "- **CI Single Source of Truth**: `.godot-version` (`4.8-stable`).\n"
        "CI runs Godot **4.8** (pinned in `.godot-version`).\n"
    ),
    workflow_content: str | None = (
        "jobs:\n"
        "  build:\n"
        "    steps:\n"
        "      - uses: ./.github/actions/setup-godot-env\n"
    ),
) -> None:
    """Populate a temporary repository fixture for parity checks."""
    if manifest is not None:
        (root / ".godot-version").write_text(manifest, encoding="utf-8")
    (root / "project.godot").write_text(
        "[application]\n" + project_features, encoding="utf-8"
    )
    (root / "README.md").write_text(readme, encoding="utf-8")
    (root / "AGENTS.md").write_text(agents, encoding="utf-8")
    if workflow_content is not None:
        wf_dir = root / ".github" / "workflows"
        wf_dir.mkdir(parents=True, exist_ok=True)
        (wf_dir / "code-quality.yml").write_text(workflow_content, encoding="utf-8")


class CheckGodotVersionSyncTests(unittest.TestCase):
    """Tests for check_godot_version_sync.py."""

    def test_current_repo_passes(self) -> None:
        stdout = io.StringIO()
        stderr = io.StringIO()
        with contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
            code = check_godot_version_sync.main(["--repo-root", str(REPO_ROOT)])
        self.assertEqual(code, 0, msg=stderr.getvalue())
        self.assertIn("OK: .godot-version", stdout.getvalue())

    def test_patch_and_prerelease_manifest_match_minor(self) -> None:
        for manifest_val in ("4.8.1-stable\n", "# comment\n\n4.8-rc3\n"):
            with tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                _write_minimal_repo(root, manifest=manifest_val)
                _, major_minor, errors = check_godot_version_sync.validate_repo(root)
                self.assertEqual(major_minor, "4.8")
                self.assertEqual(errors, [])

    def test_missing_manifest_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write_minimal_repo(root, manifest="")
            (root / ".godot-version").unlink()
            with self.assertRaises(ValueError):
                check_godot_version_sync.validate_repo(root)

    def test_malformed_manifest_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write_minimal_repo(root, manifest="4.8\n")
            with self.assertRaises(ValueError):
                check_godot_version_sync.validate_repo(root)

    def test_project_godot_mismatch_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write_minimal_repo(
                root,
                project_features='config/features=PackedStringArray("4.7", "Forward Plus")\n',
            )
            _, _, errors = check_godot_version_sync.validate_repo(root)
            self.assertTrue(any("project.godot" in err for err in errors), errors)

    def test_readme_mismatch_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write_minimal_repo(
                root,
                readme="![Godot 4.7.1](https://img.shields.io/badge/Godot-4.7.1-478CBF)\n",
            )
            _, _, errors = check_godot_version_sync.validate_repo(root)
            self.assertTrue(any("README.md" in err for err in errors), errors)

    def test_agents_mismatch_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write_minimal_repo(
                root,
                agents="- **Target Engine**: Godot 4.7 (`project.godot` `config/features` targets `\"4.7\"`).\n",
            )
            _, _, errors = check_godot_version_sync.validate_repo(root)
            self.assertTrue(any("AGENTS.md" in err for err in errors), errors)

    def test_workflow_conflicting_godot_version_fails(self) -> None:
        for bad_override in ('"4.7.1"', "4.7.1-stable", "'4.8.1-stable'", '"4.8-rc3"'):
            with tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                _write_minimal_repo(
                    root,
                    workflow_content=(
                        "jobs:\n"
                        "  build:\n"
                        "    steps:\n"
                        "      - uses: ./.github/actions/setup-godot-env\n"
                        "        with:\n"
                        f"          godot-version: {bad_override}\n"
                    ),
                )
                _, _, errors = check_godot_version_sync.validate_repo(root)
                self.assertTrue(
                    any("hardcodes conflicting godot-version" in err for err in errors),
                    f"Expected failure for {bad_override}, got {errors}",
                )

    def test_workflow_expressions_comments_and_matching_version_pass(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write_minimal_repo(
                root,
                workflow_content=(
                    "jobs:\n"
                    "  build:\n"
                    "    steps:\n"
                    "      # godot-version: 4.7.1\n"
                    "      - uses: ./.github/actions/setup-godot-env\n"
                    "        with:\n"
                    '          godot-version: "${{ inputs.godot-version }}"\n'
                    '          # another comment\n'
                    '          godot-version: ""\n'
                    '          godot-version: "4.8-stable" # inline comment\n'
                ),
            )
            _, _, errors = check_godot_version_sync.validate_repo(root)
            self.assertEqual(errors, [])


if __name__ == "__main__":
    unittest.main()
