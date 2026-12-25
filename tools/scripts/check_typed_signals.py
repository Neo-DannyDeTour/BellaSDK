#!/usr/bin/env python3
"""Verify that first-party GDScript files use the Godot 4 Signal API.

Fails when a script invokes legacy Godot 3 string-based signal calls:
- ``emit_signal(...)`` (bare or on a receiver)
- ``connect("...", ...)`` / ``connect(&"...", ...)``
- ``disconnect("...", ...)`` / ``disconnect(&"...", ...)``
- ``is_connected("...", ...)`` / ``is_connected(&"...", ...)``

Supports both single-line and multi-line calls across all first-party
``.gd`` files including ``test/``. Legitimate dynamic signal loops can
opt out explicitly with ``# typed-signals: ignore`` on the call line.
"""

from __future__ import annotations

import argparse
import re
import sys
from dataclasses import dataclass
from pathlib import Path

EXCLUDED_DIRS = frozenset({"addons", ".godot", ".git"})
ALLOWLIST_COMMENT = "typed-signals: ignore"

# Matches legacy signal method calls in comment/string-stripped GDScript source.
SIGNAL_CALL_RE = re.compile(r"\b(emit_signal|connect|disconnect|is_connected)\s*\(")
# Matches a GDScript String or StringName identifier literal as the first argument,
# including across newlines and intervening line comments.
STRING_IDENT_ARG_RE = re.compile(
    r"""^(?:\s|#[^\n]*)*&?(?:"[A-Za-z_][A-Za-z0-9_]*"|'[A-Za-z_][A-Za-z0-9_]*')\s*(?:,|\))"""
)
# Matches a `func emit_signal(` / `func connect(` etc. method declaration.
FUNC_DECL_RE = re.compile(r"""\bfunc\s+$""")


@dataclass(frozen=True)
class Violation:
    """A single legacy string-based signal call violation."""

    path: Path
    line: int
    reason: str
    snippet: str


def _mask_strings_and_comments(source: str) -> str:
    """Replace comment text and string literal contents with spaces, preserving offsets/newlines.

    Preserves character offsets and line numbers so matches in the masked source
    map 1:1 to ``source`` while never matching tokens inside comments or strings.
    """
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
        # Triple-quoted string
        if source[i : i + 3] in ('"""', "'''"):
            quote = source[i : i + 3]
            out.append("   ")
            i += 3
            while i < n:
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
    return any(part in EXCLUDED_DIRS for part in rel_parts)


def check_file(path: Path) -> list[Violation]:
    """Scan a single GDScript file for legacy string-based signal calls."""
    source = path.read_text(encoding="utf-8", errors="replace")
    masked = _mask_strings_and_comments(source)
    lines = source.splitlines()
    violations: list[Violation] = []

    for match in SIGNAL_CALL_RE.finditer(masked):
        method = match.group(1)
        start = match.start()
        end = match.end()
        line_no = source.count("\n", 0, start) + 1
        line_text = lines[line_no - 1] if 0 < line_no <= len(lines) else ""

        if ALLOWLIST_COMMENT in line_text:
            continue

        # Look at masked text before the method name on the same line.
        line_start = source.rfind("\n", 0, start) + 1
        prefix = masked[line_start:start]

        # Skip method declarations like `func emit_signal(` or `func connect(`.
        if FUNC_DECL_RE.search(prefix):
            continue

        if method == "emit_signal":
            violations.append(
                Violation(
                    path=path,
                    line=line_no,
                    reason="legacy emit_signal() call instead of Godot 4 Signal.emit()",
                    snippet=line_text.strip(),
                )
            )
            continue

        rest_original = source[end:]
        if STRING_IDENT_ARG_RE.match(rest_original):
            violations.append(
                Violation(
                    path=path,
                    line=line_no,
                    reason=(
                        f"legacy string-based {method}() call instead of "
                        f"Godot 4 Signal.{method}()"
                    ),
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
        description="Ensure first-party GDScript files use the Godot 4 Signal API."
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
            f"\nFound {len(all_violations)} legacy string-based signal violation(s). "
            "Use the Godot 4 Signal API (e.g. `obj.my_signal.emit(...)`, "
            "`obj.my_signal.connect(callable)`, or `Signal(obj, &\"my_signal\").connect(callable)`). "
            f"For intentional dynamic signal loops, add `# {ALLOWLIST_COMMENT}` on the call line.",
            file=sys.stderr,
        )
        return 1

    print(f"Checked {len(gd_files)} GDScript file(s): all signal calls use the Godot 4 Signal API.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
