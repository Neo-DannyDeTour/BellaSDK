#!/usr/bin/env python3
"""Headless ComfyUI soft-metal PBR texture generator for BellaSDK (/pbr).

Runs `tools/comfyui/workflows/pbr_soft_metal_api.json` against local ComfyUI
(`~/Documents/ComfyUI`), then runs BellaSDK's `process_pbr.py` pipeline to
seam-blend, delight, derive subtle normal/roughness/AO maps, pack ORM, and emit
a Godot 4 ORMMaterial3D `.tres` with low normal relief (`0.15–0.25`) so metal
surfaces stay smooth and easy on the eye.
"""

from __future__ import annotations

import argparse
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
from pathlib import Path
from typing import Any, Dict, Optional

REPO_ROOT = Path(__file__).resolve().parents[2]
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from tools.blender.common.paths import get_process_pbr_path  # noqa: E402

COMFY_DIR = Path(os.environ.get("COMFYUI_DIR", str(Path.home() / "Documents" / "ComfyUI")))
COMFY_PYTHON = COMFY_DIR / "venv" / "bin" / "python"
WORKFLOW_PATH = REPO_ROOT / "tools" / "comfyui" / "workflows" / "pbr_soft_metal_api.json"
PROCESS_PBR = get_process_pbr_path()


def _http_json(url: str, data: Optional[bytes] = None, content_type: Optional[str] = None) -> Any:
    headers: Dict[str, str] = {}
    if content_type:
        headers["Content-Type"] = content_type
    req = urllib.request.Request(url, data=data, headers=headers)
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.loads(resp.read().decode("utf-8"))


def _server_ready(base_url: str) -> bool:
    try:
        _http_json(f"{base_url}/system_stats")
        return True
    except Exception:
        return False


def _ensure_comfy_server(host: str, port: int, vram_mode: str) -> Optional[subprocess.Popen[bytes]]:
    base_url = f"http://{host}:{port}"
    if _server_ready(base_url):
        print(f"[ComfyPBR] Connected to running ComfyUI at {base_url}")
        return None
    if not COMFY_PYTHON.is_file():
        raise RuntimeError(f"ComfyUI venv python not found: {COMFY_PYTHON}")

    cmd = [
        str(COMFY_PYTHON),
        str(COMFY_DIR / "main.py"),
        f"--{vram_mode}",
        "--listen",
        host,
        "--port",
        str(port),
    ]
    print(f"[ComfyPBR] Booting local ComfyUI ({vram_mode}) on {base_url}...")
    proc = subprocess.Popen(cmd, cwd=str(COMFY_DIR), stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    deadline = time.time() + 90.0
    while time.time() < deadline:
        if proc.poll() is not None:
            out = proc.stdout.read().decode("utf-8", errors="replace") if proc.stdout else ""
            raise RuntimeError(f"ComfyUI exited early (code={proc.returncode}):\n{out[-1500:]}")
        if _server_ready(base_url):
            print("[ComfyPBR] ComfyUI ready.")
            return proc
        time.sleep(1.5)
    proc.terminate()
    raise RuntimeError("Timed out waiting for ComfyUI server to boot.")


def _find_checkpoint(requested: Optional[str]) -> str:
    ckpt_dir = COMFY_DIR / "models" / "checkpoints"
    available = sorted(
        p.name for p in ckpt_dir.glob("*") if p.suffix in {".safetensors", ".ckpt"} and p.stat().st_size > 1_000_000
    )
    if requested:
        if requested in available:
            return requested
        raise RuntimeError(
            f"Requested checkpoint '{requested}' not found in {ckpt_dir}. Available: {available}"
        )
    if not available:
        raise RuntimeError(
            f"No 2D SDXL/SD checkpoint found in {ckpt_dir}.\n"
            "Drop an SDXL checkpoint (e.g. sd_xl_base_1.0.safetensors or juggernautXL.safetensors) "
            f"into {ckpt_dir} and re-run."
        )
    return available[0]


def _queue_and_download(base_url: str, workflow: Dict[str, Any], out_png: Path, timeout_s: float) -> Path:
    client_id = uuid.uuid4().hex
    payload = json.dumps({"prompt": workflow, "client_id": client_id}).encode("utf-8")
    res = _http_json(f"{base_url}/prompt", data=payload, content_type="application/json")
    prompt_id = str(res["prompt_id"])
    print(f"[ComfyPBR] Queued prompt_id={prompt_id}")

    deadline = time.time() + timeout_s
    while time.time() < deadline:
        hist = _http_json(f"{base_url}/history/{prompt_id}")
        if prompt_id in hist:
            entry = hist[prompt_id]
            status = entry.get("status", {})
            if status.get("status_str") == "error":
                raise RuntimeError(f"ComfyUI workflow error: {json.dumps(status, indent=2)}")
            outputs = entry.get("outputs", {})
            for node_out in outputs.values():
                images = node_out.get("images", [])
                if images:
                    img_info = images[0]
                    qs = urllib.parse.urlencode(
                        {
                            "filename": img_info["filename"],
                            "subfolder": img_info.get("subfolder", ""),
                            "type": img_info.get("type", "output"),
                        }
                    )
                    out_png.parent.mkdir(parents=True, exist_ok=True)
                    with urllib.request.urlopen(f"{base_url}/view?{qs}", timeout=60) as resp:
                        out_png.write_bytes(resp.read())
                    return out_png
        time.sleep(1.5)
    raise RuntimeError(f"Timed out waiting for ComfyUI prompt {prompt_id}")


def _patch_normal_scale(tres_path: Path, normal_scale: float) -> None:
    text = tres_path.read_text(encoding="utf-8")
    if "normal_scale =" in text:
        text = re.sub(r"normal_scale\s*=\s*[0-9.]+", f"normal_scale = {normal_scale:.2f}", text)
    else:
        text = text.replace("normal_enabled = true", f"normal_enabled = true\nnormal_scale = {normal_scale:.2f}")
    tres_path.write_text(text, encoding="utf-8")


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate smooth eye-friendly PBR metal via ComfyUI + process_pbr.py")
    parser.add_argument("--slug", required=True, help="Material slug under assets/materials/<slug>/")
    parser.add_argument("--workflow", default=str(WORKFLOW_PATH), help="ComfyUI API workflow JSON path")
    parser.add_argument("--preset", default="metal", choices=["stone", "plaster", "wood", "metal", "fabric", "wet"], help="process_pbr.py preset")
    parser.add_argument("--no-blend-seams", action="store_true", help="Skip blend-seams fallback (use for structured planks/bricks)")
    parser.add_argument("--prompt", default=None, help="Override positive surface description")
    parser.add_argument("--checkpoint", default=None, help="Checkpoint filename inside ComfyUI/models/checkpoints/")
    parser.add_argument("--seed", type=int, default=42, help="KSampler seed")
    parser.add_argument("--cfg", type=float, default=4.0, help="CFG scale (lower = calmer metal, default 4.0)")
    parser.add_argument("--steps", type=int, default=28, help="Sampling steps")
    parser.add_argument("--normal-strength", type=float, default=0.60, help="Derived normal gradient strength")
    parser.add_argument("--normal-scale", type=float, default=0.18, help="Godot ORMMaterial3D normal_scale (0.15-0.25)")
    parser.add_argument("--base-roughness", type=float, default=0.44, help="Satin base roughness (0.38-0.55)")
    parser.add_argument("--metallic", type=float, default=0.90, help="Scalar metallic factor for ORM B-channel")
    parser.add_argument("--triplanar", action="store_true", help="Enable uv1_triplanar in output .tres")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8188)
    parser.add_argument("--vram-mode", default="lowvram", choices=["lowvram", "normalvram", "novram"])
    parser.add_argument("--timeout", type=float, default=300.0)
    args = parser.parse_args()

    ckpt_name = _find_checkpoint(args.checkpoint)
    workflow = json.loads(Path(args.workflow).read_text(encoding="utf-8"))
    workflow["1"]["inputs"]["ckpt_name"] = ckpt_name
    if args.prompt:
        workflow["2"]["inputs"]["text"] = args.prompt
    workflow["5"]["inputs"]["seed"] = args.seed
    workflow["5"]["inputs"]["cfg"] = args.cfg
    workflow["5"]["inputs"]["steps"] = args.steps
    workflow["11"]["inputs"]["filename_prefix"] = f"bellasdk_{args.slug}"

    mat_dir = REPO_ROOT / "assets" / "materials" / args.slug
    tex_dir = mat_dir / "textures"
    raw_albedo = tex_dir / f"{args.slug}_albedo_raw.png"
    albedo = tex_dir / f"{args.slug}_albedo.png"

    proc = _ensure_comfy_server(args.host, args.port, args.vram_mode)
    try:
        _queue_and_download(f"http://{args.host}:{args.port}", workflow, raw_albedo, args.timeout)
    finally:
        if proc is not None:
            proc.terminate()
            proc.wait(timeout=15)

    # Seam check + optional organic blend
    seam_res = subprocess.run(
        [sys.executable, str(PROCESS_PBR), "check-seams", str(raw_albedo)],
        cwd=str(REPO_ROOT),
        check=False,
    )
    if seam_res.returncode != 0 and not args.no_blend_seams:
        subprocess.run(
            [sys.executable, str(PROCESS_PBR), "blend-seams", str(raw_albedo), "-o", str(albedo), "--radius", "36"],
            cwd=str(REPO_ROOT),
            check=True,
        )
    else:
        shutil.copy2(raw_albedo, albedo)

    # Delight + derive companion maps
    subprocess.run(
        [
            sys.executable,
            str(PROCESS_PBR),
            "derive-maps",
            str(albedo),
            "--out-dir",
            str(tex_dir),
            "--slug",
            args.slug,
            "--preset",
            args.preset,
            "--delight",
            "--normal-strength",
            str(args.normal_strength),
            "--base-roughness",
            str(args.base_roughness),
        ],
        cwd=str(REPO_ROOT),
        check=True,
    )

    orm_path = tex_dir / f"{args.slug}_orm.png"
    subprocess.run(
        [
            sys.executable,
            str(PROCESS_PBR),
            "pack-orm",
            "--ao",
            str(tex_dir / f"{args.slug}_ao.png"),
            "--roughness",
            str(tex_dir / f"{args.slug}_roughness.png"),
            "--metallic",
            str(args.metallic),
            "--output",
            str(orm_path),
        ],
        cwd=str(REPO_ROOT),
        check=True,
    )

    tres_path = mat_dir / f"{args.slug}.tres"
    cmd = [
        sys.executable,
        str(PROCESS_PBR),
        "build-tres",
        "--name",
        args.slug,
        "--albedo",
        str(albedo),
        "--normal",
        str(tex_dir / f"{args.slug}_normal.png"),
        "--orm",
        str(orm_path),
        "--output",
        str(tres_path),
    ]
    if args.triplanar:
        cmd.append("--triplanar")
    subprocess.run(cmd, cwd=str(REPO_ROOT), check=True)
    _patch_normal_scale(tres_path, args.normal_scale)
    print(f"[ComfyPBR] Complete -> {tres_path} (normal_scale={args.normal_scale:.2f})")


if __name__ == "__main__":
    main()
