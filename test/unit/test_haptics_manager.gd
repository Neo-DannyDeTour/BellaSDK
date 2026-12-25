## Unit tests for runtime [HapticsManager] and [SettingsControlHelpers] vibration integration.
class_name TestHapticsManager
extends GutTest

const HAPTICS_SCRIPT: GDScript = preload("res://core/haptics_manager.gd")

## HapticsManager instance under test.
var _haptics: Node = null

## Recorded vibration start calls: Array of [device, weak, strong, duration].
var _start_calls: Array[Array] = []

## Recorded vibration stop calls: Array of device IDs.
var _stop_calls: Array[int] = []

## Saved vibration strength restored after each test.
var _saved_vibration_strength: float = 1.0


## Prepares an isolated HapticsManager node with deterministic vibration hooks.
func before_each() -> void:
	_start_calls.clear()
	_stop_calls.clear()
	_saved_vibration_strength = GlobalSettings.get_setting_float(
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_VIBRATION_STRENGTH,
		SettingsSchema.DEFAULT_VIBRATION_STRENGTH
	)
	_haptics = HAPTICS_SCRIPT.new()
	_haptics.call(
		&"set_vibration_hooks",
		func(device: int, weak: float, strong: float, duration: float) -> void:
			_start_calls.append([device, weak, strong, duration]),
		func(device: int) -> void: _stop_calls.append(device)
	)
	add_child_autofree(_haptics)
	_haptics.call(&"set_vibration_strength", 1.0)
	_start_calls.clear()
	_stop_calls.clear()


## Restores persisted vibration setting and clears references.
func after_each() -> void:
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_VIBRATION_STRENGTH,
		_saved_vibration_strength
	)
	if is_instance_valid(InputHelper) and InputHelper.has_method(&"set_active_device"):
		InputHelper.call(&"set_active_device", 0, 0)
	_haptics = null


## Verifies damage, electrocution, roar, and death events emit scaled vibration calls.
func test_gameplay_events_trigger_scaled_vibration() -> void:
	# Initial health sync establishes baseline without rumbling.
	Events.player_health_changed.emit(100)
	assert_eq(_start_calls.size(), 0, "Initial health sync should not trigger damage rumble.")

	# Healing should not trigger damage rumble.
	Events.player_health_changed.emit(100)
	assert_eq(_start_calls.size(), 0, "Non-decreasing health should not trigger damage rumble.")

	# Taking damage triggers scaled vibration.
	Events.player_health_changed.emit(70)
	assert_eq(_start_calls.size(), 1, "Health drop should trigger damage rumble.")
	var dmg_strong_1x: float = float(_start_calls[0][2])
	assert_gt(dmg_strong_1x, 0.0)

	# Electrocution triggers vibration.
	Events.player_electrocuted.emit()
	assert_eq(_start_calls.size(), 2, "Electrocution should trigger rumble.")

	# Monster roar triggers sustained vibration.
	Events.monster_roared.emit(1.2)
	assert_eq(_start_calls.size(), 3, "Monster roar should trigger rumble.")
	assert_almost_eq(float(_start_calls[2][3]), 1.2, 0.001)

	# Player death triggers rumble (both 0-arg and 1-arg death_state emissions).
	Events.player_died.emit()
	assert_eq(_start_calls.size(), 4, "Player death (0-arg) should trigger rumble.")
	Events.player_died.emit(1)
	assert_eq(_start_calls.size(), 5, "Player death (with death_state) should trigger rumble.")

	# Halving vibration_strength scales rumble magnitudes proportionally.
	_haptics.call(&"set_vibration_strength", 0.5)
	_haptics.call(&"reset_health_tracking")
	_start_calls.clear()
	Events.player_health_changed.emit(100)
	Events.player_health_changed.emit(70)
	assert_eq(_start_calls.size(), 1)
	assert_almost_eq(float(_start_calls[0][2]), dmg_strong_1x * 0.5, 0.01)


## Verifies setting vibration_strength to 0.0 stops vibration immediately and suppresses new pulses.
func test_zero_vibration_strength_stops_and_silences_rumble() -> void:
	Events.player_electrocuted.emit()
	assert_eq(_start_calls.size(), 1)

	_haptics.call(&"set_vibration_strength", 0.0)
	assert_gt(_stop_calls.size(), 0, "Setting vibration_strength to 0.0 must stop vibration.")

	_start_calls.clear()
	Events.player_electrocuted.emit()
	Events.monster_roared.emit(0.8)
	assert_eq(_start_calls.size(), 0, "Zero vibration_strength must suppress all rumble.")


## Verifies pause, focus loss, and controller disconnect immediately stop vibration.
func test_pause_focus_loss_and_disconnect_stop_vibration() -> void:
	Events.player_electrocuted.emit()
	assert_eq(_start_calls.size(), 1)

	_stop_calls.clear()
	_haptics.notification(Node.NOTIFICATION_PAUSED)
	assert_gt(_stop_calls.size(), 0, "Pause notification must stop vibration.")

	_stop_calls.clear()
	_haptics.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	assert_gt(_stop_calls.size(), 0, "Focus loss must stop vibration.")

	_start_calls.clear()
	Events.player_electrocuted.emit()
	assert_eq(_start_calls.size(), 0, "Unfocused window must not start vibration.")

	_haptics.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	_stop_calls.clear()
	_haptics.call(&"_on_joy_connection_changed", 0, false)
	assert_has(_stop_calls, 0, "Disconnecting joypad 0 must stop its vibration.")


## Verifies SettingsControlHelpers updates runtime haptics and pulses only when gamepad is active.
func test_settings_apply_vibration_strength_and_confirmation_pulse() -> void:
	var autoload_haptics: Node = get_tree().root.get_node_or_null("HapticsManager")
	assert_not_null(autoload_haptics, "HapticsManager autoload should be registered.")
	if not is_instance_valid(autoload_haptics):
		return

	var auto_starts: Array[Array] = []
	var auto_stops: Array[int] = []
	autoload_haptics.call(
		&"set_vibration_hooks",
		func(device: int, weak: float, strong: float, duration: float) -> void:
			auto_starts.append([device, weak, strong, duration]),
		func(device: int) -> void: auto_stops.append(device)
	)

	# Keyboard active: strength updates, no confirmation pulse.
	InputHelper.call(&"set_active_device", 0, 0)
	SettingsControlHelpers.apply_vibration_strength(get_tree(), 1.25, true)
	assert_almost_eq(float(autoload_haptics.get(&"vibration_strength")), 1.25, 0.001)
	assert_eq(auto_starts.size(), 0, "Keyboard-active slider edit should not emit rumble pulse.")

	# Gamepad active: strength updates and emits brief confirmation pulse.
	InputHelper.call(&"set_active_device", 1, 0)
	SettingsControlHelpers.apply_vibration_strength(get_tree(), 1.5, true)
	assert_almost_eq(float(autoload_haptics.get(&"vibration_strength")), 1.5, 0.001)
	assert_eq(auto_starts.size(), 1, "Gamepad-active slider edit should emit confirmation pulse.")

	# Zero strength stops vibration and emits no start pulse.
	auto_starts.clear()
	auto_stops.clear()
	SettingsControlHelpers.apply_vibration_strength(get_tree(), 0.0, true)
	assert_eq(auto_starts.size(), 0)
	assert_gt(auto_stops.size(), 0)

	# Restore default hooks and setting.
	autoload_haptics.call(&"set_vibration_hooks", Callable(), Callable())
	autoload_haptics.call(&"set_vibration_strength", _saved_vibration_strength)
