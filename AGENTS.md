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

## Headless Import and GUT Unit Tests

1. Install unmodified GUT `v9.7.1` into `addons/gut/` (gitignored):

```bash
git clone --depth 1 --branch v9.7.1 https://github.com/bitwes/Gut.git /tmp/gut
mkdir -p addons
cp -r /tmp/gut/addons/gut addons/
rm -rf /tmp/gut
```

2. Import Godot assets and build the script class cache headlessly:

```bash
godot --headless --import
```

3. Run the full GUT unit test suite (configured by `.gutconfig.json`, which runs `test/unit` with error tracking enabled and writes `gut_test_results.xml`):

```bash
godot --headless -s res://addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json -gexit -gignore_pause
```

To run a single test file (e.g., `test/unit/test_foo.gd`):

```bash
godot --headless -s res://addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json -gselect=test_foo -gexit -gignore_pause
```

Note: In environments without excluded/LFS assets checked out locally, generate placeholder asset stubs using the inline Python stub step in `.github/workflows/code-quality.yml` before running `godot --headless --import`.

## Headless Performance Benchmark

Rebuild the import cache and UIDs:

```bash
godot --headless --editor --quit-after 200
```

Run the 60 FPS regression and spike gate benchmark:

```bash
godot --headless --rendering-driver opengl3 res://tools/benchmark_main.tscn
```
