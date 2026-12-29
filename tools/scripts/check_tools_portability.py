#!/usr/bin/env python3
"""Verify that source files under tools/, addons/, and levels/ contain no hardcoded author/machine paths.

Scans text files under ``tools/``, ``addons/``, and ``levels/`` (or explicitly
supplied file paths) for machine-specific home-directory, macOS user-directory,
and Desktop paths. Exits with code 0 when clean and code 1 when violations are
found.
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

from gdscript_check_utils import is_excluded  # noqa: E402

# Constructed via concatenation so this validator itself does not trigger raw
# substring scans for forbidden path prefixes.
FORBIDDEN_PATTERNS: tuple[tuple[str, re.Pattern[str]], ...] = (
    ("Linux home path", re.compile("/" + "home/")),
    ("macOS user path", re.compile("/" + "Users/")),
    ("Desktop path", re.compile("~" + "/Desktop")),
)

DEFAULT_SCAN_DIRS: tuple[str, ...] = ("tools", "addons", "levels")

ALLOWLIST_COMMENT = "portability: ignore"

EXCLUDED_DIRS = frozenset({
    ".git",
    ".venv",
    "__pycache__",
    ".pytest_cache",
    ".mypy_cache",
    ".ruff_cache",
    "node_modules",
})

BINARY_EXTENSIONS = frozenset({
    ".png",
    ".jpg",
    ".jpeg",
    ".webp",
    ".bmp",
    ".gif",
    ".ico",
    ".glb",
    ".gltf",
    ".blend",
    ".fbx",
    ".obj",
    ".wav",
    ".ogg",
    ".ogv",
    ".mp3",
    ".mp4",
    ".tga",
    ".exr",
    ".zip",
    ".tar",
    ".gz",
    ".pyc",
    ".so",
    ".dll",
    ".exe",
    ".ttf",
    ".otf",
    ".woff",
    ".woff2",
})


@dataclass(frozen=True)
class Violation:
    """A single hardcoded-path violation."""

    path: Path
    line: int
    label: str
    snippet: str


def scan_file(path: Path, repo_root: Path) -> list[Violation]:
    """Scan a single text file for forbidden hardcoded machine paths."""
    if not path.is_file() or is_excluded(
        path,
        repo_root,
        excluded_dirs=EXCLUDED_DIRS,
        excluded_suffixes=BINARY_EXTENSIONS,
    ):
        return []

    try:
        raw = path.read_bytes()
    except OSError:
        return []

    # Skip binary files containing NUL bytes
    if b"\x00" in raw[:8192]:
        return []

    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError:
        text = raw.decode("utf-8", errors="replace")

    violations: list[Violation] = []
    for line_no, line in enumerate(text.splitlines(), start=1):
        if ALLOWLIST_COMMENT in line:
            continue
        for label, pattern in FORBIDDEN_PATTERNS:
            if pattern.search(line):
                violations.append(
                    Violation(
                        path=path,
                        line=line_no,
                        label=label,
                        snippet=line.strip()[:120],
                    )
                )
    return violations


def iter_tool_files(repo_root: Path) -> list[Path]:
    """Return all non-excluded files under DEFAULT_SCAN_DIRS (tools/, addons/, levels/)."""
    files: list[Path] = []
    for rel_dir in DEFAULT_SCAN_DIRS:
        scan_dir = repo_root / rel_dir
        if not scan_dir.is_dir():
            continue
        for path in sorted(scan_dir.rglob("*")):
            if path.is_file() and not is_excluded(
                path,
                repo_root,
                excluded_dirs=EXCLUDED_DIRS,
                excluded_suffixes=BINARY_EXTENSIONS,
            ):
                files.append(path)
    return files


def main(argv: list[str] | None = None) -> int:
    scan_dirs_display = ", ".join(f"{d}/" for d in DEFAULT_SCAN_DIRS)
    parser = argparse.ArgumentParser(
        description=(
            f"Check files under {scan_dirs_display} for hardcoded machine-specific paths."
        )
    )
    parser.add_argument(
        "paths",
        nargs="*",
        help=(
            f"Optional specific files or directories to scan "
            f"(defaults to scanning {scan_dirs_display})."
        ),
    )
    args = parser.parse_args(argv)

    repo_root = Path(__file__).resolve().parents[2]
    if args.paths:
        targets = [Path(p) for p in args.paths]
    else:
        targets = iter_tool_files(repo_root)

    all_violations: list[Violation] = []
    for target in targets:
        resolved = target if target.is_absolute() else (repo_root / target)
        if resolved.is_dir():
            for child in sorted(resolved.rglob("*")):
                all_violations.extend(scan_file(child, repo_root))
        else:
            all_violations.extend(scan_file(resolved, repo_root))

    if all_violations:
        print(
            f"ERROR: Found {len(all_violations)} hardcoded author/machine path(s):",
            file=sys.stderr,
        )
        for v in all_violations:
            try:
                rel = v.path.resolve().relative_to(repo_root.resolve())
            except ValueError:
                rel = v.path
            print(f"  {rel}:{v.line}: [{v.label}] {v.snippet}", file=sys.stderr)
        print(
            "\nUse res:// paths in Godot scenes/resources or "
            "tools/blender/common/paths.py (REPO_ROOT, resolve_output_dir, "
            "resolve_ref_path, BELLASDK_ROOT, BELLASDK_REFS_DIR) / CLI flags instead.",
            file=sys.stderr,
        )
        return 1

    print(
        f"OK: Scanned {len(targets)} target(s) across {scan_dirs_display}; "
        "no hardcoded author paths found."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
