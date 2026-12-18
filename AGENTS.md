# AGENTS.md

Guidelines and local verification commands for contributors and automated agents working in **BellaSDK** (Godot 4.7.1).

## GDScript Formatting & Linting

Run these before committing any `.gd` changes (matches `.github/workflows/code-quality.yml` and `.pre-commit-config.yaml`):

```bash
gdformat --check .
gdlint .
```

To auto-format GDScript files in place:

```bash
gdformat .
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

## Workflow & Config Validation

Validate YAML files (including `.github/workflows/*.yml`) using pre-commit's `check-yaml` hook:

```bash
pre-commit run check-yaml --all-files
```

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

When running the GUT unit test suite in a clean checkout without gitignored binary assets, install GUT `v9.7.1` unmodified, generate minimal format-valid asset stubs, import assets into `.godot/`, and execute GUT headlessly (matching `.github/actions/setup-gut-env/action.yml` and `.github/workflows/code-quality.yml`):

1. Ensure GUT `v9.7.1` is installed unmodified in `addons/gut`:

```bash
git clone --depth 1 --branch v9.7.1 https://github.com/bitwes/Gut.git /tmp/gut
mkdir -p addons
cp -r /tmp/gut/addons/gut addons/
rm -rf /tmp/gut
```

2. Validate the stub generator unit tests:

```bash
python3 -m unittest tools/scripts/test_generate_ci_asset_stubs.py
```

3. Generate stub files for missing excluded assets:

```bash
python3 tools/scripts/generate_ci_asset_stubs.py
```

4. Import Godot assets and build the script class cache:

```bash
godot --headless --import
```

5. Run the GUT unit test suite (configured by `.gutconfig.json`):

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
