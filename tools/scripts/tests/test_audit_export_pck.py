"""Unit and repository parity tests for tools/scripts/audit_export_pck.py."""

from __future__ import annotations

import pathlib
import re
import struct
import subprocess
import sys
import tempfile
import unittest

SCRIPTS_DIR = pathlib.Path(__file__).resolve().parents[1]
REPO_ROOT = pathlib.Path(__file__).resolve().parents[3]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import audit_export_pck as auditor  # noqa: E402

PRESET_SECTION_RE = re.compile(r"^\[preset\.(\d+)\]\s*$")
STRING_ASSIGN_RE = re.compile(r'^([a-zA-Z0-9_]+)\s*=\s*"(.*)"\s*$')


def parse_export_presets(cfg_text: str) -> dict[str, tuple[str, ...]]:
    """Parse [preset.<N>] sections and return {preset_name: normalized_exclude_prefixes}."""
    presets: dict[str, tuple[str, ...]] = {}
    current_preset_id: str | None = None
    current_name: str | None = None
    current_excludes: tuple[str, ...] | None = None

    def flush() -> None:
        if current_preset_id is not None:
            name = current_name or f"preset.{current_preset_id}"
            presets[name] = current_excludes if current_excludes is not None else ()

    for raw_line in cfg_text.splitlines():
        line = raw_line.strip()
        if not line:
            continue
        if line.startswith("[") and line.endswith("]"):
            flush()
            match = PRESET_SECTION_RE.match(line)
            if match:
                current_preset_id = match.group(1)
                current_name = None
                current_excludes = None
            else:
                current_preset_id = None
                current_name = None
                current_excludes = None
            continue

        if current_preset_id is None:
            continue

        assign = STRING_ASSIGN_RE.match(line)
        if not assign:
            continue
        key, value = assign.group(1), assign.group(2)
        if key == "name":
            current_name = value
        elif key == "exclude_filter":
            items: list[str] = []
            for raw_entry in value.split(","):
                entry = raw_entry.strip()
                if not entry:
                    continue
                if entry.endswith("*"):
                    entry = entry[:-1]
                items.append(entry)
            current_excludes = tuple(items)

    flush()
    return presets


def discover_tracked_addon_prefixes(repo_root: pathlib.Path) -> set[str]:
    """Return all tracked top-level directories under addons/ as 'addons/<name>/'."""
    result = subprocess.run(
        ["git", "-C", str(repo_root), "ls-files", "addons/"],
        capture_output=True,
        text=True,
        check=True,
    )
    prefixes: set[str] = set()
    for line in result.stdout.splitlines():
        parts = pathlib.PurePosixPath(line).parts
        if len(parts) >= 3 and parts[0] == "addons":
            prefixes.add(f"addons/{parts[1]}/")
    return prefixes


def find_parity_errors(
    presets: dict[str, tuple[str, ...]],
    tracked_addons: set[str],
    forbidden_prefixes: tuple[str, ...],
    allowed_runtime_addons: tuple[str, ...],
) -> list[str]:
    """Validate parity across export_presets.cfg, tracked addons/, and audit_export_pck.py."""
    errors: list[str] = []
    forbidden_set = set(forbidden_prefixes)
    allowed_set = set(allowed_runtime_addons)

    if not presets:
        errors.append("No [preset.<N>] sections found in export_presets.cfg.")

    overlap = sorted(forbidden_set & allowed_set)
    if overlap:
        errors.append(f"Addons cannot be both allowed and forbidden: {overlap}")

    for preset_name, exclude_prefixes in sorted(presets.items()):
        exclude_set = set(exclude_prefixes)
        missing_in_preset = sorted(forbidden_set - exclude_set)
        extra_in_preset = sorted(exclude_set - forbidden_set)
        if missing_in_preset:
            errors.append(
                f"Preset '{preset_name}' exclude_filter is missing FORBIDDEN_PREFIXES: "
                f"{missing_in_preset}"
            )
        if extra_in_preset:
            errors.append(
                f"Preset '{preset_name}' exclude_filter has prefixes not in FORBIDDEN_PREFIXES: "
                f"{extra_in_preset}"
            )

    expected_forbidden_addons = tracked_addons - allowed_set
    actual_forbidden_addons = {p for p in forbidden_set if p.startswith("addons/")}

    uncovered_addons = sorted(expected_forbidden_addons - actual_forbidden_addons)
    if uncovered_addons:
        errors.append(
            "Tracked non-runtime addons missing from FORBIDDEN_PREFIXES: "
            f"{uncovered_addons}"
        )

    stale_forbidden_addons = sorted(actual_forbidden_addons - tracked_addons)
    if stale_forbidden_addons:
        errors.append(
            "FORBIDDEN_PREFIXES contains removed/untracked addons: "
            f"{stale_forbidden_addons}"
        )

    missing_allowed_addons = sorted(allowed_set - tracked_addons)
    if missing_allowed_addons:
        errors.append(
            "ALLOWED_RUNTIME_ADDONS contains untracked addons: "
            f"{missing_allowed_addons}"
        )

    return errors


def _build_synthetic_pck_v2(entries: list[str]) -> bytes:
    """Build a minimal valid Godot 4 PCK v2 archive containing the given paths."""
    buf = bytearray()
    buf += auditor.PCK_MAGIC
    buf += struct.pack("<4I", 2, 4, 8, 0)  # format_version=2, ver=4.8.0
    buf += struct.pack("<I", 0)  # pack_flags
    buf += struct.pack("<Q", 0)  # file_base
    buf += b"\x00" * 64  # 16 reserved uint32s
    buf += struct.pack("<I", len(entries))
    for path in entries:
        encoded = path.encode("utf-8")
        buf += struct.pack("<I", len(encoded))
        buf += encoded
        buf += struct.pack("<QQ", 0, 0)  # ofs, size
        buf += b"\x00" * 16  # md5
        buf += struct.pack("<I", 0)  # flags
    return bytes(buf)


class TestAuditExportPck(unittest.TestCase):
    """Verify PCK auditing behavior and export/addon parity."""

    def test_pck_audit_rejects_antigravity_mcp_and_allows_sunshine_clouds(self) -> None:
        pck_bytes = _build_synthetic_pck_v2(
            [
                "res://project.godot",
                "res://addons/SunshineClouds2/plugin.cfg",
                "res://addons/godot_antigravity_mcp/runtime/runtime_bridge.gd",
            ]
        )
        with tempfile.TemporaryDirectory() as tmp:
            pck_path = pathlib.Path(tmp) / "BellaSDK.pck"
            pck_path.write_bytes(pck_bytes)
            entries = auditor.read_pck_entries(pck_path)

        violations = auditor.find_forbidden_entries(entries)
        self.assertEqual(
            violations,
            ["addons/godot_antigravity_mcp/runtime/runtime_bridge.gd"],
        )

    def test_pck_audit_passes_clean_release_archive(self) -> None:
        pck_bytes = _build_synthetic_pck_v2(
            [
                "res://project.godot",
                "res://core/singletons/optional_addon_bootstrap.gd",
                "res://addons/SunshineClouds2/plugin.cfg",
            ]
        )
        with tempfile.TemporaryDirectory() as tmp:
            pck_path = pathlib.Path(tmp) / "BellaSDK.pck"
            pck_path.write_bytes(pck_bytes)
            self.assertEqual(auditor.main([str(pck_path)]), 0)

    def test_repo_export_presets_and_addons_match_audit_config(self) -> None:
        presets_path = REPO_ROOT / "export_presets.cfg"
        presets = parse_export_presets(presets_path.read_text(encoding="utf-8"))
        self.assertIn("Windows Desktop", presets)
        self.assertIn("Linux", presets)

        self.assertEqual(auditor.ALLOWED_RUNTIME_ADDONS, ("addons/SunshineClouds2/",))
        self.assertIn("addons/godot_antigravity_mcp/", auditor.FORBIDDEN_PREFIXES)

        tracked_addons = discover_tracked_addon_prefixes(REPO_ROOT)
        errors = find_parity_errors(
            presets=presets,
            tracked_addons=tracked_addons,
            forbidden_prefixes=auditor.FORBIDDEN_PREFIXES,
            allowed_runtime_addons=auditor.ALLOWED_RUNTIME_ADDONS,
        )
        self.assertEqual(errors, [], "\n".join(errors))

    def test_parity_check_fails_when_new_addon_is_uncovered(self) -> None:
        presets = {
            "Linux": auditor.FORBIDDEN_PREFIXES,
            "Windows Desktop": auditor.FORBIDDEN_PREFIXES,
        }
        tracked_addons = discover_tracked_addon_prefixes(REPO_ROOT) | {
            "addons/new_editor_tool/"
        }
        errors = find_parity_errors(
            presets=presets,
            tracked_addons=tracked_addons,
            forbidden_prefixes=auditor.FORBIDDEN_PREFIXES,
            allowed_runtime_addons=auditor.ALLOWED_RUNTIME_ADDONS,
        )
        self.assertTrue(
            any("addons/new_editor_tool/" in err for err in errors),
            f"Expected uncovered addon error, got: {errors}",
        )

    def test_parity_check_fails_when_preset_drifts_from_forbidden_prefixes(self) -> None:
        drifted = tuple(
            p for p in auditor.FORBIDDEN_PREFIXES if p != "addons/godot_antigravity_mcp/"
        )
        presets = {
            "Linux": drifted,
            "Windows Desktop": auditor.FORBIDDEN_PREFIXES,
        }
        tracked_addons = discover_tracked_addon_prefixes(REPO_ROOT)
        errors = find_parity_errors(
            presets=presets,
            tracked_addons=tracked_addons,
            forbidden_prefixes=auditor.FORBIDDEN_PREFIXES,
            allowed_runtime_addons=auditor.ALLOWED_RUNTIME_ADDONS,
        )
        self.assertTrue(
            any("Linux" in err and "addons/godot_antigravity_mcp/" in err for err in errors),
            f"Expected Linux preset drift error, got: {errors}",
        )

    def test_parity_check_fails_when_removed_addon_remains_in_forbidden_prefixes(self) -> None:
        stale_forbidden = auditor.FORBIDDEN_PREFIXES + ("addons/hammerforge/",)
        presets = {
            "Linux": stale_forbidden,
            "Windows Desktop": stale_forbidden,
        }
        tracked_addons = discover_tracked_addon_prefixes(REPO_ROOT)
        errors = find_parity_errors(
            presets=presets,
            tracked_addons=tracked_addons,
            forbidden_prefixes=stale_forbidden,
            allowed_runtime_addons=auditor.ALLOWED_RUNTIME_ADDONS,
        )
        self.assertTrue(
            any("addons/hammerforge/" in err for err in errors),
            f"Expected stale addon error, got: {errors}",
        )


if __name__ == "__main__":
    unittest.main()
