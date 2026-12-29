#!/usr/bin/env python3
"""Verify that first-party GDScript files do not call deprecated Image.create().

In Godot 4.3+ (BellaSDK targets Godot 4.8-stable), ``Image.create()`` is
deprecated in favor of ``Image.create_empty()``. This script scans all
first-party ``.gd`` files—including ``test/`` and first-party addons under
``addons/``—while skipping third-party addons, ``.godot/``, and ``.git/``.
"""

from __future__ import annotations

import argparse
import re
import sys
from dataclasses import dataclass
from pathlib import Path

_SCRIPTS_DIR = str(Path(__file__).resolve().parent)
if _SCRIPTS_DIR not in sys.path:
    sys.path.insert(0, _SCRIPTS_DIR)

from gdscript_check_utils import (  # noqa: E402
    collect_gd_files as _collect_gd_files,
    mask_strings_and_comments,
)

EXCLUDED_DIRS = frozenset({".godot", ".git"})
FIRST_PARTY_ADDONS = frozenset(
    {
        "molotok",
        "KGB_Agent",
        "detour_event_sequencer",
        "ci_tools",
    }
)
ALLOWLIST_COMMENT = "image-create: ignore"

# Matches deprecated Image.create( calls in comment/string-masked GDScript source.
IMAGE_CREATE_RE = re.compile(r"\bImage\.create\s*\(")


@dataclass(frozen=True)
class Violation:
    """A single deprecated Image.create() violation."""

    path: Path
    line: int
    reason: str
    snippet: str


def check_file(path: Path) -> list[Violation]:
    """Scan a single GDScript file for deprecated Image.create() calls."""
    source = path.read_text(encoding="utf-8", errors="replace")
    masked = mask_strings_and_comments(source)
    lines = source.splitlines()
    violations: list[Violation] = []

    for match in IMAGE_CREATE_RE.finditer(masked):
        start = match.start()
        line_no = source.count("\n", 0, start) + 1
        line_text = lines[line_no - 1] if 0 < line_no <= len(lines) else ""

        if ALLOWLIST_COMMENT in line_text:
            continue

        violations.append(
            Violation(
                path=path,
                line=line_no,
                reason="Image.create() is deprecated in Godot 4.3+; use Image.create_empty() instead",
                snippet=line_text.strip(),
            )
        )

    return violations


def collect_gd_files(paths: list[Path], repo_root: Path) -> list[Path]:
    """Resolve input files/directories into sorted first-party .gd files."""
    return _collect_gd_files(
        paths,
        repo_root,
        excluded_dirs=EXCLUDED_DIRS,
        first_party_addons=FIRST_PARTY_ADDONS,
    )


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Ensure first-party GDScript files use Image.create_empty() instead of deprecated Image.create()."
    )
    parser.add_argument(
        "paths",
        nargs="*",
        type=Path,
        help="Optional .gd files or directories to scan (defaults to repository root).",
    )
    args = parser.parse_args(argv)

    repo_root = Path(__file__).resolve().parents[2]
    gd_files = collect_gd_files(args.paths, repo_root)

    all_violations: list[Violation] = []
    for gd_file in gd_files:
        all_violations.extend(check_file(gd_file))

    if all_violations:
        for v in all_violations:
            try:
                display_path = v.path.resolve().relative_to(repo_root).as_posix()
            except ValueError:
                display_path = v.path.as_posix()
            print(f"{display_path}:{v.line}: {v.reason}", file=sys.stderr)
            print(f"    {v.snippet}", file=sys.stderr)
        print(
            f"\nFound {len(all_violations)} deprecated Image.create() violation(s). "
            "Replace `Image.create(...)` with `Image.create_empty(...)`.",
            file=sys.stderr,
        )
        return 1

    print(
        f"Checked {len(gd_files)} GDScript file(s): no deprecated Image.create() calls found."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
