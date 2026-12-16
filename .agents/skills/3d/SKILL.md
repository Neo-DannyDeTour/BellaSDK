---
name: 3d
description: Generates game-ready 3D models and Godot 4 ORM/hair-card materials via Colab-First GPU offload (colab-proxy-mcp + Drive cache for Hunyuan3D-2/2.1, TRELLIS.2, Hi3DGen), tight-crop 3D head likeness reconstruction + MPFB2 shrinkwrap, layered alpha-hash hair cards, headless Blender 5.3 cleanup/rigging, and strict Swarm Visual Critic QA.
metadata:
  icon: box
---

# 3D Asset Generator Skill (`/3d`)

Generates non-slop, game-ready 3D assets for BellaSDK (Godot 4.7.1 / Forward+ / Jolt) using **Colab-First GPU Offload** (`colab-proxy-mcp`), strict separation between **Props** and **Hero Humans**, **true 3D portrait face reconstruction** (never generic MPFB2 guesses), **layered alpha-hash hair cards** (never plastic clay hair), and ruthless **Visual Critic QA**.

## Activation
- Slash command: `/3d`
- Mention: `@3d`
- Prompt: `generate 3d model`, `create 3d prop`, `create 3d character`, `trellis generate`

---

## Default Art Direction Lock
Unless user specifies an override tag (`stylized`, `plush`, `retro`), enforce **Gritty Semi-Realistic / Post-Soviet Industrial Gothic**:
- Grounded physical proportions, believable industrial/worn CMF, weathered matte-to-scuffed surfaces.
- Avoid neon emissive clutter, plastic gloss, clay hair blobs, floating bits, or generic uncanny faces.
- **Blender NormalMap Strength Lock**: Keep `ShaderNodeNormalMap` `Strength` in **`0.15–0.25`** (default **`0.22`**) for derived AI normal maps, and **`0.35–0.55`** (default **`0.45`**) for Material Maker / baked analytical normal maps on close-up props. Never leave `Strength = 0.85–1.0` on noisy/derived maps.

---

## Primary Compute Path: Colab-First via `colab-proxy-mcp`
Local laptop GPU (`RTX 4070 8 GB`) is **offline fallback only** for heavy 3D AI inference. Always prefer Google Colab GPU (`T4 16 GB` / `L4 24 GB` / `A100 40–80 GB`) first:

1. **Connect via MCP**: Call `colab-proxy-mcp` -> `open_colab_browser_connection` to attach directly to the user's Colab session and unlock live notebook editing/execution tools.
2. **Run Headless Worker**: Open/run `tools/colab/bellasdk_3d_worker.ipynb` (backed by `tools/colab/colab_comfy_runner.py`):
   - Mounts Google Drive weight cache at `/content/drive/MyDrive/BellaSDK_Cache/` (weights download once and persist across sessions).
   - Auto-selects GPU tier:
     - **T4 (16 GB)**: `--lowvram`, `Hunyuan3D-2` shape (`octree_res=320–384`), `Hi3DGen` geometry, `SDXL` PBR.
     - **L4 (24 GB) / A100 (40–80 GB)**: `--normalvram` / `--highvram`, full `Hunyuan3D-2.1` (Shape + PBR Paint), `TRELLIS.2` (O-Voxel PBR + geometry), `Hi3DGen` high-res (`octree_res=448–512`).
   - Runs ComfyUI headless on Colab loopback `127.0.0.1:8188` (no public WebUI tunnel needed -> avoids Colab Free tier tunnel disconnects).
3. **Pull Outputs to Local Repo**:
   - **Preferred (Zero-Tunnel)**: Save raw `.glb` / `.png` outputs to `/content/drive/MyDrive/BellaSDK_Cache/outputs/<slug>/` and pull directly into `assets/models/<slug>/` via the `gdrive` plugin/CLI (or unpack `<slug>_bundle.json` via `python3 tools/scripts/colab_asset_sync.py ingest <slug>_bundle.json`).
   - **Optional Tunnel Mode**: Enable Cell 7 (`cloudflared`) in `bellasdk_3d_worker.ipynb` and run `tools/scripts/comfy_3d_gen.py --url https://<tunnel>.trycloudflare.com ...` (downloads via HTTP `/view`).
4. **Local Post-Processing**: Run fast headless Blender 5.3 cleanup, MPFB2 shrinkwrap, alpha hair-card generation, rigging, ORM baking, and Godot 4.7.1 `--import --quit` locally.

---

## Asset Class Split (Props vs. Hard-Surface Mechanical vs. Hero Humans — MANDATORY)

### 1. Props & Architecture (`800–3,500` tris)
Pick the cheapest high-fidelity path:
1. **CC0 / Library First (Blender MCP `search_assets` -> `import_asset`)**: Standard real-world props (barrels, crates, furniture, industrial clutter). Scale via `world_bounding_box` and run `postprocess_trellis.py`.
2. **Colab AI 3D Gen (`Hunyuan3D-2 / 2.1`, `TRELLIS.2`, or `Hi3DGen`)**: Bespoke organic props not found in libraries. Use single-view 3/4 plate unless all multi-view plates share an exact orthographic pose.
3. **Procedural Blender `bpy` (`tools/blender/run.py`)**: Modular architectural kits, walls, pipes, doors, and hard-surface assets requiring exact snap dimensions. For rocks, boulders, and stone/cave walls, use the installed `extra_mesh_objects` extension (`bpy.ops.mesh.add_mesh_rock`, `bpy.ops.mesh.wall_add`) or subdivided displaced meshes.

### 1B. Hard-Surface Mechanical & Multi-Part Assets (`4,000–25,000` tris — Vehicles, Turrets, Carts, Machinery)
> **HARD RULES — ZERO BLOB MESHES / ZERO FLAT BOXES**:
> 1. **Multi-View Reference + Self-Consistency Gate**: Generate hero concept + studio multi-angle turnaround (`front`, `side`, `back`, `3/4`). Visually inspect all views via `read_file` and verify proportions, wheel count, mounts, and silhouette match across angles BEFORE writing Blender code; regenerate any mismatched plate.
> 2. **Pure Procedural `bpy` Bottom-Up Assembly (NOT AI Marching-Cubes Blobs)**: Build from the ground up (`wheels -> axles & suspension -> chassis frame -> body panels -> mounted weapon/rig`). Keep attachable/animatable parts as **separate named GLBs or cleanly pivoted sub-objects** (`TurretBase`, `TurretHead`, `WheelSocket`) aligned to Godot `+Z` forward / `+Y` up.
> 3. **Real Modeled Micro-Geometry + Modifiers + Curves**:
>    - Never rely on flat boxes + cranked normal maps to fake 3D depth. Model real planks with gaps, iron straps, rivets/hex bolts, wheel spokes, tread lugs, cooling-jacket flutes, and recessed viewing slots.
>    - Apply `BEVEL` modifiers (`2–5 mm`, `2` segments, weighted normals / auto-smooth) on all sharp hard-surface edges so corners catch real specular highlights.
>    - Use Blender `Curve` objects (`bevel_depth`) for hoses, pipes, cables, ammo belts, leaf springs, and tow shafts.
> 4. **Material Maker `1.8` PBR + Cycles AO/Curvature Wear Bake (Kills "Flat CG Look")**:
>    - Author distinct Material Maker `.ptex` materials per surface class (wood, painted gunmetal, scuffed bare steel, oxidized brass) with real roughness contrast.
>    - Orient UVs along real grain/axis directions (plank length, spoke axis, barrel cylinder) — never leave distorted box projections on hero parts.
>    - Bake per-object **Cycles Ambient Occlusion + Pointiness (Edge Wear)** in Blender and composite cavity dirt + subtle corner wear into the final 2K Albedo & ORM maps so bolts, joints, and seams have physical depth without over-cranking normal maps.
>    - Keep close-up analytical normal strength in **`0.35–0.55`** (`ShaderNodeNormalMap` / Godot `normal_scale`), NEVER `1.0` fried crunch.
> 5. **Subagent Assembly Split & Mandatory `Render -> Critique -> Fix` Loop**:
>    - Split complex machines into dedicated sub-assemblies (e.g., `chassis`, `wheel`, `turret` + `materials`).
>    - Render multi-angle Cycles previews (3/4 front, 3/4 rear, side ortho, and close-ups of hero joints/mechanisms) -> inspect via `read_file` -> fix proportion, clipping, flatness, or roughness flaws -> re-render before exporting final GLBs. Never ship pass 1 unverified.

### 2. Hero Humans & Realistic Characters (`35,000–60,000` tris)
> **HARD RULES — ZERO EXCEPTIONS**:
> 1. **NO GENERIC MPFB2 GUESS-SCULPTS**: NEVER rely on a stock MPFB2 head + blind Python vertex nudges + flat 2D projection for a hero character's face. You MUST reconstruct true 3D facial geometry from the cropped portrait first.
> 2. **NO PLASTIC CLAY HAIR**: NEVER ship solid marching-cubes AI hair blobs or smooth sculpted clay balloons for Hero Humans. Hair MUST be **layered alpha-hash hair cards** over a recessed matte root core.
> 3. **NO POSE-MISMATCHED MULTI-VIEW**: NEVER pass a side profile with arms down into multi-view 3D alongside an A-pose front/back. Use **single-view front** (cleanest, zero ghost-arm glitches) or **pose-matched front + back A-pose ONLY**.
> 4. **NO LEGACY V1 / LOW-POLY FACE SQUASH**: NEVER use `trellis-community/TRELLIS` (v1) or squash a full-body human onto 1 shared UV sheet. Always pass `--no-v1-fallback` to `trellis_asset_gen.py`.

#### Mandatory 4-Stage Hero Character Pipeline
1. **Stage 1 — Body & Outfit Silhouette (Colab GPU)**:
   - Run **single-view front** (`hunyuan3d_singleview_api.json` or `TRELLIS.2` on L4/A100) — or **front + back A-pose only** (`hunyuan3d_multiview_api.json`, omitting any mismatched side pose) — to generate the high-res outfit, garments, fur/armor, and boots (`40k–50k` raw tris).
2. **Stage 2 — True 3D Portrait Face Reconstruction -> MPFB2 Topology Transfer (Colab GPU + Blender 5.3)**:
   - Tight-crop the high-res front portrait (`ref_detail` / `ref_front`) around head, chin, and neck.
   - Run **Colab Head-Only 3D Reconstruction** using the strongest available workflow:
     - **Primary**: `hunyuan3d_head_portrait_api.json` (`Hunyuan3D-2 / 2.1`, `octree_res=448`, `steps=40`) OR **`Hi3DGen`** (normal-bridging micro-detail for eyelids, nose bridge, philtrum, lips) OR **`TRELLIS.2`** (joint O-Voxel geometry + PBR on L4/A100).
     - **Photoreal Upgrade (optional)**: `MICA` / `HRN` (FLAME 3D face reconstruction) when MPI FLAME weights are cached in Drive.
   - In headless Blender 5.3:
     - Generate clean quad MPFB2 base head (`tools/blender/build_human_base.py`) preserving **52 ARKit + 6 eyelash blendshapes** and clean eye/mouth cavities.
     - Align landmarks (pupils, nose tip, mouth corners, chin, ears) and **Shrinkwrap / Surface-Deform** the MPFB2 facial surface onto the reconstructed 3D portrait mesh so the **exact 3D skull, orbital depth, nose bridge, cheekbones, lip volume, and jaw contour** match the reference while keeping clean animatable quad topology.
     - Bake **dual-angle (`ref_detail` front + `ref_side` profile) landmark-aligned 2K albedo + micro-pore normal + ORM** (Cycles `DIFFUSE` color-only, delit, zero baked shadows, zero forehead color bands).
     - Seat realistic 2-layer eyes (cornea clearcoat + recessed iris/pupil matching exact reference color, upper eyelid naturally veiling top `15–20%` of iris) and sculpted/card eyelashes & eyebrows.
3. **Stage 3 — Natural Layered Hair Cards (Blender 5.3 + Godot 4.7.1)**:
   - Delete any solid AI-generated clay hair mass from Stage 1 (keep only as a temporary silhouette guide, then remove/recess).
   - Build **Two-Layer Hair**:
     1. **Recessed Matte Root Core**: Shrunk `5–10mm` inside the target silhouette, dark root melanin color, `roughness >= 0.85` (prevents scalp gaps).
     2. **Layered Alpha-Hash Hair Cards**: Generate Blender 5.3 Hair Curves / Bezier guide strands following the exact reference parting, curls, buns, and waves -> convert via Geometry Nodes to **tapered UV-mapped ribbon cards** (outer breakup wisps + mid volume layers + soft hairline baby-hair transition cards along the forehead/temples).
   - Texture cards with a **2K multi-clump strand sheet**:
     - `hair_albedo.png` (root-to-tip melanin gradient + per-strand value/hue jitter)
     - `hair_alpha.png` (crisp feathered individual strand tips, zero hard polygon edges)
     - `hair_normal.png` (directional strand flow tangent normal)
     - `hair_orm.png` (R=root AO, G=roughness `0.48–0.68`, B=metallic `0.0`)
   - Export Godot 4 `.gdshader` / `StandardMaterial3D` with `ALPHA_HASH` (or `ALPHA_SCISSOR` + `alpha_scissor_threshold = 0.35`), `CULL_DISABLED`, anisotropic specular highlight, and **zero plastic clearcoat**.
4. **Stage 4 — Humanoid Rig, Outfit PBR & Godot 4.7.1 Export**:
   - Build 27-bone `SkeletonProfileHumanoid` + facial rig (`LeftEye`, `RightEye`, `Jaw`, `Tongue_01/02`), max-4 skin weights, verify 5-pose deformation strip (`idle_pose_test`).
   - Export multi-slot GLB (`Head 2K` + Forward+ Skin SSS, `Eyes`, `HairCards`, `Outfit 2K–4K` ORM), `asset_manifest.json`, `.tres` materials, and verify `godot --headless --import --quit` exits `0`.

---

## Execution Tier & Swarm Policy
- **Solo (Default — single simple prop)**: 1 agent runs pipeline + self-checks 4-angle QA sheet (`render_qa_sheet.py turntable`).
- **Swarm — Hero Asset / Character (Builder + Visual Critic)**:
  - Spawn `builder` (owns Colab offload + Blender assembly/hair cards/rig) + `critic` (read-only visual & technical QA).
  - **Hard Rule**: Live Blender MCP (`execute_blender_code` / `look`) shares 1 viewport. Never run 2 workers against live Blender MCP concurrently; run parallel workers headless.
  - **Hard Rule**: Never run 2 GPU generation jobs concurrently on the same Colab runtime or local `RTX 4070 8 GB`.

---

## Gate 1 — Tight Engine & Topology Lock (1 Round)
Ask 1 tight round with concrete defaults before sourcing/generating:
1. **Asset Class & Layer**: `Prop (Layer 1/3)` vs `Hero Human (Layer 2 Player)`.
2. **Compute & Source Strategy**:
   - Compute: `Colab-First (colab-proxy-mcp)` *(Default)* vs `Local Offline (RTX 4070 8 GB)`.
   - Props: `Blender MCP search_assets` | `Colab Hunyuan3D-2.1 / TRELLIS.2 / Hi3DGen` | `Procedural bpy`.
   - Humans: **4-Stage Hero Pipeline** (Colab Body + Tight-Crop Head 3D -> MPFB2 Shrinkwrap + Alpha Hair Cards + Humanoid Rig).
3. **Execution Tier**: `Solo` vs `Swarm` (Hero Builder+Critic or Multi-Prop Batch).
4. **Sub-Mesh & Material Split**: Single manifold (props) vs `--keep-separate --preserve-materials` (multi-slot humans: Head/Eyes/HairCards/Outfit).
5. **Scale & Budgets**:
   - Mandatory `--target-height` in meters (`1.68` hero, `0.9` barrel, `0.45` crate).
   - Tri budget: `800–2,000` static props | `1,500–3,500` interactive | `35,000–60,000` hero humans.
6. **Material Preset**: `stone | plaster | wood | metal | fabric | wet` (+ Godot 4 Forward+ skin SSS + `ALPHA_HASH` hair cards for humans).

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

## Gate 3 & 4 — Automated Commands (Colab + Local Blender/Godot)

### Colab-First ComfyUI / 3D Generation (`colab-proxy-mcp` + `tools/colab/`)
```bash
# Inside Colab runtime (executed via colab-proxy-mcp notebook cells):
# 1. Inspect GPU tier & sync Drive cache
python3 tools/colab/colab_comfy_runner.py info
python3 tools/colab/colab_comfy_runner.py setup --cache-root /content/drive/MyDrive/BellaSDK_Cache

# 2. Generate body/prop (single-view front avoids pose-mismatch glitches)
python3 tools/colab/colab_comfy_runner.py run-3d \
  --workflow hunyuan3d_singleview_api.json \
  --front /content/inputs/<slug>_ref_front.png \
  --slug <slug>_body

# 3. Generate high-res tight-crop head for MPFB2 shrinkwrap
python3 tools/colab/colab_comfy_runner.py run-3d \
  --workflow hunyuan3d_head_portrait_api.json \
  --front /content/inputs/<slug>_head_crop.png \
  --slug <slug>_head
```

### Local ComfyUI Fallback or Remote Tunnel (`--url`)
```bash
# Remote Colab tunnel mode (downloads raw GLB via HTTP /view, runs local Blender cleanup)
./.venv/bin/python tools/scripts/comfy_3d_gen.py \
  --url https://<tunnel-id>.trycloudflare.com \
  --front assets/models/<slug>/references/<slug>_ref_front.png \
  --slug <slug> --tri-budget 45000 --target-height 1.68

# Local offline fallback (RTX 4070 8 GB, --lowvram)
./.venv/bin/python tools/scripts/comfy_3d_gen.py \
  --front assets/models/<slug>/references/<slug>_ref_front.png \
  --slug <slug> --tri-budget 45000 --target-height 1.68 --vram-mode lowvram
```

### Local Blender 5.3 Head Base & Cleanup
```bash
/snap/bin/blender --background --python tools/blender/build_human_base.py -- \
  --output assets/models/<slug>/<slug>_base.glb \
  --save-blend assets/models/<slug>/<slug>_base.blend \
  --name <slug> --gender 0.0 --target-height 1.68
```

---

## Post-Generation Visual & Technical QA Gate (MANDATORY HARD REJECTS)
Before handoff, verify `assets/models/<slug>/`:
1. **Manifest, Rig & Godot Import**: `asset_manifest.json` reports `uv_layers >= 1`, `tri_count <= budget`, non-null `dimensions_m`, and `collision_hint`; `.tres` links valid albedo, ORM, and normal maps; `godot --headless --import --quit` exits `0`.
2. **4-Angle Turntable Check & Hard-Surface / Prop Quality Gate (HARD REJECT)**:
   ```bash
   /snap/bin/blender --background --python tools/blender/render_qa_sheet.py -- \
     turntable --input assets/models/<slug>/<slug>.glb \
     --output /tmp/<slug>_qa_turntable.png
   ```
   **MANDATORY HARD REJECT** for props/architecture if ANY of these fail:
   - **Silhouettes**: Missing `2–5 mm` chamfers/bevels on sharp hard-surface edges (razor-sharp 90-degree edges read as CG slop).
   - **Texel Density**: Below `>= 512 px/m` minimum texel density on primary player-facing surfaces.
   - **Geometry / Z-Fighting**: Coplanar overlapping faces causing Z-fighting flicker, inverted normals, or floating sub-parts.
   - **UV / Grain Orientation**: Wood, metal, or concrete grain running sideways/inconsistently across joined faces.
   - **Surface Roughness & Normals**: Plastic/wet specular on matte weathered surfaces, or `NormalMap` strength exceeding `0.25` on derived maps (`0.45` max on baked high-to-low scans).
3. **Hero Human Close-Up Face Likeness & Hair Naturalness Gate (HARD REJECT)**:
   ```bash
   /snap/bin/blender --background --python tools/blender/render_qa_sheet.py -- \
     face --input assets/models/<slug>/<slug>.glb \
     --output /tmp/<slug>_qa_face.png --tile-size 448
   ```
   Compare `/tmp/<slug>_qa_face.png` side-by-side against `<slug>_ref_detail.png` AND `<slug>_ref_side.png` via `read_file`. **MANDATORY HARD REJECT** if ANY of these fail:
   - **Face Likeness**: Does not unmistakably read as the *same person* as `ref_detail` (check eye shape/spacing/iris color, nose bridge/tip in front & profile, lip fullness/cupid's bow, cheekbone & jaw oval contour, freckles/skin warmth, soft natural brows).
   - **Hair Plasticity**: Hair looks like solid sculpted clay/plastic, lacks individual strand alpha-card silhouette breakup, shows a flat forehead headband/cap rim, or clips into the collar/ears.
   - **Seam / Topology**: Black polygon tears, open neck/collar gaps, melted eyes, or collapsed pose deformation.
   Delete `/tmp/<slug>_qa_*.png` after PASS.
4. **Godot Collision**: Assign shape from `collision_hint` (`BoxShape3D` / `ConvexPolygonShape3D` for dynamic/interactive; never `ConcavePolygonShape3D` on `RigidBody3D`).
