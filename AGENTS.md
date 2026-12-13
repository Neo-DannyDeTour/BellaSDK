# BellaSDK Agent & Developer Guide

Guidelines for contributors and automated agents working in BellaSDK.

## Engine & Tooling Versions

- **Godot Engine**: `4.8` (`4.8-stable` release tag; pass `"4.8"` to `./.github/actions/setup-godot-env` and `gut_tests.yml`, or `"4.8-stable"` in `ci-docs.yml`).
- **Python**: `3.11` with `gdtoolkit==4.*` (`gdformat`, `gdlint`) and `mkdocs`/`mkdocs-material` (see `requirements.txt`).

## Local Verification Commands

Run these commands from the repository root to match CI checks before pushing changes.

### 1. GDScript Formatting (`gdformat`)

Configured via `.gdformatrc` (`line_length: 100`, excludes `.git`, `addons`).

```bash
# Check formatting without modifying files (matches CI)
gdformat --check .

# Auto-format GDScript files in place
gdformat .
```

### 2. GDScript Linting (`gdlint`)

Configured via `.gdlintrc`.

```bash
gdlint .
```

### 3. GUT Headless Unit Tests

Configured via `.gutconfig.json` (discovers `test_*.gd` under `res://test/unit` and outputs `gut_test_results.xml`). Ensure the GUT addon is installed under `addons/gut/`.

```bash
# Pre-import Godot assets and build the class cache
godot --headless --editor --quit-after 200

# Run the GUT suite (matches code-quality.yml)
godot --headless -s res://addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json -gexit -gignore_pause

# Optional: run with debug output (matches gut_tests.yml)
godot --headless -d -s "res://addons/gut/gut_cmdln.gd" -gconfig="res://.gutconfig.json" -gignore_pause=true
```

### 4. Headless 60 FPS Performance Benchmark

Matches `.github/workflows/performance_benchmark.yml`:

```bash
# Generate import cache and UIDs
godot --headless --editor --quit-after 200

# Run the headless performance gate
godot --headless --rendering-driver opengl3 res://tools/benchmark_main.tscn
```

### 5. Pre-Commit & YAML Validation

Configured via `.pre-commit-config.yaml` (`trailing-whitespace`, `end-of-file-fixer`, `check-yaml`, `check-added-large-files`, `gdformat`, `gdlint`).

```bash
pre-commit run --all-files
```

## Git LFS Validation

Before committing binary assets (textures, audio, 3D models, videos, or any extension configured with `filter=lfs` in `.gitattributes`), run the Git LFS validator locally:

```bash
python3 tools/scripts/check_git_lfs.py
```

This script verifies that:
- Every tracked regular file matching a `filter=lfs` extension in `.gitattributes` (matched case-insensitively) resolves `filter=lfs` via `git check-attr`.
- Every non-empty tracked binary blob in the Git index is stored as a valid Git LFS v1 pointer rather than a raw binary blob.
