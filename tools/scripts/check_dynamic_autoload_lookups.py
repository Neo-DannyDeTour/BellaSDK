#!/usr/bin/env python3
"""Verify that non-@tool runtime GDScript files do not dynamically look up .gd autoloads via /root.

Parses ``[autoload]`` entries from ``project.godot``, resolves ``uid://`` references to distinguish
``.gd``-backed autoloads from ``.tscn``-backed autoloads, and fails if non-``@tool`` runtime
scripts perform dynamic root lookups (``get_node_or_null("/root/<Autoload>")``,
``get_node("/root/<Autoload>")``, ``has_node("/root/<Autoload>")``,
``*.root.get_node_or_null("<Autoload>")``, or ``^"/root/<Autoload>"`` NodePath literals) against
any ``.gd``-backed autoload without an explicit allowlist comment.
"""

from __future__ import annotations

import argparse
import re
import sys
from dataclasses import dataclass
from pathlib import Path

EXCLUDED_DIRS = frozenset({"addons", "test", ".godot", ".git"})
EXCLUDED_REL_PATHS = frozenset({"core/singletons/system_locator.gd"})
ALLOWLIST_COMMENT = "dynamic-autoload-lookup: ignore"

# Matches top-level @tool annotation (outside comments/strings).
TOOL_ANNOTATION_RE = re.compile(r"^\s*@tool\b", re.MULTILINE)

# Matches uid="uid://..." in .tscn file headers.
TSCN_UID_RE = re.compile(r'uid="(uid://[^"]+)"')

# Matches get_node_or_null("/root/Name"), get_node("/root/Name"), has_node("/root/Name")
# with optional ^ or & prefix and single or double quotes.
ROOT_PATH_CALL_RE = re.compile(
    r"""\b(?:get_node_or_null|get_node|has_node)\s*\(\s*[&^]?(?:"/root/([A-Za-z_][A-Za-z0-9_]*)"|'/root/([A-Za-z_][A-Za-z0-9_]*)')\s*\)"""
)

# Matches *.root.get_node_or_null("Name"), *.root.get_node("Name"), *.root.has_node("Name").
TREE_ROOT_CALL_RE = re.compile(
    r"""\broot\s*\.\s*(?:get_node_or_null|get_node|has_node)\s*\(\s*[&^]?(?:"([A-Za-z_][A-Za-z0-9_]*)"|'([A-Za-z_][A-Za-z0-9_]*)')\s*\)"""
)

# Matches NodePath literals pointing directly to /root/<Autoload> (e.g. const P = ^"/root/Global").
NODEPATH_LITERAL_RE = re.compile(
    r"""\^(?:"/root/([A-Za-z_][A-Za-z0-9_]*)"|'/root/([A-Za-z_][A-Za-z0-9_]*)')"""
)


@dataclass(frozen=True)
class Violation:
    """A single dynamic root lookup violation against a .gd-backed autoload."""

    path: Path
    line: int
    autoload: str
    snippet: str


def _mask_comments(source: str) -> str:
    """Replace '#' comments with spaces while preserving string literals, offsets, and newlines."""
    out: list[str] = []
    i = 0
    n = len(source)
    while i < n:
        ch = source[i]
        # Triple-quoted string: keep verbatim
        if source[i : i + 3] in ('"""', "'''"):
            quote = source[i : i + 3]
            out.append(quote)
            i += 3
            while i < n:
                if source[i : i + 3] == quote:
                    out.append(quote)
                    i += 3
                    break
                out.append(source[i])
                i += 1
            continue
        # Single- or double-quoted string: keep verbatim
        if ch in ('"', "'"):
            quote = ch
            out.append(ch)
            i += 1
            while i < n:
                c = source[i]
                if c == "\\" and i + 1 < n:
                    out.append(c)
                    out.append(source[i + 1])
                    i += 2
                    continue
                out.append(c)
                i += 1
                if c == quote:
                    break
            continue
        # Line comment: replace with spaces until newline
        if ch == "#":
            while i < n and source[i] != "\n":
                out.append(" ")
                i += 1
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def _build_uid_map(repo_root: Path) -> dict[str, str]:
    """Map uid:// strings to res:// paths using .uid sidecars and .tscn headers."""
    uid_map: dict[str, str] = {}
    for uid_file in repo_root.rglob("*.uid"):
        if any(part in EXCLUDED_DIRS for part in uid_file.relative_to(repo_root).parts):
            continue
        uid = uid_file.read_text(encoding="utf-8", errors="replace").strip()
        if uid.startswith("uid://"):
            target = uid_file.with_suffix("").relative_to(repo_root).as_posix()
            uid_map[uid] = f"res://{target}"

    for tscn_file in repo_root.rglob("*.tscn"):
        if any(part in EXCLUDED_DIRS for part in tscn_file.relative_to(repo_root).parts):
            continue
        with tscn_file.open(encoding="utf-8", errors="replace") as handle:
            first_line = handle.readline()
        match = TSCN_UID_RE.search(first_line)
        if match:
            rel = tscn_file.relative_to(repo_root).as_posix()
            uid_map[match.group(1)] = f"res://{rel}"

    return uid_map


def parse_gd_autoloads(repo_root: Path) -> frozenset[str]:
    """Return the set of .gd-backed autoload names registered in project.godot."""
    project_file = repo_root / "project.godot"
    if not project_file.is_file():
        raise FileNotFoundError(f"Expected project.godot at {project_file}")

    uid_map = _build_uid_map(repo_root)
    in_autoload = False
    gd_autoloads: set[str] = set()

    for raw_line in project_file.read_text(encoding="utf-8", errors="replace").splitlines():
        line = raw_line.strip()
        if not line or line.startswith(";"):
            continue
        if line.startswith("["):
            in_autoload = line == "[autoload]"
            continue
        if not in_autoload or "=" not in line:
            continue

        name, raw_val = line.split("=", 1)
        autoload_name = name.strip()
        target = raw_val.strip().strip('"').lstrip("*")
        resolved = uid_map.get(target, target)
        if resolved.endswith(".gd"):
            gd_autoloads.add(autoload_name)

    return frozenset(gd_autoloads)


def _is_excluded(path: Path, repo_root: Path) -> bool:
    try:
        rel = path.resolve().relative_to(repo_root.resolve())
        rel_parts = rel.parts
        rel_posix = rel.as_posix()
    except ValueError:
        rel_parts = path.parts
        rel_posix = path.as_posix()
    if any(part in EXCLUDED_DIRS for part in rel_parts):
        return True
    return rel_posix in EXCLUDED_REL_PATHS


def _is_allowlisted(lines: list[str], line_no: int) -> bool:
    """Return True if the target line or its immediately preceding comment line has the ignore token."""
    idx = line_no - 1
    if 0 <= idx < len(lines) and ALLOWLIST_COMMENT in lines[idx]:
        return True
    prev_idx = idx - 1
    while prev_idx >= 0:
        prev_stripped = lines[prev_idx].strip()
        if not prev_stripped:
            return False
        if prev_stripped.startswith("#"):
            if ALLOWLIST_COMMENT in prev_stripped:
                return True
            prev_idx -= 1
            continue
        return False
    return False


def check_file(path: Path, gd_autoloads: frozenset[str]) -> list[Violation]:
    """Scan a single non-@tool GDScript file for dynamic .gd autoload root lookups."""
    source = path.read_text(encoding="utf-8", errors="replace")
    masked = _mask_comments(source)

    if TOOL_ANNOTATION_RE.search(masked):
        return []

    lines = source.splitlines()
    violations: list[Violation] = []
    seen_lines: set[tuple[int, str]] = set()

    for pattern in (ROOT_PATH_CALL_RE, TREE_ROOT_CALL_RE, NODEPATH_LITERAL_RE):
        for match in pattern.finditer(masked):
            autoload = match.group(1) or match.group(2)
            if autoload not in gd_autoloads:
                continue
            line_no = source.count("\n", 0, match.start()) + 1
            if _is_allowlisted(lines, line_no):
                continue
            key = (line_no, autoload)
            if key in seen_lines:
                continue
            seen_lines.add(key)
            line_text = lines[line_no - 1] if 0 < line_no <= len(lines) else ""
            violations.append(
                Violation(
                    path=path,
                    line=line_no,
                    autoload=autoload,
                    snippet=line_text.strip(),
                )
            )

    violations.sort(key=lambda v: (v.line, v.autoload))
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
            "Ensure non-@tool runtime GDScript files call .gd-backed autoloads directly "
            "instead of using dynamic /root/<Autoload> or root.get_node_or_null() lookups."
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
    gd_autoloads = parse_gd_autoloads(repo_root)
    gd_files = collect_gd_files(args.paths, repo_root)

    all_violations: list[Violation] = []
    for gd_file in gd_files:
        all_violations.extend(check_file(gd_file, gd_autoloads))

    if all_violations:
        for v in all_violations:
            try:
                display_path = v.path.resolve().relative_to(repo_root).as_posix()
            except ValueError:
                display_path = v.path.as_posix()
            print(
                f"{display_path}:{v.line}: dynamic root lookup for .gd autoload '{v.autoload}'",
                file=sys.stderr,
            )
            print(f"    {v.snippet}", file=sys.stderr)
        print(
            f"\nFound {len(all_violations)} dynamic autoload root lookup(s). "
            "Reference registered .gd autoloads directly (e.g. `GlobalSettings.get_setting(...)` "
            "or `SmokeManager.is_line_of_sight_obscured(...)`) so Godot enforces static types. "
            f"For documented init-order cycles or special cases, add `# {ALLOWLIST_COMMENT}`.",
            file=sys.stderr,
        )
        return 1

    print(
        f"Checked {len(gd_files)} GDScript file(s) against {len(gd_autoloads)} .gd autoload(s): "
        "no disallowed dynamic autoload root lookups found."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
