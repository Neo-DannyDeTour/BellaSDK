# BellaSDK Directory Structure & Domain Architecture

Defines the project layout of BellaSDK (**Godot 4.8** via `.godot-version` / Forward Plus / Jolt Physics).

- **Engine Version Parity**: `.godot-version` (`4.8-stable`) is the single source of truth for CI (`.github/actions/setup-godot-env/action.yml`) and local tooling. `project.godot` declares `config/features` `"4.8"` and `"Forward Plus"`, along with `3d/physics_engine="Jolt Physics"`. `.github/workflows/code-quality.yml` runs `tools/scripts/check_godot_version_sync.py` to enforce version parity across `.godot-version`, `project.godot`, and docs on every push and pull request.
- **Automated Drift Gate**: Tracked paths, top-level directories, and active `assets/` subdirectories in this document are verified automatically by `tools/scripts/check_docs_drift.py` in `.github/workflows/code-quality.yml`.

---

## High-Level Layout

```
BellaSDK/
├── addons/          # Tracked Godot editor plugins (Molotok, DeTour Event Sequencer, HammerForge) and headless CI validators
├── assets/          # Tracked static art, animations, audio, fonts, materials, mocap, VFX, UI icons
├── build/           # Tracked export target directories (`.gitkeep` placeholders; export binaries gitignored)
├── core/            # Engine architecture, autoloads, singletons, asset resolver, pools, utilities
├── docs/            # Creator guides (`docs/guides/`), screenshots (`docs/images/`), architecture guides, CI reference, roadmaps, and specs
├── enemies/         # AI characters, drones, turrets, and combatants
├── environment/     # World geometry, weather, soundscapes, signs, lighting, dynamic_ocean/
├── interactables/   # Doors, buttons, cables, sockets, valves, ragdolls, pickups
├── levels/          # Playable level scenes, chunks, testbeds, and fresh-clone fallback blockouts
├── npcs/            # Half-Life-style animated NPCs, look-at rigs, and character actors
├── player/          # First-person controller, cameras, and player systems
├── prefabs/         # Modular 1m-grid level prefab library (MolotokBrush & StaticBody3D kit scenes)
├── props/           # Modular props (gates, crates, etc.)
├── scenes/          # Standalone preview and showcase scenes
├── shaders/         # Custom `.gdshader` files
├── test/            # GUT unit tests (`test/unit/`), Python validator tests, and visual test grids
├── tools/           # In-editor utilities, Blender/video2mocap/SFX pipelines, and CI helper scripts
├── translations/    # Localization CSVs and compiled `.translation` resources
├── triggers/        # Hazard fields, teleport portals, arrival/attractor triggers
├── ui/              # User interface panels, HUDs, menus, and debug overlays
├── vfx/             # Visual effects (smoke, blood, impacts, particles, shaders)
├── weapons/         # Weapon scenes, viewmodels, and ballistics
└── world/           # World streaming and chunk management
```

---

## Editor Plugins (`addons/`)

Plugin activation is configured in `project.godot` under `[editor_plugins]`.

| Plugin Path | Status | Purpose | Guide |
| --- | --- | --- | --- |
| `addons/molotok/` | **Enabled** | Active level-design toolkit: prefab browser bottom dock, collapsible 3D tool rail, grid snapper, B-Rep brush/pipe modeling, and Hammer 4-viewport helper. | [Molotok README](../addons/molotok/README.md) |
| `addons/detour_event_sequencer/` | **Enabled** | Hammer-style I/O event sequence dock and 3D gizmo editor for `EventSequenceTrigger` nodes. | [Event Sequencer README](../addons/detour_event_sequencer/README.md) |
| `addons/SunshineClouds2/` | **Enabled** | Compositor-based 3D volumetric clouds system. | — |
| `addons/godot_antigravity_mcp/` | **Disabled (opt-in)** | Editor MCP bridge for automated scene inspection and tooling. | — |
| `addons/godot_arkit/` | **Disabled (opt-in)** | Real-time ARKit facial blendshape UDP streaming (`ARKitSingleton` autoload). | — |
| `addons/renderdoc_launcher/` | **Disabled (opt-in)** | Editor toolbar integration to launch and capture frames in RenderDoc. | — |
| `addons/KGB_Agent/` | **Disabled** | Kinematic Gameplay Base generator utility. | — |
| `addons/ci_tools/` | **CLI / Headless** | Headless validation scripts (`validate_assets.gd`, `validate_leaks.gd`, `fix_uids.gd`) invoked by CI and local checks (no `plugin.cfg`). | — |

---

## Key Domain Notes

- **`addons/`**: Tracked editor plugins and CI helpers (`addons/molotok/` and `addons/detour_event_sequencer/` are enabled by default in `project.godot`; also includes `addons/ci_tools/` for headless asset/leak/UID validators, `addons/SunshineClouds2/`, `addons/godot_arkit/`, `addons/renderdoc_launcher/`, and `addons/KGB_Agent/`):
  - **`addons/molotok/`** ([README](../addons/molotok/README.md)) — Source/Hammer-style B-Rep brush editor (`MolotokBrush`, `MolotokPipe`), 1 m grid snapper, Hammer 4-viewport helper, and visual prefab browser.
  - **`addons/detour_event_sequencer/`** ([README](../addons/detour_event_sequencer/README.md)) — Hammer-style I/O trigger & sequence editor (`EventSequenceTrigger`, `EventCondition`, `EventStep`) with 3D link gizmos.
- **`assets/`**: Tracked repository subdirectories are `assets/animations/`, `assets/audio/`, `assets/fonts/`, `assets/materials/`, `assets/mocap/`, `assets/vfx/`, and `assets/weapons_ui_icons/`. Large binary asset packs excluded from Git live in the external bundle (see [External / Gitignored Paths](#external--gitignored-paths)).
- **`build/`**: Tracked release export target directories (`build/BellaSDK_Linux/` and `build/BellaSDK_Windows/`, preserved via `.gitkeep` placeholders); generated export binaries and `.pck` artifacts inside `build/*` are gitignored.
- **`core/`**: Shared systems, autoloads, and utilities (`core/asset_resolver.gd`, `CollisionLayers`, `NodeQuery`, `AudioPool`, `MaterialCache`, `MathUtils`, `Utilities`, `ObjectPool`, `StateMachine`, `Events`, `SaveManager`, `GraphicsManager`, `SpikeForensics`).
- **`docs/`**: Curated project documentation (`docs/DIRECTORY_STRUCTURE.md`, `docs/ci_audit_report.md`, `docs/molotok_source2_roadmap.md`, `docs/audit/`, `docs/specs/`, and creator-facing tutorials in `docs/guides/` published to the web docs site):
  - [Creator Level-Building Quickstart](guides/level_building_quickstart.md)
  - [Molotok Shortcut Reference](guides/molotok_shortcuts.md)
- **`levels/`**: Playable level scenes, chunks, and fresh-clone starter/fallback scenes (`levels/fallback_blockout.tscn`, `levels/sdk_starter.tscn`).
- **`prefabs/`**: Modular level kit on a 1m grid (204 `.tscn` scenes total; physics layer 1, mask 0, convex collision only, render layer 1, <= 1200 tris):
  - **64 prefabs** use `MolotokBrush` (`addons/molotok/molotok_brush.gd`, extending `StaticBody3D`) with inline `ArrayMesh` B-Rep geometry.
  - **140 prefabs** use standard `StaticBody3D` kit scenes.
  - Subfolders: `prefabs/materials/` (shared world-triplanar `.tres`), `prefabs/primitives/`, `prefabs/architecture/`, `prefabs/stairs/`, `prefabs/openings/`, `prefabs/mep/`, `prefabs/vertical/`, `prefabs/rails/`, `prefabs/gothic/`, `prefabs/medieval/`.
  - Generators: `tools/blender/prefabs/`. Source GLBs are distributed in the external bundle (see [External / Gitignored Paths](#external--gitignored-paths)).
  - Gate: `test/unit/test_prefabs_integrity.gd`. Showcase: `scenes/prefabs_showcase.tscn`.
- **`tools/`**: See the [Creator Tools Setup Guide](CREATOR_TOOLS_SETUP.md) (`docs/CREATOR_TOOLS_SETUP.md`) for virtual environment setup, `tools/requirements-core.txt` / `tools/requirements-ai.txt`, and environment variables.
  - `tools/blender/`: Headless Blender generators (`tools/blender/run.py`, `tools/blender/postprocess_trellis.py`, `tools/blender/common/paths.py`, `tools/blender/common/`, `tools/blender/props/`).
  - `tools/scripts/`: Asset, portability, release, lint, LFS, and documentation drift scripts (`tools/scripts/check_tools_portability.py`, `tools/scripts/publish_release.sh`, `tools/scripts/colab_asset_sync.py`, `tools/scripts/format_and_lint.sh`, `tools/scripts/check_docs_drift.py`, `tools/scripts/check_git_lfs.py`, `tools/scripts/check_typed_call_deferred.py`, `tools/scripts/check_typed_signals.py`, `tools/scripts/check_ui_translations.py`).
  - `tools/video2mocap/`: Python video-to-mocap package linted with Ruff and tested with pytest in CI.
  - `tools/generate_sfx.py`: ElevenLabs / AudioLDM2 SFX generator.
- **`test/unit/`**: GUT 9.7.1 unit tests (`test/unit/test_*.gd`) configured via `.gutconfig.json`.

---

## External / Gitignored Paths

The following paths are intentionally excluded by `.gitignore` and are **not** present in a clean clone. Large production assets are distributed via the external Google Drive bundle (>4 GB; see `README.md`), while optional addons and build outputs are installed or generated locally:

- **External Asset Bundle Folders**:
  - `assets/decals/`, `assets/dev_meshes/`, `assets/models/`, `assets/models/prefabs/` (source GLBs for prefabs)
  - `assets/HDR/`, `assets/images/`, `assets/props/`, `assets/sounds/`, `assets/textures/`, `assets/VisTEST/`, `assets/weapons/`, `assets/videos/`, `assets/music/`
  - `assets/kenney_sounds/`, `assets/kenney_input-prompts_1.5/`, `assets/the_goat_comic/`
- **Local-Only Scripts & Optional Addons**:
  - `tools/scripts/trellis_asset_gen.py`
  - `addons/gut/` (installed on demand at v9.7.1 for headless GUT runs; see `AGENTS.md`)
  - `addons/piper_tts_extension/`, `addons/humanizer/`, `addons/gemini_copilot/`, `addons/imgui-godot/`, `addons/gdLinter/`
- **WIP & Generated Outputs**:
  - `npcs/bella/`, `levels/bakes/`, `build/*` (generated export binaries inside `build/BellaSDK_Linux/` and `build/BellaSDK_Windows/`), `gut_test_results.xml`
