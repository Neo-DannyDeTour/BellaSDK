"""Unit tests for tools/scripts/setup_assets.py and wrapper scripts."""

from __future__ import annotations

import contextlib
import functools
import hashlib
import http.server
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import unittest
from unittest import mock
import zipfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
SCRIPTS_DIR = REPO_ROOT / "tools" / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import check_git_lfs  # noqa: E402
import setup_assets  # noqa: E402


DEFAULT_GITATTRIBUTES = """\
* text=auto eol=lf
*.png filter=lfs diff=lfs merge=lfs -text
*.wav filter=lfs diff=lfs merge=lfs -text
*.glb filter=lfs diff=lfs merge=lfs -text
*.mp4 filter=lfs diff=lfs merge=lfs -text
"""

DEFAULT_GITIGNORE = """\
.venv/
assets/models/
assets/sounds/
assets/.bellasdk_stub_state.json
"""


def make_lfs_pointer(payload: bytes) -> bytes:
    digest = hashlib.sha256(payload).hexdigest()
    return (
        f"version https://git-lfs.github.com/spec/v1\n"
        f"oid sha256:{digest}\n"
        f"size {len(payload)}\n"
    ).encode("utf-8")


class _QuietHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, format: str, *args: object) -> None:  # noqa: A002
        return


class SetupAssetsTests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmpdir = tempfile.TemporaryDirectory()
        self.repo = Path(self._tmpdir.name) / "repo"
        self.repo.mkdir()
        self._git("init")
        self._git("config", "user.name", "Test User")
        self._git("config", "user.email", "test@example.com")
        self._git("config", "core.ignorecase", "false")

        self._write(".gitattributes", DEFAULT_GITATTRIBUTES.encode("utf-8"))
        self._write(".gitignore", DEFAULT_GITIGNORE.encode("utf-8"))

        # Tracked scene referencing both an ignored missing asset and a non-ignored missing asset.
        scene = (
            '[gd_scene format=3]\n'
            '[ext_resource type="Texture2D" uid="uid://bnxm4ierfoklq" '
            'path="res://assets/models/crate albedo.png" id="1"]\n'
            '[ext_resource type="AudioStream" uid="uid://cjl4xx0jeqi7q" '
            'path="res://assets/sounds/boom.wav" id="2"]\n'
            '[ext_resource type="PackedScene" path="res://scenes/missing_tracked.tscn" id="3"]\n'
        )
        self._write("levels/test.tscn", scene.encode("utf-8"))

        # Tracked LFS pointers on disk (including filename with space).
        self.png_pointer = make_lfs_pointer(b"real-png-binary-payload")
        self.mp4_pointer = make_lfs_pointer(b"real-mp4-binary-payload")
        self._write("assets/textures/hero icon.png", self.png_pointer)
        self._write("assets/video/intro.mp4", self.mp4_pointer)

        self._git(
            "add",
            ".gitattributes",
            ".gitignore",
            "levels/test.tscn",
            "assets/textures/hero icon.png",
            "assets/video/intro.mp4",
        )
        self._git("commit", "-m", "Initial fixture")

    def tearDown(self) -> None:
        self._tmpdir.cleanup()

    def _git(self, *args: str) -> subprocess.CompletedProcess[bytes]:
        return subprocess.run(
            ["git", *args],
            cwd=str(self.repo),
            capture_output=True,
            check=True,
        )

    def _write(self, rel: str, data: bytes) -> Path:
        target = self.repo / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
        return target

    def test_stubs_mode_creates_ignored_and_lfs_stubs_with_clean_git_status(self) -> None:
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            rc = setup_assets.main(["--mode", "stubs", "--root", str(self.repo)])
        self.assertEqual(rc, 0)

        # Ignored referenced assets were created with valid stub bytes.
        self.assertEqual(
            (self.repo / "assets/models/crate albedo.png").read_bytes(),
            setup_assets.DUMMY_PNG,
        )
        self.assertEqual(
            (self.repo / "assets/sounds/boom.wav").read_bytes(),
            setup_assets.DUMMY_WAV,
        )

        # Non-ignored missing tracked reference was NOT masked.
        self.assertFalse((self.repo / "scenes/missing_tracked.tscn").exists())

        # Tracked LFS pointers were materialized as valid stubs.
        self.assertEqual(
            (self.repo / "assets/textures/hero icon.png").read_bytes(),
            setup_assets.DUMMY_PNG,
        )
        self.assertEqual(
            (self.repo / "assets/video/intro.mp4").read_bytes(),
            setup_assets.DUMMY_MP4,
        )

        # Stub ledger exists and records created stubs and generated .import sidecars with SHA-256.
        ledger_path = self.repo / setup_assets.STUB_LEDGER_REL
        self.assertTrue(ledger_path.is_file())
        ledger_data = json.loads(ledger_path.read_text(encoding="utf-8"))
        self.assertEqual(ledger_data["mode"], "stubs")
        files = ledger_data["files"]
        self.assertIn("assets/models/crate albedo.png", files)
        self.assertIn("assets/models/crate albedo.png.import", files)
        self.assertIn("assets/sounds/boom.wav", files)
        self.assertIn("assets/sounds/boom.wav.import", files)
        self.assertEqual(
            files["assets/models/crate albedo.png"]["sha256"],
            hashlib.sha256(setup_assets.DUMMY_PNG).hexdigest(),
        )
        self.assertEqual(
            files["assets/sounds/boom.wav"]["sha256"],
            hashlib.sha256(setup_assets.DUMMY_WAV).hexdigest(),
        )

        # Git status must be completely clean (skip-worktree protects tracked stubs, ledger ignored).
        status = self._git("status", "--porcelain").stdout.decode("utf-8").strip()
        self.assertEqual(status, "")

        # Strict Git LFS validation on the Git index must still pass.
        checked, errors = check_git_lfs.validate_repository(self.repo)
        self.assertEqual(checked, 2)
        self.assertEqual(errors, [])

        # Idempotent on a second run and preserves existing ledger entries.
        buf2 = io.StringIO()
        with contextlib.redirect_stdout(buf2):
            rc2 = setup_assets.main(["--mode", "stubs", "--root", str(self.repo)])
        self.assertEqual(rc2, 0)
        self.assertIn("Materialized 0 local placeholder(s)", buf2.getvalue())
        ledger_after = json.loads(ledger_path.read_text(encoding="utf-8"))
        self.assertEqual(set(ledger_after["files"].keys()), set(files.keys()))

    def test_reset_mode_clears_skip_worktree_and_restores_lfs_pointers(self) -> None:
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(
                setup_assets.main(["--mode", "stubs", "--root", str(self.repo)]),
                0,
            )

        self.assertEqual(
            sorted(setup_assets.list_skip_worktree_paths(self.repo)),
            ["assets/textures/hero icon.png", "assets/video/intro.mp4"],
        )

        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            rc = setup_assets.main(["--mode", "reset", "--root", str(self.repo)])
        self.assertEqual(rc, 0)

        self.assertEqual(setup_assets.list_skip_worktree_paths(self.repo), [])
        self.assertEqual(
            (self.repo / "assets/textures/hero icon.png").read_bytes(),
            self.png_pointer,
        )
        self.assertEqual(
            (self.repo / "assets/video/intro.mp4").read_bytes(),
            self.mp4_pointer,
        )
        # All unmodified gitignored stubs, sidecars, empty stub dirs, and ledger were removed.
        self.assertFalse((self.repo / "assets/models/crate albedo.png").exists())
        self.assertFalse((self.repo / "assets/models/crate albedo.png.import").exists())
        self.assertFalse((self.repo / "assets/sounds/boom.wav").exists())
        self.assertFalse((self.repo / "assets/sounds/boom.wav.import").exists())
        self.assertFalse((self.repo / "assets/models").exists())
        self.assertFalse((self.repo / "assets/sounds").exists())
        self.assertFalse((self.repo / setup_assets.STUB_LEDGER_REL).exists())
        status = self._git("status", "--porcelain").stdout.decode("utf-8").strip()
        self.assertEqual(status, "")

    def test_reset_mode_preserves_modified_real_files_while_removing_unmodified_stubs(self) -> None:
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(
                setup_assets.main(["--mode", "stubs", "--root", str(self.repo)]),
                0,
            )

        # Simulate a creator replacing one stubbed file with a real production asset.
        real_wav = b"RIFF-REAL-COMMISSIONED-AUDIO-BYTES"
        (self.repo / "assets/sounds/boom.wav").write_bytes(real_wav)

        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            rc = setup_assets.main(["--mode", "reset", "--root", str(self.repo)])
        self.assertEqual(rc, 0)

        # Modified file is preserved; unmodified stubs, sidecars, and ledger are removed.
        self.assertEqual((self.repo / "assets/sounds/boom.wav").read_bytes(), real_wav)
        self.assertFalse((self.repo / "assets/sounds/boom.wav.import").exists())
        self.assertFalse((self.repo / "assets/models/crate albedo.png").exists())
        self.assertFalse((self.repo / "assets/models/crate albedo.png.import").exists())
        self.assertFalse((self.repo / "assets/models").exists())
        self.assertFalse((self.repo / setup_assets.STUB_LEDGER_REL).exists())
        self.assertIn("preserved 1 modified file(s)", buf.getvalue())

    def test_full_mode_unconfigured_manifest_fails_even_when_git_lfs_succeeds(self) -> None:
        # Copy default unconfigured asset_manifest.json into a temp path.
        manifest_copy = self.repo / "asset_manifest.json"
        shutil.copy2(SCRIPTS_DIR / "asset_manifest.json", manifest_copy)

        real_run = subprocess.run

        def fake_run(cmd, *args, **kwargs):
            if isinstance(cmd, list) and "lfs" in cmd and "pull" in cmd:
                return subprocess.CompletedProcess(args=cmd, returncode=0, stdout=b"", stderr=b"")
            return real_run(cmd, *args, **kwargs)

        stderr = io.StringIO()
        stdout = io.StringIO()
        with (
            mock.patch.object(setup_assets, "_is_git_lfs_installed", return_value=True),
            mock.patch.object(setup_assets.subprocess, "run", side_effect=fake_run),
            contextlib.redirect_stdout(stdout),
            contextlib.redirect_stderr(stderr),
        ):
            rc = setup_assets.main(
                [
                    "--mode",
                    "full",
                    "--root",
                    str(self.repo),
                    "--manifest",
                    str(manifest_copy),
                ]
            )
        self.assertNotEqual(rc, 0)
        self.assertIn("--archive-url", stderr.getvalue())
        self.assertIn("--lfs-only", stderr.getvalue())
        self.assertIn("drive.google.com", stderr.getvalue())

    def test_full_mode_lfs_only_flag_behavior(self) -> None:
        real_run = subprocess.run

        def fake_run(cmd, *args, **kwargs):
            if isinstance(cmd, list) and "lfs" in cmd and "pull" in cmd:
                return subprocess.CompletedProcess(args=cmd, returncode=0, stdout=b"", stderr=b"")
            return real_run(cmd, *args, **kwargs)

        stdout = io.StringIO()
        stderr = io.StringIO()
        with (
            mock.patch.object(setup_assets, "_is_git_lfs_installed", return_value=True),
            mock.patch.object(setup_assets.subprocess, "run", side_effect=fake_run),
            contextlib.redirect_stdout(stdout),
            contextlib.redirect_stderr(stderr),
        ):
            rc = setup_assets.main(["--mode", "full", "--lfs-only", "--root", str(self.repo)])
        self.assertEqual(rc, 0, stderr.getvalue())
        self.assertIn("LFS-only mode", stdout.getvalue())

        # Fails when git-lfs is not installed.
        stderr_no_lfs = io.StringIO()
        with (
            mock.patch.object(setup_assets, "_is_git_lfs_installed", return_value=False),
            contextlib.redirect_stdout(io.StringIO()),
            contextlib.redirect_stderr(stderr_no_lfs),
        ):
            rc_no_lfs = setup_assets.main(
                ["--mode", "full", "--lfs-only", "--root", str(self.repo)]
            )
        self.assertNotEqual(rc_no_lfs, 0)
        self.assertIn("--lfs-only", stderr_no_lfs.getvalue())

    def test_full_mode_manifest_download_verify_and_extract(self) -> None:
        serve_dir = Path(self._tmpdir.name) / "www"
        serve_dir.mkdir()

        archive_path = serve_dir / "assets.zip"
        with zipfile.ZipFile(archive_path, "w") as zf:
            zf.writestr("assets/models/hero.glb", b"real-glb-data")
        archive_sha = hashlib.sha256(archive_path.read_bytes()).hexdigest()

        handler = functools.partial(_QuietHandler, directory=str(serve_dir))
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
        port = server.server_address[1]
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()

        try:
            manifest = {
                "version": 1,
                "archives": [
                    {
                        "name": "test-bundle",
                        "url": f"http://127.0.0.1:{port}/assets.zip",
                        "sha256": archive_sha,
                        "format": "zip",
                        "extract_to": ".",
                    }
                ],
            }
            (serve_dir / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")

            # Seed stubs first to verify full mode clears ledger-tracked stubs before extraction.
            with contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(
                    setup_assets.main(["--mode", "stubs", "--root", str(self.repo)]),
                    0,
                )
            self.assertTrue((self.repo / "assets/sounds/boom.wav").is_file())
            self.assertTrue((self.repo / setup_assets.STUB_LEDGER_REL).is_file())

            # Valid manifest & checksum succeeds and cleans up prior stubs.
            with contextlib.redirect_stdout(io.StringIO()):
                rc = setup_assets.main(
                    [
                        "--mode",
                        "full",
                        "--root",
                        str(self.repo),
                        "--skip-lfs",
                        "--manifest-url",
                        f"http://127.0.0.1:{port}/manifest.json",
                    ]
                )
            self.assertEqual(rc, 0)
            self.assertFalse((self.repo / "assets/sounds/boom.wav").exists())
            self.assertFalse((self.repo / setup_assets.STUB_LEDGER_REL).exists())
            self.assertEqual(
                (self.repo / "assets/models/hero.glb").read_bytes(),
                b"real-glb-data",
            )

            # Corrupted checksum fails non-zero.
            bad_manifest = dict(manifest)
            bad_manifest["archives"] = [dict(manifest["archives"][0], sha256="0" * 64)]
            (serve_dir / "bad_sha.json").write_text(json.dumps(bad_manifest), encoding="utf-8")
            stderr = io.StringIO()
            with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(stderr):
                rc_bad = setup_assets.main(
                    [
                        "--mode",
                        "full",
                        "--root",
                        str(self.repo),
                        "--skip-lfs",
                        "--manifest-url",
                        f"http://127.0.0.1:{port}/bad_sha.json",
                    ]
                )
            self.assertNotEqual(rc_bad, 0)
            self.assertIn("SHA-256 checksum mismatch", stderr.getvalue())

            # Zip slip traversal entry is rejected.
            evil_zip = serve_dir / "evil.zip"
            with zipfile.ZipFile(evil_zip, "w") as zf:
                zf.writestr("../escape.txt", b"nope")
            evil_manifest = {
                "version": 1,
                "archives": [
                    {
                        "name": "evil",
                        "url": f"http://127.0.0.1:{port}/evil.zip",
                        "sha256": hashlib.sha256(evil_zip.read_bytes()).hexdigest(),
                        "format": "zip",
                        "extract_to": ".",
                    }
                ],
            }
            (serve_dir / "evil.json").write_text(json.dumps(evil_manifest), encoding="utf-8")
            stderr_evil = io.StringIO()
            with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(stderr_evil):
                rc_evil = setup_assets.main(
                    [
                        "--mode",
                        "full",
                        "--root",
                        str(self.repo),
                        "--skip-lfs",
                        "--manifest-url",
                        f"http://127.0.0.1:{port}/evil.json",
                    ]
                )
            self.assertNotEqual(rc_evil, 0)
            self.assertIn("Unsafe archive entry", stderr_evil.getvalue())
            self.assertFalse((self.repo.parent / "escape.txt").exists())
        finally:
            server.shutdown()
            server.server_close()

    def test_update_assets_sh_from_root_and_scripts_dir_and_error_handling(self) -> None:
        # Copy scripts into the fixture repo so we can test wrapper path resolution end-to-end.
        target_scripts = self.repo / "tools" / "scripts"
        target_scripts.mkdir(parents=True, exist_ok=True)
        for name in ("setup_assets.py", "update_assets.sh", "asset_manifest.json"):
            shutil.copy2(SCRIPTS_DIR / name, target_scripts / name)

        # Run from repository root.
        proc_root = subprocess.run(
            ["bash", "tools/scripts/update_assets.sh", "--mode", "stubs"],
            cwd=str(self.repo),
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(proc_root.returncode, 0, proc_root.stderr)
        self.assertIn("Asset setup complete (stubs mode).", proc_root.stdout)

        # Run from tools/scripts/ subdirectory.
        proc_sub = subprocess.run(
            ["bash", "./update_assets.sh", "--mode", "reset"],
            cwd=str(target_scripts),
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(proc_sub.returncode, 0, proc_sub.stderr)
        self.assertIn("Asset reset complete.", proc_sub.stdout)

        # Unconfigured full mode must exit non-zero and NEVER print completion messages.
        proc_unconfigured = subprocess.run(
            ["bash", "tools/scripts/update_assets.sh", "--mode", "full"],
            cwd=str(self.repo),
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertNotEqual(proc_unconfigured.returncode, 0)
        self.assertNotIn("Asset setup complete!", proc_unconfigured.stdout)
        self.assertNotIn("Full asset setup complete.", proc_unconfigured.stdout)

        # Invalid manifest URL must exit non-zero and NEVER print "Asset setup complete!".
        proc_fail = subprocess.run(
            [
                "bash",
                "tools/scripts/update_assets.sh",
                "--mode",
                "full",
                "--skip-lfs",
                "--manifest-url",
                "http://127.0.0.1:1/nonexistent_manifest.json",
            ],
            cwd=str(self.repo),
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertNotEqual(proc_fail.returncode, 0)
        self.assertNotIn("Asset setup complete!", proc_fail.stdout)
        self.assertNotIn("Asset setup complete!", proc_fail.stderr)
        self.assertNotIn("Full asset setup complete.", proc_fail.stdout)


if __name__ == "__main__":
    unittest.main()
