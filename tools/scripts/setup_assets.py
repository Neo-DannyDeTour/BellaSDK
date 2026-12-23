#!/usr/bin/env python3
"""Cross-platform asset bootstrapper for BellaSDK.

Supports three modes:
- ``stubs``: Materialize lightweight valid placeholder files for missing
  gitignored ``res://`` references AND for unresolved tracked Git LFS v1
  pointers (marked with ``git update-index --skip-worktree`` so ``git status``
  stays clean). Uses only the Python 3 standard library and requires no
  network access or pip packages.
- ``reset``: Clear ``skip-worktree`` flags and restore tracked Git LFS pointers
  from Git so placeholder binaries cannot be committed by mistake.
- ``full``: Reset any active stub pointers, attempt ``git lfs pull`` when Git
  LFS is installed, and/or download, SHA-256 verify, and safely extract
  external archives declared in a JSON manifest.
"""

from __future__ import annotations

import argparse
import base64
import ctypes
import ctypes.util
import hashlib
import json
import os
import pathlib
import re
import shutil
import struct
import subprocess
import sys
import tarfile
import tempfile
import urllib.error
import urllib.parse
import urllib.request
import zipfile
import zlib
from typing import Any, Iterable

DEFAULT_REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
DEFAULT_MANIFEST_PATH = DEFAULT_REPO_ROOT / "tools" / "scripts" / "asset_manifest.json"
DEFAULT_DRIVE_URL = (
    "https://drive.google.com/drive/folders/1EIplMuRXGZBpfP5XdidS_mtlFUrvjh8J?usp=drive_link"
)

LFS_POINTER_PREFIX = b"version https://git-lfs.github.com/spec/v1"
LFS_POINTER_MAX_BYTES = 1024
GIT_ARG_CHUNK_SIZE = 200
DOWNLOAD_CHUNK_BYTES = 1024 * 256

# Minimal valid placeholder binaries/text for Godot import & asset validation.
DUMMY_PNG = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
)
DUMMY_JPG = base64.b64decode(
    "/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////"
    "////////////////////////////////////////////"
    "wgALCAABAAEBAREA/8QAFBABAAAAAAAAAAAAAAAAAAAAAP/aAAgBAQABPxA="
)
# Minimal 1x1 lossless WebP (RIFF/WEBP/VP8L).
DUMMY_WEBP = base64.b64decode(
    "UklGRh4AAABXRUJQVlA4TBEAAAAvAAAAAAfQ//73v/+BiOh/AAA="
)
DUMMY_HDR = b"#?RADIANCE\nFORMAT=32-bit_rle_rgbe\n\n-Y 1 +X 1\n\x00\x00\x00\x00"
DUMMY_EXR = DUMMY_HDR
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
# Minimal ISO BMFF (ftyp + empty moov) for .mp4.
DUMMY_MP4 = (
    struct.pack(">I4s4sI4s", 20, b"ftyp", b"isom", 0, b"isom")
    + struct.pack(">I4s", 8, b"moov")
)
# Minimal EBML header for .webm / .mkv.
DUMMY_EBML = b"\x1a\x45\xdf\xa3\x93\x42\x82\x84webm\x42\x87\x81\x02\x42\x85\x81\x02"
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
DUMMY_GLTF = b'{"asset":{"version":"2.0"},"scene":0,"scenes":[{"nodes":[]}]}\n'
DUMMY_BLEND = b"BLENDER-v300ENDB\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00"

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
    ".webp": DUMMY_WEBP,
    ".hdr": DUMMY_HDR,
    ".exr": DUMMY_EXR,
    ".tga": DUMMY_TGA,
    ".svg": DUMMY_SVG,
    ".wav": DUMMY_WAV,
    ".mp3": DUMMY_MP3,
    ".ogg": DUMMY_OGG,
    ".ogv": DUMMY_OGV,
    ".mp4": DUMMY_MP4,
    ".webm": DUMMY_EBML,
    ".mkv": DUMMY_EBML,
    ".glb": DUMMY_GLB,
    ".gltf": DUMMY_GLTF,
    ".fbx": DUMMY_FBX,
    ".obj": DUMMY_OBJ,
    ".blend": DUMMY_BLEND,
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
SKIP_DIRS = {"addons", ".godot", ".git", ".venv", "venv"}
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


def _chunked(items: list[str], size: int) -> Iterable[list[str]]:
    for idx in range(0, len(items), size):
        yield items[idx : idx + size]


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
    """Return the subset of relative paths matched by ``.gitignore``."""
    if not paths:
        return set()

    proc = subprocess.run(
        ["git", "-C", str(root), "check-ignore", "--no-index", "-z", "--stdin"],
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


def create_gitignored_stubs(root: pathlib.Path, *, dry_run: bool = False) -> tuple[int, int]:
    """Create stub files for missing gitignored assets referenced in Godot files.

    Returns ``(created_count, skipped_non_ignored_count)``.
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


def is_lfs_pointer_file(path: pathlib.Path) -> bool:
    """Return True if ``path`` on disk is a Git LFS v1 pointer file."""
    try:
        if path.is_symlink() or not path.is_file():
            return False
        if path.stat().st_size > LFS_POINTER_MAX_BYTES:
            return False
        with path.open("rb") as fh:
            head = fh.read(len(LFS_POINTER_PREFIX))
        return head == LFS_POINTER_PREFIX
    except OSError:
        return False


def list_tracked_lfs_pointer_paths(root: pathlib.Path) -> list[str]:
    """Return tracked repository-relative paths whose working-tree file is an LFS pointer."""
    proc = subprocess.run(
        ["git", "-C", str(root), "ls-files", "-z"],
        capture_output=True,
        check=True,
    )
    pointers: list[str] = []
    for raw in proc.stdout.split(b"\x00"):
        if not raw:
            continue
        rel = raw.decode("utf-8", errors="surrogateescape")
        if is_lfs_pointer_file(root / rel):
            pointers.append(rel)
    return pointers


def materialize_lfs_pointer_stubs(root: pathlib.Path, *, dry_run: bool = False) -> tuple[int, int]:
    """Replace tracked Git LFS pointers on disk with local stubs and mark ``skip-worktree``.

    Returns ``(materialized_count, skipped_unsupported_ext_count)``.
    """
    resolved_root = root.resolve()
    pointer_paths = list_tracked_lfs_pointer_paths(resolved_root)
    to_stub: list[str] = []
    skipped_unsupported = 0

    for rel in pointer_paths:
        ext = pathlib.PurePosixPath(rel).suffix.lower()
        if ext not in EXT_MAP:
            skipped_unsupported += 1
            continue
        to_stub.append(rel)

    if not to_stub:
        return 0, skipped_unsupported

    if not dry_run:
        for rel in to_stub:
            target = resolved_root / rel
            ext = target.suffix.lower()
            target.write_bytes(EXT_MAP[ext])

        for chunk in _chunked(to_stub, GIT_ARG_CHUNK_SIZE):
            subprocess.run(
                ["git", "-C", str(resolved_root), "update-index", "--skip-worktree", "--", *chunk],
                capture_output=True,
                check=True,
            )

    return len(to_stub), skipped_unsupported


def list_skip_worktree_paths(root: pathlib.Path) -> list[str]:
    """Return all tracked paths currently marked with Git's ``skip-worktree`` bit."""
    proc = subprocess.run(
        ["git", "-C", str(root), "ls-files", "-v", "-z"],
        capture_output=True,
        check=True,
    )
    flagged: list[str] = []
    for raw in proc.stdout.split(b"\x00"):
        if len(raw) < 3:
            continue
        # In `git ls-files -v`, uppercase 'S' marks skip-worktree entries.
        if raw[:2] == b"S ":
            flagged.append(raw[2:].decode("utf-8", errors="surrogateescape"))
    return flagged


def reset_lfs_stubs(root: pathlib.Path, *, dry_run: bool = False) -> int:
    """Clear ``skip-worktree`` flags and restore tracked Git LFS pointers from Git.

    Returns the number of restored files.
    """
    resolved_root = root.resolve()
    flagged = list_skip_worktree_paths(resolved_root)
    if not flagged:
        return 0

    if not dry_run:
        for chunk in _chunked(flagged, GIT_ARG_CHUNK_SIZE):
            subprocess.run(
                [
                    "git",
                    "-C",
                    str(resolved_root),
                    "update-index",
                    "--no-skip-worktree",
                    "--",
                    *chunk,
                ],
                capture_output=True,
                check=True,
            )
            # Disable LFS smudge filters while restoring so we restore the exact
            # tracked pointer blobs cleanly without triggering network downloads.
            subprocess.run(
                [
                    "git",
                    "-C",
                    str(resolved_root),
                    "-c",
                    "filter.lfs.smudge=",
                    "-c",
                    "filter.lfs.process=",
                    "-c",
                    "filter.lfs.required=false",
                    "checkout",
                    "--",
                    *chunk,
                ],
                capture_output=True,
                check=True,
            )

    return len(flagged)


def _is_git_lfs_installed() -> bool:
    """Return True if ``git lfs`` is available on PATH."""
    if shutil.which("git-lfs"):
        return True
    proc = subprocess.run(
        ["git", "lfs", "version"],
        capture_output=True,
        check=False,
    )
    return proc.returncode == 0


def _validate_url(url: str) -> None:
    parsed = urllib.parse.urlparse(url)
    if parsed.scheme not in {"http", "https", "file"}:
        raise ValueError(
            f"Unsupported URL scheme '{parsed.scheme or '<empty>'}' in '{url}'. "
            "Expected http://, https://, or file://."
        )
    if parsed.scheme in {"http", "https"} and not parsed.netloc:
        raise ValueError(f"Invalid URL (missing host): '{url}'")


def load_manifest(
    manifest_path: pathlib.Path | None,
    manifest_url: str | None,
) -> dict[str, Any]:
    """Load asset manifest JSON from a remote URL or local file."""
    if manifest_url:
        _validate_url(manifest_url)
        print(f"Fetching asset manifest from {manifest_url} ...")
        try:
            with urllib.request.urlopen(manifest_url, timeout=30) as resp:
                raw = resp.read().decode("utf-8")
        except (urllib.error.URLError, OSError) as exc:
            raise RuntimeError(
                f"Failed to download asset manifest from '{manifest_url}': {exc}"
            ) from exc
        try:
            data = json.loads(raw)
        except json.JSONDecodeError as exc:
            raise RuntimeError(
                f"Invalid JSON in remote asset manifest '{manifest_url}': {exc}"
            ) from exc
        if not isinstance(data, dict):
            raise RuntimeError("Asset manifest root must be a JSON object.")
        return data

    path = manifest_path or DEFAULT_MANIFEST_PATH
    if not path.is_file():
        raise RuntimeError(f"Asset manifest not found: {path}")
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        raise RuntimeError(f"Invalid JSON in asset manifest '{path}': {exc}") from exc
    if not isinstance(data, dict):
        raise RuntimeError("Asset manifest root must be a JSON object.")
    return data


def _download_with_sha256(url: str, dest: pathlib.Path) -> str:
    """Download ``url`` to ``dest`` while streaming progress and computing SHA-256."""
    _validate_url(url)
    hasher = hashlib.sha256()
    total_written = 0

    try:
        with urllib.request.urlopen(url, timeout=60) as resp, dest.open("wb") as out:
            content_length_hdr = resp.headers.get("Content-Length") if resp.headers else None
            total_size = int(content_length_hdr) if content_length_hdr and content_length_hdr.isdigit() else None
            while True:
                chunk = resp.read(DOWNLOAD_CHUNK_BYTES)
                if not chunk:
                    break
                out.write(chunk)
                hasher.update(chunk)
                total_written += len(chunk)
            if total_size is not None:
                print(f"  Downloaded {total_written:,} / {total_size:,} bytes.")
            else:
                print(f"  Downloaded {total_written:,} bytes.")
    except (urllib.error.URLError, OSError) as exc:
        raise RuntimeError(f"Failed to download archive from '{url}': {exc}") from exc

    return hasher.hexdigest()


def _safe_extract_archive(archive_path: pathlib.Path, extract_dir: pathlib.Path, fmt: str) -> int:
    """Safely extract a zip or tar archive into ``extract_dir``, preventing path traversal."""
    resolved_dest = extract_dir.resolve()
    resolved_dest.mkdir(parents=True, exist_ok=True)
    extracted = 0

    fmt_lower = fmt.lower().lstrip(".")
    if fmt_lower == "zip" or (not fmt_lower and zipfile.is_zipfile(archive_path)):
        with zipfile.ZipFile(archive_path, "r") as zf:
            for member in zf.infolist():
                target = (resolved_dest / member.filename).resolve()
                try:
                    target.relative_to(resolved_dest)
                except ValueError as exc:
                    raise RuntimeError(
                        f"Unsafe archive entry outside extraction root: {member.filename!r}"
                    ) from exc
            zf.extractall(resolved_dest)
            extracted = len(zf.infolist())
        return extracted

    if fmt_lower in {"tar", "tar.gz", "tgz", "tar.bz2", "tar.xz"} or tarfile.is_tarfile(
        archive_path
    ):
        with tarfile.open(archive_path, "r:*") as tf:
            members = tf.getmembers()
            for member in members:
                if member.issym() or member.islnk():
                    raise RuntimeError(
                        f"Refusing to extract symlink/hardlink archive entry: {member.name!r}"
                    )
                target = (resolved_dest / member.name).resolve()
                try:
                    target.relative_to(resolved_dest)
                except ValueError as exc:
                    raise RuntimeError(
                        f"Unsafe archive entry outside extraction root: {member.name!r}"
                    ) from exc
            tf.extractall(resolved_dest)
            extracted = len(members)
        return extracted

    raise RuntimeError(f"Unsupported archive format '{fmt}' for {archive_path.name}")


def run_stubs_mode(root: pathlib.Path, *, dry_run: bool = False) -> int:
    """Run ``stubs`` mode: create gitignored stubs and materialize LFS pointer stubs."""
    created_ignored, skipped_non_ignored = create_gitignored_stubs(root, dry_run=dry_run)
    materialized_lfs, skipped_lfs_ext = materialize_lfs_pointer_stubs(root, dry_run=dry_run)

    action = "Would create" if dry_run else "Created"
    lfs_action = "Would materialize" if dry_run else "Materialized"
    print(
        f"{action} {created_ignored} stub file(s) for gitignored assets "
        f"(skipped {skipped_non_ignored} non-ignored missing reference(s))."
    )
    print(
        f"{lfs_action} {materialized_lfs} local placeholder(s) for tracked Git LFS pointer(s) "
        f"with skip-worktree enabled (skipped {skipped_lfs_ext} unsupported extension(s))."
    )
    return 0


def run_reset_mode(root: pathlib.Path, *, dry_run: bool = False) -> int:
    """Run ``reset`` mode: clear ``skip-worktree`` flags and restore tracked LFS pointers."""
    restored = reset_lfs_stubs(root, dry_run=dry_run)
    action = "Would restore" if dry_run else "Restored"
    print(f"{action} {restored} tracked Git LFS pointer(s) and cleared skip-worktree flags.")
    return 0


def run_full_mode(
    root: pathlib.Path,
    *,
    manifest_path: pathlib.Path | None = None,
    manifest_url: str | None = None,
    archive_url: str | None = None,
    archive_sha256: str | None = None,
    skip_lfs: bool = False,
    dry_run: bool = False,
) -> int:
    """Run ``full`` mode: reset stubs, pull Git LFS if installed, and sync manifest archives."""
    resolved_root = root.resolve()

    # 1. Clear any skip-worktree stubs before pulling real assets.
    restored = reset_lfs_stubs(resolved_root, dry_run=dry_run)
    if restored:
        print(f"Reset {restored} tracked stubbed LFS pointer(s) before full asset sync.")

    # 2. Attempt `git lfs pull` when available and not explicitly skipped.
    lfs_pulled = False
    if not skip_lfs and _is_git_lfs_installed():
        print("Git LFS detected. Running 'git lfs pull'...")
        if not dry_run:
            proc = subprocess.run(
                ["git", "-C", str(resolved_root), "lfs", "pull"],
                check=False,
            )
            if proc.returncode == 0:
                lfs_pulled = True
                print("Git LFS pull completed successfully.")
            else:
                print(
                    f"Warning: 'git lfs pull' exited with status {proc.returncode}. "
                    "Continuing with manifest archive sync.",
                    file=sys.stderr,
                )
        else:
            lfs_pulled = True
            print("[dry-run] Would run 'git lfs pull'.")
    elif not skip_lfs:
        print("Git LFS is not installed; checking external asset manifest...")

    # 3. Load manifest and sync any configured archives.
    effective_manifest_url = manifest_url or os.environ.get("BELLASDK_ASSET_MANIFEST_URL") or None
    effective_archive_url = archive_url or os.environ.get("BELLASDK_ASSET_ARCHIVE_URL") or None
    effective_archive_sha256 = (
        archive_sha256 or os.environ.get("BELLASDK_ASSET_ARCHIVE_SHA256") or None
    )

    manifest = load_manifest(manifest_path, effective_manifest_url)
    drive_url = manifest.get("google_drive_folder") or DEFAULT_DRIVE_URL
    archives = manifest.get("archives", [])
    if not isinstance(archives, list):
        raise RuntimeError("Asset manifest 'archives' field must be a list.")

    if effective_archive_url:
        if archives:
            archives = [dict(archives[0], url=effective_archive_url)]
            if effective_archive_sha256:
                archives[0]["sha256"] = effective_archive_sha256
        else:
            archives = [
                {
                    "name": "override-archive",
                    "url": effective_archive_url,
                    "sha256": effective_archive_sha256 or "",
                    "format": "zip",
                    "extract_to": ".",
                }
            ]

    configured_archives = [a for a in archives if isinstance(a, dict) and a.get("url")]

    if not configured_archives:
        if lfs_pulled and not effective_manifest_url:
            print(
                "No external archive URLs configured in manifest; Git LFS assets are up to date.\n"
                f"For optional >4GB archives, see: {drive_url}"
            )
            return 0
        print(
            "ERROR: No full-asset archive URL is configured and Git LFS pull did not complete.\n"
            f"Recovery options:\n"
            f"  1. Install Git LFS ('git lfs install') and re-run with --mode full.\n"
            f"  2. Pass --manifest-url <url> or --archive-url <url> "
            f"(or set BELLASDK_ASSET_MANIFEST_URL / BELLASDK_ASSET_ARCHIVE_URL).\n"
            f"  3. Download the archive manually from:\n"
            f"     {drive_url}\n"
            f"  4. For fast GDScript onboarding without downloading assets, run:\n"
            f"     python3 tools/scripts/setup_assets.py --mode stubs",
            file=sys.stderr,
        )
        return 1

    for entry in configured_archives:
        name = str(entry.get("name") or "asset-archive")
        url = str(entry["url"]).strip()
        expected_sha256 = str(entry.get("sha256") or "").strip().lower()
        fmt = str(entry.get("format") or "zip").strip()
        extract_rel = str(entry.get("extract_to") or ".").strip()

        _validate_url(url)
        extract_dir = (resolved_root / extract_rel).resolve()
        try:
            extract_dir.relative_to(resolved_root)
        except ValueError as exc:
            raise RuntimeError(
                f"Manifest archive '{name}' has unsafe extract_to path: {extract_rel!r}"
            ) from exc

        if dry_run:
            print(f"[dry-run] Would download '{name}' from {url} -> {extract_dir}")
            continue

        print(f"Downloading archive '{name}' from {url} ...")
        with tempfile.TemporaryDirectory(prefix="bellasdk_assets_") as tmpdir:
            archive_file = pathlib.Path(tmpdir) / f"{name}.{fmt.lstrip('.') or 'zip'}"
            actual_sha256 = _download_with_sha256(url, archive_file)

            if expected_sha256:
                if actual_sha256 != expected_sha256:
                    raise RuntimeError(
                        f"SHA-256 checksum mismatch for '{name}':\n"
                        f"  expected: {expected_sha256}\n"
                        f"  actual:   {actual_sha256}"
                    )
                print(f"  Verified SHA-256: {actual_sha256}")
            else:
                print(
                    f"  Warning: No SHA-256 checksum declared for '{name}' "
                    f"(computed {actual_sha256}).",
                    file=sys.stderr,
                )

            count = _safe_extract_archive(archive_file, extract_dir, fmt)
            print(f"  Extracted {count} entries into {extract_dir}")

    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="BellaSDK asset onboarding tool (stubs, full, and reset modes)."
    )
    parser.add_argument(
        "--mode",
        choices=("stubs", "full", "reset"),
        default="stubs",
        help="Asset setup mode: 'stubs' (fast offline placeholders), 'full' (LFS + manifest archive), or 'reset' (restore tracked LFS pointers).",
    )
    parser.add_argument(
        "--root",
        type=pathlib.Path,
        default=DEFAULT_REPO_ROOT,
        help="Repository root directory (default: auto-detected from script path).",
    )
    parser.add_argument(
        "--manifest",
        type=pathlib.Path,
        default=None,
        help="Path to local JSON asset manifest for 'full' mode (default: tools/scripts/asset_manifest.json).",
    )
    parser.add_argument(
        "--manifest-url",
        default=None,
        help="Remote URL to a JSON asset manifest for 'full' mode (or set BELLASDK_ASSET_MANIFEST_URL).",
    )
    parser.add_argument(
        "--archive-url",
        default=None,
        help="Direct archive URL override for 'full' mode (or set BELLASDK_ASSET_ARCHIVE_URL).",
    )
    parser.add_argument(
        "--archive-sha256",
        default=None,
        help="Expected SHA-256 hex digest for --archive-url (or set BELLASDK_ASSET_ARCHIVE_SHA256).",
    )
    parser.add_argument(
        "--skip-lfs",
        action="store_true",
        help="Skip 'git lfs pull' during 'full' mode and use manifest archives directly.",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Report planned actions without modifying files or Git index flags.",
    )
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    root = args.root.resolve()

    try:
        if args.mode == "stubs":
            return run_stubs_mode(root, dry_run=args.dry_run)
        if args.mode == "reset":
            return run_reset_mode(root, dry_run=args.dry_run)
        if args.mode == "full":
            return run_full_mode(
                root,
                manifest_path=args.manifest,
                manifest_url=args.manifest_url,
                archive_url=args.archive_url,
                archive_sha256=args.archive_sha256,
                skip_lfs=args.skip_lfs,
                dry_run=args.dry_run,
            )
    except Exception as exc:  # noqa: BLE001
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    return 1


if __name__ == "__main__":
    sys.exit(main())
