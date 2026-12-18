# BellaSDK Agent & Contributor Guide

This guide documents the local verification commands that mirror CI so contributors and coding agents run the same checks against the same Godot engine version.

## Godot Engine Version

- The single pinned Godot release for CI is stored in `.godot-version` at the repository root (using `major.minor.patch` semver format, e.g. `4.8.0`).
- Every Godot workflow (`code-quality.yml`, `ci-build.yml`, `performance_benchmark.yml`, `ci-docs.yml`, and `gut_tests.yml`) installs and caches Godot through `.github/actions/setup-godot-env`, which reads `.godot-version` automatically when `godot-version` is omitted (mapping `.0` patch versions like `4.8.0` to the `4.8-stable` GitHub release).
- When upgrading Godot, update both `project.godot` (`config/features`) and `.godot-version`, then run the parity check below.

### Check Godot Version Parity

Verifies that the `major.minor` prefix in `.godot-version` matches `config/features` in `project.godot`:

```bash
python3 tools/check_godot_version.py
```

## Git LFS Validation

Before committing binary assets (textures, audio, 3D models, videos, or any extension configured with `filter=lfs` in `.gitattributes`), run the Git LFS validator locally:

```bash
python3 tools/scripts/check_git_lfs.py
```

This script verifies that:
- Every tracked regular file matching a `filter=lfs` extension in `.gitattributes` (matched case-insensitively) resolves `filter=lfs` via `git check-attr`.
- Every non-empty tracked binary blob in the Git index is stored as a valid Git LFS v1 pointer rather than a raw binary blob.

## GDScript Formatting & Linting

Install GDToolkit (Python 3.11+ recommended):

```bash
pip install "gdtoolkit==4.*"
```

Check formatting (uses `.gdformatrc`, matches `lint-and-format` in `.github/workflows/code-quality.yml`):

```bash
gdformat --check .
```

To auto-format GDScript files in place:

```bash
gdformat .
```

Run static linting (uses `.gdlintrc`, matches `lint-and-format` in `.github/workflows/code-quality.yml`):

```bash
gdlint .
```

## Workflow & Config Validation

Run all pre-commit checks (including `check-yaml`, `trailing-whitespace`, `end-of-file-fixer`, `gdformat`, and `gdlint` via `.pre-commit-config.yaml`):

```bash
pre-commit run --all-files
```

Or validate YAML files (including `.github/workflows/*.yml`) specifically:

```bash
pre-commit run check-yaml --all-files
```

## Export Preset Checks

CI exports using preset names defined in `export_presets.cfg` (`"Linux"` and `"Windows Desktop"`). Verify that the presets exist before running exports or editing `.github/workflows/ci-build.yml`:

```bash
for preset in "Linux" "Windows Desktop"; do
  tr -d '\r' < export_presets.cfg | grep -Fqx "name=\"${preset}\"" || {
    echo "Missing export preset: ${preset}" >&2
    exit 1
  }
done
```

## Local Headless Godot Exports

Export outputs are written under `build/`, which is ignored by `.gitignore`. Create the target directory first, then run `godot --headless --export-release`:

### Linux

```bash
mkdir -p build/BellaSDK_Linux
godot --headless --export-release "Linux" "build/BellaSDK_Linux/BellaSDK.x86_64"
```

### Windows

```bash
mkdir -p build/BellaSDK_Windows
godot --headless --export-release "Windows Desktop" "build/BellaSDK_Windows/BellaSDK.exe"
```

## GUT Headless Unit Tests

Matches the `unit-tests` job in `.github/workflows/code-quality.yml`. Ensure `godot` on your `PATH` matches `.godot-version` and the GUT addon is installed in `addons/gut` (matching CI if not already present locally):

```bash
git clone --depth 1 --branch v9.7.1 https://github.com/bitwes/Gut.git /tmp/gut
mkdir -p addons
cp -r /tmp/gut/addons/gut addons/
rm -rf /tmp/gut
find addons/gut -type f -name "*.gd" -exec sed -i 's/\bLogger\b/GutLogger/g' {} +
```

1. Pre-import assets and build the Godot class cache:

```bash
godot --headless --editor --quit-after 200
```

2. Run the GUT test suite (configured by `.gutconfig.json`):

```bash
godot --headless -s res://addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json -gexit -gignore_pause
```

## Performance Benchmark (60 FPS Gate)

Matches the `performance-gate` job in `.github/workflows/performance_benchmark.yml`:

1. Generate the import cache and UIDs (if not already up to date):

```bash
godot --headless --editor --quit-after 200
```

2. Run the headless 60 FPS regression and spike gate benchmark:

```bash
godot --headless --rendering-driver opengl3 res://tools/benchmark_main.tscn
```
