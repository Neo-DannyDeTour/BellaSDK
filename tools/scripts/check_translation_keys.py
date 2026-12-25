#!/usr/bin/env python3
"""Verify that literal tr() keys in first-party GDScript files exist in translations.csv.

Fails when a non-test player-facing script calls ``tr(...)`` with a single-line
or multiline string literal key that is absent from ``translations/translations.csv``.
"""

from __future__ import annotations

import argparse
import csv
import re
import sys
from dataclasses import dataclass
from pathlib import Path

EXCLUDED_DIRS = frozenset({"addons", "test", ".godot", ".git"})
ALLOWLIST_COMMENT = "translation-key: ignore"

# Universal non-prose gamepad glyph labels (e.g. ui/InputHelper.gd) that stay
# identical across locales and do not require entries in translations.csv.
ALLOWLISTED_KEYS = frozenset(
    {
        "A",
        "B",
        "X",
        "Y",
        "L3",
        "R3",
        "LB",
        "RB",
        "LT",
        "RT",
        "P1",
        "P2",
        "P3",
        "P4",
    }
)

# Matches a tr( token in comment/string-stripped GDScript source.
TR_CALL_RE = re.compile(r"\btr\s*\(")
# Matches a `func tr(` method declaration.
FUNC_DECL_RE = re.compile(r"\bfunc\s+$")

_SIMPLE_ESCAPES = {
    "a": "\a",
    "b": "\b",
    "f": "\f",
    "n": "\n",
    "r": "\r",
    "t": "\t",
    "v": "\v",
    "\\": "\\",
    "'": "'",
    '"': '"',
}


@dataclass(frozen=True)
class Violation:
    """A single missing translation key violation."""

    path: Path
    line: int
    key: str
    snippet: str


def load_translation_keys(csv_path: Path) -> set[str]:
    """Load all canonical translation keys from column 0 of translations.csv."""
    if not csv_path.is_file():
        raise FileNotFoundError(f"Translation catalog not found: {csv_path}")

    keys: set[str] = set()
    with csv_path.open("r", encoding="utf-8", newline="") as handle:
        reader = csv.reader(handle)
        next(reader, None)  # skip header row
        for row in reader:
            if len(row) >= 4 and row[0]:
                keys.add(row[0])
    return keys


def _mask_strings_and_comments(source: str) -> str:
    """Replace comment text and string literal contents with spaces, preserving offsets/newlines."""
    out: list[str] = []
    i = 0
    n = len(source)
    while i < n:
        ch = source[i]
        if ch == "#":
            while i < n and source[i] != "\n":
                out.append(" ")
                i += 1
            continue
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


def _unescape_gdscript_string(raw: str) -> str:
    """Decode GDScript string escape sequences inside a literal."""
    out: list[str] = []
    i = 0
    n = len(raw)
    while i < n:
        ch = raw[i]
        if ch == "\\" and i + 1 < n:
            nxt = raw[i + 1]
            if nxt in _SIMPLE_ESCAPES:
                out.append(_SIMPLE_ESCAPES[nxt])
                i += 2
                continue
            if nxt == "u" and i + 6 <= n:
                hex_val = raw[i + 2 : i + 6]
                if all(c in "0123456789abcdefABCDEF" for c in hex_val):
                    out.append(chr(int(hex_val, 16)))
                    i += 6
                    continue
            if nxt == "U" and i + 10 <= n:
                hex_val = raw[i + 2 : i + 10]
                if all(c in "0123456789abcdefABCDEF" for c in hex_val):
                    out.append(chr(int(hex_val, 16)))
                    i += 10
                    continue
            out.append(nxt)
            i += 2
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def _extract_first_arg(source: str, open_paren_end: int) -> tuple[str, int] | None:
    """Extract the raw first argument substring and end offset of a tr(...) call."""
    i = open_paren_end
    n = len(source)
    depth = 1
    while i < n:
        ch = source[i]
        if ch == "#":
            while i < n and source[i] != "\n":
                i += 1
            continue
        if source[i : i + 3] in ('"""', "'''"):
            quote = source[i : i + 3]
            i += 3
            while i < n:
                if source[i : i + 3] == quote:
                    i += 3
                    break
                i += 1
            continue
        if ch in ('"', "'"):
            quote = ch
            i += 1
            while i < n:
                if source[i] == "\\" and i + 1 < n:
                    i += 2
                    continue
                if source[i] == quote:
                    i += 1
                    break
                i += 1
            continue
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
            if depth == 0:
                return source[open_paren_end:i], i
        elif ch == "," and depth == 1:
            return source[open_paren_end:i], i
        i += 1
    return None


def _parse_literal_string_expr(expr: str) -> str | None:
    """Parse a pure GDScript string literal or `+`-concatenated literal expression.

    Returns the decoded string value, or None if the expression contains any
    non-literal tokens (variables, function calls, operators other than `+`, etc.).
    """
    tokens: list[tuple[str, str]] = []
    i = 0
    n = len(expr)
    while i < n:
        ch = expr[i]
        if ch.isspace() or ch == "\\":
            i += 1
            continue
        if ch == "#":
            while i < n and expr[i] != "\n":
                i += 1
            continue
        if ch in ("(", ")", "+"):
            tokens.append((ch, ch))
            i += 1
            continue
        # Optional StringName prefix `&"..."` or `&'...'`
        if ch == "&" and i + 1 < n and expr[i + 1] in ('"', "'"):
            i += 1
            ch = expr[i]
        if expr[i : i + 3] in ('"""', "'''"):
            quote = expr[i : i + 3]
            i += 3
            start = i
            while i < n and expr[i : i + 3] != quote:
                i += 1
            if i >= n:
                return None
            tokens.append(("STR", _unescape_gdscript_string(expr[start:i])))
            i += 3
            continue
        if ch in ('"', "'"):
            quote = ch
            i += 1
            start = i
            while i < n:
                if expr[i] == "\\" and i + 1 < n:
                    i += 2
                    continue
                if expr[i] == quote:
                    break
                i += 1
            if i >= n:
                return None
            tokens.append(("STR", _unescape_gdscript_string(expr[start:i])))
            i += 1
            continue
        # Any other token (identifier, operator, number, etc.) means dynamic expression.
        return None

    if not tokens:
        return None

    # Validate token grammar: balanced parens and STR separated by `+`.
    paren_depth = 0
    expect_operand = True
    parts: list[str] = []
    for kind, val in tokens:
        if kind == "(":
            if not expect_operand:
                return None
            paren_depth += 1
        elif kind == ")":
            if expect_operand or paren_depth == 0:
                return None
            paren_depth -= 1
        elif kind == "STR":
            if not expect_operand:
                return None
            parts.append(val)
            expect_operand = False
        elif kind == "+":
            if expect_operand:
                return None
            expect_operand = True

    if paren_depth != 0 or expect_operand or not parts:
        return None
    return "".join(parts)


def _is_excluded(path: Path, repo_root: Path) -> bool:
    try:
        rel_parts = path.resolve().relative_to(repo_root.resolve()).parts
    except ValueError:
        rel_parts = path.parts
    return any(part in EXCLUDED_DIRS for part in rel_parts)


def check_file(
    path: Path,
    catalog_keys: set[str],
    allowlisted_keys: frozenset[str] = ALLOWLISTED_KEYS,
) -> list[Violation]:
    """Scan a single GDScript file for literal tr() calls missing from catalog_keys."""
    source = path.read_text(encoding="utf-8", errors="replace")
    masked = _mask_strings_and_comments(source)
    lines = source.splitlines()
    violations: list[Violation] = []

    for match in TR_CALL_RE.finditer(masked):
        start = match.start()
        end = match.end()
        line_no = source.count("\n", 0, start) + 1
        line_text = lines[line_no - 1] if 0 < line_no <= len(lines) else ""

        line_start = source.rfind("\n", 0, start) + 1
        prefix = masked[line_start:start]
        if FUNC_DECL_RE.search(prefix):
            continue

        extracted = _extract_first_arg(source, end)
        if extracted is None:
            continue
        arg_expr, arg_end = extracted
        end_line_no = source.count("\n", 0, arg_end) + 1
        end_line_text = lines[end_line_no - 1] if 0 < end_line_no <= len(lines) else ""

        if ALLOWLIST_COMMENT in line_text or ALLOWLIST_COMMENT in end_line_text:
            continue

        key = _parse_literal_string_expr(arg_expr)
        if key is None:
            continue
        if key in allowlisted_keys or key in catalog_keys:
            continue

        violations.append(
            Violation(
                path=path,
                line=line_no,
                key=key,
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
        description="Verify literal tr() keys in first-party GDScript files exist in translations.csv."
    )
    parser.add_argument(
        "paths",
        nargs="*",
        type=Path,
        help="Optional .gd files or directories to scan (defaults to repository root).",
    )
    parser.add_argument(
        "--csv",
        type=Path,
        default=None,
        help="Optional path to translations.csv (defaults to translations/translations.csv).",
    )
    args = parser.parse_args(argv)

    repo_root = Path(__file__).resolve().parents[2]
    csv_path = args.csv if args.csv is not None else repo_root / "translations" / "translations.csv"
    catalog_keys = load_translation_keys(csv_path)
    gd_files = collect_gd_files(args.paths, repo_root)

    all_violations: list[Violation] = []
    for gd_file in gd_files:
        all_violations.extend(check_file(gd_file, catalog_keys))

    if all_violations:
        for v in all_violations:
            try:
                display_path = v.path.resolve().relative_to(repo_root).as_posix()
            except ValueError:
                display_path = v.path.as_posix()
            print(f"{display_path}:{v.line}: missing translation key {v.key!r}", file=sys.stderr)
            print(f"    {v.snippet}", file=sys.stderr)
        print(
            f"\nFound {len(all_violations)} missing translation key(s). "
            "Add them to translations/translations.csv and re-import the .translation files.",
            file=sys.stderr,
        )
        return 1

    print(
        f"Checked {len(gd_files)} GDScript file(s) against {len(catalog_keys)} translation key(s): "
        "all literal tr() keys are present."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
