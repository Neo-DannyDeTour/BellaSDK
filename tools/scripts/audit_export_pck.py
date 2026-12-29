#!/usr/bin/env python3
"""Audit exported Godot 4 .pck archives for forbidden non-runtime paths.

Parses Godot 4 PCK format version 2, 3, and 4 headers (standalone or
embedded) and fails with exit code 1 if any packed entry belongs to ``test/``,
``tools/``, or any excluded non-runtime ``addons/`` directory.
"""

from __future__ import annotations

import argparse
import pathlib
import struct
import sys

PCK_MAGIC = b"GDPC"
PACK_DIR_ENCRYPTED = 1 << 0

ALLOWED_RUNTIME_ADDONS: tuple[str, ...] = ("addons/SunshineClouds2/",)

FORBIDDEN_PREFIXES: tuple[str, ...] = (
    "test/",
    "tools/",
    "addons/KGB_Agent/",
    "addons/ci_tools/",
    "addons/detour_event_sequencer/",
    "addons/godot_antigravity_mcp/",
    "addons/godot_arkit/",
    "addons/molotok/",
    "addons/renderdoc_launcher/",
)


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


def read_pck_entries(pck_path: pathlib.Path) -> list[str]:
    """Read and normalize all resource paths stored in a Godot 4 .pck file."""
    data = pck_path.read_bytes()
    header_offset = _find_pck_header_offset(data)

    pos = header_offset + 4
    format_version, _ver_major, _ver_minor, _ver_patch = struct.unpack_from("<4I", data, pos)
    pos += 16

    if format_version == 2:
        (pack_flags,) = struct.unpack_from("<I", data, pos)
        pos += 4
        if pack_flags & PACK_DIR_ENCRYPTED:
            raise ValueError("Encrypted PCK directory tables are not supported by this audit.")
        # file_base (uint64) + 16 reserved uint32s (64 bytes)
        pos += 8 + 64
    elif format_version in (3, 4):
        (pack_flags,) = struct.unpack_from("<I", data, pos)
        pos += 4
        if pack_flags & PACK_DIR_ENCRYPTED:
            raise ValueError("Encrypted PCK directory tables are not supported by this audit.")
        _file_base, dir_offset = struct.unpack_from("<QQ", data, pos)
        pos = header_offset + dir_offset
    else:
        raise ValueError(f"Unsupported Godot PCK format version: {format_version}")

    (file_count,) = struct.unpack_from("<I", data, pos)
    pos += 4

    entries: list[str] = []
    for _ in range(file_count):
        (path_len,) = struct.unpack_from("<I", data, pos)
        pos += 4
        raw_path = data[pos : pos + path_len]
        pos += path_len
        # ofs (uint64) + size (uint64) + md5 (16 bytes) + flags (uint32)
        pos += 8 + 8 + 16 + 4

        normalized = raw_path.rstrip(b"\x00").decode("utf-8", errors="replace")
        if normalized.startswith("res://"):
            normalized = normalized[len("res://") :]
        normalized = normalized.lstrip("/")
        entries.append(normalized)

    return entries


def find_forbidden_entries(
    entries: list[str],
    forbidden_prefixes: tuple[str, ...] = FORBIDDEN_PREFIXES,
) -> list[str]:
    """Return sorted archive entries matching any forbidden prefix."""
    lowered_prefixes = tuple(prefix.lower() for prefix in forbidden_prefixes)
    violations: list[str] = []
    for entry in entries:
        lowered = entry.lower()
        if any(lowered.startswith(prefix) for prefix in lowered_prefixes):
            violations.append(entry)
    return sorted(violations)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Audit a Godot 4 .pck archive for excluded non-runtime entries."
    )
    parser.add_argument(
        "pck_path",
        type=pathlib.Path,
        help="Path to the exported .pck file to inspect.",
    )
    args = parser.parse_args(argv)

    pck_path: pathlib.Path = args.pck_path
    if not pck_path.is_file():
        print(f"::error::Exported PCK archive not found: {pck_path}", file=sys.stderr)
        return 1

    try:
        entries = read_pck_entries(pck_path)
    except (OSError, ValueError, struct.error) as exc:
        print(f"::error::Failed to parse PCK archive '{pck_path}': {exc}", file=sys.stderr)
        return 1

    if not entries:
        print(f"::error::Exported PCK archive '{pck_path}' contains zero entries.", file=sys.stderr)
        return 1

    violations = find_forbidden_entries(entries)
    if violations:
        print(
            f"::error::PCK manifest audit failed for '{pck_path}': "
            f"found {len(violations)} forbidden non-runtime entry(ies):",
            file=sys.stderr,
        )
        for item in violations[:50]:
            print(f"  - {item}", file=sys.stderr)
        if len(violations) > 50:
            print(f"  ... and {len(violations) - 50} more.", file=sys.stderr)
        return 1

    sunshine_count = sum(1 for e in entries if e.lower().startswith("addons/sunshineclouds2/"))
    print(
        f"OK: PCK manifest audit passed for '{pck_path}' "
        f"({len(entries)} entries, {sunshine_count} SunshineClouds2 runtime entries, "
        "0 forbidden non-runtime entries)."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
