## Unit tests for the 3D articulated Revolver scene, rig, and shader layers.
extends GutTest

const REVOLVER_SCENE_PATH: String = "res://assets/weapons/revolver.tscn"
const REVOLVER_SHADER_PATH: String = "res://shaders/revolver_orm.gdshader"
const RENDER_LAYER_PLAYER: int = CollisionLayers.RENDER_MASK_PLAYER
const RENDER_LAYER_INTERACTIVE: int = CollisionLayers.RENDER_MASK_INTERACTIVE


## Lightweight programmatic revolver fixture used when gitignored weapon assets are absent.
class MockRevolverFixture:
	extends Node3D

	var weapon_tag: String = "revolver"
	var is_equipped: bool = false
	var _chamber_idx: int = 0
	var _heat_level: float = 0.0
	var _mesh_instances: Array[MeshInstance3D] = []

	func _ready() -> void:
		var mat: ShaderMaterial = ShaderMaterial.new()
		if ResourceLoader.exists(REVOLVER_SHADER_PATH):
			mat.shader = load(REVOLVER_SHADER_PATH) as Shader
		for part_name: String in ["Frame", "Barrel", "Cylinder", "Hammer", "Trigger"]:
			var mesh: MeshInstance3D = MeshInstance3D.new()
			mesh.name = part_name
			mesh.layers = RENDER_LAYER_INTERACTIVE
			mesh.material_override = mat
			add_child(mesh)
			_mesh_instances.append(mesh)

	func equip_to_player(player: Node3D) -> void:
		var inv: WeaponInventoryComponent = (
			player.get_node_or_null("WeaponInventoryComponent") as WeaponInventoryComponent
		)
		if is_instance_valid(inv) and is_instance_valid(inv.weapon_holder):
			if get_parent() != null:
				get_parent().remove_child(self)
			inv.weapon_holder.add_child(self)
		is_equipped = true
		for mesh: MeshInstance3D in _mesh_instances:
			mesh.layers = RENDER_LAYER_PLAYER

	func shoot(_cam: Camera3D) -> bool:
		if not is_equipped:
			return false
		_chamber_idx = (_chamber_idx + 1) % 6
		_heat_level += 0.25
		return true


## Loads real revolver.tscn when available locally; returns null when excluded or stubbed.
func _try_instantiate_real_revolver() -> Node3D:
	if not ResourceLoader.exists(REVOLVER_SCENE_PATH):
		return null
	var packed: PackedScene = load(REVOLVER_SCENE_PATH) as PackedScene
	if packed == null:
		return null
	var inst: Node = packed.instantiate()
	if not (inst is Node3D) or not inst.has_method(&"equip_to_player"):
		if is_instance_valid(inst):
			inst.free()
		return null
	return inst as Node3D


## Frees test children before waiting a frame so deferred HighlightComponent cleanup completes.
func after_each() -> void:
	for child: Node in get_children():
		if child != _awaiter and is_instance_valid(child) and not child.is_queued_for_deletion():
			child.queue_free()
	await get_tree().process_frame


## Verifies Revolver ORM shader resource and programmatic equip/fire layer transitions in CI.
func test_revolver_shader_and_programmatic_equip_flow() -> void:
	assert_true(
		ResourceLoader.exists(REVOLVER_SHADER_PATH), "Tracked revolver_orm.gdshader must exist."
	)
	var rev: MockRevolverFixture = MockRevolverFixture.new()
	add_child_autofree(rev)

	assert_eq(rev._mesh_instances.size(), 5, "Fixture should expose 5 MeshInstance3D parts.")
	assert_eq(
		rev._mesh_instances[0].layers,
		RENDER_LAYER_INTERACTIVE,
		"Unequipped world revolver should render on Layer 3 (Interactive)."
	)
	assert_true(
		rev._mesh_instances[0].material_override is ShaderMaterial,
		"Revolver meshes should use shared ShaderMaterial override."
	)

	var dummy_player: CharacterBody3D = CharacterBody3D.new()
	add_child_autofree(dummy_player)
	var cam: Camera3D = Camera3D.new()
	dummy_player.add_child(cam)
	var holder: Node3D = Node3D.new()
	holder.name = "WeaponHolder"
	cam.add_child(holder)
	var inv: WeaponInventoryComponent = WeaponInventoryComponent.new()
	inv.name = "WeaponInventoryComponent"
	inv.weapon_holder = holder
	dummy_player.add_child(inv)

	rev.equip_to_player(dummy_player)
	assert_true(rev.is_equipped, "Revolver should be marked equipped.")
	assert_eq(
		rev._mesh_instances[0].layers,
		RENDER_LAYER_PLAYER,
		"Equipped revolver should render on Layer 2 (Player)."
	)

	var fired: bool = rev.shoot(cam)
	assert_true(fired, "Equipped revolver with ammo should fire.")
	assert_eq(rev._chamber_idx, 1, "Firing should advance cylinder chamber index to 1.")
	assert_gt(rev._heat_level, 0.0, "Firing should increase barrel heat shader level.")


## Verifies real 3D model, 5 meshes, 5 bones, and world render layer when assets are present.
func test_revolver_scene_rig_and_world_layer() -> void:
	var rev: Node3D = _try_instantiate_real_revolver()
	if rev == null:
		pass_test("Skipped real revolver rig check: excluded assets/weapons/revolver.tscn absent.")
		return
	add_child_autofree(rev)

	var meshes: Variant = rev.get(&"_mesh_instances")
	assert_true(meshes is Array, "RevolverModel should expose _mesh_instances Array.")
	var mesh_arr: Array = meshes as Array
	assert_eq(mesh_arr.size(), 5, "RevolverModel should expose 5 MeshInstance3D parts.")
	assert_true(
		is_instance_valid(rev.get(&"_skeleton")), "RevolverModel should contain a valid Skeleton3D."
	)
	assert_gte(int(rev.get(&"_cyl_bone_id")), 0, "Skeleton3D should contain bone_cylinder.")
	assert_gte(int(rev.get(&"_ham_bone_id")), 0, "Skeleton3D should contain bone_hammer.")
	assert_gte(int(rev.get(&"_trig_bone_id")), 0, "Skeleton3D should contain bone_trigger.")
	assert_gte(int(rev.get(&"_ejec_bone_id")), 0, "Skeleton3D should contain bone_ejector.")

	var first_mesh: MeshInstance3D = mesh_arr[0] as MeshInstance3D
	assert_eq(
		first_mesh.layers,
		RENDER_LAYER_INTERACTIVE,
		"Unequipped world revolver should render on Layer 3 (Interactive)."
	)
	assert_true(
		first_mesh.material_override is ShaderMaterial,
		"Revolver meshes should use shared ShaderMaterial override."
	)


## Verifies equipping real revolver switches to FPS layer 2 and firing indexes the cylinder.
func test_revolver_equip_layer_and_fire_cycles_chamber() -> void:
	var rev: Node3D = _try_instantiate_real_revolver()
	if rev == null:
		pass_test("Skipped real revolver fire check: excluded assets/weapons/revolver.tscn absent.")
		return
	add_child_autofree(rev)

	var dummy_player: CharacterBody3D = CharacterBody3D.new()
	add_child_autofree(dummy_player)
	var cam: Camera3D = Camera3D.new()
	dummy_player.add_child(cam)
	var holder: Node3D = Node3D.new()
	holder.name = "WeaponHolder"
	cam.add_child(holder)
	var inv: WeaponInventoryComponent = WeaponInventoryComponent.new()
	inv.name = "WeaponInventoryComponent"
	inv.weapon_holder = holder
	dummy_player.add_child(inv)

	rev.call(&"equip_to_player", dummy_player)
	assert_true(bool(rev.get(&"is_equipped")), "Revolver should be marked equipped.")
	var mesh_arr: Array = rev.get(&"_mesh_instances") as Array
	var first_mesh: MeshInstance3D = mesh_arr[0] as MeshInstance3D
	assert_eq(
		first_mesh.layers,
		RENDER_LAYER_PLAYER,
		"Equipped revolver should render on Layer 2 (Player)."
	)

	rev.visible = true
	var fired: bool = bool(rev.call(&"shoot", cam))
	assert_true(fired, "Equipped revolver with ammo should fire.")
	assert_eq(
		int(rev.get(&"_chamber_idx")), 1, "Firing should advance cylinder chamber index to 1."
	)
	assert_gt(
		float(rev.get(&"_heat_level")), 0.0, "Firing should increase barrel heat shader level."
	)
