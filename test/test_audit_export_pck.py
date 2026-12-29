"""Unit tests for tools/scripts/audit_export_pck.py and export preset hygiene."""

from __future__ import annotations

import pathlib
import struct
import sys
import tempfile
import unittest

REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]
SCRIPTS_DIR = REPO_ROOT / "tools" / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import audit_export_pck  # noqa: E402


def _build_minimal_pck_v2(entries: list[str]) -> bytes:
    """Build a minimal valid Godot 4 PCK v2 binary containing the given resource paths."""
    header = bytearray()
    header.extend(b"GDPC")
    # format_version=2, ver_major=4, ver_minor=8, ver_patch=0
    header.extend(struct.pack("<4I", 2, 4, 8, 0))
    # pack_flags=0 (unencrypted)
    header.extend(struct.pack("<I", 0))
    # file_base (uint64) + 16 reserved uint32s (64 bytes)
    header.extend(struct.pack("<Q", 0))
    header.extend(b"\x00" * 64)
    # file_count
    header.extend(struct.pack("<I", len(entries)))

    for path_str in entries:
        raw_path = path_str.encode("utf-8")
        # Pad path to 4-byte boundary as Godot does
        pad_len = (-len(raw_path)) % 4
        padded = raw_path + (b"\x00" * pad_len)
        header.extend(struct.pack("<I", len(padded)))
        header.extend(padded)
        # ofs (uint64), size (uint64), md5 (16 bytes), flags (uint32)
        header.extend(struct.pack("<QQ", 0, 0))
        header.extend(b"\x00" * 16)
        header.extend(struct.pack("<I", 0))

    return bytes(header)


class AuditExportPckTests(unittest.TestCase):
    def test_forbidden_prefixes_include_antigravity_and_drop_stale_addons(self) -> None:
        self.assertIn(
            "addons/godot_antigravity_mcp/", audit_export_pck.FORBIDDEN_PREFIXES
        )
        self.assertNotIn("addons/assets_manager/", audit_export_pck.FORBIDDEN_PREFIXES)
        self.assertNotIn("addons/hammerforge/", audit_export_pck.FORBIDDEN_PREFIXES)

    def test_find_forbidden_entries_flags_antigravity_and_allows_runtime_assets(
        self,
    ) -> None:
        entries = [
            "levels/sdk_starter.tscn",
            "addons/SunshineClouds2/plugin.gd",
            "addons/godot_antigravity_mcp/plugin.gd",
            "addons/godot_antigravity_mcp/core/ws_server.gd",
            "addons/godot_antigravity_mcp/runtime/runtime_bridge.gd",
        ]
        violations = audit_export_pck.find_forbidden_entries(entries)
        self.assertEqual(
            violations,
            [
                "addons/godot_antigravity_mcp/core/ws_server.gd",
                "addons/godot_antigravity_mcp/plugin.gd",
                "addons/godot_antigravity_mcp/runtime/runtime_bridge.gd",
            ],
        )

    def test_main_rejects_pck_with_antigravity_entries_and_passes_clean_pck(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            dirty_pck = pathlib.Path(tmpdir) / "dirty.pck"
            dirty_pck.write_bytes(
                _build_minimal_pck_v2(
                    [
                        "res://levels/sdk_starter.tscn",
                        "res://addons/godot_antigravity_mcp/plugin.cfg",
                    ]
                )
            )
            self.assertEqual(audit_export_pck.main([str(dirty_pck)]), 1)

            clean_pck = pathlib.Path(tmpdir) / "clean.pck"
            clean_pck.write_bytes(
                _build_minimal_pck_v2(
                    [
                        "res://levels/sdk_starter.tscn",
                        "res://addons/SunshineClouds2/plugin.gd",
                    ]
                )
            )
            self.assertEqual(audit_export_pck.main([str(clean_pck)]), 0)

    def test_export_presets_exclude_antigravity_and_match_forbidden_prefixes(
        self,
    ) -> None:
        export_cfg = REPO_ROOT / "export_presets.cfg"
        text = export_cfg.read_text(encoding="utf-8")
        expected_filters = {
            f"{prefix}*" for prefix in audit_export_pck.FORBIDDEN_PREFIXES
        }
        found_presets = 0

        for line in text.splitlines():
            if line.startswith('exclude_filter="') and line.endswith('"'):
                found_presets += 1
                raw = line[len('exclude_filter="') : -1]
                filters = {item.strip() for item in raw.split(",") if item.strip()}
                self.assertIn("addons/godot_antigravity_mcp/*", filters)
                self.assertNotIn("addons/assets_manager/*", filters)
                self.assertNotIn("addons/hammerforge/*", filters)
                self.assertEqual(filters, expected_filters)

        self.assertEqual(found_presets, 2)

    def test_project_godot_disables_antigravity_plugin_and_autoload(self) -> None:
        sections: dict[str, dict[str, str]] = {}
        current_section = ""
        for raw_line in (
            (REPO_ROOT / "project.godot").read_text(encoding="utf-8").splitlines()
        ):
            line = raw_line.strip()
            if not line or line.startswith(";"):
                continue
            if line.startswith("[") and line.endswith("]"):
                current_section = line[1:-1]
                sections.setdefault(current_section, {})
            elif current_section and "=" in line:
                key, value = line.split("=", 1)
                sections[current_section][key.strip()] = value.strip()

        self.assertIn("autoload", sections)
        self.assertNotIn("GodotAntigravityRuntime", sections["autoload"])

        self.assertIn("editor_plugins", sections)
        enabled_raw = sections["editor_plugins"].get("enabled", "")
        self.assertNotIn("res://addons/godot_antigravity_mcp/plugin.cfg", enabled_raw)
        self.assertIn("res://addons/SunshineClouds2/plugin.cfg", enabled_raw)


if __name__ == "__main__":
    unittest.main()
