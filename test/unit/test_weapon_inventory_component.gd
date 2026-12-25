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


## Verifies weapon_next and weapon_prev actions exist with non-conflicting defaults.
func test_weapon_next_and_prev_default_actions() -> void:
	assert_true(InputMap.has_action(&"weapon_next"), "weapon_next action must be registered.")
	assert_true(InputMap.has_action(&"weapon_prev"), "weapon_prev action must be registered.")

	var next_has_wheel_down: bool = false
	var prev_has_wheel_up: bool = false
	for ev: InputEvent in InputMap.action_get_events(&"weapon_next"):
		if (
			ev is InputEventMouseButton
			and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_WHEEL_DOWN
		):
			next_has_wheel_down = true
	for ev: InputEvent in InputMap.action_get_events(&"weapon_prev"):
		if (
			ev is InputEventMouseButton
			and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_WHEEL_UP
		):
			prev_has_wheel_up = true

	assert_true(next_has_wheel_down, "weapon_next should default to MOUSE_BUTTON_WHEEL_DOWN.")
	assert_true(prev_has_wheel_up, "weapon_prev should default to MOUSE_BUTTON_WHEEL_UP.")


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
