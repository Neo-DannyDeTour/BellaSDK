# Molotok Level Design Plugin

**Molotok** is BellaSDK's active in-editor level design toolkit (`addons/molotok/`). It integrates directly into Godot's standard 3D viewport with a bottom prefab browser dock, a collapsible left-side tool rail, grid snapping, B-Rep brush & pipe modeling tools, and an optional Hammer-style 4-viewport layout.

---

## Core Workflows

### 1. Browsing and Placing Prefabs
1. Open the **Molotok** tab in Godot's bottom panel.
2. Filter assets by root folder (`prefabs`, `factory_shells`, etc.), category, or search text.
3. Drag an item into the 3D viewport, or click to arm the grid-snapped ghost placer:
   - **Left Click**: Stamp once and disarm (single-shot mode).
   - **Shift + Left Click**: Stamp repeatedly while staying armed.
   - **Esc** or **Short Right Click**: Cancel placement.

### 2. Modeling Brushes & Primitives (Left 3D Tool Rail)
The left side of the 3D viewport displays the **Molotok Tool Rail**, grouped into two sections:
- **Edit Tools**: `Select`, `Vertex`, `Edge`, `Face` (Push/Pull), `Cut` (openings), `Clip` (bisect), and `Arc`.
- **Primitives**: `Wall`, `Floor`, `Box`, `Wedge`, `Cylinder`, `Arch` (arch block), `Sphere`, `Stairs`, and `Pipe`.
- **Convert**: Converts a selected `MeshInstance3D`, `CSGShape3D`, or `MolotokWallBrush` into an editable `MolotokBrush`.

**Rail Chrome Controls:**
- Click **`◀` / `▶`** at the top of the rail to collapse or expand the tool rail when you want more 3D viewport space.
- Click **`Aa`** to toggle compact text labels beside every tool icon.

### 3. Saving Custom Brushes as Prefabs
1. Select a `MolotokBrush` or `MolotokWallBrush` in the scene.
2. Click **Save Prefab** in the Molotok dock toolbar (or press `Ctrl+Shift+P` while Molotok context is active).
3. Enter a name to export a grid-aligned, convex-colliding `.tscn` into `res://prefabs/custom/`.

---

## Shortcuts & Active-Context Scoping

To avoid colliding with native Godot 3D shortcuts (`X`, `C`, `1`–`4`, `[`, `]`, `F`, `G`, `M`, `B`, `V`, `I`, etc.), **Molotok single-key shortcuts are active only when**:
- A Molotok modeling or pipe tool is active, **or**
- The Molotok prefab placer is armed, **or**
- A `MolotokBrush` or `MolotokWallBrush` node is currently selected.

When Molotok is idle (`ToolMode.NONE`, no brush selected, no placer armed), all native Godot 3D viewport shortcuts pass through untouched.

- **Enter / Exit Molotok Mode from idle**: `Ctrl+Shift+M` (switches into `Select` mode from idle, or exits back to idle).
- **Exit active tool**: `Esc` or a short right-click in the 3D viewport.

### Default Shortcuts

| Action | Default Binding | Scope |
| --- | --- | --- |
| Enter / Exit Molotok Mode | `Ctrl+Shift+M` | Always available in 3D viewport |
| Cancel / Exit Active Tool | `Esc` / Short RMB | Active tool or armed placer |
| Smaller / Larger Grid | `[` / `]` | Active Molotok context |
| Select / Vertex / Edge / Face | `1` / `2` / `3` / `4` | Active Molotok context |
| Cut / Clip / Pipe | `C` / `X` / `I` | Active Molotok context |
| Arc / Wall | `Shift+A` / `Shift+B` | Active Molotok context |
| Delete Face / Cut | `Delete` | Active brush tool |
| Dissolve Edge | `Backspace` | Active brush tool (Edge mode / edge selected) |
| Connect / Loop Cut | `V` | Active brush tool (Vertex or Edge mode) |
| Bridge Edges | `B` | Active Molotok context (Edge mode / 2+ edges) |
| Detach Faces | `Alt+N` | Active Molotok context (Face mode / face selected) |
| Merge Brushes | `M` | Active Molotok context |
| Flip Normals / Quick Thicken | `F` / `G` | Active Molotok context |
| Save Selection as Prefab | `Ctrl+Shift+P` | Active Molotok context |

To customize or reset keybindings, click **Shortcuts** in the Molotok dock toolbar. Custom bindings are saved to `user://molotok_shortcuts.cfg`.

---

## Troubleshooting

- **Pressing `1`–`4`, `C`, `X`, `[`, or `]` does not switch Molotok tools**: Molotok is idle so Godot's native 3D shortcuts remain usable. Press `Ctrl+Shift+M`, click a tool on the left rail, or select a `MolotokBrush` first.
- **Native Godot transform axis keys (`X`, `C`, etc.) are triggering Molotok instead**: A Molotok tool is active or a `MolotokBrush` is selected. Press `Esc` to exit the active Molotok tool and deselect the brush to return to standard Godot editing.
- **Tool rail covers part of the 3D viewport**: Click **`◀`** at the top of the rail to collapse it to a single toggle button, or turn off **`Aa`** labels to return to compact icons.
- **Keybindings feel broken after rebinding**: Open **Shortcuts** in the Molotok dock and click **Reset Defaults**.
