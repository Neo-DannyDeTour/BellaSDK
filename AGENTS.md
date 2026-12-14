# AGENTS.md

Guidelines for contributors and automated agents working in BellaSDK.

## Git LFS Validation

Before committing binary assets (textures, audio, 3D models, videos, or any extension configured with `filter=lfs` in `.gitattributes`), run the Git LFS validator locally:

```bash
python3 tools/scripts/check_git_lfs.py
```

This script verifies that:
- Every tracked regular file matching a `filter=lfs` extension in `.gitattributes` (matched case-insensitively) resolves `filter=lfs` via `git check-attr`.
- Every non-empty tracked binary blob in the Git index is stored as a valid Git LFS v1 pointer rather than a raw binary blob.

## GDScript Formatting & Linting

Verify GDScript formatting and lint rules locally before opening a pull request (matching the `lint-and-format` job in `.github/workflows/code-quality.yml`):

```bash
gdformat --check .
gdlint .
```

To auto-format modified `.gd` files in place:

```bash
gdformat .
```

## Local Headless GUT Unit Tests

When running the GUT unit test suite in a clean checkout without gitignored binary assets, generate minimal format-valid asset stubs, import assets into `.godot/`, and execute GUT headlessly (matching `.github/actions/setup-gut-env/action.yml` and `.github/workflows/code-quality.yml`):

1. Validate the stub generator unit tests:

```bash
python3 -m unittest tools/scripts/test_generate_ci_asset_stubs.py
```

2. Generate stub files for missing excluded assets:

```bash
python3 tools/scripts/generate_ci_asset_stubs.py
```

3. Import Godot assets and build the script class cache:

```bash
godot --headless --import
```

4. Run the GUT unit test suite (requires GUT `v9.7.1` installed in `addons/gut`):

```bash
godot --headless -s res://addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json -gexit -gignore_pause
```

