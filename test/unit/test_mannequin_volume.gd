## Unit test suite for validating [MannequinVolume] metric sync and climbability checks.
class_name TestMannequinVolume
extends GutTest

const MANNEQUIN_VOLUME_SCENE: PackedScene = preload("res://environment/mannequin_volume.tscn")
const PLAYER_SCENE: PackedScene = preload("res://player/player.tscn")


## Verifies metric extraction from player scene into volume tool.
func test_sync_with_target() -> void:
	var vol: Node3D = MANNEQUIN_VOLUME_SCENE.instantiate() as Node3D
	add_child_autofree(vol)

	vol.set("player_scene", PLAYER_SCENE)
	vol.call(&"_sync_with_target")

	var raw_ch: Variant = vol.get(&"_character_height")
	var char_height: float = raw_ch if raw_ch is float else 0.0
	var raw_cr: Variant = vol.get(&"_crouch_height")
	var crouch_height: float = raw_cr if raw_cr is float else 0.0
	var raw_ch_h: Variant = vol.get(&"_capsule_height")
	var capsule_h: float = raw_ch_h if raw_ch_h is float else 0.0
	var raw_ch_r: Variant = vol.get(&"_capsule_radius")
	var capsule_r: float = raw_ch_r if raw_ch_r is float else 0.0
	var raw_reach: Variant = vol.get(&"_standing_reach")
	var reach: float = raw_reach if raw_reach is float else 0.0

	assert_almost_eq(char_height, 1.64, 0.01, "Character height must sync to 1.64m.")
	assert_almost_eq(crouch_height, 0.9, 0.01, "Crouch eye level must sync to 0.9m.")
	assert_almost_eq(capsule_h, 1.64, 0.01, "Capsule height must sync to 1.64m.")
	assert_almost_eq(capsule_r, 0.35, 0.01, "Capsule radius must sync to 0.35m.")
	assert_almost_eq(reach, 2.1, 0.01, "Standing reach must sync to 2.1m.")

	var heights: Array[float] = vol.get(&"box_heights")
	assert_eq(heights.size(), 3, "box_heights must have 3 entries.")
	assert_almost_eq(heights[0], 0.9, 0.01, "First box height should match crouch height.")
	assert_almost_eq(heights[1], 1.64, 0.01, "Second box height should match character height.")


## Verifies that not_climbable group on node or parent rejects climbing.
func test_not_climbable_rejection() -> void:
	var vol: Node3D = MANNEQUIN_VOLUME_SCENE.instantiate() as Node3D
	add_child_autofree(vol)

	var parent_body: StaticBody3D = StaticBody3D.new()
	var child_body: StaticBody3D = StaticBody3D.new()
	parent_body.add_child(child_body)
	add_child_autofree(parent_body)

	assert_false(
		bool(vol.call(&"_is_not_climbable", child_body)),
		"Normal body should not be flagged as not_climbable."
	)

	parent_body.add_to_group(&"not_climbable")
	assert_true(
		bool(vol.call(&"_is_not_climbable", child_body)),
		"Child of not_climbable node must be rejected."
	)


## Verifies default volume disables processing, clears queued updates, and frees in _ready().
func test_runtime_cleanup_disables_process_and_frees() -> void:
	var vol: Node3D = MANNEQUIN_VOLUME_SCENE.instantiate() as Node3D
	vol.set(&"spacing", 2.0)
	add_child_autofree(vol)

	assert_false(
		vol.is_processing(), "Default MannequinVolume must disable _process() outside the editor."
	)
	assert_false(
		bool(vol.get(&"_update_queued")),
		"Default MannequinVolume must clear _update_queued in _ready()."
	)
	assert_true(
		vol.is_queued_for_deletion(),
		"Default MannequinVolume must queue itself for deletion in _ready()."
	)


## Verifies levels/testbed.tscn has no MannequinVolume with show_in_game enabled.
func test_testbed_has_no_runtime_mannequin_volumes() -> void:
	var content: String = FileAccess.get_file_as_string("res://levels/testbed.tscn")
	assert_ne(content, "", "levels/testbed.tscn must be readable.")

	var lines: PackedStringArray = content.split("\n")
	var mannequin_res_id: String = ""
	for line: String in lines:
		if (
			line.begins_with("[ext_resource ")
			and line.contains("res://environment/mannequin_volume.tscn")
		):
			var id_pos: int = line.find(' id="')
			if id_pos != -1:
				var id_start: int = id_pos + 5
				var id_end: int = line.find('"', id_start)
				if id_end != -1:
					mannequin_res_id = line.substr(id_start, id_end - id_start)
					break

	assert_ne(
		mannequin_res_id,
		"",
		"levels/testbed.tscn should reference res://environment/mannequin_volume.tscn."
	)

	var instance_marker: String = 'instance=ExtResource("%s")' % mannequin_res_id
	var volume_count: int = 0
	var in_mannequin_node: bool = false
	var current_node_header: String = ""
	for line: String in lines:
		var trimmed: String = line.strip_edges()
		if trimmed.begins_with("[node "):
			in_mannequin_node = trimmed.contains(instance_marker)
			if in_mannequin_node:
				volume_count += 1
				current_node_header = trimmed
		elif trimmed.begins_with("["):
			in_mannequin_node = false
		elif in_mannequin_node and trimmed == "show_in_game = true":
			fail_test("MannequinVolume has show_in_game = true: %s" % current_node_header)

	assert_gt(volume_count, 0, "Expected at least one MannequinVolume in levels/testbed.tscn.")
