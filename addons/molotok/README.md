# Molotok

Source/Hammer-inspired B-Rep brush modeling, 1 m grid snapping, Hammer 4-viewport helper, and visual prefab browser for **BellaSDK**.

Requires Godot 4.8.

## Enable it

Molotok is enabled by default in `project.godot`.

To toggle it manually, open **Project > Project Settings > Plugins**, locate **Molotok**, and check **Enable**. No editor restart is required.

## Editor UI & Dock

When enabled, Molotok adds two editor surfaces:

- **Molotok bottom dock** (`MolotokDock`) — Grid step presets (`0.25 m`, `0.5 m`, `1.0 m`, `2.0 m`, `4.0 m`), Sync Snap, persistent Work Plane status badge (**Plane: World** / **Plane: Shifted**) with **Reset Plane**, Align Normal, Drop to Floor, Hammer 4-viewport toggle, Reset Ortho, orthographic shading mode, active material picker, Texture Lock, contextual Vertex/Edge/Face/Clip/Work Plane toolbars, **Save Prefab**, **Shortcuts**, and the searchable visual asset browser.
- **Left 3D viewport tool rail** (`MolotokToolRail`) — Quick access to Select, Vertex, Edge, Face/Push-Pull, Cut, Clip, Arc, Wall, Floor, Box, Wedge, Cylinder, Sphere, Stairs, Pipe, **Pick Work Plane**, and **Convert to Editable Brush**.

## Core Node Types

- **`MolotokBrush`** (`addons/molotok/molotok_brush.gd`) — Indexed face-vertex B-Rep `StaticBody3D` (physics layer 1, mask 0) supporting n-gon faces, automatic convex collision generation, per-face materials and UV controls, and built-in tool materials (`Nodraw`, `Shadow Blocker`, `Player Clip`). Defaults to `res://prefabs/materials/prefab_grid_grey.tres`.
- **`MolotokPipe`** (`addons/molotok/molotok_pipe.gd`) — Procedural swept pipe `StaticBody3D` along a local-space polyline with configurable `radius`, `sides`, `bend_radius`, `bend_steps`, `end_caps`, and flange rings.

## Common Workflows

1. **Block out a room:** Set your grid step (`[` / `]`), pick **Box** or **Wall** (`Shift+B`) from the left tool rail, and drag in the 3D viewport to create `MolotokBrush` geometry.
2. **Refine geometry:** Press `2` (Vertex), `3` (Edge), or `4` (Face / Push-Pull) to reshape faces, `X` to clip/bisect, `C` to cut polygons, or `M` to merge multiple brushes.
3. **Build on angled faces:** Click **Pick Work Plane** on the left tool rail (or press `Shift+Q`) and click a sloped face to align the snapping grid. The dock badge highlights as **Plane: Shifted** until you click **Reset Plane** (or press `Alt+Shift+Q`).
4. **Place modular prefabs:** Filter the bottom dock to **Prefabs and Props** (scans `res://prefabs/`, `res://environment/factory_shells/`, `res://props/`, plus gameplay entities and materials), drag an item into the 3D viewport, and press `Ctrl+Numpad 1` to drop it to the floor.
5. **Apply materials & tool faces:** Choose a material in the dock and press `Shift+T` on selected faces, or click **Nodraw**, **Shadow Blocker**, or **Player Clip** in the contextual Face bar.
6. **Export reusable prefabs:** Select your finished brush assembly and press `Ctrl+Shift+P` (**Save Selection as Prefab**) to save a `.tscn` under `res://prefabs/custom/`.

## Keyboard Shortcuts

Molotok registers 25 customizable shortcuts (grid stepping `[` / `]`, tool modes `1`–`4`, `C`, `X`, `Shift+A`, `Shift+B`, `I`, topology ops `Delete`, `Backspace`, `Alt+N`, `M`, `V`, `B`, `F`, `G`, materials `Shift+T`, `Shift+L`, prefab/placement `Ctrl+Shift+P`, `Ctrl+Numpad 1`, and work plane `Shift+Q`, `Alt+Shift+Q`).

Click **Shortcuts** in the Molotok dock toolbar to view or rebind any action, or read the complete [Molotok Shortcut Reference](../../docs/guides/molotok_shortcuts.md).

## What this plugin writes

- `user://molotok_shortcuts.cfg` — Persisted custom keybindings (`[shortcuts]` section)
- `res://prefabs/custom/` — Custom `.tscn` prefabs exported via **Save Selection as Prefab**
- `addons/molotok/asset_roots` in `ProjectSettings` — Configurable list of directories scanned by the visual asset browser

## Further Reading

- [Creator Level-Building Quickstart](../../docs/guides/level_building_quickstart.md)
- [Molotok Shortcut Reference](../../docs/guides/molotok_shortcuts.md)
- Worked example scene: `levels/sdk_starter.tscn`
