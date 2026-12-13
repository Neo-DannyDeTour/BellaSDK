# AGENTS.md

Guidelines for contributors and automated agents working in BellaSDK.

## Headless CPU Simulation Benchmark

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

## GDScript Formatting & Linting

Before opening a pull request, run the same formatting and linting checks enforced in `.github/workflows/code-quality.yml`:

```bash
gdformat --check .
gdlint .
```

## Git LFS Validation

Before committing binary assets (textures, audio, 3D models, videos, or any extension configured with `filter=lfs` in `.gitattributes`), run the Git LFS validator locally:

```bash
python3 tools/scripts/check_git_lfs.py
```

This script verifies that:
- Every tracked regular file matching a `filter=lfs` extension in `.gitattributes` (matched case-insensitively) resolves `filter=lfs` via `git check-attr`.
- Every non-empty tracked binary blob in the Git index is stored as a valid Git LFS v1 pointer rather than a raw binary blob.
