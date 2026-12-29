"""Unit tests for tools/scripts/gdscript_check_utils.py."""

from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

SCRIPTS_DIR = Path(__file__).resolve().parents[1]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import gdscript_check_utils as utils  # noqa: E402


class TestMaskStringsAndComments(unittest.TestCase):
    """Verify GDScript string and comment masking preserves offsets and handles raw/escaped quotes."""

    def test_masks_comments_and_quoted_strings_preserving_offsets_and_newlines(self) -> None:
        source = (
            'var a := "Image.create(1, 1)" # Image.create(2, 2)\n'
            "var b := 'escaped \\'quote\\' Image.create(3, 3)'\n"
            "var c := Image.create(4, 4)\n"
        )
        masked = utils.mask_strings_and_comments(source)

        self.assertEqual(len(masked), len(source))
        self.assertEqual(masked.count("\n"), source.count("\n"))
        self.assertEqual(masked.count("Image.create"), 1)
        self.assertIn("var c := Image.create(4, 4)", masked)

    def test_handles_raw_strings_with_trailing_backslashes(self) -> None:
        source = (
            'var path := r"C:\\dir\\"\n'
            "var single := r'C:\\other\\'\n"
            'var triple := r"""raw \\"""\n'
            "var triple_s := r'''raw_s \\'''\n"
            "var real := target_call()\n"
        )
        masked = utils.mask_strings_and_comments(source)

        self.assertEqual(len(masked), len(source))
        self.assertEqual(masked.count("\n"), source.count("\n"))
        self.assertNotIn("C:", masked)
        self.assertNotIn("raw", masked)
        self.assertIn("var real := target_call()", masked)

    def test_handles_escaped_quotes_inside_triple_quoted_strings(self) -> None:
        source = (
            'var doc := """line1\n'
            'still inside \\""" Image.create(1, 1)\n'
            '"""\n'
            "var after := Image.create(2, 2)\n"
        )
        masked = utils.mask_strings_and_comments(source)

        self.assertEqual(len(masked), len(source))
        self.assertEqual(masked.count("\n"), source.count("\n"))
        self.assertEqual(masked.count("Image.create"), 1)
        self.assertIn("var after := Image.create(2, 2)", masked)


class TestIsExcluded(unittest.TestCase):
    """Verify directory, addons boundary, relative path, and suffix exclusion policies."""

    def test_excludes_configured_dirs_and_suffixes_case_insensitively(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self.assertTrue(
                utils.is_excluded(
                    root / ".godot" / "cache.gd",
                    root,
                    excluded_dirs=frozenset({".godot", ".git"}),
                )
            )
            self.assertTrue(
                utils.is_excluded(
                    root / "assets" / "ICON.PNG",
                    root,
                    excluded_suffixes=frozenset({".png"}),
                )
            )
            self.assertFalse(
                utils.is_excluded(
                    root / "core" / "player.gd",
                    root,
                    excluded_dirs=frozenset({".godot", ".git"}),
                    excluded_suffixes=frozenset({".png"}),
                )
            )

    def test_addons_boundary_checks(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            allowlist = frozenset({"molotok", "ci_tools"})

            # Bare addons directory and direct children of addons/ are excluded.
            self.assertTrue(
                utils.is_excluded(root / "addons", root, first_party_addons=allowlist)
            )
            self.assertTrue(
                utils.is_excluded(root / "addons" / "loose.gd", root, first_party_addons=allowlist)
            )
            self.assertTrue(
                utils.is_excluded(root / "addons" / "molotok", root, first_party_addons=allowlist)
            )

            # Files inside allowlisted first-party addons are included.
            self.assertFalse(
                utils.is_excluded(
                    root / "addons" / "molotok" / "plugin.gd",
                    root,
                    first_party_addons=allowlist,
                )
            )
            self.assertFalse(
                utils.is_excluded(
                    root / "addons" / "ci_tools" / "sub" / "runner.gd",
                    root,
                    first_party_addons=allowlist,
                )
            )

            # Files inside third-party addons are excluded.
            self.assertTrue(
                utils.is_excluded(
                    root / "addons" / "gut" / "gut.gd",
                    root,
                    first_party_addons=allowlist,
                )
            )

    def test_excluded_rel_paths_and_outside_repo_fallback(self) -> None:
        with tempfile.TemporaryDirectory() as tmp1, tempfile.TemporaryDirectory() as tmp2:
            root = Path(tmp1)
            outside = Path(tmp2) / ".git" / "hook.gd"

            self.assertTrue(
                utils.is_excluded(
                    root / "core" / "singletons" / "system_locator.gd",
                    root,
                    excluded_rel_paths=frozenset({"core/singletons/system_locator.gd"}),
                )
            )
            self.assertTrue(
                utils.is_excluded(
                    outside,
                    root,
                    excluded_dirs=frozenset({".git"}),
                )
            )


class TestCollectGdFiles(unittest.TestCase):
    """Verify .gd file discovery, sorting, deduplication, and exclusion filtering."""

    def test_collects_sorted_unique_gd_files_respecting_filters(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            files = (
                "core/a.gd",
                "core/b.txt",
                "addons/molotok/tool.gd",
                "addons/third_party/skip.gd",
                "addons/loose.gd",
                "test/unit/t.gd",
                "core/skip_me.gd",
            )
            for rel in files:
                target = root / rel
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text("extends Node\n", encoding="utf-8")

            collected = utils.collect_gd_files(
                [],
                root,
                excluded_dirs=frozenset({"test", ".godot", ".git"}),
                first_party_addons=frozenset({"molotok"}),
                excluded_rel_paths=frozenset({"core/skip_me.gd"}),
            )
            rel_collected = [p.relative_to(root).as_posix() for p in collected]
            self.assertEqual(rel_collected, ["addons/molotok/tool.gd", "core/a.gd"])

            # Explicit file list ignores non-.gd files, deduplicates, and still enforces exclusions.
            explicit = utils.collect_gd_files(
                [
                    root / "core" / "a.gd",
                    root / "core" / "a.gd",
                    root / "core" / "b.txt",
                    root / "addons" / "third_party" / "skip.gd",
                ],
                root,
                excluded_dirs=frozenset({"test"}),
                first_party_addons=frozenset({"molotok"}),
            )
            self.assertEqual([p.relative_to(root).as_posix() for p in explicit], ["core/a.gd"])


class TestUidAndTscnHelpers(unittest.TestCase):
    """Verify UID map indexing and .tscn root script resolution."""

    def test_build_uid_map_indexes_sidecars_and_tscn_headers_and_guards_oserror(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "core").mkdir()
            (root / "addons" / "skip").mkdir(parents=True)

            gd_path = root / "core" / "events.gd"
            gd_path.write_text("extends Node\n", encoding="utf-8")
            (root / "core" / "events.gd.uid").write_text("uid://events123\n", encoding="utf-8")
            (root / "core" / "invalid.gd.uid").write_text("not_a_uid\n", encoding="utf-8")

            tscn_path = root / "core" / "hud.tscn"
            tscn_path.write_text(
                '[gd_scene load_steps=2 format=3 uid="uid://hud456"]\n',
                encoding="utf-8",
            )

            # Excluded directory entries must not be indexed.
            (root / "addons" / "skip" / "ignored.gd.uid").write_text(
                "uid://ignored999\n",
                encoding="utf-8",
            )

            uid_map = utils.build_uid_map(root, excluded_dirs=frozenset({"addons"}))
            self.assertEqual(uid_map["uid://events123"], gd_path)
            self.assertEqual(uid_map["uid://hud456"], tscn_path)
            self.assertNotIn("uid://ignored999", uid_map)
            self.assertEqual(len(uid_map), 2)

            # OSError during read_text / open is skipped cleanly.
            with (
                mock.patch.object(Path, "read_text", side_effect=OSError("unreadable")),
                mock.patch.object(Path, "open", side_effect=OSError("unreadable")),
            ):
                self.assertEqual(utils.build_uid_map(root), {})

    def test_resolve_tscn_root_script_via_res_path_and_uid_fallback(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "core").mkdir()

            script_a = root / "core" / "a.gd"
            script_a.write_text("extends Node\n", encoding="utf-8")
            script_b = root / "core" / "b.gd"
            script_b.write_text("extends Node\n", encoding="utf-8")

            # Direct res:// path resolution
            tscn_res = root / "core" / "scene_a.tscn"
            tscn_res.write_text(
                '[gd_scene load_steps=2 format=3]\n\n'
                '[ext_resource type="Script" path="res://core/a.gd" id="1_abc"]\n\n'
                '[node name="Root" type="Node"]\n'
                'script = ExtResource("1_abc")\n',
                encoding="utf-8",
            )
            self.assertEqual(utils.resolve_tscn_root_script(tscn_res, root), script_a)

            # Fallback to uid_map when res:// path does not exist on disk
            tscn_uid = root / "core" / "scene_b.tscn"
            tscn_uid.write_text(
                '[gd_scene load_steps=2 format=3]\n\n'
                '[ext_resource type="Script" uid="uid://script_b" path="res://core/moved.gd" id="2_xyz"]\n\n'
                '[node name="Root" type="Node"]\n'
                'script = ExtResource("2_xyz")\n',
                encoding="utf-8",
            )
            self.assertIsNone(utils.resolve_tscn_root_script(tscn_uid, root, uid_map={}))
            self.assertEqual(
                utils.resolve_tscn_root_script(tscn_uid, root, uid_map={"uid://script_b": script_b}),
                script_b,
            )

            # Missing file and OSError return None
            self.assertIsNone(utils.resolve_tscn_root_script(root / "missing.tscn", root))
            with mock.patch.object(Path, "read_text", side_effect=OSError("boom")):
                self.assertIsNone(utils.resolve_tscn_root_script(tscn_res, root))


if __name__ == "__main__":
    unittest.main()
