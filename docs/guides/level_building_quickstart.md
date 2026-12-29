# Creator Level-Building Quickstart

Build and play your first interactive level in **BellaSDK** using **Molotok** brushes, the **1 m modular prefab library**, and the **DeTour Event Sequencer**.

---

## Prerequisites & Opening the Starter Scene

1. **Install Godot 4.8** (pinned in `.godot-version` as `4.8-stable`).
2. **Bootstrap assets** (either mode works for learning the level-building workflow):
   - **Stubs mode** (no large downloads or Git LFS required):
     ```bash
     ./tools/scripts/update_assets.sh --mode stubs
     ```
   - **Full mode** (complete commissioned 3D models, textures, and audio):
     - **Manual archive download (default):** `tools/scripts/asset_manifest.json` leaves the external archive `url` empty by default. Download the full project archive (>4 GB) from the [Google Drive Full Project Folder](https://drive.google.com/drive/folders/1EIplMuRXGZBpfP5XdidS_mtlFUrvjh8J?usp=drive_link), run `./tools/scripts/update_assets.sh --mode reset` if you previously ran `stubs` mode, and extract its `assets/`, `npcs/`, and optional `addons/` folders into the repository root.
     - **Automated LFS-only sync or archive mirror URL:**
       ```bash
       # Pull tracked Git LFS assets only (exits 0 without external archive URL):
       ./tools/scripts/update_assets.sh --mode full --lfs-only

       # Or point full mode at an external archive URL:
       ./tools/scripts/update_assets.sh --mode full --archive-url <https-archive-url>
       ```
3. **Open `project.godot` in Godot 4.8.**
   Both first-party creator plugins are enabled by default in `project.godot`:
   - **Molotok** (`addons/molotok/`) — B-Rep brush modeling, 3D tool rail, grid snapping, Hammer 4-viewport helper, and visual prefab browser.
   - **DeTour Event Sequencer** (`addons/detour_event_sequencer/`) — Hammer-style I/O trigger volumes, gate conditions, and event sequences.
4. **Open `levels/sdk_starter.tscn`** to inspect a self-contained worked example that runs cleanly in both `stubs` and `full` mode.

> **Tip:** Press **Play (`F5`)** at any time. In `stubs` mode, `levels/testbed_loader.tscn` automatically launches `levels/sdk_starter.tscn`. Default player controls are `WASD` move, `Space` jump, `Shift` sprint, `Ctrl` crouch, `E` interact, `F` flashlight, and `Esc` pause game / open pause menu.

---

## Step 1: Block Out Geometry with Molotok Brushes

![Molotok Editor & 3D Tool Rail](../images/molotok_editor_overview.webp)

**Molotok** adds two panels to the Godot 3D editor:
- A **Molotok** bottom dock with grid snap presets, material controls, Hammer 4-viewport toggle, and the visual asset browser.
- A **left 3D viewport icon rail** for switching between selection, topology editing, and primitive creation tools.

### Creating and Shaping a `MolotokBrush`

1. **Set your grid step** in the Molotok dock toolbar or with `[` (Smaller Grid) and `]` (Larger Grid). Available presets are `0.25 m`, `0.5 m`, `1.0 m`, `2.0 m`, and `4.0 m` (default `0.25 m`).
2. **Place a brush primitive** using the left 3D tool rail:
   - Choose **Box**, **Wall** (`Shift+B`), **Floor**, **Wedge**, **Cylinder**, **Sphere**, **Stairs**, or **Pipe** (`I`).
   - Drag in the 3D viewport to create a `MolotokBrush` (`StaticBody3D` on physics layer 1 with automatic convex collision and `res://prefabs/materials/prefab_grid_grey.tres` applied by default) or a `MolotokPipe` along a polyline.
3. **Edit vertices, edges, and faces** directly in the viewport:
   - Press `1` (**Select Tool**), `2` (**Vertex Tool**), `3` (**Edge Tool**), or `4` (**Face / Push-Pull Tool**).
   - Drag a face handle to extrude or recess walls, platforms, and alcoves.
   - Use **Cut Tool** (`C`), **Clip / Bisect Tool** (`X`), **Connect / Loop Cut** (`V`), **Bridge Edges** (`B`), **Arc Tool** (`Shift+A`), **Merge Brushes** (`M`), **Detach Faces** (`Alt+N`), and **Quick Thicken** (`G`).
   - Need to edit an existing `CSGBox3D` or `MeshInstance3D`? Select it and click **Convert to Editable Brush** at the bottom of the left tool rail.
4. **Apply materials and tool faces**:
   - Pick an active material in the Molotok dock and press `Shift+T` (**Apply Material**) on selected faces.
   - Toggle **Texture Lock** (`Shift+L`) to keep UVs anchored while moving geometry.
   - Use the built-in tool material presets in the contextual Face bar for optimization and invisible blockers:
     - **Nodraw** (`prefabs/materials/tools/tool_nodraw.tres`) — solid collision, hidden at runtime.
     - **Shadow Blocker** (`prefabs/materials/tools/tool_shadow_blocker.tres`) — casts shadows at runtime, non-solid.
     - **Player Clip** (`prefabs/materials/tools/tool_player_clip.tres`) — blocks player movement on physics layer 1, hidden at runtime.
5. **Build on angled surfaces with the shifted work plane**:
   - Click **Pick Work Plane** at the bottom of the left tool rail (or press `Shift+Q`), then click any sloped roof, ramp, or angled brush face (or press `Enter` while hovering it) to align the snapping grid to that face. Press `Esc`, short-click `RMB`, or click **Cancel** in the contextual dock bar to abort and restore your previous tool.
   - While active, the persistent **Plane: Shifted** badge stays highlighted next to the grid controls in the Molotok dock. Click **Reset Plane** (or press `Alt+Shift+Q`) to return to the default World Grid.
6. **Switch to Hammer 4-Viewport mode** from the Molotok dock toolbar whenever you want synchronized Perspective + Top/Front/Side orthographic views (`RMB Drag` pans 1:1 in orthographic viewports; `Esc` or a short `RMB` click cancels the active tool).

See the [Molotok Shortcut Reference](molotok_shortcuts.md) for all 25 default keybindings and instructions for rebinding keys.

---

## Step 2: Place Modular Prefabs from `prefabs/`

BellaSDK ships with a **1 m-grid modular prefab library** (`prefabs/`) organized into **9 geometry category folders** plus a shared `materials/` folder. Every prefab root is a `StaticBody3D` on physics layer 1 with convex collision shapes.

| Category Folder | Contents |
|---|---|
| `prefabs/primitives/` | 41 core geometric blocks: cubes, slabs, walls, wedges, beams, pillars, arches, domes, and prisms |
| `prefabs/architecture/` | 15 architectural kit pieces: cut/edge/capital columns, catwalks, and curved inner/outer corners |
| `prefabs/openings/` | 20 doorway and window wall modules: single/double door walls, frames, and thin/thick window walls |
| `prefabs/stairs/` | 10 vertical circulation pieces: 1 m–4 m straight stairs, spiral stairs, landings, and clip variants |
| `prefabs/vertical/` | 9 vertical traversal and shaft modules |
| `prefabs/mep/` | 22 mechanical, electrical, and plumbing pieces: ducts, pipes, and vents |
| `prefabs/rails/` | 4 modular rail track pieces: straight, 90° curve, X-junction, and Y-junction |
| `prefabs/gothic/` | 46 gothic stone arches, vaults, ribs, and pillars |
| `prefabs/medieval/` | 37 medieval stonework and timber modules |

Shared world-triplanar materials live in `prefabs/materials/` (`prefab_grid_grey.tres`, `prefab_accent_orange.tres`, `prefab_gothic_stone.tres`, `prefab_mep_dark.tres`, plus `tools/`).

> **Clean Clone & Asset Mode Note:** Shared `prefabs/materials/` resources reference tracked metric grid textures under `prefabs/materials/textures/`, so pure `MolotokBrush`-based prefabs (including `prefabs/primitives/`, `prefabs/openings/`, and `prefabs/architecture/arch_column_*.tscn`) embed their meshes directly inside the `.tscn` and work out of the box on clean clones (and in `stubs` mode) with zero external downloads. GLB-backed prefabs (such as `stairs/`, `mep/`, `gothic/`, and `medieval/`) require `full` mode assets under `assets/models/prefabs/`.

### Dragging and Snapping Prefabs in Molotok

1. Open the **Molotok** bottom dock and set the filter to **Prefabs and Props** (or search by name, such as `arch_column` or `prim_cube`).
2. Drag a thumbnail from the browser into the 3D viewport. Molotok snaps the instance to the active grid step.
3. Toggle **Align Normal** in the dock toolbar if you want dropped nodes to tilt to match sloped surfaces.
4. Select any placed node and press `Ctrl+Shift+D` (**Drop to Floor**) to snap it cleanly onto the surface below.
5. **Save your own prefabs:** Select one or more brushes/nodes and press `Ctrl+Shift+P` (**Save Selection as Prefab**) to export a reusable `.tscn` into `res://prefabs/custom/`.

---

## Step 3: Wire Interactive Events with `EventSequenceTrigger`

Use **DeTour Event Sequencer** to connect triggers, doors, lights, signage, audio, and cinematic steps without writing boilerplate scripts.

### Wiring a Door & Signage Sequence

1. **Add a trigger:** Instance `triggers/event_sequence_trigger.tscn` into your level (or add an `EventSequenceTrigger` node with a `CollisionShape3D` child).
2. **Select the trigger** in the Scene tree. The **Event Sequence** bottom dock opens automatically, and 3D directional arrows (`EventSequenceTriggerLinks`) appear in the viewport:
   - **Amber** — Action step targets
   - **Cyan** — Gate condition targets
   - **Magenta** — Node parameter targets
   - **Green** — Signal source input (in `NODE_SIGNAL` mode)
3. **Choose a `TriggerMode`:**
   - **`VOLUME_ENTRY`** — Fires when a physics body on the enabled activator layers enters the `Area3D` (`Player` = Layer 2, `Interactive` = Layer 3, `Debris` = Layer 4, `Enemies` = Layer 5).
   - **`NODE_SIGNAL`** — Fires when a chosen scene node emits a specific signal (for example, `IndustrialDoor.state_changed`).
   - Enable **Trigger Once** if the sequence should fire only once per session.
4. **Add optional `EventCondition` gates** (all conditions must pass before steps execute):
   - `VOLUME_HAS_LAYER` — Requires an overlapping body on a specific physics layer.
   - `VOLUME_HAS_NODE` — Requires a specific scene node inside the trigger volume.
   - `PROPERTY_COMPARE` — Compares a property on a target node or the activator (`EQUAL`, `NOT_EQUAL`, `GREATER`, `LESS`).
5. **Add `EventStep` actions** in the sequence list:
   - Pick an execution mode (`SEQUENTIAL`, `PARALLEL`, `WAIT_SIGNAL`, or `WAIT_LOOK`) and a step type (`CALL_METHOD`, `SET_PROPERTY`, `PLAY_AUDIO`, `SCREEN_FADE`, `LOOK_AT`, `MOVE_OFFSET`, `PLAYER_LOCK`, and more).
   - Click the target picker (or **Use Selected**) to assign a target node. Hammer-style wildcards (`*` and `?`) are supported for targeting groups of sibling or descendant nodes (for example, `HallLight_*`).
   - Example:
     - **Step 1:** `CALL_METHOD` -> Target `../IndustrialDoor`, Method `interact`
     - **Step 2:** `SET_PROPERTY` -> Target `../DoorSignage`, Property `text`, Parameter `"DOOR SEQUENCE TRIGGERED"`

### Inspecting the Worked Example in `levels/sdk_starter.tscn`

Open `levels/sdk_starter.tscn` in Godot to see Molotok brushes and event triggers working together cleanly even on a bare fresh clone without stubs:
- **`MolotokSection`** — Worked `MolotokBrush` platform, cover wall, crates, and columns using self-contained `StandardMaterial3D` sub-resources.
- **`DoorApproachTrigger`** — An `EventSequenceTrigger` in front of `IndustrialDoor` that automatically calls `IndustrialDoor.interact()` and updates `DoorSignage.text` when the player walks into the trigger volume.
- **Try adding modular prefabs:** Drag `MolotokBrush`-based pieces from `prefabs/primitives/` or `prefabs/architecture/` (such as `prim_cube_1m`, `prim_arch_semicircle_4m`, or `arch_column_cut_4m`) directly into the arena from the Molotok dock—no extra asset bootstrap is required on clean clones (GLB-backed categories such as `stairs/`, `mep/`, `gothic/`, and `medieval/` require `full` mode assets).

---

## Step 4: Playtest & Iterate

1. Press **Run Current Scene (`F6`)** to test your level directly, or **Play (`F5`)** to launch through `levels/testbed_loader.tscn`.
2. Walk up to `DoorApproachTrigger` in `levels/sdk_starter.tscn` to see `IndustrialDoor` swing open and `DoorSignage` update in real time.
3. Use `E` on `IndustrialDoor` to toggle it manually, climb `StarterLadder` onto the mezzanine, and inspect the `MolotokSection` brushes in the back room.

---

## Next Steps

- Keep the [Molotok Shortcut Reference](molotok_shortcuts.md) handy while blocking out rooms.
- Read `addons/molotok/README.md` and `addons/detour_event_sequencer/README.md` for plugin-specific details and dock reference.
- Browse the API Reference for `MolotokBrush`, `MolotokPipe`, `EventSequenceTrigger`, `EventCondition`, `EventStep`, and `IndustrialDoor`.
