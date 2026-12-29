#!/usr/bin/env python3
"""Audit exported Godot 4 .pck archives for forbidden paths, required addon scripts, and dependencies.

Parses Godot 4 PCK format version 2, 3, and 4 headers (standalone or embedded)
and fails with exit code 1 if:
  1. Any packed entry belongs to ``test/``, ``tools/``, an excluded non-runtime
     ``addons/`` directory, ``addons/molotok/editor/``,
     ``addons/detour_event_sequencer/editor/``, or addon metadata files
     (``plugin.cfg``, ``README.md``).
  2. Any of the 8 required Molotok / Event Sequencer runtime scripts (in ``.gd``
     or compiled ``.gdc`` form) is missing from the archive.
  3. Any unexpected file under ``addons/molotok/`` or
     ``addons/detour_event_sequencer/`` is packed into the archive.
  4. Any exported ``.tscn`` or ``.tres`` file references a ``res://`` script or
     resource that is absent from the archive (excluding explicitly allowlisted
     dev-only or optional references).
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass
import pathlib
import re
import struct
import sys

PCK_MAGIC = b"GDPC"
PACK_DIR_ENCRYPTED = 1 << 0
PACK_REL_FILEBASE = 1 << 1

FORBIDDEN_PREFIXES: tuple[str, ...] = (
    "test/",
    "tools/",
    "addons/KGB_Agent/",
    "addons/assets_manager/",
    "addons/ci_tools/",
    "addons/detour_event_sequencer/editor/",
    "addons/godot_arkit/",
    "addons/hammerforge/",
    "addons/molotok/editor/",
    "addons/renderdoc_launcher/",
)

FORBIDDEN_EXACT_PATHS: tuple[str, ...] = (
    "addons/detour_event_sequencer/plugin.cfg",
    "addons/detour_event_sequencer/README.md",
    "addons/molotok/plugin.cfg",
    "addons/molotok/README.md",
)

STRICT_RUNTIME_ADDON_PREFIXES: tuple[str, ...] = (
    "addons/molotok/",
    "addons/detour_event_sequencer/",
)

REQUIRED_ADDON_RUNTIME_SCRIPTS: tuple[str, ...] = (
    "addons/molotok/molotok_brush.gd",
    "addons/molotok/molotok_pipe.gd",
    "addons/molotok/molotok_geometry_utils.gd",
    "addons/molotok/molotok_topology_ops.gd",
    "addons/molotok/molotok_playtest_request.gd",
    "addons/detour_event_sequencer/event_sequence_trigger.gd",
    "addons/detour_event_sequencer/event_step.gd",
    "addons/detour_event_sequencer/event_condition.gd",
)

# Explicit allowlist of (source_path, target_path) pairs for intentional
# dev-only references that are legitimately excluded from release PCK archives.
# Keep this list minimal and documented; never add gameplay runtime dependencies.
ALLOWED_MISSING_DEPENDENCIES: dict[tuple[str, str], str] = {
    (
        "levels/testbed.tscn",
        "test/test_fluted_glass.tscn",
    ): "Dev-only test scene reference inside internal testbed level.",
    (
        "levels/testbed.tscn",
        "tools/dev_cylinder.tscn",
    ): "Dev-only tool scene reference inside internal testbed level.",
    (
        "ui/dev_arrow.tscn",
        "tools/dev_hologram_tool.gd",
    ): "Dev-only hologram tool script referenced by debug arrow UI.",
}

# Explicit allowlist of source files that intentionally probe optional or
# debug-only addons with FileAccess.file_exists() before loading.
ALLOWED_OPTIONAL_DEPENDENCY_SOURCES: dict[str, str] = {
    "core/singletons/optional_addon_bootstrap.gd": (
        "Probes optional/debug addons with FileAccess.file_exists() before loading."
    ),
}

EXT_RESOURCE_PATH_RE = re.compile(r'\[ext_resource\b[^\]]*\bpath="res://([^"]+)"')


@dataclass(frozen=True)
class PckEntry:
    """Single directory table entry parsed from a Godot 4 PCK archive."""

    path: str
    data_offset: int
    size: int
    flags: int


@dataclass(frozen=True)
class MissingDependency:
    """An exported scene/resource reference missing from the PCK archive."""

    source: str
    target: str


def _normalize_res_path(raw_path: str) -> str:
    """Normalize a Godot resource path to a clean relative forward-slash path."""
    normalized = raw_path.replace("\\", "/")
    if normalized.startswith("res://"):
        normalized = normalized[len("res://") :]
    return normalized.lstrip("/")


def _find_pck_header_offset(data: bytes) -> int:
    """Return the byte offset of the GDPC header in a standalone or embedded archive."""
    if data[:4] == PCK_MAGIC:
        return 0
    if len(data) >= 12 and data[-4:] == PCK_MAGIC:
        pck_size = struct.unpack_from("<Q", data, len(data) - 12)[0]
        header_offset = len(data) - pck_size - 12
        if 0 <= header_offset < len(data) and data[header_offset : header_offset + 4] == PCK_MAGIC:
            return header_offset
    raise ValueError("Invalid Godot PCK archive: GDPC magic header not found.")


def _parse_pck_bytes(data: bytes) -> list[PckEntry]:
    """Parse all directory entries (including payload offsets and sizes) from PCK bytes."""
    header_offset = _find_pck_header_offset(data)

    pos = header_offset + 4
    format_version, _ver_major, _ver_minor, _ver_patch = struct.unpack_from("<4I", data, pos)
    pos += 16

    if format_version == 2:
        (pack_flags,) = struct.unpack_from("<I", data, pos)
        pos += 4
        if pack_flags & PACK_DIR_ENCRYPTED:
            raise ValueError("Encrypted PCK directory tables are not supported by this audit.")
        (file_base,) = struct.unpack_from("<Q", data, pos)
        # file_base (uint64) + 16 reserved uint32s (64 bytes)
        pos += 8 + 64
        base_offset = header_offset + file_base
    elif format_version in (3, 4):
        (pack_flags,) = struct.unpack_from("<I", data, pos)
        pos += 4
        if pack_flags & PACK_DIR_ENCRYPTED:
            raise ValueError("Encrypted PCK directory tables are not supported by this audit.")
        file_base, dir_offset = struct.unpack_from("<QQ", data, pos)
        pos = header_offset + dir_offset
        base_offset = (header_offset + file_base) if (pack_flags & PACK_REL_FILEBASE) else file_base
    else:
        raise ValueError(f"Unsupported Godot PCK format version: {format_version}")

    (file_count,) = struct.unpack_from("<I", data, pos)
    pos += 4

    entries: list[PckEntry] = []
    for _ in range(file_count):
        (path_len,) = struct.unpack_from("<I", data, pos)
        pos += 4
        raw_path = data[pos : pos + path_len]
        pos += path_len
        ofs, size = struct.unpack_from("<QQ", data, pos)
        pos += 16
        # md5 (16 bytes)
        pos += 16
        (entry_flags,) = struct.unpack_from("<I", data, pos)
        pos += 4

        normalized = _normalize_res_path(raw_path.rstrip(b"\x00").decode("utf-8", errors="replace"))
        entries.append(
            PckEntry(
                path=normalized,
                data_offset=base_offset + ofs,
                size=size,
                flags=entry_flags,
            )
        )

    return entries


def read_pck_entry_records(pck_path: pathlib.Path) -> tuple[bytes, list[PckEntry]]:
    """Read raw PCK bytes and parsed directory entries from a Godot 4 .pck file."""
    data = pck_path.read_bytes()
    return data, _parse_pck_bytes(data)


def read_pck_entries(pck_path: pathlib.Path) -> list[str]:
    """Read and normalize all resource paths stored in a Godot 4 .pck file."""
    _data, records = read_pck_entry_records(pck_path)
    return [record.path for record in records]


def _allowed_strict_addon_paths(
    required_scripts: tuple[str, ...] = REQUIRED_ADDON_RUNTIME_SCRIPTS,
) -> set[str]:
    """Return the exact set of lowercase paths allowed under strict runtime addons."""
    allowed: set[str] = set()
    for script_path in required_scripts:
        lowered = _normalize_res_path(script_path).lower()
        allowed.add(lowered)
        allowed.add(f"{lowered}.uid")
        allowed.add(f"{lowered}.remap")
        if lowered.endswith(".gd"):
            allowed.add(f"{lowered[:-3]}.gdc")
    return allowed


def find_forbidden_entries(
    entries: list[str],
    forbidden_prefixes: tuple[str, ...] = FORBIDDEN_PREFIXES,
    forbidden_exact_paths: tuple[str, ...] = FORBIDDEN_EXACT_PATHS,
) -> list[str]:
    """Return sorted archive entries matching any forbidden prefix or exact metadata path."""
    lowered_prefixes = tuple(prefix.lower() for prefix in forbidden_prefixes)
    lowered_exact = {path.lower() for path in forbidden_exact_paths}
    violations: list[str] = []
    for entry in entries:
        lowered = entry.lower()
        if lowered in lowered_exact or any(
            lowered.startswith(prefix) for prefix in lowered_prefixes
        ):
            violations.append(entry)
    return sorted(violations)


def find_missing_runtime_scripts(
    entries: list[str],
    required_scripts: tuple[str, ...] = REQUIRED_ADDON_RUNTIME_SCRIPTS,
) -> list[str]:
    """Return sorted required runtime scripts missing in both .gd and .gdc forms."""
    entries_lower = {_normalize_res_path(entry).lower() for entry in entries}
    missing: list[str] = []
    for script_path in required_scripts:
        normalized = _normalize_res_path(script_path)
        lowered = normalized.lower()
        compiled = f"{lowered[:-3]}.gdc" if lowered.endswith(".gd") else lowered
        if lowered not in entries_lower and compiled not in entries_lower:
            missing.append(normalized)
    return sorted(missing)


def find_unexpected_addon_entries(
    entries: list[str],
    strict_prefixes: tuple[str, ...] = STRICT_RUNTIME_ADDON_PREFIXES,
    required_scripts: tuple[str, ...] = REQUIRED_ADDON_RUNTIME_SCRIPTS,
    forbidden_prefixes: tuple[str, ...] = FORBIDDEN_PREFIXES,
    forbidden_exact_paths: tuple[str, ...] = FORBIDDEN_EXACT_PATHS,
) -> list[str]:
    """Return sorted unexpected entries under strict runtime addon directories."""
    lowered_strict = tuple(prefix.lower() for prefix in strict_prefixes)
    allowed_paths = _allowed_strict_addon_paths(required_scripts)
    forbidden_set = set(
        find_forbidden_entries(
            entries,
            forbidden_prefixes=forbidden_prefixes,
            forbidden_exact_paths=forbidden_exact_paths,
        )
    )
    unexpected: list[str] = []
    for entry in entries:
        if entry in forbidden_set:
            continue
        lowered = entry.lower()
        if any(lowered.startswith(prefix) for prefix in lowered_strict):
            if lowered not in allowed_paths:
                unexpected.append(entry)
    return sorted(unexpected)


def is_resource_in_pck(resource_path: str, pck_entries_lower: set[str]) -> bool:
    """Return True if a Godot res:// resource (or its compiled/remapped/imported form) is packed."""
    lowered = _normalize_res_path(resource_path).lower()
    if lowered in pck_entries_lower:
        return True
    if f"{lowered}.remap" in pck_entries_lower:
        return True
    if f"{lowered}.import" in pck_entries_lower:
        return True
    if lowered.endswith(".gd") and f"{lowered[:-3]}.gdc" in pck_entries_lower:
        return True
    if lowered.endswith(".tscn") and f"{lowered[:-5]}.scn" in pck_entries_lower:
        return True
    if lowered.endswith(".tres") and f"{lowered[:-5]}.res" in pck_entries_lower:
        return True
    return False


def extract_ext_resource_paths(text: str) -> list[str]:
    """Extract unique normalized res:// paths from [ext_resource ...] headers."""
    seen: set[str] = set()
    targets: list[str] = []
    for match in EXT_RESOURCE_PATH_RE.finditer(text):
        target = _normalize_res_path(match.group(1))
        if target and target not in seen:
            seen.add(target)
            targets.append(target)
    return targets


def find_missing_pck_dependencies(
    records: list[PckEntry],
    pck_data: bytes,
    project_root: pathlib.Path | None = None,
    allowed_missing: dict[tuple[str, str], str] = ALLOWED_MISSING_DEPENDENCIES,
    allowed_optional_sources: dict[str, str] = ALLOWED_OPTIONAL_DEPENDENCY_SOURCES,
) -> list[MissingDependency]:
    """Scan exported .tscn/.tres files and return any res:// dependencies absent from the PCK."""
    pck_entries_lower = {record.path.lower() for record in records}
    allowed_pairs = {(src.lower(), dst.lower()) for src, dst in allowed_missing}
    allowed_sources = {src.lower() for src in allowed_optional_sources}

    violations: set[MissingDependency] = set()

    if project_root is not None:
        for pattern in ("*.tscn", "*.tres"):
            for file_path in sorted(project_root.rglob(pattern)):
                rel = file_path.relative_to(project_root).as_posix()
                if rel.startswith(".godot/") or rel.startswith(".git/"):
                    continue
                if rel.lower() in allowed_sources:
                    continue
                if not is_resource_in_pck(rel, pck_entries_lower):
                    continue
                text = file_path.read_text(encoding="utf-8", errors="replace")
                for target in extract_ext_resource_paths(text):
                    if (rel.lower(), target.lower()) in allowed_pairs:
                        continue
                    target_exists_on_disk = (project_root / target).is_file()
                    if not target_exists_on_disk and not target.lower().endswith(".gd"):
                        continue
                    if not is_resource_in_pck(target, pck_entries_lower):
                        violations.add(MissingDependency(source=rel, target=target))
    else:
        for record in records:
            lowered = record.path.lower()
            if not (lowered.endswith(".tscn") or lowered.endswith(".tres")):
                continue
            if lowered in allowed_sources:
                continue
            payload = pck_data[record.data_offset : record.data_offset + record.size]
            text = payload.decode("utf-8", errors="replace")
            for target in extract_ext_resource_paths(text):
                if (lowered, target.lower()) in allowed_pairs:
                    continue
                if not is_resource_in_pck(target, pck_entries_lower):
                    violations.add(MissingDependency(source=record.path, target=target))

    return sorted(violations, key=lambda item: (item.source, item.target))


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Audit a Godot 4 .pck archive for excluded non-runtime entries, "
            "required addon runtime scripts, and missing scene/resource dependencies."
        )
    )
    parser.add_argument(
        "pck_path",
        type=pathlib.Path,
        help="Path to the exported .pck file to inspect.",
    )
    parser.add_argument(
        "--project-root",
        type=pathlib.Path,
        default=None,
        help=(
            "Optional Godot project root used to resolve text .tscn/.tres sources "
            "for binary-converted (.remap) scenes during dependency auditing."
        ),
    )
    args = parser.parse_args(argv)

    pck_path: pathlib.Path = args.pck_path
    if not pck_path.is_file():
        print(f"::error::Exported PCK archive not found: {pck_path}", file=sys.stderr)
        return 1

    project_root: pathlib.Path | None = args.project_root
    if project_root is not None and not project_root.is_dir():
        print(f"::error::Project root directory not found: {project_root}", file=sys.stderr)
        return 1

    try:
        pck_data, records = read_pck_entry_records(pck_path)
    except (OSError, ValueError, struct.error) as exc:
        print(f"::error::Failed to parse PCK archive '{pck_path}': {exc}", file=sys.stderr)
        return 1

    entries = [record.path for record in records]
    if not entries:
        print(f"::error::Exported PCK archive '{pck_path}' contains zero entries.", file=sys.stderr)
        return 1

    has_error = False

    violations = find_forbidden_entries(entries)
    if violations:
        has_error = True
        print(
            f"::error::PCK manifest audit failed for '{pck_path}': "
            f"found {len(violations)} forbidden non-runtime entry(ies):",
            file=sys.stderr,
        )
        for item in violations[:50]:
            print(f"  - {item}", file=sys.stderr)
        if len(violations) > 50:
            print(f"  ... and {len(violations) - 50} more.", file=sys.stderr)

    unexpected_addon_entries = find_unexpected_addon_entries(entries)
    if unexpected_addon_entries:
        has_error = True
        print(
            f"::error::PCK manifest audit failed for '{pck_path}': "
            f"found {len(unexpected_addon_entries)} unexpected file(s) under runtime addons:",
            file=sys.stderr,
        )
        for item in unexpected_addon_entries[:50]:
            print(f"  - {item}", file=sys.stderr)
        if len(unexpected_addon_entries) > 50:
            print(f"  ... and {len(unexpected_addon_entries) - 50} more.", file=sys.stderr)

    missing_runtime_scripts = find_missing_runtime_scripts(entries)
    if missing_runtime_scripts:
        has_error = True
        print(
            f"::error::PCK manifest audit failed for '{pck_path}': "
            f"missing {len(missing_runtime_scripts)} required addon runtime script(s):",
            file=sys.stderr,
        )
        for item in missing_runtime_scripts:
            print(f"  - {item}", file=sys.stderr)

    missing_deps = find_missing_pck_dependencies(
        records,
        pck_data,
        project_root=project_root,
    )
    if missing_deps:
        has_error = True
        print(
            f"::error::PCK dependency audit failed for '{pck_path}': "
            f"found {len(missing_deps)} missing res:// dependency(ies) in exported scenes/resources:",
            file=sys.stderr,
        )
        for dep in missing_deps[:50]:
            print(f"  - {dep.source} -> res://{dep.target}", file=sys.stderr)
        if len(missing_deps) > 50:
            print(f"  ... and {len(missing_deps) - 50} more.", file=sys.stderr)

    if has_error:
        return 1

    sunshine_count = sum(1 for e in entries if e.lower().startswith("addons/sunshineclouds2/"))
    print(
        f"OK: PCK manifest & dependency audit passed for '{pck_path}' "
        f"({len(entries)} entries, {len(REQUIRED_ADDON_RUNTIME_SCRIPTS)} required addon runtime scripts present, "
        f"{sunshine_count} SunshineClouds2 runtime entries, "
        "0 forbidden entries, 0 unexpected addon entries, 0 missing dependencies)."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
