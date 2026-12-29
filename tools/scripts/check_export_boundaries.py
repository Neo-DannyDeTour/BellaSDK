#!/usr/bin/env python3
"""Static export-boundary checker driven by export_presets.cfg (zero allowlist).

Enforces that no shipped (non-excluded) GDScript, scene (.tscn), or resource (.tres)
file statically references any ``class_name`` or ``res://`` path excluded by
``export_presets.cfg``.
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass
import fnmatch
import os
import pathlib
import re
import sys
from typing import Sequence

EXCLUDE_FILTER_RE = re.compile(r'^\s*exclude_filter\s*=\s*"([^"]*)"', re.MULTILINE)
CLASS_NAME_RE = re.compile(r"^\s*class_name\s+([A-Za-z_][A-Za-z0-9_]*)\b", re.MULTILINE)
PRELOAD_RES_RE = re.compile(r"""\bpreload\s*\(\s*["']res://([^"']+)["']\s*\)""")
RES_PATH_RE = re.compile(r'res://([^\s"\'\)>,]+)')
SKIP_DIR_NAMES = frozenset({".git", ".godot", ".venv", "venv", "__pycache__", "build"})


@dataclass(frozen=True, order=True)
class Violation:
    """Single static export-boundary violation."""

    file: str
    line: int
    kind: str
    target: str
    detail: str


def normalize_res_path(path_str: str) -> str:
    """Normalize a ``res://`` or relative repository path to forward-slash relative form."""
    normalized = path_str.strip().replace("\\", "/")
    if normalized.startswith("res://"):
        normalized = normalized[len("res://") :]
    return normalized.lstrip("/")


def parse_exclude_filters(export_presets_path: pathlib.Path) -> tuple[str, ...]:
    """Return sorted unique exclude_filter glob patterns across all export presets."""
    text = export_presets_path.read_text(encoding="utf-8")
    patterns: set[str] = set()
    for match in EXCLUDE_FILTER_RE.finditer(text):
        for raw_part in match.group(1).split(","):
            part = normalize_res_path(raw_part)
            if part:
                patterns.add(part)
    if not patterns:
        raise ValueError(f"No exclude_filter patterns found in '{export_presets_path}'.")
    return tuple(sorted(patterns))


def is_excluded_path(rel_path: str, exclude_filters: Sequence[str]) -> bool:
    """Return True if ``rel_path`` matches any exclude_filter glob pattern."""
    normalized = normalize_res_path(rel_path).lower()
    for pattern in exclude_filters:
        pat_lower = normalize_res_path(pattern).lower()
        if fnmatch.fnmatchcase(normalized, pat_lower):
            return True
    return False


def _iter_repo_files(repo_root: pathlib.Path, suffixes: tuple[str, ...]) -> list[pathlib.Path]:
    """Yield sorted files under ``repo_root`` matching ``suffixes``, skipping hidden/build dirs."""
    matched: list[pathlib.Path] = []
    for dirpath, dirnames, filenames in os.walk(repo_root):
        dirnames[:] = sorted(
            d for d in dirnames if d not in SKIP_DIR_NAMES and not d.startswith(".")
        )
        base = pathlib.Path(dirpath)
        for filename in sorted(filenames):
            if filename.endswith(suffixes):
                matched.append(base / filename)
    return matched


def _strip_gdscript_comments_and_strings(line: str) -> str:
    """Remove string literal contents and ``#`` comments from a single GDScript line."""
    out: list[str] = []
    i = 0
    length = len(line)
    in_quote: str | None = None
    while i < length:
        ch = line[i]
        if in_quote is not None:
            if ch == "\\" and i + 1 < length:
                i += 2
                continue
            if ch == in_quote:
                in_quote = None
            i += 1
            continue
        if ch == "#":
            break
        if ch in ('"', "'"):
            in_quote = ch
            out.append(" ")
            i += 1
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def _strip_gdscript_comment_only(line: str) -> str:
    """Remove trailing ``#`` comments outside string literals from a single GDScript line."""
    in_quote: str | None = None
    i = 0
    length = len(line)
    while i < length:
        ch = line[i]
        if in_quote is not None:
            if ch == "\\" and i + 1 < length:
                i += 2
                continue
            if ch == in_quote:
                in_quote = None
            i += 1
            continue
        if ch == "#":
            return line[:i]
        if ch in ('"', "'"):
            in_quote = ch
        i += 1
    return line


def collect_excluded_class_names(
    repo_root: pathlib.Path,
    exclude_filters: Sequence[str],
) -> dict[str, str]:
    """Map every ``class_name`` declared inside an excluded ``.gd`` file to its relative path."""
    excluded_classes: dict[str, str] = {}
    for gd_path in _iter_repo_files(repo_root, (".gd",)):
        rel = gd_path.relative_to(repo_root).as_posix()
        if not is_excluded_path(rel, exclude_filters):
            continue
        text = gd_path.read_text(encoding="utf-8", errors="replace")
        match = CLASS_NAME_RE.search(text)
        if match:
            excluded_classes[match.group(1)] = rel
    return excluded_classes


def find_export_boundary_violations(
    repo_root: pathlib.Path,
    export_presets_path: pathlib.Path | None = None,
) -> list[Violation]:
    """Scan ``repo_root`` and return all static export-boundary violations (zero allowlist)."""
    presets_file = export_presets_path or (repo_root / "export_presets.cfg")
    exclude_filters = parse_exclude_filters(presets_file)
    excluded_classes = collect_excluded_class_names(repo_root, exclude_filters)

    class_pattern: re.Pattern[str] | None = None
    if excluded_classes:
        class_pattern = re.compile(
            r"\b(" + "|".join(re.escape(name) for name in sorted(excluded_classes)) + r")\b"
        )

    violations: list[Violation] = []

    for gd_path in _iter_repo_files(repo_root, (".gd",)):
        rel = gd_path.relative_to(repo_root).as_posix()
        if is_excluded_path(rel, exclude_filters):
            continue
        text = gd_path.read_text(encoding="utf-8", errors="replace")
        for lineno, raw_line in enumerate(text.splitlines(), 1):
            code_no_strings = _strip_gdscript_comments_and_strings(raw_line)
            if class_pattern is not None:
                for match in class_pattern.finditer(code_no_strings):
                    cls_name = match.group(1)
                    decl_path = excluded_classes[cls_name]
                    violations.append(
                        Violation(
                            file=rel,
                            line=lineno,
                            kind="script_class_name",
                            target=cls_name,
                            detail=(
                                f"References excluded class_name '{cls_name}' "
                                f"(declared in '{decl_path}')."
                            ),
                        )
                    )

            code_with_strings = _strip_gdscript_comment_only(raw_line)
            for match in PRELOAD_RES_RE.finditer(code_with_strings):
                target_path = normalize_res_path(match.group(1))
                if is_excluded_path(target_path, exclude_filters):
                    violations.append(
                        Violation(
                            file=rel,
                            line=lineno,
                            kind="script_preload",
                            target=f"res://{target_path}",
                            detail=f"Statically preloads excluded resource 'res://{target_path}'.",
                        )
                    )

    for res_path in _iter_repo_files(repo_root, (".tscn", ".tres")):
        rel = res_path.relative_to(repo_root).as_posix()
        if is_excluded_path(rel, exclude_filters):
            continue
        text = res_path.read_text(encoding="utf-8", errors="replace")
        for lineno, raw_line in enumerate(text.splitlines(), 1):
            for match in RES_PATH_RE.finditer(raw_line):
                target_path = normalize_res_path(match.group(1))
                if is_excluded_path(target_path, exclude_filters):
                    violations.append(
                        Violation(
                            file=rel,
                            line=lineno,
                            kind="scene_resource",
                            target=f"res://{target_path}",
                            detail=f"References excluded resource 'res://{target_path}'.",
                        )
                    )

    return sorted(violations)


def main(argv: Sequence[str] | None = None) -> int:
    """CLI entrypoint."""
    parser = argparse.ArgumentParser(
        description=(
            "Verify zero non-excluded scripts, scenes, or resources reference paths or "
            "class_names excluded by export_presets.cfg."
        )
    )
    parser.add_argument(
        "--repo-root",
        type=pathlib.Path,
        default=pathlib.Path(__file__).resolve().parents[2],
        help="Repository root directory to audit (defaults to BellaSDK root).",
    )
    parser.add_argument(
        "--export-presets",
        type=pathlib.Path,
        default=None,
        help="Path to export_presets.cfg (defaults to <repo-root>/export_presets.cfg).",
    )
    args = parser.parse_args(argv)

    repo_root = args.repo_root.resolve()
    presets_path = args.export_presets.resolve() if args.export_presets else None

    try:
        violations = find_export_boundary_violations(repo_root, presets_path)
    except (OSError, ValueError) as exc:
        print(f"ERROR: Export boundary check failed to run: {exc}", file=sys.stderr)
        return 1

    in_gha = os.environ.get("GITHUB_ACTIONS", "").lower() == "true"
    if violations:
        print(
            f"ERROR: Export boundary check failed with {len(violations)} violation(s):",
            file=sys.stderr,
        )
        for v in violations:
            if in_gha:
                print(f"::error file={v.file},line={v.line}::{v.detail}")
            print(f"  - {v.file}:{v.line} [{v.kind}] {v.detail}", file=sys.stderr)
        return 1

    print(
        "OK: Export boundary check passed (0 script class_name/preload violations, "
        "0 scene/resource ext_resource violations)."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
