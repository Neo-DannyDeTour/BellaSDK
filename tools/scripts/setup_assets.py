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
from typing import Any
from collections.abc import Iterable

DEFAULT_REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
DEFAULT_MANIFEST_PATH = DEFAULT_REPO_ROOT / "tools" / "scripts" / "asset_manifest.json"
STUB_LEDGER_REL = "assets/.bellasdk_stub_state.json"
STUB_LEDGER_VERSION = 1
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
    ".scn": DUMMY_TSCN,
}

# Godot 4 importer names for imported asset types that store UIDs in `<file>.import`.
IMPORTER_MAP: dict[str, str] = {
    ".png": "texture",
    ".jpg": "texture",
    ".jpeg": "texture",
    ".webp": "texture",
    ".hdr": "texture",
    ".exr": "texture",
    ".tga": "texture",
    ".svg": "texture",
    ".wav": "wav",
    ".mp3": "mp3",
    ".ogg": "oggvorbisstr",
    ".glb": "scene",
    ".gltf": "scene",
    ".fbx": "scene",
    ".obj": "wavefront_obj",
}

# Non-imported asset types that store UIDs in `<file>.uid` sidecars.
UID_SIDECAR_EXTS: set[str] = {".ogv", ".gdshader", ".occ"}

# Optional runtime-bridged addons that must never receive stub files.
SKIP_STUB_PREFIXES: tuple[str, ...] = (
    "addons/humanizer/",
    "addons/piper_tts_extension/",
)

# Match quoted res:// paths (preserving spaces in filenames/directories) or unquoted tokens.
RES_REF_PATTERN = re.compile(r'["\']res://([^"\'\r\n\x00]+)["\']|res://([^"\'\s\)\x00]+)')
CONST_RES_PATTERN = re.compile(
    r'const\s+([A-Za-z_][A-Za-z0-9_]*)\s*(?::\s*String)?\s*:?=\s*(["\'])res://([^"\'\r\n\x00]+)\2'
)
EXT_RESOURCE_UID_PATTERNS = (
    re.compile(
        r'\[ext_resource\b[^\]]*\buid="(uid://[a-z0-9]+)"[^\]]*\bpath="res://([^"\r\n]+)"'
    ),
    re.compile(
        r'\[ext_resource\b[^\]]*\bpath="res://([^"\r\n]+)"[^\]]*\buid="(uid://[a-z0-9]+)"'
    ),
)
GODOT_UID_CHARS = "abcdefghijklmnopqrstuvwxy012345678"
SKIP_DIRS = {"addons", ".godot", ".git", ".venv", "venv"}
MAX_RSCC_UNCOMPRESSED_BYTES = 64 * 1024 * 1024


def _load_libzstd() -> ctypes.CDLL | None:
    """Load system libzstd via ctypes when available for Godot RSCC mode=2 resources."""
    candidates = [ctypes.util.find_library("zstd"), "libzstd.so.1", "libzstd.so"]
    for lib_name in candidates:
        if not lib_name:
            continue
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
            continue
    return None


_LIBZSTD = _load_libzstd()


def _chunked(items: list[str], size: int) -> Iterable[list[str]]:
    for idx in range(0, len(items), size):
        yield items[idx : idx + size]


def _uid_int_to_text(uid_int: int) -> str | None:
    """Convert a positive Godot 4 64-bit ResourceUID integer to `uid://...` text."""
    if uid_int <= 0:
        return None
    base = len(GODOT_UID_CHARS)
    chars: list[str] = []
    n = uid_int
    while n > 0:
        chars.append(GODOT_UID_CHARS[n % base])
        n //= base
    return "uid://" + "".join(reversed(chars))


def _decompress_rscc(data: bytes) -> bytes:
    """Decompress Godot RSCC compressed binary resource bytes when applicable."""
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
                return bytes(out)
    return data


def _extract_binary_rsrc_uids(raw: bytes) -> dict[str, str]:
    """Extract `rel_path -> uid://...` pairs from a decompressed Godot RSRC binary resource."""
    uids: dict[str, str] = {}
    search_pos = 0
    prefix = b"res://"
    while True:
        idx = raw.find(prefix, search_pos)
        if idx < 0:
            break
        end_nul = raw.find(b"\x00", idx)
        if end_nul < 0:
            break
        search_pos = end_nul + 1
        rel = raw[idx + len(prefix) : end_nul].decode("utf-8", errors="ignore")
        if not rel or end_nul + 9 > len(raw):
            continue
        # In RSRC external resource entries, a little-endian signed 64-bit UID immediately follows
        # the null-terminated `res://...` path string when FORMAT_FLAG_UIDS is enabled.
        (uid_int,) = struct.unpack_from("<q", raw, end_nul + 1)
        if 10**12 <= uid_int < (1 << 63):
            uid_text = _uid_int_to_text(uid_int)
            if uid_text and rel not in uids:
                uids[rel] = uid_text
    return uids


_TSCN_EXT_RES_RE = re.compile(
    r'\[ext_resource\b[^\]]*\bpath="res://([^"\r\n]+)"[^\]]*\bid="([^"]+)"'
)
_TSCN_NODE_HEADER_RE = re.compile(r"^\[node\s+([^\]]+)\]", re.MULTILINE)
_TSCN_ATTR_RE = re.compile(r'(\w+)="([^"]*)"|(\w+)=ExtResource\("([^"]+)"\)')


def _extract_glb_child_overrides(text: str) -> dict[str, set[str]]:
    """Extract overridden relative node paths under instanced `.glb` resources in a `.tscn`."""
    ext_paths: dict[str, str] = {}
    for m in _TSCN_EXT_RES_RE.finditer(text):
        ext_paths[m.group(2)] = m.group(1)

    glb_instances: dict[str, str] = {}  # scene-relative node path -> glb rel path
    declared_nodes: set[str] = {""}
    overrides: dict[str, set[str]] = {}

    for m in _TSCN_NODE_HEADER_RE.finditer(text):
        attrs: dict[str, str] = {}
        inst_id: str | None = None
        for am in _TSCN_ATTR_RE.finditer(m.group(1)):
            if am.group(1):
                attrs[am.group(1)] = am.group(2)
            elif am.group(3) == "instance":
                inst_id = am.group(4)

        name = attrs.get("name", "")
        parent = attrs.get("parent")
        if not name:
            continue
        if parent is None:
            node_path = ""
        elif parent == ".":
            node_path = name
        else:
            node_path = f"{parent}/{name}"

        if "index" not in attrs:
            declared_nodes.add(node_path)

        if inst_id and inst_id in ext_paths:
            res_path = ext_paths[inst_id]
            if res_path.lower().endswith(".glb"):
                glb_instances[node_path] = res_path
                continue

        if parent is not None:
            # Match the innermost instanced GLB first so nested GLBs (e.g. FireAxe inside DarkManModel)
            # receive their own child overrides rather than attributing them to the outer GLB.
            for inst_path, glb_rel in sorted(
                glb_instances.items(), key=lambda kv: len(kv[0]), reverse=True
            ):
                if "index" in attrs:
                    if inst_path == "":
                        rel_child = node_path
                    elif parent == inst_path:
                        rel_child = name
                    elif parent.startswith(inst_path + "/"):
                        sub_parent = parent[len(inst_path) + 1 :]
                        rel_child = f"{sub_parent}/{name}"
                    else:
                        continue
                    if rel_child:
                        overrides.setdefault(glb_rel, set()).add(rel_child)
                        break
                elif inst_path and parent.startswith(inst_path + "/") and parent not in declared_nodes:
                    # A non-indexed node attached under an internal GLB sub-path (e.g. Skeleton3D)
                    # requires the parent sub-path itself to exist inside the stubbed GLB.
                    sub_parent = parent[len(inst_path) + 1 :]
                    if sub_parent:
                        overrides.setdefault(glb_rel, set()).add(sub_parent)
                        break

    return overrides


def _build_glb_with_nodes(node_paths: set[str]) -> bytes:
    """Build a minimal valid glTF 2.0 GLB containing named hierarchy nodes for overridden paths.

    Leaf nodes reference a degenerate 1-triangle mesh so Godot imports them as
    `MeshInstance3D` (a `GeometryInstance3D` subclass) rather than bare `Node3D`.
    Paths traversing `Skeleton3D` use a minimal 1-bone glTF skin so Godot imports
    a real `Skeleton3D` node rather than renaming a plain node to `Skeleton3D2`.
    """
    if not node_paths:
        return DUMMY_GLB

    nodes: list[dict[str, object]] = []
    index_by_path: dict[str, int] = {}
    root_indices: list[int] = []
    skins: list[dict[str, object]] = []
    skinned_node_indices: set[int] = set()
    skeleton_skin_by_parent: dict[str, int] = {}

    def ensure_plain_node(path: str) -> int:
        if path in index_by_path:
            return index_by_path[path]
        parts = path.split("/")
        name = parts[-1]
        idx = len(nodes)
        nodes.append({"name": name})
        index_by_path[path] = idx
        if len(parts) == 1:
            root_indices.append(idx)
        else:
            parent_idx = ensure_plain_node("/".join(parts[:-1]))
            children = nodes[parent_idx].setdefault("children", [])
            assert isinstance(children, list)
            children.append(idx)
        return idx

    def ensure_skeleton_skin(parent_path: str) -> int:
        if parent_path in skeleton_skin_by_parent:
            return skeleton_skin_by_parent[parent_path]
        bone_idx = len(nodes)
        nodes.append({"name": "RootBone"})
        if parent_path:
            parent_idx = ensure_plain_node(parent_path)
            children = nodes[parent_idx].setdefault("children", [])
            assert isinstance(children, list)
            children.append(bone_idx)
        else:
            root_indices.append(bone_idx)
        skin_idx = len(skins)
        skins.append({"joints": [bone_idx]})
        skeleton_skin_by_parent[parent_path] = skin_idx
        return skin_idx

    for rel_path in sorted(node_paths):
        parts = rel_path.split("/")
        if "Skeleton3D" in parts:
            skel_pos = parts.index("Skeleton3D")
            parent_path = "/".join(parts[:skel_pos])
            skin_idx = ensure_skeleton_skin(parent_path)
            after_skel = parts[skel_pos + 1 :]
            if after_skel:
                # Skinned mesh directly under parent_path is reparented by Godot under Skeleton3D.
                mesh_path = (
                    f"{parent_path}/{after_skel[0]}" if parent_path else after_skel[0]
                )
                mesh_idx = ensure_plain_node(mesh_path)
                nodes[mesh_idx]["mesh"] = 0
                nodes[mesh_idx]["skin"] = skin_idx
                skinned_node_indices.add(mesh_idx)
        else:
            ensure_plain_node(rel_path)

    for idx, node in enumerate(nodes):
        if "children" not in node and idx not in skinned_node_indices and node.get("name") != "RootBone":
            node["mesh"] = 0

    # Godot's glTF importer collapses a single root container node onto the scene root;
    # adding a lightweight sibling anchor preserves nested paths like DarkManRig/Skeleton3D.
    if len(root_indices) == 1 and "children" in nodes[root_indices[0]]:
        anchor_idx = len(nodes)
        nodes.append({"name": "_StubRootAnchor"})
        root_indices.append(anchor_idx)

    pos_bytes = struct.pack("<9f", 0.0, 0.0, 0.0, 0.01, 0.0, 0.0, 0.0, 0.01, 0.0)
    if skins:
        joints_bytes = struct.pack("<12B", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        weights_bytes = struct.pack("<12f", 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0)
        bin_chunk = pos_bytes + joints_bytes + weights_bytes
        bin_chunk += b"\x00" * ((4 - len(bin_chunk) % 4) % 4)
        payload: dict[str, object] = {
            "asset": {"version": "2.0"},
            "scene": 0,
            "scenes": [{"nodes": root_indices}],
            "nodes": nodes,
            "skins": skins,
            "meshes": [{"primitives": [{"attributes": {"POSITION": 0, "JOINTS_0": 1, "WEIGHTS_0": 2}}]}],
            "accessors": [
                {
                    "bufferView": 0,
                    "componentType": 5126,
                    "count": 3,
                    "type": "VEC3",
                    "min": [0.0, 0.0, 0.0],
                    "max": [0.01, 0.01, 0.0],
                },
                {"bufferView": 1, "componentType": 5121, "count": 3, "type": "VEC4"},
                {"bufferView": 2, "componentType": 5126, "count": 3, "type": "VEC4"},
            ],
            "bufferViews": [
                {"buffer": 0, "byteOffset": 0, "byteLength": len(pos_bytes)},
                {"buffer": 0, "byteOffset": len(pos_bytes), "byteLength": len(joints_bytes)},
                {
                    "buffer": 0,
                    "byteOffset": len(pos_bytes) + len(joints_bytes),
                    "byteLength": len(weights_bytes),
                },
            ],
            "buffers": [{"byteLength": len(bin_chunk)}],
        }
    else:
        bin_chunk = pos_bytes
        payload = {
            "asset": {"version": "2.0"},
            "scene": 0,
            "scenes": [{"nodes": root_indices}],
            "nodes": nodes,
            "meshes": [{"primitives": [{"attributes": {"POSITION": 0}}]}],
            "accessors": [
                {
                    "bufferView": 0,
                    "componentType": 5126,
                    "count": 3,
                    "type": "VEC3",
                    "min": [0.0, 0.0, 0.0],
                    "max": [0.01, 0.01, 0.0],
                }
            ],
            "bufferViews": [{"buffer": 0, "byteOffset": 0, "byteLength": len(bin_chunk)}],
            "buffers": [{"byteLength": len(bin_chunk)}],
        }
    json_chunk = json.dumps(payload, separators=(",", ":")).encode("utf-8")
    json_chunk += b" " * ((4 - len(json_chunk) % 4) % 4)
    total_len = 12 + 8 + len(json_chunk) + 8 + len(bin_chunk)
    return (
        struct.pack("<III", 0x46546C67, 2, total_len)
        + struct.pack("<II", len(json_chunk), 0x4E4F534A)
        + json_chunk
        + struct.pack("<II", len(bin_chunk), 0x004E4942)
        + bin_chunk
    )


def _read_resource_text_and_uids(path: pathlib.Path) -> tuple[str, dict[str, str]]:
    """Read text and external resource UID mappings from a Godot file."""
    raw = _decompress_rscc(path.read_bytes())
    text = raw.decode("utf-8", errors="ignore")
    uids: dict[str, str] = {}
    if path.suffix in (".material", ".res"):
        uids.update(_extract_binary_rsrc_uids(raw))
    for pat_idx, pat in enumerate(EXT_RESOURCE_UID_PATTERNS):
        for match in pat.finditer(text):
            uid_val, rel_val = (
                (match.group(1), match.group(2))
                if pat_idx == 0
                else (match.group(2), match.group(1))
            )
            if rel_val and uid_val and rel_val not in uids:
                uids[rel_val] = uid_val
    return text, uids


def _read_resource_text(path: pathlib.Path) -> str:
    """Read text from a Godot file, decompressing RSCC binary resources if needed."""
    text, _ = _read_resource_text_and_uids(path)
    return text


def collect_missing_references_with_uids(
    root: pathlib.Path,
) -> tuple[list[str], dict[str, str], dict[str, set[str]]]:
    """Scan project files and return missing paths, UIDs, and overridden GLB child node paths."""
    resolved_root = root.resolve()
    refs: set[str] = set()
    ref_uid_counts: dict[str, dict[str, int]] = {}
    glb_overrides: dict[str, set[str]] = {}

    for scan_ext in ("*.tscn", "*.tres", "*.gd", "*.material", "*.res"):
        for path in sorted(resolved_root.rglob(scan_ext)):
            if any(part in SKIP_DIRS for part in path.relative_to(resolved_root).parts):
                continue
            text, file_uids = _read_resource_text_and_uids(path)
            for rel_key, uid_val in file_uids.items():
                counts = ref_uid_counts.setdefault(rel_key, {})
                counts[uid_val] = counts.get(uid_val, 0) + 1
            if path.suffix == ".tscn":
                for glb_rel, child_paths in _extract_glb_child_overrides(text).items():
                    glb_overrides.setdefault(glb_rel, set()).update(child_paths)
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

    # Deterministically select the most frequently referenced UID per asset path
    # (tie-breaking lexicographically) so filesystem traversal order never affects stubs.
    ref_uids: dict[str, str] = {
        rel_key: min(counts.items(), key=lambda item: (-item[1], item[0]))[0]
        for rel_key, counts in ref_uid_counts.items()
    }

    candidates: list[str] = []
    for rel in sorted(refs):
        if not rel or rel[0].isspace() or rel.startswith(".godot/") or rel.startswith("/"):
            continue
        if any(rel.startswith(prefix) for prefix in SKIP_STUB_PREFIXES):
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

    return candidates, ref_uids, glb_overrides


def collect_missing_references(root: pathlib.Path) -> list[str]:
    """Scan project files and return sorted missing candidate relative paths."""
    candidates, _, _ = collect_missing_references_with_uids(root)
    return candidates


def _build_stub_payload(
    ext: str, uid: str | None, glb_nodes: set[str] | None = None
) -> bytes:
    """Return stub file bytes, embedding inline `uid` headers or GLB hierarchy nodes."""
    if ext == ".glb" and glb_nodes:
        return _build_glb_with_nodes(glb_nodes)
    if uid:
        if ext in (".tscn", ".scn"):
            return (
                f'[gd_scene format=3 uid="{uid}"]\n'
                '[node name="DummySubScene" type="Node3D"]\n'
            ).encode("utf-8")
        if ext == ".tres":
            return (
                f'[gd_resource type="StandardMaterial3D" format=3 uid="{uid}"]\n'
                "[resource]\n"
            ).encode("utf-8")
    return EXT_MAP[ext]


def _sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def _sha256_file(path: pathlib.Path) -> str:
    hasher = hashlib.sha256()
    with path.open("rb") as fh:
        while True:
            chunk = fh.read(DOWNLOAD_CHUNK_BYTES)
            if not chunk:
                break
            hasher.update(chunk)
    return hasher.hexdigest()


def _write_uid_sidecar(target: pathlib.Path, ext: str, uid: str | None) -> pathlib.Path | None:
    """Write a UID-aligned `.import` or `.uid` sidecar when missing.

    Returns the written sidecar path if created, or ``None`` if no sidecar was written.
    """
    if ext == ".fbx":
        import_path = pathlib.Path(f"{target}.import")
        if not import_path.exists():
            uid_line = f'uid="{uid}"\n' if uid else ""
            import_path.write_text(
                f'[remap]\n\nimporter="scene"\n{uid_line}\n[params]\n\nfbx/importer=0\n',
                encoding="utf-8",
            )
            return import_path
        return None
    if not uid:
        return None
    if ext in IMPORTER_MAP:
        import_path = pathlib.Path(f"{target}.import")
        if not import_path.exists():
            import_path.write_text(
                f'[remap]\n\nimporter="{IMPORTER_MAP[ext]}"\nuid="{uid}"\n',
                encoding="utf-8",
            )
            return import_path
    elif ext in UID_SIDECAR_EXTS:
        uid_path = pathlib.Path(f"{target}.uid")
        if not uid_path.exists():
            uid_path.write_text(f"{uid}\n", encoding="utf-8")
            return uid_path
    return None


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


def load_stub_ledger(root: pathlib.Path) -> dict[str, dict[str, str]]:
    """Load recorded gitignored stub/sidecar entries from the local stub ledger."""
    ledger_path = root.resolve() / STUB_LEDGER_REL
    if not ledger_path.is_file():
        return {}
    try:
        data = json.loads(ledger_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return {}
    if not isinstance(data, dict):
        return {}
    raw_files = data.get("files")
    if not isinstance(raw_files, dict):
        return {}
    entries: dict[str, dict[str, str]] = {}
    for rel, meta in raw_files.items():
        if not isinstance(rel, str) or not rel:
            continue
        if isinstance(meta, dict):
            sha = str(meta.get("sha256") or "").strip().lower()
            kind = str(meta.get("kind") or "stub").strip()
            entries[rel] = {"sha256": sha, "kind": kind}
        elif isinstance(meta, str):
            entries[rel] = {"sha256": meta.strip().lower(), "kind": "stub"}
    return entries


def write_stub_ledger(root: pathlib.Path, entries: dict[str, dict[str, str]]) -> pathlib.Path:
    """Write the local gitignored stub ledger JSON file deterministically."""
    ledger_path = root.resolve() / STUB_LEDGER_REL
    ledger_path.parent.mkdir(parents=True, exist_ok=True)
    payload = {
        "version": STUB_LEDGER_VERSION,
        "mode": "stubs",
        "files": {rel: entries[rel] for rel in sorted(entries)},
    }
    ledger_path.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
    return ledger_path


def _invalidate_cached_import_md5(root: pathlib.Path, rel_posix: str) -> bool:
    """Remove a stale ``.godot/imported/<name>-<md5>.md5`` marker for a stubbed asset.

    When ``.godot/imported/`` is restored from CI cache before ``setup_assets.py --mode stubs``
    writes a fresh minimal ``<asset>.import`` sidecar (which only declares ``importer`` and
    ``uid`` without ``[deps]``/``path=``), Godot's ``--headless --import`` sees the matching
    ``source_md5`` with zero ``dest_files`` and skips reimporting the stub, leaving the
    ``.import`` file without a ``path=`` remap entry. Removing the ``.md5`` marker forces
    Godot to reimport only that stub and populate its ``.import`` sidecar while preserving
    cached real assets.
    """
    imported_dir = root / ".godot" / "imported"
    if not imported_dir.is_dir():
        return False
    res_path = f"res://{rel_posix}"
    path_md5 = hashlib.md5(res_path.encode("utf-8")).hexdigest()
    filename = pathlib.PurePosixPath(rel_posix).name
    md5_marker = imported_dir / f"{filename}-{path_md5}.md5"
    if md5_marker.is_file():
        md5_marker.unlink()
        return True
    return False


def create_gitignored_stubs(
    root: pathlib.Path,
    dry_run: bool = False,
    *,
    recorded_entries: dict[str, dict[str, str]] | None = None,
) -> tuple[int, int]:
    """Create stub files and UID-aligned metadata for missing gitignored assets.

    Returns ``(created_count, skipped_non_ignored_count)``.
    When ``recorded_entries`` is provided (and ``dry_run`` is False), newly created
    stub files and generated ``.import``/``.uid`` sidecars are recorded with their
    SHA-256 hashes.
    """
    resolved_root = root.resolve()
    candidates, ref_uids, glb_overrides = collect_missing_references_with_uids(resolved_root)
    ignored = filter_gitignored_paths(resolved_root, candidates)

    created = 0
    skipped_non_ignored = 0

    for rel in candidates:
        if rel not in ignored:
            skipped_non_ignored += 1
            continue
        target = resolved_root / rel
        ext = target.suffix.lower()
        uid = ref_uids.get(rel)
        if not dry_run:
            target.parent.mkdir(parents=True, exist_ok=True)
            payload = _build_stub_payload(ext, uid, glb_overrides.get(rel))
            target.write_bytes(payload)
            sidecar_path = _write_uid_sidecar(target, ext, uid)
            if sidecar_path is not None and sidecar_path.suffix == ".import":
                _invalidate_cached_import_md5(resolved_root, rel)
            else:
                import_sidecar = pathlib.Path(f"{target}.import")
                if import_sidecar.is_file():
                    sidecar_text = import_sidecar.read_text(encoding="utf-8", errors="replace")
                    if "dest_files=" not in sidecar_text and "valid=false" not in sidecar_text:
                        _invalidate_cached_import_md5(resolved_root, rel)
            if recorded_entries is not None:
                recorded_entries[rel] = {
                    "sha256": _sha256_bytes(payload),
                    "kind": "stub",
                }
                if sidecar_path is not None and sidecar_path.is_file():
                    sidecar_rel = sidecar_path.relative_to(resolved_root).as_posix()
                    recorded_entries[sidecar_rel] = {
                        "sha256": _sha256_file(sidecar_path),
                        "kind": "sidecar",
                    }
        created += 1

    return created, skipped_non_ignored


def reset_gitignored_stubs(
    root: pathlib.Path, *, dry_run: bool = False
) -> tuple[int, int, int, bool]:
    """Delete unmodified gitignored stubs and sidecars recorded in the stub ledger.

    Returns ``(deleted_count, preserved_modified_count, pruned_dirs_count, ledger_present)``.
    Files whose current SHA-256 differs from the recorded stub hash are never deleted.
    """
    resolved_root = root.resolve()
    ledger_path = resolved_root / STUB_LEDGER_REL
    if not ledger_path.is_file():
        return 0, 0, 0, False

    entries = load_stub_ledger(resolved_root)
    deleted = 0
    preserved_modified = 0
    candidate_dirs: set[pathlib.Path] = set()

    for rel, meta in sorted(entries.items()):
        posix_path = pathlib.PurePosixPath(rel)
        if not rel or posix_path.is_absolute() or ".." in posix_path.parts:
            continue
        target = (resolved_root / rel).resolve()
        try:
            target.relative_to(resolved_root)
        except ValueError:
            continue
        if target.is_symlink() or not target.is_file():
            continue

        expected_sha = str(meta.get("sha256") or "").strip().lower()
        actual_sha = _sha256_file(target)
        if expected_sha and actual_sha == expected_sha:
            if not dry_run:
                target.unlink()
            candidate_dirs.add(target.parent)
            deleted += 1
        else:
            preserved_modified += 1

    if not dry_run:
        ledger_path.unlink(missing_ok=True)
        candidate_dirs.add(ledger_path.parent)

    pruned_dirs = 0
    if not dry_run and candidate_dirs:
        # Walk deepest directories first and remove empty directories up to (not including) root.
        sorted_dirs = sorted(candidate_dirs, key=lambda p: len(p.parts), reverse=True)
        for start_dir in sorted_dirs:
            current = start_dir
            while current != resolved_root:
                try:
                    current.relative_to(resolved_root)
                except ValueError:
                    break
                try:
                    current.rmdir()
                    pruned_dirs += 1
                except OSError:
                    break
                current = current.parent

    return deleted, preserved_modified, pruned_dirs, True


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
    """Run ``stubs`` mode: create gitignored stubs, record ledger, and materialize LFS stubs."""
    resolved_root = root.resolve()
    existing_entries = load_stub_ledger(resolved_root) if not dry_run else {}
    recorded_entries: dict[str, dict[str, str]] = {
        rel: meta
        for rel, meta in existing_entries.items()
        if (resolved_root / rel).is_file()
    }
    created_ignored, skipped_non_ignored = create_gitignored_stubs(
        resolved_root,
        dry_run=dry_run,
        recorded_entries=recorded_entries if not dry_run else None,
    )
    if not dry_run:
        write_stub_ledger(resolved_root, recorded_entries)

    materialized_lfs, skipped_lfs_ext = materialize_lfs_pointer_stubs(
        resolved_root, dry_run=dry_run
    )

    action = "Would create" if dry_run else "Created"
    lfs_action = "Would materialize" if dry_run else "Materialized"
    print(
        f"{action} {created_ignored} stub file(s) for gitignored assets "
        f"(skipped {skipped_non_ignored} non-ignored missing reference(s))."
    )
    if not dry_run:
        print(
            f"Recorded {len(recorded_entries)} stub/sidecar entry(ies) in {STUB_LEDGER_REL}."
        )
    print(
        f"{lfs_action} {materialized_lfs} local placeholder(s) for tracked Git LFS pointer(s) "
        f"with skip-worktree enabled (skipped {skipped_lfs_ext} unsupported extension(s))."
    )
    return 0


def run_reset_mode(root: pathlib.Path, *, dry_run: bool = False) -> int:
    """Run ``reset`` mode: restore tracked LFS pointers and remove unmodified gitignored stubs."""
    resolved_root = root.resolve()
    restored = reset_lfs_stubs(resolved_root, dry_run=dry_run)
    deleted, preserved_modified, pruned_dirs, ledger_present = reset_gitignored_stubs(
        resolved_root, dry_run=dry_run
    )

    action = "Would restore" if dry_run else "Restored"
    remove_action = "Would remove" if dry_run else "Removed"
    print(f"{action} {restored} tracked Git LFS pointer(s) and cleared skip-worktree flags.")
    if ledger_present:
        print(
            f"{remove_action} {deleted} unmodified gitignored stub/sidecar file(s) from "
            f"{STUB_LEDGER_REL} (preserved {preserved_modified} modified file(s), "
            f"pruned {pruned_dirs} empty directory(ies))."
        )
    else:
        print(f"No stub ledger found at {STUB_LEDGER_REL}; skipped gitignored stub cleanup.")
    return 0


def run_full_mode(
    root: pathlib.Path,
    *,
    manifest_path: pathlib.Path | None = None,
    manifest_url: str | None = None,
    archive_url: str | None = None,
    archive_sha256: str | None = None,
    skip_lfs: bool = False,
    lfs_only: bool = False,
    dry_run: bool = False,
) -> int:
    """Run ``full`` mode: reset stubs, pull Git LFS if installed, and sync manifest archives."""
    resolved_root = root.resolve()

    if lfs_only and skip_lfs:
        print("ERROR: --lfs-only cannot be combined with --skip-lfs.", file=sys.stderr)
        return 1

    # 1. Clear tracked LFS stubs and ledger-tracked gitignored stubs before syncing real assets.
    restored = reset_lfs_stubs(resolved_root, dry_run=dry_run)
    if restored:
        print(f"Reset {restored} tracked stubbed LFS pointer(s) before full asset sync.")
    deleted_stubs, preserved_stubs, pruned_dirs, ledger_present = reset_gitignored_stubs(
        resolved_root, dry_run=dry_run
    )
    if ledger_present:
        remove_action = "Would remove" if dry_run else "Removed"
        print(
            f"{remove_action} {deleted_stubs} unmodified gitignored stub/sidecar file(s) "
            f"before full asset sync (preserved {preserved_stubs} modified file(s), "
            f"pruned {pruned_dirs} empty directory(ies))."
        )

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
                    f"Warning: 'git lfs pull' exited with status {proc.returncode}.",
                    file=sys.stderr,
                )
        else:
            lfs_pulled = True
            print("[dry-run] Would run 'git lfs pull'.")
    elif not skip_lfs:
        print("Git LFS is not installed; checking external asset manifest...")

    if lfs_only:
        if not lfs_pulled:
            print(
                "ERROR: --lfs-only requested, but Git LFS is not installed or 'git lfs pull' failed.\n"
                "Install Git LFS ('git lfs install') and re-run with --mode full --lfs-only.",
                file=sys.stderr,
            )
            return 1
        print(
            "Git LFS pull completed (LFS-only mode). External commissioned asset archives were not "
            f"downloaded.\nFor optional >4GB archives, see: {DEFAULT_DRIVE_URL}"
        )
        return 0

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
        lfs_note = (
            "Tracked Git LFS objects were pulled, but commissioned gitignored assets were NOT synced."
            if lfs_pulled
            else "Git LFS pull did not complete and commissioned gitignored assets were NOT synced."
        )
        print(
            "ERROR: No full-asset archive URL is configured in tools/scripts/asset_manifest.json "
            f"or CLI/environment overrides.\n{lfs_note}\n"
            f"Recovery options:\n"
            f"  1. Pass --archive-url <url> or --manifest-url <url> "
            f"(or set BELLASDK_ASSET_ARCHIVE_URL / BELLASDK_ASSET_MANIFEST_URL).\n"
            f"  2. Run with --mode full --lfs-only if you only want tracked Git LFS assets.\n"
            f"  3. Download the full commissioned archive manually from Google Drive and extract "
            f"into the repository root:\n"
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
        "--lfs-only",
        action="store_true",
        help="In 'full' mode, pull tracked Git LFS objects only and exit 0 without external archives.",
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
                lfs_only=args.lfs_only,
                dry_run=args.dry_run,
            )
    except Exception as exc:  # noqa: BLE001
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    return 1


if __name__ == "__main__":
    sys.exit(main())
