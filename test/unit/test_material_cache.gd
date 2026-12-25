extends GutTest

## A GUT test script for the [MaterialCache] class validating shader caching logic.
var test_name: String = "Test MaterialCache"


func before_each() -> void:
	print("Clearing MaterialCache before test...")
	MaterialCache.clear_cache()


func test_get_instance() -> void:
	print("Testing MaterialCache.get_instance()...")
	var mock_mat: StandardMaterial3D = StandardMaterial3D.new()
	var inst1: Material = MaterialCache.get_instance(mock_mat)
	assert_not_null(inst1, "Should create a cached instance")
	assert_ne(inst1, mock_mat, "Cached instance should be a duplicate of original")

	var inst2: Material = MaterialCache.get_instance(mock_mat)
	assert_eq(inst1, inst2, "Subsequent calls should return the same cached instance")


func test_get_instance_null() -> void:
	print("Testing MaterialCache.get_instance() with null...")
	var inst: Material = MaterialCache.get_instance(null)
	assert_null(inst, "Null input should return null")


func test_clear_cache() -> void:
	print("Testing MaterialCache.clear_cache()...")
	var mock_mat: StandardMaterial3D = StandardMaterial3D.new()
	var inst1: Material = MaterialCache.get_instance(mock_mat)

	MaterialCache.clear_cache()

	var inst2: Material = MaterialCache.get_instance(mock_mat)
	assert_ne(inst1, inst2, "After clearing cache, a new instance should be created")


func test_release_variant() -> void:
	var mock_mat: StandardMaterial3D = StandardMaterial3D.new()
	var var1: Material = MaterialCache.get_variant(mock_mat, "btn_1")
	var var2: Material = MaterialCache.get_variant(mock_mat, "btn_2")
	assert_not_null(var1)
	assert_not_null(var2)
	assert_eq(MaterialCache.get_variant(mock_mat, "btn_1"), var1)

	MaterialCache.release_variant(null, "btn_1")
	MaterialCache.release_variant(mock_mat, "btn_1")

	var var1_after: Material = MaterialCache.get_variant(mock_mat, "btn_1")
	assert_ne(var1_after, var1, "Released variant should be evicted and recreated on demand")
	assert_eq(
		MaterialCache.get_variant(mock_mat, "btn_2"),
		var2,
		"Unrelated variants should remain cached"
	)


func _request_and_drop_instance(base_mat: Material) -> int:
	var temp_inst: Material = MaterialCache.get_instance(base_mat)
	assert_not_null(temp_inst, "Helper should receive a valid cached instance")
	return temp_inst.get_instance_id()


func _request_and_drop_variant(base_mat: Material, variant_key: String) -> int:
	var temp_inst: Material = MaterialCache.get_variant(base_mat, variant_key)
	assert_not_null(temp_inst, "Helper should receive a valid cached variant")
	return temp_inst.get_instance_id()


func test_get_variant_reuses_while_referenced() -> void:
	var mock_mat: StandardMaterial3D = StandardMaterial3D.new()
	var var1: Material = MaterialCache.get_variant(mock_mat, "shared_key")
	assert_not_null(var1, "Should create a cached variant")
	assert_ne(var1, mock_mat, "Cached variant should be a duplicate of original")

	var var2: Material = MaterialCache.get_variant(mock_mat, "shared_key")
	assert_eq(var1, var2, "Subsequent variant calls should return the same cached instance")

	var var_other: Material = MaterialCache.get_variant(mock_mat, "other_key")
	assert_ne(var1, var_other, "Different variant keys should produce distinct clones")


func test_get_instance_prunes_and_reallocates_when_unreferenced() -> void:
	var mock_mat: StandardMaterial3D = StandardMaterial3D.new()
	var old_id: int = _request_and_drop_instance(mock_mat)

	assert_eq(
		MaterialCache._material_cache.size(),
		1,
		"Expired weakref entry should remain in dictionary until lookup or prune"
	)

	var fresh_inst: Material = MaterialCache.get_instance(mock_mat)
	assert_not_null(fresh_inst, "Lookup after expiration should allocate a fresh clone")
	assert_ne(
		fresh_inst.get_instance_id(),
		old_id,
		"Fresh clone after weakref expiration should be a new Material instance"
	)
	assert_eq(
		MaterialCache._material_cache.size(),
		1,
		"Expired entry should be replaced in-place without growing cache size"
	)


func test_get_variant_prunes_and_reallocates_when_unreferenced() -> void:
	var mock_mat: StandardMaterial3D = StandardMaterial3D.new()
	var old_id: int = _request_and_drop_variant(mock_mat, "ephemeral_variant")

	var fresh_variant: Material = MaterialCache.get_variant(mock_mat, "ephemeral_variant")
	assert_not_null(fresh_variant, "Variant lookup after expiration should allocate a fresh clone")
	assert_ne(
		fresh_variant.get_instance_id(),
		old_id,
		"Fresh variant after weakref expiration should be a new Material instance"
	)


func test_prune_dead_entries_removes_only_expired_refs() -> void:
	var base_live: StandardMaterial3D = StandardMaterial3D.new()
	var base_dead: StandardMaterial3D = StandardMaterial3D.new()

	var live_inst: Material = MaterialCache.get_instance(base_live)
	assert_not_null(live_inst)
	var dropped_id: int = _request_and_drop_variant(base_dead, "dead_variant")
	assert_ne(dropped_id, 0, "Dropped variant should have had a valid instance ID")

	assert_eq(MaterialCache._material_cache.size(), 2, "Cache should track live and expired keys")

	var pruned_count: int = MaterialCache.prune_dead_entries()
	assert_eq(pruned_count, 1, "prune_dead_entries() should remove exactly one expired entry")
	assert_eq(
		MaterialCache._material_cache.size(),
		1,
		"Cache should retain only the live referenced entry after pruning"
	)

	var still_live: Material = MaterialCache.get_instance(base_live)
	assert_eq(still_live, live_inst, "Live cached material should remain reusable after pruning")


func test_rook_trap_draw_path_lines_reuses_cached_material() -> void:
	var trap: RookTrap = RookTrap.new()
	var moving_body: AnimatableBody3D = AnimatableBody3D.new()
	moving_body.name = "MovingBody"
	var player_hitbox: Area3D = Area3D.new()
	player_hitbox.name = "PlayerHitbox"
	moving_body.add_child(player_hitbox)
	trap.add_child(moving_body)

	var path_container: Node3D = Node3D.new()
	path_container.name = "PathLines"
	trap.add_child(path_container)

	var marker: Marker3D = Marker3D.new()
	trap.add_child(marker)
	marker.position = Vector3(0.0, 0.0, 5.0)
	trap.markers = [marker]

	add_child_autofree(trap)
	assert_eq(path_container.get_child_count(), 1, "Initial _ready() should create one track mesh")
	var first_mesh: MeshInstance3D = path_container.get_child(0) as MeshInstance3D
	var first_box: BoxMesh = first_mesh.mesh as BoxMesh
	var first_mat: Material = first_box.material
	assert_not_null(first_mat, "Track mesh should have a cached StandardMaterial3D")

	trap._draw_path_lines()
	var latest_mesh: MeshInstance3D = (
		path_container.get_child(path_container.get_child_count() - 1) as MeshInstance3D
	)
	var second_box: BoxMesh = latest_mesh.mesh as BoxMesh
	var second_mat: Material = second_box.material
	assert_eq(
		first_mat,
		second_mat,
		"Repeated RookTrap._draw_path_lines() calls should reuse the same cached material"
	)
	assert_eq(
		MaterialCache._material_cache.size(),
		1,
		"RookTrap should only register a single cache key across repeated calls"
	)


func test_per_instance_callers_do_not_pollute_material_cache() -> void:
	var shader: Shader = Shader.new()
	shader.code = "shader_type spatial;\nvoid fragment() { ALBEDO = vec3(1.0); }"
	var base_shader_mat: ShaderMaterial = ShaderMaterial.new()
	base_shader_mat.shader = shader

	# BurnableObstacle
	var obstacle: BurnableObstacle = BurnableObstacle.new()
	var obs_mesh: MeshInstance3D = MeshInstance3D.new()
	obs_mesh.mesh = QuadMesh.new()
	obs_mesh.mesh.surface_set_material(0, base_shader_mat)
	obstacle.mesh_instance = obs_mesh
	obstacle.add_child(obs_mesh)
	obstacle._initialize_material_state()
	var obs_mat: Material = obs_mesh.get_surface_override_material(0)
	assert_not_null(obs_mat, "BurnableObstacle should assign a unique material override")
	assert_ne(obs_mat, base_shader_mat, "BurnableObstacle should duplicate its shader material")
	obstacle.free()

	# VolumetricFire
	var fire: VolumetricFire = VolumetricFire.new()
	var fire_mesh: MeshInstance3D = MeshInstance3D.new()
	fire_mesh.mesh = QuadMesh.new()
	fire_mesh.material_override = base_shader_mat
	fire.mesh_instance = fire_mesh
	fire.add_child(fire_mesh)
	fire._cache_material()
	assert_not_null(fire_mesh.material_override, "VolumetricFire should assign a material override")
	assert_ne(
		fire_mesh.material_override,
		base_shader_mat,
		"VolumetricFire should duplicate its shader material"
	)
	fire.free()

	assert_eq(
		MaterialCache._material_cache.size(),
		0,
		"Per-instance callers must not add entries to MaterialCache"
	)
