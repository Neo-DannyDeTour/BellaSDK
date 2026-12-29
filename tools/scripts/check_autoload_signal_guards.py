#!/usr/bin/env python3
"""Verify that first-party GDScript files do not guard statically declared autoload signals.

Parses all ``[autoload]`` entries from ``project.godot`` (resolving ``res://``,
``uid://``, and ``.tscn`` root scripts), extracts top-level static ``signal``
declarations, and fails if first-party scripts call ``<Autoload>.has_signal(...)``
or construct dynamic ``Signal(<Autoload>, ...)`` shims for any statically declared
autoload signal.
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

# Matches top-level (column-0) GDScript signal declarations: `signal foo` or `signal foo(...)`.
SIGNAL_DECL_RE = re.compile(r"^signal\s+([A-Za-z_][A-Za-z0-9_]*)\b", re.MULTILINE)
# Matches a GDScript String or StringName literal as the signal name argument before `)`.
SIGNAL_LITERAL_ARG_RE = re.compile(
    r"""^\s*&?(?:"([A-Za-z_][A-Za-z0-9_]*)"|'([A-Za-z_][A-Za-z0-9_]*)')\s*,?\s*\)"""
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
    """A single redundant autoload has_signal() guard or Signal() shim violation."""

    path: Path
    line: int
    autoload: str
    signal_name: str
    snippet: str
    kind: str = "has_signal"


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


def parse_static_signals(script_path: Path) -> frozenset[str]:
    """Return top-level ``signal`` names statically declared in ``script_path``."""
    source = script_path.read_text(encoding="utf-8", errors="replace")
    masked = _mask_strings_and_comments(source)
    return frozenset(match.group(1) for match in SIGNAL_DECL_RE.finditer(masked))


def parse_declared_signals(repo_root: Path) -> dict[str, frozenset[str]]:
    """Parse static signal declarations for every registered ``[autoload]`` singleton."""
    scripts = parse_autoload_scripts(repo_root)
    return {autoload: parse_static_signals(script_path) for autoload, script_path in scripts.items()}


def _build_has_signal_regex(autoload_names: list[str]) -> re.Pattern[str] | None:
    if not autoload_names:
        return None
    escaped = "|".join(re.escape(name) for name in sorted(autoload_names, key=len, reverse=True))
    return re.compile(rf"(?<![A-Za-z0-9_.])({escaped})\s*\.\s*has_signal\s*\(")


def _build_signal_ctor_regex(autoload_names: list[str]) -> re.Pattern[str] | None:
    if not autoload_names:
        return None
    escaped = "|".join(re.escape(name) for name in sorted(autoload_names, key=len, reverse=True))
    return re.compile(rf"(?<![A-Za-z0-9_.])Signal\s*\(\s*({escaped})\s*,")


def check_file(
    path: Path,
    declared_signals: dict[str, frozenset[str]],
    has_signal_pattern: re.Pattern[str] | None = None,
    signal_ctor_pattern: re.Pattern[str] | None = None,
) -> list[Violation]:
    """Scan a single GDScript file for redundant autoload has_signal() guards or Signal() shims."""
    if not declared_signals:
        return []
    autoload_names = list(declared_signals.keys())
    has_sig_re = has_signal_pattern or _build_has_signal_regex(autoload_names)
    sig_ctor_re = signal_ctor_pattern or _build_signal_ctor_regex(autoload_names)

    source = path.read_text(encoding="utf-8", errors="replace")
    masked = _mask_strings_and_comments(source)
    lines = source.splitlines()
    found: list[tuple[int, int, Violation]] = []

    patterns: list[tuple[str, re.Pattern[str] | None]] = [
        ("has_signal", has_sig_re),
        ("Signal", sig_ctor_re),
    ]

    for kind, pattern in patterns:
        if pattern is None:
            continue
        for match in pattern.finditer(masked):
            start = match.start()
            end = match.end()
            autoload = match.group(1)
            line_no = source.count("\n", 0, start) + 1
            line_text = lines[line_no - 1] if 0 < line_no <= len(lines) else ""

            arg_match = SIGNAL_LITERAL_ARG_RE.match(source[end:])
            if not arg_match:
                continue

            end_line_no = source.count("\n", 0, end + arg_match.end()) + 1
            spanned_lines = lines[line_no - 1 : end_line_no]
            if any(ALLOWLIST_COMMENT in spanned for spanned in spanned_lines):
                continue

            signal_name = arg_match.group(1) or arg_match.group(2)
            if signal_name in declared_signals.get(autoload, frozenset()):
                found.append(
                    (
                        line_no,
                        start,
                        Violation(
                            path=path,
                            line=line_no,
                            autoload=autoload,
                            signal_name=signal_name,
                            snippet=line_text.strip(),
                            kind=kind,
                        ),
                    )
                )

    found.sort(key=lambda item: (item[0], item[1]))
    return [item[2] for item in found]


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
            "or dynamic Signal(Autoload, ...) shims for statically declared autoload signals."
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
    declared_signals = parse_declared_signals(repo_root)
    autoload_names = list(declared_signals.keys())
    has_signal_pattern = _build_has_signal_regex(autoload_names)
    signal_ctor_pattern = _build_signal_ctor_regex(autoload_names)
    gd_files = collect_gd_files(args.paths, repo_root)

    all_violations: list[Violation] = []
    for gd_file in gd_files:
        all_violations.extend(
            check_file(gd_file, declared_signals, has_signal_pattern, signal_ctor_pattern)
        )

    if all_violations:
        for v in all_violations:
            try:
                display_path = v.path.resolve().relative_to(repo_root).as_posix()
            except ValueError:
                display_path = v.path.as_posix()
            if v.kind == "Signal":
                detail = (
                    f"dynamic Signal({v.autoload}, {v.signal_name!r}) shim "
                    f"for statically declared signal '{v.signal_name}'; "
                    f"access '{v.autoload}.{v.signal_name}' directly"
                )
            else:
                detail = (
                    f"redundant {v.autoload}.has_signal() guard "
                    f"for statically declared signal '{v.signal_name}'"
                )
            print(f"{display_path}:{v.line}: {detail}", file=sys.stderr)
            print(f"    {v.snippet}", file=sys.stderr)
        print(
            f"\nFound {len(all_violations)} redundant autoload signal guard/shim violation(s). "
            "Access typed signal properties directly (e.g. `<Autoload>.<signal>.connect(...)`), "
            "keeping `is_instance_valid(<Autoload>)` where needed for teardown safety. "
            f"For genuine dynamic signals, add `# {ALLOWLIST_COMMENT}`.",
            file=sys.stderr,
        )
        return 1

    print(
        f"Checked {len(gd_files)} GDScript file(s) against {len(declared_signals)} autoload(s): "
        "no redundant autoload has_signal() guards or Signal() shims found."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
