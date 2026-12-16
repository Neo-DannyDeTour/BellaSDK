---
name: pbr
description: Generates seamless PBR materials (Albedo, Normal, Roughness, Height, AO) and Godot 4 ORMMaterial3D resources via Poly Haven CC0 lookup, Material Maker 1.8 procedural .ptex JSON + CLI export, or flat-lit AI synthesis, with seam verification, ORM channel packing, and 3D shader-ball QA.
metadata:
  icon: texture
---

# PBR Material Generator Skill (`/pbr`)

Generates tileable, physically grounded Godot 4 `ORMMaterial3D` materials without perspective warp, baked shadows, macro-tiling checkerboard, or misaligned AI normal maps.

## Activation
- Slash command: `/pbr`
- Mention: `@pbr`
- Prompt: `create pbr material`, `generate seamless pbr`, `pbr craft`

---

## Execution Tier & Swarm Policy
- **Solo (Default — 1 material)**: 1 agent runs phases + inspects offset wrap and 3D shader-ball QA sheet.
- **Swarm — Material Pack / Biome Set (`>= 3` materials)**:
  - Spawn parallel headless `builder-1..N` (1 material slug per worker) + 1 `critic` (audits `*_offset.png` seam checks and `render_qa_sheet.py pbr` shader-ball renders for macro-tiling repetition, plastic roughness, and value consistency across the set).

---

## Phase 0: Source & Compute Routing (3-Tier Priority)
1. **Tier 1 — Poly Haven CC0 First (Blender MCP — MANDATORY CHECK)**: For standard real-world materials (concrete, brick, plaster, asphalt, wood planks, rusted metal), check **Poly Haven** via Blender MCP `search_assets` first. Real photogrammetry scans have accurate normal/roughness/AO alignment. Target **2K (`2048x2048`)** texture resolution.
2. **Tier 2 — Material Maker 1.8 Procedural `.ptex` (DEFAULT for custom / structured / mixed materials)**: When Poly Haven has no match or you need custom, structured, stylized, or mixed dielectric+metal surfaces, author a procedural `.ptex` JSON node graph and batch-export via `/opt/material-maker/material_maker.x86_64` (`Godot/Godot 4 ORM`, 2K). Produces 100% seamless Albedo, analytical OpenGL `+Y` Normal, packed ORM (`R=AO, G=Roughness, B=Metallic`), and Heightmap, while keeping `<slug>.ptex` editable in the GUI. Follow **Phase 1 -> Phase 2A -> Phase 5**.
3. **Tier 3 — AI Image Synthesis Fallback (Organic / Illustrative Only)**: Use Colab-First SDXL (`colab-proxy-mcp` -> `tools/colab/bellasdk_3d_worker.ipynb` / `tools/colab/colab_comfy_runner.py`, local RTX 4070 `tools/scripts/comfy_pbr_gen.py` fallback) or `image-generator` only when a surface is too organic or illustrative to model procedurally. Follow **Phase 1 -> Phase 2B -> Phase 3 -> Phase 4 -> Phase 5**.

---

## Phase 1: Tight Surface Grilling (1 Round)
Ask 1 tight round with recommended defaults before generating images:
1. **Taxonomy & Physical Span**: Exact surface + real-world tile size (default: `2m x 2m`, e.g., `weathered post-Soviet poured concrete slab with hairline cracks`).
2. **Material Preset**: `stone | plaster | wood | metal | fabric | wet` (controls roughness curve & normal relief).
3. **Mixed-Material Check**: Single material type vs mixed dielectric+metal (e.g., chipped paint over bare steel — requires explicit metallic mask in Phase 5).
4. **Shader Mode**: Standard UV (`uv1_scale`) vs `uv1_triplanar` (for walls/floors/terrain — disables heightmap automatically to prevent shader errors).

Wait for confirmation before Phase 2.

---

## Phase 2A: Material Maker 1.8 `.ptex` Procedural Authoring & CLI Export (Tier 2 Default)

### Authoring `.ptex` Node Graphs (Anti-Flat, Anti-Fried Rules)
- **Verify exact 1.8 node schemas first**: Read `/opt/material-maker/nodes/<node>.mmg` (e.g., `material.mmg`, `bricks.mmg`, `fbm2.mmg`, `voronoi.mmg`, `normal_map2.mmg`, `occlusion2.mmg`, `blend2.mmg`, `colorize.mmg`, `tones_step.mmg`) and reference graphs in `/opt/material-maker/examples/*.ptex` so `type`, `parameters`, and `connections` port indices match Material Maker `1.8` exactly.
- **Multi-Frequency Layering (Kills "Flat" Look)**: Every material graph MUST combine at least **3 spatial frequencies**:
  1. **Macro** (low-frequency `fbm2` stains, sun-fade, oil/grime mottling, `scale 2–4`).
  2. **Medium** (structural grain: wood planks/fibers, cast-iron pitting, brushed steel streaks, hammered paint).
  3. **Micro** (fine surface pores/scratches driving **roughness breakup** more than harsh normal spikes).
- **Physical Roughness & Metallic Contrast (No Plastic Uniformity)**:
  - Weathered dry wood / plaster / canvas: `roughness 0.78–0.94`, `metallic 0.0`.
  - Painted military/industrial steel: `roughness 0.48–0.74`, `metallic 0.0–0.15` (with bare-metal edge chips `roughness 0.25–0.38`, `metallic 0.85–1.0`).
  - Forged / worn bare steel & cast iron: `roughness 0.30–0.55`, `metallic 0.85–0.95`.
  - Tarnished brass / copper: `roughness 0.26–0.48`, `metallic 0.88–0.96`.
- **Controlled Analytical Relief (Kills "Too Much Normal Strength")**: Drive `normal_map2` with `strength` in **`0.35–0.55`** (never noisy white noise at `>= 1.5`), using OpenGL format. Let roughness breakup + real modeled geometry + Cycles AO/edge-wear bake carry surface richness instead of cranking normals.
- **Save editable source**: Write the graph to `assets/materials/<slug>/<slug>.ptex` and keep it in the repo so the user can open and tweak it directly in Material Maker GUI.
- **Physical PBR bounds**: Keep albedo stops within `0.12–0.90` linear (`~30–240` sRGB) and feed Albedo, Metallic, Roughness, Ambient Occlusion, Normal, and Depth into the root `Material` node (`type: "material"`).

### Headless CLI Export (`Godot/Godot 4 ORM`, 2K)
> **CLI Gotchas**:
> - Always use `--target` (NEVER `-t`; Godot intercepts `-t` as `--always-on-top`).
> - Pass **absolute paths** (`$(pwd)/assets/...`) because Material Maker resolves relative paths against `/opt/material-maker`.
> - Wrap in `timeout 30` because `mm_renderer`'s background thread can linger after printing `Done` (note: `/opt/material-maker/override.cfg` + `parse_args_fixed.gd` patches upstream 1.8 startup race `#1506`).

```bash
mkdir -p assets/materials/<slug>/textures
timeout 30 /opt/material-maker/material_maker.x86_64 \
  --export-material \
  --target "Godot/Godot 4 ORM" \
  --size 2048 \
  -o "$(pwd)/assets/materials/<slug>/textures" \
  "$(pwd)/assets/materials/<slug>/<slug>.ptex"

# Discard Material Maker's default .tres (uses relative paths + heightmap_enabled=true)
# and assemble the BellaSDK-compliant .tres via process_pbr.py in Phase 5.
rm -f assets/materials/<slug>/textures/<slug>.tres
```
Outputs `2048x2048` `<slug>_albedo.png`, `<slug>_normal.png`, `<slug>_orm.png` (`R=AO, G=Roughness, B=Metallic`), and `<slug>_heightmap.png`.

Skip Phase 3 (procedural graphs are natively seamless) and Phase 4 (`derive-maps` not needed); inspect exported PNGs via `read_file` and proceed directly to **Phase 5 (`build-tres` + 3D Shader-Ball QA)**.

---

## Phase 2B: Seamless Flat-Lit Albedo Generation (Tier 3 AI Fallback)

### Anti-Slop Albedo Rules
- **NEVER** accept angled camera perspective, directional sunlight shadows, lens vignette, or high-contrast blown highlights/pure black crevices.
- **Keep sRGB values in physical PBR bounds** (`30–240` sRGB; `process_pbr.py --delight` enforces this).
- **Avoid img2img map hallucination**: Do NOT prompt `image-generator` for `"Generate a normal map"` or `"Generate roughness map"` — diffusion generators misalign pixels and produce noisy normal artifacts. Derive companion maps deterministically in Phase 4 (or bake/mask in Blender for mixed materials).

### Prompt Template A — `image-generator` (Natural-Language Seamless Ortho)
```text
Seamless tileable PBR albedo texture scan, strict 90-degree top-down flat orthographic camera covering a [2m x 2m] flat surface of [EXACT MATERIAL + WEAR DESCRIPTION], continuous uniform pattern from edge to edge with zero central focal point, flat overcast shadowless diffuse lighting with zero directional shadows and zero ambient occlusion darkening, matte calibrated mid-tone base color avoiding pure black or pure white, sharp edge-to-edge focus, zero perspective tilt, zero vignette.
```

### Prompt Template B — Flux / Midjourney / SDXL (Native `--tile` Support)
```text
Create a seamless texture on all sides of [EXACT MATERIAL], flat 90-degree top-down orthographic surface scan covering [2m x 2m], overcast shadowless diffuse lighting, pure PBR albedo --tile
```

Generate 2–4 candidates in `assets/materials/<slug>/textures/` and inspect via `read_file` before Phase 3.

---

## Phase 3: Seam Inspection & Offset Verification

*(Always pass relative filesystem paths `assets/...` — never `res://` — to Python CLI tools.)*

Run offset wrap test (shifts image `W/2, H/2` so tile edges meet in the center):
```bash
python3 .agents/skills/pbr/scripts/process_pbr.py check-seams \
  assets/materials/<slug>/textures/<slug>_albedo.png \
  --save-offset assets/materials/<slug>/textures/<slug>_offset.png
```
Inspect `<slug>_offset.png` with `read_file`:
- **Pass**: Boundary delta `<= 12.0` AND zero visible line/shift in `<slug>_offset.png`.
- **Fail on structured grid** (bricks, tiles, planks, panels): **Do NOT run `blend-seams`** (linear crossfade creates blurry double-bricks). Regenerate or crop to clean repeating motif.
- **Fail on organic noise** (concrete, plaster, dirt, asphalt, rust):
```bash
python3 .agents/skills/pbr/scripts/process_pbr.py blend-seams \
  assets/materials/<slug>/textures/<slug>_albedo.png \
  -o assets/materials/<slug>/textures/<slug>_albedo.png \
  --radius 32
```

---

## Phase 4: Delighting & Companion Map Derivation
Run `derive-maps` with `--delight` and the matching material `--preset`:
```bash
python3 .agents/skills/pbr/scripts/process_pbr.py derive-maps \
  assets/materials/<slug>/textures/<slug>_albedo.png \
  --out-dir assets/materials/<slug>/textures \
  --slug <slug> \
  --preset <stone|plaster|wood|metal|fabric|wet> \
  --delight
```
Outputs pixel-aligned `<slug>_albedo.png` (delit + `[30, 240]` sRGB clamped), `<slug>_normal.png` (Godot `+Y` OpenGL via pre-denoised `sigma=0.8` luminance, saturation-damped chroma stain suppression, and multi-scale Scharr gradients `sigma=0.8 @ 0.45 + sigma=2.5 @ 0.55` scaled by `eff_norm * 1.4`), `<slug>_height.png`, `<slug>_ao.png`, and preset-calibrated `<slug>_roughness.png`.

Optional overrides: `--normal-strength <float>`, `--base-roughness <float>`, `--metallic`, `--delight-strength <0.0-1.0>`.

**Mixed-Material Caveat**: Luminance-derived roughness/metallic cannot separate matte rust/paint from bare glossy steel. For mixed surfaces, generate or paint a grayscale `<slug>_metallic.png` mask (white = bare metal, black = dielectric) and pass it to `pack-orm --metallic <mask.png>`.

---

## Phase 5: Godot 4 ORM Packing, `.tres` Assembly & 3D Shader-Ball QA

> **Calibrated Normal Scale Rule**:
> - **Tier 3 luminance-derived normals (`derive-maps`)**: Keep `normal_scale` in **`0.15–0.25`** (default **`0.20`**) — **NEVER** ship `normal_scale = 1.0` on derived maps (causes harsh black/white micro-grain and fried specular edges).
> - **Tier 1/2 analytical normals (Material Maker `.ptex` / Poly Haven scans)**: Keep **`0.35–0.55`** (default **`0.45`**) on close-up hero props and **`0.55–0.75`** on architectural walls/floors (avoid `1.0` unless map amplitude was intentionally low).

```bash
# 1. Pack ORM (Tier 3 only — skip for Material Maker Tier 2, which already exports <slug>_orm.png)
python3 .agents/skills/pbr/scripts/process_pbr.py pack-orm \
  --ao assets/materials/<slug>/textures/<slug>_ao.png \
  --roughness assets/materials/<slug>/textures/<slug>_roughness.png \
  --metallic 0.0 \
  --output assets/materials/<slug>/textures/<slug>_orm.png

# 2. Build ORMMaterial3D .tres (--normal-scale 0.45 for close-up Material Maker/Poly Haven props, 0.20 for derived AI; add --triplanar or --world-triplanar for walls/floors; omit --height unless parallax needed)
python3 .agents/skills/pbr/scripts/process_pbr.py build-tres \
  --name <slug> \
  --albedo assets/materials/<slug>/textures/<slug>_albedo.png \
  --normal assets/materials/<slug>/textures/<slug>_normal.png \
  --orm assets/materials/<slug>/textures/<slug>_orm.png \
  --normal-scale 0.45 \
  --triplanar \
  --world-triplanar \
  --output assets/materials/<slug>/<slug>.tres
```

### Mandatory 3D Shader-Ball & Tiling QA (HARD REJECT GATES)
Render a 2x2 tiled plane + shader ball sphere (or inspect via Blender MCP `look`) and view via `read_file`:
```bash
/snap/bin/blender --background --python tools/blender/render_qa_sheet.py -- \
  pbr --albedo assets/materials/<slug>/textures/<slug>_albedo.png \
  --normal assets/materials/<slug>/textures/<slug>_normal.png \
  --orm assets/materials/<slug>/textures/<slug>_orm.png \
  --output /tmp/<slug>_pbr_qa.png
```
**MANDATORY HARD REJECT** if ANY of these fail:
- **Noisy / Fried Normals**: Harsh pixel-level static, inverted relief, or `normal_scale = 1.0` blowout on derived maps.
- **Low-Contrast / Muddy Albedos**: Washed-out gray-brown mush lacking material value separation or below 2K (`2048x2048`) target resolution.
- **Obvious Tiling Seams**: Visible seam lines or repeating spots creating a macro checkerboard on the 2x2 tiled plane.
- **Plastic Roughness**: Specular looks wet/plastic on matte presets (`stone`, `plaster`, `wood`, `fabric`).

Delete `/tmp/<slug>_pbr_qa.png` after pass.

---

## BellaSDK Engine Integration Rules
1. Never combine `heightmap_enabled = true` with `uv1_triplanar = true` (`build-tres` blocks this for both `--triplanar` and `--world-triplanar`).
2. Never ship `normal_scale = 1.0` on luminance-derived AI maps (`0.15–0.25`, default `0.20`); analytical Material Maker / Poly Haven normals use `0.35–0.55` on close-up props (default `0.45`) and `0.55–0.75` on architecture.
3. Never `.duplicate()` materials at runtime; use `MaterialCache` or `set_instance_shader_parameter()`.
4. Delete temporary `*_offset.png` and `/tmp/*_qa.png` previews after verification.
