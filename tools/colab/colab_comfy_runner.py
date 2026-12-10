#!/usr/bin/env python3
"""Headless Google Colab ComfyUI 3D & PBR Worker for BellaSDK.

Designed for Option A (`colab-mcp` headless execution + Google Drive model cache)
and optional `cloudflared` remote HTTP API mode with `tools/scripts/comfy_3d_gen.py --url`.

Capabilities:
- Mounts/uses Google Drive cache at `/content/drive/MyDrive/BellaSDK_Cache/` so
  ComfyUI weights (`Hunyuan3D-2`, `Hunyuan3D-2mv`, `SDXL`, `rembg` u2net) are never re-downloaded.
- Auto-detects GPU VRAM tier:
    * T4 (16 GB)      -> `--lowvram`, Hunyuan3D shape-only + SDXL PBR
    * L4 (24 GB)      -> `--normalvram`, full Shape + Paint / TRELLIS.2 ready
    * A100 (40 GB+)   -> `--highvram`, full Shape + Paint / TRELLIS.2 ready
- Boots headless ComfyUI on `127.0.0.1:8188`, executes BellaSDK API workflow JSONs
  (`hunyuan3d_singleview_api.json`, `hunyuan3d_multiview_api.json`, `pbr_*.json`),
  and exports raw GLB/PNG outputs to Google Drive or a downloadable bundle.
"""

from __future__ import annotations

import argparse
import base64
import json
import os
import re
import shutil
import subprocess
import sys
import time
import urllib.parse
import urllib.request
import uuid
import zipfile
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

DEFAULT_CACHE_ROOT = Path(
    os.environ.get("BELLASDK_CACHE_ROOT", "/content/drive/MyDrive/BellaSDK_Cache")
)
DEFAULT_COMFY_DIR = Path(os.environ.get("COMFYUI_DIR", "/content/ComfyUI"))
REPO_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_WORKFLOW_DIR = REPO_ROOT / "tools" / "comfyui" / "workflows"

CUSTOM_NODES: Dict[str, str] = {
    "ComfyUI-Hunyuan3DWrapper": "https://github.com/kijai/ComfyUI-Hunyuan3DWrapper.git",
    "ComfyUI-seamless-tiling": "https://github.com/spinagon/ComfyUI-seamless-tiling.git",
}

OPTIONAL_CUSTOM_NODES: Dict[str, str] = {
    "ComfyUI-Hi3DGen": "https://github.com/Stable-X/Hi3DGen.git",
    "ComfyUI-IF_Trellis": "https://github.com/if-ai/ComfyUI-IF_Trellis.git",
}

MODEL_REGISTRY: Dict[str, Dict[str, str]] = {
    "hunyuan3d_singleview": {
        "repo_id": "Kijai/Hunyuan3D-2_safetensors",
        "filename": "hunyuan3d-dit-v2-0-fp16.safetensors",
        "subdir": "diffusion_models",
    },
    "hunyuan3d_multiview": {
        "repo_id": "Kijai/Hunyuan3D-2_safetensors",
        "filename": "hunyuan3d-dit-v2-mv-fp16.safetensors",
        "subdir": "diffusion_models",
    },
    "sdxl_base": {
        "repo_id": "stabilityai/stable-diffusion-xl-base-1.0",
        "filename": "sd_xl_base_1.0.safetensors",
        "subdir": "checkpoints",
    },
}


def detect_gpu_profile() -> Dict[str, Any]:
    """Auto-detect CUDA GPU name and VRAM (GB) and choose optimal ComfyUI tier."""
    name = "CPU"
    vram_gb = 0.0

    # Primary: nvidia-smi (zero heavy imports)
    try:
        out = subprocess.check_output(
            ["nvidia-smi", "--query-gpu=name,memory.total", "--format=csv,noheader,nounits"],
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=10,
        ).strip()
        if out:
            first_line = out.splitlines()[0]
            parts = [p.strip() for p in first_line.split(",")]
            if len(parts) >= 2:
                name = parts[0]
                vram_gb = round(float(parts[1]) / 1024.0, 2)
    except Exception:
        # Fallback: torch.cuda if available
        try:
            import torch  # type: ignore

            if torch.cuda.is_available():
                props = torch.cuda.get_device_properties(0)
                name = str(props.name)
                vram_gb = round(float(props.total_memory) / (1024.0**3), 2)
        except Exception:
            pass

    if vram_gb <= 0.0:
        return {
            "gpu_name": name,
            "vram_gb": 0.0,
            "tier": "cpu_fallback",
            "vram_mode": "cpu",
            "recommended_octree_res": 256,
            "supports_paint": False,
            "supports_trellis2": False,
            "capabilities": ["cpu_only"],
        }
    if vram_gb < 18.0:
        return {
            "gpu_name": name,
            "vram_gb": vram_gb,
            "tier": "t4_16gb",
            "vram_mode": "lowvram",
            "recommended_octree_res": 320,
            "supports_paint": False,
            "supports_trellis2": False,
            "capabilities": ["hunyuan3d_shape", "pbr_sdxl"],
        }
    if vram_gb < 34.0:
        return {
            "gpu_name": name,
            "vram_gb": vram_gb,
            "tier": "l4_24gb",
            "vram_mode": "normalvram",
            "recommended_octree_res": 384,
            "supports_paint": True,
            "supports_trellis2": True,
            "capabilities": ["hunyuan3d_shape", "hunyuan3d_paint", "pbr_sdxl", "trellis2"],
        }
    return {
        "gpu_name": name,
        "vram_gb": vram_gb,
        "tier": "a100_40gb_plus",
        "vram_mode": "highvram",
        "recommended_octree_res": 512,
        "supports_paint": True,
        "supports_trellis2": True,
        "capabilities": ["hunyuan3d_shape", "hunyuan3d_paint", "pbr_sdxl", "trellis2"],
    }


def ensure_drive_cache_dirs(cache_root: Path = DEFAULT_CACHE_ROOT) -> Dict[str, Path]:
    """Create persistent BellaSDK_Cache directory structure on Google Drive."""
    paths = {
        "root": cache_root,
        "models": cache_root / "models",
        "diffusion_models": cache_root / "models" / "diffusion_models",
        "checkpoints": cache_root / "models" / "checkpoints",
        "vae": cache_root / "models" / "vae",
        "u2net": cache_root / "u2net",
        "outputs": cache_root / "outputs",
        "workflows": cache_root / "workflows",
    }
    for p in paths.values():
        p.mkdir(parents=True, exist_ok=True)
    os.environ["U2NET_HOME"] = str(paths["u2net"])
    return paths


def _run_cmd(cmd: List[str], cwd: Optional[Path] = None) -> None:
    print(f"[ColabRunner] $ {' '.join(cmd)}")
    subprocess.run(cmd, cwd=str(cwd) if cwd else None, check=True)


def _patch_hunyuan_transformers5_compat(comfy_dir: Path) -> None:
    """Apply Dinov2 state-dict key shim for transformers 5.x in Hunyuan3DWrapper."""
    pipe_path = (
        comfy_dir / "custom_nodes" / "ComfyUI-Hunyuan3DWrapper" / "hy3dgen" / "shapegen" / "pipelines.py"
    )
    if not pipe_path.is_file():
        return
    src = pipe_path.read_text(encoding="utf-8")
    old_block = (
        "            for name, param in conditioner.named_parameters():\n"
        "                set_module_tensor_to_device("
        "conditioner, name, device=offload_device, dtype=dtype, value=new_sd['conditioner'][name])"
    )
    if old_block not in src:
        return
    new_block = (
        "            cond_sd = new_sd['conditioner']\n"
        "            for name, param in conditioner.named_parameters():\n"
        "                if name in cond_sd:\n"
        "                    val = cond_sd[name]\n"
        "                else:\n"
        "                    val = None\n"
        "                    for new_tok, old_tok in (\n"
        "                        ('.attention.q_proj.', '.attention.attention.query.'),\n"
        "                        ('.attention.k_proj.', '.attention.attention.key.'),\n"
        "                        ('.attention.v_proj.', '.attention.attention.value.'),\n"
        "                        ('.attention.o_proj.', '.attention.output.dense.'),\n"
        "                        ('.mlp.down_proj.', '.mlp.weights_out.'),\n"
        "                    ):\n"
        "                        if new_tok in name:\n"
        "                            cand = name.replace(new_tok, old_tok)\n"
        "                            if cand in cond_sd:\n"
        "                                val = cond_sd[cand]\n"
        "                                break\n"
        "                    if val is None and '.mlp.gate_proj.' in name:\n"
        "                        cand = name.replace('.mlp.gate_proj.', '.mlp.weights_in.')\n"
        "                        if cand in cond_sd:\n"
        "                            val = cond_sd[cand].chunk(2, dim=0)[0].contiguous()\n"
        "                    elif val is None and '.mlp.up_proj.' in name:\n"
        "                        cand = name.replace('.mlp.up_proj.', '.mlp.weights_in.')\n"
        "                        if cand in cond_sd:\n"
        "                            val = cond_sd[cand].chunk(2, dim=0)[1].contiguous()\n"
        "                    if val is None:\n"
        "                        raise KeyError(name)\n"
        "                set_module_tensor_to_device("
        "conditioner, name, device=offload_device, dtype=dtype, value=val)"
    )
    pipe_path.write_text(src.replace(old_block, new_block, 1), encoding="utf-8")
    print("[ColabRunner] Patched Hunyuan3DWrapper pipelines.py for transformers 5.x.")


def setup_comfyui(
    comfy_dir: Path = DEFAULT_COMFY_DIR,
    cache_root: Path = DEFAULT_CACHE_ROOT,
    install_deps: bool = True,
    extra_nodes: Optional[List[str]] = None,
) -> Path:
    """Install/update ComfyUI + BellaSDK custom nodes and symlink Drive model cache."""
    cache = ensure_drive_cache_dirs(cache_root)

    if not (comfy_dir / "main.py").is_file():
        _run_cmd(["git", "clone", "--depth", "1", "https://github.com/comfyanonymous/ComfyUI.git", str(comfy_dir)])

    if install_deps:
        _run_cmd([sys.executable, "-m", "pip", "install", "-q", "-r", str(comfy_dir / "requirements.txt")])
        _run_cmd([sys.executable, "-m", "pip", "install", "-q", "huggingface_hub", "rembg", "onnxruntime-gpu", "trimesh", "pygltflib"])

    nodes_to_install: Dict[str, str] = dict(CUSTOM_NODES)
    if extra_nodes:
        requested = {n.strip().lower() for n in extra_nodes if n.strip()}
        if "all" in requested or "hi3dgen" in requested:
            nodes_to_install["ComfyUI-Hi3DGen"] = OPTIONAL_CUSTOM_NODES["ComfyUI-Hi3DGen"]
        if "all" in requested or "trellis2" in requested or "trellis" in requested:
            nodes_to_install["ComfyUI-IF_Trellis"] = OPTIONAL_CUSTOM_NODES["ComfyUI-IF_Trellis"]

    nodes_dir = comfy_dir / "custom_nodes"
    nodes_dir.mkdir(parents=True, exist_ok=True)
    for node_name, repo_url in nodes_to_install.items():
        node_path = nodes_dir / node_name
        if not node_path.is_dir():
            _run_cmd(["git", "clone", "--depth", "1", repo_url, str(node_path)])
        req_file = node_path / "requirements.txt"
        if install_deps and req_file.is_file():
            _run_cmd([sys.executable, "-m", "pip", "install", "-q", "-r", str(req_file)])

    # Symlink ComfyUI/models subdirectories into persistent Google Drive cache
    comfy_models = comfy_dir / "models"
    comfy_models.mkdir(parents=True, exist_ok=True)
    for sub in ("diffusion_models", "checkpoints", "vae"):
        local_sub = comfy_models / sub
        drive_sub = cache[sub]
        if local_sub.is_symlink():
            if local_sub.resolve() == drive_sub.resolve():
                continue
            local_sub.unlink()
        elif local_sub.is_dir():
            # Preserve any existing local files before replacing with symlink
            for item in local_sub.iterdir():
                dst = drive_sub / item.name
                if not dst.exists():
                    shutil.move(str(item), str(dst))
            shutil.rmtree(local_sub)
        local_sub.symlink_to(drive_sub)
        print(f"[ColabRunner] Linked {local_sub} -> {drive_sub}")

    _patch_hunyuan_transformers5_compat(comfy_dir)
    return comfy_dir


def ensure_models(
    cache_root: Path = DEFAULT_CACHE_ROOT,
    include_singleview: bool = True,
    include_multiview: bool = True,
    include_pbr: bool = True,
) -> Dict[str, Path]:
    """Download missing Hunyuan3D-2 / SDXL checkpoints into persistent Drive cache."""
    cache = ensure_drive_cache_dirs(cache_root)
    wanted: List[str] = []
    if include_singleview:
        wanted.append("hunyuan3d_singleview")
    if include_multiview:
        wanted.append("hunyuan3d_multiview")
    if include_pbr:
        wanted.append("sdxl_base")

    resolved: Dict[str, Path] = {}
    for key in wanted:
        spec = MODEL_REGISTRY[key]
        target_dir = cache[spec["subdir"]]
        target_file = target_dir / spec["filename"]
        if target_file.is_file() and target_file.stat().st_size > 10_000_000:
            print(f"[ColabRunner] Cache HIT: {target_file}")
            resolved[key] = target_file
            continue

        print(f"[ColabRunner] Cache MISS: downloading {spec['repo_id']}/{spec['filename']}...")
        try:
            from huggingface_hub import hf_hub_download  # type: ignore

            downloaded = hf_hub_download(
                repo_id=spec["repo_id"],
                filename=spec["filename"],
                local_dir=str(target_dir),
            )
            resolved[key] = Path(downloaded)
        except ImportError:
            url = f"https://huggingface.co/{spec['repo_id']}/resolve/main/{spec['filename']}"
            _run_cmd(["curl", "-L", "-o", str(target_file), url])
            resolved[key] = target_file
        print(f"[ColabRunner] Cached: {resolved[key]}")

    return resolved


def _http_json(url: str, data: Optional[bytes] = None, content_type: Optional[str] = None) -> Any:
    headers: Dict[str, str] = {"User-Agent": "BellaSDK-ColabRunner/1.0"}
    if content_type:
        headers["Content-Type"] = content_type
    req = urllib.request.Request(url, data=data, headers=headers)
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.loads(resp.read().decode("utf-8"))


def server_ready(base_url: str = "http://127.0.0.1:8188") -> bool:
    try:
        _http_json(f"{base_url.rstrip('/')}/system_stats")
        return True
    except Exception:
        return False


def start_comfy_server(
    comfy_dir: Path = DEFAULT_COMFY_DIR,
    host: str = "127.0.0.1",
    port: int = 8188,
    vram_mode: Optional[str] = None,
    timeout_s: float = 120.0,
) -> Optional[subprocess.Popen[bytes]]:
    """Boot headless ComfyUI on Colab localhost using auto-detected VRAM flags."""
    base_url = f"http://{host}:{port}"
    if server_ready(base_url):
        print(f"[ColabRunner] ComfyUI already running at {base_url}")
        return None

    profile = detect_gpu_profile()
    mode = vram_mode or str(profile["vram_mode"])
    flag = "--cpu" if mode == "cpu" else f"--{mode}"

    cmd = [
        sys.executable,
        str(comfy_dir / "main.py"),
        flag,
        "--listen",
        host,
        "--port",
        str(port),
    ]
    print(f"[ColabRunner] Booting ComfyUI ({profile['gpu_name']} {profile['vram_gb']}GB -> {flag}) on {base_url}...")
    proc = subprocess.Popen(cmd, cwd=str(comfy_dir), stdout=subprocess.PIPE, stderr=subprocess.STDOUT)

    deadline = time.time() + timeout_s
    while time.time() < deadline:
        if proc.poll() is not None:
            out = proc.stdout.read().decode("utf-8", errors="replace") if proc.stdout else ""
            raise RuntimeError(f"ComfyUI exited early (code={proc.returncode}):\n{out[-1500:]}")
        if server_ready(base_url):
            print(f"[ColabRunner] ComfyUI ready at {base_url}")
            return proc
        time.sleep(1.5)

    proc.terminate()
    raise RuntimeError(f"Timed out waiting for ComfyUI server on {base_url}")


def stop_comfy_server(proc: Optional[subprocess.Popen[bytes]]) -> None:
    if proc is None:
        return
    proc.terminate()
    try:
        proc.wait(timeout=10)
    except subprocess.TimeoutExpired:
        proc.kill()


def _strip_bg(src: Path, dst: Path) -> Path:
    try:
        from PIL import Image  # type: ignore
        from rembg import remove  # type: ignore

        img = Image.open(src).convert("RGBA")
        remove(img).save(dst, format="PNG")
        return dst
    except Exception as exc:
        print(f"[ColabRunner] rembg skipped ({exc}); using raw image.")
        shutil.copy2(src, dst)
        return dst


def upload_image(base_url: str, image_path: Path) -> str:
    boundary = f"----BellaSDKColab{uuid.uuid4().hex}"
    body = bytearray()
    body.extend(f"--{boundary}\r\n".encode())
    body.extend(
        f'Content-Disposition: form-data; name="image"; filename="{image_path.name}"\r\n'.encode()
    )
    body.extend(b"Content-Type: image/png\r\n\r\n")
    body.extend(image_path.read_bytes())
    body.extend(b"\r\n")
    body.extend(f"--{boundary}\r\n".encode())
    body.extend(b'Content-Disposition: form-data; name="overwrite"\r\n\r\ntrue\r\n')
    body.extend(f"--{boundary}--\r\n".encode())

    resp = _http_json(
        f"{base_url.rstrip('/')}/upload/image",
        data=bytes(body),
        content_type=f"multipart/form-data; boundary={boundary}",
    )
    return str(resp["name"])


def queue_and_wait(base_url: str, workflow: Dict[str, Any], timeout_s: float = 900.0) -> Dict[str, Any]:
    client_id = uuid.uuid4().hex
    payload = json.dumps({"prompt": workflow, "client_id": client_id}).encode("utf-8")
    resp = _http_json(f"{base_url.rstrip('/')}/prompt", data=payload, content_type="application/json")
    prompt_id = str(resp["prompt_id"])
    print(f"[ColabRunner] Queued prompt_id={prompt_id}")

    deadline = time.time() + timeout_s
    while time.time() < deadline:
        hist = _http_json(f"{base_url.rstrip('/')}/history/{prompt_id}")
        if prompt_id in hist:
            entry = hist[prompt_id]
            status = entry.get("status", {})
            if status.get("status_str") == "error":
                raise RuntimeError(f"ComfyUI execution failed: {json.dumps(status)[:1200]}")
            if status.get("completed"):
                return entry
        time.sleep(2.0)
    raise RuntimeError(f"Timed out waiting for ComfyUI prompt {prompt_id}")


def _download_view_file(base_url: str, filename: str, subfolder: str, file_type: str, dest: Path) -> Path:
    qs = urllib.parse.urlencode({"filename": filename, "subfolder": subfolder, "type": file_type})
    url = f"{base_url.rstrip('/')}/view?{qs}"
    req = urllib.request.Request(url, headers={"User-Agent": "BellaSDK-ColabRunner/1.0"})
    dest.parent.mkdir(parents=True, exist_ok=True)
    with urllib.request.urlopen(req, timeout=180) as resp:
        dest.write_bytes(resp.read())
    return dest


def _collect_outputs(
    base_url: str,
    history_entry: Dict[str, Any],
    dest_dir: Path,
    comfy_dir: Path = DEFAULT_COMFY_DIR,
) -> List[Path]:
    """Collect GLB and PNG outputs from ComfyUI history via local path or HTTP /view."""
    dest_dir.mkdir(parents=True, exist_ok=True)
    collected: List[Path] = []
    outputs = history_entry.get("outputs", {})

    for node_out in outputs.values():
        if not isinstance(node_out, dict):
            continue
        # Standard ComfyUI file/image entries
        for list_key in ("images", "3d", "meshes", "files"):
            entries = node_out.get(list_key)
            if isinstance(entries, list):
                for item in entries:
                    if isinstance(item, dict) and item.get("filename"):
                        fname = str(item["filename"])
                        sub = str(item.get("subfolder", ""))
                        ftype = str(item.get("type", "output"))
                        out_path = dest_dir / Path(fname).name
                        _download_view_file(base_url, fname, sub, ftype, out_path)
                        collected.append(out_path)
        # Hy3DExportMesh string path entries
        for key in ("glb_path", "text", "string"):
            vals = node_out.get(key)
            if isinstance(vals, list) and vals:
                raw_str = str(vals[0]).replace("\\", "/").strip()
                if not raw_str:
                    continue
                cand = Path(raw_str)
                local_alt = comfy_dir / "output" / raw_str.lstrip("/")
                if cand.is_file():
                    out_path = dest_dir / cand.name
                    shutil.copy2(cand, out_path)
                    collected.append(out_path)
                elif local_alt.is_file():
                    out_path = dest_dir / local_alt.name
                    shutil.copy2(local_alt, out_path)
                    collected.append(out_path)
                else:
                    rel = raw_str.split("/output/", 1)[1] if "/output/" in raw_str else raw_str.lstrip("/")
                    parts = rel.rsplit("/", 1)
                    fname, sub = (parts[1], parts[0]) if len(parts) == 2 else (parts[0], "")
                    out_path = dest_dir / fname
                    _download_view_file(base_url, fname, sub, "output", out_path)
                    collected.append(out_path)

    return collected


def export_sync_bundle(slug: str, files: List[Path], out_json: Path, generator: str = "Hunyuan3D-2") -> Path:
    """Write a base64 JSON bundle compatible with `tools/scripts/colab_asset_sync.py`."""
    payload: Dict[str, Any] = {
        "prop_slug": slug,
        "generator": generator,
        "files": {},
    }
    for path in files:
        if path.is_file():
            payload["files"][path.name] = base64.b64encode(path.read_bytes()).decode("ascii")
    out_json.parent.mkdir(parents=True, exist_ok=True)
    out_json.write_text(json.dumps(payload, indent=2), encoding="utf-8")
    print(f"[ColabRunner] Exported colab_asset_sync bundle: {out_json}")
    return out_json


def export_zip_bundle(files: List[Path], out_zip: Path) -> Path:
    out_zip.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(out_zip, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for path in files:
            if path.is_file():
                zf.write(path, arcname=path.name)
    print(f"[ColabRunner] Exported ZIP archive: {out_zip}")
    return out_zip


def run_hunyuan3d_job(
    front: Path,
    slug: str,
    workflow_dir: Path = DEFAULT_WORKFLOW_DIR,
    workflow_file: Optional[str] = None,
    output_root: Optional[Path] = None,
    left: Optional[Path] = None,
    back: Optional[Path] = None,
    steps: int = 30,
    octree_res: Optional[int] = None,
    tri_budget: int = 45000,
    seed: int = 42,
    skip_rembg: bool = False,
    base_url: str = "http://127.0.0.1:8188",
    comfy_dir: Path = DEFAULT_COMFY_DIR,
    make_bundle: bool = True,
) -> Dict[str, Any]:
    """Execute Hunyuan3D-2 single-view, head-portrait, or multi-view workflow on Colab ComfyUI."""
    profile = detect_gpu_profile()
    res = octree_res or int(profile["recommended_octree_res"])
    multiview = left is not None or back is not None
    if workflow_file:
        wf_cand = Path(workflow_file)
        wf_path = wf_cand if wf_cand.is_file() else (workflow_dir / workflow_file)
    else:
        wf_name = "hunyuan3d_multiview_api.json" if multiview else "hunyuan3d_singleview_api.json"
        wf_path = workflow_dir / wf_name
    workflow: Dict[str, Any] = json.loads(wf_path.read_text(encoding="utf-8"))

    tmp_dir = Path("/tmp") / f"colab3d_{slug}_{uuid.uuid4().hex[:6]}"
    tmp_dir.mkdir(parents=True, exist_ok=True)
    dest_dir = (output_root or (DEFAULT_CACHE_ROOT / "outputs")) / slug
    dest_dir.mkdir(parents=True, exist_ok=True)

    try:
        def _prep(src: Path, tag: str) -> str:
            cut = tmp_dir / f"{tag}.png"
            if skip_rembg:
                shutil.copy2(src, cut)
            else:
                _strip_bg(src, cut)
            return upload_image(base_url, cut)

        workflow["2"]["inputs"]["image"] = _prep(front, "front")
        if multiview:
            if left and left.is_file():
                workflow["3"]["inputs"]["image"] = _prep(left, "left")
            else:
                workflow.pop("3", None)
                workflow["5"]["inputs"].pop("left", None)
            if back and back.is_file():
                workflow["4"]["inputs"]["image"] = _prep(back, "back")
            else:
                workflow.pop("4", None)
                workflow["5"]["inputs"].pop("back", None)

        workflow["5"]["inputs"]["steps"] = steps
        workflow["5"]["inputs"]["seed"] = seed
        workflow["6"]["inputs"]["octree_resolution"] = res
        workflow["7"]["inputs"]["max_facenum"] = max(tri_budget, 20000)
        workflow["8"]["inputs"]["filename_prefix"] = f"3D/{slug}"

        hist = queue_and_wait(base_url, workflow)
        outputs = _collect_outputs(base_url, hist, dest_dir, comfy_dir=comfy_dir)

        result: Dict[str, Any] = {
            "slug": slug,
            "gpu_tier": profile["tier"],
            "outputs": [str(p) for p in outputs],
            "output_dir": str(dest_dir),
        }
        if make_bundle and outputs:
            result["sync_bundle"] = str(
                export_sync_bundle(slug, outputs, dest_dir / f"{slug}_bundle.json")
            )
            result["zip_bundle"] = str(export_zip_bundle(outputs, dest_dir / f"{slug}_outputs.zip"))
        return result
    finally:
        shutil.rmtree(tmp_dir, ignore_errors=True)


def run_pbr_job(
    workflow_path: Path,
    slug: str,
    prompt: Optional[str] = None,
    checkpoint: str = "sd_xl_base_1.0.safetensors",
    steps: int = 28,
    cfg: float = 4.5,
    seed: int = 42,
    output_root: Optional[Path] = None,
    base_url: str = "http://127.0.0.1:8188",
    comfy_dir: Path = DEFAULT_COMFY_DIR,
) -> Dict[str, Any]:
    """Execute a BellaSDK PBR workflow JSON (`pbr_*.json`) on Colab ComfyUI."""
    workflow: Dict[str, Any] = json.loads(workflow_path.read_text(encoding="utf-8"))
    if "1" in workflow and "ckpt_name" in workflow["1"].get("inputs", {}):
        workflow["1"]["inputs"]["ckpt_name"] = checkpoint
    if prompt and "2" in workflow and "text" in workflow["2"].get("inputs", {}):
        workflow["2"]["inputs"]["text"] = prompt
    if "5" in workflow:
        workflow["5"]["inputs"]["steps"] = steps
        workflow["5"]["inputs"]["cfg"] = cfg
        workflow["5"]["inputs"]["seed"] = seed
    if "11" in workflow and "filename_prefix" in workflow["11"].get("inputs", {}):
        workflow["11"]["inputs"]["filename_prefix"] = f"bellasdk_{slug}"

    dest_dir = (output_root or (DEFAULT_CACHE_ROOT / "outputs")) / f"pbr_{slug}"
    hist = queue_and_wait(base_url, workflow)
    outputs = _collect_outputs(base_url, hist, dest_dir, comfy_dir=comfy_dir)
    return {
        "slug": slug,
        "outputs": [str(p) for p in outputs],
        "output_dir": str(dest_dir),
    }


def start_cloudflared_tunnel(port: int = 8188, timeout_s: float = 45.0) -> Tuple[subprocess.Popen[bytes], str]:
    """Download cloudflared if missing and open a public HTTPS tunnel to local ComfyUI."""
    cf_bin = shutil.which("cloudflared")
    if not cf_bin:
        local_cf = Path("/usr/local/bin/cloudflared")
        if not local_cf.is_file():
            local_cf = Path("/tmp/cloudflared")
            if not local_cf.is_file():
                _run_cmd([
                    "curl",
                    "-L",
                    "-o",
                    str(local_cf),
                    "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64",
                ])
                local_cf.chmod(0o755)
        cf_bin = str(local_cf)

    proc = subprocess.Popen(
        [cf_bin, "tunnel", "--url", f"http://127.0.0.1:{port}", "--no-autoupdate"],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
    )
    pattern = re.compile(r"https://[a-zA-Z0-9-]+\.trycloudflare\.com")
    deadline = time.time() + timeout_s
    while time.time() < deadline:
        if proc.poll() is not None:
            raise RuntimeError("cloudflared exited unexpectedly.")
        line = proc.stdout.readline().decode("utf-8", errors="replace") if proc.stdout else ""
        match = pattern.search(line)
        if match:
            url = match.group(0)
            print(f"[ColabRunner] Public ComfyUI Tunnel: {url}")
            print(
                f"[ColabRunner] Local CLI: ./.venv/bin/python tools/scripts/comfy_3d_gen.py "
                f"--url {url} --front <front.png> --slug <slug>"
            )
            return proc, url
    proc.terminate()
    raise RuntimeError("Timed out waiting for cloudflared tunnel URL.")


def main() -> int:
    parser = argparse.ArgumentParser(description="BellaSDK Google Colab ComfyUI 3D/PBR Runner")
    sub = parser.add_subparsers(dest="command", required=True)

    sub.add_parser("info", help="Print detected GPU VRAM tier and cache paths")

    setup_p = sub.add_parser("setup", help="Install ComfyUI + custom nodes + Drive model cache")
    setup_p.add_argument("--cache-root", type=Path, default=DEFAULT_CACHE_ROOT)
    setup_p.add_argument("--comfy-dir", type=Path, default=DEFAULT_COMFY_DIR)
    setup_p.add_argument("--skip-deps", action="store_true")
    setup_p.add_argument("--skip-models", action="store_true")
    setup_p.add_argument("--no-pbr", action="store_true")
    setup_p.add_argument(
        "--extra-nodes",
        nargs="*",
        default=[],
        help="Optional extra 3D nodes to install: hi3dgen, trellis2, all",
    )

    serve_p = sub.add_parser("serve", help="Boot headless ComfyUI and optional cloudflared tunnel")
    serve_p.add_argument("--comfy-dir", type=Path, default=DEFAULT_COMFY_DIR)
    serve_p.add_argument("--port", type=int, default=8188)
    serve_p.add_argument("--vram-mode", type=str, default=None)
    serve_p.add_argument("--tunnel", action="store_true", help="Expose via cloudflared HTTPS URL")

    run3d_p = sub.add_parser("run-3d", help="Run Hunyuan3D-2 workflow and export GLB to Drive")
    run3d_p.add_argument("--front", type=Path, required=True)
    run3d_p.add_argument("--left", type=Path, default=None)
    run3d_p.add_argument("--back", type=Path, default=None)
    run3d_p.add_argument("--slug", type=str, required=True)
    run3d_p.add_argument("--workflow", type=str, default=None, help="Optional workflow JSON filename/path")
    run3d_p.add_argument("--workflow-dir", type=Path, default=DEFAULT_WORKFLOW_DIR)
    run3d_p.add_argument("--output-root", type=Path, default=DEFAULT_CACHE_ROOT / "outputs")
    run3d_p.add_argument("--steps", type=int, default=30)
    run3d_p.add_argument("--octree-res", type=int, default=None)
    run3d_p.add_argument("--tri-budget", type=int, default=45000)
    run3d_p.add_argument("--seed", type=int, default=42)
    run3d_p.add_argument("--skip-rembg", action="store_true")
    run3d_p.add_argument("--url", type=str, default="http://127.0.0.1:8188")

    runpbr_p = sub.add_parser("run-pbr", help="Run BellaSDK PBR workflow JSON and export PNG")
    runpbr_p.add_argument("--workflow", type=Path, required=True)
    runpbr_p.add_argument("--slug", type=str, required=True)
    runpbr_p.add_argument("--prompt", type=str, default=None)
    runpbr_p.add_argument("--checkpoint", type=str, default="sd_xl_base_1.0.safetensors")
    runpbr_p.add_argument("--steps", type=int, default=28)
    runpbr_p.add_argument("--cfg", type=float, default=4.5)
    runpbr_p.add_argument("--seed", type=int, default=42)
    runpbr_p.add_argument("--output-root", type=Path, default=DEFAULT_CACHE_ROOT / "outputs")
    runpbr_p.add_argument("--url", type=str, default="http://127.0.0.1:8188")

    args = parser.parse_args()

    if args.command == "info":
        info = {
            "gpu": detect_gpu_profile(),
            "cache_root": str(DEFAULT_CACHE_ROOT),
            "comfy_dir": str(DEFAULT_COMFY_DIR),
        }
        print(json.dumps(info, indent=2))
        return 0

    if args.command == "setup":
        setup_comfyui(
            comfy_dir=args.comfy_dir,
            cache_root=args.cache_root,
            install_deps=not args.skip_deps,
            extra_nodes=args.extra_nodes,
        )
        if not args.skip_models:
            ensure_models(cache_root=args.cache_root, include_pbr=not args.no_pbr)
        return 0

    if args.command == "serve":
        comfy_proc = start_comfy_server(
            comfy_dir=args.comfy_dir, port=args.port, vram_mode=args.vram_mode
        )
        cf_proc: Optional[subprocess.Popen[bytes]] = None
        try:
            if args.tunnel:
                cf_proc, _ = start_cloudflared_tunnel(port=args.port)
            print("[ColabRunner] Serving. Press Ctrl+C to stop.")
            while True:
                time.sleep(5.0)
        except KeyboardInterrupt:
            pass
        finally:
            if cf_proc is not None:
                cf_proc.terminate()
            stop_comfy_server(comfy_proc)
        return 0

    if args.command == "run-3d":
        res = run_hunyuan3d_job(
            front=args.front,
            left=args.left,
            back=args.back,
            slug=args.slug,
            workflow_dir=args.workflow_dir,
            workflow_file=args.workflow,
            output_root=args.output_root,
            steps=args.steps,
            octree_res=args.octree_res,
            tri_budget=args.tri_budget,
            seed=args.seed,
            skip_rembg=args.skip_rembg,
            base_url=args.url,
        )
        print(json.dumps(res, indent=2))
        return 0

    if args.command == "run-pbr":
        res = run_pbr_job(
            workflow_path=args.workflow,
            slug=args.slug,
            prompt=args.prompt,
            checkpoint=args.checkpoint,
            steps=args.steps,
            cfg=args.cfg,
            seed=args.seed,
            output_root=args.output_root,
            base_url=args.url,
        )
        print(json.dumps(res, indent=2))
        return 0

    return 1


if __name__ == "__main__":
    sys.exit(main())
