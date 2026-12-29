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


## Helper asserting mouse_filter == MOUSE_FILTER_IGNORE recursively for all Control nodes.
func _assert_control_tree_ignores_mouse(node: Node) -> void:
	if node is Control:
		var ctrl: Control = node as Control
		assert_eq(
			ctrl.mouse_filter,
			Control.MOUSE_FILTER_IGNORE,
			"Control %s must ignore mouse clicks." % ctrl.name,
		)
	for child: Node in node.get_children():
		_assert_control_tree_ignores_mouse(child)


## Verifies scene AmmoHUD ignores mouse clicks and provides dark panel and outline contrast.
func test_ammo_hud_scene_mouse_filter_and_contrast_styling() -> void:
	var ui_root: Node = UI_SCENE.instantiate()
	add_child_autofree(ui_root)

	var ammo_hud: AmmoHUD = ui_root.get_node_or_null("AmmoHUD") as AmmoHUD
	assert_not_null(ammo_hud, "UI scene should contain AmmoHUD.")
	assert_not_null(ammo_hud.current_label, "AmmoHUD should resolve CurrentAmmoLabel.")
	assert_not_null(ammo_hud.reserve_label, "AmmoHUD should resolve ReserveAmmoLabel.")
	_assert_control_tree_ignores_mouse(ammo_hud)

	var panel: PanelContainer = ammo_hud.get_node_or_null("PanelContainer") as PanelContainer
	assert_not_null(panel, "AmmoHUD should wrap its labels inside a PanelContainer.")
	var panel_style: StyleBoxFlat = panel.get_theme_stylebox("panel") as StyleBoxFlat
	assert_not_null(panel_style, "AmmoHUD PanelContainer should use a StyleBoxFlat backdrop.")
	assert_lt(
		panel_style.bg_color.get_luminance(),
		0.2,
		"AmmoHUD backdrop should be dark for bright-scene legibility.",
	)
	assert_gt(
		panel_style.bg_color.a,
		0.5,
		"AmmoHUD backdrop should be sufficiently opaque for contrast.",
	)

	var divider_label: Label = panel.get_node_or_null("HBoxContainer/DividerLabel") as Label
	assert_not_null(divider_label, "AmmoHUD should contain DividerLabel.")
	for label: Label in [ammo_hud.current_label, divider_label, ammo_hud.reserve_label]:
		assert_gt(
			label.get_theme_constant("outline_size"),
			0,
			"AmmoHUD label %s should configure a text outline." % label.name,
		)


## Verifies AmmoHUD panel fits multi-digit and infinity counts without clipping or overflow.
func test_ammo_hud_scene_bounds_fit_multi_digit_and_infinity() -> void:
	var ui_root: Node = UI_SCENE.instantiate()
	add_child_autofree(ui_root)

	var ammo_hud: AmmoHUD = ui_root.get_node_or_null("AmmoHUD") as AmmoHUD
	var panel: PanelContainer = ammo_hud.get_node_or_null("PanelContainer") as PanelContainer
	var hbox: HBoxContainer = panel.get_node_or_null("HBoxContainer") as HBoxContainer
	assert_not_null(panel)
	assert_not_null(hbox)

	Events.weapon_ammo_changed.emit(999, 999, 999)
	await get_tree().process_frame

	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	var panel_rect: Rect2 = panel.get_global_rect()
	var hbox_min_size: Vector2 = hbox.get_combined_minimum_size()
	assert_gte(
		panel_rect.size.x,
		hbox_min_size.x,
		"AmmoHUD panel width should fit multi-digit ammo labels without clipping.",
	)
	assert_gte(
		panel_rect.size.y,
		hbox_min_size.y,
		"AmmoHUD panel height should fit 48pt ammo labels without clipping.",
	)
	assert_true(
		panel_rect.encloses(ammo_hud.current_label.get_global_rect()),
		"PanelContainer should enclose CurrentAmmoLabel.",
	)
	assert_true(
		panel_rect.encloses(ammo_hud.reserve_label.get_global_rect()),
		"PanelContainer should enclose ReserveAmmoLabel.",
	)
	assert_lte(
		panel_rect.end.x,
		viewport_size.x,
		"AmmoHUD panel should remain within right viewport edge.",
	)
	assert_lte(
		panel_rect.end.y,
		viewport_size.y,
		"AmmoHUD panel should remain within bottom viewport edge.",
	)

	Events.infinite_ammo_toggled.emit(true)
	await get_tree().process_frame

	var inf_panel_rect: Rect2 = panel.get_global_rect()
	assert_eq(ammo_hud.reserve_label.text, "∞")
	assert_false(
		ammo_hud.reserve_label.has_theme_color_override("font_color"),
		"Infinite reserve label in scene AmmoHUD must remain untinted.",
	)
	assert_true(
		inf_panel_rect.encloses(ammo_hud.reserve_label.get_global_rect()),
		"PanelContainer should enclose infinity ReserveAmmoLabel.",
	)
	Events.infinite_ammo_toggled.emit(false)


## Verifies UIController Hide UI suppresses AmmoHUD during events and respects melee on unhide.
func test_ammo_hud_respects_hide_ui_and_melee_unhide() -> void:
	var ui_root: Node = UI_SCENE.instantiate()
	add_child_autofree(ui_root)

	var ui_ctrl: UIController = ui_root as UIController
	assert_not_null(ui_ctrl)
	assert_not_null(ui_ctrl.ammo_hud, "UIController should wire AmmoHUD reference.")

	var inventory: WeaponInventoryComponent = WeaponInventoryComponent.new()
	add_child_autofree(inventory)

	var wrench: MockWrenchWeapon = MockWrenchWeapon.new()
	autofree(wrench)
	var revolver: MockRangedWeapon = MockRangedWeapon.new()
	autofree(revolver)

	inventory.register_weapon(wrench)
	inventory.register_weapon(revolver)

	inventory.select_slot(1)
	assert_true(ui_ctrl.ammo_hud.visible, "AmmoHUD should be visible for equipped ranged weapon.")

	# Hide UI: AmmoHUD must hide and stay hidden while firing/switching ranged weapons.
	Events.ui_visibility_toggle_requested.emit()
	assert_true(ui_ctrl.is_ui_hidden)
	assert_false(ui_ctrl.ammo_hud.visible, "AmmoHUD should hide when Hide UI is toggled on.")

	Events.weapon_ammo_changed.emit(3, 9, 6)
	Events.active_weapon_changed.emit("revolver")
	assert_false(
		ui_ctrl.ammo_hud.visible,
		"AmmoHUD must remain hidden during ammo and weapon events while Hide UI is active.",
	)
	assert_eq(ui_ctrl.ammo_hud.current_label.text, "3")
	assert_eq(ui_ctrl.ammo_hud.reserve_label.text, "9")

	# Unhide UI while holding ranged weapon -> re-appears with updated counts.
	Events.ui_visibility_toggle_requested.emit()
	assert_false(ui_ctrl.is_ui_hidden)
	assert_true(
		ui_ctrl.ammo_hud.visible,
		"AmmoHUD should restore visibility when unhiding UI with ranged weapon equipped.",
	)

	# Hide UI, switch to melee, then unhide UI -> must remain hidden for melee weapon.
	Events.ui_visibility_toggle_requested.emit()
	inventory.select_slot(0)
	Events.ui_visibility_toggle_requested.emit()
	assert_false(ui_ctrl.is_ui_hidden)
	assert_false(
		ui_ctrl.ammo_hud.visible,
		"AmmoHUD must stay hidden when unhiding UI while holding a melee weapon.",
	)

	# Switching back to ranged weapon restores AmmoHUD normally.
	inventory.select_slot(1)
	assert_true(
		ui_ctrl.ammo_hud.visible,
		"AmmoHUD should re-appear when switching from melee to ranged weapon.",
	)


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
		"Flashlight badge icon should resolve via AssetResolver fallback.",
	)

	var spot: SpotLight3D = SpotLight3D.new()
	add_child_autofree(spot)
	var ctrl: FlashlightController = FlashlightController.new()
	ctrl.flashlight = spot
	add_child_autofree(ctrl)

	var toggle_on: InputEventAction = InputEventAction.new()
	toggle_on.action = &"flashlight"
	toggle_on.pressed = true

	ctrl._unhandled_input(toggle_on)
	assert_true(spot.visible, "Flashlight spotlight should turn on.")
	assert_true(status_hud.is_flashlight_on, "PlayerStatusHUD should record flashlight active.")
	assert_true(
		status_hud.flashlight_indicator.visible,
		"Flashlight badge should become visible when flashlight turns on.",
	)

	ctrl._unhandled_input(toggle_on)
	assert_false(spot.visible, "Flashlight spotlight should turn off.")
	assert_false(status_hud.is_flashlight_on, "PlayerStatusHUD should record flashlight inactive.")
	assert_false(
		status_hud.flashlight_indicator.visible,
		"Flashlight badge should hide when flashlight turns off.",
	)

	# Turn on again and verify player death clears the flashlight badge.
	Events.flashlight_toggled.emit(true)
	assert_true(status_hud.flashlight_indicator.visible)
	Events.player_died.emit(0)
	assert_false(status_hud.is_flashlight_on, "Player death should clear flashlight HUD state.")
	assert_false(
		status_hud.flashlight_indicator.visible, "Player death should hide flashlight badge."
	)
