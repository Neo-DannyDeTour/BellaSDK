## Centralized input manager responsible for dispatching single-tap, hold,
## double-tap, double-tap & hold, rapid mashing, chords, and ordered sequence combinations.
extends Node

## Emitted when an action binding is successfully resolved and triggered.
## [param action] The name of the input action that was executed.
## [param gesture] The gesture type detected.
signal action_triggered(action: String, gesture: String)

## Duration in seconds a button must be held down to trigger a hold gesture.
const HOLD_THRESHOLD: float = 0.45

## Maximum time window in seconds between taps to register multi-tap gestures.
const MULTI_TAP_WINDOW: float = 0.30

## Number of taps required to trigger a rapid mashing action.
const MASH_TAP_COUNT: int = 3

## Duration in seconds an input trigger is preserved in the buffer queue.
const BUFFER_DURATION: float = 0.20

## Event ID offset reserved for mouse buttons.
const MOUSE_BUTTON_ID_OFFSET: int = 100000

## Event ID offset reserved for joypad buttons.
const JOYPAD_BUTTON_ID_OFFSET: int = 200000

## Event ID offset reserved for signed joypad axes.
const JOYPAD_AXIS_ID_OFFSET: int = 300000

## Axis deflection magnitude required to trigger a digital press edge.
const JOYPAD_AXIS_PRESS_THRESHOLD: float = 0.5

## Axis deflection magnitude below which an active axis releases (hysteresis).
const JOYPAD_AXIS_RELEASE_THRESHOLD: float = 0.35


## Pre-indexed binding record for O(1) input event and action polling lookups.
class BindingEntry:
	extends RefCounted

	var action: StringName
	var gesture: String
	var chord_keys: Array[int]
	var event_id: int

	func _init(
		p_action: StringName, p_gesture: String, p_chord_keys: Array[int], p_event_id: int
	) -> void:
		action = p_action
		gesture = p_gesture
		chord_keys = p_chord_keys
		event_id = p_event_id


## Internal tracking state for active physical inputs.
var _active_inputs: Dictionary[String, Dictionary] = {}

## Maps action names to the physics frame tick when they were triggered.
var _triggered_actions_frame: Dictionary[StringName, int] = {}

## Dictionary tracking the physics frame when an action was released.
var _released_actions_frame: Dictionary[StringName, int] = {}

## Set of currently held physical key/button unique IDs.
var _held_keys: Dictionary[int, bool] = {}

## Circular buffer tracking recent action timestamps for input buffering.
var _input_buffer: Dictionary[StringName, float] = {}

## Pre-indexed bindings keyed by physical key/button ID for O(1) event resolution.
var _bindings_by_event_id: Dictionary[int, Array] = {}

## Pre-indexed bindings keyed by action name for O(1) polling checks.
var _bindings_by_action: Dictionary[StringName, Array] = {}

## Tracks physical input event IDs that have at least one bound hold gesture.
var _event_ids_with_hold: Dictionary[int, bool] = {}

## Pre-allocated scratch array for expiring tracking dictionary keys without per-frame allocations.
var _keys_to_remove: Array[String] = []

## Pre-allocated scratch array for expiring StringName action dictionary keys.
var _action_keys_to_remove: Array[StringName] = []

## Tracks currently active direction (-1 or 1) per joypad axis for deadzone hysteresis.
var _active_joypad_axes: Dictionary[int, int] = {}


## Lifecycle method called when the node enters the scene tree.
func _ready() -> void:
	print("System: GestureInputManager initialized.")
	rebuild_binding_cache()
	set_process(false)


## Rebuilds the indexed binding lookup tables from the current [InputMap].
func rebuild_binding_cache() -> void:
	_bindings_by_event_id.clear()
	_bindings_by_action.clear()
	_event_ids_with_hold.clear()

	for action: StringName in InputMap.get_actions():
		if action.begins_with("ui_"):
			continue

		var action_entries: Array[BindingEntry] = []
		for bound_event: InputEvent in InputMap.action_get_events(action):
			var gesture: String = "single_tap"
			if bound_event.has_meta("gesture"):
				var g_meta: Variant = bound_event.get_meta("gesture")
				if g_meta is String:
					gesture = g_meta

			var chord_keys: Array[int] = []
			if bound_event.has_meta("chord_keys"):
				var c_meta: Variant = bound_event.get_meta("chord_keys")
				if c_meta is Array:
					var raw_chord: Array = c_meta
					for raw_key: Variant in raw_chord:
						if raw_key is int:
							chord_keys.append(raw_key)

			var event_id: int = _get_unique_event_id(bound_event)
			var entry: BindingEntry = BindingEntry.new(action, gesture, chord_keys, event_id)
			action_entries.append(entry)

			if (gesture == "chord" or gesture == "ordered_chord") and not chord_keys.is_empty():
				for key_id: int in chord_keys:
					_add_event_binding(key_id, entry)
			elif event_id != -1:
				_add_event_binding(event_id, entry)
				if gesture == "hold":
					_event_ids_with_hold[event_id] = true

		if not action_entries.is_empty():
			_bindings_by_action[action] = action_entries


## Frame lifecycle method updating gesture timers and expiring buffered inputs.
## [param delta] Frame execution delta in seconds.
func _process(delta: float) -> void:
	if (
		_input_buffer.is_empty()
		and _active_inputs.is_empty()
		and _triggered_actions_frame.is_empty()
		and _released_actions_frame.is_empty()
	):
		set_process(false)
		return

	var now: float = Time.get_ticks_msec() / 1000.0

	_action_keys_to_remove.clear()
	for action: StringName in _input_buffer:
		var timestamp: float = _input_buffer[action]
		if now - timestamp > BUFFER_DURATION:
			_action_keys_to_remove.append(action)

	for action: StringName in _action_keys_to_remove:
		_input_buffer.erase(action)

	_keys_to_remove.clear()
	for input_key: String in _active_inputs:
		var data: Dictionary = _active_inputs[input_key]
		var is_pressed_raw: Variant = data.get("is_pressed", false)
		var is_pressed: bool = is_pressed_raw if is_pressed_raw is bool else false
		var raw_gesture: Variant = data.get("gesture_type", "")
		var gesture_type: String = raw_gesture if raw_gesture is String else ""
		var raw_action: Variant = data.get("action", &"")
		var action: StringName = (
			raw_action
			if raw_action is StringName
			else (StringName(raw_action) if raw_action is String else &"")
		)

		var hold_timer_raw: Variant = data.get("hold_timer", 0.0)
		var hold_timer: float = hold_timer_raw if hold_timer_raw is float else 0.0
		var hold_fired_raw: Variant = data.get("hold_fired", false)
		var hold_fired: bool = hold_fired_raw if hold_fired_raw is bool else false
		var tap_count_raw: Variant = data.get("tap_count", 0)
		var tap_count: int = tap_count_raw if tap_count_raw is int else 0
		var tap_window_raw: Variant = data.get("tap_window", 0.0)
		var tap_window: float = tap_window_raw if tap_window_raw is float else 0.0

		if is_pressed:
			hold_timer += delta
			data["hold_timer"] = hold_timer
			if gesture_type == "hold" and not hold_fired:
				if hold_timer >= HOLD_THRESHOLD:
					data["hold_fired"] = true
					var entry_input_id_raw: Variant = data.get("input_id", -1)
					var entry_input_id: int = (
						entry_input_id_raw if entry_input_id_raw is int else -1
					)
					_cancel_pending_single_taps_for_input(entry_input_id)
					_dispatch_action(action, "hold")
			elif gesture_type == "double_tap_hold" and not hold_fired:
				if tap_count >= 2 and hold_timer >= HOLD_THRESHOLD:
					data["hold_fired"] = true
					_dispatch_action(action, "double_tap_hold")
		else:
			if tap_window > 0.0:
				tap_window -= delta
				data["tap_window"] = tap_window
				if tap_window <= 0.0:
					if gesture_type == "single_tap" and tap_count == 1:
						_dispatch_action(action, "single_tap")
					_keys_to_remove.append(input_key)

	for key: String in _keys_to_remove:
		_active_inputs.erase(key)

	var current_frame: int = Engine.get_physics_frames()
	_action_keys_to_remove.clear()
	for action: StringName in _triggered_actions_frame:
		if current_frame > _triggered_actions_frame[action] + 2:
			_action_keys_to_remove.append(action)
	for key: StringName in _action_keys_to_remove:
		_triggered_actions_frame.erase(key)

	_action_keys_to_remove.clear()
	for action: StringName in _released_actions_frame:
		if current_frame > _released_actions_frame[action] + 2:
			_action_keys_to_remove.append(action)
	for key: StringName in _action_keys_to_remove:
		_released_actions_frame.erase(key)


## Intercepts global input events to evaluate gestures, chords, and buffering.
## [param event] The [InputEvent] received from the engine.
func _input(event: InputEvent) -> void:
	if event is InputEventJoypadMotion:
		_handle_joypad_motion_input(event as InputEventJoypadMotion)
		return
	if not (
		event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton
	):
		return
	if event is InputEventKey:
		var key_event: InputEventKey = event
		if key_event.is_echo():
			return

	var input_id: int = _get_unique_event_id(event)
	var event_ids: Array[int] = _get_event_ids(event)
	_handle_discrete_input(input_id, event_ids, event.is_pressed())


## Applies deadzone and release hysteresis to analog joypad motion events.
func _handle_joypad_motion_input(motion: InputEventJoypadMotion) -> void:
	var axis_idx: int = int(motion.axis)
	var val: float = motion.axis_value
	var prev_dir: int = _active_joypad_axes[axis_idx] if _active_joypad_axes.has(axis_idx) else 0
	var new_dir: int = prev_dir

	if prev_dir == 0:
		if val >= JOYPAD_AXIS_PRESS_THRESHOLD:
			new_dir = 1
		elif val <= -JOYPAD_AXIS_PRESS_THRESHOLD:
			new_dir = -1
	elif prev_dir == 1:
		if val <= -JOYPAD_AXIS_PRESS_THRESHOLD:
			new_dir = -1
		elif val < JOYPAD_AXIS_RELEASE_THRESHOLD:
			new_dir = 0
	elif prev_dir == -1:
		if val >= JOYPAD_AXIS_PRESS_THRESHOLD:
			new_dir = 1
		elif val > -JOYPAD_AXIS_RELEASE_THRESHOLD:
			new_dir = 0

	if new_dir == prev_dir:
		return

	if prev_dir != 0:
		var release_id: int = _encode_joypad_axis_id(motion.axis, float(prev_dir))
		var release_ids: Array[int] = [release_id]
		_handle_discrete_input(release_id, release_ids, false)

	if new_dir != 0:
		_active_joypad_axes[axis_idx] = new_dir
		var press_id: int = _encode_joypad_axis_id(motion.axis, float(new_dir))
		var press_ids: Array[int] = [press_id]
		_handle_discrete_input(press_id, press_ids, true)
	else:
		_active_joypad_axes.erase(axis_idx)


## Processes a discrete press or release transition through chord and gesture pipelines.
func _handle_discrete_input(input_id: int, event_ids: Array[int], is_pressed: bool) -> void:
	var matching_bindings: Array[BindingEntry] = _get_bindings_for_event(input_id, event_ids)

	if is_pressed:
		var consumed_by_chord: bool = false

		for binding: BindingEntry in matching_bindings:
			var gesture_type: String = binding.gesture
			var chord_keys: Array[int] = binding.chord_keys
			var action: StringName = binding.action

			if gesture_type == "ordered_chord" and not chord_keys.is_empty():
				var trigger_key: int = chord_keys[chord_keys.size() - 1]
				if event_ids.has(trigger_key) and _are_modifier_keys_held(chord_keys):
					print("System: Ordered chord validated: ", action)
					_dispatch_action(action, "ordered_chord")
					consumed_by_chord = true

			elif gesture_type == "chord" and not chord_keys.is_empty():
				if _are_chord_keys_pressed(chord_keys):
					print("System: Standard chord triggered for action: ", action)
					_dispatch_action(action, "chord")
					consumed_by_chord = true

		for eid: int in event_ids:
			_held_keys[eid] = true

		if consumed_by_chord:
			return

		var has_shared_hold: bool = _event_ids_with_hold.has(input_id)

		for binding: BindingEntry in matching_bindings:
			var action: StringName = binding.action
			var gesture_type: String = binding.gesture
			var tracking_key: String = "%d_%s" % [input_id, action]

			if gesture_type in ["chord", "ordered_chord"]:
				continue

			var is_single_tap: bool = gesture_type == "single_tap" or gesture_type == ""
			var defer_single_tap: bool = is_single_tap and has_shared_hold
			if is_single_tap and not defer_single_tap:
				_dispatch_action(action, "single_tap")

			if not _active_inputs.has(tracking_key):
				_active_inputs[tracking_key] = {
					"action": action,
					"gesture_type": "single_tap" if is_single_tap else gesture_type,
					"input_id": input_id,
					"is_pressed": true,
					"hold_timer": 0.0,
					"hold_fired": false,
					"tap_window": 0.0,
					"tap_count": 1,
					"deferred_single_tap": defer_single_tap,
					"cancelled_by_hold": false
				}
				set_process(true)
			else:
				var data_var: Variant = _active_inputs[tracking_key]
				if data_var is Dictionary:
					var data: Dictionary = data_var
					var tap_count_raw: Variant = data.get("tap_count", 0)
					var tap_count: int = tap_count_raw if tap_count_raw is int else 0
					tap_count += 1
					data["input_id"] = input_id
					data["is_pressed"] = true
					data["hold_timer"] = 0.0
					data["hold_fired"] = false
					data["tap_count"] = tap_count
					data["deferred_single_tap"] = defer_single_tap
					data["cancelled_by_hold"] = false

					if gesture_type == "double_tap" and tap_count == 2:
						_dispatch_action(action, "double_tap")
						_active_inputs.erase(tracking_key)
					elif gesture_type == "mash" and tap_count >= MASH_TAP_COUNT:
						_dispatch_action(action, "mash")
						data["tap_count"] = 0
	else:
		for eid: int in event_ids:
			_held_keys.erase(eid)

		for binding: BindingEntry in matching_bindings:
			var action: StringName = binding.action
			var gesture_type: String = binding.gesture
			var tracking_key: String = "%d_%s" % [input_id, action]

			_released_actions_frame[action] = Engine.get_physics_frames()
			set_process(true)

			if _active_inputs.has(tracking_key):
				var data_var: Variant = _active_inputs[tracking_key]
				if data_var is Dictionary:
					var data: Dictionary = data_var
					data["is_pressed"] = false
					if gesture_type in ["double_tap", "double_tap_hold", "mash"]:
						data["tap_window"] = MULTI_TAP_WINDOW
					elif gesture_type == "single_tap" or gesture_type == "":
						var deferred_raw: Variant = data.get("deferred_single_tap", false)
						var is_deferred: bool = deferred_raw if deferred_raw is bool else false
						var cancelled_raw: Variant = data.get("cancelled_by_hold", false)
						var is_cancelled: bool = cancelled_raw if cancelled_raw is bool else false
						var hold_timer_raw: Variant = data.get("hold_timer", 0.0)
						var hold_timer: float = hold_timer_raw if hold_timer_raw is float else 0.0
						if is_deferred and not is_cancelled and hold_timer < HOLD_THRESHOLD:
							_dispatch_action(action, "single_tap")
						_active_inputs.erase(tracking_key)
					elif gesture_type == "hold":
						_active_inputs.erase(tracking_key)


## Consumes a buffered action if it was executed within the allowed duration buffer window.
## [param action] The action to poll and consume.
## Returns true if the action was successfully consumed from buffer.
func consume_buffered_action(action: StringName) -> bool:
	var now: float = Time.get_ticks_msec() / 1000.0
	if _input_buffer.has(action):
		var timestamp: float = _input_buffer[action]
		if now - timestamp <= BUFFER_DURATION:
			print("Buffer: Consumed buffered action: ", action)
			_input_buffer.erase(action)
			return true
		_input_buffer.erase(action)
	return false


## Checks if an action was triggered during the current physics frame window.
## [param action] The input action key [StringName].
## Returns true if the action's gesture conditions were satisfied.
func is_action_just_triggered(action: StringName) -> bool:
	var current_frame: int = Engine.get_physics_frames()
	if _triggered_actions_frame.has(action):
		var target_frame: int = _triggered_actions_frame[action]
		if abs(current_frame - target_frame) <= 2:
			return true
	return false


## Checks if an action is currently active, taking into account chords and gestures.
## [param action] The input action key [StringName].
## Returns true if the action's gesture and key requirements are currently met.
func is_action_active(action: StringName) -> bool:
	return _is_action_held(action)


## Checks if an action is currently pressed down, validating chords and gestures.
## [param action] The input action key [StringName] to evaluate.
## Returns true if all key requirements and active gestures are met.
func is_action_pressed(action: StringName) -> bool:
	return _is_action_held(action)


## Checks if an action met its trigger condition during the current physics frame.
## [param action] The input action key [StringName] to evaluate.
## Returns true if the action triggered this frame.
func is_action_just_pressed(action: StringName) -> bool:
	var current_frame: int = Engine.get_physics_frames()
	if _triggered_actions_frame.has(action):
		var target_frame: int = _triggered_actions_frame[action]
		if abs(current_frame - target_frame) <= 2:
			return true
	return false


## Checks if an action was released during the active frame window.
## [param action] The input action key [StringName] to evaluate.
## Returns true if the action was released this frame.
func is_action_just_released(action: StringName) -> bool:
	var current_frame: int = Engine.get_physics_frames()
	if _released_actions_frame.has(action):
		var target_frame: int = _released_actions_frame[action]
		if abs(current_frame - target_frame) <= 2:
			return true
	return false


## Gets an input vector by reading four [StringName] actions.
## [param negative_x] The negative X action.
## [param positive_x] The positive X action.
## [param negative_y] The negative Y action.
## [param positive_y] The positive Y action.
## Returns the resulting [Vector2].
func get_vector(
	negative_x: StringName, positive_x: StringName, negative_y: StringName, positive_y: StringName
) -> Vector2:
	return Input.get_vector(negative_x, positive_x, negative_y, positive_y)


## Gets an input axis by reading two [StringName] actions.
## [param negative_action] The negative action.
## [param positive_action] The positive action.
## Returns the resulting float value.
func get_axis(negative_action: StringName, positive_action: StringName) -> float:
	return Input.get_axis(negative_action, positive_action)


## Evaluates whether any cached binding for [param action] is currently held.
func _is_action_held(action: StringName) -> bool:
	if not _bindings_by_action.has(action):
		return false

	var entries: Array = _bindings_by_action[action]
	for raw_entry: Variant in entries:
		if not (raw_entry is BindingEntry):
			continue
		var entry: BindingEntry = raw_entry
		if (
			(entry.gesture == "chord" or entry.gesture == "ordered_chord")
			and not entry.chord_keys.is_empty()
		):
			if _are_chord_keys_pressed(entry.chord_keys):
				return true
		elif entry.gesture == "single_tap" or entry.gesture == "":
			if entry.event_id != -1 and _held_keys.has(entry.event_id):
				return true

	return false


## Appends a [BindingEntry] into the event-ID index bucket without duplicates.
func _add_event_binding(event_id: int, entry: BindingEntry) -> void:
	if not _bindings_by_event_id.has(event_id):
		var bucket: Array[BindingEntry] = [entry]
		_bindings_by_event_id[event_id] = bucket
		return
	var existing_bucket: Array = _bindings_by_event_id[event_id]
	if not existing_bucket.has(entry):
		existing_bucket.append(entry)


## Checks if all modifier keys preceding the final trigger key are held down.
## [param chord_keys] List of integer unique key IDs in chronological order.
## Returns true if all prefix keys are currently in [_held_keys].
func _are_modifier_keys_held(chord_keys: Array[int]) -> bool:
	if chord_keys.size() < 2:
		return false
	for i: int in range(chord_keys.size() - 1):
		if not _held_keys.has(chord_keys[i]):
			return false
	return true


## Checks if all required keys/buttons in a chord list are currently held down.
## [param chord_keys] List of integer unique key IDs.
## Returns true if all keys are active in the held keys dictionary.
func _are_chord_keys_pressed(chord_keys: Array[int]) -> bool:
	if chord_keys.is_empty():
		return false
	for key_id: int in chord_keys:
		if not _held_keys.has(key_id):
			return false
	return true


## Resolves cached [BindingEntry] records for precomputed hardware event IDs in O(1) time.
## [param input_id] Primary unique event ID for standard gesture matching.
## [param event_ids] All candidate event IDs (physical and logical keycodes) for chord matching.
## Returns a deduplicated [Array] of matching [BindingEntry] objects.
func _get_bindings_for_event(input_id: int, event_ids: Array[int]) -> Array[BindingEntry]:
	var matches: Array[BindingEntry] = []
	if event_ids.size() == 1:
		var single_id: int = event_ids[0]
		if _bindings_by_event_id.has(single_id):
			var bucket: Array = _bindings_by_event_id[single_id]
			for raw_entry: Variant in bucket:
				if raw_entry is BindingEntry:
					var entry: BindingEntry = raw_entry
					var is_chord: bool = (
						entry.gesture == "chord" or entry.gesture == "ordered_chord"
					)
					if is_chord or entry.event_id == input_id:
						matches.append(entry)
		return matches

	for eid: int in event_ids:
		if not _bindings_by_event_id.has(eid):
			continue
		var bucket: Array = _bindings_by_event_id[eid]
		for raw_entry: Variant in bucket:
			if raw_entry is BindingEntry:
				var entry: BindingEntry = raw_entry
				var is_chord: bool = entry.gesture == "chord" or entry.gesture == "ordered_chord"
				if not is_chord and entry.event_id != input_id:
					continue
				if not matches.has(entry):
					matches.append(entry)
	return matches


## Encodes a signed joypad axis into a unique non-overlapping integer ID.
func _encode_joypad_axis_id(axis: JoyAxis, axis_value: float) -> int:
	return JOYPAD_AXIS_ID_OFFSET + int(axis) * 2 + (1 if axis_value >= 0.0 else 0)


## Collects all unique integer key/button identifiers for an [InputEvent].
## [param event] The [InputEvent] to inspect.
## Returns an [Array] of integer IDs including both physical and logical keycodes.
func _get_event_ids(event: InputEvent) -> Array[int]:
	var ids: Array[int] = []
	if event is InputEventKey:
		var k: InputEventKey = event
		if k.physical_keycode != KEY_NONE:
			ids.append(k.physical_keycode)
		if k.keycode != KEY_NONE and not ids.has(k.keycode):
			ids.append(k.keycode)
	elif event is InputEventMouseButton:
		var m: InputEventMouseButton = event
		ids.append(MOUSE_BUTTON_ID_OFFSET + m.button_index)
	elif event is InputEventJoypadButton:
		var jb: InputEventJoypadButton = event
		ids.append(JOYPAD_BUTTON_ID_OFFSET + jb.button_index)
	elif event is InputEventJoypadMotion:
		var jm: InputEventJoypadMotion = event
		ids.append(_encode_joypad_axis_id(jm.axis, jm.axis_value))
	return ids


## Generates a unique integer identifier for hardware inputs.
## [param event] The [InputEvent] to identify.
## Returns a unique integer ID.
func _get_unique_event_id(event: InputEvent) -> int:
	if event is InputEventKey:
		var k: InputEventKey = event
		return k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
	if event is InputEventMouseButton:
		var m: InputEventMouseButton = event
		return MOUSE_BUTTON_ID_OFFSET + m.button_index
	if event is InputEventJoypadButton:
		var jb: InputEventJoypadButton = event
		return JOYPAD_BUTTON_ID_OFFSET + jb.button_index
	if event is InputEventJoypadMotion:
		var jm: InputEventJoypadMotion = event
		return _encode_joypad_axis_id(jm.axis, jm.axis_value)
	return -1


## Cancels any pending deferred single-tap actions sharing [param input_id] once a hold fires.
func _cancel_pending_single_taps_for_input(input_id: int) -> void:
	if input_id == -1:
		return
	for key: String in _active_inputs:
		var data: Dictionary = _active_inputs[key]
		var entry_id_raw: Variant = data.get("input_id", -1)
		var entry_id: int = entry_id_raw if entry_id_raw is int else -1
		if entry_id != input_id:
			continue
		var deferred_raw: Variant = data.get("deferred_single_tap", false)
		var is_deferred: bool = deferred_raw if deferred_raw is bool else false
		if is_deferred:
			data["cancelled_by_hold"] = true
			data["deferred_single_tap"] = false


## Emits action signals, updates buffered queue, and timestamps single-frame triggers.
## [param action] The input action key [StringName].
## [param gesture] The detected gesture mode.
func _dispatch_action(action: StringName, gesture: String) -> void:
	print("Input Dispatch: [", action, "] triggered via [", gesture, "]")
	var now: float = Time.get_ticks_msec() / 1000.0
	_input_buffer[action] = now
	_triggered_actions_frame[action] = Engine.get_physics_frames()
	set_process(true)
	action_triggered.emit(String(action), gesture)
