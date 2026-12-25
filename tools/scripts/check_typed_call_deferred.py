#!/usr/bin/env python3
"""Verify that first-party GDScript files use typed first-class Callables.

Fails when a script invokes:
- legacy string/StringName/identifier-based ``Object.call_deferred(...)`` dispatch
  instead of typed ``method.call_deferred(...)`` / ``obj.method.call_deferred(...)``; or
- string/StringName ``Callable(obj, "method")`` / ``Callable(obj, &"method")``
  constructors (with or without ``.call_deferred()``) instead of typed first-class
  method references (``method`` / ``obj.method``).

Scans production code, ``test/``, and first-party ``addons/molotok/`` while
excluding third-party addons under ``addons/``. Legitimate dynamic calls can
opt out explicitly with ``# typed-call-deferred: ignore``.
"""

from __future__ import annotations

import argparse
import re
import sys
from dataclasses import dataclass
from pathlib import Path

EXCLUDED_DIRS = frozenset({".godot", ".git"})
INCLUDED_ADDON_DIRS = frozenset({"molotok"})
ALLOWLIST_COMMENT = "typed-call-deferred: ignore"

# Matches a call_deferred( token in comment/string-stripped GDScript source.
CALL_DEFERRED_RE = re.compile(r"\bcall_deferred\s*\(")
# Matches a Callable( constructor token in comment/string-stripped GDScript source.
CALLABLE_CTOR_RE = re.compile(r"\bCallable\s*\(")
# Matches a GDScript string or StringName literal whose value is a valid identifier.
STRING_IDENT_ARG_RE = re.compile(
    r"""^\s*&?(?:"[A-Za-z_][A-Za-z0-9_]*"|'[A-Za-z_][A-Za-z0-9_]*')\s*(?:,|\))"""
)
# Matches a GDScript string or StringName method-name literal as the second Callable() argument,
# allowing intervening whitespace and line comments across newlines.
CALLABLE_STRING_METHOD_ARG_RE = re.compile(
    r"""^(?:\s|#[^\n]*)*&?(?:"[A-Za-z_][A-Za-z0-9_]*"|'[A-Za-z_][A-Za-z0-9_]*')(?:\s|#[^\n]*)*(?:,|\))"""
)
# Matches a METHOD_* constant identifier passed as the first call_deferred() argument.
METHOD_CONST_ARG_RE = re.compile(r"""^\s*METHOD_[A-Z0-9_]+\s*(?:,|\))""")
# Matches a `func call_deferred(` or `func Callable(` method declaration.
FUNC_DECL_RE = re.compile(r"""\bfunc\s+$""")
# Matches `self.` immediately preceding `call_deferred(`.
SELF_RECEIVER_RE = re.compile(r"""\bself\s*\.\s*$""")


@dataclass(frozen=True)
class Violation:
    """A single legacy call_deferred violation."""

    path: Path
    line: int
    reason: str
    snippet: str


def _mask_strings_and_comments(source: str) -> str:
    """Replace comment text and string literal contents with spaces, preserving offsets/newlines.

    String quotes and leading ``&`` markers are preserved so we can still inspect
    argument syntax in the original source while never matching ``call_deferred(``
    inside comments or string literals.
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
    if any(part in EXCLUDED_DIRS for part in rel_parts):
        return True
    if "addons" in rel_parts:
        addon_idx = rel_parts.index("addons")
        if addon_idx + 1 >= len(rel_parts):
            return True
        if rel_parts[addon_idx + 1] not in INCLUDED_ADDON_DIRS:
            return True
    return False


def _find_top_level_comma_and_close(masked: str, open_paren_end: int) -> tuple[int | None, int | None]:
    """Locate the first top-level comma and matching closing parenthesis after ``(``."""
    depth = 0
    comma_idx: int | None = None
    i = open_paren_end
    n = len(masked)
    while i < n:
        ch = masked[i]
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            if depth == 0:
                return comma_idx, i if ch == ")" else None
            depth -= 1
        elif ch == "," and depth == 0 and comma_idx is None:
            comma_idx = i
        i += 1
    return comma_idx, None


def check_file(path: Path) -> list[Violation]:
    """Scan a single GDScript file for legacy call_deferred() calls."""
    source = path.read_text(encoding="utf-8", errors="replace")
    masked = _mask_strings_and_comments(source)
    lines = source.splitlines()
    violations: list[Violation] = []

    for match in CALL_DEFERRED_RE.finditer(masked):
        start = match.start()
        end = match.end()
        line_no = source.count("\n", 0, start) + 1
        line_text = lines[line_no - 1] if 0 < line_no <= len(lines) else ""

        if ALLOWLIST_COMMENT in line_text:
            continue

        # Look at masked text before `call_deferred(` on the same statement.
        line_start = source.rfind("\n", 0, start) + 1
        prefix = masked[line_start:start]

        # Skip method declarations like `func call_deferred(`.
        if FUNC_DECL_RE.search(prefix):
            continue

        rest_original = source[end:]
        stripped_prefix = prefix.rstrip()

        if not stripped_prefix.endswith("."):
            violations.append(
                Violation(
                    path=path,
                    line=line_no,
                    reason="bare call_deferred() passes a method name instead of a typed Callable",
                    snippet=line_text.strip(),
                )
            )
            continue

        if SELF_RECEIVER_RE.search(prefix):
            violations.append(
                Violation(
                    path=path,
                    line=line_no,
                    reason="self.call_deferred() passes a method name instead of a typed Callable",
                    snippet=line_text.strip(),
                )
            )
            continue

        if STRING_IDENT_ARG_RE.match(rest_original):
            violations.append(
                Violation(
                    path=path,
                    line=line_no,
                    reason="object.call_deferred() passes a string/StringName method name instead of a typed Callable",
                    snippet=line_text.strip(),
                )
            )
            continue

        if METHOD_CONST_ARG_RE.match(rest_original):
            violations.append(
                Violation(
                    path=path,
                    line=line_no,
                    reason="object.call_deferred() passes a METHOD_* constant instead of a typed Callable",
                    snippet=line_text.strip(),
                )
            )

    for match in CALLABLE_CTOR_RE.finditer(masked):
        start = match.start()
        end = match.end()
        line_no = source.count("\n", 0, start) + 1
        line_text = lines[line_no - 1] if 0 < line_no <= len(lines) else ""

        line_start = source.rfind("\n", 0, start) + 1
        prefix = masked[line_start:start]

        if FUNC_DECL_RE.search(prefix) or prefix.rstrip().endswith("."):
            continue

        comma_idx, close_idx = _find_top_level_comma_and_close(masked, end)
        if comma_idx is None:
            continue

        end_line_no = (
            source.count("\n", 0, close_idx) + 1 if close_idx is not None else line_no
        )
        if any(
            ALLOWLIST_COMMENT in lines[ln - 1]
            for ln in range(line_no, min(end_line_no, len(lines)) + 1)
        ):
            continue

        second_arg = source[comma_idx + 1 :]
        if CALLABLE_STRING_METHOD_ARG_RE.match(second_arg):
            violations.append(
                Violation(
                    path=path,
                    line=line_no,
                    reason=(
                        "Callable(obj, method) constructs a Callable from a string/StringName "
                        "method name instead of a typed first-class Callable"
                    ),
                    snippet=line_text.strip(),
                )
            )

    violations.sort(key=lambda v: v.line)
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
        description="Ensure first-party GDScript files use typed first-class Callables and call_deferred()."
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
            f"\nFound {len(all_violations)} untyped Callable / call_deferred() violation(s). "
            "Use typed first-class Callable references (e.g. `my_method`, `obj.my_method`, "
            "`my_method.call_deferred()`, or `obj.my_method.call_deferred(arg)`).",
            file=sys.stderr,
        )
        return 1

    print(
        f"Checked {len(gd_files)} GDScript file(s): "
        "all Callable and call_deferred() calls use typed first-class Callables."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
