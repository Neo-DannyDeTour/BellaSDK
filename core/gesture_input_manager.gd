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

## Pre-allocated scratch array for expiring tracking dictionary keys without per-frame allocations.
var _keys_to_remove: Array[String] = []

## Pre-allocated scratch array for expiring StringName action dictionary keys.
var _action_keys_to_remove: Array[StringName] = []


## Lifecycle method called when the node enters the scene tree.
func _ready() -> void:
	print("System: GestureInputManager initialized.")
	set_process(false)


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
	if not (event is InputEventKey or event is InputEventMouseButton):
		return
	if event is InputEventKey:
		var key_event: InputEventKey = event
		if key_event.is_echo():
			return

	var input_id: int = _get_unique_event_id(event)
	var event_ids: Array[int] = _get_event_ids(event)
	var is_pressed: bool = event.is_pressed()

	var matching_bindings: Array[Dictionary] = _get_actions_for_event(event)

	if is_pressed:
		var consumed_by_chord: bool = false

		for binding_info: Dictionary in matching_bindings:
			var raw_gest_chord: Variant = binding_info.get("gesture", "")
			var gesture_type: String = raw_gest_chord if raw_gest_chord is String else ""
			var chord_keys: Array = []
			var chord_var: Variant = binding_info.get("chord_keys", [])
			if chord_var is Array:
				chord_keys = chord_var
			var raw_act_chord: Variant = binding_info.get("action", &"")
			var action: StringName = raw_act_chord if raw_act_chord is StringName else &""

			if gesture_type == "ordered_chord" and not chord_keys.is_empty():
				var trigger_var: Variant = chord_keys[chord_keys.size() - 1]
				var trigger_key: int = trigger_var if trigger_var is int else -1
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

		for binding_info: Dictionary in matching_bindings:
			var raw_act_press: Variant = binding_info.get("action", &"")
			var action: StringName = raw_act_press if raw_act_press is StringName else &""
			var raw_gest_press: Variant = binding_info.get("gesture", "")
			var gesture_type: String = raw_gest_press if raw_gest_press is String else ""
			var tracking_key: String = "%d_%s" % [input_id, action]

			if gesture_type in ["chord", "ordered_chord"]:
				continue

			if gesture_type == "single_tap" or gesture_type == "":
				_dispatch_action(action, "single_tap")

			if not _active_inputs.has(tracking_key):
				_active_inputs[tracking_key] = {
					"action": action,
					"gesture_type": gesture_type,
					"is_pressed": true,
					"hold_timer": 0.0,
					"hold_fired": false,
					"tap_window": 0.0,
					"tap_count": 1
				}
				set_process(true)
			else:
				var data_var: Variant = _active_inputs[tracking_key]
				if data_var is Dictionary:
					var data: Dictionary = data_var
					var tap_count_raw: Variant = data.get("tap_count", 0)
					var tap_count: int = tap_count_raw if tap_count_raw is int else 0
					tap_count += 1
					data["is_pressed"] = true
					data["hold_timer"] = 0.0
					data["hold_fired"] = false
					data["tap_count"] = tap_count

					if gesture_type == "double_tap" and tap_count == 2:
						_dispatch_action(action, "double_tap")
						_active_inputs.erase(tracking_key)
					elif gesture_type == "mash" and tap_count >= MASH_TAP_COUNT:
						_dispatch_action(action, "mash")
						data["tap_count"] = 0
	else:
		for eid: int in event_ids:
			_held_keys.erase(eid)

		for binding_info: Dictionary in matching_bindings:
			var raw_act_rel: Variant = binding_info.get("action", &"")
			var action: StringName = raw_act_rel if raw_act_rel is StringName else &""
			var raw_gest_rel: Variant = binding_info.get("gesture", "")
			var gesture_type: String = raw_gest_rel if raw_gest_rel is String else ""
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
					elif gesture_type in ["hold", "single_tap"]:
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
	if not InputMap.has_action(action):
		return false

	var events: Array[InputEvent] = InputMap.action_get_events(action)
	for bound_event: InputEvent in events:
		var gesture: String = "single_tap"
		var gesture_meta: Variant = bound_event.get_meta("gesture", "single_tap")
		if gesture_meta is String:
			gesture = gesture_meta

		var chord_keys: Array = []
		var chord_meta: Variant = bound_event.get_meta("chord_keys", [])
		if chord_meta is Array:
			chord_keys = chord_meta

		if gesture == "ordered_chord" and not chord_keys.is_empty():
			if _are_chord_keys_pressed(chord_keys):
				return true
		elif gesture == "chord" and not chord_keys.is_empty():
			if _are_chord_keys_pressed(chord_keys):
				return true
		elif gesture == "single_tap" or gesture == "":
			if _is_event_currently_held(bound_event):
				return true

	return false


## Checks if an action is currently pressed down, validating chords and gestures.
## [param action] The input action key [StringName] to evaluate.
## Returns true if all key requirements and active gestures are met.
func is_action_pressed(action: StringName) -> bool:
	if not InputMap.has_action(action):
		return false

	var events: Array[InputEvent] = InputMap.action_get_events(action)
	for bound_event: InputEvent in events:
		var gesture: String = "single_tap"
		var gesture_meta: Variant = bound_event.get_meta("gesture", "single_tap")
		if gesture_meta is String:
			gesture = gesture_meta

		var chord_keys: Array = []
		var chord_meta: Variant = bound_event.get_meta("chord_keys", [])
		if chord_meta is Array:
			chord_keys = chord_meta

		if gesture in ["chord", "ordered_chord"] and not chord_keys.is_empty():
			if _are_chord_keys_pressed(chord_keys):
				return true
		elif gesture == "single_tap" or gesture == "":
			if _is_event_currently_held(bound_event):
				return true

	return false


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


## Checks if all modifier keys preceding the final trigger key are held down.
## [param chord_keys] List of integer unique key IDs in chronological order.
## Returns true if all prefix keys are currently in [_held_keys].
func _are_modifier_keys_held(chord_keys: Array) -> bool:
	if chord_keys.size() < 2:
		return false
	for i: int in range(chord_keys.size() - 1):
		var k_var: Variant = chord_keys[i]
		var k: int = k_var if k_var is int else -1
		if not _held_keys.has(k):
			return false
	return true


## Checks if all required keys/buttons in a chord list are currently held down.
## [param chord_keys] List of integer unique key IDs.
## Returns true if all keys are active in the held keys dictionary.
func _are_chord_keys_pressed(chord_keys: Array) -> bool:
	if chord_keys.is_empty():
		return false
	for k: Variant in chord_keys:
		var key_id: int = k if k is int else -1
		if not _held_keys.has(key_id):
			return false
	return true


## Matches an incoming physical input event against all registered [InputMap] bindings.
## [param event] The [InputEvent] to test.
## Returns an [Array] of [Dictionary] objects containing matched actions and gesture metadata.
func _get_actions_for_event(event: InputEvent) -> Array[Dictionary]:
	var matches: Array[Dictionary] = []
	var event_ids: Array[int] = _get_event_ids(event)

	for action: StringName in InputMap.get_actions():
		if action.begins_with("ui_"):
			continue

		for bound_event: InputEvent in InputMap.action_get_events(action):
			var gesture: String = "single_tap"
			var chord_keys: Array = []
			if bound_event.has_meta("gesture"):
				var g_meta: Variant = bound_event.get_meta("gesture")
				if g_meta is String:
					gesture = g_meta
			if bound_event.has_meta("chord_keys"):
				var c_meta: Variant = bound_event.get_meta("chord_keys")
				if c_meta is Array:
					chord_keys = c_meta

			var is_match: bool = false
			if gesture in ["chord", "ordered_chord"] and not chord_keys.is_empty():
				for eid: int in event_ids:
					if chord_keys.has(eid):
						is_match = true
						break
			else:
				is_match = _is_matching_event(event, bound_event)

			if is_match:
				matches.append({"action": action, "gesture": gesture, "chord_keys": chord_keys})
	return matches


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
		ids.append(100000 + m.button_index)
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
		return 100000 + m.button_index
	return -1


## Verifies if two physical input events correspond to identical hardware buttons.
## [param ev1] First [InputEvent].
## [param ev2] Second [InputEvent].
## Returns true if matching hardware inputs.
func _is_matching_event(ev1: InputEvent, ev2: InputEvent) -> bool:
	if ev1 is InputEventKey and ev2 is InputEventKey:
		var k1: InputEventKey = ev1
		var k2: InputEventKey = ev2
		var key1: int = k1.physical_keycode if k1.physical_keycode != KEY_NONE else k1.keycode
		var key2: int = k2.physical_keycode if k2.physical_keycode != KEY_NONE else k2.keycode
		return key1 == key2
	if ev1 is InputEventMouseButton and ev2 is InputEventMouseButton:
		var m1: InputEventMouseButton = ev1
		var m2: InputEventMouseButton = ev2
		return m1.button_index == m2.button_index
	return false


## Checks if the physical key or mouse button for an event is currently held.
## [param event] The [InputEvent] to inspect.
## Returns true if the event ID exists in [_held_keys].
func _is_event_currently_held(event: InputEvent) -> bool:
	var event_id: int = _get_unique_event_id(event)
	return _held_keys.has(event_id)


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
