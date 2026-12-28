# BellaSDK Agent & Developer Guide

Local development, linting, testing, asset/leak validation, export, documentation, benchmark, secret scanning, and Git LFS validation commands for contributors and coding agents working in **BellaSDK**. All commands below match the GitHub Actions CI workflows (`.github/workflows/code-quality.yml`, `.github/workflows/ci-build.yml`, `.github/workflows/ci-docs.yml`, `.github/workflows/ci-lfs-check.yml`, `.github/workflows/performance_benchmark.yml`, and `.github/workflows/secret-scanning.yml`).

## Engine & CI Version Pin

- **Target Engine**: Godot 4.8 (`project.godot` `config/features` targets `"4.8"`).
- **CI Single Source of Truth**: `.godot-version` (`4.8-stable`) is the canonical engine version manifest and `.godot-checksums` pins the official SHA-512 digests for `Godot_v<version>_linux.x86_64.zip` and `Godot_v<version>_export_templates.tpz`. Both manifests are read and verified by `.github/actions/setup-godot-env/action.yml` (which checks downloaded archives via `sha512sum -c -` before extraction/execution, with optional `godot-version`, `binary-sha512`, and `templates-sha512` override inputs) and checked for parity by `Verify Godot Version Sync` in `.github/workflows/code-quality.yml`. All Godot CI workflows (`code-quality.yml`, `ci-build.yml`, `performance_benchmark.yml`, `ci-docs.yml`, and `gut_tests.yml`) invoke `./.github/actions/setup-godot-env` rather than hardcoding engine versions or manual downloads.
- **Updating `.godot-version` and `.godot-checksums` together**: When bumping the pinned Godot version, update `.godot-version` and refresh `.godot-checksums` from the official release `SHA512-SUMS.txt` (or locally downloaded archives via `sha512sum`):

```bash
VERSION="$(tr -d '\r\n' < .godot-version)"
curl -fsSL "https://github.com/godotengine/godot/releases/download/${VERSION}/SHA512-SUMS.txt" \
  | grep -E "  Godot_v${VERSION}_(linux\.x86_64\.zip|export_templates\.tpz)$" \
  > .godot-checksums
# Or compute locally after downloading both archives:
# sha512sum "Godot_v${VERSION}_linux.x86_64.zip" "Godot_v${VERSION}_export_templates.tpz" > .godot-checksums
```

## 1. Python Environment Setup

Python tool versions are pinned in split requirements files so local environments match CI:
- `requirements-lint.txt` — pinned `gdtoolkit` (`gdformat` and `gdlint`) and `ruff`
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

Install `tools/video2mocap` in editable mode with the `dev` and `video` extras using `constraints-ci.txt` to pin `ruff` and `pytest` to the exact CI versions (Python 3.10+, CI uses Python 3.11):

```bash
cd tools/video2mocap
python -m pip install --upgrade pip
pip install -c constraints-ci.txt -e ".[dev,video]"
```

### Lint and Unit Tests

Run from `tools/video2mocap`:

```bash
ruff check .
ruff format --check .
pytest
```

Notes:
- Both `ruff check .` and `ruff format --check .` must exit with code `0` with zero lint or formatting violations. Do not weaken `tools/video2mocap/pyproject.toml` or add broad `# noqa` suppressions.
- `tools/video2mocap/constraints-ci.txt` pins `ruff` (kept in exact parity with `requirements-lint.txt` and `.pre-commit-config.yaml`) and `pytest` for deterministic CI runs.
- Blender-dependent tests are automatically skipped when Blender is not installed on the machine.

## 2. Pre-commit Hooks & Workflow Validation

`.pre-commit-config.yaml` runs `gdformat` and `gdlint` inside isolated Python environments pinned to the exact `gdtoolkit` version in `requirements-lint.txt` (excluding `addons/`), `ruff-check` and `ruff-format` on `tools/video2mocap/` plus `ruff-check-scripts` (`--select E4,E7,E9,F`) on `.github/scripts/`, `tools/scripts/`, and `test/` pinned to the exact `ruff` version in `requirements-lint.txt`, along with `trailing-whitespace`, `end-of-file-fixer`, `check-yaml`, `check-added-large-files`, `check-typed-call-deferred`, `no-tracked-ignored-files`, and `gitleaks`.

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

This script verifies that `gdformat`, `gdlint`, and `ruff` are installed and match the exact versions pinned in `requirements-lint.txt`, then runs:

```bash
# Check GDScript formatting (uses .gdformatrc)
gdformat --check .

# Auto-format GDScript files in place
gdformat .

# Run static linting (uses .gdlintrc)
gdlint .

# Verify typed Callable.call_deferred() usage
python3 tools/scripts/check_typed_call_deferred.py

# Lint Python repository and CI scripts
ruff check --select E4,E7,E9,F .github/scripts tools/scripts test

# Run all pre-commit checks (check-yaml, trailing-whitespace, end-of-file-fixer, gdformat, gdlint, ruff, gitleaks, etc.)
pre-commit run --all-files
```

Notes:
- Formatting and lint rules are configured in `.gdformatrc` and `.gdlintrc`. Do not weaken rules or remove `exclude: ^addons/`.
- When updating the `gdtoolkit` or `ruff` pin, update `requirements-lint.txt`, `.pre-commit-config.yaml`, and (for `ruff`) `tools/video2mocap/constraints-ci.txt` together (enforced by CI).

## 4. Headless GUT Unit Tests (CI: `code-quality.yml` -> `unit-tests`)

CI runs Godot **4.8** (pinned in `.godot-version`) with the GUT addon (pinned in `.gut-version`) installed into gitignored `addons/gut/`.

Use the cross-platform Python 3 standard-library runner `tools/scripts/run_gut_tests.py` (works on Windows and Linux without installing `requirements.txt`). On a clean clone, a single command installs the pinned GUT tag into `addons/gut/`, generates excluded asset stubs (see [Section 8: Preparing a Clean Checkout for Headless Godot](#8-preparing-a-clean-checkout-for-headless-godot)), imports the project headlessly, and runs the full `test/unit/` suite configured by `.gutconfig.json` (which enables error tracking and writes `gut_test_results.xml`):

```bash
python3 tools/scripts/run_gut_tests.py
```

Subsequent runs detect the installed GUT version in `addons/gut/` and skip re-cloning automatically (pass `--force` to reinstall GUT).

To run a single test file during iteration (e.g., `test/unit/test_foo.gd`):

```bash
python3 tools/scripts/run_gut_tests.py --select test_foo
```

Add `--skip-import` on repeat runs once `.godot/` is already built, or `--unit-test-name <test_method>` to run one test method.

CI then validates `gut_test_results.xml` for zero failures, pending tests, or unloaded scripts:

```bash
python3 .github/scripts/verify_gut_results.py --xml gut_test_results.xml --test-dir test/unit
```

To bootstrap GUT without generating excluded asset stubs (matching the `fresh-clone-boot-check` CI job):

```bash
# Install pinned GUT into addons/gut/ only (does not require Godot or create stubs)
python3 tools/scripts/run_gut_tests.py --bootstrap-only

# Or run targeted fallback tests without generating excluded asset stubs
python3 tools/scripts/run_gut_tests.py --skip-stubs --select test_asset_resolver
```

#### Local Full-Asset Integration Suites (Maintainers with Full Assets)

Asset-dependent suites (GLB/OGV hierarchies, mannequin rigs, gitignored `assets/weapons` scripts, and optional `addons/humanizer` integration) live in `test/asset_integration/`.

Run only the asset-dependent integration suites locally:

```bash
godot --headless -s res://addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.asset_integration.json -gexit -gignore_pause
```

Run **both** portable unit suites (`res://test/unit`) and full-asset integration suites (`res://test/asset_integration`) together before release with one command:

```bash
godot --headless -s res://addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.full.json -gexit -gignore_pause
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

Export outputs are written under `build/`, which is ignored by `.gitignore`. Create the target directory first, run `godot --headless --import` to populate `.godot/` import and class caches, run `godot --headless --export-release`, and verify that both the target binary and `BellaSDK.pck` exist and are non-empty:

### Linux

```bash
mkdir -p build/BellaSDK_Linux
godot --headless --import
godot --headless --export-release "Linux" "build/BellaSDK_Linux/BellaSDK.x86_64"
test -s build/BellaSDK_Linux/BellaSDK.x86_64 && test -s build/BellaSDK_Linux/BellaSDK.pck
```

### Windows

```bash
mkdir -p build/BellaSDK_Windows
godot --headless --import
godot --headless --export-release "Windows Desktop" "build/BellaSDK_Windows/BellaSDK.exe"
test -s build/BellaSDK_Windows/BellaSDK.exe && test -s build/BellaSDK_Windows/BellaSDK.pck
```

### Release Gate, Draft/Prerelease Publishing, Checksum & Provenance Verification

All automated tag releases in `.github/workflows/ci-build.yml` (`verify-release-gate` -> `create-release`) and manual releases via `tools/scripts/publish_release.sh` are gated by `tools/scripts/verify_release_gate.py`:

- Verifies via `git merge-base --is-ancestor` that the target commit is an ancestor of `origin/main` (after fetching `origin/main`).
- Reads required status check contexts from `.github/rulesets/main-branch-protection.json`, excludes `Export (linux)` and `Export (windows)` (which run inside `.github/workflows/ci-build.yml`), and confirms every remaining required check completed with `success` on the tagged commit SHA.
- Automatically marks hyphenated SemVer pre-release tags (for example `v0.6.0-rc1` or `v1.0.0-beta.1`) as prereleases (`prerelease: true` / `--prerelease`), while stable tags (such as `v0.6.0`) remain production releases.
- Opens GitHub Releases as **drafts** by default (`draft: true` in `ci-build.yml`; `--draft` in `publish_release.sh`) so a maintainer can review notes, checksums, and artifacts before publishing to players.

Run the release gate check locally before tagging or publishing:

```bash
python3 tools/scripts/verify_release_gate.py --tag v0.6.0 --commit HEAD
```

Manual release publishing with `tools/scripts/publish_release.sh` runs the release gate by default, passes `--draft`, and adds `--prerelease` automatically for hyphenated version tags:

```bash
# Default: verifies origin/main ancestry + required CI checks and creates a draft release
./tools/scripts/publish_release.sh v0.6.0 ./build

# Override flags (optional):
#   --publish         Publish immediately instead of creating a draft release
#   --commit <ref>    Verify a specific commit SHA or tag ref (defaults to <version-tag> if present locally, else HEAD)
#   --skip-gate       Skip origin/main ancestry and required CI check verification
./tools/scripts/publish_release.sh --publish v0.6.0 ./build
```

Validate `.github/workflows/ci-build.yml`, `tools/scripts/publish_release.sh`, and the release gate unit tests before committing changes:

```bash
pre-commit run check-yaml --all-files
python3 tools/scripts/verify_branch_ruleset.py
bash -n tools/scripts/publish_release.sh
python3 -m unittest discover -s tools/scripts/tests -p "test_verify_release_gate.py" -v
```

Verify downloaded Linux and Windows release archives against `SHA256SUMS.txt`:

```bash
sha256sum -c SHA256SUMS.txt
```

Verify GitHub SLSA build provenance attestations for CI-published release artifacts:

```bash
gh attestation verify BellaSDK_Linux_<tag>.zip --repo UnrealDanny/BellaSDK
gh attestation verify BellaSDK_Windows_<tag>.zip --repo UnrealDanny/BellaSDK
gh attestation verify SHA256SUMS.txt --repo UnrealDanny/BellaSDK
```

> **Note:** Automated releases from `.github/workflows/ci-build.yml` publish both `SHA256SUMS.txt` and SLSA build provenance attestations (opened as drafts for maintainer review). Manual releases created via `tools/scripts/publish_release.sh` include `SHA256SUMS.txt` checksums without CI provenance attestations.

## 8. Preparing a Clean Checkout for Headless Godot

Large and WIP assets listed in `.gitignore` are excluded from the repository. On a clean checkout without those local assets, generate minimal stubs strictly for `.gitignore`-matched paths, then build the `.godot` import and class cache:

```bash
# Create stub files for missing .gitignore-matched assets and unresolved LFS pointers
python3 tools/scripts/setup_assets.py --mode stubs

# Import assets and build the .godot class cache
godot --headless --import
```

> **Note:** `tools/scripts/setup_assets.py --mode stubs` intentionally skips missing tracked (non-ignored) `.tscn`, `.tres`, and `.gd` files so real broken references are caught rather than masked, and marks stubbed tracked LFS pointers with `--skip-worktree` (reversible via `--mode reset`).

## 9. Asset Integrity & Orphan Node Leak Validation (CI: `code-quality.yml` -> `validate-assets-and-leaks`)

Run the headless Godot validators (matches the `validate-assets-and-leaks` CI job):

```bash
# Validate all .tscn scenes and .tres resources load and instantiate cleanly
godot --headless -s res://addons/ci_tools/validate_assets.gd

# Mount each .tscn scene with current_scene set, advance process/physics ticks,
# tear down, settle, and fail on unallowed orphan, root-child, object, or resource leaks
godot --headless -s res://addons/ci_tools/validate_leaks.gd
```

`validate_leaks.gd` performs a warmup pass followed by a measured pass on each scene: it assigns `SceneTree.current_scene`, advances `process_frame` and `physics_frame` ticks, restores/clears `current_scene`, removes and frees the scene, awaits settle frames, and compares `root.get_child_count()`, `Performance.OBJECT_ORPHAN_NODE_COUNT`, `Performance.OBJECT_COUNT`, and `Performance.OBJECT_RESOURCE_COUNT` (accounting for `project.godot` autoloads). On failure it prints `Node.print_orphan_nodes()` for orphan leaks and lists the names and types of any unexpected `root` children left behind.

### Targeted Leak Validation & Baseline Allowlist

Pass optional CLI flags after `--` to debug a single scene, scan a subdirectory, tune frame counts, or bypass the tracked baseline allowlist (`addons/ci_tools/validate_leaks_allowlist.json`):

```bash
# Validate a single scene
godot --headless -s res://addons/ci_tools/validate_leaks.gd -- --scene=res://triggers/killfield.tscn

# Validate all scenes under a directory
godot --headless -s res://addons/ci_tools/validate_leaks.gd -- --dir=res://triggers

# Override tick/settle counts or bypass the baseline allowlist
godot --headless -s res://addons/ci_tools/validate_leaks.gd -- \
  --scene=res://player/player.tscn --process-frames=3 --physics-frames=2 --settle-frames=5 --no-allowlist
```

Both scripts exit with status `0` on success and status `1` on failure.

## 10. Headless CPU Simulation Benchmark (CI: `performance_benchmark.yml`)

The CI performance gate in `.github/workflows/performance_benchmark.yml` runs a deterministic headless CPU simulation benchmark against `res://tools/stress_test.tscn`. It brackets the stress scene (or any `--scene=` override) with pre-pass and post-pass priority sentinel nodes to measure per-frame monotonic microsecond (`Time.get_ticks_usec()`) CPU process duration, physics step duration, and frame delta over 1,200 frames after 120 warm-up frames. It also records 1 Hz engine monitors (`Performance.TIME_PROCESS` and `Performance.TIME_PHYSICS_PROCESS`) once per second as informational telemetry, alongside static memory drift and orphan node count (`Performance.OBJECT_ORPHAN_NODE_COUNT`). GPU and rendering performance are not measured in headless mode.

### Local Reproduction Commands

Run the exact same stub, import, and benchmark commands executed in `.github/workflows/performance_benchmark.yml`:

```bash
python3 .github/scripts/create_excluded_asset_stubs.py
godot --headless --import
godot --headless res://tools/benchmark_main.tscn
```

To benchmark an alternate scene, pass the optional `--scene=<res://path>` CLI override:

```bash
godot --headless res://tools/benchmark_main.tscn -- --scene=res://tools/stress_test.tscn
```

### Benchmark Report, Thresholds & Exit Codes

- **Report path**: `user://benchmark_report.json` (`~/.local/share/godot/app_userdata/BellaSDK/benchmark_report.json` on Linux).
- **Thresholds**: Gates on outlier-tolerant `p95` and `p99` percentile budgets plus bounded multi-frame spike count (`<= 12`) and consecutive spike streaks (`<= 3`) above `20.0 ms`, while keeping strict zero-tolerance failures for startup/scene errors and any `orphan_nodes > 0`.
- **CI confirmation retry**: `.github/workflows/performance_benchmark.yml` performs at most one confirmation retry when the benchmark exits non-zero solely due to a `timing_budget` failure (`orphan_nodes == 0` and `samples_evaluated > 0`), and fails immediately without retry on `startup` or `orphan_nodes` failures.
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
