## Unit tests for GameplayHUDRoot visibility unification and TagNotification retirement.
class_name TestHudVisibilityAndWeaponBar
extends GutTest

## Preloaded UI scene under test.
const UI_SCENE: PackedScene = preload("res://ui/ui.tscn")


## Helper constructing a 5-weapon slot snapshot for [WeaponSlotHUD] and [AmmoHUD].
func _build_five_weapon_snapshot() -> Array[Dictionary]:
	return [
		{
			"slot_index": 0,
			"occupied": true,
			"weapon_id": "shephard_wrench",
			"uses_ammo": false,
			"current_ammo": 0,
			"reserve_ammo": 0,
			"capacity": 0,
		},
		{
			"slot_index": 1,
			"occupied": true,
			"weapon_id": "revolver",
			"uses_ammo": true,
			"current_ammo": 6,
			"reserve_ammo": 24,
			"capacity": 6,
		},
		{
			"slot_index": 2,
			"occupied": true,
			"weapon_id": "shotgun",
			"uses_ammo": true,
			"current_ammo": 2,
			"reserve_ammo": 12,
			"capacity": 2,
		},
		{
			"slot_index": 3,
			"occupied": true,
			"weapon_id": "signal_rocket",
			"uses_ammo": true,
			"current_ammo": 1,
			"reserve_ammo": 4,
			"capacity": 1,
		},
		{
			"slot_index": 4,
			"occupied": true,
			"weapon_id": "smoke_grenade",
			"uses_ammo": true,
			"current_ammo": 1,
			"reserve_ammo": 3,
			"capacity": 1,
		},
	]


## Verifies ui.tscn removes TagNotification and groups gameplay HUD under GameplayHUDRoot.
func test_ui_scene_retires_tag_notification_and_groups_gameplay_hud() -> void:
	var ui_ctrl: UIController = UI_SCENE.instantiate() as UIController
	assert_not_null(ui_ctrl, "ui.tscn must instantiate as UIController.")
	add_child_autofree(ui_ctrl)

	assert_null(
		ui_ctrl.find_child("TagNotification", true, false),
		"Legacy TagNotification must be removed from ui.tscn.",
	)
	assert_not_null(ui_ctrl.gameplay_hud_root, "GameplayHUDRoot must exist in ui.tscn.")
	assert_eq(
		ui_ctrl.gameplay_hud_root.mouse_filter,
		Control.MOUSE_FILTER_IGNORE,
		"GameplayHUDRoot must ignore mouse input.",
	)

	var gameplay_nodes: Array[Node] = [
		ui_ctrl.screen_effects,
		ui_ctrl.damage_indicator_hud,
		ui_ctrl.crosshair_hud,
		ui_ctrl.weapon_slot_hud,
		ui_ctrl.player_status_hud,
		ui_ctrl.pickup_history_hud,
		ui_ctrl.ammo_hud,
	]
	for node: Node in gameplay_nodes:
		assert_not_null(node, "Gameplay HUD overlay reference must resolve cleanly.")
		assert_eq(
			node.get_parent(),
			ui_ctrl.gameplay_hud_root,
			"%s must be parented under GameplayHUDRoot." % node.name,
		)

	var non_gameplay_names: Array[String] = [
		"NotificationHUD",
		"DebugOverlay",
		"MetricsPanel",
		"DiagnosticsPanel",
		"FrameGraph",
		"ChapterTitleContainer",
	]
	for node_name: String in non_gameplay_names:
		var overlay: Node = ui_ctrl.get_node_or_null(node_name)
		assert_not_null(overlay, "%s must remain a direct child of UIController." % node_name)
		assert_eq(
			overlay.get_parent(),
			ui_ctrl,
			"%s must stay outside GameplayHUDRoot." % node_name,
		)


## Verifies Hide UI hides all gameplay HUD layers while keeping non-gameplay overlays visible.
func test_hide_ui_hides_all_gameplay_hud_and_keeps_non_gameplay_visible() -> void:
	var ui_ctrl: UIController = UI_SCENE.instantiate() as UIController
	add_child_autofree(ui_ctrl)

	var snapshot: Array[Dictionary] = _build_five_weapon_snapshot()
	Events.weapon_slots_updated.emit(snapshot, 1, -1, false)
	Events.active_weapon_changed.emit("revolver")
	Events.weapon_ammo_changed.emit(6, 24, 6)

	assert_true(
		ui_ctrl.ammo_hud.is_visible_in_tree(),
		"AmmoHUD should be visible in tree for ranged revolver before Hide UI.",
	)

	Events.ui_visibility_toggle_requested.emit()
	assert_true(ui_ctrl.is_ui_hidden, "UIController.is_ui_hidden should be true.")
	assert_false(ui_ctrl.gameplay_hud_root.visible, "GameplayHUDRoot should be hidden.")
	assert_false(ui_ctrl.screen_effects.is_visible_in_tree())
	assert_false(ui_ctrl.damage_indicator_hud.is_visible_in_tree())
	assert_false(ui_ctrl.crosshair_hud.is_visible_in_tree())
	assert_false(ui_ctrl.weapon_slot_hud.is_visible_in_tree())
	assert_false(ui_ctrl.player_status_hud.is_visible_in_tree())
	assert_false(ui_ctrl.pickup_history_hud.is_visible_in_tree())
	assert_false(ui_ctrl.ammo_hud.is_visible_in_tree())
	assert_true(
		ui_ctrl.notification_hud.is_visible_in_tree(),
		"NotificationHUD must stay visible in tree while Hide UI is active.",
	)

	Events.ui_visibility_toggle_requested.emit()
	assert_false(ui_ctrl.is_ui_hidden, "UIController.is_ui_hidden should restore to false.")
	assert_true(ui_ctrl.gameplay_hud_root.visible)
	assert_true(ui_ctrl.ammo_hud.is_visible_in_tree())
	assert_true(ui_ctrl.crosshair_hud.is_visible_in_tree())
	assert_true(ui_ctrl.weapon_slot_hud.is_visible_in_tree())


## Verifies AmmoHUD stays hidden in tree during firing and swaps while Hide UI is active.
func test_hide_ui_keeps_ammo_hud_hidden_during_fire_and_weapon_swaps() -> void:
	var ui_ctrl: UIController = UI_SCENE.instantiate() as UIController
	add_child_autofree(ui_ctrl)

	var snapshot: Array[Dictionary] = _build_five_weapon_snapshot()
	Events.weapon_slots_updated.emit(snapshot, 1, -1, false)
	Events.active_weapon_changed.emit("revolver")
	Events.weapon_ammo_changed.emit(6, 24, 6)
	assert_true(ui_ctrl.ammo_hud.is_visible_in_tree())

	# Activate Hide UI.
	Events.ui_visibility_toggle_requested.emit()
	assert_true(ui_ctrl.is_ui_hidden)
	assert_false(ui_ctrl.ammo_hud.is_visible_in_tree())

	# Firing ranged weapon while hidden must not leak AmmoHUD back onto screen.
	Events.weapon_ammo_changed.emit(5, 24, 6)
	assert_false(
		ui_ctrl.ammo_hud.is_visible_in_tree(),
		"AmmoHUD must remain hidden in tree after weapon_ammo_changed while Hide UI is active.",
	)

	# Swapping to melee then back to ranged while hidden must keep AmmoHUD hidden in tree.
	Events.active_weapon_changed.emit("shephard_wrench")
	assert_false(ui_ctrl.ammo_hud.is_visible_in_tree())
	Events.active_weapon_changed.emit("shotgun")
	Events.weapon_ammo_changed.emit(1, 12, 2)
	assert_false(
		ui_ctrl.ammo_hud.is_visible_in_tree(),
		"AmmoHUD must remain hidden in tree after ranged swap while Hide UI is active.",
	)

	# Turning Hide UI off with ranged weapon active restores AmmoHUD.
	Events.ui_visibility_toggle_requested.emit()
	assert_false(ui_ctrl.is_ui_hidden)
	assert_true(
		ui_ctrl.ammo_hud.is_visible_in_tree(),
		"AmmoHUD should restore when Hide UI turns off with ranged weapon active.",
	)

	# Hide UI again, swap to melee shephard_wrench, then turn Hide UI off -> AmmoHUD stays hidden.
	Events.ui_visibility_toggle_requested.emit()
	assert_true(ui_ctrl.is_ui_hidden)
	Events.active_weapon_changed.emit("shephard_wrench")
	Events.ui_visibility_toggle_requested.emit()
	assert_false(ui_ctrl.is_ui_hidden)
	assert_false(
		ui_ctrl.ammo_hud.is_visible_in_tree(),
		"AmmoHUD must stay hidden when Hide UI turns off with shephard_wrench active.",
	)


## Verifies all 5 weapons work with WeaponSlotHUD and PickupHistoryHUD without TagNotification.
func test_all_five_weapons_feed_weapon_bar_and_pickup_history() -> void:
	var ui_ctrl: UIController = UI_SCENE.instantiate() as UIController
	add_child_autofree(ui_ctrl)

	var snapshot: Array[Dictionary] = _build_five_weapon_snapshot()
	var weapon_ids: Array[String] = [
		"shephard_wrench",
		"revolver",
		"shotgun",
		"signal_rocket",
		"smoke_grenade",
	]
	for idx: int in range(weapon_ids.size()):
		var weapon_id: String = weapon_ids[idx]
		Events.weapon_tag_displayed.emit(weapon_id)
		Events.weapon_slots_updated.emit(snapshot, idx, -1, true)
		Events.active_weapon_changed.emit(weapon_id)

	assert_null(
		ui_ctrl.find_child("TagNotification", true, false),
		"No TagNotification node should exist during weapon pickups or swaps.",
	)
	assert_true(
		ui_ctrl.pickup_history_hud.get_visible_row_count() > 0,
		"PickupHistoryHUD must continue logging weapon pickup rows via weapon_tag_displayed.",
	)
	assert_true(
		ui_ctrl.weapon_slot_hud.is_visible_in_tree(),
		"WeaponSlotHUD must remain active as the sole top-center weapon switcher.",
	)
