#!/usr/bin/env python3
"""Verify that first-party .gdshader files do not request unused screen-texture mipmaps.

Under Godot Forward Plus, declaring ``filter_linear_mipmap`` (or any mipmap filter
hint) on a ``hint_screen_texture`` uniform forces full-viewport Gaussian mipmap
downsample passes every frame whenever the material is visible. Shaders that only
sample mip 0 (via ``texture(...)`` or ``textureLod(..., 0.0)``) must use
``filter_linear`` instead.
"""

from __future__ import annotations

import argparse
import re
import sys
from dataclasses import dataclass
from pathlib import Path

EXCLUDED_DIRS = frozenset({"addons", ".godot", ".git"})
ALLOWLIST_COMMENT = "screen-texture-mipmap: ignore"

# Matches a `uniform sampler2D <name> : <hints>;` declaration (including multi-line).
SCREEN_SAMPLER_DECL_RE = re.compile(
    r"\buniform\s+sampler2D\s+(?P<name>[A-Za-z_][A-Za-z0-9_]*)\s*:\s*(?P<hints>[^;]+);",
    re.DOTALL,
)
HINT_SCREEN_TEXTURE_RE = re.compile(r"\bhint_screen_texture\b")
MIPMAP_FILTER_HINT_RE = re.compile(
    r"\b(filter_(?:linear|nearest)_mipmap(?:_anisotropic)?)\b"
)
ZERO_LITERAL_RE = re.compile(r"^[+-]?(?:0+(?:\.0*)?|\.0+)[fFuU]?$")


@dataclass(frozen=True)
class Violation:
    """A single unused screen-texture mipmap hint violation."""

    path: Path
    line: int
    sampler_name: str
    filter_hint: str
    reason: str
    snippet: str


def _mask_comments(source: str) -> str:
    """Replace // and /* ... */ comments with spaces, preserving offsets and newlines."""
    out: list[str] = []
    i = 0
    n = len(source)
    while i < n:
        ch = source[i]
        # Line comment: mask until newline
        if ch == "/" and i + 1 < n and source[i + 1] == "/":
            out.append("  ")
            i += 2
            while i < n and source[i] != "\n":
                out.append(" ")
                i += 1
            continue
        # Block comment: mask until closing */, preserving newlines
        if ch == "/" and i + 1 < n and source[i + 1] == "*":
            out.append("  ")
            i += 2
            while i < n:
                if source[i] == "*" and i + 1 < n and source[i + 1] == "/":
                    out.append("  ")
                    i += 2
                    break
                out.append("\n" if source[i] == "\n" else " ")
                i += 1
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def _split_call_args(source: str, open_paren_idx: int) -> list[str] | None:
    """Split comma-separated arguments of a parenthesized call starting at open_paren_idx."""
    if open_paren_idx >= len(source) or source[open_paren_idx] != "(":
        return None
    args: list[str] = []
    depth = 0
    arg_start = open_paren_idx + 1
    i = open_paren_idx
    n = len(source)
    while i < n:
        ch = source[i]
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
            if depth == 0:
                args.append(source[arg_start:i].strip())
                return args
        elif ch == "," and depth == 1:
            args.append(source[arg_start:i].strip())
            arg_start = i + 1
        i += 1
    return None


def _is_zero_lod_expression(expr: str) -> bool:
    """Return True if a GLSL LOD expression is statically a literal zero."""
    cleaned = expr.strip()
    while cleaned.startswith("(") and cleaned.endswith(")"):
        # Only strip matching outer parentheses.
        depth = 0
        wraps_all = True
        for idx, ch in enumerate(cleaned):
            if ch == "(":
                depth += 1
            elif ch == ")":
                depth -= 1
                if depth == 0 and idx < len(cleaned) - 1:
                    wraps_all = False
                    break
        if wraps_all and depth == 0:
            cleaned = cleaned[1:-1].strip()
        else:
            break
    return bool(ZERO_LITERAL_RE.fullmatch(cleaned))


def _has_nonzero_lod_sample(masked_source: str, sampler_name: str) -> bool:
    """Return True if ``sampler_name`` is read via a non-zero textureLod or 3-arg texture bias."""
    call_re = re.compile(r"\b(textureLod|texture)\s*\(")
    for match in call_re.finditer(masked_source):
        open_paren = match.end() - 1
        args = _split_call_args(masked_source, open_paren)
        if not args or len(args) < 3:
            continue
        if args[0].strip() != sampler_name:
            continue
        lod_or_bias = args[2]
        if not _is_zero_lod_expression(lod_or_bias):
            return True
    return False


def _is_excluded(path: Path, repo_root: Path) -> bool:
    try:
        rel_parts = path.resolve().relative_to(repo_root.resolve()).parts
    except ValueError:
        rel_parts = path.parts
    return any(part in EXCLUDED_DIRS for part in rel_parts)


def check_file(path: Path) -> list[Violation]:
    """Scan a single .gdshader file for mip-0-only hint_screen_texture mipmap hints."""
    source = path.read_text(encoding="utf-8", errors="replace")
    masked = _mask_comments(source)
    lines = source.splitlines()
    violations: list[Violation] = []

    for match in SCREEN_SAMPLER_DECL_RE.finditer(masked):
        hints = match.group("hints")
        if not HINT_SCREEN_TEXTURE_RE.search(hints):
            continue
        mipmap_match = MIPMAP_FILTER_HINT_RE.search(hints)
        if not mipmap_match:
            continue

        start = match.start()
        end = match.end()
        line_no = source.count("\n", 0, start) + 1
        end_line_no = source.count("\n", 0, end) + 1
        decl_lines = lines[line_no - 1 : end_line_no]
        if any(ALLOWLIST_COMMENT in decl_line for decl_line in decl_lines):
            continue

        sampler_name = match.group("name")
        if _has_nonzero_lod_sample(masked, sampler_name):
            continue

        filter_hint = mipmap_match.group(1)
        snippet = lines[line_no - 1].strip() if 0 < line_no <= len(lines) else ""
        violations.append(
            Violation(
                path=path,
                line=line_no,
                sampler_name=sampler_name,
                filter_hint=filter_hint,
                reason=(
                    f"hint_screen_texture uniform '{sampler_name}' declares '{filter_hint}' "
                    "without sampling a non-zero LOD via textureLod(); use 'filter_linear' instead"
                ),
                snippet=snippet,
            )
        )

    return violations


def collect_shader_files(paths: list[Path], repo_root: Path) -> list[Path]:
    """Resolve input files/directories into sorted first-party .gdshader files."""
    targets = paths if paths else [repo_root]
    found: set[Path] = set()

    for target in targets:
        if target.is_dir():
            for shader_file in target.rglob("*.gdshader"):
                if not _is_excluded(shader_file, repo_root):
                    found.add(shader_file)
        elif target.is_file() and target.suffix == ".gdshader":
            if not _is_excluded(target, repo_root):
                found.add(target)

    return sorted(found)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Ensure first-party .gdshader files do not declare mipmap filter hints on "
            "hint_screen_texture uniforms unless they sample a non-zero LOD via textureLod()."
        )
    )
    parser.add_argument(
        "paths",
        nargs="*",
        type=Path,
        help="Optional .gdshader files or directories to scan (defaults to repository root).",
    )
    args = parser.parse_args(argv)

    repo_root = Path(__file__).resolve().parents[2]
    shader_files = collect_shader_files(args.paths, repo_root)

    all_violations: list[Violation] = []
    for shader_file in shader_files:
        all_violations.extend(check_file(shader_file))

    if all_violations:
        for v in all_violations:
            try:
                display_path = v.path.resolve().relative_to(repo_root).as_posix()
            except ValueError:
                display_path = v.path.as_posix()
            print(f"{display_path}:{v.line}: {v.reason}", file=sys.stderr)
            print(f"    {v.snippet}", file=sys.stderr)
        print(
            f"\nFound {len(all_violations)} unused screen-texture mipmap violation(s). "
            "Replace 'filter_linear_mipmap' with 'filter_linear' when sampling only mip 0.",
            file=sys.stderr,
        )
        return 1

    print(
        f"Checked {len(shader_files)} shader file(s): "
        "all hint_screen_texture mipmap hints sample a non-zero LOD."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
