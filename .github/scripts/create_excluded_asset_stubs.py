#!/usr/bin/env python3
"""Create minimal stub files for missing gitignored assets referenced in Godot files.

Scans tracked .tscn, .tres, and .gd files for `res://` asset references and creates
lightweight placeholder files ONLY for missing paths matched by `.gitignore`.
Missing non-ignored (tracked) files are intentionally left absent so broken
references fail CI asset validation instead of being masked.
"""

from __future__ import annotations

import argparse
import base64
import pathlib
import re
import struct
import subprocess
import sys

DUMMY_PNG = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
)
DUMMY_WAV = base64.b64decode(
    "UklGRiQAAABXQVZFRm10IBAAAAABAAEAQB8AAEAfAAABAAgAZGF0YQAAAAA="
)
DUMMY_OBJ = b"v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n"
DUMMY_TRES = b'[gd_resource type="StandardMaterial3D" format=3]\n[resource]\n'
DUMMY_TSCN = b'[gd_scene format=3]\n[node name="DummySubScene" type="Node3D"]\n'
DUMMY_GD = b"extends Node\n"

_JSON_CHUNK = b'{"asset":{"version":"2.0"},"scene":0,"scenes":[{"nodes":[]}]}'
_JSON_CHUNK += b" " * ((4 - len(_JSON_CHUNK) % 4) % 4)
DUMMY_GLB = (
    struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(_JSON_CHUNK))
    + struct.pack("<II", len(_JSON_CHUNK), 0x4E4F534A)
    + _JSON_CHUNK
)

EXT_MAP: dict[str, bytes] = {
    ".png": DUMMY_PNG,
    ".jpg": DUMMY_PNG,
    ".jpeg": DUMMY_PNG,
    ".hdr": DUMMY_PNG,
    ".exr": DUMMY_PNG,
    ".tga": DUMMY_PNG,
    ".wav": DUMMY_WAV,
    ".mp3": DUMMY_WAV,
    ".ogg": DUMMY_WAV,
    ".glb": DUMMY_GLB,
    ".obj": DUMMY_OBJ,
    ".tres": DUMMY_TRES,
    ".tscn": DUMMY_TSCN,
    ".scn": DUMMY_TSCN,
    ".gd": DUMMY_GD,
}

RES_REF_PATTERN = re.compile(r'res://([^"\'\s\)]+)')
SKIP_DIRS = {"addons", ".godot", ".git"}


def collect_missing_references(root: pathlib.Path) -> list[str]:
    """Scan project files and return sorted missing candidate relative paths."""
    resolved_root = root.resolve()
    refs: set[str] = set()

    for scan_ext in ("*.tscn", "*.tres", "*.gd"):
        for path in resolved_root.rglob(scan_ext):
            if any(part in SKIP_DIRS for part in path.relative_to(resolved_root).parts):
                continue
            text = path.read_text(encoding="utf-8", errors="ignore")
            for match in RES_REF_PATTERN.finditer(text):
                refs.add(match.group(1))

    candidates: list[str] = []
    for rel in sorted(refs):
        if rel.startswith(".godot/") or rel.startswith("/"):
            continue
        posix_path = pathlib.PurePosixPath(rel)
        if ".." in posix_path.parts:
            continue
        ext = posix_path.suffix.lower()
        if ext not in EXT_MAP:
            continue
        target = resolved_root / rel
        try:
            target.resolve().relative_to(resolved_root)
        except ValueError:
            continue
        if target.exists():
            continue
        candidates.append(rel)

    return candidates


def filter_gitignored_paths(root: pathlib.Path, paths: list[str]) -> set[str]:
    """Return the subset of relative paths matched by `.gitignore`."""
    if not paths:
        return set()

    proc = subprocess.run(
        ["git", "check-ignore", "--no-index", "-z", "--stdin"],
        cwd=root,
        input="\0".join(paths) + "\0",
        text=True,
        capture_output=True,
        check=False,
    )
    if proc.returncode not in (0, 1):
        raise RuntimeError(
            f"git check-ignore failed (exit {proc.returncode}): {proc.stderr.strip()}"
        )

    return {entry for entry in proc.stdout.split("\0") if entry}


def create_stubs(root: pathlib.Path, dry_run: bool = False) -> tuple[int, int]:
    """Create stub files for missing gitignored assets.

    Returns a tuple of (created_count, skipped_non_ignored_count).
    """
    resolved_root = root.resolve()
    candidates = collect_missing_references(resolved_root)
    ignored = filter_gitignored_paths(resolved_root, candidates)

    created = 0
    skipped_non_ignored = 0

    for rel in candidates:
        if rel not in ignored:
            skipped_non_ignored += 1
            continue
        target = resolved_root / rel
        ext = target.suffix.lower()
        if not dry_run:
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(EXT_MAP[ext])
        created += 1

    return created, skipped_non_ignored


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Create minimal stub files for missing gitignored Godot assets."
    )
    parser.add_argument(
        "--root",
        type=pathlib.Path,
        default=pathlib.Path("."),
        help="Repository root directory (default: current working directory).",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Report how many stubs would be created without writing files.",
    )
    args = parser.parse_args(argv)

    created, skipped = create_stubs(args.root, dry_run=args.dry_run)
    action = "Would create" if args.dry_run else "Created"
    print(
        f"{action} {created} stub file(s) for gitignored assets "
        f"(skipped {skipped} non-ignored missing reference(s))."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
