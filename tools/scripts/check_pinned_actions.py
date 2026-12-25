#!/usr/bin/env python3
"""Verify that all external GitHub Actions references are pinned to 40-char commit SHAs.

Scans YAML files under ``.github/workflows/`` and ``.github/actions/`` (or explicit
file/directory paths passed on the CLI) and rejects any external ``uses:`` entry
that does not pin to a full 40-character hexadecimal commit SHA. Local composite
actions starting with ``./`` are allowed.
"""

from __future__ import annotations

import argparse
import re
import sys
from dataclasses import dataclass
from pathlib import Path

YAML_SUFFIXES = frozenset({".yml", ".yaml"})

# Matches a YAML mapping key starting a multiline block scalar (e.g. `run: |`, `- run: >-`, `script: |2`).
BLOCK_SCALAR_HEADER_RE = re.compile(
    r"^(?P<indent>[ \t]*)(?P<dash>-\s+)?[^#\n:][^#\n]*:\s*[|>][0-9+-]*\s*(?:#.*)?$"
)

# Matches a YAML `uses:` mapping entry (either standalone or as the first key of a sequence item).
USES_LINE_RE = re.compile(r"^[ \t]*(?:-\s+)?uses\s*:\s*(?P<raw_value>.*)$")

# Matches an external GitHub Action (including sub-path actions like owner/repo/path@<40-hex-sha>).
PINNED_ACTION_RE = re.compile(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_./-]+@[0-9a-fA-F]{40}$")


@dataclass(frozen=True)
class Violation:
    """A single unpinned GitHub Action reference."""

    path: Path
    line: int
    target: str
    reason: str
    snippet: str


def _leading_indent(line: str) -> int:
    """Return the number of leading whitespace columns (expanding tabs to 2 spaces)."""
    expanded = line.expandtabs(2)
    return len(expanded) - len(expanded.lstrip(" "))


def _extract_yaml_scalar(raw_value: str) -> str:
    """Extract the scalar string value from a YAML ``uses:`` right-hand side.

    Handles single-quoted strings, double-quoted strings, and unquoted values with
    optional inline ``# ...`` comments.
    """
    value = raw_value.strip()
    if not value or value.startswith("#"):
        return ""

    if value[0] == '"':
        chars: list[str] = []
        i = 1
        n = len(value)
        while i < n:
            ch = value[i]
            if ch == "\\" and i + 1 < n:
                chars.append(value[i + 1])
                i += 2
                continue
            if ch == '"':
                break
            chars.append(ch)
            i += 1
        return "".join(chars).strip()

    if value[0] == "'":
        chars = []
        i = 1
        n = len(value)
        while i < n:
            ch = value[i]
            if ch == "'" and i + 1 < n and value[i + 1] == "'":
                chars.append("'")
                i += 2
                continue
            if ch == "'":
                break
            chars.append(ch)
            i += 1
        return "".join(chars).strip()

    # Unquoted YAML plain scalar: an inline comment begins at whitespace followed by `#`.
    comment_match = re.search(r"[ \t]+#", value)
    if comment_match:
        value = value[: comment_match.start()]
    return value.strip()


def is_allowed_uses_target(target: str) -> bool:
    """Return True if a ``uses:`` target is a local ``./`` action or pinned to a 40-char hex SHA."""
    if target.startswith("./"):
        return True
    return bool(PINNED_ACTION_RE.fullmatch(target))


def check_file(path: Path) -> list[Violation]:
    """Scan a single workflow or composite action YAML file for unpinned ``uses:`` references."""
    source = path.read_text(encoding="utf-8", errors="replace")
    violations: list[Violation] = []

    in_block_scalar = False
    block_parent_indent = -1

    for line_no, raw_line in enumerate(source.splitlines(), start=1):
        stripped = raw_line.strip()

        if in_block_scalar:
            if not stripped:
                continue
            if _leading_indent(raw_line) > block_parent_indent:
                continue
            in_block_scalar = False
            block_parent_indent = -1

        if not stripped or stripped.startswith("#"):
            continue

        block_match = BLOCK_SCALAR_HEADER_RE.match(raw_line)
        if block_match:
            indent_prefix = block_match.group("indent") + (block_match.group("dash") or "")
            block_parent_indent = len(indent_prefix.expandtabs(2))
            in_block_scalar = True
            continue

        uses_match = USES_LINE_RE.match(raw_line)
        if not uses_match:
            continue

        target = _extract_yaml_scalar(uses_match.group("raw_value"))
        if not target:
            violations.append(
                Violation(
                    path=path,
                    line=line_no,
                    target="",
                    reason="empty 'uses:' target",
                    snippet=stripped,
                )
            )
            continue

        if not is_allowed_uses_target(target):
            violations.append(
                Violation(
                    path=path,
                    line=line_no,
                    target=target,
                    reason=(
                        f"unpinned external action '{target}': "
                        "pin to a 40-character commit SHA (e.g. owner/repo@<40-hex-sha> # vX.Y.Z)"
                    ),
                    snippet=stripped,
                )
            )

    return violations


def collect_yaml_files(paths: list[Path], repo_root: Path) -> list[Path]:
    """Resolve input files/directories into sorted workflow/action YAML files."""
    if paths:
        targets = paths
    else:
        targets = [
            repo_root / ".github" / "workflows",
            repo_root / ".github" / "actions",
        ]

    found: set[Path] = set()
    for target in targets:
        if target.is_dir():
            for candidate in target.rglob("*"):
                if candidate.is_file() and candidate.suffix.lower() in YAML_SUFFIXES:
                    found.add(candidate)
        elif target.is_file() and target.suffix.lower() in YAML_SUFFIXES:
            found.add(target)

    return sorted(found)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Ensure all external GitHub Actions in .github/workflows/ and .github/actions/ "
            "are pinned to 40-character hexadecimal commit SHAs."
        )
    )
    parser.add_argument(
        "paths",
        nargs="*",
        type=Path,
        help=(
            "Optional YAML files or directories to scan "
            "(defaults to .github/workflows and .github/actions)."
        ),
    )
    args = parser.parse_args(argv)

    repo_root = Path(__file__).resolve().parents[2]
    yaml_files = collect_yaml_files(args.paths, repo_root)

    all_violations: list[Violation] = []
    for yaml_file in yaml_files:
        all_violations.extend(check_file(yaml_file))

    if all_violations:
        for v in all_violations:
            try:
                display_path = v.path.resolve().relative_to(repo_root).as_posix()
            except ValueError:
                display_path = v.path.as_posix()
            print(f"{display_path}:{v.line}: {v.reason}", file=sys.stderr)
            print(f"    {v.snippet}", file=sys.stderr)
        print(
            f"\nFound {len(all_violations)} unpinned GitHub Action reference(s). "
            "Pin every external 'uses:' entry to a 40-character commit SHA.",
            file=sys.stderr,
        )
        return 1

    print(
        f"Checked {len(yaml_files)} workflow/action file(s): "
        "all external GitHub Actions are pinned to 40-character commit SHAs."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
