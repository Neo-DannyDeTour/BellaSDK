## Unit tests verifying Jolt [PhysicsCable3D], tube mesh, [TetheredPlug], and [DoubleCable].
class_name TestPhysicsCable
extends GutTest

const DOUBLE_CABLE_SCENE: PackedScene = preload("res://interactables/double_cable.tscn")


## Verifies PhysicsCable3D builds real Jolt links colliding with walls/floors even with null start.
func test_physics_cable_builds_jolt_chain_and_tube() -> void:
	var plug: RigidBody3D = RigidBody3D.new()
	plug.name = "EndPlug"
	add_child_autofree(plug)
	plug.global_position = Vector3(2.0, 0.0, 0.0)

	var cable: PhysicsCable3D = PhysicsCable3D.new()
	cable.cable_length_meters = 3.0
	cable.end_plug = plug
	add_child_autofree(cable)

	var links: Array[RigidBody3D] = cable.get_physics_links()
	assert_gte(links.size(), PhysicsCable3D.MIN_LINKS)
	assert_lte(links.size(), PhysicsCable3D.MAX_LINKS)

	var first_link: RigidBody3D = links[0]
	assert_eq(first_link.collision_layer, CollisionLayers.MASK_DEBRIS)
	assert_eq(first_link.collision_mask, CollisionLayers.MASK_ENVIRONMENT)

	var tube_inst: MeshInstance3D = cable.get_tube_mesh_instance()
	assert_not_null(tube_inst)
	assert_true(tube_inst.mesh is ArrayMesh)
	assert_gt((tube_inst.mesh as ArrayMesh).get_surface_count(), 0)


## Verifies TetheredPlug clamps held target strictly to max_cable_length when opposite end is fixed.
func test_tethered_plug_clamps_stretch_when_anchored() -> void:
	var anchor: StaticBody3D = StaticBody3D.new()
	anchor.name = "FixedAnchor"
	add_child_autofree(anchor)
	anchor.global_position = Vector3.ZERO

	var plug: TetheredPlug = TetheredPlug.new()
	plug.anchor_point = anchor
	plug.max_cable_length = 3.0
	add_child_autofree(plug)

	var clamped: Vector3 = plug._constrain_hold_target(Vector3(10.0, 0.0, 0.0))
	assert_almost_eq(clamped.length(), 3.0, 0.001)
	assert_almost_eq(clamped.x, 3.0, 0.001)


## Verifies DoubleCable propagates length, thickness, color, and debug sphere to children.
func test_double_cable_propagates_root_settings() -> void:
	var dc: DoubleCable = DOUBLE_CABLE_SCENE.instantiate() as DoubleCable
	assert_not_null(dc)
	add_child_autofree(dc)

	dc.cable_length_meters = 5.5
	dc.thickness = 0.06
	dc.cable_color = Color(0.8, 0.2, 0.1)
	dc.show_length_area = true

	var cable: PhysicsCable3D = dc.get_node("PhysicsCable") as PhysicsCable3D
	var pa: TetheredPlug = dc.get_node("Plug_A") as TetheredPlug
	var pb: TetheredPlug = dc.get_node("Plug_B") as TetheredPlug

	assert_almost_eq(cable.cable_length_meters, 5.5, 0.001)
	assert_almost_eq(cable.thickness, 0.06, 0.001)
	assert_true(cable.show_debug_sphere)
	assert_almost_eq(pa.max_cable_length, 5.5, 0.001)
	assert_almost_eq(pb.max_cable_length, 5.5, 0.001)


## Verifies TetheredPlug updates energized_boost shader param on lume_mesh.
func test_tethered_plug_energized_boost_param() -> void:
	var plug: TetheredPlug = TetheredPlug.new()
	var lume: MeshInstance3D = MeshInstance3D.new()
	lume.name = "PlugLume"
	plug.add_child(lume)
	plug.lume_mesh = lume
	add_child_autofree(plug)
	await get_tree().process_frame

	assert_almost_eq(float(lume.get_instance_shader_parameter(&"energized_boost")), 0.0, 0.001)
	plug.set_power_state(true)
	assert_almost_eq(float(lume.get_instance_shader_parameter(&"energized_boost")), 1.0, 0.001)
	plug.set_power_state(false)
	assert_almost_eq(float(lume.get_instance_shader_parameter(&"energized_boost")), 0.0, 0.001)


## Verifies PhysicsCable3D attaches endpoints to cable_attach_marker when set.
func test_physics_cable_uses_cable_attach_marker() -> void:
	var plug_a: TetheredPlug = TetheredPlug.new()
	var marker_a: Marker3D = Marker3D.new()
	marker_a.position = Vector3(0.0, 0.0, 0.12)
	plug_a.add_child(marker_a)
	plug_a.cable_attach_marker = marker_a
	add_child_autofree(plug_a)
	plug_a.global_position = Vector3(1.0, 0.0, 0.0)

	var plug_b: TetheredPlug = TetheredPlug.new()
	var marker_b: Marker3D = Marker3D.new()
	marker_b.position = Vector3(0.0, 0.0, 0.12)
	plug_b.add_child(marker_b)
	plug_b.cable_attach_marker = marker_b
	add_child_autofree(plug_b)
	plug_b.global_position = Vector3(3.0, 0.0, 0.0)

	var cable: PhysicsCable3D = PhysicsCable3D.new()
	cable.start_anchor = plug_a
	cable.end_plug = plug_b
	add_child_autofree(cable)

	assert_almost_eq(cable._get_start_pos().distance_to(marker_a.global_position), 0.0, 0.001)
	assert_almost_eq(cable._get_end_pos().distance_to(marker_b.global_position), 0.0, 0.001)


## Verifies top_level tube mesh resets global_transform to identity when cable is offset.
func test_physics_cable_tube_stays_at_world_origin_when_offset() -> void:
	var cable: PhysicsCable3D = PhysicsCable3D.new()
	add_child_autofree(cable)
	cable.global_position = Vector3(12.0, 3.0, -7.0)
	cable._setup_visual_mesh()

	var tube_inst: MeshInstance3D = cable.get_tube_mesh_instance()
	assert_eq(tube_inst.global_transform, Transform3D.IDENTITY)


## Verifies PhysicsCable3D wakes processing and links when endpoint is picked up after sleep.
func test_physics_cable_wakes_on_item_picked_up_after_sleep() -> void:
	var plug: RigidBody3D = RigidBody3D.new()
	plug.name = "SleepingPlug"
	add_child_autofree(plug)

	var cable: PhysicsCable3D = PhysicsCable3D.new()
	cable.cable_length_meters = 2.0
	cable.end_plug = plug
	add_child_autofree(cable)

	for link: RigidBody3D in cable.get_physics_links():
		link.sleeping = true
	cable.set_physics_process(false)
	assert_false(cable.is_physics_processing())

	if is_instance_valid(Events):
		Events.item_picked_up.emit(plug, null)
	else:
		cable.wake()

	assert_true(cable.is_physics_processing(), "Cable should resume physics updates on pickup.")
	for link: RigidBody3D in cable.get_physics_links():
		assert_false(link.sleeping, "Cable links should wake on pickup.")
