# BellaSDK Agent & Developer Guide

Local development, linting, testing, asset/leak validation, export, documentation, benchmark, secret scanning, and Git LFS validation commands for contributors and coding agents working in **BellaSDK**. All commands below match the GitHub Actions CI workflows (`.github/workflows/code-quality.yml`, `.github/workflows/ci-build.yml`, `.github/workflows/ci-docs.yml`, `.github/workflows/ci-lfs-check.yml`, `.github/workflows/performance_benchmark.yml`, and `.github/workflows/secret-scanning.yml`).

## Engine & CI Version Pin

- **Target Engine**: Godot 4.8 (`project.godot` `config/features` targets `"4.8"`).
- **CI Single Source of Truth**: `.godot-version` (`4.8-stable`) is the canonical engine version manifest read by `.github/actions/setup-godot-env/action.yml` (downloading and caching Linux binaries and optional export templates from GitHub releases, with an optional `godot-version` override input). All Godot CI workflows (`code-quality.yml`, `ci-build.yml`, `performance_benchmark.yml`, `ci-docs.yml`, and `gut_tests.yml`) invoke `./.github/actions/setup-godot-env` rather than hardcoding engine versions or manual downloads.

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

## Python Checks (`tools/video2mocap`)

### Setup

Install `tools/video2mocap` in editable mode with the `dev` and `video` extras (Python 3.10+, CI uses Python 3.11):

```bash
cd tools/video2mocap
python -m pip install --upgrade pip
pip install -e ".[dev,video]"
```

### Lint and Unit Tests

Run from `tools/video2mocap`:

```bash
ruff check .
pytest
```

Notes:
- `ruff check .` must exit with code `0` and zero lint violations. Do not weaken `tools/video2mocap/pyproject.toml` or add broad `# noqa` suppressions.
- Blender-dependent tests are automatically skipped when Blender is not installed on the machine.

## 2. Pre-commit Hooks & Workflow Validation

`.pre-commit-config.yaml` runs `gdformat` and `gdlint` inside isolated Python environments pinned to the exact `gdtoolkit` version in `requirements-lint.txt` (excluding `addons/`), along with `trailing-whitespace`, `end-of-file-fixer`, `check-yaml`, `check-added-large-files`, `check-typed-call-deferred`, `no-tracked-ignored-files`, and `gitleaks`.

Install and enable pre-commit hooks:

```bash
pip install pre-commit
pre-commit install
```

Run all hooks across the repository:

```bash
pre-commit run --all-files
```

Validate YAML files (including `.github/workflows/*.yml`) using pre-commit's `check-yaml` hook:

```bash
pre-commit run check-yaml --all-files
```

## 3. Formatting & Linting (CI: `code-quality.yml` -> `lint-and-format`)

Run the full repository formatting and lint check script:

```bash
./tools/scripts/format_and_lint.sh
```

This script verifies that `gdformat` and `gdlint` are installed and match the exact `gdtoolkit` version pinned in `requirements-lint.txt`, then runs:

```bash
# Check GDScript formatting (uses .gdformatrc)
gdformat --check .

# Auto-format GDScript files in place
gdformat .

# Run static linting (uses .gdlintrc)
gdlint .

# Verify typed Callable.call_deferred() usage
python3 tools/scripts/check_typed_call_deferred.py

# Run all pre-commit checks (check-yaml, trailing-whitespace, end-of-file-fixer, gdformat, gdlint, gitleaks, etc.)
pre-commit run --all-files
```

Notes:
- Formatting and lint rules are configured in `.gdformatrc` and `.gdlintrc`. Do not weaken rules or remove `exclude: ^addons/`.
- When updating the `gdtoolkit` pin, update both `requirements-lint.txt` and `.pre-commit-config.yaml` together (enforced by CI).

## 4. Headless GUT Unit Tests (CI: `code-quality.yml` -> `unit-tests`)

CI runs Godot **4.8** (pinned in `.github/actions/setup-godot-env/action.yml`) with the GUT addon installed in `addons/gut/`.

If `addons/gut` is not yet present locally, install unmodified GUT `v9.7.1` into `addons/gut/` (gitignored, matching the `unit-tests` CI job):

```bash
git clone --depth 1 --branch v9.7.1 https://github.com/bitwes/Gut.git /tmp/gut
mkdir -p addons
cp -r /tmp/gut/addons/gut addons/
rm -rf /tmp/gut
```

Import Godot assets and build the script class cache headlessly:

```bash
godot --headless --import
```

Run the full headless GUT unit test suite (configured by `.gutconfig.json`, which runs `test/unit` with error tracking enabled and writes `gut_test_results.xml`):

```bash
godot --headless -s res://addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json -gexit -gignore_pause
```

To run a single test file (e.g., `test/unit/test_foo.gd`):

```bash
godot --headless -s res://addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json -gselect=test_foo -gexit -gignore_pause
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

## 7. Export Preset Checks & Local Headless Godot Exports (CI: `ci-build.yml`)

CI exports using preset names defined in `export_presets.cfg` (`"Linux"` and `"Windows Desktop"`). Verify that the presets exist before running exports or editing `.github/workflows/ci-build.yml`:

```bash
for preset in "Linux" "Windows Desktop"; do
  tr -d '\r' < export_presets.cfg | grep -Fqx "name=\"${preset}\"" || {
    echo "Missing export preset: ${preset}" >&2
    exit 1
  }
done
```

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

## 8. Preparing a Clean Checkout for Headless Godot

Large and WIP assets listed in `.gitignore` are excluded from the repository. On a clean checkout without those local assets, generate minimal stubs strictly for `.gitignore`-matched paths, then build the `.godot` import and class cache:

```bash
# Create stub files strictly for missing .gitignore-matched assets
python3 .github/scripts/create_excluded_asset_stubs.py

# Import assets and build the .godot class cache
godot --headless --import
```

> **Note:** `create_excluded_asset_stubs.py` intentionally skips missing tracked (non-ignored) `.tscn`, `.tres`, and `.gd` files so real broken references are caught rather than masked.

## 9. Asset Integrity & Orphan Node Leak Validation (CI: `code-quality.yml` -> `validate-assets-and-leaks`)

Run the headless Godot validators (matches the `validate-assets-and-leaks` CI job):

```bash
# Validate all .tscn scenes and .tres resources load and instantiate cleanly
godot --headless -s res://addons/ci_tools/validate_assets.gd

# Mount, remove, and free all .tscn scenes and fail on orphan node leaks
godot --headless -s res://addons/ci_tools/validate_leaks.gd
```

Both scripts exit with status `0` on success and status `1` on failure.

## 10. Headless CPU Simulation Benchmark (CI: `performance_benchmark.yml`)

The CI performance gate in `.github/workflows/performance_benchmark.yml` runs a deterministic headless CPU simulation benchmark against `res://tools/stress_test.tscn`. It measures CPU process time (`Performance.TIME_PROCESS`), Jolt Physics step time (`Performance.TIME_PHYSICS_PROCESS`), frame delta, static memory drift, and orphan node count (`Performance.OBJECT_ORPHAN_NODE_COUNT`). GPU and rendering performance are not measured in headless mode.

### Local Reproduction Commands

Run the exact same commands executed in `.github/workflows/performance_benchmark.yml`:

```bash
godot --headless --import
godot --headless res://tools/benchmark_main.tscn
```

To benchmark an alternate scene, pass the optional `--scene=<res://path>` CLI override:

```bash
godot --headless res://tools/benchmark_main.tscn -- --scene=res://tools/stress_test.tscn
```

### Benchmark Report & Exit Codes

- **Report path**: `user://benchmark_report.json` (`~/.local/share/godot/app_userdata/BellaSDK/benchmark_report.json` on Linux).
- **Exit code `0`**: All CPU, physics, frame delta, and orphan node budgets passed.
- **Exit code `1`**: Either the target stress scene was missing/invalid/empty (fail-fast before frame sampling) or one or more performance/orphan budgets were exceeded.

## 11. Secret Scanning (Gitleaks) (CI: `secret-scanning.yml`)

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

## 12. Main Branch Protection Ruleset (Ruleset `18296356`)

The canonical GitHub repository ruleset for `refs/heads/main` (`Main Branch Protection`, ruleset ID `18296356`) is version-controlled in `.github/rulesets/main-branch-protection.json`. It enforces:

- `deletion` (blocks deleting `main`)
- `non_fast_forward` (blocks force-pushes to `main`)
- `required_status_checks` pinned to GitHub Actions (`integration_id: 15368`) for all 9 green pull request checks:
  1. `GDFormat & GDLint Checks` (`.github/workflows/code-quality.yml`)
  2. `Fresh-Clone Headless Boot Check` (`.github/workflows/code-quality.yml`)
  3. `Godot Asset & Leak Validation` (`.github/workflows/code-quality.yml`)
  4. `Python Video2Mocap Lint & Tests` (`.github/workflows/code-quality.yml`)
  5. `check-lfs` (`.github/workflows/ci-lfs-check.yml`)
  6. `Gitleaks Secret Scan` (`.github/workflows/secret-scanning.yml`)
  7. `Headless CPU Simulation Gate` (`.github/workflows/performance_benchmark.yml`)
  8. `Export (linux)` (`.github/workflows/ci-build.yml`)
  9. `Export (windows)` (`.github/workflows/ci-build.yml`)

> **Guardrail:** Do **not** add checks from non-PR workflows such as `.github/workflows/ci-docs.yml` (`push` only) or `.github/workflows/gut_tests.yml` (`workflow_dispatch` only), because those checks never run on pull requests and would deadlock merges.

### Local Validation & Live Drift Audit (Read-Only)

Verify that `.github/rulesets/main-branch-protection.json` is valid and that every required check resolves to an active `pull_request` job targeting `main` in `.github/workflows/`:

```bash
python3 tools/scripts/verify_branch_ruleset.py
```

Compare the version-controlled manifest against live ruleset `18296356` via `gh api`:

```bash
python3 tools/scripts/verify_branch_ruleset.py --check-live
```

### Applying Ruleset `18296356` (Repository Admin Only)

Applying ruleset updates requires repository admin privileges (`Administration: write`). Update existing ruleset `18296356` in place (do not create a second overlapping ruleset):

```bash
gh api \
  --method PUT \
  -H "Accept: application/vnd.github+json" \
  -H "X-GitHub-Api-Version: 2022-11-28" \
  /repos/Neo-DannyDeTour/BellaSDK/rulesets/18296356 \
  --input .github/rulesets/main-branch-protection.json
```

Confirm the effective branch rules on `main` and verify zero drift:

```bash
gh api /repos/Neo-DannyDeTour/BellaSDK/rules/branches/main
python3 tools/scripts/verify_branch_ruleset.py --check-live
```

### Staged Follow-Up: Adding `GUT Headless Unit Tests`

`GUT Headless Unit Tests` (`.github/workflows/code-quality.yml` -> `unit-tests`) is intentionally excluded from the initial required checks list until the headless GUT unit test failure is resolved on `main` (requiring a failing check would deadlock all merges).

**Trigger condition:** Once `GUT Headless Unit Tests` passes reliably on `main`:

1. Add `{"context": "GUT Headless Unit Tests", "integration_id": 15368}` to `required_status_checks` in `.github/rulesets/main-branch-protection.json`.
2. Run `python3 tools/scripts/verify_branch_ruleset.py` to confirm it resolves cleanly.
3. Re-apply ruleset `18296356` with the `gh api --method PUT` command above and verify zero drift with `--check-live`.

## Local UID Repair (Mutating — Local Maintenance Only)

To scan and resave `.tscn` and `.tres` resources to refresh UIDs locally:

```bash
godot --headless -s res://addons/ci_tools/fix_uids.gd
```

> **Warning:** `addons/ci_tools/fix_uids.gd` calls `ResourceSaver.save()` and mutates tracked `.tscn` and `.tres` files on disk. Do **not** add it to read-only pull request CI jobs; run it locally and review `git diff` before committing.
