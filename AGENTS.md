# Repository Guidelines for Contributors & Coding Agents

Guidelines for contributors and automated agents working in BellaSDK. This file documents the local quality checks that mirror `.github/workflows/code-quality.yml`, `.pre-commit-config.yaml`, and Git LFS validation in CI.

## GDScript Checks

### Setup

Install GDToolkit (Python 3.11+):

```bash
python -m pip install --upgrade pip
pip install "gdtoolkit==4.*"
```

### Lint and Format

Run from the repository root:

```bash
gdformat --check .
gdlint .
```

To auto-format GDScript files in place:

```bash
gdformat .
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

## Pre-commit Hooks

Install and run all configured hooks (including whitespace/YAML checks, `gdformat`, `gdlint`, and `ruff-check` scoped to `tools/video2mocap`):

```bash
pip install pre-commit
pre-commit install
pre-commit run --all-files
```

## Git LFS Validation

Before committing binary assets (textures, audio, 3D models, videos, or any extension configured with `filter=lfs` in `.gitattributes`), run the Git LFS validator locally:

```bash
python3 tools/scripts/check_git_lfs.py
```

This script verifies that:
- Every tracked regular file matching a `filter=lfs` extension in `.gitattributes` (matched case-insensitively) resolves `filter=lfs` via `git check-attr`.
- Every non-empty tracked binary blob in the Git index is stored as a valid Git LFS v1 pointer rather than a raw binary blob.
