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


def _mask_strings_and_comments(source: str) -> str:
    """Replace comment text and string literal contents with spaces, preserving offsets/newlines."""
    out: list[str] = []
    i = 0
    n = len(source)
    while i < n:
        ch = source[i]
        # Line comment: mask until newline
        if ch == "#":
            while i < n and source[i] != "\n":
                out.append(" ")
                i += 1
            continue
        # Raw triple-quoted string (r"""...""" or r'''...''')
        if ch == "r" and source[i + 1 : i + 4] in ('"""', "'''"):
            quote = source[i + 1 : i + 4]
            out.append("    ")
            i += 4
            while i < n:
                if source[i : i + 3] == quote:
                    out.append("   ")
                    i += 3
                    break
                out.append("\n" if source[i] == "\n" else " ")
                i += 1
            continue
        # Raw single- or double-quoted string (r"..." or r'...')
        if ch == "r" and i + 1 < n and source[i + 1] in ('"', "'"):
            quote = source[i + 1]
            out.append("  ")
            i += 2
            while i < n:
                c = source[i]
                if c == quote:
                    out.append(" ")
                    i += 1
                    break
                out.append("\n" if c == "\n" else " ")
                i += 1
            continue
        # Triple-quoted string
        if source[i : i + 3] in ('"""', "'''"):
            quote = source[i : i + 3]
            out.append("   ")
            i += 3
            while i < n:
                if source[i] == "\\" and i + 1 < n:
                    out.append(" ")
                    out.append("\n" if source[i + 1] == "\n" else " ")
                    i += 2
                    continue
                if source[i : i + 3] == quote:
                    out.append("   ")
                    i += 3
                    break
                out.append("\n" if source[i] == "\n" else " ")
                i += 1
            continue
        # Single- or double-quoted string
        if ch in ('"', "'"):
            quote = ch
            out.append(" ")
            i += 1
            while i < n:
                c = source[i]
                if c == "\\" and i + 1 < n:
                    out.append(" ")
                    out.append("\n" if source[i + 1] == "\n" else " ")
                    i += 2
                    continue
                if c == quote:
                    out.append(" ")
                    i += 1
                    break
                out.append("\n" if c == "\n" else " ")
                i += 1
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def _is_excluded(path: Path, repo_root: Path) -> bool:
    try:
        rel_parts = path.resolve().relative_to(repo_root.resolve()).parts
    except ValueError:
        rel_parts = path.parts
    if any(part in EXCLUDED_DIRS for part in rel_parts):
        return True
    if "addons" in rel_parts:
        addons_idx = rel_parts.index("addons")
        if addons_idx + 1 < len(rel_parts):
            addon_name = rel_parts[addons_idx + 1]
            if addon_name not in FIRST_PARTY_ADDONS:
                return True
    return False


def check_file(path: Path) -> list[Violation]:
    """Scan a single GDScript file for deprecated Image.create() calls."""
    source = path.read_text(encoding="utf-8", errors="replace")
    masked = _mask_strings_and_comments(source)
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
    targets = paths if paths else [repo_root]
    found: set[Path] = set()

    for target in targets:
        if target.is_dir():
            for gd_file in target.rglob("*.gd"):
                if not _is_excluded(gd_file, repo_root):
                    found.add(gd_file)
        elif target.is_file() and target.suffix == ".gd":
            if not _is_excluded(target, repo_root):
                found.add(target)

    return sorted(found)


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
