## Unit tests for low-ammo colors, melee ammo hiding, low-health warning, and flashlight HUD cues.
class_name TestCombatHudCues
extends GutTest

const UI_SCENE: PackedScene = preload("res://ui/ui.tscn")


## Mock ranged weapon exposing ammo properties for inventory snapshot tests.
class MockRangedWeapon:
	extends Node3D

	## Weapon identifier tag.
	var weapon_tag: String = "revolver"

	## Preferred 1-based inventory slot.
	var default_slot: int = 2

	## Loaded magazine count.
	var current_ammo: int = 6

	## Reserve ammo pool.
	var reserve_ammo: int = 12

	## Magazine capacity.
	var ammo_capacity: int = 6

	## Mock shoot method required for inventory registration.
	func shoot(_cam: Camera3D) -> void:
		pass

	## Emits ammo change matching ranged weapon contract.
	func sync_ammo_ui() -> void:
		if is_instance_valid(Events):
			Events.weapon_ammo_changed.emit(current_ammo, reserve_ammo, ammo_capacity)


## Mock melee weapon without ammo properties (mirrors ShephardWrench).
class MockWrenchWeapon:
	extends Node3D

	## Weapon identifier tag.
	var weapon_tag: String = "shephard_wrench"

	## Preferred 1-based inventory slot.
	var default_slot: int = 1

	## Mock shoot method required for inventory registration.
	func shoot(_cam: Camera3D) -> void:
		pass

	## Mirrors ShephardWrench.sync_ammo_ui() no-op.
	func sync_ammo_ui() -> void:
		pass


## Helper creating an [AmmoHUD] with current and reserve labels attached.
func _create_ammo_hud() -> AmmoHUD:
	var hud: AmmoHUD = AmmoHUD.new()
	var margin: MarginContainer = MarginContainer.new()
	margin.name = "MarginContainer"
	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.name = "HBoxContainer"

	var current_label: Label = Label.new()
	current_label.name = "CurrentAmmoLabel"
	var reserve_label: Label = Label.new()
	reserve_label.name = "ReserveAmmoLabel"

	hbox.add_child(current_label)
	hbox.add_child(reserve_label)
	margin.add_child(hbox)
	hud.add_child(margin)
	add_child_autofree(hud)
	return hud


## Verifies ready, low, empty, zero-capacity, and infinite-ammo reserve tinting in [AmmoHUD].
func test_ammo_hud_readiness_colors_and_edge_cases() -> void:
	var hud: AmmoHUD = _create_ammo_hud()

	Events.weapon_ammo_changed.emit(6, 18, 6)
	assert_true(hud.visible, "AmmoHUD should show on ranged ammo update.")
	assert_eq(
		hud.current_label.get_theme_color("font_color"),
		WeaponSlotHUD.COLOR_AMMO_READY,
		"Full magazine should use COLOR_AMMO_READY.",
	)
	assert_false(
		hud.reserve_label.has_theme_color_override("font_color"),
		"Positive reserve ammo should remain untinted.",
	)

	# 2 / 6 = 0.333 < 0.35 -> low ammo warning tier.
	Events.weapon_ammo_changed.emit(2, 12, 6)
	assert_eq(
		hud.current_label.get_theme_color("font_color"),
		WeaponSlotHUD.COLOR_AMMO_LOW,
		"Magazine below 35% capacity should use COLOR_AMMO_LOW.",
	)

	# Empty magazine and empty reserve -> empty ammo warning tier.
	Events.weapon_ammo_changed.emit(0, 0, 6)
	assert_eq(
		hud.current_label.get_theme_color("font_color"),
		WeaponSlotHUD.COLOR_AMMO_EMPTY,
		"Empty magazine should use COLOR_AMMO_EMPTY.",
	)
	assert_eq(
		hud.reserve_label.get_theme_color("font_color"),
		WeaponSlotHUD.COLOR_AMMO_EMPTY,
		"Empty non-infinite reserve should use COLOR_AMMO_EMPTY.",
	)

	# Infinite ammo enabled -> reserve shows infinity and stays untinted even at 0 reserve.
	Events.infinite_ammo_toggled.emit(true)
	assert_eq(hud.reserve_label.text, "∞", "Infinite ammo should display infinity symbol.")
	assert_false(
		hud.reserve_label.has_theme_color_override("font_color"),
		"Infinite ammo reserve label must remain untinted.",
	)
	Events.infinite_ammo_toggled.emit(false)

	# Guard against capacity <= 0 without division by zero.
	Events.weapon_ammo_changed.emit(3, 5, 0)
	assert_eq(
		hud.current_label.get_theme_color("font_color"),
		WeaponSlotHUD.COLOR_AMMO_READY,
		"Non-empty ammo with zero capacity should safely default to COLOR_AMMO_READY.",
	)


## Verifies [AmmoHUD] hides on shephard_wrench equip and re-shows on ranged weapon equip.
func test_ammo_hud_hides_on_melee_weapon_equip() -> void:
	var hud: AmmoHUD = _create_ammo_hud()
	var inventory: WeaponInventoryComponent = WeaponInventoryComponent.new()
	add_child_autofree(inventory)

	var wrench: MockWrenchWeapon = MockWrenchWeapon.new()
	autofree(wrench)
	var revolver: MockRangedWeapon = MockRangedWeapon.new()
	autofree(revolver)

	inventory.register_weapon(wrench)
	inventory.register_weapon(revolver)

	inventory.select_slot(1)
	assert_true(hud.visible, "AmmoHUD should be visible when ranged revolver is active.")
	assert_eq(hud.current_label.text, "6")

	inventory.select_slot(0)
	assert_false(hud.visible, "AmmoHUD should hide when equipping melee shephard_wrench.")

	inventory.select_slot(1)
	assert_true(hud.visible, "AmmoHUD should re-appear when switching back to revolver.")


## Verifies persistent low-health pulse, reduce_motion steady tint, and reset on heal/death.
func test_player_status_hud_low_health_warning_and_reduce_motion() -> void:
	var ui_root: Node = UI_SCENE.instantiate()
	add_child_autofree(ui_root)
	var status_hud: PlayerStatusHUD = ui_root.get_node("PlayerStatusHUD") as PlayerStatusHUD
	assert_not_null(status_hud)

	Events.reduce_motion_toggled.emit(false)
	status_hud.update_health(200)
	assert_false(status_hud.is_low_health, "Healthy player should not trigger low-health warning.")
	assert_null(status_hud.low_health_tween, "Healthy player should have no low-health tween.")
	assert_eq(status_hud.hearts_container.modulate, Color.WHITE)

	# Drop to critical health threshold (<= 75) with motion enabled -> looping pulse tween.
	status_hud.update_health(75)
	assert_true(status_hud.is_low_health, "Health at 75 should activate low-health warning.")
	assert_not_null(status_hud.low_health_tween, "Low health should create a looping pulse tween.")
	assert_true(
		status_hud.low_health_tween.is_valid(), "Low-health pulse tween should be valid/active."
	)

	# Toggle reduce_motion on -> kills tween and applies steady red tint.
	Events.reduce_motion_toggled.emit(true)
	assert_null(
		status_hud.low_health_tween, "Enabling reduce_motion must kill the low-health pulse tween."
	)
	assert_eq(
		status_hud.hearts_container.modulate,
		PlayerStatusHUD.LOW_HEALTH_PULSE_COLOR,
		"reduce_motion low-health warning should apply steady red tint.",
	)

	# Heal above threshold -> clears warning and restores white modulate.
	status_hud.update_health(120)
	assert_false(status_hud.is_low_health, "Healing above 75 should clear low-health warning.")
	assert_null(status_hud.low_health_tween)
	assert_eq(status_hud.hearts_container.modulate, Color.WHITE)

	# Drop low again, then die (health == 0) -> resets to white and stops warning.
	status_hud.update_health(50)
	assert_true(status_hud.is_low_health)
	status_hud.update_health(0)
	assert_false(status_hud.is_low_health, "Death (0 health) should clear low-health warning.")
	assert_null(status_hud.low_health_tween)
	assert_eq(status_hud.hearts_container.modulate, Color.WHITE)

	# Reset global reduce_motion state for subsequent tests.
	Events.reduce_motion_toggled.emit(false)


## Verifies [FlashlightController] emits [signal Events.flashlight_toggled] and toggles HUD badge.
func test_flashlight_signal_and_hud_indicator_toggle() -> void:
	var ui_root: Node = UI_SCENE.instantiate()
	add_child_autofree(ui_root)
	var status_hud: PlayerStatusHUD = ui_root.get_node("PlayerStatusHUD") as PlayerStatusHUD
	assert_not_null(status_hud)
	assert_not_null(status_hud.flashlight_indicator, "Flashlight indicator should be constructed.")
	assert_false(status_hud.flashlight_indicator.visible, "Flashlight badge should start hidden.")
	assert_not_null(
		status_hud.flashlight_icon.texture,
		"Flashlight badge icon should resolve a valid texture.",
	)

	var slot: Control = status_hud.get_node_or_null("VBoxContainer/FlashlightSlot") as Control
	assert_not_null(slot, "FlashlightSlot wrapper should live inside VBoxContainer.")
	assert_true(slot.visible, "FlashlightSlot should stay visible to lock HUD layout height.")
	assert_eq(
		status_hud.flashlight_indicator.get_parent(),
		slot,
		"FlashlightIndicator should be parented inside FlashlightSlot.",
	)

	var icon_img: Image = status_hud.flashlight_icon.texture.get_image()
	assert_not_null(icon_img, "Flashlight icon texture should expose an Image.")
	var distinct_colors: Dictionary = {}
	for y: int in range(icon_img.get_height()):
		for x: int in range(icon_img.get_width()):
			distinct_colors[icon_img.get_pixel(x, y).to_html(true)] = true
	assert_gt(
		distinct_colors.size(),
		2,
		"Flashlight icon should render multiple distinct pixel colors instead of a solid square.",
	)

	await get_tree().process_frame
	var keycards_initial_y: float = status_hud.keycards_container.position.y

	var spot: SpotLight3D = SpotLight3D.new()
	add_child_autofree(spot)
	var ctrl: FlashlightController = FlashlightController.new()
	ctrl.flashlight = spot
	add_child_autofree(ctrl)

	var toggle_on: InputEventAction = InputEventAction.new()
	toggle_on.action = &"flashlight"
	toggle_on.pressed = true

	ctrl._unhandled_input(toggle_on)
	await get_tree().process_frame
	assert_true(spot.visible, "Flashlight spotlight should turn on.")
	assert_true(status_hud.is_flashlight_on, "PlayerStatusHUD should record flashlight active.")
	assert_true(
		status_hud.flashlight_indicator.visible,
		"Flashlight badge should become visible when flashlight turns on.",
	)
	assert_true(slot.visible, "FlashlightSlot should remain visible when flashlight turns on.")
	assert_eq(
		status_hud.keycards_container.position.y,
		keycards_initial_y,
		"KeycardsContainer.position.y must not shift when flashlight turns on.",
	)

	ctrl._unhandled_input(toggle_on)
	await get_tree().process_frame
	assert_false(spot.visible, "Flashlight spotlight should turn off.")
	assert_false(status_hud.is_flashlight_on, "PlayerStatusHUD should record flashlight inactive.")
	assert_false(
		status_hud.flashlight_indicator.visible,
		"Flashlight badge should hide when flashlight turns off.",
	)
	assert_true(slot.visible, "FlashlightSlot should remain visible when flashlight turns off.")
	assert_eq(
		status_hud.keycards_container.position.y,
		keycards_initial_y,
		"KeycardsContainer.position.y must not shift when flashlight turns off.",
	)

	# Turn on again and verify player death clears the flashlight badge.
	Events.flashlight_toggled.emit(true)
	assert_true(status_hud.flashlight_indicator.visible)
	Events.player_died.emit(0)
	assert_false(status_hud.is_flashlight_on, "Player death should clear flashlight HUD state.")
	assert_false(
		status_hud.flashlight_indicator.visible, "Player death should hide flashlight badge."
	)
