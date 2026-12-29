"""Shared repository and optional reference path resolver for BellaSDK tools.

Stdlib-only module so it runs identically inside both host Python and Blender's
embedded Python interpreter without third-party dependencies.
"""

from __future__ import annotations

import os
import sys
from pathlib import Path


def get_repo_root() -> Path:
    """Resolve the BellaSDK repository root.

    Uses the ``BELLASDK_ROOT`` environment variable when set and non-empty;
    otherwise resolves relative to this module's location in the repository
    (``tools/blender/common/paths.py`` -> 3 parent levels up).
    """
    env_root = os.environ.get("BELLASDK_ROOT", "").strip()
    if env_root:
        return Path(env_root).expanduser().resolve()
    return Path(__file__).resolve().parents[3]


REPO_ROOT: Path = get_repo_root()


def get_process_pbr_path() -> Path:
    """Return the path to BellaSDK's ``process_pbr.py`` script.

    Resolves ``<repo_root>/.agents/skills/asset/scripts/process_pbr.py`` via
    :func:`get_repo_root` so host Python, Blender Python, and custom
    ``BELLASDK_ROOT`` overrides share a single lookup.
    """
    script_path = (
        get_repo_root() / ".agents" / "skills" / "asset" / "scripts" / "process_pbr.py"
    )
    if not script_path.is_file():
        raise FileNotFoundError(
            f"Could not locate process_pbr.py at expected path: {script_path}"
        )
    return script_path


def get_refs_dir() -> Path | None:
    """Return the optional local reference-photo directory from ``BELLASDK_REFS_DIR``."""
    env_refs = os.environ.get("BELLASDK_REFS_DIR", "").strip()
    if not env_refs:
        return None
    return Path(env_refs).expanduser().resolve()


def normalize_ref_label(ref_label: str | None) -> str:
    """Return a portable relative reference metadata label (never a machine-specific path)."""
    if not ref_label:
        return ""
    cleaned = ref_label.strip().replace("\\", "/")
    while cleaned.startswith("./"):
        cleaned = cleaned[2:]
    return cleaned.lstrip("/")


def resolve_ref_path(ref_label: str | None) -> Path | None:
    """Resolve an optional reference image under ``BELLASDK_REFS_DIR`` if present.

    Checks ``<BELLASDK_REFS_DIR>/<ref_label>`` first, then falls back to
    ``<BELLASDK_REFS_DIR>/<filename>`` so flat reference folders also work.
    Returns ``None`` if ``BELLASDK_REFS_DIR`` is unset or the file does not exist.
    """
    if not ref_label:
        return None
    refs_dir = get_refs_dir()
    if refs_dir is None:
        return None

    label = normalize_ref_label(ref_label)
    if not label:
        return None

    candidates = [refs_dir / label]
    basename = Path(label).name
    if basename and basename != label:
        candidates.append(refs_dir / basename)

    for candidate in candidates:
        if candidate.is_file():
            return candidate
    return None


def resolve_output_dir(
    default_rel: str | Path,
    cli_output_dir: str | Path | None = None,
) -> Path:
    """Resolve an output directory from an optional CLI flag or repo-relative default."""
    if cli_output_dir is not None and str(cli_output_dir).strip():
        return Path(cli_output_dir).expanduser().resolve()
    return (get_repo_root() / default_rel).resolve()


def parse_blender_cli_args(argv: list[str] | None = None) -> list[str]:
    """Extract script CLI arguments after Blender's ``--`` separator when present."""
    args = list(sys.argv[1:] if argv is None else argv)
    if "--" in args:
        return args[args.index("--") + 1 :]
    return args
