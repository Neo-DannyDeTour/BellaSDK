## Scene integrity tests for tunnel_seq level rebuild and VentilatorNeonPlaque wiring.
class_name TestTunnelSeqSceneIntegrity
extends GutTest

## Resource path to the main test level containing tunnel_seq.
const GAME_TEST_PATH: String = "res://levels/game_test.tscn"
## Resource path to the ventilator neon status plaque scene.
const PLAQUE_PATH: String = "res://props/ventilator_neon_plaque/ventilator_neon_plaque.tscn"


## Verifies VentilatorNeonPlaque attaches its script, materials, and toggles state cleanly.
func test_ventilator_neon_plaque_script_and_toggle() -> void:
	var packed: Resource = ResourceLoader.load(PLAQUE_PATH)
	assert_not_null(packed, "ventilator_neon_plaque.tscn must load.")
	assert_true(packed is PackedScene, "Plaque resource must be a PackedScene.")

	var plaque: VentilatorNeonPlaque = (packed as PackedScene).instantiate() as VentilatorNeonPlaque
	assert_not_null(plaque, "Plaque root must instantiate as VentilatorNeonPlaque.")
	add_child_autoqfree(plaque)
	await wait_process_frames(2)

	assert_not_null(plaque.sign_face, "Plaque must resolve SignFace mesh.")
	assert_not_null(plaque.glow_light, "Plaque must resolve GlowLight.")
	assert_not_null(plaque.on_material, "Plaque must have on_material assigned.")
	assert_not_null(plaque.off_material, "Plaque must have off_material assigned.")
	assert_true(plaque.is_ventilator_on, "Plaque must default to ON.")
	assert_true(plaque.on_light_color.g > plaque.on_light_color.r, "ON glow must be green.")
	assert_true(plaque.off_light_color.r > plaque.off_light_color.g, "OFF glow must be red.")

	plaque.power_off()
	assert_false(plaque.is_ventilator_on, "power_off must set is_ventilator_on false.")
	assert_eq(plaque.sign_face.material_override, plaque.off_material, "Must swap to off_material.")

	plaque.power_on()
	assert_true(plaque.is_ventilator_on, "power_on must restore is_ventilator_on true.")
	assert_eq(plaque.sign_face.material_override, plaque.on_material, "Must swap to on_material.")


## Verifies tunnel_seq has zero CSG nodes, no Marker3Ddoor, and intact core layout.
func test_tunnel_seq_zero_csg_and_core_nodes() -> void:
	var tunnel_seq: Node3D = _instantiate_tunnel_seq()
	assert_not_null(tunnel_seq, "game_test.tscn must contain tunnel_seq.")
	add_child_autoqfree(tunnel_seq)
	await wait_process_frames(2)

	assert_true(
		tunnel_seq.position.is_equal_approx(Vector3(-35.031864, -33.1487, 0.0)),
		"tunnel_seq root position must remain unchanged."
	)

	var csg_nodes: Array[Node] = tunnel_seq.find_children("*", "CSGShape3D", true, false)
	assert_eq(csg_nodes.size(), 0, "tunnel_seq must contain zero CSGShape3D nodes.")
	assert_null(tunnel_seq.get_node_or_null("Marker3Ddoor"), "Marker3Ddoor must be deleted.")

	assert_true(
		tunnel_seq.get_node_or_null("BurningMetroTrain") is BurningMetroTrain,
		"BurningMetroTrain must exist with BurningMetroTrain script."
	)
	assert_true(
		tunnel_seq.get_node_or_null("MetroHermeticGate") is MetroHermeticGate,
		"MetroHermeticGate must exist with MetroHermeticGate script."
	)
	var girl: NpcActor = tunnel_seq.get_node_or_null("CreepyGirlDark") as NpcActor
	assert_not_null(girl, "CreepyGirlDark must exist as NpcActor.")
	assert_false(girl.visible, "CreepyGirlDark must start hidden.")

	assert_not_null(tunnel_seq.get_node_or_null("RailwayTrack1"), "Railway tracks must exist.")
	assert_not_null(tunnel_seq.get_node_or_null("tunnel_big_arch_4m"), "Metro arch must exist.")
	assert_not_null(tunnel_seq.get_node_or_null("CaveWallNorth_T1_1"), "Cave walls must exist.")
	assert_not_null(tunnel_seq.get_node_or_null("CaveCeilingVault1"), "Cave ceiling must exist.")
	assert_not_null(tunnel_seq.get_node_or_null("CaveFloorRimN1"), "Cave floor rims must exist.")
	assert_not_null(tunnel_seq.get_node_or_null("TripodWorkLamp_Gate"), "Tripod lamps must exist.")
	assert_not_null(tunnel_seq.get_node_or_null("vent_shack"), "vent_shack must exist.")
	var glass_wall: Node3D = tunnel_seq.get_node_or_null("VentRoomGlassWall4m") as Node3D
	assert_not_null(glass_wall, "VentRoomGlassWall4m must exist.")
	assert_eq(
		glass_wall.scene_file_path,
		"res://props/vent_room_kit/vent_room_glass_wall_4m.tscn",
		"VentRoomGlassWall4m must instance vent_room_glass_wall_4m.tscn."
	)
	var mid_cutout: Node3D = tunnel_seq.get_node_or_null("VentRoomWallE_Mid1") as Node3D
	assert_not_null(mid_cutout, "VentRoomWallE_Mid1 must exist.")
	assert_eq(
		mid_cutout.scene_file_path,
		"res://props/vent_room_kit/vent_room_wall_vent_cutout_mid.tscn",
		"VentRoomWallE_Mid1 must instance vent_room_wall_vent_cutout_mid.tscn."
	)
	assert_not_null(tunnel_seq.get_node_or_null("VentShaftXCross"), "VentShaftXCross must exist.")
	assert_not_null(
		tunnel_seq.get_node_or_null("StairLandingBottom_Step"),
		"StairLandingBottom_Step must exist."
	)
	assert_not_null(tunnel_seq.get_node_or_null("TunnelWoodPlank"), "TunnelWoodPlank must exist.")
	var scare_fx: Node3D = tunnel_seq.get_node_or_null("VentScareFx") as Node3D
	var trig_look: TriggerLook = tunnel_seq.get_node_or_null("TriggerLook") as TriggerLook
	assert_not_null(scare_fx, "VentScareFx must exist.")
	assert_not_null(trig_look, "TriggerLook must exist as TriggerLook.")
	assert_true(trig_look.targets.has(scare_fx), "TriggerLook must target VentScareFx.")


## Verifies EmergencyVentButton, LethalWallFan, and VentilatorNeonPlaque wiring inside tunnel_seq.
func test_tunnel_seq_button_fan_and_plaque_wiring() -> void:
	var tunnel_seq: Node3D = _instantiate_tunnel_seq()
	add_child_autoqfree(tunnel_seq)
	await wait_process_frames(2)

	var btn: EmergencyVentButton = (
		tunnel_seq.get_node_or_null("EmergencyVentButton") as EmergencyVentButton
	)
	var fan: LethalWallFan = tunnel_seq.get_node_or_null("Wall_Fan2") as LethalWallFan
	var plaque: VentilatorNeonPlaque = (
		tunnel_seq.get_node_or_null("VentilatorNeonPlaque") as VentilatorNeonPlaque
	)
	assert_not_null(btn, "EmergencyVentButton must instantiate as EmergencyVentButton.")
	assert_not_null(fan, "Wall_Fan2 must instantiate as LethalWallFan.")
	assert_not_null(plaque, "VentilatorNeonPlaque must instantiate as VentilatorNeonPlaque.")

	assert_true(btn.targets.has(fan), "EmergencyVentButton must target Wall_Fan2.")
	assert_true(
		btn.plaque_targets.has(plaque), "EmergencyVentButton must target VentilatorNeonPlaque."
	)
	assert_true(fan.status_plaques.has(plaque), "Wall_Fan2 must target VentilatorNeonPlaque.")

	btn.press_button()
	await wait_process_frames(2)
	assert_false(fan.is_fan_spinning(), "Pressing EmergencyVentButton must stop Wall_Fan2.")
	assert_false(plaque.is_ventilator_on, "Pressing EmergencyVentButton must turn plaque OFF.")


## Verifies connected vent elbows, DynamicMetalLadders, and ProceduralStairs4..1 chain.
func test_tunnel_seq_vents_ladders_and_stairs() -> void:
	var tunnel_seq: Node3D = _instantiate_tunnel_seq()
	add_child_autoqfree(tunnel_seq)
	await wait_process_frames(2)

	var required_nodes: Array[String] = [
		"VentElbow90",
		"VentStraightClean",
		"VentZSectionClean",
		"VentElbow90Upper",
		"VentElbowVerticalUpperTop",
		"VentElbowVerticalUpperBottom",
		"VentElbowVerticalUpperBottom2",
		"VentStraightClean13",
		"VentElbowVerticalLowerBottom",
		"VentElbowVerticalLowerTop",
		"VentZSectionCleanLower",
		"VentStraightClean16",
		"ProceduralStairs4",
		"ProceduralStairs3",
		"ProceduralStairs2",
		"ProceduralStairs",
	]
	for node_name: String in required_nodes:
		assert_not_null(
			tunnel_seq.get_node_or_null(node_name), "Missing required vent/stair node: " + node_name
		)

	var upper_ladder: DynamicMetalLadder = (
		tunnel_seq.get_node_or_null("DynamicMetalLadderUpper") as DynamicMetalLadder
	)
	var lower_ladder: DynamicMetalLadder = (
		tunnel_seq.get_node_or_null("DynamicMetalLadderLower") as DynamicMetalLadder
	)
	assert_not_null(upper_ladder, "DynamicMetalLadderUpper must exist.")
	assert_not_null(lower_ladder, "DynamicMetalLadderLower must exist.")
	assert_gt(upper_ladder.ladder_height, 15.0, "Upper ladder must span full vertical shaft.")
	assert_gt(lower_ladder.ladder_height, 4.0, "Lower ladder must span full lower shaft.")


## Verifies EventSequenceTriggerTunnelIntro and EventSequenceTriggerPushremake steps.
func test_tunnel_seq_event_sequencer_triggers() -> void:
	var tunnel_seq: Node3D = _instantiate_tunnel_seq()
	add_child_autoqfree(tunnel_seq)
	await wait_process_frames(2)

	var intro: EventSequenceTrigger = (
		tunnel_seq.get_node_or_null("EventSequenceTriggerTunnelIntro") as EventSequenceTrigger
	)
	var push_trig: EventSequenceTrigger = (
		tunnel_seq.get_node_or_null("EventSequenceTriggerPushremake") as EventSequenceTrigger
	)
	assert_not_null(intro, "EventSequenceTriggerTunnelIntro must exist.")
	assert_not_null(push_trig, "EventSequenceTriggerPushremake must exist.")
	assert_true(intro.trigger_once, "TunnelIntro trigger_once must be true.")
	assert_eq(intro.activator_mask, 2, "TunnelIntro activator_mask must be 2.")
	assert_eq(intro.steps.size(), 9, "TunnelIntro must define all 9 sequence steps.")
	assert_eq(intro.steps[0].method_name, &"enable_tunnel_blocker")
	assert_eq(intro.steps[1].method_name, &"launch_train")
	assert_eq(intro.steps[4].step_type, EventStep.StepType.MOVE_OFFSET)
	assert_eq(intro.steps[4].offset_vector, Vector3(0.0, 0.0, 3.5))
	assert_eq(intro.steps[6].exec_mode, EventStep.ExecMode.WAIT_SIGNAL)
	assert_eq(intro.steps[6].signal_name, &"gate_closed")
	assert_eq(intro.steps[7].method_name, &"disable_trigger")

	assert_true(push_trig.trigger_once, "Pushremake trigger_once must be true.")
	assert_eq(push_trig.activator_mask, 2, "Pushremake activator_mask must be 2.")
	assert_eq(push_trig.steps.size(), 2, "Pushremake must define 2 sequence steps.")
	assert_eq(push_trig.steps[0].parameter, "psychic_push")
	assert_eq(push_trig.steps[1].step_type, EventStep.StepType.PUSH_PLAYER)
	assert_eq(push_trig.steps[1].target_path, NodePath("../LowerCrate*"))
	assert_eq(push_trig.steps[1].parameter, "../CreepyGirlDark")


## Verifies visible tunnel_seq nodes snap to 0.25m grid, zero wall_3m remain, and new walls exist.
func test_tunnel_seq_visible_nodes_snapped_to_quarter_meter_grid() -> void:
	var tunnel_seq: Node3D = _instantiate_tunnel_seq()
	add_child_autoqfree(tunnel_seq)
	await wait_process_frames(2)

	var glass_wall: Node3D = tunnel_seq.get_node_or_null("VentRoomGlassWall4m") as Node3D
	assert_not_null(glass_wall, "VentRoomGlassWall4m must exist.")
	assert_eq(
		glass_wall.scene_file_path,
		"res://props/vent_room_kit/vent_room_glass_wall_4m.tscn",
		"VentRoomGlassWall4m must use vent_room_glass_wall_4m.tscn."
	)
	var mid_cutout: Node3D = tunnel_seq.get_node_or_null("VentRoomWallE_Mid1") as Node3D
	assert_not_null(mid_cutout, "VentRoomWallE_Mid1 must exist.")
	assert_eq(
		mid_cutout.scene_file_path,
		"res://props/vent_room_kit/vent_room_wall_vent_cutout_mid.tscn",
		"VentRoomWallE_Mid1 must use vent_room_wall_vent_cutout_mid.tscn."
	)
	var landing_step: Node3D = tunnel_seq.get_node_or_null("StairLandingBottom_Step") as Node3D
	assert_not_null(landing_step, "StairLandingBottom_Step must exist.")
	assert_true(
		landing_step.scale.is_equal_approx(Vector3.ONE),
		"StairLandingBottom_Step must have unit scale (1, 1, 1)."
	)

	var off_grid: Array[String] = []
	var wall_3m_nodes: Array[String] = []
	_audit_tunnel_seq_grid(tunnel_seq, off_grid, wall_3m_nodes)
	assert_eq(
		off_grid.size(),
		0,
		"All visible tunnel_seq Node3D nodes must snap to 0.25m grid: " + str(off_grid)
	)
	assert_eq(
		wall_3m_nodes.size(),
		0,
		"tunnel_seq must contain zero wall_3m.tscn instances: " + str(wall_3m_nodes)
	)


## Verifies Vertical_episode DoorExit and baked CSGBox3D7_Top2 walkable vent and door cutouts.
func test_vertical_episode_door_and_vent_cutout() -> void:
	var packed: Resource = ResourceLoader.load(GAME_TEST_PATH)
	assert_true(packed is PackedScene, "game_test.tscn must load as PackedScene.")
	var root: Node = (packed as PackedScene).instantiate()
	var vert: Node3D = root.get_node_or_null("Vertical_episode") as Node3D
	assert_not_null(vert, "game_test.tscn must contain Vertical_episode.")
	var door_exit: DoorExitInteractable = vert.get_node_or_null("DoorExit") as DoorExitInteractable
	assert_not_null(door_exit, "Vertical_episode/DoorExit must be DoorExitInteractable.")

	var top2_node: Node = vert.get_node_or_null("CSGBox3D7_Top2")
	assert_not_null(top2_node, "Vertical_episode/CSGBox3D7_Top2 must exist.")
	assert_true(
		top2_node is StaticBody3D, "Vertical_episode/CSGBox3D7_Top2 must be a baked StaticBody3D."
	)
	var top2: StaticBody3D = top2_node as StaticBody3D
	var mesh_inst: MeshInstance3D = top2.get_node_or_null("MeshInstance3D") as MeshInstance3D
	assert_not_null(mesh_inst, "Baked CSGBox3D7_Top2 must have a MeshInstance3D child.")
	assert_true(
		mesh_inst.mesh is ArrayMesh and (mesh_inst.mesh as ArrayMesh).get_surface_count() > 0,
		"Baked CSGBox3D7_Top2 MeshInstance3D must reference a valid ArrayMesh."
	)

	var col_node: CollisionShape3D = top2.get_node_or_null("CollisionShape3D") as CollisionShape3D
	assert_not_null(col_node, "Baked CSGBox3D7_Top2 must have a CollisionShape3D child.")
	var concave: ConcavePolygonShape3D = col_node.shape as ConcavePolygonShape3D
	assert_not_null(
		concave, "Baked CSGBox3D7_Top2 CollisionShape3D must use a ConcavePolygonShape3D."
	)
	var faces: PackedVector3Array = concave.get_faces()
	assert_gt(faces.size(), 0, "Baked CSGBox3D7_Top2 collision shape must contain triangle faces.")

	assert_eq(
		_count_ray_hits_on_faces(faces, Vector3(-2.0, -2.57028, 2.4106), Vector3.RIGHT),
		0,
		"Baked CSGBox3D7_Top2 collision must preserve the walkable vent exit cutout opening."
	)
	assert_eq(
		_count_ray_hits_on_faces(faces, Vector3(-2.0, -2.87517, -1.23194), Vector3.RIGHT),
		0,
		"Baked CSGBox3D7_Top2 collision must preserve the door exit cutout opening."
	)
	assert_gt(
		_count_ray_hits_on_faces(faces, Vector3(-2.0, 1.5, 0.0), Vector3.RIGHT),
		0,
		"Baked CSGBox3D7_Top2 collision must remain solid above the cutouts."
	)
	root.free()


## Verifies all of game_test.tscn contains zero unbaked CSGShape3D nodes and dead CSGs are removed.
func test_game_test_zero_unbaked_csg_nodes() -> void:
	var packed: Resource = ResourceLoader.load(GAME_TEST_PATH)
	assert_true(packed is PackedScene, "game_test.tscn must load as PackedScene.")
	var root: Node = (packed as PackedScene).instantiate()
	assert_not_null(root, "game_test.tscn must instantiate cleanly.")

	var csg_nodes: Array[Node] = root.find_children("*", "CSGShape3D", true, false)
	var csg_paths: Array[String] = []
	for node: Node in csg_nodes:
		csg_paths.append(String(root.get_path_to(node)))
	assert_eq(
		csg_paths.size(),
		0,
		"levels/game_test.tscn must contain zero unbaked CSGShape3D nodes, found: " + str(csg_paths)
	)

	assert_null(
		root.get_node_or_null("Roof/recharger_seq/CSG_Backup_Offset"),
		"Unused Roof/recharger_seq/CSG_Backup_Offset must be removed."
	)
	assert_null(
		root.get_node_or_null("wall_fan_episode/CSGCombiner3D"),
		"Empty wall_fan_episode/CSGCombiner3D must be removed."
	)

	for seq_name: String in [
		"tunnel_seq",
		"Vertical_episode",
		"Roof",
		"Office_entrance_seq",
		"Garage_seq",
		"wall_fan_episode",
	]:
		assert_not_null(
			root.get_node_or_null(seq_name),
			"Top-level sequence container must remain intact: " + seq_name
		)
	root.free()


## Counts ray intersections against triangle [param faces] using Geometry3D.ray_intersects_triangle.
func _count_ray_hits_on_faces(
	faces: PackedVector3Array, ray_origin: Vector3, ray_dir: Vector3
) -> int:
	var hits: int = 0
	var tri_count: int = faces.size() / 3
	for i: int in range(tri_count):
		var base: int = i * 3
		var hit: Variant = Geometry3D.ray_intersects_triangle(
			ray_origin, ray_dir, faces[base], faces[base + 1], faces[base + 2]
		)
		if hit != null:
			hits += 1
	return hits


## Recursively checks direct/editable tunnel_seq Node3D children for 0.25m snap and wall_3m.
func _audit_tunnel_seq_grid(
	node: Node, off_grid: Array[String], wall_3m_nodes: Array[String]
) -> void:
	for child: Node in node.get_children():
		var child_3d: Node3D = child as Node3D
		if child_3d == null:
			continue
		if child_3d.scene_file_path == "res://environment/factory_shells/wall_3m.tscn":
			wall_3m_nodes.append(child_3d.name)
		if not child_3d.visible:
			continue
		var pos: Vector3 = child_3d.position
		if not (_is_quarter_meter(pos.x) and _is_quarter_meter(pos.y) and _is_quarter_meter(pos.z)):
			off_grid.append(child_3d.name + "=" + str(pos))
		if child_3d.scene_file_path.is_empty():
			_audit_tunnel_seq_grid(child_3d, off_grid, wall_3m_nodes)


## Returns true if [param value] is within tolerance of a 0.25m grid multiple.
func _is_quarter_meter(value: float) -> bool:
	return absf(value * 4.0 - roundf(value * 4.0)) < 0.001


## Instantiates game_test.tscn and detaches tunnel_seq for isolated testing.
func _instantiate_tunnel_seq() -> Node3D:
	var packed: Resource = ResourceLoader.load(GAME_TEST_PATH)
	assert_true(packed is PackedScene, "game_test.tscn must load as PackedScene.")
	if not (packed is PackedScene):
		return null
	var root: Node = (packed as PackedScene).instantiate()
	var tunnel_seq: Node3D = root.get_node_or_null("tunnel_seq") as Node3D
	if is_instance_valid(tunnel_seq):
		root.remove_child(tunnel_seq)
	root.free()
	return tunnel_seq
