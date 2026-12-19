#!/usr/bin/env python3
"""Unit tests for ``tools/scripts/generate_ci_asset_stubs.py``."""

from __future__ import annotations

import io
import json
import struct
import sys
import tempfile
import unittest
import wave
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPTS_DIR.parent.parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import generate_ci_asset_stubs as stubs  # noqa: E402


def _ogg_crc32(data: bytes) -> int:
    """Compute the unreflected Ogg CRC32 (polynomial 0x04C11DB7) for a page."""
    crc = 0
    for byte in data:
        crc ^= byte << 24
        for _ in range(8):
            if crc & 0x80000000:
                crc = ((crc << 1) ^ 0x04C11DB7) & 0xFFFFFFFF
            else:
                crc = (crc << 1) & 0xFFFFFFFF
    return crc


class TestReferenceExtraction(unittest.TestCase):
    """Verify quoted res:// parsing, constant concatenation, and template filtering."""

    def test_preserves_spaces_in_quoted_paths(self) -> None:
        sample = (
            '[ext_resource type="Texture2D" '
            'path="res://assets/VisTEST/1. Textures/My Concrete Base.png" id="1"]\n'
            "var icon = preload('res://assets/kenney_input-prompts_1.5/Keyboard & Mouse/Default/keyboard_a.png')\n"
        )
        refs = stubs.extract_res_references(sample, is_gdscript=True)
        self.assertIn("assets/VisTEST/1. Textures/My Concrete Base.png", refs)
        self.assertIn(
            "assets/kenney_input-prompts_1.5/Keyboard & Mouse/Default/keyboard_a.png",
            refs,
        )
        # Ensure no truncated prefix ending at a space was extracted.
        self.assertNotIn("assets/VisTEST/1.", refs)
        self.assertNotIn("assets/kenney_input-prompts_1.5/Keyboard", refs)

    def test_resolves_gdscript_const_concatenation(self) -> None:
        sample = (
            'const ICON_BASE_PATH: String = "res://assets/kenney_input-prompts_1.5/Keyboard & Mouse/Default/"\n'
            "const PRELOADED := {\n"
            '    "space": preload(ICON_BASE_PATH + "keyboard_space.png"),\n'
            '    "enter": preload(ICON_BASE_PATH + \'keyboard_enter.png\'),\n'
            "}\n"
        )
        refs = stubs.extract_res_references(sample, is_gdscript=True)
        self.assertIn(
            "assets/kenney_input-prompts_1.5/Keyboard & Mouse/Default/keyboard_space.png",
            refs,
        )
        self.assertIn(
            "assets/kenney_input-prompts_1.5/Keyboard & Mouse/Default/keyboard_enter.png",
            refs,
        )

    def test_extracts_all_61_input_helper_preloaded_icons(self) -> None:
        input_helper = REPO_ROOT / "ui" / "InputHelper.gd"
        self.assertTrue(input_helper.is_file(), f"Missing {input_helper}")
        refs = stubs.extract_res_references(
            input_helper.read_text(encoding="utf-8"), is_gdscript=True
        )
        icon_prefix = "assets/kenney_input-prompts_1.5/Keyboard & Mouse/Default/"
        icon_files = [
            r for r in refs if r.startswith(icon_prefix) and r.endswith(".png")
        ]
        self.assertEqual(len(icon_files), 61)
        self.assertIn(f"{icon_prefix}keyboard_space.png", icon_files)
        self.assertIn(f"{icon_prefix}keyboard_z.png", icon_files)

    def test_skips_format_string_templates_and_unsafe_paths(self) -> None:
        self.assertFalse(
            stubs.is_valid_stub_relative_path(
                "levels/chunks/testbed/chunk_%d_%d.scn"
            )
        )
        self.assertFalse(
            stubs.is_valid_stub_relative_path("assets/icons/{name}.png")
        )
        self.assertFalse(
            stubs.is_valid_stub_relative_path("assets/icons/%s.png")
        )
        self.assertFalse(
            stubs.is_valid_stub_relative_path("addons/gut/gut.gd")
        )
        self.assertFalse(
            stubs.is_valid_stub_relative_path(".godot/imported/foo.png")
        )
        self.assertFalse(
            stubs.is_valid_stub_relative_path(".git/config")
        )
        self.assertFalse(
            stubs.is_valid_stub_relative_path("levels/../evil.tscn")
        )
        self.assertFalse(
            stubs.is_valid_stub_relative_path(" path should be accepted.")
        )
        self.assertTrue(
            stubs.is_valid_stub_relative_path(
                "assets/kenney_input-prompts_1.5/Keyboard & Mouse/Default/keyboard_a.png"
            )
        )

    def test_bake_and_chunkify_map_template_scn_is_filtered(self) -> None:
        bake_script = REPO_ROOT / "tools" / "bake_and_chunkify_map.gd"
        self.assertTrue(bake_script.is_file(), f"Missing {bake_script}")
        refs = stubs.extract_res_references(
            bake_script.read_text(encoding="utf-8"), is_gdscript=True
        )
        scn_refs = [r for r in refs if r.endswith(".scn")]
        self.assertTrue(scn_refs)
        for ref in scn_refs:
            self.assertFalse(stubs.is_valid_stub_relative_path(ref))


class TestStubPayloadFormats(unittest.TestCase):
    """Verify format magic bytes, headers, and non-empty audio payloads."""

    def test_png_magic_and_iend(self) -> None:
        data = stubs.STUB_PAYLOADS[".png"]
        self.assertTrue(data.startswith(b"\x89PNG\r\n\x1a\n"))
        self.assertIn(b"IHDR", data)
        self.assertIn(b"IEND", data)

    def test_jpeg_soi_and_eoi(self) -> None:
        for ext in (".jpg", ".jpeg"):
            data = stubs.STUB_PAYLOADS[ext]
            self.assertTrue(data.startswith(b"\xff\xd8\xff"), ext)
            self.assertTrue(data.endswith(b"\xff\xd9"), ext)
            self.assertNotEqual(data, stubs.STUB_PAYLOADS[".png"], ext)

    def test_hdr_radiance_rgbe_header_and_pixel(self) -> None:
        data = stubs.STUB_PAYLOADS[".hdr"]
        self.assertTrue(data.startswith(b"#?RADIANCE\n"))
        self.assertIn(b"FORMAT=32-bit_rle_rgbe\n", data)
        header_end = data.index(b"-Y 1 +X 1\n") + len(b"-Y 1 +X 1\n")
        self.assertEqual(len(data) - header_end, 4)

    def test_tga_header_and_pixel(self) -> None:
        data = stubs.STUB_PAYLOADS[".tga"]
        self.assertEqual(len(data), 22)
        (
            id_len,
            cmap_type,
            img_type,
            _cmap_idx,
            _cmap_len,
            _cmap_bits,
            _x_orig,
            _y_orig,
            width,
            height,
            bpp,
            desc,
        ) = struct.unpack("<BBBHHBHHHHBB", data[:18])
        self.assertEqual(id_len, 0)
        self.assertEqual(cmap_type, 0)
        self.assertEqual(img_type, 2)
        self.assertEqual((width, height), (1, 1))
        self.assertEqual(bpp, 32)
        self.assertEqual(desc, 8)

    def test_wav_has_non_empty_pcm_data_chunk(self) -> None:
        data = stubs.STUB_PAYLOADS[".wav"]
        self.assertTrue(data.startswith(b"RIFF"))
        self.assertEqual(data[8:12], b"WAVE")
        data_idx = data.index(b"data")
        (data_chunk_len,) = struct.unpack("<I", data[data_idx + 4 : data_idx + 8])
        self.assertGreater(data_chunk_len, 0)
        self.assertEqual(len(data) - (data_idx + 8), data_chunk_len)

        with wave.open(io.BytesIO(data), "rb") as wf:
            self.assertEqual(wf.getnchannels(), 1)
            self.assertEqual(wf.getsampwidth(), 2)
            self.assertEqual(wf.getframerate(), 44100)
            self.assertGreaterEqual(wf.getnframes(), 1)

    def test_mp3_valid_mpeg1_layer3_frame_header(self) -> None:
        data = stubs.STUB_PAYLOADS[".mp3"]
        self.assertGreaterEqual(len(data), 4)
        self.assertEqual(data[0], 0xFF)
        # 0xFB = sync(111) + MPEG1(11) + Layer III(01) + no CRC(1)
        self.assertEqual(data[1], 0xFB)
        self.assertNotEqual(data, stubs.STUB_PAYLOADS[".wav"])

    def test_ogg_vorbis_pages_headers_and_crc32(self) -> None:
        data = stubs.STUB_PAYLOADS[".ogg"]
        self.assertTrue(data.startswith(b"OggS"))
        self.assertIn(b"\x01vorbis", data)
        self.assertIn(b"\x03vorbis", data)
        self.assertIn(b"\x05vorbis", data)

        # Parse every Ogg page and verify its CRC32 checksum.
        offset = 0
        page_count = 0
        while offset < len(data):
            self.assertEqual(data[offset : offset + 4], b"OggS")
            (stored_crc,) = struct.unpack("<I", data[offset + 22 : offset + 26])
            seg_count = data[offset + 26]
            seg_table = data[offset + 27 : offset + 27 + seg_count]
            page_size = 27 + seg_count + sum(seg_table)
            page = bytearray(data[offset : offset + page_size])
            page[22:26] = b"\x00\x00\x00\x00"
            self.assertEqual(
                _ogg_crc32(bytes(page)),
                stored_crc,
                f"CRC mismatch on Ogg page {page_count}",
            )
            offset += page_size
            page_count += 1
        self.assertGreaterEqual(page_count, 3)

    def test_glb_header_and_json_chunk(self) -> None:
        data = stubs.STUB_PAYLOADS[".glb"]
        magic, version, total_len = struct.unpack("<III", data[:12])
        self.assertEqual(magic, 0x46546C67)
        self.assertEqual(version, 2)
        self.assertEqual(total_len, len(data))
        chunk_len, chunk_type = struct.unpack("<II", data[12:20])
        self.assertEqual(chunk_type, 0x4E4F534A)
        parsed = json.loads(data[20 : 20 + chunk_len].decode("utf-8"))
        self.assertEqual(parsed["asset"]["version"], "2.0")

    def test_text_stub_payloads(self) -> None:
        self.assertIn(b"f 1 2 3", stubs.STUB_PAYLOADS[".obj"])
        self.assertTrue(stubs.STUB_PAYLOADS[".tres"].startswith(b"[gd_resource "))
        self.assertTrue(stubs.STUB_PAYLOADS[".tscn"].startswith(b"[gd_scene "))
        self.assertEqual(stubs.STUB_PAYLOADS[".gd"], b"extends Node\n")


class TestGenerateStubsEndToEnd(unittest.TestCase):
    """Verify end-to-end stub creation and safety guarantees in a temp repo."""

    def test_generates_valid_stubs_without_overwriting_existing_files(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "player").mkdir(parents=True)
            existing_settings = root / "player" / "settings_level.tscn"
            existing_settings.write_bytes(b"TRACKED_SETTINGS_CONTENT")

            existing_tex = root / "assets" / "existing.png"
            existing_tex.parent.mkdir(parents=True)
            existing_tex.write_bytes(b"EXISTING_PNG_BYTES")

            script = root / "ui" / "sample.gd"
            script.parent.mkdir(parents=True)
            script.write_text(
                'const BASE: String = "res://assets/Keyboard & Mouse/Default/"\n'
                'const A = preload(BASE + "key_a.png")\n'
                'const B = "res://assets/existing.png"\n'
                'const C = "res://assets/sky.hdr"\n'
                'const D = "res://assets/photo.jpg"\n'
                'const E = "res://assets/sound.wav"\n'
                'const F = "res://assets/music.mp3"\n'
                'const G = "res://assets/ambient.ogg"\n'
                'const H = "res://levels/chunk_%d_%d.scn"\n'
                'const I = "res://addons/gut/should_not_create.gd"\n',
                encoding="utf-8",
            )

            result = stubs.generate_stubs(root)
            created_rel = {p.relative_to(root).as_posix() for p in result.created_paths}

            self.assertEqual(
                created_rel,
                {
                    "assets/Keyboard & Mouse/Default/key_a.png",
                    "assets/sky.hdr",
                    "assets/photo.jpg",
                    "assets/sound.wav",
                    "assets/music.mp3",
                    "assets/ambient.ogg",
                },
            )
            # Existing files must never be overwritten.
            self.assertEqual(existing_settings.read_bytes(), b"TRACKED_SETTINGS_CONTENT")
            self.assertEqual(existing_tex.read_bytes(), b"EXISTING_PNG_BYTES")
            # Protected/template paths must never be created.
            self.assertFalse((root / "addons" / "gut" / "should_not_create.gd").exists())
            self.assertFalse((root / "levels" / "chunk_%d_%d.scn").exists())
            # Format-matched bytes on disk.
            self.assertTrue((root / "assets" / "photo.jpg").read_bytes().startswith(b"\xff\xd8\xff"))
            self.assertTrue((root / "assets" / "sky.hdr").read_bytes().startswith(b"#?RADIANCE\n"))
            self.assertTrue((root / "assets" / "ambient.ogg").read_bytes().startswith(b"OggS"))


if __name__ == "__main__":
    unittest.main()
