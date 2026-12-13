# AGENTS.md

Local development, linting, testing, documentation, and Git LFS validation commands for contributors and coding agents working in BellaSDK. All commands below match the GitHub Actions CI workflows (`.github/workflows/code-quality.yml`, `.github/workflows/ci-docs.yml`, and `.github/workflows/ci-lfs-check.yml`).

## 1. Python Environment Setup

Python tool versions are pinned in split requirements files so local environments match CI:
- `requirements-lint.txt` — pinned `gdtoolkit` (`gdformat` and `gdlint`)
- `requirements-docs.txt` — pinned `mkdocs` and `mkdocs-material`
- `requirements.txt` — installs both via `-r`

Recommended setup using a virtual environment (Python 3.11+):

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install --upgrade pip
pip install -r requirements.txt
```

To install only lint or documentation dependencies:

```bash
pip install -r requirements-lint.txt
# or
pip install -r requirements-docs.txt
```

## 2. Pre-commit Hooks

`.pre-commit-config.yaml` runs `gdformat` and `gdlint` inside isolated Python environments pinned to the exact `gdtoolkit` version in `requirements-lint.txt` (excluding `addons/`).

Install and enable pre-commit hooks:

```bash
pip install pre-commit
pre-commit install
```

Run all hooks across the repository:

```bash
pre-commit run --all-files
```

## 3. Formatting & Linting (CI: `code-quality.yml` -> `lint-and-format`)

Run the full repository formatting and lint check script:

```bash
./tools/scripts/format_and_lint.sh
```

This script verifies that `gdformat` and `gdlint` are installed and match the exact `gdtoolkit` version pinned in `requirements-lint.txt`, then runs:

```bash
gdformat --check .
gdlint .
```

To auto-format GDScript files in place before re-running checks:

```bash
gdformat .
```

Notes:
- Formatting and lint rules are configured in `.gdformatrc` and `.gdlintrc`. Do not weaken rules or remove `exclude: ^addons/`.
- When updating the `gdtoolkit` pin, update both `requirements-lint.txt` and `.pre-commit-config.yaml` together (enforced by CI).

## 4. Headless GUT Unit Tests (CI: `code-quality.yml` -> `unit-tests`)

CI runs Godot **4.7.1** with the GUT addon installed in `addons/gut/`.

If `addons/gut` is not yet present locally, install GUT v9.7.1 (matching `.github/workflows/code-quality.yml`):

```bash
git clone --depth 1 --branch v9.7.1 https://github.com/bitwes/Gut.git /tmp/gut
mkdir -p addons
cp -r /tmp/gut/addons/gut addons/
rm -rf /tmp/gut
find addons/gut -type f -name "*.gd" -exec sed -i 's/\bLogger\b/GutLogger/g' {} +
```

Import assets and build the Godot class cache headlessly:

```bash
godot --headless --editor --quit-after 200
```

Run the headless GUT unit test suite:

```bash
godot --headless -s res://addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json -gexit -gignore_pause
```

## 5. Building API Documentation (CI: `ci-docs.yml`)

Ensure documentation dependencies are installed (`pip install -r requirements-docs.txt` or `pip install -r requirements.txt`).

In CI (`.github/workflows/ci-docs.yml`), the workflow generates `docs_md/` and `mkdocs.yml` from GDScript `##` doc comments and then builds the static site into `site/` with:

```bash
python -m mkdocs build
```

## 6. Git LFS Validation (CI: `ci-lfs-check.yml`)

Before committing binary assets (textures, audio, 3D models, videos, or any extension configured with `filter=lfs` in `.gitattributes`), run the Git LFS validator locally:

```bash
python3 tools/scripts/check_git_lfs.py
```

This script verifies that:
- Every tracked regular file matching a `filter=lfs` extension in `.gitattributes` (matched case-insensitively) resolves `filter=lfs` via `git check-attr`.
- Every non-empty tracked binary blob in the Git index is stored as a valid Git LFS v1 pointer rather than a raw binary blob.
