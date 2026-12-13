# BellaSDK Agent & Developer Guide

This document lists the local quality, test, and Godot asset validation commands matching `.github/workflows/code-quality.yml`.

## Environment Prerequisites

- **Godot Engine**: `4.7.1` (`godot` available on `PATH`)
- **Python**: `3.11+`
- **GDToolkit**: `pip install "gdtoolkit==4.*"` (provides `gdformat` and `gdlint`)

## Formatting & Linting

Run these before committing or opening a pull request (matches the `lint-and-format` CI job):

```bash
# Check GDScript formatting
gdformat --check .

# Auto-format GDScript files in place
gdformat .

# Lint GDScript files
gdlint .
```

## Preparing a Clean Checkout for Headless Godot

Large and WIP assets listed in `.gitignore` are excluded from the repository. On a clean checkout without those local assets, generate minimal stubs strictly for `.gitignore`-matched paths, then build the `.godot` import and class cache:

```bash
# Create stub files strictly for missing .gitignore-matched assets
python3 .github/scripts/create_excluded_asset_stubs.py

# Import assets and build the .godot class cache
godot --headless --editor --quit-after 200
```

> **Note:** `create_excluded_asset_stubs.py` intentionally skips missing tracked (non-ignored) `.tscn`, `.tres`, and `.gd` files so real broken references are caught rather than masked.

## Unit Tests (GUT)

With the GUT addon installed under `addons/gut/` (matches the `unit-tests` CI job):

```bash
godot --headless -s res://addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json -gexit -gignore_pause
```

## Asset Integrity & Orphan Node Leak Validation

Run the headless Godot validators (matches the `validate-assets-and-leaks` CI job):

```bash
# Validate all .tscn scenes and .tres resources load and instantiate cleanly
godot --headless -s res://addons/ci_tools/validate_assets.gd

# Mount, remove, and free all .tscn scenes and fail on orphan node leaks
godot --headless -s res://addons/ci_tools/validate_leaks.gd
```

Both scripts exit with status `0` on success and status `1` on failure.

## Local UID Repair (Mutating — Local Maintenance Only)

To scan and resave `.tscn` and `.tres` resources to refresh UIDs locally:

```bash
godot --headless -s res://addons/ci_tools/fix_uids.gd
```

> **Warning:** `addons/ci_tools/fix_uids.gd` calls `ResourceSaver.save()` and mutates tracked `.tscn` and `.tres` files on disk. Do **not** add it to read-only pull request CI jobs; run it locally and review `git diff` before committing.
