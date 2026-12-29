## Unit tests for HealthDispenser verifying health reservoir, healing logic, and screen updates.
class_name TestHealthDispenser
extends GutTest

const HEALTH_DISPENSER_SCRIPT: GDScript = preload("res://interactables/health_dispenser.gd")
const HEALTH_DISPENSER_SCENE: PackedScene = preload("res://interactables/health_dispenser.tscn")
const HEALTH_COMPONENT_SCRIPT: GDScript = preload("res://core/components/health_component.gd")

## Primary HealthDispenser node instance under test.
var _dispenser: HealthDispenser = null


## Prepares a clean HealthDispenser instance before each test execution.
func before_each() -> void:
	print("TestHealthDispenser: before_each() setup started.")
	_dispenser = HEALTH_DISPENSER_SCRIPT.new()
	add_child_autofree(_dispenser)


## Cleans up HealthDispenser reference after each test execution.
func after_each() -> void:
	print("TestHealthDispenser: after_each() cleanup completed.")
	if is_instance_valid(_dispenser):
		_dispenser.queue_free()
	_dispenser = null
	await get_tree().process_frame


## Verifies default dispenser health initialization and reservoir configuration.
func test_initialization() -> void:
	print("TestHealthDispenser: test_initialization() executing.")
	assert_eq(_dispenser.max_dispenser_health, 200, "Default max_dispenser_health should be 200.")
	var current_hp: int = _dispenser.get("_current_dispenser_health")
	assert_eq(current_hp, 200, "Initial reservoir health should match max_dispenser_health.")


## Verifies that interact_held dispenses health to injured player character.
func test_interact_held_healing() -> void:
	print("TestHealthDispenser: test_interact_held_healing() executing.")
	var player: CharacterBody3D = CharacterBody3D.new()
	add_child_autofree(player)

	var comps: Node = Node.new()
	comps.name = "Components"
	player.add_child(comps)

	var health_comp: Node = HEALTH_COMPONENT_SCRIPT.new()
	health_comp.name = "HealthComponent"
	comps.add_child(health_comp)
	health_comp.set("max_health", 100)
	health_comp.set("current_health", 50)

	_dispenser.set("_player_health_component", health_comp)
	_dispenser.set("_last_heal_time", 0)

	_dispenser.interact_held(player)

	var new_hp: int = health_comp.get("current_health")
	assert_eq(new_hp, 75, "Player health should increase by heal_amount (25 HP).")

	var remaining_dispenser_hp: int = _dispenser.get("_current_dispenser_health")
	assert_eq(remaining_dispenser_hp, 175, "Dispenser reservoir should decrease by 25 HP.")


## Verifies screen texture update logic across player health threshold brackets.
func test_update_screen() -> void:
	print("TestHealthDispenser: test_update_screen() executing.")
	var sprite: Sprite3D = Sprite3D.new()
	add_child_autofree(sprite)
	_dispenser.screen_sprite = sprite

	var health_comp: Node = HEALTH_COMPONENT_SCRIPT.new()
	add_child_autofree(health_comp)
	health_comp.set("max_health", 100)
	health_comp.set("current_health", 20)

	var tex_low: Texture2D = Texture2D.new()
	var tex_high: Texture2D = Texture2D.new()
	_dispenser.tex_low_health = tex_low
	_dispenser.tex_ready_health = tex_high

	_dispenser.set("_player_health_component", health_comp)

	@warning_ignore("unsafe_method_access")
	_dispenser.call("_update_screen")
	assert_eq(
		_dispenser.screen_sprite.texture, tex_low, "Low health ratio should set tex_low_health."
	)

	health_comp.set("current_health", 100)
	@warning_ignore("unsafe_method_access")
	_dispenser.call("_update_screen")
	assert_eq(
		_dispenser.screen_sprite.texture, tex_high, "Full health ratio should set tex_ready_health."
	)


## Verifies depleted state hides reservoir/screen/conduit and shows medieval text.
func test_depleted_state_closes_and_hides_parts() -> void:
	print("TestHealthDispenser: test_depleted_state_closes_and_hides_parts() executing.")
	var inst: HealthDispenser = HEALTH_DISPENSER_SCENE.instantiate() as HealthDispenser
	add_child_autofree(inst)

	var player: CharacterBody3D = CharacterBody3D.new()
	add_child_autofree(player)
	var comps: Node = Node.new()
	comps.name = "Components"
	player.add_child(comps)
	var health_comp: Node = HEALTH_COMPONENT_SCRIPT.new()
	health_comp.name = "HealthComponent"
	comps.add_child(health_comp)
	health_comp.set("max_health", 500)
	health_comp.set("current_health", 100)

	inst.set("_player_health_component", health_comp)
	inst.set("_current_dispenser_health", 25)
	inst.set("_last_heal_time", 0)

	inst.interact_held(player)

	assert_eq(inst.get("_current_dispenser_health"), 0, "Dispenser should reach 0 HP.")
	assert_true(inst.get("_is_depleted"), "Dispenser should mark _is_depleted true.")
	assert_false(inst.health_cylinder.visible, "Health bar cylinder should hide on depletion.")
	assert_false(inst.screen_sprite.visible, "Screen sprite should hide on depletion.")
	assert_true(inst.depleted_label.visible, "Depleted label should become visible.")
	assert_eq(
		inst.depleted_label.text, "Out of Lifeblood!", "Depleted label should show medieval text."
	)


## Verifies repeated tentacle updates reuse two dynamic surfaces in place without teardown.
func test_tentacle_mesh_reuses_two_surfaces_in_place() -> void:
	var inst: HealthDispenser = HEALTH_DISPENSER_SCENE.instantiate() as HealthDispenser
	assert_not_null(inst)
	add_child_autofree(inst)

	var conduit_mesh: ArrayMesh = inst.get("_conduit_mesh") as ArrayMesh
	var mesh_instance: MeshInstance3D = inst.get("_conduit_mesh_instance") as MeshInstance3D
	assert_not_null(conduit_mesh, "Dispenser should create _conduit_mesh on ready.")
	assert_not_null(mesh_instance, "Dispenser should create _conduit_mesh_instance on ready.")
	assert_eq(conduit_mesh.get_surface_count(), 2, "Tentacle mesh must start with 2 surfaces.")
	assert_eq(
		conduit_mesh.surface_get_material(0),
		HealthDispenser.get_octopus_material(),
		"Surface 0 must use resolved octopus material."
	)
	assert_eq(
		conduit_mesh.surface_get_material(1),
		inst.get("_sucker_material"),
		"Surface 1 must use _sucker_material."
	)

	var surf0: Dictionary = RenderingServer.mesh_get_surface(conduit_mesh.get_rid(), 0)
	var surf1: Dictionary = RenderingServer.mesh_get_surface(conduit_mesh.get_rid(), 1)
	var fmt0: int = int(surf0.get("format", 0))
	var fmt1: int = int(surf1.get("format", 0))
	assert_true(
		(fmt0 & Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE) != 0,
		"Surface 0 must enable ARRAY_FLAG_USE_DYNAMIC_UPDATE."
	)
	assert_true(
		(fmt1 & Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE) != 0,
		"Surface 1 must enable ARRAY_FLAG_USE_DYNAMIC_UPDATE."
	)
	assert_eq(
		fmt0 & Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES,
		0,
		"Surface 0 must omit ARRAY_FLAG_COMPRESS_ATTRIBUTES."
	)
	assert_eq(
		fmt1 & Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES,
		0,
		"Surface 1 must omit ARRAY_FLAG_COMPRESS_ATTRIBUTES."
	)
	assert_gt(
		mesh_instance.custom_aabb.size.x,
		inst.max_reach * 2.0,
		"custom_aabb must cover max_reach with padding."
	)

	var verts_before: PackedVector3Array = (
		(inst.get("_conduit_verts") as PackedVector3Array).duplicate()
	)
	var initial_updates: int = int(inst.get("_tentacle_update_count"))

	for i: int in range(20):
		inst.set("_active_weight", 1.0)
		inst.set("_organic_phase", float(i) * 0.15)
		inst.set("_current_target_pos", Vector3(0.5 + float(i) * 0.02, 1.05, 1.2))
		inst.call("_update_tentacle_visuals")

	assert_eq(
		int(inst.get("_tentacle_update_count")),
		initial_updates + 20,
		"Direct _update_tentacle_visuals calls must execute even when headless/offscreen."
	)
	assert_eq(
		conduit_mesh.get_surface_count(),
		2,
		"Repeated updates must keep exactly 2 surfaces without surface teardown."
	)
	assert_eq(
		conduit_mesh.surface_get_material(0),
		HealthDispenser.get_octopus_material(),
		"Surface 0 material must remain assigned across in-place updates."
	)
	assert_eq(
		conduit_mesh.surface_get_material(1),
		inst.get("_sucker_material"),
		"Surface 1 material must remain assigned across in-place updates."
	)
	var verts_after: PackedVector3Array = inst.get("_conduit_verts") as PackedVector3Array
	assert_eq(verts_after.size(), verts_before.size(), "Vertex buffer size must remain constant.")
	assert_ne(
		verts_after[verts_after.size() - 2],
		verts_before[verts_before.size() - 2],
		"Tip ring vertices must update in place when target moves."
	)


## Verifies offscreen visibility gates tentacle processing while interact_held still heals.
func test_offscreen_gates_visual_updates_while_healing_works() -> void:
	var inst: HealthDispenser = HEALTH_DISPENSER_SCENE.instantiate() as HealthDispenser
	assert_not_null(inst)
	add_child_autofree(inst)

	var notifier: VisibleOnScreenNotifier3D = (
		inst.get("_screen_notifier") as VisibleOnScreenNotifier3D
	)
	assert_not_null(notifier, "Dispenser must create a VisibleOnScreenNotifier3D.")
	assert_gt(
		notifier.aabb.size.x, inst.max_reach * 2.0, "Screen notifier AABB must cover max_reach."
	)
	assert_false(notifier.is_on_screen(), "Headless test dispenser starts offscreen.")

	var player: CharacterBody3D = CharacterBody3D.new()
	player.add_to_group(&"player")
	player.position = Vector3(0.4, 0.0, 1.1)
	add_child_autofree(player)

	var comps: Node = Node.new()
	comps.name = "Components"
	player.add_child(comps)

	var health_comp: Node = HEALTH_COMPONENT_SCRIPT.new()
	health_comp.name = "HealthComponent"
	comps.add_child(health_comp)
	health_comp.set("max_health", 100)
	health_comp.set("current_health", 40)

	var updates_before: int = int(inst.get("_tentacle_update_count"))
	inst.call("_on_body_entered", player)

	assert_true(bool(inst.get("_is_tentacle_active")), "Player entry must mark tentacle active.")
	assert_false(inst.is_processing(), "Offscreen dispenser must keep _process disabled.")
	assert_false(
		inst.is_physics_processing(), "Dispenser must not enable _physics_process for visuals."
	)
	assert_eq(
		int(inst.get("_tentacle_update_count")),
		updates_before,
		"Offscreen entry must not trigger redundant visual rebuilds."
	)

	# Healing via interact_held must continue working while offscreen.
	inst.set("_last_heal_time", 0)
	inst.interact_held(player)
	assert_eq(
		int(health_comp.get("current_health")),
		65,
		"interact_held must still heal player while dispenser is offscreen."
	)
	assert_eq(
		int(inst.get("_current_dispenser_health")),
		175,
		"Dispenser reservoir must decrement when healing offscreen."
	)

	# Returning to view refreshes the tentacle pose immediately toward player's current position.
	inst.call("_on_screen_entered")
	assert_eq(
		int(inst.get("_tentacle_update_count")),
		updates_before + 1,
		"screen_entered must refresh tentacle visuals once."
	)
	assert_eq(
		inst.get("_current_target_pos"),
		player.global_position + Vector3(0.0, 1.05, 0.0),
		"screen_entered must snap tentacle target to current player position."
	)


## Verifies the final resting tick updates tentacle visuals exactly once and disables _process.
func test_resting_tick_updates_tentacle_once() -> void:
	var inst: HealthDispenser = HEALTH_DISPENSER_SCENE.instantiate() as HealthDispenser
	assert_not_null(inst)
	add_child_autofree(inst)

	var rest_tip: Vector3 = inst.call("_get_rest_tip_world_pos")
	inst.set("_nearby_player", null)
	inst.set("_is_tentacle_active", true)
	inst.set("_active_weight", 0.0005)
	inst.set("_organic_phase", 0.0)
	inst.set("_current_target_pos", rest_tip + Vector3(0.001, 0.0, 0.0))
	inst.set_process(true)

	var updates_before: int = int(inst.get("_tentacle_update_count"))
	inst._process(0.016)

	assert_eq(
		int(inst.get("_tentacle_update_count")),
		updates_before + 1,
		"Resting tick must call _update_tentacle_visuals exactly once, not twice."
	)
	assert_false(bool(inst.get("_is_tentacle_active")), "Resting tick must clear active flag.")
	assert_false(inst.is_processing(), "Resting tick must disable _process.")
	assert_eq(
		inst.get("_current_target_pos"),
		rest_tip,
		"Resting tick must snap _current_target_pos to rest_tip."
	)


## Benchmarks 600 active tentacle updates with in-place vertex uploads.
func test_tentacle_update_benchmark_600_ticks() -> void:
	var inst: HealthDispenser = HEALTH_DISPENSER_SCENE.instantiate() as HealthDispenser
	assert_not_null(inst)
	add_child_autofree(inst)

	var conduit_mesh: ArrayMesh = inst.get("_conduit_mesh") as ArrayMesh
	var start_usec: int = Time.get_ticks_usec()
	for i: int in range(600):
		inst.set("_active_weight", 1.0)
		inst.set("_organic_phase", float(i) * 0.04)
		inst.set("_current_target_pos", Vector3(0.4 + sin(float(i) * 0.05) * 0.3, 1.05, 1.2))
		inst.call("_update_tentacle_visuals")
	var elapsed_usec: int = Time.get_ticks_usec() - start_usec

	print(
		(
			"HealthDispenser 600-tick benchmark: %.2f ms (%.2f us/tick)"
			% [float(elapsed_usec) / 1000.0, float(elapsed_usec) / 600.0]
		)
	)
	assert_eq(conduit_mesh.get_surface_count(), 2, "Mesh must keep 2 surfaces after 600 ticks.")
	assert_gt(elapsed_usec, 0, "Benchmark timer should measure positive elapsed time.")
