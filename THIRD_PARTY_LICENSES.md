# Third-Party Licenses & Asset Licensing Ledger

This document clarifies the licensing scope of **BellaSDK**, enumerates licenses for bundled third-party addons and subpackages, and tracks attribution and verification status for commissioned assets and legacy scripts.

> **Important:** Do not assume that the root MIT [`LICENSE`](LICENSE) applies to third-party addons, commissioned art/audio assets, or scripts marked as **Pending maintainer verification**.

---

## 1. First-Party Code & Subpackage Licenses

### Root Repository — MIT License (`LICENSE`)

- **License:** MIT License ([`LICENSE`](LICENSE), lines 1–22)
- **Copyright:** Copyright (c) 2026 DannyDeTour
- **Scope:** Applies to original first-party BellaSDK GDScript code, scenes, shaders, documentation, and first-party editor plugins authored by DannyDeTour / BellaSDK, including:
  - `addons/KGB_Agent/` (KGB Agent — DannyDeTour)
  - `addons/ci_tools/` (BellaSDK CI validation scripts)
  - `addons/detour_event_sequencer/` (DeTour Event Sequencer — DannyDeTour)
  - `addons/molotok/` (Molotok — BellaSDK)
- **Exclusions:** Does **not** override separate licenses declared by subpackages, third-party addons, commissioned contractor assets, or unverified scripts listed below.

### Subpackages with Separate Licenses

| Path | Component | License | Source |
| --- | --- | --- | --- |
| `tools/video2mocap/` | `video2mocap` Python package | **Apache-2.0** | [`tools/video2mocap/pyproject.toml`](tools/video2mocap/pyproject.toml), [`tools/video2mocap/LICENSE`](tools/video2mocap/LICENSE) |

---

## 2. Bundled Third-Party Addons (`addons/`)

The following third-party plugins are vendored under `addons/`:

| Addon Path | Name & Version | Author | License Status | Reference |
| --- | --- | --- | --- | --- |
| `addons/assets_manager/` | Asset Manager `v1.5` | Game Developers | **MIT License** | [`addons/assets_manager/LICENSE`](addons/assets_manager/LICENSE) |
| `addons/godot_arkit/` | GodotARKit `v1.0` | Jules Neghnagh--Chenavas | **MIT License** | [`addons/godot_arkit/LICENSE.md`](addons/godot_arkit/LICENSE.md) |
| `addons/hammerforge/` | HammerForge `v0.4.1-dev` | Shane Wall | **MIT License** *(declared in README; standalone `LICENSE` file not yet copied into directory)* | [`addons/hammerforge/README.md`](addons/hammerforge/README.md) ([upstream](https://github.com/saworbit/hammerforge)) |
| `addons/SunshineClouds2/` | SunshineClouds2 `v2.7` | Bonkahe | **Pending maintainer verification** *(no `LICENSE` file bundled on disk)* | [`addons/SunshineClouds2/plugin.cfg`](addons/SunshineClouds2/plugin.cfg) |
| `addons/renderdoc_launcher/` | RenderDocLauncher `v1.0` | José Lico | **Pending maintainer verification** *(no `LICENSE` file bundled on disk)* | [`addons/renderdoc_launcher/plugin.cfg`](addons/renderdoc_launcher/plugin.cfg) |

### Optional / External Addons (Not Vendored in Git)

| Addon Path | Name | Usage | Notes |
| --- | --- | --- | --- |
| `addons/gut/` | GUT (`v9.7.1`) | Headless unit testing (gitignored; fetched in CI / local dev) | Upstream: `https://github.com/bitwes/Gut` |
| `addons/piper_tts_extension/` | Piper TTS Extension + `godot-cpp` submodule (`.gitmodules`) | Optional runtime TTS addon (distributed in full asset archive) | `godot-cpp` is MIT-licensed upstream (`https://github.com/godotengine/godot-cpp`) |
| `addons/humanizer/` | Humanizer | Optional runtime character addon (distributed in full asset archive) | Installed separately from the full asset archive |

---

## 3. Commissioned Contractor Assets

The following assets were commissioned for BellaSDK. Written redistribution and open-source licensing terms have **not** yet been formally recorded in this repository. Until the maintainer publishes written license confirmation, **do not assume these assets are covered by the MIT License**.

| Asset Category | Creator | Public Attribution | License Status |
| --- | --- | --- | --- |
| 3D Models & Art Assets | Lucas Manzoni | [`@luanmanz` on Fiverr](https://www.fiverr.com/luanmanz) | **Pending maintainer verification** (no written license grant on file) |
| Audio & Sound Effects | Gerard Velez | [`@gerard_98` on Fiverr](https://www.fiverr.com/gerard_98) | **Pending maintainer verification** (no written license grant on file) |

---

## 4. Reconciled Script Credits (`docs/CREDITS.txt`)

[`docs/CREDITS.txt`](docs/CREDITS.txt) tracks individual script attributions and scripts whose original author and license require verification.

### Existing Scripts Pending Author & License Verification (5 Remaining)

The following five scripts exist on disk and remain flagged as **Pending maintainer verification**. Their authorship and license terms have not been confirmed; do not assume MIT coverage until verified by the maintainer:

1. `ui/chapter_title_container.gd` — **Pending maintainer verification**
2. `ui/loading_screen_anim.gd` — **Pending maintainer verification**
3. `vfx/screenshake_effect.gd` — **Pending maintainer verification**
4. `vfx/phys_explosion_3d.gd` — **Pending maintainer verification**
5. `player/procedural_spiral_stairs_csg.gd` — **Pending maintainer verification**

### Absent Scripts Removed During Reconciliation (5 Removed)

The following five paths previously listed under `UNKNOWN AUTHOR - NEEDS VERIFICATION` in `docs/CREDITS.txt` no longer exist in the repository and were removed from `docs/CREDITS.txt`:

- `vfx/smoke_manager.gd`
- `vfx/emitter.gd`
- `vfx/3Dshockwave_manager.gd`
- `texture_baker.gd`
- `environment/water_maker3_d.gd`

### Other Credited Scripts & Inspirations

- **Note system** — CrookedSmile (`https://www.youtube.com/@CrookedSmileStudios`) — listed in [`docs/CREDITS.txt`](docs/CREDITS.txt); license terms not specified (**Pending maintainer verification**).
- **`player/player_old.gd` (FPS Controller logic)** — Lukky, StayAtHome — listed in [`docs/CREDITS.txt`](docs/CREDITS.txt) for historical credit (file is no longer present in the repository).
