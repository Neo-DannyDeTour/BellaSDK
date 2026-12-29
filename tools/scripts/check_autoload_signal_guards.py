#!/usr/bin/env python3
"""Verify that first-party GDScript files do not guard statically declared autoload signals.

Parses static ``signal`` declarations from ``core/events.gd`` (``Events``) and
``core/global_settings.gd`` (``GlobalSettings``) and fails if first-party scripts
call ``Events.has_signal(...)`` or ``GlobalSettings.has_signal(...)`` for any
statically declared signal.
"""

from __future__ import annotations

import argparse
import re
import sys
from dataclasses import dataclass
from pathlib import Path

EXCLUDED_DIRS = frozenset({"test", ".godot", ".git"})
FIRST_PARTY_ADDONS = frozenset({"detour_event_sequencer", "molotok", "ci_tools", "KGB_Agent"})
ALLOWLIST_COMMENT = "autoload-signal-guard: ignore"

AUTOLOAD_SOURCES: dict[str, Path] = {
    "Events": Path("core/events.gd"),
    "GlobalSettings": Path("core/global_settings.gd"),
}

# Matches top-level GDScript signal declarations: `signal foo` or `signal foo(...)`.
SIGNAL_DECL_RE = re.compile(r"^\s*signal\s+([A-Za-z_][A-Za-z0-9_]*)\b", re.MULTILINE)
# Matches `Events.has_signal(` or `GlobalSettings.has_signal(` (not preceded by `.`).
HAS_SIGNAL_RE = re.compile(r"(?<!\.)\b(Events|GlobalSettings)\s*\.\s*has_signal\s*\(")
# Matches a GDScript String or StringName literal as the sole argument to has_signal().
SIGNAL_LITERAL_ARG_RE = re.compile(
    r"""^\s*&?(?:"([A-Za-z_][A-Za-z0-9_]*)"|'([A-Za-z_][A-Za-z0-9_]*)')\s*\)"""
)


@dataclass(frozen=True)
class Violation:
    """A single redundant autoload has_signal() violation."""

    path: Path
    line: int
    autoload: str
    signal_name: str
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


def parse_declared_signals(repo_root: Path) -> dict[str, frozenset[str]]:
    """Parse static signal declarations for each monitored autoload singleton."""
    declared: dict[str, frozenset[str]] = {}
    for autoload, rel_path in AUTOLOAD_SOURCES.items():
        script_path = repo_root / rel_path
        if not script_path.is_file():
            raise FileNotFoundError(
                f"Expected autoload script '{rel_path.as_posix()}' for '{autoload}' at {script_path}"
            )
        source = script_path.read_text(encoding="utf-8", errors="replace")
        masked = _mask_strings_and_comments(source)
        signals = frozenset(m.group(1) for m in SIGNAL_DECL_RE.finditer(masked))
        declared[autoload] = signals
    return declared


def _is_excluded(path: Path, repo_root: Path) -> bool:
    try:
        rel_parts = path.resolve().relative_to(repo_root.resolve()).parts
    except ValueError:
        rel_parts = path.parts
    if any(part in EXCLUDED_DIRS for part in rel_parts):
        return True
    if "addons" in rel_parts:
        addons_idx = rel_parts.index("addons")
        if addons_idx + 2 >= len(rel_parts):
            return True
        if rel_parts[addons_idx + 1] not in FIRST_PARTY_ADDONS:
            return True
    return False


def check_file(path: Path, declared_signals: dict[str, frozenset[str]]) -> list[Violation]:
    """Scan a single GDScript file for redundant autoload has_signal() guards."""
    source = path.read_text(encoding="utf-8", errors="replace")
    masked = _mask_strings_and_comments(source)
    lines = source.splitlines()
    violations: list[Violation] = []

    for match in HAS_SIGNAL_RE.finditer(masked):
        start = match.start()
        end = match.end()
        autoload = match.group(1)
        line_no = source.count("\n", 0, start) + 1
        line_text = lines[line_no - 1] if 0 < line_no <= len(lines) else ""

        if ALLOWLIST_COMMENT in line_text:
            continue

        arg_match = SIGNAL_LITERAL_ARG_RE.match(source[end:])
        if not arg_match:
            continue

        signal_name = arg_match.group(1) or arg_match.group(2)
        if signal_name in declared_signals.get(autoload, frozenset()):
            violations.append(
                Violation(
                    path=path,
                    line=line_no,
                    autoload=autoload,
                    signal_name=signal_name,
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
        description=(
            "Ensure first-party GDScript files do not use redundant has_signal() guards "
            "on statically declared Events or GlobalSettings signals."
        )
    )
    parser.add_argument(
        "paths",
        nargs="*",
        type=Path,
        help="Optional .gd files or directories to scan (defaults to repository root).",
    )
    args = parser.parse_args(argv)

    repo_root = Path(__file__).resolve().parents[2]
    declared_signals = parse_declared_signals(repo_root)
    gd_files = collect_gd_files(args.paths, repo_root)

    all_violations: list[Violation] = []
    for gd_file in gd_files:
        all_violations.extend(check_file(gd_file, declared_signals))

    if all_violations:
        for v in all_violations:
            try:
                display_path = v.path.resolve().relative_to(repo_root).as_posix()
            except ValueError:
                display_path = v.path.as_posix()
            print(
                f"{display_path}:{v.line}: redundant {v.autoload}.has_signal() guard "
                f"for statically declared signal '{v.signal_name}'",
                file=sys.stderr,
            )
            print(f"    {v.snippet}", file=sys.stderr)
        print(
            f"\nFound {len(all_violations)} redundant autoload has_signal() guard(s). "
            "Access typed signal properties directly (e.g. `Events.<signal>.connect(...)` "
            "or `GlobalSettings.setting_changed.connect(...)`). "
            f"For genuine dynamic signals, add `# {ALLOWLIST_COMMENT}`.",
            file=sys.stderr,
        )
        return 1

    print(
        f"Checked {len(gd_files)} GDScript file(s): no redundant Events/GlobalSettings "
        "has_signal() guards found."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
