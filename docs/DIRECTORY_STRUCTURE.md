# BellaSDK Directory Structure & Domain Architecture

Defines the project layout of BellaSDK (Godot 4.8 / Forward Plus / Jolt Physics).

---

## High-Level Layout

```
BellaSDK/
├── addons/          # Editor plugins (enabled: molotok, detour_event_sequencer, etc.; disabled: hammerforge)
├── assets/          # Static art, audio, materials, 3D models, decals, fonts, HDRs
├── core/            # Engine architecture, autoloads, singletons, pools, utilities
├── docs/            # Creator guides (`docs/guides/`) and technical architecture specs
├── enemies/         # AI characters, drones, turrets, and combatants
├── environment/     # World geometry, weather, soundscapes, signs, lighting, dynamic_ocean/
├── interactables/   # Doors, buttons, cables, sockets, valves, ragdolls, pickups
├── levels/          # Playable level scenes, chunks, testbeds, and blockouts
├── npcs/            # Half-Life-style animated NPCs, look-at rigs, and character actors
├── player/          # First-person controller, cameras, and player systems
├── prefabs/         # Lego-style modular level prefab library (StaticBody3D kit pieces)
├── props/           # Modular props (gates, crates, etc.)
├── scenes/          # Standalone preview and showcase scenes
├── shaders/         # Custom `.gdshader` files
├── test/            # GUT unit tests (`test/unit/`) and visual test grids
├── tools/           # In-editor utilities, Blender/TRELLIS/SFX pipelines, CI helpers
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
| `addons/godot_arkit/` | **Enabled** | Real-time ARKit facial blendshape UDP streaming (`ARKitSingleton` autoload). | — |
| `addons/renderdoc_launcher/` | **Enabled** | Editor toolbar integration to launch and capture frames in RenderDoc. | — |
| `addons/hammerforge/` | **Disabled** | Alternative brush-based level editor for Godot 4.7+. Kept disabled by default while `addons/molotok/` is the active level-design workflow so teams can evaluate it separately without shortcut or viewport conflicts. | — |
| `addons/assets_manager/` | **Disabled** | Legacy asset browser superseded by Molotok's unified prefab and asset browser. | — |
| `addons/KGB_Agent/` | **Disabled** | Kinematic Gameplay Base generator utility. | — |
| `addons/ci_tools/` | **CLI / Headless** | Headless validation scripts (`validate_assets.gd`, `validate_leaks.gd`, `fix_uids.gd`) invoked by CI and local checks (no `plugin.cfg`). | — |

---

## Key Domain Notes

- **`addons/`**: Houses enabled editor plugins (`molotok`, `detour_event_sequencer`, `SunshineClouds2`, `godot_arkit`, `renderdoc_launcher`), disabled alternatives (`hammerforge`, `assets_manager`, `KGB_Agent`), and headless CI scripts (`ci_tools`). See the table above and per-plugin READMEs for workflows:
  - **`addons/molotok/`** ([README](../addons/molotok/README.md)) — Source/Hammer-style B-Rep brush editor (`MolotokBrush`, `MolotokPipe`), 1 m grid snapper, Hammer 4-viewport helper, and visual prefab browser.
  - **`addons/detour_event_sequencer/`** ([README](../addons/detour_event_sequencer/README.md)) — Hammer-style I/O trigger & sequence editor (`EventSequenceTrigger`, `EventCondition`, `EventStep`) with 3D link gizmos.
- **`docs/guides/`**: Creator-facing tutorials published to the web docs site:
  - [Creator Level-Building Quickstart](guides/level_building_quickstart.md)
  - [Molotok Shortcut Reference](guides/molotok_shortcuts.md)
- **`assets/`**: Organized under `assets/audio/`, `assets/decals/`, `assets/dev_meshes/`, `assets/fonts/`, `assets/materials/`, `assets/models/`.
- **`core/`**: Shared systems (`CollisionLayers`, `NodeQuery`, `AudioPool`, `MaterialCache`, `MathUtils`, `Utilities`, `ObjectPool`, `StateMachine`, `Events`, `SaveManager`, `GraphicsManager`, `SpikeForensics`).
- **`prefabs/`**: Modular level kit on a 1m grid. Each `.tscn` root = `StaticBody3D`
  (physics layer 1, mask 0, convex collision only, render layer 1, <= 1200 tris).
  - Subfolders: `materials/` (shared world-triplanar `.tres`), `primitives/`, `architecture/`,
    `stairs/`, `openings/`, `mep/`, `vertical/`, `rails/`, `gothic/`, `medieval/`.
  - Source GLBs: `assets/models/prefabs/`. Generators: `tools/blender/prefabs/`.
  - Gate: `test/unit/test_prefabs_integrity.gd`. Showcase: `scenes/prefabs_showcase.tscn`.
- **`tools/`**: See the [Creator Tools Setup Guide](CREATOR_TOOLS_SETUP.md) for virtual environment setup, `tools/requirements-core.txt` / `tools/requirements-ai.txt`, and environment variables.
  - `tools/blender/`: Headless Blender generators (`run.py`, `postprocess_trellis.py`, `common/paths.py`, `common/`, `props/`).
  - `tools/scripts/`: Asset, portability, release, & lint scripts (`check_tools_portability.py`, `publish_release.sh`, `trellis_asset_gen.py`, `colab_asset_sync.py`, `format_and_lint.sh`).
  - `tools/generate_sfx.py`: ElevenLabs / AudioLDM2 SFX generator.
- **`test/unit/`**: GUT 9.7.1 unit tests (`res://test/unit/test_*.gd`) configured via `.gutconfig.json`.
