# 3D Model & Character Pipeline (`references/models.md`)

Generates non-slop, game-ready 3D assets for BellaSDK (Godot 4.8 / Forward+ / Jolt) using **Local-First Compute** (Nano Banana `image-generator` for 2D plates/references, Blender MCP / procedural `bpy`, and local ComfyUI `--lowvram`), strict separation between **Props**, **Hard-Surface Mechanical**, and **Hero Humans**, **true 3D portrait face reconstruction** (never generic MPFB2 guesses), **layered alpha-hash hair cards** (never plastic clay hair), and ruthless **Dual Cycles + Godot 4.8 QA**.

*(Shared coordinate, art-direction, normal-scale, and Swarm invariants live in `../SKILL.md`.)*

---

## Primary Compute Path: Local-First (`image-generator` + Blender MCP/`bpy` + Local ComfyUI)
All 3D generation, cleanup, baking, and Godot import run locally with zero cloud tunnel disconnects:

1. **2D Concept Plates & References**: Generate orthographic plates, turnarounds, and portrait refs with **Nano Banana (`image-generator`)**.
2. **Standard Props & Hard-Surface Kits**: Use **Blender MCP `search_assets` -> `import_asset`** (CC0) or **procedural `bpy`** (`tools/blender/run.py`).
3. **Bespoke AI 3D Meshes (Local ComfyUI `--lowvram`)**: Run `Hunyuan3D-2` (single-view or pose-matched multi-view) on the local `RTX 4070 8 GB` via `tools/scripts/comfy_3d_gen.py --vram-mode lowvram` (`~/Documents/ComfyUI`).
4. **Local Post-Processing**: Run headless Blender 5.3 cleanup, MPFB2 shrinkwrap, alpha hair-card generation, rigging, Cycles 2K ORM baking (`tools/blender/bake_pbr_orm.py`), and `godot --headless --import --quit` (Godot 4.8).

---

## Asset Class Split (Props vs. Hard-Surface Mechanical vs. Hero Humans — MANDATORY)

### 1. Props & Architecture (`800–3,500` tris)
Pick the cheapest high-fidelity path:
1. **CC0 / Library First (Blender MCP `search_assets` -> `import_asset`)**: Standard real-world props (barrels, crates, furniture, industrial clutter). Scale via `world_bounding_box` and run `postprocess_trellis.py`.
2. **Local ComfyUI AI 3D Gen (`Hunyuan3D-2`)**: Bespoke organic props not found in libraries. Use single-view 3/4 plate unless all multi-view plates share an exact orthographic pose.
3. **Procedural Blender `bpy` (`tools/blender/run.py`)**: Modular architectural kits, walls, pipes, doors, and hard-surface assets requiring exact snap dimensions. For rocks, boulders, and stone/cave walls, use the installed `extra_mesh_objects` extension (`bpy.ops.mesh.add_mesh_rock`, `bpy.ops.mesh.wall_add`) or subdivided displaced meshes.

### 1B. Hard-Surface Mechanical & Multi-Part Assets (`4,000–25,000` tris — Vehicles, Turrets, Carts, Machinery)
> **HARD RULES — ZERO BLOB MESHES / ZERO FLAT BOXES**:
> 1. **Multi-View Reference + Self-Consistency Gate**: Generate hero concept + studio multi-angle turnaround (`front`, `side`, `back`, `3/4`). Visually inspect all views via `read_file` and verify proportions, wheel count, mounts, and silhouette match across angles BEFORE writing Blender code; regenerate any mismatched plate.
> 2. **Pure Procedural `bpy` Bottom-Up Assembly (NOT AI Marching-Cubes Blobs)**: Build from the ground up (`wheels -> axles & suspension -> chassis frame -> body panels -> mounted weapon/rig`). Keep attachable/animatable parts as **separate named GLBs or cleanly pivoted sub-objects** (`TurretBase`, `TurretHead`, `WheelSocket`) aligned to **Godot `-Z` forward / `+Y` up (`+Y` forward / `+Z` up in Blender via `export_yup=True`; rotate raw `-Y` AI meshes `180°` around Z before export)**, ground pivot at `Z = 0` (`Y = 0` in Godot), uniform scale `1.0`.
> 3. **Real Modeled Micro-Geometry + Modifiers + Curves**:
>    - Never rely on flat boxes + cranked normal maps to fake 3D depth. Model real planks with gaps, iron straps, rivets/hex bolts, wheel spokes, tread lugs, cooling-jacket flutes, and recessed viewing slots.
>    - Apply `BEVEL` modifiers (`2–5 mm`, `2` segments, weighted normals / auto-smooth) on all sharp hard-surface edges so corners catch real specular highlights.
>    - Use Blender `Curve` objects (`bevel_depth`) for hoses, pipes, cables, ammo belts, leaf springs, and tow shafts.
> 4. **Blender Shader Nodes + Cycles 2K ORM Bake (Kills "Flat CG Look")**:
>    - Author distinct procedural Blender Principled BSDF materials per surface class (wood, painted gunmetal, scuffed bare steel, oxidized brass) combining 3 spatial frequencies + real roughness contrast (see `references/textures.md`).
>    - Orient UVs along real grain/axis directions (plank length, spoke axis, barrel cylinder) — never leave distorted box projections on hero parts.
>    - Bake per-object 2K Albedo (delit DIFFUSE color-only), OpenGL `+Y` tangent Normal, and packed ORM (`R=AO, G=Roughness, B=Metallic` with Cycles **Ambient Occlusion + Geometry Pointiness** edge wear) via `tools/blender/bake_pbr_orm.py` so bolts, joints, and seams have physical depth without over-cranking normal maps.
>    - Keep close-up baked analytical normal strength in **`0.35–0.55`** (`ShaderNodeNormalMap` / Godot `normal_scale`), NEVER `1.0` fried crunch.
> 5. **Subagent Assembly Split & Mandatory `Render -> Critique -> Fix` Loop**:
>    - Split complex machines into dedicated sub-assemblies (e.g., `chassis`, `wheel`, `turret` + `materials`).
>    - Render multi-angle Cycles previews (3/4 front, 3/4 rear, side ortho, and close-ups of hero joints/mechanisms) -> inspect via `read_file` -> fix proportion, clipping, flatness, or roughness flaws -> re-render before exporting final GLBs. Never ship pass 1 unverified.

### 2. Hero Humans & Realistic Characters (`35,000–60,000` tris)
> **HARD RULES — ZERO EXCEPTIONS**:
> 1. **NO GENERIC MPFB2 GUESS-SCULPTS**: NEVER rely on a stock MPFB2 head + blind Python vertex nudges + flat 2D projection for a hero character's face. You MUST reconstruct true 3D facial geometry from the cropped portrait first.
> 2. **NO PLASTIC CLAY HAIR**: NEVER ship solid marching-cubes AI hair blobs or smooth sculpted clay balloons for Hero Humans. Hair MUST be **layered alpha-hash hair cards** over a recessed matte root core.
> 3. **NO POSE-MISMATCHED MULTI-VIEW**: NEVER pass a side profile with arms down into multi-view 3D alongside an A-pose front/back. Use **single-view front** (cleanest, zero ghost-arm glitches) or **pose-matched front + back A-pose ONLY**.
> 4. **NO LEGACY V1 / LOW-POLY FACE SQUASH**: NEVER use `trellis-community/TRELLIS` (v1) or squash a full-body human onto 1 shared UV sheet.

#### Mandatory 4-Stage Hero Character Pipeline
1. **Stage 1 — Body & Outfit Silhouette (Local ComfyUI `--lowvram`)**:
   - Run **single-view front** (`hunyuan3d_singleview_api.json`) — or **front + back A-pose only** (`hunyuan3d_multiview_api.json`, omitting any mismatched side pose) — to generate the high-res outfit, garments, fur/armor, and boots (`40k–50k` raw tris).
2. **Stage 2 — True 3D Portrait Face Reconstruction -> MPFB2 Topology Transfer (Local ComfyUI + Blender 5.3)**:
   - Tight-crop the high-res front portrait (`ref_detail` / `ref_front`) around head, chin, and neck.
   - Run **Head-Only 3D Reconstruction** via `hunyuan3d_head_portrait_api.json` (`Hunyuan3D-2`, `octree_res=448`, `steps=40`) on local ComfyUI.
   - In headless Blender 5.3:
     - Generate clean quad MPFB2 base head (`tools/blender/build_human_base.py`) preserving **52 ARKit + 6 eyelash blendshapes** and clean eye/mouth cavities.
     - Align landmarks (pupils, nose tip, mouth corners, chin, ears) and **Shrinkwrap / Surface-Deform** the MPFB2 facial surface onto the reconstructed 3D portrait mesh so the **exact 3D skull, orbital depth, nose bridge, cheekbones, lip volume, and jaw contour** match the reference while keeping clean animatable quad topology.
     - Bake **dual-angle (`ref_detail` front + `ref_side` profile) landmark-aligned 2K albedo + micro-pore normal + ORM** (Cycles `DIFFUSE` color-only, delit, zero baked shadows, zero forehead color bands).
     - Seat realistic 2-layer eyes (cornea clearcoat + recessed iris/pupil matching exact reference color, upper eyelid naturally veiling top `15–20%` of iris) and sculpted/card eyelashes & eyebrows.
3. **Stage 3 — Natural Layered Hair Cards (Blender 5.3 + Godot 4.8)**:
   - Delete any solid AI-generated clay hair mass from Stage 1 (keep only as a temporary silhouette guide, then remove/recess).
   - Build **Two-Layer Hair**:
     1. **Recessed Matte Root Core**: Shrunk `5–10 mm` inside the target silhouette, dark root melanin color, `roughness >= 0.85` (prevents scalp gaps).
     2. **Layered Alpha-Hash Hair Cards**: Generate Blender 5.3 Hair Curves / Bezier guide strands following the exact reference parting, curls, buns, and waves -> convert via Geometry Nodes to **tapered UV-mapped ribbon cards** (outer breakup wisps + mid volume layers + soft hairline baby-hair transition cards along the forehead/temples).
   - Texture cards with a **2K multi-clump strand sheet**:
     - `hair_albedo.png` (root-to-tip melanin gradient + per-strand value/hue jitter + **RGB alpha-padding / edge dilation** so transparent background pixels carry dilated strand RGB and mipmaps never bleed black/gray fringes).
     - `hair_alpha.png` (crisp feathered individual strand tips, zero hard polygon edges).
     - `hair_normal.png` (directional strand flow tangent normal, OpenGL `+Y`).
     - `hair_orm.png` (R=root AO, G=roughness `0.48–0.68`, B=metallic `0.0`).
   - Export Godot 4.8 `.gdshader` / `StandardMaterial3D` with **`ALPHA_HASH` + TAA verification** (confirm clean temporal convergence under Forward+ TAA in `lookdev_stage.tscn`; use **`ALPHA_SCISSOR` with `alpha_scissor_threshold = 0.35`** fallback when TAA is disabled or dither shimmer persists), `CULL_DISABLED`, anisotropic specular highlight, and **zero plastic clearcoat**.
4. **Stage 4 — Humanoid Rig, Outfit PBR & Godot 4.8 Export**:
   - Build 27-bone `SkeletonProfileHumanoid` + facial rig (`LeftEye`, `RightEye`, `Jaw`, `Tongue_01/02`), max-4 skin weights, uniform scale `1.0`, facing `+Y` Blender (`-Z` Godot; rotate `-Y` source meshes `180°` around Z before export), feet at `Z = 0` (`Y = 0` Godot). Verify 5-pose deformation strip (`idle_pose_test`).
   - Export multi-slot GLB (`Head 2K` + Forward+ Skin SSS, `Eyes`, `HairCards`, `Outfit 2K–4K` ORM), `asset_manifest.json`, `.tres` materials, and verify `godot --headless --import --quit` exits `0`.

---

## Gate 1 — Tight Engine & Topology Lock (1 Round)
Ask 1 tight round with concrete defaults before sourcing/generating:
1. **Asset Class & Layer**: `Prop (Layer 1/3)` vs `Hard-Surface Mechanical` vs `Hero Human (Layer 2 Player)`.
2. **Compute & Source Strategy**:
   - 2D Plates: `Nano Banana (image-generator)` *(Default)*.
   - Props: `Blender MCP search_assets` | `Procedural bpy` | `Local ComfyUI Hunyuan3D-2 (--lowvram)`.
   - Humans: **4-Stage Hero Pipeline** (Local ComfyUI Body + Tight-Crop Head 3D -> MPFB2 Shrinkwrap + Alpha Hair Cards + Humanoid Rig).
3. **Execution Tier**: `Solo` vs `Swarm` (Hero Builder+Critic or Multi-Prop Batch).
4. **Sub-Mesh & Material Split**: Single manifold (props) vs `--keep-separate --preserve-materials` (multi-slot humans: Head/Eyes/HairCards/Outfit).
5. **Scale & Budgets**:
   - Mandatory `--target-height` in meters (`1.68` hero, `0.9` barrel, `0.45` crate).
   - Tri budget: `800–2,000` static props | `1,500–3,500` interactive | `4,000–25,000` hard-surface mechanical | `35,000–60,000` hero humans.
6. **Material Preset**: `stone | plaster | wood | metal | fabric | wet` (+ Godot 4.8 Forward+ skin SSS + `ALPHA_HASH` hair cards for humans).

Wait for confirmation before Gate 2.

---

## Gate 2 — Concept Plate Prompts (`image-generator`)
*(Skip if user provides reference plates, or when sourcing from Blender MCP `search_assets` / procedural `bpy`.)*

### Anti-Slop Plate Rules
- **NEVER** pass dark spotlight vignettes, floor shadows, perspective wide-angle distortion, or cluttered backgrounds into 3D generators.
- **POSE LOCK**: If generating multi-view turnaround plates, EVERY view (`front`, `side`, `back`) MUST share the exact same limb pose. If side profile differs, **omit side profile** from multi-view 3D and use it ONLY for profile silhouette/UV reference in Blender.

### Template A: Static / Interactive Prop (3/4 View)
```text
Isolated single [OBJECT] asset for 3D modeling, gritty semi-realistic post-Soviet industrial aesthetic, [MATERIALS AND WEAR], centered three-quarter orthographic-style view with zero perspective distortion, clean solid manifold silhouette with chunky readable bevels and zero thin floating wires or loose straps, flat even shadowless diffuse studio lighting, uniform solid #808080 neutral gray background, zero floor plane, zero cast shadows, zero vignette, sharp focus edge-to-edge.
```

### Template C: Humanoid Character Turnaround + Tight Portrait Detail Sheet
Generate orthographic plates (`_front.png`, `_back.png` in identical A-pose, `_side.png` for profile reference) + 1 high-res front portrait (`_detail.png`) locking identical face, hair, and costume:
```text
Full-body character concept turnaround, pure orthographic [front / 90-degree left side profile / back] view, symmetrical standing A-pose with arms angled 45 degrees down from torso and fingers slightly separated, feet hip-width apart facing straight forward, [CHARACTER DESCRIPTION & OUTFIT CMF], flat even shadowless studio lighting, uniform solid #808080 neutral gray background, zero floor shadow, zero perspective distortion, full body centered from head to boots with margin.
```

---

## Gate 3 & 4 — Automated Commands (Local ComfyUI + Blender/Godot)

### Local ComfyUI 3D Generation (`RTX 4070 8 GB --lowvram`)
```bash
# Single-view front body/prop (avoids pose-mismatch glitches)
./.venv/bin/python tools/scripts/comfy_3d_gen.py \
  --front assets/models/<slug>/references/<slug>_ref_front.png \
  --slug <slug> --tri-budget 45000 --target-height 1.68 --vram-mode lowvram
```

### Local Blender 5.3 Head Base & Cycles 2K ORM Bake
```bash
/snap/bin/blender --background --python tools/blender/build_human_base.py -- \
  --output assets/models/<slug>/<slug>_base.glb \
  --save-blend assets/models/<slug>/<slug>_base.blend \
  --name <slug> --gender 0.0 --target-height 1.68

# Bake Cycles 2K ORM + OpenGL +Y normal for procedural hard-surface / outfit materials
/snap/bin/blender --background assets/models/<slug>/<slug>.blend \
  --python tools/blender/bake_pbr_orm.py -- \
  --material <mat_name> --object <mesh_name> \
  --out-dir assets/models/<slug>/textures --slug <slug> \
  --size 2048 --normal-scale 0.45 --build-tres
```

---

## Post-Generation Visual & Technical QA Gate (MANDATORY HARD REJECTS)
Before handoff, verify `assets/models/<slug>/`:

1. **Manifest, Rig & Godot 4.8 Import**: `asset_manifest.json` reports `uv_layers >= 1`, `tri_count <= budget`, non-null `dimensions_m`, and `collision_hint`; `.tres` links valid albedo, ORM, and normal maps; `godot --headless --import --quit` exits `0`.
2. **Offline Cycles 4-Angle Turntable Gate (HARD REJECT)**:
   ```bash
   /snap/bin/blender --background --python tools/blender/render_qa_sheet.py -- \
     turntable --input assets/models/<slug>/<slug>.glb \
     --output /tmp/<slug>_qa_turntable.png
   ```
   **MANDATORY HARD REJECT** for props/architecture/mechanical if ANY of these fail:
   - **Silhouettes**: Missing `2–5 mm` chamfers/bevels on sharp hard-surface edges (razor-sharp 90-degree edges read as CG slop).
   - **Texel Density**: Below `>= 512 px/m` minimum texel density on primary player-facing surfaces.
   - **Geometry / Z-Fighting**: Coplanar overlapping faces causing Z-fighting flicker, inverted normals, or floating sub-parts.
   - **UV / Grain Orientation**: Wood, metal, or concrete grain running sideways/inconsistently across joined faces.
   - **Surface Roughness & Normals**: Plastic/wet specular on matte weathered surfaces, or `NormalMap` strength exceeding `0.25` on derived maps (`0.55` max on baked close-up props).
3. **Hero Human Close-Up Face Likeness & Hair Naturalness Gate (HARD REJECT)**:
   ```bash
   /snap/bin/blender --background --python tools/blender/render_qa_sheet.py -- \
     face --input assets/models/<slug>/<slug>.glb \
     --output /tmp/<slug>_qa_face.png --tile-size 448
   ```
   Compare `/tmp/<slug>_qa_face.png` side-by-side against `<slug>_ref_detail.png` AND `<slug>_ref_side.png` via `read_file`. **MANDATORY HARD REJECT** if ANY of these fail:
   - **Face Likeness**: Does not unmistakably read as the *same person* as `ref_detail` (check eye shape/spacing/iris color, nose bridge/tip in front & profile, lip fullness/cupid's bow, cheekbone & jaw oval contour, freckles/skin warmth, soft natural brows).
   - **Hair Plasticity**: Hair looks like solid sculpted clay/plastic, lacks individual strand alpha-card silhouette breakup, shows dark mipmap fringes (missing RGB alpha-padding), shows a flat forehead headband/cap rim, or clips into the collar/ears.
   - **Seam / Topology**: Black polygon tears, open neck/collar gaps, melted eyes, or collapsed pose deformation.
   Delete `/tmp/<slug>_qa_*.png` after PASS.
4. **In-Engine Godot 4.8 MCP Look-Dev Gate (MANDATORY)**:
   - Open `res://tools/lookdev/lookdev_stage.tscn` via Godot Antigravity MCP, mount `assets/models/<slug>/<slug>.glb` under `AssetMount`, and capture screenshots via `godot_editor_screenshot` across `HERO_34`, `FRONT`, `SIDE`, `BACK` (plus `CLOSEUP_FACE` for hero humans).
   - Verify under Forward+ AgX + SSAO/SSIL: front faces **`-Z`**, base rests on **`Y = 0`**, scale is uniform `1.0`, PBR albedo/roughness/normal response matches target CMF, and hair cards pass `ALPHA_HASH` + TAA check (or `ALPHA_SCISSOR` `0.35` fallback) with zero dither shimmer or dark fringes.
5. **Godot Collision**: Assign shape from `collision_hint` (`BoxShape3D` / `ConvexPolygonShape3D` for dynamic/interactive; never `ConcavePolygonShape3D` on `RigidBody3D`).
