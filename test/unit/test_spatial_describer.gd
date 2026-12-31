## Unit tests and benchmarks for SpatialDescriber linear culling and hoisted occlusion RIDs.
class_name TestSpatialDescriber
extends GutTest


## Instrumented SpatialDescriber subclass tracking RID collection and occlusion calls.
class _InstrumentedSpatialDescriber:
	extends "res://core/audio/spatial_describer.gd"
	var collect_rids_calls: int = 0
	var is_occluded_calls: int = 0
	var origin_rid_collections: int = 0
	var tracked_origin: Node = null
	var spoken_texts: Array[String] = []

	func _speak(speech_text: String) -> void:
		spoken_texts.append(speech_text)
		super._speak(speech_text)

	func _collect_collision_rids(node: Node, rids: Array[RID]) -> void:
		collect_rids_calls += 1
		if node == tracked_origin:
			origin_rid_collections += 1
		super._collect_collision_rids(node, rids)

	func _is_occluded(
		space_state: PhysicsDirectSpaceState3D,
		view_pos: Vector3,
		target_node: Node3D,
		origin_exclusions: Array[RID]
	) -> bool:
		is_occluded_calls += 1
		return super._is_occluded(space_state, view_pos, target_node, origin_exclusions)


## Computes the median value of a non-empty integer array.
func _median_int(values: Array[int]) -> int:
	var sorted: Array[int] = values.duplicate()
	sorted.sort()
	return sorted[sorted.size() >> 1]


## Creates an origin node with an active Camera3D facing -Z at eye height.
func _create_origin_with_camera(base_pos: Vector3) -> Node3D:
	var origin: Node3D = Node3D.new()
	add_child_autofree(origin)
	origin.global_position = base_pos

	var cam: Camera3D = Camera3D.new()
	cam.current = true
	cam.fov = 75.0
	origin.add_child(cam)
	cam.global_position = base_pos + Vector3(0.0, 1.6, 0.0)
	cam.look_at(base_pos + Vector3(0.0, 1.6, -10.0), Vector3.UP)
	return origin


## Benchmarks a dense 300-target scene and verifies hoisted origin RID collection.
func test_dense_300_targets_benchmark_and_hoisted_origin_rids() -> void:
	var describer: _InstrumentedSpatialDescriber = _InstrumentedSpatialDescriber.new()
	add_child_autofree(describer)

	var origin: Node3D = _create_origin_with_camera(Vector3(1000.0, 0.0, 0.0))
	describer.tracked_origin = origin

	for i: int in range(300):
		var target: Node3D = Node3D.new()
		target.name = "Crate_%d" % i
		target.add_to_group(&"interactables")
		add_child_autofree(target)
		if i < 60:
			target.global_position = (
				origin.global_position
				+ Vector3(float((i % 10) - 5) * 1.1, 1.5, -2.0 - floorf(float(i) / 10.0) * 1.5)
			)
		else:
			var angle: float = float(i) * 0.61803398875 * TAU
			var radius: float = 15.0 + float(i % 100) * 0.4
			target.global_position = (
				origin.global_position + Vector3(cos(angle) * radius, 0.5, sin(angle) * radius)
			)

	await get_tree().process_frame
	await get_tree().physics_frame

	var last_descriptions: Array[String] = []
	describer.on_description_generated.connect(
		func(text: String) -> void: last_descriptions.append(text)
	)

	var timings_usec: Array[int] = []
	var last_origin_walks: int = 0
	var last_occlusion_calls: int = 0
	for _run: int in range(15):
		describer.collect_rids_calls = 0
		describer.is_occluded_calls = 0
		describer.origin_rid_collections = 0
		var t0: int = Time.get_ticks_usec()
		describer.describe_surroundings(origin)
		timings_usec.append(Time.get_ticks_usec() - t0)
		last_origin_walks = describer.origin_rid_collections
		last_occlusion_calls = describer.is_occluded_calls

	var median_usec: int = _median_int(timings_usec)
	print(
		(
			"TestSpatialDescriber: 300-target median (usec): %d | origin walks: %d | occlusion calls: %d"
			% [median_usec, last_origin_walks, last_occlusion_calls]
		)
	)
	assert_eq(last_origin_walks, 1, "Origin collision RIDs must be collected once per sweep.")
	assert_gt(last_occlusion_calls, 0, "In-frustum in-radius targets should be occlusion-checked.")
	assert_lt(last_occlusion_calls, 100, "Out-of-radius/frustum targets must be culled early.")
	assert_false(last_descriptions.is_empty(), "Should emit a spoken description.")


## Verifies out-of-radius parent children survive while in-radius parent children are pruned.
func test_ancestor_pruning_post_culling_behavior() -> void:
	var describer: _InstrumentedSpatialDescriber = _InstrumentedSpatialDescriber.new()
	add_child_autofree(describer)

	var origin: Node3D = _create_origin_with_camera(Vector3(2000.0, 0.0, 0.0))

	var far_parent: Node3D = Node3D.new()
	far_parent.name = "FarParent"
	far_parent.add_to_group(&"interactables")
	add_child_autofree(far_parent)
	far_parent.global_position = origin.global_position + Vector3(0.0, 1.5, -25.0)

	var child_of_far_parent: Node3D = Node3D.new()
	child_of_far_parent.name = "VisibleRelic"
	child_of_far_parent.add_to_group(&"interactables")
	far_parent.add_child(child_of_far_parent)
	child_of_far_parent.global_position = origin.global_position + Vector3(0.0, 1.5, -4.0)

	var near_parent: Node3D = Node3D.new()
	near_parent.name = "Lantern"
	near_parent.add_to_group(&"interactables")
	add_child_autofree(near_parent)
	near_parent.global_position = origin.global_position + Vector3(1.0, 1.5, -5.0)

	var child_of_near_parent: Node3D = Node3D.new()
	child_of_near_parent.name = "InnerBulb"
	child_of_near_parent.add_to_group(&"interactables")
	near_parent.add_child(child_of_near_parent)
	child_of_near_parent.global_position = origin.global_position + Vector3(1.8, 1.5, -5.0)

	await get_tree().process_frame
	await get_tree().physics_frame

	var descriptions: Array[String] = []
	describer.on_description_generated.connect(
		func(text: String) -> void: descriptions.append(text)
	)

	describer.describe_surroundings(origin)

	assert_eq(descriptions.size(), 1, "Should generate a description for visible targets.")
	assert_true(descriptions[0].contains("lantern"), "Description should include in-radius parent.")
	assert_true(
		descriptions[0].contains("visible relic"),
		"Visible in-range child of out-of-radius parent must be announced."
	)
	assert_false(
		descriptions[0].contains("inner bulb"),
		"Child of surviving in-radius parent must remain suppressed."
	)


## Verifies describe_surroundings detects both singular "interactable" and plural "interactables".
func test_describe_surroundings_detects_singular_interactable_group() -> void:
	var describer: _InstrumentedSpatialDescriber = _InstrumentedSpatialDescriber.new()
	add_child_autofree(describer)

	var origin: Node3D = _create_origin_with_camera(Vector3(2500.0, 0.0, 0.0))

	var singular_target: Node3D = Node3D.new()
	singular_target.name = "WashingMachine"
	singular_target.add_to_group(&"interactable")
	add_child_autofree(singular_target)
	singular_target.global_position = origin.global_position + Vector3(0.0, 1.5, -3.5)

	var plural_target: Node3D = Node3D.new()
	plural_target.name = "Lantern"
	plural_target.add_to_group(&"interactables")
	add_child_autofree(plural_target)
	plural_target.global_position = origin.global_position + Vector3(1.5, 1.5, -4.0)

	await get_tree().process_frame
	await get_tree().physics_frame

	var descriptions: Array[String] = []
	describer.on_description_generated.connect(
		func(text: String) -> void: descriptions.append(text)
	)

	describer.describe_surroundings(origin)

	assert_eq(descriptions.size(), 1, "Should generate a description for both interactable groups.")
	assert_true(
		descriptions[0].contains("washing machine"),
		"Description should announce nodes tagged only with singular 'interactable'."
	)
	assert_true(
		descriptions[0].contains("lantern"),
		"Description should continue announcing nodes tagged with plural 'interactables'."
	)


## Verifies spatial hash boundary deduplication, early culling, and non-positive threshold guard.
func test_spatial_hash_boundary_dedup_and_non_positive_threshold_guard() -> void:
	var describer: _InstrumentedSpatialDescriber = _InstrumentedSpatialDescriber.new()
	add_child_autofree(describer)

	var origin: Node3D = _create_origin_with_camera(Vector3(3000.0, 0.0, 0.0))

	var apple_a: Node3D = Node3D.new()
	apple_a.name = "Apple_1"
	apple_a.add_to_group(&"interactables")
	add_child_autofree(apple_a)
	apple_a.global_position = origin.global_position + Vector3(0.48, 1.5, -4.0)

	var apple_b_cross_cell: Node3D = Node3D.new()
	apple_b_cross_cell.name = "Apple_2"
	apple_b_cross_cell.add_to_group(&"interactables")
	add_child_autofree(apple_b_cross_cell)
	apple_b_cross_cell.global_position = origin.global_position + Vector3(0.52, 1.5, -4.0)

	var apple_c_distinct: Node3D = Node3D.new()
	apple_c_distinct.name = "Apple_3"
	apple_c_distinct.add_to_group(&"interactables")
	add_child_autofree(apple_c_distinct)
	apple_c_distinct.global_position = origin.global_position + Vector3(1.05, 1.5, -4.0)

	var apple_out_of_radius: Node3D = Node3D.new()
	apple_out_of_radius.name = "Apple_4"
	apple_out_of_radius.add_to_group(&"interactables")
	add_child_autofree(apple_out_of_radius)
	apple_out_of_radius.global_position = origin.global_position + Vector3(0.0, 1.5, -12.1)

	var apple_near_boundary: Node3D = Node3D.new()
	apple_near_boundary.name = "Apple_5"
	apple_near_boundary.add_to_group(&"interactables")
	add_child_autofree(apple_near_boundary)
	apple_near_boundary.global_position = origin.global_position + Vector3(0.0, 1.5, -11.9)

	await get_tree().process_frame
	await get_tree().physics_frame

	var descriptions: Array[String] = []
	describer.on_description_generated.connect(
		func(text: String) -> void: descriptions.append(text)
	)

	describer.describe_surroundings(origin)
	assert_eq(descriptions.size(), 1)
	assert_true(
		descriptions[0].contains("2 apples"),
		"Cross-cell duplicate should merge while distinct apple remains in foreground cluster."
	)
	assert_true(
		descriptions[0].contains("1 apple"),
		"In-radius apple near boundary must not be suppressed by culled out-of-radius apple."
	)

	descriptions.clear()
	describer.spatial_deduplication_threshold_sq = 0.0
	describer.describe_surroundings(origin)
	assert_eq(descriptions.size(), 1)
	assert_true(
		descriptions[0].contains("3 apples"),
		"Zero threshold must skip spatial deduplication safely without division by zero."
	)

	descriptions.clear()
	describer.spatial_deduplication_threshold_sq = -1.0
	describer.describe_surroundings(origin)
	assert_eq(descriptions.size(), 1)
	assert_true(
		descriptions[0].contains("3 apples"),
		"Negative threshold must skip spatial deduplication safely."
	)


## Verifies cluster counts and occlusion parity with physics wall and origin collider exclusion.
func test_cluster_counts_and_occlusion_parity() -> void:
	var describer: _InstrumentedSpatialDescriber = _InstrumentedSpatialDescriber.new()
	add_child_autofree(describer)

	var origin: Node3D = _create_origin_with_camera(Vector3(4000.0, 0.0, 0.0))
	describer.tracked_origin = origin

	var origin_body: StaticBody3D = StaticBody3D.new()
	origin_body.collision_layer = CollisionLayers.MASK_ENVIRONMENT
	var origin_shape_node: CollisionShape3D = CollisionShape3D.new()
	var origin_box: BoxShape3D = BoxShape3D.new()
	origin_box.size = Vector3(1.0, 2.0, 1.0)
	origin_shape_node.shape = origin_box
	origin_body.add_child(origin_shape_node)
	origin.add_child(origin_body)
	origin_body.global_position = origin.global_position + Vector3(0.0, 1.0, 0.0)

	var wall: StaticBody3D = StaticBody3D.new()
	wall.collision_layer = CollisionLayers.MASK_ENVIRONMENT
	var wall_shape_node: CollisionShape3D = CollisionShape3D.new()
	var wall_box: BoxShape3D = BoxShape3D.new()
	wall_box.size = Vector3(6.0, 6.0, 0.5)
	wall_shape_node.shape = wall_box
	wall.add_child(wall_shape_node)
	add_child_autofree(wall)
	wall.global_position = origin.global_position + Vector3(0.0, 1.5, -5.0)

	var crate_1: Node3D = Node3D.new()
	crate_1.name = "Crate_1"
	crate_1.add_to_group(&"interactables")
	add_child_autofree(crate_1)
	crate_1.global_position = origin.global_position + Vector3(-0.6, 1.0, -3.0)

	var crate_2: Node3D = Node3D.new()
	crate_2.name = "Crate_2"
	crate_2.add_to_group(&"interactables")
	add_child_autofree(crate_2)
	crate_2.global_position = origin.global_position + Vector3(0.6, 1.0, -3.0)

	var occluded_crate: Node3D = Node3D.new()
	occluded_crate.name = "Crate_3"
	occluded_crate.add_to_group(&"interactables")
	add_child_autofree(occluded_crate)
	occluded_crate.global_position = origin.global_position + Vector3(0.0, 1.0, -7.0)

	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame

	var descriptions: Array[String] = []
	describer.on_description_generated.connect(
		func(text: String) -> void: descriptions.append(text)
	)

	describer.describe_surroundings(origin)

	assert_eq(descriptions.size(), 1, "Should generate a description for visible crates.")
	assert_true(
		descriptions[0].contains("2 crates"),
		"Visible crates should cluster to 2 while occluded crate behind wall is excluded."
	)
	assert_eq(
		describer.origin_rid_collections,
		1,
		"Origin collision RIDs must be collected once even with multiple targets."
	)


## Verifies describe_surroundings produces localized EN, ES, and RU sweeps without English fallback.
func test_localized_surroundings_sweeps_en_es_ru() -> void:
	var saved_locale: String = TranslationServer.get_locale()
	var describer: _InstrumentedSpatialDescriber = _InstrumentedSpatialDescriber.new()
	add_child_autofree(describer)

	var empty_origin: Node3D = _create_origin_with_camera(Vector3(5000.0, 0.0, 0.0))
	await get_tree().process_frame
	await get_tree().physics_frame

	TranslationServer.set_locale("en")
	describer.spoken_texts.clear()
	describer.describe_surroundings(empty_origin)
	assert_eq(describer.spoken_texts.size(), 1)
	assert_eq(describer.spoken_texts[0], "No interactables in view.")

	TranslationServer.set_locale("es")
	describer.spoken_texts.clear()
	describer.describe_surroundings(empty_origin)
	assert_eq(describer.spoken_texts.size(), 1)
	assert_eq(describer.spoken_texts[0], "No hay objetos interactivos a la vista.")
	assert_false(describer.spoken_texts[0].contains("No interactables"))

	TranslationServer.set_locale("ru")
	describer.spoken_texts.clear()
	describer.describe_surroundings(empty_origin)
	assert_eq(describer.spoken_texts.size(), 1)
	assert_eq(describer.spoken_texts[0], "В поле зрения нет интерактивных объектов.")
	assert_false(describer.spoken_texts[0].contains("No interactables"))

	var origin: Node3D = _create_origin_with_camera(Vector3(6000.0, 0.0, 0.0))

	var crate_1: Node3D = Node3D.new()
	crate_1.name = "Crate_1"
	crate_1.add_to_group(&"interactables")
	add_child_autofree(crate_1)
	crate_1.global_position = origin.global_position + Vector3(-0.6, 1.5, -3.0)

	var crate_2: Node3D = Node3D.new()
	crate_2.name = "Crate_2"
	crate_2.add_to_group(&"interactables")
	add_child_autofree(crate_2)
	crate_2.global_position = origin.global_position + Vector3(0.6, 1.5, -3.0)

	var high_lantern: Node3D = Node3D.new()
	high_lantern.name = "Lantern"
	high_lantern.add_to_group(&"interactables")
	add_child_autofree(high_lantern)
	high_lantern.global_position = origin.global_position + Vector3(-0.5, 2.3, -1.0)

	await get_tree().process_frame
	await get_tree().physics_frame

	var descriptions: Array[String] = []
	describer.on_description_generated.connect(
		func(text: String) -> void: descriptions.append(text)
	)

	TranslationServer.set_locale("en")
	descriptions.clear()
	describer.describe_surroundings(origin)
	assert_eq(descriptions.size(), 1)
	assert_true(descriptions[0].contains("2 crates, 3 meters directly ahead"))
	assert_true(descriptions[0].contains("1 lantern, 1 meter above you"))

	TranslationServer.set_locale("es")
	descriptions.clear()
	describer.describe_surroundings(origin)
	assert_eq(descriptions.size(), 1)
	var es_out: String = descriptions[0]
	assert_true(es_out.contains("2 crate, a 3 metros justo delante"))
	assert_true(es_out.contains("1 lantern, a 1 metro encima de ti"))
	assert_false(es_out.contains("meter"))
	assert_false(es_out.contains("directly ahead"))
	assert_false(es_out.contains("above you"))
	assert_false(es_out.contains("crates"))

	TranslationServer.set_locale("ru")
	descriptions.clear()
	describer.describe_surroundings(origin)
	assert_eq(descriptions.size(), 1)
	var ru_out: String = descriptions[0]
	assert_true(ru_out.contains("2 crate, 3 метра прямо впереди"))
	assert_true(ru_out.contains("1 lantern, 1 метр выше вас"))
	assert_false(ru_out.contains("meter"))
	assert_false(ru_out.contains("directly ahead"))
	assert_false(ru_out.contains("above you"))
	assert_false(ru_out.contains("crates"))

	TranslationServer.set_locale(saved_locale)
