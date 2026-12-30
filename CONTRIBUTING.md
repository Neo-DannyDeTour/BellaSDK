# Contributing to BellaSDK

Thank you for contributing to **BellaSDK**! This guide covers local environment setup, formatting and linting, Git LFS rules, and headless unit testing so your pull request passes CI on the first try.

For the full reference of CI jobs, export presets, benchmarks, and secret scanning, see [`AGENTS.md`](AGENTS.md).

---

## 1. Prerequisites

- **Godot 4.8** — Canonical version pinned in [`.godot-version`](.godot-version) (`4.8-stable`) and `project.godot` (`config/features`).
- **Git & Git LFS** — Required for binary assets (`git lfs install`).
- **Python 3.11+** — Used for `gdtoolkit`, `mkdocs`, `pre-commit`, and repository validation scripts.

---

## 2. Python Environment Setup

Python tool versions are pinned across [`requirements.txt`](requirements.txt) (which includes [`requirements-lint.txt`](requirements-lint.txt) and [`requirements-docs.txt`](requirements-docs.txt)) so local runs match CI:

Create a virtual environment and activate it for your shell:

```bash
# Linux / macOS
python3 -m venv .venv
source .venv/bin/activate
```

```bat
:: Windows (Command Prompt)
py -3 -m venv .venv
.venv\Scripts\activate.bat
```

```powershell
# Windows (PowerShell)
py -3 -m venv .venv
.\.venv\Scripts\Activate.ps1
```

Then install the pinned Python dependencies:

```bash
python -m pip install --upgrade pip
pip install -r requirements.txt
```

To install only linting or documentation dependencies:

```bash
pip install -r requirements-lint.txt   # pinned gdtoolkit (gdformat + gdlint)
pip install -r requirements-docs.txt   # pinned mkdocs + mkdocs-material
```

### Python Subpackage (`tools/video2mocap`)

If your changes touch `tools/video2mocap/`, install it in editable mode and run Ruff and Pytest (matching `.github/workflows/code-quality.yml` -> `python-video2mocap`):

```bash
cd tools/video2mocap
pip install -e ".[dev,video]"
ruff check .
pytest
```

---

## 3. Pre-commit Hooks

[`.pre-commit-config.yaml`](.pre-commit-config.yaml) enforces code quality, formatting, YAML syntax, large-file guards, typed `Callable.call_deferred()` checks, ignored-file checks, Ruff (`tools/video2mocap`), and Gitleaks secret scanning (`.gitleaks.toml`).

Install and enable the Git hooks once per clone:

```bash
pip install pre-commit
pre-commit install
```

Run all configured hooks across the repository before opening a pull request:

```bash
pre-commit run --all-files
```

> **Note:** Keep the `gdtoolkit` version pin in `requirements-lint.txt` and `.pre-commit-config.yaml` synchronized; CI enforces version parity.

---

## 4. GDScript Formatting & Linting

Run the cross-platform Python formatting and lint runner (Windows & Linux; matches `.github/workflows/code-quality.yml` -> `lint-and-format`):

```bash
python3 tools/scripts/format_and_lint.py
```

*(On Linux and macOS, `./tools/scripts/format_and_lint.sh` remains available as a backward-compatible wrapper around `tools/scripts/format_and_lint.py`.)*

This script verifies that your installed `gdformat` and `gdlint` match the exact `gdtoolkit` version in `requirements-lint.txt` and runs:

```bash
gdformat --check .
gdlint .
```

To auto-format GDScript files in place and verify typed deferred calls:

```bash
gdformat .
python3 tools/scripts/check_typed_call_deferred.py
```

Formatting and lint rules live in `.gdformatrc` and `.gdlintrc` (both exclude `addons/`). Do not weaken lint rules to silence warnings.

---

## 5. Git LFS Rules for Binary Assets

[`.gitattributes`](.gitattributes) configures Git LFS tracking (`filter=lfs diff=lfs merge=lfs -text`) for 16 binary asset extensions:

| Category | Extensions |
| --- | --- |
| **Images & Textures** | `*.png`, `*.exr`, `*.jpg`, `*.jpeg`, `*.webp` |
| **Audio** | `*.wav`, `*.ogg`, `*.mp3` |
| **3D Models** | `*.glb`, `*.gltf`, `*.blend`, `*.obj`, `*.fbx` |
| **Video** | `*.mp4`, `*.webm`, `*.mkv` |

Before committing any binary asset, verify that all tracked binary files are stored as valid Git LFS pointers (matches `.github/workflows/ci-lfs-check.yml`):

```bash
python3 tools/scripts/check_git_lfs.py
```

---

## 6. Running Headless GUT Unit Tests

Unit tests live in `test/unit/` (`test_*.gd`), are configured by [`.gutconfig.json`](.gutconfig.json), and run in CI via `.github/workflows/code-quality.yml` (`unit-tests` and `fresh-clone-boot-check`) using **GUT `v9.7.1`**.

### Bootstrap GUT & Run Tests (`tools/scripts/run_gut_tests.py`)

Use the cross-platform Python 3 standard-library runner `tools/scripts/run_gut_tests.py` (works on Windows and Linux without installing `requirements.txt`). On a clean checkout without the optional >4GB full asset archive, a single command installs the pinned GUT tag from [`.gut-version`](.gut-version) into gitignored `addons/gut/`, generates excluded asset stubs, imports the project headlessly, and runs the full `test/unit/` suite configured by [`.gutconfig.json`](.gutconfig.json):

```bash
python3 tools/scripts/run_gut_tests.py
```

Subsequent runs detect the installed GUT version in `addons/gut/` and skip re-cloning automatically (pass `--force` to reinstall GUT).

To run a single test file during iteration (for example, `test/unit/test_asset_resolver.gd`):

```bash
python3 tools/scripts/run_gut_tests.py --select test_asset_resolver
```

Add `--skip-import` on repeat runs once `.godot/` is already built (or `--unit-test-name <test_method>` to run one test method):

```bash
python3 tools/scripts/run_gut_tests.py --select test_asset_resolver --skip-import
```

To install GUT without generating excluded asset stubs or running tests:

```bash
python3 tools/scripts/run_gut_tests.py --bootstrap-only
```

### Asset Integrity & Orphan Node Leak Checks

Match the `validate-assets-and-leaks` job in `.github/workflows/code-quality.yml`:

```bash
godot --headless -s res://addons/ci_tools/validate_all_scripts.gd
godot --headless -s res://addons/ci_tools/validate_tool_scripts.gd
godot --headless -s res://addons/ci_tools/validate_assets.gd
godot --headless -s res://addons/ci_tools/validate_leaks.gd
```

---

## 7. Licensing & Attribution for Contributions

- Original first-party contributions to BellaSDK are submitted under the repository's MIT License ([`LICENSE`](LICENSE)), except for `tools/video2mocap/` which is licensed under Apache-2.0.
- If you introduce third-party code, addons, or assets, record their license and attribution in [`THIRD_PARTY_LICENSES.md`](THIRD_PARTY_LICENSES.md) and include the upstream license notice.

---

## 8. Pull Request Checklist

- [ ] `python3 tools/scripts/format_and_lint.py` (or `./tools/scripts/format_and_lint.sh` on Unix), `python3 tools/scripts/check_typed_call_deferred.py`, and `python3 tools/scripts/check_onboarding_docs.py` pass with zero errors.
- [ ] `pre-commit run --all-files` passes (including `check-yaml`, `no-tracked-ignored-files`, and `gitleaks`).
- [ ] `python3 tools/scripts/check_git_lfs.py` passes when binary assets are added or modified.
- [ ] Relevant GUT unit tests in `test/unit/` pass under Godot 4.8.
- [ ] Any new third-party dependencies or assets are documented in [`THIRD_PARTY_LICENSES.md`](THIRD_PARTY_LICENSES.md).
