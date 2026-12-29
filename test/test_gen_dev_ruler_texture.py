"""Regression tests for tools/gen_dev_ruler_texture.py and prefab grid textures."""

from __future__ import annotations

import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

REPO_ROOT = Path(__file__).resolve().parents[1]
TOOLS_DIR = REPO_ROOT / "tools"
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

try:
    import gen_dev_ruler_texture
    from PIL import Image, ImageDraw

    HAS_PIL = True
except ImportError:
    Image = None  # type: ignore[assignment]
    ImageDraw = None  # type: ignore[assignment]
    gen_dev_ruler_texture = None  # type: ignore[assignment]
    HAS_PIL = False

PNG_MAGIC = b"\x89PNG\r\n\x1a\n"
LFS_POINTER_PREFIX = b"version https://git-lfs.github.com/spec/v1"
EXT_RESOURCE_PATH_RE = re.compile(
    r'\[ext_resource\b[^\]]*\btype="Texture2D"[^\]]*\bpath="(res://[^"]+)"'
)


@unittest.skipUnless(HAS_PIL, "Pillow not installed")
class GenDevRulerTextureTests(unittest.TestCase):
    def test_build_metric_ruler_texture_without_src_bella(self) -> None:
        """Generator produces a 1024x1024 RGB image even when SRC_BELLA is absent."""
        with tempfile.TemporaryDirectory() as tmpdir:
            missing_silhouette = Path(tmpdir) / "nonexistent_silhouette.png"
            with mock.patch.object(
                gen_dev_ruler_texture, "SRC_BELLA", missing_silhouette
            ):
                img = gen_dev_ruler_texture.build_metric_ruler_texture(
                    (122, 170, 194), (158, 198, 216)
                )
        self.assertIsInstance(img, Image.Image)
        self.assertEqual(img.size, (1024, 1024))
        self.assertEqual(img.mode, "RGB")

    def test_build_metric_ruler_texture_with_synthetic_src_bella(self) -> None:
        """Generator extracts and composites SRC_BELLA when a silhouette file exists."""
        with tempfile.TemporaryDirectory() as tmpdir:
            sil_path = Path(tmpdir) / "bella_apose_silhouette.png"
            sil_img = Image.new("L", (128, 256), 0)
            draw = ImageDraw.Draw(sil_img)
            draw.rectangle([(32, 16), (96, 240)], fill=255)
            sil_img.save(sil_path, format="PNG")

            with mock.patch.object(gen_dev_ruler_texture, "SRC_BELLA", sil_path):
                img = gen_dev_ruler_texture.build_metric_ruler_texture(
                    (128, 132, 136), (156, 160, 164)
                )
        self.assertEqual(img.size, (1024, 1024))
        self.assertEqual(img.mode, "RGB")

    def test_prefab_material_textures_exist_are_tracked_and_valid_pngs(self) -> None:
        """Every Texture2D res:// path in prefabs/materials/prefab_*.tres is a real, non-ignored PNG."""
        material_dir = REPO_ROOT / "prefabs" / "materials"
        material_files = sorted(material_dir.glob("prefab_*.tres"))
        self.assertEqual(
            len(material_files),
            4,
            f"Expected 4 prefab material files in {material_dir}, found {material_files}",
        )

        checked_textures = 0
        for mat_path in material_files:
            content = mat_path.read_text(encoding="utf-8")
            matches = EXT_RESOURCE_PATH_RE.findall(content)
            self.assertGreater(
                len(matches),
                0,
                f"Expected at least one Texture2D ext_resource in {mat_path}",
            )
            for res_path in matches:
                rel_path = res_path.removeprefix("res://")
                disk_path = REPO_ROOT / rel_path
                self.assertTrue(
                    disk_path.is_file(),
                    f"Texture referenced by {mat_path.name} does not exist on disk: {disk_path}",
                )

                # Must not be gitignored (git check-ignore exits 1 when path is not ignored).
                ignore_proc = subprocess.run(
                    ["git", "-C", str(REPO_ROOT), "check-ignore", "-q", rel_path],
                    capture_output=True,
                    check=False,
                )
                self.assertNotEqual(
                    ignore_proc.returncode,
                    0,
                    f"Texture referenced by {mat_path.name} is gitignored: {rel_path}",
                )

                # Must be a real PNG rather than a Git LFS pointer.
                header = disk_path.read_bytes()[:64]
                self.assertFalse(
                    header.startswith(LFS_POINTER_PREFIX),
                    f"Texture {rel_path} is a Git LFS pointer instead of a raw PNG.",
                )
                self.assertTrue(
                    header.startswith(PNG_MAGIC),
                    f"Texture {rel_path} does not start with a valid PNG signature.",
                )

                with Image.open(disk_path) as img:
                    self.assertEqual(img.format, "PNG")
                    self.assertEqual(img.size, (1024, 1024))

                checked_textures += 1

        self.assertEqual(checked_textures, 4)


if __name__ == "__main__":
    unittest.main()
