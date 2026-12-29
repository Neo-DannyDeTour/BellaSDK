"""Unit tests for tools/scripts/setup_assets.py stubs and reset modes."""

from __future__ import annotations

import contextlib
import hashlib
import io
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parents[1]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import setup_assets  # noqa: E402


class TestSetupAssetsStubsAndReset(unittest.TestCase):
    """Verify stub manifest recording and safe cleanup in stubs/reset modes."""

    def setUp(self) -> None:
        self._tmpdir = tempfile.TemporaryDirectory()
        self.repo = Path(self._tmpdir.name) / "repo"
        self.repo.mkdir()
        self._git("init")
        self._git("config", "user.name", "Test User")
        self._git("config", "user.email", "test@example.com")
        self._git("config", "core.ignorecase", "false")

        self._write(
            ".gitignore",
            (
                "assets/models/\n"
                "assets/sounds/\n"
                "assets/weapons/\n"
                "npcs/bella/\n"
                "assets/.bellasdk_stub_state.json\n"
            ).encode("utf-8"),
        )
        self._write(
            ".gitattributes",
            b"* text=auto eol=lf\n*.png filter=lfs diff=lfs merge=lfs -text\n",
        )

        # Tracked scene referencing all four DevTestbedLoader sentinel assets.
        scene = (
            "[gd_scene format=3]\n"
            '[ext_resource type="AudioStream" uid="uid://cjl4xx0jeqi7q" '
            'path="res://assets/sounds/ConcreteFS_1.wav" id="1"]\n'
            '[ext_resource type="PackedScene" uid="uid://b11gn1s05ro08" '
            'path="res://assets/weapons/wolf_hands.tscn" id="2"]\n'
            '[ext_resource type="PackedScene" uid="uid://bnxm4ierfoklq" '
            'path="res://assets/models/chain_link_fence_kit/fence_door_bay_4m.glb" id="3"]\n'
            '[ext_resource type="PackedScene" '
            'path="res://npcs/bella/bella_player.tscn" id="4"]\n'
        )
        self._write("levels/sample.tscn", scene.encode("utf-8"))

        # Tracked LFS pointer file.
        payload = b"real-tracked-png"
        digest = hashlib.sha256(payload).hexdigest()
        self.lfs_pointer = (
            f"version https://git-lfs.github.com/spec/v1\n"
            f"oid sha256:{digest}\n"
            f"size {len(payload)}\n"
        ).encode("utf-8")
        self._write("assets/tracked_icon.png", self.lfs_pointer)

        self._git(
            "add",
            ".gitignore",
            ".gitattributes",
            "levels/sample.tscn",
            "assets/tracked_icon.png",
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

    def test_stubs_mode_records_all_sentinels_and_sidecars_in_manifest(self) -> None:
        with contextlib.redirect_stdout(io.StringIO()):
            rc = setup_assets.main(["--mode", "stubs", "--root", str(self.repo)])
        self.assertEqual(rc, 0)

        ledger_path = self.repo / setup_assets.STUB_LEDGER_REL
        self.assertTrue(ledger_path.is_file())
        ledger = json.loads(ledger_path.read_text(encoding="utf-8"))
        self.assertEqual(ledger["mode"], "stubs")

        files = ledger["files"]
        expected_stubs = [
            "assets/sounds/ConcreteFS_1.wav",
            "assets/weapons/wolf_hands.tscn",
            "assets/models/chain_link_fence_kit/fence_door_bay_4m.glb",
            "npcs/bella/bella_player.tscn",
        ]
        for rel in expected_stubs:
            self.assertIn(rel, files)
            self.assertEqual(files[rel]["kind"], "stub")
            self.assertTrue((self.repo / rel).is_file())

        # Sidecars generated for imported sentinel assets are also recorded.
        self.assertIn("assets/sounds/ConcreteFS_1.wav.import", files)
        self.assertEqual(files["assets/sounds/ConcreteFS_1.wav.import"]["kind"], "sidecar")
        self.assertIn(
            "assets/models/chain_link_fence_kit/fence_door_bay_4m.glb.import",
            files,
        )

        # Git working tree remains clean.
        status = self._git("status", "--porcelain").stdout.decode("utf-8").strip()
        self.assertEqual(status, "")

    def test_reset_mode_removes_only_manifest_stubs_and_preserves_user_and_tracked_files(
        self,
    ) -> None:
        # User-authored gitignored file absent from the stub manifest.
        user_asset = self._write("assets/models/my_custom_prop.glb", b"user-authored-glb")

        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(
                setup_assets.main(["--mode", "stubs", "--root", str(self.repo)]),
                0,
            )

        # User replaces one stubbed sentinel with real content.
        real_wav = b"RIFF-USER-REAL-WAV"
        (self.repo / "assets/sounds/ConcreteFS_1.wav").write_bytes(real_wav)

        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            rc = setup_assets.main(["--mode", "reset", "--root", str(self.repo)])
        self.assertEqual(rc, 0)

        # Unmodified stubs, sidecars, empty parent dirs, and manifest are deleted.
        self.assertFalse((self.repo / "assets/weapons/wolf_hands.tscn").exists())
        self.assertFalse((self.repo / "assets/weapons").exists())
        self.assertFalse((self.repo / "npcs/bella/bella_player.tscn").exists())
        self.assertFalse((self.repo / "npcs/bella").exists())
        self.assertFalse(
            (self.repo / "assets/models/chain_link_fence_kit/fence_door_bay_4m.glb").exists()
        )
        self.assertFalse((self.repo / "assets/models/chain_link_fence_kit").exists())
        self.assertFalse((self.repo / setup_assets.STUB_LEDGER_REL).exists())

        # User-authored gitignored file, user-replaced file, and tracked files are preserved.
        self.assertEqual(user_asset.read_bytes(), b"user-authored-glb")
        self.assertEqual((self.repo / "assets/sounds/ConcreteFS_1.wav").read_bytes(), real_wav)
        self.assertTrue((self.repo / "levels/sample.tscn").is_file())

        # Tracked LFS pointer is restored and skip-worktree is cleared.
        self.assertEqual((self.repo / "assets/tracked_icon.png").read_bytes(), self.lfs_pointer)
        self.assertEqual(setup_assets.list_skip_worktree_paths(self.repo), [])

        status = self._git("status", "--porcelain").stdout.decode("utf-8").strip()
        self.assertEqual(status, "")

    def test_stubs_invalidate_stale_imported_md5_for_minimal_import_sidecar(self) -> None:
        imported_dir = self.repo / ".godot" / "imported"
        imported_dir.mkdir(parents=True, exist_ok=True)

        wav_rel = "assets/sounds/ConcreteFS_1.wav"
        wav_md5 = hashlib.md5(f"res://{wav_rel}".encode("utf-8")).hexdigest()
        stale_wav_marker = imported_dir / f"ConcreteFS_1.wav-{wav_md5}.md5"
        stale_wav_artifact = imported_dir / f"ConcreteFS_1.wav-{wav_md5}.sample"
        stale_wav_marker.write_text('source_md5="deadbeef"\n', encoding="utf-8")
        stale_wav_artifact.write_bytes(b"cached-sample")

        tracked_rel = "assets/tracked_icon.png"
        tracked_md5 = hashlib.md5(f"res://{tracked_rel}".encode("utf-8")).hexdigest()
        tracked_marker = imported_dir / f"tracked_icon.png-{tracked_md5}.md5"
        tracked_marker.write_text('source_md5="cafebabe"\n', encoding="utf-8")

        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            rc = setup_assets.main(["--mode", "stubs", "--root", str(self.repo)])
        self.assertEqual(rc, 0)

        # Minimal stub .import sidecar was written and its stale .md5 marker was removed,
        # forcing Godot to reimport the stub and populate [deps]/path=.
        self.assertTrue((self.repo / f"{wav_rel}.import").is_file())
        self.assertFalse(stale_wav_marker.exists())
        # Unrelated cached tracked asset markers remain untouched.
        self.assertTrue(tracked_marker.is_file())


if __name__ == "__main__":
    unittest.main()
