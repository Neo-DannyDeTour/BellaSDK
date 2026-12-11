#!/usr/bin/env python3
"""Generate the 4.0m x 4.0m world-metric ruler dev textures (1024x1024 PNGs).

Run via:
    .venv/bin/python tools/gen_dev_ruler_texture.py

Outputs:
    assets/images/dev_textures/dev_texture_metric_4m_1024.png
    assets/images/dev_textures/dev_texture_metric_4m_stone_1024.png
    assets/images/dev_textures/dev_texture_metric_4m_mep_dark_1024.png
    assets/images/dev_textures/dev_texture_metric_4m_orange_1024.png
"""

from __future__ import annotations

from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFont

REPO_ROOT: Path = Path(__file__).resolve().parents[1]
OUT_DIR: Path = REPO_ROOT / "assets" / "images" / "dev_textures"
SRC_BELLA: Path = OUT_DIR / "bella_apose_silhouette.png"

SIZE: int = 1024
PX_PER_M: int = 256
MINOR_STEP_PX: int = 64  # 0.25m

# (filename, dark_tile_rgb, light_tile_rgb)
TEXTURE_VARIANTS: list[tuple[str, tuple[int, int, int], tuple[int, int, int]]] = [
    ("dev_texture_metric_4m_1024.png", (122, 170, 194), (158, 198, 216)),
    ("dev_texture_metric_4m_stone_1024.png", (128, 132, 136), (156, 160, 164)),
    ("dev_texture_metric_4m_mep_dark_1024.png", (68, 74, 82), (90, 98, 108)),
    ("dev_texture_metric_4m_orange_1024.png", (196, 132, 76), (218, 156, 98)),
]

COLOR_MINOR_LINE: tuple[int, int, int, int] = (230, 245, 252, 65)
COLOR_MAJOR_LINE: tuple[int, int, int, int] = (238, 248, 255, 130)
COLOR_TICK: tuple[int, int, int, int] = (242, 250, 255, 235)
COLOR_TICK_SHADOW: tuple[int, int, int, int] = (20, 34, 46, 175)


def _load_font(size: int, mono: bool = False) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    """Load crisp bold system font with safe fallback."""
    candidates = (
        [
            "/usr/share/fonts/fonts-go/Go-Mono-Bold.ttf",
            "/usr/share/fonts/fonts-go/Go-Bold.ttf",
        ]
        if mono
        else [
            "/usr/share/fonts/fonts-go/Go-Bold.ttf",
            "/usr/share/fonts/fonts-go/Go-Mono-Bold.ttf",
        ]
    )
    for path in candidates:
        if Path(path).is_file():
            return ImageFont.truetype(path, size=size)
    return ImageFont.load_default()


def _extract_bella_silhouette(src_path: Path, target_height_px: int = 420) -> Image.Image:
    """Extract clean anti-aliased white Bella A-pose silhouette scaled to target_height_px."""
    src = Image.open(src_path).convert("L")
    arr = np.array(src, dtype=np.float32)

    alpha = np.clip((arr - 24.0) / (232.0 - 24.0), 0.0, 1.0)
    alpha_u8 = (alpha * 255.0).astype(np.uint8)

    ys, xs = np.where(alpha_u8 > 8)
    x0, y0, x1, y1 = int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1

    rgba = np.zeros((y1 - y0, x1 - x0, 4), dtype=np.uint8)
    rgba[:, :, :3] = 255
    rgba[:, :, 3] = alpha_u8[y0:y1, x0:x1]

    sil = Image.fromarray(rgba, mode="RGBA")
    new_w = max(1, round(sil.width * (target_height_px / sil.height)))
    return sil.resize((new_w, target_height_px), Image.Resampling.LANCZOS)


def _draw_dashed_hline(
    draw: ImageDraw.ImageDraw,
    y: int,
    x0: int,
    x1: int,
    color: tuple[int, int, int, int],
    width: int = 3,
    dash_len: int = 20,
    gap_len: int = 12,
) -> None:
    """Draw a horizontal dashed line with dark contrast backing."""
    x = x0
    while x < x1:
        seg_end = min(x + dash_len, x1)
        draw.line([(x, y + 1), (seg_end, y + 1)], fill=(14, 24, 34, 190), width=width + 2)
        draw.line([(x, y), (seg_end, y)], fill=color, width=width)
        x += dash_len + gap_len


def _draw_solid_hline(
    draw: ImageDraw.ImageDraw,
    y: int,
    x0: int,
    x1: int,
    color: tuple[int, int, int, int],
    width: int = 3,
) -> None:
    """Draw a horizontal solid line with dark contrast backing."""
    draw.line([(x0, y + 1), (x1, y + 1)], fill=(14, 24, 34, 190), width=width + 2)
    draw.line([(x0, y), (x1, y)], fill=color, width=width)


def _draw_badge(
    draw: ImageDraw.ImageDraw,
    right_x: int,
    line_y: int,
    text: str,
    accent: tuple[int, int, int, int],
    font: ImageFont.ImageFont,
) -> None:
    """Draw a crisp high-contrast badge pill centered vertically on or just above line_y."""
    bbox = draw.textbbox((0, 0), text, font=font)
    tw = bbox[2] - bbox[0]
    th = bbox[3] - bbox[1]
    pad_x = 10
    pad_y = 4
    box_w = tw + pad_x * 2
    box_h = th + pad_y * 2

    bx1 = right_x
    bx0 = bx1 - box_w
    by0 = max(6, min(SIZE - box_h - 6, line_y - box_h // 2))
    by1 = by0 + box_h

    draw.rounded_rectangle(
        [(bx0, by0), (bx1, by1)],
        radius=6,
        fill=(16, 26, 36, 232),
        outline=accent,
        width=2,
    )
    tx = bx0 + pad_x - bbox[0]
    ty = by0 + pad_y - bbox[1]
    draw.text((tx, ty), text, font=font, fill=(248, 252, 255, 255))


def build_metric_ruler_texture(
    dark_tile: tuple[int, int, int],
    light_tile: tuple[int, int, int],
) -> Image.Image:
    """Build the 1024x1024 4.0m metric ruler dev texture for one tile palette."""
    # 1. Alternating 1.0m major checker blocks (4x4 grid)
    base_arr = np.zeros((SIZE, SIZE, 4), dtype=np.uint8)
    for row in range(4):
        for col in range(4):
            color = light_tile if (row + col) % 2 == 0 else dark_tile
            y0, y1 = row * PX_PER_M, (row + 1) * PX_PER_M
            x0, x1 = col * PX_PER_M, (col + 1) * PX_PER_M
            base_arr[y0:y1, x0:x1, :3] = color
            base_arr[y0:y1, x0:x1, 3] = 255

    canvas = Image.fromarray(base_arr, mode="RGBA")
    grid_layer = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    gdraw = ImageDraw.Draw(grid_layer)

    # 2. Subtle 0.25m minor grid lines (16x16) and 1.0m major grid lines (4x4)
    for i in range(16):
        pos = i * MINOR_STEP_PX
        is_major = (i % 4) == 0
        col = COLOR_MAJOR_LINE if is_major else COLOR_MINOR_LINE
        w = 2 if is_major else 1
        gdraw.line([(pos, 0), (pos, SIZE - 1)], fill=col, width=w)
        gdraw.line([(0, pos), (SIZE - 1, pos)], fill=col, width=w)

    canvas = Image.alpha_composite(canvas, grid_layer)

    # 3. Composite white Bella A-pose silhouette: y=0.0m (py=1024) to y=1.64m (py=604)
    bella_h_px = round(1.64 / 4.0 * SIZE)
    sil = _extract_bella_silhouette(SRC_BELLA, target_height_px=bella_h_px)
    sil_x = 256 - sil.width // 2
    sil_y = SIZE - bella_h_px
    canvas.alpha_composite(sil, dest=(sil_x, sil_y))

    overlay = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    odraw = ImageDraw.Draw(overlay)

    font_label = _load_font(18, mono=True)
    font_tick = _load_font(16, mono=True)
    font_bella = _load_font(32, mono=False)

    # Bold "1.64m" label next to Bella silhouette
    b_text = "1.64m"
    odraw.text((34, sil_y - 38), b_text, font=font_bella, fill=(14, 24, 34, 180))
    odraw.text((32, sil_y - 40), b_text, font=font_bella, fill=(255, 255, 255, 255))

    # 4. Left & right border ruler ticks (0.25m minor, 0.50m medium, 1.0m major + labels)
    for step in range(17):
        py = SIZE - step * MINOR_STEP_PX
        if py == SIZE:
            py = SIZE - 1
        if step % 4 == 0:
            tick_len = 24
            tick_w = 3
        elif step % 2 == 0:
            tick_len = 16
            tick_w = 2
        else:
            tick_len = 10
            tick_w = 2

        # Left edge ticks
        odraw.line([(0, py + 1), (tick_len, py + 1)], fill=COLOR_TICK_SHADOW, width=tick_w + 1)
        odraw.line([(0, py), (tick_len, py)], fill=COLOR_TICK, width=tick_w)
        # Right edge ticks
        odraw.line([(SIZE - tick_len, py + 1), (SIZE - 1, py + 1)], fill=COLOR_TICK_SHADOW, width=tick_w + 1)
        odraw.line([(SIZE - tick_len, py), (SIZE - 1, py)], fill=COLOR_TICK, width=tick_w)

        if step in (0, 4, 8, 12, 16):
            meters = step // 4
            lbl = f"{meters}m"
            if meters == 0:
                ty = SIZE - 24
            elif meters == 1:
                ty = py + 5
            elif meters == 4:
                ty = 8
            else:
                ty = py - 22
            odraw.text((30, ty + 1), lbl, font=font_tick, fill=COLOR_TICK_SHADOW)
            odraw.text((29, ty), lbl, font=font_tick, fill=COLOR_TICK)
            bbox = odraw.textbbox((0, 0), lbl, font=font_tick)
            rw = bbox[2] - bbox[0]
            odraw.text((SIZE - 30 - rw, ty + 1), lbl, font=font_tick, fill=COLOR_TICK_SHADOW)
            odraw.text((SIZE - 31 - rw, ty), lbl, font=font_tick, fill=COLOR_TICK)

    # 5. Horizontal elevation reference lines + crisp badges
    refs: list[tuple[int, str, tuple[int, int, int, int], bool, int]] = [
        (858, "0.65m - JUMP (Stand)", (255, 208, 40, 255), False, 3),
        (819, "0.80m - SPRINT JUMP", (255, 120, 31, 255), False, 3),
        (768, "1.00m - CROUCH", (220, 238, 255, 255), True, 2),
        (604, "1.64m - BELLA 1.64m", (0, 240, 168, 255), False, 4),
        (438, "2.29m - STAND+JUMP", (255, 232, 64, 255), True, 3),
        (399, "2.44m - SPRINT+JUMP", (255, 136, 32, 255), True, 3),
    ]

    for py, label, color, dashed, width in refs:
        if dashed:
            _draw_dashed_hline(odraw, py, 28, SIZE - 28, color, width=width)
        else:
            _draw_solid_hline(odraw, py, 28, SIZE - 28, color, width=width)
        _draw_badge(odraw, right_x=964, line_y=py, text=label, accent=color, font=font_label)

    canvas = Image.alpha_composite(canvas, overlay)
    return canvas.convert("RGB")


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    for filename, dark_tile, light_tile in TEXTURE_VARIANTS:
        out_path = OUT_DIR / filename
        img = build_metric_ruler_texture(dark_tile, light_tile)
        img.save(out_path, format="PNG", optimize=True)
        print(f"[gen_dev_ruler_texture] Wrote {out_path} ({img.size[0]}x{img.size[1]})")


if __name__ == "__main__":
    main()
