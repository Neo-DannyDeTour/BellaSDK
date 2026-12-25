#!/usr/bin/env python3
"""Compatibility wrapper delegating to ``tools/scripts/setup_assets.py --mode stubs``."""

from __future__ import annotations

import pathlib
import sys

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
SCRIPTS_DIR = REPO_ROOT / "tools" / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from setup_assets import (  # noqa: E402, F401
    EXT_MAP,
    IMPORTER_MAP,
    SKIP_STUB_PREFIXES,
    UID_SIDECAR_EXTS,
    collect_missing_references,
    collect_missing_references_with_uids,
    create_gitignored_stubs as create_stubs,
    filter_gitignored_paths,
    main as _setup_main,
)


def main(argv: list[str] | None = None) -> int:
    forwarded = ["--mode", "stubs"]
    if argv is not None:
        forwarded.extend(argv)
    else:
        forwarded.extend(sys.argv[1:])
    return _setup_main(forwarded)


if __name__ == "__main__":
    sys.exit(main())
