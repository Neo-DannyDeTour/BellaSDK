#!/usr/bin/env python3
"""Shared stdlib-only utilities for BellaSDK GDScript quality checks and doc scripts."""

from __future__ import annotations

import re
from collections.abc import Sequence, Set as AbstractSet
from pathlib import Path

UID_ATTR_RE = re.compile(r'uid="(uid://[^"]+)"')
EXT_RESOURCE_RE = re.compile(r"\[ext_resource([^\]]+)\]")
ATTR_ID_RE = re.compile(r'\bid="([^"]+)"')
ATTR_PATH_RE = re.compile(r'\bpath="([^"]+)"')
ATTR_UID_RE = re.compile(r'\buid="(uid://[^"]+)"')
ROOT_NODE_RE = re.compile(r"\[node\s+[^\]]+\](.*?)(?=\n\[|\Z)", re.DOTALL)
ROOT_SCRIPT_RE = re.compile(r'script\s*=\s*ExtResource\(\s*"([^"]+)"\s*\)')


def mask_strings_and_comments(source: str) -> str:
    """Replace comment text and string literal contents with spaces, preserving offsets/newlines.

    Handles line comments (``#``), raw strings (``r"..."``, ``r'...'``,
    ``r\"\"\"...\"\"\"``, ``r'''...'''``), triple-quoted strings (including
    escaped quotes), and single-/double-quoted strings while keeping character
    offsets and line numbers identical to ``source``.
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
        # Raw triple-quoted string (r"""...""" or r'''...''')
        if ch == "r" and source[i + 1 : i + 4] in ('"""', "'''"):
            quote = source[i + 1 : i + 4]
            out.append("    ")
            i += 4
            while i < n:
                if source[i : i + 3] == quote:
                    out.append("   ")
                    i += 3
                    break
                out.append("\n" if source[i] == "\n" else " ")
                i += 1
            continue
        # Raw single- or double-quoted string (r"..." or r'...')
        if ch == "r" and i + 1 < n and source[i + 1] in ('"', "'"):
            quote = source[i + 1]
            out.append("  ")
            i += 2
            while i < n:
                c = source[i]
                if c == quote:
                    out.append(" ")
                    i += 1
                    break
                out.append("\n" if c == "\n" else " ")
                i += 1
            continue
        # Triple-quoted string
        if source[i : i + 3] in ('"""', "'''"):
            quote = source[i : i + 3]
            out.append("   ")
            i += 3
            while i < n:
                if source[i] == "\\" and i + 1 < n:
                    out.append(" ")
                    out.append("\n" if source[i + 1] == "\n" else " ")
                    i += 2
                    continue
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


def is_excluded(
    path: Path,
    repo_root: Path,
    *,
    excluded_dirs: AbstractSet[str] = frozenset(),
    first_party_addons: AbstractSet[str] | None = None,
    excluded_rel_paths: AbstractSet[str] = frozenset(),
    excluded_suffixes: AbstractSet[str] = frozenset(),
) -> bool:
    """Return True if ``path`` should be skipped according to the given exclusion rules."""
    if excluded_suffixes and path.suffix.lower() in excluded_suffixes:
        return True
    try:
        rel = path.resolve().relative_to(repo_root.resolve())
        rel_parts = rel.parts
        rel_posix = rel.as_posix()
    except ValueError:
        rel_parts = path.parts
        rel_posix = path.as_posix()
    if excluded_dirs and any(part in excluded_dirs for part in rel_parts):
        return True
    if first_party_addons is not None and "addons" in rel_parts:
        addons_idx = rel_parts.index("addons")
        if addons_idx + 2 >= len(rel_parts):
            return True
        if rel_parts[addons_idx + 1] not in first_party_addons:
            return True
    if excluded_rel_paths and rel_posix in excluded_rel_paths:
        return True
    return False


def collect_gd_files(
    paths: Sequence[Path],
    repo_root: Path,
    *,
    excluded_dirs: AbstractSet[str] = frozenset(),
    first_party_addons: AbstractSet[str] | None = None,
    excluded_rel_paths: AbstractSet[str] = frozenset(),
    excluded_suffixes: AbstractSet[str] = frozenset(),
) -> list[Path]:
    """Resolve input files/directories into sorted non-excluded ``.gd`` files."""
    targets = paths if paths else [repo_root]
    found: set[Path] = set()

    for target in targets:
        if target.is_dir():
            for gd_file in target.rglob("*.gd"):
                if not is_excluded(
                    gd_file,
                    repo_root,
                    excluded_dirs=excluded_dirs,
                    first_party_addons=first_party_addons,
                    excluded_rel_paths=excluded_rel_paths,
                    excluded_suffixes=excluded_suffixes,
                ):
                    found.add(gd_file)
        elif target.is_file() and target.suffix == ".gd":
            if not is_excluded(
                target,
                repo_root,
                excluded_dirs=excluded_dirs,
                first_party_addons=first_party_addons,
                excluded_rel_paths=excluded_rel_paths,
                excluded_suffixes=excluded_suffixes,
            ):
                found.add(target)

    return sorted(found)


def build_uid_map(
    project_root: Path,
    *,
    excluded_dirs: AbstractSet[str] = frozenset(),
) -> dict[str, Path]:
    """Index ``uid://`` references from ``.uid`` sidecars and ``.tscn`` headers."""
    uid_map: dict[str, Path] = {}
    for path in project_root.rglob("*"):
        if is_excluded(path, project_root, excluded_dirs=excluded_dirs) or not path.is_file():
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
    try:
        text = tscn_path.read_text(encoding="utf-8", errors="ignore")
    except OSError:
        return None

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
