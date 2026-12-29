## Unit test suite validating ThrowableWeapon mechanics, stacking, and quick throw.
class_name TestThrowableWeapon
extends GutTest

## The grenade weapon instance under test.
var weapon: ThrowableWeapon = null

## The camera instance passed into shoot routines.
var camera: Camera3D = null

## The inventory component simulating player weapon slots.
var inventory: WeaponInventoryComponent = null

## Weapon holder socket node.
var weapon_holder: Node3D = null


## Prepares isolated SmokeGrenadeWeapon, Camera3D, and WeaponInventoryComponent before each test.
func before_each() -> void:
	print("TestThrowableWeapon: before_each() setup started.")
	weapon = SmokeGrenadeWeapon.new()
	add_child_autofree(weapon)

	camera = Camera3D.new()
	add_child_autofree(camera)

	weapon_holder = Node3D.new()
	add_child_autofree(weapon_holder)

	inventory = WeaponInventoryComponent.new()
	inventory.weapon_holder = weapon_holder
	inventory.camera = camera
	add_child_autofree(inventory)


## Teardown hook sweeping root-level projectile spawns and resetting SmokeManager.
func after_each() -> void:
	var root: Window = get_tree().root
	for child: Node in root.find_children("*", "SmokeGrenadeProjectile", true, false):
		child.queue_free()
	for child: Node in root.find_children("*", "FogVolume", true, false):
		child.queue_free()

	var smoke_manager: Node = root.get_node_or_null("SmokeManager")
	if is_instance_valid(smoke_manager) and smoke_manager.has_method(&"clear_all"):
		smoke_manager.call(&"clear_all")


## Verifies default tuning parameters and grenade stack limits.
func test_default_properties() -> void:
	print("TestThrowableWeapon: test_default_properties() called.")
	assert_eq(weapon.weapon_tag, "smoke_grenade", "Weapon tag should be smoke_grenade.")
	assert_eq(weapon.default_slot, 4, "Default slot should be 4.")
	assert_eq(weapon.current_ammo, 1, "Initial count should be 1 grenade.")
	assert_eq(weapon.max_ammo, 3, "Maximum stack capacity should be 3.")
	assert_eq(weapon.ammo_type, &"smoke_grenade", "Ammo type should be smoke_grenade.")


## Verifies that unequipped throwable refuses to shoot.
func test_shoot_fails_when_not_equipped() -> void:
	print("TestThrowableWeapon: test_shoot_fails_when_not_equipped() called.")
	weapon.is_equipped = false
	var thrown: bool = weapon.shoot(camera)

	assert_false(thrown, "Unequipped throwable must reject throwing calls.")
	assert_eq(weapon.current_ammo, 1, "Ammo must not decrement when unequipped.")


## Verifies that firing an equipped throwable consumes exactly one grenade.
func test_shoot_consumes_grenade_when_equipped() -> void:
	print("TestThrowableWeapon: test_shoot_consumes_grenade_when_equipped() called.")
	weapon.is_equipped = true
	weapon.current_ammo = 2
	var thrown: bool = weapon.shoot(camera)

	assert_true(thrown, "Equipped throwable should throw successfully.")
	assert_eq(weapon.current_ammo, 1, "Throwing must consume exactly 1 grenade.")


## Verifies that firing with zero ammunition is rejected.
func test_shoot_fails_when_empty() -> void:
	print("TestThrowableWeapon: test_shoot_fails_when_empty() called.")
	weapon.is_equipped = true
	weapon.current_ammo = 0
	var thrown: bool = weapon.shoot(camera)

	assert_false(thrown, "Throwing with empty stack must fail.")
	assert_eq(weapon.current_ammo, 0, "Chamber count remains zero.")


## Verifies that add_grenade increments up to maximum capacity of 3 and rejects overflow.
func test_add_grenade_stacks_to_max() -> void:
	print("TestThrowableWeapon: test_add_grenade_stacks_to_max() called.")
	weapon.current_ammo = 1

	var add_first: bool = weapon.add_grenade(1)
	assert_true(add_first, "Adding grenade to partial stack should succeed.")
	assert_eq(weapon.current_ammo, 2, "Ammo should increase to 2.")

	var add_second: bool = weapon.add_grenade(1)
	assert_true(add_second, "Adding second grenade should reach max capacity 3.")
	assert_eq(weapon.current_ammo, 3, "Ammo should reach max 3.")

	var add_overflow: bool = weapon.add_grenade(1)
	assert_false(add_overflow, "Adding beyond max_ammo must return false.")
	assert_eq(weapon.current_ammo, 3, "Ammo must remain capped at 3.")


## Verifies that quick_throw_grenade on WeaponInventoryComponent throws the grenade.
func test_inventory_quick_throw_grenade() -> void:
	print("TestThrowableWeapon: test_inventory_quick_throw_grenade() called.")
	inventory.register_weapon(weapon)
	weapon.is_equipped = true
	weapon.current_ammo = 2

	var quick_thrown: bool = inventory.quick_throw_grenade()
	assert_true(quick_thrown, "Quick throw should succeed via inventory.")
	assert_eq(weapon.current_ammo, 1, "Quick throw should decrement ammo.")


## Verifies PickupPromptHelper text formatting for key labels, icons, and full-stack overrides.
func test_pickup_prompt_helper_formatting() -> void:
	assert_eq(PickupPromptHelper.format_prompt_text("E", false), "Press [E] to grab")
	assert_eq(PickupPromptHelper.format_prompt_text("F", false), "Press [F] to grab")
	assert_eq(PickupPromptHelper.format_prompt_text("E", true), "Press    to grab")
	assert_eq(PickupPromptHelper.format_prompt_text("E", false, "Full (3/3)"), "Full (3/3)")
	assert_eq(PickupPromptHelper.format_prompt_text("E", true, "Full (3/3)"), "Full (3/3)")


## Verifies world throwable hover prompt formatting, full-stack override, and legacy opt-in.
func test_hover_prompt_formatting_and_full_stack_override() -> void:
	var pickup: SmokeGrenadeWeapon = SmokeGrenadeWeapon.new()
	var pickup_label: Label3D = Label3D.new()
	pickup_label.name = "Label3D"
	var pickup_icon: Sprite3D = Sprite3D.new()
	pickup_icon.name = "PromptIcon"
	pickup.add_child(pickup_label)
	pickup.add_child(pickup_icon)
	add_child_autofree(pickup)

	assert_false(pickup_label.visible, "Prompt label should start hidden.")
	assert_eq(
		pickup.get_interaction_prompt(),
		"Grab",
		"Unified HUD prompt hook should return localized Grab action.",
	)

	pickup._on_interact_focused()
	assert_false(
		pickup_label.visible,
		"Legacy floating Label3D should stay hidden by default when unified HUD prompt is active.",
	)
	assert_false(
		pickup_icon.visible,
		"Legacy floating Sprite3D should stay hidden by default when unified HUD prompt is active.",
	)

	pickup._prompt_helper.use_legacy_3d_prompt = true
	pickup._on_interact_focused()
	assert_true(pickup_label.visible, "Legacy prompt label should show when opted in.")
	assert_true(
		pickup_label.text.begins_with("Press ") and pickup_label.text.ends_with(" to grab"),
		"Prompt label should format grab text.",
	)

	inventory.add_to_group(&"weapon_inventory")
	inventory.register_weapon(weapon)
	weapon.current_ammo = weapon.max_ammo

	assert_eq(
		pickup.get_interaction_prompt(),
		"Full (3/3)",
		"Unified HUD prompt hook should report full stack count.",
	)
	pickup._on_interact_focused()
	assert_eq(pickup_label.text, "Full (3/3)", "Full stack should override grab prompt text.")
	assert_false(pickup_icon.visible, "Prompt icon should stay hidden when stack is full.")

	Events.item_prompts_toggled.emit(false)
	assert_false(pickup_label.visible, "Label should hide when item prompts are toggled off.")
	Events.item_prompts_toggled.emit(true)

	pickup._on_interact_unfocused()
	assert_false(pickup_label.visible, "Label should hide on unfocus.")
	assert_false(pickup_icon.visible, "Prompt icon should hide on unfocus.")


## Verifies stowed throwable pickup skips sync_ammo_ui so active weapon ammo HUD is preserved.
func test_stowed_throwable_pickup_does_not_overwrite_ammo_hud() -> void:
	var active_weapon: Node3D = Node3D.new()
	active_weapon.name = "ActivePrimary"
	autofree(active_weapon)

	inventory.auto_weapon_switch = false
	inventory.register_weapon(active_weapon)
	assert_eq(inventory.current_slot_index, 0, "Primary weapon should be active in slot 0.")

	var player_body: CharacterBody3D = CharacterBody3D.new()
	add_child_autofree(player_body)
	weapon.reparent(player_body, false)

	watch_signals(Events)
	weapon.equip_to_player(player_body)

	assert_eq(inventory.current_slot_index, 0, "Primary weapon should remain active.")
	assert_false(weapon.visible, "Stowed throwable should remain hidden.")
	assert_signal_not_emitted(Events, "weapon_ammo_changed")
