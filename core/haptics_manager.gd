## Runtime gamepad haptics service driven by global gameplay events and vibration preferences.
extends Node

## Minimum allowed vibration strength multiplier.
const MIN_VIBRATION_STRENGTH: float = 0.0
## Maximum allowed vibration strength multiplier.
const MAX_VIBRATION_STRENGTH: float = 2.0
## Brief confirmation pulse duration in seconds when adjusting the vibration slider.
const CONFIRMATION_PULSE_DURATION: float = 0.12
## Minimum roar vibration duration in seconds.
const MIN_ROAR_DURATION: float = 0.2
## Maximum roar vibration duration in seconds.
const MAX_ROAR_DURATION: float = 2.5

## Current vibration strength multiplier in range [0.0, 2.0].
var vibration_strength: float = SettingsSchema.DEFAULT_VIBRATION_STRENGTH

## Tracks whether the application window currently holds OS focus.
var _has_window_focus: bool = true

## Tracks last observed player health to distinguish damage from healing or initial sync.
var _last_known_health: int = -1

## Optional test override callable receiving (device: int, weak: float, strong: float, dur: float).
var _start_vibration_override: Callable = Callable()

## Optional test override callable receiving (device: int).
var _stop_vibration_override: Callable = Callable()

## Tracks joypad device IDs that have received an active vibration request.
var _active_devices: Dictionary[int, bool] = {}


## Initializes vibration preferences and connects global gameplay and hardware signals.
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_vibration_strength()
	_connect_signals()


## Stops active haptics and disconnects listeners on tree exit.
func _exit_tree() -> void:
	stop_all_vibration()
	_disconnect_signals()


## Immediately halts vibration on pause or window focus loss.
func _notification(what: int) -> void:
	match what:
		NOTIFICATION_PAUSED:
			stop_all_vibration()
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			_has_window_focus = false
			stop_all_vibration()
		NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_WM_WINDOW_FOCUS_IN:
			_has_window_focus = true
		NOTIFICATION_PREDELETE:
			stop_all_vibration()


## Updates the runtime vibration strength multiplier and halts rumble immediately at zero.
func set_vibration_strength(strength: float) -> void:
	vibration_strength = clampf(strength, MIN_VIBRATION_STRENGTH, MAX_VIBRATION_STRENGTH)
	if vibration_strength <= 0.0:
		stop_all_vibration()


## Triggers a scaled controller rumble pulse on the active joypad device.
func trigger_vibration(
	weak_magnitude: float,
	strong_magnitude: float,
	duration: float,
	allow_while_paused: bool = false
) -> bool:
	if vibration_strength <= 0.0 or duration <= 0.0:
		return false
	if not _has_window_focus:
		return false
	if not allow_while_paused and is_inside_tree() and get_tree().paused:
		return false

	var scaled_weak: float = clampf(weak_magnitude * vibration_strength, 0.0, 1.0)
	var scaled_strong: float = clampf(strong_magnitude * vibration_strength, 0.0, 1.0)
	if is_zero_approx(scaled_weak) and is_zero_approx(scaled_strong):
		return false

	var device_id: int = _get_active_joypad_id()
	_start_device_vibration(device_id, scaled_weak, scaled_strong, duration)
	return true


## Emits a brief confirmation pulse when the user adjusts the vibration slider with a gamepad.
func play_confirmation_pulse() -> bool:
	if vibration_strength <= 0.0:
		stop_all_vibration()
		return false
	if not _is_gamepad_active():
		return false
	return trigger_vibration(0.35, 0.25, CONFIRMATION_PULSE_DURATION, true)


## Immediately stops vibration on a specific joypad [param device_id].
func stop_device_vibration(device_id: int) -> void:
	var resolved_id: int = maxi(device_id, 0)
	_active_devices.erase(resolved_id)
	if _stop_vibration_override.is_valid():
		_stop_vibration_override.call(resolved_id)
	else:
		Input.stop_joy_vibration(resolved_id)


## Immediately stops vibration on all active and connected joypad devices.
func stop_all_vibration() -> void:
	var devices_to_stop: Dictionary[int, bool] = {}
	for device_id: int in _active_devices.keys():
		devices_to_stop[device_id] = true
	for connected_id: int in Input.get_connected_joypads():
		devices_to_stop[connected_id] = true
	if devices_to_stop.is_empty():
		devices_to_stop[_get_active_joypad_id()] = true

	_active_devices.clear()
	for device_id: int in devices_to_stop.keys():
		if _stop_vibration_override.is_valid():
			_stop_vibration_override.call(device_id)
		else:
			Input.stop_joy_vibration(device_id)


## Configures custom start/stop callables for deterministic unit testing.
func set_vibration_hooks(start_hook: Callable, stop_hook: Callable) -> void:
	_start_vibration_override = start_hook
	_stop_vibration_override = stop_hook


## Resets cached player health baseline (used when starting a new session or test).
func reset_health_tracking() -> void:
	_last_known_health = -1


## Dispatches start vibration to the engine [Input] API or test hook.
func _start_device_vibration(
	device_id: int, weak_magnitude: float, strong_magnitude: float, duration: float
) -> void:
	var resolved_id: int = maxi(device_id, 0)
	_active_devices[resolved_id] = true
	if _start_vibration_override.is_valid():
		_start_vibration_override.call(resolved_id, weak_magnitude, strong_magnitude, duration)
	else:
		Input.start_joy_vibration(resolved_id, weak_magnitude, strong_magnitude, duration)


## Loads persisted vibration strength from [GlobalSettings].
func _load_vibration_strength() -> void:
	if is_instance_valid(GlobalSettings):
		vibration_strength = clampf(
			GlobalSettings.get_setting_float(
				SettingsSchema.SECTION_GAMEPLAY,
				SettingsSchema.KEY_VIBRATION_STRENGTH,
				SettingsSchema.DEFAULT_VIBRATION_STRENGTH
			),
			MIN_VIBRATION_STRENGTH,
			MAX_VIBRATION_STRENGTH
		)


## Connects [Events], [GlobalSettings], and [Input] hardware signals.
func _connect_signals() -> void:
	if is_instance_valid(Events):
		Utilities.safe_connect(Events.player_health_changed, _on_player_health_changed)
		Utilities.safe_connect(Events.player_died, _on_player_died)
		Utilities.safe_connect(Events.player_electrocuted, _on_player_electrocuted)
		Utilities.safe_connect(Events.monster_roared, _on_monster_roared)

	if (
		is_instance_valid(GlobalSettings)
		and GlobalSettings.has_signal(&"setting_changed")
		and not GlobalSettings.setting_changed.is_connected(_on_setting_changed)
	):
		GlobalSettings.setting_changed.connect(_on_setting_changed)

	if not Input.joy_connection_changed.is_connected(_on_joy_connection_changed):
		Input.joy_connection_changed.connect(_on_joy_connection_changed)


## Disconnects [Events], [GlobalSettings], and [Input] hardware signals.
func _disconnect_signals() -> void:
	if is_instance_valid(Events):
		if Events.player_health_changed.is_connected(_on_player_health_changed):
			Events.player_health_changed.disconnect(_on_player_health_changed)
		if Events.player_died.is_connected(_on_player_died):
			Events.player_died.disconnect(_on_player_died)
		if Events.player_electrocuted.is_connected(_on_player_electrocuted):
			Events.player_electrocuted.disconnect(_on_player_electrocuted)
		if Events.monster_roared.is_connected(_on_monster_roared):
			Events.monster_roared.disconnect(_on_monster_roared)

	if (
		is_instance_valid(GlobalSettings)
		and GlobalSettings.has_signal(&"setting_changed")
		and GlobalSettings.setting_changed.is_connected(_on_setting_changed)
	):
		GlobalSettings.setting_changed.disconnect(_on_setting_changed)

	if Input.joy_connection_changed.is_connected(_on_joy_connection_changed):
		Input.joy_connection_changed.disconnect(_on_joy_connection_changed)


## Resolves the active joypad device index from [InputHelper], defaulting to device 0.
func _get_active_joypad_id() -> int:
	if is_inside_tree():
		var input_helper: Node = get_node_or_null("/root/InputHelper")
		if is_instance_valid(input_helper) and input_helper.has_method(&"get_active_joypad_id"):
			return maxi(int(input_helper.call(&"get_active_joypad_id")), 0)
	var connected: Array[int] = Input.get_connected_joypads()
	if not connected.is_empty():
		return connected[0]
	return 0


## Returns true if the player is actively using a gamepad or has a controller connected.
func _is_gamepad_active() -> bool:
	if is_inside_tree():
		var input_helper: Node = get_node_or_null("/root/InputHelper")
		if is_instance_valid(input_helper) and input_helper.has_method(&"is_gamepad_active"):
			return bool(input_helper.call(&"is_gamepad_active"))
	return not Input.get_connected_joypads().is_empty()


## Reacts to live [GlobalSettings] changes for [constant SettingsSchema.KEY_VIBRATION_STRENGTH].
func _on_setting_changed(section: String, key: String, value: Variant) -> void:
	if (
		section == SettingsSchema.SECTION_GAMEPLAY
		and key == SettingsSchema.KEY_VIBRATION_STRENGTH
		and (value is float or value is int)
	):
		set_vibration_strength(float(value))


## Halts vibration immediately if a controller disconnects.
func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if not connected:
		stop_device_vibration(device)


## Triggers damage-scaled rumble when player health decreases.
func _on_player_health_changed(new_health: int) -> void:
	if _last_known_health >= 0 and new_health < _last_known_health:
		var damage: int = _last_known_health - new_health
		var intensity: float = clampf(float(damage) / 35.0, 0.25, 1.0)
		trigger_vibration(intensity * 0.75, intensity, 0.22)
	_last_known_health = new_health


## Triggers a strong low-frequency death pulse and resets health tracking.
func _on_player_died(_death_state: int = 0) -> void:
	_last_known_health = -1
	trigger_vibration(0.6, 1.0, 0.45)


## Triggers a sharp high-frequency buzz on player electrocution.
func _on_player_electrocuted() -> void:
	trigger_vibration(0.95, 0.45, 0.35)


## Triggers a sustained low-frequency rumble during monster roars.
func _on_monster_roared(duration: float) -> void:
	var clamped_duration: float = clampf(duration, MIN_ROAR_DURATION, MAX_ROAR_DURATION)
	trigger_vibration(0.35, 0.85, clamped_duration)
