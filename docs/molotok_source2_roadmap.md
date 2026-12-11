# Source 2 Hammer -> Godot 4.8 / Molotok Feature Roadmap

Complete analysis of the **Source 2 101 - Hammer Crash Course Tutorials** playlist ([PLHSLq5FjjRw0mC-roui0E04GOl9Dnf-Yd](https://www.youtube.com/playlist?list=PLHSLq5FjjRw0mC-roui0E04GOl9Dnf-Yd)) by **Eagle One Development Team** (**47 videos**, **6h 25m 02s** total runtime), mapped to **Godot 4.8 (Forward Plus + Jolt Physics)** and **BellaSDK's Molotok** level-building addon.

> **Audit Coverage**: 40 full English VTT transcripts analyzed verbatim + 7 episodes (`#03`, `#05`, `#06`, `#09`, `#13`, `#23`, `#34`) verified via video metadata, chapter lists, descriptions, and explicit cross-episode recalls.

---

## 1. Core Source 2 -> Molotok Workflow Principles

Source 2 Hammer (*Half-Life: Alyx* / *s&box*) abandoned Source 1's solid-brush CSG carving in favor of **in-editor B-Rep polygon modeling**. Every major workflow advantage in the 47-video series stems from four core principles that map directly to Molotok's new `MolotokBrush` architecture:

1. **B-Rep Mesh-First (Not Solid-Block Stacking)**
   - Build interior rooms as a single inverted shell (6 faces) and extrude doorways, hallways, and niches directly from faces/edges—rather than stacking 6 separate solid walls (36 faces with hidden coplanar overlap, Z-fighting, and wasted lightmap/collider data).
   - Keep **1 mesh per logical room/zone** for clean `ReflectionProbe` / `LightmapGI` boundaries, detaching trims or exterior shells into sibling brushes (`Alt+N`) when distinct shading, tinting, or culling is needed.
2. **Quad-First Topology & Zero Legacy Boolean Carve**
   - Strictly avoid N-gons (`>4` vertices) on architectural walls and terrain so loop cuts, bevels, vertex blend painting, subdivisions, and UV projection stay artifact-free.
   - Replace destructive Boolean "Carve" with clean quad cuts (`Shift+X` Clip, `V` Loop Cut / Connect, `F` Bevel, `N` Edge Inset, `B`/`Alt+B` Bridge).
3. **Power-of-2 / Metric Grid Discipline**
   - Model primary architecture on coarse metric increments (`0.25m`, `0.5m`, `1.0m`, `2.0m`, `4.0m`; equivalent to Source 2's `8`/`16`/`32`/`64`/`128` Hammer units), dropping to fine steps (`0.05m`–`0.125m`) only for support bevel loops and prop micro-placement.
   - Grid-locked faces make world-aligned textures, hotspot trim sheets, and modular tile meshes align automatically with zero manual UV tweaking.
4. **Speed Multipliers That Turn Hours Into Seconds**
   - **Repeat Last Action (`Shift+G`)**: Turn one extrusion, rotation, or step into staircases, curved tunnels, pillar arrays, fences, and spiral stairs in seconds.
   - **Shifted Work Plane (`Shift+Q`)**: Re-orient the entire grid, ortho views, and creation tools to any angled wall/floor face—breaking free from 90° box levels.
   - **Soft/Hard Normals (`J`) + 2u Support Loops**: Achieve beveled next-gen concrete/stone silhouettes without heavy bevel geometry.
   - **Procedural & Direct Dressing**: Tile Meshes (`Ctrl+Shift+I`), Hotspot Trim Sheets (`Alt+T`/`Alt+H`), UV Peel, Fast Texture Crop (`Ctrl+G`), Asset Spray, and Editor Physics/Cloth Drop (`Shift+C`).

---

## 2. Complete 47-Video Playlist Index

| # | Title | URL | Duration | Key Tools / Shortcuts / Concepts |
|---:|---|---|---:|---|
| 01 | Good workflow habits | [pdSDojRatHw](https://www.youtube.com/watch?v=pdSDojRatHw) | 7:06 | `Shift+Z` maximize 3D view; `1-5` selection modes (Vert/Edge/Face/Mesh/Object); `Shift+B` Block + `Enter`; `F` flip normals (6-face hollow room vs 36-face block stacking); Player Start 72u scale ref; `[`/`]` grid step; `C` Polygon Cut (N-gon warning); `Ctrl+D` loop cut; Double-click edge loop; `F` Edge Bevel; `Shift+Drag` face extrude; 1 mesh/room cubemap rule; `Shift+F` Mirror plane; `Delete` portal faces. |
| 02 | Angles and elevation | [aD2eZurIfuM](https://www.youtube.com/watch?v=aD2eZurIfuM) | 7:55 | `Shift+Drag` extrude vs move; `E` scale faces; toggle 3D grid; floating Asset Browser; Quad primitive; live face dimension readout; `F2`/`F3`/`F4`/`F5` Top/Front/Side/3D views; `Shift+Drag` duplicate + **`Shift+G` Repeat Last Action** for instant stairs (8×12 step ratio); pillar creation + delete hidden caps; Edge Bevel (`F`); `Shift+X` Clip Plane ("Keep Both") to eliminate N-gons. |
| 03 | Adding interior domes and windows *(meta+chapters)* | [DbFU9YGDuDM](https://www.youtube.com/watch?v=DbFU9YGDuDM) | 7:25 | Room expansion; **Sphere primitive** halved & inverted (`F`) for interior dome roof; vertex/edge alignment and sealing dome perimeter to rectangular walls; cutting window opening + sealing with skybox tool material. |
| 04 | Arches and Rotation manipulation | [pl6EbpXoH0Q](https://www.youtube.com/watch?v=pl6EbpXoH0Q) | 5:21 | **`Y` Edge Arch tool** (drag height + steps + `Enter`); double-click loop + **`P` Fill Hole**; `Ctrl+H` Isolate / `U` Unhide All; `Alt+N` Detach faces to new mesh; **`V` Connect Vertices** to quadify 21-edge N-gon; **`Insert` Pivot Shift** to grid center + `R` 15° Rotate + `Shift+Drag` + **`Shift+G`** to sweep arched half-donut tunnel. |
| 05 | Quick thicken and instances *(meta+xref)* | [14eqVvuCDk0](https://www.youtube.com/watch?v=14eqVvuCDk0) | 6:56 | **`G` Quick Thicken (Shell/Solidify)** on detached faces at grid step for instant trim/support ribs (recalled in #35, #37, #40, #47); **Instances (`Ctrl+Shift+G`)** for reusable linked modular architecture & memory savings. |
| 06 | The great outdoors and skybox VIS basics *(meta+chapters)* | [OUr7KvKn5zs](https://www.youtube.com/watch?v=OUr7KvKn5zs) | 9:04 | Exterior dome shell; extruding exterior faces outward; enclosing outdoor playspace with `toolsskybox` material as a sealed VIS volume; intro to `env_sky` / environment prefab. |
| 07 | Environment light and VIS made EASY! | [MHphyhQfz2Y](https://www.youtube.com/watch?v=MHphyhQfz2Y) | 9:18 | `env_sun`; `F6` Lighting Preview vs `F5` Fullbright; `Shift+O` Game View (hide tool brushes/icons); single-sided backface shadow leaks -> `Shift+F` exterior shadow hull; tool materials: `blocklight` (shadow only), `solidblocklight` (shadow + collision + VIS), `nodraw` (collision + VIS, no render/shadow); `Alt+DblClick` connected faces; `Shift+T` apply material; `Backspace` dissolve edges; `H` hide selected. |
| 08 | Light Probe Volumes and Cubemaps! | [BfGhpZHXOoc](https://www.youtube.com/watch?v=BfGhpZHXOoc) | 8:13 | Delete opposing faces + **`B` Bridge**; `env_combined_light_probe_volume` at 72u eye height; Tool Brush visibility filters; `Insert` moves probe sample point separately from bounding box handles; 1 mesh per probe -> `Shift+X` Clip in Object Mode (`5`) to split hallway/exterior meshes cleanly. |
| 09 | Preview lighting and compile types! *(meta+chapters)* | [oDrOAfqFiNQ](https://www.youtube.com/watch?v=oDrOAfqFiNQ) | 8:22 | Fast vs Full vs Entity-only compiles; in-editor **RT Baked Lighting Preview** for indirect bounce inspection; analyzing VIS and lightmap outputs. |
| 10 | Lighting bread and butter! | [efmoWv7Pstg](https://www.youtube.com/watch?v=efmoWv7Pstg) | 9:59 | Light fixture props + `Alt+Enter` Object Properties -> Disable Shadows on fixture; `light_spot` & `light_omni` range/color/brightness/indirect settings; wireframe cone/radius gizmos; subtle fill omni with `Baked Lighting Index` off to avoid fake double reflections in cubemaps. |
| 11 | God rays make everyone's day! | [w-8knfQj_5o](https://www.youtube.com/watch?v=w-8knfQj_5o) | 9:11 | `light_ortho` box light; Collapse Prefab; Copy/Paste `angles` & `color` properties; **`Tab` World vs Local gizmo toggle**; `env_volumetric_fog_controller` + `env_volumetric_fog_volume`; low brightness (`0.01`) + high `Fog Contribution Strength` (`30`) for pure god rays; dust mote particles; `F8` Wireframe/Frame toggle. |
| 12 | Material Basics! | [rLn8DjIG0HM](https://www.youtube.com/watch?v=rLn8DjIG0HM) | 9:56 | Active Material selector + **`Shift+T` Apply Material**; `Alt+Shift+DblClick` parallel faces; grid-stepped UV Shift; `V` Loop Cut to break tiling repetition; **Hotspot Materials (`_hs`)**: **`Alt+T`** per-face auto-fit vs **`Alt+H`** unified multi-face auto-fit + repeat `Alt+H` to cycle atlas variations. |
| 13 | Blended materials *(meta+chapters)* | [bARsEdpBx9Q](https://www.youtube.com/watch?v=bARsEdpBx9Q) | 8:50 | Multi-layer blend materials (dirt/grass/concrete); quad **Subdivision Levels (0–3)** (blocked by N-gons); **`Shift+V` Vertex Blend Paint**; optimizing subdivision density. |
| 14 | UV Peel those curves | [4fe78nuqibw](https://www.youtube.com/watch?v=4fe78nuqibw) | 6:22 | Align UV to World Grid; **`G` Edge Ring** + `V` Cut; **UV Peel** (World Space, U/V axis, custom scale `256`) to flow brick arches, curved walls, and roads continuously without stretching; `Shift+RMB` material eyedropper; `Alt+H` curved trim fallback. |
| 15 | Fast and furious texturing! | [VRgvXelEIBE](https://www.youtube.com/watch?v=VRgvXelEIBE) | 9:55 | **`Alt+RMB`** copy material + seamless UV wrap onto neighbor; **`Shift+Alt+RMB`** copy material + exact UV scale/orientation; **`Ctrl+G` Fast Texture Tool** (2D grid-snapped UV crop box for bricks/blocks/trims); **Per-Mesh Color Tinting** (`Alt+Enter` Color + eyedropper; `Alt+N` detach trim to untint). |
| 16 | Terrain Displacement | [r4b3uo07V88](https://www.youtube.com/watch?v=r4b3uo07V88) | 5:46 | `512×512` Quad + **Quad Slice** (`4×4` of `128u`); `M` Merge; Subdivision `0–3`; "Planter Box" level-0 border rim pins edges during sculpt; **`Shift+D` Displacement Sculpt** + `F8` wireframe: Push/Pull (`Ctrl` invert), Flatten, Move, Inflate, Clay, Pinch, Erase, Smooth (`B`). |
| 17 | Cave and Ridgeline creations! | [wlsU48xqYaM](https://www.youtube.com/watch?v=wlsU48xqYaM) | 6:44 | Sculpting 3D overhangs, caves, and plateaus by extruding subdivided faces (`Shift+Drag` inherits subdivision level) + `Shift+D` -> `B` Smooth brush; delete opposing cliff faces + `B` Bridge for canyons/natural arches. |
| 18 | Seamless schmexy blending | [WCLVkhMgr88](https://www.youtube.com/watch?v=WCLVkhMgr88) | 7:03 | Chaining 3+ blend materials (grass->dirt, concrete->puddles, cracks->rock); `Shift+V` Paint on Everything vs Selected; `Ctrl+LMB` invert blend; `Shift+RMB` eyedropper; post-sculpt Align UV to Grid. |
| 19 | "Carving" and Bridging | [WSrVW85gA7c](https://www.youtube.com/watch?v=WSrVW85gA7c) | 9:30 | **Non-Boolean Circular Hole**: Cylinder -> delete caps -> `F` flip -> `E`+`Shift+Drag` radial flange extrude -> snap outer vertices to wall corners (`1` Vert mode) -> delete wall face (100% quads); **`Alt+B` Interpolated Curved Bridge** connecting two pipe rings into a smooth curved tunnel. |
| 20 | Breaking bricks badly | [ABd7Yo5G2hw](https://www.youtube.com/watch?v=ABd7Yo5G2hw) | 5:36 | Damaged brick silhouette with zero N-gons: `M` Merge + `Backspace` dissolve -> `V` cuts on `4u` brick courses -> `Alt+N` detach strips -> stagger vertices/edges -> extrude depth (`8u`) + `B` Bridge caps. |
| 21 | Smooth Soft normals | [nd05fNbEcRU](https://www.youtube.com/watch?v=nd05fNbEcRU) | 6:16 | Chamferless soft-edge shading: `Shift+X` Clip or `G`+`V` support cuts **2u** from sharp corners -> **`J` Soft Normals**; **Show Hard/Soft Edges** overlay (dark vs light blue); `M` Merge seams before softening; drop Subdivision to 0 when dense loops already support vertex blends. |
| 22 | Architecture Ascension 1 | [8N5h-PMciKU](https://www.youtube.com/watch?v=8N5h-PMciKU) | 9:58 | Cross-hatched 2u support cuts (`Shift+X` + `C` cut), edge-path double-click, `J` Soft Normals, **`Ctrl+I` Invert Selection** (keep 2 faces of block -> delete rest for instant vertical L-quad), **Texture Lock** while resizing, and Instances for repeated pilasters. |
| 23 | Pipe Tile Meshes *(meta+xref)* | [YoSdiNLyZuI](https://www.youtube.com/watch?v=YoSdiNLyZuI) | 9:48 | **`Ctrl+Shift+I` Convert to Tile Mesh** (`pipe` tileset); auto-generated pipe elbows, T-junctions, flanges, and brackets updated live from extruded quad strips. |
| 24 | Girder Tile Meshes | [f554eF2oULk](https://www.youtube.com/watch?v=f554eF2oULk) | 9:33 | `Ctrl+Shift+I` `girder` Tile Mesh; per-face **Tile Properties** (`Detail Inset`, `Simple Low`, `Detail Cross Beam`); `Shift+G` arrays; `Ctrl+H` isolate + delete unseen inner/top faces; door/window girder framing via `Shift+X` -> `Alt+N` -> `Ctrl+Shift+I`. |
| 25 | Ventilation Tile Meshes | [yVTw1vJxZ0w](https://www.youtube.com/watch?v=yVTw1vJxZ0w) | 6:12 | `duct` Tile Mesh (`16×16` & `32×16`); per-face Tile Properties (`Medium`, `Vent`, `Corner` auto-curve); **Assign Material Set** (`Rusty` full-network swap); delete hidden interior cap faces. |
| 26 | Cable Classic Management | [j1xya_qWR9A](https://www.youtube.com/watch?v=j1xya_qWR9A) | 4:39 | **Path Tool (`Static Cable`)**: click-point spline with radius, spacing/smoothness, material, UV scale; `Shift+Drag` node extend; draping overlapping cables on `0.5u` grid; prop **Override Material**. |
| 27 | Cable Tile Meshes | [jPH3mj-odxQ](https://www.youtube.com/watch?v=jPH3mj-odxQ) | 7:45 | `2×2` quad `cable` Tile Mesh for wall/ceiling conduit with auto brackets & T-junctions; Material Set swap (`Red Pipes`); per-face **Hook Attachment (`Ceiling` / `Ceiling Flipped`)** auto-spawns ceiling hangers. |
| 28 | Work Space Plane and Smoothed Archways | [LFR29A53dcU](https://www.youtube.com/watch?v=LFR29A53dcU) | 6:37 | **`Shift+Q` Pick Work Plane** (aligns entire 3D grid, ortho views `F2`, and gizmos to any angled wall!) + **`Alt+Shift+Q` Reset Work Plane**; **`N` Edge Offset/Inset** at `2 -> 4 -> 2` grid widths + extrude + `J` Soft Normals + UV Peel = instant smooth framed archway. |
| 29 | Build Brick Buildings | [_fdx5DCGpXY](https://www.youtube.com/watch?v=_fdx5DCGpXY) | 9:04 | Outside-in building on shifted Work Plane (`Shift+Q`): `2×2` Quad Slice -> snap to shifted grid -> `N` 2-4-2 window frame -> `Shift+F` Mirror inward for 8u wall thickness -> extrude + `B` Bridge floor/ceiling -> `V` ridge cut + lift gable roof + `Alt+T` trim. |
| 30 | Seam Sew and Stitch | [HH-rvtK25Ns](https://www.youtube.com/watch?v=HH-rvtK25Ns) | 7:11 | Expanding subdivided terrain chunks via edge extrusion; preventing cracks by selecting coincident open seams and pressing **`M` Merge / Stitch** (auto-welds adjacent seams). |
| 31 | Planting your roots | [3bdgIr3ZKnk](https://www.youtube.com/watch?v=3bdgIr3ZKnk) | 9:53 | Swapping blend materials while preserving vertex paint; **`MMB+Drag` Left/Right = Brush Radius, Up/Down = Brush Strength** (`Shift+V`/`Shift+D`); resolving 3-vs-4 seam mismatches (`Alt+N` + `V` + `M` + `B` smooth); embedding hero trees slightly into terrain to hide seams. |
| 32 | Asset Spray Tool | [c68uUv0MfK8](https://www.youtube.com/watch?v=c68uUv0MfK8) | 9:20 | **Asset Spray Tool** (foliage/prop scatter): multi-asset pool, Scale min/max (`1.3–2.0`), Radius, Min Spacing, Min/Max Count, **"Place on Models" toggle** (prevent stacking on props), VR 90 FPS budgeting. |
| 33 | Foliage Fakery and Chipped Meshes | [LA2wPtJU614](https://www.youtube.com/watch?v=LA2wPtJU614) | 9:57 | `5°` rotation + `1u` grid rock/vine kitbashing; `F8` poly check; **"Chipped Meshes"**: isolate (`Ctrl+H`) -> `Shift+X` slice bricks/tiles -> delete + `B` bridge OR extrude `-1u` down with dirt material + place loose displaced tile prop. |
| 34 | Frame your Terrain *(meta+xref)* | [Z1S6sLm-z74](https://www.youtube.com/watch?v=Z1S6sLm-z74) | 4:24 | "Frame" technique: level-0 non-subdivided border collar around bunkers/buildings so sculpted terrain stitches cleanly into hard-surface architecture without gaps. |
| 35 | "S" Curves | [P5mrF1aZ4Mo](https://www.youtube.com/watch?v=P5mrF1aZ4Mo) | 8:09 | **`Alt+B` Interpolated Curved Bridging**: parallel edge pairs -> smooth **S-curves**; perpendicular/intersecting edge pairs -> **quarter-circle arcs**; MMB lasso deselect; `Alt+N` + `G` Thicken (`8u`) + backface `blocklight`. |
| 36 | Canal Creation | [YdR5Q7t5uOw](https://www.youtube.com/watch?v=YdR5Q7t5uOw) | 9:16 | Level-0 subdivision reset before cuts; `Insert` Pivot + `E`+`Shift+Drag` inward scale-extrude for canal basin; `Shift+G` fence arrays; **In-Place Mass Model Swap** (drag alternate model asset onto Properties slot while preserving origin/rotation). |
| 37 | 3D EZ Skyboxes | [IOVo70sgBvM](https://www.youtube.com/watch?v=IOVo70sgBvM) | 13:45 | Build skyline at 1:1 around map -> **New Prefab from Selection (Maintain World Offset)** -> `Ctrl+G` Group -> copy into `3d_skybox` map -> **`Ctrl+Shift+V` Paste Special (in place)** -> `Insert` **Pivot to World Origin (0,0,0)** -> `E` Scale + **numpad type-in `0.0625`** (1/16 scale) -> `sky_camera` + `skybox_reference`; `Ctrl+Tab` switch maps. |
| 38 | Physics and Cloth Simulation Decoration | [tV7kFqPN2qQ](https://www.youtube.com/watch?v=tV7kFqPN2qQ) | 7:22 | **`Ctrl+Numpad 1` Drop/Snap to Floor**; **`Shift+C` Physics Simulation Mode** (`Space` play/pause freeze transforms, Pin tool to hang/swing, drag-throw debris); **Cloth Simulation** (`cloth_tarp` draped over gaps + Override Material). |
| 39 | Catwalk Tile Meshes | [hEddJMCN7XU](https://www.youtube.com/watch?v=hEddJMCN7XU) | 5:11 | `128×128` Quad -> `Ctrl+Shift+I` `catwalk` Tile Mesh; `Shift+G` extend + `Shift+Drag` T-junctions; Tile Properties: `Stair Up`/`Down`, `Grate Floor`, `Surface Connector`, `Dead End`. |
| 40 | Trim Textiles and Overlays | [zkE6YsuON9A](https://www.youtube.com/watch?v=zkE6YsuON9A) | 8:44 | Trim workflow (`V` cut -> `Alt+N` -> `F` flip -> `G` Thicken `4u` -> `Ctrl+G` Fast Texture trim sheet); **Overlays/Decals** (projection depth `16–32u`, tint, World vs Model mask); **Cropping Decal Sheets**: slice atlas face (`Shift+X`) -> `Alt+N` -> **Convert Mesh to Overlay**. |
| 41 | VIS Quick Fix Sealing | [NEScQVMJvYk](https://www.youtube.com/watch?v=NEScQVMJvYk) | 13:18 | **Selection Sets** with visibility + compile-exclusion toggles; **`Ctrl+Shift+E` Focus/Frame Selected**; **VIS Contributors debug view** to audit leaks; sealing exterior skybox hull + `M` merge seams + `P` cap. |
| 42 | Wood Workin' | [v-LQ2XiTMKE](https://www.youtube.com/watch?v=v-LQ2XiTMKE) | 9:36 | Surface-normal snap trick for shifted work-plane walls; `Shift+G` plank arrays; **Mass Prop Variant Swap** (random subset -> swap plank model); `N` 90° pivot flip; `Shift+V` blend dirt + `Shift+C` physics drop for plywood/insulation. |
| 43 | Concrete Tile Meshes | [9Dc7lSRnPOQ](https://www.youtube.com/watch?v=9Dc7lSRnPOQ) | 7:03 | `concrete_trim` Tile Mesh (`128×32` & `64×128`) on canal walls/rims + `Shift+G` rapid perimeter trim + modular fence alignment. |
| 44 | Makeover Material Override | [7aGcw73KDTs](https://www.youtube.com/watch?v=7aGcw73KDTs) | 8:43 | 12-sided Cylinder planter (`F` flip + `N` 2-4-2 rim + `P` fill + `V` quadify + `J` soft normals + UV Peel + `M` re-merge); **Prop Material Override + Vertex Blend Painting directly on props** (painting moss onto dead tree/grate) + Asset Spray with "Place on Models" ON. |
| 45 | Splice & Dice | [m2tfgJ8k-DM](https://www.youtube.com/watch?v=m2tfgJ8k-DM) | 6:52 | `2×2` Quad Slice -> `F` large Bevel (`32u`) -> delete center for octagonal/curved opening; `Insert` pivot + `Shift+Drag` Rotate + `Shift+G` sweep; **`Alt+B` Curved Bridge** with adjustable **Step Count**; `Shift+F` Mirror across 4 quadrants. |
| 46 | Destruction Construction | [ok9e0I4XSkk](https://www.youtube.com/watch?v=ok9e0I4XSkk) | 7:46 | **`Shift+Arrow`** nudge by grid step; **Multi-mesh simultaneous `Shift+X` Clip** across inner + outer wall shells -> delete + `B` bridge thickness -> drop broken-concrete frame prop -> irregular diagonal `Shift+X` cuts for organic blown-out holes with zero N-gons. |
| 47 | Spiral Staircases | [S-7njGeJEOE](https://www.youtube.com/watch?v=S-7njGeJEOE) | 10:01 | 16-sided Cylinder cap (`Ctrl+I` -> `Delete`) -> `Shift+X` radial cuts + `V` connect into 16 pie wedges -> `Alt+N` + `Shift+G` split all 16 -> `G` Thicken -> **Progressive Deselect + Arrow Up + `Shift+G`** for instant spiral stairs; concentric core + inverted outer cylinder (`F` + `G` thicken); **`Ctrl+Alt+O` Select Similar**; **`Shift+3` Object->Faces** -> `Alt+T` batch hotspot. |

---

## 3. Categorized Feature Roadmap (Godot 4.8 + BellaSDK Molotok)

> **Status Legend**:
> - **Implemented in Overhaul**: Shipped or actively wired in the current Molotok B-Rep overhaul (Tracks 2–4: `MolotokBrush`, `MolotokPrimitives`, `MolotokBrushGizmoPlugin`, `MolotokToolRail`, 1:1 RMB ortho pan, locked ortho + clean solid views, 4m color-coded dev textures, 64 converted brush prefabs).
> - **Partial**: Core foundation exists in Overhaul; extended Source 2 behavior remains for future phase.
> - **New Future**: Not yet implemented; planned for Phase 1.5 / Phase 2 / Phase 3.

### 3.1 Geometry / Primitives
| Feature | Playlist Episodes | Molotok Status | Godot 4.8 Implementation Approach | Priority | Complexity |
|---|---|---|---|---|---|
| **Generalized B-Rep Brush (`MolotokBrush`)** | #1–#47 | **Implemented in Overhaul** | `MolotokBrush extends StaticBody3D`: indexed `PackedVector3Array` vertices + n-gon `faces` array, per-face material/UV, multi-surface `ArrayMesh`, convex-only Jolt colliders (`create_convex_shape` / `convex_decompose`, zero `ConcavePolygonShape3D`), `from_wall_brush()` & `from_mesh()`. | P0 | L |
| **8 Core Primitives (Wall, Floor/Ceiling, Box, Wedge/Ramp, Cylinder, Arch, Sphere/Dome, Stairs)** | #1, #2, #3, #16, #19, #44, #47 | **Implemented in Overhaul** | Stateless `MolotokPrimitives` generator emitting clean quad/n-gon `MolotokBrush` geometry + `make_opening_wall()` + left tool-rail creation modes with 90° cardinal snap (`Shift`=45°, `Alt`=free) and grid-edge alignment. | P0 | M |
| **Flip / Invert Face Normals (`F`)** | #1, #3, #19, #40, #47 | **New Future** | Reverse `indices` winding order on selected faces or entire `MolotokBrush` to turn any primitive into a 1-mesh hollow interior shell. | P0 | S |
| **Quick Thicken / Shell (`G`)** | #5, #35, #37, #40, #47 | **New Future** | Offset selected faces along averaged normals by `grid_step`, bridge outer rim quads, optional delete-backfaces toggle + UndoRedo. | P0 | M |
| **Static Cable / Spline Path Tool** | #26 | **New Future** | `Path3D` + procedural tube `ArrayMesh` (radius, sides, sag, UV scale, surface offset) with `Shift+Drag` point extension. | P1 | M |
| **Modular Tile Meshes (Pipes, Girders, Ducts, Cables, Catwalks, Concrete Trim)** | #23, #24, #25, #27, #39, #43 | **New Future** | `MolotokTileMesh` ruleset mapping B-Rep quad adjacency (straight/corner/T/cross/end) + per-face metadata enum (`vent`, `stair_up`, `grate`, `inset`) to `MultiMeshInstance3D` or modular mesh instances. | P2 | L |
| **Subdivision & Displacement Terrain Sculpting (`Shift+D`)** | #16, #17, #18, #30, #31 | **New Future** | Catmull-Clark / grid subdivision (`0–3`) on selected quad faces + brush sculpt (`Push/Pull`, `Smooth [B]`, `Flatten`, `Inflate`, `Erase`, `MMB` radius/strength drag) for mesh caves/overhangs. | P2 | L |

### 3.2 Selection & Transform
| Feature | Playlist Episodes | Molotok Status | Godot 4.8 Implementation Approach | Priority | Complexity |
|---|---|---|---|---|---|
| **3D Viewport Picking & Selection Sync** | #1–#47 | **Implemented in Overhaul** | `MolotokBrushGizmoPlugin` registers `add_collision_triangles()` for 3D/Ortho viewport clicking; `EditorSelection.selection_changed` drives `MolotokBrushTool.sync_selection()`. | P0 | M |
| **Sub-Object Selection Modes (`Select [1]`, `Vertex [2]`, `Edge [3]`, `Face [4]`)** | #1, #4, #19, #47 | **Implemented in Overhaul** | Mode switcher in `MolotokBrushTool` & `MolotokToolRail` with all-face raycasting, vertex/edge hit-testing, and UndoRedo transforms. | P0 | L |
| **Repeat Last Transform / Action (`Shift+G`)** | #2, #4, #21, #24, #36, #39, #42, #43, #45, #47 | **New Future** | Record last transform/duplicate/extrude/detach delta in `MolotokBrushTool` and replay with UndoRedo — unlocks instant stairs, spiral stairs, curved tunnels, and arrays. | P0 | S |
| **Isolate Selected (`Ctrl+H`), Hide (`H`), Unhide All (`U`)** | #4, #7, #19, #20, #28, #46 | **New Future** | Editor-only visibility stack in `plugin.gd` (auto-restorable, non-destructive to scene export) so artists isolate 1–2 walls during detailed cuts/bridging. | P0 | S |
| **Grid Nudge (`Shift+Arrows`) & World/Local Toggle (`Tab`)** | #11, #46, #47 | **New Future** | Nudge selected object/face/edge/vert by 1 `grid_step` along camera-aligned axes; `Tab` toggles Godot's local/global transform gizmo space. | P0 | S |
| **Smart Selection Queries (Edge Loop Dbl-Click, Ring `G`, Coplanar `Alt+DblClick`, Invert `Ctrl+I`, Object->Faces `Shift+3`)** | #1, #4, #7, #12, #14, #22, #47 | **New Future** | Topological adjacency queries on `MolotokBrush` face/edge lists; `Shift+3` converts object selection into all-face selection for batch texturing. | P0 | M |
| **Interactive Pivot Shift (`Insert`) & Pivot-to-Origin** | #4, #36, #37, #45 | **New Future** | Temporary grid-snappable pivot gizmo handle in `MolotokBrushTool` (+ Snap Pivot to World Origin / Selection Bounds) for radial sweeps & scaling. | P1 | M |
| **Interactive Mirror Plane (`Shift+F`)** | #1, #7, #29, #45 | **New Future** | 2-point grid-snapped mirror plane gizmo that duplicates & mirrors selected brushes/faces with flipped winding + UndoRedo. | P1 | M |
| **Select Similar (`Ctrl+Alt+O`) & Selection Sets / Layers** | #41, #47 | **New Future** | Match nodes by mesh/material/prefab path; lightweight Selection Sets dock tab for show/hide/lock/exclude-from-export groups. | P2 | M |

### 3.3 Vert / Edge / Face Modeling
| Feature | Playlist Episodes | Molotok Status | Godot 4.8 Implementation Approach | Priority | Complexity |
|---|---|---|---|---|---|
| **Vertex Drag, Edge Drag, Edge Subdivide** | #1, #4, #19, #20 | **Implemented in Overhaul** | `move_vertex()`, `move_edge()`, and `subdivide_edge()` on `MolotokBrush` wired to `VERTEX` and `EDGE` tools + contextual Subdivide Edge button. | P0 | M |
| **Any-Face Push/Pull Extrude + Flush Through-Cut Auto-Dissolve + Delete Face (`Delete`)** | #1, #2, #7, #20 | **Implemented in Overhaul** | `extrude_face()` works on any face normal and auto-dissolves flush through opposite parallel face (`<= 0.01m`), eliminating leftover partition walls; `delete_face()` & legacy `remove_cut()` on `Delete`. | P0 | L |
| **Edge Arch Tool (`Arc`)** | #4, #28 | **Implemented in Overhaul** | `arch_edge(v0, v1, height, steps)` subdivides any straight brush edge into a smooth arch + contextual `H / Steps / Apply Arc` bar. | P0 | M |
| **Dissolve Edges (`Backspace`), Detach Faces (`Alt+N`), Merge Brushes/Seams (`M`)** | #4, #7, #17, #20, #30, #44 | **New Future** | `Backspace` merges coplanar adjacent faces; `Alt+N` splits selected faces into sibling `MolotokBrush`; `M` welds vertices/edges within epsilon and merges selected brushes. | P0 | M |
| **Connect Vertices / Edge Loop Cut (`V`) & Quad Slice (`M×N`)** | #4, #12, #16, #20, #29, #45 | **New Future** | `V` connects 2 selected verts across a face or splits an edge ring cleanly; Quad Slice subdivides selected quad(s) into `M×N` equal sub-quads. | P0 | M |
| **Edge Extrude (`Shift+Drag` open edge) & Scale-Extrude (`E`+`Shift+Drag`)** | #2, #4, #19, #36 | **New Future** | Extend border edges into new quad strips along grid axes or radial scale from center/pivot (powers curved tunnels, canal basins, circular flanges). | P1 | M |
| **Edge Bevel (`F`) & Edge Offset / Inset (`N`)** | #1, #2, #28, #29, #44, #45 | **New Future** | Grid-stepped edge chamfer/bevel (configurable segments) + `N` edge loop offset (unlocks the `2-4-2` instant smooth doorframe/arch workflow). | P1 | L |
| **Bridge (`B`), Interpolated Curved Bridge (`Alt+B` Arc / S-Curve), & Fill Hole (`P`)** | #4, #8, #19, #20, #35, #45 | **New Future** | `B` connects two open edges/loops with straight quads; `Alt+B` generates Hermite/Bezier curved bridge (parallel=S-curve, perpendicular=arc, adjustable steps); `P` caps border loop. | P1 | L |
| **Soft / Hard Edge Normals (`J`) + Normal Overlay** | #21, #22, #28, #29, #44 | **New Future** | Store `hard_edges` set on `MolotokBrush`; compute split vs averaged normals in `rebuild_mesh()` + colored hard/soft edge gizmo overlay. | P1 | M |
| **N-gon Detector Overlay & Face Edge Counter** | #1, #4, #19, #20, #45, #46 | **New Future** | Optional gizmo tint on faces with `>4` vertices + selected face edge-count badge in status bar. | P2 | S |

### 3.4 Clip / Cut / CSG
| Feature | Playlist Episodes | Molotok Status | Godot 4.8 Implementation Approach | Priority | Complexity |
|---|---|---|---|---|---|
| **Face Inset Cut (`Cut [C]`)** | #1, #19, #45 | **Implemented in Overhaul** | `inset_face()` creates clean grid-snapped rectangular cutout regions on any `MolotokBrush` face ready for Push/Pull recesses or through-openings. | P0 | M |
| **3D Plane Clip / Bisect (`Clip [X]`) — Keep Both/Front/Back + Quick Halve V/H** | #2, #8, #21, #22, #46 | **Implemented in Overhaul** | 2-point cutting plane with Sutherland-Hodgman face clipping + cap polygon generation (`KEEP_BOTH=0`, `KEEP_FRONT=1`, `KEEP_BACK=2`) + 1-click Halve Vertical / Horizontal in contextual bar. | P0 | L |
| **Simultaneous Multi-Brush Plane Clip (`Shift+X`)** | #46 | **New Future** | Extend `CLIP` tool to slice all selected `MolotokBrush` nodes simultaneously (showing live cut preview across inner + outer walls at once). | P1 | S |
| **Freehand Vertex-to-Vertex Polygon Cut (`C` Knife)** | #1, #22, #44 | **New Future** | Multi-click knife path snapping to face edges/vertices/grid for diagonal support cuts and custom destruction patterns. | P1 | M |
| **Non-Boolean Circular/Octagonal Hole Punch Macro** | #19, #45 | **New Future** | 1-action preset: inset quad -> bevel/octagonize -> delete center -> bridge to opposing face with 100% quad topology. | P1 | M |

### 3.5 UV / Materials / Texturing
| Feature | Playlist Episodes | Molotok Status | Godot 4.8 Implementation Approach | Priority | Complexity |
|---|---|---|---|---|---|
| **Per-Face Material & UV Data Model** | #12, #14, #15 | **Implemented in Overhaul** | `MolotokBrush.faces[]` stores per-face `material`, `uv_scale`, `uv_offset`, `uv_rotation` and builds multi-surface `ArrayMesh` surfaces. | P0 | M |
| **Color-Coded 4m Metric Ruler Dev Textures (Bella 1.64m Scale)** | #1, #12 | **Implemented in Overhaul** | 4 crisp 1024×1024 metric textures (`blue`, `stone`, `mep_dark`, `orange`) with untinted 1.64m Bella silhouette (`uv1_scale = 0.25`, triplanar) applied across all 204 prefabs. | P0 | S |
| **Per-Face Material Apply (`Shift+T`), Eyedropper (`Shift+RMB`), Align UV to Grid & Texture Lock** | #12, #14, #15, #22 | **New Future** | Active material picker in dock + `Shift+T` assign to selected faces + `Shift+RMB` pick + toolbar Texture Lock toggle (world-locked vs vertex-locked UVs during resize). | P0 | M |
| **Seamless UV Copy (`Alt+RMB` Wrap / `Shift+Alt+RMB` Match)** | #15, #19, #30 | **New Future** | Project active face UV seamlessly across shared edge (`Alt+RMB`) or copy exact material + UV scale/rotation (`Shift+Alt+RMB`). | P1 | M |
| **UV Peel along Curves / Arches** | #14, #28, #44 | **New Future** | Unwrap connected quad strips continuously along arc-length U/V at world texel density so brick arches and curved roads flow without distortion. | P1 | M |
| **Fast Texture Tool (`Ctrl+G`) — 2D UV Crop Overlay** | #15, #22, #40 | **New Future** | Pop-up 2D texture sheet inspector with grid-snapped UV crop rectangle mapped directly onto selected face(s) for trim sheets and brick blocks. | P1 | L |
| **Per-Brush Color Tinting & Prop Material Override** | #15, #26, #38, #44 | **New Future** | Use `set_instance_shader_parameter(&"albedo_tint", color)` (zero material duplication, 60 FPS safe) + quick `surface_material_override` slot on stamped props. | P1 | S |
| **Hotspot Trim-Sheet Auto-Mapping (`Alt+T` / `Alt+H` + Variation Cycle)** | #12, #14, #47 | **New Future** | Sidecar `.tres` Hotspot layout resource storing atlas UV rects; auto-matches face aspect ratio/size per-face (`Alt+T`) or unified group (`Alt+H`), cycling variants on repeat press. | P2 | L |
| **Vertex Blend Painting (`Shift+V`) on Brushes & Props** | #13, #18, #31, #42, #44 | **New Future** | Paint vertex `COLOR` RGBA weights directly on `MolotokBrush` meshes using a custom `.gdshader` 4-layer height-blended ORM material (`MMB` radius/strength drag). | P2 | L |
| **Overlay / Decal Placer + Atlas Sheet Crop -> Decal** | #40 | **New Future** | Native Godot 4 `Decal` surface-aligned stamper (depth, tint, cull mask) + 2D UV crop helper to stamp a single icon/sign from a decal sheet. | P2 | M |

### 3.6 Prefabs / Instances / Snapping
| Feature | Playlist Episodes | Molotok Status | Godot 4.8 Implementation Approach | Priority | Complexity |
|---|---|---|---|---|---|
| **Clean Drag-and-Drop Prefab Browser + Smart Thumbnail Auto-Invalidation** | #10, #36 | **Implemented in Overhaul** | Drag-and-drop only from dock (kills persistent blue ghost), fixed `_resolve_target_parent()` (never nests inside instanced prefabs), and material-mtime cache invalidation (`v2_`) in `MolotokThumbnailRenderer`. | P0 | S |
| **Editable `MolotokBrush` Prefabs (64 Converted) + On-Demand Convert to Brush + Editable Exporter** | #5, #22, #37 | **Implemented in Overhaul** | 64 geometric/opening `.tscn` prefabs converted to editable `MolotokBrush` (`serialize_children = true`, convex-only colliders), `Convert to Brush` rail button for any remaining GLB/mesh, and editable `MolotokPrefabExporter`. | P0 | M |
| **Drop / Snap to Floor (`Ctrl+Numpad 1`)** | #38 | **New Future** | Downward physics raycast from selected node(s) bottom AABB to rest flush on floor/terrain + UndoRedo. | P0 | S |
| **Surface-Normal Prop Alignment Toggle** | #42 | **New Future** | Optional align-to-surface-normal on prefab drop/move so wall planks, frames, and vents snap cleanly onto angled walls and shifted work planes. | P0 | S |
| **In-Place Mass Model / Prefab Variant Swap** | #36, #42 | **New Future** | Select 1..N stamped prefabs -> right-click catalog entry -> "Replace Selected" preserving exact transforms, parent, and UndoRedo. | P1 | S |
| **Multi-Node Prefab / Linked Instance Export (`Ctrl+Shift+G`)** | #5, #22, #37 | **New Future** | Pack any multi-node selection (preserving world offset) into a `.tscn` PackedScene and optionally replace selection in-place with an instantiated linked scene. | P1 | M |
| **Asset Spray / Foliage & Debris Scatter Tool** | #32, #44 | **New Future** | Multi-prefab brush painter with Radius, Min Spacing, Min/Max Count, Random Yaw/Scale, Normal Align, and "Avoid Prop Stacking" physics layer mask (Layer 1 Env vs 3 Interactive). | P2 | M |
| **Editor Physics & Cloth Drop Simulation (`Shift+C` + `Space`)** | #38, #42 | **New Future** | Temporary Jolt `RigidBody3D` / `SoftBody3D` step inside editor viewport; `Space` freezes settled transforms/baked cloth `ArrayMesh` back to static scene nodes with UndoRedo. | P2 | L |

### 3.7 Viewport / Camera / Grid UX
| Feature | Playlist Episodes | Molotok Status | Godot 4.8 Implementation Approach | Priority | Complexity |
|---|---|---|---|---|---|
| **4-Viewport Hammer Mode: 1:1 RMB Ortho Pan + Auto Lock Rotation + Reset Ortho** | #1, #2, #4 | **Implemented in Overhaul** | Re-entrancy-guarded calibrated RMB ortho pan (`compute_ortho_pan_delta`), automatic `Lock Rotation` on ortho viewports 1..3 + Reset Ortho button, bottom-left HUD pill, and projected 3D grid fallback if tilted. | P0 | M |
| **Clean Solid View Modes (`Solid Unshaded`, `Clay Grey`, `Lit`, `Wireframe`) across 1-View & 4-View** | #7, #11, #16 | **Implemented in Overhaul** | Defaults to `SOLID_UNSHADED` (`DEBUG_DRAW_UNSHADED`) + `CLAY_GREY` (`DEBUG_DRAW_LIGHTING`) paired with `MolotokBrushGizmoPlugin` drawing only clean n-gon perimeters (zero internal triangle clutter). | P0 | S |
| **Left-Side Vertical 3D Viewport Icon Tool Rail** | Hammer UI / User ask | **Implemented in Overhaul** | `MolotokToolRail` mounted in `EditorPlugin.CONTAINER_SPATIAL_EDITOR_SIDE_LEFT` with 15 monochrome `#e0e0e0` SVG icons + contextual tool options bar in bottom dock. | P0 | M |
| **Viewport Quick Hotkeys (`Shift+Z` Maximize, `F2/F3/F4/F5` Views, `F8` Wireframe Overlay, `Ctrl+Shift+E` Frame)** | #1, #2, #11, #41 | **New Future** | Register in `MolotokShortcuts` and route through `MolotokViewportController` to toggle active pane fullscreen/4-view, ortho directions, and wireframe overlay without mouse travel. | P0 | S |
| **Shifted Work Plane (`Shift+Q` Pick / `Alt+Shift+Q` Reset)** | #28, #29, #42 | **New Future** | Custom `Transform3D` work plane in `MolotokGridMath`; `Shift+Q` aligns grid, ortho overlay, brush creation, and gizmo axes to any clicked angled wall/floor face; `Alt+Shift+Q` resets to World XZ. | P1 | L |
| **Live Face/Edge Dimension Readout Overlay** | #2, #12, #29 | **New Future** | Draw world-meter dimensions (e.g. `4.00m × 3.00m`) on active/hovered/dragged brush edges and faces in 3D/Ortho viewport overlay. | P1 | S |
| **MMB Brush Radius/Strength Drag & Numeric Scale Type-In** | #31, #37 | **New Future** | Unified `MMB+Drag` (X=radius, Y=strength) for Spray/Paint/Sculpt tools + optional exact numeric input bar during transform/extrude. | P2 | S |

### 3.8 Lighting / Blockout Helpers
| Feature | Playlist Episodes | Molotok Status | Godot 4.8 Implementation Approach | Priority | Complexity |
|---|---|---|---|---|---|
| **Player Human-Scale Reference (`1.8m` Dummy / `1.64m` Bella Metric Grid)** | #1, #8, #47 | **Partial** (1.64m Bella metric texture shipped) | Add 1-click spawn/toggle editor-only `1.8m` human-scale silhouette dummy (`1.65m` eye-height line) for instant doorway/ceiling/stair clearance verification. | P0 | S |
| **Game View (`Shift+O`) & Fullbright/Lit Preview (`F5`/`F6`)** | #7, #8, #10, #11, #37 | **New Future** | `Shift+O` hides editor gizmos/tool-brushes/helper icons cleanly; `F5`/`F6` toggles Unshaded Fullbright vs Lit Preview in 3D viewport. | P0 | S |
| **Tool Face Materials (`nodraw`, `shadow_blocker`, `player_clip`)** | #6, #7, #35, #41 | **New Future** | Per-face flags/materials on `MolotokBrush`: `nodraw` (collision only, omitted from visual mesh), `shadow_blocker` (`SHADOWS_ONLY` cast shell for single-sided rooms so `DirectionalLight3D` never leaks through backfaces), `player_clip` (collision layer 1, invisible). | P1 | M |
| **1-Click Lighting & Reflection Helpers (Probe / FogVolume / God-Ray Rig)** | #8, #10, #11 | **New Future** | Quick-stamp presets in Molotok catalog: `ReflectionProbe` (auto-fitted to selected room AABB at eye height), `LightmapGI`/`VoxelGI` bounds, `FogVolume` + volumetric `SpotLight3D` god-ray rig, and Copy/Paste Transform/Color button. | P2 | M |
| **3D Skybox Helper (`SubViewport` 1/16 Parallax Rig)** | #37 | **New Future** | Optional BellaSDK template prefab for 1/16-scale 3D skybox synced to active player `Camera3D` for expansive outdoor vistas. | P2 | L |

---

## 4. Master Source 2 Hammer Shortcut Reference (Target Muscle Memory)

| Action | Source 2 Hammer | Molotok Target / Notes |
|---|---|---|
| Grid Smaller / Larger | `[` / `]` | `[` / `]` *(implemented)* |
| Selection Modes (Vert / Edge / Face / Object) | `1` / `2` / `3` / `5` | `1` Select, `2` Vertex, `3` Edge, `4` Face *(implemented)* |
| Wall / Block Tool | `Shift+B` | `Shift+B` *(implemented)* |
| Cut / Clip Plane | `C` / `Shift+X` | `C` Cut / `X` Clip *(implemented)* |
| Delete Face / Dissolve Edge | `Delete` / `Backspace` | `Delete` *(implemented)* / `Backspace` *(Phase 1.5)* |
| Flip Normals / Quick Thicken | `F` / `G` | Phase 1.5 |
| Repeat Last Action | `Shift+G` | Phase 1.5 |
| Isolate / Hide / Unhide All | `Ctrl+H` / `H` / `U` | Phase 1.5 |
| Grid Nudge / World-Local Toggle | `Shift+Arrows` / `Tab` | Phase 1.5 |
| Detach Faces / Merge / Connect-Loop Cut | `Alt+N` / `M` / `V` | Phase 1.5 |
| Edge Bevel / Edge Inset / Arch | `F` (edge) / `N` / `Y` | `Shift+A` Arc *(implemented)*; Bevel/Inset *(Phase 2)* |
| Bridge / Curved Bridge / Fill Hole | `B` / `Alt+B` / `P` | Phase 2 |
| Soft Normals / Mirror Plane / Pivot Shift | `J` / `Shift+F` / `Insert` | Phase 2 |
| Pick / Reset Shifted Work Plane | `Shift+Q` / `Alt+Shift+Q` | Phase 2 |
| Apply Material / Eyedropper / UV Copy | `Shift+T` / `Shift+RMB` / `Alt+RMB` | Phase 1.5 – Phase 2 |
| Fast Texture Crop / Hotspots | `Ctrl+G` / `Alt+T` & `Alt+H` | Phase 2 – Phase 3 |
| Drop to Floor / Create Instance | `Ctrl+Numpad 1` / `Ctrl+Shift+G` | Phase 1.5 – Phase 2 |
| Maximize 3D / Views / Game View / Wireframe | `Shift+Z` / `F2–F5` / `Shift+O` / `F8` | Phase 1.5 |
| Vertex Blend Paint / Sculpt / Physics Drop / Tile Mesh | `Shift+V` / `Shift+D` / `Shift+C` / `Ctrl+Shift+I` | Phase 3 |

---

## 5. Phased Action Checklist

### Phase 1 — B-Rep Core, Bugfixes & Essential Workflow (Current Overhaul + Immediate Follow-ups)
- [x] Generalized B-Rep `MolotokBrush` (`StaticBody3D`, convex-only Jolt colliders, `from_wall_brush`, `from_mesh`)
- [x] 8 Core Primitives (`MolotokPrimitives`: Wall, Floor/Ceiling, Box, Wedge, Cylinder, Arch, Sphere, Stairs)
- [x] `MolotokBrushGizmoPlugin` (3D viewport picking + clean n-gon perimeter wireframe)
- [x] Sub-object tools (`Select`, `Vertex`, `Edge` + Subdivide, `Face Push/Pull` + flush auto-dissolve + `Delete`, `Cut`, `Clip` + Halve V/H, `Arc`)
- [x] 90° cardinal wall snap default + grid-edge alignment + selection sync across brushes
- [x] Left-side vertical icon rail (`MolotokToolRail`) + contextual tool bar + 15 SVG icons
- [x] 4-Viewport Hammer fixes (1:1 RMB ortho pan, auto Lock Rotation + Reset Ortho, `Solid Unshaded` / `Clay Grey` / `Lit` / `Wireframe` across 1-view & 4-view, bottom-left HUD pill)
- [x] Drag-and-drop only prefab placement (no stuck blue ghost) + 4 color-coded 4m metric Bella dev textures + auto-invalidating thumbnail cache + 64 converted `MolotokBrush` prefabs
- [ ] **Flip / Invert Face Normals (`F`)** for 1-mesh hollow room shells
- [ ] **Quick Thicken / Shell (`G`)** at current grid step (with delete-backfaces option)
- [ ] **Repeat Last Transform / Action (`Shift+G`)** with UndoRedo
- [ ] **Dissolve Edges (`Backspace`)**, **Detach Faces (`Alt+N`)**, and **Merge Brushes/Seams (`M`)**
- [ ] **Connect Vertices / Edge Loop Cut (`V`)** and **Quad Slice (`M×N`)**
- [ ] **Smart Selection Queries** (Edge Loop double-click, Edge Ring `G`, Coplanar `Alt+DblClick`, Invert `Ctrl+I`, Object->Faces `Shift+3`)
- [ ] **Isolate Selected (`Ctrl+H`)**, **Hide (`H`)**, **Unhide All (`U`)**, **Grid Nudge (`Shift+Arrows`)**, and **World/Local Toggle (`Tab`)**
- [ ] **Per-Face Material Assign (`Shift+T`)**, **Eyedropper (`Shift+RMB`)**, **Align UV to Grid**, and **Texture Lock** toggle
- [ ] **Drop / Snap to Floor (`Ctrl+Numpad 1`)** and **Surface-Normal Prop Alignment** toggle
- [ ] **Viewport Hotkeys** (`Shift+Z` maximize, `F2`–`F5` ortho/3D views, `F8` wireframe overlay, `Ctrl+Shift+E` frame selected, `Shift+O` Game View, `F5`/`F6` Fullbright/Lit)
- [ ] **1-Click Human-Scale Reference Dummy (`1.8m` / `1.65m` eye height)**

### Phase 2 — Architectural Power Tools (High-Leverage Speed & Non-90° Levels)
- [ ] **Shifted Work Plane (`Shift+Q` Pick / `Alt+Shift+Q` Reset)** aligning grid, ortho views, and creation tools to any angled face
- [ ] **Edge Bevel (`F`)** and **Edge Offset / Inset (`N`)** (enables `2-4-2` instant smooth doorframe/arch workflow)
- [ ] **Bridge (`B`)**, **Interpolated Curved Bridge (`Alt+B` Arc / S-Curve with adjustable steps)**, and **Fill Hole (`P`)**
- [ ] **Soft / Hard Edge Normals (`J`)** + colored Hard/Soft Edge gizmo overlay
- [ ] **Edge Extrude (`Shift+Drag` open edge)** and **Scale-Extrude (`E`+`Shift+Drag`)**
- [ ] **Interactive Pivot Shift (`Insert`)** (grid snap + World Origin / Center snap)
- [ ] **Interactive Mirror Plane (`Shift+F`)** with flipped winding + UndoRedo
- [ ] **Simultaneous Multi-Brush Plane Clip (`Shift+X`)**, **Freehand Face Knife (`C`)**, and **Quad Circular/Octagonal Hole Punch Macro**
- [ ] **UV Peel along Curves/Arches**, **Seamless UV Wrap Copy (`Alt+RMB` / `Shift+Alt+RMB`)**, and **Fast Texture Tool (`Ctrl+G` 2D UV Crop)**
- [ ] **Per-Brush Color Tint (`set_instance_shader_parameter`)** and **Prop Material Override** slot
- [ ] **In-Place Mass Prefab Variant Swap** and **Multi-Node Linked Instance Export (`Ctrl+Shift+G`)**
- [ ] **Tool Face Materials** (`nodraw`, `shadow_blocker` `SHADOWS_ONLY` hull, `player_clip`)
- [ ] **Static Cable / Spline Path Tool** (`Path3D` tube generator)
- [ ] **Live Face/Edge Dimension Readout Overlay** in 3D & Ortho viewports

### Phase 3 — Environment Art, Dressing & Procedural Multipliers
- [ ] **Hotspot Trim-Sheet Auto-Mapping (`Alt+T` / `Alt+H` + variation cycle)** via sidecar `.tres` layout resource
- [ ] **Asset Spray / Foliage & Debris Scatter Tool** (multi-asset pool, spacing, random yaw/scale, Layer 1 vs 3 anti-stack mask, `MMB` radius/strength drag)
- [ ] **Editor Physics & Cloth Drop Simulation (`Shift+C` + `Space`)** using Jolt `RigidBody3D` / `SoftBody3D` -> freeze static transforms/mesh
- [ ] **Overlay / Decal Placer + Atlas Sheet Crop -> `Decal`**
- [ ] **Vertex Blend Painting (`Shift+V`)** on `MolotokBrush` & props (4-layer `.gdshader` height-blended ORM)
- [ ] **Modular Tile Meshes (`Ctrl+Shift+I`)** (pipes, girders, ducts, cable conduits, catwalks, concrete trim)
- [ ] **Selection Sets / Layer Groups** (visibility, lock, export exclusion) and **Select Similar (`Ctrl+Alt+O`)**
- [ ] **N-gon Detector Overlay** and **Numeric Scale/Transform Type-In HUD**
- [ ] **Subdivision & Displacement Mesh Sculpting (`Shift+D`)** (caves, overhangs, seamless terrain collars)
- [ ] **1-Click Lighting/Probe/Volumetric God-Ray Presets** and optional **1/16 3D Skybox Rig**
