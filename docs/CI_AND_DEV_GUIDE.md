# BellaSDK CI & Developer Runbook

Full local development, linting, testing, asset/leak validation, export, documentation, benchmark, secret scanning, branch ruleset, and Git LFS commands matching GitHub Actions CI workflows.

## Engine & CI Version Pin

- **Target Engine**: Godot 4.8 (`project.godot` `config/features` targets `"4.8"`).
- **CI Single Source of Truth**: `.godot-version` (`4.8-stable`) and `.godot-checksums` (SHA-512 digests for `Godot_v<version>_linux.x86_64.zip` and `Godot_v<version>_export_templates.tpz`). Both are verified by `.github/actions/setup-godot-env/action.yml` and `Verify Godot Version Sync` in `.github/workflows/code-quality.yml`.
- **CI Imported Asset Caching**: `.github/actions/setup-godot-env/action.yml` supports opt-in `.godot/imported` caching via `cache-imported-assets` (default `"false"`) and `import-cache-namespace` (`"clean"` or `"stubbed"`, default `"clean"`). Cacheable jobs opt in with `"stubbed"` when they run `setup_assets.py --mode stubs` / `create_excluded_asset_stubs.py` (`unit-tests`, `validate-assets-and-leaks`, `performance-gate`, `run-gut-tests`) or `"clean"` for clean checkouts (`export-game`, `build-docs`), while `fresh-clone-boot-check` remains uncached. Local `godot --headless --import` commands remain unchanged.
- **Updating `.godot-version` and `.godot-checksums` together**:

```bash
VERSION="$(tr -d '\r\n' < .godot-version)"
curl -fsSL "https://github.com/godotengine/godot/releases/download/${VERSION}/SHA512-SUMS.txt" \
  | grep -E "  Godot_v${VERSION}_(linux\.x86_64\.zip|export_templates\.tpz)$" \
  > .godot-checksums
```

## 1. Python Environment Setup

Split requirements files match CI pins:
- `requirements-lint.txt` — pinned `gdtoolkit` (`gdformat`, `gdlint`) and `ruff`
- `requirements-docs.txt` — pinned `mkdocs` and `mkdocs-material`
- `requirements.txt` — installs both via `-r`

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install --upgrade pip
pip install -r requirements.txt
```

### Python Checks (`tools/video2mocap`)

```bash
cd tools/video2mocap
pip install -c constraints-ci.txt -e ".[dev,video]"
ruff check .
ruff format --check .
pytest
```

Keep `ruff` in parity across `requirements-lint.txt`, `.pre-commit-config.yaml`, and `tools/video2mocap/constraints-ci.txt`.

## 2. Pre-commit Hooks & Formatting / Linting (`code-quality.yml`)

```bash
pip install pre-commit && pre-commit install
pre-commit run --all-files
pre-commit run check-yaml --all-files
```

Full lint & format script:

```bash
./tools/scripts/format_and_lint.sh
```

Individual commands:

```bash
gdformat --check .
gdformat .
gdlint .
python3 tools/scripts/check_typed_call_deferred.py
python3 tools/scripts/check_pinned_actions.py
ruff check --select E4,E7,E9,F .github/scripts tools/scripts test
python3 -m unittest discover -s test -p "test_*.py" -v
```

Do not weaken `.gdformatrc` / `.gdlintrc` or remove `exclude: ^addons/`.

## 3. Headless GUT Unit Tests (`code-quality.yml` -> `unit-tests`)

```bash
# Full portable unit suite (bootstraps GUT, creates stubs, imports, runs test/unit/)
python3 tools/scripts/run_gut_tests.py

# Single test file / method
python3 tools/scripts/run_gut_tests.py --select test_foo --skip-import
python3 tools/scripts/run_gut_tests.py --select test_foo --unit-test-name <test_method>

# Verify XML results (zero failures, pending, or unloaded scripts)
python3 .github/scripts/verify_gut_results.py --xml gut_test_results.xml --test-dir test/unit

# Bootstrap GUT only (fresh-clone-boot-check)
python3 tools/scripts/run_gut_tests.py --bootstrap-only
python3 tools/scripts/run_gut_tests.py --skip-stubs --select test_asset_resolver
```

### Local Full-Asset Integration Suites

```bash
# Asset-dependent suites only (test/asset_integration/)
godot --headless -s res://addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.asset_integration.json -gexit -gignore_pause

# Both unit + asset integration suites
godot --headless -s res://addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.full.json -gexit -gignore_pause
```

## 4. API Documentation (`ci-docs.yml`)

```bash
python -m mkdocs build
```

## 5. Git LFS Validation (`ci-lfs-check.yml`)

```bash
python3 tools/scripts/check_git_lfs.py
```

## 6. Headless Godot Exports & Releases (`ci-build.yml`)

Verify presets (`"Linux"`, `"Windows Desktop"`):

```bash
for preset in "Linux" "Windows Desktop"; do
  tr -d '\r' < export_presets.cfg | grep -Fqx "name=\"${preset}\"" || {
    echo "Missing export preset: ${preset}" >&2; exit 1;
  }
done
```

Export builds:

```bash
# Linux
mkdir -p build/BellaSDK_Linux
godot --headless --import
godot --headless --export-release "Linux" "build/BellaSDK_Linux/BellaSDK.x86_64"
test -s build/BellaSDK_Linux/BellaSDK.x86_64 && test -s build/BellaSDK_Linux/BellaSDK.pck

# Windows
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

Verify downloaded Linux and Windows release archives and provenance attestations:

```bash
sha256sum -c SHA256SUMS.txt
gh attestation verify BellaSDK_Linux_<tag>.zip --repo UnrealDanny/BellaSDK
gh attestation verify BellaSDK_Windows_<tag>.zip --repo UnrealDanny/BellaSDK
gh attestation verify SHA256SUMS.txt --repo UnrealDanny/BellaSDK
```

> **Note:** Automated releases from `.github/workflows/ci-build.yml` publish both `SHA256SUMS.txt` and SLSA build provenance attestations (opened as drafts for maintainer review). Manual releases created via `tools/scripts/publish_release.sh` include `SHA256SUMS.txt` checksums without CI provenance attestations.

## 7. Clean Checkout Stubs

```bash
python3 tools/scripts/setup_assets.py --mode stubs
godot --headless --import
```

Reversible via `python3 tools/scripts/setup_assets.py --mode reset`.

## 8. Asset Integrity & Orphan Node Leak Validation (`code-quality.yml`)

```bash
godot --headless -s res://addons/ci_tools/validate_assets.gd
godot --headless -s res://addons/ci_tools/validate_leaks.gd

# Targeted leak debugging (allowlist: addons/ci_tools/validate_leaks_allowlist.json)
godot --headless -s res://addons/ci_tools/validate_leaks.gd -- --scene=res://triggers/killfield.tscn
godot --headless -s res://addons/ci_tools/validate_leaks.gd -- --dir=res://triggers
godot --headless -s res://addons/ci_tools/validate_leaks.gd -- \
  --scene=res://player/player.tscn --process-frames=3 --physics-frames=2 --settle-frames=5 --no-allowlist
```

## 9. Headless CPU Simulation Benchmark (`performance_benchmark.yml`)

```bash
python3 .github/scripts/create_excluded_asset_stubs.py
godot --headless --import
godot --headless res://tools/benchmark_main.tscn
# Optional alternate scene:
godot --headless res://tools/benchmark_main.tscn -- --scene=res://tools/stress_test.tscn
```

- Report: `user://benchmark_report.json` (`~/.local/share/godot/app_userdata/BellaSDK/benchmark_report.json`).
- Zero tolerance for startup/scene errors or `orphan_nodes > 0`.

## 10. Secret Scanning (`secret-scanning.yml`)

Always pass `--redact`:

```bash
pre-commit run gitleaks --all-files
gitleaks git --pre-commit --redact --staged --verbose --config .gitleaks.toml
gitleaks git --config .gitleaks.toml --redact --verbose --exit-code 1 --log-opts="origin/main..HEAD" .
gitleaks git --config .gitleaks.toml --redact --verbose --exit-code 1 --log-opts="-1 HEAD" .
```

## 11. Main Branch Protection Ruleset (`18296356`)

Manifest: `.github/rulesets/main-branch-protection.json` (enforces `deletion`, `non_fast_forward`, and all 11 `required_status_checks` pinned to GitHub Actions `integration_id: 15368`):

- **Offline PR & Pre-Commit Manifest Audit**: `GDFormat & GDLint Checks` in `.github/workflows/code-quality.yml` (`Audit Main Branch Protection Ruleset Manifest (Offline)`) and the local `verify-branch-ruleset` pre-commit hook run `python3 tools/scripts/verify_branch_ruleset.py` under `contents: read` so fork pull requests pass without repository secrets.
- **Automated Live Drift Audit**: `.github/workflows/branch-ruleset-drift.yml` (non-PR workflow triggered on `push` to `main` touching `.github/rulesets/main-branch-protection.json` or `.github/workflows/*.yml`, daily `schedule`, and `workflow_dispatch`) runs `python3 tools/scripts/verify_branch_ruleset.py --check-live` under `permissions: contents: read` using the read-only `RULESET_AUDIT_TOKEN` repository secret (`Administration: Read` fine-grained PAT or GitHub App token — never `Administration: Write`). `--check-live` verifies both live ruleset `18296356` (`/repos/Neo-DannyDeTour/BellaSDK/rulesets/18296356`) and effective branch rules (`/repos/Neo-DannyDeTour/BellaSDK/rules/branches/main`).

Required pull request status checks:

1. `GDFormat & GDLint Checks` (`.github/workflows/code-quality.yml`)
2. `Fresh-Clone Headless Boot Check` (`.github/workflows/code-quality.yml`)
3. `GUT Headless Unit Tests` (`.github/workflows/code-quality.yml`)
4. `Godot Asset & Leak Validation` (`.github/workflows/code-quality.yml`)
5. `Python Video2Mocap Lint & Tests` (`.github/workflows/code-quality.yml`)
6. `API Docs Generator Tests & MkDocs Build` (`.github/workflows/code-quality.yml`)
7. `check-lfs` (`.github/workflows/ci-lfs-check.yml`)
8. `Gitleaks Secret Scan` (`.github/workflows/secret-scanning.yml`)
9. `Headless CPU Simulation Gate` (`.github/workflows/performance_benchmark.yml`)
10. `Export (linux)` (`.github/workflows/ci-build.yml`)
11. `Export (windows)` (`.github/workflows/ci-build.yml`)

> **Guardrail:** Never add checks from non-PR workflows (`ci-docs.yml`, `gut_tests.yml`, `branch-ruleset-drift.yml`) or fork-skipped utility jobs (`label` in `.github/workflows/pr-labeler.yml`, excluded via `EXCLUDED_NON_GATING_CHECKS` in `tools/scripts/verify_branch_ruleset.py`).

```bash
# Offline manifest validation & unit tests (no GitHub API token required):
python3 tools/scripts/verify_branch_ruleset.py
python3 -m unittest discover -s test -p "test_verify_branch_ruleset.py" -v

# Live drift audit (verifies ruleset 18296356 and effective rules on main; requires gh auth or GH_TOKEN with Administration: Read):
python3 tools/scripts/verify_branch_ruleset.py --check-live

# Apply (admin only — never automated from CI):
gh api --method PUT \
  -H "Accept: application/vnd.github+json" \
  -H "X-GitHub-Api-Version: 2022-11-28" \
  /repos/Neo-DannyDeTour/BellaSDK/rulesets/18296356 \
  --input .github/rulesets/main-branch-protection.json

# Verify live rules after apply:
gh api /repos/Neo-DannyDeTour/BellaSDK/rules/branches/main
python3 tools/scripts/verify_branch_ruleset.py --check-live
```

## 12. Local UID Repair (Mutating — Local Only)

```bash
godot --headless -s res://addons/ci_tools/fix_uids.gd
```
