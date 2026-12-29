# BellaSDK CI & Automation Reference

> **Note:** This document supersedes the earlier pre-CI audit report and serves as the live reference for BellaSDK's GitHub Actions workflows, export presets, test configuration, Git LFS rules, and local pre-commit guardrails. Every workflow filename and tracked configuration path listed here is validated automatically by `tools/scripts/check_docs_drift.py`.

---

## 1. Active GitHub Actions Workflows (9 Total)

All Godot-based workflows install the pinned engine version from `.godot-version` (`4.8-stable`) via the shared composite action `.github/actions/setup-godot-env/action.yml`.

| Workflow | Triggers | Purpose & Key Checks |
|---|---|---|
| `.github/workflows/branch-ruleset-drift.yml` | `push` (`main` ruleset/workflow paths), `schedule` (daily), `workflow_dispatch` | Runs read-only `tools/scripts/verify_branch_ruleset.py --check-live` using `RULESET_AUDIT_TOKEN` (`administration: read`) to verify live ruleset `18296356` and effective `main` branch rules against `.github/rulesets/main-branch-protection.json`. |
| `.github/workflows/code-quality.yml` | `push` (`main`), `pull_request` (`main`) | Runs 5 jobs: `lint-and-format` (`.godot-version` ↔ `project.godot` sync, tracked ignored files check, `tools/scripts/check_docs_drift.py`, `gdtoolkit` version parity, `gdformat --check .`, `gdlint .`, `tools/scripts/check_typed_call_deferred.py`), `fresh-clone-boot-check` (`tools/scripts/verify_fresh_clone_boot.gd` + core GUT tests without stubs), `unit-tests` (full headless GUT suite via `.gutconfig.json`), `validate-assets-and-leaks` (`addons/ci_tools/validate_assets.gd`, `addons/ci_tools/validate_leaks.gd`), and `python-video2mocap` (`ruff check .` and `pytest` in `tools/video2mocap/`). |
| `.github/workflows/ci-build.yml` | `push` (`main`, tags `v*.*.*`), `pull_request` (`main`) | Verifies `export_presets.cfg` presets (`Linux`, `Windows Desktop`), runs headless Godot release exports for both platforms, uploads build artifacts, and publishes zipped GitHub Releases on `v*.*.*` tags. |
| `.github/workflows/ci-docs.yml` | `push` (`main`) | Generates 3D class previews (`tools/doc_screenshot_generator.gd`) under `xvfb-run`, parses GDScript `##` doc comments into MkDocs Material markdown using `requirements-docs.txt`, and deploys the static API site to GitHub Pages. |
| `.github/workflows/ci-lfs-check.yml` | `push` (`main`), `pull_request` (`main`) | Runs `tools/scripts/check_git_lfs.py` with `lfs: false` to enforce that all tracked binary assets matching `.gitattributes` `filter=lfs` rules resolve `filter=lfs` and are stored as valid Git LFS v1 pointers. |
| `.github/workflows/gut_tests.yml` | `workflow_dispatch` | Manual on-demand execution of the full headless GUT unit & integration test suite using `.gutconfig.json` and `.github/scripts/create_excluded_asset_stubs.py`. |
| `.github/workflows/performance_benchmark.yml` | `push` (`main`), `pull_request` (`main`) | Runs the deterministic headless CPU simulation & orphan-node gate (`tools/benchmark_main.tscn` against `tools/stress_test.tscn`) and uploads `benchmark-report`. |
| `.github/workflows/pr-labeler.yml` | `pull_request` (`opened`, `edited`, `synchronize`) | Automatically applies repository labels (`warden`, `quartermaster`, `feature`, `bug`, `chore`) based on PR title prefixes. |
| `.github/workflows/secret-scanning.yml` | `push` (`main`), `pull_request` (`main`), `workflow_dispatch` | Installs pinned Gitleaks (`v8.30.1`, SHA-256 verified) and scans commit ranges with `.gitleaks.toml` and `--redact`. |

---

## 2. Project & Tooling Configuration

- **Engine Version Manifest (`.godot-version` & `project.godot`)**:
  - `.godot-version` pins `4.8-stable`.
  - `project.godot` declares `config/features=PackedStringArray("4.8", "Forward Plus")` and `3d/physics_engine="Jolt Physics"`.
  - Enabled tracked editor plugins in `project.godot` (`[editor_plugins]`): `addons/SunshineClouds2/plugin.cfg`, `addons/detour_event_sequencer/plugin.cfg`, `addons/godot_arkit/plugin.cfg`, `addons/renderdoc_launcher/plugin.cfg`, and `addons/molotok/plugin.cfg`.
- **Unit Testing (`.gutconfig.json`)**:
  - Configures GUT v9.7.1 to run tests under `test/unit/` (`prefix: "test_"`, `suffix: ".gd"`, `include_subdirs: true`) with error tracking enabled (`engine`, `push_error`, `gut`).
  - GUT itself is excluded from Git and installed on demand by `.github/actions/setup-godot-env/action.yml` (or locally via `AGENTS.md`).
- **Export Presets (`export_presets.cfg`)**:
  - Defines two runnable release export presets: `"Windows Desktop"` and `"Linux"`.
  - Verified on every build in `.github/workflows/ci-build.yml`.
- **Git LFS Rules (`.gitattributes`)**:
  - Normalizes text EOLs (`* text=auto eol=lf`).
  - Enforces `filter=lfs diff=lfs merge=lfs -text` for:
    - Images & textures: `*.png`, `*.exr`, `*.jpg`, `*.jpeg`, `*.webp`
    - Audio: `*.wav`, `*.ogg`, `*.mp3`
    - 3D models: `*.glb`, `*.gltf`, `*.blend`, `*.obj`, `*.fbx`
    - Video: `*.mp4`, `*.webm`, `*.mkv`
  - Validated in CI and locally by `tools/scripts/check_git_lfs.py` (with unit tests in `test/test_check_git_lfs.py`).
- **Secret Scanning (`.gitleaks.toml`)**:
  - Extends default Gitleaks rules while allowlisting Godot scene/resource formats (`.tscn`, `.tres`, `.res`).
- **Local Pre-Commit Guardrails (`.pre-commit-config.yaml`)**:
  - Runs standard hygiene hooks (`trailing-whitespace`, `end-of-file-fixer`, `check-yaml`, `check-added-large-files`), pinned `gdformat` and `gdlint` (matching `requirements-lint.txt`), `tools/scripts/check_typed_call_deferred.py`, `no-tracked-ignored-files`, `tools/scripts/check_docs_drift.py`, `ruff-check` on `tools/video2mocap/`, and `gitleaks`.
  - See `AGENTS.md` for local installation and execution commands.

---

## External / Gitignored & Generated Paths

The following paths referenced by CI workflows are excluded by `.gitignore` or generated transiently during workflow runs and are not tracked in Git:

- `addons/gut/` — GUT v9.7.1 addon installed on demand in CI (`setup-godot-env`) and local environments.
- `gut_test_results.xml` — JUnit XML report written by GUT headless runs.
- `build/*` — Local and CI export binaries written into tracked `build/BellaSDK_Linux/` and `build/BellaSDK_Windows/` target directories.
- `docs_md/`, `site/`, `mkdocs.yml` — Transient MkDocs API documentation build artifacts generated by `.github/workflows/ci-docs.yml`.
