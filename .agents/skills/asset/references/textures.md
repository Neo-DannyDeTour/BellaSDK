# PBR Material & ORM Pipeline (`references/textures.md`)

Generates tileable, physically grounded Godot 4.8 `ORMMaterial3D` materials without perspective warp, baked shadows, macro-tiling checkerboard, or misaligned AI normal maps. Uses a **3-tier zero-Material-Maker stack** (Poly Haven CC0 -> Blender Shader Nodes + Cycles 2K ORM Bake -> AI Synthesis Fallback).

*(Shared normal-scale locks, material safety rules, and Swarm policy live in `../SKILL.md`.)*

---

## Phase 0: Source & Compute Routing (3-Tier Priority)
1. **Tier 1 — Poly Haven CC0 First (Blender MCP — MANDATORY CHECK)**:
   - For standard real-world materials (concrete, brick, plaster, asphalt, wood planks, rusted metal), check **Poly Haven** via Blender MCP `search_assets` first.
   - Real photogrammetry scans have accurate normal/roughness/AO alignment. Target **2K (`2048x2048`)** texture resolution.
2. **Tier 2 — Blender Shader Nodes + Cycles 2K ORM Bake (DEFAULT for custom / structured / mixed materials)**:
   - When Poly Haven has no match or you need custom, structured, stylized, or mixed dielectric+metal surfaces, author a procedural Blender `Principled BSDF` shader node graph and bake via **`tools/blender/bake_pbr_orm.py`**.
   - Produces 100% seamless (or object-UV-aligned) 2K Albedo (delit `DIFFUSE` color-only), analytical **OpenGL `+Y` tangent Normal**, and linear packed **ORM (`R=AO, G=Roughness, B=Metallic`)** with Cycles AO + Pointiness wear. Follow **Phase 1 -> Phase 2A -> Phase 5**.
3. **Tier 3 — Nano Banana (`image-generator`) / Local ComfyUI SDXL Fallback (Organic / Illustrative Only)**:
   - Use `image-generator` (Nano Banana) or local ComfyUI SDXL (`tools/scripts/comfy_pbr_gen.py`, RTX 4070 8 GB `--lowvram`) only when a surface is too organic or illustrative to build procedurally in Blender Shader Nodes.
   - Process outputs through `.agents/skills/asset/scripts/process_pbr.py` (`check-seams`, `blend-seams`, `derive-maps --delight`, `pack-orm`, `build-tres`). Follow **Phase 1 -> Phase 2B -> Phase 3 -> Phase 4 -> Phase 5**.

---

## Phase 1: Tight Surface Grilling (1 Round)
Ask 1 tight round with recommended defaults before authoring or generating:
1. **Taxonomy & Physical Span**: Exact surface + real-world tile size (default: `2m x 2m`, e.g., `weathered post-Soviet poured concrete slab with hairline cracks`).
2. **Material Preset**: `stone | plaster | wood | metal | fabric | wet` (controls roughness curve & normal relief).
3. **Mixed-Material Check**: Single material type vs mixed dielectric+metal (e.g., chipped paint over bare steel — drive `Metallic` socket in Tier 2 or pass explicit `--metallic <mask.png>` in Tier 3).
4. **Shader Mode**: Standard UV (`uv1_scale`) vs `uv1_triplanar` (for walls/floors/terrain — disables heightmap automatically to prevent Godot 4 shader errors).

Wait for confirmation before Phase 2.

---

## Phase 2A: Blender Shader Nodes + Cycles 2K ORM Bake (Tier 2 Default)

### Authoring Procedural Blender Shader Graphs (Anti-Flat, Anti-Fried Rules)
- **3 Spatial Frequencies (Kills "Flat" Look)**: Every procedural node graph MUST combine at least **3 spatial frequencies**:
  1. **Macro** (low-frequency `Noise Texture` / `Voronoi` stains, sun-fade, oil/grime mottling, `scale 2–4`).
  2. **Medium** (structural grain: wood planks/fibers, brick mortar, cast-iron pitting, brushed steel streaks, hammered paint).
  3. **Micro** (fine surface pores/scratches driving **Roughness** breakup more than harsh normal spikes).
- **AO + Pointiness Edge Wear**:
  - Combine `ShaderNodeAmbientOcclusion` (crevice grime darkening + roughness increase) and `ShaderNodeNewGeometry` -> `Pointiness` (subtle exposed-edge paint chips / bare metal reveal on 3D objects) into Base Color, Roughness, and Metallic sockets.
- **Physical Roughness & Metallic Contrast (No Plastic Uniformity)**:
  - Weathered dry wood / plaster / canvas: `roughness 0.78–0.94`, `metallic 0.0`.
  - Painted military/industrial steel: `roughness 0.48–0.74`, `metallic 0.0–0.15` (bare-metal edge chips `roughness 0.25–0.38`, `metallic 0.85–1.0`).
  - Forged / worn bare steel & cast iron: `roughness 0.30–0.55`, `metallic 0.85–0.95`.
  - Tarnished brass / copper: `roughness 0.26–0.48`, `metallic 0.88–0.96`.
- **Controlled Analytical Relief**: Feed `Bump` / `NormalMap` with calibrated amplitude so baked **OpenGL `+Y`** tangent normals stay clean at Godot `normal_scale = 0.35–0.55` (close-up props) or `0.55–0.75` (architecture).
- **Physical Albedo Bounds**: Keep sRGB stops within `30–240` (`0.12–0.90` linear) — never pure black (`0`) or blown white (`255`).

### Headless Cycles 2K ORM Bake (`tools/blender/bake_pbr_orm.py`)
Bakes a `2m x 2m` tileable plane (default) or an existing UV-mapped `--object <name>` into `<slug>_albedo.png` (sRGB, delit), `<slug>_normal.png` (OpenGL `+Y`), and `<slug>_orm.png` (`R=AO, G=Roughness, B=Metallic`), and optionally builds the BellaSDK `.tres`:

```bash
# Tileable 2m x 2m procedural material bake + .tres assembly
/snap/bin/blender --background assets/materials/<slug>/<slug>.blend \
  --python tools/blender/bake_pbr_orm.py -- \
  --material <material_name> \
  --out-dir assets/materials/<slug>/textures \
  --slug <slug> \
  --size 2048 \
  --normal-scale 0.45 \
  --triplanar \
  --build-tres

# Object-specific UV bake (with AO + Pointiness edge wear on a prop mesh)
/snap/bin/blender --background assets/models/<slug>/<slug>.blend \
  --python tools/blender/bake_pbr_orm.py -- \
  --material <material_name> \
  --object <object_name> \
  --out-dir assets/models/<slug>/textures \
  --slug <slug> \
  --size 2048 \
  --normal-scale 0.45 \
  --build-tres
```

Skip Phase 3 and Phase 4 for Tier 2 (procedural tileable graphs and object bakes are natively aligned); inspect baked PNGs via `read_file` and proceed directly to **Phase 5 (QA)**.

---

## Phase 2B: Seamless Flat-Lit Albedo Generation (Tier 3 AI Fallback)

### Anti-Slop Albedo Rules
- **NEVER** accept angled camera perspective, directional sunlight shadows, lens vignette, or high-contrast blown highlights/pure black crevices.
- **Keep sRGB values in physical PBR bounds** (`30–240` sRGB; `process_pbr.py --delight` enforces this).
- **Avoid img2img map hallucination**: Do NOT prompt `image-generator` for `"Generate a normal map"` or `"Generate roughness map"` — diffusion generators misalign pixels and produce noisy normal artifacts. Derive companion maps deterministically in Phase 4.

### Prompt Template A — Nano Banana (`image-generator`, Seamless Ortho)
```text
Seamless tileable PBR albedo texture scan, strict 90-degree top-down flat orthographic camera covering a [2m x 2m] flat surface of [EXACT MATERIAL + WEAR DESCRIPTION], continuous uniform pattern from edge to edge with zero central focal point, flat overcast shadowless diffuse lighting with zero directional shadows and zero ambient occlusion darkening, matte calibrated mid-tone base color avoiding pure black or pure white, sharp edge-to-edge focus, zero perspective tilt, zero vignette.
```

### Prompt Template B — Local ComfyUI SDXL / Flux (Native `--tile` Support)
```text
Create a seamless texture on all sides of [EXACT MATERIAL], flat 90-degree top-down orthographic surface scan covering [2m x 2m], overcast shadowless diffuse lighting, pure PBR albedo --tile
```

Generate 2–4 candidates in `assets/materials/<slug>/textures/` and inspect via `read_file` before Phase 3.

---

## Phase 3: Seam Inspection & Offset Verification (Tier 3)

*(Always pass relative filesystem paths `assets/...` — never `res://` — to Python CLI tools.)*

Run offset wrap test (shifts image `W/2, H/2` so tile edges meet in the center):
```bash
python3 .agents/skills/asset/scripts/process_pbr.py check-seams \
  assets/materials/<slug>/textures/<slug>_albedo.png \
  --save-offset assets/materials/<slug>/textures/<slug>_offset.png
```
Inspect `<slug>_offset.png` with `read_file`:
- **Pass**: Boundary delta `<= 12.0` AND zero visible line/shift in `<slug>_offset.png`.
- **Fail on structured grid** (bricks, tiles, planks, panels): **Do NOT run `blend-seams`** (linear crossfade creates blurry double-bricks). Regenerate or switch to Tier 2 Blender Shader Nodes.
- **Fail on organic noise** (concrete, plaster, dirt, asphalt, rust):
```bash
python3 .agents/skills/asset/scripts/process_pbr.py blend-seams \
  assets/materials/<slug>/textures/<slug>_albedo.png \
  -o assets/materials/<slug>/textures/<slug>_albedo.png \
  --radius 32
```

---

## Phase 4: Delighting & Companion Map Derivation (Tier 3)
Run `derive-maps` with `--delight` and the matching material `--preset`:
```bash
python3 .agents/skills/asset/scripts/process_pbr.py derive-maps \
  assets/materials/<slug>/textures/<slug>_albedo.png \
  --out-dir assets/materials/<slug>/textures \
  --slug <slug> \
  --preset <stone|plaster|wood|metal|fabric|wet> \
  --delight
```
Outputs pixel-aligned `<slug>_albedo.png` (delit + `[30, 240]` sRGB clamped), `<slug>_normal.png` (Godot `+Y` OpenGL via pre-denoised `sigma=0.8` luminance, saturation-damped chroma stain suppression, and multi-scale Scharr gradients), `<slug>_height.png`, `<slug>_ao.png`, and preset-calibrated `<slug>_roughness.png`.

Optional overrides: `--normal-strength <float>`, `--base-roughness <float>`, `--metallic`, `--delight-strength <0.0-1.0>`.

**Mixed-Material Caveat**: Luminance-derived roughness/metallic cannot separate matte rust/paint from bare glossy steel. For mixed surfaces, generate or paint a grayscale `<slug>_metallic.png` mask (white = bare metal, black = dielectric) and pass it to `pack-orm --metallic <mask.png>`.

---

## Phase 5: ORM Packing, `.tres` Assembly & Dual QA Gate

> **Calibrated Normal Scale Rule**:
> - **Tier 3 luminance-derived normals (`derive-maps`)**: **`0.15–0.25`** (default **`0.20`**) — NEVER `1.0`.
> - **Tier 1/2 analytical normals (Poly Haven scans / Blender Cycles bake)**: **`0.35–0.55`** (default **`0.45`**) on close-up props and **`0.55–0.75`** on architectural walls/floors.

```bash
# 1. Pack ORM (Tier 3 only — Tier 2 bake_pbr_orm.py already outputs <slug>_orm.png)
python3 .agents/skills/asset/scripts/process_pbr.py pack-orm \
  --ao assets/materials/<slug>/textures/<slug>_ao.png \
  --roughness assets/materials/<slug>/textures/<slug>_roughness.png \
  --metallic 0.0 \
  --output assets/materials/<slug>/textures/<slug>_orm.png

# 2. Build ORMMaterial3D .tres (skip if Tier 2 used --build-tres)
python3 .agents/skills/asset/scripts/process_pbr.py build-tres \
  --name <slug> \
  --albedo assets/materials/<slug>/textures/<slug>_albedo.png \
  --normal assets/materials/<slug>/textures/<slug>_normal.png \
  --orm assets/materials/<slug>/textures/<slug>_orm.png \
  --normal-scale 0.45 \
  --triplanar \
  --world-triplanar \
  --output assets/materials/<slug>/<slug>.tres
```

### Gate A — Cycles 3D Shader-Ball & Tiling QA (HARD REJECT)
```bash
/snap/bin/blender --background --python tools/blender/render_qa_sheet.py -- \
  pbr --albedo assets/materials/<slug>/textures/<slug>_albedo.png \
  --normal assets/materials/<slug>/textures/<slug>_normal.png \
  --orm assets/materials/<slug>/textures/<slug>_orm.png \
  --output /tmp/<slug>_pbr_qa.png
```
Inspect `/tmp/<slug>_pbr_qa.png` via `read_file`. **MANDATORY HARD REJECT** if ANY fail:
- **Noisy / Fried Normals**: Harsh pixel-level static, inverted relief (wrong `-Y` DirectX normal), or `normal_scale = 1.0` blowout.
- **Low-Contrast / Muddy Albedos**: Washed-out gray-brown mush lacking value separation or below 2K (`2048x2048`) target resolution.
- **Obvious Tiling Seams**: Visible seam lines or repeating dark/bright spots forming a macro checkerboard on the 2x2 tiled plane.
- **Plastic Roughness**: Wet/plastic specular on matte presets (`stone`, `plaster`, `wood`, `fabric`).

### Gate B — Godot 4.8 MCP Grazing-Angle Look-Dev QA (MANDATORY)
- Run `godot --headless --import --quit` (exit `0`).
- Open `res://tools/lookdev/lookdev_stage.tscn` via Godot Antigravity MCP, assign `assets/materials/<slug>/<slug>.tres` to `preview_material` (auto-applies to `ShaderBall` + `4m x 4m` `TileWall`), switch `camera_preset` to `GRAZING_MATERIAL`, and capture via `godot_editor_screenshot`.
- Verify under Forward+ AgX + SSAO/SSIL: zero grazing-angle specular sparkle/aliasing, accurate roughness contrast, zero macro-tiling seams across the 4m wall, and correct OpenGL `+Y` relief direction.
- Delete temporary `*_offset.png` and `/tmp/<slug>_pbr_qa.png` after PASS.
