#!/usr/bin/env python3
"""Generate HL2:EP1-style weathered off-white painted glyph decals and СЕКТОР 04 stencil."""

from __future__ import annotations

import argparse
import hashlib
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

FONT_PATH = Path("/usr/share/fonts/truetype/noto/NotoSans-CondensedExtraBold.ttf")
REPO_ROOT = Path(__file__).resolve().parents[2]
OUT_BASE = REPO_ROOT / "assets" / "decals" / "signage"
DEFAULT_QA_SHEET_PATH = Path(tempfile.gettempdir()) / "bella_qa_glyphs_sheet.png"

CANVAS_SIZE = 512
BORDER_MARGIN = 20  # >= 16px transparent margin on all 4 sides
MAX_GLYPH_W = 448
FONT_SIZE = 360

DIGITS = list("0123456789")
LATIN = list("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
CYRILLIC = list("АБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ")


def _seed_from_key(key: str) -> int:
    digest = hashlib.md5(key.encode("utf-8")).digest()
    return int.from_bytes(digest[:4], "little")


def _fbm_noise(height: int, width: int, octaves: list[tuple[int, float]], rng: np.random.Generator) -> np.ndarray:
    """Generate smooth multi-octave 2D value noise in [0, 1] using PIL bilinear upscaling."""
    acc = np.zeros((height, width), dtype=np.float32)
    weight_sum = 0.0
    for grid_size, weight in octaves:
        gh = max(2, grid_size)
        gw = max(2, int(round(grid_size * (width / max(1, height)))))
        coarse = rng.random((gh, gw), dtype=np.float32)
        img = Image.fromarray((coarse * 255.0).astype(np.uint8), mode="L")
        up = img.resize((width, height), Image.Resampling.BILINEAR)
        acc += (np.asarray(up, dtype=np.float32) / 255.0) * weight
        weight_sum += weight
    out = acc / max(weight_sum, 1e-6)
    return np.clip(out, 0.0, 1.0)


def _apply_hl2_paint_weathering(
    mask_img: Image.Image,
    seed_key: str,
    border_margin: int,
    blur_wide_r: float = 9.0,
    blur_fine_r: float = 2.2,
    chip_bias: float = 0.24,
) -> Image.Image:
    """Convert a crisp white alpha mask into weathered HL2:EP1 off-white painted decal RGBA."""
    rng = np.random.default_rng(_seed_from_key(seed_key))
    h, w = mask_img.height, mask_img.width

    base_mask = np.asarray(mask_img, dtype=np.float32) / 255.0
    blur_wide = np.asarray(mask_img.filter(ImageFilter.GaussianBlur(radius=blur_wide_r)), dtype=np.float32) / 255.0
    blur_fine = np.asarray(mask_img.filter(ImageFilter.GaussianBlur(radius=blur_fine_r)), dtype=np.float32) / 255.0

    # Edge band is strongest along perimeter/corners of strokes
    edge_band = np.clip((blur_wide < 0.88).astype(np.float32) * (1.0 - np.clip(blur_wide * 1.05, 0.0, 1.0)), 0.0, 1.0)
    edge_band = np.clip(edge_band * 1.8 + np.clip(base_mask - blur_wide, 0.0, 1.0) * 1.4, 0.0, 1.0)

    # Multi-scale noise fields
    coarse_wear = _fbm_noise(h, w, [(4, 0.55), (10, 0.30), (24, 0.15)], rng)
    chip_noise = _fbm_noise(h, w, [(14, 0.35), (36, 0.40), (84, 0.25)], rng)
    fine_grain = _fbm_noise(h, w, [(48, 0.45), (128, 0.55)], rng)

    # Vertical roller / concrete texture streaks
    col_streak = _fbm_noise(h, w, [(3, 0.65), (9, 0.35)], rng)
    col_profile = np.mean(col_streak, axis=0, keepdims=True)
    streaks = np.clip(0.5 * col_streak + 0.5 * col_profile, 0.0, 1.0)

    # Roughen silhouette edges slightly so strokes look painted onto concrete
    perturbed_mask = np.clip(blur_fine * 1.15 - 0.12 + (fine_grain - 0.5) * 0.28, 0.0, 1.0)
    silhouette = np.clip((perturbed_mask - 0.25) / 0.45, 0.0, 1.0)

    # Edge-weighted chipping + sparse interior paint flakes
    chip_score = chip_noise * 0.72 + fine_grain * 0.28
    edge_chip_thresh = chip_bias + edge_band * 0.36 + (1.0 - coarse_wear) * 0.10
    flake_mask = np.clip((chip_score - edge_chip_thresh) / 0.12, 0.0, 1.0)

    # Sparse deeper scratches / small missing paint speckles inside solid areas
    micro_speck = _fbm_noise(h, w, [(90, 0.5), (160, 0.5)], rng)
    speck_cut = np.where((micro_speck < 0.21) & (coarse_wear < 0.46), 0.15, 1.0).astype(np.float32)

    # Intact paint alpha in [0.80, 0.96] so wall surface subtly shows through
    thin_paint = 0.80 + 0.16 * np.clip(coarse_wear * 0.65 + streaks * 0.35, 0.0, 1.0)
    alpha = silhouette * flake_mask * speck_cut * thin_paint
    alpha = np.where(alpha < 0.03, 0.0, alpha)

    # Enforce clean transparent border margin (prevents Godot Decal edge smear)
    alpha[:border_margin, :] = 0.0
    alpha[-border_margin:, :] = 0.0
    alpha[:, :border_margin] = 0.0
    alpha[:, -border_margin:] = 0.0

    # Off-white HL2:EP1 paint pigment (#ECECE6 base) with warm dust & grime modulation
    pigment_t = np.clip(coarse_wear * 0.55 + streaks * 0.30 + fine_grain * 0.15, 0.0, 1.0)
    # Dirtier/greyer near chipped edges and thin paint
    edge_grime = np.clip(edge_band * 0.45 + (1.0 - flake_mask) * 0.30, 0.0, 1.0)
    r = 204.0 + pigment_t * 40.0 - edge_grime * 22.0
    g = 203.0 + pigment_t * 40.0 - edge_grime * 24.0
    b = 194.0 + pigment_t * 41.0 - edge_grime * 26.0

    rgba = np.zeros((h, w, 4), dtype=np.uint8)
    rgba[..., 0] = np.clip(r, 0, 255).astype(np.uint8)
    rgba[..., 1] = np.clip(g, 0, 255).astype(np.uint8)
    rgba[..., 2] = np.clip(b, 0, 255).astype(np.uint8)
    rgba[..., 3] = np.clip(alpha * 255.0, 0, 255).astype(np.uint8)
    return Image.fromarray(rgba, mode="RGBA")


def _compute_anchor_origin(font: ImageFont.FreeTypeFont) -> tuple[int, int]:
    """Compute baseline y-coordinate anchored to reference 'H' centered vertically."""
    probe = Image.new("L", (CANVAS_SIZE, CANVAS_SIZE), 0)
    draw = ImageDraw.Draw(probe)
    draw.text((128, 128), "H", fill=255, font=font)
    bbox = probe.getbbox()
    assert bbox is not None, "Failed to render reference glyph H"
    h_top, h_bottom = bbox[1], bbox[3]
    h_center = (h_top + h_bottom) / 2.0
    # Shift slightly down (center at y=262) to give extra headroom for Ё/Й accents
    y_offset = int(round(262.0 - h_center))
    return 128, 128 + y_offset


def render_glyph_mask(char: str, font: ImageFont.FreeTypeFont, base_y: int) -> Image.Image:
    """Render single glyph centered horizontally at shared baseline, squeezing wide glyphs cleanly."""
    temp_w = 768
    temp = Image.new("L", (temp_w, CANVAS_SIZE), 0)
    draw = ImageDraw.Draw(temp)
    draw.text((128, base_y), char, fill=255, font=font)
    bbox = temp.getbbox()
    assert bbox is not None, f"Empty bounding box for glyph {char!r}"

    left, top, right, bottom = bbox
    gw = right - left
    glyph_strip = temp.crop((left, 0, right, CANVAS_SIZE))
    if gw > MAX_GLYPH_W:
        glyph_strip = glyph_strip.resize((MAX_GLYPH_W, CANVAS_SIZE), Image.Resampling.LANCZOS)
        gw = MAX_GLYPH_W

    # Safety vertical bounds check
    v_bbox = glyph_strip.getbbox()
    assert v_bbox is not None
    if v_bbox[1] < BORDER_MARGIN + 2 or v_bbox[3] > CANVAS_SIZE - BORDER_MARGIN - 2:
        raise ValueError(f"Glyph {char!r} vertical bounds {v_bbox} breach safe margin")

    out = Image.new("L", (CANVAS_SIZE, CANVAS_SIZE), 0)
    paste_x = (CANVAS_SIZE - gw) // 2
    out.paste(glyph_strip, (paste_x, 0))
    return out


def generate_sector_04_stencil() -> Path:
    """Generate assets/decals/signage/sector_04_stencil.png matching HL2:EP1 paint style."""
    width, height = 1024, 384
    margin = 24
    font = ImageFont.truetype(str(FONT_PATH), 178)

    mask = Image.new("L", (width, height), 0)
    draw = ImageDraw.Draw(mask)
    text = "СЕКТОР 04"
    bbox = draw.textbbox((0, 0), text, font=font)
    tw = bbox[2] - bbox[0]
    th = bbox[3] - bbox[1]

    tx = (width - tw) // 2 - bbox[0]
    ty = (height - th) // 2 - bbox[1] - 18
    draw.text((tx, ty), text, fill=255, font=font)

    # Industrial underline bar + corner bracket ticks
    bar_y = ty + bbox[3] + 24
    bar_x0 = max(margin + 24, (width - tw) // 2 - 14)
    bar_x1 = min(width - margin - 24, (width + tw) // 2 + 14)
    draw.rectangle([bar_x0, bar_y, bar_x1, bar_y + 20], fill=255)
    draw.rectangle([bar_x0, bar_y - 26, bar_x0 + 18, bar_y + 20], fill=255)
    draw.rectangle([bar_x1 - 18, bar_y - 26, bar_x1, bar_y + 20], fill=255)

    img = _apply_hl2_paint_weathering(
        mask,
        "СЕКТОР 04",
        border_margin=margin,
        blur_wide_r=4.2,
        blur_fine_r=1.2,
        chip_bias=0.16,
    )
    out_path = OUT_BASE / "sector_04_stencil.png"
    out_path.parent.mkdir(parents=True, exist_ok=True)
    img.save(out_path, "PNG")
    return out_path


def build_qa_sheet(entries: list[tuple[str, Path]], sector_path: Path, qa_sheet_path: Path) -> None:
    """Render dark-concrete contact sheet for visual verification."""
    cols = 10
    cell = 136
    pad = 10
    rows = (len(entries) + cols - 1) // cols
    sheet_w = cols * cell + pad * 2
    sheet_h = rows * cell + 220 + pad * 3

    bg = Image.new("RGB", (sheet_w, sheet_h), (56, 59, 62))
    draw = ImageDraw.Draw(bg)
    label_font = ImageFont.truetype(str(FONT_PATH), 18)

    for idx, (label, path) in enumerate(entries):
        r = idx // cols
        c = idx % cols
        x0 = pad + c * cell
        y0 = pad + r * cell
        draw.rectangle([x0 + 2, y0 + 2, x0 + cell - 2, y0 + cell - 2], outline=(76, 80, 84), width=1)
        tile = Image.open(path).convert("RGBA").resize((cell - 16, cell - 26), Image.Resampling.LANCZOS)
        bg.paste(tile, (x0 + 8, y0 + 4), tile)
        draw.text((x0 + 8, y0 + cell - 22), label, fill=(210, 210, 210), font=label_font)

    # Paste sector_04_stencil at bottom
    sec = Image.open(sector_path).convert("RGBA")
    sec_w = min(sheet_w - 40, 640)
    sec_h = int(round(sec_w * (sec.height / sec.width)))
    sec_resized = sec.resize((sec_w, sec_h), Image.Resampling.LANCZOS)
    sy = rows * cell + pad * 2
    draw.rectangle([20, sy, 20 + sec_w, sy + sec_h], outline=(76, 80, 84), width=1)
    bg.paste(sec_resized, (20, sy), sec_resized)

    qa_sheet_path.parent.mkdir(parents=True, exist_ok=True)
    bg.save(qa_sheet_path, "PNG")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Generate HL2:EP1-style weathered glyph decals and СЕКТОР 04 stencil."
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
    qa_sheet_path = args.qa_sheet.expanduser().resolve()
    font = ImageFont.truetype(str(FONT_PATH), FONT_SIZE)
    _, base_y = _compute_anchor_origin(font)

    groups: list[tuple[str, list[str], str]] = [
        ("digits", DIGITS, ""),
        ("latin", LATIN, ""),
        ("cyrillic", CYRILLIC, "ru_"),
    ]

    qa_entries: list[tuple[str, Path]] = []
    for folder, chars, prefix in groups:
        out_dir = OUT_BASE / folder
        out_dir.mkdir(parents=True, exist_ok=True)
        for ch in chars:
            mask = render_glyph_mask(ch, font, base_y)
            rgba_img = _apply_hl2_paint_weathering(mask, f"{folder}:{ch}", border_margin=BORDER_MARGIN)
            out_path = out_dir / f"{prefix}{ch}.png"
            rgba_img.save(out_path, "PNG")
            qa_entries.append((f"{prefix}{ch}", out_path))

    sector_path = generate_sector_04_stencil()
    build_qa_sheet(qa_entries, sector_path, qa_sheet_path)
    print(f"Generated {len(qa_entries)} glyphs + {sector_path.name}; QA sheet -> {qa_sheet_path}")


if __name__ == "__main__":
    main()
