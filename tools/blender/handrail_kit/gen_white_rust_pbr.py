"""Generate seamless 2K PBR maps for chipped white painted rusty industrial metal.

Outputs into assets/materials/chipped_white_rusty_metal/:
- textures/chipped_white_rusty_metal_albedo.png
- textures/chipped_white_rusty_metal_roughness.png
- textures/chipped_white_rusty_metal_metallic.png
- textures/chipped_white_rusty_metal_ao.png
- textures/chipped_white_rusty_metal_height.png
- textures/chipped_white_rusty_metal_normal.png
- textures/chipped_white_rusty_metal_orm.png
- chipped_white_rusty_metal.tres
"""

from __future__ import annotations

from pathlib import Path
import numpy as np
from PIL import Image

REPO_ROOT: Path = Path(__file__).resolve().parents[3]
SLUG: str = "chipped_white_rusty_metal"
MAT_DIR: Path = REPO_ROOT / "assets" / "materials" / SLUG
TEX_DIR: Path = MAT_DIR / "textures"
SIZE: int = 2048


def _tileable_value_noise(
    res: int,
    grid_x: int,
    grid_y: int,
    rng: np.random.Generator,
) -> np.ndarray:
    """Bilinear-quintic tileable value noise on a periodic (grid_x, grid_y) lattice."""
    grid = rng.random((grid_y, grid_x), dtype=np.float32)
    ys = np.linspace(0.0, grid_y, res, endpoint=False, dtype=np.float32)
    xs = np.linspace(0.0, grid_x, res, endpoint=False, dtype=np.float32)

    y0 = np.floor(ys).astype(np.int32) % grid_y
    x0 = np.floor(xs).astype(np.int32) % grid_x
    y1 = (y0 + 1) % grid_y
    x1 = (x0 + 1) % grid_x

    fy = ys - np.floor(ys)
    fx = xs - np.floor(xs)
    # Quintic smoothstep
    sy = fy * fy * fy * (fy * (fy * 6.0 - 15.0) + 10.0)
    sx = fx * fx * fx * (fx * (fx * 6.0 - 15.0) + 10.0)

    c00 = grid[np.ix_(y0, x0)]
    c10 = grid[np.ix_(y0, x1)]
    c01 = grid[np.ix_(y1, x0)]
    c11 = grid[np.ix_(y1, x1)]

    top = c00 * (1.0 - sx[None, :]) + c10 * sx[None, :]
    bot = c01 * (1.0 - sx[None, :]) + c11 * sx[None, :]
    return top * (1.0 - sy[:, None]) + bot * sy[:, None]


def _fbm(
    res: int,
    base_x: int,
    base_y: int,
    octaves: int,
    rng: np.random.Generator,
    persistence: float = 0.52,
) -> np.ndarray:
    total = np.zeros((res, res), dtype=np.float32)
    amp = 1.0
    norm = 0.0
    gx, gy = base_x, base_y
    for _ in range(octaves):
        total += _tileable_value_noise(res, gx, gy, rng) * amp
        norm += amp
        amp *= persistence
        gx = min(gx * 2, res)
        gy = min(gy * 2, res)
    return total / norm


def _warp(img: np.ndarray, dx: np.ndarray, dy: np.ndarray, strength: float) -> np.ndarray:
    """Periodic domain warp using nearest/bilinear sampling."""
    h, w = img.shape
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    sx = (xx + dx * strength) % w
    sy = (yy + dy * strength) % h

    x0 = np.floor(sx).astype(np.int32) % w
    y0 = np.floor(sy).astype(np.int32) % h
    x1 = (x0 + 1) % w
    y1 = (y0 + 1) % h
    fx = sx - np.floor(sx)
    fy = sy - np.floor(sy)

    c00 = img[y0, x0]
    c10 = img[y0, x1]
    c01 = img[y1, x0]
    c11 = img[y1, x1]
    return (
        c00 * (1.0 - fx) * (1.0 - fy)
        + c10 * fx * (1.0 - fy)
        + c01 * (1.0 - fx) * fy
        + c11 * fx * fy
    )


def _smoothstep(edge0: float, edge1: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _height_to_normal(height: np.ndarray, strength: float = 4.5) -> np.ndarray:
    """Compute tileable OpenGL (+Y up) tangent-space normal map from height in [0, 1]."""
    # Sobel-like central differences with periodic wrap
    gx = (
        np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)
    ) * 0.5
    gy = (
        np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)
    ) * 0.5

    nx = -gx * strength
    ny = gy * strength  # OpenGL +Y up (image row increases downward)
    nz = np.ones_like(height, dtype=np.float32)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz)
    nx *= inv_len
    ny *= inv_len
    nz *= inv_len

    out = np.stack([nx * 0.5 + 0.5, ny * 0.5 + 0.5, nz * 0.5 + 0.5], axis=-1)
    return np.clip(out * 255.0, 0, 255).astype(np.uint8)


def generate() -> None:
    TEX_DIR.mkdir(parents=True, exist_ok=True)
    rng = np.random.default_rng(198704)

    # Multi-scale tileable noises
    macro = _fbm(SIZE, 4, 4, 5, rng, persistence=0.55)
    med = _fbm(SIZE, 12, 12, 5, rng, persistence=0.52)
    fine = _fbm(SIZE, 48, 48, 4, rng, persistence=0.55)
    micro = _fbm(SIZE, 128, 128, 3, rng, persistence=0.50)

    # Vertical rust drip streaks (stretched vertically)
    streaks = _fbm(SIZE, 24, 4, 4, rng, persistence=0.52)
    streaks_fine = _fbm(SIZE, 64, 8, 3, rng, persistence=0.50)

    # Domain warp for organic flaking paint shapes
    warp_x = _fbm(SIZE, 8, 8, 4, rng) - 0.5
    warp_y = _fbm(SIZE, 8, 8, 4, rng) - 0.5
    flake_field = _warp(0.55 * macro + 0.30 * med + 0.15 * fine, warp_x, warp_y, 70.0)

    # Paint coverage: ~62% old white paint, ~38% chipped rust/bare steel
    paint_mask = _smoothstep(0.41, 0.455, flake_field)

    # Blistered / peeling paint lip right along chip boundary
    edge_band = np.exp(-((flake_field - 0.44) / 0.025) ** 2)
    under_rust_bleed = _smoothstep(0.40, 0.54, flake_field)
    bleed_mask = (1.0 - under_rust_bleed) * paint_mask

    # Rust drip staining onto white paint
    drip_intensity = np.clip((streaks * 0.65 + streaks_fine * 0.35 - 0.42) * 2.2, 0.0, 1.0)
    drip_intensity *= (1.0 - _smoothstep(0.42, 0.68, flake_field)) * paint_mask

    # Bare exposed dark steel specks inside chipped areas (recently flaked)
    raw_steel_mask = (1.0 - paint_mask) * _smoothstep(0.64, 0.72, med * 0.6 + fine * 0.4)

    # --- ALBEDO ---
    # Old chalky Soviet off-white paint (warm aged cream-white with grime)
    white_clean = np.array([0.81, 0.79, 0.73], dtype=np.float32)
    white_aged = np.array([0.62, 0.59, 0.52], dtype=np.float32)
    paint_var = np.clip(0.55 * macro + 0.25 * fine + 0.20 * streaks, 0.0, 1.0)[..., None]
    paint_rgb = white_aged * (1.0 - paint_var) + white_clean * paint_var

    # Subtle grime & rust staining along paint edges + vertical streaks
    stain_col = np.array([0.46, 0.28, 0.16], dtype=np.float32)
    stain_amt = np.clip(bleed_mask * 0.55 + drip_intensity * 0.65, 0.0, 0.85)[..., None]
    paint_rgb = paint_rgb * (1.0 - stain_amt) + stain_col * stain_amt

    # Multi-tone rust (deep oxide brown -> burnt orange rust)
    rust_dark = np.array([0.19, 0.09, 0.055], dtype=np.float32)
    rust_mid = np.array([0.38, 0.16, 0.075], dtype=np.float32)
    rust_bright = np.array([0.56, 0.25, 0.095], dtype=np.float32)
    rust_t = np.clip(0.5 * med + 0.35 * fine + 0.15 * micro, 0.0, 1.0)
    rust_rgb = np.where(
        rust_t[..., None] < 0.55,
        rust_dark * (1.0 - rust_t[..., None] / 0.55)
        + rust_mid * (rust_t[..., None] / 0.55),
        rust_mid * (1.0 - (rust_t[..., None] - 0.55) / 0.45)
        + rust_bright * ((rust_t[..., None] - 0.55) / 0.45),
    )

    # Dark bare steel glints
    steel_rgb = np.array([0.24, 0.25, 0.26], dtype=np.float32) * (
        0.85 + 0.3 * micro[..., None]
    )
    under_rgb = (
        rust_rgb * (1.0 - raw_steel_mask[..., None])
        + steel_rgb * raw_steel_mask[..., None]
    )

    albedo = paint_rgb * paint_mask[..., None] + under_rgb * (1.0 - paint_mask[..., None])
    # Darken tiny crevice right under flaking paint lip
    albedo *= 1.0 - 0.22 * edge_band[..., None]
    albedo_u8 = np.clip(albedo * 255.0, 0, 255).astype(np.uint8)

    # --- HEIGHT ---
    # Paint sits elevated (~0.72), rust is recessed & pitted (~0.25-0.48), edge lip curls slightly up
    paint_h = 0.72 + (fine - 0.5) * 0.05 + (micro - 0.5) * 0.025 + edge_band * 0.09
    rust_h = 0.30 + med * 0.14 + fine * 0.10 + (micro - 0.5) * 0.12
    height = np.clip(
        paint_h * paint_mask + rust_h * (1.0 - paint_mask), 0.0, 1.0
    ).astype(np.float32)

    # --- NORMAL ---
    normal_u8 = _height_to_normal(height, strength=5.5)

    # --- ROUGHNESS ---
    # Chalky aged paint: 0.56-0.74; pitted rust: 0.80-0.95; bare steel: 0.36-0.48
    paint_rough = 0.58 + 0.14 * (1.0 - paint_var[..., 0]) + 0.06 * fine
    rust_rough = 0.82 + 0.12 * micro
    steel_rough = 0.38 + 0.10 * micro
    under_rough = rust_rough * (1.0 - raw_steel_mask) + steel_rough * raw_steel_mask
    roughness = np.clip(
        paint_rough * paint_mask + under_rough * (1.0 - paint_mask), 0.15, 0.98
    )

    # --- METALLIC ---
    # Paint: 0.0; rust: 0.06-0.16; bare exposed steel: 0.78
    metallic = np.clip(
        (1.0 - paint_mask) * (0.08 + 0.08 * fine) + raw_steel_mask * 0.72,
        0.0,
        0.88,
    )

    # --- AO ---
    # Darken recessed rust pits and paint-chip crevice border
    ao = np.clip(
        0.96 - (1.0 - paint_mask) * (0.16 * (1.0 - fine)) - edge_band * 0.24,
        0.45,
        1.0,
    )

    # Save individual PNGs
    Image.fromarray(albedo_u8, mode="RGB").save(TEX_DIR / f"{SLUG}_albedo.png")
    Image.fromarray(normal_u8, mode="RGB").save(TEX_DIR / f"{SLUG}_normal.png")
    Image.fromarray(np.clip(roughness * 255.0, 0, 255).astype(np.uint8), mode="L").save(
        TEX_DIR / f"{SLUG}_roughness.png"
    )
    Image.fromarray(np.clip(metallic * 255.0, 0, 255).astype(np.uint8), mode="L").save(
        TEX_DIR / f"{SLUG}_metallic.png"
    )
    Image.fromarray(np.clip(ao * 255.0, 0, 255).astype(np.uint8), mode="L").save(
        TEX_DIR / f"{SLUG}_ao.png"
    )
    Image.fromarray(np.clip(height * 255.0, 0, 255).astype(np.uint8), mode="L").save(
        TEX_DIR / f"{SLUG}_height.png"
    )

    # Packed ORM (R=AO, G=Roughness, B=Metallic)
    orm_u8 = np.stack(
        [
            np.clip(ao * 255.0, 0, 255).astype(np.uint8),
            np.clip(roughness * 255.0, 0, 255).astype(np.uint8),
            np.clip(metallic * 255.0, 0, 255).astype(np.uint8),
        ],
        axis=-1,
    )
    Image.fromarray(orm_u8, mode="RGB").save(TEX_DIR / f"{SLUG}_orm.png")

    # Godot ORMMaterial3D .tres
    tres = f"""[gd_resource type="ORMMaterial3D" load_steps=4 format=3]

[ext_resource type="Texture2D" path="res://assets/materials/{SLUG}/textures/{SLUG}_albedo.png" id="1_albedo"]
[ext_resource type="Texture2D" path="res://assets/materials/{SLUG}/textures/{SLUG}_orm.png" id="2_orm"]
[ext_resource type="Texture2D" path="res://assets/materials/{SLUG}/textures/{SLUG}_normal.png" id="3_normal"]

[resource]
resource_name = "{SLUG}"
albedo_texture = ExtResource("1_albedo")
orm_texture = ExtResource("2_orm")
roughness = 1.0
metallic = 1.0
normal_enabled = true
normal_texture = ExtResource("3_normal")
uv1_scale = Vector3(1.0, 1.0, 1.0)
"""
    (MAT_DIR / f"{SLUG}.tres").write_text(tres, encoding="utf-8")
    print(f"Generated 2K PBR set & .tres -> {MAT_DIR}")


if __name__ == "__main__":
    generate()
