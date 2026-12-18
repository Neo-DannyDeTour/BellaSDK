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

## Secret Scanning (Gitleaks)

Secret scanning is enforced locally via `.pre-commit-config.yaml` and in CI via `.github/workflows/secret-scanning.yml`. Both load `.gitleaks.toml`, which extends the default Gitleaks ruleset (`useDefault = true`) and allowlists Godot scene/resource files (`.tscn`, `.tres`, `.res`).

Always pass `--redact` when running Gitleaks so raw secret values are never printed in terminal output or logs.

### Pre-commit Hook

Install the Git pre-commit hook once per clone:

```bash
pre-commit install
```

Run the Gitleaks pre-commit hook on staged changes:

```bash
pre-commit run gitleaks
```

Run the Gitleaks pre-commit hook via `--all-files` (matches standard pre-commit invocations; the official `gitleaks` hook scans staged Git changes):

```bash
pre-commit run gitleaks --all-files
```

### Direct Gitleaks CLI Scans (Matching CI)

Scan staged changes before committing:

```bash
gitleaks git --pre-commit --redact --staged --verbose --config .gitleaks.toml
```

Scan the commit range of your current branch against `origin/main` (matches CI `pull_request` scans):

```bash
gitleaks git --config .gitleaks.toml --redact --verbose --exit-code 1 --log-opts="origin/main..HEAD" .
```

Scan the latest commit (matches CI `workflow_dispatch` scans):

```bash
gitleaks git --config .gitleaks.toml --redact --verbose --exit-code 1 --log-opts="-1 HEAD" .
```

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

Run all pre-commit checks (including `check-yaml`, `trailing-whitespace`, `end-of-file-fixer`, `gdformat`, `gdlint`, and `gitleaks` via `.pre-commit-config.yaml`):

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
