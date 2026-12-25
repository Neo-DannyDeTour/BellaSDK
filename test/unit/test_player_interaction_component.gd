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

	component._set_heavy_lifting(true)
	assert_true(component.is_heavy_lifting, "State should be updated to true.")

	component._set_heavy_lifting(false)
	assert_false(component.is_heavy_lifting, "State should be updated to false.")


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

	## Records primary fire call.
	func shoot(_cam: Camera3D) -> void:
		shoot_called = true

	## Records secondary fire call.
	func secondary_fire(_cam: Camera3D) -> void:
		secondary_fire_called = true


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
