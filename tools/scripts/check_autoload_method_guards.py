#!/usr/bin/env python3
"""Verify that first-party GDScript files do not wrap statically declared autoload methods.

Fails when a runtime script guards or dynamically invokes a method that is
statically declared on a registered ``[autoload]`` singleton in ``project.godot``
via ``<Autoload>.has_method("...")`` / ``<Autoload>.has_method(&"...")`` or
``<Autoload>.call("...", ...)`` / ``<Autoload>.call(&"...", ...)``.

Calling autoload methods directly allows Godot's
``gdscript/warnings/unsafe_method_access=2`` setting to catch typos at parse time.
"""

from __future__ import annotations

import argparse
import re
import sys
from dataclasses import dataclass
from pathlib import Path

EXCLUDED_DIRS = frozenset({"addons", "test", ".godot", ".git"})
ALLOWLIST_COMMENT = "autoload-method-guard: ignore"

# Matches a GDScript string or StringName literal whose value is a valid identifier
# as the first argument of has_method(...) or call(...).
STRING_IDENT_ARG_RE = re.compile(
    r"""^\s*&?(?:"([A-Za-z_][A-Za-z0-9_]*)"|'([A-Za-z_][A-Za-z0-9_]*)')\s*(?:,|\))"""
)

# Matches top-level (column-0) GDScript function declarations (including static func
# and optional single-line annotations).
TOP_LEVEL_FUNC_RE = re.compile(
    r"""^(?:@[A-Za-z_][A-Za-z0-9_]*(?:\([^)\n]*\))?\s+)*(?:static\s+)?func\s+([A-Za-z_][A-Za-z0-9_]*)\s*\(""",
    re.MULTILINE,
)

UID_ATTR_RE = re.compile(r'uid="(uid://[^"]+)"')
EXT_RESOURCE_RE = re.compile(r"\[ext_resource([^\]]+)\]")
ATTR_ID_RE = re.compile(r'\bid="([^"]+)"')
ATTR_PATH_RE = re.compile(r'\bpath="([^"]+)"')
ATTR_UID_RE = re.compile(r'\buid="(uid://[^"]+)"')
ROOT_NODE_RE = re.compile(r"\[node\s+[^\]]+\](.*?)(?=\n\[|\Z)", re.DOTALL)
ROOT_SCRIPT_RE = re.compile(r'script\s*=\s*ExtResource\(\s*"([^"]+)"\s*\)')


@dataclass(frozen=True)
class Violation:
    """A single redundant autoload has_method() or dynamic call() violation."""

    path: Path
    line: int
    autoload_name: str
    method_name: str
    call_kind: str
    reason: str
    snippet: str


def _mask_strings_and_comments(source: str) -> str:
    """Replace comment text and string literal contents with spaces, preserving offsets/newlines.

    Preserves character offsets and line numbers so matches in the masked text
    can inspect argument syntax in the original source while never matching
    expressions inside comments or string literals.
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


def build_uid_map(project_root: Path) -> dict[str, Path]:
    """Index ``uid://`` references from ``.uid`` sidecars and ``.tscn`` headers."""
    uid_map: dict[str, Path] = {}
    for path in project_root.rglob("*"):
        if _is_excluded(path, project_root) or not path.is_file():
            continue
        if path.suffix == ".uid":
            try:
                uid_value = path.read_text(encoding="utf-8", errors="ignore").strip()
            except OSError:
                continue
            if uid_value.startswith("uid://"):
                uid_map[uid_value] = path.with_suffix("")
        elif path.suffix == ".tscn":
            try:
                with path.open("r", encoding="utf-8", errors="ignore") as handle:
                    first_line = handle.readline()
            except OSError:
                continue
            match = UID_ATTR_RE.search(first_line)
            if match:
                uid_map[match.group(1)] = path
    return uid_map


def resolve_tscn_root_script(
    tscn_path: Path,
    project_root: Path,
    uid_map: dict[str, Path] | None = None,
) -> Path | None:
    """Resolve the ``.gd`` script attached to the root node of a ``.tscn`` scene."""
    if not tscn_path.is_file():
        return None
    text = tscn_path.read_text(encoding="utf-8", errors="ignore")

    ext_resources: dict[str, tuple[str | None, str | None]] = {}
    for match in EXT_RESOURCE_RE.finditer(text):
        attrs = match.group(1)
        id_match = ATTR_ID_RE.search(attrs)
        if not id_match:
            continue
        path_match = ATTR_PATH_RE.search(attrs)
        uid_match = ATTR_UID_RE.search(attrs)
        ext_resources[id_match.group(1)] = (
            path_match.group(1) if path_match else None,
            uid_match.group(1) if uid_match else None,
        )

    root_node_match = ROOT_NODE_RE.search(text)
    if not root_node_match:
        return None

    script_match = ROOT_SCRIPT_RE.search(root_node_match.group(1))
    if not script_match:
        return None

    res_id = script_match.group(1)
    if res_id not in ext_resources:
        return None

    res_path, res_uid = ext_resources[res_id]
    if res_path and res_path.startswith("res://"):
        candidate = project_root / res_path[len("res://") :]
        if candidate.is_file():
            return candidate
    if res_uid and uid_map and res_uid in uid_map:
        candidate = uid_map[res_uid]
        if candidate.is_file():
            return candidate
    return None


def parse_autoload_scripts(
    project_root: Path,
    uid_map: dict[str, Path] | None = None,
) -> dict[str, Path]:
    """Parse ``[autoload]`` entries from ``project.godot`` and resolve their ``.gd`` scripts."""
    project_file = project_root / "project.godot"
    if not project_file.is_file():
        return {}

    if uid_map is None:
        uid_map = build_uid_map(project_root)

    autoload_scripts: dict[str, Path] = {}
    in_autoload = False
    for raw_line in project_file.read_text(encoding="utf-8", errors="ignore").splitlines():
        stripped = raw_line.strip()
        if not stripped or stripped.startswith(";"):
            continue
        if stripped.startswith("[") and stripped.endswith("]"):
            in_autoload = stripped == "[autoload]"
            continue
        if not in_autoload or "=" not in stripped:
            continue

        name_part, value_part = stripped.split("=", 1)
        name = name_part.strip()
        raw_ref = value_part.strip().strip('"').lstrip("*")

        target_path: Path | None = None
        if raw_ref.startswith("res://"):
            target_path = project_root / raw_ref[len("res://") :]
        elif raw_ref.startswith("uid://"):
            target_path = uid_map.get(raw_ref)

        script_path: Path | None = None
        if target_path is not None:
            if target_path.suffix == ".tscn":
                script_path = resolve_tscn_root_script(target_path, project_root, uid_map)
            elif target_path.suffix == ".gd":
                script_path = target_path

        if script_path is not None and script_path.is_file():
            autoload_scripts[name] = script_path

    return autoload_scripts


def parse_static_methods(script_path: Path) -> frozenset[str]:
    """Return top-level ``func`` names statically declared in ``script_path``."""
    source = script_path.read_text(encoding="utf-8", errors="replace")
    masked = _mask_strings_and_comments(source)
    return frozenset(match.group(1) for match in TOP_LEVEL_FUNC_RE.finditer(masked))


def load_autoload_methods(project_root: Path) -> dict[str, frozenset[str]]:
    """Build a mapping of ``{autoload_name: frozenset(static_method_names)}``."""
    scripts = parse_autoload_scripts(project_root)
    return {name: parse_static_methods(path) for name, path in scripts.items()}


def _build_autoload_call_regex(autoload_names: list[str]) -> re.Pattern[str] | None:
    if not autoload_names:
        return None
    escaped = "|".join(re.escape(name) for name in sorted(autoload_names, key=len, reverse=True))
    return re.compile(rf"(?<![A-Za-z0-9_.])({escaped})\s*\.\s*(has_method|call)\s*\(")


def check_file(
    path: Path,
    autoload_methods: dict[str, frozenset[str]],
    call_pattern: re.Pattern[str] | None = None,
) -> list[Violation]:
    """Scan a single GDScript file for redundant autoload ``has_method()`` or ``call()`` calls."""
    if not autoload_methods:
        return []
    pattern = call_pattern or _build_autoload_call_regex(list(autoload_methods.keys()))
    if pattern is None:
        return []

    source = path.read_text(encoding="utf-8", errors="replace")
    masked = _mask_strings_and_comments(source)
    lines = source.splitlines()
    violations: list[Violation] = []

    for match in pattern.finditer(masked):
        autoload_name = match.group(1)
        call_kind = match.group(2)
        start = match.start()
        end = match.end()
        line_no = source.count("\n", 0, start) + 1
        line_text = lines[line_no - 1] if 0 < line_no <= len(lines) else ""

        if ALLOWLIST_COMMENT in line_text:
            continue

        arg_match = STRING_IDENT_ARG_RE.match(source[end:])
        if not arg_match:
            continue

        method_name = arg_match.group(1) or arg_match.group(2)
        if not method_name:
            continue

        declared_methods = autoload_methods.get(autoload_name, frozenset())
        if method_name not in declared_methods:
            continue

        if call_kind == "has_method":
            reason = (
                f"redundant {autoload_name}.has_method({method_name!r}) guard; "
                f"'{method_name}' is statically declared on autoload '{autoload_name}'"
            )
        else:
            reason = (
                f"dynamic {autoload_name}.call({method_name!r}, ...) bypasses static checking; "
                f"call '{autoload_name}.{method_name}(...)' directly"
            )

        violations.append(
            Violation(
                path=path,
                line=line_no,
                autoload_name=autoload_name,
                method_name=method_name,
                call_kind=call_kind,
                reason=reason,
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
            "Ensure first-party GDScript files call statically declared autoload "
            "methods directly instead of using has_method() guards or dynamic call()."
        )
    )
    parser.add_argument(
        "paths",
        nargs="*",
        type=Path,
        help="Optional .gd files or directories to scan (defaults to repository root).",
    )
    parser.add_argument(
        "--project-root",
        type=Path,
        default=None,
        help="Optional Godot project root containing project.godot (defaults to repository root).",
    )
    args = parser.parse_args(argv)

    repo_root = (
        args.project_root.resolve()
        if args.project_root is not None
        else Path(__file__).resolve().parents[2]
    )
    autoload_methods = load_autoload_methods(repo_root)
    call_pattern = _build_autoload_call_regex(list(autoload_methods.keys()))
    gd_files = collect_gd_files(args.paths, repo_root)

    all_violations: list[Violation] = []
    for gd_file in gd_files:
        all_violations.extend(check_file(gd_file, autoload_methods, call_pattern))

    if all_violations:
        for v in all_violations:
            try:
                display_path = v.path.resolve().relative_to(repo_root).as_posix()
            except ValueError:
                display_path = v.path.as_posix()
            print(f"{display_path}:{v.line}: {v.reason}", file=sys.stderr)
            print(f"    {v.snippet}", file=sys.stderr)
        print(
            f"\nFound {len(all_violations)} redundant autoload method guard/call violation(s). "
            "Call statically declared autoload methods directly (keeping `is_instance_valid(...)` "
            "where needed for teardown safety), or annotate rare intentional dynamic dispatch with "
            f"`# {ALLOWLIST_COMMENT}`.",
            file=sys.stderr,
        )
        return 1

    print(
        f"Checked {len(gd_files)} GDScript file(s) against {len(autoload_methods)} autoload(s): "
        "no redundant autoload has_method()/call() guards found."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
