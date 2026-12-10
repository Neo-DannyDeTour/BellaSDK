#!/usr/bin/env python3
"""Procedural 1024x1024 seamless PBR generator for vent_metal_x_pattern.

Generates:
- assets/materials/vent_metal_x_pattern/textures/vent_metal_x_pattern_albedo.png
- assets/materials/vent_metal_x_pattern/textures/vent_metal_x_pattern_normal.png
- assets/materials/vent_metal_x_pattern/textures/vent_metal_x_pattern_ao.png
- assets/materials/vent_metal_x_pattern/textures/vent_metal_x_pattern_roughness.png
- assets/materials/vent_metal_x_pattern/textures/vent_metal_x_pattern_metallic.png
- assets/materials/vent_metal_x_pattern/textures/vent_metal_x_pattern_orm.png
- assets/materials/vent_metal_x_pattern/vent_metal_x_pattern.tres
- assets/materials/vent_metal_x_pattern/vent_reinforced_glass.tres
"""

from __future__ import annotations

from pathlib import Path
import numpy as np
from PIL import Image, ImageFilter

REPO_ROOT: Path = Path(__file__).resolve().parents[3]
MAT_DIR: Path = REPO_ROOT / "assets" / "materials" / "vent_metal_x_pattern"
TEX_DIR: Path = MAT_DIR / "textures"

SIZE: int = 1024
PANELS_PER_AXIS: int = 2


def _wrap_gaussian(arr: np.ndarray, sigma: float) -> np.ndarray:
    """Apply periodic Gaussian blur on a 2D float32 array in [0, 1]."""
    pad = max(2, int(round(sigma * 3.0)))
    padded = np.pad(arr, ((pad, pad), (pad, pad)), mode="wrap")
    img = Image.fromarray(np.clip(padded * 255.0, 0, 255).astype(np.uint8), mode="L")
    blurred = np.array(img.filter(ImageFilter.GaussianBlur(radius=sigma)), dtype=np.float32) / 255.0
    return blurred[pad:-pad, pad:-pad]


def _periodic_fbm(size: int, octaves: list[tuple[int, float]], seed: int) -> np.ndarray:
    """Generate seamless periodic 2D value noise via bilinear upsampling of toroidal grids."""
    rng = np.random.default_rng(seed)
    acc = np.zeros((size, size), dtype=np.float32)
    weight_sum = 0.0

    yy = np.arange(size, dtype=np.float32)
    xx = np.arange(size, dtype=np.float32)

    for freq, amp in octaves:
        grid = rng.uniform(0.0, 1.0, size=(freq, freq)).astype(np.float32)
        gx = (xx / size) * freq
        gy = (yy / size) * freq
        x0 = np.floor(gx).astype(np.int32) % freq
        y0 = np.floor(gy).astype(np.int32) % freq
        x1 = (x0 + 1) % freq
        y1 = (y0 + 1) % freq
        fx = (gx - np.floor(gx)).astype(np.float32)[None, :]
        fy = (gy - np.floor(gy)).astype(np.float32)[:, None]

        # Smoothstep interpolation
        sx = fx * fx * (3.0 - 2.0 * fx)
        sy = fy * fy * (3.0 - 2.0 * fy)

        c00 = grid[np.ix_(y0, x0)]
        c10 = grid[np.ix_(y0, x1)]
        c01 = grid[np.ix_(y1, x0)]
        c11 = grid[np.ix_(y1, x1)]

        nx0 = c00 * (1.0 - sx) + c10 * sx
        nx1 = c01 * (1.0 - sx) + c11 * sx
        layer = nx0 * (1.0 - sy) + nx1 * sy

        acc += layer * amp
        weight_sum += amp

    return acc / max(weight_sum, 1e-6)


def _periodic_spangle(size: int, cells: int, seed: int) -> tuple[np.ndarray, np.ndarray]:
    """Generate seamless galvanized zinc crystalline spangle cell IDs and edge distance."""
    rng = np.random.default_rng(seed)
    pts_x = rng.uniform(0.0, 1.0, size=(cells, cells)).astype(np.float32)
    pts_y = rng.uniform(0.0, 1.0, size=(cells, cells)).astype(np.float32)
    cell_tone = rng.uniform(0.0, 1.0, size=(cells, cells)).astype(np.float32)

    coords = (np.arange(size, dtype=np.float32) + 0.5) / size * cells
    gx, gy = np.meshgrid(coords, coords)
    ix = np.floor(gx).astype(np.int32)
    iy = np.floor(gy).astype(np.int32)

    best_d2 = np.full((size, size), 1e9, dtype=np.float32)
    second_d2 = np.full((size, size), 1e9, dtype=np.float32)
    best_tone = np.zeros((size, size), dtype=np.float32)

    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            cx = (ix + dx) % cells
            cy = (iy + dy) % cells
            px = (ix + dx) + pts_x[cy, cx]
            py = (iy + dy) + pts_y[cy, cx]
            d2 = (gx - px) ** 2 + (gy - py) ** 2
            closer = d2 < best_d2
            second_d2 = np.where(closer, best_d2, np.minimum(second_d2, d2))
            best_d2 = np.where(closer, d2, best_d2)
            best_tone = np.where(closer, cell_tone[cy, cx], best_tone)

    edge_dist = np.sqrt(second_d2) - np.sqrt(best_d2)
    return best_tone, edge_dist


def _wrap_scharr(arr: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Compute wrap-safe X and Y central Scharr derivatives."""
    xm1 = np.roll(arr, 1, axis=1)
    xp1 = np.roll(arr, -1, axis=1)
    ym1 = np.roll(arr, 1, axis=0)
    yp1 = np.roll(arr, -1, axis=0)

    dx = (
        (3.0 * np.roll(xp1, 1, axis=0) + 10.0 * xp1 + 3.0 * np.roll(xp1, -1, axis=0))
        - (3.0 * np.roll(xm1, 1, axis=0) + 10.0 * xm1 + 3.0 * np.roll(xm1, -1, axis=0))
    ) / 32.0
    dy = (
        (3.0 * np.roll(yp1, 1, axis=1) + 10.0 * yp1 + 3.0 * np.roll(yp1, -1, axis=1))
        - (3.0 * np.roll(ym1, 1, axis=1) + 10.0 * ym1 + 3.0 * np.roll(ym1, -1, axis=1))
    ) / 32.0
    return dx, dy


def _smoothstep(edge0: float, edge1: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def generate_textures() -> None:
    """Synthesize seamless 1024x1024 vent_metal_x_pattern PBR texture maps and .tres."""
    TEX_DIR.mkdir(parents=True, exist_ok=True)

    # Local panel coordinates u, v in [-1, 1] across a 2x2 panel grid
    p = (np.arange(SIZE, dtype=np.float32) + 0.5) / SIZE * PANELS_PER_AXIS
    px = (p % 1.0) * 2.0 - 1.0
    py = (p % 1.0) * 2.0 - 1.0
    u, v = np.meshgrid(px, py)

    abs_u = np.abs(u)
    abs_v = np.abs(v)
    max_uv = np.maximum(abs_u, abs_v)

    # 1. Folded perimeter seam groove + raised flange border + inner stamped sheet
    # Seam channel right at panel edges (max_uv near 1.0)
    seam_groove = 1.0 - _smoothstep(0.968, 0.992, max_uv)
    # Raised folded flange lip from 0.875 to 0.968
    flange_mask = _smoothstep(0.865, 0.885, max_uv) * (1.0 - _smoothstep(0.962, 0.978, max_uv))
    # Inner flat/stamped field: max_uv < 0.875
    inner_mask = 1.0 - _smoothstep(0.855, 0.880, max_uv)

    # 2. Classic HVAC cross-break X-crease pyramid inside the flange
    # Normalize inner coordinates so flange inner edge = 1.0
    iu = u / 0.865
    iv = v / 0.865
    max_iuv = np.maximum(np.abs(iu), np.abs(iv))
    pyramid = np.clip(1.0 - max_iuv, 0.0, 1.0) * inner_mask

    # Crisp stamped crease ridge along both diagonals (|iu| == |iv|)
    diag_dist = np.abs(np.abs(iu) - np.abs(iv))
    # Suppress crease at very corner inside flange and keep it crisp across the face
    crease_ridge = np.exp(-((diag_dist / 0.018) ** 2)) * inner_mask * _smoothstep(0.08, 0.20, 1.0 - max_iuv)

    # 3. Corner rivets (4 button-head rivets per square panel at (±0.922, ±0.922))
    rivet_height = np.zeros((SIZE, SIZE), dtype=np.float32)
    rivet_ao = np.ones((SIZE, SIZE), dtype=np.float32)
    rivet_r = 0.030
    for sx in (-0.920, 0.920):
        for sy in (-0.920, 0.920):
            dist = np.sqrt((u - sx) ** 2 + (v - sy) ** 2)
            dome = np.sqrt(np.clip(1.0 - (dist / rivet_r) ** 2, 0.0, 1.0))
            rivet_height = np.maximum(rivet_height, dome * 0.42)
            # Subtle washer/ring shadow directly around rivet base
            ring = np.exp(-(((dist - rivet_r * 1.15) / (rivet_r * 0.35)) ** 2))
            rivet_ao = np.minimum(rivet_ao, 1.0 - 0.32 * ring)

    # 4. Galvanized zinc spangle, rolled micro-grain, and grime noise
    spangle_tone, spangle_edge = _periodic_spangle(SIZE, cells=38, seed=101)
    spangle_fine, _ = _periodic_spangle(SIZE, cells=76, seed=202)
    macro_noise = _periodic_fbm(SIZE, [(4, 0.45), (8, 0.30), (16, 0.15), (32, 0.10)], seed=303)
    fine_noise = _periodic_fbm(SIZE, [(32, 0.4), (64, 0.35), (128, 0.25)], seed=404)
    # Rolled horizontal/vertical sheet-metal streaks
    streak_h = _periodic_fbm(SIZE, [(8, 0.5), (32, 0.5)], seed=505)
    streak_h = _wrap_gaussian(streak_h, sigma=1.5)

    # Combined heightfield (for normal map & crevice AO)
    height = (
        0.18 * seam_groove
        + 0.26 * flange_mask
        + 0.55 * pyramid
        + 0.05 * crease_ridge
        + rivet_height
        + 0.014 * (spangle_tone - 0.5)
        + 0.010 * (fine_noise - 0.5)
    )
    height = (height - height.min()) / (height.max() - height.min() + 1e-6)

    # 5. OpenGL Tangent-Space Normal Map (+X right, +Y up -> nx = -dH/dx, ny = +dH/dy_img)
    h_smooth = _wrap_gaussian(height, sigma=0.75)
    dx_s, dy_s = _wrap_scharr(h_smooth)
    # Also blend slightly wider Scharr for flange bevel readability
    dx_w, dy_w = _wrap_scharr(_wrap_gaussian(height, sigma=1.8))
    strength = 18.0
    dx = (0.65 * dx_s + 0.35 * dx_w) * strength
    dy = (0.65 * dy_s + 0.35 * dy_w) * strength

    nx = -dx
    ny = dy
    nz = np.ones_like(height)
    norm_len = np.sqrt(nx * nx + ny * ny + nz * nz)
    nx /= norm_len
    ny /= norm_len
    nz /= norm_len

    norm_rgb = np.zeros((SIZE, SIZE, 3), dtype=np.uint8)
    norm_rgb[..., 0] = np.clip((nx * 0.5 + 0.5) * 255.0, 0, 255).astype(np.uint8)
    norm_rgb[..., 1] = np.clip((ny * 0.5 + 0.5) * 255.0, 0, 255).astype(np.uint8)
    norm_rgb[..., 2] = np.clip((nz * 0.5 + 0.5) * 255.0, 0, 255).astype(np.uint8)
    normal_img = Image.fromarray(norm_rgb, mode="RGB")

    # 6. Ambient Occlusion (R channel of ORM)
    seam_ao = 0.42 + 0.58 * seam_groove
    flange_step_ao = 1.0 - 0.22 * np.exp(-(((max_uv - 0.870) / 0.015) ** 2))
    crease_ao = 1.0 - 0.09 * crease_ridge
    ao = np.clip(seam_ao * flange_step_ao * crease_ao * rivet_ao, 0.30, 1.0)
    ao_img = Image.fromarray((ao * 255.0).astype(np.uint8), mode="L")

    # 7. Grime mask (accumulates in seams, flange step, rivet rings, and patchy smudges)
    grime_crevice = 1.0 - ao
    grime_patch = np.clip((macro_noise - 0.42) * 1.4, 0.0, 1.0) * 0.45
    grime = np.clip(grime_crevice * 1.35 + grime_patch * (0.4 + 0.6 * fine_noise), 0.0, 1.0)

    # 8. Albedo (cool galvanized steel matching weathered_galvanized_steel + spangle + grime)
    # Base galvanized grey-blue metal (~0.52-0.62 linear -> ~135-162 sRGB)
    spangle_mix = 0.65 * spangle_tone + 0.35 * spangle_fine
    base_val = (
        0.54
        + 0.075 * (spangle_mix - 0.5)
        + 0.035 * (macro_noise - 0.5)
        + 0.020 * (streak_h - 0.5)
        + 0.018 * (fine_noise - 0.5)
    )
    # Subtle highlight along stamped X-crease fold & rivet tops
    base_val += 0.045 * crease_ridge + 0.06 * (rivet_height / 0.42)
    # Subtle facet contrast so X-break reads even in flat diffuse light
    facet_lr = (np.abs(iu) > np.abs(iv)).astype(np.float32)
    base_val += 0.018 * (facet_lr - 0.5) * inner_mask

    # Cool zinc tint (slightly higher blue than red)
    r_ch = base_val * 0.96
    g_ch = base_val * 0.99
    b_ch = base_val * 1.03

    # Industrial soot/oil grime tint (warm dark brownish-grey)
    grime_r, grime_g, grime_b = 0.19, 0.18, 0.16
    r_ch = r_ch * (1.0 - 0.72 * grime) + grime_r * (0.72 * grime)
    g_ch = g_ch * (1.0 - 0.72 * grime) + grime_g * (0.72 * grime)
    b_ch = b_ch * (1.0 - 0.72 * grime) + grime_b * (0.72 * grime)

    # Clamp sRGB strictly inside physical PBR bounds [30..240]
    albedo_rgb = np.stack([r_ch, g_ch, b_ch], axis=-1)
    albedo_u8 = np.clip(albedo_rgb * 255.0, 30, 240).astype(np.uint8)
    albedo_img = Image.fromarray(albedo_u8, mode="RGB")

    # 9. Roughness (G channel of ORM) & Metallic (B channel of ORM)
    roughness = (
        0.38
        + 0.11 * (1.0 - spangle_mix)
        + 0.06 * (fine_noise - 0.5)
        + 0.28 * grime
    )
    roughness = np.clip(roughness, 0.24, 0.78)
    roughness_img = Image.fromarray((roughness * 255.0).astype(np.uint8), mode="L")

    metallic = np.clip(0.90 - 0.55 * grime - 0.06 * (1.0 - spangle_mix), 0.25, 0.94)
    metallic_img = Image.fromarray((metallic * 255.0).astype(np.uint8), mode="L")

    # Pack ORM (R=AO, G=Roughness, B=Metallic)
    orm_rgb = np.stack([ao, roughness, metallic], axis=-1)
    orm_img = Image.fromarray(np.clip(orm_rgb * 255.0, 0, 255).astype(np.uint8), mode="RGB")

    # Save PNGs
    albedo_path = TEX_DIR / "vent_metal_x_pattern_albedo.png"
    normal_path = TEX_DIR / "vent_metal_x_pattern_normal.png"
    ao_path = TEX_DIR / "vent_metal_x_pattern_ao.png"
    rough_path = TEX_DIR / "vent_metal_x_pattern_roughness.png"
    metal_path = TEX_DIR / "vent_metal_x_pattern_metallic.png"
    orm_path = TEX_DIR / "vent_metal_x_pattern_orm.png"

    albedo_img.save(albedo_path, format="PNG")
    normal_img.save(normal_path, format="PNG")
    ao_img.save(ao_path, format="PNG")
    roughness_img.save(rough_path, format="PNG")
    metallic_img.save(metal_path, format="PNG")
    orm_img.save(orm_path, format="PNG")

    # Write Godot 4 ORMMaterial3D .tres (no guessed uid://, normal_scale = 0.25, no triplanar, no heightmap)
    tres_text = """[gd_resource type="ORMMaterial3D" load_steps=4 format=3]

[ext_resource type="Texture2D" path="res://assets/materials/vent_metal_x_pattern/textures/vent_metal_x_pattern_albedo.png" id="1_albedo"]
[ext_resource type="Texture2D" path="res://assets/materials/vent_metal_x_pattern/textures/vent_metal_x_pattern_orm.png" id="2_orm"]
[ext_resource type="Texture2D" path="res://assets/materials/vent_metal_x_pattern/textures/vent_metal_x_pattern_normal.png" id="3_normal"]

[resource]
resource_name = "vent_metal_x_pattern"
albedo_texture = ExtResource("1_albedo")
orm_texture = ExtResource("2_orm")
roughness = 1.0
metallic = 1.0
normal_enabled = true
normal_scale = 0.25
normal_texture = ExtResource("3_normal")
uv1_scale = Vector3(1, 1, 1)
"""
    (MAT_DIR / "vent_metal_x_pattern.tres").write_text(tres_text, encoding="utf-8")

    # Also write unbreakable reinforced industrial glass material for vent_room_window_wall_full
    glass_tres = """[gd_resource type="StandardMaterial3D" format=3]

[resource]
resource_name = "vent_reinforced_glass"
transparency = 1
cull_mode = 2
albedo_color = Color(0.55, 0.66, 0.72, 0.24)
metallic = 0.08
roughness = 0.14
"""
    (MAT_DIR / "vent_reinforced_glass.tres").write_text(glass_tres, encoding="utf-8")

    print(f"[vent_metal_x_pattern] Generated textures & .tres in {MAT_DIR}")


if __name__ == "__main__":
    generate_textures()
