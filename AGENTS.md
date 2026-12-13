# AGENTS.md

Guidelines for contributors and automated agents working in BellaSDK.

## Engine & CI Version Pin

- **Target Engine**: Godot 4.8 (`project.godot` `config/features` targets `"4.8"`).
- **CI Single Source of Truth**: `.github/actions/setup-godot-env/action.yml` pins the default `godot-version` (`"4.8"`, downloading and caching `4.8-stable` Linux binaries and optional export templates from GitHub releases). All Godot CI workflows (`code-quality.yml`, `ci-build.yml`, `performance_benchmark.yml`, `ci-docs.yml`, and `gut_tests.yml`) invoke `./.github/actions/setup-godot-env` rather than hardcoding engine versions or manual downloads.

## Git LFS Validation

Before committing binary assets (textures, audio, 3D models, videos, or any extension configured with `filter=lfs` in `.gitattributes`), run the Git LFS validator locally:

```bash
python3 tools/scripts/check_git_lfs.py
```

This script verifies that:
- Every tracked regular file matching a `filter=lfs` extension in `.gitattributes` (matched case-insensitively) resolves `filter=lfs` via `git check-attr`.
- Every non-empty tracked binary blob in the Git index is stored as a valid Git LFS v1 pointer rather than a raw binary blob.

## GDScript Formatting & Linting

Install Python tooling (Python 3.11+):

```bash
pip install "gdtoolkit==4.*"
```

Check formatting (uses `.gdformatrc`):

```bash
gdformat --check .
```

Auto-format GDScript files:

```bash
gdformat .
```

Run static linting (uses `.gdlintrc`):

```bash
gdlint .
```

Run all pre-commit checks (including `check-yaml`, `trailing-whitespace`, `end-of-file-fixer`, `gdformat`, and `gdlint` via `.pre-commit-config.yaml`):

```bash
pre-commit run --all-files
```

## Headless GUT Unit Tests

Ensure the GUT addon is installed in `addons/gut` (matching CI if not already present locally):

```bash
git clone --depth 1 --branch v9.7.1 https://github.com/bitwes/Gut.git /tmp/gut
mkdir -p addons
cp -r /tmp/gut/addons/gut addons/
rm -rf /tmp/gut
find addons/gut -type f -name "*.gd" -exec sed -i 's/\bLogger\b/GutLogger/g' {} +
```

Import Godot assets and rebuild the class cache:

```bash
godot --headless --editor --quit-after 200
```

Run the GUT unit test suite (configured by `.gutconfig.json`):

```bash
godot --headless -s res://addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json -gexit -gignore_pause
```

## Headless Performance Benchmark

Rebuild the import cache and UIDs:

```bash
godot --headless --editor --quit-after 200
```

Run the 60 FPS regression and spike gate benchmark:

```bash
godot --headless --rendering-driver opengl3 res://tools/benchmark_main.tscn
```
