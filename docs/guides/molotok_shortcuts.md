# Molotok Shortcut Reference

Complete reference for all **25 default keyboard shortcuts** defined in `addons/molotok/editor/molotok_shortcuts.gd` (`MolotokShortcuts.ACTION_ORDER`), plus viewport navigation controls and key rebinding instructions.

---

## Default Keyboard Shortcuts

### Grid & Tool Selection

| Action ID | Label | Default Shortcut | Purpose |
|---|---|---|---|
| `grid_smaller` | Smaller Grid | `[` | Decrease active grid snap step (`4.0 → 2.0 → 1.0 → 0.5 → 0.25 m`) |
| `grid_larger` | Larger Grid | `]` | Increase active grid snap step (`0.25 → 0.5 → 1.0 → 2.0 → 4.0 m`) |
| `tool_select` | Select Tool | `1` | Switch to brush/object selection mode |
| `tool_vertex` | Vertex Tool | `2` | Switch to vertex editing mode on selected `MolotokBrush` |
| `tool_edge` | Edge Tool | `3` | Switch to edge editing mode on selected `MolotokBrush` |
| `tool_face` | Face / Push-Pull Tool | `4` | Switch to face selection and push-pull extrusion mode |

### Geometry Creation & Slicing Tools

| Action ID | Label | Default Shortcut | Purpose |
|---|---|---|---|
| `tool_cut` | Cut Tool | `C` | Draw custom face cuts across brush polygons |
| `tool_clip` | Clip / Bisect Tool | `X` | Slice a brush along a clipping plane (Keep Both / Front / Back) |
| `tool_arc` | Arc Tool | `Shift+A` | Generate arched brush segments along selected geometry |
| `tool_wall` | Wall Tool | `Shift+B` | Draw multi-segment wall brushes snapped to the grid |
| `tool_pipe` | Pipe Tool | `I` | Draw a swept `MolotokPipe` polyline with rounded bends |

### Topology & Brush Operations

| Action ID | Label | Default Shortcut | Purpose |
|---|---|---|---|
| `delete_element` | Delete Face / Cut | `Delete` | Delete the currently selected face or active cut |
| `dissolve_edge` | Dissolve Edge | `Backspace` | Dissolve selected edges and merge adjacent coplanar faces |
| `detach_faces` | Detach Faces | `Alt+N` | Split selected faces into a separate `MolotokBrush` node |
| `merge_brushes` | Merge Brushes | `M` | Combine multiple selected `MolotokBrush` nodes into one brush |
| `connect_or_loop_cut` | Connect / Loop Cut | `V` | Connect selected vertices or insert an edge loop cut |
| `bridge_edges` | Bridge Edges | `B` | Create connecting faces between selected open edges |
| `flip_normals` | Flip Normals | `F` | Invert face winding and normals on selected faces or brush |
| `quick_thicken` | Quick Thicken | `G` | Solidify open faces into a closed thick shell |

### Materials, Prefabs & Placement

| Action ID | Label | Default Shortcut | Purpose |
|---|---|---|---|
| `apply_material` | Apply Material | `Shift+T` | Apply the active Molotok material to selected faces |
| `toggle_texture_lock` | Toggle Texture Lock | `Shift+L` | Lock or unlock UV coordinates when moving brush geometry |
| `save_prefab` | Save Selection as Prefab | `Ctrl+Shift+P` | Export the current selection to `res://prefabs/custom/` |
| `drop_to_floor` | Drop to Floor | `Ctrl+Shift+D` | Drop selected nodes down onto the nearest floor surface below |

### Work Plane

| Action ID | Label | Default Shortcut | Purpose |
|---|---|---|---|
| `pick_work_plane` | Pick Work Plane | `Shift+Q` | Enter face-pick mode to align the active grid and brush creation plane to any sloped or angled face |
| `reset_work_plane` | Reset Work Plane | `Alt+Shift+Q` | Reset the active work plane back to the default world grid (`Transform3D.IDENTITY`) |

> **Work Plane Workflow:** You can also start face picking from the **Pick Work Plane** button at the bottom of the left 3D tool rail (press `Esc`, short-click `RMB`, or click **Cancel** in the dock bar to restore your previous tool). While shifted, the persistent **Plane: Shifted** badge stays highlighted next to the grid controls in the Molotok dock; click **Reset Plane** or press `Alt+Shift+Q` to return to **Plane: World**.

---

## Viewport Controls

In addition to the 25 rebindable actions above, Molotok provides built-in viewport mouse controls:

- **`RMB Drag` (Orthographic Viewports):** 1:1 orthographic pan in Hammer 4-viewport mode.
- **`Esc` or Short `RMB` Click:** Cancel the active drawing, slicing, or work-plane picking tool.

---

## Rebinding Shortcuts

You can customize any of the 25 Molotok shortcuts directly inside the Godot editor:

1. Open the **Molotok** bottom dock and click the **Shortcuts** button in the toolbar.
2. In the **Molotok Shortcuts** dialog, locate the action you want to change and click **Rebind**.
3. While the row shows `Listening...` / `Press key...`, press your desired key combination. Modifier keys (`Ctrl`, `Shift`, and `Alt`) are captured automatically with the non-modifier key.
4. To restore all 25 actions to their factory defaults at any time, click **Reset Defaults** at the bottom of the dialog.

### Where Custom Bindings Are Saved

Molotok persists your custom bindings using Godot's `ConfigFile` at:

```text
user://molotok_shortcuts.cfg
```

All entries are stored under the `[shortcuts]` section (`<action>_keycode`, `<action>_ctrl`, `<action>_shift`, and `<action>_alt`). Missing keys automatically fall back to the built-in defaults, so you can delete `user://molotok_shortcuts.cfg` at any time to perform a clean reset.

---

## Related Guides

- [Creator Level-Building Quickstart](level_building_quickstart.md) — Step-by-step tutorial for blocking out rooms, placing prefabs, and wiring event triggers.
