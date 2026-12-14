#!/usr/bin/env python3
"""Creates lightweight stub files for gitignored assets referenced in CI runs."""

from __future__ import annotations

import argparse
import base64
import pathlib
import re
import struct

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

RES_PATTERN = re.compile(r'res://([^"\'\s\)]+)')
IGNORED_DIRS = frozenset({"addons", ".godot", ".git"})


def create_stubs(root: pathlib.Path) -> int:
    """Scans tracked project files and writes dummy stubs for missing res:// targets."""
    refs: set[str] = set()
    for scan_ext in ("*.tscn", "*.tres", "*.gd"):
        for path in root.rglob(scan_ext):
            if any(part in IGNORED_DIRS for part in path.parts):
                continue
            text = path.read_text(errors="ignore")
            for match in RES_PATTERN.finditer(text):
                refs.add(match.group(1))

    created = 0
    for rel in sorted(refs):
        if rel.startswith(".godot/") or any(ch in rel for ch in ("%", "{", "}")):
            continue
        target = root / rel
        if target.exists():
            continue
        ext = target.suffix.lower()
        if ext not in EXT_MAP:
            continue
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(EXT_MAP[ext])
        created += 1

    settings_level = root / "player" / "settings_level.tscn"
    if not settings_level.exists():
        settings_level.parent.mkdir(parents=True, exist_ok=True)
        settings_level.write_bytes(
            b'[gd_scene format=3]\n[node name="SettingsLevel" type="Node3D"]\n'
        )
        created += 1

    return created


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Create stub files for gitignored assets during headless CI runs."
    )
    parser.add_argument(
        "--root",
        type=pathlib.Path,
        default=pathlib.Path("."),
        help="Project root directory (defaults to current working directory).",
    )
    args = parser.parse_args()
    created = create_stubs(args.root.resolve())
    print(f"Created {created} stub files.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
