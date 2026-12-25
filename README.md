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
- **Git** and **Git LFS** (required to pull binary textures, audio, models, and videos tracked in [`.gitattributes`](.gitattributes))

### 1. Clone with Git LFS

```bash
git lfs install
git clone https://github.com/Neo-DannyDeTour/BellaSDK.git
cd BellaSDK
```

If you cloned the repository before installing Git LFS, pull LFS objects with:

```bash
git lfs pull
```

### 2. Open and Run in Godot 4.8

1. Launch **Godot 4.8** and import `project.godot` from the repository root.
2. Wait for the initial asset import to finish, then press **Play (`F5`)**.
3. On a fresh clone (no external downloads required), `levels/testbed_loader.tscn` automatically launches the self-contained procedural starter scene (`levels/sdk_starter.tscn`) on Linux (X11 & Wayland) and Windows.
4. **Default controls:** `WASD` move, `Space` jump, `Shift` sprint, `Ctrl` crouch, mouse look, `Esc` release cursor.

### 3. Optional — Full Asset Archive (>4GB)

Large production assets that exceed Git LFS limits are synchronized daily at **6:00 PM** to Google Drive:

1. Download the latest archive from the [Google Drive Full Project Folder](https://drive.google.com/drive/folders/1EIplMuRXGZBpfP5XdidS_mtlFUrvjh8J?usp=drive_link).
2. Extract its `assets/`, `npcs/`, and optional `addons/` folders into the repository root.
3. On the next launch, `levels/testbed_loader.tscn` automatically detects the full production assets and boots into the full testbed level (`levels/game_test.tscn`).
4. Optional runtime addons (`addons/piper_tts_extension/` for `TTSManager` and `addons/humanizer/` for `HumanizerAPI`) are registered automatically when present.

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

- Browse the published **[BellaSDK API Reference](https://neo-dannydetour.github.io/BellaSDK/)** for autoload singletons, core/gameplay classes, and first-party editor addons.
- Read the full **[Directory Structure & Domain Architecture Guide](docs/DIRECTORY_STRUCTURE.md)** for the complete folder map and subsystem responsibilities.
- Key top-level directories:
  - `core/` — Autoloads, singletons, event bus, pooling, save/settings, and accessibility managers
  - `player/`, `weapons/`, `interactables/`, `triggers/` — FPS controller, ballistics, doors, switches, and gameplay mechanics
  - `enemies/`, `npcs/` — Combat AI, drones, turrets, and animated character actors
  - `levels/`, `prefabs/`, `props/`, `environment/`, `world/` — Playable scenes, 1m-grid modular kit pieces, lighting, weather, and chunk streaming
  - `addons/`, `tools/`, `test/` — In-editor plugins, asset/lint automation scripts, and GUT unit tests

---

## Contributing

Contributions, bug reports, and pull requests are welcome!

- Read **[CONTRIBUTING.md](CONTRIBUTING.md)** for Python environment setup (`requirements.txt`), pre-commit hooks (`.pre-commit-config.yaml`), GDScript formatting/linting (`tools/scripts/format_and_lint.sh`), Git LFS rules (`.gitattributes`), and headless GUT unit tests (`.gutconfig.json`).
- See **[AGENTS.md](AGENTS.md)** for the complete local CI command reference, export presets, asset/leak validators, and performance benchmarks.

---

## Credits & Licensing

- **First-Party Code:** Licensed under the **MIT License** — see [`LICENSE`](LICENSE).
- **Third-Party Addons, Subpackages & Asset Status:** See **[THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)** for the complete license ledger, including the Apache-2.0 license for `tools/video2mocap/`, bundled addon licenses under `addons/`, commissioned asset status, and reconciled script credits from [`docs/CREDITS.txt`](docs/CREDITS.txt).
- **Commissioned Assets:**
  - 3D Assets: Lucas Manzoni ([`@luanmanz`](https://www.fiverr.com/luanmanz)) — *license confirmation pending maintainer verification (see [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md))*
  - Audio / Sound Assets: Gerard Velez ([`@gerard_98`](https://www.fiverr.com/gerard_98)) — *license confirmation pending maintainer verification (see [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md))*
