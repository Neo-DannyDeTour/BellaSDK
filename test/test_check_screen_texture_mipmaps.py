"""Unit tests for tools/scripts/check_screen_texture_mipmaps.py."""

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

import check_screen_texture_mipmaps as checker  # noqa: E402


class CheckScreenTextureMipmapsTests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmpdir = tempfile.TemporaryDirectory()
        self.root = Path(self._tmpdir.name)

    def tearDown(self) -> None:
        self._tmpdir.cleanup()

    def _write_shader(self, rel_path: str, content: str) -> Path:
        target = self.root / rel_path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(content, encoding="utf-8")
        return target

    def test_repository_passes_check(self) -> None:
        stdout = io.StringIO()
        stderr = io.StringIO()
        with contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
            exit_code = checker.main([])
        self.assertEqual(exit_code, 0, msg=stderr.getvalue())
        self.assertIn("Checked", stdout.getvalue())

    def test_mip0_texture_call_with_mipmap_hint_fails(self) -> None:
        shader = self._write_shader(
            "bad_mip0.gdshader",
            """\
shader_type canvas_item;
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear_mipmap;
void fragment() {
    COLOR = texture(screen_texture, SCREEN_UV);
}
""",
        )
        stderr = io.StringIO()
        with contextlib.redirect_stderr(stderr):
            exit_code = checker.main([str(shader)])
        self.assertEqual(exit_code, 1)
        self.assertIn("screen_texture", stderr.getvalue())
        self.assertIn("filter_linear_mipmap", stderr.getvalue())

    def test_mip0_texturelod_zero_with_mipmap_hint_fails(self) -> None:
        shader = self._write_shader(
            "bad_lod_zero.gdshader",
            """\
shader_type spatial;
uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;
void fragment() {
    ALBEDO = textureLod(screen_texture, SCREEN_UV + vec2(0.01, 0.0), 0.0).rgb;
}
""",
        )
        violations = checker.check_file(shader)
        self.assertEqual(len(violations), 1)
        self.assertEqual(violations[0].line, 2)
        self.assertEqual(violations[0].sampler_name, "screen_texture")

    def test_nonzero_texturelod_with_mipmap_hint_passes(self) -> None:
        shader = self._write_shader(
            "good_blur.gdshader",
            """\
shader_type spatial;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float blur_lod = 2.0;
void fragment() {
    ALBEDO = textureLod(screen_tex, SCREEN_UV, blur_lod).rgb;
}
""",
        )
        self.assertEqual(checker.check_file(shader), [])

    def test_non_screen_texture_with_mipmap_hint_passes(self) -> None:
        shader = self._write_shader(
            "good_albedo.gdshader",
            """\
shader_type spatial;
uniform sampler2D base_texture : source_color, filter_linear_mipmap;
void fragment() {
    ALBEDO = texture(base_texture, UV).rgb;
}
""",
        )
        self.assertEqual(checker.check_file(shader), [])

    def test_screen_texture_with_filter_linear_passes(self) -> None:
        shader = self._write_shader(
            "good_linear.gdshader",
            """\
shader_type canvas_item;
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
void fragment() {
    COLOR = texture(screen_texture, SCREEN_UV);
}
""",
        )
        self.assertEqual(checker.check_file(shader), [])

    def test_commented_texturelod_does_not_mask_violation(self) -> None:
        shader = self._write_shader(
            "commented_lod.gdshader",
            """\
shader_type spatial;
uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;
void fragment() {
    // textureLod(screen_texture, SCREEN_UV, 2.0);
    /* textureLod(screen_texture, SCREEN_UV, blur); */
    ALBEDO = texture(screen_texture, SCREEN_UV).rgb;
}
""",
        )
        violations = checker.check_file(shader)
        self.assertEqual(len(violations), 1)

    def test_addons_and_godot_dirs_are_excluded(self) -> None:
        self._write_shader(
            "addons/third_party/blur.gdshader",
            """\
shader_type spatial;
uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;
void fragment() {
    ALBEDO = texture(screen_texture, SCREEN_UV).rgb;
}
""",
        )
        self._write_shader(
            ".godot/cached.gdshader",
            """\
shader_type spatial;
uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;
void fragment() {
    ALBEDO = texture(screen_texture, SCREEN_UV).rgb;
}
""",
        )
        collected = checker.collect_shader_files([self.root], self.root)
        self.assertEqual(collected, [])


if __name__ == "__main__":
    unittest.main()
