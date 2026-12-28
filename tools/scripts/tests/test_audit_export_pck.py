"""Unit tests for tools/scripts/audit_export_pck.py."""

from __future__ import annotations

import contextlib
import hashlib
import io
import pathlib
import struct
import sys
import tempfile
import unittest

SCRIPTS_DIR = pathlib.Path(__file__).resolve().parents[1]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import audit_export_pck as auditor  # noqa: E402


def _build_pck_v2(files: dict[str, bytes]) -> bytes:
    """Build a minimal valid Godot 4 PCK v2 archive in memory."""
    encoded_entries: list[tuple[bytes, bytes]] = []
    for path, payload in files.items():
        path_bytes = path.encode("utf-8")
        # Pad path to 4-byte boundary as Godot PCK directory tables do.
        pad = (-len(path_bytes)) % 4
        padded_path = path_bytes + (b"\x00" * pad)
        encoded_entries.append((padded_path, payload))

    # Header: magic (4) + 4*uint32 (16) + flags (4) + file_base (8) + 16*uint32 reserved (64) = 96 bytes
    dir_size = 4  # file_count
    for padded_path, _payload in encoded_entries:
        dir_size += 4 + len(padded_path) + 8 + 8 + 16 + 4

    file_base = 96 + dir_size
    header = (
        b"GDPC"
        + struct.pack("<4I", 2, 4, 8, 0)
        + struct.pack("<I", 0)
        + struct.pack("<Q", file_base)
        + (b"\x00" * 64)
    )

    dir_parts = [struct.pack("<I", len(encoded_entries))]
    payload_parts: list[bytes] = []
    rel_ofs = 0
    for padded_path, payload in encoded_entries:
        md5 = hashlib.md5(payload).digest()
        dir_parts.append(struct.pack("<I", len(padded_path)))
        dir_parts.append(padded_path)
        dir_parts.append(struct.pack("<QQ", rel_ofs, len(payload)))
        dir_parts.append(md5)
        dir_parts.append(struct.pack("<I", 0))
        payload_parts.append(payload)
        rel_ofs += len(payload)

    return header + b"".join(dir_parts) + b"".join(payload_parts)


def _base_runtime_files(
    *,
    compiled: bool = False,
    include_uids: bool = False,
    include_remaps: bool = False,
) -> dict[str, bytes]:
    """Return a valid dictionary of the 7 required addon runtime scripts."""
    files: dict[str, bytes] = {}
    for script_path in auditor.REQUIRED_ADDON_RUNTIME_SCRIPTS:
        packed_path = f"{script_path[:-3]}.gdc" if compiled else script_path
        files[packed_path] = b"# runtime script\n"
        if include_uids:
            files[f"{script_path}.uid"] = b"uid://dummy\n"
        if include_remaps:
            files[f"{script_path}.remap"] = (
                f'[remap]\n\npath="res://{packed_path}"\n'.encode("utf-8")
            )
    return files


class TestAuditExportPck(unittest.TestCase):
    """Verify forbidden paths, required runtime scripts, strict addon checks, and dependencies."""

    def _run_main(self, argv: list[str]) -> int:
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            return auditor.main(argv)

    def test_valid_pck_with_source_runtime_scripts_passes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            pck_path = pathlib.Path(tmp) / "BellaSDK.pck"
            files = _base_runtime_files(compiled=False, include_uids=True)
            files["levels/sdk_starter.tscn"] = (
                '[gd_scene format=3]\n'
                '[ext_resource type="Script" path="res://addons/molotok/molotok_brush.gd" id="1"]\n'
                '[ext_resource type="Script" path="res://addons/detour_event_sequencer/event_sequence_trigger.gd" id="2"]\n'
            ).encode("utf-8")
            pck_path.write_bytes(_build_pck_v2(files))

            self.assertEqual(self._run_main([str(pck_path)]), 0)

    def test_valid_pck_with_compiled_gdc_runtime_scripts_passes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            pck_path = pathlib.Path(tmp) / "BellaSDK.pck"
            files = _base_runtime_files(compiled=True, include_uids=False, include_remaps=True)
            files["levels/sdk_starter.tscn"] = (
                '[gd_scene format=3]\n'
                '[ext_resource type="Script" path="res://addons/molotok/molotok_brush.gd" id="1"]\n'
                '[ext_resource type="Script" path="res://addons/detour_event_sequencer/event_step.gd" id="2"]\n'
            ).encode("utf-8")
            pck_path.write_bytes(_build_pck_v2(files))

            self.assertEqual(self._run_main([str(pck_path)]), 0)

    def test_editor_folder_scripts_and_icons_are_blocked(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            for leaked in (
                "addons/molotok/editor/plugin.gd",
                "addons/molotok/editor/molotok_dock.gdc",
                "addons/molotok/editor/icons/select.svg.import",
                "addons/detour_event_sequencer/editor/plugin.gd",
                "addons/detour_event_sequencer/editor/event_sequencer_dock.gdc",
            ):
                pck_path = pathlib.Path(tmp) / "BellaSDK.pck"
                files = _base_runtime_files(compiled=True, include_remaps=True)
                files[leaked] = b"leaked"
                pck_path.write_bytes(_build_pck_v2(files))

                self.assertEqual(
                    self._run_main([str(pck_path)]),
                    1,
                    f"Expected failure when '{leaked}' leaks into PCK.",
                )

    def test_addon_metadata_files_are_blocked(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            for metadata in (
                "addons/molotok/plugin.cfg",
                "addons/molotok/README.md",
                "addons/detour_event_sequencer/plugin.cfg",
                "addons/detour_event_sequencer/README.md",
            ):
                pck_path = pathlib.Path(tmp) / "BellaSDK.pck"
                files = _base_runtime_files(compiled=True, include_remaps=True)
                files[metadata] = b"metadata"
                pck_path.write_bytes(_build_pck_v2(files))

                self.assertEqual(
                    self._run_main([str(pck_path)]),
                    1,
                    f"Expected failure when metadata file '{metadata}' leaks into PCK.",
                )

    def test_unexpected_file_under_runtime_addon_is_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            pck_path = pathlib.Path(tmp) / "BellaSDK.pck"
            files = _base_runtime_files(compiled=True, include_remaps=True)
            files["addons/molotok/unlisted_helper.gd"] = b"extends RefCounted\n"
            files["addons/molotok/unlisted_helper.gd.remap"] = (
                b'[remap]\n\npath="res://addons/molotok/unlisted_helper.gdc"\n'
            )
            pck_path.write_bytes(_build_pck_v2(files))

            self.assertEqual(self._run_main([str(pck_path)]), 1)
            entries = auditor.read_pck_entries(pck_path)
            self.assertEqual(
                auditor.find_unexpected_addon_entries(entries),
                [
                    "addons/molotok/unlisted_helper.gd",
                    "addons/molotok/unlisted_helper.gd.remap",
                ],
            )

    def test_missing_required_runtime_script_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            for missing_script in auditor.REQUIRED_ADDON_RUNTIME_SCRIPTS:
                pck_path = pathlib.Path(tmp) / "BellaSDK.pck"
                files = _base_runtime_files(compiled=False)
                del files[missing_script]
                pck_path.write_bytes(_build_pck_v2(files))

                self.assertEqual(
                    self._run_main([str(pck_path)]),
                    1,
                    f"Expected failure when '{missing_script}' is missing.",
                )
                entries = auditor.read_pck_entries(pck_path)
                self.assertEqual(
                    auditor.find_missing_runtime_scripts(entries),
                    [missing_script],
                )

    def test_standalone_pck_fails_on_missing_scene_dependency(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            pck_path = pathlib.Path(tmp) / "BellaSDK.pck"
            files = _base_runtime_files(compiled=True, include_remaps=True)
            files["levels/custom_map.tscn"] = (
                '[gd_scene format=3]\n'
                '[ext_resource type="Script" path="res://addons/molotok/molotok_brush.gd" id="1"]\n'
                '[ext_resource type="Script" path="res://core/missing_script.gd" id="2"]\n'
            ).encode("utf-8")
            pck_path.write_bytes(_build_pck_v2(files))

            self.assertEqual(self._run_main([str(pck_path)]), 1)
            data, records = auditor.read_pck_entry_records(pck_path)
            missing = auditor.find_missing_pck_dependencies(records, data)
            self.assertEqual(
                missing,
                [
                    auditor.MissingDependency(
                        source="levels/custom_map.tscn",
                        target="core/missing_script.gd",
                    )
                ],
            )

    def test_project_root_mode_resolves_remapped_scenes_and_catches_missing_resources(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp) / "project"
            (root / "levels").mkdir(parents=True)
            (root / "prefabs" / "materials").mkdir(parents=True)
            (root / "ui").mkdir(parents=True)

            # Create an exported scene that references a runtime script, a packed material,
            # and a stripped material that exists on disk.
            (root / "prefabs" / "materials" / "packed.tres").write_text(
                "[gd_resource format=3]\n", encoding="utf-8"
            )
            (root / "prefabs" / "materials" / "stripped.tres").write_text(
                "[gd_resource format=3]\n", encoding="utf-8"
            )
            (root / "levels" / "sdk_starter.tscn").write_text(
                '[gd_scene format=3]\n'
                '[ext_resource type="Script" path="res://addons/molotok/molotok_brush.gd" id="1"]\n'
                '[ext_resource type="Material" path="res://prefabs/materials/packed.tres" id="2"]\n'
                '[ext_resource type="Material" path="res://prefabs/materials/stripped.tres" id="3"]\n',
                encoding="utf-8",
            )
            # Also include an allowlisted dev-only scene reference to confirm it does not fail.
            (root / "ui" / "dev_arrow.tscn").write_text(
                '[gd_scene format=3]\n'
                '[ext_resource type="Script" path="res://tools/dev_hologram_tool.gd" id="1"]\n',
                encoding="utf-8",
            )

            pck_path = pathlib.Path(tmp) / "BellaSDK.pck"
            files = _base_runtime_files(compiled=True, include_remaps=True)
            # Simulate Godot 4 binary conversion (.remap) for scenes/resources.
            files["levels/sdk_starter.tscn.remap"] = b'path="res://.godot/exported/sdk_starter.scn"\n'
            files["prefabs/materials/packed.tres.remap"] = b'path="res://.godot/exported/packed.res"\n'
            files["ui/dev_arrow.tscn.remap"] = b'path="res://.godot/exported/dev_arrow.scn"\n'
            pck_path.write_bytes(_build_pck_v2(files))

            self.assertEqual(self._run_main([str(pck_path), "--project-root", str(root)]), 1)
            data, records = auditor.read_pck_entry_records(pck_path)
            missing = auditor.find_missing_pck_dependencies(records, data, project_root=root)
            self.assertEqual(
                missing,
                [
                    auditor.MissingDependency(
                        source="levels/sdk_starter.tscn",
                        target="prefabs/materials/stripped.tres",
                    )
                ],
            )

            # Adding the stripped material makes the audit pass.
            files["prefabs/materials/stripped.tres.remap"] = (
                b'path="res://.godot/exported/stripped.res"\n'
            )
            pck_path.write_bytes(_build_pck_v2(files))
            self.assertEqual(self._run_main([str(pck_path), "--project-root", str(root)]), 0)


if __name__ == "__main__":
    unittest.main()
