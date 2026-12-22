# DeTour Event Sequencer Plugin

**DeTour Event Sequencer** (`addons/detour_event_sequencer/`) provides a zero-code, Hammer-style I/O editor for `EventSequenceTrigger` nodes inside Godot's **Event Sequence** bottom panel, paired with 3D viewport connection gizmos.

---

## Core Workflows

### 1. Creating an `EventSequenceTrigger`
1. In Godot's **Scene** dock, click **`+`** and add an `EventSequenceTrigger` node to your level.
2. Choose how the sequence activates in the **Event Sequence** bottom panel toolbar:
   - **Volume Entry**: Add a `CollisionShape3D` child to the trigger and check which physics layers activate it (`Player (L2)`, `Box/Interactive (L3)`, `Debris (L4)`, `NPC/Enemy (L5)`, or `Any`).
   - **Node Signal**: Pick a source node (`[Pick Source...]` or **Use Selected**) and choose the signal that fires the sequence.
3. Toggle **Trigger Once** if the sequence should fire only a single time.

### 2. Adding Gate Conditions (Left Pane)
All conditions in the **Conditions (All Must Pass)** list must evaluate to true before action steps run.
1. Click **`+ Cond`** to add a condition and select its row to edit it:
   - **Has Layer**: Requires an overlapping body on a specific physics layer.
   - **Has Node**: Requires a specific scene node inside the trigger volume.
   - **Property**: Compares a property (`==`, `!=`, `>`, `<`) on either the entering activator or a picked scene node.
2. Click **`- Del`** to remove the selected condition.

### 3. Building Action Steps (Right Pane)
1. Click **`+ Add Step`** to append a step and select its row to open the inline detail editor below the table.
2. Use **`▲ Up`** / **`▼ Down`** to reorder steps and **`- Delete`** to remove one.
3. Configure each step's **Flow** mode:
   - **Sequential**: Waits for the step to finish before advancing.
   - **Parallel (No Wait)**: Fires immediately and continues to the next step.
   - **Wait Signal**: Pauses the sequence until a chosen signal fires on the target node.
   - **Wait Look**: Pauses until the player looks at the target for the configured duration and angle tolerance.
4. Pick a **Type** (`Call Method`, `Set Property`, `Player Lock`, `Look At`, `Move Towards`, `Move Offset`, `Camera Tilt`, `Camera FOV`, `Screen Drunk`, `Screen Roar`, `Screen Fade`, `Play Audio`, `Teleport Player`, `NPC Follow`, `Push Player`) and assign a target using **`[Pick Target...]`** or **`Use Selected`**.

---

## Controls & Editor Integration

- **Automatic Panel Visibility**: Selecting an `EventSequenceTrigger` in the Scene tree opens the **Event Sequence** bottom panel and loads its conditions and steps.
- **Quick Target Assignment**: Select any target node in the Scene tree or 3D viewport and click **`Use Selected`** in the dock to bind it without opening the modal picker.
- **3D Connection Gizmos**: Editing a trigger's targets automatically refreshes 3D connection lines in the viewport.

---

## Troubleshooting

- **The Event Sequence panel shows "No EventSequenceTrigger Selected"**: Select an existing `EventSequenceTrigger` node in the Scene tree, or add one via `+` in the Scene dock.
- **A Volume Entry trigger never fires**: Confirm the `EventSequenceTrigger` has a `CollisionShape3D` child with a valid shape and that the matching activator layer checkbox (for example, `Player (L2)`) is enabled in the toolbar.
- **A Node Signal trigger never fires**: Verify **Mode** is set to `Node Signal`, a valid **Source** node is assigned, and a **Signal** is selected in the dropdown.
- **Expected method or property is missing from the Action dropdown**: Check **Engine Methods** to include built-in Godot node methods, or make sure the target script declares the method/property cleanly without parse errors.
