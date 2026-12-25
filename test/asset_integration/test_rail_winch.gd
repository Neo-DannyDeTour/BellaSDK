## Unit tests for rail_beam, RailMovingPlatform, and HandWinch interaction.
extends GutTest


## Verifies rail_weathered_steel enables world-space triplanar without heightmap.
func test_rail_material_world_triplanar() -> void:
	var rail_mat: ORMMaterial3D = (
		load("res://assets/materials/rail_weathered_steel/rail_weathered_steel.tres")
		as ORMMaterial3D
	)
	assert_not_null(rail_mat, "rail_weathered_steel.tres must load as ORMMaterial3D")
	assert_true(rail_mat.uv1_triplanar, "uv1_triplanar must be enabled")
	assert_true(rail_mat.uv1_world_triplanar, "uv1_world_triplanar must be enabled")
	assert_false(rail_mat.heightmap_enabled, "heightmap_enabled must be false with triplanar")


## Verifies rail_beam.tscn loads cleanly with world-triplanar steel material.
func test_rail_beam_scene_loads() -> void:
	var rail_scene: PackedScene = load("res://props/rail_beam.tscn") as PackedScene
	assert_not_null(rail_scene, "rail_beam.tscn must load")
	var rail: StaticBody3D = rail_scene.instantiate() as StaticBody3D
	add_child_autofree(rail)
	assert_eq(rail.collision_layer, 1, "RailBeam must use physics Layer 1 Environment")
	var mesh_node: MeshInstance3D = (
		rail.get_node_or_null("RailBeamModel/RailBeam") as MeshInstance3D
	)
	assert_not_null(mesh_node, "RailBeamModel/RailBeam mesh must exist")
	var mat: ORMMaterial3D = mesh_node.material_override as ORMMaterial3D
	assert_not_null(mat, "RailBeam must apply rail_weathered_steel ORMMaterial3D")
	assert_true(mat.uv1_world_triplanar, "RailBeam material must enable uv1_world_triplanar")


## Verifies HandWinch toggles platform movement, rotates drum/crank, and reverses cleanly.
func test_hand_winch_drives_and_reverses_platform() -> void:
	var plat_scene: PackedScene = (
		load("res://interactables/rail_moving_platform.tscn") as PackedScene
	)
	var winch_scene: PackedScene = load("res://interactables/hand_winch.tscn") as PackedScene
	assert_not_null(plat_scene, "rail_moving_platform.tscn must load")
	assert_not_null(winch_scene, "hand_winch.tscn must load")

	var plat: RailMovingPlatform = plat_scene.instantiate() as RailMovingPlatform
	var winch: HandWinch = winch_scene.instantiate() as HandWinch
	plat.position = Vector3(0.0, 0.0, -17.0)
	plat.travel_offset = Vector3(0.0, 0.0, 20.0)
	plat.travel_duration = 1.0
	winch.position = Vector3(0.0, 0.0, 5.0)
	winch.target_platform = plat

	add_child_autofree(plat)
	add_child_autofree(winch)
	await wait_physics_frames(2)

	assert_not_null(winch.drum_node, "WinchDrum node must be assigned")
	assert_not_null(winch.crank_node, "WinchCrank node must be assigned")
	assert_false(plat.is_moving(), "Platform should start idle")

	var start_z: float = plat.position.z
	winch.interact_with(null)
	assert_true(plat.is_moving(), "1st interact must start movement")
	assert_true(plat.is_targeting_end(), "1st interact must target near end")

	await wait_physics_frames(25)

	var mid_z: float = plat.position.z
	assert_gt(mid_z, start_z + 1.0, "Platform must advance toward winch")
	assert_gt(absf(winch.drum_node.rotation.x), 0.1, "WinchDrum must rotate")
	assert_gt(absf(winch.crank_node.rotation.x), 0.1, "WinchCrank must rotate")
	assert_true(winch.cable_mesh.visible, "CableMesh must be visible")

	winch.interact_with(null)
	assert_false(plat.is_targeting_end(), "2nd interact must reverse direction")

	await wait_physics_frames(25)

	assert_lt(plat.position.z, mid_z - 0.5, "Platform must reverse away from winch")


## Verifies game_test.tscn wires rail2, rail3, moving_platform, and HandWinch cleanly.
func test_game_test_scene_wires_rails_and_winch() -> void:
	var scene_text: String = FileAccess.get_file_as_string("res://levels/game_test.tscn")
	assert_true(scene_text.contains("res://props/rail_beam.tscn"), "Must reference rail_beam.tscn")
	assert_true(
		scene_text.contains("res://interactables/rail_moving_platform.tscn"),
		"Must reference rail_moving_platform.tscn"
	)
	assert_true(
		scene_text.contains("res://interactables/hand_winch.tscn"), "Must reference hand_winch.tscn"
	)
	assert_true(
		scene_text.contains('target_platform = NodePath("../moving_platform")'),
		"HandWinch must link to ../moving_platform"
	)
