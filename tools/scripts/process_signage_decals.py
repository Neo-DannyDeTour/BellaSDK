#!/usr/bin/env python3
"""Extract transparent RGBA decals from chroma-keyed signage renders and build QA sheet."""

from __future__ import annotations

import argparse
import os
import tempfile
from collections import deque
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

REPO_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_INPUT_DIR = Path(
    os.environ.get("BELLASDK_SIGNAGE_RAW_DIR", "").strip()
    or (REPO_ROOT / "assets" / "decals" / "signage" / "raw")
)
OUT_DIR = REPO_ROOT / "assets" / "decals" / "signage"
DEFAULT_QA_SHEET_PATH = Path(tempfile.gettempdir()) / "bella_qa_signage_sheet.png"
FONT_PATH = Path("/usr/share/fonts/truetype/noto/NotoSans-CondensedExtraBold.ttf")

MAX_CONTENT_DIM = 976
PAD_PX = 24  # 976 + 2 * 24 = 1024 max dimension, >= 16px transparent margin guaranteed

# (output_name, raw_glob_prefix, mode, key_type)
DECALS: list[tuple[str, str, str, str]] = [
    ("chevron_arrows_right", "chevron_arrows_right_", "stencil", "green"),
    ("exit_sign", "exit_sign_", "plate", "magenta"),
    ("red_star_old", "red_star_old_", "stencil", "green"),
    ("warning_flammable_ru", "warning_flammable_ru_", "plate", "green"),
    ("warning_generic", "warning_generic_", "plate", "green"),
    ("warning_authorized_only", "warning_authorized_only_", "plate", "green"),
    ("valve_tutorial_stencil", "valve_tutorial_stencil_", "stencil", "green"),
    ("no_smoking_ru", "no_smoking_ru_margin_", "plate", "green"),
    ("warning_gas_ru", "warning_gas_ru_", "plate", "green"),
]


def _find_latest_raw(prefix: str, input_dir: Path) -> Path:
    matches = sorted(input_dir.glob(f"{prefix}*.jpg"), key=lambda p: p.stat().st_mtime)
    if not matches:
        raise FileNotFoundError(
            f"No raw JPG found for prefix {prefix!r} in {input_dir}. "
            "Pass --input-dir or set BELLASDK_SIGNAGE_RAW_DIR."
        )
    return matches[-1]


def _sample_corner_key(rgb: np.ndarray) -> np.ndarray:
    h, w, _ = rgb.shape
    s = max(8, min(32, h // 16, w // 16))
    patches = np.concatenate(
        [
            rgb[:s, :s].reshape(-1, 3),
            rgb[:s, -s:].reshape(-1, 3),
            rgb[-s:, :s].reshape(-1, 3),
            rgb[-s:, -s:].reshape(-1, 3),
        ],
        axis=0,
    )
    return np.median(patches, axis=0).astype(np.float32)


def _despill_green(rgb: np.ndarray, alpha: np.ndarray) -> np.ndarray:
    out = rgb.copy()
    r = out[..., 0]
    g = out[..., 1]
    b = out[..., 2]
    max_rb = np.maximum(r, b)
    excess = g - max_rb

    # Un-mix green spill on semi-transparent fringe and any residual green halo
    semi = (alpha > 0.01) & (alpha < 0.995)
    if np.any(semi):
        out[..., 1] = np.where(semi, np.minimum(g, max_rb + 3.0), g)

    spill = excess > 10.0
    if np.any(spill):
        out[..., 1] = np.where(spill, np.minimum(out[..., 1], max_rb + 4.0), out[..., 1])
    return np.clip(out, 0.0, 255.0)


def _despill_magenta(rgb: np.ndarray, alpha: np.ndarray) -> np.ndarray:
    out = rgb.copy()
    r = out[..., 0]
    g = out[..., 1]
    b = out[..., 2]
    # On edge pixels with magenta bleed (high R and B relative to G), pull R/B down toward G
    mag_excess = np.minimum(r, b) - g
    edge_or_spill = ((alpha > 0.01) & (alpha < 0.995)) | (mag_excess > 18.0)
    if np.any(edge_or_spill):
        cap = g + 4.0
        out[..., 0] = np.where(edge_or_spill & (r > cap), cap, r)
        out[..., 2] = np.where(edge_or_spill & (b > cap), cap, b)
    return np.clip(out, 0.0, 255.0)


def _extract_stencil_green(rgb: np.ndarray, key: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    r = rgb[..., 0]
    g = rgb[..., 1]
    b = rgb[..., 2]

    # For warm/red paint (R > B + 20), true paint green sits near B rather than R;
    # for neutral white/grey paint, true green sits at max(R, B).
    ref_g = np.where(r > b + 20.0, 0.25 * r + 0.75 * b, np.maximum(r, b))
    excess = g - ref_g
    key_ref_g = float(0.25 * key[0] + 0.75 * key[2] if key[0] > key[2] + 20.0 else max(key[0], key[2]))
    key_excess = float(max(60.0, key[1] - key_ref_g))

    alpha = np.clip(1.0 - (excess - 14.0) / (key_excess - 24.0), 0.0, 1.0)
    dist = np.linalg.norm(rgb - key[None, None, :], axis=2)
    alpha = np.where(dist < 44.0, 0.0, alpha)
    alpha = np.where(alpha < 0.06, 0.0, alpha)
    alpha = np.where(alpha > 0.90, 1.0, alpha)

    # Despill green to ref_g, then un-premultiply semi-transparent edges over (0, 255, 0)
    clean_rgb = rgb.copy()
    clean_rgb[..., 1] = np.where((alpha < 0.995) | (excess > 10.0), np.minimum(g, ref_g + 2.0), g)

    semi = (alpha > 0.01) & (alpha < 0.98)
    if np.any(semi):
        denom = np.maximum(alpha[..., None], 0.15)
        unpremult = np.clip(clean_rgb / denom, 0.0, 255.0)
        clean_rgb = np.where(semi[..., None], unpremult, clean_rgb)

    return clean_rgb, alpha


def _flood_fill_border_bg(mask_candidate: np.ndarray) -> np.ndarray:
    """BFS flood-fill from image outer border across True pixels in mask_candidate."""
    h, w = mask_candidate.shape
    bg = np.zeros((h, w), dtype=bool)
    q: deque[tuple[int, int]] = deque()

    for x in range(w):
        if mask_candidate[0, x]:
            bg[0, x] = True
            q.append((0, x))
        if mask_candidate[h - 1, x] and not bg[h - 1, x]:
            bg[h - 1, x] = True
            q.append((h - 1, x))
    for y in range(1, h - 1):
        if mask_candidate[y, 0] and not bg[y, 0]:
            bg[y, 0] = True
            q.append((y, 0))
        if mask_candidate[y, w - 1] and not bg[y, w - 1]:
            bg[y, w - 1] = True
            q.append((y, w - 1))

    while q:
        cy, cx = q.popleft()
        for ny, nx in ((cy - 1, cx), (cy + 1, cx), (cy, cx - 1), (cy, cx + 1)):
            if 0 <= ny < h and 0 <= nx < w and not bg[ny, nx] and mask_candidate[ny, nx]:
                bg[ny, nx] = True
                q.append((ny, nx))
    return bg


def _extract_plate(rgb: np.ndarray, key: np.ndarray, key_type: str) -> tuple[np.ndarray, np.ndarray]:
    dist = np.linalg.norm(rgb - key[None, None, :], axis=2)
    if key_type == "green":
        excess = rgb[..., 1] - np.maximum(rgb[..., 0], rgb[..., 2])
        candidate = (dist < 115.0) | ((excess > 55.0) & (rgb[..., 1] > 120.0))
    else:
        mag_excess = np.minimum(rgb[..., 0], rgb[..., 2]) - rgb[..., 1]
        candidate = (dist < 115.0) | (mag_excess > 55.0)

    bg = _flood_fill_border_bg(candidate)

    # Also clear pure neon-green interior mounting bolt holes on green-keyed plates
    if key_type == "green":
        excess = rgb[..., 1] - np.maximum(rgb[..., 0], rgb[..., 2])
        bolt_holes = (excess > 65.0) & (rgb[..., 1] > 135.0)
        bg = bg | bolt_holes

    alpha = np.where(bg, 0.0, 1.0).astype(np.float32)

    # Gentle 1.5px feather on cut edges + chroma despill
    alpha_img = Image.fromarray((alpha * 255.0).astype(np.uint8), mode="L")
    blurred = np.asarray(alpha_img.filter(ImageFilter.GaussianBlur(radius=1.1)), dtype=np.float32) / 255.0
    # Erode only outer fringe gently so JPEG anti-aliased chroma pixels fade smoothly
    alpha = np.where(alpha > 0.5, np.clip((blurred - 0.12) / 0.72, 0.0, 1.0), 0.0)
    alpha = np.where(alpha > 0.92, 1.0, alpha)

    clean_rgb = _despill_green(rgb, alpha) if key_type == "green" else _despill_magenta(rgb, alpha)
    return clean_rgb, alpha


def process_one(name: str, prefix: str, mode: str, key_type: str, input_dir: Path) -> Path:
    raw_path = _find_latest_raw(prefix, input_dir)
    img = Image.open(raw_path).convert("RGB")
    rgb = np.asarray(img, dtype=np.float32)
    key = _sample_corner_key(rgb)

    if mode == "stencil":
        clean_rgb, alpha = _extract_stencil_green(rgb, key)
    else:
        clean_rgb, alpha = _extract_plate(rgb, key, key_type)

    rgba = np.zeros((rgb.shape[0], rgb.shape[1], 4), dtype=np.uint8)
    rgba[..., :3] = clean_rgb.astype(np.uint8)
    rgba[..., 3] = np.clip(alpha * 255.0, 0.0, 255.0).astype(np.uint8)

    out_img = Image.fromarray(rgba, mode="RGBA")
    bbox = out_img.getbbox()
    assert bbox is not None, f"Empty alpha mask after cutout for {name}"
    cropped = out_img.crop(bbox)

    cw, ch = cropped.size
    scale = MAX_CONTENT_DIM / float(max(cw, ch))
    new_w = max(1, int(round(cw * scale)))
    new_h = max(1, int(round(ch * scale)))
    resized = cropped.resize((new_w, new_h), Image.Resampling.LANCZOS)

    final_w = new_w + PAD_PX * 2
    final_h = new_h + PAD_PX * 2
    final_img = Image.new("RGBA", (final_w, final_h), (0, 0, 0, 0))
    final_img.paste(resized, (PAD_PX, PAD_PX), resized)

    # Sanity assertions
    arr = np.asarray(final_img)
    assert final_img.mode == "RGBA"
    assert max(final_img.size) <= 1024, f"{name} exceeded 1024px: {final_img.size}"
    assert np.all(arr[:12, :, 3] == 0) and np.all(arr[-12:, :, 3] == 0)
    assert np.all(arr[:, :12, 3] == 0) and np.all(arr[:, -12:, 3] == 0)
    coverage = float(np.mean(arr[..., 3] > 16))
    assert 0.10 <= coverage <= 0.92, f"{name} suspicious coverage {coverage:.3f}"

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    out_path = OUT_DIR / f"{name}.png"
    final_img.save(out_path, "PNG")
    print(f"Saved {out_path.name}: {final_img.size}, coverage={coverage:.1%}")
    return out_path


def build_qa_sheet(paths: list[Path], qa_sheet_path: Path) -> None:
    cols = 5
    cell_w, cell_h = 340, 300
    pad = 16
    rows = (len(paths) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * cell_w + pad * 2, rows * cell_h + pad * 2), (56, 59, 62))
    draw = ImageDraw.Draw(sheet)
    font = ImageFont.truetype(str(FONT_PATH), 20)

    for idx, p in enumerate(paths):
        r = idx // cols
        c = idx % cols
        x0 = pad + c * cell_w
        y0 = pad + r * cell_h
        draw.rectangle([x0 + 4, y0 + 4, x0 + cell_w - 4, y0 + cell_h - 4], outline=(82, 86, 90), width=1)

        tile = Image.open(p).convert("RGBA")
        max_tw, max_th = cell_w - 24, cell_h - 48
        scale = min(max_tw / tile.width, max_th / tile.height)
        tw = max(1, int(round(tile.width * scale)))
        th = max(1, int(round(tile.height * scale)))
        tile_r = tile.resize((tw, th), Image.Resampling.LANCZOS)
        px = x0 + (cell_w - tw) // 2
        py = y0 + 8 + (max_th - th) // 2
        sheet.paste(tile_r, (px, py), tile_r)
        draw.text((x0 + 12, y0 + cell_h - 32), p.name, fill=(225, 225, 225), font=font)

    qa_sheet_path.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(qa_sheet_path, "PNG")
    print(f"Saved signage QA sheet -> {qa_sheet_path}")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Extract transparent RGBA decals from chroma-keyed signage renders."
    )
    parser.add_argument(
        "--input-dir",
        type=Path,
        default=DEFAULT_INPUT_DIR,
        help="Directory containing raw signage JPG renders (or set BELLASDK_SIGNAGE_RAW_DIR).",
    )
    parser.add_argument(
        "--qa-sheet",
        type=Path,
        default=DEFAULT_QA_SHEET_PATH,
        help=f"Path to write the QA contact sheet PNG (default: {DEFAULT_QA_SHEET_PATH}).",
    )
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    input_dir = args.input_dir.expanduser().resolve()
    qa_sheet_path = args.qa_sheet.expanduser().resolve()

    out_paths: list[Path] = []
    for name, prefix, mode, key_type in DECALS:
        out_paths.append(process_one(name, prefix, mode, key_type, input_dir))

    sector_path = OUT_DIR / "sector_04_stencil.png"
    assert sector_path.exists(), f"Missing {sector_path}"
    out_paths.append(sector_path)
    build_qa_sheet(sorted(out_paths, key=lambda p: p.name), qa_sheet_path)


if __name__ == "__main__":
    main()
