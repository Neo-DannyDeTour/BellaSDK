---
name: asset
description: Unified BellaSDK Godot 4.8 asset pipeline router covering 3D models (Nano Banana 2D plates, Blender MCP/bpy, local ComfyUI --lowvram, hero humans + hair cards), 3-tier PBR materials (Poly Haven CC0, Blender Shader Nodes + Cycles 2K ORM bake, AI fallback), and rigging/animation (AccuRIG, UniRig, Mixamo, bpy, Godot 4.8 SpringBoneSimulator3D/LookAtModifier3D) with Dual Cycles + Godot MCP QA.
metadata:
  icon: box
---

# Unified Asset Pipeline Skill (`/asset`)

Routes all BellaSDK 3D model, PBR material, and rigging/animation work through one Godot 4.8 (`Forward+` / `Jolt Physics`) contract with progressive disclosure into specialized references.

## Activation
- Slash command: `/asset` (supersedes `/3d`, `/pbr`, `/animate`)
- Mention: `@asset`
- Prompts: `generate 3d model`, `create 3d prop`, `create 3d character`, `create pbr material`, `generate seamless pbr`, `rig character`, `retarget animation`, `animate prop`

## MCP Preflight (Auto-Launch)
Run before asset work so both bridges are ready:
- **Godot (`BellaSDK`)**: Call `godot_status`; if `editor_bridge.reachable == false`, call `godot_launch_editor(project_path="/home/dkd/Documents/BellaSDK")`.
- **Blender**: Call `get_addon_status`; if unreachable, launch detached with `setsid -f /snap/bin/blender >/dev/null 2>&1` and re-check once ready.

---

## Progressive Disclosure (Read Only What Matches the Task)
| Task Slice | Reference / Script | When to Load |
| :--- | :--- | :--- |
| **3D Models & Characters** | [references/models.md](references/models.md) | Props, hard-surface mechanical kits, local ComfyUI 3D gen, hero human head reconstruction + hair cards |
| **PBR Materials & ORM** | [references/textures.md](references/textures.md) | Poly Haven CC0 lookup, Blender Shader Nodes + Cycles 2K ORM bake (`tools/blender/bake_pbr_orm.py`), AI fallback + `process_pbr.py` |
| **Rigging & Animation** | [references/animate.md](references/animate.md) | AccuRIG / UniRig / Mixamo cleanup, `bpy` mechanical animation, `SkeletonProfileHumanoid`, `SpringBoneSimulator3D` + `LookAtModifier3D` |
| **PBR CLI Processor** | [scripts/process_pbr.py](scripts/process_pbr.py) | Seam checks (`check-seams`, `blend-seams`), delighting & map derivation (`derive-maps --delight`), ORM packing (`pack-orm`), `.tres` build (`build-tres`) |

---

## Shared Godot 4.8 / Forward+ / Jolt Invariants (NON-NEGOTIABLE)
- **Coordinate System & Pivot** (`export_yup=True` maps Blender `(X, Y, Z)` -> Godot `(X, Z, -Y)`):
  - Ground pivot at `Z = 0` in Blender -> `Y = 0` in Godot.
  - Facing **`+Y` in Blender** -> **`-Z` forward in Godot** (raw AI/Mixamo `-Y` assets export to `+Z` and MUST be rotated `180°` around Z before export).
  - Up axis **`+Z` in Blender** -> **`+Y` up in Godot**.
  - **Uniform Scale `1.0`**: Apply Rotation & Scale (`Ctrl+A`) before every export; non-uniform scales break Jolt colliders, `SpringBoneSimulator3D`, and `LookAtModifier3D`.
- **Default Art Direction**: **Gritty Semi-Realistic / Post-Soviet Industrial Gothic** unless overridden (`stylized`, `plush`, `retro`). Grounded physical proportions, believable weathered CMF; zero neon clutter, plastic gloss, clay hair blobs, or floating geometry.
- **Normal Scale Locks** (`ShaderNodeNormalMap` / Godot `ORMMaterial3D.normal_scale`):
  - **`0.15–0.25`** (default `0.20`–`0.22`): Luminance-derived AI normal maps (`derive-maps`).
  - **`0.35–0.55`** (default `0.45`): Baked Blender Shader Node / Poly Haven analytical normals on close-up props.
  - **`0.55–0.75`**: Baked Blender / Poly Haven normals on architectural walls/floors.
  - Never ship `normal_scale = 1.0` on derived or noisy maps.
- **Material & Engine Safety**:
  - Never combine `heightmap_enabled = true` with `uv1_triplanar = true` (blocked by `process_pbr.py build-tres`).
  - Never `.duplicate()` materials at runtime; use `MaterialCache` or `set_instance_shader_parameter()`.
  - Collision: `BoxShape3D` / `ConvexPolygonShape3D` on dynamic/interactive bodies; never `ConcavePolygonShape3D` on `RigidBody3D`.

---

## Execution Tier & Swarm Policy
- **Solo (Default)**: Single simple prop, 1 material, or 1–2 animation clips. One agent executes and runs Dual QA.
- **Swarm (`Builder + Critic`)**: Hero assets/characters, `>= 3` material packs, or `>= 4` clip packs.
  - `builder` (or parallel headless `builder-1..N` / `clip-*`) owns generation, Blender assembly, and fixes.
  - `critic` (read-only) audits Cycles QA sheets and Godot 4.8 look-dev captures against hard-reject gates.
- **Hard Concurrency Rules**:
  - Live Blender MCP (`execute_blender_code` / `look`) shares 1 viewport — never run 2 workers against live Blender MCP concurrently.
  - Never run 2 GPU generation jobs concurrently on local `RTX 4070 8 GB`.

---

## Dual QA Gate (MANDATORY Before Handoff)
Every deliverable MUST pass **both** offline Cycles inspection and in-engine Godot 4.8 verification:

1. **Gate A — Offline Cycles QA (`tools/blender/render_qa_sheet.py`)**:
   - Models: `turntable` (4-angle) + `face` (hero humans close-up vs `ref_detail` / `ref_side`).
   - Materials: `pbr` (2x2 tiled plane + shader ball).
   - Animations: `anim` (5-frame `0%–100%` motion contact strip per key clip).
   - Inspect every rendered PNG via `read_file`; delete `/tmp/*_qa*.png` after PASS.
2. **Gate B — In-Engine Godot 4.8 Look-Dev QA (`tools/lookdev/lookdev_stage.tscn` via Godot Antigravity MCP)**:
   - Run `godot --headless --import --quit` and confirm exit `0`.
   - Open `res://tools/lookdev/lookdev_stage.tscn` (Forward+ AgX tonemapper, neutral studio HDRI, SSAO/SSIL, metric `Y = 0` ground, `AssetMount`, `ShaderBall`, `TileWall`).
   - Capture screenshots via `godot_editor_screenshot` (`HERO_34`, `FRONT`, `SIDE`, `BACK`, `CLOSEUP_FACE`, `GRAZING_MATERIAL`) and inspect resources/clips via `godot_editor_resource` / `godot_editor_animation`.
   - Reject on wrong facing (`+Z` instead of `-Z`), floating/sunk pivot, plastic roughness, fried normals, tiling seams, alpha-hash shimmer, or animation pops.
