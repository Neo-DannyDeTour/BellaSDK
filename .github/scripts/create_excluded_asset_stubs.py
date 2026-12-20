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
import ctypes
import ctypes.util
import pathlib
import re
import struct
import subprocess
import sys
import zlib

DUMMY_PNG = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
)
DUMMY_JPG = base64.b64decode(
    "/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////"
    "////////////////////////////////////////////"
    "wgALCAABAAEBAREA/8QAFBABAAAAAAAAAAAAAAAAAAAAAP/aAAgBAQABPxA="
)
DUMMY_HDR = b"#?RADIANCE\nFORMAT=32-bit_rle_rgbe\n\n-Y 1 +X 1\n\x00\x00\x00\x00"
DUMMY_TGA = (
    struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, 1, 1, 32, 8)
    + b"\x00\x00\x00\xff"
    + b"\x00" * 8
    + b"TRUEVISION-XFILE.\x00"
)
_PCM_DATA = b"\x00\x00" * 441
DUMMY_WAV = (
    b"RIFF"
    + struct.pack("<I", 36 + len(_PCM_DATA))
    + b"WAVE"
    + b"fmt "
    + struct.pack("<IHHIIHH", 16, 1, 1, 44100, 44100 * 2, 2, 16)
    + b"data"
    + struct.pack("<I", len(_PCM_DATA))
    + _PCM_DATA
)
DUMMY_MP3 = (b"\xff\xfb\x90\x00" + b"\x00" * 413) * 3
DUMMY_OGG = zlib.decompress(
    base64.b64decode(
        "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"
        "JX8="
    )
)
DUMMY_OGV = b"OggS\x00\x02" + b"\x00" * 22
DUMMY_OBJ = b"v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n"
DUMMY_FBX = (
    b"; FBX 7.4.0 project file\n"
    b"FBXHeaderExtension:  {\n\tFBXHeaderVersion: 1003\n\tFBXVersion: 7400\n}\n"
    b'Objects:  {\n\tModel: 1000, "Model::Dummy", "Null" {\n\t\tVersion: 232\n\t}\n}\n'
    b'Connections:  {\n\tC: "OO",1000,0\n}\n'
)
DUMMY_OCC = base64.b64decode(
    "UlNSQwAAAAAAAAAABAAAAAcAAAAGAAAAEAAAAEFycmF5T2NjbHVkZXIzRAAAAAAAAAAAAAMAAAD//////////wAAAAAA"
    "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABQAAABgAAAByZXNvdXJjZV9sb2NhbF90b19zY2Vu"
    "ZQAOAAAAcmVzb3VyY2VfbmFtZQAJAAAAdmVydGljZXMACAAAAGluZGljZXMABwAAAHNjcmlwdAAAAAAAAQAAAB4AAABs"
    "b2NhbDovL0FycmF5T2NjbHVkZXIzRF9pY3ZidwD0AAAAAAAAABAAAABBcnJheU9jY2x1ZGVyM0QAAwAAAAIAAAAjAAAA"
    "AwAAAAAAAAAAAAAAAAAAAAAAgD8AAAAAAAAAAAAAAAAAAIA/AAAAAAMAAAAgAAAAAwAAAAAAAAABAAAAAgAAAAQAAAAB"
    "AAAAUlNSQw=="
)
DUMMY_GDSHADER = b"shader_type spatial;\n"
DUMMY_SVG = b'<svg xmlns="http://www.w3.org/2000/svg" width="1" height="1"/>\n'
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
    ".jpg": DUMMY_JPG,
    ".jpeg": DUMMY_JPG,
    ".hdr": DUMMY_HDR,
    ".tga": DUMMY_TGA,
    ".svg": DUMMY_SVG,
    ".wav": DUMMY_WAV,
    ".mp3": DUMMY_MP3,
    ".ogg": DUMMY_OGG,
    ".ogv": DUMMY_OGV,
    ".glb": DUMMY_GLB,
    ".fbx": DUMMY_FBX,
    ".obj": DUMMY_OBJ,
    ".occ": DUMMY_OCC,
    ".gdshader": DUMMY_GDSHADER,
    ".tres": DUMMY_TRES,
    ".tscn": DUMMY_TSCN,
    ".gd": DUMMY_GD,
    ".scn": DUMMY_TSCN,
}

# Match quoted res:// paths (preserving spaces in filenames/directories) or unquoted tokens.
RES_REF_PATTERN = re.compile(r'["\']res://([^"\'\r\n\x00]+)["\']|res://([^"\'\s\)\x00]+)')
CONST_RES_PATTERN = re.compile(
    r'const\s+([A-Za-z_][A-Za-z0-9_]*)\s*(?::\s*String)?\s*:?=\s*(["\'])res://([^"\'\r\n\x00]+)\2'
)
SKIP_DIRS = {"addons", ".godot", ".git"}
MAX_RSCC_UNCOMPRESSED_BYTES = 64 * 1024 * 1024


def _load_libzstd() -> ctypes.CDLL | None:
    """Load system libzstd via ctypes when available for Godot RSCC mode=2 resources."""
    lib_name = ctypes.util.find_library("zstd")
    if not lib_name:
        return None
    try:
        lib = ctypes.CDLL(lib_name)
        lib.ZSTD_decompress.argtypes = [
            ctypes.c_void_p,
            ctypes.c_size_t,
            ctypes.c_void_p,
            ctypes.c_size_t,
        ]
        lib.ZSTD_decompress.restype = ctypes.c_size_t
        lib.ZSTD_isError.argtypes = [ctypes.c_size_t]
        lib.ZSTD_isError.restype = ctypes.c_uint
        return lib
    except OSError:
        return None


_LIBZSTD = _load_libzstd()


def _read_resource_text(path: pathlib.Path) -> str:
    """Read text from a Godot file, decompressing RSCC binary resources if needed."""
    data = path.read_bytes()
    if data.startswith(b"RSCC") and len(data) >= 16:
        mode, block_size, total_size = struct.unpack_from("<III", data, 4)
        if 0 < block_size <= total_size <= MAX_RSCC_UNCOMPRESSED_BYTES or (
            0 < total_size <= MAX_RSCC_UNCOMPRESSED_BYTES and block_size > 0
        ):
            pos = 16
            out = bytearray()
            dst = ctypes.create_string_buffer(block_size) if mode == 2 and _LIBZSTD else None
            while len(out) < total_size and pos + 4 <= len(data):
                (chunk_size,) = struct.unpack_from("<I", data, pos)
                pos += 4
                if pos + chunk_size > len(data):
                    break
                chunk = data[pos : pos + chunk_size]
                pos += chunk_size
                if mode == 1:
                    try:
                        out.extend(zlib.decompress(chunk))
                    except zlib.error:
                        break
                elif mode == 2 and _LIBZSTD is not None and dst is not None:
                    expected = min(block_size, total_size - len(out))
                    res = _LIBZSTD.ZSTD_decompress(dst, expected, chunk, chunk_size)
                    if _LIBZSTD.ZSTD_isError(res):
                        break
                    out.extend(dst.raw[:res])
                else:
                    break
            if out:
                data = bytes(out)
    return data.decode("utf-8", errors="ignore")


def collect_missing_references(root: pathlib.Path) -> list[str]:
    """Scan project files and return sorted missing candidate relative paths."""
    resolved_root = root.resolve()
    refs: set[str] = set()

    for scan_ext in ("*.tscn", "*.tres", "*.gd", "*.material", "*.res"):
        for path in resolved_root.rglob(scan_ext):
            if any(part in SKIP_DIRS for part in path.relative_to(resolved_root).parts):
                continue
            text = _read_resource_text(path)
            for match in RES_REF_PATTERN.finditer(text):
                ref = match.group(1) or match.group(2)
                if ref:
                    refs.add(ref)
            if path.suffix == ".gd":
                consts = {
                    cm.group(1): cm.group(3) for cm in CONST_RES_PATTERN.finditer(text)
                }
                for cname, cval in consts.items():
                    concat_pat = re.compile(
                        rf'\b{re.escape(cname)}\s*\+\s*(["\'])([^"\'\r\n\x00]+)\1'
                    )
                    for match in concat_pat.finditer(text):
                        refs.add(cval + match.group(2))

    candidates: list[str] = []
    for rel in sorted(refs):
        if not rel or rel[0].isspace() or rel.startswith(".godot/") or rel.startswith("/"):
            continue
        if "%" in rel or "{" in rel:
            continue
        posix_path = pathlib.PurePosixPath(rel)
        if ".." in posix_path.parts:
            continue
        if posix_path.parts and posix_path.parts[0] in SKIP_DIRS:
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
