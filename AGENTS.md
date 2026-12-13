# AGENTS.md

Guidelines and local verification commands for contributors and coding agents working in `BellaSDK`.

## Git LFS Validation

Before committing binary assets (textures, audio, 3D models, videos, or any extension configured with `filter=lfs` in `.gitattributes`), run the Git LFS validator locally:

```bash
python3 tools/scripts/check_git_lfs.py
```

This script verifies that:
- Every tracked regular file matching a `filter=lfs` extension in `.gitattributes` (matched case-insensitively) resolves `filter=lfs` via `git check-attr`.
- Every non-empty tracked binary blob in the Git index is stored as a valid Git LFS v1 pointer rather than a raw binary blob.

## Secret Scanning (Gitleaks)

Secret scanning is enforced locally via `.pre-commit-config.yaml` and in CI via `.github/workflows/secret-scanning.yml`. Both load `.gitleaks.toml`, which extends the default Gitleaks ruleset (`useDefault = true`) and allowlists Godot scene/resource files (`.tscn`, `.tres`, `.res`).

Always pass `--redact` when running Gitleaks so raw secret values are never printed in terminal output or logs.

### Pre-commit Hook

Install the Git pre-commit hook once per clone:

```bash
pre-commit install
```

Run the Gitleaks pre-commit hook on staged changes:

```bash
pre-commit run gitleaks
```

Run the Gitleaks pre-commit hook via `--all-files` (matches standard pre-commit invocations; the official `gitleaks` hook scans staged Git changes):

```bash
pre-commit run gitleaks --all-files
```

### Direct Gitleaks CLI Scans (Matching CI)

Scan staged changes before committing:

```bash
gitleaks git --pre-commit --redact --staged --verbose --config .gitleaks.toml
```

Scan the commit range of your current branch against `origin/main` (matches CI `pull_request` scans):

```bash
gitleaks git --config .gitleaks.toml --redact --verbose --exit-code 1 --log-opts="origin/main..HEAD" .
```

Scan the latest commit (matches CI `workflow_dispatch` scans):

```bash
gitleaks git --config .gitleaks.toml --redact --verbose --exit-code 1 --log-opts="-1 HEAD" .
```

## Other Local Checks

- **GDScript formatting and linting** (matches `.github/workflows/code-quality.yml`):
  ```bash
  gdformat --check .
  gdlint .
  ```
- **Run all pre-commit hooks**:
  ```bash
  pre-commit run --all-files
  ```
