## Tests weapon inventory registration, slot selection, and ammo management.
class_name TestWeaponInventoryComponent
extends GutTest

## The [WeaponInventoryComponent] instance under test.
var inventory: WeaponInventoryComponent = null

## First mock weapon instance.
var mock_weapon_1: Node3D = null

## Second mock weapon instance.
var mock_weapon_2: Node3D = null

## The parent weapon holder node.
var mock_weapon_holder: Node3D = null


## Mock weapon class simulating shoot, reload, and ammo UI routines.
class MockWeapon:
	extends Node3D

	## Weapon identifier tag for inventory classification.
	var weapon_tag: String = "weapon"

	## Default inventory slot assigned to this weapon.
	var default_slot: int = 1

	## Caliber or ammunition category consumed by this weapon.
	var ammo_type: String = "bullets"

	## Available reserve ammunition pool.
	var reserve_ammo: int = 10

	## Logs simulated ammo UI synchronization.
	func sync_ammo_ui() -> void:
		print("MockWeapon: sync_ammo_ui() called.")

	## Mock shooting routine accepting a camera reference.
	func shoot(_cam: Camera3D) -> void:
		print("MockWeapon: shoot() called.")

	## Mock reload routine.
	func reload() -> void:
		print("MockWeapon: reload() called.")


## Prepares weapon holder, weapons, and inventory before each test.
func before_each() -> void:
	print("TestWeaponInventoryComponent: before_each() setup started.")
	inventory = WeaponInventoryComponent.new()
	mock_weapon_holder = Node3D.new()
	inventory.weapon_holder = mock_weapon_holder

	mock_weapon_1 = MockWeapon.new()
	mock_weapon_1.name = "MockWeapon1"
	mock_weapon_1.set("weapon_tag", "weapon_1")
	mock_weapon_1.set("default_slot", 1)
	mock_weapon_1.set("ammo_type", "bullets")
	mock_weapon_1.set("reserve_ammo", 10)

	mock_weapon_2 = MockWeapon.new()
	mock_weapon_2.name = "MockWeapon2"
	mock_weapon_2.set("weapon_tag", "weapon_2")
	mock_weapon_2.set("default_slot", 2)
	mock_weapon_2.set("ammo_type", "shells")
	mock_weapon_2.set("reserve_ammo", 5)

	autofree(mock_weapon_1)
	autofree(mock_weapon_2)
	add_child_autofree(mock_weapon_holder)
	add_child_autofree(inventory)
	print("TestWeaponInventoryComponent: before_each() setup completed.")


## Verifies [method WeaponInventoryComponent.register_weapon] assigns slot 0.
func test_register_weapon() -> void:
	print("TestWeaponInventoryComponent: test_register_weapon() running.")
	inventory.register_weapon(mock_weapon_1)

	var slot_0: Node3D = inventory.slots[0]
	assert_eq(slot_0, mock_weapon_1, "Weapon 1 should be registered in slot 0.")
	assert_eq(
		inventory.current_slot_index,
		0,
		"Current slot should switch to the newly registered weapon."
	)


## Verifies [method WeaponInventoryComponent.select_slot] toggles visibility.
func test_select_slot() -> void:
	print("TestWeaponInventoryComponent: test_select_slot() running.")
	inventory.register_weapon(mock_weapon_1)
	inventory.register_weapon(mock_weapon_2)

	# Registering weapon 2 already selected slot 1; switch to slot 0 first:
	inventory.select_slot(0)
	assert_eq(inventory.current_slot_index, 0, "Slot 0 should be active.")
	assert_true(mock_weapon_1.visible, "Active weapon should be visible.")
	assert_false(mock_weapon_2.visible, "Inactive weapon should be hidden.")

	# Now switch to slot 1:
	inventory.select_slot(1)
	assert_eq(inventory.current_slot_index, 1, "Slot 1 should be active.")
	assert_true(mock_weapon_2.visible, "Active weapon should be visible.")
	assert_false(mock_weapon_1.visible, "Inactive weapon should be hidden.")
	assert_eq(inventory.previous_slot_index, 0, "Previous slot index should be 0.")


## Verifies selecting already active slot re-broadcasts active_weapon_changed event.
func test_select_same_slot_re_emits_event() -> void:
	print("TestWeaponInventoryComponent: test_select_same_slot_re_emits_event() running.")
	inventory.register_weapon(mock_weapon_1)
	watch_signals(Events)

	# mock_weapon_1 is currently active at slot 0. Re-selecting slot 0:
	inventory.select_slot(0)
	assert_signal_emitted_with_parameters(Events, "active_weapon_changed", ["weapon_1"])


## Verifies [method WeaponInventoryComponent.add_ammo] increases reserve pool.
func test_add_ammo() -> void:
	print("TestWeaponInventoryComponent: test_add_ammo() running.")
	inventory.register_weapon(mock_weapon_1)

	var result: bool = inventory.add_ammo(StringName("bullets"), 20)
	assert_true(result, "Adding ammo should return true for matching ammo type.")

	var res_ammo_var: Variant = mock_weapon_1.get("reserve_ammo")
	var res_ammo_1: int = 0
	if res_ammo_var is int:
		res_ammo_1 = res_ammo_var
	elif res_ammo_var is float:
		var float_val: float = res_ammo_var
		res_ammo_1 = int(float_val)

	assert_eq(res_ammo_1, 30, "Reserve ammo should be increased by 20.")

	var false_result: bool = inventory.add_ammo(StringName("rockets"), 5)
	assert_false(false_result, "Adding ammo should return false for unmatched ammo type.")


## Verifies [method WeaponInventoryComponent.add_ammo] clamps reserve to 5x capacity.
func test_add_ammo_clamps_at_max_reserve() -> void:
	print("TestWeaponInventoryComponent: test_add_ammo_clamps_at_max_reserve() running.")
	mock_weapon_1.set("ammo_capacity", 6)
	inventory.register_weapon(mock_weapon_1)

	var result: bool = inventory.add_ammo(StringName("bullets"), 50)
	assert_true(result, "Adding ammo should succeed.")

	var raw_res: Variant = mock_weapon_1.get("reserve_ammo")
	var res_ammo: int = raw_res if raw_res is int else 0
	assert_eq(res_ammo, 30, "Reserve ammo should be clamped to 30 (6 * 5).")


## Verifies next/prev cycling skips empty slots and wraps cleanly at boundaries.
func test_select_next_and_prev_skip_empty_and_wrap() -> void:
	var mock_weapon_3: MockWeapon = MockWeapon.new()
	mock_weapon_3.name = "MockWeapon3"
	mock_weapon_3.weapon_tag = "shotgun"
	mock_weapon_3.default_slot = 3
	autofree(mock_weapon_3)

	var mock_weapon_5: MockWeapon = MockWeapon.new()
	mock_weapon_5.name = "MockWeapon5"
	mock_weapon_5.weapon_tag = "smoke_grenade"
	mock_weapon_5.default_slot = 5
	autofree(mock_weapon_5)

	inventory.fast_weapon_switch = true
	inventory.register_weapon(mock_weapon_1)
	inventory.register_weapon(mock_weapon_3)
	inventory.register_weapon(mock_weapon_5)
	inventory.select_slot(0)

	inventory.select_next_weapon()
	assert_eq(inventory.current_slot_index, 2, "Next should skip empty slot 2 and select slot 3.")

	inventory.select_next_weapon()
	assert_eq(inventory.current_slot_index, 4, "Next should skip empty slot 4 and select slot 5.")

	inventory.select_next_weapon()
	assert_eq(inventory.current_slot_index, 0, "Next should wrap from slot 5 back to slot 1.")

	inventory.select_prev_weapon()
	assert_eq(inventory.current_slot_index, 4, "Prev should wrap from slot 1 to slot 5.")

	inventory.select_prev_weapon()
	assert_eq(inventory.current_slot_index, 2, "Prev should skip empty slot 4 and select slot 3.")


## Verifies cycling no-ops when zero or one weapon is owned.
func test_cycle_noop_when_zero_or_one_weapon() -> void:
	inventory.fast_weapon_switch = true
	inventory.select_next_weapon()
	inventory.select_prev_weapon()
	assert_eq(inventory.current_slot_index, -1, "Cycling with 0 weapons must remain -1.")
	assert_eq(inventory.pending_slot_index, -1, "Pending slot with 0 weapons must remain -1.")

	inventory.register_weapon(mock_weapon_1)
	inventory.select_next_weapon()
	inventory.select_prev_weapon()
	assert_eq(inventory.current_slot_index, 0, "Cycling with 1 weapon must keep slot 0 active.")
	assert_eq(inventory.pending_slot_index, -1, "Cycling with 1 weapon must not set pending.")


## Verifies preview-then-confirm and cancel behavior when fast_weapon_switch is disabled.
func test_preview_confirm_and_cancel_when_fast_switch_disabled() -> void:
	inventory.fast_weapon_switch = false
	inventory.register_weapon(mock_weapon_1)
	inventory.register_weapon(mock_weapon_2)
	inventory.select_slot(0)
	watch_signals(Events)

	inventory.select_next_weapon()
	assert_eq(inventory.current_slot_index, 0, "Active weapon should not change during preview.")
	assert_eq(inventory.pending_slot_index, 1, "Pending slot should advance to slot 2.")
	assert_signal_emitted_with_parameters(Events, "weapon_slot_preview_changed", [1, "weapon_2"])

	assert_true(inventory.cancel_pending_slot(), "Cancel should return true when preview active.")
	assert_eq(inventory.pending_slot_index, -1, "Cancel should clear pending slot.")
	assert_eq(inventory.current_slot_index, 0, "Cancel must keep original weapon equipped.")

	inventory.select_next_weapon()
	assert_eq(inventory.pending_slot_index, 1, "Pending slot should highlight slot 2 again.")
	assert_true(inventory.confirm_pending_slot(), "Confirm should equip pending slot.")
	assert_eq(inventory.current_slot_index, 1, "Confirm should switch active weapon to slot 2.")
	assert_eq(inventory.pending_slot_index, -1, "Confirm should clear pending slot.")


## Verifies unconfirmed pending preview auto-dismisses after timeout.
func test_preview_auto_dismisses_after_timeout() -> void:
	inventory.fast_weapon_switch = false
	inventory.register_weapon(mock_weapon_1)
	inventory.register_weapon(mock_weapon_2)
	inventory.select_slot(0)

	inventory.select_next_weapon()
	assert_eq(inventory.pending_slot_index, 1, "Preview should be active before timeout.")

	inventory._process(WeaponInventoryComponent.PENDING_PREVIEW_TIMEOUT + 0.1)
	assert_eq(inventory.pending_slot_index, -1, "Preview should auto-cancel after timeout.")
	assert_eq(inventory.current_slot_index, 0, "Active slot must remain unchanged on timeout.")


## Verifies modal overlays and flight modes block weapon scroll cycling.
func test_modal_guards_block_weapon_cycling() -> void:
	assert_false(inventory.is_weapon_cycling_blocked(), "Cycling should be allowed by default.")

	Events.noclip_toggled.emit(true)
	assert_true(inventory.is_weapon_cycling_blocked(), "Noclip must block weapon cycling.")
	Events.noclip_toggled.emit(false)

	Events.note_opened.emit("Test note")
	assert_true(inventory.is_weapon_cycling_blocked(), "Note reader must block weapon cycling.")
	Events.note_closed.emit()

	Events.console_toggled.emit(true)
	assert_true(inventory.is_weapon_cycling_blocked(), "Console must block weapon cycling.")
	Events.console_toggled.emit(false)

	var fake_freecam: Node3D = Node3D.new()
	fake_freecam.add_to_group(&"freecam")
	add_child_autofree(fake_freecam)
	assert_true(inventory.is_weapon_cycling_blocked(), "Freecam must block weapon cycling.")
	fake_freecam.remove_from_group(&"freecam")

	assert_false(inventory.is_weapon_cycling_blocked(), "Cycling should resume after modals close.")


## Verifies fast_weapon_switch setting persists via GlobalSettings and updates inventory live.
func test_fast_weapon_switch_persistence() -> void:
	var original: bool = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_FAST_WEAPON_SWITCH,
		SettingsSchema.DEFAULT_FAST_WEAPON_SWITCH
	)
	assert_true(
		SettingsSchema.DEFAULT_FAST_WEAPON_SWITCH, "Default fast_weapon_switch must be true."
	)

	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_FAST_WEAPON_SWITCH, false
	)
	assert_false(
		GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_FAST_WEAPON_SWITCH, true
		),
		"GlobalSettings should persist fast_weapon_switch=false."
	)
	assert_false(
		inventory.fast_weapon_switch, "Inventory should sync fast_weapon_switch live on change."
	)

	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_FAST_WEAPON_SWITCH, original
	)


## Verifies auto_weapon_switch setting defaults to true, persists, and syncs live to inventory.
func test_auto_weapon_switch_persistence() -> void:
	var original: bool = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_AUTO_WEAPON_SWITCH,
		SettingsSchema.DEFAULT_AUTO_WEAPON_SWITCH
	)
	assert_true(
		SettingsSchema.DEFAULT_AUTO_WEAPON_SWITCH, "Default auto_weapon_switch must be true."
	)
	assert_true(
		SettingsSchema.get_default(
			SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_AUTO_WEAPON_SWITCH
		),
		"SettingsSchema must register auto_weapon_switch with default true."
	)

	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_AUTO_WEAPON_SWITCH, false
	)
	assert_false(
		GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_AUTO_WEAPON_SWITCH, true
		),
		"GlobalSettings should persist auto_weapon_switch=false."
	)
	assert_false(
		inventory.auto_weapon_switch, "Inventory should sync auto_weapon_switch live on change."
	)

	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_AUTO_WEAPON_SWITCH, original
	)


## Verifies disabled auto_weapon_switch equips first weapon but stows subsequent pickups.
func test_auto_weapon_switch_disabled_stows_subsequent_pickups() -> void:
	inventory.auto_weapon_switch = false

	inventory.register_weapon(mock_weapon_1)
	assert_eq(
		inventory.current_slot_index,
		0,
		"First weapon on an empty inventory must still equip when auto_weapon_switch is false."
	)
	assert_true(mock_weapon_1.visible, "First equipped weapon must be visible.")

	mock_weapon_2.visible = true
	mock_weapon_2.set_process(true)
	mock_weapon_2.set_physics_process(true)
	watch_signals(Events)

	inventory.register_weapon(mock_weapon_2)
	assert_eq(inventory.slots[1], mock_weapon_2, "Second weapon should be registered in slot 1.")
	assert_eq(
		inventory.current_slot_index,
		0,
		"Active slot must remain unchanged when auto_weapon_switch is false."
	)
	assert_true(mock_weapon_1.visible, "Active weapon must stay visible.")
	assert_false(mock_weapon_2.visible, "Stowed pickup must be hidden.")
	assert_false(mock_weapon_2.is_processing(), "Stowed pickup must disable _process().")
	assert_false(
		mock_weapon_2.is_physics_processing(), "Stowed pickup must disable _physics_process()."
	)
	assert_signal_emitted(Events, "weapon_slots_updated")
	assert_signal_not_emitted(Events, "active_weapon_changed")


## Verifies full-inventory override of the active slot equips the replacement even when disabled.
func test_auto_weapon_switch_disabled_active_slot_override_equips() -> void:
	inventory.auto_weapon_switch = false
	inventory.register_weapon(mock_weapon_1)
	inventory.register_weapon(mock_weapon_2)

	for slot_num: int in [3, 4, 5]:
		var filler: MockWeapon = MockWeapon.new()
		filler.name = "MockFiller%d" % slot_num
		filler.weapon_tag = "filler_%d" % slot_num
		filler.default_slot = slot_num
		autofree(filler)
		inventory.register_weapon(filler)

	assert_eq(inventory.current_slot_index, 0, "Slot 0 should remain active while filling slots.")

	var replacement: MockWeapon = MockWeapon.new()
	replacement.name = "MockReplacement"
	replacement.weapon_tag = "replacement_weapon"
	replacement.default_slot = 1
	replacement.visible = false
	replacement.set_process(false)
	replacement.set_physics_process(false)
	autofree(replacement)

	inventory.register_weapon(replacement)
	assert_eq(inventory.slots[0], replacement, "Full inventory should override slot 0.")
	assert_eq(inventory.current_slot_index, 0, "Active slot index should stay 0.")
	assert_true(replacement.visible, "Replacement weapon in active slot must become visible.")
	assert_true(replacement.is_processing(), "Replacement weapon in active slot must process.")
	assert_true(
		replacement.is_physics_processing(),
		"Replacement weapon in active slot must physics-process."
	)


## Verifies weapon_next and weapon_prev actions exist with non-conflicting defaults.
func test_weapon_next_and_prev_default_actions() -> void:
	assert_true(InputMap.has_action(&"weapon_next"), "weapon_next action must be registered.")
	assert_true(InputMap.has_action(&"weapon_prev"), "weapon_prev action must be registered.")

	var next_has_wheel_down: bool = false
	var next_has_dpad_right: bool = false
	var prev_has_wheel_up: bool = false
	var prev_has_dpad_left: bool = false
	for ev: InputEvent in InputMap.action_get_events(&"weapon_next"):
		if (
			ev is InputEventMouseButton
			and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_WHEEL_DOWN
		):
			next_has_wheel_down = true
		elif (
			ev is InputEventJoypadButton
			and (ev as InputEventJoypadButton).button_index == JOY_BUTTON_DPAD_RIGHT
		):
			next_has_dpad_right = true
	for ev: InputEvent in InputMap.action_get_events(&"weapon_prev"):
		if (
			ev is InputEventMouseButton
			and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_WHEEL_UP
		):
			prev_has_wheel_up = true
		elif (
			ev is InputEventJoypadButton
			and (ev as InputEventJoypadButton).button_index == JOY_BUTTON_DPAD_LEFT
		):
			prev_has_dpad_left = true

	assert_true(next_has_wheel_down, "weapon_next should default to MOUSE_BUTTON_WHEEL_DOWN.")
	assert_true(next_has_dpad_right, "weapon_next should default to JOY_BUTTON_DPAD_RIGHT.")
	assert_true(prev_has_wheel_up, "weapon_prev should default to MOUSE_BUTTON_WHEEL_UP.")
	assert_true(prev_has_dpad_left, "weapon_prev should default to JOY_BUTTON_DPAD_LEFT.")


## Verifies terminal mode blocks weapon cycling and cancels any pending slot preview on entry.
func test_terminal_mode_blocks_cycling_and_cancels_pending_preview() -> void:
	inventory.fast_weapon_switch = false
	inventory.register_weapon(mock_weapon_1)
	inventory.register_weapon(mock_weapon_2)
	inventory.select_slot(0)
	inventory.select_next_weapon()
	assert_eq(inventory.pending_slot_index, 1, "Pending slot preview should be active.")
	assert_false(inventory.is_weapon_cycling_blocked(), "Cycling should start unblocked.")

	Events.terminal_mode_toggled.emit(true)
	assert_true(inventory.is_weapon_cycling_blocked(), "Terminal mode must block weapon cycling.")
	assert_eq(
		inventory.pending_slot_index,
		-1,
		"Entering terminal mode must cancel any pending weapon slot preview."
	)
	assert_eq(inventory.current_slot_index, 0, "Active weapon must remain unchanged on entry.")

	Events.terminal_mode_toggled.emit(false)
	assert_false(
		inventory.is_weapon_cycling_blocked(), "Exiting terminal mode must restore weapon cycling."
	)


## Verifies blocked weapon cycling drains slot hotkeys, next/prev, and last-weapon buffers.
func test_terminal_mode_drains_buffered_slot_and_cycling_actions() -> void:
	inventory.fast_weapon_switch = true
	inventory.register_weapon(mock_weapon_1)
	inventory.register_weapon(mock_weapon_2)
	inventory.select_slot(0)
	assert_eq(inventory.current_slot_index, 0, "Slot 0 should be active.")
	assert_eq(inventory.previous_slot_index, 1, "Previous slot should be 1.")

	Events.terminal_mode_toggled.emit(true)
	GestureInputManager._dispatch_action(WeaponInventoryComponent.SLOT_ACTIONS[1], "single_tap")
	GestureInputManager._dispatch_action(WeaponInventoryComponent.WEAPON_NEXT_ACTION, "single_tap")
	GestureInputManager._dispatch_action(WeaponInventoryComponent.WEAPON_PREV_ACTION, "single_tap")
	GestureInputManager._dispatch_action(WeaponInventoryComponent.LAST_WEAPON_ACTION, "single_tap")
	inventory._process(0.016)
	assert_eq(inventory.current_slot_index, 0, "Buffered actions must not swap during terminal.")

	Events.terminal_mode_toggled.emit(false)
	inventory._process(0.016)
	assert_eq(
		inventory.current_slot_index,
		0,
		"Drained slot and cycling actions must not swap weapons immediately after terminal exit."
	)


## Verifies _exit_tree disconnects Events.terminal_mode_toggled to avoid dangling listeners.
func test_exit_tree_disconnects_terminal_mode_signal() -> void:
	assert_true(
		Events.terminal_mode_toggled.is_connected(inventory._on_terminal_mode_toggled),
		"Inventory should connect to Events.terminal_mode_toggled when ready."
	)
	remove_child(inventory)
	assert_false(
		Events.terminal_mode_toggled.is_connected(inventory._on_terminal_mode_toggled),
		"Inventory must disconnect Events.terminal_mode_toggled in _exit_tree()."
	)


## Subclass counting `_process()` and `is_weapon_cycling_blocked()` calls for regression tests.
class InstrumentedInventory:
	extends WeaponInventoryComponent

	var process_calls: int = 0
	var block_check_calls: int = 0

	func _process(delta: float) -> void:
		process_calls += 1
		super._process(delta)

	func is_weapon_cycling_blocked() -> bool:
		block_check_calls += 1
		return super.is_weapon_cycling_blocked()


## Mock system menu node exposing pause, menu, and flight flags.
class MockSystemMenuNode:
	extends Node

	var is_paused: bool = false
	var is_menu_open: bool = false
	var flying: bool = false


## Mock player ancestor holding a `system_menu` property.
class MockPlayerAncestor:
	extends Node3D

	var system_menu: Node = null


## Verifies `_process()` is disabled after `_ready()` and only enabled while a preview is pending.
func test_idle_processing_disabled_and_toggled_for_preview_only() -> void:
	assert_false(
		inventory.is_processing(),
		"WeaponInventoryComponent must disable _process() after _ready() when idle."
	)

	inventory.fast_weapon_switch = false
	inventory.register_weapon(mock_weapon_1)
	inventory.register_weapon(mock_weapon_2)
	inventory.select_slot(0)
	assert_false(inventory.is_processing(), "Selecting a slot must keep _process() disabled.")

	inventory.select_next_weapon()
	assert_eq(inventory.pending_slot_index, 1, "Pending preview slot should be active.")
	assert_true(
		inventory.is_processing(), "Starting a pending preview must enable _process() for timeout."
	)

	assert_true(inventory.cancel_pending_slot(), "Cancel should clear active preview.")
	assert_false(inventory.is_processing(), "Cancelling preview must disable _process().")

	inventory.set_pending_slot(1)
	assert_true(inventory.is_processing(), "set_pending_slot() must enable _process().")
	assert_true(inventory.confirm_pending_slot(), "Confirm should equip pending slot.")
	assert_false(inventory.is_processing(), "Confirming preview must disable _process().")

	inventory.set_pending_slot(0)
	assert_true(inventory.is_processing(), "Preview must re-enable _process().")
	inventory.select_slot(0)
	assert_false(
		inventory.is_processing(), "Silent preview clear via select_slot() must disable _process()."
	)

	inventory.set_pending_slot(1)
	assert_true(inventory.is_processing(), "Preview must enable _process() before timeout.")
	inventory._process(WeaponInventoryComponent.PENDING_PREVIEW_TIMEOUT + 0.1)
	assert_false(inventory.is_processing(), "Preview timeout must disable _process().")


## Verifies idle frames run zero `_process()` and `is_weapon_cycling_blocked()` calls.
func test_idle_frames_skip_process_and_block_checks() -> void:
	var mock_player: MockPlayerAncestor = MockPlayerAncestor.new()
	mock_player.add_to_group(&"player")
	var components: Node = Node.new()
	mock_player.add_child(components)

	var instrumented: InstrumentedInventory = InstrumentedInventory.new()
	components.add_child(instrumented)
	add_child_autofree(mock_player)

	assert_false(
		instrumented.is_processing(), "Instrumented inventory must be idle after _ready()."
	)

	for _i: int in range(5):
		await get_tree().process_frame

	GestureInputManager.action_triggered.emit("jump", "single_tap")
	GestureInputManager.action_triggered.emit("interact", "single_tap")

	assert_eq(instrumented.process_calls, 0, "Idle frames must execute zero _process() callbacks.")
	assert_eq(
		instrumented.block_check_calls,
		0,
		"Idle frames and non-weapon actions must execute zero is_weapon_cycling_blocked() calls."
	)

	GestureInputManager.action_triggered.emit("weapon_next", "single_tap")
	assert_eq(
		instrumented.block_check_calls,
		1,
		"Weapon action must evaluate is_weapon_cycling_blocked() exactly once."
	)


## Verifies GestureInputManager triggers switch/preview weapons and consume buffered actions.
func test_gesture_action_triggered_switches_weapons_and_respects_modal_guards() -> void:
	inventory.fast_weapon_switch = true
	inventory.register_weapon(mock_weapon_1)
	inventory.register_weapon(mock_weapon_2)
	inventory.select_slot(0)

	GestureInputManager._dispatch_action(&"weapon_slot_2", "single_tap")
	assert_eq(inventory.current_slot_index, 1, "weapon_slot_2 gesture must equip slot 2.")
	assert_false(
		GestureInputManager._input_buffer.has(&"weapon_slot_2"),
		"Handled weapon_slot_2 action must be consumed from GestureInputManager buffer."
	)

	GestureInputManager._dispatch_action(&"last_weapon", "single_tap")
	assert_eq(inventory.current_slot_index, 0, "last_weapon gesture must swap back to slot 1.")
	assert_false(
		GestureInputManager._input_buffer.has(&"last_weapon"),
		"Handled last_weapon action must be consumed from GestureInputManager buffer."
	)

	GestureInputManager._dispatch_action(&"weapon_next", "single_tap")
	assert_eq(inventory.current_slot_index, 1, "weapon_next gesture must cycle to slot 2.")
	assert_false(
		GestureInputManager._input_buffer.has(&"weapon_next"),
		"Handled weapon_next action must be consumed from GestureInputManager buffer."
	)

	GestureInputManager._dispatch_action(&"weapon_prev", "single_tap")
	assert_eq(inventory.current_slot_index, 0, "weapon_prev gesture must cycle back to slot 1.")
	assert_false(
		GestureInputManager._input_buffer.has(&"weapon_prev"),
		"Handled weapon_prev action must be consumed from GestureInputManager buffer."
	)

	Events.note_opened.emit("Modal guard test")
	GestureInputManager._dispatch_action(&"weapon_slot_2", "single_tap")
	GestureInputManager._dispatch_action(&"weapon_next", "single_tap")
	assert_eq(
		inventory.current_slot_index,
		0,
		"Active modal guard must block weapon switching via gesture actions."
	)
	assert_false(
		GestureInputManager._input_buffer.has(&"weapon_slot_2"),
		"Blocked weapon_slot_2 action must still be consumed cleanly."
	)
	assert_false(
		GestureInputManager._input_buffer.has(&"weapon_next"),
		"Blocked weapon_next action must still be consumed cleanly."
	)
	Events.note_closed.emit()

	inventory.fast_weapon_switch = false
	GestureInputManager._dispatch_action(&"weapon_next", "single_tap")
	assert_eq(inventory.pending_slot_index, 1, "weapon_next with fast switch off must preview.")
	assert_true(inventory.is_processing(), "Preview started via gesture must enable _process().")
	inventory.cancel_pending_slot()
	assert_false(inventory.is_processing(), "Cancelling preview must disable _process().")


## Verifies cached player and system_menu references preserve modal blocking rules.
func test_cached_player_system_menu_blocks_weapon_cycling() -> void:
	var mock_menu: MockSystemMenuNode = MockSystemMenuNode.new()
	var mock_player: MockPlayerAncestor = MockPlayerAncestor.new()
	mock_player.add_to_group(&"player")
	mock_player.system_menu = mock_menu
	mock_player.add_child(mock_menu)

	var components: Node = Node.new()
	mock_player.add_child(components)
	var player_inventory: WeaponInventoryComponent = WeaponInventoryComponent.new()
	components.add_child(player_inventory)
	add_child_autofree(mock_player)

	assert_false(
		player_inventory.is_weapon_cycling_blocked(),
		"Cycling should be allowed when system_menu flags are all false."
	)

	mock_menu.is_paused = true
	assert_true(
		player_inventory.is_weapon_cycling_blocked(),
		"Cached system_menu.is_paused must block weapon cycling."
	)
	mock_menu.is_paused = false

	mock_menu.is_menu_open = true
	assert_true(
		player_inventory.is_weapon_cycling_blocked(),
		"Cached system_menu.is_menu_open must block weapon cycling."
	)
	mock_menu.is_menu_open = false

	mock_menu.flying = true
	assert_true(
		player_inventory.is_weapon_cycling_blocked(),
		"Cached system_menu.flying must block weapon cycling."
	)
	mock_menu.flying = false

	assert_false(
		player_inventory.is_weapon_cycling_blocked(),
		"Cycling should resume once system_menu flags clear."
	)
