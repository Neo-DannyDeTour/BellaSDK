"""Unit tests for tools/scripts/check_docs_drift.py."""

from __future__ import annotations

import contextlib
import io
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
SCRIPTS_DIR = REPO_ROOT / "tools" / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import check_docs_drift  # noqa: E402


BASE_GITIGNORE = """\
assets/models/
assets/decals
tools/scripts/trellis_asset_gen.py
addons/gut/
build/
"""

BASE_DIR_DOC = """\
# BellaSDK Directory Structure & Domain Architecture

Defines the project layout of BellaSDK (Godot 4.8 via `.godot-version`).

## High-Level Layout

```
BellaSDK/
├── addons/          # Tracked plugins
├── assets/          # Tracked assets
├── docs/            # Curated docs
└── tools/           # Helper scripts
```

## Key Domain Notes

- **`addons/`**: Includes `addons/molotok/molotok_brush.gd`.
- **`assets/`**: Includes `assets/audio/` and `assets/vfx/`.
- **`docs/`**: Includes `docs/DIRECTORY_STRUCTURE.md` and `docs/ci_audit_report.md`.
- **`tools/`**: Includes `tools/scripts/check_docs_drift.py`.

## External / Gitignored Paths

- `assets/models/`, `assets/models/prefabs/`, `assets/decals/`
- `tools/scripts/trellis_asset_gen.py`, `addons/gut/`, `build/`
"""

BASE_CI_DOC = """\
# BellaSDK CI & Automation Reference

## Active Workflows

- `.github/workflows/code-quality.yml`
- `.github/workflows/ci-build.yml`

## Configuration

- `project.godot`, `export_presets.cfg`, `.gutconfig.json`, `.gitattributes`

## External / Gitignored & Generated Paths

- `addons/gut/`, `build/`
"""


class CheckDocsDriftTests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmpdir = tempfile.TemporaryDirectory()
        self.repo = Path(self._tmpdir.name) / "repo"
        self.repo.mkdir()
        self._git("init")
        self._git("config", "user.name", "Test User")
        self._git("config", "user.email", "test@example.com")

        self._write_text(".gitignore", BASE_GITIGNORE)
        self._write_text(".godot-version", "4.8-stable\n")
        self._write_text("project.godot", 'config/features=PackedStringArray("4.8")\n')
        self._write_text("export_presets.cfg", 'name="Linux"\n')
        self._write_text(".gutconfig.json", "{}\n")
        self._write_text(".gitattributes", "* text=auto eol=lf\n")
        self._write_text("addons/molotok/molotok_brush.gd", "class_name MolotokBrush\n")
        self._write_text("assets/audio/click.wav", "dummy\n")
        self._write_text("assets/vfx/spark.tres", "dummy\n")
        self._write_text("tools/scripts/check_docs_drift.py", "# stub\n")
        self._write_text(".github/workflows/code-quality.yml", "name: Code Quality\n")
        self._write_text(".github/workflows/ci-build.yml", "name: Build\n")
        self._write_text("docs/DIRECTORY_STRUCTURE.md", BASE_DIR_DOC)
        self._write_text("docs/ci_audit_report.md", BASE_CI_DOC)

        self._git("add", ".")
        self._git("commit", "-m", "Initial fixture")

    def tearDown(self) -> None:
        self._tmpdir.cleanup()

    def _git(self, *args: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            ["git", *args],
            cwd=str(self.repo),
            capture_output=True,
            text=True,
            check=True,
        )

    def _write_text(self, rel_path: str, content: str) -> Path:
        target = self.repo / rel_path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(content, encoding="utf-8")
        return target

    def _run_main(self) -> tuple[int, str, str]:
        stdout = io.StringIO()
        stderr = io.StringIO()
        with contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
            code = check_docs_drift.main(["--repo-root", str(self.repo)])
        return code, stdout.getvalue(), stderr.getvalue()

    def test_clean_repo_passes(self) -> None:
        code, stdout, stderr = self._run_main()
        self.assertEqual(code, 0, msg=stderr)
        self.assertIn("Documentation drift check passed", stdout)

    def test_untracked_top_level_dir_fails(self) -> None:
        (self.repo / "new_module").mkdir()
        code, _, stderr = self._run_main()
        self.assertEqual(code, 1)
        self.assertIn("new_module/", stderr)

    def test_gitignored_top_level_dir_on_disk_is_allowed(self) -> None:
        (self.repo / "build").mkdir()
        code, _, stderr = self._run_main()
        self.assertEqual(code, 0, msg=stderr)

    def test_gitignored_path_in_tracked_section_fails(self) -> None:
        doc = BASE_DIR_DOC.replace(
            "`assets/audio/` and `assets/vfx/`",
            "`assets/audio/`, `assets/vfx/`, and `assets/models/prefabs/`",
        )
        self._write_text("docs/DIRECTORY_STRUCTURE.md", doc)
        code, _, stderr = self._run_main()
        self.assertEqual(code, 1)
        self.assertIn("Gitignored path 'assets/models/prefabs/'", stderr)

    def test_missing_tracked_path_fails(self) -> None:
        doc = BASE_DIR_DOC.replace(
            "`tools/scripts/check_docs_drift.py`",
            "`tools/scripts/nonexistent_helper.py`",
        )
        self._write_text("docs/DIRECTORY_STRUCTURE.md", doc)
        code, _, stderr = self._run_main()
        self.assertEqual(code, 1)
        self.assertIn("tools/scripts/nonexistent_helper.py", stderr)

    def test_undocumented_assets_subdir_fails(self) -> None:
        self._write_text("assets/mocap/clip.bvh", "dummy\n")
        self._git("add", "assets/mocap/clip.bvh")
        code, _, stderr = self._run_main()
        self.assertEqual(code, 1)
        self.assertIn("assets/mocap/", stderr)

    def test_undocumented_workflow_fails(self) -> None:
        self._write_text(".github/workflows/secret-scanning.yml", "name: Secret Scan\n")
        code, _, stderr = self._run_main()
        self.assertEqual(code, 1)
        self.assertIn(".github/workflows/secret-scanning.yml", stderr)

    def test_nonexistent_workflow_reference_fails(self) -> None:
        ci_doc = BASE_CI_DOC.replace(
            "`.github/workflows/ci-build.yml`",
            "`.github/workflows/ci-build.yml`\n- `.github/workflows/gdlint.yml`",
        )
        self._write_text("docs/ci_audit_report.md", ci_doc)
        code, _, stderr = self._run_main()
        self.assertEqual(code, 1)
        self.assertIn(".github/workflows/gdlint.yml", stderr)

    def test_partially_tracked_dir_with_wildcard_gitignore(self) -> None:
        gitignore = BASE_GITIGNORE.replace(
            "build/\n",
            "build/*\n!build/linux/\nbuild/linux/*\n!build/linux/.gitkeep\n",
        )
        self._write_text(".gitignore", gitignore)
        self._write_text("build/linux/.gitkeep", "")
        self._git("add", ".gitignore", "build/linux/.gitkeep")

        dir_doc = BASE_DIR_DOC.replace(
            "├── assets/          # Tracked assets\n",
            "├── assets/          # Tracked assets\n├── build/           # Export target dirs\n",
        ).replace(
            "- **`assets/`**: Includes `assets/audio/` and `assets/vfx/`.\n",
            "- **`assets/`**: Includes `assets/audio/` and `assets/vfx/`.\n"
            "- **`build/`**: Tracked target directory `build/linux/`.\n",
        )
        self._write_text("docs/DIRECTORY_STRUCTURE.md", dir_doc)

        code, _, stderr = self._run_main()
        self.assertEqual(code, 0, msg=stderr)

        # Ignored artifact inside the tracked directory must still fail in tracked sections.
        bad_doc = dir_doc.replace(
            "`build/linux/`",
            "`build/linux/` and `build/linux/app.x86_64`",
        )
        self._write_text("docs/DIRECTORY_STRUCTURE.md", bad_doc)
        code, _, stderr = self._run_main()
        self.assertEqual(code, 1)
        self.assertIn("Gitignored path 'build/linux/app.x86_64'", stderr)

    def test_removed_plugin_in_high_level_layout_fails(self) -> None:
        doc = BASE_DIR_DOC.replace(
            "├── addons/          # Tracked plugins",
            "├── addons/          # Tracked plugins (Molotok, HammerForge)",
        )
        self._write_text("docs/DIRECTORY_STRUCTURE.md", doc)
        code, _, stderr = self._run_main()
        self.assertEqual(code, 1)
        self.assertIn("HammerForge", stderr)

    def test_removed_plugin_in_tracked_body_fails(self) -> None:
        doc = BASE_DIR_DOC.replace(
            "Includes `addons/molotok/molotok_brush.gd`.",
            "Includes `addons/molotok/molotok_brush.gd` and HammerForge.",
        )
        self._write_text("docs/DIRECTORY_STRUCTURE.md", doc)
        code, _, stderr = self._run_main()
        self.assertEqual(code, 1)
        self.assertIn("HammerForge", stderr)

    def test_missing_ai_requirements_packages_fail_and_declared_pass(self) -> None:
        self._write_text(
            "tools/generate_sfx.py",
            "import os\n"
            "def local():\n"
            "    import torch\n"
            "    import torchaudio\n"
            "    from tangoflux import TangoFluxInference\n"
            "    from dotenv import load_dotenv\n"
            "    import requests\n",
        )
        self._write_text(
            "tools/requirements-core.txt",
            "requests\npython-dotenv\n",
        )
        self._write_text(
            "tools/requirements-ai.txt",
            "-r requirements-core.txt\ntorch\n",
        )

        code, _, stderr = self._run_main()
        self.assertEqual(code, 1)
        self.assertIn("torchaudio", stderr)
        self.assertIn("tangoflux", stderr)

        self._write_text(
            "tools/requirements-ai.txt",
            "-r requirements-core.txt\ntorch\ntorchaudio\ntangoflux\n",
        )
        code, _, stderr = self._run_main()
        self.assertEqual(code, 0, msg=stderr)

    def test_live_repository_passes(self) -> None:
        errors, stats = check_docs_drift.validate_docs_drift(REPO_ROOT)
        self.assertEqual(errors, [])
        self.assertGreaterEqual(stats["top_level_dirs"], 22)
        self.assertGreaterEqual(stats["assets_subdirs"], 7)
        self.assertGreaterEqual(stats["workflows"], 8)


if __name__ == "__main__":
    unittest.main()
