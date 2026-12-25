@tool
## Universal 3D terminal projecting swappable 2D UIs onto a physical mesh.
##
## Handles 3D-to-2D input projection, code verification, and target dispatching.
class_name DoorKeypad
extends StaticBody3D

## Emitted when [member valid_code] is accepted and targets trigger.
signal code_accepted

## Maps InputMap movement actions to UICircleTimingKeypad key identifiers.
const DIRECTION_ACTION_TO_KEY: Dictionary[StringName, String] = {
	&"forward": "W",
	&"left": "A",
	&"backward": "S",
	&"right": "D",
}

## UI directional focus navigation actions forwarded to [UIKeypad].
const UI_NAV_ACTIONS: Array[StringName] = [
	&"ui_up",
	&"ui_down",
	&"ui_left",
	&"ui_right",
	&"ui_focus_next",
	&"ui_focus_prev",
]

## Transmitter node powering connected target mechanisms upon puzzle solve.
@onready var output_transmitter: OutputTransmitter3D = $OutputTransmitter3D

## Packed UI scene instantiated inside [member sub_viewport].
@export var ui_scene: PackedScene

## Valid combination code string for numeric keypads.
@export var valid_code: String = "1234"

## Target nodes powered when puzzle is solved.
@export var targets: Array[Node3D] = []:
	set(value):
		targets = value
		_sync_targets_to_transmitter()

## Determines if WASD inputs are captured for minigames.
@export var captures_wasd: bool = false

## Mouse sensitivity scale applied to player look for numeric UI.
@export var numeric_mouse_sensitivity_scale: float = 0.5

## Tracks whether the terminal puzzle has been successfully solved.
var is_solved: bool = false

## Active player [CharacterBody3D] currently using terminal.
var active_player: CharacterBody3D = null

## Active [Control] interface inside [member sub_viewport].
var current_ui: Control = null

## Visibility gate pausing off-screen [member sub_viewport] updates.
var _vis_gate: VisibilityGateComponent = null

## Tracks latched analog direction actions to edge-trigger joypad stick input.
var _held_direction_actions: Dictionary[StringName, bool] = {}

## Target [MeshInstance3D] receiving UI projection material.
@onready var mesh_instance_3d: MeshInstance3D = $MeshInstance3D

## [SubViewport] rendering the active 2D interface.
@onready var sub_viewport: SubViewport = $DoorKeypadSubViewport

## Component detecting player interaction raycasts.
@onready var interact_component: InteractComponent = $InteractComponent

## Spatial audio player for terminal sound effects.
@onready var keypad_audio: AudioStreamPlayer3D = $KeypadAudio


## Initializes viewport, synchronizes targets, and binds interaction signals.
func _ready() -> void:
	_sync_targets_to_transmitter()

	if Engine.is_editor_hint():
		return

	sub_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_setup_ui_instance()

	if is_instance_valid(interact_component):
		Utilities.safe_connect(interact_component.interacted, _on_player_interacted)

	_vis_gate = (
		VisibilityGateComponent
		. attach(
			self,
			AABB(Vector3(-0.6, -0.6, -0.6), Vector3(1.2, 1.2, 1.2)),
			&"KeypadVisibilityNotifier",
		)
	)
	Utilities.safe_connect(_vis_gate.visibility_changed, _on_visibility_changed)
	if not _vis_gate.is_on_screen and is_instance_valid(sub_viewport):
		sub_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED


## Synchronizes [member targets] into internal [OutputTransmitter3D].
func _sync_targets_to_transmitter() -> void:
	if not is_inside_tree():
		return

	var transmitter: OutputTransmitter3D = output_transmitter
	if not is_instance_valid(transmitter) and has_node("OutputTransmitter3D"):
		transmitter = get_node("OutputTransmitter3D") as OutputTransmitter3D

	if is_instance_valid(transmitter):
		transmitter.targets = targets


## Safely instantiates [member ui_scene] inside [member sub_viewport].
func _setup_ui_instance() -> void:
	print("DoorKeypad: Setting up SubViewport UI instance.")
	if is_instance_valid(sub_viewport) and sub_viewport.get_child_count() > 0:
		Utilities.clear_children(sub_viewport)

	if ui_scene != null:
		var raw_instance: Node = ui_scene.instantiate()
		if raw_instance is Control:
			current_ui = raw_instance as Control
			sub_viewport.add_child(current_ui)
		else:
			print("DoorKeypad: Instantiated node is not a Control; freeing.")
			if is_instance_valid(raw_instance):
				raw_instance.queue_free()
	elif is_instance_valid(sub_viewport) and sub_viewport.get_child_count() > 0:
		current_ui = sub_viewport.get_child(0) as Control

	if not is_instance_valid(current_ui):
		return

	if current_ui.has_signal(&"code_entered"):
		Utilities.safe_connect(Signal(current_ui, &"code_entered"), _on_ui_code_entered)
	if current_ui.has_signal(&"button_clicked"):
		Utilities.safe_connect(Signal(current_ui, &"button_clicked"), _on_ui_button_clicked)
	if current_ui.has_signal(&"display_updated"):
		Utilities.safe_connect(Signal(current_ui, &"display_updated"), request_viewport_refresh)

	if current_ui is UICircleTimingKeypad:
		captures_wasd = true


## Routes movement actions to circle timing keypads and UI/key events to [UIKeypad].
func _unhandled_input(event: InputEvent) -> void:
	if active_player == null or not is_instance_valid(current_ui):
		return

	if captures_wasd:
		_handle_circle_keypad_input(event)
		return

	if current_ui is UIKeypad:
		_forward_ui_keypad_input(event)


## Handles InputMap movement actions and edge-triggered joypad sticks for circle keypads.
func _handle_circle_keypad_input(event: InputEvent) -> void:
	var is_motion: bool = event is InputEventJoypadMotion
	var triggered_key: String = ""

	for action_name: StringName in DIRECTION_ACTION_TO_KEY:
		if is_motion and event.is_action_released(action_name):
			_held_direction_actions[action_name] = false
			continue
		if event.is_action_pressed(action_name) and not event.is_echo():
			if is_motion:
				if _held_direction_actions.get(action_name, false):
					continue
				_held_direction_actions[action_name] = true
			if triggered_key.is_empty():
				triggered_key = DIRECTION_ACTION_TO_KEY[action_name]

	if not triggered_key.is_empty():
		print("DoorKeypad: Consuming action for minigame -> ", triggered_key)
		if current_ui.has_method(&"handle_key_input"):
			current_ui.call(&"handle_key_input", triggered_key)
		get_viewport().set_input_as_handled()


## Forwards UI focus navigation, accept, and keypad key events into [member sub_viewport].
func _forward_ui_keypad_input(event: InputEvent) -> void:
	if not is_instance_valid(sub_viewport):
		return

	var is_dir_nav: bool = _is_ui_nav_event(event)
	if is_dir_nav and sub_viewport.gui_get_focus_owner() == null:
		if current_ui.has_method(&"focus_default_button"):
			current_ui.call(&"focus_default_button")
		request_viewport_refresh()
		get_viewport().set_input_as_handled()
		return

	var is_accept: bool = event.is_action(&"ui_accept")
	var is_keypad_key: bool = _is_keypad_key_event(event)
	if is_dir_nav or is_accept or is_keypad_key:
		sub_viewport.push_input(event)
		request_viewport_refresh()
		get_viewport().set_input_as_handled()


## Returns true if [param event] is a pressed directional UI focus navigation action.
func _is_ui_nav_event(event: InputEvent) -> bool:
	for action_name: StringName in UI_NAV_ACTIONS:
		if event.is_action_pressed(action_name):
			return true
	return false


## Returns true if [param event] is a keypad digit, Enter, Backspace, or Delete key event.
func _is_keypad_key_event(event: InputEvent) -> bool:
	if not (event is InputEventKey):
		return false
	var key_ev: InputEventKey = event as InputEventKey
	var code: Key = key_ev.keycode if key_ev.keycode != KEY_NONE else key_ev.physical_keycode
	if code in [KEY_ENTER, KEY_KP_ENTER, KEY_BACKSPACE, KEY_DELETE]:
		return true
	var key_str: String = OS.get_keycode_string(key_ev.physical_keycode).to_upper()
	if key_str.is_empty():
		key_str = OS.get_keycode_string(key_ev.keycode).to_upper()
	if key_str.length() == 1 and key_str.is_valid_int():
		return true
	if key_str.begins_with("KP ") and key_str.substr(3, 1).is_valid_int():
		return true
	return false


## Engages terminal mode and activates viewport rendering.
func _on_player_interacted(character: CharacterBody3D) -> void:
	if is_solved and current_ui is UICircleTimingKeypad:
		print("DoorKeypad: Minigame already solved. Interaction denied.")
		return

	print("DoorKeypad: Player entered terminal.")
	active_player = character
	_held_direction_actions.clear()
	sub_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE

	if is_instance_valid(current_ui):
		if current_ui.has_method("set_player_reference"):
			current_ui.call("set_player_reference", character)
		if current_ui.has_method("start_puzzle"):
			current_ui.call("start_puzzle")

	if current_ui is UIKeypad and character.has_method("set_terminal_mouse_sensitivity_scale"):
		print("DoorKeypad: Scaling mouse sensitivity for keypad.")
		character.call("set_terminal_mouse_sensitivity_scale", numeric_mouse_sensitivity_scale)

	request_viewport_refresh()
	if character.has_method("enter_terminal_mode"):
		character.call(&"enter_terminal_mode", self)


## Exits terminal mode and restores player sensitivity.
func _exit_terminal() -> void:
	print("DoorKeypad: Auto-exiting terminal mode.")
	if is_instance_valid(active_player) and active_player.has_method("exit_terminal_mode"):
		active_player.call("exit_terminal_mode")
	clear_mouse_hover()


## Clears active interaction state and freezes viewport.
func clear_mouse_hover() -> void:
	print("DoorKeypad: Player exited terminal. Halting puzzle.")
	if (
		is_instance_valid(active_player)
		and active_player.has_method("set_terminal_mouse_sensitivity_scale")
	):
		active_player.call("set_terminal_mouse_sensitivity_scale", 1.0)

	active_player = null
	_held_direction_actions.clear()
	sub_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

	if is_instance_valid(sub_viewport):
		var focused: Control = sub_viewport.gui_get_focus_owner()
		if is_instance_valid(focused):
			focused.release_focus()

	if is_instance_valid(current_ui) and current_ui.has_method("stop_puzzle"):
		current_ui.call("stop_puzzle")

	var event: InputEventMouseMotion = InputEventMouseMotion.new()
	event.device = 1
	event.position = Vector2(-1000.0, -1000.0)
	event.global_position = event.position
	sub_viewport.push_input(event)
	request_viewport_refresh()


## Forces a single redraw pass on [member sub_viewport].
func request_viewport_refresh() -> void:
	var on_screen: bool = is_instance_valid(_vis_gate) and _vis_gate.is_on_screen
	if active_player == null and not on_screen:
		return
	print("DoorKeypad: Requesting SubViewport redraw pass.")
	if is_instance_valid(sub_viewport):
		if (
			sub_viewport.render_target_update_mode != SubViewport.UPDATE_WHEN_VISIBLE
			and sub_viewport.render_target_update_mode != SubViewport.UPDATE_ALWAYS
		):
			sub_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


## Plays audio cue when interface buttons are pressed.
func _on_ui_button_clicked(_button_name: String) -> void:
	print("DoorKeypad: Playing interaction audio cue.")
	if is_instance_valid(keypad_audio) and keypad_audio.stream != null:
		keypad_audio.play()


## Validates code, fires triggers, and schedules exit using [Utilities].
func _on_ui_code_entered(code: String) -> void:
	print("DoorKeypad: Validating submitted code -> ", code)
	var is_correct: bool = (code == valid_code) or captures_wasd

	if is_correct:
		print("DoorKeypad: Unlock validated.")
		if current_ui is UICircleTimingKeypad:
			is_solved = true
		code_accepted.emit()
		_trigger_targets()
		if is_instance_valid(current_ui) and current_ui.has_method("display_result"):
			current_ui.call("display_result", true)
		Utilities.delay_call(self, 1.2, _exit_terminal)
	else:
		print("DoorKeypad: Unlock rejected.")
		if is_instance_valid(current_ui) and current_ui.has_method("display_result"):
			current_ui.call("display_result", false)


## Powers attached [OutputTransmitter3D] child.
func _trigger_targets() -> void:
	print("DoorKeypad: Triggering OutputTransmitter3D.")
	if is_instance_valid(output_transmitter):
		output_transmitter.power_on()


## Maps 3D world raycast hit point to 2D viewport coordinates.
func get_viewport_pos_from_3d(global_hit: Vector3) -> Vector2:
	print("DoorKeypad: Mapping 3D world coordinate to 2D viewport.")
	var local_pos: Vector3 = mesh_instance_3d.to_local(global_hit)
	var aabb: AABB = mesh_instance_3d.mesh.get_aabb()

	var percent_x: float = 0.5
	if aabb.size.x > 0.001:
		percent_x = (local_pos.x - aabb.position.x) / aabb.size.x

	var percent_y: float = 0.5
	if aabb.size.y > 0.001:
		percent_y = 1.0 - ((local_pos.y - aabb.position.y) / aabb.size.y)

	percent_x = clampf(percent_x, 0.0, 1.0)
	percent_y = clampf(percent_y, 0.0, 1.0)
	return Vector2(percent_x * sub_viewport.size.x, percent_y * sub_viewport.size.y)


## Injects mouse motion into [member sub_viewport].
func inject_mouse_motion(global_hit: Vector3) -> void:
	var event: InputEventMouseMotion = InputEventMouseMotion.new()
	var pos: Vector2 = get_viewport_pos_from_3d(global_hit)
	event.device = 1
	event.position = pos
	event.global_position = pos
	sub_viewport.push_input(event)


## Injects mouse button press into [member sub_viewport].
func inject_mouse_click(global_hit: Vector3) -> void:
	print("DoorKeypad: Injecting click at: ", global_hit)
	var pos: Vector2 = get_viewport_pos_from_3d(global_hit)
	var event_press: InputEventMouseButton = InputEventMouseButton.new()
	event_press.device = 1
	event_press.button_index = MOUSE_BUTTON_LEFT
	event_press.button_mask = MOUSE_BUTTON_MASK_LEFT
	event_press.position = pos
	event_press.global_position = pos
	event_press.pressed = true
	sub_viewport.push_input(event_press)

	Utilities.safe_connect(
		get_tree().process_frame, _release_mouse_click.bind(pos), Object.CONNECT_ONE_SHOT
	)


## Releases simulated mouse button in [member sub_viewport].
func _release_mouse_click(pos: Vector2) -> void:
	print("DoorKeypad: Releasing simulated mouse click at: ", pos)
	var event_release: InputEventMouseButton = InputEventMouseButton.new()
	event_release.device = 1
	event_release.button_index = MOUSE_BUTTON_LEFT
	event_release.button_mask = 0
	event_release.position = pos
	event_release.global_position = pos
	event_release.pressed = false
	sub_viewport.push_input(event_release)
	request_viewport_refresh()


## Updates [member sub_viewport] redraw policy when camera visibility changes.
func _on_visibility_changed(on_screen: bool) -> void:
	if active_player != null:
		return
	if on_screen:
		request_viewport_refresh()
	elif is_instance_valid(sub_viewport):
		sub_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
