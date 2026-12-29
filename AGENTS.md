# BellaSDK Agent & Developer Quick Reference

Engine pin: **Godot 4.8** (`.godot-version` + `.godot-checksums` -> `.github/actions/setup-godot-env/action.yml`; opt-in `.godot/imported` cache via `cache-imported-assets` / `import-cache-namespace`: `"clean"` or `"stubbed"`).
Full CI, release, ruleset, benchmark, and export runbook: [docs/CI_AND_DEV_GUIDE.md](docs/CI_AND_DEV_GUIDE.md).

## Core Local Commands (Match CI)
- **Lint & Format**: `./tools/scripts/format_and_lint.sh` (`gdformat --check .`, `gdlint .`, `check_typed_call_deferred.py`, `ruff`) and `python3 tools/scripts/check_pinned_actions.py`. Do not weaken `.gdformatrc` / `.gdlintrc` or remove `exclude: ^addons/`.
- **Script Guardrail Unit Tests**: `python3 -m unittest discover -s test -p "test_*.py" -v`.
- **Pre-commit**: `pre-commit run --all-files` (includes `check-yaml`, `check-pinned-github-actions`, `verify-branch-ruleset`, `gitleaks`).
- **Python (`tools/video2mocap`)**: `ruff check . && ruff format --check . && pytest` (keep `ruff` pinned in parity across `requirements-lint.txt`, `.pre-commit-config.yaml`, `tools/video2mocap/constraints-ci.txt`).
- **GUT Unit Tests**: `python3 tools/scripts/run_gut_tests.py` (`--select <file> --skip-import` for iteration). Validate XML: `python3 .github/scripts/verify_gut_results.py --xml gut_test_results.xml --test-dir test/unit`.
- **Asset & Leak Checks**:
  - `godot --headless -s res://addons/ci_tools/validate_assets.gd`
  - `godot --headless -s res://addons/ci_tools/validate_leaks.gd` (`-- --scene=res://...` for single scene)
- **CPU Benchmark**: `godot --headless res://tools/benchmark_main.tscn` (report: `user://benchmark_report.json`).
- **Git LFS**: `python3 tools/scripts/check_git_lfs.py` before committing binary assets.
- **Secret Scan**: `gitleaks git --pre-commit --redact --staged --verbose --config .gitleaks.toml` (always `--redact`).
- **Clean Checkout Stubs**: `python3 tools/scripts/setup_assets.py --mode stubs && godot --headless --import`.
- **Exports & Artifact Verification**: Presets `"Linux"` and `"Windows Desktop"` in `export_presets.cfg` -> `build/`. Verify locally with `python3 tools/scripts/verify_export_artifacts.py --release-dir ./build` (or `--platform-dir build/BellaSDK_Linux --binary-name BellaSDK.x86_64` for a single platform; checks non-empty binaries/PCKs and runs `audit_export_pck.py`).
- **Release Gate & Publishing**: `python3 tools/scripts/verify_release_gate.py --tag <tag> --commit HEAD` (enforces `origin/main` ancestry + required CI checks); `./tools/scripts/publish_release.sh <tag> ./build` creates draft releases by default (`--publish` to publish immediately, auto-`--prerelease` for hyphenated tags).
- **Branch Ruleset (`18296356`)**: `python3 tools/scripts/verify_branch_ruleset.py` (enforces all 11 PR checks; never add non-PR or fork-skipped utility workflows).
- **Local UID Repair (mutating, never in CI)**: `godot --headless -s res://addons/ci_tools/fix_uids.gd`.
