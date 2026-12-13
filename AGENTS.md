# Repository Guidelines for Contributors & Coding Agents

This file documents the local quality checks that mirror `.github/workflows/code-quality.yml` and `.pre-commit-config.yaml`.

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
