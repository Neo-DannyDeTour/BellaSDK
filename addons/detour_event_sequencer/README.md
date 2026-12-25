# DeTour Event Sequencer

Hammer-style I/O event sequence viewer, 3D link gizmo, and zero-code trigger controller for **BellaSDK**.

Requires Godot 4.8.

## Enable it

DeTour Event Sequencer is enabled by default in `project.godot`.

To toggle it manually, open **Project > Project Settings > Plugins**, locate **DeTour Event Sequencer**, and check **Enable**. No editor restart is required.

## Editor UI & Dock

When you select any `EventSequenceTrigger` node in the Scene tree:

- The **Event Sequence** bottom dock (`EventSequencerDock`) opens automatically for configuring trigger modes, activator layers, pre-trigger conditions, and ordered action steps. When no trigger is selected, the dock displays a guided onboarding panel explaining how to select or create one.
- **Quick Target Assignment:** Select any target node in the Scene tree or 3D viewport and click **`Use Selected`** in the dock to bind it without opening the modal picker.
- The **3D Link Gizmo** (`EventSequencerGizmoPlugin`, listed as `EventSequenceTriggerLinks` in the 3D View menu) draws color-coded directional arrows in the viewport:
  - **Amber** — Action step targets (`EventStep`)
  - **Cyan** — Gate condition targets (`EventCondition`)
  - **Magenta** — Node parameter targets
  - **Green** — Signal source input (when `TriggerMode` is `NODE_SIGNAL`)

## Core Node & Resource Types

- **`EventSequenceTrigger`** (`addons/detour_event_sequencer/event_sequence_trigger.gd`) — `BaseTriggerArea3D` (`Area3D`) trigger that evaluates `conditions` and executes `steps`, emitting `sequence_completed` when non-parallel steps finish. Supports two `TriggerMode` values:
  - `VOLUME_ENTRY` — Fires when an eligible physics body enters the volume (configurable `activator_mask`: Player L2, Interactive L3, Debris L4, Enemies L5).
  - `NODE_SIGNAL` — Fires when `signal_source_path` emits `trigger_signal_name`.
- **`EventCondition`** (`addons/detour_event_sequencer/event_condition.gd`) — Pre-trigger gate `Resource`. Every condition must pass before steps run:
  - `VOLUME_HAS_LAYER` — Requires an overlapping body on a physics layer bitmask.
  - `VOLUME_HAS_NODE` — Requires a specific scene node inside the trigger volume.
  - `PROPERTY_COMPARE` — Compares a property on a target node or the entering activator (`EQUAL`, `NOT_EQUAL`, `GREATER`, `LESS`).
- **`EventStep`** (`addons/detour_event_sequencer/event_step.gd`) — Single action `Resource` supporting `ExecMode` (`SEQUENTIAL`, `PARALLEL`, `WAIT_SIGNAL`, `WAIT_LOOK`), optional `delay` and `fire_once`, Hammer-style target wildcards (`*`, `?`), and 15 `StepType` operations: `CALL_METHOD`, `SET_PROPERTY`, `PLAYER_LOCK`, `LOOK_AT`, `MOVE_TOWARDS`, `MOVE_OFFSET`, `CAMERA_TILT`, `CAMERA_FOV`, `SCREEN_DRUNK`, `SCREEN_ROAR`, `SCREEN_FADE`, `PLAY_AUDIO`, `TELEPORT_PLAYER`, `NPC_FOLLOW`, and `PUSH_PLAYER`.

## Common Workflows

1. **Create a trigger volume:** Instance `triggers/event_sequence_trigger.tscn` into your scene (or add an `EventSequenceTrigger` node with a `CollisionShape3D` child) and size the box to cover the doorway or hallway.
2. **Wire an interactable or prop:** Select the trigger to open the **Event Sequence** dock, click **Add Step**, set `StepType` to `CALL_METHOD` (or `SET_PROPERTY`), pick a target node (e.g., `../IndustrialDoor`), and enter the method or property name (e.g., `interact`).
3. **Trigger from a signal instead of a volume:** Switch **Trigger Mode** to `NODE_SIGNAL`, pick the source node (such as an `IndustrialDoor` or switch), and choose a signal (such as `state_changed`) from the dropdown.
4. **Gate execution with conditions:** Add an `EventCondition` row to require an item on Layer 3 inside the volume or check a boolean state property before firing.
5. **Target multiple nodes at once:** Use `*` or `?` wildcards in `target_path` (for example, `RoomLight_*`) to invoke the same method or property change across matching nodes.

## Troubleshooting

- **The Event Sequence panel shows "No EventSequenceTrigger Selected":** Select an existing `EventSequenceTrigger` node in the Scene tree, or add one via `+` in the Scene dock.
- **A Volume Entry trigger never fires:** Confirm the `EventSequenceTrigger` has a `CollisionShape3D` child with a valid shape and that the matching activator layer checkbox (for example, `Player (L2)`) is enabled in the toolbar.
- **A Node Signal trigger never fires:** Verify **Mode** is set to `Node Signal`, a valid **Source** node is assigned, and a **Signal** is selected in the dropdown.
- **Expected method or property is missing from the Action dropdown:** Check **Engine Methods** to include built-in Godot node methods, or make sure the target script declares the method/property cleanly without parse errors.

## Further Reading

- [Creator Level-Building Quickstart](../../docs/guides/level_building_quickstart.md)
- Worked example scene: `levels/sdk_starter.tscn` (`DoorApproachTrigger` wired to `IndustrialDoor` and `DoorSignage`)
