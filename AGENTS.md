# BellaSDK Agent & Contributor Guide

This guide documents the local verification commands that mirror CI so contributors and coding agents run the same checks against the same Godot engine version.

## Godot Engine Version

- The single pinned Godot release for CI is stored in `.godot-version` at the repository root (using `major.minor.patch` semver format required by `chickensoft-games/setup-godot@v2`, e.g. `4.8.0`).
- Every Godot workflow installs Godot through `.github/actions/setup-godot-env`, which reads `.godot-version` automatically when `godot-version` is omitted.
- When upgrading Godot, update both `project.godot` (`config/features`) and `.godot-version`, then run the parity check below.

### Check Godot Version Parity

Verifies that the `major.minor` prefix in `.godot-version` matches `config/features` in `project.godot`:

```bash
python3 tools/check_godot_version.py
```

## GDScript Formatting & Linting

Install GDToolkit (Python 3.11+ recommended):

```bash
pip install "gdtoolkit==4.*"
```

### Check Formatting (`gdformat`)

Matches the `lint-and-format` job in `.github/workflows/code-quality.yml`:

```bash
gdformat --check .
```

To auto-format GDScript files in place:

```bash
gdformat .
```

### Run Linter (`gdlint`)

Matches the `lint-and-format` job in `.github/workflows/code-quality.yml`:

```bash
gdlint .
```

## GUT Headless Unit Tests

Matches the `unit-tests` job in `.github/workflows/code-quality.yml`. Ensure the GUT addon is installed under `addons/gut` and `godot` on your `PATH` matches `.godot-version`.

1. Pre-import assets and build the Godot class cache:

```bash
godot --headless --editor --quit-after 200
```

2. Run the GUT test suite:

```bash
godot --headless -s res://addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json -gexit -gignore_pause
```

## Performance Benchmark (60 FPS Gate)

Matches the `performance-gate` job in `.github/workflows/performance_benchmark.yml`:

1. Generate the import cache and UIDs (if not already up to date):

```bash
godot --headless --editor --quit-after 200
```

2. Run the headless performance benchmark:

```bash
godot --headless --rendering-driver opengl3 res://tools/benchmark_main.tscn
```
