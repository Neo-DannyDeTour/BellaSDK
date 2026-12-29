#!/usr/bin/env python3
"""Unit tests for tools/scripts/audit_export_pck.py and export_presets.cfg parity."""

from __future__ import annotations

import contextlib
import importlib.util
import io
import pathlib
import re
import struct
import tempfile
import unittest

REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]
SCRIPT_PATH = REPO_ROOT / "tools" / "scripts" / "audit_export_pck.py"
EXPORT_PRESETS_PATH = REPO_ROOT / "export_presets.cfg"


def _load_module():
    spec = importlib.util.spec_from_file_location("audit_export_pck", SCRIPT_PATH)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


AUDIT = _load_module()


def _build_pck_v2(entries: list[str]) -> bytes:
    """Create a minimal valid Godot 4 PCK v2 archive containing the given entry paths."""
    parts: list[bytes] = [
        AUDIT.PCK_MAGIC,
        struct.pack("<4I", 2, 4, 8, 0),
        struct.pack("<I", 0),  # pack_flags
        struct.pack("<Q", 0),  # file_base
        b"\x00" * 64,  # 16 reserved uint32s
        struct.pack("<I", len(entries)),
    ]
    for entry in entries:
        encoded = entry.encode("utf-8")
        parts.append(struct.pack("<I", len(encoded)))
        parts.append(encoded)
        parts.append(struct.pack("<QQ16sI", 0, 0, b"\x00" * 16, 0))
    return b"".join(parts)


class AuditExportPckTests(unittest.TestCase):
    def test_forbidden_prefixes_include_antigravity_and_omit_deleted_addons(self) -> None:
        self.assertIn("addons/godot_antigravity_mcp/", AUDIT.FORBIDDEN_PREFIXES)
        self.assertNotIn("addons/assets_manager/", AUDIT.FORBIDDEN_PREFIXES)
        self.assertNotIn("addons/hammerforge/", AUDIT.FORBIDDEN_PREFIXES)

    def test_find_forbidden_entries_flags_antigravity_mcp(self) -> None:
        entries = [
            "core/global.gd",
            "addons/SunshineClouds2/Clouds.gd",
            "addons/godot_antigravity_mcp/plugin.gd",
            "addons/godot_antigravity_mcp/runtime/runtime_bridge.gd",
            "ADDONS/GODOT_ANTIGRAVITY_MCP/server/godot-antigravity-mcp.mjs",
        ]
        violations = AUDIT.find_forbidden_entries(entries)
        self.assertEqual(
            violations,
            [
                "ADDONS/GODOT_ANTIGRAVITY_MCP/server/godot-antigravity-mcp.mjs",
                "addons/godot_antigravity_mcp/plugin.gd",
                "addons/godot_antigravity_mcp/runtime/runtime_bridge.gd",
            ],
        )

    def test_find_forbidden_entries_allows_clean_runtime_entries(self) -> None:
        entries = [
            "core/global.gd",
            "core/singletons/optional_addon_bootstrap.gd",
            "addons/SunshineClouds2/Clouds.gd",
            "levels/sdk_starter.tscn",
        ]
        self.assertEqual(AUDIT.find_forbidden_entries(entries), [])

    def test_main_fails_on_pck_containing_antigravity_mcp(self) -> None:
        pck_bytes = _build_pck_v2(
            [
                "res://core/global.gd",
                "res://addons/godot_antigravity_mcp/runtime/runtime_bridge.gd",
            ]
        )
        with tempfile.TemporaryDirectory() as tmpdir:
            pck_path = pathlib.Path(tmpdir) / "BellaSDK.pck"
            pck_path.write_bytes(pck_bytes)
            stderr_buf = io.StringIO()
            with contextlib.redirect_stderr(stderr_buf):
                exit_code = AUDIT.main([str(pck_path)])
        self.assertEqual(exit_code, 1)
        self.assertIn("addons/godot_antigravity_mcp/runtime/runtime_bridge.gd", stderr_buf.getvalue())

    def test_main_passes_on_clean_pck(self) -> None:
        pck_bytes = _build_pck_v2(
            [
                "res://core/global.gd",
                "res://addons/SunshineClouds2/Clouds.gd",
            ]
        )
        with tempfile.TemporaryDirectory() as tmpdir:
            pck_path = pathlib.Path(tmpdir) / "BellaSDK.pck"
            pck_path.write_bytes(pck_bytes)
            stdout_buf = io.StringIO()
            with contextlib.redirect_stdout(stdout_buf):
                exit_code = AUDIT.main([str(pck_path)])
        self.assertEqual(exit_code, 0)
        self.assertIn("0 forbidden non-runtime entries", stdout_buf.getvalue())

    def test_export_presets_exclude_filters_match_forbidden_prefixes(self) -> None:
        current_section: str | None = None
        preset_filters: dict[str, set[str]] = {}
        section_re = re.compile(r"^\[([^\]]+)\]\s*$")
        filter_re = re.compile(r'^exclude_filter="([^"]*)"\s*$')

        for line in EXPORT_PRESETS_PATH.read_text(encoding="utf-8").splitlines():
            sec_match = section_re.match(line)
            if sec_match:
                current_section = sec_match.group(1)
                continue
            if (
                current_section is not None
                and current_section.startswith("preset.")
                and not current_section.endswith(".options")
            ):
                filt_match = filter_re.match(line)
                if filt_match:
                    raw_filter = filt_match.group(1)
                    preset_filters[current_section] = {
                        item.strip() for item in raw_filter.split(",") if item.strip()
                    }

        self.assertGreaterEqual(len(preset_filters), 2)

        expected_filters = {f"{prefix}*" for prefix in AUDIT.FORBIDDEN_PREFIXES}
        for section, filters in preset_filters.items():
            self.assertIn("addons/godot_antigravity_mcp/*", filters, msg=section)
            self.assertNotIn("addons/assets_manager/*", filters, msg=section)
            self.assertNotIn("addons/hammerforge/*", filters, msg=section)
            self.assertEqual(filters, expected_filters, msg=section)


if __name__ == "__main__":
    unittest.main()
