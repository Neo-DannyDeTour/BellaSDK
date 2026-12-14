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

## GDScript Formatting and Linting

Run the same formatting and lint checks enforced by `.github/workflows/code-quality.yml` (requires `gdtoolkit==4.*`):

```bash
gdformat --check .
gdlint .
```

## Headless Import and GUT Unit Tests

1. Install unmodified GUT `v9.7.1` into `addons/gut/` (gitignored):

```bash
git clone --depth 1 --branch v9.7.1 https://github.com/bitwes/Gut.git /tmp/gut
mkdir -p addons
cp -r /tmp/gut/addons/gut addons/
rm -rf /tmp/gut
```

2. Import Godot assets and build the script class cache headlessly (using Godot 4.7.1):

```bash
godot --headless --import
```

3. Run the full GUT unit test suite (configured by `.gutconfig.json`, which runs `test/unit` with error tracking enabled and writes `gut_test_results.xml`):

```bash
godot --headless -s res://addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json -gexit -gignore_pause
```

To run a single test file (e.g., `test/unit/test_foo.gd`):

```bash
godot --headless -s res://addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json -gselect=test_foo -gexit -gignore_pause
```

Note: In environments without excluded/LFS assets checked out locally, generate placeholder asset stubs using the inline Python stub step in `.github/workflows/code-quality.yml` before running `godot --headless --import`.

