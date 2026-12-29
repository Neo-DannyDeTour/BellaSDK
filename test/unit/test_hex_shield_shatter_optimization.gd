## Regression tests for instanced [HexShield] shatter optimization and mesh cleanup.
class_name TestHexShieldShatterOptimization
extends GutTest

const HEX_SHIELD_SCENE: PackedScene = preload("res://enemies/hex_shield.tscn")
const HEX_SHIELD_SHADER_PATH: String = "res://vfx/hex_shield.gdshader"
const HEX_SHIELD_SHARD_SHADER_PATH: String = "res://vfx/hex_shield_shard.gdshader"


## Verifies hex_shield.gdshader removes nested shatter loops while keeping all uniform contracts.
func test_hex_shield_shader_omits_shatter_loop_and_keeps_uniforms() -> void:
	var source: String = FileAccess.get_file_as_string(HEX_SHIELD_SHADER_PATH)
	assert_gt(source.length(), 0, "hex_shield.gdshader should be readable")
	assert_false(
		source.contains("eval_shattered_hex"), "hex_shield.gdshader must omit eval_shattered_hex()"
	)
	assert_false(
		source.contains("for ("), "hex_shield.gdshader must not run per-pixel shatter loops"
	)

	var expected_uniforms: Array[String] = [
		"uniform vec4 base_color",
		"uniform vec4 rim_color",
		"uniform vec4 hit_color",
		"uniform float hex_density",
		"uniform float emission_energy",
		"uniform float corner_radius",
		"uniform float border_wave_reach",
		"uniform float border_wave_freq",
		"uniform float border_wave_speed",
		"uniform float hit_ring_max_radius",
		"uniform float hit_ring_width",
		"uniform float scatter_distance",
		"instance uniform vec2 shield_size",
		"instance uniform vec2 canvas_size",
		"instance uniform vec3 hit_local_pos",
		"instance uniform float hit_progress",
		"instance uniform float shatter_progress",
	]
	for decl: String in expected_uniforms:
		assert_true(
			source.contains(decl),
			"hex_shield.gdshader should preserve uniform declaration: %s" % decl
		)


## Verifies the instanced shard shader loads cleanly and stays O(1) without loops.
func test_hex_shield_shard_shader_compiles_without_loops() -> void:
	var shader: Shader = ResourceLoader.load(HEX_SHIELD_SHARD_SHADER_PATH) as Shader
	assert_not_null(shader, "hex_shield_shard.gdshader should load as a Shader")
	var source: String = FileAccess.get_file_as_string(HEX_SHIELD_SHARD_SHADER_PATH)
	assert_true(source.contains("INSTANCE_CUSTOM"), "Shard shader should read INSTANCE_CUSTOM")
	assert_true(source.contains("shatter_progress"), "Shard shader should expose shatter_progress")
	assert_true(source.contains("sd_hex("), "Shard shader should evaluate sd_hex()")
	assert_false(source.contains("for ("), "Shard shader must not contain pixel or vertex loops")


## Verifies enemies/hex_shield.tscn disables quad subdivisions and shadow casting.
func test_hex_shield_scene_has_zero_subdivisions_and_shadows_disabled() -> void:
	var shield: HexShield = HEX_SHIELD_SCENE.instantiate() as HexShield
	add_child_autofree(shield)

	assert_not_null(shield.mesh_instance, "HexShield scene should have a MeshInstance3D")
	assert_eq(
		shield.mesh_instance.cast_shadow,
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		"HexShield MeshInstance3D must have shadow casting disabled"
	)
	var quad: QuadMesh = shield.mesh_instance.mesh as QuadMesh
	assert_not_null(quad, "HexShield MeshInstance3D should use a QuadMesh")
	assert_eq(quad.subdivide_width, 0, "QuadMesh subdivide_width must be 0")
	assert_eq(quad.subdivide_depth, 0, "QuadMesh subdivide_depth must be 0")


## Verifies shatter hides mesh_instance without resizing QuadMesh, spawns MultiMesh, and frees.
func test_hex_shield_shatter_uses_multimesh_without_resizing_quad_and_frees_cleanly() -> void:
	var shield: HexShield = HEX_SHIELD_SCENE.instantiate() as HexShield
	var target_size: Vector2 = Vector2(4.085, 2.0)
	shield.shield_size = target_size
	shield.shatter_duration = 0.08
	add_child(shield)
	watch_signals(shield)

	var quad: QuadMesh = shield.mesh_instance.mesh as QuadMesh
	assert_not_null(quad)
	assert_eq(quad.size, target_size)

	shield.take_damage(shield.max_health, Vector3.ZERO)
	assert_signal_emitted(shield, "shield_shattered")
	assert_false(
		shield.mesh_instance.visible, "mesh_instance should be hidden during instanced shatter"
	)
	assert_eq(quad.size, target_size, "QuadMesh.size must not expand during shatter")

	var shards: MultiMeshInstance3D = (
		shield.get_node_or_null("ShatterShards") as MultiMeshInstance3D
	)
	assert_not_null(shards, "Shatter should spawn a ShatterShards MultiMeshInstance3D")
	assert_eq(
		shards.cast_shadow,
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		"ShatterShards must have shadow casting disabled"
	)
	assert_not_null(shards.multimesh, "ShatterShards should have a populated MultiMesh")
	assert_true(shards.multimesh.use_custom_data, "MultiMesh must enable custom data")
	assert_gt(
		shards.multimesh.instance_count, 0, "MultiMesh should contain active hex shard instances"
	)

	await wait_for_signal(shield.tree_exited, 1.0)
	await wait_physics_frames(2)
	clear_signal_watcher()
	assert_false(is_instance_valid(shield), "HexShield should free cleanly after shatter finishes")


## Verifies programmatic HexShield without a ShaderMaterial falls back to defaults cleanly.
func test_programmatic_hex_shield_without_shader_material_shatters_cleanly() -> void:
	var shield: HexShield = HexShield.new()
	var mesh_inst: MeshInstance3D = MeshInstance3D.new()
	mesh_inst.name = "MeshInstance3D"
	var col_shape: CollisionShape3D = CollisionShape3D.new()
	col_shape.name = "CollisionShape3D"
	shield.add_child(mesh_inst)
	shield.add_child(col_shape)
	shield.max_health = 40
	shield.shield_size = Vector2(3.0, 2.0)
	shield.shatter_duration = 0.05
	add_child(shield)
	watch_signals(shield)

	assert_eq(
		mesh_inst.cast_shadow,
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		"HexShield._ready() must disable shadows on programmatic MeshInstance3D"
	)

	shield.take_damage(40, Vector3.ZERO)
	assert_signal_emitted(shield, "shield_shattered")
	assert_false(mesh_inst.visible)
	var quad: QuadMesh = mesh_inst.mesh as QuadMesh
	assert_eq(quad.size, Vector2(3.0, 2.0))

	var shards: MultiMeshInstance3D = (
		shield.get_node_or_null("ShatterShards") as MultiMeshInstance3D
	)
	assert_not_null(shards, "Fallback parameters should still spawn ShatterShards")
	assert_gt(shards.multimesh.instance_count, 0)

	await wait_for_signal(shield.tree_exited, 1.0)
	await wait_physics_frames(2)
	clear_signal_watcher()
	assert_false(is_instance_valid(shield))


## Verifies minimum-size shields emit shield_shattered and free cleanly even with zero shards.
func test_minimum_size_hex_shield_shatters_and_frees_cleanly() -> void:
	var shield: HexShield = HEX_SHIELD_SCENE.instantiate() as HexShield
	shield.shield_size = Vector2(0.2, 0.2)
	shield.shatter_duration = 0.05
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = ResourceLoader.load(HEX_SHIELD_SHADER_PATH) as Shader
	mat.set_shader_parameter(&"hex_density", 1.0)
	mat.set_shader_parameter(&"corner_radius", 0.5)
	add_child(shield)
	shield.mesh_instance.material_override = mat
	watch_signals(shield)

	shield.take_damage(shield.max_health, Vector3.ZERO)
	assert_signal_emitted(shield, "shield_shattered")
	assert_false(shield.mesh_instance.visible)
	var quad: QuadMesh = shield.mesh_instance.mesh as QuadMesh
	assert_eq(quad.size, Vector2(0.2, 0.2))

	await wait_for_signal(shield.tree_exited, 1.0)
	await wait_physics_frames(2)
	clear_signal_watcher()
	assert_false(is_instance_valid(shield), "Minimum-size shield should free cleanly")
