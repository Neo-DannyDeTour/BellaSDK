## Unit tests for [PickupHistoryHUD] signal handling, coalescing, eviction, and teardown.
class_name TestPickupHistoryHUD
extends GutTest

const UI_SCENE: PackedScene = preload("res://ui/ui.tscn")

## The [PickupHistoryHUD] instance under test.
var pickup_hud: PickupHistoryHUD = null


## Creates a fresh [PickupHistoryHUD] mounted in the scene tree before each test.
func before_each() -> void:
	pickup_hud = PickupHistoryHUD.new()
	pickup_hud.display_duration = 4.0
	pickup_hud.fade_duration = 0.2
	pickup_hud.slide_in_duration = 0.1
	add_child_autofree(pickup_hud)


## Verifies all pickup signals render formatted rows including shephard_wrench and signal_rocket.
func test_all_pickup_signals_render_rows() -> void:
	pickup_hud.reduce_motion = true

	Events.ammo_collected.emit(&"revolver", 12)
	Events.player_healed.emit(20)
	Events.player_max_health_increased.emit(25)
	Events.keycard_collected.emit("R")
	Events.inventory_item_given.emit("battery_pack", 2)

	assert_eq(pickup_hud.get_visible_row_count(), 5, "All 5 distinct pickups should render rows.")

	var ammo_entry: Dictionary = pickup_hud.get_entry_by_key("ammo:revolver")
	assert_false(ammo_entry.is_empty(), "Ammo row should exist.")
	assert_eq((ammo_entry["amount_label"] as Label).text, "+12", "Ammo row should show +12.")

	var heal_entry: Dictionary = pickup_hud.get_entry_by_key("health:health")
	assert_false(heal_entry.is_empty(), "Health row should exist.")
	assert_eq((heal_entry["amount_label"] as Label).text, "+20", "Health row should show +20.")

	var max_hp_entry: Dictionary = pickup_hud.get_entry_by_key("max_health:max_health")
	assert_false(max_hp_entry.is_empty(), "Max HP row should exist.")
	assert_eq((max_hp_entry["amount_label"] as Label).text, "+25", "Max HP row should show +25.")
	assert_eq(
		(max_hp_entry["name_label"] as Label).text,
		tr("PICKUP_MAX_HP"),
		"Max HP row should display localized Max HP label.",
	)

	var keycard_entry: Dictionary = pickup_hud.get_entry_by_key("keycard:R")
	assert_false(keycard_entry.is_empty(), "Keycard row should exist.")
	assert_true(
		"R" in (keycard_entry["name_label"] as Label).text,
		"Keycard row should include clearance identifier.",
	)

	var item_entry: Dictionary = pickup_hud.get_entry_by_key("item:battery_pack")
	assert_false(item_entry.is_empty(), "Inventory item row should exist.")
	assert_eq((item_entry["amount_label"] as Label).text, "+2", "Item row should show +2.")

	pickup_hud.clear_feed()
	Events.weapon_tag_displayed.emit("shephard_wrench")
	Events.weapon_tag_displayed.emit("signal_rocket")
	assert_eq(pickup_hud.get_visible_row_count(), 2, "Both weapons should render rows.")

	var wrench_entry: Dictionary = pickup_hud.get_entry_by_key("weapon:shephard_wrench")
	assert_eq(
		(wrench_entry["name_label"] as Label).text,
		"WRENCH",
		"shephard_wrench should resolve shared WeaponSlotHUD label.",
	)

	var rocket_entry: Dictionary = pickup_hud.get_entry_by_key("weapon:signal_rocket")
	assert_eq(
		(rocket_entry["name_label"] as Label).text,
		"FLARE",
		"signal_rocket should resolve shared WeaponSlotHUD label.",
	)
	var rocket_slot: Control = rocket_entry["slot"] as Control
	var rocket_icon: TextureRect = (
		rocket_slot.get_node("RowPanel/RowHBox/IconContainer/ItemIcon") as TextureRect
	)
	var rocket_badge: Label = (
		rocket_slot.get_node("RowPanel/RowHBox/IconContainer/FallbackBadge") as Label
	)
	assert_false(rocket_icon.visible, "signal_rocket has no icon texture and should hide icon.")
	assert_true(rocket_badge.visible, "signal_rocket should display fallback badge.")


## Verifies duplicate pickups coalesce into one row with summed amount and refreshed timer.
func test_duplicate_pickups_coalesce_and_refresh_timer() -> void:
	pickup_hud.reduce_motion = true

	Events.ammo_collected.emit(&"shotgun", 6)
	var entry: Dictionary = pickup_hud.get_entry_by_key("ammo:shotgun")
	var timer: Timer = entry["timer"] as Timer
	timer.start(0.5)

	Events.ammo_collected.emit(&"shotgun", 10)

	assert_eq(
		pickup_hud.get_visible_row_count(),
		1,
		"Duplicate ammo pickup must coalesce instead of spawning a second row.",
	)
	assert_eq(
		int(entry["amount"]),
		16,
		"Coalesced entry should store summed amount.",
	)
	assert_eq(
		(entry["amount_label"] as Label).text,
		"+16",
		"Coalesced ammo label should show combined +16.",
	)
	assert_almost_eq(
		timer.time_left,
		pickup_hud.display_duration,
		0.15,
		"Coalescing should refresh fade timer to full display_duration.",
	)


## Verifies stack enforces 5-row cap by evicting the oldest row when a 6th distinct pickup arrives.
func test_stack_evicts_oldest_row_at_cap() -> void:
	pickup_hud.reduce_motion = true

	Events.ammo_collected.emit(&"revolver", 6)
	Events.ammo_collected.emit(&"shotgun", 4)
	Events.player_healed.emit(15)
	Events.keycard_collected.emit("R")
	Events.weapon_tag_displayed.emit("shephard_wrench")
	assert_eq(pickup_hud.get_visible_row_count(), 5, "Stack should hold up to 5 rows.")

	Events.weapon_tag_displayed.emit("signal_rocket")

	assert_eq(pickup_hud.get_visible_row_count(), 5, "Stack must stay capped at 5 rows.")
	assert_true(
		pickup_hud.get_entry_by_key("ammo:revolver").is_empty(),
		"Oldest row (ammo:revolver) should be evicted when stack exceeds cap.",
	)
	assert_false(
		pickup_hud.get_entry_by_key("weapon:signal_rocket").is_empty(),
		"Newest row (weapon:signal_rocket) should be present.",
	)


## Verifies reduce_motion disables slide and fade tweens while still showing and removing rows.
func test_reduce_motion_disables_tweens_and_removes_on_timeout() -> void:
	Events.reduce_motion_toggled.emit(true)
	assert_true(pickup_hud.reduce_motion, "reduce_motion should update from Events signal.")

	Events.player_healed.emit(10)
	var entry: Dictionary = pickup_hud.get_entry_by_key("health:health")
	var slot: Control = entry["slot"] as Control
	var panel: PanelContainer = entry["panel"] as PanelContainer

	assert_null(entry["tween"], "reduce_motion must not create a slide-in tween.")
	assert_eq(slot.modulate.a, 1.0, "Row should appear at full opacity immediately.")
	assert_eq(panel.position.x, 0.0, "Row panel should have zero slide offset under reduce_motion.")

	pickup_hud._on_entry_timer_timeout("health:health")
	assert_eq(
		pickup_hud.get_visible_row_count(),
		0,
		"Row should be removed immediately on timeout under reduce_motion.",
	)


## Verifies mouse_filter is MOUSE_FILTER_IGNORE on PickupHistoryHUD and all generated descendants.
func test_mouse_filter_ignore_on_all_controls() -> void:
	pickup_hud.reduce_motion = true
	Events.ammo_collected.emit(&"revolver", 6)

	var stack: Array[Node] = [pickup_hud]
	while not stack.is_empty():
		var current: Node = stack.pop_back()
		if current is Control:
			assert_eq(
				(current as Control).mouse_filter,
				Control.MOUSE_FILTER_IGNORE,
				"Control '%s' must ignore mouse input." % current.name,
			)
		for child: Node in current.get_children():
			stack.append(child)


## Verifies UIController._toggle_ui_elements() hides and restores PickupHistoryHUD.
func test_ui_controller_toggles_pickup_history_visibility() -> void:
	var ui_root: UIController = UI_SCENE.instantiate() as UIController
	add_child_autofree(ui_root)

	assert_not_null(ui_root.pickup_history_hud, "ui.tscn must contain PickupHistoryHUD.")
	assert_true(
		ui_root.pickup_history_hud.is_visible_in_tree(),
		"PickupHistoryHUD should start visible.",
	)

	ui_root._toggle_ui_elements()
	assert_false(
		ui_root.pickup_history_hud.is_visible_in_tree(),
		"PickupHistoryHUD should hide when UIController toggles UI off.",
	)

	ui_root._toggle_ui_elements()
	assert_true(
		ui_root.pickup_history_hud.is_visible_in_tree(),
		"PickupHistoryHUD should restore when UIController toggles UI back on.",
	)


## Verifies HealthComponent.increase_max_health emits player_max_health_increased only for player.
func test_health_component_emits_player_max_health_increased() -> void:
	watch_signals(Events)

	var npc_health: HealthComponent = HealthComponent.new()
	npc_health.is_player_health = false
	add_child_autofree(npc_health)
	npc_health.increase_max_health(25)
	assert_signal_not_emitted(
		Events,
		"player_max_health_increased",
		"Non-player HealthComponent must not emit player_max_health_increased.",
	)

	var player_health: HealthComponent = HealthComponent.new()
	player_health.is_player_health = true
	add_child_autofree(player_health)
	player_health.increase_max_health(25)
	assert_signal_emitted_with_parameters(Events, "player_max_health_increased", [25])


## Verifies ShephardWrench.equip_to_player emits weapon_tag_displayed for shephard_wrench.
func test_shephard_wrench_equip_emits_weapon_tag_displayed() -> void:
	watch_signals(Events)

	var player: CharacterBody3D = CharacterBody3D.new()
	add_child_autofree(player)
	var holder: Node3D = Node3D.new()
	holder.name = "WeaponHolder"
	player.add_child(holder)
	var inv: WeaponInventoryComponent = WeaponInventoryComponent.new()
	inv.name = "WeaponInventoryComponent"
	player.add_child(inv)

	var wrench: ShephardWrench = ShephardWrench.new()
	add_child_autofree(wrench)
	wrench.equip_to_player(player)

	assert_signal_emitted_with_parameters(Events, "weapon_tag_displayed", ["shephard_wrench"])


## Verifies console _apply_give_ammo emits ammo_collected once without duplicate feed rows.
func test_console_give_ammo_emits_once() -> void:
	pickup_hud.reduce_motion = true
	watch_signals(Events)

	var player: CharacterBody3D = CharacterBody3D.new()
	player.add_to_group(&"player")
	add_child_autofree(player)
	var inv: WeaponInventoryComponent = WeaponInventoryComponent.new()
	inv.name = "WeaponInventoryComponent"
	player.add_child(inv)

	var host_layer: CanvasLayer = CanvasLayer.new()
	add_child_autofree(host_layer)
	var ctx: ConsoleContext = ConsoleContext.new(host_layer, {})
	var cheats: ConsoleCheatCommands = ConsoleCheatCommands.new(ctx)
	cheats.call(&"_apply_give_ammo", "revolver", 18)

	assert_signal_emit_count(
		Events,
		"ammo_collected",
		1,
		"_apply_give_ammo must not duplicate ammo_collected emitted by add_ammo().",
	)
	var entry: Dictionary = pickup_hud.get_entry_by_key("ammo:revolver")
	assert_eq(int(entry["amount"]), 18, "Feed row should show single +18 grant, not doubled +36.")


## Verifies _exit_tree cleanly disconnects all Events and GlobalSettings listeners.
func test_exit_tree_disconnects_all_signals() -> void:
	var temp_hud: PickupHistoryHUD = PickupHistoryHUD.new()
	add_child(temp_hud)

	assert_true(Events.ammo_collected.is_connected(temp_hud._on_ammo_collected))
	assert_true(Events.inventory_item_given.is_connected(temp_hud._on_inventory_item_given))
	assert_true(Events.player_healed.is_connected(temp_hud._on_player_healed))
	assert_true(
		Events.player_max_health_increased.is_connected(temp_hud._on_player_max_health_increased)
	)
	assert_true(Events.keycard_collected.is_connected(temp_hud._on_keycard_collected))
	assert_true(Events.weapon_tag_displayed.is_connected(temp_hud._on_weapon_tag_displayed))
	assert_true(Events.reduce_motion_toggled.is_connected(temp_hud._on_reduce_motion_toggled))
	assert_true(GlobalSettings.setting_changed.is_connected(temp_hud._on_setting_changed))

	remove_child(temp_hud)

	assert_false(Events.ammo_collected.is_connected(temp_hud._on_ammo_collected))
	assert_false(Events.inventory_item_given.is_connected(temp_hud._on_inventory_item_given))
	assert_false(Events.player_healed.is_connected(temp_hud._on_player_healed))
	assert_false(
		Events.player_max_health_increased.is_connected(temp_hud._on_player_max_health_increased)
	)
	assert_false(Events.keycard_collected.is_connected(temp_hud._on_keycard_collected))
	assert_false(Events.weapon_tag_displayed.is_connected(temp_hud._on_weapon_tag_displayed))
	assert_false(Events.reduce_motion_toggled.is_connected(temp_hud._on_reduce_motion_toggled))
	assert_false(GlobalSettings.setting_changed.is_connected(temp_hud._on_setting_changed))

	temp_hud.free()
