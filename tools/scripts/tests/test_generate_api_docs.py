"""Unit and integration tests for tools/scripts/generate_api_docs.py."""

from __future__ import annotations

from pathlib import Path
import re
import sys
import tempfile
import unittest

SCRIPTS_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = Path(__file__).resolve().parents[3]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import generate_api_docs as gen  # noqa: E402


class TestAutoloadResolution(unittest.TestCase):
    """Verify [autoload] parsing across res://, uid:// sidecars, and .tscn scenes."""

    def test_resolves_res_uid_and_tscn_autoloads(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "core").mkdir(parents=True)
            (root / "core" / "audio").mkdir(parents=True)

            # 1. Direct res:// script
            (root / "core" / "global.gd").write_text(
                "#class_name Global\nextends Node\n## Global state manager.\n\nvar tick: int = 0\n",
                encoding="utf-8",
            )

            # 2. uid:// via .gd.uid sidecar
            (root / "core" / "events.gd").write_text(
                "## Global event bus.\nextends Node\nsignal pinged(id: int)\n",
                encoding="utf-8",
            )
            (root / "core" / "events.gd.uid").write_text("uid://events123\n", encoding="utf-8")

            # 3. uid:// pointing to .tscn whose root node attaches a .gd via ExtResource
            (root / "core" / "audio" / "sonar_manager.gd").write_text(
                "## Spatial sonar accessibility manager.\nextends Node\nfunc trigger() -> void:\n\tpass\n",
                encoding="utf-8",
            )
            (root / "core" / "audio" / "sonar_manager.tscn").write_text(
                '[gd_scene format=3 uid="uid://sonar999"]\n\n'
                '[ext_resource type="Script" uid="uid://script999" '
                'path="res://core/audio/sonar_manager.gd" id="1_abc"]\n\n'
                '[node name="SonarManager" type="Node"]\n'
                'script = ExtResource("1_abc")\n',
                encoding="utf-8",
            )

            # 4. Autoload script that also declares a different class_name
            (root / "core" / "bootstrap.gd").write_text(
                "## Optional addon bootstrapper.\nclass_name OptionalAddonBootstrapper\nextends Node\n",
                encoding="utf-8",
            )

            (root / "project.godot").write_text(
                "[application]\nconfig/name=\"Test\"\n\n"
                "[autoload]\n"
                'Global="*res://core/global.gd"\n'
                'Events="*uid://events123"\n'
                'SonarManager="*uid://sonar999"\n'
                'OptionalAddonBootstrap="*res://core/bootstrap.gd"\n',
                encoding="utf-8",
            )

            class_docs, symbol_table, _ = gen.discover_and_parse(root)
            by_name = {c.name: c for c in class_docs}

            self.assertEqual(
                set(by_name.keys()),
                {"Global", "Events", "SonarManager", "OptionalAddonBootstrap"},
            )
            self.assertTrue(all(c.is_autoload for c in class_docs))
            self.assertEqual(by_name["Global"].class_doc, ["Global state manager."])
            self.assertEqual(by_name["Events"].script_rel_path, "core/events.gd")
            self.assertEqual(by_name["SonarManager"].script_rel_path, "core/audio/sonar_manager.gd")
            self.assertEqual(
                by_name["SonarManager"].autoload_scene_rel_path,
                "core/audio/sonar_manager.tscn",
            )
            # Class name alias resolves to the autoload's page without duplicating pages
            self.assertEqual(
                symbol_table["OptionalAddonBootstrapper"],
                "OptionalAddonBootstrap.md",
            )


class TestScopeAwareParsing(unittest.TestCase):
    """Verify indentation-aware parsing ignores local vars and inner classes."""

    def test_ignores_indented_local_vars_and_inner_classes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "core").mkdir()
            script = root / "core" / "health_component.gd"
            script.write_text(
                "## Manages entity hit points.\n"
                "class_name HealthComponent\n"
                "extends Node\n\n"
                "## Health state enum.\n"
                "enum State {\n"
                "\tALIVE,\n"
                "\tDEAD,\n"
                "}\n\n"
                "## Default max health.\n"
                "const DEFAULT_MAX: int = 100\n\n"
                "## Emitted when health changes.\n"
                "signal health_changed(current: int)\n\n"
                "## Maximum health capacity.\n"
                "@export_range(1, 1000)\n"
                "@export var max_health: int = 100\n\n"
                "## Current hit points.\n"
                "var current_health: int = 100:\n"
                "\tget:\n"
                "\t\tvar getter_local: int = current_health\n"
                "\t\treturn getter_local\n\n"
                "class InnerHelper:\n"
                "\tvar inner_var: float = 1.0\n"
                "\tfunc inner_method() -> void:\n"
                "\t\tvar deeply_nested: String = 'nope'\n\n"
                "## Applies damage to the entity.\n"
                "func take_damage(\n"
                "\tamount: int,\n"
                "\tsource: Node = null,\n"
                ") -> void:\n"
                "\tvar clamped: int = maxi(0, amount)\n"
                "\tvar remaining: int = current_health - clamped\n"
                "\tcurrent_health = remaining\n\n"
                "## Static utility.\n"
                "static func clamp_hp(val: int) -> int:\n"
                "\tvar local_res: int = maxi(0, val)\n"
                "\treturn local_res\n\n"
                "func _undocumented_private() -> void:\n"
                "\tvar private_local: bool = true\n",
                encoding="utf-8",
            )

            parsed = gen.parse_gdscript_file(script, root)
            self.assertIsNotNone(parsed)
            assert parsed is not None

            prop_names = [p.name for p in parsed.properties]
            self.assertEqual(prop_names, ["max_health", "current_health"])
            self.assertEqual(parsed.properties[0].doc, ["Maximum health capacity."])

            self.assertEqual([e.name for e in parsed.enums], ["State"])
            self.assertIn("ALIVE, DEAD", parsed.enums[0].values)

            self.assertEqual([c.name for c in parsed.constants], ["DEFAULT_MAX"])
            self.assertEqual([s.signature for s in parsed.signals], ["health_changed(current: int)"])

            method_sigs = [(m.is_static, m.signature) for m in parsed.methods]
            self.assertEqual(
                method_sigs,
                [
                    (False, "take_damage(amount: int, source: Node = null) -> void"),
                    (True, "clamp_hp(val: int) -> int"),
                ],
            )


class TestFilteringAndLinkResolution(unittest.TestCase):
    """Verify test/ exclusion, addon allowlist, and two-pass link resolution."""

    def test_excludes_tests_and_third_party_addons_and_resolves_links(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for rel in [
                "core",
                "triggers",
                "test/unit",
                "addons/molotok",
                "addons/detour_event_sequencer",
                "addons/hammerforge",
                "addons/gut",
            ]:
                (root / rel).mkdir(parents=True)

            (root / "project.godot").write_text(
                '[autoload]\nEvents="*res://core/events.gd"\n',
                encoding="utf-8",
            )
            (root / "core" / "events.gd").write_text(
                "## Event bus.\nextends Node\n",
                encoding="utf-8",
            )
            (root / "triggers" / "editor_volume.gd").write_text(
                "## Base volume.\nclass_name EditorVolumeArea3D\nextends Area3D\n",
                encoding="utf-8",
            )
            (root / "core" / "health_modifier.gd").write_text(
                "## Modifies [HealthComponent] via [Events], [Node3D], and [UnknownLocalType].\n"
                "class_name HealthModifier\n"
                "extends EditorVolumeArea3D\n\n"
                "var target: HealthComponent = null\n"
                "var targets: Array[HealthComponent] = []\n"
                "var local_enum: LocalOnlyEnum = 0\n"
                "var body: Node3D = null\n",
                encoding="utf-8",
            )
            (root / "core" / "health_component.gd").write_text(
                "## Health component.\nclass_name HealthComponent\nextends Node\n",
                encoding="utf-8",
            )
            (root / "test" / "unit" / "test_health.gd").write_text(
                "class_name TestHealthUnit\nextends Node\n",
                encoding="utf-8",
            )
            (root / "addons" / "molotok" / "molotok_base.gd").write_text(
                "## Base tool.\nclass_name MolotokBaseTool\nextends RefCounted\n",
                encoding="utf-8",
            )
            (root / "addons" / "molotok" / "molotok_sub.gd").write_text(
                '## Child tool.\nclass_name MolotokSubTool\nextends "molotok_base.gd"\n',
                encoding="utf-8",
            )
            (root / "addons" / "molotok" / "brush.gd").write_text(
                "## Molotok brush.\nclass_name MolotokBrush\nextends Node3D\n",
                encoding="utf-8",
            )
            (root / "addons" / "molotok" / "sub_brush.gd").write_text(
                '## Child brush.\nclass_name MolotokSubBrush\nextends "brush.gd"\n',
                encoding="utf-8",
            )
            (root / "addons" / "detour_event_sequencer" / "step.gd").write_text(
                "## Sequence step.\nclass_name EventStep\nextends Resource\n",
                encoding="utf-8",
            )
            (root / "addons" / "molotok" / "editor_tool.gd").write_text(
                "## Base tool.\nclass_name MolotokEditorTool\nextends RefCounted\n",
                encoding="utf-8",
            )
            (root / "addons" / "molotok" / "sub_tool.gd").write_text(
                '## Child tool.\nclass_name MolotokSubTool\nextends "editor_tool.gd"\n',
                encoding="utf-8",
            )
            (root / "addons" / "hammerforge" / "hf_editor_tool.gd").write_text(
                "## Retired tool.\nclass_name HFEditorTool\nextends RefCounted\n",
                encoding="utf-8",
            )
            (root / "addons" / "gut" / "gut_test.gd").write_text(
                "class_name GutTest\nextends Node\n",
                encoding="utf-8",
            )

            # Create a dummy preview PNG to verify preview image detection
            previews_dir = root / "docs_md" / "images" / "previews"
            previews_dir.mkdir(parents=True)
            (previews_dir / "HealthModifier.png").write_bytes(b"\x89PNG\r\n\x1a\n")

            class_docs, symbol_table = gen.generate_docs(root)
            names = {c.name for c in class_docs}

            # test/, retired addons/hammerforge/, and third-party addons/gut/ must be excluded
            self.assertNotIn("TestHealthUnit", names)
            self.assertNotIn("GutTest", names)
            self.assertNotIn("HFEditorTool", names)
            # Allowlisted first-party addons and autoloads must be included
            self.assertTrue(
                {
                    "Events",
                    "MolotokBrush",
                    "MolotokSubBrush",
                    "EventStep",
                    "MolotokEditorTool",
                    "MolotokSubTool",
                }.issubset(names)
            )
            self.assertIn("HealthModifier", symbol_table)

            hm_md = (root / "docs_md" / "HealthModifier.md").read_text(encoding="utf-8")
            # Internal extends link
            self.assertIn("**Inherits:** [EditorVolumeArea3D](EditorVolumeArea3D.md)", hm_md)
            # Preview image relative to docs_dir
            self.assertIn("![HealthModifier Preview](images/previews/HealthModifier.png)", hm_md)
            # Internal BBCode links
            self.assertIn("[HealthComponent](HealthComponent.md)", hm_md)
            self.assertIn("[Events](Events.md)", hm_md)
            # Verified Godot type -> docs.godotengine.org
            self.assertIn(
                "[Node3D](https://docs.godotengine.org/en/stable/classes/class_node3d.html)",
                hm_md,
            )
            # Generic container with SDK inner type
            self.assertIn(
                "[Array](https://docs.godotengine.org/en/stable/classes/class_array.html)"
                "[[HealthComponent](HealthComponent.md)]",
                hm_md,
            )
            # Unknown types -> inline code, never docs.godotengine.org
            self.assertIn("`UnknownLocalType`", hm_md)
            self.assertIn("`LocalOnlyEnum`", hm_md)
            self.assertNotIn("class_unknownlocaltype.html", hm_md)
            self.assertNotIn("class_localonlyenum.html", hm_md)
            self.assertNotIn("class_healthcomponent.html", hm_md)
            self.assertNotIn("class_events.html", hm_md)

            # Quoted relative extends resolved to internal link
            sub_tool_md = (root / "docs_md" / "MolotokSubTool.md").read_text(encoding="utf-8")
            self.assertIn("**Inherits:** [MolotokEditorTool](MolotokEditorTool.md)", sub_tool_md)
            sub_brush_md = (root / "docs_md" / "MolotokSubBrush.md").read_text(encoding="utf-8")
            self.assertIn("**Inherits:** [MolotokBrush](MolotokBrush.md)", sub_brush_md)

            # Structured index.md & grouped mkdocs.yml
            index_md = (root / "docs_md" / "index.md").read_text(encoding="utf-8")
            self.assertIn("## Autoload Singletons", index_md)
            self.assertIn("## SDK Domains", index_md)
            self.assertIn("## First-Party Addons", index_md)

            mkdocs_yml = (root / "mkdocs.yml").read_text(encoding="utf-8")
            self.assertIn("  - Autoload Singletons:", mkdocs_yml)
            self.assertIn("  - Addons:", mkdocs_yml)
            self.assertIn("      - Molotok:", mkdocs_yml)
            self.assertNotIn("      - HammerForge:", mkdocs_yml)
            self.assertIn("      - DeTour Event Sequencer:", mkdocs_yml)
            self.assertNotIn("TestHealthUnit", mkdocs_yml)
            self.assertNotIn("GutTest", mkdocs_yml)
            self.assertNotIn("HFEditorTool", mkdocs_yml)


class TestGuideDiscoveryAndNavigation(unittest.TestCase):
    """Verify docs/guides/ discovery, copying, internal doc exclusion, and nav output."""

    def test_copies_curated_guides_and_excludes_internal_docs(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "core").mkdir(parents=True)
            (root / "docs" / "guides").mkdir(parents=True)

            (root / "project.godot").write_text(
                '[autoload]\nEvents="*res://core/events.gd"\n',
                encoding="utf-8",
            )
            (root / "core" / "events.gd").write_text(
                "## Global event bus.\nextends Node\n",
                encoding="utf-8",
            )
            # Curated guides under docs/guides/
            (root / "docs" / "guides" / "level_building_quickstart.md").write_text(
                "# Creator Level-Building Quickstart\n\n"
                "Build your first interactive level in BellaSDK.\n",
                encoding="utf-8",
            )
            (root / "docs" / "guides" / "molotok_shortcuts.md").write_text(
                "# Molotok's Shortcut Reference\n\n"
                "Complete list of all 23 default shortcuts.\n",
                encoding="utf-8",
            )
            # Internal roadmap in docs/ root must NOT be published in Guides
            (root / "docs" / "molotok_source2_roadmap.md").write_text(
                "# Internal Roadmap\n\nInternal engineering planning doc.\n",
                encoding="utf-8",
            )

            # Seed a preview image and a stale guide to ensure cleanup preserves images/
            previews_dir = root / "docs_md" / "images" / "previews"
            previews_dir.mkdir(parents=True)
            preview_file = previews_dir / "Events.png"
            preview_file.write_bytes(b"\x89PNG\r\n\x1a\n")
            stale_guide = root / "docs_md" / "guides" / "obsolete_guide.md"
            stale_guide.parent.mkdir(parents=True, exist_ok=True)
            stale_guide.write_text("# Old Guide\n", encoding="utf-8")

            guides = gen.discover_guides(root)
            self.assertEqual(
                [g.dest_rel_path for g in guides],
                [
                    "guides/level_building_quickstart.md",
                    "guides/molotok_shortcuts.md",
                ],
            )
            self.assertEqual(guides[0].title, "Creator Level-Building Quickstart")
            self.assertEqual(guides[0].summary, "Build your first interactive level in BellaSDK.")

            gen.generate_docs(root)

            # Guides copied, stale guide removed, preview image preserved
            self.assertTrue((root / "docs_md" / "guides" / "level_building_quickstart.md").is_file())
            self.assertTrue((root / "docs_md" / "guides" / "molotok_shortcuts.md").is_file())
            self.assertFalse(stale_guide.exists())
            self.assertTrue(preview_file.is_file())
            self.assertFalse((root / "docs_md" / "guides" / "molotok_source2_roadmap.md").exists())

            index_md = (root / "docs_md" / "index.md").read_text(encoding="utf-8")
            self.assertIn("## Creator Guides", index_md)
            self.assertIn(
                "[Creator Level-Building Quickstart](guides/level_building_quickstart.md)",
                index_md,
            )
            self.assertNotIn("molotok_source2_roadmap", index_md)

            mkdocs_yml = (root / "mkdocs.yml").read_text(encoding="utf-8")
            self.assertIn("  - Guides:", mkdocs_yml)
            self.assertIn(
                "      - 'Creator Level-Building Quickstart': guides/level_building_quickstart.md",
                mkdocs_yml,
            )
            self.assertIn(
                "      - 'Molotok''s Shortcut Reference': guides/molotok_shortcuts.md",
                mkdocs_yml,
            )
            self.assertNotIn("molotok_source2_roadmap", mkdocs_yml)


class TestStaticAssetsPluginsAndTheme(unittest.TestCase):
    """Verify static image copying, plugin overviews, curated root docs, and Material config."""

    def test_copies_doc_images_plugins_root_guides_and_material_theme(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "core").mkdir(parents=True)
            (root / "docs" / "images").mkdir(parents=True)
            (root / "docs" / "guides").mkdir(parents=True)
            (root / "addons" / "molotok").mkdir(parents=True)
            (root / "assets").mkdir(parents=True)

            (root / "project.godot").write_text(
                '[autoload]\nEvents="*res://core/events.gd"\n',
                encoding="utf-8",
            )
            (root / "core" / "events.gd").write_text(
                "## Global event bus.\nextends Node\n",
                encoding="utf-8",
            )
            (root / "addons" / "molotok" / "brush.gd").write_text(
                "## Editable B-Rep brush.\nclass_name MolotokBrush\nextends Node3D\n",
                encoding="utf-8",
            )
            (root / "addons" / "molotok" / "README.md").write_text(
                "# Molotok\n\n"
                "B-Rep brush editor for BellaSDK.\n\n"
                "![Overview](../../docs/images/molotok_editor_overview.webp)\n\n"
                "See [Quickstart](../../docs/guides/level_building_quickstart.md).\n",
                encoding="utf-8",
            )
            (root / "docs" / "guides" / "level_building_quickstart.md").write_text(
                "# Creator Level-Building Quickstart\n\nBuild your first level.\n",
                encoding="utf-8",
            )
            (root / "docs" / "DIRECTORY_STRUCTURE.md").write_text(
                "# BellaSDK Directory Structure\n\nLayout overview.\n\n"
                "See [Quickstart](guides/level_building_quickstart.md), "
                "[Tools](CREATOR_TOOLS_SETUP.md), and "
                "[Molotok](../addons/molotok/README.md).\n",
                encoding="utf-8",
            )
            (root / "docs" / "CREATOR_TOOLS_SETUP.md").write_text(
                "# BellaSDK Creator Tools Setup Guide\n\nSetup guide.\n",
                encoding="utf-8",
            )
            (root / "docs" / "molotok_source2_roadmap.md").write_text(
                "# Internal Roadmap\n\nDo not publish.\n",
                encoding="utf-8",
            )
            (root / "docs" / "images" / "molotok_editor_overview.webp").write_bytes(
                b"RIFF\x00\x00\x00\x00WEBPVP8 "
            )
            (root / "assets" / "Bella_SDK_Logo.svg").write_text("<svg></svg>\n", encoding="utf-8")
            (root / "assets" / "Bella_SDK_Logo.png").write_bytes(b"\x89PNG\r\n\x1a\n")

            # Seed CI preview PNG and stale plugin page
            previews_dir = root / "docs_md" / "images" / "previews"
            previews_dir.mkdir(parents=True)
            preview_file = previews_dir / "MolotokBrush.png"
            preview_file.write_bytes(b"\x89PNG\r\n\x1a\n")
            stale_plugin = root / "docs_md" / "plugins" / "stale.md"
            stale_plugin.parent.mkdir(parents=True, exist_ok=True)
            stale_plugin.write_text("# Old Plugin\n", encoding="utf-8")

            gen.generate_docs(root)

            # Static assets copied & CI previews preserved
            self.assertTrue((root / "docs_md" / "images" / "molotok_editor_overview.webp").is_file())
            self.assertTrue(preview_file.is_file())
            self.assertTrue((root / "docs_md" / "images" / "brand" / "Bella_SDK_Logo.svg").is_file())
            self.assertTrue((root / "docs_md" / "images" / "brand" / "Bella_SDK_Logo.png").is_file())
            self.assertTrue((root / "docs_md" / "stylesheets" / "extra.css").is_file())
            self.assertFalse(stale_plugin.exists())

            # Plugin overview links rewritten + API table appended
            molotok_md = (root / "docs_md" / "plugins" / "molotok.md").read_text(encoding="utf-8")
            self.assertIn("![Overview](../images/molotok_editor_overview.webp)", molotok_md)
            self.assertIn("[Quickstart](../guides/level_building_quickstart.md)", molotok_md)
            self.assertIn("## API Reference", molotok_md)
            self.assertIn("[MolotokBrush](../MolotokBrush.md)", molotok_md)

            # Curated root docs rewritten cleanly & internal roadmap excluded
            dir_md = (root / "docs_md" / "guides" / "DIRECTORY_STRUCTURE.md").read_text(
                encoding="utf-8"
            )
            self.assertIn("[Quickstart](level_building_quickstart.md)", dir_md)
            self.assertIn("[Tools](CREATOR_TOOLS_SETUP.md)", dir_md)
            self.assertIn("[Molotok](../plugins/molotok.md)", dir_md)
            self.assertTrue((root / "docs_md" / "guides" / "CREATOR_TOOLS_SETUP.md").is_file())
            self.assertFalse((root / "docs_md" / "guides" / "molotok_source2_roadmap.md").exists())

            # Index hero, cards, and plugin screenshot
            index_md = (root / "docs_md" / "index.md").read_text(encoding="utf-8")
            self.assertIn("images/brand/Bella_SDK_Logo.svg", index_md)
            self.assertIn('<div class="grid cards" markdown>', index_md)
            self.assertIn("images/molotok_editor_overview.webp", index_md)
            self.assertIn("[**Molotok**](plugins/molotok.md)", index_md)

            # Material theme config
            mkdocs_yml = (root / "mkdocs.yml").read_text(encoding="utf-8")
            for snippet in [
                "site_url: https://neo-dannydetour.github.io/BellaSDK/",
                "repo_url: https://github.com/Neo-DannyDeTour/BellaSDK",
                "logo: images/brand/Bella_SDK_Logo.svg",
                "favicon: images/brand/Bella_SDK_Logo.png",
                "palette:",
                "navigation.tabs",
                "content.code.copy",
                "markdown_extensions:",
                "stylesheets/extra.css",
                "- 'Overview': plugins/molotok.md",
            ]:
                self.assertIn(snippet, mkdocs_yml)


class TestRepositoryIntegration(unittest.TestCase):
    """Integration checks against the live BellaSDK repository."""

    def test_live_repo_autoloads_exclusions_and_links(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out_dir = Path(tmp) / "docs_md"
            mkdocs_file = Path(tmp) / "mkdocs.yml"
            class_docs, symbol_table = gen.generate_docs(
                REPO_ROOT,
                docs_dir=out_dir,
                mkdocs_path=mkdocs_file,
            )

            expected_autoloads = {a.name for a in gen.parse_autoloads(REPO_ROOT)}
            actual_autoloads = {c.name for c in class_docs if c.is_autoload}
            self.assertGreaterEqual(len(expected_autoloads), 29)
            self.assertEqual(expected_autoloads, actual_autoloads)

            # Zero test/ classes
            self.assertFalse(any(c.script_rel_path.startswith("test/") for c in class_docs))

            # All allowlisted first-party addons included
            addon_groups = {
                c.category.split(":", 1)[1]
                for c in class_docs
                if c.category.startswith("addon:")
            }
            self.assertEqual(addon_groups, set(gen.FIRST_PARTY_ADDON_ALLOWLIST))

            # Creator guides and plugin overviews published while internal roadmaps stay excluded
            self.assertTrue((out_dir / "guides" / "level_building_quickstart.md").is_file())
            self.assertTrue((out_dir / "guides" / "molotok_shortcuts.md").is_file())
            self.assertTrue((out_dir / "guides" / "DIRECTORY_STRUCTURE.md").is_file())
            self.assertTrue((out_dir / "guides" / "CREATOR_TOOLS_SETUP.md").is_file())
            self.assertTrue((out_dir / "plugins" / "molotok.md").is_file())
            self.assertTrue((out_dir / "plugins" / "detour_event_sequencer.md").is_file())
            mkdocs_yml = mkdocs_file.read_text(encoding="utf-8")
            self.assertIn("  - Guides:", mkdocs_yml)
            self.assertIn(
                "      - 'Creator Level-Building Quickstart': guides/level_building_quickstart.md",
                mkdocs_yml,
            )
            self.assertIn(
                "      - 'Molotok Shortcut Reference': guides/molotok_shortcuts.md",
                mkdocs_yml,
            )
            self.assertIn("          - 'Overview': plugins/molotok.md", mkdocs_yml)
            self.assertIn("          - 'Overview': plugins/detour_event_sequencer.md", mkdocs_yml)
            self.assertNotIn("molotok_source2_roadmap", mkdocs_yml)

            index_md = (out_dir / "index.md").read_text(encoding="utf-8")
            self.assertIn("## Creator Guides", index_md)
            self.assertIn("guides/level_building_quickstart.md", index_md)
            self.assertIn("guides/molotok_shortcuts.md", index_md)

            # Zero BellaSDK/autoload/addon symbols linked to docs.godotengine.org
            for md_file in out_dir.glob("*.md"):
                content = md_file.read_text(encoding="utf-8")
                for match in re.finditer(
                    r"\[([A-Za-z0-9_]+)\]\(https://docs\.godotengine\.org/[^)]+\)",
                    content,
                ):
                    self.assertNotIn(
                        match.group(1),
                        symbol_table,
                        f"SDK symbol {match.group(1)} linked to Godot docs in {md_file.name}",
                    )


if __name__ == "__main__":
    unittest.main()
