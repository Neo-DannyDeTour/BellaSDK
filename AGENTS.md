# BellaSDK Agent & Developer Quick Reference

Engine pin: **Godot 4.8** (`.godot-version` + `.godot-checksums` -> `.github/actions/setup-godot-env/action.yml`; opt-in `.godot/imported` cache via `cache-imported-assets` / `import-cache-namespace`: `"clean"` or `"stubbed"`).
Full CI, release, ruleset, benchmark, and export runbook: [docs/CI_AND_DEV_GUIDE.md](docs/CI_AND_DEV_GUIDE.md).

## Core Local Commands (Match CI)
- **Unified Lint, Guardrails & Script Tests (`lint-and-format`)**: `python3 tools/scripts/format_and_lint.py` (or `./tools/scripts/format_and_lint.sh`; pass `--skip-tests` for fast lint-only iteration). Runs the exact `GDFormat & GDLint Checks` CI suite: `gdtoolkit`/`ruff` version & pin parity, `git ls-files -ci --exclude-standard` (tracked ignored files), `gdformat --check .`, `gdlint .`, `ruff check --select E4,E7,E9,F`, all 15 static guardrails (Godot version sync, docs drift, onboarding docs, typed `call_deferred`, screen-texture mipmaps, autoload method/signal/lookup guards, translation keys & UI coverage, pinned GitHub Actions, typed signals, portability, deprecated `Image.create`, branch ruleset), and all 4 Python unit test suites (`tools/scripts/tests/test_check_{dynamic_autoload_lookups,ui_translations,typed_call_deferred}.py` + `test/test_*.py`). Do not weaken `.gdformatrc` / `.gdlintrc` or remove `exclude: ^addons/`.
- **Script Guardrail Unit Tests (standalone)**: `python3 -m unittest discover -s test -p "test_*.py" -v` and `python3 -m unittest discover -s tools/scripts/tests -p "test_*.py" -v`.
- **Pre-commit**: `pre-commit run --all-files` (includes `check-yaml`, all 15 static guardrails, `no-tracked-ignored-files`, `ruff`, `gitleaks`).
- **Python (`tools/video2mocap`)**: `ruff check . && ruff format --check . && pytest -W error::ResourceWarning --cov=video2mocap --cov-report=term-missing --cov-fail-under=75` (keep `ruff` pinned in parity across `requirements-lint.txt`, `.pre-commit-config.yaml`, `tools/video2mocap/constraints-ci.txt`).
- **GUT Unit Tests**: `python3 tools/scripts/run_gut_tests.py` (`--select <file> --skip-import` for iteration). Validate XML: `python3 .github/scripts/verify_gut_results.py --xml gut_test_results.xml --test-dir test/unit`.
- **Asset & Leak Checks**:
  - `godot --headless -s res://addons/ci_tools/validate_assets.gd`
  - `godot --headless -s res://addons/ci_tools/validate_leaks.gd` (`-- --scene=res://...` for single scene)
- **CPU Benchmark**: `godot --headless res://tools/benchmark_main.tscn` (report: `user://benchmark_report.json`).
- **Git LFS**: `python3 tools/scripts/check_git_lfs.py` before committing binary assets.
- **Secret Scan**: `gitleaks git --pre-commit --redact --staged --verbose --config .gitleaks.toml` (always `--redact`).
- **Clean Checkout Stubs**: `python3 tools/scripts/setup_assets.py --mode stubs && godot --headless --import`.
- **Exports**: Presets `"Linux"` and `"Windows Desktop"` in `export_presets.cfg` -> `build/`.
- **Release Gate & Publishing**: `python3 tools/scripts/verify_release_gate.py --tag <tag> --commit HEAD` (enforces `origin/main` ancestry + required CI checks); `./tools/scripts/publish_release.sh <tag> ./build` creates draft releases by default (`--publish` to publish immediately, auto-`--prerelease` for hyphenated tags).
- **Branch Ruleset (`18296356`)**: `python3 tools/scripts/verify_branch_ruleset.py` (enforces all 11 PR checks; never add non-PR or fork-skipped utility workflows).
- **Local UID Repair (mutating, never in CI)**: `godot --headless -s res://addons/ci_tools/fix_uids.gd`.
