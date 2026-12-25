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
