<img src="assets/Bella_SDK_Logo.svg" alt="BellaSDK Logo">

![Godot 4.8](https://img.shields.io/badge/Godot-4.8-478CBF?logo=godotengine&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)
![Platforms](https://img.shields.io/badge/Platforms-Windows%20%7C%20Linux-lightgray.svg)
![Genre](https://img.shields.io/badge/Genre-FPS-red.svg)
![GDScript Lines](https://img.shields.io/badge/GDScript-61k%2B_lines-7852FF?logo=godotengine&logoColor=white)
![Total Lines](https://sloc.xyz/github/Neo-DannyDeTour/BellaSDK)
![Accessibility](https://img.shields.io/badge/Accessibility-Piper_TTS_(WIP)-blueviolet)
![Last Commit](https://img.shields.io/github/last-commit/Neo-DannyDeTour/BellaSDK)
![Repo Size](https://img.shields.io/github/repo-size/Neo-DannyDeTour/BellaSDK)
![Static Typing](https://img.shields.io/badge/Static_Typing-Strict-success.svg)
![GDLint](https://img.shields.io/badge/GDLint-Enabled-blueviolet.svg)
![Performance](https://img.shields.io/badge/Target-60_FPS-brightgreen.svg)
![GitHub Repo stars](https://img.shields.io/github/stars/Neo-DannyDeTour/BellaSDK?style=flat-square&label=STARS&labelColor=444444&color=223b47)
![GitHub forks](https://img.shields.io/github/forks/Neo-DannyDeTour/BellaSDK?style=flat-square&label=FORKS&labelColor=444444&color=223b47)
![GitHub Downloads (TOTAL)](https://img.shields.io/github/downloads/Neo-DannyDeTour/BellaSDK/total?style=flat-square&label=DOWNLOADS%20%28ALL%20TIME%29&labelColor=444444&color=223b47)
![GitHub Downloads (latest release)](https://img.shields.io/github/downloads/Neo-DannyDeTour/BellaSDK/latest/total?style=flat-square&label=DOWNLOADS%20%28LATEST%20RELEASE%29&labelColor=444444&color=223b47)
[![Build Status](https://github.com/Neo-DannyDeTour/BellaSDK/actions/workflows/ci-build.yml/badge.svg)](https://github.com/Neo-DannyDeTour/BellaSDK/actions)
[![Tests Status](https://github.com/Neo-DannyDeTour/BellaSDK/actions/workflows/code-quality.yml/badge.svg)](https://github.com/Neo-DannyDeTour/BellaSDK/actions)
[![YouTube](https://img.shields.io/badge/YouTube-DannyDeTour-FF0000?logo=youtube&logoColor=white)](https://www.youtube.com/@DannyDeTour)

**BellaSDK** is a modular, open-source first-person shooter (FPS) prototyping and level-building SDK for **Godot 4.8** (Forward Plus / Jolt Physics). Built in the spirit of classic Source/Hammer workflows, it provides a ready-to-use foundation for movement, weapons, physics interactions, AI, modular level prefabs, accessibility systems, and in-editor tools so creators can jump straight into game design and level design.

---

## Quickstart

### Prerequisites

- **Godot 4.8** (canonical version pinned in [`.godot-version`](.godot-version) as `4.8-stable`)
- **Python 3** (standard library only for `stubs` mode; no `pip` or network access required)
- **Git** and optional **Git LFS** (needed for `full` mode to pull binary assets tracked in [`.gitattributes`](.gitattributes))

### Option A — Fast SDK Setup (`stubs` mode — No External Downloads or Git LFS Required)

Ideal for reading GDScript, fixing bugs, or running headless GUT tests without downloading >4 GB of assets:

1. **Clone the repository and bootstrap local stubs:**
   ```bash
   git clone https://github.com/Neo-DannyDeTour/BellaSDK.git
   cd BellaSDK
   ./tools/scripts/update_assets.sh --mode stubs
   ```
   *(Windows: `tools\scripts\update_assets.bat --mode stubs`)*
   - Generates lightweight valid placeholder files for missing gitignored assets and unresolved Git LFS pointers, recording generated gitignored stubs and sidecars in a local gitignored manifest (`assets/.bellasdk_stub_state.json`).
   - Marks stubbed tracked LFS pointers with `git update-index --skip-worktree` so `git status` remains clean and placeholders cannot be committed by mistake.
2. **Open and Run in Godot 4.8:**
   - Launch **Godot 4.8** and import `project.godot` from the repository root.
   - Wait for the initial asset import to finish, then press **Play (`F5`)**.
   - `levels/testbed_loader.tscn` detects stubbed or absent production assets and automatically launches the self-contained procedural starter scene (`levels/sdk_starter.tscn`) on Linux (X11 & Wayland) and Windows with zero external downloads. Exported release builds still route to `ui/main_menu.tscn`, and `levels/sdk_starter.tscn` is also available in the chapter menu.
   - **Default controls:** `WASD` move, `Space` jump, `Shift` sprint, `Ctrl` crouch, mouse look, `Esc` pause game / open pause menu.

### Option B — Full Asset Setup (`full` mode — Commissioned 3D Models, Textures & Audio)

For level designers and creators who want the complete production assets:

1. **Sync full assets via the bootstrap script or manual archive extraction:**
   - By default, `tools/scripts/asset_manifest.json` leaves the external archive `url` and `sha256` fields empty. Running `./tools/scripts/update_assets.sh --mode full` without an archive URL override exits with an error and prints recovery instructions.
   - **Manual archive download (default):** Download the full project archive (>4 GB, synchronized daily at **6:00 PM**) from the [Google Drive Full Project Folder](https://drive.google.com/drive/folders/1EIplMuRXGZBpfP5XdidS_mtlFUrvjh8J?usp=drive_link), run `./tools/scripts/update_assets.sh --mode reset` if you previously ran `stubs` mode, and extract its `assets/`, `npcs/`, and optional `addons/` folders into the repository root.
   - **Automated download with a mirror URL or LFS-only sync:**
     ```bash
     # Pull tracked Git LFS assets only (exits 0 without external archive URL):
     ./tools/scripts/update_assets.sh --mode full --lfs-only

     # Or point full mode at an external archive or manifest URL:
     ./tools/scripts/update_assets.sh --mode full --archive-url <https-archive-url>
     ```
     *(Windows: `tools\scripts\update_assets.bat --mode full ...`)*
   - Automatically resets any active stubbed pointers and manifest-tracked gitignored stubs, pulls Git LFS objects when `git-lfs` is installed, and downloads + SHA-256 verifies any external archives declared in `tools/scripts/asset_manifest.json` (or overridden via `--manifest-url` / `--archive-url` / `BELLASDK_ASSET_ARCHIVE_URL`).
   - On the next launch, `levels/testbed_loader.tscn` automatically detects the installed production assets and boots into the full `levels/game_test.tscn` level.
   - Optional runtime addons (`addons/piper_tts_extension/` for `TTSManager` and `addons/humanizer/` for `HumanizerAPI`) are registered automatically when present.

### Switching Modes / Resetting Stubs and Tracked Pointers (`reset` mode)

If you started in `stubs` mode and want to clean up generated stubs and restore tracked Git LFS pointers before switching to full assets:

```bash
./tools/scripts/update_assets.sh --mode reset
```

This restores tracked Git LFS pointers, clears `skip-worktree` flags, deletes every unmodified manifest-tracked gitignored stub file and sidecar (along with empty parent folders and `assets/.bellasdk_stub_state.json`), and preserves any tracked files or user-authored gitignored assets.

> **Note on `tools/scripts/colab_asset_sync.py`:** `colab_asset_sync.py` is **not** a general project asset bootstrapper. It is a specialized ingestion bridge that only unpacks and validates Google Colab 3D prop bundles (GLB + ORM textures) into the gitignored `assets/models/` directory.

---

## Downloads & Community Feedback

<p align="left">
  <a href="https://drive.google.com/drive/folders/1EIplMuRXGZBpfP5XdidS_mtlFUrvjh8J?usp=drive_link">
    <img src="https://img.shields.io/badge/Google_Drive-Full_Project_(>4GB)-4285F4?style=for-the-badge&logo=googledrive&logoColor=white" alt="Full Project Download" />
  </a>
  &nbsp;
  <a href="https://forms.gle/JnrmTWLiLv5Mhzfg8">
    <img src="https://img.shields.io/badge/Google_Forms-Leave_Feedback-7248B9?style=for-the-badge&logo=googleforms&logoColor=white" alt="Feedback Form" />
  </a>
</p>

- **Full Project Archive (>4GB):** [Google Drive Folder](https://drive.google.com/drive/folders/1EIplMuRXGZBpfP5XdidS_mtlFUrvjh8J?usp=drive_link) (updated daily at 6:00 PM)
- **Feedback & Feature Requests:** [Submit feedback via Google Forms](https://forms.gle/JnrmTWLiLv5Mhzfg8)

---

## Architecture

BellaSDK is organized by gameplay and engine domain so scenes, scripts, prefabs, and tools stay decoupled and easy to navigate.

- Start building levels with the **[Creator Level-Building Quickstart](docs/guides/level_building_quickstart.md)** and the **[Molotok Shortcut Reference](docs/guides/molotok_shortcuts.md)**.
- Browse the published **[BellaSDK API Reference](https://neo-dannydetour.github.io/BellaSDK/)** for autoload singletons, core/gameplay classes, and first-party editor addons.
- Read the full **[Directory Structure & Domain Architecture Guide](docs/DIRECTORY_STRUCTURE.md)** for the complete folder map and subsystem responsibilities.
- Key top-level directories:
  - `core/` — Autoloads, singletons, event bus, pooling, save/settings, and accessibility managers
  - `player/`, `weapons/`, `interactables/`, `triggers/` — FPS controller, ballistics, doors, switches, and gameplay mechanics
  - `enemies/`, `npcs/` — Combat AI, drones, turrets, and animated character actors
  - `levels/`, `prefabs/`, `props/`, `environment/`, `world/` — Playable scenes, 1m-grid modular kit pieces, lighting, weather, and chunk streaming
  - `addons/`, `tools/`, `test/` — In-editor plugins ([Molotok](addons/molotok/README.md), [DeTour Event Sequencer](addons/detour_event_sequencer/README.md)), asset/lint automation scripts, and GUT unit tests

---

## Contributing

Contributions, bug reports, and pull requests are welcome!

- Read **[CONTRIBUTING.md](CONTRIBUTING.md)** for Python environment setup (`requirements.txt`), pre-commit hooks (`.pre-commit-config.yaml`), GDScript formatting/linting (`tools/scripts/format_and_lint.sh`), Git LFS rules (`.gitattributes`), and headless GUT unit tests (`.gutconfig.json`).
- See **[AGENTS.md](AGENTS.md)** for the complete local CI command reference, export presets, asset/leak validators, and performance benchmarks.
- See the **[Creator Tools Setup Guide](docs/CREATOR_TOOLS_SETUP.md)** for Blender asset generators, SFX, motion-capture, and release packaging setup.

---

## Credits & Licensing

- **First-Party Code:** Licensed under the **MIT License** — see [`LICENSE`](LICENSE).
- **Third-Party Addons, Subpackages & Asset Status:** See **[THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)** for the complete license ledger, including the Apache-2.0 license for `tools/video2mocap/`, bundled addon licenses under `addons/`, commissioned asset status, and reconciled script credits from [`docs/CREDITS.txt`](docs/CREDITS.txt).
- **Commissioned Assets:**
  - 3D Assets: Lucas Manzoni ([`@luanmanz`](https://www.fiverr.com/luanmanz)) — *license confirmation pending maintainer verification (see [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md))*
  - Audio / Sound Assets: Gerard Velez ([`@gerard_98`](https://www.fiverr.com/gerard_98)) — *license confirmation pending maintainer verification (see [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md))*
