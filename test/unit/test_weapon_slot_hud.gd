## Unit tests for [WeaponSlotHUD] slot ordering, icons/fallbacks, ammo bars, and reduce_motion.
class_name TestWeaponSlotHUD
extends GutTest

## The [WeaponSlotHUD] instance under test.
var slot_hud: WeaponSlotHUD = null

## Inventory component used to drive structured slot snapshots.
var inventory: WeaponInventoryComponent = null


## Mock weapon supporting ammo and melee configurations for HUD tests.
class MockHudWeapon:
	extends Node3D

	## Weapon identifier tag.
	var weapon_tag: String = "revolver"

	## Preferred 1-based inventory slot.
	var default_slot: int = 1

	## Loaded magazine count.
	var current_ammo: int = 6

	## Reserve ammo pool.
	var reserve_ammo: int = 12

	## Magazine capacity.
	var ammo_capacity: int = 6

	## Mock shoot method required for inventory scanning.
	func shoot(_cam: Camera3D) -> void:
		pass


## Mock melee weapon without ammo properties.
class MockMeleeWeapon:
	extends Node3D

	## Weapon identifier tag.
	var weapon_tag: String = "shephard_wrench"

	## Preferred 1-based inventory slot.
	var default_slot: int = 1

	## Mock shoot method required for inventory scanning.
	func shoot(_cam: Camera3D) -> void:
		pass


## Prepares a fresh inventory before each test.
func before_each() -> void:
	inventory = WeaponInventoryComponent.new()
	add_child_autofree(inventory)


## Verifies HUD renders all 5 slots in ascending order including pre-equipped weapons and fallbacks.
func test_slot_ordering_pre_equipped_and_fallback_badges() -> void:
	var wrench: MockMeleeWeapon = MockMeleeWeapon.new()
	wrench.weapon_tag = "shephard_wrench"
	wrench.default_slot = 1
	autofree(wrench)

	var revolver: MockHudWeapon = MockHudWeapon.new()
	revolver.weapon_tag = "revolver"
	revolver.default_slot = 2
	revolver.current_ammo = 6
	revolver.ammo_capacity = 6
	autofree(revolver)

	var shotgun: MockHudWeapon = MockHudWeapon.new()
	shotgun.weapon_tag = "shotgun"
	shotgun.default_slot = 3
	shotgun.current_ammo = 2
	shotgun.ammo_capacity = 8
	autofree(shotgun)

	var flare: MockHudWeapon = MockHudWeapon.new()
	flare.weapon_tag = "signal_rocket"
	flare.default_slot = 4
	flare.current_ammo = 1
	flare.ammo_capacity = 1
	autofree(flare)

	var smoke: MockHudWeapon = MockHudWeapon.new()
	smoke.weapon_tag = "smoke_grenade"
	smoke.default_slot = 5
	smoke.current_ammo = 2
	smoke.ammo_capacity = 3
	autofree(smoke)

	# Register out of order to prove HUD always orders tiles 1..5.
	inventory.register_weapon(flare)
	inventory.register_weapon(wrench)
	inventory.register_weapon(smoke)
	inventory.register_weapon(revolver)
	inventory.register_weapon(shotgun)

	# Mount HUD AFTER registration to verify pre-equipped sync.
	slot_hud = WeaponSlotHUD.new()
	add_child_autofree(slot_hud)

	assert_eq(slot_hud.get_slot_order(), [1, 2, 3, 4, 5], "Tiles must be ordered 1 through 5.")

	var tile_1: PanelContainer = slot_hud.get_slot_tile(0)
	var tile_4: PanelContainer = slot_hud.get_slot_tile(3)
	var tile_5: PanelContainer = slot_hud.get_slot_tile(4)

	var name_1: Label = tile_1.get_node("TileVBox/WeaponNameLabel") as Label
	var name_4: Label = tile_4.get_node("TileVBox/WeaponNameLabel") as Label
	var name_5: Label = tile_5.get_node("TileVBox/WeaponNameLabel") as Label
	assert_eq(name_1.text, "WRENCH", "Slot 1 should display shephard_wrench.")
	assert_eq(name_4.text, "FLARE", "Slot 4 should display signal_rocket fallback label.")
	assert_eq(name_5.text, "SMOKE", "Slot 5 should display smoke_grenade.")

	var wrench_icon: TextureRect = (
		tile_1.get_node("TileVBox/IconContainer/WeaponIcon") as TextureRect
	)
	var flare_icon: TextureRect = (
		tile_4.get_node("TileVBox/IconContainer/WeaponIcon") as TextureRect
	)
	var flare_badge: Label = tile_4.get_node("TileVBox/IconContainer/FallbackBadge") as Label
	assert_true(wrench_icon.visible, "shephard_wrench should render custom icon texture.")
	assert_false(
		flare_icon.visible, "signal_rocket has no custom icon and should hide TextureRect."
	)
	assert_true(flare_badge.visible, "signal_rocket should render clean text fallback badge.")
	assert_eq(flare_badge.text, "FLARE", "Fallback badge text should match display name.")


## Verifies per-slot ammo readiness bars reflect melee, partial, and empty ammo states.
func test_ammo_readiness_bars() -> void:
	slot_hud = WeaponSlotHUD.new()
	add_child_autofree(slot_hud)

	var wrench: MockMeleeWeapon = MockMeleeWeapon.new()
	wrench.default_slot = 1
	autofree(wrench)

	var revolver: MockHudWeapon = MockHudWeapon.new()
	revolver.weapon_tag = "revolver"
	revolver.default_slot = 2
	revolver.current_ammo = 3
	revolver.reserve_ammo = 6
	revolver.ammo_capacity = 6
	autofree(revolver)

	var empty_shotgun: MockHudWeapon = MockHudWeapon.new()
	empty_shotgun.weapon_tag = "shotgun"
	empty_shotgun.default_slot = 3
	empty_shotgun.current_ammo = 0
	empty_shotgun.reserve_ammo = 0
	empty_shotgun.ammo_capacity = 8
	autofree(empty_shotgun)

	inventory.register_weapon(wrench)
	inventory.register_weapon(revolver)
	inventory.register_weapon(empty_shotgun)

	var bar_1: ProgressBar = slot_hud.get_slot_tile(0).get_node("TileVBox/AmmoBar") as ProgressBar
	var bar_2: ProgressBar = slot_hud.get_slot_tile(1).get_node("TileVBox/AmmoBar") as ProgressBar
	var bar_3: ProgressBar = slot_hud.get_slot_tile(2).get_node("TileVBox/AmmoBar") as ProgressBar

	assert_almost_eq(bar_1.value, 1.0, 0.01, "Melee weapon should show full ready bar.")
	assert_almost_eq(bar_2.value, 0.5, 0.01, "Half-loaded revolver should show 50% ammo bar.")
	assert_almost_eq(bar_3.value, 0.0, 0.01, "Depleted shotgun should show 0% ammo bar.")


## Verifies active and pending preview highlights update cleanly.
func test_active_and_pending_slot_highlights() -> void:
	slot_hud = WeaponSlotHUD.new()
	add_child_autofree(slot_hud)

	var wrench: MockMeleeWeapon = MockMeleeWeapon.new()
	wrench.default_slot = 1
	autofree(wrench)

	var revolver: MockHudWeapon = MockHudWeapon.new()
	revolver.weapon_tag = "revolver"
	revolver.default_slot = 2
	autofree(revolver)

	inventory.fast_weapon_switch = false
	inventory.register_weapon(wrench)
	inventory.register_weapon(revolver)
	inventory.select_slot(0)
	inventory.select_next_weapon()

	assert_eq(slot_hud.active_slot_index, 0, "HUD should track active slot 0.")
	assert_eq(slot_hud.pending_slot_index, 1, "HUD should track pending preview slot 1.")

	var status_1: Label = (
		slot_hud.get_slot_tile(1).get_node("TileVBox/HeaderRow/StatusLabel") as Label
	)
	assert_eq(status_1.text, "EQUIP", "Pending slot tile should display EQUIP preview status.")

	inventory.cancel_pending_slot()
	assert_eq(slot_hud.pending_slot_index, -1, "Canceling preview should clear pending slot.")
	assert_eq(status_1.text, "", "Canceling preview should clear EQUIP status label.")


## Verifies reduce_motion skips drop/fade tweens and snaps strip position immediately.
func test_reduce_motion_skips_tweens() -> void:
	slot_hud = WeaponSlotHUD.new()
	add_child_autofree(slot_hud)
	slot_hud.reduce_motion = true

	var wrench: MockMeleeWeapon = MockMeleeWeapon.new()
	wrench.default_slot = 1
	autofree(wrench)
	inventory.register_weapon(wrench)

	assert_null(slot_hud._strip_tween, "reduce_motion must skip drop/fade tweens.")
	assert_true(slot_hud.is_strip_visible(), "Strip should be marked visible.")
	assert_almost_eq(
		slot_hud._slots_container.position.y,
		WeaponSlotHUD.SHOWN_Y,
		0.01,
		"Strip should snap directly to SHOWN_Y when reduce_motion is enabled."
	)
	assert_almost_eq(
		slot_hud._slots_container.modulate.a,
		1.0,
		0.01,
		"Strip alpha should snap directly to 1.0 when reduce_motion is enabled."
	)
