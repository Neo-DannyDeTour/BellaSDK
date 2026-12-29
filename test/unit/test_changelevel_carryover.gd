## Unit tests for changelevel triggers, landmarks, weapon serialization, and player carryover.
class_name TestChangelevelCarryover
extends GutTest

const WRENCH_SCENE_PATH: String = "res://weapons/shephard_wrench/shephard_wrench.tscn"
const SMOKE_SCENE_PATH: String = "res://weapons/smoke_grenade/smoke_grenade_weapon.tscn"
const ROCKET_SCENE_PATH: String = "res://weapons/signal_rocket/signal_rocket_weapon.tscn"
const CHANGELEVEL_SCENE: PackedScene = preload("res://triggers/trigger_changelevel.tscn")
const LANDMARK_SCENE: PackedScene = preload("res://triggers/info_landmark.tscn")


## Minimal player double supporting health, weapon inventory, and save serialization.
class MockCarryoverPlayer:
	extends CharacterBody3D

	## Mirrors Player.health_component.
	var health_component: HealthComponent = null

	## Mirrors Player.stats_component.
	var stats_component: PlayerStatsComponent = null

	## Mirrors Player.weapon_inventory_component.
	var weapon_inventory_component: WeaponInventoryComponent = null

	## Weapon holder socket node.
	var weapon_holder: Node3D = null

	## Tracks whether transform was overwritten by load_save_data.
	var last_applied_data: Dictionary = {}

	func _init() -> void:
		name = "Player"

	## Builds child health, stats, holder, and weapon inventory nodes.
	func setup_components() -> void:
		health_component = HealthComponent.new()
		health_component.name = "HealthComponent"
		health_component.max_health = 100
		health_component.current_health = 100
		add_child(health_component)

		stats_component = PlayerStatsComponent.new()
		stats_component.name = "StatsComponent"
		stats_component.health_component = health_component
		add_child(stats_component)
		stats_component.initialize(self)

		weapon_holder = Node3D.new()
		weapon_holder.name = "WeaponHolder"
		add_child(weapon_holder)

		weapon_inventory_component = WeaponInventoryComponent.new()
		weapon_inventory_component.name = "WeaponInventoryComponent"
		weapon_inventory_component.weapon_holder = weapon_holder
		add_child(weapon_inventory_component)

	## Serializes health, transform, and weapon inventory matching Player.get_save_data().
	func get_save_data() -> Dictionary:
		var data: Dictionary = stats_component.get_save_data()
		data["pos_x"] = global_position.x
		data["pos_y"] = global_position.y
		data["pos_z"] = global_position.z
		data["rot_y"] = global_rotation.y
		data["weapon_inventory"] = weapon_inventory_component.get_save_data()
		return data

	## Restores health and weapon inventory without overwriting target spawn transform.
	func load_save_data(data: Dictionary) -> void:
		last_applied_data = data.duplicate(true)
		stats_component.load_save_data(data)
		if data.has("weapon_inventory"):
			var raw_inv: Variant = data.get("weapon_inventory")
			if raw_inv is Dictionary:
				weapon_inventory_component.load_save_data(raw_inv as Dictionary)


## Resets global carryover, keycards, and loader error states before each test.
func before_each() -> void:
	Global.transition_carryover.clear()
	KeycardSystem.clear_inventory()
	FastLevelLoader.dismiss_error_overlay()
	FastLevelLoader.clear_scene_cache()
	FastLevelLoader.fade_duration = 0.0
	SceneTransition.dismiss_error_overlay()


## Cleans up global state after each test.
func after_each() -> void:
	Global.transition_carryover.clear()
	KeycardSystem.clear_inventory()
	FastLevelLoader.dismiss_error_overlay()
	FastLevelLoader.clear_scene_cache()
	FastLevelLoader.fade_duration = FastLevelLoader.DEFAULT_FADE_DURATION
	SceneTransition.dismiss_error_overlay()
	await get_tree().process_frame


## Verifies WeaponInventoryComponent registers in the "saveable" group on ready.
func test_weapon_inventory_registers_in_saveable_group() -> void:
	var inv: WeaponInventoryComponent = WeaponInventoryComponent.new()
	add_child_autofree(inv)
	assert_true(
		inv.is_in_group(&"saveable"),
		"WeaponInventoryComponent must belong to the 'saveable' group."
	)


## Verifies round-trip serialization of occupied slots, scene paths, tags, ammo, and selection.
func test_weapon_inventory_round_trip_serialization() -> void:
	var src_holder: Node3D = Node3D.new()
	src_holder.name = "WeaponHolder"
	add_child_autofree(src_holder)

	var src_inv: WeaponInventoryComponent = WeaponInventoryComponent.new()
	src_inv.weapon_holder = src_holder
	add_child_autofree(src_inv)

	var wrench_packed: PackedScene = ResourceLoader.load(WRENCH_SCENE_PATH) as PackedScene
	var smoke_packed: PackedScene = ResourceLoader.load(SMOKE_SCENE_PATH) as PackedScene
	assert_not_null(wrench_packed, "Wrench scene must load.")
	assert_not_null(smoke_packed, "Smoke grenade scene must load.")

	var wrench: Node3D = wrench_packed.instantiate() as Node3D
	src_holder.add_child(wrench)
	src_inv.register_weapon(wrench)

	var smoke: Node3D = smoke_packed.instantiate() as Node3D
	src_holder.add_child(smoke)
	smoke.set(&"current_ammo", 2)
	src_inv.register_weapon(smoke)

	# Switch back to slot 0 so current=0 and previous=3.
	src_inv.select_slot(0)
	assert_eq(src_inv.current_slot_index, 0)
	assert_eq(src_inv.previous_slot_index, 3)

	var saved: Dictionary = src_inv.get_save_data()
	assert_eq(int(saved.get("current_slot_index", -1)), 0)
	assert_eq(int(saved.get("previous_slot_index", -1)), 3)
	var saved_slots: Array = saved.get("slots", []) as Array
	assert_eq(saved_slots.size(), 2, "Two occupied slots should be serialized.")

	# Restore into a fresh WeaponInventoryComponent.
	var dst_holder: Node3D = Node3D.new()
	dst_holder.name = "WeaponHolder"
	add_child_autofree(dst_holder)

	var dst_inv: WeaponInventoryComponent = WeaponInventoryComponent.new()
	dst_inv.weapon_holder = dst_holder
	add_child_autofree(dst_inv)

	dst_inv.load_save_data(saved)

	assert_not_null(dst_inv.slots[0], "Slot 0 wrench must be respawned.")
	assert_not_null(dst_inv.slots[3], "Slot 3 smoke grenade must be respawned.")
	assert_eq(dst_inv.slots[0].scene_file_path, WRENCH_SCENE_PATH)
	assert_eq(dst_inv.slots[3].scene_file_path, SMOKE_SCENE_PATH)
	assert_eq(int(dst_inv.slots[3].get(&"current_ammo")), 2, "Restored ammo must match.")
	assert_eq(dst_inv.current_slot_index, 0, "Active slot index must be restored.")
	assert_eq(dst_inv.previous_slot_index, 3, "Previous slot index must be restored.")
	assert_true(dst_inv.slots[0].visible, "Active restored weapon must be visible.")
	assert_false(dst_inv.slots[3].visible, "Inactive restored weapon must be hidden.")


## Verifies missing or empty scene_file_path entries warn and skip without aborting restoration.
func test_weapon_inventory_skips_missing_scene_file_path_with_warning() -> void:
	var holder: Node3D = Node3D.new()
	holder.name = "WeaponHolder"
	add_child_autofree(holder)

	var inv: WeaponInventoryComponent = WeaponInventoryComponent.new()
	inv.weapon_holder = holder
	add_child_autofree(inv)

	var payload: Dictionary = {
		"slots":
		[
			{
				"slot_index": 0,
				"scene_file_path": "",
				"weapon_tag": "ghost_weapon",
				"current_ammo": 5,
				"reserve_ammo": 10,
			},
			{
				"slot_index": 1,
				"scene_file_path": "res://weapons/does_not_exist_weapon.tscn",
				"weapon_tag": "missing_weapon",
				"current_ammo": 3,
				"reserve_ammo": 9,
			},
			{
				"slot_index": 2,
				"scene_file_path": WRENCH_SCENE_PATH,
				"weapon_tag": "shephard_wrench",
				"current_ammo": 0,
				"reserve_ammo": 0,
			},
		],
		"current_slot_index": 2,
		"previous_slot_index": 0,
	}

	inv.load_save_data(payload)

	assert_null(inv.slots[0], "Empty scene_file_path must be skipped.")
	assert_null(inv.slots[1], "Missing scene_file_path must be skipped.")
	assert_not_null(inv.slots[2], "Valid weapon entry must still be restored.")
	assert_eq(inv.current_slot_index, 2, "Valid active slot must be selected.")
	assert_eq(inv.previous_slot_index, -1, "Missing previous slot must default to -1.")


## Verifies legacy/empty save dictionaries do not crash or wipe existing inventory.
func test_weapon_inventory_backward_compatible_with_empty_dict() -> void:
	var holder: Node3D = Node3D.new()
	holder.name = "WeaponHolder"
	add_child_autofree(holder)

	var inv: WeaponInventoryComponent = WeaponInventoryComponent.new()
	inv.weapon_holder = holder
	add_child_autofree(inv)

	var wrench: Node3D = (ResourceLoader.load(WRENCH_SCENE_PATH) as PackedScene).instantiate()
	holder.add_child(wrench)
	inv.register_weapon(wrench)

	inv.load_save_data({})
	assert_eq(inv.slots[0], wrench, "Empty dict must preserve existing inventory safely.")


## Builds a minimal [Player] with required exported components, stats, and weapon inventory.
func _create_minimal_player() -> Player:
	var player: Player = Player.new()
	var loco: PlayerLocomotionComponent = PlayerLocomotionComponent.new()
	var inter: PlayerInteractionComponent = PlayerInteractionComponent.new()
	var env: PlayerEnvironmentComponent = PlayerEnvironmentComponent.new()
	var cam_ctrl: CameraController = CameraController.new()
	var head: Node3D = Node3D.new()
	var eyes: Node3D = Node3D.new()
	var cam: Camera3D = Camera3D.new()

	cam_ctrl.player_body = player
	cam_ctrl.head = head
	cam_ctrl.eyes = eyes
	cam_ctrl.camera = cam

	var components: Node = Node.new()
	components.name = "Components"

	var health_comp: HealthComponent = HealthComponent.new()
	health_comp.name = "HealthComponent"
	health_comp.max_health = 100
	health_comp.current_health = 100

	var stats_comp: PlayerStatsComponent = PlayerStatsComponent.new()
	stats_comp.health_component = health_comp

	var holder: Node3D = Node3D.new()
	holder.name = "WeaponHolder"

	var inv: WeaponInventoryComponent = WeaponInventoryComponent.new()
	inv.name = "WeaponInventoryComponent"
	inv.weapon_holder = holder

	player.locomotion_component = loco
	player.interaction_component = inter
	player.environment_component = env
	player.camera_controller = cam_ctrl
	player.stats_component = stats_comp

	player.add_child(head)
	head.add_child(eyes)
	eyes.add_child(cam)
	player.add_child(loco)
	player.add_child(inter)
	player.add_child(env)
	player.add_child(cam_ctrl)
	player.add_child(stats_comp)
	player.add_child(holder)
	components.add_child(health_comp)
	components.add_child(inv)
	player.add_child(components)
	add_child_autofree(player)
	return player


## Verifies Player.load_save_data supports apply_transform=false and optional weapon_inventory.
func test_player_load_save_data_respects_apply_transform_flag() -> void:
	var player: Player = _create_minimal_player()
	var health_comp: HealthComponent = player.health_component
	var inv: WeaponInventoryComponent = player.weapon_inventory_component

	player.global_position = Vector3(50.0, 2.0, -10.0)
	player.global_rotation = Vector3(0.0, 1.25, 0.0)

	var saved: Dictionary = {
		"health": 64,
		"pos_x": 1.0,
		"pos_y": 2.0,
		"pos_z": 3.0,
		"rot_y": -0.5,
		"weapon_inventory":
		{
			"slots":
			[
				{
					"slot_index": 0,
					"scene_file_path": WRENCH_SCENE_PATH,
					"weapon_tag": "shephard_wrench",
					"current_ammo": 0,
					"reserve_ammo": 0,
				}
			],
			"current_slot_index": 0,
			"previous_slot_index": -1,
		},
	}

	# Transition mode: apply_transform = false keeps target spawn transform intact.
	player.load_save_data(saved, false)
	assert_almost_eq(player.global_position.x, 50.0, 0.001, "Position X must stay at target spawn.")
	assert_almost_eq(
		player.global_position.z, -10.0, 0.001, "Position Z must stay at target spawn."
	)
	assert_almost_eq(player.global_rotation.y, 1.25, 0.001, "Yaw must stay at target spawn.")
	assert_eq(health_comp.current_health, 64, "Health must be restored.")
	assert_not_null(inv.slots[0], "Weapon inventory must be restored.")

	# Legacy save mode (default apply_transform = true, no weapon_inventory key):
	player.load_save_data({"health": 88, "pos_x": 9.0, "pos_y": 3.0, "pos_z": 4.0, "rot_y": 0.75})
	assert_almost_eq(player.global_position.x, 9.0, 0.001, "Normal save load must update position.")
	assert_almost_eq(player.global_rotation.y, 0.75, 0.001, "Normal save load must update yaw.")
	assert_eq(health_comp.current_health, 88, "Health must be updated.")


## Verifies SaveManager collects and restores carried-over health, weapons, and ammo.
func test_save_manager_round_trips_carried_over_player_loadout() -> void:
	var player: Player = _create_minimal_player()
	player.health_component.current_health = 61

	var smoke: Node3D = (ResourceLoader.load(SMOKE_SCENE_PATH) as PackedScene).instantiate()
	player.weapon_inventory_component.weapon_holder.add_child(smoke)
	smoke.set(&"current_ammo", 2)
	player.weapon_inventory_component.register_weapon(smoke)

	var snapshot: Dictionary = SaveManager._collect_game_state()
	var state: Dictionary = snapshot.get("state", {}) as Dictionary
	assert_true(
		SaveManager.validate_state_dictionary(state),
		"Collected state with WeaponInventoryComponent must pass SaveManager validation."
	)

	# Mutate player state as if restarting fresh, then apply saved state.
	player.health_component.current_health = 100
	player.weapon_inventory_component._clear_weapons_for_load()
	assert_null(player.weapon_inventory_component.slots[3])

	SaveManager._apply_game_state(state)

	assert_eq(player.health_component.current_health, 61, "Saved health must be restored.")
	assert_not_null(player.weapon_inventory_component.slots[3], "Saved weapon must be restored.")
	assert_eq(
		int(player.weapon_inventory_component.slots[3].get(&"current_ammo")),
		2,
		"Saved weapon ammo must be restored."
	)


## Verifies landmark offset math preserves relative position and yaw across rotated landmarks.
func test_landmark_offset_math_preserves_relative_position_and_yaw() -> void:
	var landmark_a: Transform3D = Transform3D(
		Basis.from_euler(Vector3(0.0, 0.0, 0.0)), Vector3(10.0, 0.0, 5.0)
	)
	var player_a: Transform3D = Transform3D(
		Basis.from_euler(Vector3(0.0, 0.5, 0.0)), Vector3(12.0, 1.0, 8.0)
	)

	var offset: Dictionary = LevelTransitionCarryover.compute_landmark_offset(player_a, landmark_a)
	var local_pos: Vector3 = offset.get("local_position", Vector3.ZERO) as Vector3
	var yaw_offset: float = float(offset.get("yaw_offset", 0.0))

	assert_almost_eq(local_pos.x, 2.0, 0.001)
	assert_almost_eq(local_pos.y, 1.0, 0.001)
	assert_almost_eq(local_pos.z, 3.0, 0.001)
	assert_almost_eq(yaw_offset, 0.5, 0.001)

	# Map B landmark translated and rotated +90 degrees around Y.
	var landmark_b: Transform3D = Transform3D(
		Basis.from_euler(Vector3(0.0, PI * 0.5, 0.0)), Vector3(100.0, 10.0, -20.0)
	)
	var player_b: Transform3D = LevelTransitionCarryover.apply_landmark_offset(
		landmark_b, local_pos, yaw_offset
	)

	# +90 deg around Y maps (2, 1, 3) -> (3, 1, -2).
	assert_almost_eq(player_b.origin.x, 103.0, 0.001)
	assert_almost_eq(player_b.origin.y, 11.0, 0.001)
	assert_almost_eq(player_b.origin.z, -22.0, 0.001)
	assert_almost_eq(player_b.basis.get_euler().y, PI * 0.5 + 0.5, 0.001)


## Verifies carryover capture and restore across two scenes with matching InfoLandmark nodes.
func test_carryover_capture_and_restore_with_matching_landmarks() -> void:
	# Outgoing Map A.
	var map_a: Node3D = Node3D.new()
	map_a.name = "MapA"
	add_child_autofree(map_a)

	var landmark_a: InfoLandmark = LANDMARK_SCENE.instantiate() as InfoLandmark
	landmark_a.landmark_name = &"corridor_link"
	map_a.add_child(landmark_a)
	landmark_a.global_position = Vector3(4.0, 0.0, 6.0)

	var player_a: MockCarryoverPlayer = MockCarryoverPlayer.new()
	map_a.add_child(player_a)
	player_a.setup_components()
	player_a.global_position = Vector3(5.5, 0.2, 8.0)
	player_a.global_rotation = Vector3(0.0, 0.4, 0.0)
	player_a.health_component.current_health = 73

	var rocket: Node3D = (ResourceLoader.load(ROCKET_SCENE_PATH) as PackedScene).instantiate()
	player_a.weapon_holder.add_child(rocket)
	player_a.weapon_inventory_component.register_weapon(rocket)

	KeycardSystem.add_card(&"sector_b_key")

	var carryover: LevelTransitionCarryover = LevelTransitionCarryover.new()
	carryover.arm(&"corridor_link", &"fallback_spawn", true)
	assert_true(carryover.capture_from_scene(map_a), "Capture from Map A must succeed.")
	assert_true(carryover.has_landmark_offset, "Matching outgoing landmark must be recorded.")

	# Incoming Map B with matching InfoLandmark at a different origin.
	var map_b: Node3D = Node3D.new()
	map_b.name = "MapB"
	add_child_autofree(map_b)

	var landmark_b: InfoLandmark = LANDMARK_SCENE.instantiate() as InfoLandmark
	landmark_b.landmark_name = &"corridor_link"
	map_b.add_child(landmark_b)
	landmark_b.global_position = Vector3(40.0, 5.0, -10.0)

	var player_b: MockCarryoverPlayer = MockCarryoverPlayer.new()
	map_b.add_child(player_b)
	player_b.setup_components()
	player_b.global_position = Vector3(0.0, 0.0, 0.0)

	# Simulate keycard clear if not preserved; carryover.apply_to_scene restores them.
	KeycardSystem.clear_inventory()
	assert_true(carryover.apply_to_scene(map_b), "Restore onto Map B must succeed.")

	assert_eq(player_b.health_component.current_health, 73, "Player health must carry over.")
	assert_not_null(
		player_b.weapon_inventory_component.slots[3], "Rocket weapon must carry over in slot 3."
	)
	assert_true(KeycardSystem.has_card(&"sector_b_key"), "Preserved keycards must carry over.")
	assert_almost_eq(player_b.global_position.x, 41.5, 0.001, "Landmark X offset must match.")
	assert_almost_eq(player_b.global_position.y, 5.2, 0.001, "Landmark Y offset must match.")
	assert_almost_eq(player_b.global_position.z, -8.0, 0.001, "Landmark Z offset must match.")
	assert_almost_eq(player_b.global_rotation.y, 0.4, 0.001, "Landmark yaw offset must match.")


## Verifies fallback to target_spawn_anchor and default player spawn when landmark is missing.
func test_carryover_falls_back_to_spawn_anchor_or_default_when_landmark_missing() -> void:
	var map_a: Node3D = Node3D.new()
	add_child_autofree(map_a)
	var player_a: MockCarryoverPlayer = MockCarryoverPlayer.new()
	map_a.add_child(player_a)
	player_a.setup_components()
	player_a.health_component.current_health = 55

	var carryover: LevelTransitionCarryover = LevelTransitionCarryover.new()
	carryover.arm(&"missing_landmark", &"EntryAnchor", false)
	assert_true(carryover.capture_from_scene(map_a))

	# Map B has no InfoLandmark, but has a Marker3D named EntryAnchor.
	var map_b: Node3D = Node3D.new()
	add_child_autofree(map_b)
	var anchor: Marker3D = Marker3D.new()
	anchor.name = "EntryAnchor"
	map_b.add_child(anchor)
	anchor.global_position = Vector3(15.0, 3.0, -7.0)

	var player_b: MockCarryoverPlayer = MockCarryoverPlayer.new()
	map_b.add_child(player_b)
	player_b.setup_components()
	player_b.global_position = Vector3(1.0, 1.0, 1.0)

	assert_true(carryover.apply_to_scene(map_b))
	assert_almost_eq(player_b.global_position.x, 15.0, 0.001, "Should fall back to spawn anchor.")
	assert_almost_eq(player_b.global_position.y, 3.0, 0.001)
	assert_almost_eq(player_b.global_position.z, -7.0, 0.001)
	assert_eq(player_b.health_component.current_health, 55)

	# Map C has neither InfoLandmark nor EntryAnchor -> keeps default Player transform.
	var map_c: Node3D = Node3D.new()
	add_child_autofree(map_c)
	var player_c: MockCarryoverPlayer = MockCarryoverPlayer.new()
	map_c.add_child(player_c)
	player_c.setup_components()
	player_c.global_position = Vector3(22.0, 4.0, 9.0)

	assert_true(carryover.apply_to_scene(map_c))
	assert_almost_eq(player_c.global_position.x, 22.0, 0.001, "Should keep default spawn X.")
	assert_almost_eq(player_c.global_position.y, 4.0, 0.001, "Should keep default spawn Y.")
	assert_almost_eq(player_c.global_position.z, 9.0, 0.001, "Should keep default spawn Z.")


## Verifies KeycardSystem preserves cards on scene_changed only during active carryover.
func test_keycard_system_preserves_cards_during_carryover_and_clears_otherwise() -> void:
	KeycardSystem.add_card(&"red_card")
	Global.transition_carryover.arm(&"", &"", true)

	# Simulate SceneTree.scene_changed firing while carryover preserves keycards.
	KeycardSystem._on_scene_changed()
	assert_true(
		KeycardSystem.has_card(&"red_card"),
		"KeycardSystem must preserve cards when carryover preserve_keycards is active."
	)

	# Global._on_scene_changed clears cached_data, but must NOT clear transition_carryover.
	Global.cache_value(&"ephemeral", 123)
	Global._on_scene_changed()
	assert_null(Global.get_cached_value(&"ephemeral"))
	assert_true(
		Global.transition_carryover.is_active(),
		"Global.transition_carryover must survive Global._on_scene_changed()."
	)

	# Once carryover clears, normal scene change must clear keycards.
	Global.transition_carryover.clear()
	KeycardSystem._on_scene_changed()
	assert_false(
		KeycardSystem.has_card(&"red_card"),
		"KeycardSystem must clear cards on normal scene changes without carryover."
	)


## Verifies carryover state is cleared on FastLevelLoader and SceneTransition load failures.
func test_carryover_cleared_on_transition_failure() -> void:
	Global.transition_carryover.arm(&"corridor_a", &"spawn_a", true)
	assert_true(Global.transition_carryover.is_active())

	FastLevelLoader.load_scene_fast("res://levels/missing_changelevel_target.tscn")
	assert_push_error_count(1)
	assert_false(
		Global.transition_carryover.is_active(),
		"FastLevelLoader failure must clear pending carryover."
	)
	FastLevelLoader.dismiss_error_overlay()

	Global.transition_carryover.arm(&"corridor_b", &"spawn_b", true)
	assert_true(Global.transition_carryover.is_active())

	SceneTransition.change_scene_to_file("res://levels/missing_changelevel_target.tscn", 0.0)
	assert_push_error_count(2)
	assert_false(
		Global.transition_carryover.is_active(),
		"SceneTransition failure must clear pending carryover."
	)
	SceneTransition.dismiss_error_overlay()


## Verifies TriggerChangelevel exports and safe handling when target_scene_path is empty.
func test_trigger_changelevel_empty_path_warns_without_arming_carryover() -> void:
	var trigger: TriggerChangelevel = CHANGELEVEL_SCENE.instantiate() as TriggerChangelevel
	add_child_autofree(trigger)

	assert_true(trigger is BaseTriggerArea3D)
	assert_eq(trigger.target_scene_path, "")
	assert_true(trigger.use_fast_loader)
	assert_true(trigger.preserve_keycards)

	var dummy_player: Node3D = Node3D.new()
	dummy_player.name = "Player"
	dummy_player.add_to_group(&"player")
	add_child_autofree(dummy_player)

	trigger._on_body_entered(dummy_player)
	assert_false(
		Global.transition_carryover.is_active(), "Empty target_scene_path must not arm carryover."
	)
	assert_false(trigger._has_triggered, "Empty target_scene_path must not consume trigger.")
