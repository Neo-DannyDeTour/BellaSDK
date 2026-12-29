## Unit test suite for validating [PlayerInteractionComponent] logic.
class_name TestPlayerInteractionComponent
extends GutTest

## The component being tested.
var component: PlayerInteractionComponent

## A mock player character body to pass into the component.
var player: CharacterBody3D

## A mock camera for the throw direction.
var camera: Camera3D

## A mock rigid body item.
var item: MockItem


## Custom class overriding drop and throw to track invocations.
class MockItem:
	extends PickableObject
	## Whether drop was called.
	var drop_called: bool = false

	## Whether throw was called.
	var throw_called: bool = false

	## Records the drop action.
	func drop() -> void:
		drop_called = true

	## Records the throw action with forward impulse vector.
	func throw(_force: Vector3) -> void:
		throw_called = true


## Sets up test environment with mock component, player, camera, and item.
func before_each() -> void:
	print("TestPlayerInteractionComponent: before_each() - Setup.")
	component = PlayerInteractionComponent.new()
	player = CharacterBody3D.new()
	camera = Camera3D.new()
	item = MockItem.new()

	component.camera = camera

	add_child_autofree(component)
	add_child_autofree(player)
	add_child_autofree(camera)
	add_child_autofree(item)


## Verifies that initialize successfully caches the player node.
func test_initialize() -> void:
	print("TestPlayerInteractionComponent: test_initialize().")
	component.initialize(player)
	assert_eq(component.player, player, "Player reference should be cached.")


## Verifies that throw_held_item clears hands and invokes item throw.
func test_throw_held_item() -> void:
	print("TestPlayerInteractionComponent: test_throw_held_item().")
	component.initialize(player)
	component.held_item = item

	component.throw_held_item()

	assert_null(component.held_item, "Held item should be cleared after throw.")
	assert_true(item.throw_called, "Item throw method should be invoked.")


## Verifies that drop_held_item clears hands and invokes item drop.
func test_drop_held_item() -> void:
	print("TestPlayerInteractionComponent: test_drop_held_item().")
	component.initialize(player)
	component.held_item = item

	component.drop_held_item()

	assert_null(component.held_item, "Held item should be cleared after drop.")
	assert_true(item.drop_called, "Item drop method should be invoked.")


## Verifies that force_clear_hands nullifies the held item reference.
func test_force_clear_hands() -> void:
	print("TestPlayerInteractionComponent: test_force_clear_hands().")
	component.held_item = item
	component.force_clear_hands()

	assert_null(component.held_item, "Hands should be cleared.")


## Verifies that heavy lifting states are accurately tracked.
func test_set_heavy_lifting() -> void:
	print("TestPlayerInteractionComponent: test_set_heavy_lifting().")
	component.initialize(player)

	component.is_heavy_lifting = true
	assert_true(component.is_heavy_lifting, "State should be updated to true.")
	assert_true(
		component.is_heavy_carrying,
		"Heavy carrying should update to true through update_heavy_carry_state()."
	)

	component.is_heavy_lifting = false
	assert_false(component.is_heavy_lifting, "State should be updated to false.")
	assert_false(
		component.is_heavy_carrying,
		"Heavy carrying should update to false through update_heavy_carry_state()."
	)


## Mock weapon tracking primary and secondary fire invocations.
class MockFiringWeapon:
	extends Node3D

	## Weapon identifier tag.
	var weapon_tag: String = "revolver"

	## Preferred slot index.
	var default_slot: int = 1

	## Tracks whether primary fire was invoked.
	var shoot_called: bool = false

	## Tracks whether secondary fire was invoked.
	var secondary_fire_called: bool = false

	## Tracks whether reload was invoked.
	var reload_called: bool = false

	## Tracks whether inspect was invoked.
	var inspect_called: bool = false

	## Records primary fire call.
	func shoot(_cam: Camera3D) -> void:
		shoot_called = true

	## Records secondary fire call.
	func secondary_fire(_cam: Camera3D) -> void:
		secondary_fire_called = true

	## Records reload call.
	func reload() -> void:
		reload_called = true

	## Records inspect call.
	func inspect() -> bool:
		inspect_called = true
		return true


## Mock scanner recording shoot and interact routing calls in terminal mode.
class MockTerminalScanner:
	extends InteractionScanner

	## Number of times handle_shoot_input was invoked.
	var shoot_input_count: int = 0

	## Number of times handle_interact_input was invoked.
	var interact_input_count: int = 0

	## Avoids scene raycasts during unit tests.
	func process_interaction(_delta: float) -> void:
		pass

	## Records terminal shoot routing.
	func handle_shoot_input() -> void:
		shoot_input_count += 1

	## Records terminal interact routing.
	func handle_interact_input() -> void:
		interact_input_count += 1


## Spy weapon inventory tracking quick grenade throw invocations.
class SpyWeaponInventory:
	extends WeaponInventoryComponent

	## Tracks whether quick_throw_grenade was invoked.
	var quick_throw_called: bool = false

	## Records quick grenade throw call without requiring scene ThrowableWeapon assets.
	func quick_throw_grenade() -> bool:
		quick_throw_called = true
		return true


## Spy interaction component tracking whether _try_pick_up is reached.
class SpyPickupInteractionComponent:
	extends PlayerInteractionComponent

	## Tracks whether _try_pick_up was invoked.
	var try_pick_up_called: bool = false

	## Simulates a grabbable physics prop always within interact_cast reach.
	func _try_pick_up() -> bool:
		try_pick_up_called = true
		return true


## Verifies primary fire confirms a pending weapon preview without firing a round.
func test_primary_fire_confirms_pending_slot_without_shooting() -> void:
	var inv: WeaponInventoryComponent = WeaponInventoryComponent.new()
	add_child_autofree(inv)
	component.weapon_inventory = inv
	component.initialize(player)

	var w1: MockFiringWeapon = MockFiringWeapon.new()
	w1.weapon_tag = "shephard_wrench"
	w1.default_slot = 1
	autofree(w1)

	var w2: MockFiringWeapon = MockFiringWeapon.new()
	w2.weapon_tag = "shotgun"
	w2.default_slot = 2
	autofree(w2)

	inv.fast_weapon_switch = false
	inv.register_weapon(w1)
	inv.register_weapon(w2)
	inv.select_slot(0)
	inv.select_next_weapon()
	assert_eq(inv.pending_slot_index, 1, "Slot 2 should be pending preview.")

	GestureInputManager._dispatch_action(&"shoot", "single_tap")
	component.process_interaction(0.016)

	assert_eq(inv.current_slot_index, 1, "Primary fire should confirm and equip slot 2.")
	assert_eq(inv.pending_slot_index, -1, "Pending slot should be cleared after confirm.")
	assert_false(w1.shoot_called, "Outgoing weapon must not fire on confirm.")
	assert_false(w2.shoot_called, "Newly confirmed weapon must not fire on confirm.")


## Verifies secondary fire cancels a pending weapon preview without triggering secondary attack.
func test_secondary_fire_cancels_pending_slot_without_secondary_attack() -> void:
	var inv: WeaponInventoryComponent = WeaponInventoryComponent.new()
	add_child_autofree(inv)
	component.weapon_inventory = inv
	component.initialize(player)

	var w1: MockFiringWeapon = MockFiringWeapon.new()
	w1.weapon_tag = "shephard_wrench"
	w1.default_slot = 1
	autofree(w1)

	var w2: MockFiringWeapon = MockFiringWeapon.new()
	w2.weapon_tag = "shotgun"
	w2.default_slot = 2
	autofree(w2)

	inv.fast_weapon_switch = false
	inv.register_weapon(w1)
	inv.register_weapon(w2)
	inv.select_slot(0)
	inv.select_next_weapon()
	assert_eq(inv.pending_slot_index, 1, "Slot 2 should be pending preview.")

	Input.action_press(&"secondary_fire")
	component.process_interaction(0.016)
	Input.action_release(&"secondary_fire")

	assert_eq(inv.current_slot_index, 0, "Secondary fire should keep slot 1 equipped.")
	assert_eq(inv.pending_slot_index, -1, "Pending slot should be cleared after cancel.")
	assert_false(w1.secondary_fire_called, "Active weapon must not secondary-fire on cancel.")
	assert_false(w2.secondary_fire_called, "Previewed weapon must not secondary-fire on cancel.")


## Verifies terminal mode routes shoot straight to scanner without firing or confirming slots.
func test_terminal_mode_routes_shoot_to_scanner_without_firing_weapon() -> void:
	var inv: WeaponInventoryComponent = WeaponInventoryComponent.new()
	var scanner: MockTerminalScanner = MockTerminalScanner.new()
	add_child_autofree(inv)
	add_child_autofree(scanner)
	component.weapon_inventory = inv
	component.interaction_scanner = scanner
	component.initialize(player)

	var w1: MockFiringWeapon = MockFiringWeapon.new()
	w1.weapon_tag = "revolver"
	w1.default_slot = 1
	autofree(w1)

	var w2: MockFiringWeapon = MockFiringWeapon.new()
	w2.weapon_tag = "shotgun"
	w2.default_slot = 2
	autofree(w2)

	inv.fast_weapon_switch = false
	inv.register_weapon(w1)
	inv.register_weapon(w2)
	inv.select_slot(0)
	inv.select_next_weapon()

	var fake_enemy: Node3D = Node3D.new()
	add_child_autofree(fake_enemy)
	component.current_claw_target = fake_enemy
	component.is_in_terminal_mode = true

	GestureInputManager._dispatch_action(&"shoot", "single_tap")
	component.process_interaction(0.016)

	assert_eq(scanner.shoot_input_count, 1, "Shoot should route straight to interaction scanner.")
	assert_false(w1.shoot_called, "Active weapon must not fire in terminal mode.")
	assert_false(w2.shoot_called, "Pending weapon must not fire in terminal mode.")
	assert_eq(inv.current_slot_index, 0, "Terminal click must not confirm pending weapon slot.")
	assert_null(component.current_claw_target, "Wolf claw target must be cleared in terminal mode.")


## Verifies terminal mode routes interact straight to scanner before checking _try_pick_up.
func test_terminal_mode_routes_interact_to_scanner_before_pickup() -> void:
	var spy_comp: SpyPickupInteractionComponent = SpyPickupInteractionComponent.new()
	var scanner: MockTerminalScanner = MockTerminalScanner.new()
	add_child_autofree(spy_comp)
	add_child_autofree(scanner)
	spy_comp.camera = camera
	spy_comp.interaction_scanner = scanner
	spy_comp.initialize(player)
	spy_comp.is_in_terminal_mode = true

	GestureInputManager._dispatch_action(&"interact", "single_tap")
	spy_comp.process_interaction(0.016)

	assert_eq(
		scanner.interact_input_count,
		1,
		"Interact in terminal mode should route directly to interaction scanner."
	)
	assert_false(
		spy_comp.try_pick_up_called,
		"Interact in terminal mode must not attempt to pick up nearby physics props."
	)


## Verifies terminal mode blocks combat actions, drains buffers, and resets reload hold timers.
func test_terminal_mode_blocks_and_drains_combat_actions() -> void:
	var inv: SpyWeaponInventory = SpyWeaponInventory.new()
	var scanner: MockTerminalScanner = MockTerminalScanner.new()
	add_child_autofree(inv)
	add_child_autofree(scanner)
	component.weapon_inventory = inv
	component.interaction_scanner = scanner
	component.initialize(player)

	var w1: MockFiringWeapon = MockFiringWeapon.new()
	w1.weapon_tag = "revolver"
	w1.default_slot = 1
	autofree(w1)
	inv.register_weapon(w1)

	component.is_in_terminal_mode = true
	component._reload_hold_time = 0.4
	component._reload_hold_inspect_triggered = true

	GestureInputManager._dispatch_action(&"grenade_throw", "single_tap")
	GestureInputManager._dispatch_action(&"weapon_inspect", "single_tap")
	GestureInputManager._dispatch_action(&"reload", "single_tap")
	Input.action_press(&"secondary_fire")
	component.process_interaction(0.016)
	Input.action_release(&"secondary_fire")

	assert_false(inv.quick_throw_called, "Grenade throw must be blocked in terminal mode.")
	assert_false(w1.secondary_fire_called, "Secondary fire must be blocked in terminal mode.")
	assert_false(w1.inspect_called, "Weapon inspect must be blocked in terminal mode.")
	assert_false(w1.reload_called, "Reload must be blocked in terminal mode.")
	assert_eq(component._reload_hold_time, 0.0, "Reload hold timer must reset in terminal mode.")
	assert_false(
		component._reload_hold_inspect_triggered,
		"Reload hold inspect flag must reset in terminal mode."
	)

	component.is_in_terminal_mode = false
	component.process_interaction(0.016)

	assert_false(inv.quick_throw_called, "Drained grenade throw must not fire on exit.")
	assert_false(w1.secondary_fire_called, "Blocked secondary fire must not fire on exit.")
	assert_false(w1.inspect_called, "Drained weapon inspect must not fire on exit.")
	assert_false(w1.reload_called, "Drained reload must not fire on exit.")


## Mock player exposing wolf mode toggle for claw targeting unit tests.
class MockWolfPlayer:
	extends CharacterBody3D

	## Toggles wolf mode targeting scans.
	var is_wolf_mode: bool = true


## Mock enemy exposing _is_dead flag for wolf claw targeting unit tests.
class MockClawEnemy:
	extends Node3D

	## Indicates whether the enemy is dead.
	var _is_dead: bool = false


## Spy NotificationHUD counting _update_process_state() calls for idle guard tests.
class SpyNotificationHUD:
	extends NotificationHUD

	## Number of times _update_process_state() was invoked.
	var update_process_state_count: int = 0

	## Records process state update invocations.
	func _update_process_state() -> void:
		update_process_state_count += 1
		super._update_process_state()


## Creates a hostile mock enemy with FactionComponent added to the requested groups.
func _create_hostile_claw_enemy(pos: Vector3, groups: Array[StringName]) -> MockClawEnemy:
	var enemy: MockClawEnemy = MockClawEnemy.new()
	var fc: FactionComponent = FactionComponent.new()
	fc.name = "FactionComponent"
	fc.faction = Types.Faction.ENEMY
	fc.hostile_mask = int(Types.Faction.PLAYER)
	enemy.add_child(fc)
	for grp: StringName in groups:
		enemy.add_to_group(grp)
	enemy.position = pos
	add_child_autoqfree(enemy)
	return enemy


## Verifies wolf claw scans are throttled to 20 Hz and reset immediately on wolf-mode re-entry.
func test_wolf_claw_scan_throttled_to_20hz_and_resets_on_reentry() -> void:
	var wolf_player: MockWolfPlayer = MockWolfPlayer.new()
	add_child_autoqfree(wolf_player)
	component.initialize(wolf_player)

	var enemy: MockClawEnemy = _create_hostile_claw_enemy(Vector3(0.0, 0.0, -5.0), [&"enemy"])

	var dt: float = 1.0 / 60.0
	for _tick: int in 60:
		component.process_interaction(dt)

	assert_eq(
		int(component.get(&"_total_claw_scan_count")),
		20,
		"Wolf claw targeting should scan at 20 Hz over 60 physics ticks."
	)
	assert_eq(component.current_claw_target, enemy, "Hostile enemy should remain locked.")

	wolf_player.is_wolf_mode = false
	component.process_interaction(dt)
	assert_null(component.current_claw_target, "Leaving wolf mode should clear claw target.")
	assert_almost_eq(
		float(component.get(&"_claw_scan_timer")),
		PlayerInteractionComponent.CLAW_SCAN_INTERVAL,
		0.0001,
		"Leaving wolf mode should reset scan timer for immediate scan on re-entry."
	)

	var scans_before_reentry: int = int(component.get(&"_total_claw_scan_count"))
	wolf_player.is_wolf_mode = true
	component.process_interaction(dt)
	assert_eq(
		int(component.get(&"_total_claw_scan_count")),
		scans_before_reentry + 1,
		"Re-entering wolf mode should trigger an immediate scan on the next tick."
	)
	assert_eq(
		component.current_claw_target,
		enemy,
		"Target should be acquired immediately after re-entering wolf mode."
	)


## Verifies enemies belonging to both enemy and enemies groups are evaluated only once per scan.
func test_wolf_claw_deduplicates_dual_grouped_enemies() -> void:
	var wolf_player: MockWolfPlayer = MockWolfPlayer.new()
	add_child_autoqfree(wolf_player)
	component.initialize(wolf_player)

	var enemy: MockClawEnemy = _create_hostile_claw_enemy(
		Vector3(0.0, 0.0, -5.0), [&"enemy", &"enemies"]
	)

	var best: Node3D = component._find_best_claw_target()
	assert_eq(best, enemy, "Dual-grouped hostile enemy should still be acquired.")
	assert_eq(
		int(component.get(&"_last_claw_scan_evaluated_count")),
		1,
		"Dual-grouped enemy must be evaluated once per scan, not twice."
	)
	assert_eq(
		int(component.get(&"_last_claw_scan_raycast_count")),
		1,
		"Dual-grouped enemy must trigger only one line-of-sight raycast."
	)


## Verifies coarse distance pre-filter drops distant enemies while keeping 2m-padded AABB targets.
func test_wolf_claw_coarse_distance_filter_keeps_padded_aabb_edge_target() -> void:
	var wolf_player: MockWolfPlayer = MockWolfPlayer.new()
	add_child_autoqfree(wolf_player)
	component.initialize(wolf_player)

	_create_hostile_claw_enemy(Vector3(0.0, 0.0, -25.0), [&"enemy"])

	var large_enemy: MockClawEnemy = _create_hostile_claw_enemy(
		Vector3(0.0, 0.0, -11.0), [&"enemy"]
	)
	var mesh_inst: MeshInstance3D = MeshInstance3D.new()
	mesh_inst.name = "MeshInstance3D"
	var box_mesh: BoxMesh = BoxMesh.new()
	box_mesh.size = Vector3(1.0, 1.0, 1.0)
	mesh_inst.mesh = box_mesh
	mesh_inst.position = Vector3(0.0, 0.0, 1.5)
	large_enemy.add_child(mesh_inst)

	var best: Node3D = component._find_best_claw_target()
	assert_eq(
		best,
		large_enemy,
		"Edge-of-range enemy with AABB center inside 10 m must pass 2 m padded coarse filter."
	)
	assert_eq(
		int(component.get(&"_last_claw_scan_raycast_count")),
		1,
		"Only the in-range padded target should be raycasted."
	)


## Verifies claw LOS raycasts are capped at MAX_CLAW_RAYCASTS and short-circuit on first clear hit.
func test_wolf_claw_raycasts_capped_and_short_circuited() -> void:
	var wolf_player: MockWolfPlayer = MockWolfPlayer.new()
	add_child_autoqfree(wolf_player)
	component.initialize(wolf_player)

	var best_expected: MockClawEnemy = null
	for index: int in 10:
		var offset_x: float = 0.0 if index == 0 else ((index % 5) - 2.0) * 0.15
		var pos: Vector3 = Vector3(offset_x, 0.0, -4.0 - float(index) * 0.4)
		var enemy: MockClawEnemy = _create_hostile_claw_enemy(pos, [&"enemy"])
		if index == 0:
			best_expected = enemy

	var wall: StaticBody3D = StaticBody3D.new()
	wall.collision_layer = CollisionLayers.MASK_ENVIRONMENT
	var shape_node: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(20.0, 20.0, 1.0)
	shape_node.shape = box
	wall.add_child(shape_node)
	wall.position = Vector3(0.0, 0.0, -2.0)
	add_child_autoqfree(wall)

	await wait_physics_frames(2)

	var occluded_result: Node3D = component._find_best_claw_target()
	assert_null(occluded_result, "Occluded enemies should not be acquired.")
	assert_eq(
		int(component.get(&"_last_claw_scan_raycast_count")),
		PlayerInteractionComponent.MAX_CLAW_RAYCASTS,
		"Claw raycasts per scan must be capped at MAX_CLAW_RAYCASTS (4)."
	)

	wall.position = Vector3(0.0, 0.0, 50.0)
	await wait_physics_frames(2)

	var clear_result: Node3D = component._find_best_claw_target()
	assert_eq(clear_result, best_expected, "Unoccluded highest-scoring enemy should be acquired.")
	assert_eq(
		int(component.get(&"_last_claw_scan_raycast_count")),
		1,
		"Claw raycast loop should stop at the first unoccluded top-ranked candidate."
	)


## Verifies dead, hidden, or queued-for-deletion claw targets clear immediately between scans.
func test_wolf_claw_clears_invalid_target_between_scans() -> void:
	var wolf_player: MockWolfPlayer = MockWolfPlayer.new()
	add_child_autoqfree(wolf_player)
	component.initialize(wolf_player)

	var enemy: MockClawEnemy = _create_hostile_claw_enemy(Vector3(0.0, 0.0, -5.0), [&"enemy"])
	component.process_interaction(1.0 / 60.0)
	assert_eq(component.current_claw_target, enemy, "Initial scan should lock onto valid enemy.")
	var scans_after_lock: int = int(component.get(&"_total_claw_scan_count"))

	var emitted_events: Array[Array] = []
	var listener: Callable = func(is_available: bool, world_pos: Vector3) -> void:
		emitted_events.append([is_available, world_pos])
	Events.claw_target_updated.connect(listener)

	enemy._is_dead = true
	component.process_interaction(0.016)

	assert_eq(
		int(component.get(&"_total_claw_scan_count")),
		scans_after_lock,
		"Non-scan tick should not run a full claw scan."
	)
	assert_null(
		component.current_claw_target,
		"Dead target should be cleared immediately between 20 Hz scans."
	)
	assert_eq(emitted_events.size(), 1, "Clearing invalid target should emit unlock signal once.")
	assert_false(bool(emitted_events[0][0]), "Unlock signal should report is_available=false.")
	assert_eq(
		emitted_events[0][1], Vector3.ZERO, "Unlock signal should report Vector3.ZERO world_pos."
	)

	enemy._is_dead = false
	component.process_interaction(0.05)
	assert_eq(component.current_claw_target, enemy, "Alive enemy should re-acquire on next scan.")
	scans_after_lock = int(component.get(&"_total_claw_scan_count"))
	emitted_events.clear()

	enemy.queue_free()
	component.process_interaction(0.016)
	Events.claw_target_updated.disconnect(listener)

	assert_eq(
		int(component.get(&"_total_claw_scan_count")),
		scans_after_lock,
		"Non-scan tick after queue_free should not run a full claw scan."
	)
	assert_null(
		component.current_claw_target,
		"Queued-for-deletion target should be cleared immediately between scans."
	)
	assert_eq(emitted_events.size(), 1, "Freeing locked target should emit unlock signal once.")


## Verifies idle/stationary claw signals are deduplicated and NotificationHUD guards idle updates.
func test_wolf_claw_signal_deduplication_and_hud_idle_guard() -> void:
	var wolf_player: MockWolfPlayer = MockWolfPlayer.new()
	add_child_autoqfree(wolf_player)
	component.initialize(wolf_player)

	var signal_events: Array[Array] = []
	var listener: Callable = func(is_available: bool, world_pos: Vector3) -> void:
		signal_events.append([is_available, world_pos])
	Events.claw_target_updated.connect(listener)

	var dt: float = 1.0 / 60.0
	for _tick: int in 60:
		component.process_interaction(dt)

	assert_eq(
		signal_events.size(),
		0,
		"Idle wolf mode with no target must not emit redundant claw_target_updated signals."
	)

	var enemy: MockClawEnemy = _create_hostile_claw_enemy(Vector3(0.0, 0.0, -5.0), [&"enemy"])
	for _tick: int in 60:
		component.process_interaction(dt)

	assert_eq(
		signal_events.size(),
		1,
		"Stationary locked target should emit claw_target_updated only once over 60 ticks."
	)

	enemy.position = Vector3(0.25, 0.0, -5.0)
	component.process_interaction(dt)
	assert_eq(
		signal_events.size(),
		2,
		"Moving locked target should re-emit claw_target_updated with updated world position."
	)
	Events.claw_target_updated.disconnect(listener)

	var hud: SpyNotificationHUD = SpyNotificationHUD.new()
	var claw_container: Control = Control.new()
	claw_container.name = "ClawMarkContainer"
	hud.claw_mark_container = claw_container
	add_child_autoqfree(claw_container)
	autofree(hud)

	hud._on_claw_target_updated(false, Vector3.ZERO)
	assert_eq(
		hud.update_process_state_count,
		0,
		"NotificationHUD must return early without calling _update_process_state() when idle."
	)
