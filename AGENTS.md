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
