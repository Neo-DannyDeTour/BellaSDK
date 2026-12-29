"""Unit tests for tools/scripts/check_git_lfs.py."""

from __future__ import annotations

import contextlib
import hashlib
import io
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
SCRIPTS_DIR = REPO_ROOT / "tools" / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import check_git_lfs  # noqa: E402


DEFAULT_GITATTRIBUTES = """\
# Normalize EOL
* text=auto eol=lf

*.png filter=lfs diff=lfs merge=lfs -text
*.jpg filter=lfs diff=lfs merge=lfs -text
*.jpeg filter=lfs diff=lfs merge=lfs -text
*.webp filter=lfs diff=lfs merge=lfs -text
*.wav filter=lfs diff=lfs merge=lfs -text
"""


def make_lfs_pointer(payload: bytes) -> bytes:
    """Create a valid Git LFS v1 pointer for the given payload bytes."""
    digest = hashlib.sha256(payload).hexdigest()
    return (
        f"version https://git-lfs.github.com/spec/v1\n"
        f"oid sha256:{digest}\n"
        f"size {len(payload)}\n"
    ).encode("utf-8")


class CheckGitLfsTests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmpdir = tempfile.TemporaryDirectory()
        self.repo = Path(self._tmpdir.name) / "repo"
        self.repo.mkdir()
        self._git("init")
        self._git("config", "user.name", "Test User")
        self._git("config", "user.email", "test@example.com")
        # Ensure case-sensitive attribute matching in tests regardless of host FS.
        self._git("config", "core.ignorecase", "false")
        self._write_file(".gitattributes", DEFAULT_GITATTRIBUTES.encode("utf-8"))
        self._git("add", ".gitattributes")
        self._git("commit", "-m", "Add .gitattributes")

    def tearDown(self) -> None:
        self._tmpdir.cleanup()

    def _git(self, *args: str, cwd: Path | None = None) -> subprocess.CompletedProcess[bytes]:
        return subprocess.run(
            ["git", *args],
            cwd=str(cwd or self.repo),
            capture_output=True,
            check=True,
        )

    def _write_file(self, rel_path: str, data: bytes) -> Path:
        target = self.repo / rel_path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
        return target

    def _stage_blob(self, rel_path: str, data: bytes, mode: str = "100644") -> None:
        """Write raw bytes directly into the Git index without invoking LFS clean filters."""
        hash_proc = subprocess.run(
            ["git", "hash-object", "-w", "--stdin"],
            cwd=str(self.repo),
            input=data,
            capture_output=True,
            check=True,
        )
        oid = hash_proc.stdout.decode("ascii").strip()
        self._git("update-index", "--add", "--cacheinfo", f"{mode},{oid},{rel_path}")

    def test_parse_lfs_extensions_includes_jpg_jpeg_webp(self) -> None:
        extensions = check_git_lfs.parse_lfs_extensions(self.repo / ".gitattributes")
        self.assertEqual(extensions, {".png", ".jpg", ".jpeg", ".webp", ".wav"})

    def test_valid_lfs_pointers_and_spaced_filenames_pass(self) -> None:
        self._stage_blob("assets/textures/hero.png", make_lfs_pointer(b"png-bytes"))
        self._stage_blob("assets/photos/cover image.jpg", make_lfs_pointer(b"jpg-bytes"))
        self._stage_blob("assets/photos/banner photo.jpeg", make_lfs_pointer(b"jpeg-bytes"))
        self._stage_blob("assets/ui/icon preview.webp", make_lfs_pointer(b"webp-bytes"))
        self._stage_blob(
            "assets/audio/Comic Sans Sound.wav",
            make_lfs_pointer(b"wav-bytes"),
            mode="100755",
        )

        checked, errors = check_git_lfs.validate_repository(self.repo)
        self.assertEqual(checked, 5)
        self.assertEqual(errors, [])

    def test_uppercase_extension_fails_attribute_check(self) -> None:
        self._stage_blob("assets/UPPER_ICON.PNG", make_lfs_pointer(b"upper-png"))
        self._stage_blob("assets/PHOTO.JPG", make_lfs_pointer(b"upper-jpg"))

        checked, errors = check_git_lfs.validate_repository(self.repo)
        self.assertEqual(checked, 2)
        self.assertEqual(len(errors), 2)
        error_paths = {err.path for err in errors}
        self.assertEqual(error_paths, {"assets/UPPER_ICON.PNG", "assets/PHOTO.JPG"})
        for err in errors:
            self.assertIn("not tracked by Git LFS", err.message)

    def test_missing_gitattributes_rule_in_subdirectory_fails(self) -> None:
        self._write_file("assets/override/.gitattributes", b"*.png -filter\n")
        self._git("add", "assets/override/.gitattributes")
        self._stage_blob("assets/override/untracked.png", make_lfs_pointer(b"png"))

        checked, errors = check_git_lfs.validate_repository(self.repo)
        self.assertEqual(checked, 1)
        self.assertEqual(len(errors), 1)
        self.assertEqual(errors[0].path, "assets/override/untracked.png")
        self.assertIn("not tracked by Git LFS", errors[0].message)

    def test_exact_path_exemption_in_root_gitattributes_passes(self) -> None:
        self._write_file(
            ".gitattributes",
            (
                DEFAULT_GITATTRIBUTES
                + "assets/Bella_SDK_Logo.png -filter -diff -merge -text\n"
            ).encode("utf-8"),
        )
        self._git("add", ".gitattributes")
        raw_png = b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDRboot-splash"
        self._stage_blob("assets/Bella_SDK_Logo.png", raw_png)

        checked, errors = check_git_lfs.validate_repository(self.repo)
        self.assertEqual(checked, 0)
        self.assertEqual(errors, [])

    def test_directory_scoped_glob_exemption_in_root_gitattributes_passes(self) -> None:
        self._write_file(
            ".gitattributes",
            (
                DEFAULT_GITATTRIBUTES
                + "prefabs/materials/textures/*.png -filter -diff -merge -text\n"
            ).encode("utf-8"),
        )
        self._git("add", ".gitattributes")
        raw_png = b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDRprefab-grid"
        self._stage_blob("prefabs/materials/textures/grid.png", raw_png)
        # Nested subdirectories are not matched by single-level glob.
        self._stage_blob("prefabs/materials/textures/nested/grid.png", raw_png)

        checked, errors = check_git_lfs.validate_repository(self.repo)
        self.assertEqual(checked, 1)
        self.assertEqual(len(errors), 1)
        self.assertEqual(errors[0].path, "prefabs/materials/textures/nested/grid.png")

    def test_docs_images_webp_exemption_passes(self) -> None:
        self._write_file(
            ".gitattributes",
            (
                DEFAULT_GITATTRIBUTES
                + "docs/images/*.webp -filter -diff -merge -text\n"
            ).encode("utf-8"),
        )
        self._git("add", ".gitattributes")
        raw_webp = b"RIFF\x00\x00\x00\x00WEBPVP8 "
        self._stage_blob("docs/images/molotok_editor_overview.webp", raw_webp)
        # Nested subdirectories and non-exempt paths must still be rejected.
        self._stage_blob("docs/images/nested/shot.webp", raw_webp)
        self._stage_blob("assets/raw.webp", raw_webp)

        checked, errors = check_git_lfs.validate_repository(self.repo)
        self.assertEqual(checked, 2)
        self.assertEqual(
            {err.path for err in errors},
            {"docs/images/nested/shot.webp", "assets/raw.webp"},
        )

    def test_bare_root_glob_exemption_is_rejected(self) -> None:
        self._write_file(
            ".gitattributes",
            (DEFAULT_GITATTRIBUTES + "*.png -filter -diff -merge -text\n").encode("utf-8"),
        )
        self._git("add", ".gitattributes")
        raw_png = b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDRbypass"
        self._stage_blob("assets/bypass.png", raw_png)

        checked, errors = check_git_lfs.validate_repository(self.repo)
        self.assertEqual(checked, 1)
        self.assertGreaterEqual(len(errors), 1)
        self.assertEqual(errors[0].path, "assets/bypass.png")

    def test_raw_binary_blob_fails_pointer_validation(self) -> None:
        raw_png = b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDRraw-binary-content"
        self._stage_blob("assets/raw_texture.png", raw_png)
        self._stage_blob("assets/fake_pointer.webp", b"not a valid lfs pointer\n")

        checked, errors = check_git_lfs.validate_repository(self.repo)
        self.assertEqual(checked, 2)
        self.assertEqual(len(errors), 2)
        for err in errors:
            self.assertIn("raw Git blob", err.message)

    def test_empty_zero_byte_file_is_skipped(self) -> None:
        self._stage_blob("assets/empty.png", b"")

        checked, errors = check_git_lfs.validate_repository(self.repo)
        self.assertEqual(checked, 1)
        self.assertEqual(errors, [])

    def test_symlinks_and_submodules_are_ignored(self) -> None:
        # Stage a symlink (mode 120000) with a .png extension.
        self._stage_blob("assets/link.png", b"target.png", mode="120000")

        # Create a nested git repo and stage it as a gitlink (mode 160000)
        # with a .png-like suffix to confirm mode filtering ignores gitlinks.
        sub_repo = Path(self._tmpdir.name) / "sub"
        sub_repo.mkdir()
        self._git("init", cwd=sub_repo)
        self._git("config", "user.name", "Test User", cwd=sub_repo)
        self._git("config", "user.email", "test@example.com", cwd=sub_repo)
        (sub_repo / "README.md").write_text("sub\n", encoding="utf-8")
        self._git("add", "README.md", cwd=sub_repo)
        self._git("commit", "-m", "init sub", cwd=sub_repo)
        sub_commit = self._git("rev-parse", "HEAD", cwd=sub_repo).stdout.decode("ascii").strip()
        self._git(
            "update-index",
            "--add",
            "--cacheinfo",
            f"160000,{sub_commit},addons/sub.png",
        )

        checked, errors = check_git_lfs.validate_repository(self.repo)
        self.assertEqual(checked, 0)
        self.assertEqual(errors, [])

    def test_github_actions_annotations_and_exit_code(self) -> None:
        self._stage_blob("assets/bad file.png", b"\x89PNGraw")

        stdout = io.StringIO()
        prev_gha = os.environ.get("GITHUB_ACTIONS")
        os.environ["GITHUB_ACTIONS"] = "true"
        try:
            with contextlib.redirect_stdout(stdout):
                exit_code = check_git_lfs.main(["--repo-root", str(self.repo)])
        finally:
            if prev_gha is None:
                os.environ.pop("GITHUB_ACTIONS", None)
            else:
                os.environ["GITHUB_ACTIONS"] = prev_gha

        self.assertEqual(exit_code, 1)
        output = stdout.getvalue()
        self.assertIn("::error file=assets/bad file.png::", output)
        self.assertIn("raw Git blob", output)


if __name__ == "__main__":
    unittest.main()
